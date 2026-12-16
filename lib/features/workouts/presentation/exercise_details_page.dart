import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../domain/exercise.dart';
import '../domain/exercise_category.dart';
import '../domain/exercise_repository.dart';
import 'exercise_category_icons.dart';
import 'exercise_library_filter.dart';
import 'exercise_form_page.dart';
import 'exercise_repository_scope.dart';

/// Repository-backed exercise information page, pushed above the five-tab shell.
class ExerciseDetailsPage extends StatefulWidget {
  const ExerciseDetailsPage({required this.exerciseId, super.key});

  final String exerciseId;

  @override
  State<ExerciseDetailsPage> createState() => _ExerciseDetailsPageState();
}

class _ExerciseDetailsPageState extends State<ExerciseDetailsPage> {
  bool _started = false;
  bool _loading = true;
  bool _canRetry = false;
  bool _deleting = false;
  Exercise? _exercise;
  String? _errorTitle;
  String? _errorMessage;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _loadExercise();
    }
  }

  Future<void> _loadExercise() async {
    if (!_validExerciseId(widget.exerciseId)) {
      setState(() {
        _loading = false;
        _errorTitle = 'Exercise not available';
        _errorMessage = 'This exercise identifier is invalid.';
      });
      return;
    }
    setState(() {
      _loading = true;
      _canRetry = false;
      _errorTitle = null;
      _errorMessage = null;
    });
    try {
      final result = await ExerciseRepositoryScope.of(context)
          .getExerciseById(widget.exerciseId);
      if (!mounted) return;
      switch (result) {
        case ExerciseRepositorySuccess<Exercise?>(:final value):
          if (value == null) {
            setState(() {
              _loading = false;
              _errorTitle = 'Exercise not found';
              _errorMessage = 'This exercise is not in the available library.';
            });
            return;
          }
          if (value.id != widget.exerciseId) {
            setState(() {
              _loading = false;
              _errorTitle = 'Exercise not available';
              _errorMessage = 'The requested exercise could not be verified.';
            });
            return;
          }
          setState(() {
            _exercise = value;
            _loading = false;
          });
        case ExerciseRepositoryFailure<Exercise?>(:final kind):
          setState(() {
            _loading = false;
            _canRetry = kind != ExerciseRepositoryFailureKind.unauthenticated;
            _errorTitle = 'Exercise details unavailable';
            _errorMessage = switch (kind) {
              ExerciseRepositoryFailureKind.unauthenticated =>
                'Sign in again to access this exercise.',
              ExerciseRepositoryFailureKind.permissionDenied =>
                'You do not have permission to access this exercise.',
              ExerciseRepositoryFailureKind.ownershipMismatch =>
                'This exercise does not belong to the active account.',
              ExerciseRepositoryFailureKind.invalidData =>
                'The saved exercise details are invalid.',
              ExerciseRepositoryFailureKind.duplicateName =>
                'A custom exercise with this name already exists.',
              ExerciseRepositoryFailureKind.unavailable ||
              ExerciseRepositoryFailureKind.unexpected => 'Check your connection and retry. Built-in exercises remain available from the library.',
            };
          });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _canRetry = true;
        _errorTitle = 'Exercise details unavailable';
        _errorMessage = 'We could not load these details. Please retry.';
      });
    }
  }

  bool _validExerciseId(String value) =>
      RegExp(r'^[a-z0-9]+(?:_[a-z0-9]+)*$').hasMatch(value) ||
      RegExp(
        r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
      ).hasMatch(value);

  Future<void> _editExercise() async {
    final exercise = _exercise;
    if (exercise == null) return;
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => ExerciseFormPage(initialExercise: exercise),
      ),
    );
    if (saved == true && mounted) await _loadExercise();
  }

  Future<void> _deleteExercise() async {
    final exercise = _exercise;
    if (exercise == null || _deleting) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete custom exercise?'),
        content: Text('“${exercise.name}” will be removed from your library.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('confirm_delete_custom_exercise'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final repository = ExerciseRepositoryScope.of(context);
    if (!repository.canManageExercise(exercise)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'This exercise cannot be changed by the current account.',
          ),
        ),
      );
      return;
    }
    setState(() => _deleting = true);
    final result = await repository.deleteCustomExercise(exercise.id);
    if (!mounted) return;
    switch (result) {
      case ExerciseRepositorySuccess<void>():
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Exercise deleted.')));
        Navigator.of(context).pop(true);
      case ExerciseRepositoryFailure<void>(:final kind):
        setState(() => _deleting = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(_failureMessage(kind))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final exercise = _exercise;
    final category = exercise == null
        ? null
        : _findCategory(
            ExerciseRepositoryScope.of(context).categories,
            exercise.categoryId,
          );
    final repository = ExerciseRepositoryScope.of(context);
    final canEdit = exercise != null && repository.canManageExercise(exercise);
    return Scaffold(
      appBar: AppBar(
        title: Text(
          exercise?.name ?? 'Exercise details',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          if (canEdit) ...[
            IconButton(
              key: const Key('edit_custom_exercise'),
              tooltip: 'Edit custom exercise',
              onPressed: _deleting ? null : _editExercise,
              icon: const Icon(Icons.edit_outlined),
            ),
            IconButton(
              key: const Key('delete_custom_exercise'),
              tooltip: 'Delete custom exercise',
              onPressed: _deleting ? null : _deleteExercise,
              icon: _deleting
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.delete_outline),
            ),
          ],
        ],
      ),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : exercise == null
            ? _DetailsError(
                title: _errorTitle ?? 'Exercise not found',
                message: _errorMessage ?? 'This exercise is not available.',
                canRetry: _canRetry,
                onRetry: _loadExercise,
              )
            : category == null
            ? const _DetailsError(
                title: 'Exercise details unavailable',
                message: 'This exercise has an unsupported category.',
              )
            : _ExerciseDetailsContent(exercise: exercise, category: category),
      ),
    );
  }
}

