import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/motion/ambient_ticker_controller.dart';
import '../../../core/motion/fit_track_motion.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../core/theme/app_semantic_colors.dart';
import '../../../shared/widgets/app_action_button.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_loading_indicator.dart';
import '../../../shared/widgets/fit_track_animated_progress.dart';

import 'package:fittrack/core/motion/fit_track_ambient_backdrop.dart';

import '../../../shared/widgets/section_header.dart';
import '../../profile/domain/fitness_profile.dart';
import '../../profile/domain/fitness_targets.dart';
import '../../profile/domain/personal_profile.dart';
import '../../profile/domain/profile_data_result.dart';
import '../../profile/domain/profile_values.dart';
import '../../profile/presentation/profile_repository_scope.dart';
import '../../steps/presentation/step_notification_coordinator_scope.dart';
import '../domain/bmi_calculator.dart';
import '../domain/bmi_interpretation.dart';
import '../domain/weight_goal.dart';
import '../domain/weight_goal_baseline.dart';
import '../domain/weight_history_analytics.dart';
import '../domain/weight_record.dart';
import '../domain/weight_repository.dart';
import 'weight_formatters.dart';
import 'weight_goal_form_page.dart';
import 'weight_progress_chart.dart';
import 'weight_record_form_page.dart';

class WeightHistoryPage extends StatefulWidget {
  const WeightHistoryPage({
    required this.repositories,
    this.initialRange = WeightHistoryRange.thirtyDays,
    this.weightUnit = WeightUnit.kg,
    this.visible = true,
    super.key,
  });

  final WeightRepositories repositories;
  final WeightHistoryRange initialRange;
  final WeightUnit weightUnit;
  final bool visible;

  @override
  State<WeightHistoryPage> createState() => _WeightHistoryPageState();
}

