import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_iconography.dart';
import '../domain/exercise.dart';
import '../domain/exercise_category.dart';
import '../domain/exercise_repository.dart';
import 'exercise_category_icons.dart';
import 'exercise_library_filter.dart';
import 'exercise_repository_scope.dart';

/// Create or edit a custom exercise. Ownership is always assigned/verified by
/// the injected repository.
class ExerciseFormPage extends StatefulWidget {
  const ExerciseFormPage({
    this.initialExercise,
    this.initialCategoryId,
    super.key,
  });

  final Exercise? initialExercise;
  final String? initialCategoryId;

  @override
  State<ExerciseFormPage> createState() => _ExerciseFormPageState();
}

class _InstructionEntry {
  _InstructionEntry({required this.id, String text = ''})
    : controller = TextEditingController(text: text);

  final int id;
  final TextEditingController controller;

  void dispose() => controller.dispose();
}

class _ExerciseFormPageState extends State<ExerciseFormPage> {
  static const int _minInstructions = 2;
  static const int _maxInstructions = 20;
  static const int _maxPrimaryMuscles = 10;

  final _formKey = GlobalKey<FormState>();
  final _basicSectionKey = GlobalKey();
  final _classificationSectionKey = GlobalKey();
  final _musclesSectionKey = GlobalKey();
  final _instructionsSectionKey = GlobalKey();

  late final TextEditingController _name;
  late final TextEditingController _description;
  late final TextEditingController _primaryMuscleInput;
  late final TextEditingController _secondaryMuscleInput;
  late final List<String> _primaryMuscles;
  late final List<String> _secondaryMuscles;
  late final List<_InstructionEntry> _instructionEntries;

  int _nextStepId = 0;
  int _typeSyncCount = 0;
  String? _categoryId;
  late ExerciseDifficulty _difficulty;
  late ExerciseType _type;
  bool _typeManuallySelected = false;
  late Set<Equipment> _equipment;
  bool _saving = false;
  bool _submitted = false;
  String? _primaryMuscleError;
  String? _secondaryMuscleError;
  String? _instructionsError;
  String? _error;

  bool get _editing => widget.initialExercise != null;

  bool _isCardioCategory(
    String? categoryId,
    List<ExerciseCategory> categories,
  ) {
    if (categoryId == null) return false;
    for (final category in categories) {
      if (category.id == categoryId) {
        return category.id == 'cardio' ||
            category.displayName.trim().toLowerCase() == 'cardio';
      }
    }
    return categoryId == 'cardio';
  }

