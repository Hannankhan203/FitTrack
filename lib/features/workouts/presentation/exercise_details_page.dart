import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/motion/ambient_ticker_controller.dart';
import '../../../core/motion/fit_track_motion.dart';
import '../../../core/theme/app_brand_colors.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_iconography.dart';

import 'package:fittrack/core/motion/fit_track_ambient_backdrop.dart';

import '../../auth/presentation/auth_repository_scope.dart';
import '../data/exercise_media_catalog.dart';
import '../data/exercise_repository.dart';
import '../data/local_custom_exercise_media_store.dart';
import '../domain/exercise.dart';
import '../domain/exercise_category.dart';
import '../domain/exercise_repository.dart';
import 'active_rest_timer_controller.dart';
import 'exercise_category_icons.dart';
import 'exercise_illustration_view.dart';
import 'exercise_library_filter.dart';
import 'exercise_form_page.dart';
import 'exercise_media_scope.dart';
import 'exercise_repository_scope.dart';
import 'exercise_video_player.dart';
import 'muscle_anatomy_map.dart';
import 'muscle_anatomy_mapping.dart';
import 'workout_load_formatting.dart';

/// Repository-backed exercise information page, pushed above the five-tab shell.
class ExerciseDetailsPage extends StatefulWidget {
  const ExerciseDetailsPage({
    required this.exerciseId,
    this.visible = true,
    super.key,
  });

  final String exerciseId;
  final bool visible;

  @override
  State<ExerciseDetailsPage> createState() => _ExerciseDetailsPageState();
}

