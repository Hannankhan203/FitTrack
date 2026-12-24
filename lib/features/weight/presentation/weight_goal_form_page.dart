import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../core/theme/app_semantic_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../shared/widgets/app_action_button.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_loading_indicator.dart';
import '../../../shared/widgets/section_header.dart';
import '../../profile/domain/fitness_profile.dart';
import '../../profile/domain/fitness_profile_repository.dart';
import '../../profile/domain/fitness_targets.dart';
import '../../profile/domain/fitness_targets_repository.dart';
import '../../profile/domain/profile_data_result.dart';
import '../../profile/domain/profile_values.dart';
import '../../profile/presentation/profile_repository_scope.dart';
import '../domain/weight_goal.dart';
import '../domain/weight_goal_baseline.dart';
import '../domain/weight_record.dart';
import '../domain/weight_repository.dart';
import '../domain/weight_values.dart';
import 'weight_formatters.dart';
import 'weight_repository_scope.dart';

class WeightGoalFormPage extends StatefulWidget {
  const WeightGoalFormPage({
    required this.repository,
    this.goal,
    this.latestWeight,
    this.recordsRepository,
    this.fitnessProfileRepository,
    this.fitnessTargetsRepository,
    this.weightUnit = WeightUnit.kg,
    super.key,
  });

  final WeightGoalRepository repository;
  final WeightGoal? goal;
  final WeightRecord? latestWeight;
  final WeightRecordRepository? recordsRepository;
  final FitnessProfileRepository? fitnessProfileRepository;
  final FitnessTargetsRepository? fitnessTargetsRepository;
  final WeightUnit weightUnit;

  @override
  State<WeightGoalFormPage> createState() => _WeightGoalFormPageState();
}

class _WeightGoalFormPageState extends State<WeightGoalFormPage> {
  late final String _initialTargetText = widget.goal == null
      ? ''
      : formatWeightInputInUnit(widget.goal!.targetWeightKg, widget.weightUnit);
  late final DateTime _initialGoalDate = _normalizeDate(
    widget.goal?.goalCreatedOn ?? _today,
  );
  late final TextEditingController _target = TextEditingController(
    text: _initialTargetText,
  );
  late DateTime _goalDate = _initialGoalDate;
  late WeightRecord? _latestWeight = widget.latestWeight;
  WeightRecord? _baselineRecord;
  double? _profileWeightKg;
  double? _fitnessTargetsWeightKg;
  WeightRecordRepository? _scopedRecordsRepository;
  FitnessProfileRepository? _fitnessProfileRepository;
  FitnessTargetsRepository? _fitnessTargetsRepository;
  bool _dependenciesInitialized = false;
  bool _loadingLatestWeight = false;
  int _latestWeightRequest = 0;
  int _baselineRequest = 0;
  String? _targetError;
  String? _dateError;
  String? _saveError;
  bool _saving = false;
  bool _allowPop = false;
  bool _handlingPop = false;

