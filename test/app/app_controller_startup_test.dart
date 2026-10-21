import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:dwie_cams_app/app/app_controller.dart';
import 'package:dwie_cams_app/app/app_runtime.dart';
import 'package:dwie_cams_app/sensing/sensing_service.dart';
import 'package:dwie_cams_app/storage/encrypted_sqlite_repository.dart';
import 'package:dwie_cams_app/storage/secure_key_store.dart';
import 'package:dwie_cams_app/storage/study_repository.dart';
import 'package:dwie_cams_app/study/study_models.dart';
import 'package:dwie_cams_app/sync/pairing_store.dart';
import 'package:dwie_cams_app/sync/status_sync_coordinator.dart';
import 'package:dwie_cams_app/sync/status_worker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../support/test_fixtures.dart';

void main() {
  test('compile-time status-only flags enable status and never archive', () {
    final expected = Uri.parse(
      const String.fromEnvironment('DWIE_SYNC_ENDPOINT'),
    );
    expect(createConfiguredPairingClient()?.endpoint, expected);
    expect(createConfiguredStatusClient()?.endpoint, expected);
    expect(createConfiguredFinalArchiveClient(), isNull);
  }, skip: const String.fromEnvironment('DWIE_SYNC_MODE') != 'status-only');

  group('status-only release configuration', () {
    test(
      'HTTPS enables supervised pairing and status without archive transfer',
      () {
        const endpoint = 'https://synthetic.example.invalid';
        final pairing = createConfiguredPairingClient(
          mode: 'status-only',
          endpoint: endpoint,
          store: PairingStore(MemorySecureKeyStore()),
        );
        expect(pairing?.endpoint, Uri.parse(endpoint));
        expect(
          createConfiguredStatusClient(
            mode: 'status-only',
            endpoint: endpoint,
          )?.endpoint,
          Uri.parse(endpoint),
        );
        for (final synthetic in [false, true]) {
          expect(
            createConfiguredFinalArchiveClient(
              mode: 'status-only',
              endpoint: endpoint,
              syntheticEnabled: synthetic,
            ),
            isNull,
          );
        }
      },
    );

    for (final endpoint in [
      '',
      'not a URL',
      'https://',
      'https://[',
      'http://example.org',
      'http://127.0.0.1:4000',
      'https://user:secret@example.org',
      'https://example.org?token=secret',
      'https://example.org#fragment',
    ]) {
      test('invalid status-only endpoint is inert: $endpoint', () {
        for (final synthetic in [false, true]) {
          expect(
            createConfiguredPairingClient(
              mode: 'status-only',
              endpoint: endpoint,
              syntheticEnabled: synthetic,
              store: PairingStore(MemorySecureKeyStore()),
            ),
            isNull,
          );
          expect(
            createConfiguredStatusClient(
              mode: 'status-only',
              endpoint: endpoint,
              syntheticEnabled: synthetic,
            ),
            isNull,
          );
          expect(
            createConfiguredFinalArchiveClient(
              mode: 'status-only',
              endpoint: endpoint,
              syntheticEnabled: synthetic,
            ),
            isNull,
          );
        }
      });
    }
    for (final mode in ['', 'archive', 'status_only']) {
      test('absent or unknown mode cannot enable remote clients: $mode', () {
        for (final synthetic in [false, true]) {
          const endpoint = 'https://synthetic.example.invalid';
          expect(
            createConfiguredPairingClient(
              mode: mode,
              endpoint: endpoint,
              syntheticEnabled: synthetic,
              store: PairingStore(MemorySecureKeyStore()),
            ),
            isNull,
          );
          expect(
            createConfiguredStatusClient(
              mode: mode,
              endpoint: endpoint,
              syntheticEnabled: synthetic,
            ),
            isNull,
          );
          expect(
            createConfiguredFinalArchiveClient(
              mode: mode,
              endpoint: endpoint,
              syntheticEnabled: synthetic,
            ),
            isNull,
          );
        }
      });
    }
  });

  group('remote configuration startup boundary', () {
    // A saved pairing alone must never activate sync in an unconfigured build.
    // The enabled case proves the same runtime and loopback receiver do send.
    for (final mode in [
      'default',
      'no endpoint',
      'no synthetic flag',
      'enabled',
    ]) {
      test(
        '$mode startup, resume and worker honor remote configuration',
        () async {
          sqfliteFfiInit();
          final directory = await Directory.systemTemp.createTemp(
            'dwie-startup-',
          );
          final repository = EncryptedSqliteRepository(
            databaseFactory: databaseFactoryFfi,
            databasePath: '${directory.path}/study.db',
            databaseKey: SecretKey(List.filled(32, 7)),
          );
          final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
          addTearDown(() async {
            await server.close(force: true);
            await repository.close();
            await directory.delete(recursive: true);
          });
          final endpoint = Uri.parse('http://127.0.0.1:${server.port}');
          var requests = 0;
          server.listen((request) async {
            requests++;
            final body =
                jsonDecode(await utf8.decoder.bind(request).join()) as Map;
            request.response.write(
              jsonEncode({
                'acknowledged_revision': body['revision'],
                'received_at': '2026-12-01T08:01:00.000Z',
              }),
            );
            await request.response.close();
          });
          final pairing = PairingStore(MemorySecureKeyStore());
          await repository.initialize();
          await repository.saveEnrollment(
            activeEnrollment,
            const StudyProtocolConfig.phase1(),
          );
          await pairing.save(
            PairingState(
              endpoint: endpoint,
              deploymentId: activeEnrollment.deploymentId,
              token: 'synthetic-startup-token',
            ),
          );
          final client = mode == 'default'
              ? createConfiguredStatusClient()
              : createConfiguredStatusClient(
                  endpoint: mode == 'no endpoint' ? '' : endpoint.toString(),
                  syntheticEnabled: mode != 'no synthetic flag',
                );
          final controller = AppController(
            repository: repository,
            sensingService: FakeSensingService(),
            now: clockAt('2026-12-01T08:00:00+05:30'),
            newId: sequentialIds(),
            appVersion: '1.3.6',
          );
          final sync = StatusSyncCoordinator(
            repository: repository,
            outbox: repository,
            pairingStore: pairing,
            client: client,
            appVersion: '1.3.6',
            now: () => DateTime(2026, 12, 1, 8),
          );
          controller.statusSync = sync;
          try {
            await controller.initialize();
            await controller.onAppResumed();
            final result = await sync.flushPending();
            final workerResult = await runStatusWork(
              repository: repository,
              pairingStore: pairing,
              client: client,
            );
            if (mode == 'enabled') {
              expect(result, SyncResult.received);
              expect(workerResult, SyncResult.received);
              expect(requests, greaterThan(0));
            } else {
              expect(result, SyncResult.notEnabled);
              expect(workerResult, SyncResult.notEnabled);
              expect(requests, 0);
              expect(
                await repository.latestStatus(activeEnrollment.deploymentId),
                isNull,
              );
            }
            expect(controller.isInitialized, isTrue);
            expect(await repository.loadEnrollment(), activeEnrollment);
          } finally {
            await controller.shutdown();
          }
        },
      );
    }
  });

  test(
    'setup refreshes settings before recording access and starting',
    () async {
      final repository = await seededRepository(setupComplete: false);
      final sensing = FakeSensingService();
      sensing.permissions[PermissionKind.batteryOptimization] =
          PermissionState.needsSetup;
      final controller = AppController(
        repository: repository,
        sensingService: sensing,
        now: clockAt('2026-12-01T08:00:00+05:30'),
        newId: sequentialIds(),
        appVersion: '1.2.0',
      );
      await controller.initialize();
      sensing.permissions[PermissionKind.batteryOptimization] =
          PermissionState.allowed;
      await controller.completeSetup();
      expect(sensing.isStarted, isTrue);
      final setup = (await repository.events(
        type: EventType.setupCompleted,
      )).single;
      expect(
        setup.payload['available_permissions'],
        contains('batteryOptimization'),
      );
    },
  );

  test(
    'start preserves a reported sample or attention instead of overwriting',
    () async {
      for (final health in <CollectionHealth>[
        CollectionHealth(
          state: CollectionHealthState.collecting,
          lastSampleAt: DateTime.utc(2026, 12, 1),
        ),
        const CollectionHealth(
          state: CollectionHealthState.attentionNeeded,
          code: 'sensor_unavailable',
        ),
      ]) {
        final sensing = ReportingSensingService(health);
        final controller = await enrolledController(sensing: sensing);
        await controller.initialize();
        expect(controller.collectionHealth.state, health.state);
        expect(controller.collectionHealth.lastSampleAt, health.lastSampleAt);
        expect(controller.collectionHealth.code, health.code);
        await controller.shutdown();
      }
    },
  );

  test(
    'diagnostics are deduplicated, persisted, and omit raw errors',
    () async {
      final sensing = ReportingSensingService(
        const CollectionHealth(
          state: CollectionHealthState.attentionNeeded,
          message: 'private package and exception',
        ),
      );
      final controller = await enrolledController(sensing: sensing);
      await controller.initialize();
      sensing.report();
      sensing.report();
      await Future<void>.delayed(Duration.zero);
      final snapshot = await controller.repositorySnapshot();
      final diagnostics = snapshot.events
          .where(
            (event) =>
                event.type == EventType.collectionHealth &&
                event.payload['status'] == 'diagnostic',
          )
          .toList();
      expect(diagnostics, hasLength(1));
      expect(diagnostics.single.payload['code'], 'sensing_reported_attention');
      expect(diagnostics.single.payload.toString(), isNot(contains('private')));
      await controller.shutdown();
    },
  );

  test(
    'refresh records permission transitions once and snapshots flush sensing',
    () async {
      final sensing = FlushReportingSensingService();
      final controller = await enrolledController(sensing: sensing);
      await controller.initialize();
      sensing.usageAllowed = false;
      await controller.refreshPermissions();
      await controller.refreshPermissions();
      final snapshot = await controller.repositorySnapshot();
      expect(sensing.flushed, isTrue);
      final transitions = snapshot.events.where(
        (event) =>
            event.type == EventType.permissionChanged &&
            event.payload['permission'] == 'usageAccess' &&
            event.payload['state'] == 'needsSetup',
      );
      expect(transitions, hasLength(1));
      await controller.shutdown();
    },
  );

  test('blocked startup exports its diagnostic reason', () async {
    final sensing = FakeSensingService();
    sensing.permissions[PermissionKind.batteryOptimization] =
        PermissionState.needsSetup;
    final controller = await enrolledController(sensing: sensing);
    await controller.initialize();
    final snapshot = await controller.repositorySnapshot();
    expect(
      snapshot.events.any(
        (event) =>
            event.type == EventType.collectionHealth &&
            event.payload['status'] == 'diagnostic' &&
            event.payload['code'] == 'battery_optimization_required',
      ),
      isTrue,
    );
    await controller.shutdown();
  });

  test('archive waits for an in-flight sensing start before stop', () async {
    final pendingStart = Completer<void>();
    final sensing = ArchiveOrderingSensingService(pendingStart);
    final controller = await enrolledController(sensing: sensing);
    await controller.initializeCore();
    await controller.refreshPermissions();
    final start = controller.retryCollection();
    await Future<void>.delayed(Duration.zero);
    final archive = controller.archiveAndReset();
    await Future<void>.delayed(Duration.zero);
    expect(sensing.stopped, isFalse);
    pendingStart.complete();
    await start;
    await archive;
    expect(sensing.stopped, isTrue);
    expect(controller.enrollment, isNull);
    await controller.shutdown();
  });

  test(
    'snapshot retries failed diagnostics without losing or duplicating them',
    () async {
      final repository = RetryDiagnosticRepository(
        await seededRepository(setupComplete: true),
      );
      final sensing = ReportingSensingService(
        const CollectionHealth(
          state: CollectionHealthState.attentionNeeded,
          code: 'sensor_unavailable',
        ),
      );
      final controller = AppController(
        repository: repository,
        sensingService: sensing,
        now: clockAt('2026-12-01T08:00:00+05:30'),
        newId: sequentialIds(),
        appVersion: '1.2.0',
      );
      await controller.initialize();
      sensing.report();
      final snapshot = await controller.repositorySnapshot();
      expect(repository.rejected, isTrue);
      expect(
        snapshot.events.where(
          (event) =>
              event.type == EventType.collectionHealth &&
              event.payload['code'] == 'sensor_unavailable',
        ),
        hasLength(1),
      );
      await controller.shutdown();
    },
  );

  test(
    'shutdown drains permission initialization and blocks new background work',
    () async {
      final sensing = DelayedPermissionSensingService()
        ..gate = Completer<void>();
      final controller = await enrolledController(sensing: sensing);
      await controller.initializeCore();
      final initialization = controller.initializeBackgroundServices();
      await Future<void>.delayed(Duration.zero);
      final shutdown = controller.shutdown();
      await Future<void>.delayed(Duration.zero);
      expect(sensing.disposed, isFalse);
      sensing.gate!.complete();
      await initialization;
      await shutdown;
      final calls = sensing.permissionCalls;
      await controller.initializeBackgroundServices();
      await controller.onAppResumed();
      expect(sensing.permissionCalls, calls);
      expect(sensing.disposed, isTrue);
    },
  );

  test('archive drains resumed work before resetting its enrollment', () async {
    final sensing = DelayedPermissionSensingService();
    final controller = await enrolledController(sensing: sensing);
    await controller.initialize();
    sensing.gate = Completer<void>();
    final resumed = controller.onAppResumed();
    await Future<void>.delayed(Duration.zero);
    var archived = false;
    final archive = controller.archiveAndReset().then((_) {
      archived = true;
    });
    await Future<void>.delayed(Duration.zero);
    expect(archived, isFalse);
    sensing.gate!.complete();
    await resumed;
    await archive;
    final snapshot = await controller.repositorySnapshot();
    expect(snapshot.enrollment, isNull);
    expect(snapshot.events, isEmpty);
    await controller.shutdown();
  });

  test(
    'failed permission refresh clears stale grants, stops sensing, and records why',
    () async {
      final sensing = RevocablePermissionSensingService();
      final controller = await enrolledController(sensing: sensing);
      await controller.initialize();
      expect(sensing.startCalls, 1);
      sensing.failPermissions = true;
      await controller.onAppResumed();
      expect(
        controller.permissions.values,
        everyElement(PermissionState.unavailable),
      );
      expect(sensing.startCalls, 1);
      expect(sensing.stopCalls, 1);
      expect(controller.collectionHealth.code, 'permission_status_unavailable');
      final snapshot = await controller.repositorySnapshot();
      expect(
        snapshot.events.any(
          (event) =>
              event.type == EventType.collectionHealth &&
              event.payload['code'] == 'permission_status_unavailable',
        ),
        isTrue,
      );
      await controller.shutdown();
    },
  );

  test(
    'revoked required access stops active sensing before showing guidance',
    () async {
      final sensing = RevocablePermissionSensingService();
      final controller = await enrolledController(sensing: sensing);
      await controller.initialize();
      sensing.activityAllowed = false;
      await controller.onAppResumed();
      expect(sensing.stopCalls, 1);
      expect(sensing.startCalls, 1);
      expect(controller.collectionHealth.code, 'activity_permission_required');
      await controller.shutdown();
    },
  );

  test(
    'shutdown waits for an existing archive before closing storage',
    () async {
      final repository = DelayedArchiveRepository(
        await seededRepository(setupComplete: true),
      );
      final controller = AppController(
        repository: repository,
        sensingService: CountingSensingService(),
        now: clockAt('2026-12-01T08:00:00+05:30'),
        newId: sequentialIds(),
        appVersion: '1.2.0',
      );
      await controller.initialize();
      final archive = controller.archiveAndReset();
      await repository.entered.future;
      final shutdown = controller.shutdown();
      await Future<void>.delayed(Duration.zero);
      expect(repository.closed, isFalse);
      repository.release.complete();
      await archive;
      await shutdown;
      expect(repository.closed, isTrue);
    },
  );

  test(
    'completion drains stopped diagnostics before writing study completion',
    () async {
      var time = SourceTimestamp.parse('2026-12-01T08:00:00+05:30');
      final repository = StoppedDiagnosticGateRepository(
        await seededRepository(setupComplete: true),
      );
      final sensing = StoppedHealthSensingService();
      final controller = AppController(
        repository: repository,
        sensingService: sensing,
        now: () => time,
        newId: sequentialIds(),
        appVersion: '1.3.8',
      );
      try {
        await controller.initialize();
        time = SourceTimestamp.parse('2026-12-16T08:00:00+05:30');
        final resumed = controller.onAppResumed();
        await repository.entered.future.timeout(const Duration(seconds: 1));
        expect(
          await repository.events(type: EventType.studyCompleted),
          isEmpty,
        );
        repository.release.complete();
        await resumed;
        expect(
          await repository.events(type: EventType.studyCompleted),
          hasLength(1),
        );
        final events = await repository.events();
        expect(
          events.indexWhere(
            (event) =>
                event.payload['status'] == 'diagnostic' &&
                event.payload['state'] == 'stopped',
          ),
          lessThan(
            events.indexWhere(
              (event) => event.type == EventType.studyCompleted,
            ),
          ),
        );
      } finally {
        if (!repository.release.isCompleted) repository.release.complete();
        await controller.shutdown();
      }
    },
  );

  test('sensing failure does not fail core initialization', () async {
    final controller = AppController(
      repository: await seededRepository(setupComplete: true),
      sensingService: ThrowingSensingService(StateError('wake lock missing')),
      now: clockAt('2026-12-01T08:00:00+05:30'),
      newId: sequentialIds(),
      appVersion: '1.2.0',
    );

    await controller.initializeCore();
    await controller.initializeBackgroundServices();

    expect(controller.isInitialized, isTrue);
    expect(controller.enrollment, activeEnrollment);
    expect(
      controller.collectionHealth.state,
      CollectionHealthState.attentionNeeded,
    );
    expect(controller.collectionHealth.code, 'foreground_service_start_failed');
  });

  test('concurrent collection retries perform one sensing start', () async {
    final pendingStart = Completer<void>();
    final sensing = CountingSensingService(startCompleter: pendingStart);
    final controller = await enrolledController(sensing: sensing);
    await controller.initializeCore();
    await controller.refreshPermissions();

    final retries = <Future<void>>[
      controller.retryCollection(),
      controller.retryCollection(),
    ];
    await Future<void>.delayed(Duration.zero);
    expect(sensing.startCalls, 1);
    pendingStart.complete();
    await Future.wait(retries);
  });

  test(
    'upgrades stored protocol metadata before writing schema 4 events',
    () async {
      final repository = MemoryStudyRepository();
      await repository.initialize();
      const legacyProtocol = StudyProtocolConfig(
        baselineDays: 7,
        followUpDays: 7,
        morningStart: StudyTime(7, 0),
        morningEnd: StudyTime(11, 0),
        eveningStart: StudyTime(18, 0),
        eveningEnd: StudyTime(22, 0),
        schemaVersion: 2,
      );
      await repository.saveEnrollment(activeEnrollment, legacyProtocol);
      await repository.append(
        StudyEvent.create(
          id: 'legacy-event',
          enrollment: activeEnrollment,
          type: EventType.setupCompleted,
          sourceTime: SourceTimestamp.parse('2026-12-01T07:30:00+05:30'),
          appVersion: '1.1.0',
          schemaVersion: 2,
          payload: const <String, Object?>{},
        ),
      );
      final controller = AppController(
        repository: repository,
        sensingService: FakeSensingService(),
        now: clockAt('2026-12-01T08:00:00+05:30'),
        newId: sequentialIds(),
        appVersion: '1.2.0',
      );

      await controller.initializeCore();
      await controller.submitEma(
        EmaResponse(
          period: EmaPeriod.morning,
          scores: const <String, int>{
            'mental_fatigue_now': 4,
            'stress_now': 4,
            'emotional_drain_now': 4,
            'sleep_quality_last_night': 4,
            'capability_for_demands_today': 4,
          },
        ),
      );

      expect((await repository.loadProtocol())!.schemaVersion, 4);
      expect((await repository.events()).first.schemaVersion, 2);
      expect((await repository.events()).last.schemaVersion, 4);
    },
  );

  test(
    'does not start sensing until required activity access is ready',
    () async {
      final sensing = FakeSensingService(
        permissions: <PermissionKind, PermissionState>{
          for (final kind in PermissionKind.values)
            kind: PermissionState.allowed,
          PermissionKind.physicalActivity: PermissionState.needsSetup,
        },
      );
      final controller = await enrolledController(sensing: sensing);

      await controller.initialize();

      expect(sensing.isStarted, isFalse);
      expect(
        controller.collectionHealth.state,
        CollectionHealthState.attentionNeeded,
      );
      expect(controller.collectionHealth.code, 'activity_permission_required');
    },
  );

  test('usage access remains optional for sensing startup', () async {
    final sensing = FakeSensingService(
      permissions: <PermissionKind, PermissionState>{
        for (final kind in PermissionKind.values) kind: PermissionState.allowed,
        PermissionKind.usageAccess: PermissionState.needsSetup,
      },
    );
    final controller = await enrolledController(sensing: sensing);

    await controller.initialize();

    expect(sensing.isStarted, isTrue);
    expect(controller.collectionHealth.state, CollectionHealthState.collecting);
  });
}

