import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/section_header.dart';
import '../domain/daily_step_activity.dart';
import 'step_formatters.dart';

/// Card presenting the 24-hour (`12 AM`–`11 PM`) step distribution bar graph
/// and **Estimated Walking Time** derived from actual sensor event timestamps.
///
/// Never fabricates hourly distributions for historical or manual-only records.
class DailyStepsHourlyActivityCard extends StatelessWidget {
  const DailyStepsHourlyActivityCard({
    required this.activity,
    this.isManualEntry = false,
    this.hasDailySteps = false,
    super.key,
  });

  final DailyStepActivity? activity;
  final bool isManualEntry;
  final bool hasDailySteps;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final current = activity;
    final hasBreakdown = current != null && current.hasHourlyBreakdown;
    final estimatedDurationText = hasBreakdown
        ? formatEstimatedWalkingDuration(current.estimatedWalkingDuration)
        : unavailableStepMetricLabel;

    final qualityNote = switch (current?.completeness) {
      DailyStepActivityCompleteness.complete =>
        'Estimated from sensor event timestamps.',
      DailyStepActivityCompleteness.approximate =>
        'Estimated — includes cadence approximations for longer gaps.',
      DailyStepActivityCompleteness.partial =>
        'Partial — includes manual adjustments.',
      DailyStepActivityCompleteness.unavailable || null =>
        isManualEntry ? 'Manual entries do not include hourly timestamps.' : 'Hourly breakdown appears after automatic sensor steps are recorded.',
    };

