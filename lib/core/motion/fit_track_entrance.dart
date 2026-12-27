import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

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

/// Builder passed to [FitTrackViewportEntranceHost].
///
/// When `animateBodyOnly` is `true`, the section was visibly displayed while
/// async data was still loading (or is currently loading), so callers should
/// keep the already-visible outer card header/shell steady at full opacity and
/// apply [FitTrackEntranceItem] only to the newly ready body content.
///
/// When `animateBodyOnly` is `false`, the section was ready before its first
/// viewport reveal, so callers may animate the whole card cohesively once.
typedef FitTrackViewportEntranceBuilder = Widget Function(
  BuildContext context,
  bool animateBodyOnly,
);

/// Hosts a one-shot entrance [AnimationController] for a vertically stacked or
/// async-loaded section, deferring playback until the section is both revealed
/// inside all enclosing viewports and [ready].
///
/// Prevents below-the-fold sections from consuming their animation clock while
/// offscreen, avoids animating loading placeholders or flashing already-visible
/// card headers when async data arrives, cancels pending work cleanly on
/// navigation/disposal, and never replays once started.
class FitTrackViewportEntranceHost extends StatefulWidget {
  const FitTrackViewportEntranceHost({
    this.child,
    this.builder,
    this.duration = FitTrackEntranceHost.defaultDuration,
    this.initialDelay = Duration.zero,
    this.visible = true,
    this.ready = true,
    super.key,
  }) : assert(
         (child != null) ^ (builder != null),
         'Provide either child or builder, not both.',
       );

  final Widget? child;
  final FitTrackViewportEntranceBuilder? builder;
  final Duration duration;
  final Duration initialDelay;
  final bool visible;
  final bool ready;

  @override
  State<FitTrackViewportEntranceHost> createState() =>
      _FitTrackViewportEntranceHostState();
}