class ReportingSensingService extends CountingSensingService {
  ReportingSensingService(this.reported);
  final CollectionHealth reported;
  final StreamController<CollectionHealth> reports =
      StreamController<CollectionHealth>.broadcast(sync: true);
  @override
  Stream<CollectionHealth> get health => reports.stream;
  void report() => reports.add(reported);
  @override
  Future<void> start(Enrollment enrollment) async {
    report();
  }

  @override
  Future<void> dispose() => reports.close();
}

class FlushReportingSensingService extends CountingSensingService
    implements SensingFlushService {
  bool usageAllowed = true;
  bool flushed = false;
  @override
  Future<Map<PermissionKind, PermissionState>> permissionStates() async => {
    for (final permission in PermissionKind.values)
      permission: PermissionState.allowed,
    PermissionKind.usageAccess: usageAllowed
        ? PermissionState.allowed
        : PermissionState.needsSetup,
  };
  @override
  Future<void> flush() async {
    flushed = true;
  }
}

class ArchiveOrderingSensingService extends CountingSensingService {
  ArchiveOrderingSensingService(Completer<void> pending)
    : super(startCompleter: pending);
  bool stopped = false;
  @override
  Future<void> stop() async {
    stopped = true;
  }
}

class DelayedPermissionSensingService extends CountingSensingService {
  Completer<void>? gate;
  bool disposed = false;
  int permissionCalls = 0;
  @override
  Future<Map<PermissionKind, PermissionState>> permissionStates() async {
    permissionCalls++;
    await gate?.future;
    return super.permissionStates();
  }

