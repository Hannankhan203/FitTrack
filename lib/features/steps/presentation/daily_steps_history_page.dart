import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/motion/ambient_ticker_controller.dart';
import '../../../core/motion/fit_track_motion.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../shared/widgets/app_action_button.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_loading_indicator.dart';

import 'package:fittrack/core/motion/fit_track_ambient_backdrop.dart';

import '../../../shared/widgets/section_header.dart';
import '../domain/daily_step_record.dart';
import '../domain/daily_steps_repository.dart';
import '../domain/daily_steps_values.dart';
import 'automatic_step_tracker_controller.dart';
import 'automatic_step_tracker_scope.dart';
import 'step_formatters.dart';
import 'step_record_details_page.dart';

enum StepHistoryRange { sevenDays, thirtyDays, ninetyDays, allHistory, custom }

enum _StepSourceFilter { all, manual, device }

class DailyStepsHistoryPage extends StatefulWidget {
  const DailyStepsHistoryPage({
    required this.repository,
    this.initialDate,
    this.visible = true,
    this.trackingController,
    super.key,
  });

  final DailyStepsRepository repository;
  final DateTime? initialDate;
  final bool visible;
  final AutomaticStepTrackerController? trackingController;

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
      final now = DateTime.now();
      final todayLocal = DateTime(now.year, now.month, now.day);
      final firstDate = DateTime(1900);
      final rawEnd = DateTime(_through.year, _through.month, _through.day);
      final clampedEnd = rawEnd.isBefore(firstDate)
          ? firstDate
          : rawEnd.isAfter(todayLocal)
          ? todayLocal
          : rawEnd;
      final rawStart = _from.year < 1900
          ? _today.subtract(const Duration(days: 29))
          : _from;
      final startCandidate = DateTime(
        rawStart.year,
        rawStart.month,
        rawStart.day,
      );
      final clampedStart = startCandidate.isBefore(firstDate)
          ? firstDate
          : startCandidate.isAfter(clampedEnd)
          ? clampedEnd
          : startCandidate;
      final picked = await showDateRangePicker(
        context: context,
        firstDate: firstDate,
        lastDate: todayLocal,
        initialDateRange: DateTimeRange(start: clampedStart, end: clampedEnd),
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
    final DailyStepsResult<List<DailyStepRecord>> result;
    try {
      result = await widget.repository.list(
        from: from,
        through: through,
        limit: _pageSize,
      );
    } on Object {
      if (!mounted || request != _request) return;
      setState(() {
        _loading = false;
        _error = _failureMessage(DailyStepsFailureKind.unexpected);
      });
      return;
    }
    if (!mounted || request != _request) return;
    switch (result) {
      case DailyStepsSuccess<List<DailyStepRecord>>(:final value):
        setState(() {
          _records.addAll(value);
          _beforeDate = value.isEmpty ? null : value.last.calendarDate;
          _hasMore =
              value.length == _pageSize &&
              value.last.calendarDate.isAfter(from);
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
    final DailyStepsResult<List<DailyStepRecord>> result;
    try {
      result = await widget.repository.list(
        from: from,
        through: through,
        beforeDate: cursor,
        limit: _pageSize,
      );
    } on Object {
      if (!mounted || request != _request) return;
      setState(() {
        _loadingMore = false;
        _error = _failureMessage(DailyStepsFailureKind.unexpected);
      });
      return;
    }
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
          _hasMore =
              value.length == _pageSize &&
              value.last.calendarDate.isAfter(from);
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
    final tracker =
        widget.trackingController ?? AutomaticStepTrackerScope.maybeOf(context);
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => StepRecordDetailsPage(
          repository: widget.repository,
          record: record,
          trackingController: tracker,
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
    _StepSourceFilter.device =>
      _records
          .where((record) => record.source == StepRecordingSource.device)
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
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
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
          child: SingleChildScrollView(
            key: const Key('step_history_list'),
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
                    AmbientMotionHost(
                      key: const Key('steps_history_header_motion_host'),
                      visible: widget.visible,
                      duration: FitTrackMotion.ambientDrift,
                      isolateRepaint: false,
                      builder: (context, sharedProgress) =>
                          FitTrackAmbientBackdrop(
                            key: const Key(
                              'steps_history_header_motion_backdrop',
                            ),
                            progress: sharedProgress,
                            primaryStyle: FitTrackAmbientStyle.animatedGradient,
                            secondaryStyle: FitTrackAmbientStyle.flowingLines,
                            accentColor: colors.primary,
                            intensity: 0.30,
                            opacity: isDark ? 0.12 : 0.07,
                            borderRadius: BorderRadius.circular(
                              AppRadii.control,
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.sm,
                              vertical: AppSpacing.xs,
                            ),
                            visible: widget.visible,
                            child: const SectionHeader(title: 'Date range'),
                          ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.sm,
                      children: [
                        _rangeChip(StepHistoryRange.sevenDays, '7 days'),
                        _rangeChip(StepHistoryRange.thirtyDays, '30 days'),
                        _rangeChip(StepHistoryRange.ninetyDays, '90 days'),
                        _rangeChip(StepHistoryRange.allHistory, 'All history'),
                        ActionChip(
                          key: const Key('step_history_range_custom'),
                          materialTapTargetSize: MaterialTapTargetSize.padded,
                          label: const Text('Custom dates'),
                          avatar: const ExcludeSemantics(
                            child: Icon(
                              Icons.date_range_outlined,
                              size: AppIconSizes.small,
                            ),
                          ),
                          onPressed: () =>
                              _selectRange(StepHistoryRange.custom),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      '${localizations.formatMediumDate(DateTime(from.year, from.month, from.day))} – '
                      '${localizations.formatMediumDate(DateTime(through.year, through.month, through.day))}',
                      key: const Key('step_history_selected_dates'),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    DropdownButtonFormField<_StepSourceFilter>(
                      key: const Key('step_history_source_filter'),
                      initialValue: _source,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Recording source',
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
                        DropdownMenuItem(
                          value: _StepSourceFilter.device,
                          child: Text('Device'),
                        ),
                      ],
                      onChanged: (value) {
                        if (value != null) setState(() => _source = value);
                      },
                    ),
                    const SizedBox(height: AppSpacing.md),
                    if (_loading)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: AppSpacing.xl),
                        child: Center(
                          child: AppLoadingIndicator(
                            key: Key('step_history_loading'),
                            presentation: LoadingPresentation.section,
                            message: 'Loading step history…',
                          ),
                        ),
                      )
                    else if (_error != null && _records.isEmpty)
                      _HistoryError(message: _error!, onRetry: _loadFirstPage)
                    else if (_records.isEmpty)
                      const _HistoryEmpty()
                    else if (visible.isEmpty)
                      AppCard(
                        child: Text(
                          'No saved records match this source filter.',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      )
                    else ...[
                      for (var i = 0; i < visible.length; i++) ...[
                        if (i > 0) const SizedBox(height: AppSpacing.sm),
                        _recordTile(context, localizations, visible[i]),
                      ],
                      if (_error != null) ...[
                        const SizedBox(height: AppSpacing.sm),
                        _HistoryError(message: _error!, onRetry: _loadMore),
                      ],
                    ],
                    if (!_loading && _records.isNotEmpty && _hasMore)
                      Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.md),
                        child: AppActionButton(
                          key: const Key('step_history_load_more'),
                          label: _loadingMore ? 'Loading…' : 'Load more',
                          leadingIcon: Icons.expand_more,
                          variant: AppButtonVariant.secondary,
                          isLoading: _loadingMore,
                          expand: true,
                          onPressed: _loadingMore ? null : _loadMore,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _recordTile(
    BuildContext context,
    MaterialLocalizations localizations,
    DailyStepRecord record,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isZero = record.stepCount == 0;
    final leading = ExcludeSemantics(
      child: CircleAvatar(
        backgroundColor: isZero
            ? colors.surfaceContainerHighest
            : colors.primaryContainer,
        foregroundColor: isZero
            ? colors.onSurfaceVariant
            : colors.onPrimaryContainer,
        child: Icon(
          isZero ? Icons.do_not_step_outlined : Icons.directions_walk_outlined,
          size: AppIconSizes.standard,
        ),
      ),
    );
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          localizations.formatMediumDate(
            DateTime(
              record.calendarDate.year,
              record.calendarDate.month,
              record.calendarDate.day,
            ),
          ),
          style: theme.textTheme.titleSmall?.copyWith(
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(height: 2),
        Text(
          _sourceLabel(record.source),
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
      ],
    );
    Widget countText(TextAlign textAlign) => Text(
      '${formatStepCount(record.stepCount)} steps',
      key: Key('step_history_count_${record.id}'),
      textAlign: textAlign,
      style: theme.textTheme.titleSmall?.copyWith(
        color: isZero ? colors.onSurfaceVariant : colors.primary,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
    return AppCard(
      padding: EdgeInsets.zero,
      child: Semantics(
        container: true,
        button: true,
        child: InkWell(
          key: Key('step_history_record_${record.id}'),
          borderRadius: BorderRadius.circular(AppRadii.card),
          onTap: () => _openRecord(record),
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: AppSizes.minimumTapTarget,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.sm,
              ),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final textScale =
                      MediaQuery.textScalerOf(context).scale(14) / 14;
                  final stackCount =
                      constraints.maxWidth < 268 || textScale >= 1.5;
                  if (stackCount) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        leading,
                        const SizedBox(width: AppSpacing.md),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              details,
                              const SizedBox(height: AppSpacing.xs),
                              countText(TextAlign.start),
                            ],
                          ),
                        ),
                      ],
                    );
                  }
                  final maxCountWidth =
                      (constraints.maxWidth -
                              AppSizes.compactIconWell -
                              AppSpacing.md -
                              AppSpacing.sm)
                          .clamp(0.0, double.infinity) *
                      0.45;
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      leading,
                      const SizedBox(width: AppSpacing.md),
                      Expanded(child: details),
                      const SizedBox(width: AppSpacing.sm),
                      ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: maxCountWidth),
                        child: countText(TextAlign.end),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _rangeChip(StepHistoryRange value, String label) => ChoiceChip(
    key: Key('step_history_range_${value.name}'),
    materialTapTargetSize: MaterialTapTargetSize.padded,
    label: Text(label),
    selected: _range == value,
    onSelected: (_) => _selectRange(value),
  );
}

class _HistoryEmpty extends StatelessWidget {
  const _HistoryEmpty();
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return AppCard(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
        child: Column(
          children: [
            ExcludeSemantics(
              child: Icon(
                Icons.directions_walk_outlined,
                size: AppIconSizes.emptyState,
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'No step records in this date range.',
              textAlign: TextAlign.center,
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

class _HistoryError extends StatelessWidget {
  const _HistoryError({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return AppCard(
      child: Semantics(
        container: true,
        liveRegion: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DecoratedBox(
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
                        key: const Key('step_history_error'),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.onErrorContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: AppActionButton(
                label: 'Retry',
                leadingIcon: Icons.refresh,
                variant: AppButtonVariant.secondary,
                onPressed: onRetry,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _sourceLabel(StepRecordingSource source) => switch (source) {
  StepRecordingSource.manual => 'Manual entry',
  StepRecordingSource.device => 'Device recorded',
  StepRecordingSource.healthIntegration => 'Health integration',
};
