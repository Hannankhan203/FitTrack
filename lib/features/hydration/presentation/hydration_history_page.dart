import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../shared/widgets/app_action_button.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_loading_indicator.dart';
import '../../progress/domain/goal_completion_analytics.dart';
import '../domain/hydration_analytics.dart';
import '../domain/hydration_entry.dart';
import '../domain/hydration_goal.dart';
import '../domain/hydration_repository.dart';
import '../domain/hydration_values.dart';
import 'hydration_page.dart';

const _rangeOptions = [
  (7, '7 days'),
  (30, '30 days'),
  (90, '90 days'),
  (0, 'All'),
];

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

  DateTime? get _from {
    if (_days == 0) return null;
    final today = _today;
    return DateTime.utc(today.year, today.month, today.day - (_days - 1));
  }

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
    HydrationResult<HydrationGoal?>? goal;
    final goalRepository = widget.goalRepository;
    if (goalRepository != null) {
      try {
        goal = await goalRepository.getCurrent();
      } on Object {
        goal = const HydrationFailure<HydrationGoal?>(
          HydrationFailureKind.unexpected,
        );
      }
    }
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
    HydrationResult<List<HydrationEntry>> result;
    try {
      result = await repository.listHistory(
        from: _from,
        through: hydrationCalendarDate(_today),
        beforeDate: _beforeDate,
        beforeId: _beforeId,
        limit: _pageSize,
      );
    } on Object {
      result = const HydrationFailure<List<HydrationEntry>>(
        HydrationFailureKind.unexpected,
      );
    }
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
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final grouped = <DateTime, List<HydrationEntry>>{};
    for (final entry in _entries) {
      grouped.putIfAbsent(entry.consumedDate, () => []).add(entry);
    }
    final dates = grouped.keys.toList()..sort((a, b) => b.compareTo(a));
    return Scaffold(
      appBar: AppBar(title: const Text('Hydration history')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: AppSizes.pageContentReading,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Semantics(
                    container: true,
                    label: 'Date range',
                    child: Wrap(
                      key: const Key('hydration_history_range'),
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.sm,
                      children: [
                        for (final (value, label) in _rangeOptions)
                          ConstrainedBox(
                            constraints: const BoxConstraints(
                              minWidth: AppSizes.minimumTapTarget,
                              minHeight: AppSizes.minimumTapTarget,
                            ),
                            child: ChoiceChip(
                              key: Key('hydration_history_range_$value'),
                              materialTapTargetSize:
                                  MaterialTapTargetSize.padded,
                              label: Text(label),
                              selected: _days == value,
                              onSelected: (selected) {
                                if (!selected || _days == value) return;
                                setState(() => _days = value);
                                _reload();
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: _reload,
                    child: ListView(
                      key: const Key('hydration_history_list'),
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.md,
                        0,
                        AppSpacing.md,
                        AppSpacing.lg,
                      ),
                      children: [
                        if (_goalUnavailable) ...[
                          AppCard(
                            key: const Key(
                              'hydration_history_goal_unavailable',
                            ),
                            color: colors.errorContainer,
                            padding: const EdgeInsets.all(AppSpacing.md),
                            child: Semantics(
                              liveRegion: true,
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  ExcludeSemantics(
                                    child: Icon(
                                      Icons.info_outline,
                                      color: colors.onErrorContainer,
                                      size: AppIconSizes.standard,
                                    ),
                                  ),
                                  const SizedBox(width: AppSpacing.sm),
                                  Expanded(
                                    child: Text(
                                      'Daily goal is unavailable.',
                                      style: theme.textTheme.bodyMedium
                                          ?.copyWith(
                                            color: colors.onErrorContainer,
                                          ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: AppSpacing.md),
                        ],
                        if (_error != null) ...[
                          Semantics(
                            container: true,
                            liveRegion: true,
                            child: DecoratedBox(
                              key: const Key('hydration_history_error'),
                              decoration: BoxDecoration(
                                color: colors.errorContainer,
                                borderRadius: BorderRadius.circular(
                                  AppRadii.control,
                                ),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(AppSpacing.md),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        ExcludeSemantics(
                                          child: Icon(
                                            Icons.error_outline,
                                            color: colors.onErrorContainer,
                                            size: AppIconSizes.standard,
                                          ),
                                        ),
                                        const SizedBox(width: AppSpacing.sm),
                                        Expanded(
                                          child: Text(
                                            _error!,
                                            style: theme.textTheme.bodyMedium
                                                ?.copyWith(
                                                  color:
                                                      colors.onErrorContainer,
                                                ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: AppSpacing.sm),
                                    Align(
                                      alignment: AlignmentDirectional.centerEnd,
                                      child: AppActionButton(
                                        label: 'Retry',
                                        leadingIcon: Icons.refresh,
                                        variant: AppButtonVariant.secondary,
                                        onPressed: _entries.isEmpty
                                            ? _reload
                                            : () => _loadMore(),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: AppSpacing.md),
                        ],
                        if (dates.isEmpty && !_loading && _error == null)
                          AppCard(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                vertical: AppSpacing.md,
                              ),
                              child: Column(
                                children: [
                                  ExcludeSemantics(
                                    child: Icon(
                                      Icons.water_drop_outlined,
                                      size: AppIconSizes.emptyState,
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                                  const SizedBox(height: AppSpacing.sm),
                                  Text(
                                    'No hydration history for this period.',
                                    key: const Key('hydration_history_empty'),
                                    textAlign: TextAlign.center,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        if (dates.isNotEmpty)
                          AppCard(
                            key: const Key('hydration_history_grouped_surface'),
                            padding: EdgeInsets.zero,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                for (var i = 0; i < dates.length; i++) ...[
                                  if (i > 0)
                                    Divider(
                                      height: 1,
                                      thickness: 1,
                                      color: colors.outlineVariant,
                                    ),
                                  _daySection(
                                    context,
                                    dates[i],
                                    grouped[dates[i]]!,
                                  ),
                                ],
                              ],
                            ),
                          ),
                        if (_loading)
                          const Padding(
                            padding: EdgeInsets.all(AppSpacing.lg),
                            child: Center(
                              child: AppLoadingIndicator(
                                key: Key('hydration_history_loading'),
                                presentation: LoadingPresentation.section,
                                message: 'Loading hydration history…',
                              ),
                            ),
                          ),
                        if (_hasMore && !_loading && _error == null)
                          Padding(
                            padding: const EdgeInsets.only(top: AppSpacing.sm),
                            child: Center(
                              child: AppActionButton(
                                key: const Key('hydration_history_load_more'),
                                label: 'Load more',
                                leadingIcon: Icons.expand_more,
                                variant: AppButtonVariant.text,
                                onPressed: _loadMore,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _daySection(
    BuildContext context,
    DateTime date,
    List<HydrationEntry> entries,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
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
    final goalStatus = DailyProgressGoalMetric.hydration.evaluate(
      actual: total.toDouble(),
      target: _goalMl?.toDouble(),
    );
    final statusSuffix = switch (goalStatus) {
      DailyProgressGoalStatus.unavailable => '',
      _ when goalStatus.isAchieved && (daily.exceededMl ?? 0) > 0 =>
        ' · Met · ${daily.exceededMl} ml over target',
      _ when goalStatus.isAchieved => ' · Met',
      _ => ' · Not met · ${daily.remainingMl} ml remaining',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          key: Key('hydration_history_day_${formatHydrationDate(date)}'),
          onTap: () => _openDate(date),
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: AppSizes.minimumTapTarget,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.sm + AppSpacing.xs,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          MaterialLocalizations.of(context).formatMediumDate(
                            DateTime(date.year, date.month, date.day),
                          ),
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '$total ml · ${entries.length} ${entries.length == 1 ? 'entry' : 'entries'}$statusSuffix',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  ExcludeSemantics(
                    child: Icon(
                      Icons.chevron_right,
                      size: AppIconSizes.standard,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        for (final entry in entries) ...[
          Divider(
            height: 1,
            indent: AppSpacing.md,
            endIndent: AppSpacing.md,
            color: colors.outlineVariant.withValues(alpha: 0.45),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.sm,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: ExcludeSemantics(
                    child: Icon(
                      Icons.water_drop_outlined,
                      size: AppIconSizes.standard,
                      color: AppColors.dataBlueOf(theme.brightness),
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${entry.amountMl} ml',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      Text(
                        _time(entry.consumedAt),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  String _time(DateTime value) {
    final d = value.toLocal();
    final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
    return 'Recorded at $h:${d.minute.toString().padLeft(2, '0')} ${d.hour < 12 ? 'AM' : 'PM'}';
  }
}
