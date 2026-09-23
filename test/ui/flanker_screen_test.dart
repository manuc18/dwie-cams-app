import 'package:dwie_cams_app/study/flanker.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('standard Flanker timing is three minutes with ten practice trials', () {
    expect(FlankerProtocol.standard.practiceTrials, 10);
    expect(FlankerProtocol.standard.scoredDuration, const Duration(minutes: 3));
    expect(
      FlankerProtocol.standard.responseDeadline,
      const Duration(milliseconds: 1500),
    );
  });
}
