import 'study_models.dart';

final class ResponseOption {
  const ResponseOption(this.value, this.label);
  final int value;
  final String label;
}

final class ResponseScale {
  const ResponseScale(this.options);
  final List<ResponseOption> options;
  List<int> get values => options.map((option) => option.value).toList();
  String labelFor(int value) =>
      options.singleWhere((option) => option.value == value).label;
}

final class EmaQuestion {
  const EmaQuestion({
    required this.id,
    required this.prompt,
    required this.scale,
  });
  final String id;
  final String prompt;
  final ResponseScale scale;
  String get lowLabel => scale.labelFor(1);
  String get highLabel => scale.labelFor(7);
}

final class EmaInstrument {
  const EmaInstrument._(this.questions);
  final List<EmaQuestion> questions;
  static const standardScale = ResponseScale(<ResponseOption>[
    ResponseOption(1, 'Not at all'),
    ResponseOption(2, 'Very slightly'),
    ResponseOption(3, 'Slightly'),
    ResponseOption(4, 'Moderately'),
    ResponseOption(5, 'Quite a bit'),
    ResponseOption(6, 'Very much'),
    ResponseOption(7, 'Extremely'),
  ]);
  static const sleepScale = ResponseScale(<ResponseOption>[
    ResponseOption(1, 'Very poorly'),
    ResponseOption(2, 'Poorly'),
    ResponseOption(3, 'Somewhat poorly'),
    ResponseOption(4, 'Neither poorly nor well'),
    ResponseOption(5, 'Somewhat well'),
    ResponseOption(6, 'Well'),
    ResponseOption(7, 'Very well'),
  ]);
  static const capabilityScale = ResponseScale(<ResponseOption>[
    ResponseOption(1, 'Not at all capable'),
    ResponseOption(2, 'Very slightly capable'),
    ResponseOption(3, 'Slightly capable'),
    ResponseOption(4, 'Moderately capable'),
    ResponseOption(5, 'Quite capable'),
    ResponseOption(6, 'Very capable'),
    ResponseOption(7, 'Completely capable'),
  ]);
  static const morning = EmaInstrument._(<EmaQuestion>[
    EmaQuestion(
      id: 'mental_fatigue_now',
      prompt: 'How mentally fatigued do you feel right now?',
      scale: standardScale,
    ),
    EmaQuestion(
      id: 'stress_now',
      prompt: 'How stressed do you feel right now?',
      scale: standardScale,
    ),
    EmaQuestion(
      id: 'emotional_drain_now',
      prompt: 'How emotionally drained do you feel right now?',
      scale: standardScale,
    ),
    EmaQuestion(
      id: 'sleep_quality_last_night',
      prompt: 'How well did you sleep last night?',
      scale: sleepScale,
    ),
    EmaQuestion(
      id: 'capability_for_demands_today',
      prompt: 'How capable do you feel of handling today’s demands?',
      scale: capabilityScale,
    ),
  ]);
  static const evening = EmaInstrument._(<EmaQuestion>[
    EmaQuestion(
      id: 'mental_demand_day',
      prompt: 'How mentally demanding was your day today?',
      scale: standardScale,
    ),
    EmaQuestion(
      id: 'stress_day',
      prompt: 'How stressed did you feel today?',
      scale: standardScale,
    ),
    EmaQuestion(
      id: 'mental_fatigue_now',
      prompt: 'How mentally fatigued do you feel right now?',
      scale: standardScale,
    ),
    EmaQuestion(
      id: 'emotional_drain_after_activities',
      prompt: 'How emotionally drained do you feel after today’s activities?',
      scale: standardScale,
    ),
    EmaQuestion(
      id: 'detachment_from_work_study',
      prompt:
          'How detached or disconnected did you feel from your work/study today?',
      scale: standardScale,
    ),
  ]);
  static EmaInstrument forPeriod(EmaPeriod period) =>
      period == EmaPeriod.morning ? morning : evening;
}
