import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../shared/widgets/app_card.dart';
import '../domain/home_dashboard.dart';

/// Daily snapshot presentation. Values and availability come only from the
/// aggregate summary; this widget does not load or calculate feature data.
class HomeDashboardContent extends StatelessWidget {
  const HomeDashboardContent({
    required this.summary,
    required this.onOpenWorkouts,
    required this.onOpenNutrition,
    required this.onOpenHydration,
    required this.onOpenSteps,
    required this.onOpenWeight,
    required this.onLogWeight,
    super.key,
  });

  final HomeDashboardDailySummary summary;
  final VoidCallback onOpenWorkouts;
  final VoidCallback onOpenNutrition;
  final VoidCallback onOpenHydration;
  final VoidCallback onOpenSteps;
  final VoidCallback onOpenWeight;
  final VoidCallback onLogWeight;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Daily overview', style: theme.textTheme.titleLarge),
        const SizedBox(height: AppSpacing.sm),
        AppCard(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= 520 ? 3 : 2;
              final itemWidth =
                  (constraints.maxWidth - AppSpacing.sm * (columns - 1)) /
                  columns;
              return Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  _OverviewMetric(
                    width: itemWidth,
                    icon: Icons.fitness_center_outlined,
                    label: 'Workouts',
                    value: _workoutOverview(summary.workouts),
                  ),
                  _OverviewMetric(
                    width: itemWidth,
                    icon: Icons.local_fire_department_outlined,
                    label: 'Calories',
                    value: _calorieOverview(summary.nutrition),
                  ),
                  _OverviewMetric(
                    width: itemWidth,
                    icon: Icons.water_drop_outlined,
                    label: 'Water',
                    value: _hydrationOverview(summary.hydration),
                  ),
                  _OverviewMetric(
                    width: itemWidth,
                    icon: Icons.directions_walk_outlined,
                    label: 'Steps',
                    value: _stepsOverview(summary.steps),
                  ),
                  _OverviewMetric(
                    width: itemWidth,
                    icon: Icons.monitor_weight_outlined,
                    label: 'Latest weight',
                    value: _weightOverview(summary.weight),
                  ),
                ],
              );
            },
          ),
        ),
        if (summary.isPartial) ...[
          const SizedBox(height: AppSpacing.sm),
          Semantics(
            liveRegion: true,
            child: Card(
              color: colors.tertiaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.info_outline, color: colors.onTertiaryContainer),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        'Some dashboard information is unavailable. Other loaded sections are still shown.',
                        style: TextStyle(color: colors.onTertiaryContainer),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.lg),
        _workoutCard(context),
        const SizedBox(height: AppSpacing.md),
        _nutritionCard(context),
        const SizedBox(height: AppSpacing.md),
        _hydrationCard(context),
        const SizedBox(height: AppSpacing.md),
        _stepsCard(context),
        const SizedBox(height: AppSpacing.md),
        _weightCard(context),
      ],
    );
  }

  Widget _workoutCard(BuildContext context) {
    final section = summary.workouts;
    if (section case HomeDashboardUnavailable<HomeDashboardWorkoutSummary>(
      :final reason,
    )) {
      return _UnavailableCard(
        icon: Icons.fitness_center_outlined,
        title: 'Workout activity',
        message: _unavailableLabel(reason),
        onOpen: onOpenWorkouts,
        actionLabel: 'Open Workouts',
      );
    }

    final workout =
        (section as HomeDashboardAvailable<HomeDashboardWorkoutSummary>).value;
    final strength = _sectionValue(workout.completedStrengthSessions);
    final strengthDuration = _sectionValue(
      workout.completedStrengthDurationSeconds,
    );
    final cardio = _sectionValue(workout.cardio);
    return _FeatureCard(
      icon: Icons.fitness_center_outlined,
      title: 'Workout activity',
      subtitle: 'Completed strength sessions and cardio for today.',
      onOpen: onOpenWorkouts,
      actionLabel: 'Open Workouts',
      children: [
        _DataLine(
          label: 'Completed workouts',
          value: strength == null
              ? _sectionUnavailable(workout.completedStrengthSessions)
              : strength == 0
              ? 'None today'
              : '$strength',
        ),
        _DataLine(
          label: 'Strength duration',
          value: strength == 0
              ? 'None recorded'
              : strengthDuration == null
              ? _sectionUnavailable(workout.completedStrengthDurationSeconds)
              : _durationLabel(strengthDuration),
        ),
        _DataLine(
          label: 'Recent workout',
          value: switch (workout.recentStrengthWorkoutName) {
            HomeDashboardAvailable(value: final name) =>
              name == null || name.isEmpty ? 'None today' : name,
            HomeDashboardUnavailable(:final reason) => _unavailableLabel(
              reason,
            ),
          },
        ),
        _DataLine(
          label: 'Cardio activities',
          value: cardio == null
              ? _sectionUnavailable(workout.cardio)
              : cardio.activityCount == 0
              ? 'None today'
              : '${cardio.activityCount} · ${_durationLabel(cardio.durationSeconds)}',
        ),
      ],
    );
  }

  Widget _nutritionCard(BuildContext context) {
    final section = summary.nutrition;
    if (section case HomeDashboardUnavailable<HomeDashboardNutritionSummary>(
      :final reason,
    )) {
      return _UnavailableCard(
        icon: Icons.restaurant_outlined,
        title: 'Nutrition',
        message: _unavailableLabel(reason),
        onOpen: onOpenNutrition,
        actionLabel: 'Open Nutrition',
      );
    }
    final nutrition =
        (section as HomeDashboardAvailable<HomeDashboardNutritionSummary>)
            .value;
    final intake = nutrition.intake;
    final target = switch (nutrition.goals) {
      HomeDashboardAvailable(value: final goals) => goals?.dailyCaloriesKcal,
      _ => null,
    };
    final goalLabel = switch (nutrition.goals) {
      HomeDashboardAvailable(value: final goals) =>
        goals?.dailyCaloriesKcal == null
            ? 'Not set'
            : '${_number(goals!.dailyCaloriesKcal!)} kcal',
      HomeDashboardUnavailable(:final reason) => _unavailableLabel(reason),
    };
    final calorieLabel = intake.entryCount == 0
        ? 'No meals logged'
        : '${_number(intake.caloriesKcal)} kcal';
    final calorieDifference = target == null
        ? null
        : target - intake.caloriesKcal;
    return _FeatureCard(
      icon: Icons.restaurant_outlined,
      title: 'Nutrition',
      subtitle:
          'Saved meal snapshots for ${intake.entryCount} ${intake.entryCount == 1 ? 'entry' : 'entries'}.',
      onOpen: onOpenNutrition,
      actionLabel: 'Open Nutrition',
      children: [
        _DataLine(label: 'Calories consumed', value: calorieLabel),
        _DataLine(label: 'Daily calorie target', value: goalLabel),
        if (calorieDifference != null && intake.entryCount > 0)
          _DataLine(
            label: calorieDifference >= 0 ? 'Remaining' : 'Over target',
            value: '${_number(calorieDifference.abs())} kcal',
          ),
        _DataLine(
          label: 'Protein',
          value: intake.entryCount == 0
              ? 'No meals logged'
              : '${_number(intake.proteinG)} g',
        ),
        _DataLine(
          label: 'Carbohydrates',
          value: intake.entryCount == 0
              ? 'No meals logged'
              : '${_number(intake.carbohydratesG)} g',
        ),
        _DataLine(
          label: 'Fat',
          value: intake.entryCount == 0
              ? 'No meals logged'
              : '${_number(intake.fatG)} g',
        ),
      ],
    );
  }

  Widget _hydrationCard(BuildContext context) {
    final section = summary.hydration;
    if (section case HomeDashboardUnavailable<HomeDashboardHydrationSummary>(
      :final reason,
    )) {
      return _UnavailableCard(
        icon: Icons.water_drop_outlined,
        title: 'Hydration',
        message: _unavailableLabel(reason),
        onOpen: onOpenHydration,
        actionLabel: 'Open Hydration',
      );
    }
    final hydration =
        (section as HomeDashboardAvailable<HomeDashboardHydrationSummary>)
            .value;
    final consumed = hydration.consumedMl;
    final goalState = hydration.goal;
    final goal = switch (goalState) {
      HomeDashboardAvailable(value: final value) => value,
      _ => null,
    };
    final goalLabel = switch (goalState) {
      HomeDashboardAvailable(value: final value) =>
        value == null ? 'Not set' : _water(goal!.targetMl),
      HomeDashboardUnavailable(:final reason) => _unavailableLabel(reason),
    };
    final remaining = goal == null ? null : goal.targetMl - consumed;
    return _FeatureCard(
      icon: Icons.water_drop_outlined,
      title: 'Hydration',
      subtitle: 'Water recorded today.',
      onOpen: onOpenHydration,
      actionLabel: 'Open Hydration',
      actionKey: const Key('home_open_hydration'),
      children: [
        _DataLine(
          label: 'Consumed',
          value: consumed == 0 ? 'No water logged' : _water(consumed),
        ),
        _DataLine(label: 'Daily goal', value: goalLabel),
        if (remaining != null)
          _DataLine(
            label: remaining > 0 ? 'Remaining' : 'Goal status',
            value: remaining > 0
                ? _water(remaining)
                : remaining == 0
                ? 'Goal reached'
                : '${_water(remaining.abs())} over goal',
          ),
      ],
    );
  }

  Widget _stepsCard(BuildContext context) {
    final section = summary.steps;
    if (section case HomeDashboardUnavailable<HomeDashboardStepsSummary>(
      :final reason,
    )) {
      return _UnavailableCard(
        icon: Icons.directions_walk_outlined,
        title: 'Daily Steps',
        message: _unavailableLabel(reason),
        onOpen: onOpenSteps,
        actionLabel: 'Open Daily Steps',
      );
    }
    final steps =
        (section as HomeDashboardAvailable<HomeDashboardStepsSummary>).value;
    final goalState = steps.goal;
    final goal = switch (goalState) {
      HomeDashboardAvailable(value: final value) => value,
      _ => null,
    };
    final goalLabel = switch (goalState) {
      HomeDashboardAvailable(value: final value) =>
        value == null ? 'Not set' : '${goal!.dailyTarget} steps',
      HomeDashboardUnavailable(:final reason) => _unavailableLabel(reason),
    };
    final remaining = steps.record == null || goal == null
        ? null
        : goal.dailyTarget - steps.record!.stepCount;
    return _FeatureCard(
      icon: Icons.directions_walk_outlined,
      title: 'Daily Steps',
      subtitle: 'Today’s manually recorded activity.',
      onOpen: onOpenSteps,
      actionLabel: 'Open Daily Steps',
      actionKey: const Key('home_open_daily_steps'),
      children: [
        _DataLine(
          label: 'Recorded steps',
          value: steps.record == null
              ? 'Not recorded'
              : '${_groupInteger(steps.record!.stepCount)} steps',
        ),
        _DataLine(label: 'Daily goal', value: goalLabel),
        if (remaining != null)
          _DataLine(
            label: remaining > 0 ? 'Remaining' : 'Goal status',
            value: remaining > 0
                ? '${_groupInteger(remaining)} steps'
                : remaining == 0
                ? 'Goal reached'
                : '${_groupInteger(remaining.abs())} steps over goal',
          ),
      ],
    );
  }

  Widget _weightCard(BuildContext context) {
    final section = summary.weight;
    if (section case HomeDashboardUnavailable<HomeDashboardWeightSummary>(
      :final reason,
    )) {
      return _UnavailableCard(
        icon: Icons.monitor_weight_outlined,
        title: 'Weight Management',
        message: _unavailableLabel(reason),
        onOpen: onOpenWeight,
        actionLabel: 'Open Weight Management',
      );
    }
    final weight =
        (section as HomeDashboardAvailable<HomeDashboardWeightSummary>).value;
    final latest = weight.latest;
    final goalState = weight.goal;
    final goal = switch (goalState) {
      HomeDashboardAvailable(value: final value) => value,
      _ => null,
    };
    final latestLabel = latest == null
        ? 'No measurement recorded'
        : '${latest.weightKg.toStringAsFixed(2)} kg · ${MaterialLocalizations.of(context).formatMediumDate(latest.measuredOn)}';
    final goalLabel = switch (goalState) {
      HomeDashboardAvailable(value: final value) =>
        value == null
            ? 'Not set'
            : '${goal!.targetWeightKg.toStringAsFixed(2)} kg',
      HomeDashboardUnavailable(:final reason) => _unavailableLabel(reason),
    };
    return _FeatureCard(
      icon: Icons.monitor_weight_outlined,
      title: 'Weight Management',
      subtitle: 'Latest saved measurement and chosen target.',
      onOpen: onOpenWeight,
      actionLabel: 'Open Weight Management',
      actionKey: const Key('home_open_weight_management'),
      secondaryActionLabel: 'Log a measurement',
      onSecondaryAction: onLogWeight,
      secondaryActionKey: const Key('home_log_weight'),
      children: [
        _DataLine(label: 'Latest weight', value: latestLabel),
        _DataLine(label: 'Weight goal', value: goalLabel),
        if (latest != null && goal != null)
          _DataLine(
            label: 'Difference',
            value: _weightDifference(latest.weightKg, goal.targetWeightKg),
          ),
      ],
    );
  }
}

