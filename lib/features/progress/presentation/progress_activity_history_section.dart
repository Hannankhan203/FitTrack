import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_colors.dart';
import '../data/progress_activity_history_repository.dart';
import '../domain/activity_history.dart';
import '../domain/progress_analytics_range.dart';

class ProgressActivityHistorySection extends StatefulWidget {
  const ProgressActivityHistorySection({
    required this.repository,
    required this.range,
    required this.onOpenActivity,
    this.refreshVersion = 0,
    this.ownerChanges,
    super.key,
  });

  final ProgressActivityHistoryRepository? repository;
  final ProgressAnalyticsRange range;
  final ValueChanged<ProgressActivity> onOpenActivity;
  final int refreshVersion;
  final Stream<String?>? ownerChanges;

  @override
  State<ProgressActivityHistorySection> createState() =>
      _ProgressActivityHistorySectionState();
}

class _ProgressActivityHistorySectionState
    extends State<ProgressActivityHistorySection> {
  StreamSubscription<String?>? _ownerSubscription;
  ActivityHistoryResult? _result;
  ProgressActivityCategory _category = ProgressActivityCategory.all;
  String? _owner, _error;
  bool _loading = true;
  int _request = 0, _visibleCount = 30;

  @override
  void initState() {
    super.initState();
    _bindOwnerChanges();
    _load();
  }

  @override
  void didUpdateWidget(covariant ProgressActivityHistorySection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.ownerChanges != widget.ownerChanges) {
      _bindOwnerChanges();
    }
    if (oldWidget.repository != widget.repository ||
        oldWidget.range != widget.range ||
        oldWidget.refreshVersion != widget.refreshVersion) {
      _load(clear: true);
    }
  }

  void _bindOwnerChanges() {
    unawaited(_ownerSubscription?.cancel());
    _ownerSubscription = widget.ownerChanges?.listen((owner) {
      if (!mounted || owner == _owner) return;
      _request++;
      setState(() {
        _owner = owner;
        _result = null;
        _visibleCount = 30;
      });
      if (owner == null) {
        setState(() {
          _loading = false;
          _error = 'Sign in to view activity history.';
        });
      } else {
        _load(clear: true);
      }
    });
  }

  Future<void> _load({bool clear = false}) async {
    final repository = widget.repository;
    final request = ++_request;
    final owner = repository?.currentUserId;
    if (clear || owner != _owner) {
      setState(() {
        _owner = owner;
        _result = null;
        _visibleCount = 30;
      });
    }
    if (owner == null || repository == null) {
      setState(() {
        _loading = false;
        _error = owner == null
            ? 'Sign in to view activity history.'
            : 'Activity history is unavailable.';
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await repository.load(widget.range);
      if (!mounted || request != _request) return;
      if (repository.currentUserId != owner || result.stale) {
        setState(() {
          _result = null;
          _owner = repository.currentUserId;
          _loading = false;
          _error = 'Activity history changed accounts. Retry to reload.';
        });
        return;
      }
      setState(() {
        _result = result;
        _loading = false;
      });
    } on Object {
      if (!mounted || request != _request) return;
      setState(() {
        _result = null;
        _loading = false;
        _error = 'Activity history is temporarily unavailable. Please retry.';
      });
    }
  }

  @override
  void dispose() {
    unawaited(_ownerSubscription?.cancel());
    _request++;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final result = _result;
    final items = result?.forCategory(_category) ?? const <ProgressActivity>[];
    final displayed = items.take(_visibleCount).toList();
    final selectedSourceState = result?.sources[_category];
    final visibleSources = _category == ProgressActivityCategory.all
        ? result?.sources ??
              const <ProgressActivityCategory, ActivitySourceState>{}
        : {
            ...?selectedSourceState == null
                ? null
                : {_category: selectedSourceState},
          };
    final hasUnavailable = visibleSources.values.contains(
      ActivitySourceState.unavailable,
    );
    final isPartial = visibleSources.values.contains(
      ActivitySourceState.partial,
    );

    return Card(
      key: const Key('progress_activity_history_section'),
      margin: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Activity history', style: theme.textTheme.titleLarge),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Recorded activity · ${widget.range.label}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final category in ProgressActivityCategory.values)
                    Padding(
                      padding: const EdgeInsets.only(right: AppSpacing.xs),
                      child: ChoiceChip(
                        key: Key('activity_filter_${category.name}'),
                        label: Text(category.label),
                        selected: _category == category,
                        onSelected: (_) => setState(() {
                          _category = category;
                          _visibleCount = 30;
                        }),
                      ),
                    ),
                ],
              ),
            ),
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(AppSpacing.md),
                child: Center(
                  child: CircularProgressIndicator(
                    key: Key('progress_activity_loading'),
                  ),
                ),
              )
            else if (_error != null)
              _HistoryError(message: _error!, onRetry: _load)
            else if (result == null)
              const Text('Activity history is unavailable.')
            else ...[
              if (isPartial)
                const _HistoryNotice(
                  key: Key('progress_activity_partial'),
                  icon: Icons.incomplete_circle,
                  text: 'Some sources returned partial history. Results are not globally complete.',
                ),
              if (hasUnavailable)
                const _HistoryNotice(
                  key: Key('progress_activity_sources_unavailable'),
                  icon: Icons.cloud_off_outlined,
                  text: 'Some activity sources are unavailable; the displayed entries come only from readable sources.',
                ),
              if (items.isEmpty)
                Text(
                  hasUnavailable
                      ? 'No activities are available from this source right now.'
                      : 'No activities recorded in this date range.',
                  key: const Key('progress_activity_empty'),
                )
              else ...[
                const SizedBox(height: AppSpacing.sm),
                for (var index = 0; index < displayed.length; index++) ...[
                  if (index == 0 ||
                      !_sameDay(
                        displayed[index - 1].calendarDate,
                        displayed[index].calendarDate,
                      ))
                    Padding(
                      padding: const EdgeInsets.only(
                        top: AppSpacing.sm,
                        bottom: AppSpacing.xs,
                      ),
                      child: Text(
                        MaterialLocalizations.of(context)
                            .formatMediumDate(displayed[index].calendarDate),
                        style: theme.textTheme.titleSmall,
                      ),
                    ),
                  _ActivityRow(
                    activity: displayed[index],
                    onTap: () => widget.onOpenActivity(displayed[index]),
                  ),
                ],
                if (items.length > displayed.length)
                  Align(
                    alignment: Alignment.center,
                    child: TextButton.icon(
                      key: const Key('progress_activity_load_more'),
                      onPressed: () => setState(() => _visibleCount += 30),
                      icon: const Icon(Icons.expand_more),
                      label: Text(
                        'Show more (${items.length - displayed.length} remaining)',
                      ),
                    ),
                  ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _ActivityRow extends StatelessWidget {
  const _ActivityRow({required this.activity, required this.onTap});
  final ProgressActivity activity;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = _categoryColor(context, activity.category);
    final time = activity.occurredAt == null
        ? null
        : MaterialLocalizations.of(context).formatTimeOfDay(
            TimeOfDay.fromDateTime(activity.occurredAt!.toLocal()),
          );
    final subtitle = [
      ?time,
      activity.description,
    ].where((part) => part.isNotEmpty).join(' · ');
    return Semantics(
      button: true,
      label:
          '${activity.category.label}, ${activity.title}, ${activity.calendarDate.month}/${activity.calendarDate.day}/${activity.calendarDate.year}${time == null ? '' : ', $time'}, ${activity.description}. Open original history.',
      child: Card(
        margin: const EdgeInsets.only(bottom: 4),
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        child: ListTile(
          key: Key('progress_activity_${activity.stableKey}'),
          leading: CircleAvatar(
            backgroundColor: color.withValues(alpha: .14),
            child: Icon(_categoryIcon(activity.category), color: color),
          ),
          title: Text(
            activity.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            subtitle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: onTap,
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
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(message, key: const Key('progress_activity_error')),
      TextButton.icon(
        onPressed: onRetry,
        icon: const Icon(Icons.refresh),
        label: const Text('Retry activity history'),
      ),
    ],
  );
}

class _HistoryNotice extends StatelessWidget {
  const _HistoryNotice({super.key, required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: AppSpacing.sm),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          icon,
          size: 18,
          color: Theme.of(context).brightness == Brightness.dark
              ? Theme.of(context).colorScheme.tertiary
              : AppColors.deepCoral,
        ),
        const SizedBox(width: AppSpacing.xs),
        Expanded(child: Text(text)),
      ],
    ),
  );
}

bool _sameDay(DateTime left, DateTime right) =>
    left.year == right.year &&
    left.month == right.month &&
    left.day == right.day;

IconData _categoryIcon(ProgressActivityCategory category) => switch (category) {
  ProgressActivityCategory.all => Icons.timeline,
  ProgressActivityCategory.workouts => Icons.fitness_center,
  ProgressActivityCategory.cardio => Icons.directions_run,
  ProgressActivityCategory.steps => Icons.directions_walk,
  ProgressActivityCategory.hydration => Icons.water_drop_outlined,
  ProgressActivityCategory.nutrition => Icons.restaurant_outlined,
  ProgressActivityCategory.weight => Icons.monitor_weight_outlined,
  ProgressActivityCategory.photos => Icons.photo_outlined,
};

Color _categoryColor(BuildContext context, ProgressActivityCategory category) {
  final theme = Theme.of(context);
  final scheme = theme.colorScheme;
  final coral = theme.brightness == Brightness.dark
      ? scheme.tertiary
      : AppColors.deepCoral;
  return switch (category) {
    ProgressActivityCategory.all => scheme.primary,
    ProgressActivityCategory.workouts => scheme.primary,
    ProgressActivityCategory.cardio => coral,
    ProgressActivityCategory.steps => scheme.secondary,
    ProgressActivityCategory.hydration => coral,
    ProgressActivityCategory.nutrition => scheme.primary,
    ProgressActivityCategory.weight => scheme.error,
    ProgressActivityCategory.photos => scheme.secondary,
  };
}
