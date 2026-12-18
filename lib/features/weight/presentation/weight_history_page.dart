import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/section_header.dart';
import '../../profile/domain/personal_profile.dart';
import '../../profile/domain/profile_data_result.dart';
import '../../profile/presentation/profile_repository_scope.dart';
import '../domain/bmi_calculator.dart';
import '../domain/bmi_interpretation.dart';
import '../domain/weight_goal.dart';
import '../domain/weight_history_analytics.dart';
import '../domain/weight_record.dart';
import '../domain/weight_repository.dart';
import 'weight_goal_form_page.dart';
import 'weight_progress_chart.dart';
import 'weight_record_form_page.dart';

class WeightHistoryPage extends StatefulWidget {
  const WeightHistoryPage({
    required this.repositories,
    this.initialRange = WeightHistoryRange.thirtyDays,
    super.key,
  });

  final WeightRepositories repositories;
  final WeightHistoryRange initialRange;

  @override
  State<WeightHistoryPage> createState() => _WeightHistoryPageState();
}

class _WeightHistoryPageState extends State<WeightHistoryPage> {
  late WeightHistoryRange _range = widget.initialRange;
  List<WeightRecord> _records = const [];
  PersonalProfile? _profile;
  WeightGoal? _goal;
  bool _goalUnavailable = false;
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = false;
  bool _safetyLimitReached = false;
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

  (DateTime, DateTime) get _bounds => _range.bounds();

