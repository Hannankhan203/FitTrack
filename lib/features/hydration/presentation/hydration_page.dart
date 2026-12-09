import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../domain/hydration_entry.dart';
import '../domain/hydration_goal.dart';
import '../domain/hydration_repository.dart';
import '../domain/hydration_values.dart';
import 'hydration_history_page.dart';
import 'hydration_repository_scope.dart';

const _amountPresets = [150, 250, 350, 500, 750];

class HydrationPage extends StatefulWidget {
  const HydrationPage({
    this.entryRepository,
    this.goalRepository,
    this.initialDate,
    super.key,
  });

  final HydrationEntryRepository? entryRepository;
  final HydrationGoalRepository? goalRepository;
  final DateTime? initialDate;

  @override
  State<HydrationPage> createState() => _HydrationPageState();
}

class _HydrationPageState extends State<HydrationPage> {
  late final TextEditingController _amountController = TextEditingController();
  HydrationEntryRepository? _entries;
  HydrationGoalRepository? _goals;
  late DateTime _selectedDate = widget.initialDate == null
      ? _today
      : DateTime(
          widget.initialDate!.year,
          widget.initialDate!.month,
          widget.initialDate!.day,
        );
  List<HydrationEntry> _dayEntries = const [];
  HydrationGoal? _goal;
  bool _loading = true;
  bool _savingEntry = false;
  bool _savingGoal = false;
  String? _loadError;
  String? _entryError;
  String? _goalError;
  String? _goalLoadError;
  String? _amountError;
  int? _pendingGoalTarget;
  final Map<String, int> _pendingEditAmounts = {};
  int _request = 0;

  static DateTime get _today {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _entries ??=
        widget.entryRepository ?? HydrationRepositoryScope.entriesOf(context);
    _goals ??=
        widget.goalRepository ?? HydrationRepositoryScope.goalsOf(context);
    if (_request == 0) _load();
  }

  @override
  void dispose() {
    _amountController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final request = ++_request;
    final entries = _entries;
    final goals = _goals;
    if (entries == null || goals == null) {
      setState(() {
        _loading = false;
        _loadError = 'Hydration is unavailable until you are signed in.';
      });
      return;
    }
    setState(() {
      _loading = true;
      _loadError = null;
    });
    final values = await Future.wait<Object>([
      entries.getForDate(_selectedDate),
      goals.getCurrent(),
    ]);
    if (!mounted || request != _request) return;
    final entryResult = values[0] as HydrationResult<List<HydrationEntry>>;
    final goalResult = values[1] as HydrationResult<HydrationGoal?>;
    if (entryResult is HydrationFailure<List<HydrationEntry>>) {
      setState(() {
        _loading = false;
        _loadError = _message(entryResult.kind);
      });
      return;
    }
    final daily = (entryResult as HydrationSuccess<List<HydrationEntry>>).value;
    final goal = goalResult is HydrationSuccess<HydrationGoal?>
        ? goalResult.value
        : null;
    setState(() {
      _dayEntries = List.unmodifiable(daily);
      _goal = goal;
      _goalLoadError = goalResult is HydrationFailure<HydrationGoal?>
          ? _message(goalResult.kind)
          : null;
      _loading = false;
      _loadError = null;
    });
  }

  String _message(HydrationFailureKind kind) => switch (kind) {
    HydrationFailureKind.unauthenticated =>
      'Sign in again to manage hydration.',
    HydrationFailureKind.permissionDenied ||
    HydrationFailureKind.ownershipMismatch =>
      'Hydration is unavailable for the current account.',
    HydrationFailureKind.notFound =>
      'This hydration entry is no longer available.',
    HydrationFailureKind.invalidData =>
      'Saved hydration data could not be read.',
    HydrationFailureKind.conflict =>
      'This item changed elsewhere. Refresh and try again.',
    HydrationFailureKind.unavailable || HydrationFailureKind.unexpected =>
      'Hydration is temporarily unavailable. Please retry.',
  };

  void _selectPreset(int value) {
    _amountController.text = '$value';
    setState(() => _amountError = null);
  }

