import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../domain/daily_step_record.dart';
import '../domain/daily_steps_repository.dart';
import 'daily_steps_record_form_page.dart';
import 'step_formatters.dart';

class StepRecordDetailsPage extends StatefulWidget {
  const StepRecordDetailsPage({
    required this.repository,
    required this.record,
    super.key,
  });

  final DailyStepsRepository repository;
  final DailyStepRecord record;

  @override
  State<StepRecordDetailsPage> createState() => _StepRecordDetailsPageState();
}

class _StepRecordDetailsPageState extends State<StepRecordDetailsPage> {
  bool _deleting = false;
  String? _error;

  Future<void> _edit() async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => DailyStepsRecordFormPage(
          repository: widget.repository,
          initialDate: widget.record.calendarDate,
          requireExistingRecord: true,
        ),
      ),
    );
    if (!mounted) return;
    if (changed == true) Navigator.of(context).pop(true);
  }

  Future<void> _delete() async {
    if (_deleting) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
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
    final result = await widget.repository.delete(
      widget.record.id,
      expectedUpdatedAt: widget.record.updatedAt,
    );
    if (!mounted) return;
    switch (result) {
      case DailyStepsSuccess<void>():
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
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.delete_outline),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Recorded date',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    MaterialLocalizations.of(context).formatFullDate(date),
                    key: const Key('step_record_details_date'),
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Text('Steps', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    '${formatStepCount(record.stepCount)} steps',
                    key: const Key('step_record_details_count'),
                    style: Theme.of(context).textTheme.displaySmall,
                  ),
                  if (record.stepCount == 0)
                    const Text('This is a saved zero-step entry.'),
                  const SizedBox(height: AppSpacing.lg),
                  Text(
                    'Recording source',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    _sourceLabel(record.source),
                    key: const Key('step_record_details_source'),
                  ),
                ],
              ),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: AppSpacing.md),
            Text(
              _error!,
              key: const Key('step_record_details_error'),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          FilledButton.icon(
            key: const Key('edit_step_record_button'),
            onPressed: _deleting ? null : _edit,
            icon: const Icon(Icons.edit_outlined),
            label: const Text('Edit record'),
          ),
          OutlinedButton.icon(
            onPressed: _deleting ? null : _delete,
            icon: const Icon(Icons.delete_outline),
            label: const Text('Delete record'),
          ),
        ],
      ),
    );
  }
}

String _sourceLabel(StepRecordingSource source) => switch (source) {
  StepRecordingSource.manual => 'Manual',
  StepRecordingSource.device => 'Device',
  StepRecordingSource.healthIntegration => 'Health integration',
};
