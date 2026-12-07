import 'package:flutter/foundation.dart';

/// Installs the app-wide Flutter error reporting hook.
abstract final class AppErrorHandler {
  /// Preserves Flutter's default error presentation and adds centralized
  /// reporting so a production reporter can be connected in a later stage.
  static void install() {
    FlutterError.onError = (details) {
      FlutterError.presentError(details);
      if (kDebugMode) {
        debugPrint('FitTrack Flutter error: ${details.exceptionAsString()}');
      }
    };
  }
}
