import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../shared/widgets/app_card.dart';
import '../../progress/domain/tracking_schedule.dart';
import '../../steps/domain/daily_steps_values.dart';
import '../domain/tracking_schedule_preference.dart';
import 'tracking_preferences_controller.dart';
import 'tracking_preferences_controller_scope.dart';

/// Settings panel for configuring effective-dated personal tracking schedules
/// across all five Progress categories independently.
class TrackingPreferencesPanel extends StatelessWidget {
  const TrackingPreferencesPanel({super.key});

  static const _weekdaysMondayFirst = <int>[
    DateTime.monday,
    DateTime.tuesday,
    DateTime.wednesday,
    DateTime.thursday,
    DateTime.friday,
    DateTime.saturday,
    DateTime.sunday,
  ];

  @override
  Widget build(BuildContext context) {
    final controller = TrackingPreferencesControllerScope.maybeOf(context);
    if (controller == null) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final effectiveDateText = formatStepsDate(controller.nextEffectiveDate);
        final effectivePolicyLabel = controller.takesEffectToday
            ? 'Changes saved today take effect today ($effectiveDateText).'
            : 'Changes saved today take effect next Monday ($effectiveDateText) so your current week stays intact.';

        return AppCard(
          key: const Key('tracking_preferences_panel'),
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
                          Icons.calendar_month_outlined,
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
                      label: 'Tracking preferences',
                      child: ExcludeSemantics(
                        child: Text(
                          'Tracking preferences',
                          style: theme.textTheme.titleMedium,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Choose your preferred weekly tracking frequency for each category. Leave any category unset if you prefer not to follow a schedule.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              DecoratedBox(
                key: const Key('tracking_preferences_effective_date_notice'),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(AppRadii.control),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.sm),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ExcludeSemantics(
                        child: Icon(
                          Icons.event_available_outlined,
                          size: AppIconSizes.standard,
                          color: colors.primary,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text(
                          effectivePolicyLabel,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurface,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (controller.loading) ...[
                const SizedBox(height: AppSpacing.md),
                const LinearProgressIndicator(
                  key: Key('tracking_preferences_loading'),
                  semanticsLabel: 'Loading tracking preferences',
                ),
              ] else if (controller.loadError case final loadError?) ...[
                const SizedBox(height: AppSpacing.md),
                _InlineMessageBanner(
                  messageKey: const Key('tracking_preferences_load_error'),
                  message: loadError,
                  isError: true,
                ),
                const SizedBox(height: AppSpacing.sm),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    key: const Key('tracking_preferences_retry'),
                    onPressed: () => unawaited(controller.retry()),
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Retry'),
                  ),
                ),
              ] else if (controller.initialized) ...[
                const SizedBox(height: AppSpacing.md),
                for (
                  var i = 0;
                  i < TrackingScheduleCategory.values.length;
                  i++
                ) ...[
                  if (i > 0) const SizedBox(height: AppSpacing.md),
                  _TrackingCategoryCard(
                    category: TrackingScheduleCategory.values[i],
                    controller: controller,
                  ),
                ],
              ],
            ],
          ),
        );
      },
    );
  }
}

class _TrackingCategoryCard extends StatelessWidget {
  const _TrackingCategoryCard({
    required this.category,
    required this.controller,
  });

  final TrackingScheduleCategory category;
  final TrackingPreferencesController controller;

