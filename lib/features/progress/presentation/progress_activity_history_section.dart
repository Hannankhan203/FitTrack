import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/motion/ambient_ticker_controller.dart';
import '../../../core/motion/fit_track_entrance.dart';
import '../../../core/motion/fit_track_motion.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../core/theme/app_semantic_colors.dart';
import '../../../shared/widgets/app_card.dart';

import 'package:fittrack/core/motion/fit_track_ambient_backdrop.dart';

import '../../../shared/widgets/section_header.dart';
import '../../cardio/domain/cardio_activity.dart';
import '../data/progress_activity_history_repository.dart';
import '../domain/activity_history.dart';
import '../domain/progress_analytics_range.dart';

class ProgressActivityHistorySection extends StatefulWidget {
  const ProgressActivityHistorySection({
    required this.repository,
    required this.range,
    required this.onOpenActivity,
    this.nonInteractiveCategories = const {},
    this.refreshVersion = 0,
    this.ownerChanges,
    this.visible = true,
    super.key,
  });

  final ProgressActivityHistoryRepository? repository;
  final ProgressAnalyticsRange range;
  final ValueChanged<ProgressActivity> onOpenActivity;
  final Set<ProgressActivityCategory> nonInteractiveCategories;
  final int refreshVersion;
  final Stream<String?>? ownerChanges;
  final bool visible;

  @override
  State<ProgressActivityHistorySection> createState() =>
      _ProgressActivityHistorySectionState();
}

