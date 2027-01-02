import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_iconography.dart';
import '../domain/exercise.dart';
import 'exercise_library_filter.dart';

/// Shared collapsible filter panel used by both the Workouts Exercise Library
/// and [SearchableExercisePicker].
class ExerciseAdvancedFilterPanel extends StatelessWidget {
  const ExerciseAdvancedFilterPanel({
    required this.keyPrefix,
    required this.availableTypes,
    required this.selectedType,
    required this.onTypeChanged,
    required this.selectedDifficulty,
    required this.onDifficultyChanged,
    required this.availableEquipment,
    required this.selectedEquipment,
    required this.onEquipmentChanged,
    required this.availableMuscleGroups,
    required this.selectedMuscleGroup,
    required this.onMuscleGroupChanged,
    this.showSourceFilter = false,
    this.selectedSource = ExerciseSourceFilter.all,
    this.onSourceChanged,
    super.key,
  });

  final String keyPrefix;
  final bool showSourceFilter;
  final ExerciseSourceFilter selectedSource;
  final ValueChanged<ExerciseSourceFilter>? onSourceChanged;
  final List<ExerciseType> availableTypes;
  final ExerciseType? selectedType;
  final ValueChanged<ExerciseType?> onTypeChanged;
  final ExerciseDifficulty? selectedDifficulty;
  final ValueChanged<ExerciseDifficulty?> onDifficultyChanged;
  final List<Equipment> availableEquipment;
  final Equipment? selectedEquipment;
  final ValueChanged<Equipment?> onEquipmentChanged;
  final List<MuscleGroup> availableMuscleGroups;
  final MuscleGroup? selectedMuscleGroup;
  final ValueChanged<MuscleGroup?> onMuscleGroupChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(AppRadii.control),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.6),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (showSourceFilter && onSourceChanged != null) ...[
              _SourceFilterRow(
                keyPrefix: keyPrefix,
                selectedSource: selectedSource,
                onSourceChanged: onSourceChanged!,
                textTheme: textTheme,
                colorScheme: colorScheme,
              ),
              const SizedBox(height: AppSpacing.xs),
            ],
            ExerciseFilterChipRow<ExerciseType>(
              label: 'Exercise type',
              allKey: Key('${keyPrefix}_type_all'),
              allLabel: 'All types',
              items: availableTypes,
              selected: selectedType,
              itemKey: (type) => Key('${keyPrefix}_type_${type.name}'),
              itemLabel: exerciseTypeLabel,
              onChanged: onTypeChanged,
              textTheme: textTheme,
              colorScheme: colorScheme,
              wrapWhenWide: true,
            ),
            const SizedBox(height: AppSpacing.xs),
            ExerciseFilterChipRow<ExerciseDifficulty>(
              label: 'Difficulty',
              allKey: Key('${keyPrefix}_difficulty_all'),
              allLabel: 'All levels',
              items: ExerciseDifficulty.values,
              selected: selectedDifficulty,
              itemKey: (difficulty) =>
                  Key('${keyPrefix}_difficulty_${difficulty.name}'),
              itemLabel: exerciseDifficultyLabel,
              onChanged: onDifficultyChanged,
              textTheme: textTheme,
              colorScheme: colorScheme,
              wrapWhenWide: true,
            ),
            if (availableEquipment.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.xs),
              ExerciseFilterChipRow<Equipment>(
                label: 'Equipment',
                allKey: Key('${keyPrefix}_equipment_all'),
                allLabel: 'Any equipment',
                items: availableEquipment,
                selected: selectedEquipment,
                itemKey: (equipment) =>
                    Key('${keyPrefix}_equipment_${equipment.name}'),
                itemLabel: exerciseEquipmentLabel,
                onChanged: onEquipmentChanged,
                textTheme: textTheme,
                colorScheme: colorScheme,
              ),
            ],
            if (availableMuscleGroups.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.xs),
              ExerciseFilterChipRow<MuscleGroup>(
                label: 'Muscle group',
                allKey: Key('${keyPrefix}_muscle_all'),
                allLabel: 'All muscles',
                items: availableMuscleGroups,
                selected: selectedMuscleGroup,
                itemKey: (group) => Key('${keyPrefix}_muscle_${group.id}'),
                itemLabel: (group) => group.displayName,
                onChanged: onMuscleGroupChanged,
                textTheme: textTheme,
                colorScheme: colorScheme,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SourceFilterRow extends StatelessWidget {
  const _SourceFilterRow({
    required this.keyPrefix,
    required this.selectedSource,
    required this.onSourceChanged,
    required this.textTheme,
    required this.colorScheme,
  });

  final String keyPrefix;
  final ExerciseSourceFilter selectedSource;
  final ValueChanged<ExerciseSourceFilter> onSourceChanged;
  final TextTheme textTheme;
  final ColorScheme colorScheme;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        'Source',
        style: textTheme.labelMedium?.copyWith(
          color: colorScheme.onSurfaceVariant,
        ),
      ),
      const SizedBox(height: AppSpacing.xs),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            FilterChip(
              key: Key('${keyPrefix}_source_all'),
              label: const Text('All'),
              selected: selectedSource == ExerciseSourceFilter.all,
              onSelected: (_) => onSourceChanged(ExerciseSourceFilter.all),
            ),
            const SizedBox(width: AppSpacing.xs),
            FilterChip(
              key: Key('${keyPrefix}_source_built_in'),
              label: const Text('Built-in'),
              selected: selectedSource == ExerciseSourceFilter.builtIn,
              onSelected: (selected) => onSourceChanged(
                selected
                    ? ExerciseSourceFilter.builtIn
                    : ExerciseSourceFilter.all,
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            FilterChip(
              key: Key('${keyPrefix}_source_custom'),
              label: const Text('Custom'),
              selected: selectedSource == ExerciseSourceFilter.custom,
              onSelected: (selected) => onSourceChanged(
                selected
                    ? ExerciseSourceFilter.custom
                    : ExerciseSourceFilter.all,
              ),
            ),
          ],
        ),
      ),
    ],
  );
}

