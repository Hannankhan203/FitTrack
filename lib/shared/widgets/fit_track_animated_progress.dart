import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../core/motion/fit_track_motion.dart';

double _normalizeProgress(double value) =>
    value.isFinite ? value.clamp(0.0, 1.0).toDouble() : 0.0;

bool _shouldSnapProgressMotion(BuildContext context) =>
    FitTrackMotion.isReducedMotion(context) ||
    !TickerMode.valuesOf(context).enabled;

/// Restrained, mid-flight retargetable animated wrapper around
/// [LinearProgressIndicator] for data-driven progress updates.
class FitTrackAnimatedLinearProgress extends StatefulWidget {
  const FitTrackAnimatedLinearProgress({
    required this.value,
    this.initialFromValue,
    this.initialFromColor,
    this.resetKey,
    this.indicatorKey,
    this.minHeight,
    this.borderRadius = BorderRadius.zero,
    this.color,
    this.useValueColor = false,
    this.backgroundColor,
    this.semanticsLabel,
    this.semanticsValue,
    this.duration = FitTrackMotion.normal,
    this.curve = FitTrackMotion.standard,
    this.onProgressChanged,
    super.key,
  });

  final double value;
  final double? initialFromValue;
  final Color? initialFromColor;
  final Object? resetKey;
  final Key? indicatorKey;
  final double? minHeight;
  final BorderRadiusGeometry borderRadius;
  final Color? color;
  final bool useValueColor;
  final Color? backgroundColor;
  final String? semanticsLabel;
  final String? semanticsValue;
  final Duration duration;
  final Curve curve;
  final ValueChanged<double>? onProgressChanged;

  @override
  State<FitTrackAnimatedLinearProgress> createState() =>
      _FitTrackAnimatedLinearProgressState();
}

