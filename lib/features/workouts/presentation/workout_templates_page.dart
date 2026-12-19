import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../shared/widgets/app_action_button.dart';
import '../../../shared/widgets/app_loading_indicator.dart';
import '../../../shared/widgets/destination_empty_state.dart';
import '../../../shared/widgets/section_header.dart';
import '../../../shared/widgets/timeline_row.dart';
import '../domain/exercise.dart';
import '../domain/exercise_repository.dart';
import '../domain/workout_models.dart';
import '../domain/workout_repositories.dart';
import 'exercise_repository_scope.dart';
import 'workout_repository_scope.dart';

class WorkoutTemplatesPage extends StatefulWidget {
  const WorkoutTemplatesPage({
    this.sectionSwitcher,
    this.onLibraryPressed,
    this.onLogPressed,
    this.onLogTemplate,
    this.refreshVersion = 0,
    super.key,
  });
  final Widget? sectionSwitcher;
  final VoidCallback? onLibraryPressed;
  final VoidCallback? onLogPressed;
  final ValueChanged<WorkoutTemplate>? onLogTemplate;
  final int refreshVersion;

  @override
  State<WorkoutTemplatesPage> createState() => _WorkoutTemplatesPageState();
}

class _WorkoutTemplatesPageState extends State<WorkoutTemplatesPage> {
  WorkoutTemplateRepository? _repository;
  ExerciseRepository? _exercises;
  List<WorkoutTemplate> _templates = const [];
  Map<String, Exercise> _exercisesByKey = const {};
  String? _customExercisesError;
  bool _loading = true;
  String? _error;
  bool _started = false;
  int _requestGeneration = 0;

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
    if (oldWidget.refreshVersion != widget.refreshVersion) _load();
  }

  Future<void> _load() async {
    final request = ++_requestGeneration;
    final repository = _repository;
    if (repository == null) {
      setState(() {
        _loading = false;
        _error = 'Workout templates need an available Supabase connection.';
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
      _customExercisesError = null;
    });
    final result = await repository.listTemplates();
    if (!mounted || request != _requestGeneration) return;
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
          if (!mounted || request != _requestGeneration) return;
          switch (custom) {
            case ExerciseRepositorySuccess<List<Exercise>>(:final value):
              byKey.addAll({
                for (final exercise in value)
                  '${exercise.source.name}:${exercise.id}': exercise,
              });
            case ExerciseRepositoryFailure<List<Exercise>>():
              customError =
                  'Custom exercises could not be loaded. Retry to verify custom template references.';
          }
        }
        setState(() {
          _templates = value;
          _exercisesByKey = byKey;
          _customExercisesError = customError;
          _loading = false;
        });
      case WorkoutFailure<List<WorkoutTemplate>>(:final kind):
        setState(() {
          _loading = false;
          _error = _failureMessage(kind);
        });
    }
  }

  Future<void> _edit({
    WorkoutTemplate? existing,
    bool duplicate = false,
  }) async {
    final repository = _repository;
    final exercises = _exercises;
    if (repository == null || exercises == null) return;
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
    if (changed == true && mounted) await _load();
  }

  Future<void> _duplicate(WorkoutTemplate template) =>
      _edit(existing: template, duplicate: true);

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
    return [
      if (resolved?.type == ExerciseType.cardio) 'Cardio',
      if (resolved?.source == ExerciseSource.custom) 'Custom',
      '${exercise.plannedSets} planned ${exercise.plannedSets == 1 ? 'set' : 'sets'}',
      if (exercise.targetRepetitions != null)
        '${exercise.targetRepetitions} target ${exercise.targetRepetitions == 1 ? 'rep' : 'reps'}',
      if (exercise.targetWeightKg != null)
        '${exercise.targetWeightKg} kg target weight',
    ].join(' · ');
  }

  Future<void> _delete(WorkoutTemplate template) async {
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
    if (confirmed != true || !mounted) return;
    final result = await _repository!.deleteTemplate(template.id);
    if (!mounted) return;
    switch (result) {
      case WorkoutSuccess<void>():
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Template deleted.')));
        await _load();
      case WorkoutFailure<void>(:final kind):
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(_failureMessage(kind))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return CustomScrollView(
      key: const Key('workout_templates_scroll'),
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.md,
              AppSpacing.lg,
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
                    _WorkoutTemplatesHeader(
                      key: const Key('workout_templates_heading'),
                      title: 'Workout Templates',
                      subtitle:
                          'Create and organize reusable workout plans so you can log routines faster.',
                      actionLabel: 'Create',
                      onActionPressed: _repository == null
                          ? null
                          : () => _edit(),
                    ),
                    if (_customExercisesError != null) ...[
                      const SizedBox(height: AppSpacing.xs),
                      Material(
                        key: const Key('templates_custom_exercise_error'),
                        color: theme.colorScheme.errorContainer,
                        borderRadius: BorderRadius.circular(12),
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
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onErrorContainer,
                                ),
                              ),
                              TextButton.icon(
                                key: const Key(
                                  'templates_custom_exercise_retry',
                                ),
                                onPressed: _load,
                                icon: const Icon(Icons.refresh, size: 16),
                                label: const Text('Retry'),
                              ),
                            ],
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
        if (_loading)
          const SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: AppLoadingIndicator(
                message: 'Loading workout templates…',
                presentation: LoadingPresentation.section,
              ),
            ),
          )
        else if (_error != null)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.cloud_off_outlined, size: 40),
                    const SizedBox(height: AppSpacing.sm),
                    Text(_error!, textAlign: TextAlign.center),
                    const SizedBox(height: AppSpacing.md),
                    OutlinedButton.icon(
                      onPressed: _load,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            ),
          )
        else if (_templates.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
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
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.sm,
              AppSpacing.lg,
              AppSpacing.lg,
            ),
            sliver: SliverList(
              delegate: SliverChildBuilderDelegate((context, index) {
                final template = _templates[index];
                return Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: AppSizes.pageContentWide,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                      child: _WorkoutTemplateCard(
                        template: template,
                        plannedSetCount: _plannedSetCount(template),
                        containsCardio: _containsCardio(template),
                        exerciseNameFor: _exerciseName,
                        plannedDetailsFor: _plannedDetails,
                        onEdit: () => _edit(existing: template),
                        onDuplicate: () => _duplicate(template),
                        onDelete: () => _delete(template),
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

  bool _canFitInline(
    BuildContext context,
    ThemeData theme,
    double maxWidth,
  ) {
    final textScaler = MediaQuery.textScalerOf(context);
    final textDirection = Directionality.of(context);
    final titleStyle =
        theme.textTheme.headlineSmall ??
        const TextStyle(fontSize: 22, fontWeight: FontWeight.w700);
    final buttonStyle =
        theme.textTheme.labelLarge ??
        const TextStyle(fontSize: 14, fontWeight: FontWeight.w600);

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
    final titleWidget = Text(
      title,
      style: theme.textTheme.headlineSmall,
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
      icon: const Icon(Icons.add, size: 16),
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
  final int plannedSetCount;
  final bool containsCardio;
  final String Function(WorkoutTemplateExercise) exerciseNameFor;
  final String Function(WorkoutTemplateExercise) plannedDetailsFor;
  final VoidCallback onEdit;
  final VoidCallback onDuplicate;
  final VoidCallback onDelete;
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
                        child: Icon(
                          Icons.info_outline,
                          size: 15,
                          color: colors.onSurfaceVariant,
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
    required this.onEdit,
    required this.onDuplicate,
    required this.onDelete,
    this.onLogTemplate,
  });

  final WorkoutTemplate template;
  final VoidCallback onEdit;
  final VoidCallback onDuplicate;
  final VoidCallback onDelete;
  final VoidCallback? onLogTemplate;

  static const double _iconSize = 18;
  static const double _iconGap = 8;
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
    final labelStyle =
        theme.textTheme.labelLarge ??
        const TextStyle(fontSize: 14, fontWeight: FontWeight.w600);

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

    final logButton = onLogTemplate == null
        ? null
        : Tooltip(
            message: 'Manually log a completed workout from ${template.name}',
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
              onPressed: template.exercises.isEmpty ? null : onLogTemplate,
              icon: const Icon(Icons.edit_note_outlined, size: _iconSize),
              label: const Text('Log from Template'),
            ),
          );

    final editButton = Tooltip(
      message: 'Edit ${template.name}',
      child: TextButton.icon(
        key: Key('edit_workout_template_${template.id}'),
        style: _secondaryButtonStyle(colors.onSurfaceVariant),
        onPressed: onEdit,
        icon: const Icon(Icons.edit_outlined, size: _iconSize),
        label: const Text('Edit'),
      ),
    );

    final duplicateButton = Tooltip(
      message: 'Duplicate ${template.name}',
      child: TextButton.icon(
        key: Key('duplicate_workout_template_${template.id}'),
        style: _secondaryButtonStyle(colors.onSurfaceVariant),
        onPressed: onDuplicate,
        icon: const Icon(Icons.copy_outlined, size: _iconSize),
        label: const Text('Duplicate'),
      ),
    );

    final deleteButton = Tooltip(
      message: 'Delete ${template.name}',
      child: TextButton.icon(
        key: Key('delete_workout_template_${template.id}'),
        style: _secondaryButtonStyle(colors.error),
        onPressed: onDelete,
        icon: const Icon(Icons.delete_outline, size: _iconSize),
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

class WorkoutTemplateEditorPage extends StatefulWidget {
  const WorkoutTemplateEditorPage({
    required this.repository,
    required this.exerciseRepository,
    this.template,
    this.duplicate = false,
    super.key,
  });
  final WorkoutTemplateRepository repository;
  final ExerciseRepository exerciseRepository;
  final WorkoutTemplate? template;
  final bool duplicate;

  @override
  State<WorkoutTemplateEditorPage> createState() =>
      _WorkoutTemplateEditorPageState();
}

class _WorkoutTemplateEditorPageState extends State<WorkoutTemplateEditorPage> {
  late final TextEditingController _name = TextEditingController(
    text: widget.duplicate
        ? 'Copy of ${widget.template?.name ?? ''}'
        : widget.template?.name ?? '',
  );
  late final TextEditingController _description = TextEditingController(
    text: widget.template?.description ?? '',
  );
  final _search = TextEditingController();
  final List<_TemplateEntry> _entries = [];
  List<Exercise> _library = const [];
  bool _loadingExercises = true;
  bool _saving = false;
  bool _hasMissingReferences = false;
  String? _exerciseError;
  String? _formError;
  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    _loadExercises();
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _search.dispose();
    for (final entry in _entries) {
      entry.dispose();
    }
    super.dispose();
  }

  Future<void> _loadExercises() async {
    final repository = widget.exerciseRepository;
    final builtIns = repository.getAllBuiltInExercises();
    final result = await repository.getCustomExercises();
    if (!mounted) return;
    var customLoadFailed = false;
    switch (result) {
      case ExerciseRepositorySuccess<List<Exercise>>(:final value):
        _library = [...builtIns, ...value];
        _exerciseError = null;
      case ExerciseRepositoryFailure<List<Exercise>>():
        customLoadFailed = true;
        _library = builtIns;
        _exerciseError = 'Custom exercises could not be loaded. Built-in exercises remain available.';
    }
    var hasUnavailableBuiltIn = false;
    var hasUnavailableCustom = false;
    if (widget.template != null) {
      final byId = {
        for (final exercise in _library)
          '${exercise.source.name}:${exercise.id}': exercise,
      };
      for (final item in widget.template!.exercises) {
        final key =
            '${item.exercise.isCustom ? 'custom' : 'builtIn'}:${item.exercise.exerciseId}';
        final exercise = byId[key];
        if (exercise != null) {
          _entries.add(_TemplateEntry.fromModel(exercise, item));
        } else {
          _hasMissingReferences = true;
          if (item.exercise.isCustom) {
            hasUnavailableCustom = true;
          } else {
            hasUnavailableBuiltIn = true;
          }
        }
      }
    }
    if (_hasMissingReferences) {
      if (customLoadFailed && hasUnavailableCustom && !hasUnavailableBuiltIn) {
        _exerciseError = 'Custom exercises could not be loaded. The template is read-only until all custom exercises are available.';
      } else {
        _exerciseError = 'One or more saved exercises are no longer available. The template is read-only so those entries are not silently removed.';
      }
    }
    setState(() => _loadingExercises = false);
  }

  Future<void> _chooseExercise() async {
    final picked = await showDialog<Exercise>(
      context: context,
      builder: (context) => _ExercisePicker(exercises: _library),
    );
    if (picked == null || !mounted) return;
    if (_entries.any(
      (entry) =>
          entry.exercise.id == picked.id &&
          entry.exercise.source == picked.source,
    )) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('That exercise is already in this template.'),
        ),
      );
      return;
    }
    setState(() => _entries.add(_TemplateEntry(picked)));
  }

  void _move(int index, int delta) {
    final target = index + delta;
    if (target < 0 || target >= _entries.length) return;
    setState(() {
      final item = _entries.removeAt(index);
      _entries.insert(target, item);
    });
  }

  void _remove(int index) => setState(() => _entries.removeAt(index).dispose());

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty || name.length > 100) {
      setState(
        () =>
            _formError = 'Enter a template name between 1 and 100 characters.',
      );
      return;
    }
    try {
      final draft = WorkoutTemplateDraft(
        name: name,
        description: _description.text,
        exercises: [
          for (var i = 0; i < _entries.length; i++) _entries[i].toDraft(i + 1),
        ],
      );
      setState(() {
        _saving = true;
        _formError = null;
      });
      final existing = widget.template;
      final result = existing == null || widget.duplicate
          ? await widget.repository.createTemplate(draft)
          : await widget.repository.updateTemplate(existing.id, draft);
      if (!mounted) return;
      switch (result) {
        case WorkoutSuccess<WorkoutTemplate>():
          Navigator.pop(context, true);
        case WorkoutFailure<WorkoutTemplate>(:final kind):
          setState(() {
            _saving = false;
            _formError = _failureMessage(kind);
          });
      }
    } on WorkoutValidationException catch (error) {
      setState(() {
        _formError = _validationMessage(error.field);
        _saving = false;
      });
    } on FormatException {
      setState(() {
        _formError = 'Check sets, repetitions, and target weight. Use whole numbers for sets and repetitions.';
        _saving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        widget.duplicate
            ? 'Duplicate template'
            : widget.template == null
            ? 'Create template'
            : 'Edit template',
      ),
    ),
    body: SafeArea(
      child: _loadingExercises
          ? const Center(
              child: AppLoadingIndicator(
                message: 'Loading exercise choices…',
                presentation: LoadingPresentation.section,
              ),
            )
          : ListView(
              key: const Key('workout_template_editor_scroll'),
              padding: const EdgeInsets.all(AppSpacing.lg),
              children: [
                SectionHeader(
                  title: 'Template information',
                  subtitle: widget.duplicate
                      ? 'Create a separate copy that you can edit.'
                      : widget.template == null
                      ? 'Name this saved plan and add an optional description.'
                      : 'Update the name and description for this saved plan.',
                  metadata: widget.template == null
                      ? 'Custom template'
                      : widget.duplicate
                      ? 'Copy of an existing template'
                      : 'Editing saved template',
                ),
                const SizedBox(height: AppSpacing.sm),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: Column(
                      children: [
                        TextField(
                          controller: _name,
                          maxLength: 100,
                          textCapitalization: TextCapitalization.words,
                          decoration: const InputDecoration(
                            labelText: 'Template name',
                            helperText: 'Required · up to 100 characters',
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        TextField(
                          controller: _description,
                          maxLength: 1000,
                          maxLines: 3,
                          textCapitalization: TextCapitalization.sentences,
                          decoration: const InputDecoration(
                            labelText: 'Description (optional)',
                            helperText: 'Up to 1000 characters',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (_exerciseError != null)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.sm),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: _hasMissingReferences
                            ? Theme.of(context).colorScheme.errorContainer
                            : Theme.of(context).colorScheme.secondaryContainer,
                        borderRadius: BorderRadius.circular(AppRadii.control),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(AppSpacing.md),
                        child: Text(
                          _exerciseError!,
                          style: TextStyle(
                            color: _hasMissingReferences
                                ? Theme.of(context).colorScheme.onErrorContainer
                                : Theme.of(context)
                                      .colorScheme
                                      .onSecondaryContainer,
                          ),
                        ),
                      ),
                    ),
                  ),
                const SizedBox(height: AppSpacing.lg),
                SectionHeader(
                  title: 'Exercise plan',
                  subtitle: 'Arrange the planned exercise sequence and optional targets. These values are not completed workout records.',
                  action: OutlinedButton.icon(
                    key: const Key('add_template_exercise'),
                    onPressed: _chooseExercise,
                    icon: const Icon(Icons.add),
                    label: const Text('Add exercise'),
                  ),
                ),
                if (_entries.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.sm),
                    child: DestinationEmptyState(
                      icon: Icons.fitness_center_outlined,
                      title: 'No planned exercises yet',
                      message: 'Choose exercises from your library to build this template.',
                    ),
                  ),
                for (var i = 0; i < _entries.length; i++) _entryCard(i),
                if (_formError != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppSpacing.sm,
                    ),
                    child: Text(
                      _formError!,
                      key: const Key('template_form_error'),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                const SizedBox(height: AppSpacing.md),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final save = FilledButton.icon(
                      key: const Key('save_workout_template'),
                      onPressed: _saving || _hasMissingReferences
                          ? null
                          : _save,
                      icon: _saving
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.save_outlined),
                      label: Text(_saving ? 'Saving…' : 'Save template'),
                    );
                    final cancel = TextButton.icon(
                      key: const Key('cancel_workout_template'),
                      onPressed: _saving
                          ? null
                          : () => Navigator.pop(context, false),
                      icon: const Icon(Icons.close),
                      label: const Text('Cancel'),
                    );
                    return constraints.maxWidth < 420
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [cancel, save],
                          )
                        : Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              cancel,
                              const SizedBox(width: AppSpacing.sm),
                              save,
                            ],
                          );
                  },
                ),
              ],
            ),
    ),
  );

  Widget _entryCard(int index) {
    final entry = _entries[index];
    final category = widget.exerciseRepository.categories
        .where((item) => item.id == entry.exercise.categoryId)
        .firstOrNull
        ?.displayName;
    return Card(
      margin: const EdgeInsets.only(top: AppSpacing.sm),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionHeader(
              title: '${index + 1}. ${entry.exercise.name}',
              prominent: true,
              subtitle: [
                ?category,
                if (entry.exercise.primaryMuscles.isNotEmpty)
                  entry.exercise.primaryMuscles.join(', '),
              ].join(' · '),
              metadata: entry.exercise.source == ExerciseSource.custom
                  ? 'Custom exercise'
                  : 'Built-in exercise',
            ),
            Align(
              alignment: Alignment.centerRight,
              child: Wrap(
                spacing: AppSpacing.xs,
                children: [
                  Tooltip(
                    message: 'Move up',
                    child: IconButton(
                      key: Key('template_move_up_$index'),
                      onPressed: index == 0 ? null : () => _move(index, -1),
                      icon: const Icon(Icons.arrow_upward),
                    ),
                  ),
                  Tooltip(
                    message: 'Move down',
                    child: IconButton(
                      key: Key('template_move_down_$index'),
                      onPressed: index == _entries.length - 1
                          ? null
                          : () => _move(index, 1),
                      icon: const Icon(Icons.arrow_downward),
                    ),
                  ),
                  Tooltip(
                    message: 'Remove exercise',
                    child: IconButton(
                      key: Key('template_remove_$index'),
                      onPressed: () => _remove(index),
                      icon: const Icon(Icons.delete_outline),
                    ),
                  ),
                ],
              ),
            ),
            LayoutBuilder(
              builder: (context, constraints) {
                final sets = _numberField(
                  entry.sets,
                  'Planned sets *',
                  allowDecimal: false,
                );
                final repetitions = _numberField(
                  entry.repetitions,
                  'Target reps',
                  allowDecimal: false,
                );
                if (constraints.maxWidth < 440) {
                  return Column(
                    children: [
                      sets,
                      const SizedBox(height: AppSpacing.sm),
                      repetitions,
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: sets),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(child: repetitions),
                  ],
                );
              },
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Planned configuration',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: AppSpacing.xs),
            const SizedBox(height: AppSpacing.sm),
            _numberField(
              entry.weight,
              'Target weight (kg, optional)',
              allowDecimal: true,
            ),
            const SizedBox(height: AppSpacing.sm),
            TextField(
              controller: entry.notes,
              maxLength: 1000,
              decoration: const InputDecoration(
                labelText: 'Notes (optional)',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _numberField(
    TextEditingController controller,
    String label, {
    required bool allowDecimal,
  }) => TextField(
    controller: controller,
    keyboardType: TextInputType.numberWithOptions(decimal: allowDecimal),
    decoration: InputDecoration(
      labelText: label,
      border: const OutlineInputBorder(),
      isDense: true,
    ),
  );
}

class _TemplateEntry {
  _TemplateEntry(this.exercise)
    : sets = TextEditingController(),
      repetitions = TextEditingController(),
      weight = TextEditingController(),
      notes = TextEditingController();
  _TemplateEntry.fromModel(this.exercise, WorkoutTemplateExercise value)
    : sets = TextEditingController(text: '${value.plannedSets}'),
      repetitions = TextEditingController(
        text: value.targetRepetitions?.toString() ?? '',
      ),
      weight = TextEditingController(
        text: value.targetWeightKg?.toString() ?? '',
      ),
      notes = TextEditingController(text: value.notes ?? '');
  final Exercise exercise;
  final TextEditingController sets, repetitions, weight, notes;
  WorkoutTemplateExerciseDraft toDraft(int order) {
    final parsedSets = int.tryParse(sets.text.trim());
    final parsedReps = repetitions.text.trim().isEmpty
        ? null
        : int.tryParse(repetitions.text.trim());
    final parsedWeight = weight.text.trim().isEmpty
        ? null
        : double.tryParse(weight.text.trim());
    if (parsedSets == null ||
        (repetitions.text.trim().isNotEmpty && parsedReps == null) ||
        (weight.text.trim().isNotEmpty && parsedWeight == null)) {
      throw const FormatException('invalid numbers');
    }
    return WorkoutTemplateExerciseDraft(
      exercise: WorkoutExerciseReference(
        exerciseId: exercise.id,
        isCustom: exercise.source == ExerciseSource.custom,
        ownerUserId: exercise.ownerUserId,
      ),
      order: order,
      plannedSets: parsedSets,
      targetRepetitions: parsedReps,
      targetWeightKg: parsedWeight,
      notes: notes.text,
    );
  }

  void dispose() {
    sets.dispose();
    repetitions.dispose();
    weight.dispose();
    notes.dispose();
  }
}

class _ExercisePicker extends StatefulWidget {
  const _ExercisePicker({required this.exercises});
  final List<Exercise> exercises;
  @override
  State<_ExercisePicker> createState() => _ExercisePickerState();
}

class _ExercisePickerState extends State<_ExercisePicker> {
  String query = '';
  @override
  Widget build(BuildContext context) {
    final matches = widget.exercises
        .where(
          (e) =>
              e.name.toLowerCase().contains(query.trim().toLowerCase()) ||
              e.primaryMuscles.any(
                (m) => m.toLowerCase().contains(query.trim().toLowerCase()),
              ),
        )
        .toList();
    return AlertDialog(
      title: const Text('Choose an exercise'),
      content: SizedBox(
        width: 420,
        height: 440,
        child: Column(
          children: [
            TextField(
              key: const Key('template_exercise_search'),
              onChanged: (value) => setState(() => query = value),
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                labelText: 'Search exercises',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Expanded(
              child: ListView.builder(
                itemCount: matches.length,
                itemBuilder: (context, index) {
                  final exercise = matches[index];
                  return ListTile(
                    key: Key('pick_${exercise.source.name}_${exercise.id}'),
                    title: Text(exercise.name),
                    subtitle: Text(
                      [
                        exercise.source == ExerciseSource.custom
                            ? 'Custom exercise'
                            : 'Built-in',
                        if (exercise.type == ExerciseType.cardio) 'Cardio',
                      ].join(' · '),
                    ),
                    onTap: () => Navigator.pop(context, exercise),
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}

String _failureMessage(WorkoutFailureKind kind) => switch (kind) {
  WorkoutFailureKind.unauthenticated => 'Sign in to manage workout templates.',
  WorkoutFailureKind.permissionDenied || WorkoutFailureKind.ownershipMismatch =>
    'This template is not available to the current account.',
  WorkoutFailureKind.notFound =>
    'The template could not be found. Refresh and try again.',
  WorkoutFailureKind.invalidData => 'Some template information or exercise references are invalid. Check the entries and retry.',
  WorkoutFailureKind.conflict =>
    'A conflicting template update occurred. Reload and try again.',
  WorkoutFailureKind.unavailable || WorkoutFailureKind.unexpected => 'Workout templates are temporarily unavailable. Your edits are still here; retry when connected.',
};

String _validationMessage(String field) => switch (field) {
  'duplicate_exercise' => 'Each exercise can be added only once.',
  'target_weight_kg' =>
    'Target weight must be a finite, non-negative value in kilograms.',
  _ => 'Check the template name and exercise settings.',
};
