import 'package:flutter/widgets.dart';

import 'fit_track_motion.dart';

/// Lifecycle-, visibility-, and accessibility-aware controller for continuous
/// ambient animations in FitTrack.
///
/// Wraps a single [AnimationController] attached to a [TickerProvider], stops
/// ticking cleanly when hidden, disabled, muted by [TickerMode], or paused by
/// [AppLifecycleState], and holds a steady static frame when reduced motion is
/// active.
class AmbientTickerController with WidgetsBindingObserver {
  /// Creates an [AmbientTickerController].
  ///
  /// When [vsync] is supplied, the underlying [AnimationController] is
  /// created immediately; otherwise call [attach] once a [TickerProvider] is
  /// available.
  AmbientTickerController({
    TickerProvider? vsync,
    Duration duration = FitTrackMotion.ambient,
    bool reverse = false,
    bool visible = true,
    bool enabled = true,
    bool reducedMotion = false,
    bool tickerModeEnabled = true,
    double staticProgress = FitTrackMotion.reducedMotionStaticProgress,
    bool observeAppLifecycle = true,
    WidgetsBinding? widgetsBinding,
  }) : assert(duration > Duration.zero, 'Duration must be greater than zero.'),
       assert(
         staticProgress >= 0.0 && staticProgress <= 1.0,
         'staticProgress must be within [0.0, 1.0].',
       ),
       _duration = duration,
       _reverse = reverse,
       _visible = visible,
       _enabled = enabled,
       _reducedMotion = reducedMotion,
       _tickerModeEnabled = tickerModeEnabled,
       _staticProgress = staticProgress,
       _observeAppLifecycle = observeAppLifecycle,
       _widgetsBinding = widgetsBinding {
    _staticAnimation = AlwaysStoppedAnimation<double>(_staticProgress);
    _progress = ProxyAnimation(_staticAnimation);
    if (_observeAppLifecycle) {
      final state = _resolvedBinding.lifecycleState;
      _appInForeground = state == null || state == AppLifecycleState.resumed;
    } else {
      _appInForeground = true;
    }
    if (vsync != null) {
      attach(vsync);
    }
  }

  final bool _observeAppLifecycle;
  final WidgetsBinding? _widgetsBinding;

  late final ProxyAnimation _progress;
  late AlwaysStoppedAnimation<double> _staticAnimation;

  AnimationController? _controller;
  TickerProvider? _vsync;
  Duration _duration;
  Duration? _appliedDuration;
  bool _reverse;
  bool? _appliedReverse;
  bool _visible;
  bool _enabled;
  bool _reducedMotion;
  bool _tickerModeEnabled;
  double _staticProgress;
  late bool _appInForeground;

  bool _desiredRunning = false;
  bool _pausedManually = false;
  bool _observingLifecycle = false;
  bool _disposed = false;

  WidgetsBinding get _resolvedBinding =>
      _widgetsBinding ?? WidgetsBinding.instance;

  /// Shared [Animation] view exposing the current ambient progress in
  /// `[0.0, 1.0]`.
  ///
  /// Listeners and [CustomPaint] painters can subscribe to [progress] directly
  /// without triggering parent widget rebuilds.
  Animation<double> get progress => _progress;

  /// Current progress value in `[0.0, 1.0]`.
  double get value => _progress.value;

  /// Whether a [TickerProvider] is currently attached and undisposed.
  bool get isAttached => !_disposed && _controller != null;

  /// Whether [dispose] has been called.
  bool get isDisposed => _disposed;

  /// Whether the underlying ticker is actively advancing frames.
  bool get isAnimating => !_disposed && (_controller?.isAnimating ?? false);

  /// Whether `start` has been requested without an intervening `stop` or
  /// manual `pause`.
  bool get isActiveIntent => _desiredRunning && !_pausedManually;

  /// Whether [pause] was explicitly called and not yet cleared by [resume] or
  /// [start].
  bool get isPausedManually => _pausedManually;

  /// Whether the host surface is marked visible.
  bool get isVisible => _visible;

  /// Whether ambient animation is enabled by configuration.
  bool get isEnabled => _enabled;

  /// Whether reduced-motion mode is currently suppressing continuous motion.
  bool get isReducedMotion => _reducedMotion;

  /// Whether enclosing [TickerMode] allows tickers to run.
  bool get isTickerModeEnabled => _tickerModeEnabled;

