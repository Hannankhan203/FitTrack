import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/motion/ambient_ticker_controller.dart';
import '../../../core/motion/fit_track_motion.dart';
import '../../../core/theme/app_brand_colors.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../core/theme/app_surface_colors.dart';
import '../../../shared/widgets/app_card.dart';

import 'package:fittrack/core/motion/fit_track_ambient_backdrop.dart';

import '../../../shared/widgets/section_header.dart';
import '../domain/cardio_activity.dart';
import '../domain/cardio_activity_repository.dart';
import 'cardio_activity_details_page.dart';
import 'cardio_activity_form_page.dart';
import 'cardio_activity_icons.dart';
import 'cardio_repository_scope.dart';

/// Owner-scoped cardio history. The repository bounds every page request.
class CardioSectionPage extends StatefulWidget {
  const CardioSectionPage({this.repository, this.visible = true, super.key});

  final CardioActivityRepository? repository;
  final bool visible;

  @override
  State<CardioSectionPage> createState() => _CardioSectionPageState();
}

class _CardioSectionPageState extends State<CardioSectionPage> {
  static const _pageSize = 20;

  CardioActivityRepository? _repository;
  final List<CardioActivity> _activities = [];
  final ScrollController _scrollController = ScrollController();
  CardioActivityType? _activityType;
  DateTime? _startDate;
  DateTime? _endDate;
  bool _started = false;
  bool _loading = false;
  bool _loadingMore = false;
  bool _hasMore = false;
  String? _loadError;
  String? _moreError;
  String? _filterError;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _repository = widget.repository ?? CardioRepositoryScope.maybeOf(context);
      if (_repository != null) _reload(clearExisting: true);
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  DateTime? get _fromUtc => _startDate == null
      ? null
      : DateTime(_startDate!.year, _startDate!.month, _startDate!.day).toUtc();

  DateTime? get _throughUtc => _endDate == null
      ? null
      : DateTime(_endDate!.year, _endDate!.month, _endDate!.day + 1).toUtc();

  bool get _hasFilters =>
      _activityType != null || _startDate != null || _endDate != null;

  Future<void> _reload({bool clearExisting = false}) async {
    final repository = _repository;
    if (repository == null || _loading || _loadingMore) return;
    if (clearExisting) _activities.clear();
    setState(() {
      _loading = true;
      _loadingMore = false;
      _hasMore = false;
      _loadError = null;
      _moreError = null;
    });
    final result = await repository.list(
      activityType: _activityType,
      from: _fromUtc,
      through: _throughUtc,
      limit: _pageSize + 1,
    );
    if (!mounted) return;
    switch (result) {
      case CardioSuccess<List<CardioActivity>>(:final value):
        final hasMore = value.length > _pageSize;
        setState(() {
          _activities
            ..clear()
            ..addAll(value.take(_pageSize));
          _hasMore = hasMore;
          _loading = false;
        });
      case CardioFailure<List<CardioActivity>>(:final kind):
        setState(() {
          _loading = false;
          _loadError = _failureMessage(kind);
        });
    }
  }

  Future<void> _loadMore() async {
    final repository = _repository;
    if (repository == null || !_hasMore || _loading || _loadingMore) return;
    if (_activities.isEmpty) return;
    setState(() {
      _loadingMore = true;
      _moreError = null;
    });
    final result = await repository.list(
      activityType: _activityType,
      from: _fromUtc,
      through: _throughUtc,
      before: _activities.last,
      limit: _pageSize + 1,
    );
    if (!mounted) return;
    switch (result) {
      case CardioSuccess<List<CardioActivity>>(:final value):
        final hasMore = value.length > _pageSize;
        final knownIds = _activities.map((activity) => activity.id).toSet();
        setState(() {
          _activities.addAll(
            value
                .take(_pageSize)
                .where((activity) => knownIds.add(activity.id)),
          );
          _hasMore = hasMore;
          _loadingMore = false;
        });
      case CardioFailure<List<CardioActivity>>(:final kind):
        setState(() {
          _loadingMore = false;
          _moreError = _failureMessage(kind);
        });
    }
  }

