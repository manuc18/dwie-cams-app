import 'dart:io';

import '../export/study_export_service.dart';
import '../storage/export_passphrase_store.dart';
import '../storage/study_repository.dart';
import '../study/study_models.dart';
import '../study/study_schedule.dart';
import 'final_archive_client.dart';
import 'final_archive_outbox.dart';
import 'pairing_store.dart';
import 'status_client.dart';

enum FinalArchiveState {
  notEnabled,
  notComplete,
  pending,
  received,
  needsAttention,
}

final class FinalArchiveCoordinator {
  FinalArchiveCoordinator({
    required this.repository,
    required this.outbox,
    required this.pairingStore,
    required this.passphraseStore,
    this.exporter,
    this.finalizeIfDue,
    required this.client,
    DateTime Function()? now,
  }) : now = now ?? DateTime.now;
  final StudyRepository repository;
  final FinalArchiveOutbox outbox;
  final PairingStore pairingStore;
  final ExportPassphraseStore passphraseStore;
  final StudyExporter? exporter;

  /// Used only by headless work, after day closure and while both leases are
  /// owned. Finalization and durable outbox intent share reset ownership.
  final Future<void> Function(RepositorySnapshot snapshot)? finalizeIfDue;
  final FinalArchiveClient? client;
  final DateTime Function() now;

  Future<FinalArchiveState> prepareIfComplete() async {
    if (client == null) return FinalArchiveState.notEnabled;
    try {
      final lease = outbox.acquire();
      try {
        var snapshot = await repository.snapshot();
        final enrollment = snapshot.enrollment;
        final protocol = snapshot.protocol;
        if (enrollment == null ||
            protocol == null ||
            StudySchedule(enrollment, protocol).phaseAt(now()) !=
                StudyPhase.complete) {
          return FinalArchiveState.notComplete;
        }
        final completed = snapshot.events.any(
          (event) =>
              event.type == EventType.studyCompleted &&
              event.deploymentId == enrollment.deploymentId,
        );
        if (!completed && finalizeIfDue == null) {
          return FinalArchiveState.notComplete;
        }
        final pairing = await pairingStore.load();
        if (pairing == null ||
            pairing.endpoint != client!.endpoint ||
            pairing.deploymentId != enrollment.deploymentId) {
          return FinalArchiveState.needsAttention;
        }
        // A live collector owns this OS lease through its final mapper drain.
        // Headless work defers immediately; process death releases stale owners.
        final sensingLease = outbox.acquireIdleSensing();
        try {
          if (!completed) {
            await finalizeIfDue!(snapshot);
            snapshot = await repository.snapshot();
          }
          if (snapshot.enrollment?.deploymentId != enrollment.deploymentId ||
              !snapshot.events.any(
                (e) =>
                    e.type == EventType.studyCompleted &&
                    e.deploymentId == enrollment.deploymentId,
              )) {
            return FinalArchiveState.notComplete;
          }
          final existing = await outbox.load(enrollment.deploymentId);
          if (existing != null && existing.endpoint != pairing.endpoint) {
            return FinalArchiveState.needsAttention;
          }
          if (existing?.ready == true) {
            await outbox.verifyBytes(existing!);
            return existing.receivedAt == null
                ? FinalArchiveState.pending
                : FinalArchiveState.received;
          }
          final file = outbox.ciphertextFile(enrollment.deploymentId);
          final staging = outbox.stagingDirectory(enrollment.deploymentId);
          final sources = await staging.exists()
              ? await staging
                    .list()
                    .where(
                      (entry) => entry is File && entry.path.endsWith('.dwie'),
                    )
                    .cast<File>()
                    .toList()
              : <File>[];
          if (sources.length > 1) throw const CorruptExportException();
          final recordCount = (await file.exists() || sources.isNotEmpty)
              ? existing?.recordCount ?? snapshot.recordCount
              : snapshot.recordCount;
          // Durable intent also blocks reset on missing key/export/storage failures.
          final intent = PendingFinalArchive(
            deploymentId: enrollment.deploymentId,
            endpoint: pairing.endpoint,
            file: file,
            recordCount: recordCount,
          );
          await outbox.write(intent);
          final password = await passphraseStore.loadForDeployment(
            enrollment.deploymentId,
          );
          if (password == null) return FinalArchiveState.needsAttention;
          validateStudyExportPassphrase(password);
          if (!await file.exists()) {
            final source = sources.isNotEmpty
                ? sources.single.path
                : await (exporter ??
                          StudyExportService(exportDirectory: staging))
                      .createExport(snapshot, password: password);
            // Independent immutable copy: the manual encoder may overwrite source.
            final temporary = File('${file.path}.partial');
            final sink = await temporary.open(mode: FileMode.write);
            try {
              await for (final chunk in File(source).openRead()) {
                await sink.writeFrom(chunk);
              }
              await sink.flush();
            } finally {
              await sink.close();
            }
            await temporary.rename(file.path);
          }
          final verified = await StudyExportService(
            exportDirectory: outbox.directory,
          ).verifyExport(file.path, password: password);
          if (verified.manifest['deployment_id'] != enrollment.deploymentId ||
              verified.manifest['participant_id'] != enrollment.participantId ||
              verified.manifest['record_count'] != recordCount) {
            throw const CorruptExportException();
          }
          await outbox.write(
            PendingFinalArchive(
              deploymentId: enrollment.deploymentId,
              endpoint: pairing.endpoint,
              file: file,
              sha256: await FinalArchiveOutbox.digest(file),
              size: await file.length(),
              recordCount: recordCount,
            ),
          );
          return FinalArchiveState.pending;
        } finally {
          sensingLease.close();
        }
      } finally {
        lease.close();
      }
    } on FinalArchiveBusyException {
      return FinalArchiveState.pending;
    } on Object {
      return FinalArchiveState.needsAttention;
    }
  }

