import 'package:flutter/material.dart';

import '../../core/constants/app_spacing.dart';

enum ProgressIndicatorStyle { linear, circular }

/// Presents a caller-calculated fraction. A null fraction means unavailable,
/// not zero progress.
class AppProgressIndicator extends StatelessWidget {
  const AppProgressIndicator({
    required this.semanticsLabel,
    required this.progress,
    this.valueLabel,
    this.semanticsValue,
    this.style = ProgressIndicatorStyle.linear,
    this.size = 40,
    super.key,
  }) : assert(
         progress == null || (progress >= 0 && progress <= 1),
         'Progress must be a fraction from 0 to 1.',
       );

  final String semanticsLabel;
  final double? progress;
  final String? valueLabel;
  final String? semanticsValue;
  final ProgressIndicatorStyle style;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: semanticsLabel,
      value: progress == null
          ? (semanticsValue ?? 'Unavailable')
          : (semanticsValue ?? valueLabel),
      child: ExcludeSemantics(child: _buildIndicator(context)),
    );
  }

  Widget _buildIndicator(BuildContext context) {
    final theme = Theme.of(context);
    final valueStyle = theme.textTheme.labelMedium?.copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    if (progress == null) {
      return Text(
        valueLabel ?? 'Progress unavailable',
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      );
    }
    if (style == ProgressIndicatorStyle.linear) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          LinearProgressIndicator(value: progress),
          if (valueLabel != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(valueLabel!, style: valueStyle),
          ],
        ],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        SizedBox.square(
          dimension: size,
          child: CircularProgressIndicator(value: progress),
        ),
        if (valueLabel != null) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(
            valueLabel!,
            textAlign: TextAlign.center,
            style: valueStyle,
          ),
        ],
      ],
    );
  }
}
