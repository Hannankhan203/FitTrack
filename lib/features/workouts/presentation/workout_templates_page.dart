import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/motion/ambient_ticker_controller.dart';
import '../../../core/motion/fit_track_motion.dart';
import '../../../core/theme/app_brand_colors.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../core/theme/app_typography.dart';
import '../../../shared/widgets/app_action_button.dart';
import '../../../shared/widgets/app_loading_indicator.dart';
import '../../../shared/widgets/destination_empty_state.dart';

import 'package:fittrack/core/motion/fit_track_ambient_backdrop.dart';

import '../../../shared/widgets/timeline_row.dart';
import '../domain/exercise.dart';
import '../domain/exercise_repository.dart';
import '../domain/workout_models.dart';
import '../domain/workout_repositories.dart';
import 'workout_load_formatting.dart';
import 'exercise_repository_scope.dart';
import 'workout_repository_scope.dart';
import 'workout_template_editor_page.dart';

export 'workout_template_editor_page.dart';

class WorkoutTemplatesPage extends StatefulWidget {
  const WorkoutTemplatesPage({
    this.sectionSwitcher,
    this.onLibraryPressed,
    this.onLogPressed,
    this.onLogTemplate,
    this.refreshVersion = 0,
    this.visible = true,
    super.key,
  });
  final Widget? sectionSwitcher;
  final VoidCallback? onLibraryPressed;
  final VoidCallback? onLogPressed;
  final ValueChanged<WorkoutTemplate>? onLogTemplate;
  final int refreshVersion;
  final bool visible;

  @override
  State<WorkoutTemplatesPage> createState() => _WorkoutTemplatesPageState();
}