  Future<void> _addEntry() async {
    if (_savingEntry || _loading) return;
    final amount = int.tryParse(_amountController.text.trim());
    if (amount == null || amount < 1 || amount > maxHydrationEntryMl) {
      setState(() => _amountError = 'Enter a whole amount from 1 to 5,000 ml.');
      return;
    }
    final repository = _entries;
    if (repository == null) return;
    setState(() {
      _savingEntry = true;
      _entryError = null;
      _amountError = null;
    });
    final result = await repository.create(
      HydrationEntryDraft(
        amountMl: amount,
        consumedDate: _selectedDate,
        consumedAt: DateTime.now(),
      ),
    );
    if (!mounted) return;
    setState(() => _savingEntry = false);
    if (result is HydrationFailure<HydrationEntry>) {
      setState(() => _entryError = _message(result.kind));
      return;
    }
    _amountController.clear();
    await _load();
    if (mounted) _showMessage('Water intake logged.');
  }

  Future<void> _editEntry(HydrationEntry entry) async {
    final amount = await showDialog<int>(
      context: context,
      builder: (_) => _AmountDialog(
        title: 'Edit water entry',
        initialAmount: _pendingEditAmounts[entry.id] ?? entry.amountMl,
        saveLabel: 'Save amount',
      ),
    );
    if (amount == null || !mounted) return;
    _pendingEditAmounts[entry.id] = amount;
    final repository = _entries;
    if (repository == null || _savingEntry) return;
    setState(() {
      _savingEntry = true;
      _entryError = null;
    });
    final result = await repository.update(
      entry.id,
      HydrationEntryDraft.editing(entry, amountMl: amount),
      expectedUpdatedAt: entry.updatedAt,
    );
    if (!mounted) return;
    setState(() => _savingEntry = false);
    if (result is HydrationFailure<HydrationEntry>) {
      setState(() => _entryError = _message(result.kind));
      return;
    }
    _pendingEditAmounts.remove(entry.id);
    await _load();
    if (mounted) _showMessage('Water entry updated.');
  }

  Future<void> _deleteEntry(HydrationEntry entry) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete water entry?'),
        content: Text('Remove ${entry.amountMl} ml from this day?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || _savingEntry) return;
    final repository = _entries;
    if (repository == null) return;
    setState(() {
      _savingEntry = true;
      _entryError = null;
    });
    final result = await repository.delete(
      entry.id,
      expectedUpdatedAt: entry.updatedAt,
    );
    if (!mounted) return;
    setState(() => _savingEntry = false);
    if (result is HydrationFailure<void>) {
      setState(() => _entryError = _message(result.kind));
      return;
    }
    await _load();
    if (mounted) _showMessage('Water entry deleted.');
  }

  Future<void> _manageGoal() async {
    if (_savingGoal) return;
    final target = await showDialog<int>(
      context: context,
      builder: (_) => _AmountDialog(
        title: _goal == null ? 'Set daily water goal' : 'Edit daily water goal',
        initialAmount: _pendingGoalTarget ?? _goal?.targetMl,
        maxAmount: maxHydrationGoalMl,
        saveLabel: _goal == null ? 'Set goal' : 'Save goal',
      ),
    );
    if (target == null || !mounted) return;
    _pendingGoalTarget = target;
    final repository = _goals;
    if (repository == null) return;
    setState(() {
      _savingGoal = true;
      _goalError = null;
    });
    final current = _goal;
    final result = current == null
        ? await repository.create(HydrationGoalDraft(targetMl: target))
        : await repository.update(
            HydrationGoalDraft(targetMl: target),
            expectedUpdatedAt: current.updatedAt,
          );
    if (!mounted) return;
    setState(() => _savingGoal = false);
    if (result is HydrationFailure<HydrationGoal>) {
      setState(() => _goalError = _message(result.kind));
      return;
    }
    _pendingGoalTarget = null;
    await _load();
    if (mounted) {
      _showMessage(
        current == null ? 'Daily water goal set.' : 'Daily water goal updated.',
      );
    }
  }