class _FitTrackAnimatedLinearProgressState
    extends State<FitTrackAnimatedLinearProgress>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final CurvedAnimation _curvedAnimation;
  late double _fromValue;
  late double _targetValue;
  Color? _fromColor;
  Color? _targetColor;
  bool _initialized = false;
  bool _reducedOrDisabled = false;

  @override
  void initState() {
    super.initState();
    _targetValue = _normalizeProgress(widget.value);
    _fromValue = widget.initialFromValue == null
        ? _targetValue
        : _normalizeProgress(widget.initialFromValue!);
    _targetColor = widget.color;
    _fromColor = widget.initialFromColor ?? widget.color;
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
      value: 1.0,
    )..addListener(_notifyProgress);
    _curvedAnimation = CurvedAnimation(
      parent: _controller,
      curve: widget.curve,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final snap = _shouldSnapProgressMotion(context);
    if (!_initialized) {
      _initialized = true;
      _reducedOrDisabled = snap;
      if (snap) {
        _fromValue = _targetValue;
        _fromColor = _targetColor;
        _controller.value = 1.0;
      } else if ((_fromValue - _targetValue).abs() > 1e-6 ||
          (_fromColor != null &&
              _targetColor != null &&
              _fromColor != _targetColor)) {
        _controller.duration = FitTrackMotion.effectiveDuration(
          context,
          widget.duration,
        );
        _controller.forward(from: 0.0);
      } else {
        _controller.value = 1.0;
      }
      _notifyProgress();
      return;
    }

    if (snap != _reducedOrDisabled) {
      _reducedOrDisabled = snap;
      if (snap && (_controller.isAnimating || !_controller.isCompleted)) {
        _controller.stop();
        _fromValue = _targetValue;
        _fromColor = _targetColor;
        _controller.value = 1.0;
        _notifyProgress();
      }
    }
  }

  @override
  void didUpdateWidget(covariant FitTrackAnimatedLinearProgress oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextValue = _normalizeProgress(widget.value);
    final nextColor = widget.color;
    final reset = widget.resetKey != oldWidget.resetKey;
    final valueChanged = (nextValue - _targetValue).abs() > 1e-6;
    final colorChanged = nextColor != _targetColor;

    if (widget.curve != oldWidget.curve) {
      _curvedAnimation.curve = widget.curve;
    }

    if (reset) {
      _controller.stop();
      _fromValue = widget.initialFromValue == null
          ? nextValue
          : _normalizeProgress(widget.initialFromValue!);
      _targetValue = nextValue;
      _fromColor = widget.initialFromColor ?? nextColor;
      _targetColor = nextColor;
      if (_shouldSnapProgressMotion(context) ||
          ((_fromValue - _targetValue).abs() <= 1e-6 &&
              (_fromColor == _targetColor ||
                  _fromColor == null ||
                  _targetColor == null))) {
        _fromValue = _targetValue;
        _fromColor = _targetColor;
        _controller.value = 1.0;
      } else {
        _controller.duration = FitTrackMotion.effectiveDuration(
          context,
          widget.duration,
        );
        _controller.forward(from: 0.0);
      }
      _notifyProgress();
      return;
    }

    if (!valueChanged && !colorChanged) {
      return;
    }

    if (_shouldSnapProgressMotion(context)) {
      _controller.stop();
      _fromValue = nextValue;
      _targetValue = nextValue;
      _fromColor = nextColor;
      _targetColor = nextColor;
      _controller.value = 1.0;
      _notifyProgress();
      return;
    }

    final currentVal = _currentValue();
    final currentCol = _currentColor();
    _fromValue = currentVal;
    _targetValue = nextValue;
    _fromColor = currentCol ?? nextColor;
    _targetColor = nextColor;
    _controller.duration = FitTrackMotion.effectiveDuration(
      context,
      widget.duration,
    );
    _controller.forward(from: 0.0);
    _notifyProgress();
  }

  void _notifyProgress() {
    widget.onProgressChanged?.call(_currentValue());
  }

  double _currentValue() {
    if (_controller.isCompleted || _reducedOrDisabled) {
      return _targetValue;
    }
    return ui.lerpDouble(_fromValue, _targetValue, _curvedAnimation.value)!
        .clamp(0.0, 1.0)
        .toDouble();
  }

  Color? _currentColor() {
    if (_controller.isCompleted || _reducedOrDisabled) {
      return _targetColor;
    }
    if (_fromColor == null ||
        _targetColor == null ||
        _fromColor == _targetColor) {
      return _targetColor;
    }
    return Color.lerp(_fromColor, _targetColor, _curvedAnimation.value);
  }

  @override
  void dispose() {
    _controller.removeListener(_notifyProgress);
    _curvedAnimation.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _curvedAnimation,
      builder: (context, _) {
        final effectiveValue = _currentValue();
        final effectiveColor = _currentColor();
        return LinearProgressIndicator(
          key: widget.indicatorKey,
          value: effectiveValue,
          minHeight: widget.minHeight,
          borderRadius: widget.borderRadius,
          color: widget.useValueColor ? null : effectiveColor,
          valueColor: widget.useValueColor && effectiveColor != null
              ? AlwaysStoppedAnimation<Color>(effectiveColor)
              : null,
          backgroundColor: widget.backgroundColor,
          semanticsLabel: widget.semanticsLabel,
          semanticsValue: widget.semanticsValue,
        );
      },
    );
  }
}

/// Restrained, mid-flight retargetable animated wrapper around
/// [CircularProgressIndicator] for data-driven progress updates.
class FitTrackAnimatedCircularProgress extends StatefulWidget {
  const FitTrackAnimatedCircularProgress({
    required this.value,
    this.initialFromValue,
    this.resetKey,
    this.indicatorKey,
    this.color,
    this.backgroundColor,
    this.strokeWidth,
    this.semanticsLabel,
    this.semanticsValue,
    this.duration = FitTrackMotion.normal,
    this.curve = FitTrackMotion.standard,
    super.key,
  });

  final double value;
  final double? initialFromValue;
  final Object? resetKey;
  final Key? indicatorKey;
  final Color? color;
  final Color? backgroundColor;
  final double? strokeWidth;
  final String? semanticsLabel;
  final String? semanticsValue;
  final Duration duration;
  final Curve curve;

  @override
  State<FitTrackAnimatedCircularProgress> createState() =>
      _FitTrackAnimatedCircularProgressState();
}