  /// Whether the application lifecycle is currently foreground/resumed.
  bool get isAppForeground => _appInForeground;

  /// Current cycle duration.
  Duration get duration => _duration;

  /// Whether the ambient loop reverses direction at bounds.
  bool get reverse => _reverse;

  /// Static fallback value held when reduced motion is active or before a
  /// ticker is attached.
  double get staticProgress => _staticProgress;

  /// Whether all lifecycle, visibility, and accessibility gates allow motion.
  bool get canAnimate =>
      !_disposed &&
      _controller != null &&
      _desiredRunning &&
      !_pausedManually &&
      _visible &&
      _enabled &&
      !_reducedMotion &&
      _tickerModeEnabled &&
      _appInForeground;

  /// Attaches [vsync] and lazily creates a single [AnimationController].
  ///
  /// Repeated calls with the same [TickerProvider] are idempotent and will not
  /// create duplicate controllers or tickers.
  void attach(TickerProvider vsync) {
    if (_disposed) {
      return;
    }
    if (_controller != null && identical(_vsync, vsync)) {
      _registerLifecycleObserverIfNeeded();
      _syncTickerState();
      return;
    }
    if (_controller != null) {
      _progress.parent = _staticAnimation;
      _controller!.dispose();
      _controller = null;
      _appliedDuration = null;
      _appliedReverse = null;
    }

    _vsync = vsync;
    _controller = AnimationController(
      vsync: vsync,
      duration: _duration,
      value: _staticProgress,
    );
    _registerLifecycleObserverIfNeeded();
    _syncTickerState();
  }

  /// Starts or restarts continuous ambient motion when all eligibility gates
  /// are satisfied.
  void start({bool? reverse}) {
    if (_disposed) {
      return;
    }
    if (reverse != null) {
      _reverse = reverse;
    }
    _desiredRunning = true;
    _pausedManually = false;
    _syncTickerState();
  }

  /// Explicitly pauses ambient motion while retaining the active run intent so
  /// [resume] can continue seamlessly later.
  void pause() {
    if (_disposed) {
      return;
    }
    _pausedManually = true;
    _syncTickerState();
  }

  /// Clears a manual [pause] and resumes ambient motion if started and
  /// eligible.
  void resume() {
    if (_disposed) {
      return;
    }
    _pausedManually = false;
    _syncTickerState();
  }

  /// Stops ambient motion and clears active run intent.
  ///
  /// Set [resetToStatic] to `true` to reset the progress value to
  /// [staticProgress].
  void stop({bool resetToStatic = false}) {
    if (_disposed) {
      return;
    }
    _desiredRunning = false;
    _pausedManually = false;
    if (resetToStatic) {
      _controller?.value = _staticProgress;
    }
    _syncTickerState();
  }

  /// Updates one or more runtime parameters in a single synchronization pass.
  void configure({
    bool? visible,
    bool? enabled,
    bool? reducedMotion,
    bool? tickerModeEnabled,
    Duration? duration,
    bool? reverse,
    double? staticProgress,
  }) {
    if (_disposed) {
      return;
    }
    assert(
      duration == null || duration > Duration.zero,
      'Duration must be greater than zero.',
    );
    assert(
      staticProgress == null || (staticProgress >= 0.0 && staticProgress <= 1.0),
      'staticProgress must be within [0.0, 1.0].',
    );

    if (visible != null) {
      _visible = visible;
    }
    if (enabled != null) {
      _enabled = enabled;
    }
    if (reducedMotion != null) {
      _reducedMotion = reducedMotion;
    }
    if (tickerModeEnabled != null) {
      _tickerModeEnabled = tickerModeEnabled;
    }
    if (duration != null && duration > Duration.zero) {
      _duration = duration;
    }
    if (reverse != null) {
      _reverse = reverse;
    }
    if (staticProgress != null) {
      _staticProgress = FitTrackMotion.clampStaticProgress(staticProgress);
      _staticAnimation = AlwaysStoppedAnimation<double>(_staticProgress);
    }
    _syncTickerState();
  }

  /// Updates whether the animated surface is currently visible (for example,
  /// active inside an `IndexedStack` or on-screen).
  void setVisible(bool visible) {
    if (_disposed || _visible == visible) {
      return;
    }
    _visible = visible;
    _syncTickerState();
  }

