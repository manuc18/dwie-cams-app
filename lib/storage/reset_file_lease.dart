import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

/// Nonblocking reset ownership for the Android app and macOS host tests.
///
/// Unlike Dart File.lock's process-scoped POSIX locks, flock belongs to the
/// open file description and excludes independent handles in the same process.
/// Keep the sidecar inode permanently: unlinking it would split ownership.
final class ResetFileLease implements Finalizable {
  ResetFileLease._(Pointer<Void> stream) : _stream = stream {
    _finalizer.attach(this, stream, detach: this);
  }

  static final _libc = DynamicLibrary.process();
  static final _open = _libc
      .lookupFunction<
        Pointer<Void> Function(Pointer<Utf8>, Pointer<Utf8>),
        Pointer<Void> Function(Pointer<Utf8>, Pointer<Utf8>)
      >('fopen');
  static final _descriptor = _libc
      .lookupFunction<
        Int32 Function(Pointer<Void>),
        int Function(Pointer<Void>)
      >('fileno');
  static final _lock = _libc
      .lookupFunction<Int32 Function(Int32, Int32), int Function(int, int)>(
        'flock',
      );
  static final _closeAddress = _libc
      .lookup<NativeFunction<Int32 Function(Pointer<Void>)>>('fclose');
  static final _close = _closeAddress.asFunction<int Function(Pointer<Void>)>();
  // On the bounded Android/macOS C ABIs the FILE* argument is identical;
  // finalization simply ignores fclose's integer return value. This is a native
  // libc address, not a Dart trampoline, so it is valid during group shutdown.
  static final _finalizer = NativeFinalizer(_closeAddress.cast());

  Pointer<Void>? _stream;

  static ResetFileLease acquire(String sidecarPath) {
    if (!Platform.isAndroid && !Platform.isMacOS) {
      throw UnsupportedError('Reset ownership is supported on Android/macOS.');
    }
    final name = sidecarPath.toNativeUtf8();
    final mode = 'a+'.toNativeUtf8();
    late Pointer<Void> stream;
    try {
      stream = _open(name, mode);
    } finally {
      malloc.free(name);
      malloc.free(mode);
    }
    if (stream == nullptr) {
      throw FileSystemException(
        'Cannot open reset ownership file.',
        sidecarPath,
      );
    }
    // LOCK_EX | LOCK_NB have these values on Android/Linux and Darwin.
    if (_lock(_descriptor(stream), 2 | 4) != 0) {
      _close(stream);
      throw StateError(
        'Reset ownership is unavailable; retry after the active reset.',
      );
    }
    try {
      return ResetFileLease._(stream);
    } on Object {
      _close(stream);
      rethrow;
    }
  }

  /// Timely cleanup; native finalization covers abrupt isolate-group shutdown,
  /// and OS process exit covers termination without VM finalization.
  void close() {
    final stream = _stream;
    if (stream == null) return;
    _stream = null;
    _finalizer.detach(this);
    _close(stream);
  }
}
