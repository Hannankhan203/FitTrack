import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../shared/widgets/app_card.dart';
import '../domain/appearance_preference.dart';
import 'appearance_controller_scope.dart';

/// Small reusable appearance control for signed-out and Profile entry points.
/// Prompt 03 can place this same component in the consolidated Settings page.
class AppearancePreferencePanel extends StatelessWidget {
  const AppearancePreferencePanel({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = AppearanceControllerScope.maybeOf(context);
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
              label: 'Appearance',
              child: ExcludeSemantics(
                child: Text(
                  'Appearance',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            const Text('Choose how FitTrack looks on this device.'),
            const SizedBox(height: AppSpacing.sm),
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
                      label: Text(preference.label),
                      selected: controller.preference == preference,
                      onSelected: (_) =>
                          unawaited(controller.select(preference)),
                    ),
                  ),
              ],
            ),
            if (controller.persistenceMessage case final message?) ...[
              const SizedBox(height: AppSpacing.sm),
              Semantics(
                container: true,
                liveRegion: true,
                label: message,
                child: ExcludeSemantics(
                  child: Text(
                    message,
                    key: const Key('appearance_persistence_error'),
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