String _failureMessage(ExerciseRepositoryFailureKind kind) => switch (kind) {
  ExerciseRepositoryFailureKind.unauthenticated =>
    'Sign in again to manage this exercise.',
  ExerciseRepositoryFailureKind.permissionDenied ||
  ExerciseRepositoryFailureKind.ownershipMismatch =>
    'This exercise cannot be changed by the current account.',
  ExerciseRepositoryFailureKind.invalidData => 'The exercise data is invalid.',
  ExerciseRepositoryFailureKind.duplicateName =>
    'You already have a custom exercise with this name.',
  ExerciseRepositoryFailureKind.unavailable ||
  ExerciseRepositoryFailureKind.unexpected =>
    'The exercise could not be deleted. Please retry.',
};

ExerciseCategory? _findCategory(
  List<ExerciseCategory> categories,
  String categoryId,
) {
  for (final category in categories) {
    if (category.id == categoryId) return category;
  }
  return null;
}

class _ExerciseDetailsContent extends StatelessWidget {
  const _ExerciseDetailsContent({
    required this.exercise,
    required this.category,
  });

  final Exercise exercise;
  final ExerciseCategory category;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SingleChildScrollView(
      key: const Key('exercise_details_scroll'),
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Icon(
                      exerciseCategoryIcon(category),
                      color: theme.colorScheme.onPrimaryContainer,
                      semanticLabel: '${category.displayName} category',
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          exercise.name,
                          key: const Key('exercise_details_name'),
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Wrap(
                          spacing: AppSpacing.sm,
                          runSpacing: AppSpacing.xs,
                          children: [
                            _Tag(label: category.displayName),
                            _Tag(
                              label: exercise.source == ExerciseSource.custom
                                  ? 'Custom'
                                  : 'Built-in',
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.lg),
              LayoutBuilder(
                builder: (context, constraints) {
                  final width = (constraints.maxWidth - AppSpacing.sm) / 2;
                  return Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.sm,
                    children: [
                      SizedBox(
                        width: width,
                        child: _ExerciseAttribute(
                          label: 'Difficulty',
                          value: exerciseDifficultyLabel(exercise.difficulty),
                          icon: Icons.signal_cellular_alt_outlined,
                        ),
                      ),
                      SizedBox(
                        width: width,
                        child: _ExerciseAttribute(
                          label: 'Exercise type',
                          value: _typeLabel(exercise.type),
                          icon: Icons.category_outlined,
                        ),
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: AppSpacing.md),
              _DetailsSection(
                title: 'About this exercise',
                child: Text(
                  exercise.description,
                  key: const Key('exercise_details_description'),
                  style: theme.textTheme.bodyLarge?.copyWith(height: 1.5),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              _DetailsSection(
                title: 'Muscles worked',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _MuscleGroup(
                      key: const Key('exercise_primary_muscles'),
                      title: 'Primary muscles',
                      muscles: exercise.primaryMuscles,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    _MuscleGroup(
                      key: const Key('exercise_secondary_muscles'),
                      title: 'Secondary muscles',
                      muscles: exercise.secondaryMuscles,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              _DetailsSection(
                title: 'Equipment',
                child:
                    exercise.equipment.isEmpty ||
                        exercise.equipment.every(
                          (equipment) => equipment == Equipment.none,
                        )
                    ? const ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.self_improvement_outlined),
                        title: Text('No equipment required'),
                      )
                    : Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.sm,
                        children: [
                          for (final equipment in exercise.equipment.where(
                            (equipment) => equipment != Equipment.none,
                          ))
                            Chip(
                              avatar: Icon(_equipmentIcon(equipment), size: 18),
                              label: Text(exerciseEquipmentLabel(equipment)),
                            ),
                        ],
                      ),
              ),
              const SizedBox(height: AppSpacing.md),
              _DetailsSection(
                title: 'Instructions',
                child: Column(
                  children: [
                    for (
                      var index = 0;
                      index < exercise.instructions.length;
                      index++
                    )
                      _InstructionStep(
                        key: Key('exercise_instruction_${index + 1}'),
                        number: index + 1,
                        text: exercise.instructions[index],
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ExerciseAttribute extends StatelessWidget {
  const _ExerciseAttribute({
    required this.label,
    required this.value,
    required this.icon,
  });

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(AppRadii.control),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: theme.colorScheme.primary),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(value, style: theme.textTheme.titleSmall),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

String _typeLabel(ExerciseType type) => switch (type) {
  ExerciseType.strength => 'Strength',
  ExerciseType.cardio => 'Cardio',
  ExerciseType.bodyweight => 'Bodyweight',
};

IconData _equipmentIcon(Equipment equipment) => switch (equipment) {
  Equipment.none => Icons.self_improvement_outlined,
  Equipment.barbell || Equipment.weightPlate => Icons.fitness_center_outlined,
  Equipment.dumbbell ||
  Equipment.kettlebell => Icons.sports_gymnastics_outlined,
  Equipment.cableMachine || Equipment.machine => Icons.settings_outlined,
  Equipment.bench => Icons.weekend_outlined,
  Equipment.pullUpBar => Icons.horizontal_rule,
  Equipment.resistanceBand => Icons.linear_scale,
  Equipment.jumpRope => Icons.replay_outlined,
  Equipment.treadmill => Icons.directions_run,
  Equipment.stationaryBike => Icons.directions_bike,
  Equipment.rower => Icons.rowing,
  Equipment.medicineBall => Icons.sports_baseball_outlined,
};

class _Tag extends StatelessWidget {
  const _Tag({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.secondaryContainer,
        borderRadius: BorderRadius.circular(100),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.xs,
        ),
        child: Text(
          label,
          style: Theme.of(context).textTheme.labelMedium
              ?.copyWith(color: colors.onSecondaryContainer),
        ),
      ),
    );
  }
}

class _DetailsSection extends StatelessWidget {
  const _DetailsSection({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              title,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            child,
          ],
        ),
      ),
    );
  }
}

class _MuscleGroup extends StatelessWidget {
  const _MuscleGroup({required this.title, required this.muscles, super.key});

  final String title;
  final List<String> muscles;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(title, style: Theme.of(context).textTheme.labelLarge),
      const SizedBox(height: AppSpacing.xs),
      Text(
        muscles.isEmpty ? 'None listed' : muscles.join(', '),
        style: Theme.of(context).textTheme.bodyMedium,
      ),
    ],
  );
}

class _InstructionStep extends StatelessWidget {
  const _InstructionStep({required this.number, required this.text, super.key});

  final int number;
  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 30,
            height: 30,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: colors.primaryContainer,
              shape: BoxShape.circle,
            ),
            child: Text(
              '$number',
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: colors.onPrimaryContainer,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Text(
              text,
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(height: 1.5),
            ),
          ),
        ],
      ),
    );
  }
}

class _DetailsError extends StatelessWidget {
  const _DetailsError({
    required this.title,
    required this.message,
    this.canRetry = false,
    this.onRetry,
  });

  final String title;
  final String message;
  final bool canRetry;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.info_outline, size: 40),
          const SizedBox(height: AppSpacing.md),
          Text(title, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: AppSpacing.sm),
          Text(message, textAlign: TextAlign.center),
          if (canRetry && onRetry != null) ...[
            const SizedBox(height: AppSpacing.md),
            FilledButton(onPressed: onRetry, child: const Text('Retry')),
          ],
        ],
      ),
    ),
  );
}