  static DateTime get _today {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  static DateTime _normalizeDate(DateTime date) =>
      DateTime(date.year, date.month, date.day);

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  bool get _hasChanges {
    final targetText = _target.text.trim();
    if (targetText != _initialTargetText) {
      final parsed = double.tryParse(targetText);
      final initialParsed = double.tryParse(_initialTargetText);
      if (parsed == null || initialParsed == null || !parsed.isFinite) {
        return true;
      }
      if ((parsed - initialParsed).abs() > 1e-6) {
        return true;
      }
    }
    return !_sameDay(_goalDate, _initialGoalDate);
  }

  WeightRecordRepository? get _effectiveRecordsRepository =>
      widget.recordsRepository ?? _scopedRecordsRepository;

  @override
  void initState() {
    super.initState();
    if (_latestWeight == null && widget.recordsRepository != null) {
      _loadLatestWeight();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scopeRecords = WeightRepositoryScope.maybeOf(context)?.records;
    final profileScope = ProfileRepositoryScope.maybeOf(context);
    final nextRecords = widget.recordsRepository ?? scopeRecords;
    final nextFitnessProfile =
        widget.fitnessProfileRepository ?? profileScope?.fitnessProfile;
    final nextFitnessTargets =
        widget.fitnessTargetsRepository ?? profileScope?.fitnessTargets;
    final changed =
        !_dependenciesInitialized ||
        !identical(nextRecords, _scopedRecordsRepository) ||
        !identical(nextFitnessProfile, _fitnessProfileRepository) ||
        !identical(nextFitnessTargets, _fitnessTargetsRepository);
    _dependenciesInitialized = true;
    _scopedRecordsRepository = scopeRecords;
    _fitnessProfileRepository = nextFitnessProfile;
    _fitnessTargetsRepository = nextFitnessTargets;
    if (changed) {
      if (_latestWeight == null &&
          widget.recordsRepository == null &&
          nextRecords != null) {
        _loadLatestWeight(repositoryOverride: nextRecords);
      }
      _loadBaselineContext();
    }
  }

  Future<void> _loadLatestWeight({
    WeightRecordRepository? repositoryOverride,
  }) async {
    final recordsRepository = repositoryOverride ?? _effectiveRecordsRepository;
    if (recordsRepository == null) return;
    final token = ++_latestWeightRequest;
    setState(() => _loadingLatestWeight = true);
    final WeightResult<WeightRecord?> result;
    try {
      result = await recordsRepository.getLatest();
    } on Object {
      if (!mounted || token != _latestWeightRequest) return;
      setState(() => _loadingLatestWeight = false);
      return;
    }
    if (!mounted || token != _latestWeightRequest) return;
    setState(() {
      _loadingLatestWeight = false;
      if (result is WeightSuccess<WeightRecord?>) {
        _latestWeight = result.value;
      }
    });
  }

  Future<void> _loadBaselineContext() async {
    final token = ++_baselineRequest;
    final goalDate = _goalDate;
    final recordsRepo = _effectiveRecordsRepository;
    final fitnessProfileRepo = _fitnessProfileRepository;
    final fitnessTargetsRepo = _fitnessTargetsRepository;

    WeightRecord? baselineRecord;
    if (recordsRepo != null) {
      try {
        final result = await recordsRepo.listHistory(
          through: DateTime.utc(goalDate.year, goalDate.month, goalDate.day),
          limit: 1,
        );
        if (result is WeightSuccess<List<WeightRecord>> &&
            result.value.isNotEmpty) {
          baselineRecord = result.value.first;
        }
      } on Object {
        baselineRecord = null;
      }
    }

    double? profileWeightKg;
    if (fitnessProfileRepo != null) {
      final owner = fitnessProfileRepo.currentUserId;
      if (owner != null) {
        try {
          final result = await fitnessProfileRepo.loadCurrentFitnessProfile();
          if (fitnessProfileRepo.currentUserId == owner &&
              result is ProfileDataSuccess<FitnessProfile?>) {
            final profile = result.value;
            if (profile != null && profile.userId == owner) {
              profileWeightKg = profile.currentWeightKg;
            }
          }
        } on Object {
          profileWeightKg = null;
        }
      }
    }

    double? fitnessTargetsWeightKg;
    if (fitnessTargetsRepo != null) {
      final owner = fitnessTargetsRepo.currentUserId;
      if (owner != null) {
        try {
          final result = await fitnessTargetsRepo.loadCurrentFitnessTargets();
          if (fitnessTargetsRepo.currentUserId == owner &&
              result is ProfileDataSuccess<FitnessTargets?>) {
            final targets = result.value;
            if (targets != null && targets.userId == owner) {
              fitnessTargetsWeightKg = targets.currentWeightKg;
            }
          }
        } on Object {
          fitnessTargetsWeightKg = null;
        }
      }
    }

    if (!mounted || token != _baselineRequest) return;
    setState(() {
      _baselineRecord = baselineRecord;
      _profileWeightKg = profileWeightKg;
      _fitnessTargetsWeightKg = fitnessTargetsWeightKg;
    });
  }

  @override
  void dispose() {
    _latestWeightRequest++;
    _baselineRequest++;
    _target.dispose();
    super.dispose();
  }

  double? _parseValidTarget() {
    final unit = widget.weightUnit;
    final parsed = double.tryParse(_target.text.trim());
    final minAllowed = minWeightForUnit(unit);
    final maxAllowed = maxWeightForUnit(unit);
    if (parsed == null ||
        !parsed.isFinite ||
        parsed < minAllowed ||
        parsed > maxAllowed ||
        !hasAtMostTwoWeightDecimals(parsed)) {
      return null;
    }
    try {
      return validateWeightKg(
        weightKgFromInput(parsed, unit),
        'target_weight_kg',
      );
    } on FormatException {
      return null;
    } on WeightValidationException {
      return null;
    }
  }

  Future<bool?> _confirmDiscardChanges() => showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.lg,
      ),
      title: const Text('Discard changes?'),
      content: const Text('Your unsaved weight goal edits will be lost.'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: const Text('Keep editing'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          child: const Text('Discard'),
        ),
      ],
    ),
  );

  Future<void> _handlePop() async {
    if (_saving || _handlingPop || _allowPop) return;
    if (_hasChanges) {
      _handlingPop = true;
      final discard = await _confirmDiscardChanges();
      _handlingPop = false;
      if (discard != true || !mounted) return;
    }
    if (!mounted || !Navigator.of(context).canPop()) return;
    setState(() => _allowPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Navigator.of(context).maybePop();
      if (mounted) setState(() => _allowPop = false);
    });
  }

  Future<void> _chooseDate() async {
    if (_saving) return;
    final firstDate = DateTime(1900);
    final initialDate = _goalDate.isBefore(firstDate)
        ? firstDate
        : _goalDate.isAfter(_today)
        ? _today
        : _goalDate;
    final selected = await showDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: firstDate,
      lastDate: _today,
      helpText: 'Select goal start date',
    );
    if (selected != null && mounted) {
      setState(() {
        _goalDate = _normalizeDate(selected);
        _dateError = null;
        _saveError = null;
      });
      _loadBaselineContext();
    }
  }

  ({double startingWeightKg, WeightGoalStartingWeightSource source})?
  _resolvedSnapshotForSave() {
    final existing = widget.goal;
    if (existing != null &&
        existing.startingWeightKg != null &&
        existing.startingWeightSource != null) {
      return (
        startingWeightKg: existing.startingWeightKg!,
        source: existing.startingWeightSource!,
      );
    }
    final candidates = <WeightRecord>[
      if (_baselineRecord != null) _baselineRecord!,
      if (_latestWeight != null) _latestWeight!,
    ];
    return resolveWeightGoalDraftBaseline(
      goalCreatedOn: _goalDate,
      records: candidates,
      profileWeightKg: _profileWeightKg,
      fitnessTargetsWeightKg: _fitnessTargetsWeightKg,
    );
  }

  Future<void> _save() async {
    if (_saving) return;
    final unit = widget.weightUnit;
    final unitSuffix = weightUnitSuffix(unit);
    final unitName = weightUnitName(unit);
    final minAllowed = minWeightForUnit(unit);
    final maxAllowed = maxWeightForUnit(unit);
    final parsed = double.tryParse(_target.text.trim());
    String? targetError;
    double? targetWeightKg;
    if (parsed == null || !parsed.isFinite) {
      targetError = 'Enter a valid target weight in $unitName.';
    } else if (parsed < minAllowed || parsed > maxAllowed) {
      targetError =
          'Target must be from ${formatWeightValue(minAllowed)} to ${formatWeightValue(maxAllowed)} $unitSuffix.';
    } else if (!hasAtMostTwoWeightDecimals(parsed)) {
      targetError = 'Use no more than two decimal places.';
    } else {
      try {
        targetWeightKg = validateWeightKg(
          weightKgFromInput(parsed, unit),
          'target_weight_kg',
        );
      } on FormatException {
        targetError = 'Enter a valid target weight in $unitName.';
      } on WeightValidationException {
        targetError =
            'Target must be from ${formatWeightValue(minAllowed)} to ${formatWeightValue(maxAllowed)} $unitSuffix.';
      }
    }
    String? dateError;
    try {
      validateWeightGoalDate(_goalDate);
    } on WeightValidationException {
      dateError = 'Choose today or an earlier goal start date.';
    }
    if (targetError != null || dateError != null) {
      setState(() {
        _targetError = targetError;
        _dateError = dateError;
        _saveError = null;
      });
      return;
    }

    final resolvedBaseline = _resolvedSnapshotForSave();
    late final WeightGoalDraft draft;
    try {
      draft = WeightGoalDraft(
        targetWeightKg: targetWeightKg!,
        goalCreatedOn: _goalDate,
        startingWeightKg: resolvedBaseline?.startingWeightKg,
        startingWeightSource: resolvedBaseline?.source,
      );
    } on WeightValidationException {
      setState(() => _targetError = 'Enter a valid target weight.');
      return;
    }
    setState(() {
      _saving = true;
      _saveError = null;
    });
    final goal = widget.goal;
    final WeightResult<WeightGoal> result;
    try {
      result = goal == null
          ? await widget.repository.create(draft)
          : await widget.repository.update(
              goal.id,
              draft,
              expectedUpdatedAt: goal.updatedAt,
            );
    } on Object {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveError = _message(WeightFailureKind.unexpected);
      });
      return;
    }
    if (!mounted) return;
    if (result is WeightFailure<WeightGoal>) {
      final message = _message(result.kind);
      setState(() {
        _saving = false;
        _saveError = message;
      });
      return;
    }
    Navigator.of(context).pop(true);
  }

  String _message(WeightFailureKind kind) => switch (kind) {
    WeightFailureKind.unauthenticated => 'Sign in again to save your goal. Your entered target and date are still here.',
    WeightFailureKind.ownershipMismatch || WeightFailureKind.permissionDenied =>
      'This goal is unavailable for the current account.',
    WeightFailureKind.notFound => 'This goal no longer exists. Close this form and refresh the previous screen.',
    WeightFailureKind.invalidData =>
      'The goal data was rejected. Check the target weight and date.',
    WeightFailureKind.conflict => 'This goal changed elsewhere. Your entered target and date are still here. Close this form, refresh the previous screen, and edit again.',
    WeightFailureKind.unavailable || WeightFailureKind.unexpected => 'Your goal could not be saved. Your entered target and date are still here; please retry.',
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isEditing = widget.goal != null;
    final unit = widget.weightUnit;
    final unitSuffix = weightUnitSuffix(unit);
    final minLabel = formatWeightValue(minWeightForUnit(unit));
    final maxLabel = formatWeightValue(maxWeightForUnit(unit));
    final previewTarget = _parseValidTarget();
    final dateLabel = MaterialLocalizations.of(context)
        .formatMediumDate(_goalDate);

    final canDismiss = ModalRoute.of(context)?.impliesAppBarDismissal ?? false;

    return PopScope(
      canPop: _allowPop || (!_saving && !_hasChanges),
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _handlePop();
      },
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          leading: canDismiss
              ? BackButton(
                  onPressed: _saving
                      ? null
                      : () => Navigator.of(context).maybePop(),
                )
              : null,
          title: Text(isEditing ? 'Edit weight goal' : 'Set weight goal'),
        ),
        body: SafeArea(
          child: SingleChildScrollView(
            key: const Key('weight_goal_scroll'),
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: AppSizes.pageContentCompact,
                ),
                child: AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SectionHeader(
                        title: 'Choose your own target',
                        subtitle: 'Goals can support weight gain or weight loss. FitTrack will not choose a target for you.',
                        leading: ExcludeSemantics(
                          child: Icon(
                            Icons.flag_outlined,
                            color: colors.primary,
                            size: AppIconSizes.standard,
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      _CurrentWeightContext(
                        latestWeight: _latestWeight,
                        profileFallbackWeightKg:
                            _profileWeightKg ?? _fitnessTargetsWeightKg,
                        loading: _loadingLatestWeight,
                        unit: unit,
                      ),
                      const SizedBox(height: AppSpacing.md),
                      TextField(
                        key: const Key('weight_goal_target'),
                        controller: _target,
                        enabled: !_saving,
                        autofocus: !isEditing,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                          signed: false,
                        ),
                        textInputAction: TextInputAction.done,
                        onChanged: (_) => setState(() {
                          _targetError = null;
                          _saveError = null;
                        }),
                        onSubmitted: _saving ? null : (_) => _save(),
                        decoration: InputDecoration(
                          labelText: 'Target weight',
                          suffixText: unitSuffix,
                          helperText:
                              'Enter $minLabel–$maxLabel $unitSuffix (up to $weightDecimalPlaces decimal places).',
                          helperMaxLines: 3,
                          errorText: _targetError,
                          errorMaxLines: 3,
                        ),
                      ),
                      if ((_latestWeight?.weightKg ??
                                  _profileWeightKg ??
                                  _fitnessTargetsWeightKg)
                              case final currentKg?
                          when previewTarget != null) ...[
                        const SizedBox(height: AppSpacing.md),
                        _GoalDirectionPreview(
                          currentWeightKg: currentKg,
                          targetWeightKg: previewTarget,
                          unit: unit,
                        ),
                      ],
                      const SizedBox(height: AppSpacing.md),
                      OutlinedButton(
                        key: const Key('weight_goal_choose_date'),
                        onPressed: _saving ? null : _chooseDate,
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(
                            AppSizes.minimumTapTarget,
                            AppSizes.buttonHeight,
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.md,
                            vertical: AppSpacing.sm,
                          ),
                          alignment: AlignmentDirectional.centerStart,
                        ),
                        child: Row(
                          children: [
                            const ExcludeSemantics(
                              child: Icon(
                                Icons.calendar_today_outlined,
                                size: AppIconSizes.standard,
                              ),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'Goal start date',
                                    style: theme.textTheme.labelMedium
                                        ?.copyWith(
                                          color: colors.onSurfaceVariant,
                                        ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    dateLabel,
                                    style: theme.textTheme.titleSmall?.copyWith(
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        'Date this goal began (today or earlier). This is not a completion date.',
                        key: const Key('weight_goal_date_helper'),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      if (_dateError != null) ...[
                        const SizedBox(height: AppSpacing.xs),
                        Semantics(
                          container: true,
                          liveRegion: true,
                          child: Text(
                            _dateError!,
                            key: const Key('weight_goal_date_error'),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.error,
                            ),
                          ),
                        ),
                      ],
                      if (_saveError != null) ...[
                        const SizedBox(height: AppSpacing.md),
                        _WeightGoalErrorBanner(message: _saveError!),
                      ],
                      const SizedBox(height: AppSpacing.lg),
                      AppActionButton(
                        key: const Key('weight_goal_save'),
                        label: _saving
                            ? 'Saving…'
                            : (isEditing ? 'Save goal' : 'Set goal'),
                        leadingIcon: Icons.flag_outlined,
                        isLoading: _saving,
                        expand: true,
                        onPressed: _saving ? null : _save,
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      AppActionButton(
                        label: 'Cancel',
                        variant: AppButtonVariant.text,
                        expand: true,
                        onPressed: _saving ? null : _handlePop,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CurrentWeightContext extends StatelessWidget {
  const _CurrentWeightContext({
    required this.latestWeight,
    required this.profileFallbackWeightKg,
    required this.loading,
    required this.unit,
  });

  final WeightRecord? latestWeight;
  final double? profileFallbackWeightKg;
  final bool loading;
  final WeightUnit unit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final record = latestWeight;
    final fallbackKg = profileFallbackWeightKg;
    return DecoratedBox(
      key: const Key('weight_goal_current_context'),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(AppRadii.control),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: loading
            ? const AppLoadingIndicator(
                key: Key('weight_goal_current_loading'),
                presentation: LoadingPresentation.inline,
                message: 'Loading current weight…',
              )
            : record != null
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Current weight',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    formatWeight(record.weightKg, unit: unit),
                    key: const Key('weight_goal_current_value'),
                    style: AppTypography.metricMedium(theme.brightness),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Measured ${MaterialLocalizations.of(context).formatMediumDate(record.measuredOn)}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              )
            : fallbackKg != null
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Starting baseline (from Profile)',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    formatWeight(fallbackKg, unit: unit),
                    key: const Key('weight_goal_current_value'),
                    style: AppTypography.metricMedium(theme.brightness),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Using your saved profile weight; no weight measurements recorded yet.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Current weight',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'No weight recorded yet. You can still set a target now and compare once you log a measurement.',
                    key: const Key('weight_goal_current_unavailable'),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

class _GoalDirectionPreview extends StatelessWidget {
  const _GoalDirectionPreview({
    required this.currentWeightKg,
    required this.targetWeightKg,
    required this.unit,
  });

  final double currentWeightKg;
  final double targetWeightKg;
  final WeightUnit unit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final semantic = theme.extension<AppSemanticColors>();
    final difference = targetWeightKg - currentWeightKg;
    final isAtTarget = difference.abs() < 0.005;
    final isLoss = !isAtTarget && difference < 0;

    final IconData icon;
    final String heading;
    final String detail;
    final Color background;
    final Color foreground;

    if (isAtTarget) {
      icon = Icons.check_circle_outline;
      heading = 'At current weight';
      detail =
          'Your target matches your current weight (${formatWeight(currentWeightKg, unit: unit)}).';
      background = semantic?.successContainer ?? colors.secondaryContainer;
      foreground = semantic?.onSuccessContainer ?? colors.onSecondaryContainer;
    } else if (isLoss) {
      icon = Icons.trending_down_outlined;
      heading = 'Weight loss target';
      detail =
          '${formatWeight(difference.abs(), unit: unit)} below your current weight (${formatWeight(currentWeightKg, unit: unit)} → ${formatWeight(targetWeightKg, unit: unit)}).';
      background = colors.primaryContainer;
      foreground = colors.onPrimaryContainer;
    } else {
      icon = Icons.trending_up_outlined;
      heading = 'Weight gain target';
      detail =
          '${formatWeight(difference, unit: unit)} above your current weight (${formatWeight(currentWeightKg, unit: unit)} → ${formatWeight(targetWeightKg, unit: unit)}).';
      background = colors.primaryContainer;
      foreground = colors.onPrimaryContainer;
    }

    return DecoratedBox(
      key: const Key('weight_goal_preview'),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppRadii.control),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(
              child: Icon(icon, size: AppIconSizes.standard, color: foreground),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    heading,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: foreground,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    detail,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: foreground,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WeightGoalErrorBanner extends StatelessWidget {
  const _WeightGoalErrorBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Semantics(
      container: true,
      liveRegion: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.errorContainer,
          borderRadius: BorderRadius.circular(AppRadii.control),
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
                  message,
                  key: const Key('weight_goal_save_error'),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onErrorContainer,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