  Future<void> _chooseDate() async {
    final selected = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2000),
      lastDate: _today,
      helpText: 'Choose hydration date',
    );
    if (selected == null || !mounted) return;
    setState(
      () =>
          _selectedDate = DateTime(selected.year, selected.month, selected.day),
    );
    await _load();
  }

  void _changeDate(int days) {
    final next = _selectedDate.add(Duration(days: days));
    if (next.isAfter(_today)) return;
    setState(() => _selectedDate = next);
    _load();
  }

  void _showMessage(String message) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  @override
  Widget build(BuildContext context) {
    final totalMl = _dayEntries.fold<int>(
      0,
      (sum, entry) => sum + entry.amountMl,
    );
    return Scaffold(
      appBar: AppBar(
        title: const Text('Hydration'),
        actions: [
          IconButton(
            key: const Key('hydration_open_history'),
            tooltip: 'Hydration history',
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute<void>(
                builder: (_) => HydrationHistoryPage(
                  repository: _entries,
                  goalRepository: _goals,
                ),
              ),
            ),
            icon: const Icon(Icons.history),
          ),
          IconButton(
            key: const Key('hydration_refresh'),
            tooltip: 'Refresh hydration',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _load,
          child: SingleChildScrollView(
            key: const Key('hydration_scroll'),
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _dateSelector(context),
                const SizedBox(height: AppSpacing.md),
                if (_loading)
                  const Center(
                    child: Padding(
                      padding: EdgeInsets.all(28),
                      child: CircularProgressIndicator(
                        key: Key('hydration_loading'),
                      ),
                    ),
                  )
                else if (_loadError != null)
                  _ErrorCard(message: _loadError!, onRetry: _load)
                else ...[
                  _summaryCard(totalMl),
                  const SizedBox(height: AppSpacing.md),
                  _goalCard(),
                  const SizedBox(height: AppSpacing.md),
                  _entryForm(),
                  const SizedBox(height: AppSpacing.lg),
                  _entriesSection(),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _dateSelector(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xs,
      ),
      child: Row(
        children: [
          IconButton(
            key: const Key('hydration_previous_day'),
            tooltip: 'Previous day',
            onPressed: () => _changeDate(-1),
            icon: const Icon(Icons.chevron_left),
          ),
          Expanded(
            child: TextButton.icon(
              key: const Key('hydration_select_date'),
              onPressed: _chooseDate,
              icon: const Icon(Icons.calendar_month_outlined),
              label: Text(
                _dateLabel(context, _selectedDate),
                textAlign: TextAlign.center,
              ),
            ),
          ),
          IconButton(
            key: const Key('hydration_next_day'),
            tooltip: 'Next day',
            onPressed: _selectedDate.isBefore(_today)
                ? () => _changeDate(1)
                : null,
            icon: const Icon(Icons.chevron_right),
          ),
        ],
      ),
    ),
  );

  Widget _summaryCard(int totalMl) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final goal = _goal;
    final progress = goal == null
        ? null
        : HydrationGoalProgress.calculate(
            consumedMl: totalMl,
            targetMl: goal.targetMl,
          );
    return Card(
      color: colors.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Water consumed', style: theme.textTheme.titleMedium),
            const SizedBox(height: AppSpacing.xs),
            Text(
              '$totalMl ml',
              key: const Key('hydration_total'),
              style: theme.textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(
              '${_dayEntries.length} ${_dayEntries.length == 1 ? 'entry' : 'entries'}',
              key: const Key('hydration_entry_count'),
            ),
            if (goal != null) ...[
              const SizedBox(height: AppSpacing.md),
              LinearProgressIndicator(
                value: progress!.visualProgress,
                semanticsLabel:
                    'Water goal progress: $totalMl of ${goal.targetMl} ml',
                semanticsValue: _percentage(progress.visualProgress * 100),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text('$totalMl of ${goal.targetMl} ml goal'),
              Text('${_percentage(progress.achievedPercent!)}% achieved'),
            ],
          ],
        ),
      ),
    );
  }

  Widget _goalCard() => Card(
    child: ListTile(
      leading: const Icon(Icons.flag_outlined),
      title: const Text('Daily goal'),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(_goal == null ? 'Not set' : '${_goal!.targetMl} ml'),
          if (_goalError != null)
            Text(
              _goalError!,
              key: const Key('hydration_goal_error'),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          if (_goalLoadError != null)
            Text(
              'Daily goal unavailable. ${_goalLoadError!}',
              key: const Key('hydration_goal_load_error'),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
      trailing: _savingGoal
          ? const SizedBox(
              key: Key('hydration_goal_saving'),
              width: 24,
              height: 24,
              child: CircularProgressIndicator(),
            )
          : TextButton(
              key: const Key('hydration_manage_goal'),
              onPressed: _manageGoal,
              child: Text(_goal == null ? 'Set' : 'Edit'),
            ),
      onTap: _savingGoal ? null : _manageGoal,
    ),
  );

  Widget _entryForm() => Card(
    child: Padding(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Add water', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: AppSpacing.xs),
          const Text('Choose an amount or enter millilitres.'),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final amount in _amountPresets)
                ActionChip(
                  key: Key('hydration_preset_$amount'),
                  label: Text('$amount ml'),
                  onPressed: _savingEntry ? null : () => _selectPreset(amount),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            key: const Key('hydration_amount_input'),
            controller: _amountController,
            enabled: !_savingEntry,
            keyboardType: const TextInputType.numberWithOptions(
              decimal: false,
              signed: false,
            ),
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _addEntry(),
            onChanged: (_) {
              if (_amountError != null) setState(() => _amountError = null);
            },
            decoration: InputDecoration(
              labelText: 'Amount (ml)',
              hintText: 'For example, 300',
              errorText: _amountError,
              suffixText: 'ml',
              border: const OutlineInputBorder(),
            ),
          ),
          if (_entryError != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              _entryError!,
              key: const Key('hydration_entry_error'),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          FilledButton.icon(
            key: const Key('hydration_add_entry'),
            onPressed: _savingEntry ? null : _addEntry,
            icon: _savingEntry
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.add),
            label: Text(_savingEntry ? 'Saving…' : 'Log water'),
          ),
        ],
      ),
    ),
  );

  Widget _entriesSection() {
    if (_dayEntries.isEmpty) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(AppSpacing.lg),
          child: Column(
            children: [
              Icon(Icons.water_drop_outlined),
              SizedBox(height: AppSpacing.sm),
              Text(
                'No water entries for this day.',
                key: Key('hydration_empty'),
              ),
            ],
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Entries', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: AppSpacing.sm),
        for (final entry in _dayEntries)
          Card(
            child: ListTile(
              key: Key('hydration_entry_${entry.id}'),
              leading: const Icon(Icons.water_drop_outlined),
              title: Text('${entry.amountMl} ml'),
              subtitle: Text(_timeLabel(entry.consumedAt)),
              trailing: PopupMenuButton<String>(
                tooltip: 'Manage ${entry.amountMl} ml entry',
                enabled: !_savingEntry,
                onSelected: (value) =>
                    value == 'edit' ? _editEntry(entry) : _deleteEntry(entry),
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'edit', child: Text('Edit amount')),
                  PopupMenuItem(value: 'delete', child: Text('Delete')),
                ],
              ),
            ),
          ),
      ],
    );
  }

  String _timeLabel(DateTime value) {
    final local = value.toLocal();
    final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
    return 'Recorded at $hour:${local.minute.toString().padLeft(2, '0')} ${local.hour < 12 ? 'AM' : 'PM'}';
  }

  String _dateLabel(BuildContext context, DateTime value) =>
      MaterialLocalizations.of(context).formatMediumDate(value);
}