class _WeightHistoryPageState extends State<WeightHistoryPage> {
  late WeightHistoryRange _range = widget.initialRange;
  List<WeightRecord> _records = const [];
  PersonalProfile? _profile;
  double? _profileWeightKg;
  double? _fitnessTargetsWeightKg;
  WeightRecord? _goalPreRecord;
  bool _goalBaselineRecordsChecked = false;
  late WeightUnit _weightUnit = widget.weightUnit;
  WeightGoal? _goal;
  bool _goalUnavailable = false;
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = false;
  bool _safetyLimitReached = false;
  final Set<String> _deletingIds = <String>{};
  String? _loadError;
  String? _pageError;
  String? _profileError;
  int _request = 0;
  int _pageCount = 0;
  int _visibleCount = weightHistoryPageSize;
  DateTime? _beforeDate;
  String? _beforeId;
  String? _loadedOwner;
  bool _ownerWasBound = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void didUpdateWidget(covariant WeightHistoryPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.weightUnit != widget.weightUnit) {
      _weightUnit = widget.weightUnit;
    }
  }

  (DateTime, DateTime) get _bounds => _range.bounds();

  Future<void> _load() async {
    final token = ++_request;
    final owner = widget.repositories.currentUserId;
    final (from, through) = _bounds;
    if (_ownerWasBound && _loadedOwner != owner) {
      _records = const [];
      _goal = null;
      _profile = null;
      _profileWeightKg = null;
      _fitnessTargetsWeightKg = null;
      _goalPreRecord = null;
      _goalBaselineRecordsChecked = false;
      _weightUnit = WeightUnit.kg;
    }
    _ownerWasBound = true;
    _loadedOwner = owner;
    setState(() {
      _loading = true;
      _loadingMore = false;
      _records = const [];
      _goal = null;
      _goalUnavailable = false;
      _profile = null;
      _profileWeightKg = null;
      _fitnessTargetsWeightKg = null;
      _goalPreRecord = null;
      _goalBaselineRecordsChecked = false;
      _loadError = null;
      _pageError = null;
      _profileError = null;
      _hasMore = false;
      _safetyLimitReached = false;
      _pageCount = 0;
      _visibleCount = weightHistoryPageSize;
      _beforeDate = null;
      _beforeId = null;
    });
    final List<Object> values;
    try {
      values = await Future.wait<Object>([
        widget.repositories.records.listHistory(
          from: from,
          through: through,
          limit: weightHistoryPageSize,
        ),
        widget.repositories.goals.getCurrent(),
        _loadProfile(),
        _loadWeightUnit(),
      ]);
    } on Object {
      if (!mounted || token != _request) return;
      setState(() {
        _loading = false;
        _loadError = _failureMessage(
          WeightFailureKind.unexpected,
          'weight history',
        );
      });
      return;
    }
    if (!mounted || token != _request) return;
    if (widget.repositories.currentUserId != owner) {
      setState(() {
        _loading = false;
        _records = const [];
        _goal = null;
        _profile = null;
        _weightUnit = WeightUnit.kg;
        _goalUnavailable = false;
        _loadError = 'Your account changed while weight history was loading.';
        _pageError = null;
        _loadedOwner = null;
      });
      return;
    }
    final result = values[0] as WeightResult<List<WeightRecord>>;
    final goalResult = values[1] as WeightResult<WeightGoal?>;
    final profileResult = values[2] as (PersonalProfile?, String?);
    final weightUnit = values[3] as WeightUnit;
    final goalUnavailable = goalResult is WeightFailure<WeightGoal?>;
    final firstPage = result is WeightSuccess<List<WeightRecord>>
        ? result.value
        : const <WeightRecord>[];
    final loadedGoal = goalResult is WeightSuccess<WeightGoal?>
        ? goalResult.value
        : null;
    final ownershipMismatch =
        owner != null &&
        (firstPage.any((record) => record.ownerUserId != owner) ||
            (loadedGoal != null && loadedGoal.ownerUserId != owner));
    if (ownershipMismatch) {
      setState(() {
        _loading = false;
        _records = const [];
        _goal = null;
        _weightUnit = WeightUnit.kg;
        _goalUnavailable = false;
        _loadError = 'Weight data is unavailable for this account.';
        _pageError = null;
        _loadedOwner = null;
      });
      return;
    }
    _pageCount = 1;
    if (result is WeightFailure<List<WeightRecord>>) {
      setState(() {
        _loading = false;
        _loadError = _failureMessage(result.kind, 'weight history');
        _goal = loadedGoal;
        _goalUnavailable = goalUnavailable;
        _profile = profileResult.$1;
        _weightUnit = weightUnit;
        _profileError = profileResult.$2;
      });
      return;
    }
    final first = (result as WeightSuccess<List<WeightRecord>>).value;
    setState(() {
      _records = _uniqueNewestFirst(first);
      _hasMore = first.length == weightHistoryPageSize;
      _beforeDate = first.isEmpty ? null : first.last.measuredOn;
      _beforeId = first.isEmpty ? null : first.last.id;
      _loading = false;
      _goal = loadedGoal;
      _goalUnavailable = goalUnavailable;
      _profile = profileResult.$1;
      _weightUnit = weightUnit;
      _profileError = profileResult.$2;
    });
    await Future.wait<void>([
      _loadRemaining(token),
      _loadGoalBaselineSupport(token, loadedGoal, owner),
    ]);
  }

  Future<void> _loadGoalBaselineSupport(
    int token,
    WeightGoal? goal,
    String? owner,
  ) async {
    if (goal == null) return;
    final profileScope = ProfileRepositoryScope.maybeOf(context);
    double? profileWeightKg;
    double? fitnessTargetsWeightKg;
    WeightRecord? preGoalRecord;
    var checkedPreGoal = _range == WeightHistoryRange.allHistory;

    final fitnessProfileRepo = profileScope?.fitnessProfile;
    if (fitnessProfileRepo != null &&
        owner != null &&
        fitnessProfileRepo.currentUserId == owner) {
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

    final fitnessTargetsRepo = profileScope?.fitnessTargets;
    if (fitnessTargetsRepo != null &&
        owner != null &&
        fitnessTargetsRepo.currentUserId == owner) {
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

    if (goal.startingWeightKg == null &&
        _range != WeightHistoryRange.allHistory) {
      try {
        final preResult = await widget.repositories.records.listHistory(
          through: goal.goalCreatedOn,
          limit: 1,
        );
        if (preResult is WeightSuccess<List<WeightRecord>>) {
          checkedPreGoal = true;
          final candidate = preResult.value.firstOrNull;
          if (candidate != null &&
              (owner == null || candidate.ownerUserId == owner)) {
            preGoalRecord = candidate;
          }
        }
      } on Object {
        preGoalRecord = null;
      }
    } else if (goal.startingWeightKg != null) {
      checkedPreGoal = true;
    }

    if (!mounted || token != _request) return;
    setState(() {
      _profileWeightKg = profileWeightKg;
      _fitnessTargetsWeightKg = fitnessTargetsWeightKg;
      _goalPreRecord = preGoalRecord;
      _goalBaselineRecordsChecked = checkedPreGoal;
    });
  }

  Future<(PersonalProfile?, String?)> _loadProfile() async {
    final repository = ProfileRepositoryScope.maybeOf(context)?.profile;
    if (repository == null) return (null, 'Profile height is unavailable.');
    final owner = repository.currentUserId;
    if (owner == null) return (null, 'Sign in again to load Profile details.');
    try {
      final result = await repository.loadCurrentProfile();
      if (repository.currentUserId != owner) {
        return (null, 'Your account changed while loading Profile details.');
      }
      if (result is ProfileDataFailure<PersonalProfile?>) {
        return (null, 'Profile details could not be loaded.');
      }
      final profile = (result as ProfileDataSuccess<PersonalProfile?>).value;
      return profile != null && profile.userId != owner
          ? (null, 'Profile details are unavailable for this account.')
          : (profile, null);
    } on Object {
      return (null, 'Profile details could not be loaded.');
    }
  }

  Future<WeightUnit> _loadWeightUnit() async {
    final repository = ProfileRepositoryScope.maybeOf(context)?.fitnessProfile;
    if (repository == null) return widget.weightUnit;
    final owner = repository.currentUserId;
    if (owner == null) return WeightUnit.kg;
    try {
      final result = await repository.loadCurrentFitnessProfile();
      if (repository.currentUserId != owner) return WeightUnit.kg;
      if (result is ProfileDataSuccess<FitnessProfile?>) {
        final profile = result.value;
        if (profile != null && profile.userId == owner) {
          return profile.preferredWeightUnit;
        }
      }
      return widget.weightUnit;
    } on Object {
      return widget.weightUnit;
    }
  }

  List<WeightRecord> _uniqueNewestFirst(Iterable<WeightRecord> input) {
    final byId = <String, WeightRecord>{};
    for (final record in input) {
      byId.putIfAbsent(record.id, () => record);
    }
    final records = byId.values.toList()
      ..sort((a, b) {
        final date = b.measuredOn.compareTo(a.measuredOn);
        return date != 0 ? date : b.id.compareTo(a.id);
      });
    return List.unmodifiable(records);
  }

  Future<void> _loadRemaining(int token) async {
    while (mounted &&
        token == _request &&
        _hasMore &&
        _pageCount < weightHistoryMaxPages) {
      final succeeded = await _loadNextPage(token);
      if (!succeeded) return;
    }
    if (!mounted || token != _request) return;
    if (_hasMore && _pageCount >= weightHistoryMaxPages) {
      setState(() => _safetyLimitReached = true);
    }
  }

  Future<bool> _loadNextPage(int token) async {
    if (_loadingMore || !_hasMore || _beforeDate == null || _beforeId == null) {
      return false;
    }
    setState(() {
      _loadingMore = true;
      _pageError = null;
    });
    final (from, through) = _bounds;
    final WeightResult<List<WeightRecord>> result;
    try {
      result = await widget.repositories.records.listHistory(
        from: from,
        through: through,
        beforeDate: _beforeDate,
        beforeId: _beforeId,
        limit: weightHistoryPageSize,
      );
    } on Object {
      if (!mounted || token != _request) return false;
      setState(() {
        _loadingMore = false;
        _pageError = _failureMessage(
          WeightFailureKind.unexpected,
          'older measurements',
        );
      });
      return false;
    }
    if (!mounted || token != _request) return false;
    if (widget.repositories.currentUserId != _loadedOwner) {
      setState(() {
        _records = const [];
        _goal = null;
        _profile = null;
        _weightUnit = WeightUnit.kg;
        _loadingMore = false;
        _hasMore = false;
        _loadError = 'Your account changed while weight history was loading.';
        _loadedOwner = null;
      });
      return false;
    }
    if (result is WeightFailure<List<WeightRecord>>) {
      final message = _failureMessage(result.kind, 'older measurements');
      setState(() {
        _loadingMore = false;
        _pageError = message;
      });
      return false;
    }
    final page = (result as WeightSuccess<List<WeightRecord>>).value;
    if (_loadedOwner != null &&
        page.any((record) => record.ownerUserId != _loadedOwner)) {
      setState(() {
        _records = const [];
        _goal = null;
        _profile = null;
        _weightUnit = WeightUnit.kg;
        _loadingMore = false;
        _hasMore = false;
        _loadError = 'Weight data is unavailable for this account.';
        _loadedOwner = null;
      });
      return false;
    }
    if (page.isNotEmpty) {
      final last = page.last;
      final advances =
          last.measuredOn.isBefore(_beforeDate!) ||
          (last.measuredOn == _beforeDate && last.id.compareTo(_beforeId!) < 0);
      if (!advances) {
        setState(() {
          _loadingMore = false;
          _pageError =
              'History could not advance to the next page. Retry later.';
        });
        return false;
      }
    }
    setState(() {
      _records = _uniqueNewestFirst([..._records, ...page]);
      _pageCount++;
      _hasMore = page.length == weightHistoryPageSize;
      _beforeDate = page.isEmpty ? null : page.last.measuredOn;
      _beforeId = page.isEmpty ? null : page.last.id;
      _loadingMore = false;
    });
    return true;
  }

  Future<void> _retryRemaining() async {
    final token = _request;
    if (_hasMore) await _loadRemaining(token);
  }

  Future<void> _openRecordForm({WeightRecord? record}) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => WeightRecordFormPage(
          repository: widget.repositories.records,
          record: record,
          weightUnit: _weightUnit,
        ),
      ),
    );
    if (saved == true && mounted) {
      await _load();
      if (mounted) {
        _showMessage(
          _loadError == null
              ? (record == null ? 'Measurement saved.' : 'Measurement updated.')
              : 'Measurement saved, but history could not be reloaded.',
        );
      }
    }
  }

  Future<void> _openGoalForm() async {
    final creating = _goal == null;
    final useLoadedLatest = _range == WeightHistoryRange.allHistory;
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => WeightGoalFormPage(
          repository: widget.repositories.goals,
          goal: _goal,
          latestWeight: useLoadedLatest ? _records.firstOrNull : null,
          recordsRepository: widget.repositories.records,
          weightUnit: _weightUnit,
        ),
      ),
    );
    if (saved == true && mounted) {
      await _load();
      if (mounted) {
        _showMessage(
          _loadError == null && !_goalUnavailable
              ? (creating ? 'Weight goal saved.' : 'Weight goal updated.')
              : 'Weight goal saved, but history could not be reloaded.',
        );
      }
    }
  }

  Future<void> _deleteRecord(WeightRecord record) async {
    final colors = Theme.of(context).colorScheme;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        insetPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.lg,
        ),
        title: const Text('Delete measurement?'),
        content: Text(
          'Delete ${formatWeight(record.weightKg, unit: _weightUnit)} recorded on ${_date(record.measuredOn)}?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: Key('history_confirm_delete_${record.id}'),
            style: FilledButton.styleFrom(
              backgroundColor: colors.error,
              foregroundColor: colors.onError,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    if (!_deletingIds.add(record.id)) return;
    try {
      final result = await widget.repositories.records.delete(
        record.id,
        expectedUpdatedAt: record.updatedAt,
      );
      if (!mounted) return;
      if (result is WeightFailure<void>) {
        _showMessage(_failureMessage(result.kind, 'measurement'));
        if (result.kind == WeightFailureKind.conflict) await _load();
        return;
      }
      StepNotificationCoordinatorScope.refreshMetricsIfPresent(context);
      await _load();
      if (mounted) {
        _showMessage(
          _loadError == null
              ? 'Measurement deleted.'
              : 'Measurement deleted, but history could not be reloaded.',
        );
      }
    } on Object {
      if (mounted) {
        _showMessage(
          _failureMessage(WeightFailureKind.unexpected, 'measurement'),
        );
      }
    } finally {
      _deletingIds.remove(record.id);
    }
  }

  WeightHistoryAnalytics get _analytics => WeightHistoryAnalytics.calculate(
    _records,
    isPartial:
        _hasMore || _loadingMore || _pageError != null || _safetyLimitReached,
  );

  String _failureMessage(
    WeightFailureKind kind,
    String subject,
  ) => switch (kind) {
    WeightFailureKind.unauthenticated => 'Sign in again to access $subject.',
    WeightFailureKind.ownershipMismatch || WeightFailureKind.permissionDenied =>
      '$subject is unavailable for this account.',
    WeightFailureKind.notFound => 'The $subject no longer exists.',
    WeightFailureKind.invalidData => 'Saved $subject data could not be read.',
    WeightFailureKind.conflict => 'The $subject changed elsewhere. Refresh.',
    WeightFailureKind.unavailable || WeightFailureKind.unexpected =>
      '$subject is temporarily unavailable. Please retry.',
  };

  String _date(DateTime value) =>
      MaterialLocalizations.of(context).formatMediumDate(value);

  void _showMessage(String message) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));

  @override
  Widget build(BuildContext context) {
    final analytics = _analytics;
    final visible = _records.take(_visibleCount).toList();
    final chronological = analytics.recordsChronological;
    return Scaffold(
      appBar: AppBar(title: const Text('Weight History')),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _load,
          child: SingleChildScrollView(
            key: const Key('weight_history_scroll'),
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: AppSizes.pageContentReading,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SectionHeader(
                      title: 'History range',
                      subtitle: 'The selected range filters the summary, chart, and measurements below.',
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.sm,
                      children: [
                        for (final range in WeightHistoryRange.values)
                          ChoiceChip(
                            key: Key('weight_history_range_${range.name}'),
                            label: Text(range.label),
                            selected: _range == range,
                            onSelected: (_) {
                              if (_range == range) return;
                              setState(() => _range = range);
                              _load();
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    if (_loading && _records.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: AppSpacing.xxl),
                        child: Center(
                          child: AppLoadingIndicator(
                            message: 'Loading weight history…',
                            presentation: LoadingPresentation.page,
                          ),
                        ),
                      )
                    else if (_loadError != null)
                      AppCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _HistoryErrorBanner(message: _loadError!),
                            const SizedBox(height: AppSpacing.md),
                            AppActionButton(
                              label: 'Retry',
                              variant: AppButtonVariant.secondary,
                              expand: true,
                              onPressed: _load,
                            ),
                          ],
                        ),
                      )
                    else ...[
                      _analyticsCard(context, analytics),
                      const SizedBox(height: AppSpacing.md),
                      _goalProgressCard(context, analytics),
                      const SizedBox(height: AppSpacing.md),
                      _chartCard(context, chronological),
                      const SizedBox(height: AppSpacing.lg),
                      SectionHeader(
                        title: 'Measurements',
                        subtitle:
                            'Newest first · ${weightUnitName(_weightUnit)}. Expand a measurement to review details and actions.',
                        action: IconButton(
                          tooltip: 'Refresh weight history',
                          constraints: const BoxConstraints(
                            minWidth: AppSizes.iconButton,
                            minHeight: AppSizes.iconButton,
                          ),
                          onPressed: _load,
                          icon: const Icon(Icons.refresh),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      if (visible.isEmpty)
                        AppCard(
                          child: Column(
                            children: [
                              const Text(
                                'No measurements in this period.',
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              AppActionButton(
                                key: const Key('weight_history_empty_add'),
                                label: 'Log a measurement',
                                variant: AppButtonVariant.text,
                                leadingIcon: Icons.add,
                                onPressed: () => _openRecordForm(),
                              ),
                            ],
                          ),
                        )
                      else
                        for (
                          var index = 0;
                          index < visible.length;
                          index++
                        ) ...[
                          if (index > 0) const SizedBox(height: AppSpacing.sm),
                          _recordCard(context, visible[index], index),
                        ],
                      if (_loadingMore)
                        const Padding(
                          padding: EdgeInsets.all(AppSpacing.md),
                          child: Center(
                            child: AppLoadingIndicator(
                              message: 'Loading older measurements…',
                              presentation: LoadingPresentation.inline,
                            ),
                          ),
                        ),
                      if (_pageError != null) ...[
                        const SizedBox(height: AppSpacing.sm),
                        AppCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _HistoryErrorBanner(
                                message: _pageError!,
                                messageKey: const Key('weight_page_error'),
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              Align(
                                alignment: AlignmentDirectional.centerStart,
                                child: AppActionButton(
                                  label: 'Retry loading history',
                                  variant: AppButtonVariant.text,
                                  onPressed: _retryRemaining,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      if (_safetyLimitReached) ...[
                        const SizedBox(height: AppSpacing.sm),
                        Builder(
                          builder: (context) {
                            final theme = Theme.of(context);
                            final colors = theme.colorScheme;
                            final semantic = theme
                                .extension<AppSemanticColors>();
                            final bg =
                                semantic?.infoContainer ??
                                colors.surfaceContainerHighest;
                            final fg =
                                semantic?.onInfoContainer ?? colors.onSurface;
                            return DecoratedBox(
                              decoration: BoxDecoration(
                                color: bg,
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
                                        Icons.info_outline,
                                        size: AppIconSizes.standard,
                                        color: fg,
                                      ),
                                    ),
                                    const SizedBox(width: AppSpacing.sm),
                                    Expanded(
                                      child: Text(
                                        'More history exists beyond the 3,000-record safety limit. These metrics are partial; use a shorter range to see complete period metrics.',
                                        key: const Key(
                                          'weight_history_safety_limit',
                                        ),
                                        style: theme.textTheme.bodySmall
                                            ?.copyWith(color: fg),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                      if (_visibleCount < _records.length) ...[
                        const SizedBox(height: AppSpacing.sm),
                        AppActionButton(
                          key: const Key('weight_history_show_more'),
                          label:
                              'Show older measurements (${_records.length - _visibleCount} loaded)',
                          variant: AppButtonVariant.secondary,
                          leadingIcon: Icons.expand_more,
                          expand: true,
                          onPressed: () => setState(
                            () => _visibleCount =
                                (_visibleCount + weightHistoryPageSize).clamp(
                                  0,
                                  _records.length,
                                ),
                          ),
                        ),
                      ] else if (_hasMore &&
                          _pageError == null &&
                          !_safetyLimitReached) ...[
                        const SizedBox(height: AppSpacing.sm),
                        AppActionButton(
                          key: const Key('weight_history_load_more'),
                          label: 'Load more measurements',
                          variant: AppButtonVariant.secondary,
                          leadingIcon: Icons.expand_more,
                          expand: true,
                          onPressed: _loadingMore
                              ? null
                              : () async {
                                  final token = _request;
                                  final succeeded = await _loadNextPage(token);
                                  if (succeeded && mounted) {
                                    setState(
                                      () => _visibleCount +=
                                          weightHistoryPageSize,
                                    );
                                    await _loadRemaining(token);
                                  }
                                },
                        ),
                      ],
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _analyticsCard(
    BuildContext context,
    WeightHistoryAnalytics analytics,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    if (analytics.measurementCount == 0) {
      return AppCard(
        child: Text('No weight measurements for ${_range.label}.'),
      );
    }
    final change = analytics.changeKg;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AmbientMotionHost(
            key: const Key('weight_history_motion_host'),
            visible: widget.visible,
            duration: FitTrackMotion.ambientDrift,
            isolateRepaint: false,
            builder: (context, sharedProgress) => FitTrackAmbientBackdrop(
              key: const Key('weight_history_motion_backdrop'),
              progress: sharedProgress,
              primaryStyle: FitTrackAmbientStyle.animatedGradient,
              accentColor: colors.primary,
              intensity: 0.32,
              opacity: isDark ? 0.12 : 0.07,
              borderRadius: BorderRadius.circular(AppRadii.control),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: AppSpacing.xs,
              ),
              visible: widget.visible,
              child: SectionHeader(
                title: 'Period summary',
                subtitle:
                    '${_range.label} · actual saved measurements only · no missing dates are filled in',
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.md,
            runSpacing: AppSpacing.sm,
            children: [
              Text(
                'First saved: ${formatWeight(analytics.startingWeightKg!, unit: _weightUnit)}',
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              Text(
                'Latest in period: ${formatWeight(analytics.latestWeightKg!, unit: _weightUnit)}',
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              Text(
                'Change in period: ${change == null ? 'Needs 2+ measurements' : formatSignedWeightDelta(change, unit: _weightUnit)}',
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              if (analytics.changePercent case final percent?)
                Text(
                  'Change in period: ${percent > 0 ? '+' : ''}${percent.toStringAsFixed(1)}%',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              Text(
                'Lowest: ${formatWeight(analytics.lowestWeightKg!, unit: _weightUnit)}',
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              Text(
                'Highest: ${formatWeight(analytics.highestWeightKg!, unit: _weightUnit)}',
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              Text(
                'Average: ${formatWeight(analytics.averageWeightKg!, unit: _weightUnit)}',
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              Text(
                '${analytics.measurementCount} measurements',
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          if (analytics.isPartial) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              _loadingMore
                  ? 'Loading additional history. These metrics are incomplete until paging finishes.'
                  : _safetyLimitReached
                  ? 'These metrics are partial because more history exists beyond the 3,000-record safety limit.'
                  : 'These metrics are partial because additional history could not be loaded. Retry or choose a shorter range.',
              key: const Key('weight_history_partial_metrics'),
              style: theme.textTheme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }

  Widget _goalProgressCard(
    BuildContext context,
    WeightHistoryAnalytics analytics,
  ) {
    final theme = Theme.of(context);
    final latest = _records.firstOrNull;
    final baseline = resolveWeightGoalBaseline(
      goal: _goal,
      records: [..._records, ?_goalPreRecord],
      profileWeightKg: _profileWeightKg,
      fitnessTargetsWeightKg: _fitnessTargetsWeightKg,
      isPartial:
          analytics.isPartial ||
          (_goal != null &&
              _goal!.startingWeightKg == null &&
              !_goalBaselineRecordsChecked),
    );
    final progress = baseline.baselineUnavailable
        ? null
        : WeightGoalProgress.calculate(
            goal: _goal,
            analytics: analytics,
            latestWeightKg: latest?.weightKg,
            baselineWeightKg: baseline.startingWeightKg,
            insufficientMeasurements: baseline.insufficientMeasurementHistory,
          );
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            leading: ExcludeSemantics(
              child: Icon(
                Icons.flag_outlined,
                size: AppIconSizes.standard,
                color: theme.colorScheme.secondary,
              ),
            ),
            title: 'Weight goal',
            subtitle: 'A target you choose for yourself.',
          ),
          const SizedBox(height: AppSpacing.sm),
          if (_goalUnavailable)
            const _HistoryErrorBanner(
              message: 'Weight goal is unavailable. Retry to check it.',
            )
          else if (_goal == null)
            const Text('Not set')
          else if (progress == null) ...[
            Text(
              baseline.baselineUnavailable
                  ? 'Target: ${formatWeight(_goal!.targetWeightKg, unit: _weightUnit)} · Starting baseline unavailable.'
                  : 'Target: ${formatWeight(_goal!.targetWeightKg, unit: _weightUnit)} · Latest measurement unavailable for this period.',
              style: theme.textTheme.bodyMedium?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Goal start date: ${_date(_goal!.goalCreatedOn)}',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ] else ...[
            Text(
              'Latest ${formatWeight(progress.latestWeightKg, unit: _weightUnit)} · Target ${formatWeight(progress.targetWeightKg, unit: _weightUnit)}',
              style: theme.textTheme.bodyMedium?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Goal start date: ${_date(_goal!.goalCreatedOn)}',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              progress.isComplete
                  ? 'Target reached'
                  : '${formatWeight(progress.differenceKg.abs(), unit: _weightUnit)} ${progress.differenceKg > 0 ? 'above' : 'below'} your target',
              style: theme.textTheme.bodyMedium?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            if (progress.isComplete)
              Text(
                'This is the current target status, not a permanent or medical outcome.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            if (baseline.insufficientMeasurementHistory) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Log another measurement to track progress from your starting weight.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ] else if (progress.fraction != null && !progress.isComplete) ...[
              const SizedBox(height: AppSpacing.sm),
              Semantics(
                container: true,
                label: 'Goal progress',
                value: '${(progress.fraction! * 100).round()}%',
                child: ExcludeSemantics(
                  child: FitTrackAnimatedLinearProgress(
                    value: progress.fraction!,
                    resetKey: _goal?.id,
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                progress.startingWeightKg == null
                    ? 'Progress toward your configured goal.'
                    : 'Progress from starting weight ${formatWeight(progress.startingWeightKg!, unit: _weightUnit)}.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
          if (_goalUnavailable) ...[
            const SizedBox(height: AppSpacing.xs),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: AppActionButton(
                label: 'Retry goal load',
                variant: AppButtonVariant.text,
                onPressed: _load,
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.xs),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: AppActionButton(
              label: _goal == null ? 'Set weight goal' : 'Edit weight goal',
              variant: AppButtonVariant.secondary,
              leadingIcon: Icons.edit_outlined,
              onPressed: _goalUnavailable ? null : _openGoalForm,
            ),
          ),
        ],
      ),
    );
  }

  Widget _chartCard(BuildContext context, List<WeightRecord> records) {
    final baseline = resolveWeightGoalBaseline(
      goal: _goal,
      records: [..._records, ?_goalPreRecord],
      profileWeightKg: _profileWeightKg,
      fitnessTargetsWeightKg: _fitnessTargetsWeightKg,
      isPartial:
          _analytics.isPartial ||
          (_goal != null &&
              _goal!.startingWeightKg == null &&
              !_goalBaselineRecordsChecked),
    );
    final baselineLabel = switch (baseline.source) {
      WeightGoalBaselineSource.profileCurrentWeight ||
      WeightGoalBaselineSource.fitnessTargetsCurrentWeight =>
        'Starting baseline (profile)',
      WeightGoalBaselineSource.goalSnapshot ||
      WeightGoalBaselineSource.weightRecord => 'Starting baseline',
      null => null,
    };
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            title: 'Weight trend',
            subtitle:
                '${_range.label} · saved weights (${weightUnitSuffix(_weightUnit)}) by date · labeled focused scale',
          ),
          const SizedBox(height: AppSpacing.md),
          WeightProgressChart(
            records: records,
            unit: _weightUnit,
            targetWeightKg: _goal?.targetWeightKg,
            baselineWeightKg: baseline.baselineUnavailable
                ? null
                : baseline.startingWeightKg,
            baselineLabel: baselineLabel,
          ),
        ],
      ),
    );
  }

  Widget _recordCard(BuildContext context, WeightRecord record, int index) {
    final older = index + 1 < _records.length ? _records[index + 1] : null;
    final change = older == null ? null : record.weightKg - older.weightKg;
    final bmi = _profile?.heightCm == null
        ? null
        : BmiCalculator.calculate(
            weightKg: record.weightKg,
            heightCm: _profile!.heightCm,
          );
    final age = bmi is BmiAvailable
        ? bmiAgeEligibility(_profile?.dateOfBirth)
        : BmiAgeEligibility.unknown;
    final category = bmi is BmiAvailable && age == BmiAgeEligibility.adult
        ? adultBmiCategory(bmi.value)
        : null;
    final theme = Theme.of(context);
    return AppCard(
      child: ExpansionTile(
        key: Key('weight_history_record_${record.id}'),
        tilePadding: EdgeInsets.zero,
        title: Text(
          formatWeight(record.weightKg, unit: _weightUnit),
          style: theme.textTheme.titleMedium?.copyWith(
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        subtitle: Text(
          '${_date(record.measuredOn)}${change == null ? '' : ' · ${formatSignedWeightDelta(change, unit: _weightUnit)} change vs previous saved measurement'}',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        children: [
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              'Recorded ${_date(record.measuredOn)}',
              style: theme.textTheme.bodyMedium?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          if (_profileError != null)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs),
              child: _HistoryErrorBanner(message: _profileError!),
            )
          else if (bmi is BmiAvailable) ...[
            const SizedBox(height: AppSpacing.xs),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                'Estimated BMI: ${bmi.value.toStringAsFixed(1)}',
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            if (category != null)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(adultBmiCategoryLabel(category)),
              )
            else
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  age == BmiAgeEligibility.under18
                      ? 'Adult BMI categories are not shown for people under 18.'
                      : 'Adult BMI category unavailable without a confirmed adult date of birth.',
                ),
              ),
            const Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                'Historical BMI uses your currently saved Profile height.',
              ),
            ),
          ] else
            const Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text('BMI unavailable: add a valid height in Profile.'),
            ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              AppActionButton(
                key: Key('weight_history_edit_${record.id}'),
                label: 'Edit',
                variant: AppButtonVariant.secondary,
                leadingIcon: Icons.edit_outlined,
                onPressed: () => _openRecordForm(record: record),
              ),
              AppActionButton(
                key: Key('weight_history_delete_${record.id}'),
                label: 'Delete',
                variant: AppButtonVariant.destructive,
                leadingIcon: Icons.delete_outline,
                onPressed: () => _deleteRecord(record),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HistoryErrorBanner extends StatelessWidget {
  const _HistoryErrorBanner({required this.message, this.messageKey});

  final String message;
  final Key? messageKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color: colors.errorContainer,
          borderRadius: BorderRadius.circular(AppRadii.control),
        ),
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
                key: messageKey,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onErrorContainer,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
