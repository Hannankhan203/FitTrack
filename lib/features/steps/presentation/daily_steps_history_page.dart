import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../domain/daily_step_record.dart';
import '../domain/daily_steps_repository.dart';
import '../domain/daily_steps_values.dart';
import 'step_formatters.dart';
import 'step_record_details_page.dart';

enum StepHistoryRange { sevenDays, thirtyDays, ninetyDays, allHistory, custom }

enum _StepSourceFilter { all, manual }

class DailyStepsHistoryPage extends StatefulWidget {
  const DailyStepsHistoryPage({
    required this.repository,
    this.initialDate,
    super.key,
  });

  final DailyStepsRepository repository;
  final DateTime? initialDate;

  @override
  State<DailyStepsHistoryPage> createState() => _DailyStepsHistoryPageState();
}

class _DailyStepsHistoryPageState extends State<DailyStepsHistoryPage> {
  static const _pageSize = 30;

  late StepHistoryRange _range;
  late DateTime _from;
  late DateTime _through;
  _StepSourceFilter _source = _StepSourceFilter.all;
  final List<DailyStepRecord> _records = [];
  DateTime? _beforeDate;
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  String? _error;
  int _request = 0;

  DateTime get _today {
    final now = DateTime.now();
    return DateTime.utc(now.year, now.month, now.day);
  }

  @override
  void initState() {
    super.initState();
    final initialDate = widget.initialDate;
    if (initialDate == null) {
      _range = StepHistoryRange.thirtyDays;
      _through = _today;
      _from = _through.subtract(const Duration(days: 29));
    } else {
      final date = DateTime.utc(
        initialDate.year,
        initialDate.month,
        initialDate.day,
      );
      _range = StepHistoryRange.custom;
      _from = date;
      _through = date;
    }
    _loadFirstPage();
  }

  (DateTime, DateTime) _boundsFor(StepHistoryRange range) {
    final through = _today;
    final from = switch (range) {
      StepHistoryRange.sevenDays => through.subtract(const Duration(days: 6)),
      StepHistoryRange.thirtyDays => through.subtract(const Duration(days: 29)),
      StepHistoryRange.ninetyDays => through.subtract(const Duration(days: 89)),
      StepHistoryRange.allHistory => earliestStepsCalendarDate,
      StepHistoryRange.custom => _from,
    };
    return (from, range == StepHistoryRange.custom ? _through : through);
  }

  Future<void> _selectRange(StepHistoryRange range) async {
    if (range == StepHistoryRange.custom) {
      final pickerStart = _from.year < 1900
          ? _today.subtract(const Duration(days: 29))
          : _from;
      final picked = await showDateRangePicker(
        context: context,
        firstDate: DateTime(1900),
        lastDate: DateTime.now(),
        initialDateRange: DateTimeRange(
          start: DateTime(pickerStart.year, pickerStart.month, pickerStart.day),
          end: DateTime(_through.year, _through.month, _through.day),
        ),
        helpText: 'Choose an inclusive step history range',
      );
      if (picked == null || !mounted) return;
      final start = DateTime.utc(
        picked.start.year,
        picked.start.month,
        picked.start.day,
      );
      final end = DateTime.utc(
        picked.end.year,
        picked.end.month,
        picked.end.day,
      );
      if (start.isAfter(end)) return;
      setState(() {
        _range = StepHistoryRange.custom;
        _from = start;
        _through = end;
      });
    } else {
      final bounds = _boundsFor(range);
      setState(() {
        _range = range;
        _from = bounds.$1;
        _through = bounds.$2;
      });
    }
    await _loadFirstPage();
  }

