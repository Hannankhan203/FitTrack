import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/section_header.dart';
import '../../profile/domain/personal_profile.dart';
import '../../profile/domain/profile_data_repositories.dart';
import '../../profile/domain/profile_data_result.dart';
import '../../profile/presentation/profile_page.dart';
import '../../profile/presentation/profile_repository_scope.dart';
import '../domain/bmi_calculator.dart';
import '../domain/bmi_interpretation.dart';
import '../domain/weight_goal.dart';
import '../domain/weight_history_analytics.dart';
import '../domain/weight_record.dart';
import '../domain/weight_repository.dart';
import 'weight_goal_form_page.dart';
import 'bmi_range_indicator.dart';
import 'weight_history_page.dart';
import 'weight_record_form_page.dart';
import 'weight_repository_scope.dart';

const _weightPageSize = 5;

class WeightManagementPage extends StatefulWidget {
  const WeightManagementPage({this.repositories, super.key});

  final WeightRepositories? repositories;

  @override
  State<WeightManagementPage> createState() => _WeightManagementPageState();
}

class _WeightManagementPageState extends State<WeightManagementPage> {
  WeightRepositories? _repositories;
  List<WeightRecord> _records = const [];
  WeightGoal? _goal;
  PersonalProfile? _personalProfile;
  ProfileDataRepositories? _profileRepositories;
  bool _loading = true;
  bool _profileLoading = true;
  bool _loadingMore = false;
  bool _hasMore = false;
  String? _loadError;
  String? _goalError;
  String? _historyError;
  String? _profileError;
  String? _loadedOwner;
  bool _ownerWasBound = false;
  int _request = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final repositories =
        widget.repositories ?? WeightRepositoryScope.maybeOf(context);
    final profileRepositories = ProfileRepositoryScope.maybeOf(context);
    final dependenciesChanged =
        !identical(_repositories, repositories) ||
        !identical(_profileRepositories, profileRepositories);
    _repositories = repositories;
    _profileRepositories = profileRepositories;
    if (_request == 0 || dependenciesChanged) _load();
  }

  Future<void> _load() async {
    final token = ++_request;
    final repositories = _repositories;
    final owner = repositories?.currentUserId;
    final profileRepositories =
        ProfileRepositoryScope.maybeOf(context) ?? _profileRepositories;
    _profileRepositories = profileRepositories;
    if (_ownerWasBound && _loadedOwner != owner) {
      _records = const [];
      _goal = null;
      _personalProfile = null;
      _profileError = null;
      _goalError = null;
      _historyError = null;
    }
    _ownerWasBound = true;
    _loadedOwner = owner;
    if (repositories == null) {
      setState(() {
        _loading = false;
        _records = const [];
        _goal = null;
        _personalProfile = null;
        _loadError = 'Weight management is unavailable for this session.';
      });
      return;
    }
    setState(() {
      _loading = true;
      _loadError = null;
      _goalError = null;
      _historyError = null;
      _profileLoading = true;
      _profileError = null;
    });
    final values = await Future.wait<Object>([
      repositories.records.listHistory(limit: _weightPageSize),
      repositories.goals.getCurrent(),
      _readPersonalProfile(profileRepositories),
    ]);
    if (!mounted || token != _request) return;
    if (repositories.currentUserId != owner) {
      setState(() {
        _loading = false;
        _records = const [];
        _goal = null;
        _personalProfile = null;
        _loadError = 'Your account changed while weight data was loading.';
        _goalError = null;
        _historyError = null;
        _profileError = null;
        _profileLoading = false;
        _loadedOwner = null;
      });
      return;
    }
    final history = values[0] as WeightResult<List<WeightRecord>>;
    final goal = values[1] as WeightResult<WeightGoal?>;
    final personalProfile = values[2] as (PersonalProfile?, String?);
    final historyRows = history is WeightSuccess<List<WeightRecord>>
        ? history.value
        : const <WeightRecord>[];
    final goalRow = goal is WeightSuccess<WeightGoal?> ? goal.value : null;
    final ownershipMismatch =
        owner != null &&
        (historyRows.any((record) => record.ownerUserId != owner) ||
            (goalRow != null && goalRow.ownerUserId != owner));
    if (ownershipMismatch) {
      setState(() {
        _loading = false;
        _records = const [];
        _goal = null;
        _personalProfile = null;
        _loadError = 'Weight data is unavailable for this account.';
        _goalError = null;
        _historyError = null;
        _profileError = null;
        _profileLoading = false;
        _loadedOwner = null;
      });
      return;
    }
    setState(() {
      _personalProfile = personalProfile.$1;
      _profileError = personalProfile.$2;
      _profileLoading = false;
    });
    if (history is WeightFailure<List<WeightRecord>>) {
      setState(() {
        _loading = false;
        _loadError = _message(history.kind, subject: 'weight history');
      });
      return;
    }
    final records = historyRows;
    setState(() {
      _records = List.unmodifiable(records);
      _hasMore = records.length == _weightPageSize;
      _goal = goalRow;
      _goalError = goal is WeightFailure<WeightGoal?>
          ? _message(goal.kind, subject: 'weight goal')
          : null;
      _loading = false;
    });
  }

  Future<(PersonalProfile?, String?)> _readPersonalProfile(
    ProfileDataRepositories? repositories,
  ) async {
    final profileRepository = repositories?.profile;
    if (profileRepository == null) {
      return (null, 'Profile details are unavailable for BMI calculation.');
    }
    final owner = profileRepository.currentUserId;
    if (owner == null) {
      return (null, 'Sign in again to load your profile height.');
    }
    try {
      final result = await profileRepository.loadCurrentProfile();
      if (profileRepository.currentUserId != owner) {
        return (
          null,
          'Your account changed while profile details were loading.',
        );
      }
      if (result is ProfileDataFailure<PersonalProfile?>) {
        return (null, _profileFailureMessage(result.kind));
      }
      final profile = (result as ProfileDataSuccess<PersonalProfile?>).value;
      if (profile != null && profile.userId != owner) {
        return (null, 'Profile details do not match the signed-in account.');
      }
      return (profile, null);
    } on Exception {
      return (
        null,
        'Profile details could not be loaded. Retry or open Profile.',
      );
    }
  }

  String _profileFailureMessage(ProfileFailureKind kind) => switch (kind) {
    ProfileFailureKind.unauthenticated =>
      'Sign in again to load your profile height.',
    ProfileFailureKind.ownershipMismatch ||
    ProfileFailureKind.permissionDenied =>
      'Profile details are unavailable for this account.',
    ProfileFailureKind.unavailable || ProfileFailureKind.unexpected =>
      'Profile details could not be loaded. Retry or open Profile.',
    ProfileFailureKind.invalidData =>
      'Saved profile details are invalid. Review them in Profile.',
    ProfileFailureKind.conflict =>
      'Profile details changed while loading. Retry to refresh them.',
  };

  Future<void> _loadMore() async {
    final repositories = _repositories;
    if (repositories == null || _loadingMore || !_hasMore || _records.isEmpty) {
      return;
    }
    final token = _request;
    final owner = repositories.currentUserId;
    final last = _records.last;
    setState(() {
      _loadingMore = true;
      _historyError = null;
    });
    final result = await repositories.records.listHistory(
      beforeDate: last.measuredOn,
      beforeId: last.id,
      limit: _weightPageSize,
    );
    if (!mounted || token != _request) return;
    if (repositories.currentUserId != owner) {
      setState(() {
        _loadingMore = false;
        _records = const [];
        _goal = null;
        _personalProfile = null;
        _hasMore = false;
        _loadError = 'Your account changed while weight history was loading.';
        _loadedOwner = null;
      });
      return;
    }
    setState(() => _loadingMore = false);
    if (result is WeightFailure<List<WeightRecord>>) {
      setState(() => _historyError = _message(result.kind, subject: 'history'));
      return;
    }
    final page = (result as WeightSuccess<List<WeightRecord>>).value;
    if (owner != null && page.any((record) => record.ownerUserId != owner)) {
      setState(() {
        _records = const [];
        _goal = null;
        _personalProfile = null;
        _hasMore = false;
        _loadError = 'Weight data is unavailable for this account.';
        _loadedOwner = null;
      });
      return;
    }
    setState(() {
      _records = _uniqueNewestFirst([..._records, ...page]);
      _hasMore = page.length == _weightPageSize;
    });
  }

  List<WeightRecord> _uniqueNewestFirst(Iterable<WeightRecord> records) {
    final byId = <String, WeightRecord>{};
    for (final record in records) {
      byId.putIfAbsent(record.id, () => record);
    }
    final result = byId.values.toList()
      ..sort((a, b) {
        final date = b.measuredOn.compareTo(a.measuredOn);
        return date != 0 ? date : b.id.compareTo(a.id);
      });
    return List.unmodifiable(result);
  }

  Future<void> _openRecordForm({WeightRecord? record}) async {
    final repositories = _repositories;
    if (repositories == null) return;
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => WeightRecordFormPage(
          repository: repositories.records,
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
    final repositories = _repositories;
    if (repositories == null) return;
    final creating = _goal == null;
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) =>
            WeightGoalFormPage(repository: repositories.goals, goal: _goal),
      ),
    );
    if (saved == true && mounted) {
      await _load();
      if (mounted) {
        _showMessage(creating ? 'Weight goal saved.' : 'Weight goal updated.');
      }
    }
  }

  Future<void> _openWeightHistory() async {
    final repositories = _repositories;
    if (repositories == null) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => WeightHistoryPage(
          repositories: repositories,
          initialRange: WeightHistoryRange.thirtyDays,
        ),
      ),
    );
    if (mounted) await _load();
  }

  Future<void> _openProfileEditor() async {
    if (_profileRepositories == null) return;
    await Navigator.of(
      context,
    ).push<void>(MaterialPageRoute<void>(builder: (_) => const ProfilePage()));
    if (mounted) await _load();
  }

  Future<void> _deleteRecord(WeightRecord record) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete measurement?'),
        content: Text(
          'Delete ${record.weightKg.toStringAsFixed(2)} kg recorded on ${_date(record.measuredOn)}?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('weight_record_confirm_delete'),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final result = await _repositories!.records.delete(
      record.id,
      expectedUpdatedAt: record.updatedAt,
    );
    if (!mounted) return;
    if (result is WeightFailure<void>) {
      _showMessage(_message(result.kind, subject: 'measurement'));
      if (result.kind == WeightFailureKind.conflict) await _load();
      return;
    }
    await _load();
    if (mounted) _showMessage('Measurement deleted.');
  }

  String _message(
    WeightFailureKind kind, {
    required String subject,
  }) => switch (kind) {
    WeightFailureKind.unauthenticated => 'Sign in again to access $subject.',
    WeightFailureKind.ownershipMismatch || WeightFailureKind.permissionDenied =>
      '$subject is unavailable for this account.',
    WeightFailureKind.notFound =>
      'The $subject no longer exists. Refresh to continue.',
    WeightFailureKind.invalidData => 'Saved $subject data could not be read.',
    WeightFailureKind.conflict =>
      'The $subject changed elsewhere. Refresh and try again.',
    WeightFailureKind.unavailable || WeightFailureKind.unexpected =>
      '$subject is temporarily unavailable. Please retry.',
  };

  String _date(DateTime value) =>
      MaterialLocalizations.of(context).formatMediumDate(value);

  void _showMessage(String message) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));

  String _targetStatus(WeightRecord latest, WeightGoal goal) {
    final difference = latest.weightKg - goal.targetWeightKg;
    if (difference.abs() < 0.005) return 'At your target';
    final amount = difference.abs().toStringAsFixed(2);
    return difference > 0
        ? '$amount kg above your target'
        : '$amount kg below your target';
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Weight Management')),
    body: SafeArea(
      child: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          key: const Key('weight_management_scroll'),
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(AppSpacing.lg),
          children: [
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: AppSpacing.xxl),
                child: Center(
                  child: CircularProgressIndicator(key: Key('weight_loading')),
                ),
              )
            else if (_loadError != null)
              _ErrorCard(message: _loadError!, onRetry: _load)
            else ...[
              _overviewCard(context),
              const SizedBox(height: AppSpacing.md),
              _bmiCard(context),
              const SizedBox(height: AppSpacing.md),
              _goalCard(context),
              const SizedBox(height: AppSpacing.lg),
              _historySection(context),
            ],
          ],
        ),
      ),
    ),
  );

  Widget _overviewCard(BuildContext context) {
    final latest = _records.firstOrNull;
    final theme = Theme.of(context);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.monitor_weight_outlined,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: AppSpacing.sm),
              const Expanded(
                child: SectionHeader(
                  title: 'Latest measurement',
                  subtitle: 'Your weight history is private to your account.',
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          if (latest == null) ...[
            Text('No weight recorded', style: theme.textTheme.titleLarge),
            const SizedBox(height: AppSpacing.xs),
            const Text('Log a measurement to start your weight history.'),
          ] else ...[
            Text(
              '${latest.weightKg.toStringAsFixed(2)} kg',
              key: const Key('weight_latest_value'),
              style: theme.textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: theme.colorScheme.primary,
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text('Measured ${_date(latest.measuredOn)}'),
            if (_goal != null) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                _targetStatus(latest, _goal!),
                key: const Key('weight_target_difference'),
              ),
            ],
          ],
          const SizedBox(height: AppSpacing.md),
          FilledButton.icon(
            key: const Key('weight_log_measurement'),
            onPressed: _repositories == null ? null : _openRecordForm,
            icon: const Icon(Icons.add),
            label: const Text('Log a measurement'),
          ),
        ],
      ),
    );
  }

  Widget _bmiCard(BuildContext context) {
    final theme = Theme.of(context);
    final latest = _records.firstOrNull;
    final result = latest == null || _personalProfile?.heightCm == null
        ? null
        : BmiCalculator.forProfile(
            latestWeight: latest,
            profile: _personalProfile,
          );
    final available = result is BmiAvailable ? result : null;
    final eligibility = available == null
        ? null
        : bmiAgeEligibility(_personalProfile?.dateOfBirth);
    final category = eligibility == BmiAgeEligibility.adult
        ? adultBmiCategory(available!.value)
        : null;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.health_and_safety_outlined,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: SectionHeader(
                  title: 'Body mass index (BMI)',
                  subtitle:
                      'Calculated from your latest weight and Profile height.',
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          if (_profileLoading)
            const Row(
              children: [
                SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                SizedBox(width: AppSpacing.sm),
                Text('Loading profile height…'),
              ],
            )
          else if (_profileError != null)
            _bmiUnavailable(context, _profileError!, canOpenProfile: true)
          else if (latest == null)
            _bmiUnavailable(
              context,
              'Record a weight measurement to calculate BMI.',
              canOpenProfile: false,
            )
          else if (_personalProfile == null ||
              _personalProfile!.heightCm == null)
            _bmiUnavailable(
              context,
              'Height is not set in your Profile. Add height to calculate BMI.',
              canOpenProfile: true,
            )
          else if (result is BmiUnavailable)
            _bmiUnavailable(
              context,
              result.reason == BmiUnavailableReason.invalidMeasurement
                  ? 'BMI cannot be calculated because the saved height or weight is outside the supported range.'
                  : 'BMI is unavailable because a required measurement is missing.',
              canOpenProfile:
                  result.reason == BmiUnavailableReason.invalidMeasurement,
            )
          else ...[
            Text(
              available!.value.toStringAsFixed(1),
              key: const Key('weight_bmi_value'),
              semanticsLabel: 'BMI ${available.value.toStringAsFixed(2)}',
              style: theme.textTheme.headlineMedium?.copyWith(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            if (eligibility == BmiAgeEligibility.adult && category != null) ...[
              Text(
                adultBmiCategoryLabel(category),
                key: const Key('weight_bmi_category'),
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: AppSpacing.md),
              BmiRangeIndicator(bmi: available.value),
            ] else
              Text(
                eligibility == BmiAgeEligibility.under18
                    ? 'Adult BMI categories are not shown for people under 18. Age-specific interpretation is needed.'
                    : 'Date of birth is not set in Profile, so adult classification is unavailable.',
                key: const Key('weight_bmi_classification_unavailable'),
              ),
            const SizedBox(height: AppSpacing.md),
            Text(
              'BMI is a general screening measure and does not independently determine a person’s health.',
              style: theme.textTheme.bodySmall,
            ),
            if (eligibility == BmiAgeEligibility.unknown) ...[
              const SizedBox(height: AppSpacing.sm),
              TextButton.icon(
                onPressed: _profileRepositories == null
                    ? null
                    : _openProfileEditor,
                icon: const Icon(Icons.person_outline),
                label: const Text('Update Profile details'),
              ),
            ],
            if (_records.length > 1) ...[
              const Divider(height: AppSpacing.xl),
              Text('Recent BMI estimates', style: theme.textTheme.titleSmall),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Historical estimates use your currently saved Profile height, not a historical height record.',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: AppSpacing.sm),
              for (final record in _records.skip(1).take(3))
                _historicalBmiRow(context, record),
            ],
          ],
        ],
      ),
    );
  }

  Widget _bmiUnavailable(
    BuildContext context,
    String message, {
    required bool canOpenProfile,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(message, key: const Key('weight_bmi_unavailable')),
      if (_profileError != null)
        TextButton(onPressed: _load, child: const Text('Retry BMI data')),
      if (canOpenProfile)
        TextButton.icon(
          onPressed: _profileRepositories == null ? null : _openProfileEditor,
          icon: const Icon(Icons.person_outline),
          label: const Text('Open Profile'),
        ),
    ],
  );

  Widget _historicalBmiRow(BuildContext context, WeightRecord record) {
    final result = BmiCalculator.forProfile(
      latestWeight: record,
      profile: _personalProfile,
    );
    final value = result is BmiAvailable
        ? '${result.value.toStringAsFixed(1)} BMI'
        : 'Unavailable';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(
        children: [
          Expanded(child: Text(_date(record.measuredOn))),
          Text(value, key: Key('historical_bmi_${record.id}')),
        ],
      ),
    );
  }

  Widget _goalCard(BuildContext context) {
    final theme = Theme.of(context);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.flag_outlined, color: theme.colorScheme.secondary),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: SectionHeader(
                  title: 'Weight goal',
                  subtitle: _goalError ?? 'A target you choose for yourself.',
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            _goalError != null
                ? 'Unavailable'
                : _goal == null
                ? 'Not set'
                : '${_goal!.targetWeightKg.toStringAsFixed(2)} kg',
            key: const Key('weight_goal_value'),
            style: theme.textTheme.titleLarge,
          ),
          if (_goal != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Text('Set on ${_date(_goal!.goalCreatedOn)}'),
          ],
          const SizedBox(height: AppSpacing.md),
          OutlinedButton.icon(
            key: const Key('weight_manage_goal'),
            onPressed: _repositories == null || _goalError != null
                ? null
                : _openGoalForm,
            icon: const Icon(Icons.edit_outlined),
            label: Text(_goal == null ? 'Set weight goal' : 'Edit weight goal'),
          ),
          if (_goalError != null)
            TextButton(onPressed: _load, child: const Text('Retry goal load')),
        ],
      ),
    );
  }

  Widget _historySection(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          const Expanded(
            child: SectionHeader(
              title: 'Recent measurements',
              subtitle: 'Newest first · loaded in small pages',
            ),
          ),
          IconButton(
            tooltip: 'Refresh measurements',
            onPressed: _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          key: const Key('weight_open_full_history'),
          onPressed: _openWeightHistory,
          icon: const Icon(Icons.history),
          label: const Text('View full weight history'),
        ),
      ),
      const SizedBox(height: AppSpacing.sm),
      if (_records.isEmpty)
        AppCard(
          child: Column(
            children: [
              const Icon(Icons.monitor_weight_outlined),
              const SizedBox(height: AppSpacing.sm),
              const Text('No measurements yet.'),
              TextButton.icon(
                key: const Key('weight_empty_add'),
                onPressed: _openRecordForm,
                icon: const Icon(Icons.add),
                label: const Text('Add your first measurement'),
              ),
            ],
          ),
        )
      else
        ..._records.map(
          (record) => Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: AppCard(
              child: Row(
                children: [
                  Icon(
                    Icons.scale_outlined,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${record.weightKg.toStringAsFixed(2)} kg',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Text(_date(record.measuredOn)),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip:
                        'Edit measurement from ${_date(record.measuredOn)}',
                    key: Key('weight_edit_${record.id}'),
                    onPressed: () => _openRecordForm(record: record),
                    icon: const Icon(Icons.edit_outlined),
                  ),
                  IconButton(
                    tooltip:
                        'Delete measurement from ${_date(record.measuredOn)}',
                    key: Key('weight_delete_${record.id}'),
                    onPressed: () => _deleteRecord(record),
                    icon: const Icon(Icons.delete_outline),
                  ),
                ],
              ),
            ),
          ),
        ),
      if (_historyError != null) ...[
        Text(_historyError!, key: const Key('weight_history_error')),
        TextButton(
          onPressed: _loadMore,
          child: const Text('Retry loading more'),
        ),
      ],
      if (_loadingMore)
        const Center(
          child: CircularProgressIndicator(key: Key('weight_loading_more')),
        )
      else if (_hasMore)
        OutlinedButton.icon(
          key: const Key('weight_load_more'),
          onPressed: _loadMore,
          icon: const Icon(Icons.expand_more),
          label: const Text('Load more measurements'),
        ),
    ],
  );
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => AppCard(
    child: Column(
      children: [
        const Icon(Icons.cloud_off_outlined),
        const SizedBox(height: AppSpacing.sm),
        Text(
          message,
          textAlign: TextAlign.center,
          key: const Key('weight_load_error'),
        ),
        const SizedBox(height: AppSpacing.sm),
        OutlinedButton(
          key: const Key('weight_retry_load'),
          onPressed: onRetry,
          child: const Text('Retry'),
        ),
      ],
    ),
  );
}
