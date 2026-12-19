import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../domain/cardio_activity.dart';
import '../domain/cardio_activity_repository.dart';
import 'cardio_activity_form_page.dart';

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
    super.key,
  });

  final CardioActivityRepository repository;
  final String activityId;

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
    final result = await widget.repository.get(widget.activityId);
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
    if (!mounted || _activity == null) return;
    Navigator.of(context).pop(CardioActivityDetailsResult.updated(_activity!));
  }

  Future<void> _delete() async {
    if (_busy || _activity == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete cardio activity?'),
        content: Text(
          'This will remove “${_activity!.displayTitle}”.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('confirm_delete_cardio_detail'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final result = await widget.repository.delete(widget.activityId);
    if (!mounted) return;
    switch (result) {
      case CardioSuccess<void>():
        Navigator.of(context)
            .pop(CardioActivityDetailsResult.deleted(_activity!));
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
    return Scaffold(
      appBar: AppBar(title: const Text('Activity details')),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _missing || activity == null
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.info_outline, size: 40),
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
                      ),
                      const SizedBox(height: AppSpacing.md),
                      FilledButton.icon(
                        key: const Key('back_to_cardio_history'),
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.arrow_back),
                        label: const Text('Back to history'),
                      ),
                    ],
                  ),
                ),
              )
            : CustomScrollView(
                key: const Key('cardio_details_scroll'),
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    sliver: SliverList.list(
                      children: [
                        Text(
                          activity.displayTitle,
                          key: const Key('cardio_details_title'),
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          activity.exerciseSourceLabel == null
                              ? activity.activityType.label
                              : '${activity.exerciseSourceLabel!} library exercise · ${activity.activityType.label}',
                          key: const Key('cardio_details_subtitle'),
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: theme.colorScheme.primary,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        if (activity.hasExerciseReference &&
                            activity.exerciseNameSnapshot != null)
                          _DetailRow(
                            label: 'Library exercise',
                            value:
                                '${activity.exerciseNameSnapshot!} · ${activity.exerciseSourceLabel!}',
                            key: const Key('cardio_details_library_exercise'),
                          ),
                        _DetailRow(
                          label: 'Date and time',
                          value: _localDateTime(context, activity.activityAt),
                          key: const Key('cardio_details_datetime'),
                        ),
                        _DetailRow(
                          label: 'Duration',
                          value: _formatDuration(activity.durationSeconds),
                          key: const Key('cardio_details_duration'),
                        ),
                        _DetailRow(
                          label: 'Distance',
                          value: activity.distanceKm == null
                              ? 'Not recorded'
                              : '${activity.distanceKm} km',
                          key: const Key('cardio_details_distance'),
                        ),
                        _DetailRow(
                          label: 'Calories burned',
                          value: activity.caloriesBurnedKcal == null
                              ? 'Not recorded'
                              : '${activity.caloriesBurnedKcal} kcal',
                          key: const Key('cardio_details_calories'),
                        ),
                        _DetailRow(
                          label: 'Notes',
                          value: activity.notes?.isNotEmpty == true
                              ? activity.notes!
                              : 'No notes',
                          key: const Key('cardio_details_notes'),
                        ),
                        _DetailRow(
                          label: 'Last updated',
                          value: MaterialLocalizations.of(context)
                              .formatMediumDate(activity.updatedAt.toLocal()),
                          key: const Key('cardio_details_updated'),
                        ),
                        if (_error != null) ...[
                          const SizedBox(height: AppSpacing.md),
                          Text(
                            _error!,
                            key: const Key('cardio_details_error'),
                            style: TextStyle(color: theme.colorScheme.error),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
      ),
      bottomNavigationBar: !_loading && activity != null && !_missing
          ? SafeArea(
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
                        icon: const Icon(Icons.edit_outlined),
                        label: const Text('Edit'),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: FilledButton.icon(
                        key: const Key('delete_cardio_detail'),
                        onPressed: _busy ? null : _delete,
                        icon: _busy
                            ? const SizedBox.square(
                                dimension: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.delete_outline),
                        label: Text(_busy ? 'Deleting…' : 'Delete'),
                      ),
                    ),
                  ],
                ),
              ),
            )
          : null,
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.label, required this.value, super.key});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.labelLarge?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(value, style: theme.textTheme.bodyLarge),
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
