import 'package:flutter/material.dart';

import '../../../core/motion/fit_track_motion.dart';

/// Shared progress and reduced-motion state for one-shot authentication
/// entrance choreography.
class AuthEntranceScope extends InheritedWidget {
  const AuthEntranceScope({
    required this.progress,
    required this.reducedMotion,
    required super.child,
    super.key,
  });

  /// Normalized timeline progress in `[0.0, 1.0]`.
  final Animation<double> progress;

  /// Whether reduced motion suppresses entrance animations in this subtree.
  final bool reducedMotion;

  /// Returns the nearest [AuthEntranceScope], or `null` when absent.
  static AuthEntranceScope? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<AuthEntranceScope>();
  }

  @override
  bool updateShouldNotify(AuthEntranceScope oldWidget) {
    return progress != oldWidget.progress ||
        reducedMotion != oldWidget.reducedMotion;
  }
}

/// Hosts a single one-shot [AnimationController] that drives staggered
/// foreground entrance transitions without rebuilding [child] per frame.
class AuthEntranceHost extends StatefulWidget {
  const AuthEntranceHost({
    required this.child,
    this.duration = defaultDuration,
    super.key,
  });

  /// Compact total choreography duration so every staggered item settles
  /// within the standard 350 ms window.
  static const Duration defaultDuration = Duration(milliseconds: 350);

  final Widget child;
  final Duration duration;

  @override
  State<AuthEntranceHost> createState() => _AuthEntranceHostState();
}

class _AuthEntranceHostState extends State<AuthEntranceHost>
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

    if (!tickerEnabled) {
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
  void didUpdateWidget(covariant AuthEntranceHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.duration != widget.duration) {
      _controller.duration = widget.duration;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AuthEntranceScope(
      progress: _controller,
      reducedMotion: _reducedMotion,
      child: widget.child,
    );
  }
}

/// Applies a GPU-composited fade, optional vertical translation (in logical
/// pixels), and optional restrained scale synchronized to [AuthEntranceScope].
///
/// Renders [child] directly without wrappers when no scope is present or when
/// reduced motion is active. Never blocks pointer input or semantics and keeps
/// final layout geometry stable from the first frame.
class AuthEntranceItem extends StatefulWidget {
  const AuthEntranceItem({
    required this.child,
    this.begin = 0.0,
    this.end = 1.0,
    this.curve = FitTrackMotion.entrance,
    this.offsetY = 0.0,
    this.beginScale,
    super.key,
  }) : assert(begin >= 0.0 && begin <= 1.0),
       assert(end >= 0.0 && end <= 1.0),
       assert(begin < end);

  final Widget child;
  final double begin;
  final double end;
  final Curve curve;
  final double offsetY;
  final double? beginScale;

  @override
  State<AuthEntranceItem> createState() => _AuthEntranceItemState();
}

