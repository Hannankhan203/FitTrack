import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../shared/widgets/app_card.dart';
import '../domain/notification_preference.dart';
import 'notification_preferences_controller_scope.dart';

class NotificationPreferencesPanel extends StatelessWidget {
  const NotificationPreferencesPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = NotificationPreferencesControllerScope.maybeOf(context);
    if (controller == null) return const SizedBox.shrink();

    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) => AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              container: true,
              header: true,
              label: 'Notification preferences',
              child: ExcludeSemantics(
                child: Text(
                  'Notification preferences',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            const Text(
              'Choose which reminders you would like FitTrack to support.',
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'These choices are saved on this device only. FitTrack does not '
              'currently check OS notification permission or schedule and '
              'deliver reminders.',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            if (!controller.initialized)
              const LinearProgressIndicator(
                semanticsLabel: 'Loading notification preferences',
              ),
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
                  child: Text(
                    message,
                    key: const Key('notification_preferences_error'),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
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