class _FitTrackViewportEntranceHostState
    extends State<FitTrackViewportEntranceHost>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
  );
  final List<ScrollPosition> _attachedPositions = <ScrollPosition>[];
  Timer? _staggerTimer;
  bool _reducedMotion = false;
  bool _started = false;
  bool _sawLoadingWhileVisible = false;
  bool _wasEverOutsideViewport = false;
  bool _visibilityCheckScheduled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _refreshScrollListeners();
    _syncPlaybackState();
  }

  @override
  void didUpdateWidget(covariant FitTrackViewportEntranceHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.duration != widget.duration) {
      _controller.duration = widget.duration;
    }
    if (oldWidget.visible != widget.visible ||
        oldWidget.ready != widget.ready ||
        oldWidget.initialDelay != widget.initialDelay) {
      _syncPlaybackState();
    }
  }

  void _refreshScrollListeners() {
    _detachScrollListeners();
    if (_started) return;
    context.visitAncestorElements((ancestor) {
      if (ancestor is StatefulElement && ancestor.state is ScrollableState) {
        final position = (ancestor.state as ScrollableState).position;
        if (!_attachedPositions.contains(position)) {
          position.addListener(_onScrollPositionChanged);
          _attachedPositions.add(position);
        }
      }
      return true;
    });
  }

  void _detachScrollListeners() {
    for (final position in _attachedPositions) {
      position.removeListener(_onScrollPositionChanged);
    }
    _attachedPositions.clear();
  }

  void _onScrollPositionChanged() {
    if (!mounted || _started) return;
    _scheduleVisibilityCheck();
  }

  bool get _isRouteActive => ModalRoute.isCurrentOf(context) ?? true;

  bool get _isHostActive =>
      widget.visible && TickerMode.valuesOf(context).enabled && _isRouteActive;

  void _syncPlaybackState() {
    final reducedMotion = FitTrackMotion.isReducedMotion(context);
    if (_reducedMotion != reducedMotion) {
      _reducedMotion = reducedMotion;
    }

    if (reducedMotion) {
      _staggerTimer?.cancel();
      _staggerTimer = null;
      if (_controller.isAnimating) {
        _controller.stop(canceled: false);
      }
      _controller.value = 1.0;
      _started = true;
      _detachScrollListeners();
      return;
    }

    if (!_isHostActive) {
      _staggerTimer?.cancel();
      _staggerTimer = null;
      if (_started) {
        if (_controller.isAnimating) {
          _controller.stop(canceled: false);
        }
        _controller.value = 1.0;
      }
      return;
    }

    if (_started) {
      _detachScrollListeners();
      return;
    }

    _scheduleVisibilityCheck();
  }

  void _scheduleVisibilityCheck() {
    if (!mounted || _started || _visibilityCheckScheduled) return;
    _visibilityCheckScheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _visibilityCheckScheduled = false;
      if (!mounted || _started || _reducedMotion || !_isHostActive) return;
      _evaluateViewportAndStart();
    });
  }

  bool _isInViewport() {
    final renderObject = context.findRenderObject();
    if (renderObject is! RenderBox ||
        !renderObject.attached ||
        !renderObject.hasSize) {
      return false;
    }
    final boxSize = renderObject.size;
    if (boxSize.width <= 0 || boxSize.height <= 0) {
      return false;
    }
    final topLeft = renderObject.localToGlobal(Offset.zero);
    if (!topLeft.dx.isFinite || !topLeft.dy.isFinite) {
      return false;
    }
    var visibleRect = topLeft & boxSize;

    final ancestorBoxes = <RenderBox>[];
    context.visitAncestorElements((ancestor) {
      if (ancestor is StatefulElement && ancestor.state is ScrollableState) {
        final vpObj = ancestor.renderObject;
        if (vpObj is RenderBox && vpObj.attached && vpObj.hasSize) {
          ancestorBoxes.add(vpObj);
        }
      }
      return true;
    });

    var referenceHeight = boxSize.height;
    var referenceWidth = boxSize.width;
    if (ancestorBoxes.isNotEmpty) {
      for (final vpBox in ancestorBoxes) {
        final vpTopLeft = vpBox.localToGlobal(Offset.zero);
        if (!vpTopLeft.dx.isFinite || !vpTopLeft.dy.isFinite) {
          return false;
        }
        final vpRect = vpTopLeft & vpBox.size;
        visibleRect = visibleRect.intersect(vpRect);
        referenceHeight = math.min(referenceHeight, vpBox.size.height);
        referenceWidth = math.min(referenceWidth, vpBox.size.width);
      }
    } else {
      final mediaSize = MediaQuery.maybeSizeOf(context);
      if (mediaSize != null && !mediaSize.isEmpty) {
        final screenRect = Offset.zero & mediaSize;
        visibleRect = visibleRect.intersect(screenRect);
        referenceHeight = math.min(referenceHeight, mediaSize.height);
        referenceWidth = math.min(referenceWidth, mediaSize.width);
      }
    }

    if (visibleRect.width <= 0 || visibleRect.height <= 0) {
      return false;
    }

    final minVisibleHeight = math.min(
      boxSize.height * 0.15,
      math.min(referenceHeight * 0.08, 24.0),
    );
    final minVisibleWidth = math.min(boxSize.width * 0.15, 24.0);
    return visibleRect.height >= math.max(1.0, minVisibleHeight) &&
        visibleRect.width >= math.max(1.0, minVisibleWidth);
  }

  void _evaluateViewportAndStart() {
    if (!mounted || _started || _reducedMotion || !_isHostActive) return;
    final inViewport = _isInViewport();
    if (!inViewport) {
      _wasEverOutsideViewport = true;
      return;
    }

    if (!widget.ready) {
      _sawLoadingWhileVisible = true;
      return;
    }

    final delay = _wasEverOutsideViewport ? Duration.zero : widget.initialDelay;
    if (delay <= Duration.zero) {
      _startControllerNow();
      return;
    }

    _staggerTimer ??= Timer(delay, () {
      _staggerTimer = null;
      if (!mounted || _started || _reducedMotion || !_isHostActive) return;
      if (!widget.ready) return;
      _startControllerNow();
    });
  }

  void _startControllerNow() {
    if (_started) return;
    _started = true;
    _staggerTimer?.cancel();
    _staggerTimer = null;
    _detachScrollListeners();
    _controller.forward(from: 0.0);
  }

  @override
  void dispose() {
    _staggerTimer?.cancel();
    _staggerTimer = null;
    _detachScrollListeners();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final animateBodyOnly = _sawLoadingWhileVisible || !widget.ready;
    final builtChild = widget.builder != null
        ? widget.builder!(context, animateBodyOnly)
        : widget.child!;
    return FitTrackEntranceScope(
      progress: _controller,
      reducedMotion: _reducedMotion,
      child: builtChild,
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
