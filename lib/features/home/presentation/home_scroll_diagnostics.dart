import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Opt-in, development-only scroll diagnostics for Chrome reproduction.
///
/// Enable with `--dart-define=FITTRACK_HOME_SCROLL_DIAGNOSTICS=true` in a
/// debug build. Output contains scroll metrics and anonymous in-process
/// identity hashes only; it never receives dashboard or profile data.
class HomeScrollDiagnostics {
  static const bool _requested = bool.fromEnvironment(
    'FITTRACK_HOME_SCROLL_DIAGNOSTICS',
    defaultValue: false,
  );

  static bool get enabled => kDebugMode && _requested;

  String? _lastApplicationEvent;
  double? _lastSampledPixels;
  double? _lastMinExtent;
  double? _lastMaxExtent;
  double? _lastViewport;
  int? _lastPositionId;
  DateTime? _lastScrollSampleAt;

  void event(
    String name,
    ScrollController controller, {
    required String state,
  }) {
    if (!enabled) return;
    _lastApplicationEvent = name;
    _write('event=$name state=$state ${_metrics(controller)}');
  }

  void metricChange(ScrollController controller, {required String state}) {
    if (!enabled ||
        !controller.hasClients ||
        controller.positions.length != 1) {
      return;
    }
    final position = controller.position;
    final now = DateTime.now();
    final positionId = identityHashCode(position);
    final extentChanged =
        _changed(_lastMinExtent, position.minScrollExtent) ||
        _changed(_lastMaxExtent, position.maxScrollExtent) ||
        _changed(_lastViewport, position.viewportDimension) ||
        _lastPositionId != positionId;
    final pixelDelta = _lastSampledPixels == null
        ? double.infinity
        : (position.pixels - _lastSampledPixels!).abs();
    final sampleDue =
        _lastScrollSampleAt == null ||
        now.difference(_lastScrollSampleAt!) >=
            const Duration(milliseconds: 250);

    if (extentChanged || (sampleDue && pixelDelta > 1) || pixelDelta >= 48) {
      _lastScrollSampleAt = now;
      _lastSampledPixels = position.pixels;
      _write('metrics state=$state ${_metrics(controller)}');
    }

    _lastMinExtent = position.minScrollExtent;
    _lastMaxExtent = position.maxScrollExtent;
    _lastViewport = position.viewportDimension;
    _lastPositionId = positionId;
  }

  void activity(
    String name,
    ScrollController controller, {
    required String state,
  }) {
    if (!enabled) return;
    _write('activity=$name state=$state ${_metrics(controller)}');
  }

  String _metrics(ScrollController controller) {
    final controllerId = identityHashCode(controller);
    if (!controller.hasClients || controller.positions.length != 1) {
      return 'controllerId=$controllerId clients=${controller.positions.length} '
          'preceding=$_lastApplicationEvent';
    }
    final position = controller.position;
    return 'controllerId=$controllerId '
        'positionId=${identityHashCode(position)} '
        'pixels=${_number(position.pixels)} '
        'minScrollExtent=${_number(position.minScrollExtent)} '
        'maxScrollExtent=${_number(position.maxScrollExtent)} '
        'viewportDimension=${_number(position.viewportDimension)} '
        'activity=${position.isScrollingNotifier.value ? 'scrolling' : 'idle'} '
        'preceding=$_lastApplicationEvent';
  }

  bool _changed(double? previous, double current) =>
      previous == null || (previous - current).abs() > precisionErrorTolerance;

  String _number(double value) => value.toStringAsFixed(2);

  void _write(String message) {
    debugPrint('[HomeScrollDiag ${DateTime.now().toIso8601String()}] $message');
  }
}
