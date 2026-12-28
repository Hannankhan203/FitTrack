import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../core/theme/app_typography.dart';
import '../../../shared/widgets/app_action_button.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/section_header.dart';
import '../domain/daily_step_record.dart';
import '../domain/daily_steps_repository.dart';
import 'automatic_step_tracker_controller.dart';
import 'automatic_step_tracker_scope.dart';
import 'daily_steps_record_form_page.dart';
import 'step_formatters.dart';

class StepRecordDetailsPage extends StatefulWidget {
  const StepRecordDetailsPage({
    required this.repository,
    required this.record,
    this.trackingController,
    super.key,
  });

  final DailyStepsRepository repository;
  final DailyStepRecord record;
  final AutomaticStepTrackerController? trackingController;

  @override
  State<StepRecordDetailsPage> createState() => _StepRecordDetailsPageState();
}

class _StepRecordDetailsPageState extends State<StepRecordDetailsPage> {
  bool _deleting = false;
  String? _error;
  AutomaticStepTrackerController? _trackingController;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _trackingController =
        widget.trackingController ?? AutomaticStepTrackerScope.maybeOf(context);
  }

  Future<void> _edit() async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => DailyStepsRecordFormPage(
          repository: widget.repository,
          initialDate: widget.record.calendarDate,
          requireExistingRecord: true,
          trackingController: _trackingController,
        ),
      ),
    );
    if (!mounted) return;
    if (changed == true) Navigator.of(context).pop(true);
  }

  Future<void> _delete() async {
    if (_deleting) return;
    final colors = Theme.of(context).colorScheme;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        insetPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.lg,
        ),
        title: const Text('Delete step record?'),
        content: const Text(
          'This saved day will be removed from your step history.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: colors.error,
              foregroundColor: colors.onError,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    setState(() {
      _deleting = true;
      _error = null;
    });
    final DailyStepsResult<void> result;
    try {
      result = await widget.repository.delete(
        widget.record.id,
        expectedUpdatedAt: widget.record.updatedAt,
      );
    } on Object {
      if (!mounted) return;
      setState(() {
        _deleting = false;
        _error = _failureMessage(DailyStepsFailureKind.unexpected);
      });
      return;
    }
    if (!mounted) return;
    switch (result) {
      case DailyStepsSuccess<void>():
        final tracker = _trackingController;
        if (tracker != null) {
          await tracker.notifyManualDeleteSucceeded(
            ownerUserId: widget.record.ownerUserId,
            calendarDate: widget.record.calendarDate,
          );
          if (!mounted) return;
        }
        Navigator.of(context).pop(true);
      case DailyStepsFailure<void>(:final kind):
        if (kind == DailyStepsFailureKind.notFound ||
            kind == DailyStepsFailureKind.conflict) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'This record changed or was removed. History refreshed.',
              ),
            ),
          );
          Navigator.of(context).pop(true);
          return;
        }
        setState(() {
          _deleting = false;
          _error = _failureMessage(kind);
        });
    }
  }

  String _failureMessage(DailyStepsFailureKind kind) => switch (kind) {
    DailyStepsFailureKind.unauthenticated =>
      'Sign in again before deleting this record.',
    DailyStepsFailureKind.permissionDenied ||
    DailyStepsFailureKind.ownershipMismatch =>
      'This record is unavailable for the current account.',
    DailyStepsFailureKind.notFound => 'This record has already been removed.',
    DailyStepsFailureKind.invalidData => 'This saved record could not be read.',
    DailyStepsFailureKind.conflict =>
      'This record changed. Refresh history before trying again.',
    DailyStepsFailureKind.unavailable || DailyStepsFailureKind.unexpected =>
      'The record could not be deleted. Retry when ready.',
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final record = widget.record;
    final date = DateTime(
      record.calendarDate.year,
      record.calendarDate.month,
      record.calendarDate.day,
    );
    return Scaffold(
      appBar: AppBar(
        title: const Text('Step record'),
        actions: [
          IconButton(
            key: const Key('edit_step_history_record'),
            tooltip: 'Edit step record',
            onPressed: _deleting ? null : _edit,
            icon: const Icon(Icons.edit_outlined),
          ),
          IconButton(
            key: const Key('delete_step_history_record'),
            tooltip: 'Delete step record',
            onPressed: _deleting ? null : _delete,
            icon: _deleting
                ? const SizedBox.square(
                    dimension: AppIconSizes.standard,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.delete_outline),
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: AppSizes.pageContentCompact,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SectionHeader(
                          title: 'Step record details',
                          leading: ExcludeSemantics(
                            child: Icon(
                              record.stepCount == 0
                                  ? Icons.do_not_step_outlined
                                  : Icons.directions_walk_outlined,
                              size: AppIconSizes.standard,
                              color: colors.primary,
                            ),
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        Text(
                          'Recorded date',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          MaterialLocalizations.of(context)
                              .formatFullDate(date),
                          key: const Key('step_record_details_date'),
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        Text(
                          'Steps',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          '${formatStepCount(record.stepCount)} steps',
                          key: const Key('step_record_details_count'),
                          style: AppTypography.metricLarge(theme.brightness)
                              .copyWith(
                                color: record.stepCount == 0
                                    ? colors.onSurfaceVariant
                                    : colors.primary,
                              ),
                        ),
                        if (record.stepCount == 0) ...[
                          const SizedBox(height: AppSpacing.xs),
                          Text(
                            'This is a saved zero-step entry.',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                        const SizedBox(height: AppSpacing.md),
                        Text(
                          'Recording source',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          _sourceLabel(record.source),
                          key: const Key('step_record_details_source'),
                          style: theme.textTheme.bodyLarge,
                        ),
                      ],
                    ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: AppSpacing.md),
                    Semantics(
                      container: true,
                      liveRegion: true,
                      child: DecoratedBox(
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
                                  _error!,
                                  key: const Key('step_record_details_error'),
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: colors.onErrorContainer,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: AppSpacing.lg),
                  AppActionButton(
                    key: const Key('edit_step_record_button'),
                    label: 'Edit record',
                    leadingIcon: Icons.edit_outlined,
                    expand: true,
                    onPressed: _deleting ? null : _edit,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  AppActionButton(
                    label: _deleting ? 'Deleting…' : 'Delete record',
                    leadingIcon: Icons.delete_outline,
                    variant: AppButtonVariant.destructive,
                    isLoading: _deleting,
                    expand: true,
                    onPressed: _deleting ? null : _delete,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

String _sourceLabel(StepRecordingSource source) => switch (source) {
  StepRecordingSource.manual => 'Manual',
  StepRecordingSource.device => 'Device',
  StepRecordingSource.healthIntegration => 'Health integration',
};