  @override
  void initState() {
    super.initState();
    final exercise = widget.initialExercise;
    _name = TextEditingController(text: exercise?.name ?? '');
    _description = TextEditingController(text: exercise?.description ?? '');
    _primaryMuscleInput = TextEditingController();
    _secondaryMuscleInput = TextEditingController();
    _primaryMuscles = _dedupeMuscles(exercise?.primaryMuscles ?? const []);
    _secondaryMuscles = _dedupeMuscles(exercise?.secondaryMuscles ?? const []);

    final initialSteps = exercise?.instructions ?? const <String>[];
    _instructionEntries = [
      for (final step in initialSteps)
        _InstructionEntry(id: _nextStepId++, text: step),
    ];
    if (exercise == null || exercise.categoryId != 'cardio') {
      while (_instructionEntries.length < _minInstructions) {
        _instructionEntries.add(_InstructionEntry(id: _nextStepId++));
      }
    }

    _categoryId = exercise?.categoryId ?? widget.initialCategoryId;
    _difficulty = exercise?.difficulty ?? ExerciseDifficulty.beginner;
    _typeManuallySelected = exercise != null;
    _type =
        exercise?.type ??
        (_categoryId == 'cardio' ? ExerciseType.cardio : ExerciseType.strength);
    _equipment = exercise?.equipment.toSet() ?? <Equipment>{Equipment.none};
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final categories = ExerciseRepositoryScope.of(context).categories;
    if (categories.isEmpty) return;
    final current = _categoryId;
    if (current == null ||
        !categories.any((category) => category.id == current)) {
      final preferredCategory =
          widget.initialExercise?.categoryId ?? widget.initialCategoryId;
      if (preferredCategory != null &&
          categories.any((category) => category.id == preferredCategory)) {
        _categoryId = preferredCategory;
      } else {
        _categoryId = categories.first.id;
      }
      if (!_editing &&
          !_typeManuallySelected &&
          _isCardioCategory(_categoryId, categories)) {
        _type = ExerciseType.cardio;
      }
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _primaryMuscleInput.dispose();
    _secondaryMuscleInput.dispose();
    for (final entry in _instructionEntries) {
      entry.dispose();
    }
    super.dispose();
  }

  List<String> _dedupeMuscles(List<String> values) {
    final result = <String>[];
    for (final raw in values) {
      final cleaned = raw.trim();
      if (cleaned.isEmpty) continue;
      final exists = result.any(
        (item) => item.toLowerCase() == cleaned.toLowerCase(),
      );
      if (!exists) result.add(cleaned);
    }
    return result;
  }

  String _resolvedCategoryId(List<ExerciseCategory> categories) {
    final current = _categoryId;
    if (current != null &&
        categories.any((category) => category.id == current)) {
      return current;
    }
    return categories.first.id;
  }

  List<String> _muscleSuggestions(
    ExerciseRepository repository,
    String categoryId, {
    required List<String> excluded,
    int limit = 8,
  }) {
    if (limit <= 0) return const <String>[];

    final excludedNormalized = <String>{};
    for (final selected in excluded) {
      final normalized = selected.trim().toLowerCase();
      if (normalized.isNotEmpty) {
        excludedNormalized.add(normalized);
      }
    }

    final suggestions = <String>[];
    final collectedNormalized = <String>{};

    bool collectMuscle(String muscle) {
      final trimmed = muscle.trim();
      if (trimmed.isEmpty) return false;
      final normalized = trimmed.toLowerCase();
      if (excludedNormalized.contains(normalized)) return false;
      if (!collectedNormalized.add(normalized)) return false;
      suggestions.add(trimmed);
      return suggestions.length >= limit;
    }

    void collectFrom(Iterable<Exercise> exercises) {
      if (suggestions.length >= limit) return;
      for (final exercise in exercises) {
        for (final muscle in exercise.primaryMuscles) {
          if (collectMuscle(muscle)) return;
        }
        for (final muscle in exercise.secondaryMuscles) {
          if (collectMuscle(muscle)) return;
        }
      }
    }

    collectFrom(repository.getBuiltInExercisesByCategory(categoryId));
    if (suggestions.length < limit) {
      collectFrom(repository.getAllBuiltInExercises());
    }
    return List<String>.unmodifiable(suggestions);
  }

  bool _addMuscleEntries(
    String raw, {
    required bool isPrimary,
    bool showDuplicateMessage = true,
  }) {
    final parts = raw
        .split(',')
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty)
        .toList(growable: false);
    if (parts.isEmpty) return true;

    final target = isPrimary ? _primaryMuscles : _secondaryMuscles;
    String? errorMessage;
    for (final part in parts) {
      final duplicate = target.any(
        (existing) => existing.toLowerCase() == part.toLowerCase(),
      );
      if (duplicate) {
        if (showDuplicateMessage) {
          errorMessage = '“$part” is already added.';
        }
        continue;
      }
      if (isPrimary && target.length >= _maxPrimaryMuscles) {
        errorMessage = 'Enter up to $_maxPrimaryMuscles primary muscles.';
        break;
      }
      target.add(part);
    }

    setState(() {
      if (isPrimary) {
        _primaryMuscleError = errorMessage;
        if (errorMessage == null) _primaryMuscleInput.clear();
      } else {
        _secondaryMuscleError = errorMessage;
        if (errorMessage == null) _secondaryMuscleInput.clear();
      }
      _error = null;
    });
    return errorMessage == null;
  }

  void _removeMuscle(String muscle, {required bool isPrimary}) {
    final categories = ExerciseRepositoryScope.of(context).categories;
    final isCardio = _isCardioCategory(
      _resolvedCategoryId(categories),
      categories,
    );
    setState(() {
      final target = isPrimary ? _primaryMuscles : _secondaryMuscles;
      target.removeWhere((item) => item == muscle);
      if (isPrimary) {
        _primaryMuscleError = !isCardio && _primaryMuscles.isEmpty && _submitted
            ? 'Select or add at least 1 primary muscle.'
            : null;
      } else {
        _secondaryMuscleError = null;
      }
      _error = null;
    });
  }

  void _toggleEquipment(Equipment equipment, bool selected) {
    setState(() {
      if (equipment == Equipment.none) {
        _equipment = selected ? {Equipment.none} : <Equipment>{};
      } else {
        _equipment.remove(Equipment.none);
        if (selected) {
          _equipment.add(equipment);
        } else {
          _equipment.remove(equipment);
        }
      }
      _error = null;
    });
  }

  void _addInstructionStep() {
    if (_instructionEntries.length >= _maxInstructions) return;
    setState(() {
      _instructionEntries.add(_InstructionEntry(id: _nextStepId++));
      _instructionsError = null;
      _error = null;
    });
  }

  void _removeInstructionStep(int index, {required bool isCardio}) {
    if (!isCardio && _instructionEntries.length <= _minInstructions) return;
    if (index < 0 || index >= _instructionEntries.length) return;
    setState(() {
      final removed = _instructionEntries.removeAt(index);
      removed.dispose();
      _instructionsError = null;
      _error = null;
    });
  }

