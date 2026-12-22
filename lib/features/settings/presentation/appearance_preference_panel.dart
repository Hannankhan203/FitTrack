import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_brand_colors.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../shared/widgets/app_card.dart';
import '../domain/appearance_preference.dart';
import 'appearance_controller_scope.dart';

/// Reusable appearance control shared by signed-out and Settings entry points.
class AppearancePreferencePanel extends StatelessWidget {
  const AppearancePreferencePanel({super.key});

  IconData _iconFor(AppearancePreference preference) => switch (preference) {
    AppearancePreference.system => Icons.brightness_auto_outlined,
    AppearancePreference.light => Icons.light_mode_outlined,
    AppearancePreference.dark => Icons.dark_mode_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final controller = AppearanceControllerScope.maybeOf(context);
    if (controller == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final brand = context.brandColors;
    final isDark = theme.brightness == Brightness.dark;
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) => AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                ExcludeSemantics(
                  child: SizedBox.square(
                    key: const Key('appearance_header_brand_well'),
                    dimension: AppIconSizes.large,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: brand.surface,
                        borderRadius: BorderRadius.circular(AppRadii.compact),
                        border: isDark
                            ? Border.all(
                                color: brand.electricLime.withValues(
                                  alpha: 0.35,
                                ),
                              )
                            : null,
                      ),
                      child: Icon(
                        Icons.palette_outlined,
                        size: AppIconSizes.standard,
                        color: brand.electricLime,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Semantics(
                    container: true,
                    header: true,
                    label: 'Appearance',
                    child: ExcludeSemantics(
                      child: Text(
                        'Appearance',
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Choose how FitTrack looks on this device.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                for (final preference in AppearancePreference.values)
                  Semantics(
                    label: '${preference.label} appearance',
                    selected: controller.preference == preference,
                    child: ChoiceChip(
                      key: Key('appearance_${preference.storageValue}'),
                      avatar: ExcludeSemantics(
                        child: Icon(
                          _iconFor(preference),
                          size: AppIconSizes.small,
                          color: controller.preference == preference
                              ? colors.onPrimaryContainer
                              : colors.onSurfaceVariant,
                        ),
                      ),
                      label: Text(preference.label),
                      selected: controller.preference == preference,
                      onSelected: (_) =>
                          unawaited(controller.select(preference)),
                    ),
                  ),
              ],
            ),
            if (controller.persistenceMessage case final message?) ...[
              const SizedBox(height: AppSpacing.md),
              Semantics(
                container: true,
                liveRegion: true,
                label: message,
                child: ExcludeSemantics(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.errorContainer,
                      borderRadius: BorderRadius.circular(AppRadii.control),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.sm),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.error_outline_rounded,
                            size: AppIconSizes.standard,
                            color: colors.onErrorContainer,
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: Text(
                              message,
                              key: const Key('appearance_persistence_error'),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colors.onErrorContainer,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
