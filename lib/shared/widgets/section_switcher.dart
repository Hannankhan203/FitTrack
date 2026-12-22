import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/constants/app_spacing.dart';
import '../../core/theme/app_surface_colors.dart';
import '../../core/theme/app_typography.dart';

/// A single destination entry displayed inside [SectionSwitcher].
class SectionSwitcherItem {
  const SectionSwitcherItem({
    required this.value,
    required this.label,
    this.key,
  });

  final int value;
  final String label;
  final Key? key;
}

/// Reusable segmented subpage navigation matching FitTrack's section-switcher
/// pattern on compact and wide viewports.
class SectionSwitcher extends StatelessWidget {
  const SectionSwitcher({
    required this.items,
    required this.selectedValue,
    required this.onSelected,
    this.desktopMaxWidth = 460,
    super.key,
  }) : assert(items.length >= 2);

  final List<SectionSwitcherItem> items;
  final int selectedValue;
  final ValueChanged<int> onSelected;
  final double desktopMaxWidth;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = theme.extension<AppSurfaceColors>();
    final trackColor = surfaces?.base ?? colors.surface;
    final textScaler = MediaQuery.textScalerOf(context);
    final textDirection = Directionality.of(context);
    final baseLabelStyle =
        theme.textTheme.labelLarge ??
        AppTypography.textTheme(theme.brightness).labelLarge!;
    final selectedTextStyle = baseLabelStyle.copyWith(
      color: colors.onPrimaryContainer,
      fontWeight: FontWeight.w700,
    );
    final unselectedTextStyle = baseLabelStyle.copyWith(
      color: colors.onSurfaceVariant,
      fontWeight: FontWeight.w500,
    );

    final labelWidths = <double>[
      for (final item in items)
        _measureLabelWidth(
          item.label,
          selectedTextStyle,
          textDirection,
          textScaler,
        ),
    ];
    final totalLabelWidth = labelWidths.fold<double>(0, (a, b) => a + b);

    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompactViewport = constraints.maxWidth < 540;
        final trackMaxWidth = isCompactViewport
            ? constraints.maxWidth
            : math.min(constraints.maxWidth, desktopMaxWidth);
        final horizontalChrome = AppSpacing.xs * (items.length + 1) + 2;
        final innerAvailableWidth = trackMaxWidth - horizontalChrome;
        const minHorizontalPaddingPerSide = 7.0;
        final minRequiredSingleRowWidth =
            totalLabelWidth + items.length * minHorizontalPaddingPerSide * 2;
        final fitsSingleRow = minRequiredSingleRowWidth <= innerAvailableWidth;

        Widget buildSegment({
          required SectionSwitcherItem item,
          required EdgeInsetsGeometry textPadding,
          required bool fillCellWidth,
        }) {
          final isSelected = selectedValue == item.value;
          final pill = DecoratedBox(
            decoration: BoxDecoration(
              color: isSelected ? colors.primaryContainer : Colors.transparent,
              borderRadius: BorderRadius.circular(AppRadii.compact),
              border: isSelected
                  ? Border.all(color: colors.primary.withValues(alpha: 0.25))
                  : null,
            ),
            child: Padding(
              padding: textPadding,
              child: Center(
                widthFactor: fillCellWidth ? null : 1,
                child: Text(
                  item.label,
                  maxLines: fitsSingleRow ? 1 : null,
                  softWrap: !fitsSingleRow,
                  textAlign: TextAlign.center,
                  style: isSelected ? selectedTextStyle : unselectedTextStyle,
                ),
              ),
            ),
          );

          return Semantics(
            container: true,
            button: true,
            selected: isSelected,
            inMutuallyExclusiveGroup: true,
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                key: item.key,
                borderRadius: BorderRadius.circular(AppRadii.compact),
                overlayColor: WidgetStateProperty.resolveWith((states) {
                  if (states.contains(WidgetState.pressed)) {
                    return colors.primary.withValues(alpha: 0.16);
                  }
                  if (states.contains(WidgetState.focused)) {
                    return colors.primary.withValues(alpha: 0.12);
                  }
                  if (states.contains(WidgetState.hovered)) {
                    return colors.primary.withValues(alpha: 0.08);
                  }
                  return null;
                }),
                onTap: () => onSelected(item.value),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minWidth: AppSizes.minimumTapTarget,
                    minHeight: AppSizes.minimumTapTarget,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppSpacing.xs,
                    ),
                    child: pill,
                  ),
                ),
              ),
            ),
          );
        }

        final Widget content;
        if (!fitsSingleRow) {
          content = Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.xs,
              vertical: AppSpacing.xs,
            ),
            child: Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: [
                for (final item in items)
                  buildSegment(
                    item: item,
                    textPadding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                      vertical: AppSpacing.xs,
                    ),
                    fillCellWidth: false,
                  ),
              ],
            ),
          );
        } else if (isCompactViewport) {
          content = Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
            child: Row(
              children: [
                for (var i = 0; i < items.length; i++) ...[
                  if (i > 0) const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    flex: (labelWidths[i] + 16).round(),
                    child: buildSegment(
                      item: items[i],
                      textPadding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.xs,
                        vertical: AppSpacing.xs,
                      ),
                      fillCellWidth: true,
                    ),
                  ),
                ],
              ],
            ),
          );
        } else {
          final horizontalSidePadding =
              ((innerAvailableWidth - totalLabelWidth) / (items.length * 2))
                  .clamp(minHorizontalPaddingPerSide, AppSpacing.md);
          content = Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < items.length; i++) ...[
                  if (i > 0) const SizedBox(width: AppSpacing.xs),
                  buildSegment(
                    item: items[i],
                    textPadding: EdgeInsets.symmetric(
                      horizontal: horizontalSidePadding,
                      vertical: AppSpacing.xs,
                    ),
                    fillCellWidth: false,
                  ),
                ],
              ],
            ),
          );
        }

        final track = DecoratedBox(
          decoration: BoxDecoration(
            color: trackColor,
            borderRadius: BorderRadius.circular(AppRadii.control),
            border: Border.all(
              color: colors.outlineVariant.withValues(alpha: 0.7),
            ),
          ),
          child: content,
        );

        if (isCompactViewport) {
          return track;
        }
        return Align(
          alignment: AlignmentDirectional.centerStart,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: desktopMaxWidth),
            child: track,
          ),
        );
      },
    );
  }

  static double _measureLabelWidth(
    String text,
    TextStyle style,
    TextDirection textDirection,
    TextScaler textScaler,
  ) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: textDirection,
      textScaler: textScaler,
      maxLines: 1,
    )..layout();
    final width = painter.width.ceilToDouble();
    painter.dispose();
    return width;
  }
}