String _percentage(double value) =>
    value % 1 == 0 ? value.toStringAsFixed(0) : value.toStringAsFixed(1);

class _AmountDialog extends StatefulWidget {
  const _AmountDialog({
    required this.title,
    required this.saveLabel,
    this.initialAmount,
    this.maxAmount = maxHydrationEntryMl,
  });
  final String title;
  final String saveLabel;
  final int? initialAmount;
  final int maxAmount;

  @override
  State<_AmountDialog> createState() => _AmountDialogState();
}

class _AmountDialogState extends State<_AmountDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialAmount?.toString() ?? '',
  );
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final amount = int.tryParse(_controller.text.trim());
    if (amount == null || amount < 1 || amount > widget.maxAmount) {
      setState(
        () => _error = 'Enter a whole amount from 1 to ${widget.maxAmount} ml.',
      );
      return;
    }
    Navigator.of(context).pop(amount);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: TextField(
      key: const Key('hydration_dialog_amount'),
      controller: _controller,
      autofocus: true,
      keyboardType: const TextInputType.numberWithOptions(
        decimal: false,
        signed: false,
      ),
      decoration: InputDecoration(
        labelText: 'Amount (ml)',
        suffixText: 'ml',
        errorText: _error,
      ),
      onSubmitted: (_) => _submit(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        key: const Key('hydration_dialog_save'),
        onPressed: _submit,
        child: Text(widget.saveLabel),
      ),
    ],
  );
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        children: [
          const Icon(Icons.cloud_off_outlined),
          const SizedBox(height: AppSpacing.sm),
          Text(
            message,
            textAlign: TextAlign.center,
            key: const Key('hydration_load_error'),
          ),
          const SizedBox(height: AppSpacing.sm),
          OutlinedButton(
            key: const Key('hydration_retry_load'),
            onPressed: onRetry,
            child: const Text('Retry'),
          ),
        ],
      ),
    ),
  );
}