class _ProgressActivityHistorySectionState
    extends State<ProgressActivityHistorySection> {
  static const int _initialVisibleCount = 10;
  static const int _visibleCountStep = 15;

  StreamSubscription<String?>? _ownerSubscription;
  ActivityHistoryResult? _result;
  ProgressActivityCategory _category = ProgressActivityCategory.all;
  String? _owner, _error;
  bool _loading = true;
  int _request = 0, _visibleCount = _initialVisibleCount;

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
        oldWidget.refreshVersion != widget.refreshVersion ||
        !_sameOwner(widget.repository?.currentUserId, _owner)) {
      _load(clear: true);
    }
  }

  void _bindOwnerChanges() {
    unawaited(_ownerSubscription?.cancel());
    _ownerSubscription = widget.ownerChanges?.listen((owner) {
      if (!mounted || _sameOwner(owner, _owner)) return;
      _request++;
      if (owner == null) {
        setState(() {
          _owner = null;
          _result = null;
          _visibleCount = _initialVisibleCount;
          _loading = false;
          _error = 'Sign in to view activity history.';
        });
      } else {
        setState(() {
          _owner = owner;
          _result = null;
          _visibleCount = _initialVisibleCount;
        });
        _load(clear: true);
      }
    });
  }

  bool _sameOwner(String? left, String? right) {
    if (left == null && right == null) return true;
    if (left == null || right == null) return false;
    return left.toLowerCase() == right.toLowerCase();
  }

  Future<void> _load({bool clear = false}) async {
    final repository = widget.repository;
    final request = ++_request;
    final owner = repository?.currentUserId;
    if (clear || !_sameOwner(owner, _owner)) {
      setState(() {
        _owner = owner;
        _result = null;
        _visibleCount = _initialVisibleCount;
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
      if (!_sameOwner(repository.currentUserId, owner) || result.stale) {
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
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final result = _result;
    final counts = result == null
        ? const <ProgressActivityCategory, int>{}
        : _categoryCounts(result);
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
    final unavailableSources = [
      for (final category in ProgressActivityCategory.values)
        if (category != ProgressActivityCategory.all &&
            visibleSources[category] == ActivitySourceState.unavailable)
          category.label,
    ];
    final partialSources = [
      for (final category in ProgressActivityCategory.values)
        if (category != ProgressActivityCategory.all &&
            visibleSources[category] == ActivitySourceState.partial)
          category.label,
    ];
    final hasUnavailable = unavailableSources.isNotEmpty;
    final isPartial = partialSources.isNotEmpty;

    Widget wrapResolvedBody(Widget bodyChild, {required bool animateBodyOnly}) {
      if (!animateBodyOnly || _loading) {
        return bodyChild;
      }
      return FitTrackEntranceItem(offsetY: 10.0, child: bodyChild);
    }

    return FitTrackViewportEntranceHost(
      visible: widget.visible,
      ready: !_loading,
      builder: (context, animateBodyOnly) {
        final card = Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.md),
          child: AppCard(
            key: const Key('progress_activity_history_section'),
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.sm + AppSpacing.xs,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AmbientMotionHost(
                  key: const Key('activity_history_header_motion_host'),
                  visible: widget.visible,
                  duration: FitTrackMotion.ambientDrift,
                  isolateRepaint: false,
                  builder: (context, sharedProgress) => FitTrackAmbientBackdrop(
                    key: const Key('activity_history_header_motion_backdrop'),
                    progress: sharedProgress,
                    primaryStyle: FitTrackAmbientStyle.animatedGradient,
                    secondaryStyle: FitTrackAmbientStyle.flowingLines,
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
                      title: 'Activity history',
                      subtitle: 'Recorded activity · ${widget.range.label}',
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Semantics(
                  container: true,
                  label: 'Activity categories',
                  child: Wrap(
                    spacing: AppSpacing.xs,
                    runSpacing: 0,
                    children: [
                      for (final category in ProgressActivityCategory.values)
                        _CategoryFilterChip(
                          category: category,
                          selected: _category == category,
                          count: _chipCount(result, counts, category),
                          isPartial: _isCategoryPartial(result, category),
                          onSelected: () => setState(() {
                            _category = category;
                            _visibleCount = _initialVisibleCount;
                          }),
                        ),
                    ],
                  ),
                ),
                if (_loading)
                  Padding(
                    padding: EdgeInsets.all(AppSpacing.md),
                    child: Center(
                      child: Semantics(
                        liveRegion: true,
                        label: 'Loading activity history',
                        child: CircularProgressIndicator(
                          key: Key('progress_activity_loading'),
                        ),
                      ),
                    ),
                  )
                else if (_error != null)
                  wrapResolvedBody(
                    Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.sm),
                      child: _HistoryError(message: _error!, onRetry: _load),
                    ),
                    animateBodyOnly: animateBodyOnly,
                  )
                else if (result == null)
                  wrapResolvedBody(
                    Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.md),
                      child: Text(
                        'Activity history is unavailable.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                    animateBodyOnly: animateBodyOnly,
                  )
                else
                  wrapResolvedBody(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (isPartial)
                          _HistoryNotice(
                            key: const Key('progress_activity_partial'),
                            icon: Icons.incomplete_circle,
                            text: _partialNoticeMessage(partialSources),
                          ),
                        if (hasUnavailable)
                          _HistoryNotice(
                            key: const Key(
                              'progress_activity_sources_unavailable',
                            ),
                            icon: Icons.cloud_off_outlined,
                            text: _unavailableNoticeMessage(unavailableSources),
                          ),
                        if (items.isEmpty)
                          Padding(
                            padding: const EdgeInsets.only(
                              top: AppSpacing.md,
                              bottom: AppSpacing.xs,
                            ),
                            child: Text(
                              _emptyMessage(
                                _category,
                                hasUnavailable: hasUnavailable,
                                unavailableCount: unavailableSources.length,
                              ),
                              key: const Key('progress_activity_empty'),
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          )
                        else ...[
                          const SizedBox(height: AppSpacing.xs),
                          for (
                            var index = 0;
                            index < displayed.length;
                            index++
                          ) ...[
                            if (index == 0 ||
                                !_sameDay(
                                  displayed[index - 1].calendarDate,
                                  displayed[index].calendarDate,
                                ))
                              Padding(
                                padding: EdgeInsets.only(
                                  top: index == 0
                                      ? AppSpacing.xs
                                      : AppSpacing.sm,
                                  bottom: AppSpacing.xs / 2,
                                ),
                                child: Semantics(
                                  container: true,
                                  header: true,
                                  child: Text(
                                    MaterialLocalizations.of(context)
                                        .formatMediumDate(
                                          displayed[index].calendarDate,
                                        ),
                                    style: theme.textTheme.labelLarge?.copyWith(
                                      color: colors.onSurfaceVariant,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ),
                              )
                            else
                              Divider(
                                height: 1,
                                thickness: 1,
                                color: colors.outlineVariant.withValues(
                                  alpha: 0.45,
                                ),
                              ),
                            Builder(
                              builder: (context) {
                                final activity = displayed[index];
                                final interactive = !widget
                                    .nonInteractiveCategories
                                    .contains(activity.category);
                                return _ActivityRow(
                                  activity: activity,
                                  interactive: interactive,
                                  onTap: interactive
                                      ? () => widget.onOpenActivity(activity)
                                      : null,
                                );
                              },
                            ),
                          ],
                          if (items.length > displayed.length ||
                              (_visibleCount > _initialVisibleCount &&
                                  items.length > _initialVisibleCount))
                            Padding(
                              padding: const EdgeInsets.only(
                                top: AppSpacing.xs,
                              ),
                              child: Wrap(
                                alignment: WrapAlignment.center,
                                spacing: AppSpacing.sm,
                                runSpacing: AppSpacing.xs,
                                children: [
                                  if (items.length > displayed.length)
                                    TextButton.icon(
                                      key: const Key(
                                        'progress_activity_load_more',
                                      ),
                                      style: TextButton.styleFrom(
                                        minimumSize: const Size(
                                          AppSizes.minimumTapTarget,
                                          AppSizes.minimumTapTarget,
                                        ),
                                        tapTargetSize:
                                            MaterialTapTargetSize.padded,
                                      ),
                                      onPressed: () => setState(
                                        () =>
                                            _visibleCount += _visibleCountStep,
                                      ),
                                      icon: const ExcludeSemantics(
                                        child: Icon(
                                          Icons.expand_more,
                                          size: AppIconSizes.standard,
                                        ),
                                      ),
                                      label: Text(
                                        'Show more (${items.length - displayed.length} remaining)',
                                      ),
                                    ),
                                  if (_visibleCount > _initialVisibleCount &&
                                      items.length > _initialVisibleCount)
                                    TextButton.icon(
                                      key: const Key(
                                        'progress_activity_show_less',
                                      ),
                                      style: TextButton.styleFrom(
                                        minimumSize: const Size(
                                          AppSizes.minimumTapTarget,
                                          AppSizes.minimumTapTarget,
                                        ),
                                        tapTargetSize:
                                            MaterialTapTargetSize.padded,
                                      ),
                                      onPressed: () => setState(
                                        () => _visibleCount =
                                            _initialVisibleCount,
                                      ),
                                      icon: const ExcludeSemantics(
                                        child: Icon(
                                          Icons.expand_less,
                                          size: AppIconSizes.standard,
                                        ),
                                      ),
                                      label: const Text('Show less'),
                                    ),
                                ],
                              ),
                            ),
                        ],
                      ],
                    ),
                    animateBodyOnly: animateBodyOnly,
                  ),
              ],
            ),
          ),
        );
        if (animateBodyOnly) {
          return card;
        }
        return FitTrackEntranceItem(offsetY: 10.0, child: card);
      },
    );
  }
}

