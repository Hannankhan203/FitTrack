import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../domain/calendar_timeline_series.dart';
import '../domain/goal_completion_analytics.dart';

/// How values relative to [ProgressTimelineChart.target] are highlighted.
enum TimelineHighlightMode {
  /// Legacy mode highlighting bars strictly above target. Preserved for
  /// backward compatibility; nutrition trends now use [atOrAboveTarget].
  aboveTarget,

  /// Highlight bars meeting or exceeding target (unified daily goals).
  atOrAboveTarget,
}

/// Reusable, calendar-aligned bar chart for Progress sections.
///
/// Missing slots (`value == null`) remain explicitly spaced along the calendar
/// timeline with a faint hollow baseline dash so they are visually distinct
/// from recorded explicit zero values (`value == 0`).
class ProgressTimelineChart extends StatefulWidget {
  const ProgressTimelineChart({
    required this.series,
    required this.color,
    required this.unit,
    required this.seriesLabel,
    this.target,
    this.targetColor,
    this.highlightColor,
    this.highlightMode = TimelineHighlightMode.atOrAboveTarget,
    this.goalMetric,
    this.showOverTargetDetail = false,
    this.integer = false,
    this.emptyMessage = 'No recorded entries in this range.',
    this.semanticsKey,
    this.semanticsLabel,
    this.formatValue,
    this.formatIncludesUnit = false,
    this.missingSlotLabel = 'no recorded data',
    this.showSelectedReadout = true,
    this.height = 176,
    this.onBucketSelected,
    super.key,
  });

  final CalendarTimelineSeries series;
  final Color color;
  final String unit;
  final String seriesLabel;
  final double? target;
  final Color? targetColor;
  final Color? highlightColor;
  final TimelineHighlightMode highlightMode;

  /// Optional shared domain metric evaluator. When provided, target
  /// comparisons reuse [DailyProgressGoalMetric.evaluate] (including
  /// [kGoalComparisonEpsilon] tolerance) and readout text uses unified
  /// `met` / `not met` wording.
  final DailyProgressGoalMetric? goalMetric;

  /// When true alongside [goalMetric] and [TimelineHighlightMode.atOrAboveTarget],
  /// selected-period readouts neutrally append `over target` when strictly
  /// above target while keeping completion status as `met`.
  final bool showOverTargetDetail;
  final bool integer;
  final String emptyMessage;
  final Key? semanticsKey;
  final String? semanticsLabel;
  final String Function(double value)? formatValue;
  final bool formatIncludesUnit;
  final String missingSlotLabel;
  final bool showSelectedReadout;
  final double height;
  final ValueChanged<CalendarTimelineBucket>? onBucketSelected;

  @override
  State<ProgressTimelineChart> createState() => _ProgressTimelineChartState();
}

class _ProgressTimelineChartState extends State<ProgressTimelineChart> {
  int? _selectedIndex;