  /// Updates whether ambient motion is enabled by configuration.
  void setEnabled(bool enabled) {
    if (_disposed || _enabled == enabled) {
      return;
    }
    _enabled = enabled;
    _syncTickerState();
  }

  /// Updates whether reduced motion is active for this controller.
  void setReducedMotion(bool reducedMotion) {
    if (_disposed || _reducedMotion == reducedMotion) {
      return;
    }
    _reducedMotion = reducedMotion;
    _syncTickerState();
  }

  /// Updates whether the enclosing [TickerMode] allows tickers to run.
  void setTickerModeEnabled(bool tickerModeEnabled) {
    if (_disposed || _tickerModeEnabled == tickerModeEnabled) {
      return;
    }
    _tickerModeEnabled = tickerModeEnabled;
    _syncTickerState();
  }

  /// Updates the ambient cycle [duration].
  void setDuration(Duration duration) {
    if (_disposed || _duration == duration) {
      return;
    }
    assert(duration > Duration.zero, 'Duration must be greater than zero.');
    if (duration <= Duration.zero) {
      return;
    }
    _duration = duration;
    _syncTickerState();
  }

  /// Updates whether the repeating loop reverses direction at bounds.
  void setReverse(bool reverse) {
    if (_disposed || _reverse == reverse) {
      return;
    }
    _reverse = reverse;
    _syncTickerState();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_disposed) {
      return;
    }
    final inForeground = state == AppLifecycleState.resumed;
    if (_appInForeground == inForeground) {
      return;
    }
    _appInForeground = inForeground;
    _syncTickerState();
  }

  void _registerLifecycleObserverIfNeeded() {
    if (_observeAppLifecycle && !_observingLifecycle && !_disposed) {
      _resolvedBinding.addObserver(this);
      _observingLifecycle = true;
    }
  }

  void _syncTickerState() {
    if (_disposed) {
      return;
    }

    final controller = _controller;
    if (controller == null) {
      _progress.parent = _staticAnimation;
      return;
    }

    if (canAnimate) {
      controller.duration = _duration;
      _progress.parent = controller;
      final configChanged =
          _appliedDuration != _duration || _appliedReverse != _reverse;
      if (!controller.isAnimating || configChanged) {
        _appliedDuration = _duration;
        _appliedReverse = _reverse;
        controller.repeat(reverse: _reverse);
      }
      return;
    }

    if (controller.isAnimating) {
      controller.stop(canceled: false);
    }
    if (_reducedMotion) {
      controller.value = _staticProgress;
    }
    _progress.parent = controller;
  }

  /// Disposes the underlying [AnimationController], unregisters any
  /// [WidgetsBindingObserver], and detaches listeners safely.
  void dispose() {
    if (_disposed) {
      return;
    }
    _disposed = true;
    _desiredRunning = false;
    _pausedManually = false;

    if (_observingLifecycle) {
      _resolvedBinding.removeObserver(this);
      _observingLifecycle = false;
    }

    _progress.parent = _staticAnimation;
    _controller?.dispose();
    _controller = null;
    _vsync = null;
  }
}

/// Shares a single [AmbientTickerController] with descendant components so
/// multiple painters or elements can synchronize to one ticker.
class AmbientMotionScope extends InheritedWidget {
  const AmbientMotionScope({
    super.key,
    required this.controller,
    required super.child,
  });

  /// Shared controller powering descendants inside this scope.
  final AmbientTickerController controller;

  /// Returns the nearest shared [AmbientTickerController], or `null` if absent.
  static AmbientTickerController? maybeControllerOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<AmbientMotionScope>()
        ?.controller;
  }

  /// Returns the nearest shared ambient [Animation], or `null` if absent.
  static Animation<double>? maybeProgressOf(BuildContext context) {
    return maybeControllerOf(context)?.progress;
  }

  @override
  bool updateShouldNotify(AmbientMotionScope oldWidget) {
    return controller != oldWidget.controller;
  }
}

