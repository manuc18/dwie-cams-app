import 'package:dwie_cams_app/study/ema_instrument.dart';
import 'package:dwie_cams_app/study/study_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('morning instrument exposes approved questions and score direction', () {
    final questions = EmaInstrument.forPeriod(EmaPeriod.morning).questions;

    expect(questions.map((question) => question.id), <String>[
      'mental_fatigue_now',
      'stress_now',
      'emotional_drain_now',
      'sleep_quality_last_night',
      'capability_for_demands_today',
    ]);
    expect(questions.map((question) => question.prompt), <String>[
      'How mentally fatigued do you feel right now?',
      'How stressed do you feel right now?',
      'How emotionally drained do you feel right now?',
      'How well did you sleep last night?',
      'How capable do you feel of handling today’s demands?',
    ]);
    expect(questions[3].lowLabel, 'Very poorly');
    expect(questions[3].highLabel, 'Very well');
    expect(questions[4].lowLabel, 'Not at all capable');
    expect(questions[4].highLabel, 'Completely capable');
    expect(questions.first.scale.values, <int>[1, 2, 3, 4, 5, 6, 7]);
    expect(EmaInstrument.sleepScale.labelFor(4), 'Neither poorly nor well');
    expect(EmaInstrument.standardScale.labelFor(6), 'Very much');
    expect(EmaInstrument.capabilityScale.labelFor(2), 'Very slightly capable');
    expect(EmaInstrument.capabilityScale.labelFor(7), 'Completely capable');
  });

  test('evening instrument exposes approved questions and score direction', () {
    final questions = EmaInstrument.forPeriod(EmaPeriod.evening).questions;

    expect(questions.map((question) => question.id), <String>[
      'mental_demand_day',
      'stress_day',
      'mental_fatigue_now',
      'emotional_drain_after_activities',
      'detachment_from_work_study',
    ]);
    expect(questions.map((question) => question.prompt), <String>[
      'How mentally demanding was your day today?',
      'How stressed did you feel today?',
      'How mentally fatigued do you feel right now?',
      'How emotionally drained do you feel after today’s activities?',
      'How detached or disconnected did you feel from your work/study today?',
    ]);
    expect(questions.first.lowLabel, 'Not at all');
    expect(questions.first.highLabel, 'Extremely');
    expect(
      questions.every((question) => question.scale.values.length == 7),
      isTrue,
    );
  });
}
