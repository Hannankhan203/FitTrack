import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../domain/daily_nutrition_summary.dart';
import '../domain/meal_entry.dart';
import '../domain/nutrition_analytics.dart';

class NutritionProgressSection extends StatelessWidget {
  const NutritionProgressSection({
    required this.loading,
    required this.rangeLabel,
    required this.error,
    required this.analytics,
    required this.partial,
    required this.goalsUnavailable,
    required this.onRetry,
    super.key,
  });

  final bool loading;
  final String rangeLabel;
  final String? error;
  final NutritionRangeAnalytics? analytics;
  final bool partial;
  final bool goalsUnavailable;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      key: const Key('progress_nutrition_section'),
      margin: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Nutrition trends', style: theme.textTheme.titleLarge),
            const SizedBox(height: AppSpacing.xs),
            Text(
              '$rangeLabel · saved meal snapshots · averages use recorded nutrition days only.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (loading)
              const Padding(
                padding: EdgeInsets.all(AppSpacing.md),
                child: Center(
                  child: CircularProgressIndicator(
                    key: Key('progress_nutrition_loading'),
                  ),
                ),
              )
            else if (error != null)
              _NutritionLoadError(message: error!, onRetry: onRetry)
            else if (analytics == null)
              const Text('Nutrition history is unavailable.')
            else ...[
              if (partial)
                const Padding(
                  padding: EdgeInsets.only(top: AppSpacing.md),
                  child: Text(
                    'Showing partial nutrition history. Some saved meal pages could not be read safely.',
                    key: Key('progress_nutrition_partial'),
                  ),
                ),
              if (analytics!.recordedDays == 0)
                const Padding(
                  padding: EdgeInsets.only(top: AppSpacing.md),
                  child: Text(
                    'No meal entries were recorded in this range. Missing dates are not counted as zero-intake days.',
                    key: Key('progress_nutrition_empty'),
                  ),
                ),
              if (analytics!.recordedDays == 0)
                _NutritionGoalSummary(
                  analytics: analytics!,
                  goalsUnavailable: goalsUnavailable,
                )
              else ...[
                const SizedBox(height: AppSpacing.md),
                _NutritionMetricGrid(analytics: analytics!),
                const SizedBox(height: AppSpacing.md),
                _NutritionChartCard(
                  title: 'Daily calories',
                  subtitle:
                      'kcal on recorded days · dates without meals are omitted',
                  days: analytics!.days,
                  value: (day) => day.caloriesKcal,
                  unit: 'kcal',
                  color: _nutritionSeriesColor(
                    context,
                    NutritionMetric.calories,
                  ),
                  target: analytics!.goals[NutritionMetric.calories]?.target,
                ),
                _NutritionChartCard(
                  title: 'Daily protein',
                  subtitle: 'grams on recorded days · gaps are not filled',
                  days: analytics!.days,
                  value: (day) => day.proteinG,
                  unit: 'g',
                  color: _nutritionSeriesColor(
                    context,
                    NutritionMetric.protein,
                  ),
                  target: analytics!.goals[NutritionMetric.protein]?.target,
                ),
                _NutritionChartCard(
                  title: 'Daily carbohydrates',
                  subtitle: 'grams on recorded days · gaps are not filled',
                  days: analytics!.days,
                  value: (day) => day.carbohydratesG,
                  unit: 'g',
                  color: _nutritionSeriesColor(
                    context,
                    NutritionMetric.carbohydrates,
                  ),
                  target:
                      analytics!.goals[NutritionMetric.carbohydrates]?.target,
                ),
                _NutritionChartCard(
                  title: 'Daily fat',
                  subtitle: 'grams on recorded days · gaps are not filled',
                  days: analytics!.days,
                  value: (day) => day.fatG,
                  unit: 'g',
                  color: _nutritionSeriesColor(context, NutritionMetric.fat),
                  target: analytics!.goals[NutritionMetric.fat]?.target,
                ),
                _NutritionGoalSummary(
                  analytics: analytics!,
                  goalsUnavailable: goalsUnavailable,
                ),
                _MealDistribution(analytics: analytics!),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _NutritionLoadError extends StatelessWidget {
  const _NutritionLoadError({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: AppSpacing.md),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(message, key: const Key('progress_nutrition_error')),
        TextButton.icon(
          onPressed: onRetry,
          icon: const Icon(Icons.refresh),
          label: const Text('Retry nutrition history'),
        ),
      ],
    ),
  );
}

class _NutritionMetricGrid extends StatelessWidget {
  const _NutritionMetricGrid({required this.analytics});
  final NutritionRangeAnalytics analytics;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final columns = constraints.maxWidth >= 600 ? 3 : 2;
      final itemWidth = (constraints.maxWidth - (columns - 1) * 8) / columns;
      final items = <(String, String)>[
        ('Recorded calories', '${_number(analytics.totalCaloriesKcal)} kcal'),
        (
          'Avg per recorded day',
          '${_optional(analytics.averageCaloriesKcal)} kcal/day',
        ),
        ('Recorded protein', '${_number(analytics.totalProteinG)} g'),
        (
          'Avg protein per recorded day',
          '${_optional(analytics.averageProteinG)} g/day',
        ),
        (
          'Recorded carbohydrates',
          '${_number(analytics.totalCarbohydratesG)} g',
        ),
        (
          'Avg carbohydrates per recorded day',
          '${_optional(analytics.averageCarbohydratesG)} g/day',
        ),
        ('Recorded fat', '${_number(analytics.totalFatG)} g'),
        (
          'Avg fat per recorded day',
          '${_optional(analytics.averageFatG)} g/day',
        ),
        ('Recorded days', '${analytics.recordedDays}'),
        ('Meal entries', '${analytics.entryCount}'),
      ];
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final item in items)
            SizedBox(
              width: itemWidth,
              child: Card(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.$1,
                        style: Theme.of(context).textTheme.labelMedium,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        item.$2,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );
}

class _NutritionGoalSummary extends StatelessWidget {
  const _NutritionGoalSummary({
    required this.analytics,
    required this.goalsUnavailable,
  });
  final NutritionRangeAnalytics analytics;
  final bool goalsUnavailable;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final targets = analytics.goals;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Nutrition goals', style: theme.textTheme.titleMedium),
          if (goalsUnavailable)
            const Text(
              'Configured targets could not be loaded. Intake trends remain available.',
              key: Key('progress_nutrition_goals_unavailable'),
            )
          else if (targets.isEmpty)
            const Text(
              'No daily nutrition targets are configured. Set them in Nutrition.',
              key: Key('progress_nutrition_goals_unset'),
            )
          else ...[
            for (final metric in NutritionMetric.values)
              if (targets[metric] case final target?)
                _NutritionGoalLine(metric: metric, target: target),
            Text(
              analytics.isPartial
                  ? 'Comparisons use your current targets; day counts are unavailable for partial history.'
                  : 'Historical comparisons use your current targets; past target settings were not saved.',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}

class _NutritionGoalLine extends StatelessWidget {
  const _NutritionGoalLine({required this.metric, required this.target});
  final NutritionMetric metric;
  final NutritionTargetSummary target;

  @override
  Widget build(BuildContext context) {
    final label = switch (metric) {
      NutritionMetric.calories => 'Calories',
      NutritionMetric.protein => 'Protein',
      NutritionMetric.carbohydrates => 'Carbohydrates',
      NutritionMetric.fat => 'Fat',
    };
    final unit = metric == NutritionMetric.calories ? 'kcal' : 'g';
    final average = target.averageIntake;
    final percent = target.averagePercent;
    final days = target.achievedDays;
    final completion = days == null
        ? 'day counts unavailable'
        : '$days/${days + target.underTargetDays!} days met${target.overTargetDays! > 0 ? ' · ${target.overTargetDays} over' : ''}';
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Text(
        average == null
            ? '$label target: ${_number(target.target)} $unit · no recorded days to compare'
            : '$label avg ${_number(average)} / ${_number(target.target)} $unit (${percent!.toStringAsFixed(0)}%) · $completion',
        key: Key('progress_nutrition_goal_${metric.name}'),
      ),
    );
  }
}

class _MealDistribution extends StatelessWidget {
  const _MealDistribution({required this.analytics});
  final NutritionRangeAnalytics analytics;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: AppSpacing.md),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Meal distribution',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final meal in MealType.values)
              Chip(
                key: Key('progress_meal_distribution_${meal.id}'),
                label: Text(
                  '${meal.label}: ${_number(analytics.mealCalories[meal]!)} kcal · ${analytics.mealCounts[meal]} entries',
                ),
              ),
          ],
        ),
        Text(
          'Meal types use the categories recorded when meals were logged.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    ),
  );
}

