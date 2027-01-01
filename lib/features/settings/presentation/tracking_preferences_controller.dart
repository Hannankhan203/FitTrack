import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../progress/domain/tracking_schedule.dart';
import '../../steps/domain/daily_steps_values.dart';
import '../domain/tracking_schedule_preference.dart';

/// Immutable draft state for one tracking category inside Settings.
@immutable
final class TrackingCategoryDraft {
  const TrackingCategoryDraft({
    required this.kind,
    required this.daysPerWeek,
    required this.weekdays,
  });

  factory TrackingCategoryDraft.fromSchedule(TrackingSchedule schedule) =>
      switch (schedule) {
        UnconfiguredTrackingSchedule() => const TrackingCategoryDraft(
          kind: TrackingScheduleKind.unconfigured,
          daysPerWeek: 3,
          weekdays: {},
        ),
        FlexibleWeeklyTrackingSchedule(:final daysPerWeek) =>
          TrackingCategoryDraft(
            kind: TrackingScheduleKind.flexibleWeekly,
            daysPerWeek: daysPerWeek,
            weekdays: const {},
          ),
        FixedWeekdaysTrackingSchedule(:final weekdays) => TrackingCategoryDraft(
          kind: TrackingScheduleKind.fixedWeekdays,
          daysPerWeek: weekdays.length.clamp(1, 7),
          weekdays: Set<int>.unmodifiable(weekdays),
        ),
      };

  final TrackingScheduleKind kind;
  final int daysPerWeek;
  final Set<int> weekdays;

  bool get isValid => switch (kind) {
    TrackingScheduleKind.unconfigured => true,
    TrackingScheduleKind.flexibleWeekly => daysPerWeek >= 1 && daysPerWeek <= 7,
    TrackingScheduleKind.fixedWeekdays =>
      weekdays.isNotEmpty && weekdays.every((day) => day >= 1 && day <= 7),
  };

  String? get validationMessage {
    if (kind == TrackingScheduleKind.fixedWeekdays && weekdays.isEmpty) {
      return 'Select at least one tracking day before saving.';
    }
    if (kind == TrackingScheduleKind.flexibleWeekly &&
        (daysPerWeek < 1 || daysPerWeek > 7)) {
      return 'Choose between 1 and 7 days per week.';
    }
    return null;
  }

  TrackingSchedule toSchedule(DateTime effectiveFrom) => switch (kind) {
    TrackingScheduleKind.unconfigured => UnconfiguredTrackingSchedule.fromDate(
      effectiveFrom,
    ),
    TrackingScheduleKind.flexibleWeekly => FlexibleWeeklyTrackingSchedule(
      daysPerWeek: daysPerWeek,
      effectiveFrom: effectiveFrom,
    ),
    TrackingScheduleKind.fixedWeekdays => FixedWeekdaysTrackingSchedule(
      weekdays: weekdays,
      effectiveFrom: effectiveFrom,
    ),
  };

  bool matchesSchedule(TrackingSchedule schedule) => switch ((kind, schedule)) {
    (TrackingScheduleKind.unconfigured, UnconfiguredTrackingSchedule()) => true,
    (
      TrackingScheduleKind.flexibleWeekly,
      FlexibleWeeklyTrackingSchedule(:final daysPerWeek),
    ) =>
      this.daysPerWeek == daysPerWeek,
    (
      TrackingScheduleKind.fixedWeekdays,
      FixedWeekdaysTrackingSchedule(:final weekdays),
    ) =>
      setEquals(this.weekdays, weekdays),
    _ => false,
  };

  TrackingCategoryDraft copyWith({
    TrackingScheduleKind? kind,
    int? daysPerWeek,
    Set<int>? weekdays,
  }) => TrackingCategoryDraft(
    kind: kind ?? this.kind,
    daysPerWeek: daysPerWeek ?? this.daysPerWeek,
    weekdays: weekdays == null
        ? this.weekdays
        : Set<int>.unmodifiable(weekdays),
  );
}

