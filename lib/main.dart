import 'package:flutter/widgets.dart';

import 'app/fit_track_app.dart';
import 'core/errors/app_error_handler.dart';

/// Starts FitTrack after installing the application's top-level error hooks.
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  AppErrorHandler.install();
  runApp(const FitTrackApp());
}