/// Reusable labeled row of single-select [FilterChip] options.
///
/// When [wrapWhenWide] is true and sufficient horizontal space is available,
/// compact option groups wrap cleanly so all choices remain visible without
/// clipping past dialog edges; narrow viewports stay horizontally scrollable to
/// prevent label truncation or overflow at enlarged text scales.
class ExerciseFilterChipRow<T> extends StatelessWidget {
  const ExerciseFilterChipRow({
    required this.label,
    required this.allKey,
    required this.allLabel,
    required this.items,
    required this.selected,
    required this.itemKey,
    required this.itemLabel,
    required this.onChanged,
    required this.textTheme,
    required this.colorScheme,
    this.wrapWhenWide = false,
    super.key,
  });

  static const double _wrapMinWidth = 420;

  final String label;
  final Key allKey;
  final String allLabel;
  final List<T> items;
  final T? selected;
  final Key Function(T) itemKey;
  final String Function(T) itemLabel;
  final ValueChanged<T?> onChanged;
  final TextTheme textTheme;
  final ColorScheme colorScheme;
  final bool wrapWhenWide;

  List<Widget> _buildChips() => [
    FilterChip(
      key: allKey,
      label: Text(allLabel),
      selected: selected == null,
      onSelected: (_) => onChanged(null),
    ),
    for (final item in items)
      FilterChip(
        key: itemKey(item),
        label: Text(itemLabel(item)),
        selected: selected == item,
        onSelected: (isSelected) => onChanged(isSelected ? item : null),
      ),
  ];

  Widget _buildHorizontalRow(List<Widget> chips) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      children: [
        for (var i = 0; i < chips.length; i++) ...[
          if (i > 0) const SizedBox(width: AppSpacing.xs),
          chips[i],
        ],
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final chips = _buildChips();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: textTheme.labelMedium?.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        if (wrapWhenWide)
          LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth >= _wrapMinWidth) {
                return Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: chips,
                );
              }
              return _buildHorizontalRow(chips);
            },
          )
        else
          _buildHorizontalRow(chips),
      ],
    );
  }
}

