import 'package:dwie_cams_app/study/study_models.dart';
import 'package:dwie_cams_app/sync/task_result_sync.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('projects stored scores without including responses or trials', () {
    final event = StudyEvent(
      id: '4fbb6d6e-fc26-4891-9b04-e1a91a6314c1',
      participantId: 'DWIE-P902',
      deploymentId: 'synthetic',
      studyDay: -7,
      phase: StudyPhase.baseline,
      type: EventType.pvtCompleted,
      sourceTime: SourceTimestamp.parse('2026-12-01T07:30:00+05:30'),
      protocolVersion: '1.5',
      appVersion: '1.3.15',
      schemaVersion: 4,
      payload: const {
        'period': 'morning',
        'summary_version': 'pvt-summary-v1',
        'summary': {
          'valid_response_count': 0,
          'median_response_ms': 0,
          'lapse_count': 0,
        },
        'trials': [],
      },
    );
    expect(projectTaskResult(event), {
      'event_id': event.id,
      'study_day': 1,
      'period': 'morning',
      'task': 'pvt',
      'completed_at': '2026-12-01T02:00:00.000Z',
      'protocol_version': '1.5',
      'scoring_version': 'pvt-summary-v1',
      'scores': {
        'valid_response_count': 0,
        'median_response_ms': null,
        'lapse_count': 0,
      },
    });
  });
}