  Future<void> _loadFirstPage() async {
    final request = ++_request;
    final (from, through) = _boundsFor(_range);
    setState(() {
      _loading = true;
      _loadingMore = false;
      _error = null;
      _records.clear();
      _beforeDate = null;
      _hasMore = true;
    });
    final result = await widget.repository.list(
      from: from,
      through: through,
      limit: _pageSize,
    );
    if (!mounted || request != _request) return;
    switch (result) {
      case DailyStepsSuccess<List<DailyStepRecord>>(:final value):
        setState(() {
          _records.addAll(value);
          _beforeDate = value.isEmpty ? null : value.last.calendarDate;
          _hasMore = value.length == _pageSize;
          _loading = false;
        });
      case DailyStepsFailure<List<DailyStepRecord>>(:final kind):
        setState(() {
          _loading = false;
          _error = _failureMessage(kind);
        });
    }
  }

  Future<void> _loadMore() async {
    if (_loading || _loadingMore || !_hasMore || _beforeDate == null) return;
    final request = _request;
    final cursor = _beforeDate!;
    final (from, through) = _boundsFor(_range);
    setState(() {
      _loadingMore = true;
      _error = null;
    });
    final result = await widget.repository.list(
      from: from,
      through: through,
      beforeDate: cursor,
      limit: _pageSize,
    );
    if (!mounted || request != _request) return;
    switch (result) {
      case DailyStepsSuccess<List<DailyStepRecord>>(:final value):
        final invalidCursor =
            value.isNotEmpty && !value.first.calendarDate.isBefore(cursor);
        if (invalidCursor) {
          setState(() {
            _loadingMore = false;
            _hasMore = false;
            _error = 'History could not be continued safely. Refresh to retry.';
          });
          return;
        }
        setState(() {
          final seen = _records.map((record) => record.id).toSet();
          _records.addAll(value.where((record) => seen.add(record.id)));
          _beforeDate = value.isEmpty ? null : value.last.calendarDate;
          _hasMore = value.length == _pageSize;
          _loadingMore = false;
        });
      case DailyStepsFailure<List<DailyStepRecord>>(:final kind):
        setState(() {
          _loadingMore = false;
          _error = _failureMessage(kind);
        });
    }
  }

