import 'package:flutter/foundation.dart';

/// Lightweight logging facade using `debugPrint`.
///
/// Output is limited to debug builds so release device logs never carry
/// attendance data, event titles or raw exception text.
class AppLogger {
  const AppLogger._(this._tag);

  factory AppLogger(String tag) => AppLogger._(tag);

  final String _tag;

  void info(String message) {
    if (!kDebugMode) return;
    debugPrint('[$_tag] $message');
  }

  void warning(String message, [Object? error, StackTrace? stackTrace]) {
    if (!kDebugMode) return;
    debugPrint('[$_tag] WARN: $message${error != null ? ' ($error)' : ''}');
  }

  void error(String message, Object error, [StackTrace? stackTrace]) {
    if (!kDebugMode) return;
    debugPrint('[$_tag] ERROR: $message ($error)');
  }
}