class _WorkoutTemplatesPageState extends State<WorkoutTemplatesPage> {
  WorkoutTemplateRepository? _repository;
  ExerciseRepository? _exercises;
  List<WorkoutTemplate> _templates = const [];
  Map<String, Exercise> _exercisesByKey = const {};
  String? _customExercisesError;
  bool _customExercisesLoading = false;
  bool _loading = true;
  bool _refreshing = false;
  bool _hasLoadedTemplates = false;
  String? _error;
  String? _refreshError;
  final Set<String> _deletingTemplateIds = <String>{};
  final Map<int, Set<String>> _deletedDuringRequest = <int, Set<String>>{};
  bool _started = false;
  int _requestGeneration = 0;
  bool _listFetchInFlight = false;
  int _customRetryGeneration = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _repository = WorkoutRepositoryScope.maybeOf(context)?.templates;
    _exercises = ExerciseRepositoryScope.of(context);
    _load();
  }

  @override
  void didUpdateWidget(covariant WorkoutTemplatesPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshVersion != widget.refreshVersion) {
      _load(force: true);
    }
  }

  void _retryLoad() {
    if (_listFetchInFlight) return;
    _load();
  }

  Future<void> _load({bool force = false}) async {
    if (!force && _listFetchInFlight) return;
    final request = ++_requestGeneration;
    final repository = _repository;
    if (repository == null) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _refreshing = false;
        _listFetchInFlight = false;
        if (_hasLoadedTemplates) {
          _refreshError =
              'Workout templates need an available Supabase connection.';
        } else {
          _error = 'Workout templates need an available Supabase connection.';
        }
      });
      return;
    }
    _listFetchInFlight = true;
    _deletedDuringRequest[request] = <String>{};
    setState(() {
      if (_hasLoadedTemplates) {
        _refreshing = true;
        _refreshError = null;
      } else {
        _loading = true;
        _error = null;
        _refreshError = null;
        _customExercisesError = null;
      }
    });
    final result = await repository.listTemplates();
    if (!mounted || request != _requestGeneration) {
      _deletedDuringRequest.remove(request);
      return;
    }
    switch (result) {
      case WorkoutSuccess<List<WorkoutTemplate>>(:final value):
        final byKey = {
          for (final exercise in _exercises!.getAllBuiltInExercises())
            '${exercise.source.name}:${exercise.id}': exercise,
        };
        String? customError;
        if (value.any(
          (template) =>
              template.exercises.any((item) => item.exercise.isCustom),
        )) {
          final custom = await _exercises!.getCustomExercises();
          if (!mounted || request != _requestGeneration) {
            _deletedDuringRequest.remove(request);
            return;
          }
          switch (custom) {
            case ExerciseRepositorySuccess<List<Exercise>>(:final value):
              byKey.addAll({
                for (final exercise in value)
                  '${exercise.source.name}:${exercise.id}': exercise,
              });
            case ExerciseRepositoryFailure<List<Exercise>>():
              customError = 'Custom exercises could not be loaded. Retry to verify custom template references.';
          }
        }
        final deletedDuringThisFetch =
            _deletedDuringRequest.remove(request) ?? const <String>{};
        final reconciledTemplates = deletedDuringThisFetch.isEmpty
            ? value
            : value
                  .where((item) => !deletedDuringThisFetch.contains(item.id))
                  .toList(growable: false);
        setState(() {
          _templates = reconciledTemplates;
          _exercisesByKey = byKey;
          _customExercisesError = customError;
          _hasLoadedTemplates = true;
          _loading = false;
          _refreshing = false;
          _error = null;
          _refreshError = null;
          _listFetchInFlight = false;
        });
      case WorkoutFailure<List<WorkoutTemplate>>(:final kind):
        _deletedDuringRequest.remove(request);
        final message = _listFailureMessage(kind);
        setState(() {
          _loading = false;
          _refreshing = false;
          _listFetchInFlight = false;
          if (_hasLoadedTemplates) {
            _refreshError = message;
          } else {
            _error = message;
          }
        });
    }
  }

  Future<void> _retryCustomExercises() async {
    final exercises = _exercises;
    if (exercises == null || _customExercisesLoading || _listFetchInFlight) {
      return;
    }
    final retryGeneration = ++_customRetryGeneration;
    final listGenerationAtStart = _requestGeneration;
    setState(() {
      _customExercisesLoading = true;
    });
    final custom = await exercises.getCustomExercises();
    if (!mounted ||
        retryGeneration != _customRetryGeneration ||
        listGenerationAtStart != _requestGeneration) {
      return;
    }
    setState(() {
      _customExercisesLoading = false;
      switch (custom) {
        case ExerciseRepositorySuccess<List<Exercise>>(:final value):
          final nextByKey = Map<String, Exercise>.from(_exercisesByKey);
          for (final exercise in value) {
            nextByKey['${exercise.source.name}:${exercise.id}'] = exercise;
          }
          _exercisesByKey = nextByKey;
          _customExercisesError = null;
        case ExerciseRepositoryFailure<List<Exercise>>():
          _customExercisesError = 'Custom exercises could not be loaded. Retry to verify custom template references.';
      }
    });
  }

  Future<void> _edit({
    WorkoutTemplate? existing,
    bool duplicate = false,
  }) async {
    final repository = _repository;
    final exercises = _exercises;
    if (repository == null || exercises == null) return;
    if (existing != null &&
        !duplicate &&
        _deletingTemplateIds.contains(existing.id)) {
      return;
    }
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => WorkoutTemplateEditorPage(
          repository: repository,
          exerciseRepository: exercises,
          template: existing,
          duplicate: duplicate,
        ),
      ),
    );
    if (changed == true && mounted) await _load(force: true);
  }

  Future<void> _duplicate(WorkoutTemplate template) {
    if (_deletingTemplateIds.contains(template.id)) {
      return Future<void>.value();
    }
    return _edit(existing: template, duplicate: true);
  }

  int _plannedSetCount(WorkoutTemplate template) => template.exercises.fold(
    0,
    (total, exercise) => total + exercise.plannedSets,
  );

  Exercise? _resolvedExercise(WorkoutTemplateExercise item) =>
      _exercisesByKey['${item.exercise.isCustom ? 'custom' : 'builtIn'}:${item.exercise.exerciseId}'];

  bool _containsCardio(WorkoutTemplate template) => template.exercises.any(
    (item) => _resolvedExercise(item)?.type == ExerciseType.cardio,
  );

  String _exerciseName(WorkoutTemplateExercise item) {
    final resolved = _resolvedExercise(item);
    if (resolved != null) return resolved.name;
    if (item.exercise.isCustom) {
      return _customExercisesError != null
          ? 'Custom exercise (could not load)'
          : 'Unavailable custom exercise';
    }
    return 'Unavailable built-in exercise';
  }

  String _plannedDetails(WorkoutTemplateExercise exercise) {
    final resolved = _resolvedExercise(exercise);
    final targetLoad = formatWorkoutTargetLoad(
      targetWeightKg: exercise.targetWeightKg,
      targetLoadType: exercise.targetLoadType,
      targetLoadValue: exercise.targetLoadValue,
      targetLoadUnit: exercise.targetLoadUnit,
      targetLoadBasis: exercise.targetLoadBasis,
    );
    return [
      if (resolved?.type == ExerciseType.cardio) 'Cardio',
      if (resolved?.source == ExerciseSource.custom) 'Custom',
      '${exercise.plannedSets} planned ${exercise.plannedSets == 1 ? 'set' : 'sets'}',
      if (exercise.targetRepetitions != null)
        '${exercise.targetRepetitions} target ${exercise.targetRepetitions == 1 ? 'rep' : 'reps'}',
      if (targetLoad != null) '$targetLoad target',
      if (exercise.targetRestSeconds != null)
        '${exercise.targetRestSeconds}s rest',
    ].join(' · ');
  }

  Future<void> _delete(WorkoutTemplate template) async {
    final repository = _repository;
    if (repository == null || _deletingTemplateIds.contains(template.id)) {
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete template?'),
        content: Text(
          '“${template.name}” will be permanently removed from your saved plans. Completed workout records are not changed.',
        ),
        actions: [
          AppActionButton(
            label: 'Cancel',
            variant: AppButtonVariant.text,
            onPressed: () => Navigator.pop(context, false),
          ),
          AppActionButton(
            label: 'Delete template',
            variant: AppButtonVariant.destructive,
            onPressed: () => Navigator.pop(context, true),
          ),
        ],
      ),
    );
    if (confirmed != true ||
        !mounted ||
        _deletingTemplateIds.contains(template.id)) {
      return;
    }
    setState(() {
      _deletingTemplateIds.add(template.id);
    });
    final result = await repository.deleteTemplate(template.id);
    if (!mounted) return;
    switch (result) {
      case WorkoutSuccess<void>():
        for (final deletedIds in _deletedDuringRequest.values) {
          deletedIds.add(template.id);
        }
        setState(() {
          _deletingTemplateIds.remove(template.id);
          _templates = _templates
              .where((item) => item.id != template.id)
              .toList(growable: false);
        });
        ScaffoldMessenger.of(context)
          ..clearSnackBars()
          ..showSnackBar(const SnackBar(content: Text('Template deleted.')));
      case WorkoutFailure<void>(:final kind):
        setState(() {
          _deletingTemplateIds.remove(template.id);
        });
        ScaffoldMessenger.of(context)
          ..clearSnackBars()
          ..showSnackBar(SnackBar(content: Text(_deleteFailureMessage(kind))));
    }
  }

  Widget _buildTemplatesHeaderWithMotion(ThemeData theme) {
    final isDark = theme.brightness == Brightness.dark;
    final brand =
        theme.extension<AppBrandColors>() ??
        (isDark ? AppBrandColors.dark : AppBrandColors.light);
    final gradientColors = isDark
        ? [
            AppColors.midnightNavy.withValues(alpha: 0.68),
            AppColors.darkSurfaceElevated.withValues(alpha: 0.45),
            brand.electricLime.withValues(alpha: 0.14),
          ]
        : [
            AppColors.lightSurfaceRaised.withValues(alpha: 0.68),
            AppColors.dataBlue.withValues(alpha: 0.20),
            AppColors.midnightNavy.withValues(alpha: 0.12),
          ];

    return AmbientMotionHost(
      key: const Key('workout_templates_motion_host'),
      visible: widget.visible,
      duration: FitTrackMotion.ambientDrift,
      isolateRepaint: false,
      child: FitTrackAmbientBackdrop(
        key: const Key('workout_templates_header_motion_backdrop'),
        primaryStyle: FitTrackAmbientStyle.animatedGradient,
        gradientColors: gradientColors,
        intensity: isDark ? 0.62 : 0.58,
        opacity: isDark ? 0.15 : 0.12,
        visible: widget.visible,
        child: _WorkoutTemplatesHeader(
          key: const Key('workout_templates_heading'),
          title: 'Workout Templates',
          subtitle: 'Create and organize reusable workout plans so you can log routines faster.',
          actionLabel: 'Create',
          onActionPressed: _repository == null ? null : () => _edit(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fullBodyError = !_hasLoadedTemplates
        ? _error
        : (_templates.isEmpty ? _refreshError : null);
    final showRefreshBanner = _refreshError != null && _templates.isNotEmpty;

    return LayoutBuilder(
      builder: (context, constraints) {
        final horizontalPadding = constraints.maxWidth < 600
            ? AppSpacing.md
            : AppSpacing.lg;
        return CustomScrollView(
          key: const Key('workout_templates_scroll'),
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  horizontalPadding,
                  widget.sectionSwitcher == null
                      ? AppSpacing.sm
                      : AppSpacing.md,
                  horizontalPadding,
                  AppSpacing.sm,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: AppSizes.pageContentWide,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (widget.sectionSwitcher != null) ...[
                          widget.sectionSwitcher!,
                          const SizedBox(height: AppSpacing.md),
                        ],
                        _buildTemplatesHeaderWithMotion(theme),
                        SizedBox(
                          key: const Key('templates_refresh_indicator_slot'),
                          height: AppSpacing.sm,
                          child: _refreshing
                              ? Center(
                                  child: Semantics(
                                    label: 'Refreshing workout templates',
                                    liveRegion: true,
                                    child: const LinearProgressIndicator(
                                      key: Key('templates_refresh_progress'),
                                      minHeight: 2,
                                    ),
                                  ),
                                )
                              : null,
                        ),
                        if (showRefreshBanner) ...[
                          Semantics(
                            liveRegion: true,
                            child: Material(
                              key: const Key('templates_refresh_error'),
                              color: theme.colorScheme.errorContainer,
                              borderRadius: BorderRadius.circular(
                                AppRadii.control,
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.md,
                                  vertical: AppSpacing.sm,
                                ),
                                child: Wrap(
                                  spacing: AppSpacing.sm,
                                  runSpacing: AppSpacing.xs,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      _refreshError!,
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(
                                            color: theme
                                                .colorScheme
                                                .onErrorContainer,
                                          ),
                                    ),
                                    TextButton.icon(
                                      key: const Key('templates_refresh_retry'),
                                      onPressed: (_loading || _refreshing)
                                          ? null
                                          : _retryLoad,
                                      style: TextButton.styleFrom(
                                        foregroundColor:
                                            theme.colorScheme.onErrorContainer,
                                        tapTargetSize:
                                            MaterialTapTargetSize.padded,
                                      ),
                                      icon: const ExcludeSemantics(
                                        child: Icon(
                                          Icons.refresh,
                                          size: AppIconSizes.small,
                                        ),
                                      ),
                                      label: const Text('Retry'),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: AppSpacing.xs),
                        ],
                        if (_customExercisesError != null) ...[
                          Semantics(
                            liveRegion: true,
                            child: Material(
                              key: const Key('templates_custom_exercise_error'),
                              color: theme.colorScheme.errorContainer,
                              borderRadius: BorderRadius.circular(
                                AppRadii.control,
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.md,
                                  vertical: AppSpacing.sm,
                                ),
                                child: Wrap(
                                  spacing: AppSpacing.sm,
                                  runSpacing: AppSpacing.xs,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      _customExercisesError!,
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(
                                            color: theme
                                                .colorScheme
                                                .onErrorContainer,
                                          ),
                                    ),
                                    TextButton.icon(
                                      key: const Key(
                                        'templates_custom_exercise_retry',
                                      ),
                                      onPressed:
                                          (_customExercisesLoading ||
                                              _loading ||
                                              _refreshing)
                                          ? null
                                          : _retryCustomExercises,
                                      style: TextButton.styleFrom(
                                        foregroundColor:
                                            theme.colorScheme.onErrorContainer,
                                        tapTargetSize:
                                            MaterialTapTargetSize.padded,
                                      ),
                                      icon: const ExcludeSemantics(
                                        child: Icon(
                                          Icons.refresh,
                                          size: AppIconSizes.small,
                                        ),
                                      ),
                                      label: const Text('Retry'),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (_loading && !_hasLoadedTemplates)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: AppLoadingIndicator(
                    message: 'Loading workout templates…',
                    presentation: LoadingPresentation.section,
                  ),
                ),
              )
            else if (fullBodyError != null)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: horizontalPadding,
                      vertical: AppSpacing.lg,
                    ),
                    child: Semantics(
                      liveRegion: true,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ExcludeSemantics(
                            child: Icon(
                              Icons.cloud_off_outlined,
                              size: AppIconSizes.emptyState,
                              color: theme.colorScheme.error,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          Text(
                            fullBodyError,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.md),
                          OutlinedButton.icon(
                            key: const Key('templates_initial_retry'),
                            onPressed: (_loading || _refreshing)
                                ? null
                                : _retryLoad,
                            icon: const ExcludeSemantics(
                              child: Icon(
                                Icons.refresh,
                                size: AppIconSizes.standard,
                              ),
                            ),
                            label: const Text('Retry'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              )
            else if (_templates.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: horizontalPadding,
                      vertical: AppSpacing.lg,
                    ),
                    child: DestinationEmptyState(
                      icon: Icons.view_list_outlined,
                      title: 'No workout templates yet.',
                      message: 'Create a reusable plan by choosing exercises from your library.',
                      action: FilledButton.icon(
                        onPressed: _repository == null ? null : () => _edit(),
                        icon: const Icon(Icons.add),
                        label: const Text('Create template'),
                      ),
                    ),
                  ),
                ),
              )
            else
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  horizontalPadding,
                  AppSpacing.sm,
                  horizontalPadding,
                  AppSpacing.lg,
                ),
                sliver: SliverList(
                  delegate: SliverChildBuilderDelegate((context, index) {
                    final template = _templates[index];
                    final isDeleting = _deletingTemplateIds.contains(
                      template.id,
                    );
                    return Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: AppSizes.pageContentWide,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                          child: _WorkoutTemplateCard(
                            template: template,
                            deleting: isDeleting,
                            plannedSetCount: _plannedSetCount(template),
                            containsCardio: _containsCardio(template),
                            exerciseNameFor: _exerciseName,
                            plannedDetailsFor: _plannedDetails,
                            onEdit: isDeleting
                                ? null
                                : () => _edit(existing: template),
                            onDuplicate: isDeleting
                                ? null
                                : () => _duplicate(template),
                            onDelete: isDeleting
                                ? null
                                : () => _delete(template),
                            onLogTemplate: widget.onLogTemplate == null
                                ? null
                                : () => widget.onLogTemplate!(template),
                          ),
                        ),
                      ),
                    );
                  }, childCount: _templates.length),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _WorkoutTemplatesHeader extends StatelessWidget {
  const _WorkoutTemplatesHeader({
    required this.title,
    required this.subtitle,
    required this.actionLabel,
    required this.onActionPressed,
    super.key,
  });

  final String title;
  final String subtitle;
  final String actionLabel;
  final VoidCallback? onActionPressed;

  bool _canFitInline(BuildContext context, ThemeData theme, double maxWidth) {
    final textScaler = MediaQuery.textScalerOf(context);
    final textDirection = Directionality.of(context);
    final fallbackTextTheme = AppTypography.textTheme(theme.brightness);
    final titleStyle =
        theme.textTheme.headlineSmall ?? fallbackTextTheme.headlineSmall!;
    final buttonStyle =
        theme.textTheme.labelLarge ?? fallbackTextTheme.labelLarge!;

    final titlePainter = TextPainter(
      text: TextSpan(text: title, style: titleStyle),
      textDirection: textDirection,
      textScaler: textScaler,
      maxLines: 1,
    )..layout();
    final fullTitleWidth = titlePainter.width.ceilToDouble();
    titlePainter.dispose();

    final buttonLabelPainter = TextPainter(
      text: TextSpan(text: actionLabel, style: buttonStyle),
      textDirection: textDirection,
      textScaler: textScaler,
      maxLines: 1,
    )..layout();
    final estimatedButtonWidth = math.max(
      buttonLabelPainter.width.ceilToDouble() + 16 + AppSpacing.sm + 32,
      AppSizes.minimumTapTarget,
    );
    buttonLabelPainter.dispose();

    return fullTitleWidth + AppSpacing.md + estimatedButtonWidth <= maxWidth;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final titleWidget = Semantics(
      container: true,
      header: true,
      label: title,
      child: ExcludeSemantics(
        child: Text(title, style: theme.textTheme.headlineSmall),
      ),
    );
    final actionButton = FilledButton.icon(
      key: const Key('create_workout_template'),
      style: FilledButton.styleFrom(
        minimumSize: const Size(AppSizes.minimumTapTarget, 36),
        padding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: AppSpacing.xs,
        ),
        tapTargetSize: MaterialTapTargetSize.padded,
      ),
      onPressed: onActionPressed,
      icon: const ExcludeSemantics(
        child: Icon(Icons.add, size: AppIconSizes.small),
      ),
      label: Text(actionLabel),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            if (_canFitInline(context, theme, constraints.maxWidth)) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(child: titleWidget),
                  const SizedBox(width: AppSpacing.md),
                  actionButton,
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                titleWidget,
                const SizedBox(height: AppSpacing.sm),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: actionButton,
                ),
              ],
            );
          },
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          subtitle,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _WorkoutTemplateCard extends StatelessWidget {
  const _WorkoutTemplateCard({
    required this.template,
    required this.deleting,
    required this.plannedSetCount,
    required this.containsCardio,
    required this.exerciseNameFor,
    required this.plannedDetailsFor,
    required this.onEdit,
    required this.onDuplicate,
    required this.onDelete,
    this.onLogTemplate,
  });

  final WorkoutTemplate template;
  final bool deleting;
  final int plannedSetCount;
  final bool containsCardio;
  final String Function(WorkoutTemplateExercise) exerciseNameFor;
  final String Function(WorkoutTemplateExercise) plannedDetailsFor;
  final VoidCallback? onEdit;
  final VoidCallback? onDuplicate;
  final VoidCallback? onDelete;
  final VoidCallback? onLogTemplate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final description = template.description?.trim();
    final hasDescription = description != null && description.isNotEmpty;
    final exerciseCount = template.exercises.length;
    final countsLabel =
        '$exerciseCount ${exerciseCount == 1 ? 'exercise' : 'exercises'} · '
        '$plannedSetCount planned ${plannedSetCount == 1 ? 'set' : 'sets'}';
    final countsSemanticsLabel =
        '$exerciseCount ${exerciseCount == 1 ? 'exercise' : 'exercises'}, '
        '$plannedSetCount planned ${plannedSetCount == 1 ? 'set' : 'sets'}';
    final updatedLabel =
        'Updated ${MaterialLocalizations.of(context).formatMediumDate(template.updatedAt.toLocal())}';
    final metadataStyle = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    return Card(
      key: Key('workout_template_${template.id}'),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              template.name,
              key: Key('workout_template_title_${template.id}'),
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            if (hasDescription) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                description,
                key: Key('workout_template_description_${template.id}'),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              key: Key('workout_template_metadata_${template.id}'),
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _TemplateMetadataItem(
                  label: countsLabel,
                  semanticsLabel: countsSemanticsLabel,
                  style: metadataStyle,
                  showSeparator: true,
                ),
                _TemplateMetadataItem(
                  label: updatedLabel,
                  style: metadataStyle,
                  showSeparator: false,
                ),
              ],
            ),
            if (template.exercises.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.md),
              Text(
                'Planned exercise sequence',
                key: Key('workout_template_sequence_heading_${template.id}'),
                style: theme.textTheme.labelLarge?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              for (var index = 0; index < template.exercises.length; index++)
                TimelineRow(
                  key: Key('template_plan_${template.id}_$index'),
                  title:
                      '${index + 1}. ${exerciseNameFor(template.exercises[index])}',
                  metadata: plannedDetailsFor(template.exercises[index]),
                  isLast: index == template.exercises.length - 1,
                ),
            ] else ...[
              const SizedBox(height: AppSpacing.md),
              Text(
                'No exercises in this template yet.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
            if (containsCardio) ...[
              const SizedBox(height: AppSpacing.sm),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.surfaceContainerHighest.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(AppRadii.compact),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                    vertical: AppSpacing.xs,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: ExcludeSemantics(
                          child: Icon(
                            Icons.info_outline,
                            size: AppIconSizes.small,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      Expanded(
                        child: Text(
                          'Includes cardio · log cardio through the Cardio workflow in Log Workout; strength batch logging does not support cardio.',
                          key: Key('template_cardio_note_${template.id}'),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            Divider(
              height: 1,
              thickness: 1,
              color: colors.outlineVariant.withValues(alpha: 0.6),
            ),
            const SizedBox(height: AppSpacing.sm),
            _TemplateCardFooter(
              template: template,
              deleting: deleting,
              onEdit: onEdit,
              onDuplicate: onDuplicate,
              onDelete: onDelete,
              onLogTemplate: onLogTemplate,
            ),
          ],
        ),
      ),
    );
  }
}

class _TemplateMetadataItem extends StatelessWidget {
  const _TemplateMetadataItem({
    required this.label,
    required this.style,
    required this.showSeparator,
    this.semanticsLabel,
  });

  final String label;
  final TextStyle? style;
  final bool showSeparator;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final text = Text(label, style: style, semanticsLabel: semanticsLabel);
    if (!showSeparator) {
      return text;
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Flexible(child: text),
        ExcludeSemantics(
          child: Padding(
            padding: const EdgeInsets.only(left: AppSpacing.xs),
            child: Text('·', style: style),
          ),
        ),
      ],
    );
  }
}

class _TemplateCardFooter extends StatelessWidget {
  const _TemplateCardFooter({
    required this.template,
    required this.deleting,
    required this.onEdit,
    required this.onDuplicate,
    required this.onDelete,
    this.onLogTemplate,
  });

  final WorkoutTemplate template;
  final bool deleting;
  final VoidCallback? onEdit;
  final VoidCallback? onDuplicate;
  final VoidCallback? onDelete;
  final VoidCallback? onLogTemplate;

  static const double _iconSize = AppIconSizes.standard;
  static const double _iconGap = AppSpacing.sm;
  static const double _primaryHorizontalPadding = 14;
  static const double _secondaryHorizontalPadding = 10;

  double _estimateIconButtonWidth(
    String label,
    TextStyle labelStyle,
    TextDirection textDirection,
    TextScaler textScaler, {
    required double horizontalPadding,
  }) {
    final painter = TextPainter(
      text: TextSpan(text: label, style: labelStyle),
      textDirection: textDirection,
      textScaler: textScaler,
      maxLines: 1,
    )..layout();
    final labelWidth = painter.width.ceilToDouble();
    painter.dispose();
    return math.max(
      labelWidth + _iconSize + _iconGap + horizontalPadding * 2 + 4,
      AppSizes.minimumTapTarget,
    );
  }

  bool _canFitSingleRow(
    BuildContext context,
    ThemeData theme,
    double maxWidth,
  ) {
    if (onLogTemplate == null) return false;
    final textScaler = MediaQuery.textScalerOf(context);
    final textDirection = Directionality.of(context);
    final fallbackTextTheme = AppTypography.textTheme(theme.brightness);
    final labelStyle =
        theme.textTheme.labelLarge ?? fallbackTextTheme.labelLarge!;

    final primaryWidth = _estimateIconButtonWidth(
      'Log from Template',
      labelStyle,
      textDirection,
      textScaler,
      horizontalPadding: _primaryHorizontalPadding,
    );
    final editWidth = _estimateIconButtonWidth(
      'Edit',
      labelStyle,
      textDirection,
      textScaler,
      horizontalPadding: _secondaryHorizontalPadding,
    );
    final duplicateWidth = _estimateIconButtonWidth(
      'Duplicate',
      labelStyle,
      textDirection,
      textScaler,
      horizontalPadding: _secondaryHorizontalPadding,
    );
    final deleteWidth = _estimateIconButtonWidth(
      'Delete',
      labelStyle,
      textDirection,
      textScaler,
      horizontalPadding: _secondaryHorizontalPadding,
    );

    final managementWidth =
        editWidth + duplicateWidth + deleteWidth + AppSpacing.xs * 2;
    return primaryWidth + AppSpacing.md + managementWidth <= maxWidth;
  }

  ButtonStyle _secondaryButtonStyle(Color foregroundColor) =>
      TextButton.styleFrom(
        foregroundColor: foregroundColor,
        minimumSize: const Size(AppSizes.minimumTapTarget, 40),
        padding: const EdgeInsets.symmetric(
          horizontal: _secondaryHorizontalPadding,
          vertical: AppSpacing.sm,
        ),
        tapTargetSize: MaterialTapTargetSize.padded,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.compact),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    const emptyTemplateLogReason =
        'Add at least one supported exercise to log from this template.';
    final isEmptyTemplate = template.exercises.isEmpty;
    final logTooltipMessage = deleting
        ? 'Deleting ${template.name}'
        : isEmptyTemplate
        ? emptyTemplateLogReason
        : 'Manually log a completed workout from ${template.name}';

    final logButton = onLogTemplate == null
        ? null
        : Tooltip(
            message: logTooltipMessage,
            excludeFromSemantics: isEmptyTemplate,
            child: FilledButton.tonalIcon(
              key: Key('log_workout_template_${template.id}'),
              style: FilledButton.styleFrom(
                minimumSize: const Size(AppSizes.minimumTapTarget, 40),
                padding: const EdgeInsets.symmetric(
                  horizontal: _primaryHorizontalPadding,
                  vertical: AppSpacing.sm,
                ),
                tapTargetSize: MaterialTapTargetSize.padded,
              ),
              onPressed: deleting || isEmptyTemplate ? null : onLogTemplate,
              icon: const Icon(Icons.edit_note_outlined, size: _iconSize),
              label: isEmptyTemplate
                  ? Semantics(
                      tooltip: emptyTemplateLogReason,
                      child: const Text('Log from Template'),
                    )
                  : const Text('Log from Template'),
            ),
          );

    final editButton = Tooltip(
      message: 'Edit ${template.name}',
      child: TextButton.icon(
        key: Key('edit_workout_template_${template.id}'),
        style: _secondaryButtonStyle(colors.onSurfaceVariant),
        onPressed: deleting ? null : onEdit,
        icon: const Icon(Icons.edit_outlined, size: _iconSize),
        label: const Text('Edit'),
      ),
    );

    final duplicateButton = Tooltip(
      message: 'Duplicate ${template.name}',
      child: TextButton.icon(
        key: Key('duplicate_workout_template_${template.id}'),
        style: _secondaryButtonStyle(colors.onSurfaceVariant),
        onPressed: deleting ? null : onDuplicate,
        icon: const Icon(Icons.copy_outlined, size: _iconSize),
        label: const Text('Duplicate'),
      ),
    );

    final deleteButton = Tooltip(
      message: deleting
          ? 'Deleting ${template.name}'
          : 'Delete ${template.name}',
      child: TextButton.icon(
        key: Key('delete_workout_template_${template.id}'),
        style: _secondaryButtonStyle(colors.error),
        onPressed: deleting ? null : onDelete,
        icon: deleting
            ? SizedBox.square(
                key: Key('deleting_workout_template_${template.id}'),
                dimension: _iconSize,
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: colors.error,
                    semanticsLabel: 'Deleting ${template.name}',
                  ),
                ),
              )
            : const Icon(Icons.delete_outline, size: _iconSize),
        label: const Text('Delete'),
      ),
    );

    return LayoutBuilder(
      key: Key('workout_template_footer_${template.id}'),
      builder: (context, constraints) {
        if (logButton != null &&
            _canFitSingleRow(context, theme, constraints.maxWidth)) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              logButton,
              const Spacer(),
              const SizedBox(width: AppSpacing.md),
              Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  editButton,
                  const SizedBox(width: AppSpacing.xs),
                  duplicateButton,
                  const SizedBox(width: AppSpacing.xs),
                  deleteButton,
                ],
              ),
            ],
          );
        }

        final managementWrap = Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          alignment: WrapAlignment.start,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [editButton, duplicateButton, deleteButton],
        );

        if (logButton == null) {
          return managementWrap;
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: logButton,
            ),
            const SizedBox(height: AppSpacing.xs),
            managementWrap,
          ],
        );
      },
    );
  }
}