class _NutritionChartCard extends StatelessWidget {
  const _NutritionChartCard({
    required this.title,
    required this.subtitle,
    required this.days,
    required this.value,
    required this.unit,
    required this.color,
    this.target,
  });
  final String title, subtitle, unit;
  final List<DailyNutritionSummary> days;
  final double Function(DailyNutritionSummary) value;
  final Color color;
  final double? target;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(top: AppSpacing.sm),
    child: Padding(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          Text(
            subtitle,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            key: Key(
              'progress_nutrition_legend_${title.toLowerCase().replaceAll(' ', '_')}',
            ),
            spacing: AppSpacing.md,
            runSpacing: AppSpacing.xs,
            children: [
              _NutritionLegendItem(
                color: color,
                label: 'Recorded intake · $unit',
              ),
              if (target != null)
                _NutritionLegendItem(
                  color: color,
                  label: 'Current target · ${_number(target!)} $unit',
                  dashed: true,
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          _NutritionTrendChart(
            title: title,
            days: days,
            value: value,
            unit: unit,
            color: color,
            target: target,
          ),
        ],
      ),
    ),
  );
}

class _NutritionLegendItem extends StatelessWidget {
  const _NutritionLegendItem({
    required this.color,
    required this.label,
    this.dashed = false,
  });