  @override
  void didUpdateWidget(covariant ProgressTimelineChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.series.buckets.length != widget.series.buckets.length ||
        oldWidget.series.start != widget.series.start ||
        oldWidget.series.end != widget.series.end ||
        oldWidget.series.aggregation != widget.series.aggregation) {
      _selectedIndex = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final buckets = widget.series.buckets;

    if (buckets.isEmpty || !widget.series.hasAnyData) {
      return Semantics(
        key: widget.semanticsKey,
        container: true,
        label:
            widget.semanticsLabel ??
            '${widget.seriesLabel}. ${widget.emptyMessage}',
        child: SizedBox(
          height: 88,
          child: Center(
            child: Text(
              widget.emptyMessage,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
        ),
      );
    }

    final textScaler = MediaQuery.textScalerOf(context);
    final labelFontSize = textScaler.scale(10).clamp(10.0, 17.0).toDouble();
    final axis = CalendarTimelineAxis.forSeries(
      values: buckets.map((b) => b.value),
      target: widget.target,
      integer: widget.integer,
    );
    final textStyle = AppTypography.chartLabel(
      color: colors.onSurfaceVariant,
      fontSize: labelFontSize,
    ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]);

    final yPainters = [
      for (final label in axis.labels)
        TextPainter(
          text: TextSpan(text: label, style: textStyle),
          textDirection: TextDirection.ltr,
          maxLines: 1,
        )..layout(),
    ];
    final widestY = yPainters.fold<double>(
      0,
      (maxWidth, p) => math.max(maxWidth, p.width),
    );
    final axisInset = math.max(38.0, widestY + 10.0);

    final localizations = MaterialLocalizations.of(context);
    final crossesYear = widget.series.start.year != widget.series.end.year;
    final dateLabels = [
      for (final bucket in buckets)
        _bucketShortLabel(localizations, bucket, crossesYear),
    ];

    final effectiveSemantics =
        widget.semanticsLabel ?? _defaultSemanticsLabel(localizations, buckets);
    final selectedBucket =
        _selectedIndex != null && _selectedIndex! < buckets.length
        ? buckets[_selectedIndex!]
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          key: widget.semanticsKey,
          container: true,
          label: effectiveSemantics,
          child: ExcludeSemantics(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth.isFinite
                    ? constraints.maxWidth
                    : 300.0;
                final chartHeight = math.max(
                  widget.height,
                  136.0 + labelFontSize * 2.8,
                );
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (details) {
                    const right = 8.0;
                    final plotWidth = math.max(1.0, width - axisInset - right);
                    final localX = details.localPosition.dx - axisInset;
                    if (localX < 0 || localX > plotWidth) return;
                    final index = (localX / (plotWidth / buckets.length))
                        .floor()
                        .clamp(0, buckets.length - 1);
                    setState(() => _selectedIndex = index);
                    widget.onBucketSelected?.call(buckets[index]);
                  },
                  child: SizedBox(
                    width: width,
                    height: chartHeight,
                    child: CustomPaint(
                      painter: _TimelineBarPainter(
                        buckets: buckets,
                        axis: axis,
                        color: widget.color,
                        target: widget.target,
                        targetColor: widget.targetColor ?? colors.tertiary,
                        highlightColor: widget.highlightColor,
                        highlightMode: widget.highlightMode,
                        goalMetric: widget.goalMetric,
                        selectedIndex: _selectedIndex,
                        labelColor: colors.onSurfaceVariant,
                        gridColor: colors.outlineVariant.withValues(alpha: 0.7),
                        baselineColor: colors.outline.withValues(alpha: 0.8),
                        missingMarkColor: colors.outlineVariant,
                        textStyle: textStyle,
                        yPainters: yPainters,
                        axisInset: axisInset,
                        dateLabels: dateLabels,
                        labelFontSize: labelFontSize,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        if (widget.showSelectedReadout && selectedBucket != null) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(
            _selectedReadoutText(localizations, selectedBucket),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurface,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ],
    );
  }

  String _formatVal(double value) {
    if (widget.formatValue != null) return widget.formatValue!(value);
    if (widget.integer) return value.round().toString();
    return value == value.roundToDouble()
        ? value.toStringAsFixed(0)
        : value.toStringAsFixed(1);
  }

  String _formatValWithUnit(double value) {
    final formatted = _formatVal(value);
    return widget.formatIncludesUnit || widget.unit.isEmpty
        ? formatted
        : '$formatted ${widget.unit}';
  }

  String _bucketShortLabel(
    MaterialLocalizations localizations,
    CalendarTimelineBucket bucket,
    bool crossesYear,
  ) {
    final start = DateTime(
      bucket.start.year,
      bucket.start.month,
      bucket.start.day,
    );
    return crossesYear
        ? localizations.formatShortDate(start)
        : '${start.month}/${start.day}';
  }

  String _bucketRangeLabel(
    MaterialLocalizations localizations,
    CalendarTimelineBucket bucket,
  ) {
    final start = DateTime(
      bucket.start.year,
      bucket.start.month,
      bucket.start.day,
    );
    if (bucket.isSingleDay) return localizations.formatMediumDate(start);
    final end = DateTime(bucket.end.year, bucket.end.month, bucket.end.day);
    return '${localizations.formatShortMonthDay(start)}–${localizations.formatShortMonthDay(end)}';
  }

  String _selectedReadoutText(
    MaterialLocalizations localizations,
    CalendarTimelineBucket bucket,
  ) {
    final dateText = _bucketRangeLabel(localizations, bucket);
    if (!bucket.hasData) return '$dateText · ${widget.missingSlotLabel}';
    final valText = _formatValWithUnit(bucket.value!);
    if (widget.target == null) return '$dateText · $valText';
    if (widget.highlightMode == TimelineHighlightMode.aboveTarget) {
      final status = bucket.isAbove(widget.target)
          ? 'above target'
          : 'within target';
      return '$dateText · $valText ($status)';
    }
    if (widget.goalMetric case final metric?) {
      final evaluated = metric.evaluate(
        actual: bucket.value!,
        target: widget.target,
      );
      if (evaluated == DailyProgressGoalStatus.unavailable) {
        return '$dateText · $valText';
      }
      final isOver =
          widget.showOverTargetDetail &&
          (bucket.value! - widget.target!) > kGoalComparisonEpsilon;
      final status = evaluated.isAchieved
          ? (isOver ? 'met · over target' : 'met')
          : 'not met';
      return '$dateText · $valText ($status)';
    }
    final status = bucket.isAtOrAbove(widget.target)
        ? 'target met'
        : 'below target';
    return '$dateText · $valText ($status)';
  }

  String _defaultSemanticsLabel(
    MaterialLocalizations localizations,
    List<CalendarTimelineBucket> buckets,
  ) {
    final granularity = widget.series.aggregation == TimelineAggregation.weekly
        ? 'weekly'
        : 'daily';
    final entries = buckets
        .map((bucket) {
          final dateText = _bucketRangeLabel(localizations, bucket);
          if (!bucket.hasData) return '$dateText: ${widget.missingSlotLabel}';
          final valueText = _formatValWithUnit(bucket.value!);
          return '$dateText: $valueText';
        })
        .join('; ');
    final targetText = widget.target == null
        ? ''
        : ' Dashed target line at ${_formatValWithUnit(widget.target!)}.';
    return '${widget.seriesLabel} ($granularity timeline). '
        '${widget.series.recordedBucketCount} recorded, '
        '${widget.series.missingBucketCount} with no data. '
        '$entries.$targetText';
  }
}

class _TimelineBarPainter extends CustomPainter {
  const _TimelineBarPainter({
    required this.buckets,
    required this.axis,
    required this.color,
    required this.target,
    required this.targetColor,
    required this.highlightColor,
    required this.highlightMode,
    this.goalMetric,
    required this.selectedIndex,
    required this.labelColor,
    required this.gridColor,
    required this.baselineColor,
    required this.missingMarkColor,
    required this.textStyle,
    required this.yPainters,
    required this.axisInset,
    required this.dateLabels,
    required this.labelFontSize,
  });

  final List<CalendarTimelineBucket> buckets;
  final CalendarTimelineAxis axis;
  final Color color;
  final double? target;
  final Color targetColor;
  final Color? highlightColor;
  final TimelineHighlightMode highlightMode;
  final DailyProgressGoalMetric? goalMetric;
  final int? selectedIndex;
  final Color labelColor;
  final Color gridColor;
  final Color baselineColor;
  final Color missingMarkColor;
  final TextStyle textStyle;
  final List<TextPainter> yPainters;
  final double axisInset;
  final List<String> dateLabels;
  final double labelFontSize;

  @override
  void paint(Canvas canvas, Size size) {
    if (buckets.isEmpty || size.width <= 0 || size.height <= 0) return;
    final left = axisInset;
    const right = 8.0;
    final top = math.max(10.0, labelFontSize * 0.7);
    final bottom = labelFontSize * 1.6 + 10.0;
    final plotWidth = math.max(1.0, size.width - left - right);
    final plotHeight = math.max(1.0, size.height - top - bottom);
    final baseY = top + plotHeight;

    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    final baselinePaint = Paint()
      ..color = baselineColor
      ..strokeWidth = 1.25;

    for (var i = 0; i <= axis.divisions; i++) {
      final y = top + plotHeight * i / axis.divisions;
      final isBase = i == axis.divisions;
      canvas.drawLine(
        Offset(left, y),
        Offset(left + plotWidth, y),
        isBase ? baselinePaint : gridPaint,
      );
      final painter = yPainters[i];
      painter.paint(
        canvas,
        Offset(left - 6 - painter.width, y - painter.height / 2),
      );
    }

    final slotWidth = plotWidth / buckets.length;
    final barWidth = (slotWidth * 0.62).clamp(3.0, 22.0).toDouble();
    final scale = axis.max <= 0 ? 1.0 : axis.max;

    final missingDashPaint = Paint()
      ..color = missingMarkColor
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;

    for (var i = 0; i < buckets.length; i++) {
      final bucket = buckets[i];
      final centerX = left + slotWidth * (i + 0.5);
      final isSelected = selectedIndex == i;

      if (isSelected) {
        canvas.drawRect(
          Rect.fromLTWH(left + slotWidth * i, top, slotWidth, plotHeight),
          Paint()..color = color.withValues(alpha: 0.08),
        );
      }

      if (!bucket.hasData) {
        // Explicit missing slot: subtle short dashed mark below/on baseline,
        // visually distinct from a recorded zero bar.
        final halfDash = math.min(barWidth * 0.4, 4.0);
        canvas.drawLine(
          Offset(centerX - halfDash, baseY + 2.5),
          Offset(centerX + halfDash, baseY + 2.5),
          missingDashPaint,
        );
        continue;
      }

      final value = bucket.value!;
      final isHighlighted =
          highlightColor != null &&
          target != null &&
          (highlightMode == TimelineHighlightMode.aboveTarget
              ? bucket.isAbove(target)
              : (goalMetric != null
                    ? goalMetric!
                          .evaluate(actual: value, target: target)
                          .isAchieved
                    : bucket.isAtOrAbove(target)));
      final barColor = isHighlighted ? highlightColor! : color;

      if (value == 0) {
        // Explicit recorded 0: crisp flat pill directly on the baseline.
        final zeroRect = RRect.fromRectAndRadius(
          Rect.fromLTWH(centerX - barWidth / 2, baseY - 3, barWidth, 3),
          const Radius.circular(1.5),
        );
        canvas.drawRRect(zeroRect, Paint()..color = barColor);
        continue;
      }

      final barHeight = (value / scale * plotHeight)
          .clamp(3.0, plotHeight)
          .toDouble();
      final rect = RRect.fromRectAndCorners(
        Rect.fromLTWH(
          centerX - barWidth / 2,
          baseY - barHeight,
          barWidth,
          barHeight,
        ),
        topLeft: const Radius.circular(3),
        topRight: const Radius.circular(3),
      );
      canvas.drawRRect(rect, Paint()..color = barColor);

      // Non-color cue for legacy above-target highlighted bars.
      if (isHighlighted && highlightMode == TimelineHighlightMode.aboveTarget) {
        canvas.drawRRect(
          rect,
          Paint()
            ..color = barColor
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5,
        );
        // Small cap marker above bar top to distinguish above-target without
        // relying on color alone.
        canvas.drawCircle(
          Offset(centerX, math.max(top + 2.5, baseY - barHeight - 4.5)),
          2.2,
          Paint()..color = barColor,
        );
      } else if (isSelected) {
        canvas.drawRRect(
          rect,
          Paint()
            ..color = baselineColor
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.25,
        );
      }
    }

    final hasDrawableTarget =
        target != null &&
        target!.isFinite &&
        (goalMetric != null ? target! > 0 : target! >= 0);
    if (hasDrawableTarget) {
      final targetY = (baseY - target! / scale * plotHeight).clamp(top, baseY);
      final targetPaint = Paint()
        ..color = targetColor
        ..strokeWidth = 1.75
        ..strokeCap = StrokeCap.round;
      for (var x = left; x < left + plotWidth; x += 9) {
        canvas.drawLine(
          Offset(x, targetY),
          Offset(math.min(x + 5, left + plotWidth), targetY),
          targetPaint,
        );
      }
    }

    // Responsive X-axis labels that never overlap or overflow.
    final maxLabels = buckets.length == 1
        ? 1
        : (plotWidth / (labelFontSize * 5.2)).floor().clamp(2, 6);
    final selectedIndices = maxLabels == 1
        ? const [0]
        : ({
            for (var i = 0; i < maxLabels; i++)
              (i * (buckets.length - 1) / (maxLabels - 1)).round(),
          }.toList()..sort());

    var lastRightEdge = double.negativeInfinity;
    for (var pos = 0; pos < selectedIndices.length; pos++) {
      final index = selectedIndices[pos];
      final label = dateLabels[index];
      final painter = TextPainter(
        text: TextSpan(text: label, style: textStyle),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout(maxWidth: plotWidth);

      final centerX = left + slotWidth * (index + 0.5);
      final double drawX;
      if (buckets.length == 1) {
        drawX = (centerX - painter.width / 2)
            .clamp(left, left + plotWidth - painter.width)
            .toDouble();
      } else if (pos == 0) {
        drawX = left;
      } else if (pos == selectedIndices.length - 1) {
        drawX = left + plotWidth - painter.width;
      } else {
        drawX = (centerX - painter.width / 2)
            .clamp(left, left + plotWidth - painter.width)
            .toDouble();
      }

      if (drawX < lastRightEdge + 6) continue;
      painter.paint(canvas, Offset(drawX, baseY + 7));
      lastRightEdge = drawX + painter.width;
    }
  }

  @override
  bool shouldRepaint(covariant _TimelineBarPainter oldDelegate) =>
      oldDelegate.buckets != buckets ||
      oldDelegate.axis.max != axis.max ||
      oldDelegate.color != color ||
      oldDelegate.target != target ||
      oldDelegate.targetColor != targetColor ||
      oldDelegate.highlightColor != highlightColor ||
      oldDelegate.highlightMode != highlightMode ||
      oldDelegate.goalMetric != goalMetric ||
      oldDelegate.selectedIndex != selectedIndex ||
      oldDelegate.labelColor != labelColor ||
      oldDelegate.gridColor != gridColor ||
      oldDelegate.baselineColor != baselineColor ||
      oldDelegate.missingMarkColor != missingMarkColor ||
      oldDelegate.axisInset != axisInset ||
      oldDelegate.labelFontSize != labelFontSize ||
      oldDelegate.dateLabels.length != dateLabels.length;
}
