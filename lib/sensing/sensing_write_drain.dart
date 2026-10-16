/// Tracks work already accepted from the sensor stream. Cancelling the stream
/// prevents new callbacks; draining then waits for their asynchronous writes.
final class SensingWriteDrain {
  final Set<Future<void>> _pending = {};

  Future<void> track(Future<void> write) async {
    _pending.add(write);
    try {
      await write;
    } finally {
      _pending.remove(write);
    }
  }

  Future<void> drain() async {
    while (_pending.isNotEmpty) {
      await Future.wait(List<Future<void>>.of(_pending));
    }
  }
}
