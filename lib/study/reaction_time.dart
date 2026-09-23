abstract interface class MonotonicClock {
  Duration get elapsed;
}

final class SystemMonotonicClock implements MonotonicClock {
  SystemMonotonicClock() {
    _watch.start();
  }
  final Stopwatch _watch = Stopwatch();
  @override
  Duration get elapsed => _watch.elapsed;
}
