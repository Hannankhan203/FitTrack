import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../domain/bmi_interpretation.dart';

const double bmiIndicatorMinimum = 15;
const double bmiIndicatorMaximum = 40;

class BmiRangeIndicator extends StatelessWidget {
  const BmiRangeIndicator({required this.bmi, super.key});

  final double bmi;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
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
                final markerLeft = (position * width - 2).clamp(
                  0.0,
                  (width - 4).clamp(0.0, double.infinity),
                );
                return SizedBox(
                  height: 24,
                  child: Stack(
                    alignment: Alignment.centerLeft,
                    children: [
                      Positioned.fill(
                        top: 5,
                        bottom: 5,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: Row(
                            children: [
                              Expanded(
                                flex: 7,
                                child: ColoredBox(
                                  color: theme.colorScheme.tertiaryContainer,
                                ),
                              ),
                              Expanded(
                                flex: 13,
                                child: ColoredBox(
                                  color: theme.colorScheme.primaryContainer,
                                ),
                              ),
                              Expanded(
                                flex: 10,
                                child: ColoredBox(
                                  color: theme.colorScheme.secondaryContainer,
                                ),
                              ),
                              Expanded(
                                flex: 20,
                                child: ColoredBox(
                                  color: theme.colorScheme.errorContainer,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      Positioned(
                        left: markerLeft,
                        top: 0,
                        bottom: 0,
                        child: Container(
                          width: 4,
                          decoration: BoxDecoration(
                            color: theme.colorScheme.onSurface,
                            borderRadius: BorderRadius.circular(2),
                            border: Border.all(
                              color: theme.colorScheme.surface,
                              width: 0.5,
                            ),
                          ),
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
                Text('15', style: theme.textTheme.labelSmall),
                Text('40+', style: theme.textTheme.labelSmall),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              spacing: AppSpacing.md,
              runSpacing: AppSpacing.xs,
              children: const [
                _LegendLabel('Underweight <18.5', Icons.south_east_rounded),
                _LegendLabel('Healthy 18.5–<25', Icons.check_circle_outline),
                _LegendLabel('Overweight 25–<30', Icons.north_east_rounded),
                _LegendLabel('Obesity ≥30', Icons.warning_amber_rounded),
              ],
            ),
            if (clamped) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                'The marker is clamped to the 15–40 display scale; the BMI value above is not changed.',
                style: theme.textTheme.bodySmall,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _LegendLabel extends StatelessWidget {
  const _LegendLabel(this.label, this.icon);
  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 11, color: Theme.of(context).colorScheme.primary),
      const SizedBox(width: AppSpacing.xs),
      Text(label, style: Theme.of(context).textTheme.labelSmall),
    ],
  );
}
