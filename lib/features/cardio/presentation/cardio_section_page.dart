import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../domain/cardio_activity.dart';
import '../domain/cardio_activity_repository.dart';
import 'cardio_activity_form_page.dart';
import 'cardio_repository_scope.dart';

/// Small cardio entry point with only the latest item; Prompt 03 owns history.
class CardioSectionPage extends StatefulWidget {
  const CardioSectionPage({this.repository, super.key});

  final CardioActivityRepository? repository;

  @override
  State<CardioSectionPage> createState() => _CardioSectionPageState();
}

class _CardioSectionPageState extends State<CardioSectionPage> {
  CardioActivityRepository? _repository;
  CardioActivity? _latest;
  bool _started = false;
  bool _loading = false;
  bool _deleting = false;
  String? _error;
  String? _deleteError;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _repository = widget.repository ?? CardioRepositoryScope.maybeOf(context);
      if (_repository != null) {
        _loadLatest();
      }
    }
  }

  Future<void> _loadLatest() async {
    final repository = _repository;
    if (repository == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    final result = await repository.list(limit: 1);
    if (!mounted) return;
    switch (result) {
      case CardioSuccess<List<CardioActivity>>(:final value):
        setState(() {
          _latest = value.isEmpty ? null : value.first;
          _loading = false;
        });
      case CardioFailure<List<CardioActivity>>(:final kind):
        setState(() {
          _loading = false;
          _error = _failureMessage(kind);
        });
    }
  }

  Future<void> _openForm({CardioActivity? activity}) async {
    final repository = _repository;
    if (repository == null || _deleting) return;
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => CardioActivityFormPage(
          repository: repository,
          activityId: activity?.id,
        ),
      ),
    );
    if (!mounted || saved != true) return;
    await _loadLatest();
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

  Future<void> _deleteLatest(CardioActivity activity) async {
    final repository = _repository;
    if (repository == null || _deleting) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete cardio activity?'),
        content: Text(
          'This will remove “${activity.title ?? activity.activityType.label}”.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('confirm_delete_cardio_activity'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _deleting = true;
      _error = null;
      _deleteError = null;
    });
    final result = await repository.delete(activity.id);
    if (!mounted) return;
    switch (result) {
      case CardioSuccess<void>():
        setState(() {
          _latest = null;
          _deleting = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Cardio activity deleted.')),
        );
      case CardioFailure<void>(:final kind):
        setState(() {
          _deleting = false;
          _deleteError = _failureMessage(kind);
        });
    }
  }

  String _failureMessage(CardioFailureKind kind) => switch (kind) {
    CardioFailureKind.unauthenticated =>
      'Sign in again to manage cardio activities.',
    CardioFailureKind.permissionDenied || CardioFailureKind.ownershipMismatch =>
      'Your account changed. Reopen Cardio to continue.',
    CardioFailureKind.notFound =>
      'This activity is no longer available. Refresh to check again.',
    CardioFailureKind.invalidData =>
      'Saved cardio activity data could not be read.',
    CardioFailureKind.conflict =>
      'This activity changed elsewhere. Refresh before trying again.',
    CardioFailureKind.unavailable || CardioFailureKind.unexpected =>
      'Cardio activities are temporarily unavailable. Please retry.',
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final repository = _repository;
    return Scaffold(
      appBar: AppBar(title: const Text('Cardio')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: CustomScrollView(
              key: const Key('cardio_section_scroll'),
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  sliver: SliverList.list(
                    children: [
                      Text(
                        'Cardio activities',
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        'Record cardio separately from strength workouts. Add duration, optional distance, and calories only when you have them.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      FilledButton.icon(
                        key: const Key('log_cardio_activity'),
                        onPressed: repository == null || _deleting
                            ? null
                            : () => _openForm(),
                        icon: const Icon(Icons.add),
                        label: const Text('Log cardio activity'),
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      if (repository == null)
                        _MessageCard(
                          key: const Key('cardio_unavailable_state'),
                          icon: Icons.cloud_off_outlined,
                          title: 'Cardio recording is unavailable',
                          message: 'Connect to an available FitTrack account service to save cardio activities.',
                        )
                      else if (_loading)
                        const Padding(
                          padding: EdgeInsets.all(AppSpacing.xl),
                          child: Center(child: CircularProgressIndicator()),
                        )
                      else if (_error != null) ...[
                        _MessageCard(
                          key: const Key('cardio_load_error'),
                          icon: Icons.sync_problem_outlined,
                          title: 'Could not load your latest activity',
                          message: _error!,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        OutlinedButton.icon(
                          key: const Key('retry_cardio_load'),
                          onPressed: _loadLatest,
                          icon: const Icon(Icons.refresh),
                          label: const Text('Retry'),
                        ),
                      ] else if (_latest == null)
                        _MessageCard(
                          key: const Key('cardio_empty_state'),
                          icon: Icons.directions_run_outlined,
                          title: 'No cardio activities yet',
                          message: 'Your saved activity will appear here. No distance or calorie values are added unless you enter them.',
                        )
                      else ...[
                        if (_deleteError != null) ...[
                          _MessageCard(
                            key: const Key('cardio_delete_error'),
                            icon: Icons.sync_problem_outlined,
                            title: 'Could not delete this activity',
                            message: _deleteError!,
                          ),
                          const SizedBox(height: AppSpacing.sm),
                        ],
                        Text(
                          'Latest activity',
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        _LatestActivityCard(
                          activity: _latest!,
                          busy: _deleting,
                          onEdit: () => _openForm(activity: _latest),
                          onDelete: () => _deleteLatest(_latest!),
                        ),
                        if (_deleting) ...[
                          const SizedBox(height: AppSpacing.sm),
                          const LinearProgressIndicator(),
                        ],
                      ],
                    ],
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

class _LatestActivityCard extends StatelessWidget {
  const _LatestActivityCard({
    required this.activity,
    required this.busy,
    required this.onEdit,
    required this.onDelete,
  });

  final CardioActivity activity;
  final bool busy;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final localDate = activity.activityAt.toLocal();
    final dateLabel = MaterialLocalizations.of(context)
        .formatMediumDate(localDate);
    final timeLabel = MaterialLocalizations.of(context)
        .formatTimeOfDay(TimeOfDay.fromDateTime(localDate));
    final details = <String>[
      _formatDuration(activity.durationSeconds),
      if (activity.distanceKm != null) '${activity.distanceKm!.toString()} km',
      if (activity.caloriesBurnedKcal != null)
        '${activity.caloriesBurnedKcal} kcal manually recorded',
    ];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.directions_run_outlined,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        activity.title ?? activity.activityType.label,
                        key: const Key('latest_cardio_title'),
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(activity.activityType.label),
                      Text('$dateLabel · $timeLabel'),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(details.join(' · '), key: const Key('latest_cardio_details')),
            if (activity.notes != null) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(activity.notes!),
            ],
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.sm,
              children: [
                OutlinedButton.icon(
                  key: const Key('edit_latest_cardio'),
                  onPressed: busy ? null : onEdit,
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Edit'),
                ),
                TextButton.icon(
                  key: const Key('delete_latest_cardio'),
                  onPressed: busy ? null : onDelete,
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Delete'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MessageCard extends StatelessWidget {
  const _MessageCard({
    required this.icon,
    required this.title,
    required this.message,
    super.key,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        children: [
          Icon(icon, size: 36, color: Theme.of(context).colorScheme.primary),
          const SizedBox(height: AppSpacing.sm),
          Text(title, textAlign: TextAlign.center),
          const SizedBox(height: AppSpacing.xs),
          Text(
            message,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    ),
  );
}

String _formatDuration(int seconds) {
  final hours = seconds ~/ 3600;
  final minutes = (seconds % 3600) ~/ 60;
  final remainingSeconds = seconds % 60;
  if (hours > 0) return '${hours}h ${minutes}m ${remainingSeconds}s';
  if (minutes > 0) return '${minutes}m ${remainingSeconds}s';
  return '${remainingSeconds}s';
}