class _OverviewMetric extends StatelessWidget {
  const _OverviewMetric({
    required this.width,
    required this.icon,
    required this.label,
    required this.value,
  });

  final double width;
  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      label: '$label: $value',
      child: SizedBox(
        width: width,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, color: colors.primary),
                const SizedBox(height: AppSpacing.xs),
                Text(label, style: Theme.of(context).textTheme.labelLarge),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FeatureCard extends StatelessWidget {
  const _FeatureCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onOpen,
    required this.actionLabel,
    required this.children,
    this.actionKey,
    this.secondaryActionLabel,
    this.onSecondaryAction,
    this.secondaryActionKey,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final List<Widget> children;
  final VoidCallback onOpen;
  final String actionLabel;
  final Key? actionKey;
  final String? secondaryActionLabel;
  final VoidCallback? onSecondaryAction;
  final Key? secondaryActionKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, color: colors.primary),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: theme.textTheme.titleMedium),
                    Text(subtitle, style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          ...children,
          const SizedBox(height: AppSpacing.sm),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              key: actionKey,
              onPressed: onOpen,
              icon: const Icon(Icons.open_in_new_outlined),
              label: Text(actionLabel),
            ),
          ),
          if (secondaryActionLabel != null && onSecondaryAction != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: secondaryActionKey,
                onPressed: onSecondaryAction,
                icon: const Icon(Icons.add),
                label: Text(secondaryActionLabel!),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _UnavailableCard extends StatelessWidget {
  const _UnavailableCard({
    required this.icon,
    required this.title,
    required this.message,
    required this.onOpen,
    required this.actionLabel,
  });

  final IconData icon;
  final String title;
  final String message;
  final VoidCallback onOpen;
  final String actionLabel;

  @override
  Widget build(BuildContext context) => _FeatureCard(
    icon: icon,
    title: title,
    subtitle: message,
    onOpen: onOpen,
    actionLabel: actionLabel,
    children: const [],
  );
}

class _DataLine extends StatelessWidget {
  const _DataLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: Text(label)),
        const SizedBox(width: AppSpacing.md),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );
}

