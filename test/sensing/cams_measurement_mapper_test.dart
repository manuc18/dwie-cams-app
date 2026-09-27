import 'package:dwie_cams_app/sensing/sensing_service.dart';
import 'package:dwie_cams_app/study/study_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Enrollment enrollment;
  late int nextId;
  late RecordingCategoryLookup categories;
  late CamsMeasurementMapper mapper;

  setUp(() {
    enrollment = Enrollment(
      participantId: 'DWIE-P001',
      labDate: DateTime(2026, 12, 8),
      protocolVersion: '1.0',
      deploymentId: 'deployment-1',
      enrolledAt: DateTime.utc(2026, 12, 1, 3, 30),
    );
    nextId = 1;
    categories = RecordingCategoryLookup(<String, String>{
      'com.example.social': 'social',
    });
    mapper = CamsMeasurementMapper(
      enrollment: enrollment,
      appVersion: '1.0.0',
      appCategoryLookup: categories,
      newId: () => 'event-${nextId++}',
      timestampForMicros: (_) =>
          SourceTimestamp.parse('2026-12-01T08:15:00+05:30'),
    );
  });

  test('maps screen events from an explicit field allow-list', () async {
    final result = await mapper.map(<String, Object?>{
      'sensorStartTime': 1,
      'data': <String, Object?>{
        '__type': 'dk.cachet.carp.screenevent',
        'screenEvent': 'SCREEN_UNLOCKED',
        'deviceName': 'must-not-persist',
      },
    });

    expect(result.ignoredReason, isNull);
    expect(result.events, hasLength(1));
    expect(result.events.single.type, EventType.screen);
    expect(result.events.single.payload, <String, Object?>{
      'state': 'unlocked',
    });
  });

  test(
    'maps battery, step, heartbeat, and connectivity health fields',
    () async {
      final fixtures = <Map<String, Object?>>[
        <String, Object?>{
          'sensorStartTime': 1,
          'data': <String, Object?>{
            '__type': 'dk.cachet.carp.batterystate',
            'batteryLevel': 84,
            'batteryStatus': 'charging',
          },
        },
        <String, Object?>{
          'sensorStartTime': 2,
          'data': <String, Object?>{
            '__type': 'dk.cachet.carp.stepevent',
            'steps': 1234,
          },
        },
        <String, Object?>{
          'sensorStartTime': 3,
          'data': <String, Object?>{
            '__type': 'dk.cachet.carp.heartbeat',
            'deviceType': 'phone',
            'deviceRoleName': 'Primary Phone',
          },
        },
        <String, Object?>{
          'sensorStartTime': 4,
          'data': <String, Object?>{
            '__type': 'dk.cachet.carp.connectivity',
            'connectivityStatus': <Object?>['wifi', 'vpn'],
            'ssid': 'must-not-persist',
            'ip': '192.0.2.1',
          },
        },
      ];

      final mapped = <StudyEvent>[];
      for (final fixture in fixtures) {
        mapped.addAll((await mapper.map(fixture)).events);
      }

      expect(mapped.map((StudyEvent event) => event.type), <EventType>[
        EventType.battery,
        EventType.steps,
        EventType.collectionHealth,
        EventType.connectivity,
      ]);
      expect(mapped[0].payload, <String, Object?>{
        'level_percent': 84,
        'charging_state': 'charging',
      });
      expect(mapped[1].payload, <String, Object?>{'steps_since_reboot': 1234});
      expect(mapped[2].payload, <String, Object?>{'status': 'heartbeat'});
      expect(mapped[3].payload, <String, Object?>{
        'transports': <String>['wifi', 'vpn'],
      });
    },
  );

  test('aggregates app usage by category and drops identity fields', () async {
    final result = await mapper.map(<String, Object?>{
      'sensorStartTime': 1,
      'data': <String, Object?>{
        '__type': 'dk.cachet.carp.appusage',
        'start': '2026-11-30T08:15:00.000Z',
        'end': '2026-12-01T08:15:00.000Z',
        'usage': <String, Object?>{
          'com.example.social': <String, Object?>{
            'name': 'Private app name',
            'packageName': 'com.example.social',
            'usage': 420000000,
            'lastForeground': '2026-12-01T08:10:00.000',
          },
        },
      },
    });

    expect(categories.requestedPackages, <String>['com.example.social']);
    expect(result.events, hasLength(1));
    expect(result.events.single.type, EventType.appUsage);
    expect(result.events.single.payload, <String, Object?>{
      'category': 'social',
      'duration_seconds': 420,
      'interval_start': '2026-11-30T08:15:00.000Z',
      'interval_end': '2026-12-01T08:15:00.000Z',
      'interval_key':
          '${DateTime.parse('2026-11-30T08:15:00.000Z').microsecondsSinceEpoch}:'
          '${DateTime.parse('2026-12-01T08:15:00.000Z').microsecondsSinceEpoch}:'
          'social',
    });
    expect(
      result.events.single.toJson().toString(),
      isNot(contains('example')),
    );
    expect(
      result.events.single.toJson().toString(),
      isNot(contains('Private')),
    );
    expect(
      result.events.single.toJson().toString(),
      isNot(contains('lastForeground')),
    );
  });

  test('ignores malformed and non-positive app usage intervals', () async {
    Future<CamsMappingResult> mapInterval(String start, String end) =>
        mapper.map(<String, Object?>{
          'sensorStartTime': 1,
          'data': <String, Object?>{
            '__type': 'dk.cachet.carp.appusage',
            'start': start,
            'end': end,
            'usage': <String, Object?>{
              'com.example.social': <String, Object?>{
                'packageName': 'com.example.social',
                'usage': 1000000,
              },
            },
          },
        });

    expect(
      (await mapInterval('not-a-time', '2026-12-01T08:15:00.000')).events,
      isEmpty,
    );
    expect(
      (await mapInterval(
        '2026-12-01T08:15:00.000',
        '2026-12-01T08:15:00.000',
      )).events,
      isEmpty,
    );
    expect(
      (await mapInterval(
        '2026-12-01T08:16:00.000',
        '2026-12-01T08:15:00.000',
      )).events,
      isEmpty,
    );
  });

  test(
    'ignores unsupported and malformed measurements without persisting',
    () async {
      final unsupported = await mapper.map(<String, Object?>{
        'sensorStartTime': 1,
        'data': <String, Object?>{
          '__type': 'dk.cachet.carp.wifi',
          'ssid': 'private-network',
          'bssid': '00:00:00:00:00:00',
        },
      });
      final malformed = await mapper.map(<String, Object?>{
        'data': <String, Object?>{'__type': 'dk.cachet.carp.screenevent'},
      });

      expect(unsupported.events, isEmpty);
      expect(unsupported.ignoredReason, 'unsupported_type');
      expect(malformed.events, isEmpty);
      expect(malformed.ignoredReason, 'malformed_measurement');
    },
  );
}

final class RecordingCategoryLookup implements AppCategoryLookup {
  RecordingCategoryLookup(this.categories);

  final Map<String, String> categories;
  final List<String> requestedPackages = <String>[];

  @override
  Future<String> categoryForPackage(String packageName) async {
    requestedPackages.add(packageName);
    return categories[packageName] ?? 'other';
  }
}
