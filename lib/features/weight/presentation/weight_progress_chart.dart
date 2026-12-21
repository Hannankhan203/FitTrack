import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../profile/domain/profile_values.dart';
import '../domain/weight_record.dart';
import 'weight_formatters.dart';

class WeightProgressChart extends StatefulWidget {
  const WeightProgressChart({
    required this.records,
    this.unit = WeightUnit.kg,
    super.key,
  });

  /// Chronological, real measurements only.
  final List<WeightRecord> records;

  /// Display unit for labels and accessibility summary.
  final WeightUnit unit;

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
    final date = MaterialLocalizations.of(context)
        .formatMediumDate(record.measuredOn);
    final firstDate = MaterialLocalizations.of(context)
        .formatMediumDate(widget.records.first.measuredOn);
    final lastDate = MaterialLocalizations.of(context)
        .formatMediumDate(widget.records.last.measuredOn);
    final theme = Theme.of(context);
    final textScaler = MediaQuery.textScalerOf(context);
    final axisInset = _axisInset(textScaler, widget.unit);
    final summary =
        'Weight history chart from $firstDate to $lastDate. Dates are horizontal; '
        'the vertical axis is a labeled focused scale in $unitName. '
        'Only saved measurements are shown, with no interpolated values. '
        '${widget.records.length} measurements. Tap a point to inspect it. '
        'Selected $date, ${selectedValue.toStringAsFixed(2)} $unitName.';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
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
              height: 190,
              child: CustomPaint(
                painter: _WeightChartPainter(
                  records: widget.records,
                  unit: widget.unit,
                  selectedIndex: selected,
                  color: theme.colorScheme.primary,
                  surfaceColor: theme.colorScheme.surface,
                  gridColor: theme.colorScheme.outlineVariant,
                  baselineColor: theme.colorScheme.outline.withValues(
                    alpha: 0.5,
                  ),
                  axisInset: axisInset,
                  textScaler: textScaler,
                  textStyle:
                      AppTypography.chartLabel(
                        color: theme.colorScheme.onSurfaceVariant,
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
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(top: AppSpacing.xs),
          child: Text(
            widget.records.length > 1
                ? 'Each dot is a saved measurement. Tap the chart to inspect a point; no values are interpolated between dates.'
                : 'Each dot is a saved measurement. No values are interpolated between dates.',
            key: const Key('weight_chart_guidance'),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
        ),
      ],
    );
  }

  double _axisInset(TextScaler scaler, WeightUnit unit) {
    final base = unit == WeightUnit.lb ? 56.0 : 46.0;
    final upper = unit == WeightUnit.lb ? 108.0 : 92.0;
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

class _WeightChartPainter extends CustomPainter {
  const _WeightChartPainter({
    required this.records,
    required this.unit,
    required this.selectedIndex,
    required this.color,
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
  final Color color;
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
    final minValue = values.reduce((a, b) => a < b ? a : b);
    final maxValue = values.reduce((a, b) => a > b ? a : b);
    final span = maxValue - minValue;
    final padding = span == 0 ? 0.5 : span * 0.1;
    final low = minValue - padding;
    final high = maxValue + padding;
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
    final haloPaint = Paint()..color = surfaceColor;
    final pointPaint = Paint()..color = color;
    final selectedPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    for (var index = 0; index < records.length; index++) {
      final firstDay = records.first.measuredOn;
      final lastDay = records.last.measuredOn;
      final duration = lastDay.difference(firstDay).inDays;
      final dateFraction = duration == 0
          ? index / (records.length - 1)
          : records[index].measuredOn.difference(firstDay).inDays / duration;
      final x = records.length == 1
          ? plot.center.dx
          : plot.left + plot.width * dateFraction;
      final y =
          plot.bottom - (values[index] - low) / (high - low) * plot.height;
      final point = Offset(x, y);
      final radius = index == selectedIndex ? 5.0 : 3.5;
      canvas.drawCircle(point, radius + 2, haloPaint);
      canvas.drawCircle(point, radius, pointPaint);
      if (index == selectedIndex) {
        canvas.drawCircle(point, 8.5, selectedPaint);
      }
    }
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
      oldDelegate.color != color ||
      oldDelegate.surfaceColor != surfaceColor ||
      oldDelegate.gridColor != gridColor ||
      oldDelegate.baselineColor != baselineColor ||
      oldDelegate.axisInset != axisInset ||
      oldDelegate.textScaler != textScaler ||
      oldDelegate.textStyle != textStyle;
}