T? _sectionValue<T>(HomeDashboardSection<T> section) => switch (section) {
  HomeDashboardAvailable<T>(:final value) => value,
  HomeDashboardUnavailable<T>() => null,
};

String _sectionUnavailable<T>(HomeDashboardSection<T> section) =>
    switch (section) {
      HomeDashboardUnavailable<T>(:final reason) => _unavailableLabel(reason),
      HomeDashboardAvailable<T>() => 'Unavailable',
    };

String _unavailableLabel(
  HomeDashboardUnavailableReason reason,
) => switch (reason) {
  HomeDashboardUnavailableReason.notConfigured => 'Not available',
  HomeDashboardUnavailableReason.unauthenticated => 'Sign in to view this data',
  HomeDashboardUnavailableReason.permissionDenied => 'Access unavailable',
  HomeDashboardUnavailableReason.ownershipMismatch => 'Data unavailable',
  HomeDashboardUnavailableReason.invalidData => 'Data unavailable',
  HomeDashboardUnavailableReason.conflict => 'Refresh to see the latest data',
  HomeDashboardUnavailableReason.unavailable ||
  HomeDashboardUnavailableReason.unexpected => 'Temporarily unavailable',
};

String _workoutOverview(
  HomeDashboardSection<HomeDashboardWorkoutSummary> section,
) {
  final summary = _sectionValue(section);
  if (summary == null) return _sectionUnavailable(section);
  final strength = _sectionValue(summary.completedStrengthSessions);
  final cardio = _sectionValue(summary.cardio);
  if (strength == null || cardio == null) return 'Partial information';
  final count = strength + cardio.activityCount;
  return count == 0
      ? 'No activity'
      : '$count ${count == 1 ? 'activity' : 'activities'}';
}

