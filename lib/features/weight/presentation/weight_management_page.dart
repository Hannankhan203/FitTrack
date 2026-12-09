import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/section_header.dart';
import '../domain/weight_goal.dart';
import '../domain/weight_record.dart';
import '../domain/weight_repository.dart';
import 'weight_goal_form_page.dart';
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
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = false;
  String? _loadError;
  String? _goalError;
  String? _historyError;
  int _request = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _repositories ??=
        widget.repositories ?? WeightRepositoryScope.maybeOf(context);
    if (_request == 0) _load();
  }

  Future<void> _load() async {
    final token = ++_request;
    final repositories = _repositories;
    if (repositories == null) {
      setState(() {
        _loading = false;
        _loadError = 'Weight management is unavailable for this session.';
      });
      return;
    }
    setState(() {
      _loading = true;
      _loadError = null;
      _goalError = null;
      _historyError = null;
    });
    final values = await Future.wait<Object>([
      repositories.records.listHistory(limit: _weightPageSize),
      repositories.goals.getCurrent(),
    ]);
    if (!mounted || token != _request) return;
    final history = values[0] as WeightResult<List<WeightRecord>>;
    final goal = values[1] as WeightResult<WeightGoal?>;
    if (history is WeightFailure<List<WeightRecord>>) {
      setState(() {
        _loading = false;
        _loadError = _message(history.kind, subject: 'weight history');
      });
      return;
    }
    final records = (history as WeightSuccess<List<WeightRecord>>).value;
    setState(() {
      _records = List.unmodifiable(records);
      _hasMore = records.length == _weightPageSize;
      _goal = goal is WeightSuccess<WeightGoal?> ? goal.value : null;
      _goalError = goal is WeightFailure<WeightGoal?>
          ? _message(goal.kind, subject: 'weight goal')
          : null;
      _loading = false;
    });
  }

  Future<void> _loadMore() async {
    final repositories = _repositories;
    if (repositories == null || _loadingMore || !_hasMore || _records.isEmpty) {
      return;
    }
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
    if (!mounted) return;
    setState(() => _loadingMore = false);
    if (result is WeightFailure<List<WeightRecord>>) {
      setState(() => _historyError = _message(result.kind, subject: 'history'));
      return;
    }
    final page = (result as WeightSuccess<List<WeightRecord>>).value;
    setState(() {
      _records = List.unmodifiable([..._records, ...page]);
      _hasMore = page.length == _weightPageSize;
    });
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