  final Color color;
  final String label;
  final bool dashed;

  @override
  Widget build(BuildContext context) => Semantics(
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
              painter: _LegendMarkPainter(color: color, dashed: dashed),
            ),
          ),
          Text(label, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    ),
  );
}

class _LegendMarkPainter extends CustomPainter {
  const _LegendMarkPainter({required this.color, required this.dashed});
  final Color color;
  final bool dashed;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2;
    final centerY = size.height / 2;
    if (dashed) {
      canvas.drawLine(Offset(0, centerY), Offset(5, centerY), paint);
      canvas.drawLine(Offset(9, centerY), Offset(14, centerY), paint);
      canvas.drawLine(Offset(18, centerY), Offset(size.width, centerY), paint);
    } else {
      canvas.drawCircle(Offset(size.width / 2, centerY), 3.5, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _LegendMarkPainter oldDelegate) =>
      color != oldDelegate.color || dashed != oldDelegate.dashed;
}

class _NutritionTrendChart extends StatelessWidget {
  const _NutritionTrendChart({
    required this.title,
    required this.days,
    required this.value,
    required this.unit,
    required this.color,
    this.target,
  });
  final String title;
  final List<DailyNutritionSummary> days;
  final double Function(DailyNutritionSummary) value;
  final String unit;
  final Color color;
  final double? target;

  @override
  Widget build(BuildContext context) {
    if (days.isEmpty) {
      return const SizedBox(
        height: 80,
        child: Center(child: Text('No recorded meal days for this chart.')),
      );
    }
    final localizations = MaterialLocalizations.of(context);
    final points = days
        .map(
          (day) =>
              '${localizations.formatMediumDate(day.date)}: ${_number(value(day))} $unit',
        )
        .join('; ');
    return Semantics(
      key: Key(
        'progress_nutrition_chart_${title.toLowerCase().replaceAll(' ', '_')}',
      ),
      label:
          '$title chart. Recorded values: $points.'
          '${target == null ? '' : ' Dashed reference is the current target, ${_number(target!)} $unit.'}',
      child: SizedBox(
        height: _chartHeight(MediaQuery.textScalerOf(context)),
        width: double.infinity,
        child: CustomPaint(
          painter: _NutritionTrendPainter(
            days: days,
            value: value,
            color: color,
            labelColor: Theme.of(context).colorScheme.onSurfaceVariant,
            target: target,
            unit: unit,
            dateLabels: [
              for (final day in days) localizations.formatShortDate(day.date),
            ],
            labelFontSize: _chartLabelFontSize(
              MediaQuery.textScalerOf(context),
            ),
          ),
        ),
      ),
    );
  }
}

class _NutritionTrendPainter extends CustomPainter {
  _NutritionTrendPainter({
    required this.days,
    required this.value,
    required this.color,
    required this.labelColor,
    required this.target,
    required this.unit,
    required this.dateLabels,
    required this.labelFontSize,
  });
  final List<DailyNutritionSummary> days;
  final double Function(DailyNutritionSummary) value;
  final Color color, labelColor;
  final double? target;
  final String unit;
  final List<String> dateLabels;
  final double labelFontSize;

