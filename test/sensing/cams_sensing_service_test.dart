import 'dart:async';
import 'dart:io';
import 'package:dwie_cams_app/storage/reset_file_lease.dart';
import 'package:carp_core/carp_core.dart' as core;
import 'package:carp_mobile_sensing/carp_mobile_sensing.dart' as cams;
import 'package:dwie_cams_app/sensing/cams_sensing_service.dart';
import 'package:dwie_cams_app/sensing/android_study_bridge.dart';
import 'package:dwie_cams_app/sensing/sensing_service.dart';
import 'package:dwie_cams_app/storage/study_repository.dart';
import 'package:dwie_cams_app/study/study_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late DateTime clock;
  late Enrollment enrollment;
  late MemoryStudyRepository memory;
  late FakeRuntime runtime;
  var id = 0;
  setUp(() async {
    clock = DateTime(2026, 12, 1, 9);
    enrollment = Enrollment(
      participantId: 'DWIE-P999',
      labDate: DateTime(2026, 12, 8),
      protocolVersion: '1.4',
      deploymentId: 'a',
      enrolledAt: clock.toUtc(),
    );
    memory = MemoryStudyRepository();
    await memory.saveEnrollment(enrollment, const StudyProtocolConfig.phase1());
    runtime = FakeRuntime();
    id = 0;
  });
  CamsSensingService make({StudyRepository? repository, String? leasePath}) =>
      CamsSensingService(
        repository: repository ?? memory,
        androidBridge: AndroidStudyBridge(),
        appVersion: 'test',
        sensingLeasePath: leasePath,
        newId: () => 'sample-${id++}',
        runtime: runtime,
        now: () => clock,
        usageReader:
            ({required start, required end, required consentStart}) async => {
              'segments': [],
              'unknown_ms': end.difference(start).inMilliseconds,
              'coverage_state': 'partial',
            },
      );
  core.Measurement sample() => core.Measurement.fromData(
    cams.BatteryState(80, 'charging'),
    clock.microsecondsSinceEpoch,
  );
  test(
    'stop drains accepted writes and old study cannot leak into a new enrollment',
    () async {
      final delayed = DelayedRepository(memory);
      final service = make(repository: delayed);
      await service.start(enrollment);
      runtime.streams['a']!.add(sample());
      await Future<void>.delayed(Duration.zero);
      var stopped = false;
      final stop = service.stop().then((_) {
        stopped = true;
      });
      await Future<void>.delayed(Duration.zero);
      expect(stopped, isFalse);
      delayed.pending.complete();
      await stop;
      expect((await memory.events(type: EventType.battery)), hasLength(1));
      expect(runtime.background, isFalse);
      final next = Enrollment(
        participantId: 'DWIE-P998',
        labDate: enrollment.labDate,
        protocolVersion: '1.4',
        deploymentId: 'b',
        enrolledAt: clock.toUtc(),
      );
      await service.start(next);
      runtime.streams['a']!.add(sample());
      runtime.streams['b']!.add(sample());
      await service.flush();
      final rows = await memory.events(type: EventType.battery);
      expect(rows, hasLength(2));
      expect(rows.last.deploymentId, 'b');
      expect(runtime.active, 'b');
      await service.dispose();
    },
  );
  test('background enable failure cannot report collecting', () async {
    runtime.allowBackground = false;
    final service = make();
    final health = <CollectionHealth>[];
    final sub = service.health.listen(health.add);
    await expectLater(service.start(enrollment), throwsStateError);
    expect(
      health.any((h) => h.state == CollectionHealthState.collecting),
      isFalse,
    );
    expect(runtime.background, isFalse);
    await service.dispose();
    await sub.cancel();
  });
  test(
    'resume targets existing study and keeps last saved sample timestamp',
    () async {
      final service = make();
      final health = <CollectionHealth>[];
      final sub = service.health.listen(health.add);
      await service.start(enrollment);
      runtime.streams['a']!.add(sample());
      await service.flush();
      final stamp = clock.toUtc();
      await service.start(enrollment);
      expect(runtime.openCalls, 1);
      expect(health.last.lastSampleAt, stamp);
      await service.dispose();
      await sub.cancel();
    },
  );
  test(
    'resume drains healthy native backlog before stale restart decision',
    () async {
      final service = make();
      await service.start(enrollment);
      clock = clock.add(const Duration(minutes: 40));
      runtime.nativeRecords.add({
        'sequence': 1,
        'timestamp_ms': clock.toUtc().millisecondsSinceEpoch,
        'offset_minutes': 0,
        'kind': 'screen',
        'payload': {'state': 'off', 'sample_kind': 'state_snapshot'},
      });
      await service.start(enrollment);
      expect(runtime.openCalls, 1);
      expect(runtime.nativeStopCalls, 0);
      expect(await memory.events(type: EventType.screen), hasLength(1));
      await service.dispose();
    },
  );
  test('out-of-window and pre-consent measurements are excluded', () async {
    final service = make();
    await service.start(enrollment);
    runtime.streams['a']!.add(
      core.Measurement.fromData(
        cams.BatteryState(80, 'charging'),
        clock.subtract(const Duration(seconds: 1)).microsecondsSinceEpoch,
      ),
    );
    runtime.streams['a']!.add(
      core.Measurement.fromData(
        cams.BatteryState(80, 'charging'),
        DateTime(2026, 12, 16).microsecondsSinceEpoch,
      ),
    );
    await service.flush();
    expect(await memory.events(type: EventType.battery), isEmpty);
    await service.dispose();
  });
  test(
    'stream failures and malformed measurements leave safe durable diagnostics',
    () async {
      final service = make();
      await service.start(enrollment);
      runtime.streams['a']!.addError(StateError('private raw package'));
      runtime.streams['a']!.add(
        core.Measurement.fromData(
          cams.StepEvent(steps: -10),
          clock.microsecondsSinceEpoch,
        ),
      );
      await service.flush();
      final rows = await memory.events(type: EventType.collectionHealth);
      expect(
        rows.any((e) => e.payload['code'] == 'sensor_stream_error'),
        isTrue,
      );
      expect(
        rows.any((e) => e.payload['code'] == 'malformed_measurement'),
        isTrue,
      );
      expect(rows.toString(), isNot(contains('private raw package')));
      await service.dispose();
    },
  );
  test(
    'cleanup failure still stops background and next start reopens its stream',
    () async {
      final service = make();
      await service.start(enrollment);
      runtime.failRemove = true;
      await expectLater(service.stop(), throwsStateError);
      expect(runtime.background, isFalse);
      runtime.failRemove = false;
      await service.start(enrollment);
      expect(runtime.openCalls, 2);
      runtime.streams['a']!.add(sample());
      await service.flush();
      expect(await memory.events(type: EventType.battery), hasLength(1));
      await service.dispose();
    },
  );
  test(
    'retry after missing the first sample recreates the study and awaits real data',
    () async {
      final service = make();
      final health = <CollectionHealth>[];
      final sub = service.health.listen(health.add);
      await service.start(enrollment);
      clock = clock.add(const Duration(minutes: 3));
      await service.start(enrollment);
      expect(runtime.openCalls, 2);
      expect(health.last.state, CollectionHealthState.notStarted);
      expect(health.last.code, 'awaiting_sample');
      await service.dispose();
      await sub.cancel();
    },
  );
  test(
    'retry reopens a stalled deployment instead of reporting its old sample as current',
    () async {
      final service = make();
      await service.start(enrollment);
      runtime.streams['a']!.add(sample());
      await service.flush();
      clock = clock.add(const Duration(minutes: 31));
      await service.start(enrollment);
      expect(runtime.openCalls, 2);
      expect(await memory.events(type: EventType.battery), hasLength(1));
      runtime.streams['a']!.add(sample());
      await service.flush();
      expect(await memory.events(type: EventType.battery), hasLength(2));
      await service.dispose();
    },
  );
  test(
    'collection and recovery remain bounded to all fifteen study days',
    () async {
      final service = make();
      for (var day = 0; day < 15; day++) {
        clock = DateTime(2026, 12, 1 + day, 9);
        await service.start(enrollment);
        runtime.streams['a']!.add(sample());
        await service.flush();
      }
      final rows = await memory.events(type: EventType.battery);
      expect(rows, hasLength(15));
      expect(
        rows.every((e) => e.deploymentId == enrollment.deploymentId),
        isTrue,
      );
      clock = DateTime(2026, 12, 16);
      await service.start(enrollment);
      expect(runtime.background, isFalse);
      runtime.streams['a']!.add(sample());
      await service.flush();
      expect(await memory.events(type: EventType.battery), hasLength(15));
      await service.dispose();
    },
  );
  test(
    'active sensing lease excludes headless completion until accepted writes drain',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'dwie-sensing-lease-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final leasePath = '${directory.path}/active.lock';
      final delayed = DelayedRepository(memory);
      final service = make(repository: delayed, leasePath: leasePath);
      await service.start(enrollment);
      expect(() => ResetFileLease.acquire(leasePath), throwsStateError);
      runtime.streams['a']!.add(sample());
      await Future<void>.delayed(Duration.zero);
      final stopping = service.stop();
      await Future<void>.delayed(Duration.zero);
      expect(() => ResetFileLease.acquire(leasePath), throwsStateError);
      delayed.pending.complete();
      await stopping;
      final lease = ResetFileLease.acquire(leasePath);
      lease.close();
      await service.dispose();
    },
  );
  test(
    'background expiry stops collection without another app resume',
    () async {
      clock = DateTime(2026, 12, 15, 23, 59, 59);
      final service = make();
      await service.start(enrollment);
      final disabled = Completer<void>();
      runtime.onDisabled = disabled;
      clock = DateTime(2026, 12, 16, 0, 0, 1);
      await disabled.future.timeout(const Duration(seconds: 5));
      await service.flush();
      expect(runtime.background, isFalse);
      await service.dispose();
    },
  );
}

