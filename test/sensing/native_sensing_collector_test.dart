import 'package:dwie_cams_app/sensing/native_sensing_collector.dart';
import 'package:dwie_cams_app/storage/study_repository.dart';
import 'package:dwie_cams_app/study/study_models.dart';
import 'package:flutter_test/flutter_test.dart';

class Source implements NativeSensingSource {
  final records = <Map<String, Object?>>[];
  bool failAck = false;
  bool supported = true;
  int acknowledgements = 0;
  @override
  Future<void> startMonitor(String id, DateTime start, DateTime end) async {}
  @override
  Future<void> stopMonitor() async {}
  @override
  Future<Map<String, Object?>> readMonitor() async => {
    'run_id': 'run',
    'events': records.take(512).toList(),
    'pending_count': records.length,
    'dropped_events': 0,
    'screen_listener_registered': true,
    'step_sensor_available': supported,
    'step_listener_registered': supported,
    'step_reading_observed': true,
  };
  @override
  Future<void> acknowledgeMonitor(String run, int sequence) async {
    if (failAck) throw StateError('ack failed');
    acknowledgements++;
    records.removeWhere((r) => (r['sequence'] as int) <= sequence);
  }
}

class FailedStore implements StudyRepository, SensingBatchRepository {
  @override
  Future<List<StudyEvent>> events({EventType? type}) async => [];
  @override
  Future<void> appendSensingBatch(List<StudyEvent> events) async =>
      throw StateError('encrypted commit failed');
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late DateTime clock, start;
  late Enrollment enrollment;
  late MemoryStudyRepository repo;
  late Source source;
  late NativeSensingCollector collector;
  setUp(() {
    start = DateTime.utc(2026, 12, 1);
    clock = start.add(const Duration(hours: 1));
    enrollment = Enrollment(
      participantId: 'DWIE-P999',
      labDate: DateTime(2026, 12, 8),
      protocolVersion: '1.4',
      deploymentId: 'test',
      enrolledAt: start,
    );
    repo = MemoryStudyRepository();
    source = Source();
    collector = NativeSensingCollector(
      repository: repo,
      source: source,
      enrollment: enrollment,
      appVersion: '1.3.10',
      start: start,
      end: start.add(const Duration(days: 15)),
      now: () => clock,
    );
  });
  Map<String, Object?> record(
    int seq,
    DateTime at, {
    String kind = 'heartbeat',
  }) => {
    'sequence': seq,
    'timestamp_ms': at.millisecondsSinceEpoch,
    'offset_minutes': 330,
    'kind': kind,
    'payload': kind == 'screen'
        ? {'state': 'off', 'sample_kind': 'state_snapshot'}
        : <String, Object?>{},
  };
  test(
    'actual USER_PRESENT transitions persist as unlocks without snapshot invention',
    () async {
      final unlocked = record(1, start, kind: 'screen');
      unlocked['payload'] = {
        'state': 'unlocked',
        'sample_kind': 'transition',
        'screen_broadcast_provenance': 'android_screen_broadcasts_v2',
      };
      source.records.add(unlocked);
      await collector.begin();
      final events = await repo.events(type: EventType.screen);
      expect(events.single.payload['state'], 'unlocked');
      expect(
        events.single.payload['screen_broadcast_provenance'],
        'android_screen_broadcasts_v2',
      );
    },
  );
  test('failed encrypted commit never acknowledges native queue', () async {
    source.records.add(record(1, start));
    final failed = NativeSensingCollector(
      repository: FailedStore(),
      source: source,
      enrollment: enrollment,
      appVersion: 'test',
      start: start,
      end: start.add(const Duration(days: 15)),
      now: () => clock,
    );
    await expectLater(failed.begin(), throwsStateError);
    expect(source.records, hasLength(1));
    expect(source.acknowledgements, 0);
    expect(failed.healthCode(), 'native_sensing_unavailable');
  });
  test('ack failure replays without duplicate encrypted records', () async {
    source.records.add(record(1, start));
    source.failAck = true;
    await expectLater(collector.begin(), throwsStateError);
    expect(await repo.events(), hasLength(1));
    source.failAck = false;
    await collector.collect();
    expect(await repo.events(), hasLength(1));
    expect(source.records, isEmpty);
    final event = (await repo.events()).single;
    expect(event.sourceTime.sourceOffsetMinutes, 330);
    expect(event.payload['native_sequence'], 1);
    expect(event.sourceTime.utcTimestamp, start);
  });
  test(
    'invalid second record rejects whole batch without acknowledgment',
    () async {
      source.records.addAll([
        record(1, start),
        record(2, start.subtract(const Duration(seconds: 1))),
      ]);
      await expectLater(collector.begin(), throwsStateError);
      expect(await repo.events(), isEmpty);
      expect(source.acknowledgements, 0);
    },
  );
  test('fresh screen samples cannot mask a stale heartbeat', () async {
    source.records.add(record(1, clock));
    await collector.begin();
    clock = clock.add(const Duration(minutes: 11));
    source.records.add(record(2, clock, kind: 'screen'));
    await collector.collect();
    expect(collector.healthCode(), 'native_heartbeat_stale');
  });
  test('unsupported step sensor is explicit', () async {
    source.supported = false;
    await collector.begin();
    expect(collector.healthCode(), 'step_sensor_unsupported');
  });
  test(
    '15 days of delayed heartbeats drain across batches within consent',
    () async {
      clock = start.add(const Duration(days: 15));
      for (var i = 0; i < 15 * 24 * 12; i++) {
        source.records.add(record(i + 1, start.add(Duration(minutes: i * 5))));
      }
      await collector.begin();
      expect(await repo.events(), hasLength(4320));
      expect(source.acknowledgements, 9);
      expect(source.records, isEmpty);
      source.records.add(record(4321, clock));
      await expectLater(collector.collect(), throwsStateError);
      expect(await repo.events(), hasLength(4320));
    },
  );
}
