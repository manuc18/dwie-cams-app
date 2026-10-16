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

  Future<SyncResult> flushPending() =>
      _flushing ??= _flush().whenComplete(() => _flushing = null);
  Future<SyncResult> _flush() async {
    if (client == null) return SyncResult.notEnabled;
    try {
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
      return await outbox.acknowledgeStatus(
            pairing.deploymentId,
            ack.revision,
            ack.receivedAt,
          )
          ? SyncResult.received
          : SyncResult.pending;
    } on StatusUploadException catch (error) {
      return error.retryable ? SyncResult.pending : SyncResult.needsAttention;
    } on Object {
      return SyncResult.needsAttention;
    }
  }
}
