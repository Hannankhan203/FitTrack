import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../domain/hydration_analytics.dart';
import '../domain/hydration_entry.dart';
import '../domain/hydration_goal.dart';
import '../domain/hydration_repository.dart';
import '../domain/hydration_values.dart';
import 'hydration_page.dart';

/// Bounded, newest-first history browser. A date opens the existing editor.
class HydrationHistoryPage extends StatefulWidget {
  const HydrationHistoryPage({
    required this.repository,
    required this.goalRepository,
    super.key,
  });
  final HydrationEntryRepository? repository;
  final HydrationGoalRepository? goalRepository;

  @override
  State<HydrationHistoryPage> createState() => _HydrationHistoryPageState();
}

class _HydrationHistoryPageState extends State<HydrationHistoryPage> {
  static const _pageSize = 30;
  int _days = 30;
  List<HydrationEntry> _entries = const [];
  DateTime? _beforeDate;
  String? _beforeId;
  bool _loading = false, _hasMore = true;
  String? _error;
  int _request = 0;
  int? _goalMl;
  bool _goalUnavailable = false;

  DateTime get _today {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  DateTime? get _from => _days == 0
      ? null
      : hydrationCalendarDate(_today.subtract(Duration(days: _days - 1)));

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _reload();
    });
  }

  Future<void> _reload() async {
    final token = ++_request;
    setState(() {
      _entries = const [];
      _beforeDate = null;
      _beforeId = null;
      _hasMore = true;
      _error = null;
      _loading = true;
    });
    if (widget.repository == null) {
      setState(() {
        _loading = false;
        _error = 'Hydration history is unavailable for this session.';
      });
      return;
    }
    final goal = await widget.goalRepository?.getCurrent();
    if (!mounted || token != _request) return;
    _goalUnavailable = goal is HydrationFailure<HydrationGoal?>;
    _goalMl = goal is HydrationSuccess<HydrationGoal?>
        ? goal.value?.targetMl
        : null;
    setState(() => _loading = false);
    await _loadMore(token: token);
  }

  Future<void> _loadMore({int? token}) async {
    final repository = widget.repository;
    final current = token ?? _request;
    if (repository == null || _loading || !_hasMore) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    final result = await repository.listHistory(
      from: _from,
      through: hydrationCalendarDate(_today),
      beforeDate: _beforeDate,
      beforeId: _beforeId,
      limit: _pageSize,
    );
    if (!mounted || current != _request) return;
    if (result is HydrationFailure<List<HydrationEntry>>) {
      setState(() {
        _loading = false;
        _error = 'Hydration history could not be loaded. Please retry.';
      });
      return;
    }
    final page = (result as HydrationSuccess<List<HydrationEntry>>).value;
    if (page.isNotEmpty) {
      _beforeDate = page.last.consumedDate;
      _beforeId = page.last.id;
    }
    setState(() {
      _entries = List.unmodifiable([..._entries, ...page]);
      _hasMore = page.length == _pageSize;
      _loading = false;
    });
  }

  Future<void> _openDate(DateTime date) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => HydrationPage(
          entryRepository: widget.repository,
          goalRepository: widget.goalRepository,
          initialDate: date,
        ),
      ),
    );
    if (mounted) _reload();
  }

  @override
  Widget build(BuildContext context) {
    final grouped = <DateTime, List<HydrationEntry>>{};
    for (final entry in _entries) {
      grouped.putIfAbsent(entry.consumedDate, () => []).add(entry);
    }
    final dates = grouped.keys.toList()..sort((a, b) => b.compareTo(a));
    return Scaffold(
      appBar: AppBar(title: const Text('Hydration history')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: SegmentedButton<int>(
              key: const Key('hydration_history_range'),
              segments: const [
                ButtonSegment(value: 7, label: Text('7 days')),
                ButtonSegment(value: 30, label: Text('30 days')),
                ButtonSegment(value: 90, label: Text('90 days')),
                ButtonSegment(value: 0, label: Text('All')),
              ],
              selected: {_days},
              onSelectionChanged: (value) {
                setState(() => _days = value.first);
                _reload();
              },
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _reload,
              child: ListView(
                key: const Key('hydration_history_list'),
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                children: [
                  if (_goalUnavailable)
                    const ListTile(
                      key: Key('hydration_history_goal_unavailable'),
                      leading: Icon(Icons.info_outline),
                      title: Text('Daily goal is unavailable.'),
                    ),
                  if (_error != null)
                    Card(
                      child: ListTile(
                        key: const Key('hydration_history_error'),
                        title: Text(_error!),
                        trailing: TextButton(
                          onPressed: _entries.isEmpty
                              ? _reload
                              : () => _loadMore(),
                          child: const Text('Retry'),
                        ),
                      ),
                    ),
                  if (dates.isEmpty && !_loading && _error == null)
                    const Padding(
                      padding: EdgeInsets.all(32),
                      child: Center(
                        child: Text(
                          'No hydration history for this period.',
                          key: Key('hydration_history_empty'),
                        ),
                      ),
                    ),
                  for (final date in dates)
                    _dayCard(context, date, grouped[date]!),
                  if (_loading)
                    const Padding(
                      padding: EdgeInsets.all(20),
                      child: Center(
                        child: CircularProgressIndicator(
                          key: Key('hydration_history_loading'),
                        ),
                      ),
                    ),
                  if (_hasMore && !_loading && _error == null)
                    Center(
                      child: TextButton.icon(
                        key: const Key('hydration_history_load_more'),
                        onPressed: _loadMore,
                        icon: const Icon(Icons.expand_more),
                        label: const Text('Load more'),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _dayCard(
    BuildContext context,
    DateTime date,
    List<HydrationEntry> entries,
  ) {
    entries.sort((a, b) {
      final time = b.consumedAt.compareTo(a.consumedAt);
      return time != 0 ? time : b.id.compareTo(a.id);
    });
    final total = entries.fold<int>(
      0,
      (sum, e) => addHydrationTotal(sum, e.amountMl),
    );
    final daily = HydrationDailyAnalytics(
      date: date,
      totalMl: total,
      entryCount: entries.length,
      goalMl: _goalMl,
    );
    return Card(
      child: Column(
        children: [
          ListTile(
            key: Key('hydration_history_day_${formatHydrationDate(date)}'),
            title: Text(
              MaterialLocalizations.of(context)
                  .formatMediumDate(DateTime(date.year, date.month, date.day)),
            ),
            subtitle: Text(
              '$total ml · ${entries.length} ${entries.length == 1 ? 'entry' : 'entries'}${daily.goalMl == null ? '' : ' · ${daily.goalAchieved! ? 'Goal achieved' : '${daily.remainingMl} ml remaining'}'}',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _openDate(date),
          ),
          for (final entry in entries)
            ListTile(
              dense: true,
              leading: const Icon(Icons.water_drop_outlined),
              title: Text('${entry.amountMl} ml'),
              subtitle: Text(_time(entry.consumedAt)),
            ),
        ],
      ),
    );
  }

  String _time(DateTime value) {
    final d = value.toLocal();
    final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
    return 'Recorded at $h:${d.minute.toString().padLeft(2, '0')} ${d.hour < 12 ? 'AM' : 'PM'}';
  }
}