/// Displays active non-default exercise filters with individual removal chips
/// and a single Reset-all control.
class ExerciseActiveFiltersBar extends StatelessWidget {
  const ExerciseActiveFiltersBar({
    required this.keyPrefix,
    required this.criteria,
    required this.categoryName,
    required this.onClearCategory,
    required this.onClearSource,
    required this.onClearType,
    required this.onClearDifficulty,
    required this.onClearEquipment,
    required this.onClearMuscleGroup,
    required this.onResetAll,
    super.key,
  });

  final String keyPrefix;
  final ExerciseFilterCriteria criteria;
  final String? categoryName;
  final VoidCallback onClearCategory;
  final VoidCallback onClearSource;
  final VoidCallback onClearType;
  final VoidCallback onClearDifficulty;
  final VoidCallback onClearEquipment;
  final VoidCallback onClearMuscleGroup;
  final VoidCallback onResetAll;

  @override
  Widget build(BuildContext context) {
    final chips = <Widget>[
      if (criteria.categoryId != null && categoryName != null)
        InputChip(
          key: Key('${keyPrefix}_active_category'),
          label: Text('Category: $categoryName'),
          onDeleted: onClearCategory,
          deleteButtonTooltipMessage: 'Remove category filter',
        ),
      if (criteria.source != ExerciseSourceFilter.all)
        InputChip(
          key: Key('${keyPrefix}_active_source'),
          label: Text('Source: ${exerciseSourceFilterLabel(criteria.source)}'),
          onDeleted: onClearSource,
          deleteButtonTooltipMessage: 'Remove source filter',
        ),
      if (criteria.type != null)
        InputChip(
          key: Key('${keyPrefix}_active_type'),
          label: Text('Type: ${exerciseTypeLabel(criteria.type!)}'),
          onDeleted: onClearType,
          deleteButtonTooltipMessage: 'Remove exercise type filter',
        ),
      if (criteria.difficulty != null)
        InputChip(
          key: Key('${keyPrefix}_active_difficulty'),
          label: Text(
            'Difficulty: ${exerciseDifficultyLabel(criteria.difficulty!)}',
          ),
          onDeleted: onClearDifficulty,
          deleteButtonTooltipMessage: 'Remove difficulty filter',
        ),
      if (criteria.equipment != null)
        InputChip(
          key: Key('${keyPrefix}_active_equipment'),
          label: Text(
            'Equipment: ${exerciseEquipmentLabel(criteria.equipment!)}',
          ),
          onDeleted: onClearEquipment,
          deleteButtonTooltipMessage: 'Remove equipment filter',
        ),
      if (criteria.muscleGroup != null)
        InputChip(
          key: Key('${keyPrefix}_active_muscle'),
          label: Text('Muscle: ${criteria.muscleGroup!.displayName}'),
          onDeleted: onClearMuscleGroup,
          deleteButtonTooltipMessage: 'Remove muscle filter',
        ),
    ];

    if (chips.isEmpty) return const SizedBox.shrink();

    return Semantics(
      container: true,
      label: 'Active filters',
      child: Wrap(
        key: Key('${keyPrefix}_active_filters_bar'),
        spacing: AppSpacing.xs,
        runSpacing: AppSpacing.xs,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ...chips,
          TextButton.icon(
            key: Key('${keyPrefix}_reset_all_filters'),
            style: TextButton.styleFrom(
              minimumSize: const Size(
                AppSizes.minimumTapTarget,
                AppSizes.minimumTapTarget,
              ),
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
              tapTargetSize: MaterialTapTargetSize.padded,
            ),
            onPressed: onResetAll,
            icon: const ExcludeSemantics(
              child: Icon(
                Icons.filter_alt_off_outlined,
                size: AppIconSizes.small,
              ),
            ),
            label: const Text('Reset filters'),
          ),
        ],
      ),
    );
  }
}
