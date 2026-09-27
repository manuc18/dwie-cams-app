import 'package:dwie_cams_app/study/flanker.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('standard Flanker uses ten practice and fifty scored trials', () {
    expect(FlankerProtocol.standard.practiceTrials, 10);
    expect(FlankerProtocol.standard.scoredTrialCount, 50);
    expect(FlankerProtocol.standard.scoredDuration, const Duration(minutes: 3));
    expect(
      FlankerProtocol.standard.responseDeadline,
      const Duration(milliseconds: 2000),
    );
  });
}