String _listFailureMessage(WorkoutFailureKind kind) => switch (kind) {
  WorkoutFailureKind.unauthenticated => 'Sign in to view workout templates.',
  WorkoutFailureKind.permissionDenied || WorkoutFailureKind.ownershipMismatch =>
    'Workout templates are not available for the current account.',
  WorkoutFailureKind.notFound =>
    'Workout templates could not be loaded. Refresh and try again.',
  WorkoutFailureKind.referenceConflict => 'Workout templates could not be loaded because a referenced record is unavailable. Refresh and try again.',
  WorkoutFailureKind.invalidData =>
    'Some saved workout template data could not be read. Retry to refresh.',
  WorkoutFailureKind.conflict =>
    'Workout templates changed while loading. Retry to refresh.',
  WorkoutFailureKind.unavailable || WorkoutFailureKind.unexpected =>
    'Workout templates are temporarily unavailable. Retry when connected.',
};

String _deleteFailureMessage(WorkoutFailureKind kind) => switch (kind) {
  WorkoutFailureKind.unauthenticated => 'Sign in to delete workout templates.',
  WorkoutFailureKind.permissionDenied || WorkoutFailureKind.ownershipMismatch =>
    'This template is not available to the current account.',
  WorkoutFailureKind.notFound =>
    'This template could not be found. Refresh and try again.',
  WorkoutFailureKind.referenceConflict => 'This template could not be deleted because a workout record still references it. Refresh and try again.',
  WorkoutFailureKind.invalidData => 'This template could not be deleted because its request was invalid. Refresh and try again.',
  WorkoutFailureKind.conflict =>
    'This template changed while deleting. Refresh and try again.',
  WorkoutFailureKind.unavailable || WorkoutFailureKind.unexpected =>
    'This template could not be deleted right now. Retry when connected.',
};