  @override
  Future<void> dispose() async {
    disposed = true;
    await super.dispose();
  }
}

class RetryDiagnosticRepository implements StudyRepository {
  RetryDiagnosticRepository(this.delegate);
  final StudyRepository delegate;
  bool rejected = false;
  @override
  Future<void> append(StudyEvent event) async {
    if (!rejected && event.type == EventType.collectionHealth) {
      rejected = true;
      throw StateError('temporary database failure');
    }
    await delegate.append(event);
  }

  @override
  Future<void> initialize() => delegate.initialize();
  @override
  Future<void> saveEnrollment(
    Enrollment enrollment,
    StudyProtocolConfig protocol,
  ) => delegate.saveEnrollment(enrollment, protocol);
  @override
  Future<Enrollment?> loadEnrollment() => delegate.loadEnrollment();
  @override
  Future<StudyProtocolConfig?> loadProtocol() => delegate.loadProtocol();
  @override
  Future<List<StudyEvent>> events({EventType? type}) =>
      delegate.events(type: type);
  @override
  Future<RepositorySnapshot> snapshot() => delegate.snapshot();
  @override
  Future<String> archiveAndReset() => delegate.archiveAndReset();
  @override
  Future<void> close() => delegate.close();
}

class RevocablePermissionSensingService extends CountingSensingService {
  bool failPermissions = false, activityAllowed = true;
  int stopCalls = 0;
  @override
  Future<Map<PermissionKind, PermissionState>> permissionStates() async {
    if (failPermissions) throw StateError('private plugin exception');
    return {
      ...await super.permissionStates(),
      PermissionKind.physicalActivity: activityAllowed
          ? PermissionState.allowed
          : PermissionState.needsSetup,
    };
  }