  Future<void> _openRecord(DailyStepRecord record) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => StepRecordDetailsPage(
          repository: widget.repository,
          record: record,
        ),
      ),
    );
    if (mounted && changed == true) await _loadFirstPage();
  }

  List<DailyStepRecord> get _visibleRecords => switch (_source) {
    _StepSourceFilter.all => _records,
    _StepSourceFilter.manual =>
      _records
          .where((record) => record.source == StepRecordingSource.manual)
          .toList(growable: false),
  };

  String _failureMessage(DailyStepsFailureKind kind) => switch (kind) {
    DailyStepsFailureKind.unauthenticated =>
      'Sign in again to view step history.',
    DailyStepsFailureKind.permissionDenied ||
    DailyStepsFailureKind.ownershipMismatch =>
      'Step history is unavailable for the current account.',
    DailyStepsFailureKind.notFound =>
      'A saved step record is no longer available.',
    DailyStepsFailureKind.invalidData =>
      'Saved step history could not be read.',
    DailyStepsFailureKind.conflict =>
      'Step history changed. Refresh and try again.',
    DailyStepsFailureKind.unavailable || DailyStepsFailureKind.unexpected =>
      'Step history is temporarily unavailable. Please retry.',
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final localizations = MaterialLocalizations.of(context);
    final (from, through) = _boundsFor(_range);
    final visible = _visibleRecords;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Step history'),
        actions: [
          IconButton(
            key: const Key('refresh_step_history'),
            tooltip: 'Refresh step history',
            onPressed: _loading ? null : _loadFirstPage,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _loadFirstPage,
          child: ListView(
            key: const Key('step_history_list'),
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(AppSpacing.lg),
            children: [
              Text('Date range', style: theme.textTheme.titleMedium),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _rangeChip(StepHistoryRange.sevenDays, '7 days'),
                  _rangeChip(StepHistoryRange.thirtyDays, '30 days'),
                  _rangeChip(StepHistoryRange.ninetyDays, '90 days'),
                  _rangeChip(StepHistoryRange.allHistory, 'All history'),
                  ActionChip(
                    key: const Key('step_history_range_custom'),
                    label: const Text('Custom dates'),
                    avatar: const Icon(Icons.date_range_outlined),
                    onPressed: () => _selectRange(StepHistoryRange.custom),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                '${localizations.formatMediumDate(DateTime(from.year, from.month, from.day))} – '
                '${localizations.formatMediumDate(DateTime(through.year, through.month, through.day))}',
                key: const Key('step_history_selected_dates'),
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: AppSpacing.md),
              DropdownButtonFormField<_StepSourceFilter>(
                key: const Key('step_history_source_filter'),
                initialValue: _source,
                decoration: const InputDecoration(
                  labelText: 'Recording source',
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(
                    value: _StepSourceFilter.all,
                    child: Text('All sources'),
                  ),
                  DropdownMenuItem(
                    value: _StepSourceFilter.manual,
                    child: Text('Manual'),
                  ),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _source = value);
                },
              ),
              const SizedBox(height: AppSpacing.md),
              if (_loading)
                const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: CircularProgressIndicator(
                      key: Key('step_history_loading'),
                    ),
                  ),
                )
              else if (_error != null && _records.isEmpty)
                _HistoryError(message: _error!, onRetry: _loadFirstPage)
              else if (_records.isEmpty)
                const _HistoryEmpty()
              else if (visible.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Text('No saved records match this source filter.'),
                )
              else ...[
                for (final record in visible)
                  Card(
                    child: ListTile(
                      key: Key('step_history_record_${record.id}'),
                      leading: CircleAvatar(
                        child: Icon(
                          record.stepCount == 0
                              ? Icons.do_not_step_outlined
                              : Icons.directions_walk_outlined,
                        ),
                      ),
                      title: Text(
                        localizations.formatMediumDate(
                          DateTime(
                            record.calendarDate.year,
                            record.calendarDate.month,
                            record.calendarDate.day,
                          ),
                        ),
                      ),
                      subtitle: Text(_sourceLabel(record.source)),
                      trailing: Text(
                        '${formatStepCount(record.stepCount)} steps',
                        key: Key('step_history_count_${record.id}'),
                      ),
                      onTap: () => _openRecord(record),
                    ),
                  ),
                if (_error != null) ...[
                  const SizedBox(height: AppSpacing.sm),
                  _HistoryError(message: _error!, onRetry: _loadMore),
                ],
              ],
              if (!_loading && _records.isNotEmpty && _hasMore)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.md),
                  child: OutlinedButton.icon(
                    key: const Key('step_history_load_more'),
                    onPressed: _loadingMore ? null : _loadMore,
                    icon: _loadingMore
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.expand_more),
                    label: Text(_loadingMore ? 'Loading…' : 'Load more'),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _rangeChip(StepHistoryRange value, String label) => ChoiceChip(
    key: Key('step_history_range_${value.name}'),
    label: Text(label),
    selected: _range == value,
    onSelected: (_) => _selectRange(value),
  );
}

class _HistoryEmpty extends StatelessWidget {
  const _HistoryEmpty();
  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.symmetric(vertical: 36),
    child: Column(
      children: [
        Icon(Icons.directions_walk_outlined, size: 40),
        SizedBox(height: AppSpacing.sm),
        Text('No step records in this date range.'),
      ],
    ),
  );
}

class _HistoryError extends StatelessWidget {
  const _HistoryError({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        children: [
          Text(message, key: const Key('step_history_error')),
          TextButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh),
            label: const Text('Retry'),
          ),
        ],
      ),
    ),
  );
}

String _sourceLabel(StepRecordingSource source) => switch (source) {
  StepRecordingSource.manual => 'Manual entry',
  StepRecordingSource.device => 'Device recorded',
  StepRecordingSource.healthIntegration => 'Health integration',
};