/// Widget host that owns an [AmbientTickerController] and keeps it synchronized
/// with [TickerMode], [FitTrackMotionScope], `MediaQuery.disableAnimationsOf`,
/// and application lifecycle transitions.
class AmbientMotionHost extends StatefulWidget {
  const AmbientMotionHost({
    super.key,
    this.builder,
    this.child,
    this.visible = true,
    this.enabled = true,
    this.autoStart = true,
    this.duration = FitTrackMotion.ambient,
    this.reverse = false,
    this.staticProgress = FitTrackMotion.reducedMotionStaticProgress,
    this.isolateRepaint = true,
    this.observeAppLifecycle = true,
  }) : assert(
         builder != null || child != null,
         'AmbientMotionHost requires either builder or child.',
       ),
       assert(
         duration > Duration.zero,
         'AmbientMotionHost duration must be greater than zero.',
       );

  /// Optional builder receiving the shared ambient [Animation].
  ///
  /// Called on mount and configuration changes rather than every animation
  /// frame; pass the [Animation] to `CustomPaint(painter: ...(repaint: ...))`
  /// or a scoped `AnimatedBuilder`.
  final Widget Function(BuildContext context, Animation<double> progress)?
  builder;

  /// Static child subtree that can read the shared controller or progress via
  /// [AmbientMotionScope].
  final Widget? child;

  /// Explicit visibility gate (for example, active tab state in an
  /// `IndexedStack`).
  final bool visible;

  /// Whether ambient motion is enabled for this host.
  final bool enabled;

  /// Whether ambient motion starts automatically once mounted and eligible.
  final bool autoStart;

  /// Base cycle duration before any [FitTrackMotionScope] speed scaling.
  final Duration duration;

  /// Whether the repeating loop reverses direction at bounds.
  final bool reverse;

  /// Static fallback value held when reduced motion is active.
  final double staticProgress;

  /// Whether to wrap the hosted subtree in a [RepaintBoundary].
  final bool isolateRepaint;

  /// Whether to pause automatically when the app leaves [AppLifecycleState.resumed].
  final bool observeAppLifecycle;

  @override
  State<AmbientMotionHost> createState() => _AmbientMotionHostState();
}

class _AmbientMotionHostState extends State<AmbientMotionHost>
    with SingleTickerProviderStateMixin {
  late final AmbientTickerController _controller;

  bool _tickerModeEnabled = true;
  bool _routeIsCurrent = true;
  bool _reducedMotion = false;
  FitTrackMotionConfig? _scopeConfig;
  bool _initializedDependencies = false;

  @override
  void initState() {
    super.initState();
    _controller = AmbientTickerController(
      vsync: this,
      duration: widget.duration,
      reverse: widget.reverse,
      visible: widget.visible,
      enabled: widget.enabled,
      staticProgress: widget.staticProgress,
      observeAppLifecycle: widget.observeAppLifecycle,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tickerModeEnabled = TickerMode.of(context);
    _routeIsCurrent = ModalRoute.isCurrentOf(context) ?? true;
    _reducedMotion = FitTrackMotion.isReducedMotion(context);
    _scopeConfig = FitTrackMotionScope.maybeOf(context);
    _applyControllerConfiguration();
    if (!_initializedDependencies) {
      _initializedDependencies = true;
      if (widget.autoStart) {
        _controller.start();
      }
    }
  }

  @override
  void didUpdateWidget(covariant AmbientMotionHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    _applyControllerConfiguration();
    if (!oldWidget.autoStart && widget.autoStart) {
      _controller.start();
    } else if (oldWidget.autoStart && !widget.autoStart) {
      _controller.stop();
    }
  }

  void _applyControllerConfiguration() {
    final scopeEnabled = _scopeConfig?.ambientEnabled ?? true;
    final scopeSpeed = _scopeConfig?.ambientSpeed ?? FitTrackMotion.defaultAmbientSpeed;
    final effectiveDuration = FitTrackMotion.scaledAmbientDuration(
      widget.duration,
      speed: scopeSpeed,
    );
    _controller.configure(
      visible: widget.visible && _routeIsCurrent,
      enabled: widget.enabled && scopeEnabled,
      reducedMotion: _reducedMotion,
      tickerModeEnabled: _tickerModeEnabled,
      duration: effectiveDuration,
      reverse: widget.reverse,
      staticProgress: widget.staticProgress,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final content = AmbientMotionScope(
      controller: _controller,
      child: widget.builder != null
          ? widget.builder!(context, _controller.progress)
          : widget.child!,
    );
    if (!widget.isolateRepaint) {
      return content;
    }
    return RepaintBoundary(child: content);
  }
}
