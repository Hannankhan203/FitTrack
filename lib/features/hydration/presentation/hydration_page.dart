import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/motion/ambient_ticker_controller.dart';
import '../../../core/motion/fit_track_motion.dart';
import '../../../core/storage/owner_scoped_json_cache.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../core/theme/app_semantic_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../shared/widgets/app_action_button.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_loading_indicator.dart';
import '../../../shared/widgets/cached_data_banner.dart';
import '../../../shared/widgets/fit_track_animated_progress.dart';

import 'package:fittrack/core/motion/fit_track_ambient_backdrop.dart';

import '../../../shared/widgets/section_header.dart';
import '../../auth/domain/auth_session.dart';
import '../../auth/domain/auth_session_controller.dart';
import '../../auth/presentation/auth_repository_scope.dart';
import '../../progress/domain/goal_completion_analytics.dart';
import '../data/local_hydration_cache.dart';
import '../data/supabase_hydration_repositories.dart';
import '../domain/hydration_entry.dart';
import '../domain/hydration_goal.dart';
import '../domain/hydration_repository.dart';
import '../domain/hydration_values.dart';
import 'hydration_history_page.dart';
import 'hydration_reminder_controller.dart';
import 'hydration_reminder_scope.dart';
import 'hydration_reminder_settings_page.dart';
import 'hydration_repository_scope.dart';

const _amountPresets = [150, 250, 350, 500, 750];

class HydrationPage extends StatefulWidget {
  const HydrationPage({
    this.entryRepository,
    this.goalRepository,
    this.cache,
    this.ownerUserId,
    this.clock,
    this.initialDate,
    this.visible = true,
    super.key,
  });

  final HydrationEntryRepository? entryRepository;
  final HydrationGoalRepository? goalRepository;
  final LocalHydrationCache? cache;
  final String? Function()? ownerUserId;
  final DateTime Function()? clock;
  final DateTime? initialDate;
  final bool visible;

  @override
  State<HydrationPage> createState() => _HydrationPageState();
}

class _HydrationPageState extends State<HydrationPage> {
  late final TextEditingController _amountController = TextEditingController();
  HydrationEntryRepository? _entries;
  HydrationGoalRepository? _goals;
  HydrationReminderController? _reminderController;
  AuthSessionController? _sessionController;
  LocalHydrationCache? _defaultCache;
  late DateTime _selectedDate = widget.initialDate == null
      ? _today
      : DateTime(
          widget.initialDate!.year,
          widget.initialDate!.month,
          widget.initialDate!.day,
        );
  List<HydrationEntry> _dayEntries = const [];
  HydrationGoal? _goal;
  String? _knownOwner;
  bool _loading = true;
  bool _savingEntry = false;
  bool _entriesFromCache = false;
  DateTime? _entriesCachedAt;
  bool _goalFromCache = false;
  DateTime? _goalCachedAt;
  String? _loadError;
  String? _entryError;
  String? _goalLoadError;
  String? _amountError;
  int? _pendingGoalTarget;
  final Map<String, int> _pendingEditAmounts = {};
  int _request = 0;

  DateTime? _renderedDate;
  int? _renderedGoalMl;
  bool? _renderedHasEntries;
  double? _renderedTotalMl;
  double? _renderedProgress;
  double? _renderedAchievedPercent;
  double? _renderedRemainingMl;
  double? _renderedExceededMl;
  Color? _renderedProgressColor;

  LocalHydrationCache get _cache =>
      widget.cache ?? (_defaultCache ??= LocalHydrationCache(clock: _now));

  DateTime _now() => (widget.clock ?? DateTime.now)();

  void _clearMotionBaselines() {
    _renderedDate = null;
    _renderedGoalMl = null;
    _renderedHasEntries = null;
    _renderedTotalMl = null;
    _renderedProgress = null;
    _renderedAchievedPercent = null;
    _renderedRemainingMl = null;
    _renderedExceededMl = null;
    _renderedProgressColor = null;
  }

  DateTime get _today {
    final now = _now();
    return DateTime(now.year, now.month, now.day);
  }

  String? _resolveOwner() {
    final controller = _sessionController;
    if (controller != null &&
        controller.status == AuthSessionStatus.unauthenticated) {
      return null;
    }
    final explicit = widget.ownerUserId?.call();
    final authOwner = controller?.userId;
    final entryRepo = _entries;
    final entryOwner = entryRepo is SupabaseHydrationEntryRepository
        ? entryRepo.currentUserId
        : null;
    final goalRepo = _goals;
    final goalOwner = goalRepo is SupabaseHydrationGoalRepository
        ? goalRepo.currentUserId
        : null;

    final candidates = <String>[
      if (explicit != null) explicit,
      if (authOwner != null) authOwner,
      if (entryOwner != null) entryOwner,
      if (goalOwner != null) goalOwner,
    ];
    if (candidates.isEmpty) return null;
    final first = candidates.first;
    for (final other in candidates.skip(1)) {
      if (!OwnerScopedJsonCache.sameOwner(first, other)) return null;
    }
    return first;
  }

  static bool _isTransientFailure(HydrationFailureKind kind) =>
      kind == HydrationFailureKind.unavailable ||
      kind == HydrationFailureKind.unexpected;

  static bool _isAuthoritativeResetFailure(HydrationFailureKind kind) =>
      kind == HydrationFailureKind.unauthenticated ||
      kind == HydrationFailureKind.ownershipMismatch ||
      kind == HydrationFailureKind.permissionDenied;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextEntries =
        widget.entryRepository ?? HydrationRepositoryScope.entriesOf(context);
    final nextGoals =
        widget.goalRepository ?? HydrationRepositoryScope.goalsOf(context);
    final reposChanged =
        !identical(_entries, nextEntries) || !identical(_goals, nextGoals);
    _entries = nextEntries;
    _goals = nextGoals;

