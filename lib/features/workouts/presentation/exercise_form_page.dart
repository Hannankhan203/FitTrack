import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../domain/exercise.dart';
import '../domain/exercise_repository.dart';
import 'exercise_repository_scope.dart';

/// Create or edit a custom exercise. Ownership is always assigned/verified by
/// the injected repository.
class ExerciseFormPage extends StatefulWidget {
  const ExerciseFormPage({this.initialExercise, super.key});

  final Exercise? initialExercise;

  @override
  State<ExerciseFormPage> createState() => _ExerciseFormPageState();
}

class _ExerciseFormPageState extends State<ExerciseFormPage> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _description;
  late final TextEditingController _instructions;
  late final TextEditingController _primaryMuscles;
  late final TextEditingController _secondaryMuscles;
  late String _categoryId;
  late ExerciseDifficulty _difficulty;
  late ExerciseType _type;
  late Set<Equipment> _equipment;
  bool _saving = false;
  String? _error;

  bool get _editing => widget.initialExercise != null;

  @override
  void initState() {
    super.initState();
    final exercise = widget.initialExercise;
    _name = TextEditingController(text: exercise?.name ?? '');
    _description = TextEditingController(text: exercise?.description ?? '');
    _instructions = TextEditingController(
      text: exercise?.instructions.join('\n') ?? '',
    );
    _primaryMuscles = TextEditingController(
      text: exercise?.primaryMuscles.join(', ') ?? '',
    );
    _secondaryMuscles = TextEditingController(
      text: exercise?.secondaryMuscles.join(', ') ?? '',
    );
    _categoryId = exercise?.categoryId ?? '';
    _difficulty = exercise?.difficulty ?? ExerciseDifficulty.beginner;
    _type = exercise?.type ?? ExerciseType.strength;
    _equipment = exercise?.equipment.toSet() ?? <Equipment>{Equipment.none};
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _instructions.dispose();
    _primaryMuscles.dispose();
    _secondaryMuscles.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final repository = ExerciseRepositoryScope.of(context);
    final categories = repository.categories;
    final selectedCategoryId =
        categories.any((value) => value.id == _categoryId)
        ? _categoryId
        : categories.first.id;
    final initialExercise = widget.initialExercise;
    if (initialExercise != null &&
        !repository.canManageExercise(initialExercise)) {
      return Scaffold(
        appBar: AppBar(title: const Text('Exercise unavailable')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(AppSpacing.lg),
            child: Text('Only your own custom exercises can be edited.'),
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(title: Text(_editing ? 'Edit exercise' : 'Add exercise')),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children:
                    [
                          if (!repository.canManageCustomExercises)
                            const Card(
                              child: Padding(
                                padding: EdgeInsets.all(AppSpacing.md),
                                child: Text(
                                  'Custom exercise management requires an authenticated account and an available Supabase connection. Your entries will not be saved locally.',
                                ),
                              ),
                            ),
                          if (_error case final error?) ...[
                            const SizedBox(height: AppSpacing.sm),
                            Text(
                              error,
                              key: const Key('custom_exercise_form_error'),
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          ],
                          _textField(
                            controller: _name,
                            label: 'Exercise name',
                            requiredField: true,
                            maxLength: 100,
                            key: const Key('custom_exercise_name'),
                          ),
                          DropdownButtonFormField<String>(
                            initialValue: selectedCategoryId,
                            decoration: const InputDecoration(
                              labelText: 'Category',
                            ),
                            items: [
                              for (final category in categories)
                                DropdownMenuItem(
                                  value: category.id,
                                  child: Text(category.displayName),
                                ),
                            ],
                            onChanged: (value) =>
                                setState(() => _categoryId = value!),
                          ),
                          _textField(
                            controller: _description,
                            label: 'Description',
                            requiredField: true,
                            maxLength: 600,
                            maxLines: 3,
                            key: const Key('custom_exercise_description'),
                          ),
                          _textField(
                            controller: _instructions,
                            label: 'Instructions (one step per line)',
                            requiredField: true,
                            maxLines: 6,
                            helperText: 'Enter 2 to 20 steps, in order.',
                            key: const Key('custom_exercise_instructions'),
                          ),
                          _textField(
                            controller: _primaryMuscles,
                            label: 'Primary muscles (comma separated)',
                            requiredField: true,
                            helperText: 'Enter up to 10 muscles.',
                            key: const Key('custom_exercise_primary_muscles'),
                          ),
                          _textField(
                            controller: _secondaryMuscles,
                            label: 'Secondary muscles (comma separated)',
                            requiredField: false,
                            helperText: 'Optional.',
                            key: const Key('custom_exercise_secondary_muscles'),
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          Text(
                            'Equipment',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          Wrap(
                            spacing: AppSpacing.xs,
                            children: [
                              for (final equipment in Equipment.values)
                                FilterChip(
                                  label: Text(_label(equipment.name)),
                                  selected: _equipment.contains(equipment),
                                  onSelected: (selected) => setState(() {
                                    if (equipment == Equipment.none) {
                                      _equipment = selected
                                          ? {Equipment.none}
                                          : <Equipment>{};
                                    } else {
                                      _equipment.remove(Equipment.none);
                                      if (selected) {
                                        _equipment.add(equipment);
                                      } else {
                                        _equipment.remove(equipment);
                                      }
                                    }
                                  }),
                                ),
                            ],
                          ),
                          DropdownButtonFormField<ExerciseDifficulty>(
                            initialValue: _difficulty,
                            decoration: const InputDecoration(
                              labelText: 'Difficulty',
                            ),
                            items: [
                              for (final value in ExerciseDifficulty.values)
                                DropdownMenuItem(
                                  value: value,
                                  child: Text(_label(value.name)),
                                ),
                            ],
                            onChanged: (value) =>
                                setState(() => _difficulty = value!),
                          ),
                          DropdownButtonFormField<ExerciseType>(
                            initialValue: _type,
                            decoration: const InputDecoration(
                              labelText: 'Exercise type',
                            ),
                            items: [
                              for (final value in ExerciseType.values)
                                DropdownMenuItem(
                                  value: value,
                                  child: Text(_label(value.name)),
                                ),
                            ],
                            onChanged: (value) =>
                                setState(() => _type = value!),
                          ),
                          const SizedBox(height: AppSpacing.md),
                          FilledButton.icon(
                            key: const Key('custom_exercise_save'),
                            onPressed: _saving ? null : _save,
                            icon: _saving
                                ? const SizedBox.square(
                                    dimension: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.save_outlined),
                            label: Text(_saving ? 'Saving…' : 'Save exercise'),
                          ),
                        ]
                        .expand(
                          (child) => [
                            child,
                            const SizedBox(height: AppSpacing.md),
                          ],
                        )
                        .toList(),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _textField({
    required TextEditingController controller,
    required String label,
    required bool requiredField,
    Key? key,
    int maxLines = 1,
    int? maxLength,
    String? helperText,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.md),
    child: TextFormField(
      key: key,
      controller: controller,
      maxLines: maxLines,
      maxLength: maxLength,
      decoration: InputDecoration(labelText: label, helperText: helperText),
      validator: (value) {
        final text = value?.trim() ?? '';
        if (requiredField && text.isEmpty) return 'This field is required.';
        if (maxLength != null && text.length > maxLength) {
          return 'Use no more than $maxLength characters.';
        }
        return null;
      },
    ),
  );

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    if (!_formKey.currentState!.validate()) return;
    final instructions = _splitLines(_instructions.text);
    final primary = _splitCommaList(_primaryMuscles.text);
    final secondary = _splitCommaList(_secondaryMuscles.text);
    if (instructions.length < 2 || instructions.length > 20) {
      setState(
        () => _error = 'Enter between 2 and 20 non-empty instruction steps.',
      );
      return;
    }
    if (primary.isEmpty || primary.length > 10) {
      setState(() => _error = 'Enter between 1 and 10 primary muscles.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final repository = ExerciseRepositoryScope.of(context);
    final initial = widget.initialExercise;
    final result = initial == null
        ? await repository.createCustomExercise(
            ExerciseDraft(
              name: _name.text.trim(),
              categoryId: _categoryId,
              description: _description.text.trim(),
              instructions: instructions,
              primaryMuscles: primary,
              secondaryMuscles: secondary,
              equipment: _equipment.toList(growable: false),
              difficulty: _difficulty,
              type: _type,
            ),
          )
        : await repository.updateCustomExercise(
            Exercise(
              id: initial.id,
              name: _name.text.trim(),
              categoryId: _categoryId,
              description: _description.text.trim(),
              instructions: instructions,
              primaryMuscles: primary,
              secondaryMuscles: secondary,
              equipment: _equipment.toList(growable: false),
              difficulty: _difficulty,
              type: _type,
              source: ExerciseSource.custom,
              ownerUserId: initial.ownerUserId,
              createdAt: initial.createdAt,
              updatedAt: initial.updatedAt,
            ),
          );
    if (!mounted) return;
    setState(() => _saving = false);
    switch (result) {
      case ExerciseRepositorySuccess<Exercise>():
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(_editing ? 'Exercise updated.' : 'Exercise created.'),
          ),
        );
        Navigator.of(context).pop(true);
      case ExerciseRepositoryFailure<Exercise>(:final kind):
        setState(() => _error = _failureMessage(kind));
    }
  }
}

String _failureMessage(ExerciseRepositoryFailureKind kind) => switch (kind) {
  ExerciseRepositoryFailureKind.unauthenticated =>
    'Sign in again before saving custom exercises.',
  ExerciseRepositoryFailureKind.unavailable => 'Custom exercise management requires an available Supabase connection. Your changes are still here; retry when connected.',
  ExerciseRepositoryFailureKind.permissionDenied ||
  ExerciseRepositoryFailureKind.ownershipMismatch =>
    'This exercise cannot be changed by the current account.',
  ExerciseRepositoryFailureKind.invalidData =>
    'Some exercise values are invalid. Review the fields and try again.',
  ExerciseRepositoryFailureKind.duplicateName =>
    'You already have a custom exercise with this name.',
  ExerciseRepositoryFailureKind.unexpected => 'The exercise could not be saved. Your entries are still here; please retry.',
};

List<String> _splitLines(String value) => value
    .split('\n')
    .map((part) => part.trim())
    .where((part) => part.isNotEmpty)
    .toList(growable: false);

List<String> _splitCommaList(String value) => value
    .split(',')
    .map((part) => part.trim())
    .where((part) => part.isNotEmpty)
    .toSet()
    .toList(growable: false);

String _label(String value) => value
    .replaceAllMapped(
      RegExp(r'([a-z])([A-Z])'),
      (match) => '${match[1]} ${match[2]}',
    )
    .split('_')
    .map(
      (word) =>
          word.isEmpty ? word : '${word[0].toUpperCase()}${word.substring(1)}',
    )
    .join(' ');