class _ExerciseDetailsPageState extends State<ExerciseDetailsPage> {
  bool _started = false;
  int _requestToken = 0;
  ExerciseRepository? _repository;
  bool _loading = true;
  bool _canRetry = false;
  bool _deleting = false;
  bool _hasChanges = false;
  Exercise? _exercise;
  String? _errorTitle;
  String? _errorMessage;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final repository = ExerciseRepositoryScope.of(context);
    if (!_started || !identical(_repository, repository)) {
      _started = true;
      _repository = repository;
      _loadExercise();
    }
  }

  @override
  void didUpdateWidget(covariant ExerciseDetailsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.exerciseId != widget.exerciseId) {
      _started = true;
      _hasChanges = false;
      _loadExercise();
    }
  }

  Future<void> _loadExercise() async {
    final requestToken = ++_requestToken;
    final requestedId = widget.exerciseId;
    if (!_validExerciseId(requestedId)) {
      setState(() {
        _exercise = null;
        _loading = false;
        _canRetry = false;
        _deleting = false;
        _errorTitle = 'Exercise not available';
        _errorMessage = 'This exercise identifier is invalid.';
      });
      return;
    }
    final repository = _repository ?? ExerciseRepositoryScope.of(context);
    _repository = repository;
    setState(() {
      _exercise = null;
      _loading = true;
      _canRetry = false;
      _deleting = false;
      _errorTitle = null;
      _errorMessage = null;
    });
    try {
      final result = await repository.getExerciseById(requestedId);
      if (!mounted ||
          requestToken != _requestToken ||
          widget.exerciseId != requestedId) {
        return;
      }
      switch (result) {
        case ExerciseRepositorySuccess<Exercise?>(:final value):
          if (value == null) {
            setState(() {
              _exercise = null;
              _loading = false;
              _canRetry = false;
              _errorTitle = 'Exercise not found';
              _errorMessage = 'This exercise is not in the available library.';
            });
            return;
          }
          if (value.id != requestedId) {
            setState(() {
              _exercise = null;
              _loading = false;
              _canRetry = false;
              _errorTitle = 'Exercise not available';
              _errorMessage = 'The requested exercise could not be verified.';
            });
            return;
          }
          setState(() {
            _exercise = value;
            _loading = false;
            _canRetry = false;
            _errorTitle = null;
            _errorMessage = null;
          });
        case ExerciseRepositoryFailure<Exercise?>(:final kind):
          setState(() {
            _exercise = null;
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
      if (!mounted ||
          requestToken != _requestToken ||
          widget.exerciseId != requestedId) {
        return;
      }
      setState(() {
        _exercise = null;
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
    if (saved == true && mounted) {
      _hasChanges = true;
      await _loadExercise();
    }
  }

  Future<void> _deleteExercise() async {
    final exercise = _exercise;
    if (exercise == null || _deleting) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        final colors = Theme.of(context).colorScheme;
        return AlertDialog(
          title: const Text('Delete custom exercise?'),
          content: Text(
            '“${exercise.name}” will be removed from your library.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              key: const Key('confirm_delete_custom_exercise'),
              style: FilledButton.styleFrom(
                backgroundColor: colors.error,
                foregroundColor: colors.onError,
              ),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Delete'),
            ),
          ],
        );
      },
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
    ExerciseRepositoryResult<void> result;
    try {
      result = await repository.deleteCustomExercise(exercise.id);
    } catch (_) {
      result = const ExerciseRepositoryFailure(
        ExerciseRepositoryFailureKind.unexpected,
      );
    }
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
    return PopScope<bool>(
      canPop: !_hasChanges,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && _hasChanges && mounted) {
          Navigator.of(context).pop(true);
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text(
            'Exercise details',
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
                        dimension: AppIconSizes.small,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(
                        Icons.delete_outline,
                        color: Theme.of(context).colorScheme.error,
                      ),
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
              : _ExerciseDetailsContent(
                  exercise: exercise,
                  category: category,
                  visible: widget.visible,
                ),
        ),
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
    required this.visible,
  });

  final Exercise exercise;
  final ExerciseCategory category;
  final bool visible;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final brand =
        theme.extension<AppBrandColors>() ??
        (isDark ? AppBrandColors.dark : AppBrandColors.light);
    final anatomy = ResolvedExerciseAnatomy.fromExercise(exercise);
    final showAnatomy =
        anatomy.hasAnyMappedMuscles || anatomy.unmappedLabels.isNotEmpty;
    final primaryMuscleLabels = exercise.primaryMuscles.isNotEmpty
        ? exercise.primaryMuscles
        : exercise.primaryMuscleGroups
              .map((group) => group.displayName)
              .toList(growable: false);
    final secondaryMuscleLabels = exercise.secondaryMuscles.isNotEmpty
        ? exercise.secondaryMuscles
        : exercise.secondaryMuscleGroups
              .map((group) => group.displayName)
              .toList(growable: false);
    final restSeconds = !exercise.isCardio ? exercise.defaultRestSeconds : null;
    final defaultLoadSummary = _formatExerciseDefaultLoad(exercise);
    final illustration = exercise.source == ExerciseSource.builtIn
        ? ExerciseMediaCatalog.illustrationForExerciseId(exercise.id)
        : null;
    final builtInVideo = exercise.source == ExerciseSource.builtIn
        ? ExerciseMediaCatalog.demonstrationVideoForExerciseId(exercise.id)
        : null;
    final customVideoAttachment = exercise.source == ExerciseSource.custom
        ? exercise.localVideoAttachment
        : null;
    final mediaScope = ExerciseMediaScope.maybeOf(context);

    return SingleChildScrollView(
      key: const Key('exercise_details_scroll'),
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: AppSizes.pageContentReading,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AmbientMotionHost(
                key: const Key('exercise_details_header_motion_host'),
                visible: visible,
                duration: FitTrackMotion.ambientDrift,
                isolateRepaint: false,
                builder: (context, sharedProgress) => FitTrackAmbientBackdrop(
                  key: const Key('exercise_details_header_motion_backdrop'),
                  progress: sharedProgress,
                  primaryStyle: FitTrackAmbientStyle.animatedGradient,
                  secondaryStyle: FitTrackAmbientStyle.flowingLines,
                  gradientColors: [
                    theme.colorScheme.primary.withValues(
                      alpha: isDark ? 0.28 : 0.14,
                    ),
                    theme.colorScheme.secondary.withValues(
                      alpha: isDark ? 0.20 : 0.10,
                    ),
                    brand.electricLime.withValues(alpha: isDark ? 0.12 : 0.06),
                  ],
                  accentColor: theme.colorScheme.primary,
                  secondaryAccentColor: theme.colorScheme.secondary,
                  intensity: 0.34,
                  opacity: isDark ? 0.13 : 0.08,
                  borderRadius: BorderRadius.circular(AppRadii.card),
                  padding: const EdgeInsets.all(AppSpacing.md),
                  visible: visible,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ExcludeSemantics(
                        child: Container(
                          width: 52,
                          height: 52,
                          decoration: BoxDecoration(
                            color: theme.colorScheme.primaryContainer,
                            borderRadius: BorderRadius.circular(
                              AppRadii.button,
                            ),
                          ),
                          child: Icon(
                            exerciseCategoryIcon(category),
                            color: theme.colorScheme.onPrimaryContainer,
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Semantics(
                              container: true,
                              header: true,
                              label: exercise.name,
                              child: ExcludeSemantics(
                                child: Text(
                                  exercise.name,
                                  key: const Key('exercise_details_name'),
                                  style: theme.textTheme.headlineSmall
                                      ?.copyWith(fontWeight: FontWeight.w700),
                                ),
                              ),
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            Wrap(
                              spacing: AppSpacing.sm,
                              runSpacing: AppSpacing.xs,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                _CategoryTag(
                                  key: const Key('exercise_details_category'),
                                  label: category.displayName,
                                ),
                                if (exercise.source == ExerciseSource.custom)
                                  const _CustomSourceBadge(
                                    key: Key('exercise_details_source'),
                                  )
                                else
                                  const _BuiltInSourceLabel(
                                    key: Key('exercise_details_source'),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              LayoutBuilder(
                builder: (context, constraints) {
                  final textScale = math.max(
                    1.0,
                    MediaQuery.textScalerOf(context).scale(14) / 14,
                  );
                  final minTwoColumnWidth =
                      2 * (60 + 100 * textScale) + AppSpacing.sm;
                  final useTwoColumns =
                      constraints.maxWidth >= minTwoColumnWidth;
                  final difficultyAttribute = _ExerciseAttribute(
                    label: 'Difficulty',
                    value: exerciseDifficultyLabel(exercise.difficulty),
                    icon: Icons.signal_cellular_alt_outlined,
                  );
                  final typeAttribute = _ExerciseAttribute(
                    label: 'Exercise type',
                    value: exerciseTypeLabel(exercise.type),
                    icon: Icons.category_outlined,
                  );
                  if (!useTwoColumns) {
                    return Column(
                      key: const Key('exercise_attributes_stacked'),
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        difficultyAttribute,
                        const SizedBox(height: AppSpacing.sm),
                        typeAttribute,
                      ],
                    );
                  }
                  return IntrinsicHeight(
                    key: const Key('exercise_attributes_two_column'),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: difficultyAttribute),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(child: typeAttribute),
                      ],
                    ),
                  );
                },
              ),
              const SizedBox(height: AppSpacing.md),
              _DetailsSection(
                title: 'Equipment',
                child:
                    exercise.equipment.isEmpty ||
                        exercise.equipment.every(
                          (equipment) => equipment == Equipment.none,
                        )
                    ? Row(
                        children: [
                          ExcludeSemantics(
                            child: Icon(
                              Icons.self_improvement_outlined,
                              size: AppIconSizes.standard,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: Text(
                              'No equipment required',
                              style: theme.textTheme.bodyMedium,
                            ),
                          ),
                        ],
                      )
                    : Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.sm,
                        children: [
                          for (final equipment in exercise.equipment.where(
                            (equipment) => equipment != Equipment.none,
                          ))
                            Chip(
                              avatar: ExcludeSemantics(
                                child: Icon(
                                  _equipmentIcon(equipment),
                                  size: AppIconSizes.small,
                                ),
                              ),
                              label: Text(exerciseEquipmentLabel(equipment)),
                            ),
                        ],
                      ),
              ),
              if (exercise.description.trim().isNotEmpty) ...[
                const SizedBox(height: AppSpacing.md),
                _DetailsSection(
                  title: 'About this exercise',
                  child: Text(
                    exercise.description,
                    key: const Key('exercise_details_description'),
                    style: theme.textTheme.bodyLarge?.copyWith(height: 1.5),
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              _DetailsSection(
                key: const Key('exercise_illustration_section'),
                title: 'Movement guide',
                child: illustration != null
                    ? ExerciseIllustrationView(asset: illustration)
                    : ExerciseIllustrationFallback(
                        exerciseName: exercise.name,
                        isCustomExercise:
                            exercise.source == ExerciseSource.custom,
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
                      muscles: primaryMuscleLabels,
                      accentColor: brand.electricLime,
                      isPrimary: true,
                    ),
                    if (secondaryMuscleLabels.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.md),
                      _MuscleGroup(
                        key: const Key('exercise_secondary_muscles'),
                        title: 'Secondary muscles',
                        muscles: secondaryMuscleLabels,
                        accentColor: AppColors.darkDataBlue,
                        isPrimary: false,
                      ),
                    ],
                  ],
                ),
              ),
              if (showAnatomy) ...[
                const SizedBox(height: AppSpacing.md),
                _DetailsSection(
                  key: const Key('exercise_anatomy_section'),
                  title: 'Muscle anatomy',
                  child: MuscleAnatomyMap(anatomy: anatomy),
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              _DetailsSection(
                title: 'Instructions',
                child: exercise.instructions.isEmpty
                    ? Text(
                        'No instructions listed',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      )
                    : Column(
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
                              isLast: index == exercise.instructions.length - 1,
                            ),
                        ],
                      ),
              ),
              if (restSeconds != null) ...[
                const SizedBox(height: AppSpacing.md),
                _DetailsSection(
                  key: const Key('exercise_default_rest_section'),
                  title: 'Recommended rest',
                  child: _MetadataSummaryRow(
                    icon: Icons.timer_outlined,
                    valueKey: const Key('exercise_default_rest_value'),
                    value: formatRestDurationCompact(restSeconds),
                    caption: 'Default rest between sets. Adjustable in templates and during an active workout.',
                  ),
                ),
              ],
              if (exercise.safetyTips.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.md),
                _DetailsSection(
                  key: const Key('exercise_safety_tips_section'),
                  title: 'Safety tips',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (
                        var index = 0;
                        index < exercise.safetyTips.length;
                        index++
                      )
                        _GuidancePoint(
                          key: Key('exercise_safety_tip_${index + 1}'),
                          icon: Icons.verified_user_outlined,
                          iconColor: theme.colorScheme.primary,
                          text: exercise.safetyTips[index],
                          isLast: index == exercise.safetyTips.length - 1,
                        ),
                    ],
                  ),
                ),
              ],
              if (exercise.commonMistakes.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.md),
                _DetailsSection(
                  key: const Key('exercise_common_mistakes_section'),
                  title: 'Common mistakes',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (
                        var index = 0;
                        index < exercise.commonMistakes.length;
                        index++
                      )
                        _GuidancePoint(
                          key: Key('exercise_common_mistake_${index + 1}'),
                          icon: Icons.warning_amber_rounded,
                          iconColor: theme.colorScheme.error,
                          text: exercise.commonMistakes[index],
                          isLast: index == exercise.commonMistakes.length - 1,
                        ),
                    ],
                  ),
                ),
              ],
              if (builtInVideo != null) ...[
                const SizedBox(height: AppSpacing.md),
                _DetailsSection(
                  key: const Key('exercise_video_section'),
                  title: 'Demonstration video',
                  child: ExerciseVideoPlayerCard(
                    key: ValueKey('built_in_video_${builtInVideo.exerciseId}'),
                    keyPrefix: 'exercise_details_video',
                    source: OnlineDemonstrationVideoSource(builtInVideo),
                    backend: mediaScope?.videoPlayerBackend,
                    isOffline: mediaScope?.isOffline ?? false,
                  ),
                ),
              ] else if (customVideoAttachment != null) ...[
                const SizedBox(height: AppSpacing.md),
                _DetailsSection(
                  key: const Key('exercise_video_section'),
                  title: 'Demonstration video',
                  child: _CustomExerciseLocalVideoSection(
                    key: ValueKey(
                      'custom_video_${exercise.id}_${customVideoAttachment.mediaId}',
                    ),
                    exercise: exercise,
                    attachment: customVideoAttachment,
                  ),
                ),
              ],
              if (defaultLoadSummary != null) ...[
                const SizedBox(height: AppSpacing.md),
                _DetailsSection(
                  key: const Key('exercise_default_load_section'),
                  title: 'Default load setup',
                  child: _MetadataSummaryRow(
                    icon: Icons.scale_outlined,
                    valueKey: const Key('exercise_default_load_value'),
                    value: defaultLoadSummary,
                    caption:
                        'Pre-selected load format when logging this exercise.',
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _CustomExerciseLocalVideoSection extends StatefulWidget {
  const _CustomExerciseLocalVideoSection({
    required this.exercise,
    required this.attachment,
    super.key,
  });

  final Exercise exercise;
  final CustomExerciseVideoAttachment attachment;

  @override
  State<_CustomExerciseLocalVideoSection> createState() =>
      _CustomExerciseLocalVideoSectionState();
}

class _CustomExerciseLocalVideoSectionState
    extends State<_CustomExerciseLocalVideoSection> {
  ResolvedCustomExerciseMedia? _resolved;
  bool _loading = true;
  bool _started = false;
  int _generation = 0;
  LocalCustomExerciseMediaStore? _lastStore;
  String? _lastActiveUserId;

  LocalCustomExerciseMediaStore _resolveStore(BuildContext context) {
    final mediaScope = ExerciseMediaScope.maybeOf(context);
    final repository = ExerciseRepositoryScope.maybeOf(context);
    return mediaScope?.mediaStore ??
        (repository is LocalExerciseRepository
            ? repository.customMediaStore
            : null) ??
        LocalCustomExerciseMediaStore();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final store = _resolveStore(context);
    final activeUserId = _resolveActiveUserId(context);
    if (!_started ||
        !identical(_lastStore, store) ||
        _lastActiveUserId != activeUserId) {
      _started = true;
      _lastStore = store;
      _lastActiveUserId = activeUserId;
      _resolve(store: store, activeUserId: activeUserId);
    }
  }

  @override
  void didUpdateWidget(covariant _CustomExerciseLocalVideoSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.exercise.id != widget.exercise.id ||
        oldWidget.exercise.ownerUserId != widget.exercise.ownerUserId ||
        oldWidget.attachment != widget.attachment) {
      final store = _lastStore ?? _resolveStore(context);
      final activeUserId = _resolveActiveUserId(context);
      _lastStore = store;
      _lastActiveUserId = activeUserId;
      _resolve(store: store, activeUserId: activeUserId);
    }
  }

  String? _resolveActiveUserId(BuildContext context) {
    final mediaScope = ExerciseMediaScope.maybeOf(context);
    if (mediaScope?.activeUserIdProvider != null) {
      return mediaScope!.activeUserIdProvider!();
    }
    final authController = AuthRepositoryScope.maybeControllerOf(context);
    if (authController != null) {
      return authController.userId;
    }
    final repository = ExerciseRepositoryScope.maybeOf(context);
    if (repository is LocalExerciseRepository) {
      return repository.customGateway?.authenticatedUserId;
    }
    return null;
  }

  Future<void> _resolve({
    required LocalCustomExerciseMediaStore store,
    required String? activeUserId,
  }) async {
    final generation = ++_generation;
    _loading = true;
    final resolved = await store.resolvePlayableAttachment(
      activeUserId: activeUserId,
      exerciseOwnerUserId: widget.exercise.ownerUserId,
      attachment: widget.attachment,
    );
    if (!mounted || generation != _generation) return;
    setState(() {
      _resolved = resolved;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final mediaScope = ExerciseMediaScope.maybeOf(context);

    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: AppSpacing.md),
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }

    return switch (_resolved) {
      CustomExerciseMediaReady(:final absolutePath, :final attachment) =>
        ExerciseVideoPlayerCard(
          key: ValueKey('details_local_video_${attachment.mediaId}'),
          keyPrefix: 'exercise_details_video',
          source: LocalFileVideoSource(
            absolutePath: absolutePath,
            attachment: attachment,
          ),
          backend: mediaScope?.videoPlayerBackend,
        ),
      CustomExerciseMediaMissing() => DecoratedBox(
        key: const Key('exercise_details_video_missing'),
        decoration: BoxDecoration(
          color: colors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(AppRadii.control),
          border: Border.all(
            color: colors.outlineVariant.withValues(alpha: 0.6),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ExcludeSemantics(
                child: Icon(
                  Icons.videocam_off_outlined,
                  size: AppIconSizes.standard,
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Local video unavailable on this device',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      '${widget.attachment.fileName} could not be found in local storage. Edit this exercise to attach a replacement video or remove the reference.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      CustomExerciseMediaAccessDenied() => DecoratedBox(
        key: const Key('exercise_details_video_denied'),
        decoration: BoxDecoration(
          color: colors.errorContainer,
          borderRadius: BorderRadius.circular(AppRadii.control),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Text(
            'This device-local video is private to its owning account and cannot be opened right now.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onErrorContainer,
            ),
          ),
        ),
      ),
      CustomExerciseMediaUnsupportedPlatform() || null => DecoratedBox(
        key: const Key('exercise_details_video_unsupported'),
        decoration: BoxDecoration(
          color: colors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(AppRadii.control),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Text(
            '${widget.attachment.fileName} (${widget.attachment.formattedFileSize}) is stored on mobile or desktop installations and cannot play in this environment.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ),
      ),
    };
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
          ExcludeSemantics(
            child: Icon(
              icon,
              size: AppIconSizes.standard,
              color: theme.colorScheme.primary,
            ),
          ),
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

String? _formatExerciseDefaultLoad(Exercise exercise) {
  if (exercise.isCardio) return null;
  final loadType = exercise.defaultLoadType;
  if (loadType == null) return null;
  final basis = exercise.defaultLoadBasis;
  if (loadType == WorkoutLoadType.mass) {
    final base = formatWorkoutLoadType(loadType);
    if (basis == WorkoutLoadBasis.total) return '$base · Total load';
    if (basis == WorkoutLoadBasis.perHand) return '$base · Per hand';
    return base;
  }
  if (loadType == WorkoutLoadType.bodyweight) {
    return 'Bodyweight load';
  }
  return formatWorkoutLoadType(loadType);
}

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

class _CategoryTag extends StatelessWidget {
  const _CategoryTag({required this.label, super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.secondaryContainer,
        borderRadius: BorderRadius.circular(AppRadii.compact),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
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

class _CustomSourceBadge extends StatelessWidget {
  const _CustomSourceBadge({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.tertiaryContainer,
        borderRadius: BorderRadius.circular(AppRadii.compact),
        border: Border.all(color: colors.tertiary.withValues(alpha: 0.25)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xs,
        ),
        child: Text(
          'Custom',
          style: theme.textTheme.labelMedium?.copyWith(
            color: colors.onTertiaryContainer,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _BuiltInSourceLabel extends StatelessWidget {
  const _BuiltInSourceLabel({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      'Built-in',
      style: theme.textTheme.labelMedium?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }
}

class _DetailsSection extends StatelessWidget {
  const _DetailsSection({required this.title, required this.child, super.key});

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
            Semantics(
              container: true,
              header: true,
              label: title,
              child: ExcludeSemantics(
                child: Text(
                  title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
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
  const _MuscleGroup({
    required this.title,
    required this.muscles,
    required this.accentColor,
    required this.isPrimary,
    super.key,
  });

  final String title;
  final List<String> muscles;
  final Color accentColor;
  final bool isPrimary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            ExcludeSemantics(
              child: Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: isPrimary
                      ? accentColor
                      : accentColor.withValues(alpha: 0.65),
                  borderRadius: BorderRadius.circular(3),
                  border: Border.all(
                    color: AppColors.midnightNavy.withValues(alpha: 0.8),
                    width: 1,
                  ),
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: Semantics(
                container: true,
                header: true,
                label: title,
                child: ExcludeSemantics(
                  child: Text(
                    title,
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: isPrimary ? FontWeight.w700 : FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          muscles.isEmpty ? 'None listed' : muscles.join(', '),
          style: isPrimary
              ? theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w500,
                )
              : theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
        ),
      ],
    );
  }
}

class _MetadataSummaryRow extends StatelessWidget {
  const _MetadataSummaryRow({
    required this.icon,
    required this.valueKey,
    required this.value,
    required this.caption,
  });

  final IconData icon;
  final Key valueKey;
  final String value;
  final String caption;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ExcludeSemantics(
          child: Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: colors.surfaceContainerLow,
              borderRadius: BorderRadius.circular(AppRadii.control),
              border: Border.all(color: colors.outlineVariant),
            ),
            child: Icon(
              icon,
              size: AppIconSizes.standard,
              color: colors.primary,
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                value,
                key: valueKey,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                caption,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _InstructionStep extends StatelessWidget {
  const _InstructionStep({
    required this.number,
    required this.text,
    required this.isLast,
    super.key,
  });

  final int number;
  final String text;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: EdgeInsets.only(bottom: isLast ? 0 : AppSpacing.md),
      child: Semantics(
        container: true,
        label: 'Step $number: $text',
        child: ExcludeSemantics(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.primaryContainer,
                    borderRadius: BorderRadius.circular(AppRadii.pill),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.xs,
                      vertical: AppSpacing.xs,
                    ),
                    child: Center(
                      widthFactor: 1,
                      heightFactor: 1,
                      child: Text(
                        '$number',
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
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Text(
                  text,
                  style: theme.textTheme.bodyMedium?.copyWith(height: 1.5),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GuidancePoint extends StatelessWidget {
  const _GuidancePoint({
    required this.icon,
    required this.iconColor,
    required this.text,
    required this.isLast,
    super.key,
  });

  final IconData icon;
  final Color iconColor;
  final String text;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: isLast ? 0 : AppSpacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(
            child: Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(icon, size: AppIconSizes.small, color: iconColor),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodyMedium?.copyWith(height: 1.5),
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
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: AppSizes.pageContentCompact,
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Semantics(
            liveRegion: true,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ExcludeSemantics(
                  child: Icon(
                    Icons.info_outline,
                    size: AppIconSizes.emptyState,
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleLarge,
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                if (canRetry && onRetry != null) ...[
                  const SizedBox(height: AppSpacing.md),
                  FilledButton(onPressed: onRetry, child: const Text('Retry')),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
