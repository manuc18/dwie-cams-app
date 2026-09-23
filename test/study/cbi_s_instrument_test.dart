import 'package:dwie_cams_app/study/cbi_s_instrument.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('defines the supplied ordered 25-item student instrument', () {
    expect(CbiSInstrument.questions, hasLength(25));
    expect(CbiSInstrument.questions.map((q) => q.id), [
      for (var i = 1; i <= 25; i++) 'cbi_s_${i.toString().padLeft(2, '0')}',
    ]);
    expect(
      CbiSInstrument.questions
          .where((q) => q.reverseKeyed)
          .map((q) => q.number),
      <int>[10],
    );
    expect(CbiSInstrument.scale.options.map((o) => o.label), <String>[
      'Never',
      'Rarely',
      'Sometimes',
      'Frequently',
      'Always',
    ]);
  });
}