class _ActivityRow extends StatelessWidget {
  const _ActivityRow({
    required this.activity,
    required this.interactive,
    this.onTap,
  });
  final ProgressActivity activity;
  final bool interactive;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final localizations = MaterialLocalizations.of(context);
    final color = _categoryColor(context, activity.category);
    final time = activity.occurredAt == null
        ? null
        : localizations.formatTimeOfDay(
            TimeOfDay.fromDateTime(activity.occurredAt!.toLocal()),
          );
    final subtitle = [
      ?time,
      activity.description,
    ].where((part) => part.isNotEmpty).join(' · ');
    final semanticParts = [
      activity.category.label,
      activity.title,
      localizations.formatFullDate(activity.calendarDate),
      ?time,
      if (activity.description.isNotEmpty) activity.description,
    ];
    return Semantics(
      container: true,
      button: interactive,
      excludeSemantics: true,
      label: semanticParts.join(', '),
      hint: interactive ? _navigationHint(activity.category) : null,
      onTap: interactive ? onTap : null,
      child: ListTile(
        key: Key('progress_activity_${activity.stableKey}'),
        dense: true,
        visualDensity: VisualDensity.compact,
        minVerticalPadding: AppSpacing.xs,
        minTileHeight: AppSizes.minimumTapTarget,
        horizontalTitleGap: AppSpacing.sm,
        contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
        leading: ExcludeSemantics(
          child: CircleAvatar(
            radius: AppSpacing.md,
            backgroundColor: color.withValues(alpha: .14),
            child: Icon(
              _activityIcon(activity),
              size: AppIconSizes.small,
              color: color,
            ),
          ),
        ),
        title: Text(
          activity.title,
          softWrap: true,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: Text(
          subtitle,
          softWrap: true,
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        trailing: interactive
            ? ExcludeSemantics(
                child: Icon(
                  Icons.chevron_right,
                  size: AppIconSizes.standard,
                  color: colors.onSurfaceVariant,
                ),
              )
            : null,
        onTap: interactive ? onTap : null,
      ),
    );
  }
}

class _CategoryFilterChip extends StatelessWidget {
  const _CategoryFilterChip({
    required this.category,
    required this.selected,
    required this.count,
    required this.isPartial,
    required this.onSelected,
  });

