import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/motion/fit_track_motion.dart';
import '../../../core/theme/app_brand_colors.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../shared/widgets/app_card.dart';
import '../domain/appearance_preference.dart';
import 'appearance_controller.dart';
import 'appearance_controller_scope.dart';

/// Reusable appearance control shared by signed-out and Settings entry points.
class AppearancePreferencePanel extends StatefulWidget {
  const AppearancePreferencePanel({super.key});

  @override
  State<AppearancePreferencePanel> createState() =>
      _AppearancePreferencePanelState();
}

class _AppearancePreferencePanelState extends State<AppearancePreferencePanel>
    with SingleTickerProviderStateMixin {
  late final AnimationController _confirmController = AnimationController(
    vsync: this,
    duration: FitTrackMotion.normal,
  );
  late final Animation<double> _confirmScale = TweenSequence<double>([
    TweenSequenceItem<double>(
      tween: Tween<double>(
        begin: 1.0,
        end: 1.08,
      ).chain(CurveTween(curve: FitTrackMotion.entrance)),
      weight: 45,
    ),
    TweenSequenceItem<double>(
      tween: Tween<double>(
        begin: 1.08,
        end: 1.0,
      ).chain(CurveTween(curve: FitTrackMotion.standard)),
      weight: 55,
    ),
  ]).animate(_confirmController);

  int _selectionToken = 0;

  @override
  void dispose() {
    _confirmController.dispose();
    super.dispose();
  }

  Future<void> _selectPreference(
    AppearanceController controller,
    AppearancePreference preference,
  ) async {
    final token = ++_selectionToken;
    final saved = await controller.select(preference);
    if (!saved || !mounted || token != _selectionToken) return;
    if (FitTrackMotion.isReducedMotion(context) ||
        !TickerMode.valuesOf(context).enabled) {
      _confirmController.value = 0.0;
      return;
    }
    _confirmController.forward(from: 0.0);
  }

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
                  child: RepaintBoundary(
                    child: ScaleTransition(
                      key: const Key('appearance_confirm_pulse'),
                      scale: _confirmScale,
                      child: SizedBox.square(
                        key: const Key('appearance_header_brand_well'),
                        dimension: AppIconSizes.large,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: brand.surface,
                            borderRadius: BorderRadius.circular(
                              AppRadii.compact,
                            ),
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
                        child: TweenAnimationBuilder<Color?>(
                          tween: ColorTween(
                            end: controller.preference == preference
                                ? colors.onPrimaryContainer
                                : colors.onSurfaceVariant,
                          ),
                          duration: FitTrackMotion.effectiveDuration(
                            context,
                            FitTrackMotion.fast,
                          ),
                          curve: FitTrackMotion.standard,
                          builder: (context, tint, _) => Icon(
                            _iconFor(preference),
                            size: AppIconSizes.small,
                            color: tint,
                          ),
                        ),
                      ),
                      label: Text(preference.label),
                      selected: controller.preference == preference,
                      onSelected: (_) =>
                          unawaited(_selectPreference(controller, preference)),
                    ),
                  ),
              ],
            ),
            _buildPersistenceError(
              context,
              theme,
              colors,
              controller.persistenceMessage,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPersistenceError(
    BuildContext context,
    ThemeData theme,
    ColorScheme colors,
    String? message,
  ) {
    final effectiveDuration = FitTrackMotion.effectiveDuration(
      context,
      FitTrackMotion.fast,
    );
    final Widget errorCard = message == null
        ? const SizedBox.shrink(key: ValueKey<String>('appearance_error_empty'))
        : Padding(
            key: ValueKey<String>(message),
            padding: const EdgeInsets.only(top: AppSpacing.md),
            child: Semantics(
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
          );

    if (effectiveDuration == Duration.zero) {
      return errorCard;
    }

    return AnimatedSize(
      duration: effectiveDuration,
      reverseDuration: effectiveDuration,
      curve: FitTrackMotion.standard,
      alignment: Alignment.topCenter,
      clipBehavior: Clip.hardEdge,
      child: AnimatedSwitcher(
        duration: effectiveDuration,
        reverseDuration: effectiveDuration,
        switchInCurve: FitTrackMotion.entrance,
        switchOutCurve: FitTrackMotion.exit,
        layoutBuilder: (currentChild, previousChildren) => Stack(
          fit: StackFit.passthrough,
          alignment: Alignment.topCenter,
          children: [
            for (final previous in previousChildren)
              IgnorePointer(child: ExcludeSemantics(child: previous)),
            ?currentChild,
          ],
        ),
        transitionBuilder: (switcherChild, animation) =>
            FadeTransition(opacity: animation, child: switcherChild),
        child: errorCard,
      ),
    );
  }
}