    return AppCard(
      key: const Key('daily_steps_hourly_activity_card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            title: 'Hourly activity',
            leading: ExcludeSemantics(
              child: Icon(
                Icons.bar_chart_outlined,
                color: colors.primary,
                size: AppIconSizes.standard,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Semantics(
            container: true,
            label: hasBreakdown
                ? 'Estimated Walking Time: $estimatedDurationText. $qualityNote'
                : 'Estimated Walking Time unavailable.',
            excludeSemantics: true,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final textScale =
                    (MediaQuery.textScalerOf(context).scale(14) / 14).clamp(
                      1.0,
                      3.0,
                    );
                final stack = constraints.maxWidth < 290 || textScale >= 1.4;
                final labelWidget = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Estimated Walking Time',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      qualityNote,
                      key: const Key('daily_steps_activity_quality_note'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                );
                final valueWidget = Text(
                  estimatedDurationText,
                  key: const Key('daily_steps_estimated_walking_time'),
                  style: theme.textTheme.titleLarge?.copyWith(
                    color: hasBreakdown
                        ? colors.primary
                        : colors.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                );
                if (stack) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      labelWidget,
                      const SizedBox(height: AppSpacing.xs),
                      valueWidget,
                    ],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: labelWidget),
                    const SizedBox(width: AppSpacing.md),
                    valueWidget,
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          if (!hasBreakdown)
            Container(
              key: const Key('daily_steps_hourly_unavailable'),
              padding: const EdgeInsets.all(AppSpacing.md),
              decoration: BoxDecoration(
                color: colors.surfaceContainerHighest.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(AppRadii.control),
              ),
              child: Text(
                isManualEntry
                    ? 'Hourly activity unavailable for manual entry.'
                    : hasDailySteps
                    ? 'Hourly breakdown unavailable for this day.'
                    : 'No hourly sensor activity recorded yet today.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            )
          else
            DailyStepsHourlyBarChart(hourlySteps: current.hourlySteps),
        ],
      ),
    );
  }
}

/// Interactive 24-hour (`12 AM`–`11 PM`) bar chart rendered with [CustomPainter],
/// matching FitTrack's `WeightProgressChart` conventions with zero external
/// charting dependencies.
class DailyStepsHourlyBarChart extends StatefulWidget {
  const DailyStepsHourlyBarChart({
    required this.hourlySteps,
    this.chartHeight = 148,
    super.key,
  });

  /// Exactly 24 non-negative step totals (`0` = 12 AM, `23` = 11 PM).
  final List<int> hourlySteps;
  final double chartHeight;

  @override
  State<DailyStepsHourlyBarChart> createState() =>
      _DailyStepsHourlyBarChartState();
}

class _DailyStepsHourlyBarChartState extends State<DailyStepsHourlyBarChart> {
  int? _selectedHour;

  @override
  void didUpdateWidget(covariant DailyStepsHourlyBarChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.hourlySteps.length != widget.hourlySteps.length) {
      _selectedHour = null;
    }
  }

  int _peakHour() {
    var bestHour = 0;
    var bestSteps = -1;
    for (var i = 0; i < widget.hourlySteps.length; i++) {
      if (widget.hourlySteps[i] > bestSteps) {
        bestSteps = widget.hourlySteps[i];
        bestHour = i;
      }
    }
    return bestHour;
  }

  void _selectHourFromLocalPosition(Offset localPosition, double width) {
    if (width <= 0 || widget.hourlySteps.isEmpty) return;
    final rawIndex = ((localPosition.dx / width) * DailyStepActivity.hoursInDay)
        .floor();
    final clamped = rawIndex.clamp(0, DailyStepActivity.hoursInDay - 1);
    if (_selectedHour != clamped) {
      setState(() => _selectedHour = clamped);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final hours = widget.hourlySteps;
    assert(hours.length == DailyStepActivity.hoursInDay);

    var totalSteps = 0;
    var maxSteps = 0;
    for (final count in hours) {
      totalSteps += count;
      if (count > maxSteps) maxSteps = count;
    }

    final activeHour = _selectedHour ?? _peakHour();
    final activeSteps = hours[activeHour];
    final activeLabel = formatLocalHourLabel(activeHour);
    final peakHour = _peakHour();
    final peakLabel = formatLocalHourLabel(peakHour);

    final summarySemantics =
        'Hourly step distribution from 12 AM to 11 PM. '
        'Total tracked ${formatStepCount(totalSteps)} steps. '
        'Peak ${formatStepCount(hours[peakHour])} steps at $peakLabel. '
        'Selected $activeLabel: ${formatStepCount(activeSteps)} steps.';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          children: [
            Text(
              '$activeLabel · ${formatStepCount(activeSteps)} steps',
              key: const Key('daily_steps_hourly_selected_readout'),
              style: theme.textTheme.labelLarge?.copyWith(
                color: colors.onSurface,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  key: const Key('daily_steps_hourly_prev'),
                  tooltip: 'Previous hour',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => setState(() {
                    _selectedHour =
                        (activeHour - 1 + DailyStepActivity.hoursInDay) %
                        DailyStepActivity.hoursInDay;
                  }),
                  icon: const Icon(
                    Icons.chevron_left,
                    size: AppIconSizes.small,
                  ),
                ),
                IconButton(
                  key: const Key('daily_steps_hourly_next'),
                  tooltip: 'Next hour',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => setState(() {
                    _selectedHour =
                        (activeHour + 1) % DailyStepActivity.hoursInDay;
                  }),
                  icon: const Icon(
                    Icons.chevron_right,
                    size: AppIconSizes.small,
                  ),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        Semantics(
          container: true,
          label: summarySemantics,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final chartWidth = constraints.maxWidth;
              return GestureDetector(
                key: const Key('daily_steps_hourly_chart_canvas'),
                behavior: HitTestBehavior.opaque,
                onTapDown: (details) => _selectHourFromLocalPosition(
                  details.localPosition,
                  chartWidth,
                ),
                onHorizontalDragUpdate: (details) =>
                    _selectHourFromLocalPosition(
                      details.localPosition,
                      chartWidth,
                    ),
                child: SizedBox(
                  height: widget.chartHeight,
                  width: double.infinity,
                  child: CustomPaint(
                    painter: _HourlyStepBarChartPainter(
                      hourlySteps: hours,
                      maxSteps: math.max(maxSteps, 1),
                      selectedHour: activeHour,
                      barColor: colors.primary,
                      selectedBarColor: colors.tertiary,
                      zeroBarColor: colors.outlineVariant.withValues(
                        alpha: 0.45,
                      ),
                      gridColor: colors.outlineVariant.withValues(alpha: 0.35),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        const _HourlyAxisLabels(),
      ],
    );
  }
}

class _HourlyAxisLabels extends StatelessWidget {
  const _HourlyAxisLabels();

  static const _fullLabels = ['12 AM', '6 AM', '12 PM', '6 PM', '11 PM'];
  static const _mediumLabels = ['12 AM', '12 PM', '11 PM'];
  static const _compactLabels = ['12 AM', '11 PM'];

  static double _measureLabelWidth(
    String label, {
    required TextStyle style,
    required TextScaler textScaler,
    required TextDirection textDirection,
  }) {
    final painter = TextPainter(
      text: TextSpan(text: label, style: style),
      maxLines: 1,
      textScaler: textScaler,
      textDirection: textDirection,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  static bool _fitsInRow(
    List<String> labels, {
    required double maxWidth,
    required TextStyle style,
    required TextScaler textScaler,
    required TextDirection textDirection,
  }) {
    if (labels.isEmpty) return true;
    var totalWidth = 0.0;
    for (final label in labels) {
      totalWidth += _measureLabelWidth(
        label,
        style: style,
        textScaler: textScaler,
        textDirection: textDirection,
      );
    }
    const minGap = AppSpacing.sm;
    // Include a small rounding buffer between TextPainter and RenderFlex.
    return totalWidth + (labels.length - 1) * minGap + 2.0 <= maxWidth;
  }

  @override
  Widget build(BuildContext context) {
    final themeStyle = Theme.of(context).textTheme.bodySmall?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final effectiveStyle = DefaultTextStyle.of(context).style.merge(themeStyle);
    final textScaler = MediaQuery.textScalerOf(context);
    final textDirection = Directionality.of(context);

    return ExcludeSemantics(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final maxWidth = constraints.maxWidth;
          final List<String>? rowLabels;
          if (_fitsInRow(
            _fullLabels,
            maxWidth: maxWidth,
            style: effectiveStyle,
            textScaler: textScaler,
            textDirection: textDirection,
          )) {
            rowLabels = _fullLabels;
          } else if (_fitsInRow(
            _mediumLabels,
            maxWidth: maxWidth,
            style: effectiveStyle,
            textScaler: textScaler,
            textDirection: textDirection,
          )) {
            rowLabels = _mediumLabels;
          } else if (_fitsInRow(
            _compactLabels,
            maxWidth: maxWidth,
            style: effectiveStyle,
            textScaler: textScaler,
            textDirection: textDirection,
          )) {
            rowLabels = _compactLabels;
          } else {
            rowLabels = null;
          }

          if (rowLabels != null) {
            return Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (final label in rowLabels)
                  Text(label, style: themeStyle, maxLines: 1),
              ],
            );
          }

          return Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            children: [
              for (final label in _compactLabels)
                Text(label, style: themeStyle),
            ],
          );
        },
      ),
    );
  }
}

class _HourlyStepBarChartPainter extends CustomPainter {
  const _HourlyStepBarChartPainter({
    required this.hourlySteps,
    required this.maxSteps,
    required this.selectedHour,
    required this.barColor,
    required this.selectedBarColor,
    required this.zeroBarColor,
    required this.gridColor,
  });

  final List<int> hourlySteps;
  final int maxSteps;
  final int selectedHour;
  final Color barColor;
  final Color selectedBarColor;
  final Color zeroBarColor;
  final Color gridColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0 || hourlySteps.isEmpty) return;

    const topPadding = 8.0;
    const bottomPadding = 4.0;
    final plotHeight = math.max(1.0, size.height - topPadding - bottomPadding);
    final baselineY = topPadding + plotHeight;

    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1.0;

    // Subtle horizontal grid lines at 0%, 50%, 100%
    canvas.drawLine(
      Offset(0, topPadding),
      Offset(size.width, topPadding),
      gridPaint,
    );
    canvas.drawLine(
      Offset(0, topPadding + plotHeight / 2),
      Offset(size.width, topPadding + plotHeight / 2),
      gridPaint,
    );
    canvas.drawLine(
      Offset(0, baselineY),
      Offset(size.width, baselineY),
      gridPaint,
    );

    final count = DailyStepActivity.hoursInDay;
    final slotWidth = size.width / count;
    final barWidth = math.max(2.0, slotWidth * 0.64);
    final barRadius = Radius.circular(math.min(3.0, barWidth / 2));

    for (var i = 0; i < count; i++) {
      final steps = hourlySteps[i];
      final xCenter = slotWidth * i + slotWidth / 2;
      final left = xCenter - barWidth / 2;
      final isSelected = i == selectedHour;

      if (steps <= 0) {
        final zeroRect = RRect.fromRectAndCorners(
          Rect.fromLTWH(left, baselineY - 2.0, barWidth, 2.0),
          topLeft: barRadius,
          topRight: barRadius,
        );
        final paint = Paint()
          ..color = isSelected
              ? selectedBarColor.withValues(alpha: 0.7)
              : zeroBarColor;
        canvas.drawRRect(zeroRect, paint);
        continue;
      }

      final normalized = (steps / maxSteps).clamp(0.0, 1.0);
      final barHeight = math.max(4.0, normalized * plotHeight);
      final rect = RRect.fromRectAndCorners(
        Rect.fromLTWH(left, baselineY - barHeight, barWidth, barHeight),
        topLeft: barRadius,
        topRight: barRadius,
      );
      final paint = Paint()
        ..color = isSelected
            ? selectedBarColor
            : barColor.withValues(alpha: 0.85);
      canvas.drawRRect(rect, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _HourlyStepBarChartPainter oldDelegate) {
    if (oldDelegate.maxSteps != maxSteps ||
        oldDelegate.selectedHour != selectedHour ||
        oldDelegate.barColor != barColor ||
        oldDelegate.selectedBarColor != selectedBarColor ||
        oldDelegate.zeroBarColor != zeroBarColor ||
        oldDelegate.gridColor != gridColor ||
        oldDelegate.hourlySteps.length != hourlySteps.length) {
      return true;
    }
    for (var i = 0; i < hourlySteps.length; i++) {
      if (oldDelegate.hourlySteps[i] != hourlySteps[i]) return true;
    }
    return false;
  }
}