  final ProgressActivityCategory category;
  final bool selected;
  final int? count;
  final bool isPartial;
  final VoidCallback onSelected;

  @override
  Widget build(BuildContext context) {
    final label = count == null
        ? category.label
        : '${category.label} ($count${isPartial ? '+' : ''})';
    final semanticsLabel = count == null
        ? category.label
        : isPartial
        ? '${category.label}, $count loaded, partial history'
        : '${category.label}, $count loaded';
    return ChoiceChip(
      key: Key('activity_filter_${category.name}'),
      label: Text(
        label,
        semanticsLabel: semanticsLabel,
        style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
      ),
      selected: selected,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      onSelected: (_) => onSelected(),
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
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
                    Icons.cloud_off_outlined,
                    size: AppIconSizes.standard,
                    color: colors.onErrorContainer,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    message,
                    key: const Key('progress_activity_error'),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onErrorContainer,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        TextButton.icon(
          style: TextButton.styleFrom(
            minimumSize: const Size(
              AppSizes.minimumTapTarget,
              AppSizes.minimumTapTarget,
            ),
            tapTargetSize: MaterialTapTargetSize.padded,
          ),
          onPressed: onRetry,
          icon: const ExcludeSemantics(
            child: Icon(Icons.refresh, size: AppIconSizes.standard),
          ),
          label: const Text('Retry activity history'),
        ),
      ],
    );
  }
}

