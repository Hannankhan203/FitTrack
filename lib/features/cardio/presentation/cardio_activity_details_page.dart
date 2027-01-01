import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/motion/ambient_ticker_controller.dart';
import '../../../core/motion/fit_track_motion.dart';
import '../../../core/theme/app_brand_colors.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../core/theme/app_surface_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../shared/widgets/app_card.dart';

import 'package:fittrack/core/motion/fit_track_ambient_backdrop.dart';

import '../../workout_reminders/presentation/workout_reminder_scope.dart';
import '../domain/cardio_activity.dart';
import '../domain/cardio_activity_repository.dart';
import 'cardio_activity_form_page.dart';
import 'cardio_activity_icons.dart';

class CardioActivityDetailsResult {
  const CardioActivityDetailsResult.updated(this.activity) : deleted = false;
  const CardioActivityDetailsResult.deleted(this.activity) : deleted = true;

  final CardioActivity activity;
  final bool deleted;
}

/// Read-only detail view with owner-scoped management actions.
class CardioActivityDetailsPage extends StatefulWidget {
  const CardioActivityDetailsPage({
    required this.repository,
    required this.activityId,
    this.visible = true,
    super.key,
  });

  final CardioActivityRepository repository;
  final String activityId;
  final bool visible;

  @override
  State<CardioActivityDetailsPage> createState() =>
      _CardioActivityDetailsPageState();
}