class _AuthEntranceItemState extends State<AuthEntranceItem> {
  Animation<double>? _parent;
  CurvedAnimation? _curved;
  Animation<double>? _scale;
  bool _reducedMotion = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimations();
  }

  @override
  void didUpdateWidget(covariant AuthEntranceItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.begin != widget.begin ||
        oldWidget.end != widget.end ||
        oldWidget.curve != widget.curve ||
        oldWidget.beginScale != widget.beginScale) {
      _syncAnimations(forceRebuild: true);
    }
  }

  void _syncAnimations({bool forceRebuild = false}) {
    final scope = AuthEntranceScope.maybeOf(context);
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
    final curved = CurvedAnimation(
      parent: parent,
      curve: Interval(widget.begin, widget.end, curve: widget.curve),
    );
    _curved = curved;
    if (widget.beginScale != null) {
      _scale = Tween<double>(
        begin: widget.beginScale!,
        end: 1.0,
      ).animate(curved);
    }
  }

  void _disposeAnimations() {
    _curved?.dispose();
    _curved = null;
    _scale = null;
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
    final scale = _scale;
    if (scale != null) {
      animated = ScaleTransition(scale: scale, child: animated);
    }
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

/// Smoothly reveals and collapses status notices and optional footers using
/// [AnimatedSize] and fade transitions while excluding exiting subtrees from
/// pointer input and accessibility semantics.
class AuthAnimatedVisibility extends StatelessWidget {
  const AuthAnimatedVisibility({
    required this.visible,
    required this.child,
    this.contentKey,
    this.duration = FitTrackMotion.fast,
    this.exitDuration = FitTrackMotion.fast,
    this.alignment = Alignment.topCenter,
    super.key,
  });

  final bool visible;
  final Widget child;
  final Object? contentKey;
  final Duration duration;
  final Duration exitDuration;
  final AlignmentGeometry alignment;

  @override
  Widget build(BuildContext context) {
    final effectiveIn = FitTrackMotion.effectiveDuration(context, duration);
    final effectiveOut = FitTrackMotion.effectiveDuration(
      context,
      exitDuration,
    );
    if (effectiveIn == Duration.zero && effectiveOut == Duration.zero) {
      return visible ? child : const SizedBox.shrink();
    }

    return AnimatedSize(
      duration: effectiveIn,
      reverseDuration: effectiveOut,
      curve: FitTrackMotion.standard,
      alignment: alignment,
      clipBehavior: Clip.hardEdge,
      child: AnimatedSwitcher(
        duration: effectiveIn,
        reverseDuration: effectiveOut,
        switchInCurve: FitTrackMotion.entrance,
        switchOutCurve: FitTrackMotion.exit,
        layoutBuilder: (currentChild, previousChildren) => Stack(
          fit: StackFit.passthrough,
          alignment: alignment,
          children: [
            for (final previous in previousChildren)
              IgnorePointer(child: ExcludeSemantics(child: previous)),
            ?currentChild,
          ],
        ),
        transitionBuilder: (switcherChild, animation) => FadeTransition(
          opacity: animation,
          alwaysIncludeSemantics: true,
          child: switcherChild,
        ),
        child: visible
            ? KeyedSubtree(
                key: ValueKey<Object>(contentKey ?? 'visible'),
                child: child,
              )
            : const SizedBox.shrink(key: ValueKey<String>('hidden')),
      ),
    );
  }
}

/// Smoothly switches between distinct authentication states (such as form and
/// success views, or changing headings) with optional height interpolation and
/// exiting-child interaction/semantics isolation.
class AuthAnimatedStateSwitch extends StatelessWidget {
  const AuthAnimatedStateSwitch({
    required this.child,
    this.duration = FitTrackMotion.normal,
    this.exitDuration = FitTrackMotion.fast,
    this.offsetY = 6.0,
    this.animateSize = false,
    this.alignment = Alignment.topCenter,
    super.key,
  });

  final Widget child;
  final Duration duration;
  final Duration exitDuration;
  final double offsetY;
  final bool animateSize;
  final AlignmentGeometry alignment;

  @override
  Widget build(BuildContext context) {
    final effectiveIn = FitTrackMotion.effectiveDuration(context, duration);
    final effectiveOut = FitTrackMotion.effectiveDuration(
      context,
      exitDuration,
    );
    if (effectiveIn == Duration.zero && effectiveOut == Duration.zero) {
      return child;
    }

    final switcher = AnimatedSwitcher(
      duration: effectiveIn,
      reverseDuration: effectiveOut,
      switchInCurve: FitTrackMotion.entrance,
      switchOutCurve: FitTrackMotion.exit,
      layoutBuilder: (currentChild, previousChildren) => Stack(
        fit: StackFit.passthrough,
        alignment: alignment,
        children: [
          for (final previous in previousChildren)
            IgnorePointer(child: ExcludeSemantics(child: previous)),
          ?currentChild,
        ],
      ),
      transitionBuilder: (switcherChild, animation) {
        Widget transitioned = switcherChild;
        if (offsetY != 0.0) {
          transitioned = AnimatedBuilder(
            animation: animation,
            child: transitioned,
            builder: (context, child) {
              final dy = animation.status == AnimationStatus.reverse
                  ? -offsetY * 0.65 * (1.0 - animation.value)
                  : offsetY * (1.0 - animation.value);
              return Transform.translate(offset: Offset(0, dy), child: child);
            },
          );
        }
        return FadeTransition(
          opacity: animation,
          alwaysIncludeSemantics: true,
          child: transitioned,
        );
      },
      child: child,
    );

    if (!animateSize) {
      return switcher;
    }

    return AnimatedSize(
      duration: effectiveIn,
      reverseDuration: effectiveOut,
      curve: FitTrackMotion.standard,
      alignment: alignment,
      clipBehavior: Clip.hardEdge,
      child: switcher,
    );
  }
}

/// Crossfades compact icons such as password visibility toggles using a
/// restrained fade and scale transition.
class AuthIconCrossfade extends StatelessWidget {
  const AuthIconCrossfade({
    required this.child,
    this.duration = FitTrackMotion.micro,
    super.key,
  });

  final Widget child;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final effectiveDuration = FitTrackMotion.effectiveDuration(
      context,
      duration,
    );
    if (effectiveDuration == Duration.zero) {
      return child;
    }

    return AnimatedSwitcher(
      duration: effectiveDuration,
      switchInCurve: FitTrackMotion.standard,
      switchOutCurve: FitTrackMotion.standard,
      transitionBuilder: (switcherChild, animation) => FadeTransition(
        opacity: animation,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.85, end: 1.0).animate(animation),
          child: switcherChild,
        ),
      ),
      child: child,
    );
  }
}