class _HistoryNotice extends StatelessWidget {
  const _HistoryNotice({super.key, required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final semantic = theme.extension<AppSemanticColors>();
    final background = semantic?.warningContainer ?? colors.tertiaryContainer;
    final foreground =
        semantic?.onWarningContainer ?? colors.onTertiaryContainer;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: Semantics(
        liveRegion: true,
        child: Container(
          padding: const EdgeInsets.all(AppSpacing.sm),
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(AppRadii.compact),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ExcludeSemantics(
                child: Icon(
                  icon,
                  size: AppIconSizes.standard,
                  color: foreground,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  text,
                  style: theme.textTheme.bodySmall?.copyWith(color: foreground),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

const int _dataSourceCount = 7;

Map<ProgressActivityCategory, int> _categoryCounts(
  ActivityHistoryResult result,
) {
  final counts = <ProgressActivityCategory, int>{
    ProgressActivityCategory.all: result.activities.length,
  };
  for (final activity in result.activities) {
    counts[activity.category] = (counts[activity.category] ?? 0) + 1;
  }
  return counts;
}

int? _chipCount(
  ActivityHistoryResult? result,
  Map<ProgressActivityCategory, int> counts,
  ProgressActivityCategory category,
) {
  if (result == null) return null;
  if (category != ProgressActivityCategory.all &&
      result.sources[category] == ActivitySourceState.unavailable) {
    return null;
  }
  return counts[category] ?? 0;
}

bool _isCategoryPartial(
  ActivityHistoryResult? result,
  ProgressActivityCategory category,
) {
  if (result == null) return false;
  return category == ProgressActivityCategory.all
      ? result.isPartial
      : result.sources[category] == ActivitySourceState.partial;
}

String _partialNoticeMessage(List<String> sources) {
  if (sources.isEmpty) {
    return 'Partial history loaded. Results may be incomplete.';
  }
  if (sources.length == _dataSourceCount) {
    return 'Partial history loaded across activity sources. Results may be incomplete.';
  }
  return 'Partial history loaded: ${sources.join(', ')}. Results may be incomplete.';
}

String _unavailableNoticeMessage(List<String> sources) {
  if (sources.isEmpty) {
    return 'Some activity sources could not be loaded.';
  }
  if (sources.length == _dataSourceCount) {
    return 'Activity sources could not be loaded right now.';
  }
  return 'Unavailable right now: ${sources.join(', ')}.';
}

String _emptyMessage(
  ProgressActivityCategory category, {
  required bool hasUnavailable,
  required int unavailableCount,
}) {
  if (hasUnavailable) {
    return switch (category) {
      ProgressActivityCategory.all =>
        unavailableCount == _dataSourceCount
            ? 'No activity sources are available right now.'
            : 'No activities are available from readable sources right now.',
      ProgressActivityCategory.workouts =>
        'Strength workouts are unavailable right now.',
      ProgressActivityCategory.cardio =>
        'Cardio activities are unavailable right now.',
      ProgressActivityCategory.steps => 'Steps are unavailable right now.',
      ProgressActivityCategory.hydration =>
        'Hydration history is unavailable right now.',
      ProgressActivityCategory.nutrition =>
        'Nutrition history is unavailable right now.',
      ProgressActivityCategory.weight =>
        'Weight history is unavailable right now.',
      ProgressActivityCategory.photos =>
        'Progress photos are unavailable right now.',
    };
  }
  return switch (category) {
    ProgressActivityCategory.all =>
      'No activities recorded in this date range.',
    ProgressActivityCategory.workouts =>
      'No strength workouts recorded in this date range.',
    ProgressActivityCategory.cardio =>
      'No cardio activities recorded in this date range.',
    ProgressActivityCategory.steps => 'No steps recorded in this date range.',
    ProgressActivityCategory.hydration =>
      'No hydration entries recorded in this date range.',
    ProgressActivityCategory.nutrition =>
      'No meals recorded in this date range.',
    ProgressActivityCategory.weight =>
      'No weight entries recorded in this date range.',
    ProgressActivityCategory.photos =>
      'No progress photos recorded in this date range.',
  };
}

bool _sameDay(DateTime left, DateTime right) =>
    left.year == right.year &&
    left.month == right.month &&
    left.day == right.day;

String _navigationHint(ProgressActivityCategory category) => switch (category) {
  ProgressActivityCategory.all => 'Open activity details',
  ProgressActivityCategory.workouts => 'Open workout details',
  ProgressActivityCategory.cardio => 'Open cardio activity details',
  ProgressActivityCategory.steps => 'Open daily steps history',
  ProgressActivityCategory.hydration => 'Open hydration history',
  ProgressActivityCategory.nutrition => 'Open daily meals',
  ProgressActivityCategory.weight => 'Open weight history',
  ProgressActivityCategory.photos => 'Open progress photo details',
};

IconData _activityIcon(ProgressActivity activity) {
  if (activity.category == ProgressActivityCategory.cardio) {
    return switch (activity.cardioType) {
      CardioActivityType.running => Icons.directions_run_rounded,
      CardioActivityType.treadmill => Icons.directions_run_outlined,
      CardioActivityType.walking => Icons.directions_walk_rounded,
      CardioActivityType.outdoorCycling => Icons.pedal_bike_rounded,
      CardioActivityType.stationaryCycling => Icons.directions_bike_rounded,
      CardioActivityType.swimming => Icons.pool_rounded,
      CardioActivityType.elliptical => Icons.directions_run_outlined,
      CardioActivityType.rowing => Icons.rowing_rounded,
      CardioActivityType.hiking => Icons.hiking_rounded,
      CardioActivityType.stairClimbing => Icons.stairs_rounded,
      CardioActivityType.jumpRope => Icons.sports_gymnastics_rounded,
      CardioActivityType.other => Icons.favorite_outline_rounded,
      null => Icons.directions_run,
    };
  }
  return _categoryIcon(activity.category);
}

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
  final scheme = Theme.of(context).colorScheme;
  return switch (category) {
    ProgressActivityCategory.all => scheme.primary,
    ProgressActivityCategory.workouts => scheme.primary,
    ProgressActivityCategory.cardio => scheme.tertiary,
    ProgressActivityCategory.steps => scheme.secondary,
    ProgressActivityCategory.hydration => scheme.tertiary,
    ProgressActivityCategory.nutrition => scheme.primary,
    ProgressActivityCategory.weight => scheme.onSurfaceVariant,
    ProgressActivityCategory.photos => scheme.secondary,
  };
}
