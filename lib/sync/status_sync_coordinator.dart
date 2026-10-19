import 'dart:async';

import '../sensing/sensing_service.dart';
import '../storage/study_repository.dart';
import 'pairing_store.dart';
import 'status_client.dart';
import 'status_outbox.dart';
import 'status_projector.dart';

enum SyncResult { notEnabled, notPaired, pending, received, needsAttention }

final class StatusSyncCoordinator {
  StatusSyncCoordinator({
    required this.repository,
    required this.outbox,
    required this.pairingStore,
    required this.client,
    required this.appVersion,
    DateTime Function()? now,
    CollectionHealth Function()? health,
    Map<PermissionKind, PermissionState> Function()? permissions,
  }) : now = now ?? DateTime.now,
       health =
           health ??
           (() =>
               const CollectionHealth(state: CollectionHealthState.notStarted)),
       permissions = permissions ?? (() => {});
  final StudyRepository repository;
  final StatusOutbox outbox;
  final PairingStore pairingStore;
  final StatusClient? client;
  final String appVersion;
  final DateTime Function() now;
  final CollectionHealth Function() health;
  final Map<PermissionKind, PermissionState> Function() permissions;
  Future<SyncResult>? _flushing;
  bool _flushRequested = false;

  Future<void> refreshAndQueue() async {
    if (client == null) return;
    final pairing = await pairingStore.load();
    if (pairing == null || pairing.endpoint != client!.endpoint) return;
    if ((await repository.loadEnrollment())?.deploymentId !=
        pairing.deploymentId) {
      return;
    }
    final currentHealth = health();
    final currentPermissions = Map<PermissionKind, PermissionState>.of(
      permissions(),
    );
    final sourceAt = now();
    await outbox.queueStatus(
      pairing.deploymentId,
      (revision, snapshot) => projectStatus(
        snapshot,
        sourceAt,
        currentHealth,
        currentPermissions,
        revision,
        appVersion: appVersion,
      ),
    );
  }

  Future<SyncResult> flushPending() {
    _flushRequested = true;
    final active = _flushing;
    if (active != null) return active;
    final completion = Completer<SyncResult>();
    _flushing = completion.future;
    unawaited(_completeFlush(completion));
    return completion.future;
  }

  Future<void> _completeFlush(Completer<SyncResult> completion) async {
    while (true) {
      _flushRequested = false;
      final result = await _drain();
      // Cover requests arriving as the final database read completes, as well
      // as updates observed by the successful-PUT drain below. A failed PUT
      // always ends this attempt; it must wait for a later external retry.
      if (_flushRequested &&
          (result == SyncResult.received || result == SyncResult.notPaired)) {
        continue;
      }
      // Clear ownership and complete without another await, so a new caller
      // cannot join a finished attempt whose final pending check is stale.
      _flushing = null;
      completion.complete(result);
      return;
    }
  }

  Future<SyncResult> _drain() async {
    if (client == null) return SyncResult.notEnabled;
    try {
      while (true) {
        final pairing = await pairingStore.load();
        if (pairing == null) return SyncResult.notPaired;
        if (pairing.endpoint != client!.endpoint ||
            (await repository.loadEnrollment())?.deploymentId !=
                pairing.deploymentId) {
          return SyncResult.needsAttention;
        }
        final pending = await outbox.latestStatus(pairing.deploymentId);
        if (pending == null) return SyncResult.notPaired;
        if (!pending.pending) return SyncResult.received;
        final ack = await client!.put(pairing, pending);
        await outbox.acknowledgeStatus(
          pairing.deploymentId,
          ack.revision,
          ack.receivedAt,
        );
        // Whether the CAS matched or a newer row won the race, read the durable
        // latest status again. Only successful requests reach this continuation.
      }
    } on StatusUploadException catch (error) {
      return error.retryable ? SyncResult.pending : SyncResult.needsAttention;
    } on Object {
      return SyncResult.needsAttention;
    }
  }
}