  Future<void> _refresh() => _reload();

  Future<void> _changeType(CardioActivityType? value) async {
    if (_activityType == value) return;
    setState(() {
      _activityType = value;
      _filterError = null;
      _activities.clear();
    });
    await _reload(clearExisting: true);
  }

  Future<void> _selectDate({required bool start}) async {
    final current = start ? _startDate : _endDate;
    final today = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: current ?? (start ? _endDate : _startDate) ?? today,
      firstDate: DateTime(1900),
      lastDate: DateTime(2100),
      helpText: start ? 'Select start date' : 'Select end date',
    );
    if (picked == null || !mounted) return;
    final selected = DateTime(picked.year, picked.month, picked.day);
    final other = start ? _endDate : _startDate;
    if (other != null &&
        (start ? selected.isAfter(other) : selected.isBefore(other))) {
      setState(() {
        _filterError = 'End date cannot be earlier than the start date.';
      });
      return;
    }
    setState(() {
      if (start) {
        _startDate = selected;
      } else {
        _endDate = selected;
      }
      _filterError = null;
      _activities.clear();
    });
    await _reload(clearExisting: true);
  }

  Future<void> _clearFilters() async {
    setState(() {
      _activityType = null;
      _startDate = null;
      _endDate = null;
      _filterError = null;
      _activities.clear();
    });
    await _reload(clearExisting: true);
  }

  Future<void> _openForm({CardioActivity? activity}) async {
    final repository = _repository;
    if (repository == null) return;
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => CardioActivityFormPage(
          repository: repository,
          activityId: activity?.id,
        ),
      ),
    );
    if (!mounted || saved != true) return;
    await _reload();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          activity == null
              ? 'Cardio activity saved.'
              : 'Cardio activity updated.',
        ),
      ),
    );
  }

  Future<void> _openDetails(CardioActivity activity) async {
    final repository = _repository;
    if (repository == null) return;
    final result = await Navigator.of(context)
        .push<CardioActivityDetailsResult>(
          MaterialPageRoute<CardioActivityDetailsResult>(
            builder: (_) => CardioActivityDetailsPage(
              repository: repository,
              activityId: activity.id,
            ),
          ),
        );
    if (!mounted || result == null) return;
    if (result.deleted) {
      setState(
        () => _activities.removeWhere((item) => item.id == result.activity.id),
      );
      if (_activities.isEmpty) {
        await _reload(clearExisting: true);
      } else if (_hasMore && _activities.length < _pageSize) {
        await _loadMore();
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Cardio activity deleted.')),
        );
      }
      return;
    }
    final updated = result.activity;
    if (!updated.activityAt.isAtSameMomentAs(activity.activityAt)) {
      await _reload(clearExisting: true);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Cardio activity updated.')),
        );
      }
      return;
    }
    final matchesFilter =
        (_activityType == null || updated.activityType == _activityType) &&
        (_fromUtc == null || !updated.activityAt.isBefore(_fromUtc!)) &&
        (_throughUtc == null || updated.activityAt.isBefore(_throughUtc!));
    setState(() {
      final index = _activities.indexWhere((item) => item.id == updated.id);
      if (index >= 0) {
        if (matchesFilter) {
          _activities[index] = updated;
        } else {
          _activities.removeAt(index);
        }
      }
      _activities.sort((a, b) {
        final byDate = b.activityAt.compareTo(a.activityAt);
        return byDate == 0 ? b.id.compareTo(a.id) : byDate;
      });
      if (_activities.length > _pageSize) {
        _activities.removeRange(_pageSize, _activities.length);
      }
    });
    if (_activities.isEmpty) {
      await _reload(clearExisting: true);
    } else if (_hasMore && _activities.length < _pageSize) {
      await _loadMore();
    }
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Cardio activity updated.')));
    }
  }

  String _failureMessage(CardioFailureKind kind) => switch (kind) {
    CardioFailureKind.unauthenticated =>
      'Sign in again to view cardio activities.',
    CardioFailureKind.permissionDenied || CardioFailureKind.ownershipMismatch =>
      'Your account changed. Reopen Cardio to continue.',
    CardioFailureKind.notFound => 'A saved activity is no longer available.',
    CardioFailureKind.invalidData => 'Saved cardio data could not be read.',
    CardioFailureKind.conflict =>
      'The activity list changed. Refresh to retry.',
    CardioFailureKind.unavailable || CardioFailureKind.unexpected =>
      'Cardio activities are temporarily unavailable. Please retry.',
  };

  String _dateLabel(DateTime? date) => date == null
      ? 'Any date'
      : MaterialLocalizations.of(context).formatMediumDate(date);

  Widget _buildCardioHeaderWithMotion(ThemeData theme) {
    final isDark = theme.brightness == Brightness.dark;
    final brand =
        theme.extension<AppBrandColors>() ??
        (isDark ? AppBrandColors.dark : AppBrandColors.light);
    final colors = theme.colorScheme;
    final gradientColors = isDark
        ? [
            AppColors.midnightNavy.withValues(alpha: 0.68),
            AppColors.darkSurfaceElevated.withValues(alpha: 0.45),
            brand.electricLime.withValues(alpha: 0.14),
          ]
        : [
            AppColors.lightSurfaceRaised.withValues(alpha: 0.68),
            AppColors.dataBlue.withValues(alpha: 0.20),
            AppColors.midnightNavy.withValues(alpha: 0.12),
          ];

    return AmbientMotionHost(
      key: const Key('cardio_history_motion_host'),
      visible: widget.visible,
      duration: FitTrackMotion.ambientDrift,
      isolateRepaint: false,
      child: FitTrackAmbientBackdrop(
        key: const Key('cardio_history_header_motion_backdrop'),
        primaryStyle: FitTrackAmbientStyle.animatedGradient,
        secondaryStyle: FitTrackAmbientStyle.flowingLines,
        gradientColors: gradientColors,
        accentColor: isDark ? brand.electricLime : AppColors.dataBlue,
        secondaryAccentColor: isDark
            ? AppColors.darkDataBlue
            : brand.electricLime,
        intensity: isDark ? 0.60 : 0.54,
        opacity: isDark ? 0.14 : 0.11,
        visible: widget.visible,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Record cardio separately from strength workouts.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            FilledButton.icon(
              key: const Key('log_cardio_activity'),
              onPressed: _loading ? null : () => _openForm(),
              icon: const ExcludeSemantics(
                child: Icon(Icons.add, size: AppIconSizes.standard),
              ),
              label: const Text('Log cardio activity'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final repository = _repository;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Cardio history'),
        actions: [
          if (_hasFilters)
            TextButton.icon(
              key: const Key('clear_cardio_filters'),
              onPressed: _loading || _loadingMore ? null : _clearFilters,
              icon: const ExcludeSemantics(
                child: Icon(
                  Icons.filter_alt_off_outlined,
                  size: AppIconSizes.standard,
                ),
              ),
              label: const Text('Clear'),
            ),
          IconButton(
            tooltip: 'Refresh cardio history',
            onPressed: repository == null || _loading || _loadingMore
                ? null
                : _refresh,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: AppSizes.pageContentWide,
            ),
            child: repository == null
                ? const _MessageState(
                    key: Key('cardio_unavailable_state'),
                    icon: Icons.cloud_off_outlined,
                    title: 'Cardio history is unavailable',
                    message: 'Connect to an available FitTrack account service to view and manage cardio activities.',
                  )
                : RefreshIndicator(
                    onRefresh: _refresh,
                    child: CustomScrollView(
                      key: const Key('cardio_history_scroll'),
                      controller: _scrollController,
                      physics: const AlwaysScrollableScrollPhysics(),
                      slivers: [
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(
                            AppSpacing.lg,
                            AppSpacing.md,
                            AppSpacing.lg,
                            0,
                          ),
                          sliver: SliverList.list(
                            children: [
                              _buildCardioHeaderWithMotion(theme),
                              const SizedBox(height: AppSpacing.lg),
                              const SectionHeader(title: 'Filter history'),
                              const SizedBox(height: AppSpacing.sm),
                              AppCard(
                                padding: const EdgeInsets.all(AppSpacing.md),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    DropdownButtonFormField<
                                      CardioActivityType?
                                    >(
                                      key: const Key(
                                        'cardio_history_type_filter',
                                      ),
                                      isExpanded: true,
                                      initialValue: _activityType,
                                      decoration: const InputDecoration(
                                        labelText: 'Activity type',
                                      ),
                                      items: [
                                        const DropdownMenuItem<
                                          CardioActivityType?
                                        >(
                                          value: null,
                                          child: Text('All activity types'),
                                        ),
                                        for (final type
                                            in CardioActivityTypes.all)
                                          DropdownMenuItem<CardioActivityType?>(
                                            value: type,
                                            child: Text(type.label),
                                          ),
                                      ],
                                      onChanged: _loading || _loadingMore
                                          ? null
                                          : _changeType,
                                    ),
                                    const SizedBox(height: AppSpacing.sm),
                                    Wrap(
                                      spacing: AppSpacing.sm,
                                      runSpacing: AppSpacing.sm,
                                      children: [
                                        OutlinedButton.icon(
                                          key: const Key(
                                            'cardio_start_date_filter',
                                          ),
                                          onPressed: _loading || _loadingMore
                                              ? null
                                              : () => _selectDate(start: true),
                                          icon: const ExcludeSemantics(
                                            child: Icon(
                                              Icons.calendar_today_outlined,
                                              size: AppIconSizes.standard,
                                            ),
                                          ),
                                          label: Text(
                                            'From: ${_dateLabel(_startDate)}',
                                          ),
                                        ),
                                        OutlinedButton.icon(
                                          key: const Key(
                                            'cardio_end_date_filter',
                                          ),
                                          onPressed: _loading || _loadingMore
                                              ? null
                                              : () => _selectDate(start: false),
                                          icon: const ExcludeSemantics(
                                            child: Icon(
                                              Icons.event_outlined,
                                              size: AppIconSizes.standard,
                                            ),
                                          ),
                                          label: Text(
                                            'Through: ${_dateLabel(_endDate)}',
                                          ),
                                        ),
                                      ],
                                    ),
                                    if (_filterError != null) ...[
                                      const SizedBox(height: AppSpacing.sm),
                                      Semantics(
                                        liveRegion: true,
                                        child: DecoratedBox(
                                          decoration: BoxDecoration(
                                            color: colors.errorContainer,
                                            borderRadius: BorderRadius.circular(
                                              AppRadii.control,
                                            ),
                                          ),
                                          child: Padding(
                                            padding: const EdgeInsets.all(
                                              AppSpacing.sm,
                                            ),
                                            child: Text(
                                              _filterError!,
                                              key: const Key(
                                                'cardio_filter_error',
                                              ),
                                              style: theme.textTheme.bodySmall
                                                  ?.copyWith(
                                                    color:
                                                        colors.onErrorContainer,
                                                  ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                    if (_hasFilters) ...[
                                      const SizedBox(height: AppSpacing.sm),
                                      Text(
                                        _activeFilterLabel(),
                                        key: const Key('cardio_active_filters'),
                                        style: theme.textTheme.bodySmall
                                            ?.copyWith(
                                              color: colors.onSurfaceVariant,
                                            ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              const SizedBox(height: AppSpacing.lg),
                              const SectionHeader(title: 'Activities'),
                              if (_loadError != null) ...[
                                const SizedBox(height: AppSpacing.sm),
                                Semantics(
                                  liveRegion: true,
                                  child: AppCard(
                                    color: colors.errorContainer,
                                    padding: const EdgeInsets.all(
                                      AppSpacing.md,
                                    ),
                                    child: Column(
                                      children: [
                                        _MessageState(
                                          key: const Key(
                                            'cardio_history_error',
                                          ),
                                          icon: Icons.sync_problem_outlined,
                                          title:
                                              'Could not load cardio history',
                                          message: _loadError!,
                                          foregroundColor:
                                              colors.onErrorContainer,
                                          iconBackground: colors.error
                                              .withValues(alpha: 0.14),
                                        ),
                                        OutlinedButton.icon(
                                          key: const Key(
                                            'retry_cardio_history',
                                          ),
                                          onPressed: _loading ? null : _refresh,
                                          style: OutlinedButton.styleFrom(
                                            foregroundColor:
                                                colors.onErrorContainer,
                                            side: BorderSide(
                                              color: colors.onErrorContainer
                                                  .withValues(alpha: 0.4),
                                            ),
                                          ),
                                          icon: const ExcludeSemantics(
                                            child: Icon(
                                              Icons.refresh,
                                              size: AppIconSizes.standard,
                                            ),
                                          ),
                                          label: const Text('Retry'),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        if (_loading && _activities.isEmpty)
                          const SliverFillRemaining(
                            hasScrollBody: false,
                            child: Center(child: CircularProgressIndicator()),
                          )
                        else if (_activities.isEmpty && _loadError == null)
                          SliverFillRemaining(
                            hasScrollBody: false,
                            child: _MessageState(
                              key: const Key('cardio_history_empty'),
                              icon: Icons.directions_run_outlined,
                              title: _hasFilters
                                  ? 'No activities match these filters'
                                  : 'No cardio activities yet',
                              message: _hasFilters
                                  ? 'Try changing or clearing the selected filters.'
                                  : 'Your manually recorded activities will appear here.',
                            ),
                          )
                        else
                          SliverPadding(
                            padding: const EdgeInsets.fromLTRB(
                              AppSpacing.lg,
                              AppSpacing.sm,
                              AppSpacing.lg,
                              AppSpacing.lg,
                            ),
                            sliver: SliverList.builder(
                              itemCount: _activities.length + 1,
                              itemBuilder: (context, index) {
                                if (index == _activities.length) {
                                  return _paginationFooter();
                                }
                                return Padding(
                                  padding: const EdgeInsets.only(
                                    bottom: AppSpacing.sm,
                                  ),
                                  child: _ActivityListTile(
                                    activity: _activities[index],
                                    onTap: () =>
                                        _openDetails(_activities[index]),
                                  ),
                                );
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
          ),
        ),
      ),
    );
  }

  String _activeFilterLabel() {
    final parts = <String>[
      if (_activityType != null) _activityType!.label,
      if (_startDate != null || _endDate != null)
        '${_dateLabel(_startDate)} – ${_dateLabel(_endDate)}',
    ];
    return 'Filtered by ${parts.join(' · ')}';
  }

  Widget _paginationFooter() {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    if (_loadingMore) {
      return const Padding(
        padding: EdgeInsets.all(AppSpacing.lg),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_moreError != null) {
      return Semantics(
        liveRegion: true,
        child: AppCard(
          color: colors.errorContainer,
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            children: [
              Text(
                _moreError!,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onErrorContainer,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              OutlinedButton.icon(
                key: const Key('retry_cardio_load_more'),
                onPressed: _loadMore,
                style: OutlinedButton.styleFrom(
                  foregroundColor: colors.onErrorContainer,
                  side: BorderSide(
                    color: colors.onErrorContainer.withValues(alpha: 0.4),
                  ),
                ),
                icon: const ExcludeSemantics(
                  child: Icon(Icons.refresh, size: AppIconSizes.standard),
                ),
                label: const Text('Retry loading more'),
              ),
            ],
          ),
        ),
      );
    }
    if (_hasMore) {
      return OutlinedButton(
        key: const Key('load_more_cardio'),
        onPressed: _loadMore,
        child: const Text('Load more'),
      );
    }
    return const SizedBox(height: AppSpacing.md);
  }
}

class _ActivityListTile extends StatelessWidget {
  const _ActivityListTile({required this.activity, required this.onTap});

  final CardioActivity activity;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = theme.extension<AppSurfaceColors>();
    final local = activity.activityAt.toLocal();
    final dateTime =
        '${MaterialLocalizations.of(context).formatMediumDate(local)} · '
        '${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(local))}';
    final optionalFacts = [
      activity.distanceKm == null
          ? 'Distance not recorded'
          : '${activity.distanceKm} km',
      activity.caloriesBurnedKcal == null
          ? 'Calories not recorded'
          : '${activity.caloriesBurnedKcal} kcal',
    ].join(' · ');
    final label = activity.displayTitle;
    final metadataTags = activity.displayMetadataTags;
    final metadataLine = [...metadataTags, dateTime].join(' · ');
    final semanticsMetadata = metadataTags.isEmpty
        ? ''
        : '${metadataTags.join(', ')}, ';
    return Card(
      color: surfaces?.raised ?? colors.surfaceContainerLow,
      clipBehavior: Clip.antiAlias,
      child: Semantics(
        button: true,
        label:
            '$label, $semanticsMetadata$dateTime, '
            '${_formatDuration(activity.durationSeconds)}, $optionalFacts',
        child: ListTile(
          key: Key('cardio_history_item_${activity.id}'),
          leading: ExcludeSemantics(
            child: Container(
              width: AppSizes.compactIconWell,
              height: AppSizes.compactIconWell,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: colors.primaryContainer,
                borderRadius: BorderRadius.circular(AppRadii.control),
              ),
              child: Icon(
                cardioActivityTypeIcon(activity.activityType),
                size: AppIconSizes.standard,
                color: colors.onPrimaryContainer,
              ),
            ),
          ),
          title: Text(
            label,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          subtitle: Text(
            '$metadataLine\n'
            '${_formatDuration(activity.durationSeconds)} · $optionalFacts',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          isThreeLine: true,
          trailing: ExcludeSemantics(
            child: Icon(
              Icons.chevron_right,
              size: AppIconSizes.standard,
              color: colors.onSurfaceVariant,
            ),
          ),
          onTap: onTap,
        ),
      ),
    );
  }
}

class _MessageState extends StatelessWidget {
  const _MessageState({
    required this.icon,
    required this.title,
    required this.message,
    this.foregroundColor,
    this.iconBackground,
    super.key,
  });

  final IconData icon;
  final String title;
  final String message;
  final Color? foregroundColor;
  final Color? iconBackground;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final titleColor = foregroundColor ?? colors.onSurface;
    final messageColor = foregroundColor ?? colors.onSurfaceVariant;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: AppSizes.pageContentCompact,
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ExcludeSemantics(
                  child: Container(
                    width: 56,
                    height: 56,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: iconBackground ?? colors.primaryContainer,
                      borderRadius: BorderRadius.circular(AppRadii.button),
                    ),
                    child: Icon(
                      icon,
                      size: AppIconSizes.feature,
                      color: foregroundColor ?? colors.onPrimaryContainer,
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: titleColor,
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: messageColor,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String _formatDuration(int seconds) {
  final hours = seconds ~/ 3600;
  final minutes = (seconds % 3600) ~/ 60;
  final remaining = seconds % 60;
  if (hours > 0) return '${hours}h ${minutes}m ${remaining}s';
  if (minutes > 0) return '${minutes}m ${remaining}s';
  return '${remaining}s';
}