  void _scrollToSection(GlobalKey sectionKey) {
    final targetContext = sectionKey.currentContext;
    if (targetContext == null) return;
    Scrollable.ensureVisible(
      targetContext,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
      alignment: 0.08,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final repository = ExerciseRepositoryScope.of(context);
    final categories = repository.categories;
    final selectedCategoryId = _resolvedCategoryId(categories);
    final isCardio = _isCardioCategory(selectedCategoryId, categories);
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

    final primarySuggestions = _muscleSuggestions(
      repository,
      selectedCategoryId,
      excluded: _primaryMuscles,
    );
    final secondarySuggestions = _muscleSuggestions(
      repository,
      selectedCategoryId,
      excluded: [..._primaryMuscles, ..._secondaryMuscles],
    );

    return Scaffold(
      appBar: AppBar(title: Text(_editing ? 'Edit exercise' : 'Add exercise')),
      body: SafeArea(
        child: Form(
          key: _formKey,
          autovalidateMode: _submitted
              ? AutovalidateMode.onUserInteraction
              : AutovalidateMode.disabled,
          child: SingleChildScrollView(
            key: const Key('exercise_form_scroll'),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: AppSizes.pageContentReading,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!repository.canManageCustomExercises) ...[
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: colors.secondaryContainer,
                          borderRadius: BorderRadius.circular(AppRadii.control),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(AppSpacing.md),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              ExcludeSemantics(
                                child: Icon(
                                  Icons.info_outline,
                                  size: AppIconSizes.standard,
                                  color: colors.onSecondaryContainer,
                                ),
                              ),
                              const SizedBox(width: AppSpacing.sm),
                              Expanded(
                                child: Text(
                                  'Custom exercise management requires an authenticated account and an available Supabase connection. Your entries will not be saved locally.',
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: colors.onSecondaryContainer,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                    ],
                    _FormSectionCard(
                      key: const Key('exercise_form_section_basic'),
                      sectionKey: _basicSectionKey,
                      title: 'Basic details',
                      subtitle: 'Required fields are marked with *.',
                      children: [
                        TextFormField(
                          key: const Key('custom_exercise_name'),
                          controller: _name,
                          style: theme.textTheme.titleMedium,
                          maxLength: 100,
                          textCapitalization: TextCapitalization.words,
                          textInputAction: TextInputAction.next,
                          decoration: const InputDecoration(
                            labelText: 'Exercise name *',
                            hintText: 'e.g., Incline Dumbbell Press',
                          ),
                          validator: (value) {
                            final text = value?.trim() ?? '';
                            if (text.isEmpty) return 'This field is required.';
                            if (text.length > 100) {
                              return 'Use no more than 100 characters.';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: AppSpacing.md),
                        TextFormField(
                          key: const Key('custom_exercise_description'),
                          controller: _description,
                          minLines: 2,
                          maxLines: 4,
                          maxLength: 600,
                          textCapitalization: TextCapitalization.sentences,
                          textInputAction: TextInputAction.next,
                          decoration: const InputDecoration(
                            labelText: 'Description *',
                            hintText: 'Summarize the movement focus and key form intent.',
                            alignLabelWithHint: true,
                          ),
                          validator: (value) {
                            final text = value?.trim() ?? '';
                            if (text.isEmpty) return 'This field is required.';
                            if (text.length > 600) {
                              return 'Use no more than 600 characters.';
                            }
                            return null;
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    _FormSectionCard(
                      key: const Key('exercise_form_section_classification'),
                      sectionKey: _classificationSectionKey,
                      title: 'Classification',
                      children: [
                        DropdownButtonFormField<String>(
                          key: const Key('custom_exercise_category'),
                          initialValue: selectedCategoryId,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Category *',
                          ),
                          items: [
                            for (final category in categories)
                              DropdownMenuItem(
                                value: category.id,
                                child: _CategoryMenuRow(category: category),
                              ),
                          ],
                          selectedItemBuilder: (context) => [
                            for (final category in categories)
                              _CategoryMenuRow(category: category),
                          ],
                          onChanged: (value) {
                            if (value == null) return;
                            final nextIsCardio = _isCardioCategory(
                              value,
                              categories,
                            );
                            setState(() {
                              _categoryId = value;
                              if (nextIsCardio) {
                                if (_type != ExerciseType.cardio) {
                                  _type = ExerciseType.cardio;
                                  _typeSyncCount++;
                                }
                                if (_primaryMuscles.length <=
                                    _maxPrimaryMuscles) {
                                  _primaryMuscleError = null;
                                }
                                if (_instructionEntries.length <=
                                    _maxInstructions) {
                                  _instructionsError = null;
                                }
                              } else {
                                if (!_typeManuallySelected &&
                                    _type == ExerciseType.cardio) {
                                  _type = ExerciseType.strength;
                                  _typeSyncCount++;
                                }
                                while (_instructionEntries.length <
                                    _minInstructions) {
                                  _instructionEntries.add(
                                    _InstructionEntry(id: _nextStepId++),
                                  );
                                }
                              }
                              _error = null;
                            });
                            if (_submitted) {
                              WidgetsBinding.instance.addPostFrameCallback((_) {
                                if (mounted) {
                                  _formKey.currentState?.validate();
                                }
                              });
                            }
                          },
                        ),
                        const SizedBox(height: AppSpacing.md),
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final textScale = math.max(
                              1.0,
                              MediaQuery.textScalerOf(context).scale(14) / 14,
                            );
                            final sideBySide =
                                constraints.maxWidth >= 420 && textScale < 1.5;
                            final difficultyField =
                                DropdownButtonFormField<ExerciseDifficulty>(
                                  key: const Key('custom_exercise_difficulty'),
                                  initialValue: _difficulty,
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                    labelText: 'Difficulty *',
                                  ),
                                  items: [
                                    for (final value
                                        in ExerciseDifficulty.values)
                                      DropdownMenuItem(
                                        value: value,
                                        child: Text(
                                          exerciseDifficultyLabel(value),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                  ],
                                  onChanged: (value) {
                                    if (value == null) return;
                                    setState(() {
                                      _difficulty = value;
                                      _error = null;
                                    });
                                  },
                                );
                            final typeField = KeyedSubtree(
                              key: ValueKey(
                                'custom_exercise_type_sync_$_typeSyncCount',
                              ),
                              child: DropdownButtonFormField<ExerciseType>(
                                key: const Key('custom_exercise_type'),
                                initialValue: _type,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText: 'Exercise type *',
                                ),
                                items: [
                                  for (final value in ExerciseType.values)
                                    DropdownMenuItem(
                                      value: value,
                                      child: Text(
                                        _typeLabel(value),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                ],
                                onChanged: (value) {
                                  if (value == null) return;
                                  setState(() {
                                    _type = value;
                                    _typeManuallySelected = true;
                                    _error = null;
                                  });
                                },
                              ),
                            );
                            if (sideBySide) {
                              return Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(child: difficultyField),
                                  const SizedBox(width: AppSpacing.md),
                                  Expanded(child: typeField),
                                ],
                              );
                            }
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                difficultyField,
                                const SizedBox(height: AppSpacing.md),
                                typeField,
                              ],
                            );
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    _FormSectionCard(
                      key: const Key('exercise_form_section_muscles'),
                      sectionKey: _musclesSectionKey,
                      title: 'Muscles targeted',
                      subtitle:
                          'Select suggestions or add custom muscle names.',
                      children: [
                        _MuscleEditorSubsection(
                          title: isCardio
                              ? 'Primary muscles (optional)'
                              : 'Primary muscles *',
                          inputLabel: 'Add primary muscle',
                          statusLabel: isCardio
                              ? (_primaryMuscles.isEmpty
                                    ? 'Optional · none selected'
                                    : 'Optional · ${_primaryMuscles.length} of $_maxPrimaryMuscles selected')
                              : 'Required · ${_primaryMuscles.length} of $_maxPrimaryMuscles selected',
                          selectedMuscles: _primaryMuscles,
                          suggestions: primarySuggestions,
                          controller: _primaryMuscleInput,
                          fieldKey: const Key(
                            'custom_exercise_primary_muscles',
                          ),
                          addButtonKey: const Key('add_primary_muscle'),
                          suggestionsKey: const Key(
                            'primary_muscle_suggestions',
                          ),
                          hintText: 'e.g., Chest',
                          inlineError: _primaryMuscleError,
                          canEdit: !_saving,
                          canAdd:
                              !_saving &&
                              _primaryMuscles.length < _maxPrimaryMuscles,
                          onInputChanged: () {
                            if (_primaryMuscleError != null) {
                              setState(() => _primaryMuscleError = null);
                            }
                          },
                          onAddSubmitted: (value) =>
                              _addMuscleEntries(value, isPrimary: true),
                          onRemoveMuscle: (muscle) =>
                              _removeMuscle(muscle, isPrimary: true),
                          onSelectSuggestion: (muscle) =>
                              _addMuscleEntries(muscle, isPrimary: true),
                          validator: (value) {
                            if (!isCardio &&
                                _primaryMuscles.isEmpty &&
                                (value?.trim().isEmpty ?? true)) {
                              return 'This field is required.';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        _MuscleEditorSubsection(
                          title: 'Secondary muscles (optional)',
                          inputLabel: 'Add secondary muscle',
                          statusLabel: _secondaryMuscles.isEmpty
                              ? 'Optional · none selected'
                              : 'Optional · ${_secondaryMuscles.length} selected',
                          selectedMuscles: _secondaryMuscles,
                          suggestions: secondarySuggestions,
                          controller: _secondaryMuscleInput,
                          fieldKey: const Key(
                            'custom_exercise_secondary_muscles',
                          ),
                          addButtonKey: const Key('add_secondary_muscle'),
                          suggestionsKey: const Key(
                            'secondary_muscle_suggestions',
                          ),
                          hintText: 'e.g., Triceps',
                          inlineError: _secondaryMuscleError,
                          canEdit: !_saving,
                          canAdd: !_saving,
                          onInputChanged: () {
                            if (_secondaryMuscleError != null) {
                              setState(() => _secondaryMuscleError = null);
                            }
                          },
                          onAddSubmitted: (value) =>
                              _addMuscleEntries(value, isPrimary: false),
                          onRemoveMuscle: (muscle) =>
                              _removeMuscle(muscle, isPrimary: false),
                          onSelectSuggestion: (muscle) =>
                              _addMuscleEntries(muscle, isPrimary: false),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    _FormSectionCard(
                      key: const Key('exercise_form_section_equipment'),
                      title: 'Equipment',
                      subtitle: isCardio
                          ? 'Optional. Select any equipment used, or leave none selected.'
                          : 'Select all required equipment. Selecting No equipment clears other choices.',
                      children: [
                        Wrap(
                          spacing: AppSpacing.sm,
                          runSpacing: AppSpacing.sm,
                          children: [
                            for (final equipment in Equipment.values)
                              FilterChip(
                                key: Key('equipment_chip_${equipment.name}'),
                                avatar: ExcludeSemantics(
                                  child: Icon(
                                    _equipmentIcon(equipment),
                                    size: AppIconSizes.small,
                                  ),
                                ),
                                label: Text(_equipmentLabel(equipment)),
                                selected: _equipment.contains(equipment),
                                onSelected: _saving
                                    ? null
                                    : (selected) =>
                                          _toggleEquipment(equipment, selected),
                              ),
                          ],
                        ),
                        if (_equipment.isEmpty) ...[
                          const SizedBox(height: AppSpacing.sm),
                          Text(
                            'No equipment selected — this exercise will save without required equipment.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    _FormSectionCard(
                      key: const Key('exercise_form_section_instructions'),
                      sectionKey: _instructionsSectionKey,
                      title: 'Instructions',
                      subtitle: isCardio
                          ? 'Optional. Add up to $_maxInstructions instructions.'
                          : 'Add $_minInstructions to $_maxInstructions ordered steps.',
                      trailing: _StepCountLabel(
                        count: _instructionEntries.length,
                        max: _maxInstructions,
                        isCardio: isCardio,
                      ),
                      children: [
                        Column(
                          key: const Key('custom_exercise_instructions'),
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (isCardio && _instructionEntries.isEmpty)
                              Text(
                                'No instructions added yet. Add optional guidance below.',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            for (
                              var index = 0;
                              index < _instructionEntries.length;
                              index++
                            )
                              KeyedSubtree(
                                key: ValueKey(_instructionEntries[index].id),
                                child: Padding(
                                  padding: EdgeInsets.only(
                                    bottom:
                                        index == _instructionEntries.length - 1
                                        ? 0
                                        : AppSpacing.md,
                                  ),
                                  child: _InstructionStepField(
                                    index: index,
                                    controller:
                                        _instructionEntries[index].controller,
                                    isCardio: isCardio,
                                    canRemove:
                                        !_saving &&
                                        (isCardio ||
                                            _instructionEntries.length >
                                                _minInstructions),
                                    validateEmpty: _submitted && !isCardio,
                                    onRemove: () => _removeInstructionStep(
                                      index,
                                      isCardio: isCardio,
                                    ),
                                    onChanged: () {
                                      if (_instructionsError != null) {
                                        setState(
                                          () => _instructionsError = null,
                                        );
                                      }
                                    },
                                  ),
                                ),
                              ),
                            if (_instructionsError case final stepError?) ...[
                              const SizedBox(height: AppSpacing.sm),
                              Semantics(
                                liveRegion: true,
                                child: Text(
                                  stepError,
                                  key: const Key(
                                    'custom_exercise_instructions_error',
                                  ),
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: colors.error,
                                  ),
                                ),
                              ),
                            ],
                            const SizedBox(height: AppSpacing.md),
                            Wrap(
                              spacing: AppSpacing.sm,
                              runSpacing: AppSpacing.xs,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                OutlinedButton.icon(
                                  key: const Key('add_instruction_step'),
                                  onPressed:
                                      _saving ||
                                          _instructionEntries.length >=
                                              _maxInstructions
                                      ? null
                                      : _addInstructionStep,
                                  icon: const Icon(Icons.add),
                                  label: Text(
                                    isCardio ? 'Add instruction' : 'Add step',
                                  ),
                                ),
                                if (_instructionEntries.length >=
                                    _maxInstructions)
                                  Text(
                                    isCardio
                                        ? 'Maximum of $_maxInstructions instructions reached.'
                                        : 'Maximum of $_maxInstructions steps reached.',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ],
                    ),
                    if (_error case final error?) ...[
                      const SizedBox(height: AppSpacing.md),
                      Semantics(
                        liveRegion: true,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: colors.errorContainer,
                            borderRadius: BorderRadius.circular(
                              AppRadii.control,
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(AppSpacing.md),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                ExcludeSemantics(
                                  child: Icon(
                                    Icons.error_outline,
                                    size: AppIconSizes.standard,
                                    color: colors.onErrorContainer,
                                  ),
                                ),
                                const SizedBox(width: AppSpacing.sm),
                                Expanded(
                                  child: Text(
                                    error,
                                    key: const Key(
                                      'custom_exercise_form_error',
                                    ),
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      color: colors.onErrorContainer,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: AppSpacing.lg),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final cancel = OutlinedButton(
                          key: const Key('custom_exercise_cancel'),
                          onPressed: _saving
                              ? null
                              : () => Navigator.of(context).pop(false),
                          child: const Text('Cancel'),
                        );
                        final save = FilledButton.icon(
                          key: const Key('custom_exercise_save'),
                          onPressed: _saving ? null : _save,
                          icon: _saving
                              ? const SizedBox.square(
                                  dimension: AppIconSizes.small,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : Icon(
                                  _editing
                                      ? Icons.save_outlined
                                      : Icons.add_circle_outline,
                                ),
                          label: Text(
                            _saving
                                ? 'Saving…'
                                : _editing
                                ? 'Save changes'
                                : 'Create exercise',
                          ),
                        );
                        if (constraints.maxWidth < 420) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              save,
                              const SizedBox(height: AppSpacing.sm),
                              cancel,
                            ],
                          );
                        }
                        return Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            cancel,
                            const SizedBox(width: AppSpacing.md),
                            save,
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _save() async {
    if (_saving) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _submitted = true;
      _error = null;
      _instructionsError = null;
    });

    final primaryCommitted = _addMuscleEntries(
      _primaryMuscleInput.text,
      isPrimary: true,
    );
    final secondaryCommitted = _addMuscleEntries(
      _secondaryMuscleInput.text,
      isPrimary: false,
    );

    final repository = ExerciseRepositoryScope.of(context);
    final categories = repository.categories;
    final categoryId = _resolvedCategoryId(categories);
    final isCardio = _isCardioCategory(categoryId, categories);

    final formValid = _formKey.currentState?.validate() ?? false;
    final instructions = _instructionEntries
        .map((entry) => entry.controller.text.trim())
        .where((step) => step.isNotEmpty)
        .toList(growable: false);
    final hasBlankStep = _instructionEntries.any(
      (entry) => entry.controller.text.trim().isEmpty,
    );

    String? primaryError;
    if (!primaryCommitted) {
      primaryError = _primaryMuscleError;
    } else if (!isCardio && _primaryMuscles.isEmpty) {
      primaryError = 'Select or add at least 1 primary muscle.';
    } else if (_primaryMuscles.length > _maxPrimaryMuscles) {
      primaryError = isCardio
          ? 'Enter up to $_maxPrimaryMuscles primary muscles.'
          : 'Enter between 1 and $_maxPrimaryMuscles primary muscles.';
    }

    String? stepError;
    if (isCardio) {
      if (instructions.length > _maxInstructions) {
        stepError = 'Enter up to $_maxInstructions instructions.';
      }
    } else if (instructions.length < _minInstructions ||
        instructions.length > _maxInstructions) {
      stepError =
          'Enter between $_minInstructions and $_maxInstructions non-empty instruction steps.';
    } else if (hasBlankStep) {
      stepError = 'Fill in or remove blank instruction steps.';
    }

    if (!formValid ||
        !primaryCommitted ||
        !secondaryCommitted ||
        primaryError != null ||
        stepError != null) {
      setState(() {
        _primaryMuscleError = primaryError;
        _instructionsError = stepError;
      });
      final nameValid =
          _name.text.trim().isNotEmpty && _name.text.trim().length <= 100;
      final descValid =
          _description.text.trim().isNotEmpty &&
          _description.text.trim().length <= 600;
      if (!nameValid || !descValid) {
        _scrollToSection(_basicSectionKey);
      } else if (primaryError != null || !secondaryCommitted) {
        _scrollToSection(_musclesSectionKey);
      } else if (stepError != null) {
        _scrollToSection(_instructionsSectionKey);
      }
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });
    final initial = widget.initialExercise;
    ExerciseRepositoryResult<Exercise> result;
    try {
      result = initial == null
          ? await repository.createCustomExercise(
              ExerciseDraft(
                name: _name.text.trim(),
                categoryId: categoryId,
                description: _description.text.trim(),
                instructions: instructions,
                primaryMuscles: List.unmodifiable(_primaryMuscles),
                secondaryMuscles: List.unmodifiable(_secondaryMuscles),
                equipment: _equipment.toList(growable: false),
                difficulty: _difficulty,
                type: _type,
              ),
            )
          : await repository.updateCustomExercise(
              Exercise(
                id: initial.id,
                name: _name.text.trim(),
                categoryId: categoryId,
                description: _description.text.trim(),
                instructions: instructions,
                primaryMuscles: List.unmodifiable(_primaryMuscles),
                secondaryMuscles: List.unmodifiable(_secondaryMuscles),
                equipment: _equipment.toList(growable: false),
                difficulty: _difficulty,
                type: _type,
                source: ExerciseSource.custom,
                ownerUserId: initial.ownerUserId,
                defaultLoadType: initial.defaultLoadType,
                defaultLoadBasis: initial.defaultLoadBasis,
                createdAt: initial.createdAt,
                updatedAt: initial.updatedAt,
              ),
            );
    } catch (_) {
      result = const ExerciseRepositoryFailure(
        ExerciseRepositoryFailureKind.unexpected,
      );
    }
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

class _FormSectionCard extends StatelessWidget {
  const _FormSectionCard({
    required this.title,
    required this.children,
    this.subtitle,
    this.trailing,
    this.sectionKey,
    super.key,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final GlobalKey? sectionKey;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return KeyedSubtree(
      key: sectionKey,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.card),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Builder(
                builder: (context) {
                  final heading = Semantics(
                    container: true,
                    header: true,
                    label: title,
                    child: ExcludeSemantics(
                      child: Text(
                        title,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  );
                  if (trailing == null) return heading;
                  return LayoutBuilder(
                    builder: (context, constraints) {
                      final textScale = math.max(
                        1.0,
                        MediaQuery.textScalerOf(context).scale(14) / 14,
                      );
                      final stacked = constraints.maxWidth < 280 * textScale;
                      if (stacked) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            heading,
                            const SizedBox(height: AppSpacing.xs),
                            trailing!,
                          ],
                        );
                      }
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: heading),
                          const SizedBox(width: AppSpacing.sm),
                          Flexible(child: trailing!),
                        ],
                      );
                    },
                  );
                },
              ),
              if (subtitle != null) ...[
                const SizedBox(height: AppSpacing.xs),
                Text(
                  subtitle!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}

class _CategoryMenuRow extends StatelessWidget {
  const _CategoryMenuRow({required this.category});

  final ExerciseCategory category;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        ExcludeSemantics(
          child: Icon(
            exerciseCategoryIcon(category),
            size: AppIconSizes.standard,
            color: theme.colorScheme.primary,
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Text(
            category.displayName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

class _MuscleEditorSubsection extends StatelessWidget {
  const _MuscleEditorSubsection({
    required this.title,
    required this.inputLabel,
    required this.statusLabel,
    required this.selectedMuscles,
    required this.suggestions,
    required this.controller,
    required this.fieldKey,
    required this.addButtonKey,
    required this.suggestionsKey,
    required this.hintText,
    required this.canEdit,
    required this.canAdd,
    required this.onInputChanged,
    required this.onAddSubmitted,
    required this.onRemoveMuscle,
    required this.onSelectSuggestion,
    this.inlineError,
    this.validator,
  });

  final String title;
  final String inputLabel;
  final String statusLabel;
  final List<String> selectedMuscles;
  final List<String> suggestions;
  final TextEditingController controller;
  final Key fieldKey;
  final Key addButtonKey;
  final Key suggestionsKey;
  final String hintText;
  final String? inlineError;
  final bool canEdit;
  final bool canAdd;
  final VoidCallback onInputChanged;
  final ValueChanged<String> onAddSubmitted;
  final ValueChanged<String> onRemoveMuscle;
  final ValueChanged<String> onSelectSuggestion;
  final FormFieldValidator<String>? validator;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          container: true,
          header: true,
          label: title,
          child: ExcludeSemantics(
            child: Text(
              title,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          statusLabel,
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        if (selectedMuscles.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final muscle in selectedMuscles)
                InputChip(
                  label: Text(muscle),
                  backgroundColor: colors.secondaryContainer,
                  labelStyle: theme.textTheme.labelLarge?.copyWith(
                    color: colors.onSecondaryContainer,
                  ),
                  deleteIconColor: colors.onSecondaryContainer,
                  deleteButtonTooltipMessage: 'Remove $muscle',
                  onDeleted: canEdit ? () => onRemoveMuscle(muscle) : null,
                ),
            ],
          ),
        ],
        const SizedBox(height: AppSpacing.sm),
        LayoutBuilder(
          builder: (context, constraints) {
            final textScale = math.max(
              1.0,
              MediaQuery.textScalerOf(context).scale(14) / 14,
            );
            final input = TextFormField(
              key: fieldKey,
              controller: controller,
              enabled: canAdd,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.done,
              decoration: InputDecoration(
                labelText: inputLabel,
                hintText: hintText,
                errorText: inlineError,
              ),
              onChanged: (_) => onInputChanged(),
              onFieldSubmitted: onAddSubmitted,
              validator: validator,
            );
            final addButton = ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: AppSizes.buttonHeight,
              ),
              child: OutlinedButton(
                key: addButtonKey,
                onPressed: canAdd
                    ? () => onAddSubmitted(controller.text)
                    : null,
                child: const Text('Add'),
              ),
            );
            if (constraints.maxWidth < 300 && textScale >= 1.5) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  input,
                  const SizedBox(height: AppSpacing.sm),
                  Align(alignment: Alignment.centerLeft, child: addButton),
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: input),
                const SizedBox(width: AppSpacing.sm),
                addButton,
              ],
            );
          },
        ),
        if (suggestions.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Suggestions',
            style: theme.textTheme.labelMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            key: suggestionsKey,
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              for (final suggestion in suggestions)
                ActionChip(
                  avatar: const ExcludeSemantics(
                    child: Icon(Icons.add, size: AppIconSizes.small),
                  ),
                  label: Text(suggestion),
                  onPressed: canAdd
                      ? () => onSelectSuggestion(suggestion)
                      : null,
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _StepCountLabel extends StatelessWidget {
  const _StepCountLabel({
    required this.count,
    required this.max,
    required this.isCardio,
  });

  final int count;
  final int max;
  final bool isCardio;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(AppRadii.compact),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xs,
        ),
        child: Text(
          '$count / $max ${isCardio ? 'instructions' : 'steps'}',
          style: theme.textTheme.labelMedium?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _InstructionStepField extends StatelessWidget {
  const _InstructionStepField({
    required this.index,
    required this.controller,
    required this.isCardio,
    required this.canRemove,
    required this.validateEmpty,
    required this.onRemove,
    required this.onChanged,
  });

  final int index;
  final TextEditingController controller;
  final bool isCardio;
  final bool canRemove;
  final bool validateEmpty;
  final VoidCallback onRemove;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final stepNumber = index + 1;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: AppSpacing.sm),
          child: ExcludeSemantics(
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.primaryContainer,
                  borderRadius: BorderRadius.circular(AppRadii.pill),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.xs),
                  child: Center(
                    widthFactor: 1,
                    heightFactor: 1,
                    child: Text(
                      '$stepNumber',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: colors.onPrimaryContainer,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: TextFormField(
            key: Key('custom_exercise_instruction_$stepNumber'),
            controller: controller,
            minLines: 2,
            maxLines: 4,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.newline,
            decoration: InputDecoration(
              labelText: isCardio
                  ? 'Instruction $stepNumber'
                  : 'Step $stepNumber *',
              hintText: isCardio
                  ? (stepNumber == 1
                        ? 'Optional: describe setup, target pace, or warm-up.'
                        : 'Optional: describe effort intervals, cadence, or cool-down.')
                  : (stepNumber == 1
                        ? 'Describe the setup, grip, or starting posture.'
                        : 'Describe the movement path, tempo, or stopping cue.'),
              alignLabelWithHint: true,
            ),
            onChanged: (_) => onChanged(),
            validator: (value) {
              if (validateEmpty && (value?.trim().isEmpty ?? true)) {
                return 'This field is required.';
              }
              return null;
            },
          ),
        ),
        const SizedBox(width: AppSpacing.xs),
        Padding(
          padding: const EdgeInsets.only(top: AppSpacing.xs),
          child: IconButton(
            key: Key('remove_instruction_step_$stepNumber'),
            tooltip: canRemove
                ? (isCardio
                      ? 'Remove instruction $stepNumber'
                      : 'Remove step $stepNumber')
                : (isCardio
                      ? 'Cannot remove while saving'
                      : 'At least 2 steps are required'),
            onPressed: canRemove ? onRemove : null,
            icon: const Icon(Icons.delete_outline),
          ),
        ),
      ],
    );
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

String _typeLabel(ExerciseType type) => switch (type) {
  ExerciseType.strength => 'Strength',
  ExerciseType.cardio => 'Cardio',
  ExerciseType.bodyweight => 'Bodyweight',
};

String _equipmentLabel(Equipment equipment) => equipment == Equipment.none
    ? 'No equipment'
    : exerciseEquipmentLabel(equipment);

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