  @override
  void paint(Canvas canvas, Size size) {
    final left = math.max(48.0, labelFontSize * 4.3);
    const right = 8.0, top = 12.0;
    final bottom = labelFontSize * 2 + 12;
    final width = math.max(1.0, size.width - left - right);
    final height = math.max(1, size.height - top - bottom);
    final maximum = days
        .map(value)
        .fold<double>(target ?? 0, (max, item) => math.max(max, item));
    final scale = maximum == 0 ? 1.0 : maximum * 1.12;
    final grid = Paint()
      ..color = labelColor.withValues(alpha: .2)
      ..strokeWidth = 1;
    final textStyle = AppTypography.chartLabel(
      color: labelColor,
      fontSize: labelFontSize,
    );
    for (var index = 0; index <= 3; index++) {
      final y = top + height * index / 3;
      canvas.drawLine(Offset(left, y), Offset(left + width, y), grid);
      final amount = scale * (1 - index / 3);
      final label = TextPainter(
        text: TextSpan(text: amount.toStringAsFixed(0), style: textStyle),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: left - 4);
      label.paint(canvas, Offset(0, y - label.height / 2));
    }
    if (target != null) {
      final y = top + height - target! / scale * height;
      final dash = Paint()
        ..color = color.withValues(alpha: .75)
        ..strokeWidth = 1.5;
      for (var x = left; x < left + width; x += 9) {
        canvas.drawLine(
          Offset(x, y),
          Offset(math.min(x + 5, left + width), y),
          dash,
        );
      }
    }
    final first = days.first.date;
    final last = days.last.date;
    final span = last.difference(first).inDays;
    for (final day in days) {
      final x = span == 0
          ? left + width / 2
          : left + width * day.date.difference(first).inDays / span;
      final y = top + height - value(day) / scale * height;
      canvas.drawCircle(Offset(x, y), 4, Paint()..color = color);
    }
    if (span == 0) {
      final label = TextPainter(
        text: TextSpan(text: dateLabels.first, style: textStyle),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: width);
      label.paint(
        canvas,
        Offset(left + (width - label.width) / 2, top + height + 6),
      );
      return;
    }
    final maxLabels = (width / (labelFontSize * 7)).floor().clamp(2, 5);
    final selectedIndices = <int>{
      for (var index = 0; index < maxLabels; index++)
        (index * (days.length - 1) / (maxLabels - 1)).round(),
    }.toList()..sort();
    final rowRightEdges = <double>[
      double.negativeInfinity,
      double.negativeInfinity,
    ];
    for (final index in selectedIndices) {
      final label = TextPainter(
        text: TextSpan(text: dateLabels[index], style: textStyle),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: width);
      final dateOffset = days[index].date.difference(first).inDays;
      final pointX = left + width * dateOffset / span;
      final labelX = index == 0
          ? left
          : index == days.length - 1
          ? left + width - label.width
          : (pointX - label.width / 2)
                .clamp(left, left + width - label.width)
                .toDouble();
      final row = rowRightEdges.indexWhere(
        (rightEdge) => labelX >= rightEdge + 6,
      );
      if (row < 0) continue;
      label.paint(
        canvas,
        Offset(labelX, top + height + 6 + row * (labelFontSize + 2)),
      );
      rowRightEdges[row] = labelX + label.width;
    }
  }

  @override
  bool shouldRepaint(covariant _NutritionTrendPainter oldDelegate) =>
      oldDelegate.days != days ||
      oldDelegate.color != color ||
      oldDelegate.labelColor != labelColor ||
      oldDelegate.target != target ||
      oldDelegate.labelFontSize != labelFontSize ||
      oldDelegate.dateLabels != dateLabels ||
      oldDelegate.value != value;
}

double _chartLabelFontSize(TextScaler textScaler) =>
    textScaler.scale(10).clamp(10.0, 18.0).toDouble();

double _chartHeight(TextScaler textScaler) =>
    190 + (_chartLabelFontSize(textScaler) - 10) * 2;

Color _nutritionSeriesColor(BuildContext context, NutritionMetric metric) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return switch (metric) {
    NutritionMetric.calories => AppColors.electricBlue,
    NutritionMetric.protein => dark ? AppColors.darkPrimary : AppColors.primary,
    NutritionMetric.carbohydrates =>
      dark ? AppColors.darkSecondary : AppColors.deepViolet,
    NutritionMetric.fat => dark ? AppColors.coral : AppColors.deepCoral,
  };
}

String _number(double value) => value == value.roundToDouble()
    ? value.toStringAsFixed(0)
    : value.toStringAsFixed(1);

String _optional(double? value) => value == null ? '—' : _number(value);
