import 'package:flutter/material.dart';

import '../../../core/motion/fit_track_entrance.dart';
import '../../../core/motion/fit_track_motion.dart';

typedef HomeEntranceScope = FitTrackEntranceScope;
typedef HomeEntranceHost = FitTrackEntranceHost;
typedef HomeEntranceItem = FitTrackEntranceItem;


/// Animates a [LinearProgressIndicator] fill from `0` to [value] in sync with
/// [HomeEntranceScope], snapping immediately to [value] when reduced motion is
/// active or once settled.
class HomeGoalProgressIndicator extends StatefulWidget {
  const HomeGoalProgressIndicator({
    required this.value,
    this.indicatorKey,
    this.minHeight,
    this.borderRadius = BorderRadius.zero,
    this.color,
    this.backgroundColor,
    this.semanticsLabel,
    this.semanticsValue,
    this.begin = 0.44,
    this.end = 1.0,
    this.curve = FitTrackMotion.entrance,
    super.key,
  }) : assert(begin >= 0.0 && begin <= 1.0),
       assert(end >= 0.0 && end <= 1.0),
       assert(begin < end);

  final double value;
  final Key? indicatorKey;
  final double? minHeight;
  final BorderRadiusGeometry borderRadius;
  final Color? color;
  final Color? backgroundColor;
  final String? semanticsLabel;
  final String? semanticsValue;
  final double begin;
  final double end;
  final Curve curve;

  @override
  State<HomeGoalProgressIndicator> createState() =>
      _HomeGoalProgressIndicatorState();
}

class _HomeGoalProgressIndicatorState extends State<HomeGoalProgressIndicator> {
  Animation<double>? _parent;
  CurvedAnimation? _curved;
  bool _reducedMotion = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimations();
  }

  @override
  void didUpdateWidget(covariant HomeGoalProgressIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.begin != widget.begin ||
        oldWidget.end != widget.end ||
        oldWidget.curve != widget.curve) {
      _syncAnimations(forceRebuild: true);
    }
  }

  void _syncAnimations({bool forceRebuild = false}) {
    final scope = HomeEntranceScope.maybeOf(context);
    final parent = scope?.progress;
    _reducedMotion = scope?.reducedMotion ?? true;

    if (parent == null || _reducedMotion) {
      _disposeAnimations();
      _parent = parent;
      return;
    }

    if (!forceRebuild && identical(parent, _parent) && _curved != null) {
      return;
    }

    _disposeAnimations();
    _parent = parent;
    _curved = CurvedAnimation(
      parent: parent,
      curve: Interval(widget.begin, widget.end, curve: widget.curve),
    );
  }

  void _disposeAnimations() {
    _curved?.dispose();
    _curved = null;
  }

  @override
  void dispose() {
    _disposeAnimations();
    super.dispose();
  }

  Widget _buildIndicator(double effectiveValue) {
    return LinearProgressIndicator(
      key: widget.indicatorKey,
      value: effectiveValue,
      minHeight: widget.minHeight,
      borderRadius: widget.borderRadius,
      color: widget.color,
      backgroundColor: widget.backgroundColor,
      semanticsLabel: widget.semanticsLabel,
      semanticsValue: widget.semanticsValue,
    );
  }

  @override
  Widget build(BuildContext context) {
    final curved = _curved;
    final parent = _parent;
    if (_reducedMotion || curved == null || parent == null) {
      return _buildIndicator(widget.value);
    }

    return AnimatedBuilder(
      animation: curved,
      builder: (context, _) {
        final effectiveValue = parent.value >= 1.0
            ? widget.value
            : widget.value * curved.value;
        return _buildIndicator(effectiveValue);
      },
    );
  }
}