class FakeRuntime implements CamsRuntime {
  @override
  Future<void> startMonitor(String id, DateTime start, DateTime end) async {}
  final nativeRecords = <Object>[];
  int nativeStopCalls = 0;
  @override
  Future<Map<String, Object?>> readMonitor() async => {
    'run_id': 'test',
    'events': List<Object>.of(nativeRecords),
    'screen_listener_registered': true,
    'step_sensor_available': true,
    'step_listener_registered': true,
    'step_reading_observed': true,
  };
  @override
  Future<void> acknowledgeMonitor(String run, int sequence) async {
    nativeRecords.clear();
  }

  @override
  Future<void> stopMonitor() async {
    nativeStopCalls++;
  }

  final streams = <String, StreamController<core.Measurement>>{};
  String? active;
  bool background = false, allowBackground = true, failRemove = false;
  int openCalls = 0;
  Completer<void>? onDisabled;
  @override
  Future<void> configure() async {}
  @override
  Future<bool> enableBackground() async {
    background = allowBackground;
    return background;
  }

  @override
  Future<void> disableBackground() async {
    background = false;
    if (onDisabled != null && !onDisabled!.isCompleted) onDisabled!.complete();
  }

  @override
  Future<Stream<core.Measurement>> openStudy(Enrollment e) async {
    openCalls++;
    active = e.deploymentId;
    return (streams[e.deploymentId] ??=
            StreamController<core.Measurement>.broadcast(sync: true))
        .stream;
  }

  @override
  Future<void> deploy() async {}
  @override
  void resume() {}
  @override
  void pause() {}
  @override
  Future<void> removeStudies() async {
    if (failRemove) throw StateError('test removal failure');
    active = null;
  }
}

class DelayedRepository implements StudyRepository, SensingBatchRepository {
  DelayedRepository(this.delegate);
  final MemoryStudyRepository delegate;
  final pending = Completer<void>();
  @override
  Future<void> append(StudyEvent e) async {
    if (e.type == EventType.battery) await pending.future;
    await delegate.append(e);
  }

  @override
  Future<void> appendSensingBatch(List<StudyEvent> e) =>
      delegate.appendSensingBatch(e);
  @override
  Future<void> initialize() => delegate.initialize();
  @override
  Future<void> saveEnrollment(Enrollment e, StudyProtocolConfig p) =>
      delegate.saveEnrollment(e, p);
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
