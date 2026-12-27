import 'package:flutter/material.dart';

import 'fit_track_motion.dart';

/// Shared progress and reduced-motion state for one-shot card entrance
/// choreography across FitTrack destinations.
class FitTrackEntranceScope extends InheritedWidget {
  const FitTrackEntranceScope({
    required this.progress,
    required this.reducedMotion,
    required super.child,
    super.key,
  });

  /// Normalized timeline progress in `[0.0, 1.0]`.
  final Animation<double> progress;

  /// Whether reduced motion suppresses entrance animations.
  final bool reducedMotion;

  /// Returns the nearest [FitTrackEntranceScope], or `null` when absent.
  static FitTrackEntranceScope? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<FitTrackEntranceScope>();
  }

  @override
  bool updateShouldNotify(FitTrackEntranceScope oldWidget) {
    return progress != oldWidget.progress ||
        reducedMotion != oldWidget.reducedMotion;
  }
}

/// Hosts a single one-shot [AnimationController] that drives staggered card
/// entrances without rebuilding [child] per frame.
///
/// Matches the approved Home Daily Goals entrance behavior:
/// - defers playback until the destination is both [visible] and ticker-enabled,
/// - starts once and never replays on later visibility changes or refreshes,
/// - settles immediately when reduced motion is active or when hidden after start.
class FitTrackEntranceHost extends StatefulWidget {
  const FitTrackEntranceHost({
    required this.child,
    this.duration = defaultDuration,
    this.visible = true,
    super.key,
  });

  /// Compact default choreography duration matching Home's 350 ms window.
  static const Duration defaultDuration = Duration(milliseconds: 350);

  final Widget child;
  final Duration duration;
  final bool visible;

  @override
  State<FitTrackEntranceHost> createState() => _FitTrackEntranceHostState();
}

class _FitTrackEntranceHostState extends State<FitTrackEntranceHost>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
  );
  bool _reducedMotion = false;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncPlayback();
  }

  @override
  void didUpdateWidget(covariant FitTrackEntranceHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.duration != widget.duration) {
      _controller.duration = widget.duration;
    }
    if (oldWidget.visible != widget.visible) {
      _syncPlayback();
    }
  }

  void _syncPlayback() {
    final reducedMotion = FitTrackMotion.isReducedMotion(context);
    final tickerEnabled = TickerMode.valuesOf(context).enabled;
    _reducedMotion = reducedMotion;

    if (reducedMotion) {
      if (_controller.isAnimating) {
        _controller.stop(canceled: false);
      }
      _controller.value = 1.0;
      _started = true;
      return;
    }

    if (!widget.visible || !tickerEnabled) {
      if (_started) {
        if (_controller.isAnimating) {
          _controller.stop(canceled: false);
        }
        _controller.value = 1.0;
      }
      return;
    }

    if (!_started) {
      _started = true;
      _controller.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FitTrackEntranceScope(
      progress: _controller,
      reducedMotion: _reducedMotion,
      child: widget.child,
    );
  }
}

/// Applies a GPU-composited fade and subtle vertical translation synchronized
/// to [FitTrackEntranceScope], matching Home's Daily Goals card entrance.
///
/// Renders [child] directly without animation wrappers when no scope is present
/// or when reduced motion is active, preserves accessibility semantics from
/// frame 0, and keeps final layout geometry unchanged.
class FitTrackEntranceItem extends StatefulWidget {
  const FitTrackEntranceItem({
    required this.child,
    this.begin = 0.0,
    this.end = 1.0,
    this.curve = FitTrackMotion.entrance,
    this.offsetY = 0.0,
    super.key,
  }) : assert(begin >= 0.0 && begin <= 1.0),
       assert(end >= 0.0 && end <= 1.0),
       assert(begin < end);

  final Widget child;
  final double begin;
  final double end;
  final Curve curve;
  final double offsetY;

  @override
  State<FitTrackEntranceItem> createState() => _FitTrackEntranceItemState();
}

class _FitTrackEntranceItemState extends State<FitTrackEntranceItem> {
  Animation<double>? _parent;
  CurvedAnimation? _curved;
  bool _reducedMotion = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimations();
  }

  @override
  void didUpdateWidget(covariant FitTrackEntranceItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.begin != widget.begin ||
        oldWidget.end != widget.end ||
        oldWidget.curve != widget.curve) {
      _syncAnimations(forceRebuild: true);
    }
  }

  void _syncAnimations({bool forceRebuild = false}) {
    final scope = FitTrackEntranceScope.maybeOf(context);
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

  @override
  Widget build(BuildContext context) {
    final curved = _curved;
    if (_reducedMotion || curved == null) {
      return widget.child;
    }

    Widget animated = widget.child;
    if (widget.offsetY != 0.0) {
      animated = AnimatedBuilder(
        animation: curved,
        child: animated,
        builder: (context, child) => Transform.translate(
          offset: Offset(0, widget.offsetY * (1.0 - curved.value)),
          child: child,
        ),
      );
    }
    return FadeTransition(
      opacity: curved,
      alwaysIncludeSemantics: true,
      child: animated,
    );
  }
}
