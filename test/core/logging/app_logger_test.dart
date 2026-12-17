import 'package:attendance_tracker/core/logging/app_logger.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late DebugPrintCallback originalDebugPrint;
  late List<String?> lines;

  setUp(() {
    originalDebugPrint = debugPrint;
    lines = [];
    debugPrint = (String? message, {int? wrapWidth}) {
      lines.add(message);
    };
  });

  tearDown(() {
    debugPrint = originalDebugPrint;
  });

  test('logs info, warning and error messages with the tag in debug builds',
      () {
    final log = AppLogger('Test');

    log.info('started');
    log.warning('careful', StateError('oops'));
    log.error('boom', StateError('bad'));

    expect(lines, [
      '[Test] started',
      '[Test] WARN: careful (Bad state: oops)',
      '[Test] ERROR: boom (Bad state: bad)',
    ]);
  });

  test('warning without an error omits the error suffix', () {
    AppLogger('Test').warning('plain');

    expect(lines, ['[Test] WARN: plain']);
  });
}
