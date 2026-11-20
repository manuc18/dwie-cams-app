import 'dart:convert';
import 'dart:io';

import '../storage/study_repository.dart';
import '../study/study_models.dart';
import 'pairing_store.dart';

Map<String, Object?>? projectTaskResult(StudyEvent event) {
  final payload = event.payload;
  final day = event.studyDay + 8;
  if (day < 1 ||
      day > 15 ||
      !RegExp(r'^\d{1,3}\.\d{1,3}$').hasMatch(event.protocolVersion)) {
    return null;
  }
  final (
    task,
    period,
    versionKey,
    version,
    source,
    fields,
  ) = switch (event.type) {
    EventType.pvtCompleted => (
      'pvt',
      payload['period'],
      'summary_version',
      'pvt-summary-v1',
      payload['summary'],
      ['valid_response_count', 'median_response_ms', 'lapse_count'],
    ),
    EventType.flankerCompleted => (
      'flanker',
      payload['period'],
      'summary_version',
      'flanker-summary-v2',
      payload['summary'],
      ['overall_accuracy', 'overall_median_ms'],
    ),
    EventType.cbiSSubmitted => (
      'cbi_s',
      payload['period'],
      'scoring_version',
      'cbi-s-scoring-v1',
      payload['scores'],
      ['primary_refined_total', 'exploratory_full_total'],
    ),
    EventType.pss10Submitted => (
      'pss10',
      'lab',
      'scoring_version',
      'pss-10-sum-v1',
      payload,
      ['total_score'],
    ),
    EventType.vasFSubmitted => (
      switch (payload['assessment_phase']) {
        'preExperiment' => 'vas_f_pre',
        'postExperiment' => 'vas_f_post',
        _ => '',
      },
      'lab',
      'scoring_version',
      'vas-f-subscale-mean-v1',
      payload,
      ['fatigue_score', 'energy_score'],
    ),
    _ => ('', '', '', '', null, <String>[]),
  };
  if (task.isEmpty ||
      !const {'morning', 'evening', 'lab'}.contains(period) ||
      payload[versionKey] != version ||
      source is! Map) {
    return null;
  }
  final scores = <String, num?>{};
  for (final field in fields) {
    final value = source[field];
    if (value is! num || !value.isFinite) return null;
    scores[field] = value;
  }
  if (task == 'pvt' && scores['valid_response_count'] == 0) {
    scores['median_response_ms'] = null;
  }
  if (task == 'flanker' && scores['overall_median_ms'] == 0) {
    scores['overall_median_ms'] = null;
  }
  return {
    'event_id': event.id,
    'study_day': day,
    'period': period,
    'task': task,
    'completed_at': event.sourceTime.utcTimestamp.toIso8601String(),
    'protocol_version': event.protocolVersion,
    'scoring_version': version,
    'scores': scores,
  };
}

enum TaskResultSyncState { unavailable, noResults, received, waiting }

Future<TaskResultSyncState> syncTaskResults({
  required StudyRepository repository,
  required PairingState pairing,
}) async {
  final endpoint = pairing.endpoint;
  final base = endpoint.path.replaceFirst(RegExp(r'/$'), '');
  final uri = endpoint.replace(
    path: '$base/v1/deployments/${pairing.deploymentId}/task-results',
  );
  final http = HttpClient()..connectionTimeout = const Duration(seconds: 10);

  Future<Set<String>?> request(String method, [Object? body]) async {
    final req = await http.openUrl(method, uri);
    req.followRedirects = false;
    req.headers.set(HttpHeaders.authorizationHeader, 'Bearer ${pairing.token}');
    if (body != null) {
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(body));
    }
    final response = await req.close();
    if (response.statusCode == 404 && method == 'GET') return null;
    if (response.statusCode != 200) {
      throw const FormatException('Task result request failed');
    }
    final bytes = <int>[];
    await for (final chunk in response) {
      bytes.addAll(chunk);
      if (bytes.length > 24 * 1024) {
        throw const FormatException('Task result response too large');
      }
    }
    final data = jsonDecode(utf8.decode(bytes));
    if (data is! Map || data['acknowledged'] is! List) {
      throw const FormatException('Missing receipt');
    }
    return (data['acknowledged'] as List).cast<String>().toSet();
  }

  try {
    return await (() async {
      final known = await request('GET');
      if (known == null) return TaskResultSyncState.unavailable;
      final events = await loadStudyEvents(repository);
      final results = [
        for (final event in events)
          if (event.deploymentId == pairing.deploymentId &&
              !known.contains(event.id))
            ?projectTaskResult(event),
      ];
      for (var offset = 0; offset < results.length; offset += 30) {
        final rows = results.skip(offset).take(30).toList();
        final receipt = await request('PUT', {'version': 1, 'results': rows});
        if (receipt == null ||
            !receipt.containsAll(
              rows.map((row) => row['event_id'] as String),
            )) {
          return TaskResultSyncState.waiting;
        }
      }
      return known.isEmpty && results.isEmpty
          ? TaskResultSyncState.noResults
          : TaskResultSyncState.received;
    })().timeout(const Duration(seconds: 45));
  } on Object {
    return TaskResultSyncState.waiting;
  } finally {
    http.close(force: true);
  }
}
