import 'ema_instrument.dart';

enum CbiSDomain { personal, study, colleagues, teachers }

final class CbiSQuestion {
  const CbiSQuestion({
    required this.number,
    required this.prompt,
    required this.domain,
    this.reverseKeyed = false,
  });
  final int number;
  final String prompt;
  final CbiSDomain domain;
  final bool reverseKeyed;
  String get id => 'cbi_s_${number.toString().padLeft(2, '0')}';
}

abstract final class CbiSInstrument {
  static const instrumentVersion = 'cbi-s-supplied-en-25-v1';
  static const scale = ResponseScale(<ResponseOption>[
    ResponseOption(1, 'Never'),
    ResponseOption(2, 'Rarely'),
    ResponseOption(3, 'Sometimes'),
    ResponseOption(4, 'Frequently'),
    ResponseOption(5, 'Always'),
  ]);
  static const _prompts = <String>[
    'How often do you feel tired?',
    'How often are you physically exhausted?',
    'How often are you emotionally exhausted?',
    'How often do you think: “I can’t take it anymore”?',
    'How often do you feel worn out?',
    'How often do you feel weak and susceptible to illness?',
    'Do you feel worn out at the end of the working day?',
    'Are you exhausted in the morning at the thought of another day at work?',
    'Do you feel that every working hour is tiring for you?',
    'Do you have enough energy for family and friends during leisure time?',
    'Is your studies emotionally exhausting?',
    'Does your studies frustrate you?',
    'Do you feel burn out because of your studies?',
    'Do you find it hard to work with colleagues?',
    'Does it drain your energy to work with colleagues?',
    'Do you find it frustrating to work with colleagues?',
    'Do you feel that you give more than you get back when you work with colleagues?',
    'Are you tired of working with colleagues?',
    'Do you sometimes wonder how long you will be able to continue working with colleagues?',
    'Do you find it hard to work with teachers?',
    'Does it drain your energy to work with teachers?',
    'Do you find it frustrating to work with teachers?',
    'Do you feel that you give more than you get back when you work with teachers?',
    'Are you tired of working with teachers?',
    'Do you sometimes wonder how long you will be able to continue working with teachers?',
  ];
  static final List<CbiSQuestion> questions = List<CbiSQuestion>.unmodifiable([
    for (var index = 0; index < _prompts.length; index++)
      CbiSQuestion(
        number: index + 1,
        prompt: _prompts[index],
        domain: _domain(index + 1),
        reverseKeyed: index + 1 == 10,
      ),
  ]);
  static CbiSDomain _domain(int item) => switch (item) {
    <= 6 => CbiSDomain.personal,
    <= 13 => CbiSDomain.study,
    <= 19 => CbiSDomain.colleagues,
    _ => CbiSDomain.teachers,
  };
}

final class CbiSResponse {
  CbiSResponse(Map<int, int> responses)
    : responses = Map<int, int>.unmodifiable(responses);
  final Map<int, int> responses;
}