String _calorieOverview(
  HomeDashboardSection<HomeDashboardNutritionSummary> section,
) {
  final nutrition = _sectionValue(section);
  if (nutrition == null) return _sectionUnavailable(section);
  if (nutrition.intake.entryCount == 0) return 'No meals logged';
  return '${_number(nutrition.intake.caloriesKcal)} kcal';
}

String _hydrationOverview(
  HomeDashboardSection<HomeDashboardHydrationSummary> section,
) {
  final hydration = _sectionValue(section);
  if (hydration == null) return _sectionUnavailable(section);
  return hydration.consumedMl == 0
      ? 'No water logged'
      : _water(hydration.consumedMl);
}

String _stepsOverview(HomeDashboardSection<HomeDashboardStepsSummary> section) {
  final steps = _sectionValue(section);
  if (steps == null) return _sectionUnavailable(section);
  return steps.record == null
      ? 'Not recorded'
      : '${_groupInteger(steps.record!.stepCount)} steps';
}

String _weightOverview(
  HomeDashboardSection<HomeDashboardWeightSummary> section,
) {
  final weight = _sectionValue(section);
  if (weight == null) return _sectionUnavailable(section);
  final latest = weight.latest;
  return latest == null
      ? 'Not recorded'
      : '${latest.weightKg.toStringAsFixed(2)} kg';
}