    final nextSessionController = AuthRepositoryScope.maybeControllerOf(context);
    if (!identical(_sessionController, nextSessionController)) {
      _sessionController?.removeListener(_handleAuthSessionChanged);
      _sessionController = nextSessionController;
      _sessionController?.addListener(_handleAuthSessionChanged);
    }

    final nextReminderController = context
        .getInheritedWidgetOfExactType<HydrationReminderScope>()
        ?.notifier;
    if (!identical(_reminderController, nextReminderController)) {
      _reminderController?.markHydrationPageClosed();
      _reminderController = nextReminderController;
      _reminderController?.markHydrationPageOpened();
    }
    if (_request == 0 || reposChanged) _load();
  }

  @override
  void didUpdateWidget(covariant HydrationPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextEntries =
        widget.entryRepository ?? HydrationRepositoryScope.entriesOf(context);
    final nextGoals =
        widget.goalRepository ?? HydrationRepositoryScope.goalsOf(context);
    if (!identical(_entries, nextEntries) ||
        !identical(_goals, nextGoals) ||
        oldWidget.ownerUserId != widget.ownerUserId) {
      _entries = nextEntries;
      _goals = nextGoals;
      _load();
    }
  }

  void _handleAuthSessionChanged() {
    if (!mounted) return;
    final owner = _resolveOwner();
    final signedOut =
        _sessionController?.status == AuthSessionStatus.unauthenticated;
    if (signedOut || !OwnerScopedJsonCache.sameOwner(owner, _knownOwner)) {
      _request++;
      _clearMotionBaselines();
      setState(() {
        _knownOwner = owner;
        _dayEntries = const [];
        _goal = null;
        _entriesFromCache = false;
        _entriesCachedAt = null;
        _goalFromCache = false;
        _goalCachedAt = null;
        _goalLoadError = null;
        _loadError = signedOut
            ? 'Sign in again to manage hydration.'
            : null;
        _loading = !signedOut;
      });
      if (!signedOut && owner != null) {
        unawaited(_load());
      }
    }
  }

  @override
  void dispose() {
    _sessionController?.removeListener(_handleAuthSessionChanged);
    _reminderController?.markHydrationPageClosed();
    _reminderController = null;
    _amountController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final request = ++_request;
    final entries = _entries;
    final goals = _goals;
    final owner = _resolveOwner();
    if (!OwnerScopedJsonCache.sameOwner(owner, _knownOwner)) {
      _clearMotionBaselines();
      _dayEntries = const [];
      _goal = null;
      _entriesFromCache = false;
      _entriesCachedAt = null;
      _goalFromCache = false;
      _goalCachedAt = null;
      _goalLoadError = null;
    }
    _knownOwner = owner;
    if (entries == null || goals == null) {
      _clearMotionBaselines();
      setState(() {
        _loading = false;
        _entriesFromCache = false;
        _entriesCachedAt = null;
        _goalFromCache = false;
        _goalCachedAt = null;
        _loadError = 'Hydration is unavailable until you are signed in.';
      });
      return;
    }
    setState(() {
      _loading = true;
      _loadError = null;
    });
    Future<HydrationResult<List<HydrationEntry>>> loadEntries() async {
      try {
        return await entries.getForDate(_selectedDate);
      } on Object {
        return const HydrationFailure(HydrationFailureKind.unexpected);
      }
    }

    Future<HydrationResult<HydrationGoal?>> loadGoal() async {
      try {
        return await goals.getCurrent();
      } on Object {
        return const HydrationFailure(HydrationFailureKind.unexpected);
      }
    }

    final values = await Future.wait<Object>([loadEntries(), loadGoal()]);
    if (!mounted || request != _request) return;
    final currentOwner = _resolveOwner();
    if (!OwnerScopedJsonCache.sameOwner(currentOwner, owner)) {
      _clearMotionBaselines();
      setState(() {
        _knownOwner = currentOwner;
        _dayEntries = const [];
        _goal = null;
        _entriesFromCache = false;
        _entriesCachedAt = null;
        _goalFromCache = false;
        _goalCachedAt = null;
        _goalLoadError = null;
        _loading = false;
        _loadError = 'Hydration is unavailable for the current account.';
      });
      return;
    }

    final todayCalendar = hydrationCalendarDate(_today);
    final selectedIsToday =
        hydrationCalendarDate(_selectedDate) == todayCalendar;
    final entryResult = values[0] as HydrationResult<List<HydrationEntry>>;
    final goalResult = values[1] as HydrationResult<HydrationGoal?>;

    List<HydrationEntry> resolvedEntries;
    bool entriesFromCache = false;
    DateTime? entriesCachedAt;
    if (entryResult is HydrationSuccess<List<HydrationEntry>>) {
      resolvedEntries = entryResult.value;
      if (owner != null && selectedIsToday) {
        final validOwner = resolvedEntries.every(
          (entry) =>
              OwnerScopedJsonCache.sameOwner(entry.userId, owner) &&
              entry.consumedDate == todayCalendar,
        );
        if (validOwner) {
          unawaited(
            _cache.writeTodayEntries(
              owner,
              todayDate: todayCalendar,
              entries: resolvedEntries,
              cachedAt: _now(),
            ),
          );
        }
      }
    } else {
      final failureKind = (entryResult as HydrationFailure<List<HydrationEntry>>)
          .kind;
      CachedValue<List<HydrationEntry>>? cachedToday;
      if (owner != null &&
          selectedIsToday &&
          _isTransientFailure(failureKind)) {
        cachedToday = await _cache.readTodayEntries(
          owner,
          todayDate: todayCalendar,
        );
        if (!mounted || request != _request) return;
        if (!OwnerScopedJsonCache.sameOwner(_resolveOwner(), owner)) return;
      }
      if (cachedToday == null) {
        _clearMotionBaselines();
        setState(() {
          if (_isAuthoritativeResetFailure(failureKind)) {
            _dayEntries = const [];
            _goal = null;
            _goalLoadError = null;
          }
          _entriesFromCache = false;
          _entriesCachedAt = null;
          _goalFromCache = false;
          _goalCachedAt = null;
          _loading = false;
          _loadError = _message(failureKind);
        });
        return;
      }
      resolvedEntries = cachedToday.value;
      entriesFromCache = true;
      entriesCachedAt = cachedToday.cachedAt;
    }

    HydrationGoal? resolvedGoal;
    String? goalLoadError;
    bool goalFromCache = false;
    DateTime? goalCachedAt;
    if (goalResult is HydrationSuccess<HydrationGoal?>) {
      resolvedGoal = goalResult.value;
      if (owner != null &&
          (resolvedGoal == null ||
              OwnerScopedJsonCache.sameOwner(resolvedGoal.userId, owner))) {
        unawaited(
          _cache.writeGoal(owner, goal: resolvedGoal, cachedAt: _now()),
        );
      }
    } else {
      final goalFailureKind =
          (goalResult as HydrationFailure<HydrationGoal?>).kind;
      CachedValue<HydrationGoal?>? cachedGoal;
      if (owner != null && _isTransientFailure(goalFailureKind)) {
        cachedGoal = await _cache.readGoal(owner);
        if (!mounted || request != _request) return;
        if (!OwnerScopedJsonCache.sameOwner(_resolveOwner(), owner)) return;
      }
      if (cachedGoal != null) {
        resolvedGoal = cachedGoal.value;
        goalFromCache = true;
        goalCachedAt = cachedGoal.cachedAt;
      } else {
        resolvedGoal = null;
        goalLoadError = _message(goalFailureKind);
        _renderedGoalMl = null;
        _renderedProgress = null;
        _renderedAchievedPercent = null;
        _renderedRemainingMl = null;
        _renderedExceededMl = null;
        _renderedProgressColor = null;
      }
    }

    setState(() {
      _dayEntries = List.unmodifiable(resolvedEntries);
      _goal = resolvedGoal;
      _entriesFromCache = entriesFromCache;
      _entriesCachedAt = entriesCachedAt;
      _goalFromCache = goalFromCache;
      _goalCachedAt = goalCachedAt;
      _goalLoadError = goalLoadError;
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
      setState(
        () => _amountError =
            'Enter a whole amount from 1 to ${_formatMl(maxHydrationEntryMl)} ml.',
      );
      return;
    }
    final repository = _entries;
    if (repository == null) return;
    setState(() {
      _savingEntry = true;
      _entryError = null;
      _amountError = null;
    });
    HydrationResult<HydrationEntry> result;
    try {
      result = await repository.create(
        HydrationEntryDraft(
          amountMl: amount,
          consumedDate: _selectedDate,
          consumedAt: DateTime.now(),
        ),
      );
    } on Object {
      result = const HydrationFailure(HydrationFailureKind.unexpected);
    }
    if (!mounted) return;
    setState(() => _savingEntry = false);
    if (result is HydrationFailure<HydrationEntry>) {
      final message = _message(result.kind);
      setState(() => _entryError = message);
      return;
    }
    _amountController.clear();
    final owner = _resolveOwner();
    if (owner != null &&
        hydrationCalendarDate(_selectedDate) ==
            hydrationCalendarDate(_today)) {
      await _cache.clearTodayEntries(owner);
      if (!mounted) return;
    }
    await _load();
    if (!mounted) return;
    _syncRemindersAfterTodayMutation();
    _showMessage('Water intake logged.');
  }

  Future<void> _editEntry(HydrationEntry entry) async {
    final amount = await showDialog<int>(
      context: context,
      builder: (_) => _AmountDialog(
        title: 'Edit water entry',
        initialAmount: _pendingEditAmounts[entry.id] ?? entry.amountMl,
        maxAmount: maxHydrationEntryMl,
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
    HydrationResult<HydrationEntry> result;
    try {
      result = await repository.update(
        entry.id,
        HydrationEntryDraft.editing(entry, amountMl: amount),
        expectedUpdatedAt: entry.updatedAt,
      );
    } on Object {
      result = const HydrationFailure(HydrationFailureKind.unexpected);
    }
    if (!mounted) return;
    setState(() => _savingEntry = false);
    if (result is HydrationFailure<HydrationEntry>) {
      final message = _message(result.kind);
      setState(() => _entryError = message);
      return;
    }
    _pendingEditAmounts.remove(entry.id);
    final owner = _resolveOwner();
    if (owner != null &&
        hydrationCalendarDate(entry.consumedDate) ==
            hydrationCalendarDate(_today)) {
      await _cache.clearTodayEntries(owner);
      if (!mounted) return;
    }
    await _load();
    if (!mounted) return;
    _syncRemindersAfterTodayMutation(affectedDate: entry.consumedDate);
    _showMessage('Water entry updated.');
  }

  Future<void> _deleteEntry(HydrationEntry entry) async {
    final colors = Theme.of(context).colorScheme;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        insetPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.lg,
        ),
        title: const Text('Delete water entry?'),
        content: Text('Remove ${entry.amountMl} ml from this day?'),
        actions: [
          AppActionButton(
            label: 'Cancel',
            variant: AppButtonVariant.text,
            onPressed: () => Navigator.pop(dialogContext, false),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: colors.error,
              foregroundColor: colors.onError,
            ),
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
    HydrationResult<void> result;
    try {
      result = await repository.delete(
        entry.id,
        expectedUpdatedAt: entry.updatedAt,
      );
    } on Object {
      result = const HydrationFailure(HydrationFailureKind.unexpected);
    }
    if (!mounted) return;
    setState(() => _savingEntry = false);
    if (result is HydrationFailure<void>) {
      final message = _message(result.kind);
      setState(() => _entryError = message);
      return;
    }
    final owner = _resolveOwner();
    if (owner != null &&
        hydrationCalendarDate(entry.consumedDate) ==
            hydrationCalendarDate(_today)) {
      await _cache.clearTodayEntries(owner);
      if (!mounted) return;
    }
    await _load();
    if (!mounted) return;
    _syncRemindersAfterTodayMutation(affectedDate: entry.consumedDate);
    _showMessage('Water entry deleted.');
  }

  Future<void> _manageGoal() async {
    final repository = _goals;
    if (repository == null || _goalLoadError != null) return;
    final current = _goal;
    final saved = await showDialog<HydrationGoal>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _AmountDialog(
        title: current == null
            ? 'Set daily water goal'
            : 'Edit daily water goal',
        initialAmount: _pendingGoalTarget ?? current?.targetMl,
        maxAmount: maxHydrationGoalMl,
        saveLabel: current == null ? 'Set goal' : 'Save goal',
        onSave: (target) async {
          _pendingGoalTarget = target;
          HydrationResult<HydrationGoal> result;
          try {
            result = current == null
                ? await repository.create(HydrationGoalDraft(targetMl: target))
                : await repository.update(
                    HydrationGoalDraft(targetMl: target),
                    expectedUpdatedAt: current.updatedAt,
                  );
          } on Object {
            result = const HydrationFailure(HydrationFailureKind.unexpected);
          }
          return switch (result) {
            HydrationSuccess<HydrationGoal>(:final value) => (null, value),
            HydrationFailure<HydrationGoal>(:final kind) => (
              _message(kind),
              null,
            ),
          };
        },
      ),
    );
    if (saved == null || !mounted) return;
    _pendingGoalTarget = null;
    final owner = _resolveOwner();
    if (owner != null &&
        OwnerScopedJsonCache.sameOwner(saved.userId, owner)) {
      await _cache.writeGoal(owner, goal: saved, cachedAt: _now());
      if (!mounted) return;
    }
    await _load();
    if (!mounted) return;
    _syncRemindersAfterGoalChange(saved);
    _showMessage(
      current == null ? 'Daily water goal set.' : 'Daily water goal updated.',
    );
  }

  void _syncRemindersAfterTodayMutation({DateTime? affectedDate}) {
    final today = _today;
    final todayDate = hydrationCalendarDate(today);
    final selectedIsToday = hydrationCalendarDate(_selectedDate) == todayDate;
    final targetIsToday = affectedDate == null
        ? selectedIsToday
        : hydrationCalendarDate(affectedDate) == todayDate;
    if (!targetIsToday) return;
    final canProvideLoadedTotal = selectedIsToday && _loadError == null;
    HydrationReminderScope.syncProgressIfPresent(
      context,
      knownTotalMl: canProvideLoadedTotal
          ? _dayEntries.fold<int>(0, (sum, entry) => sum + entry.amountMl)
          : null,
      knownTotalDate: canProvideLoadedTotal ? _selectedDate : null,
      knownGoal: _goal,
      hasKnownGoal: _loadError == null && _goalLoadError == null,
    );
  }

  void _syncRemindersAfterGoalChange(HydrationGoal savedGoal) {
    final todayDate = hydrationCalendarDate(_today);
    final selectedIsToday = hydrationCalendarDate(_selectedDate) == todayDate;
    final canProvideLoadedTotal = selectedIsToday && _loadError == null;
    HydrationReminderScope.syncProgressIfPresent(
      context,
      knownTotalMl: canProvideLoadedTotal
          ? _dayEntries.fold<int>(0, (sum, entry) => sum + entry.amountMl)
          : null,
      knownTotalDate: canProvideLoadedTotal ? _selectedDate : null,
      knownGoal: savedGoal,
      hasKnownGoal: true,
    );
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
    final picked = DateTime(selected.year, selected.month, selected.day);
    if (picked != _selectedDate) {
      _clearMotionBaselines();
    }
    setState(() => _selectedDate = picked);
    await _load();
  }

  void _changeDate(int days) {
    final next = DateTime(
      _selectedDate.year,
      _selectedDate.month,
      _selectedDate.day + days,
    );
    if (next.isAfter(_today)) return;
    if (next != _selectedDate) {
      _clearMotionBaselines();
    }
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
          if (HydrationReminderScope.maybeOf(context) != null)
            IconButton(
              key: const Key('hydration_open_reminders'),
              tooltip: 'Hydration reminders',
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute<void>(
                  builder: (_) => const HydrationReminderSettingsPage(),
                ),
              ),
              icon: const Icon(Icons.notifications_active_outlined),
            ),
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
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: AppSizes.pageContentCompact,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _dateSelector(context),
                    const SizedBox(height: AppSpacing.md),
                    if (_loading)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: AppSpacing.xl),
                        child: Center(
                          child: AppLoadingIndicator(
                            key: Key('hydration_loading'),
                            presentation: LoadingPresentation.page,
                            message: 'Loading hydration…',
                          ),
                        ),
                      )
                    else if (_loadError != null)
                      _ErrorCard(message: _loadError!, onRetry: _load)
                    else ...[
                      if (_entriesFromCache || _goalFromCache) ...[
                        _hydrationCachedBanner(),
                        const SizedBox(height: AppSpacing.md),
                      ],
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
        ),
      ),
    );
  }

  Widget _hydrationCachedBanner() {
    final timestamps = <DateTime>[
      if (_entriesFromCache && _entriesCachedAt != null) _entriesCachedAt!,
      if (_goalFromCache && _goalCachedAt != null) _goalCachedAt!,
    ]..sort();
    final cachedAt = timestamps.isNotEmpty ? timestamps.first : _now();
    final detail = _entriesFromCache && _goalFromCache
        ? 'Today’s intake and daily goal'
        : _entriesFromCache
        ? 'Today’s water intake'
        : 'Saved daily goal';
    return CachedDataBanner(
      key: const Key('hydration_cached_banner'),
      cachedAt: cachedAt,
      detail: detail,
      retryKey: const Key('hydration_cached_retry'),
      onRetry: _loading ? null : _load,
    );
  }

  Widget _dateSelector(BuildContext context) {
    final theme = Theme.of(context);
    return AppCard(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.xs,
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
            child: TextButton(
              key: const Key('hydration_select_date'),
              onPressed: _chooseDate,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const ExcludeSemantics(
                    child: Icon(
                      Icons.calendar_month_outlined,
                      size: AppIconSizes.standard,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Flexible(
                    child: Text(
                      _dateLabel(context, _selectedDate),
                      textAlign: TextAlign.center,
                      softWrap: true,
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: theme.colorScheme.primary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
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
    );
  }

  Widget _summaryCard(int totalMl) {
    final theme = Theme.of(context);
    final semantic = theme.extension<AppSemanticColors>();
    final goal = _goal;
    final hasEntries = _dayEntries.isNotEmpty;
    final progress = goal == null
        ? null
        : HydrationGoalProgress.calculate(
            consumedMl: totalMl,
            targetMl: goal.targetMl,
          );
    final goalStatus = goal == null || !hasEntries
        ? DailyProgressGoalStatus.unavailable
        : DailyProgressGoalMetric.hydration.evaluate(
            actual: totalMl.toDouble(),
            target: goal.targetMl.toDouble(),
          );
    final isAchieved = goalStatus.isAchieved;
    final exceededMl = progress?.exceededMl ?? 0;
    final waterBlue = AppColors.dataBlueOf(theme.brightness);
    final waterContainer = AppColors.dataBlueContainerOf(theme.brightness);
    final foreground = AppColors.onDataBlueContainerOf(theme.brightness);
    final trackColor = foreground.withValues(alpha: 0.24);
    final fillColor = isAchieved ? (semantic?.success ?? waterBlue) : waterBlue;
    final isDark = theme.brightness == Brightness.dark;
    final statusSemantics = goal == null || progress == null
        ? ''
        : !hasEntries
        ? ', no water logged'
        : isAchieved
        ? (exceededMl > 0 ? ', met, $exceededMl ml over target' : ', met')
        : ', not met, ${progress.remainingMl} ml remaining';

    final hasBaseline = _renderedDate == _selectedDate;
    final initialTotalMl = hasBaseline ? _renderedTotalMl : null;
    final initialProgress = hasBaseline
        ? (_renderedProgress ??
              (goal != null && _renderedGoalMl == null ? 0.0 : null))
        : null;
    final initialColor = hasBaseline
        ? (_renderedProgressColor ?? fillColor)
        : null;
    final double? initialAchievedPercent =
        hasBaseline && goal != null && hasEntries
        ? (_renderedHasEntries == true ? _renderedAchievedPercent : 0.0)
        : null;
    final double? initialRemainingMl =
        hasBaseline && goal != null && hasEntries && !isAchieved
        ? (_renderedHasEntries == true
              ? _renderedRemainingMl
              : goal.targetMl.toDouble())
        : null;
    final double? initialExceededMl =
        hasBaseline &&
            goal != null &&
            hasEntries &&
            isAchieved &&
            exceededMl > 0
        ? (_renderedExceededMl ?? 0.0)
        : null;

    _renderedDate = _selectedDate;
    _renderedGoalMl = goal?.targetMl;
    _renderedHasEntries = hasEntries;
    _renderedProgressColor = fillColor;
    if (goal == null || progress == null) {
      _renderedProgress = null;
      _renderedAchievedPercent = null;
      _renderedRemainingMl = null;
      _renderedExceededMl = null;
    } else if (!hasEntries) {
      _renderedAchievedPercent = null;
      _renderedRemainingMl = null;
      _renderedExceededMl = null;
    } else if (isAchieved) {
      _renderedRemainingMl = null;
      if (exceededMl == 0) _renderedExceededMl = null;
    } else {
      _renderedExceededMl = null;
    }

    return AppCard(
      color: waterContainer,
      padding: EdgeInsets.zero,
      child: AmbientMotionHost(
        key: const Key('hydration_summary_motion_host'),
        visible: widget.visible,
        duration: FitTrackMotion.ambient,
        isolateRepaint: false,
        child: FitTrackAmbientBackdrop(
          key: const Key('hydration_summary_motion_backdrop'),
          primaryStyle: FitTrackAmbientStyle.animatedGradient,
          secondaryStyle: FitTrackAmbientStyle.energyPulse,
          gradientColors: [waterContainer, waterBlue, waterContainer],
          accentColor: fillColor,
          intensity: isAchieved ? 0.56 : 0.48,
          opacity: isDark ? 0.22 : 0.16,
          borderRadius: BorderRadius.circular(AppRadii.card),
          padding: const EdgeInsets.all(AppSpacing.card),
          visible: widget.visible,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Water consumed',
                style: theme.textTheme.titleMedium?.copyWith(color: foreground),
              ),
              const SizedBox(height: AppSpacing.xs),
              Semantics(
                label: '$totalMl ml',
                excludeSemantics: true,
                child: FitTrackAnimatedNumber(
                  value: totalMl.toDouble(),
                  initialFromValue: initialTotalMl,
                  resetKey: _selectedDate,
                  onValueChanged: (v) => _renderedTotalMl = v,
                  builder: (context, animatedTotal) => Text(
                    '${animatedTotal.round()} ml',
                    key: const Key('hydration_total'),
                    style: AppTypography.metricLarge(theme.brightness)
                        .copyWith(color: foreground),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                '${_dayEntries.length} ${_dayEntries.length == 1 ? 'entry' : 'entries'}',
                key: const Key('hydration_entry_count'),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: foreground,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              if (goal != null && progress != null) ...[
                const SizedBox(height: AppSpacing.md),
                ClipRRect(
                  borderRadius: BorderRadius.circular(AppRadii.pill),
                  child: hasEntries
                      ? FitTrackAnimatedLinearProgress(
                          indicatorKey: const Key('hydration_summary_progress'),
                          value: progress.visualProgress,
                          initialFromValue: initialProgress,
                          initialFromColor: initialColor,
                          resetKey: _selectedDate,
                          minHeight: 8,
                          backgroundColor: trackColor,
                          color: fillColor,
                          useValueColor: true,
                          semanticsLabel:
                              'Water goal progress: $totalMl of ${goal.targetMl} ml$statusSemantics',
                          semanticsValue:
                              '${_percentage(progress.visualProgress * 100)}%',
                          onProgressChanged: (v) => _renderedProgress = v,
                        )
                      : Semantics(
                          container: true,
                          label:
                              'Water goal progress: no water logged of ${goal.targetMl} ml$statusSemantics',
                          child: ExcludeSemantics(
                            child: FitTrackAnimatedLinearProgress(
                              indicatorKey: const Key(
                                'hydration_summary_progress',
                              ),
                              value: 0,
                              initialFromValue: initialProgress,
                              initialFromColor: initialColor,
                              resetKey: _selectedDate,
                              minHeight: 8,
                              backgroundColor: trackColor,
                              color: fillColor,
                              useValueColor: true,
                              onProgressChanged: (v) => _renderedProgress = v,
                            ),
                          ),
                        ),
                ),
                const SizedBox(height: AppSpacing.sm),
                Semantics(
                  label: '$totalMl of ${goal.targetMl} ml goal',
                  excludeSemantics: true,
                  child: FitTrackAnimatedNumber(
                    value: totalMl.toDouble(),
                    initialFromValue: initialTotalMl,
                    resetKey: _selectedDate,
                    builder: (context, animatedTotal) => Text(
                      '${animatedTotal.round()} of ${goal.targetMl} ml goal',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: foreground,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                FitTrackAnimatedStateSwitch(
                  child: !hasEntries
                      ? Text(
                          'No water logged',
                          key: const Key('hydration_goal_no_entries'),
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: foreground,
                          ),
                        )
                      : Wrap(
                          key: ValueKey('hydration_status_$isAchieved'),
                          spacing: AppSpacing.sm,
                          runSpacing: AppSpacing.xs,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Semantics(
                              label:
                                  '${_percentage(progress.achievedPercent!)}% achieved',
                              excludeSemantics: true,
                              child: FitTrackAnimatedNumber(
                                value: progress.achievedPercent!,
                                initialFromValue: initialAchievedPercent,
                                resetKey: _selectedDate,
                                onValueChanged: (v) =>
                                    _renderedAchievedPercent = v,
                                builder: (context, animatedPercent) {
                                  final targetPercent =
                                      progress.achievedPercent!;
                                  final rounded =
                                      targetPercent % 1 == 0 &&
                                          (initialAchievedPercent == null ||
                                              initialAchievedPercent % 1 == 0)
                                      ? animatedPercent.roundToDouble()
                                      : (animatedPercent * 10).round() / 10;
                                  return Text(
                                    '${_percentage(rounded)}% achieved',
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      color: foreground,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  );
                                },
                              ),
                            ),
                            if (!isAchieved) ...[
                              Text(
                                'Not met',
                                key: const Key('hydration_goal_not_met'),
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: foreground,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (progress.remainingMl case final remainingMl?)
                                Semantics(
                                  label: '$remainingMl ml remaining',
                                  excludeSemantics: true,
                                  child: FitTrackAnimatedNumber(
                                    value: remainingMl.toDouble(),
                                    initialFromValue: initialRemainingMl,
                                    resetKey: _selectedDate,
                                    onValueChanged: (v) =>
                                        _renderedRemainingMl = v,
                                    builder: (context, animatedRemaining) => Text(
                                      '${animatedRemaining.round()} ml remaining',
                                      key: const Key(
                                        'hydration_goal_remaining',
                                      ),
                                      style: theme.textTheme.bodyMedium
                                          ?.copyWith(
                                            color: foreground,
                                            fontWeight: FontWeight.w600,
                                            fontFeatures: const [
                                              FontFeature.tabularFigures(),
                                            ],
                                          ),
                                    ),
                                  ),
                                ),
                            ] else ...[
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  ExcludeSemantics(
                                    child: Icon(
                                      Icons.check_circle_outline,
                                      size: AppIconSizes.small,
                                      color: foreground,
                                    ),
                                  ),
                                  const SizedBox(width: AppSpacing.xs),
                                  Flexible(
                                    child: Text(
                                      'Met',
                                      key: const Key('hydration_goal_achieved'),
                                      style: theme.textTheme.bodyMedium
                                          ?.copyWith(
                                            color: foreground,
                                            fontWeight: FontWeight.w700,
                                            fontFeatures: const [
                                              FontFeature.tabularFigures(),
                                            ],
                                          ),
                                    ),
                                  ),
                                ],
                              ),
                              if (exceededMl > 0)
                                Semantics(
                                  label: '$exceededMl ml over target',
                                  excludeSemantics: true,
                                  child: FitTrackAnimatedNumber(
                                    value: exceededMl.toDouble(),
                                    initialFromValue: initialExceededMl,
                                    resetKey: _selectedDate,
                                    onValueChanged: (v) =>
                                        _renderedExceededMl = v,
                                    builder: (context, animatedExceeded) => Text(
                                      '${animatedExceeded.round()} ml over target',
                                      key: const Key(
                                        'hydration_goal_over_target',
                                      ),
                                      style: theme.textTheme.bodyMedium
                                          ?.copyWith(
                                            color: foreground,
                                            fontFeatures: const [
                                              FontFeature.tabularFigures(),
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
            ],
          ),
        ),
      ),
    );
  }

  Widget _goalCard() {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final goal = _goal;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            title: 'Daily goal',
            subtitle:
                'Recommended range: 1–${_formatMl(maxHydrationGoalMl)} ml',
            leading: ExcludeSemantics(
              child: Icon(
                Icons.flag_outlined,
                color: colors.primary,
                size: AppIconSizes.standard,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            _goalLoadError != null
                ? 'Unavailable'
                : goal == null
                ? 'Not set'
                : '${goal.targetMl} ml',
            style: goal == null
                ? theme.textTheme.titleMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  )
                : AppTypography.metricMedium(theme.brightness),
          ),
          if (_goalLoadError != null) ...[
            const SizedBox(height: AppSpacing.sm),
            _HydrationErrorBanner(
              key: const Key('hydration_goal_load_error'),
              message: 'Daily goal unavailable. ${_goalLoadError!}',
              retryKey: const Key('hydration_goal_retry'),
              onRetry: _loading ? null : _load,
            ),
          ] else ...[
            const SizedBox(height: AppSpacing.md),
            AppActionButton(
              key: const Key('hydration_manage_goal'),
              label: goal == null ? 'Set daily goal' : 'Edit daily goal',
              leadingIcon: goal == null ? Icons.add : Icons.edit_outlined,
              variant: AppButtonVariant.secondary,
              expand: true,
              onPressed: _manageGoal,
            ),
          ],
        ],
      ),
    );
  }

  Widget _entryForm() {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionHeader(
            title: 'Add water',
            subtitle: 'Pick a preset or enter a custom amount, then confirm.',
          ),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final amount in _amountPresets)
                ActionChip(
                  key: Key('hydration_preset_$amount'),
                  materialTapTargetSize: MaterialTapTargetSize.padded,
                  label: Text(
                    '$amount ml',
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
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
              helperText:
                  'Enter a whole number from 1 to ${_formatMl(maxHydrationEntryMl)} ml.',
              helperMaxLines: 3,
              errorText: _amountError,
              errorMaxLines: 3,
              suffixText: 'ml',
            ),
          ),
          if (_entryError != null) ...[
            const SizedBox(height: AppSpacing.md),
            _HydrationErrorBanner(
              key: const Key('hydration_entry_error'),
              message: _entryError!,
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          Semantics(
            liveRegion: _savingEntry,
            label: _savingEntry ? 'Saving water intake' : null,
            child: FilledButton.icon(
              key: const Key('hydration_add_entry'),
              style: FilledButton.styleFrom(
                minimumSize: const Size(
                  AppSizes.minimumTapTarget,
                  AppSizes.buttonHeight,
                ),
              ),
              onPressed: _savingEntry ? null : _addEntry,
              icon: _savingEntry
                  ? const SizedBox.square(
                      dimension: AppIconSizes.small,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const ExcludeSemantics(
                      child: Icon(Icons.add, size: AppIconSizes.standard),
                    ),
              label: Text(_savingEntry ? 'Saving…' : 'Log water'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _entriesSection() {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    if (_dayEntries.isEmpty) {
      return AppCard(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
          child: Column(
            children: [
              ExcludeSemantics(
                child: Icon(
                  Icons.water_drop_outlined,
                  size: AppIconSizes.emptyState,
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'No water entries for this day.',
                key: const Key('hydration_empty'),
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader(title: 'Entries'),
        const SizedBox(height: AppSpacing.sm),
        AppCard(
          padding: EdgeInsets.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var index = 0; index < _dayEntries.length; index++) ...[
                if (index > 0)
                  Divider(
                    height: 1,
                    color: colors.outlineVariant.withValues(alpha: 0.6),
                  ),
                _entryRow(_dayEntries[index], colors),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _entryRow(HydrationEntry entry, ColorScheme colors) {
    final theme = Theme.of(context);
    return ListTile(
      key: Key('hydration_entry_${entry.id}'),
      minTileHeight: AppSizes.minimumTapTarget,
      contentPadding: const EdgeInsetsDirectional.only(
        start: AppSpacing.md,
        end: AppSpacing.xs,
        top: AppSpacing.xs,
        bottom: AppSpacing.xs,
      ),
      leading: ExcludeSemantics(
        child: Icon(
          Icons.water_drop_outlined,
          size: AppIconSizes.standard,
          color: AppColors.dataBlueOf(theme.brightness),
        ),
      ),
      title: Text(
        '${entry.amountMl} ml',
        style: theme.textTheme.bodyLarge?.copyWith(
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
      subtitle: Text(
        _timeLabel(entry.consumedAt),
        style: theme.textTheme.bodyMedium?.copyWith(
          color: colors.onSurfaceVariant,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
      trailing: PopupMenuButton<String>(
        tooltip: 'Manage ${entry.amountMl} ml entry',
        enabled: !_savingEntry,
        onSelected: (value) =>
            value == 'edit' ? _editEntry(entry) : _deleteEntry(entry),
        itemBuilder: (_) => [
          const PopupMenuItem(value: 'edit', child: Text('Edit amount')),
          PopupMenuItem(
            value: 'delete',
            child: Text(
              'Delete',
              style: theme.textTheme.bodyMedium?.copyWith(color: colors.error),
            ),
          ),
        ],
      ),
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

String _formatMl(int value) => value.toString().replaceAllMapped(
  RegExp(r'(\d)(?=(\d{3})+(?!\d))'),
  (match) => '${match[1]},',
);

class _AmountDialog extends StatefulWidget {
  const _AmountDialog({
    required this.title,
    required this.saveLabel,
    this.initialAmount,
    this.maxAmount = maxHydrationEntryMl,
    this.onSave,
  });

  final String title;
  final String saveLabel;
  final int? initialAmount;
  final int maxAmount;
  final Future<(String?, HydrationGoal?)> Function(int amount)? onSave;

  @override
  State<_AmountDialog> createState() => _AmountDialogState();
}

class _AmountDialogState extends State<_AmountDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialAmount?.toString() ?? '',
  );
  String? _validationError;
  String? _saveError;
  bool _saving = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving) return;
    final amount = int.tryParse(_controller.text.trim());
    if (amount == null || amount < 1 || amount > widget.maxAmount) {
      setState(() {
        _validationError =
            'Enter a whole amount from 1 to ${_formatMl(widget.maxAmount)} ml.';
        _saveError = null;
      });
      return;
    }
    final onSave = widget.onSave;
    if (onSave == null) {
      Navigator.of(context).pop(amount);
      return;
    }
    setState(() {
      _saving = true;
      _validationError = null;
      _saveError = null;
    });
    final (error, saved) = await onSave(amount);
    if (!mounted) return;
    if (error != null || saved == null) {
      setState(() {
        _saving = false;
        _saveError = error ?? 'Goal could not be saved. Please retry.';
      });
      return;
    }
    Navigator.of(context).pop(saved);
  }

  @override
  Widget build(BuildContext context) {
    final maxLabel = _formatMl(widget.maxAmount);
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        scrollable: true,
        insetPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.lg,
        ),
        title: Text(widget.title),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const Key('hydration_dialog_amount'),
                controller: _controller,
                enabled: !_saving,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: false,
                  signed: false,
                ),
                textInputAction: TextInputAction.done,
                onChanged: (_) {
                  if (_validationError != null || _saveError != null) {
                    setState(() {
                      _validationError = null;
                      _saveError = null;
                    });
                  }
                },
                decoration: InputDecoration(
                  labelText: 'Amount (ml)',
                  suffixText: 'ml',
                  helperText: 'Enter a whole number from 1 to $maxLabel ml.',
                  helperMaxLines: 3,
                  errorText: _validationError,
                  errorMaxLines: 3,
                ),
                onSubmitted: (_) => _submit(),
              ),
              if (_saving) ...[
                const SizedBox(height: AppSpacing.md),
                const AppLoadingIndicator(
                  key: Key('hydration_goal_saving'),
                  presentation: LoadingPresentation.inline,
                  message: 'Saving goal…',
                ),
              ],
              if (_saveError != null) ...[
                const SizedBox(height: AppSpacing.md),
                _HydrationErrorBanner(
                  key: const Key('hydration_goal_error'),
                  message: _saveError!,
                ),
              ],
            ],
          ),
        ),
        actions: [
          AppActionButton(
            label: 'Cancel',
            variant: AppButtonVariant.text,
            onPressed: _saving ? null : () => Navigator.pop(context),
          ),
          AppActionButton(
            key: const Key('hydration_dialog_save'),
            label: _saving ? 'Saving…' : widget.saveLabel,
            isLoading: _saving,
            onPressed: _saving ? null : _submit,
          ),
        ],
      ),
    );
  }
}

class _HydrationErrorBanner extends StatelessWidget {
  const _HydrationErrorBanner({
    required this.message,
    this.retryKey,
    this.onRetry,
    super.key,
  });

  final String message;
  final Key? retryKey;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Semantics(
      container: true,
      liveRegion: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.errorContainer,
          borderRadius: BorderRadius.circular(AppRadii.control),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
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
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onErrorContainer,
                      ),
                    ),
                  ),
                ],
              ),
              if (onRetry != null) ...[
                const SizedBox(height: AppSpacing.sm),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: AppActionButton(
                    key: retryKey,
                    label: 'Retry',
                    leadingIcon: Icons.refresh,
                    variant: AppButtonVariant.secondary,
                    onPressed: onRetry,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.message, required this.onRetry});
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
                        Icons.cloud_off_outlined,
                        color: colors.onErrorContainer,
                        size: AppIconSizes.standard,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        message,
                        key: const Key('hydration_load_error'),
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
                key: const Key('hydration_retry_load'),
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
