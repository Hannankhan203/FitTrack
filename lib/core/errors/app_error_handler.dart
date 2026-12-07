import 'package:flutter/foundation.dart';

/// Installs the app-wide Flutter error reporting hook.
abstract final class AppErrorHandler {
  /// Keeps framework errors on Flutter's standard diagnostic path.
  static void install() {
    FlutterError.onError = FlutterError.presentError;
  }
}
