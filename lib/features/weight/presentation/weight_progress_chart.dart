import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_semantic_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../profile/domain/profile_values.dart';
import '../domain/weight_record.dart';
import 'weight_formatters.dart';

class WeightProgressChart extends StatefulWidget {
  const WeightProgressChart({
    required this.records,
    this.unit = WeightUnit.kg,
    this.targetWeightKg,
    this.baselineWeightKg,
    this.baselineLabel,
    this.chartHeight = 190,
    super.key,
  });

  /// Chronological, real measurements only.
  final List<WeightRecord> records;

  /// Display unit for labels and accessibility summary.
  final WeightUnit unit;

  /// Optional user-configured target weight in canonical kilograms.
  final double? targetWeightKg;

  /// Optional resolved starting-baseline weight in canonical kilograms.
  /// Must never be fabricated when unavailable.
  final double? baselineWeightKg;

  /// Optional provenance label describing [baselineWeightKg].
  final String? baselineLabel;

  /// Plot height in logical pixels.
  final double chartHeight;

  @override
  State<WeightProgressChart> createState() => _WeightProgressChartState();
}

class _WeightProgressChartState extends State<WeightProgressChart> {
  int? _selectedIndex;

  @override
  void didUpdateWidget(covariant WeightProgressChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.records != widget.records) _selectedIndex = null;
  }

  @override
  Widget build(BuildContext context) {
    if (widget.records.isEmpty) {
      return Semantics(
        label: 'No saved weight measurements to chart.',
        child: const SizedBox(
          height: 180,
          child: Center(child: Text('No measurements in this period.')),
        ),
      );
    }
    final selected = (_selectedIndex ?? widget.records.length - 1).clamp(
      0,
      widget.records.length - 1,
    );
    final record = widget.records[selected];
    final unitSuffix = weightUnitSuffix(widget.unit);
    final unitName = weightUnitName(widget.unit);
    final selectedValue = weightValueInUnit(record.weightKg, widget.unit);
    final targetDisplay = widget.targetWeightKg != null &&
            widget.targetWeightKg!.isFinite
        ? weightValueInUnit(widget.targetWeightKg!, widget.unit)
        : null;
    final baselineDisplay = widget.baselineWeightKg != null &&
            widget.baselineWeightKg!.isFinite
        ? weightValueInUnit(widget.baselineWeightKg!, widget.unit)
        : null;
    final date = MaterialLocalizations.of(context)
        .formatMediumDate(record.measuredOn);
    final firstDate = MaterialLocalizations.of(context)
        .formatMediumDate(widget.records.first.measuredOn);
    final lastDate = MaterialLocalizations.of(context)
        .formatMediumDate(widget.records.last.measuredOn);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final semantic = theme.extension<AppSemanticColors>();
    final targetColor = semantic?.success ?? colors.tertiary;
    final baselineColor = colors.secondary;
    final textScaler = MediaQuery.textScalerOf(context);
    final axisInset = _axisInset(textScaler, widget.unit);
    final targetSummary = targetDisplay == null
        ? ''
        : ' Target weight reference: ${targetDisplay.toStringAsFixed(2)} $unitName.';
    final baselineText = widget.baselineLabel ?? 'Starting baseline';
    final baselineSummary = baselineDisplay == null
        ? ''
        : ' $baselineText reference: ${baselineDisplay.toStringAsFixed(2)} $unitName.';
    final summary =
        'Weight history chart from $firstDate to $lastDate. Dates are horizontal; '
        'the vertical axis is a labeled focused scale in $unitName. '
        '${widget.records.length > 1 ? 'Saved measurements are connected chronologically without estimating intermediate days.' : 'Only one saved measurement is available; no trend line is drawn.'} '
        '${widget.records.length} ${widget.records.length == 1 ? 'measurement' : 'measurements'}. '
        'Tap a point to inspect it. '
        'Selected $date, ${selectedValue.toStringAsFixed(2)} $unitName.'
        '$targetSummary$baselineSummary';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          key: const Key('weight_chart_legend'),
          spacing: AppSpacing.md,
          runSpacing: AppSpacing.xs,
          children: [
            _WeightLegendItem(
              color: colors.primary,
              label: widget.records.length > 1
                  ? 'Saved measurements'
                  : 'Saved measurement',
              kind: widget.records.length > 1
                  ? _WeightLegendKind.linePoint
                  : _WeightLegendKind.point,
            ),
            if (targetDisplay != null)
              _WeightLegendItem(
                key: const Key('weight_chart_target_legend'),
                color: targetColor,
                label:
                    'Target · ${targetDisplay.toStringAsFixed(1)} $unitSuffix',
                kind: _WeightLegendKind.dashed,
              ),
            if (baselineDisplay != null)
              _WeightLegendItem(
                key: const Key('weight_chart_baseline_legend'),
                color: baselineColor,
                label:
                    '$baselineText · ${baselineDisplay.toStringAsFixed(1)} $unitSuffix',
                kind: _WeightLegendKind.dotted,
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        Semantics(
          key: const Key('weight_chart_semantics'),
          container: true,
          label: summary,
          child: GestureDetector(
            key: const Key('weight_chart_plot'),
            behavior: HitTestBehavior.opaque,
            onTapUp: widget.records.length < 2
                ? null
                : (details) {
                    final box = context.findRenderObject() as RenderBox;
                    final local = box.globalToLocal(details.globalPosition);
                    final index = _nearestIndex(
                      local.dx,
                      box.size.width,
                      axisInset,
                    );
                    setState(() => _selectedIndex = index);
                  },
            child: SizedBox(
              height: widget.chartHeight,
              child: CustomPaint(
                painter: _WeightChartPainter(
                  records: widget.records,
                  unit: widget.unit,
                  selectedIndex: selected,
                  targetValue: targetDisplay,
                  baselineValue: baselineDisplay,
                  color: colors.primary,
                  targetColor: targetColor,
                  baselineRefColor: baselineColor,
                  surfaceColor: colors.surface,
                  gridColor: colors.outlineVariant,
                  baselineColor: colors.outline.withValues(alpha: 0.5),
                  axisInset: axisInset,
                  textScaler: textScaler,
                  textStyle:
                      AppTypography.chartLabel(
                        color: colors.onSurfaceVariant,
                        fontSize: 11,
                      ).copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                ),
                child: const SizedBox.expand(),
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          '$date · ${selectedValue.toStringAsFixed(2)} $unitSuffix',
          key: const Key('weight_chart_selected_value'),
          textAlign: TextAlign.center,
          style: theme.textTheme.titleSmall?.copyWith(
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        if (widget.records.length == 1)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xs),
            child: Text(
              'One measurement is available. Add another measurement to compare change over time.',
              key: const Key('weight_chart_single_point'),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(top: AppSpacing.xs),
          child: Text(
            widget.records.length > 1
                ? 'Line connects saved measurements chronologically. Tap the chart to inspect a point; intermediate dates are not estimated.'
                : 'Single dot shows your saved measurement; no trend line is inferred.',
            key: const Key('weight_chart_guidance'),
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
        ),
      ],
    );
  }

  double _axisInset(TextScaler scaler, WeightUnit unit) {
    final base = unit == WeightUnit.lb ? 58.0 : 48.0;
    final upper = unit == WeightUnit.lb ? 110.0 : 94.0;
    return (base * (scaler.scale(11) / 11)).clamp(base, upper).toDouble();
  }

  int _nearestIndex(double x, double width, double axisInset) {
    if (widget.records.length < 2) return 0;
    const right = 12.0;
    final fraction = ((x - axisInset) / (width - axisInset - right)).clamp(
      0.0,
      1.0,
    );
    final first = widget.records.first.measuredOn;
    final duration = widget.records.last.measuredOn.difference(first).inDays;
    if (duration <= 0) return (fraction * (widget.records.length - 1)).round();
    final selectedDay = duration * fraction;
    var nearestIndex = 0;
    var nearestDistance = double.infinity;
    for (var index = 0; index < widget.records.length; index++) {
      final day = widget.records[index].measuredOn.difference(first).inDays;
      final distance = (day - selectedDay).abs();
      if (distance < nearestDistance) {
        nearestDistance = distance;
        nearestIndex = index;
      }
    }
    return nearestIndex;
  }
}

enum _WeightLegendKind { point, linePoint, dashed, dotted }

class _WeightLegendItem extends StatelessWidget {
  const _WeightLegendItem({
    required this.color,
    required this.label,
    required this.kind,
    super.key,
  });

  final Color color;
  final String label;
  final _WeightLegendKind kind;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      label: label,
      child: ExcludeSemantics(
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: AppSpacing.xs,
          children: [
            SizedBox(
              width: 22,
              height: 12,
              child: CustomPaint(
                painter: _WeightLegendPainter(color: color, kind: kind),
              ),
            ),
            Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WeightLegendPainter extends CustomPainter {
  const _WeightLegendPainter({required this.color, required this.kind});

  final Color color;
  final _WeightLegendKind kind;

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height / 2;
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    switch (kind) {
      case _WeightLegendKind.point:
        canvas.drawCircle(Offset(size.width / 2, cy), 3.5, paint);
      case _WeightLegendKind.linePoint:
        canvas.drawLine(Offset(0, cy), Offset(size.width, cy), paint);
        canvas.drawCircle(Offset(size.width / 2, cy), 3.25, paint);
      case _WeightLegendKind.dashed:
        for (var x = 0.0; x < size.width; x += 8) {
          canvas.drawLine(
            Offset(x, cy),
            Offset(math.min(x + 5, size.width), cy),
            paint,
          );
        }
      case _WeightLegendKind.dotted:
        for (var x = 1.5; x < size.width; x += 5) {
          canvas.drawCircle(Offset(x, cy), 1.35, paint);
        }
    }
  }

  @override
  bool shouldRepaint(covariant _WeightLegendPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.kind != kind;
}

class _WeightChartPainter extends CustomPainter {
  const _WeightChartPainter({
    required this.records,
    required this.unit,
    required this.selectedIndex,
    required this.targetValue,
    required this.baselineValue,
    required this.color,
    required this.targetColor,
    required this.baselineRefColor,
    required this.surfaceColor,
    required this.gridColor,
    required this.baselineColor,
    required this.axisInset,
    required this.textScaler,
    required this.textStyle,
  });

  final List<WeightRecord> records;
  final WeightUnit unit;
  final int selectedIndex;
  final double? targetValue;
  final double? baselineValue;
  final Color color;
  final Color targetColor;
  final Color baselineRefColor;
  final Color surfaceColor;
  final Color gridColor;
  final Color baselineColor;
  final double axisInset;
  final TextScaler textScaler;
  final TextStyle? textStyle;

  @override
  void paint(Canvas canvas, Size size) {
    if (records.isEmpty || size.width <= 0 || size.height <= 0) return;
    const right = 12.0;
    const top = 12.0;
    const bottom = 24.0;
    final plot = Rect.fromLTRB(
      axisInset,
      top,
      size.width - right,
      size.height - bottom,
    );
    if (plot.width <= 0 || plot.height <= 0) return;
    final unitSuffix = weightUnitSuffix(unit);
    final values = records
        .map((r) => weightValueInUnit(r.weightKg, unit))
        .toList();
    final scaleValues = <double>[
      ...values,
      if (targetValue != null) targetValue!,
      if (baselineValue != null) baselineValue!,
    ];
    final minValue = scaleValues.reduce((a, b) => a < b ? a : b);
    final maxValue = scaleValues.reduce((a, b) => a > b ? a : b);
    final span = maxValue - minValue;
    final padding = span == 0 ? 0.5 : span * 0.12;
    final low = minValue - padding;
    final high = maxValue + padding;

    double yFor(double v) =>
        plot.bottom - (v - low) / (high - low) * plot.height;

    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    final basePaint = Paint()
      ..color = baselineColor
      ..strokeWidth = 1.25;
    for (var line = 0; line < 3; line++) {
      final y = plot.top + plot.height * line / 2;
      canvas.drawLine(
        Offset(plot.left, y),
        Offset(plot.right, y),
        line == 2 ? basePaint : gridPaint,
      );
      _drawText(
        canvas,
        '${(high - (high - low) * line / 2).toStringAsFixed(1)} $unitSuffix',
        Offset(0, y - 7),
        maxWidth: axisInset - 4,
        align: TextAlign.right,
      );
    }

    // Starting baseline reference line (dotted) when available.
    if (baselineValue != null) {
      final by = yFor(baselineValue!).clamp(plot.top, plot.bottom);
      final dotPaint = Paint()..color = baselineRefColor.withValues(alpha: 0.85);
      for (var x = plot.left + 2; x < plot.right; x += 6) {
        canvas.drawCircle(Offset(x, by), 1.35, dotPaint);
      }
    }

    // Target weight reference line (dashed) when configured.
    if (targetValue != null) {
      final ty = yFor(targetValue!).clamp(plot.top, plot.bottom);
      final dashPaint = Paint()
        ..color = targetColor
        ..strokeWidth = 1.85
        ..strokeCap = StrokeCap.round;
      for (var x = plot.left; x < plot.right; x += 10) {
        canvas.drawLine(
          Offset(x, ty),
          Offset(math.min(x + 6, plot.right), ty),
          dashPaint,
        );
      }
    }

    // Compute chronological measurement coordinates.
    final points = <Offset>[];
    final firstDay = records.first.measuredOn;
    final lastDay = records.last.measuredOn;
    final duration = lastDay.difference(firstDay).inDays;
    for (var index = 0; index < records.length; index++) {
      final dateFraction = duration == 0
          ? (records.length == 1 ? 0.5 : index / (records.length - 1))
          : records[index].measuredOn.difference(firstDay).inDays / duration;
      final x = records.length == 1
          ? plot.center.dx
          : plot.left + plot.width * dateFraction;
      points.add(Offset(x, yFor(values[index])));
    }

    // Connect valid measurements ONLY when 2+ points exist.
    if (points.length >= 2) {
      final path = Path()..moveTo(points.first.dx, points.first.dy);
      for (var i = 1; i < points.length; i++) {
        path.lineTo(points[i].dx, points[i].dy);
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.25
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }

    // Draw individual saved measurement markers.
    final haloPaint = Paint()..color = surfaceColor;
    final pointPaint = Paint()..color = color;
    final selectedPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    for (var index = 0; index < points.length; index++) {
      final point = points[index];
      final radius = index == selectedIndex ? 5.0 : 3.75;
      canvas.drawCircle(point, radius + 2, haloPaint);
      canvas.drawCircle(point, radius, pointPaint);
      if (index == selectedIndex) {
        canvas.drawCircle(point, 8.5, selectedPaint);
      }
    }

    if (records.length == 1) {
      _drawText(
        canvas,
        _shortDate(records.first.measuredOn),
        Offset(plot.center.dx - 32, plot.bottom + 5),
        maxWidth: 64,
        align: TextAlign.center,
      );
    } else {
      _drawText(
        canvas,
        _shortDate(records.first.measuredOn),
        Offset(plot.left, plot.bottom + 5),
      );
      _drawText(
        canvas,
        _shortDate(records.last.measuredOn),
        Offset(plot.right - 64, plot.bottom + 5),
        maxWidth: 64,
        align: TextAlign.right,
      );
    }
  }

  String _shortDate(DateTime value) {
    final includeYear =
        records.first.measuredOn.year != records.last.measuredOn.year;
    return includeYear
        ? '${value.month}/${value.day}/${value.year % 100}'
        : '${value.month}/${value.day}';
  }

  void _drawText(
    Canvas canvas,
    String text,
    Offset offset, {
    double maxWidth = 100,
    TextAlign align = TextAlign.left,
  }) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: textStyle),
      textDirection: TextDirection.ltr,
      textAlign: align,
      textScaler: textScaler,
      maxLines: 1,
    )..layout(maxWidth: maxWidth);
    painter.paint(canvas, offset);
  }

  @override
  bool shouldRepaint(covariant _WeightChartPainter oldDelegate) =>
      oldDelegate.records != records ||
      oldDelegate.unit != unit ||
      oldDelegate.selectedIndex != selectedIndex ||
      oldDelegate.targetValue != targetValue ||
      oldDelegate.baselineValue != baselineValue ||
      oldDelegate.color != color ||
      oldDelegate.targetColor != targetColor ||
      oldDelegate.baselineRefColor != baselineRefColor ||
      oldDelegate.surfaceColor != surfaceColor ||
      oldDelegate.gridColor != gridColor ||
      oldDelegate.baselineColor != baselineColor ||
      oldDelegate.axisInset != axisInset ||
      oldDelegate.textScaler != textScaler ||
      oldDelegate.textStyle != textStyle;
}
