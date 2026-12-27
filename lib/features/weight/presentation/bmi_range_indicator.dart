import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../core/theme/app_semantic_colors.dart';
import '../../../shared/widgets/fit_track_animated_progress.dart';
import '../domain/bmi_interpretation.dart';

const double bmiIndicatorMinimum = 15;
const double bmiIndicatorMaximum = 40;

class BmiRangeIndicator extends StatelessWidget {
  const BmiRangeIndicator({required this.bmi, super.key});

  final double bmi;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final semantic = theme.extension<AppSemanticColors>();
    final category = adultBmiCategory(bmi);
    final position =
        ((bmi - bmiIndicatorMinimum) /
                (bmiIndicatorMaximum - bmiIndicatorMinimum))
            .clamp(0.0, 1.0);
    final clamped = bmi < bmiIndicatorMinimum || bmi > bmiIndicatorMaximum;
    final description = category == null
        ? 'Adult BMI category unavailable.'
        : 'Adult BMI ${bmi.toStringAsFixed(1)}, ${adultBmiCategoryLabel(category)}. '
              'The range marker is ${clamped ? 'clamped to the displayed scale' : 'at the measured value'}.';
    final underweightAccent = semantic?.info ?? colors.primary;
    final healthyAccent = semantic?.success ?? colors.primary;
    final overweightAccent = semantic?.warning ?? colors.secondary;
    final obesityAccent = colors.error;

    return Semantics(
      key: const Key('bmi_range_semantics'),
      label: 'BMI range indicator. $description',
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                return SizedBox(
                  height: 24,
                  child: Stack(
                    alignment: Alignment.centerLeft,
                    children: [
                      Positioned.fill(
                        top: 5,
                        bottom: 5,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(
                            AppRadii.compact / 2,
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                flex: 7,
                                child: ColoredBox(
                                  color:
                                      semantic?.infoContainer ??
                                      colors.tertiaryContainer,
                                ),
                              ),
                              Expanded(
                                flex: 13,
                                child: ColoredBox(
                                  color:
                                      semantic?.successContainer ??
                                      colors.primaryContainer,
                                ),
                              ),
                              Expanded(
                                flex: 10,
                                child: ColoredBox(
                                  color:
                                      semantic?.warningContainer ??
                                      colors.secondaryContainer,
                                ),
                              ),
                              Expanded(
                                flex: 20,
                                child: ColoredBox(color: colors.errorContainer),
                              ),
                            ],
                          ),
                        ),
                      ),
                      Positioned.fill(
                        child: FitTrackAnimatedNumber(
                          value: position,
                          builder: (context, animatedPosition) {
                            final markerLeft =
                                (animatedPosition.clamp(0.0, 1.0) * width - 2)
                                    .clamp(
                                      0.0,
                                      (width - 4).clamp(0.0, double.infinity),
                                    );
                            return Align(
                              alignment: Alignment.centerLeft,
                              child: Transform.translate(
                                offset: Offset(markerLeft, 0),
                                child: Container(
                                  key: const Key('bmi_range_marker'),
                                  width: 4,
                                  height: double.infinity,
                                  decoration: BoxDecoration(
                                    color: colors.onSurface,
                                    borderRadius: BorderRadius.circular(2),
                                    border: Border.all(
                                      color: colors.surface,
                                      width: 0.5,
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
            const SizedBox(height: AppSpacing.xs),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '15',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                Text(
                  '40+',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              spacing: AppSpacing.md,
              runSpacing: AppSpacing.xs,
              children: [
                _LegendLabel(
                  'Underweight <18.5',
                  Icons.south_east_rounded,
                  color: underweightAccent,
                  active: category == AdultBmiCategory.underweight,
                ),
                _LegendLabel(
                  'Healthy 18.5–<25',
                  Icons.check_circle_outline,
                  color: healthyAccent,
                  active: category == AdultBmiCategory.healthyWeight,
                ),
                _LegendLabel(
                  'Overweight 25–<30',
                  Icons.north_east_rounded,
                  color: overweightAccent,
                  active: category == AdultBmiCategory.overweight,
                ),
                _LegendLabel(
                  'Obesity ≥30',
                  Icons.warning_amber_rounded,
                  color: obesityAccent,
                  active: category == AdultBmiCategory.obesity,
                ),
              ],
            ),
            if (clamped) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                'The marker is clamped to the 15–40 display scale; the BMI value above is not changed.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _LegendLabel extends StatelessWidget {
  const _LegendLabel(
    this.label,
    this.icon, {
    required this.color,
    this.active = false,
  });
  final String label;
  final IconData icon;
  final Color color;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: AppSpacing.xs,
      children: [
        ExcludeSemantics(
          child: Icon(icon, size: AppIconSizes.small, color: color),
        ),
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: active
                ? theme.colorScheme.onSurface
                : theme.colorScheme.onSurfaceVariant,
            fontWeight: active ? FontWeight.w700 : null,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}