class _FitTrackAnimatedCircularProgressState
    extends State<FitTrackAnimatedCircularProgress>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final CurvedAnimation _curvedAnimation;
  late double _fromValue;
  late double _targetValue;
  bool _initialized = false;
  bool _reducedOrDisabled = false;

  @override
  void initState() {
    super.initState();
    _targetValue = _normalizeProgress(widget.value);
    _fromValue = widget.initialFromValue == null
        ? _targetValue
        : _normalizeProgress(widget.initialFromValue!);
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
      value: 1.0,
    );
    _curvedAnimation = CurvedAnimation(
      parent: _controller,
      curve: widget.curve,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final snap = _shouldSnapProgressMotion(context);
    if (!_initialized) {
      _initialized = true;
      _reducedOrDisabled = snap;
      if (snap) {
        _fromValue = _targetValue;
        _controller.value = 1.0;
      } else if ((_fromValue - _targetValue).abs() > 1e-6) {
        _controller.duration = FitTrackMotion.effectiveDuration(
          context,
          widget.duration,
        );
        _controller.forward(from: 0.0);
      } else {
        _controller.value = 1.0;
      }
      return;
    }

    if (snap != _reducedOrDisabled) {
      _reducedOrDisabled = snap;
      if (snap && (_controller.isAnimating || !_controller.isCompleted)) {
        _controller.stop();
        _fromValue = _targetValue;
        _controller.value = 1.0;
      }
    }
  }

  @override
  void didUpdateWidget(covariant FitTrackAnimatedCircularProgress oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextValue = _normalizeProgress(widget.value);
    final reset = widget.resetKey != oldWidget.resetKey;
    final valueChanged = (nextValue - _targetValue).abs() > 1e-6;

    if (widget.curve != oldWidget.curve) {
      _curvedAnimation.curve = widget.curve;
    }

    if (reset) {
      _controller.stop();
      _fromValue = widget.initialFromValue == null
          ? nextValue
          : _normalizeProgress(widget.initialFromValue!);
      _targetValue = nextValue;
      if (_shouldSnapProgressMotion(context) ||
          (_fromValue - _targetValue).abs() <= 1e-6) {
        _fromValue = _targetValue;
        _controller.value = 1.0;
      } else {
        _controller.duration = FitTrackMotion.effectiveDuration(
          context,
          widget.duration,
        );
        _controller.forward(from: 0.0);
      }
      return;
    }

    if (!valueChanged) {
      return;
    }

    if (_shouldSnapProgressMotion(context)) {
      _controller.stop();
      _fromValue = nextValue;
      _targetValue = nextValue;
      _controller.value = 1.0;
      return;
    }

    _fromValue = _currentValue();
    _targetValue = nextValue;
    _controller.duration = FitTrackMotion.effectiveDuration(
      context,
      widget.duration,
    );
    _controller.forward(from: 0.0);
  }

  double _currentValue() {
    if (_controller.isCompleted || _reducedOrDisabled) {
      return _targetValue;
    }
    return ui.lerpDouble(_fromValue, _targetValue, _curvedAnimation.value)!
        .clamp(0.0, 1.0)
        .toDouble();
  }

  @override
  void dispose() {
    _curvedAnimation.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _curvedAnimation,
      builder: (context, _) {
        return CircularProgressIndicator(
          key: widget.indicatorKey,
          value: _currentValue(),
          color: widget.color,
          backgroundColor: widget.backgroundColor,
          strokeWidth: widget.strokeWidth,
          semanticsLabel: widget.semanticsLabel,
          semanticsValue: widget.semanticsValue,
        );
      },
    );
  }
}

/// Restrained, mid-flight retargetable scalar interpolator for changing summary
/// numbers such as calories, grams, steps, and milliliters.
class FitTrackAnimatedNumber extends StatefulWidget {
  const FitTrackAnimatedNumber({
    required this.value,
    required this.builder,
    this.initialFromValue,
    this.resetKey,
    this.duration = FitTrackMotion.normal,
    this.curve = FitTrackMotion.standard,
    this.onValueChanged,
    super.key,
  });

  final double value;
  final double? initialFromValue;
  final Object? resetKey;
  final Duration duration;
  final Curve curve;
  final ValueChanged<double>? onValueChanged;
  final Widget Function(BuildContext context, double value) builder;

  @override
  State<FitTrackAnimatedNumber> createState() => _FitTrackAnimatedNumberState();
}

