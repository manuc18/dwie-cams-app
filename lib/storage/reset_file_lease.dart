import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

/// Nonblocking reset ownership for the Android app and macOS host tests.
///
/// Unlike Dart File.lock's process-scoped POSIX locks, flock belongs to the
/// open file description and excludes independent handles in the same process.
/// Keep the sidecar inode permanently: unlinking it would split ownership.
final class ResetFileLease {
  ResetFileLease._(this._stream);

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
  static final _close = _libc
      .lookupFunction<
        Int32 Function(Pointer<Void>),
        int Function(Pointer<Void>)
      >('fclose');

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
    return ResetFileLease._(stream);
  }

  /// Called in reset's finally block. OS process exit also releases ownership.
  void close() {
    final stream = _stream;
    _stream = null;
    if (stream != null) _close(stream);
  }
}