/// Auth-local press-scale and busy-state emphasis wrapper around a single
/// `AppActionButton` without modifying `AppActionButton` globally or
/// duplicating its widget [Key].
class AuthSubmitFeedback extends StatefulWidget {
  const AuthSubmitFeedback({
    required this.enabled,
    required this.isLoading,
    required this.child,
    super.key,
  });

  final bool enabled;
  final bool isLoading;
  final Widget child;

  @override
  State<AuthSubmitFeedback> createState() => _AuthSubmitFeedbackState();
}

class _AuthSubmitFeedbackState extends State<AuthSubmitFeedback> {
  static const _pressedScale = 0.985;
  bool _pressed = false;
  bool _hasLoadingChanged = false;

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  void didUpdateWidget(covariant AuthSubmitFeedback oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled && _pressed) {
      _pressed = false;
    }
    if (oldWidget.isLoading != widget.isLoading) {
      _hasLoadingChanged = true;
    }
  }

  @override
  Widget build(BuildContext context) {
    final pressDuration = FitTrackMotion.effectiveDuration(
      context,
      FitTrackMotion.micro,
    );
    final loadingDuration = FitTrackMotion.effectiveDuration(
      context,
      FitTrackMotion.fast,
    );
    if (pressDuration == Duration.zero && loadingDuration == Duration.zero) {
      return widget.child;
    }

    final targetScale = widget.enabled && _pressed ? _pressedScale : 1.0;

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: widget.enabled ? (_) => _setPressed(true) : null,
      onPointerUp: (_) => _setPressed(false),
      onPointerCancel: (_) => _setPressed(false),
      child: AnimatedScale(
        scale: targetScale,
        duration: pressDuration,
        curve: FitTrackMotion.standard,
        child: _hasLoadingChanged
            ? TweenAnimationBuilder<double>(
                key: ValueKey<bool>(widget.isLoading),
                tween: Tween<double>(
                  begin: widget.isLoading ? 0.86 : 0.90,
                  end: 1.0,
                ),
                duration: loadingDuration,
                curve: FitTrackMotion.standard,
                child: widget.child,
                builder: (context, opacity, child) =>
                    Opacity(opacity: opacity, child: child),
              )
            : widget.child,
      ),
    );
  }
}

/// Restrained one-shot scale and fade entrance for status icons rendered inside
/// completion cards.
class AuthSuccessIconReveal extends StatefulWidget {
  const AuthSuccessIconReveal({
    required this.child,
    this.duration = const Duration(milliseconds: 240),
    super.key,
  });

  final Widget child;
  final Duration duration;

  @override
  State<AuthSuccessIconReveal> createState() => _AuthSuccessIconRevealState();
}

class _AuthSuccessIconRevealState extends State<AuthSuccessIconReveal>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
  );
  late final CurvedAnimation _curved = CurvedAnimation(
    parent: _controller,
    curve: FitTrackMotion.emphasized,
  );
  late final Animation<double> _scale = Tween<double>(
    begin: 0.86,
    end: 1.0,
  ).animate(_curved);
  bool _reducedMotion = false;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reducedMotion = FitTrackMotion.isReducedMotion(context);
    final tickerEnabled = TickerMode.valuesOf(context).enabled;
    _reducedMotion = reducedMotion;

    if (reducedMotion || !tickerEnabled) {
      if (_controller.isAnimating) {
        _controller.stop(canceled: false);
      }
      _controller.value = 1.0;
      _started = true;
      return;
    }

    if (!_started) {
      _started = true;
      _controller.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _curved.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_reducedMotion) {
      return widget.child;
    }
    return FadeTransition(
      opacity: _curved,
      child: ScaleTransition(scale: _scale, child: widget.child),
    );
  }
}

/// Subtle fade and restrained horizontal slide transition for navigating
/// between authentication screens while preserving standard route semantics.
Route<T> authPageRoute<T>(
  BuildContext context, {
  required WidgetBuilder builder,
}) {
  final forwardDuration = FitTrackMotion.effectiveDuration(
    context,
    FitTrackMotion.normal,
  );
  final reverseDuration = FitTrackMotion.effectiveDuration(
    context,
    const Duration(milliseconds: 220),
  );
  return PageRouteBuilder<T>(
    transitionDuration: forwardDuration,
    reverseTransitionDuration: reverseDuration,
    pageBuilder: (routeContext, animation, secondaryAnimation) =>
        builder(routeContext),
    transitionsBuilder: (routeContext, animation, secondaryAnimation, child) {
      if (FitTrackMotion.isReducedMotion(routeContext)) {
        return child;
      }
      final curved = CurvedAnimation(
        parent: animation,
        curve: FitTrackMotion.entrance,
        reverseCurve: FitTrackMotion.exit,
      );
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0.03, 0.0),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        ),
      );
    },
  );
}
