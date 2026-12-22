import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../shared/widgets/app_card.dart';
import '../domain/notification_preference.dart';
import 'notification_preferences_controller_scope.dart';

class NotificationPreferencesPanel extends StatelessWidget {
  const NotificationPreferencesPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = NotificationPreferencesControllerScope.maybeOf(context);
    if (controller == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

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
                    dimension: AppIconSizes.large,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.primaryContainer,
                        borderRadius: BorderRadius.circular(AppRadii.compact),
                      ),
                      child: Icon(
                        Icons.notifications_outlined,
                        size: AppIconSizes.standard,
                        color: colors.onPrimaryContainer,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Semantics(
                    container: true,
                    header: true,
                    label: 'Notification preferences',
                    child: ExcludeSemantics(
                      child: Text(
                        'Notification preferences',
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Choose which reminders you would like FitTrack to support.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'These choices are saved on this device only. FitTrack does not '
              'currently check OS notification permission or schedule and '
              'deliver reminders.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            if (!controller.initialized) ...[
              const LinearProgressIndicator(
                semanticsLabel: 'Loading notification preferences',
              ),
              const SizedBox(height: AppSpacing.sm),
            ],
            for (final preference in NotificationPreference.values)
              SwitchListTile.adaptive(
                key: Key('notification_${preference.storageKey}'),
                contentPadding: EdgeInsets.zero,
                title: Text(preference.label),
                subtitle: Text(preference.description),
                value: controller.isEnabled(preference),
                onChanged: controller.initialized && !controller.saving
                    ? (value) => unawaited(
                        controller.setEnabled(preference, enabled: value),
                      )
                    : null,
              ),
            if (controller.message case final message?) ...[
              const SizedBox(height: AppSpacing.sm),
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
                              key: const Key('notification_preferences_error'),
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