  Future<void> _load() async {
    final token = ++_request;
    final owner = widget.repositories.currentUserId;
    final (from, through) = _bounds;
    if (_ownerWasBound && _loadedOwner != owner) {
      _records = const [];
      _goal = null;
      _profile = null;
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
    final values = await Future.wait<Object>([
      widget.repositories.records.listHistory(
        from: from,
        through: through,
        limit: weightHistoryPageSize,
      ),
      widget.repositories.goals.getCurrent(),
      _loadProfile(),
    ]);
    if (!mounted || token != _request) return;
    if (widget.repositories.currentUserId != owner) {
      setState(() {
        _loading = false;
        _records = const [];
        _goal = null;
        _profile = null;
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
      _profileError = profileResult.$2;
    });
    await _loadRemaining(token);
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
    } on Exception {
      return (null, 'Profile details could not be loaded.');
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
    final result = await widget.repositories.records.listHistory(
      from: from,
      through: through,
      beforeDate: _beforeDate,
      beforeId: _beforeId,
      limit: weightHistoryPageSize,
    );
    if (!mounted || token != _request) return false;
    if (widget.repositories.currentUserId != _loadedOwner) {
      setState(() {
        _records = const [];
        _goal = null;
        _profile = null;
        _loadingMore = false;
        _hasMore = false;
        _loadError = 'Your account changed while weight history was loading.';
        _loadedOwner = null;
      });
      return false;
    }
    if (result is WeightFailure<List<WeightRecord>>) {
      setState(() {
        _loadingMore = false;
        _pageError = _failureMessage(result.kind, 'older measurements');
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
        ),
      ),
    );
    if (saved == true && mounted) {
      await _load();
      if (mounted) {
        _showMessage(
          record == null ? 'Measurement saved.' : 'Measurement updated.',
        );
      }
    }
  }

  Future<void> _openGoalForm() async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => WeightGoalFormPage(
          repository: widget.repositories.goals,
          goal: _goal,
        ),
      ),
    );
    if (saved == true && mounted) {
      await _load();
      if (mounted) _showMessage('Weight target saved.');
    }
  }

  Future<void> _deleteRecord(WeightRecord record) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete measurement?'),
        content: Text(
          'Delete ${record.weightKg.toStringAsFixed(2)} kg recorded on ${_date(record.measuredOn)}?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: Key('history_confirm_delete_${record.id}'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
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
    await _load();
    if (mounted) _showMessage('Measurement deleted.');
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
          child: ListView(
            key: const Key('weight_history_scroll'),
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(AppSpacing.lg),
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
                const Center(child: CircularProgressIndicator())
              else if (_loadError != null)
                AppCard(
                  child: Column(
                    children: [
                      Text(_loadError!),
                      TextButton(onPressed: _load, child: const Text('Retry')),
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
                Row(
                  children: [
                    const Expanded(
                      child: SectionHeader(
                        title: 'Measurements',
                        subtitle: 'Newest first · kilograms. Expand a measurement to review details and actions.',
                      ),
                    ),
                    IconButton(
                      tooltip: 'Refresh weight history',
                      onPressed: _load,
                      icon: const Icon(Icons.refresh),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                if (visible.isEmpty)
                  AppCard(
                    child: Column(
                      children: [
                        const Text('No measurements in this period.'),
                        TextButton(
                          key: const Key('weight_history_empty_add'),
                          onPressed: () => _openRecordForm(),
                          child: const Text('Log a measurement'),
                        ),
                      ],
                    ),
                  )
                else
                  for (var index = 0; index < visible.length; index++)
                    _recordCard(context, visible[index], index),
                if (_loadingMore)
                  const Padding(
                    padding: EdgeInsets.all(AppSpacing.md),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                if (_pageError != null)
                  AppCard(
                    child: Column(
                      children: [
                        Text(_pageError!, key: const Key('weight_page_error')),
                        TextButton(
                          onPressed: _retryRemaining,
                          child: const Text('Retry loading history'),
                        ),
                      ],
                    ),
                  ),
                if (_safetyLimitReached)
                  const Text(
                    'More history exists beyond the 3,000-record safety limit. These metrics are partial; use a shorter range to see complete period metrics.',
                    key: Key('weight_history_safety_limit'),
                  ),
                if (_visibleCount < _records.length)
                  OutlinedButton.icon(
                    key: const Key('weight_history_show_more'),
                    onPressed: () => setState(
                      () => _visibleCount =
                          (_visibleCount + weightHistoryPageSize).clamp(
                            0,
                            _records.length,
                          ),
                    ),
                    icon: const Icon(Icons.expand_more),
                    label: Text(
                      'Show older measurements (${_records.length - _visibleCount} loaded)',
                    ),
                  )
                else if (_hasMore && _pageError == null && !_safetyLimitReached)
                  OutlinedButton.icon(
                    key: const Key('weight_history_load_more'),
                    onPressed: _loadingMore
                        ? null
                        : () async {
                            final token = _request;
                            final succeeded = await _loadNextPage(token);
                            if (succeeded && mounted) {
                              setState(
                                () => _visibleCount += weightHistoryPageSize,
                              );
                              await _loadRemaining(token);
                            }
                          },
                    icon: const Icon(Icons.expand_more),
                    label: const Text('Load more measurements'),
                  ),
              ],
            ],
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
    if (analytics.measurementCount == 0) {
      return AppCard(
        child: Text('No weight measurements for ${_range.label}.'),
      );
    }
    final change = analytics.changeKg!;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            title: 'Period summary',
            subtitle:
                '${_range.label} · actual saved measurements only · no missing dates are filled in',
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.md,
            runSpacing: AppSpacing.sm,
            children: [
              Text(
                'First saved: ${analytics.startingWeightKg!.toStringAsFixed(2)} kg',
              ),
              Text(
                'Latest in period: ${analytics.latestWeightKg!.toStringAsFixed(2)} kg',
              ),
              Text(
                'Change in period: ${change > 0 ? '+' : ''}${change.toStringAsFixed(2)} kg',
              ),
              if (analytics.changePercent case final percent?)
                Text(
                  'Change in period: ${percent > 0 ? '+' : ''}${percent.toStringAsFixed(1)}%',
                ),
              Text(
                'Lowest: ${analytics.lowestWeightKg!.toStringAsFixed(2)} kg',
              ),
              Text(
                'Highest: ${analytics.highestWeightKg!.toStringAsFixed(2)} kg',
              ),
              Text(
                'Average: ${analytics.averageWeightKg!.toStringAsFixed(2)} kg',
              ),
              Text('${analytics.measurementCount} measurements'),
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
    final latest = _records.firstOrNull;
    final progress = WeightGoalProgress.calculate(
      goal: _goal,
      analytics: analytics,
      latestWeightKg: latest?.weightKg,
    );
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionHeader(
            title: 'Chosen weight target',
            subtitle: 'Set and managed by you',
          ),
          const SizedBox(height: AppSpacing.sm),
          if (_goalUnavailable)
            const Text('Weight target is unavailable. Retry to check it.')
          else if (_goal == null)
            const Text('Not set')
          else if (progress == null)
            Text(
              'Target: ${_goal!.targetWeightKg.toStringAsFixed(2)} kg · Latest measurement unavailable for this period.',
            )
          else ...[
            Text(
              'Latest ${progress.latestWeightKg.toStringAsFixed(2)} kg · Target ${progress.targetWeightKg.toStringAsFixed(2)} kg',
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              progress.isComplete
                  ? 'Target reached'
                  : '${progress.differenceKg.abs().toStringAsFixed(2)} kg ${progress.differenceKg > 0 ? 'above' : 'below'} the target',
            ),
            if (progress.isComplete)
              const Text(
                'This is the current target status, not a permanent or medical outcome.',
              ),
            if (progress.fraction != null && !progress.isComplete) ...[
              const SizedBox(height: AppSpacing.sm),
              LinearProgressIndicator(value: progress.fraction),
              Text('Progress from the first saved measurement in this period.'),
            ],
          ],
          if (_goalUnavailable)
            TextButton(
              onPressed: _load,
              child: const Text('Retry target load'),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: _goalUnavailable ? null : _openGoalForm,
              child: Text(
                _goal == null ? 'Set a weight target' : 'Edit target',
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _chartCard(
    BuildContext context,
    List<WeightRecord> records,
  ) => AppCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: 'Weight trend',
          subtitle:
              '${_range.label} · saved weights (kg) by date · labeled focused scale',
        ),
        const SizedBox(height: AppSpacing.md),
        WeightProgressChart(records: records),
      ],
    ),
  );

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
    return AppCard(
      child: ExpansionTile(
        key: Key('weight_history_record_${record.id}'),
        tilePadding: EdgeInsets.zero,
        title: Text('${record.weightKg.toStringAsFixed(2)} kg'),
        subtitle: Text(
          '${_date(record.measuredOn)}${change == null ? '' : ' · ${change > 0 ? '+' : ''}${change.toStringAsFixed(2)} kg change vs previous saved measurement'}',
        ),
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Text('Recorded ${_date(record.measuredOn)}'),
          ),
          if (_profileError != null)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs),
              child: Text(_profileError!),
            )
          else if (bmi is BmiAvailable) ...[
            const SizedBox(height: AppSpacing.xs),
            Text('Estimated BMI: ${bmi.value.toStringAsFixed(1)}'),
            if (category != null)
              Text(adultBmiCategoryLabel(category))
            else
              Text(
                age == BmiAgeEligibility.under18
                    ? 'Adult BMI categories are not shown for people under 18.'
                    : 'Adult BMI category unavailable without a confirmed adult date of birth.',
              ),
            const Text(
              'Historical BMI uses your currently saved Profile height.',
            ),
          ] else
            const Text('BMI unavailable: add a valid height in Profile.'),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            children: [
              OutlinedButton.icon(
                key: Key('weight_history_edit_${record.id}'),
                onPressed: () => _openRecordForm(record: record),
                icon: const Icon(Icons.edit_outlined),
                label: const Text('Edit'),
              ),
              OutlinedButton.icon(
                key: Key('weight_history_delete_${record.id}'),
                onPressed: () => _deleteRecord(record),
                icon: const Icon(Icons.delete_outline),
                label: const Text('Delete'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
