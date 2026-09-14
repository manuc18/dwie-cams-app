import 'study_models.dart';

final class EmaQuestion {
  const EmaQuestion({
    required this.id,
    required this.prompt,
    required this.lowLabel,
    required this.highLabel,
  });

  final String id;
  final String prompt;
  final String lowLabel;
  final String highLabel;
}

final class EmaInstrument {
  const EmaInstrument._(this.questions);

  final List<EmaQuestion> questions;

  static const _standardLow = 'Not at all';
  static const _standardHigh = 'Extremely';

  static const morning = EmaInstrument._(<EmaQuestion>[
    EmaQuestion(
      id: 'mental_fatigue_now',
      prompt: 'How mentally fatigued do you feel right now?',
      lowLabel: _standardLow,
      highLabel: _standardHigh,
    ),
    EmaQuestion(
      id: 'stress_now',
      prompt: 'How stressed do you feel right now?',
      lowLabel: _standardLow,
      highLabel: _standardHigh,
    ),
    EmaQuestion(
      id: 'emotional_drain_now',
      prompt: 'How emotionally drained do you feel right now?',
      lowLabel: _standardLow,
      highLabel: _standardHigh,
    ),
    EmaQuestion(
      id: 'sleep_quality_last_night',
      prompt: 'How well did you sleep last night?',
      lowLabel: 'Very poorly',
      highLabel: 'Very well',
    ),
    EmaQuestion(
      id: 'capability_for_demands_today',
      prompt: 'How capable do you feel of handling today’s demands?',
      lowLabel: 'Not at all capable',
      highLabel: 'Completely capable',
    ),
  ]);

  static const evening = EmaInstrument._(<EmaQuestion>[
    EmaQuestion(
      id: 'mental_demand_day',
      prompt: 'How mentally demanding was your day today?',
      lowLabel: _standardLow,
      highLabel: _standardHigh,
    ),
    EmaQuestion(
      id: 'stress_day',
      prompt: 'How stressed did you feel today?',
      lowLabel: _standardLow,
      highLabel: _standardHigh,
    ),
    EmaQuestion(
      id: 'mental_fatigue_now',
      prompt: 'How mentally fatigued do you feel right now?',
      lowLabel: _standardLow,
      highLabel: _standardHigh,
    ),
    EmaQuestion(
      id: 'emotional_drain_after_activities',
      prompt: 'How emotionally drained do you feel after today’s activities?',
      lowLabel: _standardLow,
      highLabel: _standardHigh,
    ),
    EmaQuestion(
      id: 'detachment_from_work_study',
      prompt:
          'How detached or disconnected did you feel from your work/study today?',
      lowLabel: _standardLow,
      highLabel: _standardHigh,
    ),
  ]);

  static EmaInstrument forPeriod(EmaPeriod period) => switch (period) {
    EmaPeriod.morning => morning,
    EmaPeriod.evening => evening,
  };
}