/// Manages loading, per-category editing, effective-date calculation, saving,
/// clearing, and session-change isolation for tracking schedule preferences.
class TrackingPreferencesController extends ChangeNotifier {
  TrackingPreferencesController(this._repository, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now {
    _activeOwnerId = _repository.currentUserId;
    _authSubscription = _repository.authenticatedUserChanges.listen(
      _handleAuthenticatedUserChange,
    );
  }

  final TrackingSchedulePreferencesRepository _repository;
  final DateTime Function() _clock;
  StreamSubscription<String?>? _authSubscription;

  TrackingScheduleHistory _history = TrackingScheduleHistory.empty();
  final Map<TrackingScheduleCategory, TrackingCategoryDraft> _drafts = {};
  final Set<TrackingScheduleCategory> _savingCategories = {};
  final Map<TrackingScheduleCategory, String> _categoryErrors = {};
  final Map<TrackingScheduleCategory, String> _categorySuccesses = {};

  String? _activeOwnerId;
  bool _loading = false;
  bool _initialized = false;
  bool _disposed = false;
  String? _loadError;
  int _generation = 0;

  DateTime get today => stepsCalendarDate(_clock());
  DateTime get nextEffectiveDate => nextTrackingScheduleEffectiveDate(today);
  bool get takesEffectToday => nextEffectiveDate == today;

  bool hasEntryForDate(TrackingScheduleCategory category, DateTime date) {
    final target = stepsCalendarDate(date);
    return _history
        .entriesFor(category)
        .any((entry) => entry.effectiveFrom == target);
  }

  /// True when an immutable row is already stored for [nextEffectiveDate] on
  /// [category], meaning saving a change must target a later open Monday.
  bool isNextEffectiveDateLocked(TrackingScheduleCategory category) =>
      hasEntryForDate(category, nextEffectiveDate);

  /// First Monday effective date on or after [nextEffectiveDate] that has no
  /// existing immutable entry for [category].
  DateTime effectiveDateForSave(TrackingScheduleCategory category) {
    var candidate = nextEffectiveDate;
    while (hasEntryForDate(category, candidate)) {
      candidate = DateTime.utc(
        candidate.year,
        candidate.month,
        candidate.day + 7,
      );
    }
    return candidate;
  }

  bool get loading => _loading;
  bool get initialized => _initialized;
  String? get loadError => _loadError;
  String? get activeOwnerId => _activeOwnerId;
  TrackingScheduleHistory get history => _history;

  bool isSaving(TrackingScheduleCategory category) =>
      _savingCategories.contains(category);

  bool get hasAnySaving => _savingCategories.isNotEmpty;

  String? errorFor(TrackingScheduleCategory category) =>
      _categoryErrors[category];

  String? successFor(TrackingScheduleCategory category) =>
      _categorySuccesses[category];

  /// Schedule currently active as of [today].
  TrackingSchedule activeScheduleFor(TrackingScheduleCategory category) =>
      _history.resolveForDate(category, today);

  /// Future-dated schedule already saved after [today], if any.
  TrackingScheduleEntry? pendingEntryFor(TrackingScheduleCategory category) =>
      _history.pendingAfter(category, today);

  /// Schedule that represents the latest saved choice (pending change if one
  /// exists after [today], otherwise the currently active schedule).
  TrackingSchedule latestSavedScheduleFor(TrackingScheduleCategory category) =>
      pendingEntryFor(category)?.schedule ?? activeScheduleFor(category);

  TrackingCategoryDraft draftFor(TrackingScheduleCategory category) =>
      _drafts[category] ??
      TrackingCategoryDraft.fromSchedule(latestSavedScheduleFor(category));

  bool hasUnsavedChanges(TrackingScheduleCategory category) =>
      !draftFor(category).matchesSchedule(latestSavedScheduleFor(category));

  bool canClear(TrackingScheduleCategory category) =>
      latestSavedScheduleFor(category) is! UnconfiguredTrackingSchedule;

  Future<void> load({bool force = false}) async {
    if (_disposed) return;
    final owner = _repository.currentUserId;
    if (owner == null) {
      _resetForOwner(null);
      notifyListeners();
      return;
    }
    if (!force && _loading && _sameOwner(_activeOwnerId, owner)) return;
    if (!force && _initialized && _sameOwner(_activeOwnerId, owner)) return;

    final requestOwner = owner;
    final requestGeneration = ++_generation;
    _activeOwnerId = requestOwner;
    _loading = true;
    _loadError = null;
    notifyListeners();

    final result = await _repository.loadHistory();
    if (!_isCurrentRequest(requestGeneration, requestOwner)) return;

    _loading = false;
    _initialized = true;
    switch (result) {
      case TrackingScheduleSuccess<TrackingScheduleHistory>(:final value):
        _history = value;
        _loadError = null;
        _categoryErrors.clear();
        _categorySuccesses.clear();
        _syncDraftsFromHistory();
      case TrackingScheduleFailure<TrackingScheduleHistory>(:final kind):
        _history = TrackingScheduleHistory.empty();
        _drafts.clear();
        _loadError = TrackingScheduleFailure<void>(kind).userMessage;
    }
    notifyListeners();
  }

  Future<void> retry() => load(force: true);

  void selectKind(
    TrackingScheduleCategory category,
    TrackingScheduleKind kind,
  ) {
    if (_disposed || !category.isConfigurable || isSaving(category)) return;
    final current = draftFor(category);
    if (current.kind == kind) return;
    _categoryErrors.remove(category);
    _categorySuccesses.remove(category);
    _drafts[category] = current.copyWith(kind: kind);
    notifyListeners();
  }

  void setDaysPerWeek(TrackingScheduleCategory category, int days) {
    if (_disposed || !category.isConfigurable || isSaving(category)) return;
    if (days < 1 || days > 7) {
      _categoryErrors[category] = 'Choose between 1 and 7 days per week.';
      notifyListeners();
      return;
    }
    _categoryErrors.remove(category);
    _categorySuccesses.remove(category);
    _drafts[category] = draftFor(category)
        .copyWith(kind: TrackingScheduleKind.flexibleWeekly, daysPerWeek: days);
    notifyListeners();
  }

  void toggleWeekday(TrackingScheduleCategory category, int isoWeekday) {
    if (_disposed || !category.isConfigurable || isSaving(category)) return;
    if (isoWeekday < DateTime.monday || isoWeekday > DateTime.sunday) return;
    final current = draftFor(category);
    final updated = Set<int>.of(current.weekdays);
    if (!updated.remove(isoWeekday)) {
      updated.add(isoWeekday);
    }
    _categoryErrors.remove(category);
    _categorySuccesses.remove(category);
    _drafts[category] = current.copyWith(
      kind: TrackingScheduleKind.fixedWeekdays,
      weekdays: updated,
    );
    notifyListeners();
  }

  Future<bool> saveCategory(TrackingScheduleCategory category) async {
    if (_disposed ||
        !category.isConfigurable ||
        !_initialized ||
        isSaving(category)) {
      return false;
    }
    final owner = _repository.currentUserId;
    if (owner == null || !_sameOwner(_activeOwnerId, owner)) {
      _resetForOwner(owner);
      notifyListeners();
      return false;
    }

    final draft = draftFor(category);
    if (!draft.isValid) {
      _categoryErrors[category] = draft.validationMessage ?? 'Choose a valid tracking frequency or at least one weekday before saving.';
      _categorySuccesses.remove(category);
      notifyListeners();
      return false;
    }

    final effectiveFrom = effectiveDateForSave(category);
    final schedule = draft.toSchedule(effectiveFrom);
    final requestGeneration = _generation;

    _savingCategories.add(category);
    _categoryErrors.remove(category);
    _categorySuccesses.remove(category);
    notifyListeners();

    final result = await _repository.savePreference(
      category: category,
      schedule: schedule,
      effectiveFrom: effectiveFrom,
    );
    if (!_isCurrentRequest(requestGeneration, owner)) return false;

    _savingCategories.remove(category);
    switch (result) {
      case TrackingScheduleSuccess<TrackingScheduleEntry>(:final value):
        _history = _history.withEntry(value);
        _drafts[category] = TrackingCategoryDraft.fromSchedule(value.schedule);
        _categoryErrors.remove(category);
        _categorySuccesses[category] =
            'Saved for ${formatStepsDate(value.effectiveFrom)}.';
        notifyListeners();
        return true;
      case TrackingScheduleFailure<TrackingScheduleEntry>():
        _categoryErrors[category] = result.userMessage;
        notifyListeners();
        return false;
    }
  }

  /// Persists fixed training weekdays (`1 = Monday .. 7 = Sunday`) or clears to
  /// [UnconfiguredTrackingSchedule] when [weekdays] is empty, preserving the
  /// canonical effective-dated [TrackingScheduleCategory.training] history.
  Future<bool> saveTrainingWeekdays(Set<int> weekdays) async {
    const category = TrackingScheduleCategory.training;
    if (_disposed ||
        !_initialized ||
        _loadError != null ||
        isSaving(category)) {
      return false;
    }
    for (final day in weekdays) {
      if (day < DateTime.monday || day > DateTime.sunday) {
        _categoryErrors[category] =
            'Selected training days must use valid Monday–Sunday weekdays.';
        _categorySuccesses.remove(category);
        notifyListeners();
        return false;
      }
    }
    if (weekdays.isEmpty) {
      return clearCategory(category);
    }

    final owner = _repository.currentUserId;
    if (owner == null || !_sameOwner(_activeOwnerId, owner)) {
      _resetForOwner(owner);
      notifyListeners();
      return false;
    }

    final effectiveFrom = effectiveDateForSave(category);
    final schedule = FixedWeekdaysTrackingSchedule(
      weekdays: weekdays,
      effectiveFrom: effectiveFrom,
    );
    final requestGeneration = _generation;

    _savingCategories.add(category);
    _categoryErrors.remove(category);
    _categorySuccesses.remove(category);
    notifyListeners();

    final result = await _repository.savePreference(
      category: category,
      schedule: schedule,
      effectiveFrom: effectiveFrom,
    );
    if (!_isCurrentRequest(requestGeneration, owner)) return false;

    _savingCategories.remove(category);
    switch (result) {
      case TrackingScheduleSuccess<TrackingScheduleEntry>(:final value):
        _history = _history.withEntry(value);
        _drafts[category] = TrackingCategoryDraft.fromSchedule(value.schedule);
        _categoryErrors.remove(category);
        _categorySuccesses[category] =
            'Saved for ${formatStepsDate(value.effectiveFrom)}.';
        notifyListeners();
        return true;
      case TrackingScheduleFailure<TrackingScheduleEntry>():
        _categoryErrors[category] = result.userMessage;
        notifyListeners();
        return false;
    }
  }

  Future<bool> clearCategory(TrackingScheduleCategory category) async {
    if (_disposed ||
        !category.isConfigurable ||
        !_initialized ||
        isSaving(category)) {
      return false;
    }
    final owner = _repository.currentUserId;
    if (owner == null || !_sameOwner(_activeOwnerId, owner)) {
      _resetForOwner(owner);
      notifyListeners();
      return false;
    }

    final effectiveFrom = effectiveDateForSave(category);
    final requestGeneration = _generation;

    _savingCategories.add(category);
    _categoryErrors.remove(category);
    _categorySuccesses.remove(category);
    notifyListeners();

    final result = await _repository.clearPreference(
      category: category,
      effectiveFrom: effectiveFrom,
    );
    if (!_isCurrentRequest(requestGeneration, owner)) return false;

    _savingCategories.remove(category);
    switch (result) {
      case TrackingScheduleSuccess<TrackingScheduleEntry>(:final value):
        _history = _history.withEntry(value);
        _drafts[category] = TrackingCategoryDraft.fromSchedule(value.schedule);
        _categoryErrors.remove(category);
        _categorySuccesses[category] =
            'Cleared effective ${formatStepsDate(value.effectiveFrom)}.';
        notifyListeners();
        return true;
      case TrackingScheduleFailure<TrackingScheduleEntry>():
        _categoryErrors[category] = result.userMessage;
        notifyListeners();
        return false;
    }
  }

  void _syncDraftsFromHistory() {
    _drafts.clear();
    for (final category in TrackingScheduleCategory.configurableCategories) {
      _drafts[category] = TrackingCategoryDraft.fromSchedule(
        latestSavedScheduleFor(category),
      );
    }
  }

  void _handleAuthenticatedUserChange(String? nextOwnerId) {
    if (_disposed) return;
    if (_sameOwner(_activeOwnerId, nextOwnerId)) return;
    _resetForOwner(nextOwnerId);
    notifyListeners();
    if (nextOwnerId != null) {
      unawaited(load(force: true));
    }
  }

  void _resetForOwner(String? ownerId) {
    _generation++;
    _activeOwnerId = ownerId;
    _history = TrackingScheduleHistory.empty();
    _drafts.clear();
    _savingCategories.clear();
    _categoryErrors.clear();
    _categorySuccesses.clear();
    _loading = false;
    _initialized = false;
    _loadError = null;
  }

  bool _isCurrentRequest(int requestGeneration, String requestOwner) =>
      !_disposed &&
      requestGeneration == _generation &&
      _sameOwner(_activeOwnerId, requestOwner) &&
      _sameOwner(_repository.currentUserId, requestOwner);

  bool _sameOwner(String? left, String? right) {
    if (left == null || right == null) return left == right;
    return left.toLowerCase() == right.toLowerCase();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_authSubscription?.cancel());
    super.dispose();
  }
}
