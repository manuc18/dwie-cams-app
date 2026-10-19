import 'dart:async';

import 'package:dwie_cams_app/sensing/sensing_write_drain.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'drain waits for accepted writes and writes arriving while draining',
    () async {
      final drain = SensingWriteDrain();
      final firstGate = Completer<void>();
      final lastGate = Completer<void>();
      final persisted = <String>[];
      final first = drain.track(() async {
        await firstGate.future;
        persisted.add('first sensor batch');
      }());
      var stopped = false;
      final stop = drain.drain().then((_) => stopped = true);
      final last = drain.track(() async {
        await lastGate.future;
        persisted.add('last sensor batch');
      }());
      firstGate.complete();
      await first;
      expect(stopped, isFalse);
      lastGate.complete();
      await stop;
      await last;
      expect(persisted, ['first sensor batch', 'last sensor batch']);
      expect(stopped, isTrue);
    },
  );
}