  Future<FinalArchiveState> uploadPending() async {
    if (client == null) return FinalArchiveState.notEnabled;
    try {
      final lease = outbox.acquire();
      try {
        final enrollment = await repository.loadEnrollment();
        final pairing = await pairingStore.load();
        if (enrollment == null) return FinalArchiveState.notComplete;
        if (pairing == null ||
            pairing.deploymentId != enrollment.deploymentId ||
            pairing.endpoint != client!.endpoint) {
          return FinalArchiveState.needsAttention;
        }
        final item = await outbox.load(enrollment.deploymentId);
        if (item == null) {
          return (await repository.events(
                type: EventType.studyCompleted,
              )).isEmpty
              ? FinalArchiveState.notComplete
              : FinalArchiveState.pending;
        }
        if (item.endpoint != pairing.endpoint || !item.ready) {
          return FinalArchiveState.needsAttention;
        }
        await outbox.verifyBytes(item);
        if (item.receivedAt != null) return FinalArchiveState.received;
        final receipt = await client!.put(pairing, item);
        // Compare again at coordinator boundary before changing durable state.
        if (receipt.deploymentId != item.deploymentId ||
            receipt.sha256 != item.sha256 ||
            receipt.size != item.size ||
            receipt.version != 1 ||
            !receipt.receivedAt.isUtc) {
          return FinalArchiveState.needsAttention;
        }
        await outbox.write(
          PendingFinalArchive(
            deploymentId: item.deploymentId,
            endpoint: item.endpoint,
            file: item.file,
            sha256: item.sha256,
            size: item.size,
            receivedAt: receipt.receivedAt,
            recordCount: item.recordCount,
          ),
        );
        return FinalArchiveState.received;
      } finally {
        lease.close();
      }
    } on FinalArchiveBusyException {
      return FinalArchiveState.pending;
    } on StatusUploadException catch (error) {
      return error.retryable
          ? FinalArchiveState.pending
          : FinalArchiveState.needsAttention;
    } on Object {
      return FinalArchiveState.needsAttention;
    }
  }
}
