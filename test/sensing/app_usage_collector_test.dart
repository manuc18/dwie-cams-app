import 'dart:async';
import 'package:dwie_cams_app/sensing/app_usage_collector.dart';
import 'package:dwie_cams_app/storage/study_repository.dart';
import 'package:dwie_cams_app/study/study_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late MemoryStudyRepository repository;
  late Enrollment enrollment;
  late DateTime clock;
  setUp(() async {
    repository = MemoryStudyRepository();
    clock = DateTime.utc(2026, 12, 1, 9, 15);
    enrollment = Enrollment(
      participantId: 'DWIE-P999',
      labDate: DateTime(2026, 12, 8),
      protocolVersion: '1.4',
      deploymentId: 'test',
      enrolledAt: DateTime.utc(2026, 12, 1, 9),
    );
    await repository.saveEnrollment(
      enrollment,
      const StudyProtocolConfig.phase1(),
    );
  });
  AppUsageCollector make(AppUsageReader reader) => AppUsageCollector(
    repository: repository,
    enrollment: enrollment,
    appVersion: 'test',
    reader: reader,
    start: enrollment.enrolledAt,
    end: DateTime.utc(2026, 12, 16),
    now: () => clock,
  );
  test(
    'precise segments and checkpoint commit without repeating history',
    () async {
      var queries = 0;
      final collector = make(({
        required start,
        required end,
        required consentStart,
      }) async {
        queries++;
        expect(start, DateTime.utc(2026, 12, 1, 9));
        expect(consentStart, enrollment.enrolledAt);
        return {
          'segments': [
            {
              'start_ms': start.millisecondsSinceEpoch,
              'end_ms': start
                  .add(const Duration(minutes: 2))
                  .millisecondsSinceEpoch,
              'category': 'social',
            },
          ],
          'unknown_ms': 0,
          'coverage_state': 'observed',
        };
      });
      await collector.collect();
      await collector.collect();
      final events = await repository.events();
      expect(events.where((e) => e.type == EventType.appUsage), hasLength(1));
      expect(events.first.payload['duration_seconds'], 120);
      expect(
        events.first.payload['category_source'],
        'android_application_info_v1',
      );
      expect(
        events.first.payload['usage_provenance'],
        'android_usage_events_v2',
      );
      expect(events.last.payload['status'], 'app_usage_checkpoint');
      expect(queries, 1);
      clock = clock.add(const Duration(minutes: 15));
      final restored = make(({
        required start,
        required end,
        required consentStart,
      }) async {
        expect(start, DateTime.utc(2026, 12, 1, 9, 15));
        return {'segments': [], 'unknown_ms': 0, 'coverage_state': 'observed'};
      });
      await restored.collect();
      expect(
        (await repository.events()).where((e) => e.type == EventType.appUsage),
        hasLength(1),
      );
    },
  );
  test('empty observed and unknown polls remain distinguishable', () async {
    await make(
      ({required start, required end, required consentStart}) async => {
        'segments': [],
        'unknown_ms': 0,
        'coverage_state': 'observed',
      },
    ).collect();
    expect(
      (await repository.events()).single.payload['coverage_state'],
      'observed',
    );
    clock = clock.add(const Duration(minutes: 15));
    await make(
      ({required start, required end, required consentStart}) async => {
        'segments': [],
        'unknown_ms': 900000,
        'coverage_state': 'partial',
      },
    ).collect();
    expect(
      (await repository.events()).last.payload['coverage_state'],
      'partial',
    );
  });
  test(
    'overlapping native segments are rejected before writing any rows',
    () async {
      final collector = make(
        ({required start, required end, required consentStart}) async => {
          'segments': [
            {
              'start_ms': start.millisecondsSinceEpoch,
              'end_ms': end.millisecondsSinceEpoch,
              'category': 'social',
            },
            {
              'start_ms': start.millisecondsSinceEpoch,
              'end_ms': end.millisecondsSinceEpoch,
              'category': 'other',
            },
          ],
          'unknown_ms': 0,
          'coverage_state': 'observed',
        },
      );
      await expectLater(collector.collect(), throwsFormatException);
      expect(await repository.events(), isEmpty);
    },
  );
  test('parallel polls share one query and flush waits for it', () async {
    final pending = Completer<Map<String, Object?>>();
    var calls = 0;
    final collector = make(({
      required start,
      required end,
      required consentStart,
    }) {
      calls++;
      return pending.future;
    });
    final first = collector.collect();
    final second = collector.collect();
    await Future<void>.delayed(Duration.zero);
    expect(calls, 1);
    var flushed = false;
    final drain = collector.flush().then((_) {
      flushed = true;
    });
    await Future<void>.delayed(Duration.zero);
    expect(flushed, isFalse);
    pending.complete({
      'segments': [],
      'unknown_ms': 0,
      'coverage_state': 'observed',
    });
    await Future.wait([first, second, drain]);
    expect(flushed, isTrue);
  });
  test(
    'subsecond usage is preserved rather than committed as observed zero',
    () async {
      final collector = make(
        ({required start, required end, required consentStart}) async => {
          'segments': [
            {
              'start_ms': start.millisecondsSinceEpoch,
              'end_ms': start.millisecondsSinceEpoch + 600,
              'category': 'social',
            },
            {
              'start_ms': start.millisecondsSinceEpoch + 600,
              'end_ms': start.millisecondsSinceEpoch + 1200,
              'category': 'other',
            },
          ],
          'unknown_ms': 0,
          'coverage_state': 'observed',
        },
      );
      await collector.collect();
      final rows = await repository.events(type: EventType.appUsage);
      expect(rows, hasLength(2));
      expect(rows.map((e) => e.payload['duration_seconds']), [0.6, 0.6]);
    },
  );
  test(
    'study end caps queries and clock rollback cannot repeat a committed window',
    () async {
      clock = DateTime.utc(2026, 12, 17);
      DateTime? lastEnd;
      var calls = 0;
      Future<Map<String, Object?>> reader({
        required DateTime start,
        required DateTime end,
        required DateTime consentStart,
      }) async {
        calls++;
        lastEnd = end;
        return <String, Object?>{
          'segments': [],
          'unknown_ms': 0,
          'coverage_state': 'observed',
        };
      }

      await make(reader).collect();
      expect(lastEnd, DateTime.utc(2026, 12, 16));
      clock = DateTime.utc(2026, 12, 15);
      await make(reader).collect();
      expect(calls, 1);
    },
  );
  test(
    'unequal microsecond boundaries use the same millisecond query budget',
    () async {
      final consent = DateTime.utc(
        2026,
        12,
        1,
        9,
      ).add(const Duration(microseconds: 900));
      clock = DateTime.utc(
        2026,
        12,
        1,
        9,
      ).add(const Duration(microseconds: 21100));
      final collector = AppUsageCollector(
        repository: repository,
        enrollment: enrollment,
        appVersion: 'test',
        start: consent,
        end: DateTime.utc(2026, 12, 16),
        now: () => clock,
        reader: ({required start, required end, required consentStart}) async {
          expect(start.microsecondsSinceEpoch % 1000, 0);
          expect(start.isBefore(consent), isFalse);
          return {
            'segments': [],
            'unknown_ms':
                end.millisecondsSinceEpoch - start.millisecondsSinceEpoch,
            'coverage_state': 'partial',
          };
        },
      );
      await collector.collect();
      expect((await repository.events()).single.payload['unknown_ms'], 20);
    },
  );
  test('no reading outside consent or approved study end', () async {
    clock = enrollment.enrolledAt.subtract(const Duration(seconds: 1));
    var calls = 0;
    final collector = make(({
      required start,
      required end,
      required consentStart,
    }) async {
      calls++;
      return {'segments': [], 'unknown_ms': 0, 'coverage_state': 'observed'};
    });
    await collector.collect();
    expect(calls, 0);
  });
}
