final class PostTaskRatingItem {
  const PostTaskRatingItem({
    required this.number,
    required this.label,
    required this.prompt,
  });

  final int number;
  final String label;
  final String prompt;
}

abstract final class PostTaskRatingInstrument {
  static const instrumentVersion = 'post-task-stress-experience-en-v1';
  static const instructions =
      'Please answer the following questions based on how you felt during the task you have just completed. There are no right or wrong answers.';
  static const anchors = <int, String>{
    0: 'Not at all',
    1: 'Slightly',
    2: 'Moderately',
    3: 'Very',
    4: 'Extremely',
  };
  static const items = <PostTaskRatingItem>[
    PostTaskRatingItem(
      number: 1,
      label: 'Perceived stress',
      prompt: 'How stressed did you feel while performing this task?',
    ),
    PostTaskRatingItem(
      number: 2,
      label: 'Time pressure',
      prompt:
          'How rushed or pressured did you feel to respond within the available time?',
    ),
    PostTaskRatingItem(
      number: 3,
      label: 'Mental demand',
      prompt: 'How mentally demanding did you find the task?',
    ),
    PostTaskRatingItem(
      number: 4,
      label: 'Effort',
      prompt:
          'How much mental effort did you need to put into completing the task?',
    ),
    PostTaskRatingItem(
      number: 5,
      label: 'Frustration',
      prompt:
          'How frustrated, irritated, or discouraged did you feel while performing the task?',
    ),
  ];
}

final class PostTaskRatingResponse {
  PostTaskRatingResponse(Map<int, int> responses)
    : responses = Map<int, int>.unmodifiable(responses) {
    final expected = PostTaskRatingInstrument.items
        .map((item) => item.number)
        .toSet();
    if (responses.keys.toSet().difference(expected).isNotEmpty ||
        expected.difference(responses.keys.toSet()).isNotEmpty ||
        responses.values.any(
          (value) => !PostTaskRatingInstrument.anchors.containsKey(value),
        )) {
      throw ArgumentError.value(responses, 'responses');
    }
  }

  final Map<int, int> responses;

  Map<String, Object?> toJson() => <String, Object?>{
    'instrument_version': PostTaskRatingInstrument.instrumentVersion,
    'task_context': 'firstLabExperiment',
    'responses': <String, int>{
      for (final entry in responses.entries) entry.key.toString(): entry.value,
    },
  };
}