class _FitTrackAnimatedNumberState extends State<FitTrackAnimatedNumber>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final CurvedAnimation _curvedAnimation;
  late double _fromValue;
  late double _targetValue;
  bool _initialized = false;
  bool _reducedOrDisabled = false;

  @override
  void initState() {
    super.initState();
    _targetValue = widget.value.isFinite ? widget.value : 0.0;
    _fromValue = widget.initialFromValue != null &&
            widget.initialFromValue!.isFinite
        ? widget.initialFromValue!
        : _targetValue;
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
      value: 1.0,
    )..addListener(_notifyValue);
    _curvedAnimation = CurvedAnimation(
      parent: _controller,
      curve: widget.curve,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final snap = _shouldSnapProgressMotion(context);
    if (!_initialized) {
      _initialized = true;
      _reducedOrDisabled = snap;
      if (snap) {
        _fromValue = _targetValue;
        _controller.value = 1.0;
      } else if ((_fromValue - _targetValue).abs() > 1e-6) {
        _controller.duration = FitTrackMotion.effectiveDuration(
          context,
          widget.duration,
        );
        _controller.forward(from: 0.0);
      } else {
        _controller.value = 1.0;
      }
      _notifyValue();
      return;
    }

    if (snap != _reducedOrDisabled) {
      _reducedOrDisabled = snap;
      if (snap && (_controller.isAnimating || !_controller.isCompleted)) {
        _controller.stop();
        _fromValue = _targetValue;
        _controller.value = 1.0;
        _notifyValue();
      }
    }
  }

  @override
  void didUpdateWidget(covariant FitTrackAnimatedNumber oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextValue = widget.value.isFinite ? widget.value : 0.0;
    final reset = widget.resetKey != oldWidget.resetKey;
    final changed = (nextValue - _targetValue).abs() > 1e-6;

    if (widget.curve != oldWidget.curve) {
      _curvedAnimation.curve = widget.curve;
    }

    if (reset) {
      _controller.stop();
      _fromValue = widget.initialFromValue != null &&
              widget.initialFromValue!.isFinite
          ? widget.initialFromValue!
          : nextValue;
      _targetValue = nextValue;
      if (_shouldSnapProgressMotion(context) ||
          (_fromValue - _targetValue).abs() <= 1e-6) {
        _fromValue = _targetValue;
        _controller.value = 1.0;
      } else {
        _controller.duration = FitTrackMotion.effectiveDuration(
          context,
          widget.duration,
        );
        _controller.forward(from: 0.0);
      }
      _notifyValue();
      return;
    }

    if (!changed) {
      return;
    }

    if (_shouldSnapProgressMotion(context)) {
      _controller.stop();
      _fromValue = nextValue;
      _targetValue = nextValue;
      _controller.value = 1.0;
      _notifyValue();
      return;
    }

    _fromValue = _currentValue();
    _targetValue = nextValue;
    _controller.duration = FitTrackMotion.effectiveDuration(
      context,
      widget.duration,
    );
    _controller.forward(from: 0.0);
    _notifyValue();
  }

  void _notifyValue() {
    widget.onValueChanged?.call(_currentValue());
  }

  double _currentValue() {
    if (_controller.isCompleted || _reducedOrDisabled) {
      return _targetValue;
    }
    return ui.lerpDouble(_fromValue, _targetValue, _curvedAnimation.value)!;
  }

  @override
  void dispose() {
    _controller.removeListener(_notifyValue);
    _curvedAnimation.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _curvedAnimation,
      builder: (context, _) => widget.builder(context, _currentValue()),
    );
  }
}

/// Restrained fade switcher for goal completion badges and status transitions.
/// Automatically resolves to [Duration.zero] when reduced motion or a disabled
/// [TickerMode] is active.
class FitTrackAnimatedStateSwitch extends StatelessWidget {
  const FitTrackAnimatedStateSwitch({
    required this.child,
    this.duration = FitTrackMotion.fast,
    this.alignment = AlignmentDirectional.centerStart,
    super.key,
  });

  final Widget child;
  final Duration duration;
  final AlignmentGeometry alignment;

  @override
  Widget build(BuildContext context) {
    final effectiveDuration = _shouldSnapProgressMotion(context)
        ? Duration.zero
        : FitTrackMotion.effectiveDuration(context, duration);
    return AnimatedSwitcher(
      duration: effectiveDuration,
      reverseDuration: effectiveDuration,
      switchInCurve: FitTrackMotion.entrance,
      switchOutCurve: FitTrackMotion.standard,
      layoutBuilder: (currentChild, previousChildren) => Stack(
        alignment: alignment,
        children: [
          ...previousChildren,
          ?currentChild,
        ],
      ),
      child: child,
    );
  }
}