String _durationLabel(int seconds) {
  final minutes = seconds ~/ 60;
  final remainingSeconds = seconds % 60;
  if (minutes == 0) return '$remainingSeconds sec';
  if (remainingSeconds == 0) return '$minutes min';
  return '$minutes min $remainingSeconds sec';
}

String _groupInteger(int value) {
  final digits = value.toString();
  final result = StringBuffer();
  for (var index = 0; index < digits.length; index++) {
    if (index > 0 && (digits.length - index) % 3 == 0) result.write(',');
    result.write(digits[index]);
  }
  return result.toString();
}

String _water(int milliliters) => milliliters >= 1000
    ? '${(milliliters / 1000).toStringAsFixed(milliliters % 1000 == 0 ? 0 : 2)} L'
    : '$milliliters ml';

String _number(num value) {
  if (value % 1 == 0) return _groupInteger(value.toInt());
  final parts = value.toStringAsFixed(1).split('.');
  return '${_groupInteger(int.parse(parts[0]))}.${parts[1]}';
}

String _weightDifference(double currentKg, double targetKg) {
  final difference = currentKg - targetKg;
  if (difference.abs() < 0.005) return 'At your target';
  return difference > 0
      ? '${difference.abs().toStringAsFixed(2)} kg above target'
      : '${difference.abs().toStringAsFixed(2)} kg below target';
}