  IconData _iconFor(TrackingScheduleCategory category) => switch (category) {
    TrackingScheduleCategory.training => Icons.fitness_center_outlined,
    TrackingScheduleCategory.nutrition => Icons.restaurant_outlined,
    TrackingScheduleCategory.steps => Icons.directions_walk_rounded,
    TrackingScheduleCategory.hydration => Icons.water_drop_outlined,
    TrackingScheduleCategory.weight => Icons.monitor_weight_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final activeSchedule = controller.activeScheduleFor(category);
    final pendingEntry = controller.pendingEntryFor(category);
    final draft = controller.draftFor(category);
    final saving = controller.isSaving(category);
    final error = controller.errorFor(category);
    final success = controller.successFor(category);
    final validationMessage = draft.validationMessage;
    final canSave =
        !saving && draft.isValid && controller.hasUnsavedChanges(category);
    final canClear = !saving && controller.canClear(category);

    final savedSummary = describeTrackingSchedule(activeSchedule);
    final keyPrefix = 'tracking_${category.storageKey}';

    return DecoratedBox(
      key: Key('${keyPrefix}_card'),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(AppRadii.control),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ExcludeSemantics(
                  child: Icon(
                    _iconFor(category),
                    size: AppIconSizes.standard,
                    color: colors.primary,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        category.label,
                        style: theme.textTheme.titleSmall,
                      ),
                      Text(
                        category.description,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Current: $savedSummary',
              key: Key('${keyPrefix}_saved_summary'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurface,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (pendingEntry case final pending?) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Scheduled from ${formatStepsDate(pending.effectiveFrom)}: '
                '${describeTrackingSchedule(pending.schedule)}',
                key: Key('${keyPrefix}_pending_summary'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.primary,
                ),
              ),
            ],
            if (controller.isNextEffectiveDateLocked(category)) ...[
              const SizedBox(height: AppSpacing.xs),
              _InlineMessageBanner(
                messageKey: Key('${keyPrefix}_locked_date_notice'),
                message:
                    'The schedule for ${formatStepsDate(controller.nextEffectiveDate)} is already saved and cannot be overwritten. '
                    'Any new change will take effect on ${formatStepsDate(controller.effectiveDateForSave(category))}.',
                isError: false,
              ),
            ],
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                _modeChip(
                  context,
                  key: Key('${keyPrefix}_mode_unconfigured'),
                  label: 'Unset',
                  selected: draft.kind == TrackingScheduleKind.unconfigured,
                  enabled: !saving,
                  onSelected: () => controller.selectKind(
                    category,
                    TrackingScheduleKind.unconfigured,
                  ),
                ),
                _modeChip(
                  context,
                  key: Key('${keyPrefix}_mode_flexible'),
                  label: 'Days per week',
                  selected: draft.kind == TrackingScheduleKind.flexibleWeekly,
                  enabled: !saving,
                  onSelected: () => controller.selectKind(
                    category,
                    TrackingScheduleKind.flexibleWeekly,
                  ),
                ),
                _modeChip(
                  context,
                  key: Key('${keyPrefix}_mode_fixed'),
                  label: 'Specific days',
                  selected: draft.kind == TrackingScheduleKind.fixedWeekdays,
                  enabled: !saving,
                  onSelected: () => controller.selectKind(
                    category,
                    TrackingScheduleKind.fixedWeekdays,
                  ),
                ),
              ],
            ),
            if (draft.kind == TrackingScheduleKind.flexibleWeekly) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(
                'Choose how many days per week you want to track:',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: [
                  for (var days = 1; days <= 7; days++)
                    Semantics(
                      label: days == 1 ? '1 day per week' : '$days days per week',
                      selected: draft.daysPerWeek == days,
                      child: ChoiceChip(
                        key: Key('${keyPrefix}_days_$days'),
                        label: Text('$days'),
                        selected: draft.daysPerWeek == days,
                        onSelected: saving
                            ? null
                            : (_) => controller.setDaysPerWeek(category, days),
                      ),
                    ),
                ],
              ),
            ],
            if (draft.kind == TrackingScheduleKind.fixedWeekdays) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(
                'Selected days are tracking days. Unselected days are planned rest days.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: [
                  for (final isoDay
                      in TrackingPreferencesPanel._weekdaysMondayFirst)
                    _weekdayChip(
                      context,
                      keyPrefix: keyPrefix,
                      isoDay: isoDay,
                      selected: draft.weekdays.contains(isoDay),
                      enabled: !saving,
                    ),
                ],
              ),
            ],
            if (validationMessage != null) ...[
              const SizedBox(height: AppSpacing.sm),
              _InlineMessageBanner(
                messageKey: Key('${keyPrefix}_validation'),
                message: validationMessage,
                isError: true,
              ),
            ],
            if (error != null) ...[
              const SizedBox(height: AppSpacing.sm),
              _InlineMessageBanner(
                messageKey: Key('${keyPrefix}_error'),
                message: error,
                isError: true,
              ),
            ],
            if (success != null) ...[
              const SizedBox(height: AppSpacing.sm),
              _InlineMessageBanner(
                messageKey: Key('${keyPrefix}_success'),
                message: success,
                isError: false,
              ),
            ],
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton(
                  key: Key('${keyPrefix}_save'),
                  onPressed: canSave
                      ? () => unawaited(controller.saveCategory(category))
                      : null,
                  child: saving
                      ? SizedBox.square(
                          dimension: AppIconSizes.small,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: colors.onPrimary,
                            semanticsLabel: 'Saving ${category.label} schedule',
                          ),
                        )
                      : const Text('Save'),
                ),
                TextButton(
                  key: Key('${keyPrefix}_clear'),
                  onPressed: canClear
                      ? () => unawaited(controller.clearCategory(category))
                      : null,
                  child: const Text('Clear schedule'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _modeChip(
    BuildContext context, {
    required Key key,
    required String label,
    required bool selected,
    required bool enabled,
    required VoidCallback onSelected,
  }) => Semantics(
    label: '${category.label}: $label',
    selected: selected,
    child: ChoiceChip(
      key: key,
      label: Text(label),
      selected: selected,
      onSelected: enabled ? (_) => onSelected() : null,
    ),
  );

  Widget _weekdayChip(
    BuildContext context, {
    required String keyPrefix,
    required int isoDay,
    required bool selected,
    required bool enabled,
  }) {
    final shortLabel = trackingScheduleWeekdayShortLabel(isoDay);
    final roleLabel = selected ? 'tracking day' : 'rest day';
    return Semantics(
      label: '${category.label} $shortLabel, $roleLabel',
      selected: selected,
      child: FilterChip(
        key: Key('${keyPrefix}_weekday_$isoDay'),
        label: Text(shortLabel),
        selected: selected,
        onSelected: enabled
            ? (_) => controller.toggleWeekday(category, isoDay)
            : null,
      ),
    );
  }
}

class _InlineMessageBanner extends StatelessWidget {
  const _InlineMessageBanner({
    required this.messageKey,
    required this.message,
    required this.isError,
  });

  final Key messageKey;
  final String message;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final background = isError
        ? colors.errorContainer
        : colors.secondaryContainer;
    final foreground = isError
        ? colors.onErrorContainer
        : colors.onSecondaryContainer;
    final icon = isError
        ? Icons.error_outline_rounded
        : Icons.check_circle_outline_rounded;

    return Semantics(
      container: true,
      liveRegion: true,
      label: message,
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(AppRadii.control),
          ),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.sm),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, size: AppIconSizes.standard, color: foreground),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    message,
                    key: messageKey,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: foreground,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
