import 'package:flutter/foundation.dart';
import 'package:logger/logger.dart';

class AppLogger {
  static final Logger _logger = Logger(
    // ProductionFilter honours `level` in every build mode. Without it the
    // package default (DevelopmentFilter) drops EVERY record outside debug
    // mode, so release APKs logged nothing, not even warnings.
    filter: ProductionFilter(),
    // Debug/info only in debug builds, warnings+errors always
    level: kDebugMode ? Level.debug : Level.warning,
    printer: PrettyPrinter(
      methodCount: 0,
      errorMethodCount: 5,
      lineLength: 80,
      colors: true,
      printEmojis: false,
      dateTimeFormat: DateTimeFormat.none,
    ),
  );

  static void i(String tag, String message) {
    _logger.i('[$tag] $message');
  }

  static void d(String tag, String message) {
    _logger.d('[$tag] $message');
  }

  static void w(String tag, String message) {
    _logger.w('[$tag] $message');
  }

  static void e(String tag, String message, [Object? error, StackTrace? stackTrace]) {
    _logger.e('[$tag] $message', error: error, stackTrace: stackTrace);
  }
}