  @override
  Future<void> stop() async {
    stopCalls++;
  }
}

class DelayedArchiveRepository extends RetryDiagnosticRepository {
  DelayedArchiveRepository(super.delegate) {
    rejected = true;
  }
  final entered = Completer<void>(), release = Completer<void>();
  bool closed = false;
  @override
  Future<String> archiveAndReset() async {
    entered.complete();
    await release.future;
    return super.archiveAndReset();
  }

  @override
  Future<void> close() async {
    closed = true;
    await super.close();
  }
}

class StoppedDiagnosticGateRepository extends RetryDiagnosticRepository {
  StoppedDiagnosticGateRepository(super.delegate) {
    rejected = true;
  }
  final entered = Completer<void>(), release = Completer<void>();
  @override
  Future<void> append(StudyEvent event) async {
    if (event.type == EventType.collectionHealth &&
        event.payload['status'] == 'diagnostic' &&
        event.payload['state'] == 'stopped' &&
        !entered.isCompleted) {
      entered.complete();
      await release.future;
    }
    await super.append(event);
  }
}

class StoppedHealthSensingService extends CountingSensingService {
  final reports = StreamController<CollectionHealth>.broadcast(sync: true);
  @override
  Stream<CollectionHealth> get health => reports.stream;
  @override
  Future<void> stop() async {
    reports.add(const CollectionHealth(state: CollectionHealthState.stopped));
  }

  @override
  Future<void> dispose() => reports.close();
}
