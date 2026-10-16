import 'status_v1.dart';
import '../storage/study_repository.dart';

final class PendingStatus {
  const PendingStatus({
    required this.deploymentId,
    required this.revision,
    required this.payload,
    required this.pending,
    this.receivedAt,
  });
  final String deploymentId;
  final int revision;
  final String payload;
  final bool pending;
  final DateTime? receivedAt;
}

abstract interface class StatusOutbox {
  Future<PendingStatus?> latestStatus(String deploymentId);
  Future<void> queueStatus(
    String deploymentId,
    StatusV1 Function(int revision, RepositorySnapshot snapshot) project,
  );
  Future<bool> acknowledgeStatus(
    String deploymentId,
    int revision,
    DateTime receivedAt,
  );
  Future<void> ensureNoPendingStatus();
}

final class PendingStatusException implements Exception {
  const PendingStatusException();
  @override
  String toString() =>
      'Status is awaiting server confirmation. Connect this phone and sync before resetting. Local study data is safe.';
}