class _CardioActivityDetailsPageState extends State<CardioActivityDetailsPage> {
  CardioActivity? _activity;
  bool _loading = true;
  bool _busy = false;
  String? _error;
  bool _missing = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _missing = false;
    });
    CardioResult<CardioActivity?> result;
    try {
      result = await widget.repository.get(widget.activityId);
    } on Object {
      result = const CardioFailure(CardioFailureKind.unexpected);
    }
    if (!mounted) return;
    switch (result) {
      case CardioSuccess<CardioActivity?>(:final value):
        setState(() {
          _activity = value;
          _missing = value == null;
          _loading = false;
        });
      case CardioFailure<CardioActivity?>(:final kind):
        setState(() {
          _loading = false;
          _missing = kind == CardioFailureKind.notFound;
          _error = _failureMessage(kind);
        });
    }
  }

  Future<void> _edit() async {
    if (_busy) return;
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => CardioActivityFormPage(
          repository: widget.repository,
          activityId: widget.activityId,
        ),
      ),
    );
    if (!mounted || saved != true) return;
    await _load();
    if (!mounted || _activity == null || _error != null) return;
    Navigator.of(context).pop(CardioActivityDetailsResult.updated(_activity!));
  }

  Future<void> _delete() async {
    if (_busy || _activity == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        final colors = Theme.of(context).colorScheme;
        return AlertDialog(
          title: const Text('Delete cardio activity?'),
          content: Text('This will remove “${_activity!.displayTitle}”.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              key: const Key('confirm_delete_cardio_detail'),
              style: FilledButton.styleFrom(
                backgroundColor: colors.error,
                foregroundColor: colors.onError,
              ),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Delete'),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    CardioResult<void> result;
    try {
      result = await widget.repository.delete(widget.activityId);
    } on Object {
      result = const CardioFailure(CardioFailureKind.unexpected);
    }
    if (!mounted) return;
    switch (result) {
      case CardioSuccess<void>():
        final deletedActivity = _activity!;
        unawaited(
          WorkoutReminderScope.syncCompletionIfPresent(
            context,
            ownerUserId: deletedActivity.ownerUserId,
            localDate: deletedActivity.activityAt.toLocal(),
          ),
        );
        Navigator.of(context)
            .pop(CardioActivityDetailsResult.deleted(deletedActivity));
      case CardioFailure<void>(:final kind):
        setState(() {
          _busy = false;
          _error = _failureMessage(kind);
        });
    }
  }

  String _failureMessage(CardioFailureKind kind) => switch (kind) {
    CardioFailureKind.unauthenticated =>
      'Sign in again to view or manage cardio activities.',
    CardioFailureKind.permissionDenied || CardioFailureKind.ownershipMismatch =>
      'Your account changed. Return to history and reopen this activity.',
    CardioFailureKind.notFound =>
      'This cardio activity is no longer available.',
    CardioFailureKind.invalidData => 'Saved cardio data could not be read.',
    CardioFailureKind.conflict =>
      'This activity changed elsewhere. Reload it to continue.',
    CardioFailureKind.unavailable || CardioFailureKind.unexpected =>
      'Cardio activities are temporarily unavailable. Please retry.',
  };

  @override
  Widget build(BuildContext context) {
    final activity = _activity;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final brand = context.brandColors;
    return Scaffold(
      appBar: AppBar(title: const Text('Activity details')),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _missing || activity == null
            ? Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: AppSizes.pageContentCompact,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    child: Semantics(
                      liveRegion: true,
                      child: AppCard(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ExcludeSemantics(
                              child: Icon(
                                Icons.info_outline,
                                size: AppIconSizes.emptyState,
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            Text(
                              'This cardio activity is unavailable',
                              style: theme.textTheme.titleLarge,
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: AppSpacing.xs),
                            Text(
                              _error ?? 'It may have been removed or is no longer accessible.',
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: AppSpacing.md),
                            FilledButton.icon(
                              key: const Key('back_to_cardio_history'),
                              onPressed: () => Navigator.of(context).pop(),
                              icon: const ExcludeSemantics(
                                child: Icon(
                                  Icons.arrow_back,
                                  size: AppIconSizes.standard,
                                ),
                              ),
                              label: const Text('Back to history'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              )
            : Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: AppSizes.pageContentReading,
                  ),
                  child: CustomScrollView(
                    key: const Key('cardio_details_scroll'),
                    slivers: [
                      SliverPadding(
                        padding: const EdgeInsets.all(AppSpacing.lg),
                        sliver: SliverList.list(
                          children: [
                            Container(
                              key: const Key('cardio_details_hero'),
                              clipBehavior: Clip.antiAlias,
                              decoration: BoxDecoration(
                                color: brand.surface,
                                borderRadius: BorderRadius.circular(
                                  AppRadii.card,
                                ),
                              ),
                              child: AmbientMotionHost(
                                key: const Key('cardio_details_motion_host'),
                                visible: widget.visible,
                                duration: FitTrackMotion.ambientDrift,
                                isolateRepaint: false,
                                child: FitTrackAmbientBackdrop(
                                  key: const Key(
                                    'cardio_details_hero_motion_backdrop',
                                  ),
                                  primaryStyle:
                                      FitTrackAmbientStyle.animatedGradient,
                                  secondaryStyle:
                                      FitTrackAmbientStyle.flowingLines,
                                  gradientColors: [
                                    AppColors.midnightNavy.withValues(
                                      alpha: 0.55,
                                    ),
                                    AppColors.darkSurfaceElevated.withValues(
                                      alpha: 0.42,
                                    ),
                                    brand.electricLime.withValues(alpha: 0.16),
                                  ],
                                  accentColor: brand.electricLime,
                                  secondaryAccentColor: AppColors.darkDataBlue,
                                  intensity: 0.62,
                                  opacity: 0.16,
                                  visible: widget.visible,
                                  borderRadius: BorderRadius.circular(
                                    AppRadii.card,
                                  ),
                                  padding: const EdgeInsets.all(
                                    AppSpacing.card,
                                  ),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      ExcludeSemantics(
                                        child: Container(
                                          width: AppSizes.compactIconWell,
                                          height: AppSizes.compactIconWell,
                                          alignment: Alignment.center,
                                          decoration: BoxDecoration(
                                            color: brand.electricLime
                                                .withValues(alpha: 0.16),
                                            borderRadius: BorderRadius.circular(
                                              AppRadii.control,
                                            ),
                                          ),
                                          child: Icon(
                                            cardioActivityTypeIcon(
                                              activity.activityType,
                                            ),
                                            size: AppIconSizes.standard,
                                            color: brand.electricLime,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: AppSpacing.md),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              activity.displayTitle,
                                              key: const Key(
                                                'cardio_details_title',
                                              ),
                                              style: theme
                                                  .textTheme
                                                  .headlineSmall
                                                  ?.copyWith(
                                                    color: brand.onSurface,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                            ),
                                            const SizedBox(
                                              height: AppSpacing.xs,
                                            ),
                                            Text(
                                              activity.exerciseSourceLabel ==
                                                      null
                                                  ? activity.activityType.label
                                                  : '${activity.exerciseSourceLabel!} library exercise · ${activity.activityType.label}',
                                              key: const Key(
                                                'cardio_details_subtitle',
                                              ),
                                              style: theme.textTheme.titleSmall
                                                  ?.copyWith(
                                                    color: brand.electricLime,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: AppSpacing.md),
                            LayoutBuilder(
                              builder: (context, constraints) {
                                const spacing = AppSpacing.sm;
                                final textScale = MediaQuery.textScalerOf(
                                  context,
                                ).scale(1);
                                final columns =
                                    constraints.maxWidth >= 560 &&
                                        textScale < 1.4
                                    ? 3
                                    : constraints.maxWidth >= 380 &&
                                          textScale < 1.5
                                    ? 2
                                    : 1;
                                final width =
                                    (constraints.maxWidth -
                                        spacing * (columns - 1)) /
                                    columns;
                                return Wrap(
                                  spacing: spacing,
                                  runSpacing: spacing,
                                  children: [
                                    SizedBox(
                                      width: width,
                                      child: _CardioMetricCard(
                                        key: const Key(
                                          'cardio_details_duration',
                                        ),
                                        label: 'Duration',
                                        value: _formatDuration(
                                          activity.durationSeconds,
                                        ),
                                        icon: Icons.schedule_outlined,
                                      ),
                                    ),
                                    SizedBox(
                                      width: width,
                                      child: _CardioMetricCard(
                                        key: const Key(
                                          'cardio_details_distance',
                                        ),
                                        label: 'Distance',
                                        value: activity.distanceKm == null
                                            ? 'Not recorded'
                                            : '${activity.distanceKm} km',
                                        icon: Icons.straighten_outlined,
                                        muted: activity.distanceKm == null,
                                      ),
                                    ),
                                    SizedBox(
                                      width: width,
                                      child: _CardioMetricCard(
                                        key: const Key(
                                          'cardio_details_calories',
                                        ),
                                        label: 'Calories burned',
                                        value:
                                            activity.caloriesBurnedKcal == null
                                            ? 'Not recorded'
                                            : '${activity.caloriesBurnedKcal} kcal',
                                        icon: Icons
                                            .local_fire_department_outlined,
                                        muted:
                                            activity.caloriesBurnedKcal == null,
                                      ),
                                    ),
                                  ],
                                );
                              },
                            ),
                            const SizedBox(height: AppSpacing.md),
                            AppCard(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  if (activity.hasExerciseReference &&
                                      activity.exerciseNameSnapshot != null)
                                    _DetailRow(
                                      label: 'Library exercise',
                                      value:
                                          '${activity.exerciseNameSnapshot!} · ${activity.exerciseSourceLabel!}',
                                      key: const Key(
                                        'cardio_details_library_exercise',
                                      ),
                                    ),
                                  _DetailRow(
                                    label: 'Date and time',
                                    value: _localDateTime(
                                      context,
                                      activity.activityAt,
                                    ),
                                    tabular: true,
                                    key: const Key('cardio_details_datetime'),
                                  ),
                                  _DetailRow(
                                    label: 'Notes',
                                    value: activity.notes?.isNotEmpty == true
                                        ? activity.notes!
                                        : 'No notes',
                                    muted: activity.notes?.isNotEmpty != true,
                                    key: const Key('cardio_details_notes'),
                                  ),
                                  _DetailRow(
                                    label: 'Last updated',
                                    value: MaterialLocalizations.of(context)
                                        .formatMediumDate(
                                          activity.updatedAt.toLocal(),
                                        ),
                                    tabular: true,
                                    isLast: true,
                                    key: const Key('cardio_details_updated'),
                                  ),
                                ],
                              ),
                            ),
                            if (_error != null) ...[
                              const SizedBox(height: AppSpacing.md),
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
                                      AppSpacing.md,
                                    ),
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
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
                                            _error!,
                                            key: const Key(
                                              'cardio_details_error',
                                            ),
                                            style: theme.textTheme.bodyMedium
                                                ?.copyWith(
                                                  color:
                                                      colors.onErrorContainer,
                                                ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
      ),
      bottomNavigationBar: !_loading && activity != null && !_missing
          ? SafeArea(
              child: Center(
                heightFactor: 1,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: AppSizes.pageContentReading,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      AppSpacing.sm,
                      AppSpacing.lg,
                      AppSpacing.md,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            key: const Key('edit_cardio_detail'),
                            onPressed: _busy ? null : _edit,
                            icon: const ExcludeSemantics(
                              child: Icon(
                                Icons.edit_outlined,
                                size: AppIconSizes.standard,
                              ),
                            ),
                            label: const Text('Edit'),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: FilledButton.icon(
                            key: const Key('delete_cardio_detail'),
                            style: FilledButton.styleFrom(
                              backgroundColor: colors.error,
                              foregroundColor: colors.onError,
                            ),
                            onPressed: _busy ? null : _delete,
                            icon: _busy
                                ? SizedBox.square(
                                    dimension: AppIconSizes.small,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: colors.onError,
                                    ),
                                  )
                                : const ExcludeSemantics(
                                    child: Icon(
                                      Icons.delete_outline,
                                      size: AppIconSizes.standard,
                                    ),
                                  ),
                            label: Text(_busy ? 'Deleting…' : 'Delete'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            )
          : null,
    );
  }
}

class _CardioMetricCard extends StatelessWidget {
  const _CardioMetricCard({
    required this.label,
    required this.value,
    required this.icon,
    this.muted = false,
    super.key,
  });

  final String label;
  final String value;
  final IconData icon;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = theme.extension<AppSurfaceColors>();
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: surfaces?.raised ?? colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(AppRadii.control),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ExcludeSemantics(
                child: Icon(
                  icon,
                  size: AppIconSizes.small,
                  color: colors.primary,
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  label,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            value,
            style: muted
                ? theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  )
                : AppTypography.metricCompact(theme.brightness),
          ),
        ],
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.label,
    required this.value,
    this.tabular = false,
    this.muted = false,
    this.isLast = false,
    super.key,
  });

  final String label;
  final String value;
  final bool tabular;
  final bool muted;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: EdgeInsets.only(bottom: isLast ? 0 : AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.labelMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            value,
            style: theme.textTheme.bodyLarge?.copyWith(
              color: muted ? colors.onSurfaceVariant : colors.onSurface,
              fontFeatures: tabular
                  ? const [FontFeature.tabularFigures()]
                  : null,
            ),
          ),
        ],
      ),
    );
  }
}

String _localDateTime(BuildContext context, DateTime dateTime) {
  final local = dateTime.toLocal();
  return '${MaterialLocalizations.of(context).formatMediumDate(local)} · '
      '${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(local))}';
}

String _formatDuration(int seconds) {
  final hours = seconds ~/ 3600;
  final minutes = (seconds % 3600) ~/ 60;
  final remaining = seconds % 60;
  if (hours > 0) return '${hours}h ${minutes}m ${remaining}s';
  if (minutes > 0) return '${minutes}m ${remaining}s';
  return '${remaining}s';
}
