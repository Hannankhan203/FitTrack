import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_brand_colors.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../core/theme/app_semantic_colors.dart';
import '../../../shared/widgets/app_action_button.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_loading_indicator.dart';
import '../../../shared/widgets/section_header.dart';
import '../../progress/domain/tracking_schedule.dart';
import '../../settings/domain/tracking_schedule_preference.dart';
import '../../settings/presentation/tracking_preferences_controller.dart';
import '../../settings/presentation/tracking_preferences_controller_scope.dart';
import '../../steps/domain/daily_steps_values.dart';
import '../domain/workout_reminder_repository.dart';
import '../domain/workout_reminder_settings.dart';
import 'workout_reminder_controller.dart';
import 'workout_reminder_scope.dart';

/// Dedicated settings screen for Gym and Cardio Reminders based on selected
/// weekdays (`Settings -> Notifications -> Workout and cardio reminders`).
///
/// Coordinates notification timing/frequency preferences through
/// [WorkoutReminderController] and persists weekday selections canonically
/// through [TrackingPreferencesController] (`TrackingScheduleCategory.training`)
/// without reusing Tracking Preferences UI or generating random slots in Dart.
class WorkoutReminderSettingsPage extends StatefulWidget {
  const WorkoutReminderSettingsPage({
    this.controller,
    this.trackingController,
    super.key,
  });

  final WorkoutReminderController? controller;
  final TrackingPreferencesController? trackingController;

  @override
  State<WorkoutReminderSettingsPage> createState() =>
      _WorkoutReminderSettingsPageState();
}

class _WorkoutReminderSettingsPageState
    extends State<WorkoutReminderSettingsPage>
    with WidgetsBindingObserver {
  static const double _compactPaddingBreakpoint = 360;
  static const List<int> _weekdaysMondayFirst = <int>[
    DateTime.monday,
    DateTime.tuesday,
    DateTime.wednesday,
    DateTime.thursday,
    DateTime.friday,
    DateTime.saturday,
    DateTime.sunday,
  ];

  WorkoutReminderController? _controller;
  TrackingPreferencesController? _trackingController;

  String? _lastOwnerUserId;
  WorkoutReminderSettings? _lastObservedSavedSettings;
  Set<int> _lastObservedCanonicalWeekdays = const <int>{};

  bool _draftMasterEnabled = WorkoutReminderSettings.defaultMasterEnabled;
  int _draftStartMinuteOfDay = WorkoutReminderSettings.defaultStartMinuteOfDay;
  int _draftEndMinuteOfDay = WorkoutReminderSettings.defaultEndMinuteOfDay;
  int _draftRemindersPerDay = WorkoutReminderSettings.defaultRemindersPerDay;
  Set<int> _draftWeekdays = const <int>{};
  bool _wasCountAutoAdjusted = false;

  bool _isSubmitting = false;
  String? _actionError;
  String? _saveSuccessMessage;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _bindControllers(
      nextWorkoutController:
          widget.controller ?? WorkoutReminderScope.maybeOf(context),
      nextTrackingController:
          widget.trackingController ??
          TrackingPreferencesControllerScope.maybeOf(context),
    );
  }

  @override
  void didUpdateWidget(covariant WorkoutReminderSettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller) ||
        !identical(oldWidget.trackingController, widget.trackingController)) {
      _bindControllers(
        nextWorkoutController:
            widget.controller ?? WorkoutReminderScope.maybeOf(context),
        nextTrackingController:
            widget.trackingController ??
            TrackingPreferencesControllerScope.maybeOf(context),
      );
    }
  }

  void _bindControllers({
    required WorkoutReminderController? nextWorkoutController,
    required TrackingPreferencesController? nextTrackingController,
  }) {
    final workoutChanged = !identical(_controller, nextWorkoutController);
    final trackingChanged = !identical(
      _trackingController,
      nextTrackingController,
    );
    if (!workoutChanged && !trackingChanged) return;

    if (workoutChanged) {
      _controller?.removeListener(_handleControllerChanged);
      _controller = nextWorkoutController;
      _controller?.addListener(_handleControllerChanged);
    }
    if (trackingChanged) {
      _trackingController?.removeListener(_handleTrackingChanged);
      _trackingController = nextTrackingController;
      _trackingController?.addListener(_handleTrackingChanged);
    }

    _lastOwnerUserId = _controller?.activeOwnerUserId;
    _actionError = null;
    _saveSuccessMessage = null;
    _resetDraftsFromControllers();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      final controller = _controller;
      if (controller != null &&
          controller.status != WorkoutReminderControllerStatus.unavailable) {
        unawaited(controller.handleAppResumed());
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller?.removeListener(_handleControllerChanged);
    _trackingController?.removeListener(_handleTrackingChanged);
    super.dispose();
  }

  void _resetDraftsFromControllers() {
    final saved =
        _controller?.settings ?? const WorkoutReminderSettings.defaults();
    _lastObservedSavedSettings = saved;
    _syncSettingsDrafts(saved);

    final canonicalWeekdays = _resolveCanonicalWeekdays();
    _lastObservedCanonicalWeekdays = canonicalWeekdays;
    _draftWeekdays = Set<int>.unmodifiable(canonicalWeekdays);
  }

  Set<int> _resolveCanonicalWeekdays() {
    final tracking = _trackingController;
    final owner = _controller?.activeOwnerUserId;
    if (tracking != null) {
      if (owner == null ||
          !tracking.initialized ||
          tracking.loadError != null ||
          !_sameOwner(tracking.activeOwnerId, owner)) {
        return const <int>{};
      }
      final latest = tracking.latestSavedScheduleFor(
        TrackingScheduleCategory.training,
      );
      return switch (latest) {
        FixedWeekdaysTrackingSchedule(:final sortedWeekdays) =>
          Set<int>.unmodifiable(sortedWeekdays.toSet()),
        FlexibleWeeklyTrackingSchedule() ||
        UnconfiguredTrackingSchedule() => const <int>{},
      };
    }
    final saved = _controller?.settings;
    if (saved == null || owner == null) {
      return const <int>{};
    }
    return Set<int>.unmodifiable(saved.weekdays);
  }

  void _handleControllerChanged() {
    if (!mounted) return;
    final nextOwner = _controller?.activeOwnerUserId;
    if (_lastOwnerUserId != nextOwner) {
      _lastOwnerUserId = nextOwner;
      _isSubmitting = false;
      _actionError = null;
      _saveSuccessMessage = null;
      _resetDraftsFromControllers();
      setState(() {});
      return;
    }

    final nextSaved = _controller?.settings;
    if (nextSaved != null && nextSaved != _lastObservedSavedSettings) {
      final previousSaved = _lastObservedSavedSettings;
      if (previousSaved == null) {
        _syncSettingsDrafts(nextSaved);
      } else {
        if (_draftMasterEnabled == previousSaved.masterEnabled) {
          _draftMasterEnabled = nextSaved.masterEnabled;
        }
        if (_draftStartMinuteOfDay == previousSaved.startMinuteOfDay) {
          _draftStartMinuteOfDay = nextSaved.startMinuteOfDay;
        }
        if (_draftEndMinuteOfDay == previousSaved.endMinuteOfDay) {
          _draftEndMinuteOfDay = nextSaved.endMinuteOfDay;
        }
        if (_draftRemindersPerDay == previousSaved.remindersPerDay ||
            _draftRemindersPerDay ==
                _clampDraftCountForSettings(
                  previousSaved.remindersPerDay,
                  previousSaved,
                )) {
          _draftRemindersPerDay = _clampDraftCountForSettings(
            nextSaved.remindersPerDay,
            nextSaved,
          );
          _wasCountAutoAdjusted = false;
        }
      }
      _lastObservedSavedSettings = nextSaved;

      if (!_hasWindowError) {
        final effectiveMax = _draftEffectiveMaxReminders;
        if (effectiveMax >= WorkoutReminderSettings.minRemindersPerDay &&
            _draftRemindersPerDay > effectiveMax) {
          _draftRemindersPerDay = effectiveMax;
        }
      }

      if (_trackingController == null) {
        final nextCanonical = Set<int>.unmodifiable(nextSaved.weekdays);
        if (setEquals(_draftWeekdays, _lastObservedCanonicalWeekdays)) {
          _draftWeekdays = nextCanonical;
        }
        _lastObservedCanonicalWeekdays = nextCanonical;
      }
    }

    setState(() {});
  }

  void _handleTrackingChanged() {
    if (!mounted) return;
    final nextCanonical = _resolveCanonicalWeekdays();
    if (setEquals(_draftWeekdays, _lastObservedCanonicalWeekdays)) {
      _draftWeekdays = nextCanonical;
    }
    _lastObservedCanonicalWeekdays = nextCanonical;
    setState(() {});
  }

  bool get _isUnsupportedSchema {
    final state = _controller?.reminderState;
    return state != null && !state.isSchemaSupported;
  }

  bool get _isPlatformUnavailable {
    final controller = _controller;
    if (controller == null) return true;
    if (_isUnsupportedSchema) return false;
    return controller.status == WorkoutReminderControllerStatus.unavailable;
  }

  bool get _isInitialLoading {
    final controller = _controller;
    return controller != null &&
        controller.status == WorkoutReminderControllerStatus.loading &&
        controller.reminderState == null;
  }

  bool get _isTrackingAvailableForOwner {
    final tracking = _trackingController;
    final owner = _controller?.activeOwnerUserId;
    if (tracking == null || owner == null) return false;
    return tracking.initialized &&
        !tracking.loading &&
        tracking.loadError == null &&
        _sameOwner(tracking.activeOwnerId, owner);
  }

  bool get _isTrackingBlocked {
    final tracking = _trackingController;
    if (tracking == null) return false;
    final owner = _controller?.activeOwnerUserId;
    if (owner == null) return true;
    if (!tracking.initialized || tracking.loading || tracking.loadError != null) {
      return true;
    }
    return !_sameOwner(tracking.activeOwnerId, owner);
  }

  bool get _isBusy =>
      _isSubmitting ||
      (_controller?.isSaving ?? false) ||
      (_trackingController?.isSaving(TrackingScheduleCategory.training) ??
          false);

  bool get _canEditControls {
    final controller = _controller;
    return controller != null &&
        !_isPlatformUnavailable &&
        !_isUnsupportedSchema &&
        !_isInitialLoading &&
        controller.activeOwnerUserId != null &&
        !_isBusy;
  }

  bool get _canEditWeekdays => _canEditControls && !_isTrackingBlocked;

  WorkoutReminderSettings get _savedSettings =>
      _controller?.settings ?? const WorkoutReminderSettings.defaults();

  bool get _hasUnsavedSettingsChanges {
    final saved = _savedSettings;
    return _draftMasterEnabled != saved.masterEnabled ||
        _draftStartMinuteOfDay != saved.startMinuteOfDay ||
        _draftEndMinuteOfDay != saved.endMinuteOfDay ||
        _draftRemindersPerDay != saved.remindersPerDay;
  }

  bool get _hasUnsavedWeekdayChanges =>
      !setEquals(_draftWeekdays, _lastObservedCanonicalWeekdays);

  bool get _hasUnsavedChanges =>
      _hasUnsavedSettingsChanges || _hasUnsavedWeekdayChanges;

  List<WorkoutSettingsValidationError> get _validationErrors =>
      WorkoutReminderSettings.validateFields(
        startMinuteOfDay: _draftStartMinuteOfDay,
        endMinuteOfDay: _draftEndMinuteOfDay,
        remindersPerDay: _draftRemindersPerDay,
        minSpacingMinutes: _savedSettings.minSpacingMinutes,
        weekdays: _draftWeekdays,
      );

  bool get _hasWindowError =>
      _validationErrors.contains(WorkoutSettingsValidationError.invalidTimeWindow);

  int get _draftEffectiveMaxReminders {
    if (_hasWindowError) return 0;
    return WorkoutReminderSettings.effectiveMaxRemindersForWindow(
      _draftEndMinuteOfDay - _draftStartMinuteOfDay,
      _savedSettings.minSpacingMinutes,
    );
  }

  bool get _canSave {
    if (!_canEditControls || _validationErrors.isNotEmpty || !_hasUnsavedChanges) {
      return false;
    }
    if (_hasUnsavedWeekdayChanges && _isTrackingBlocked) {
      return false;
    }
    return true;
  }

  void _toggleWeekday(int isoDay) {
    if (!_canEditWeekdays) return;
    if (!isValidWorkoutIsoWeekday(isoDay)) return;
    final next = Set<int>.of(_draftWeekdays);
    if (!next.remove(isoDay)) {
      next.add(isoDay);
    }
    setState(() {
      _draftWeekdays = Set<int>.unmodifiable(next);
      _actionError = null;
      _saveSuccessMessage = null;
    });
  }

  Future<void> _pickTime({required bool isStart}) async {
    if (!_canEditControls) return;
    final initialMinute = isStart
        ? _draftStartMinuteOfDay
        : _draftEndMinuteOfDay;
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: initialMinute ~/ 60,
        minute: initialMinute % 60,
      ),
    );
    if (!mounted || picked == null) return;
    final pickedMinute = (picked.hour * 60) + picked.minute;
    final nextStart = isStart ? pickedMinute : _draftStartMinuteOfDay;
    final nextEnd = isStart ? _draftEndMinuteOfDay : pickedMinute;

    setState(() {
      _draftStartMinuteOfDay = nextStart;
      _draftEndMinuteOfDay = nextEnd;
      if (nextStart >= nextEnd) {
        _wasCountAutoAdjusted = false;
      } else {
        final effectiveMax =
            WorkoutReminderSettings.effectiveMaxRemindersForWindow(
              nextEnd - nextStart,
              _savedSettings.minSpacingMinutes,
            );
        if (effectiveMax >= WorkoutReminderSettings.minRemindersPerDay &&
            _draftRemindersPerDay > effectiveMax) {
          _draftRemindersPerDay = effectiveMax;
          _wasCountAutoAdjusted = true;
        } else {
          _wasCountAutoAdjusted = false;
        }
      }
      _actionError = null;
      _saveSuccessMessage = null;
    });
  }

  void _stepReminderCount(int delta) {
    if (!_canEditControls || _hasWindowError) return;
    final effectiveMax = _draftEffectiveMaxReminders;
    if (effectiveMax < WorkoutReminderSettings.minRemindersPerDay) return;
    final next = (_draftRemindersPerDay + delta).clamp(
      WorkoutReminderSettings.minRemindersPerDay,
      effectiveMax,
    );
    if (next == _draftRemindersPerDay) return;
    setState(() {
      _draftRemindersPerDay = next;
      _wasCountAutoAdjusted = false;
      _actionError = null;
      _saveSuccessMessage = null;
    });
  }

  void _resetDrafts() {
    if (_isBusy) return;
    setState(() {
      _resetDraftsFromControllers();
      _actionError = null;
      _saveSuccessMessage = null;
    });
  }

  Future<void> _saveSettings() async {
    final controller = _controller;
    final tracking = _trackingController;
    if (controller == null || !_canSave) return;

    final capturedOwner = controller.activeOwnerUserId;
    if (capturedOwner == null) return;

    final errors = _validationErrors;
    if (errors.isNotEmpty) {
      setState(() {
        _actionError = WorkoutReminderSettings.messageForValidationError(
          errors.first,
        );
        _saveSuccessMessage = null;
      });
      return;
    }

    final savedBefore = _savedSettings;
    final weekdaysChanged = _hasUnsavedWeekdayChanges;
    final settingsChanged = _hasUnsavedSettingsChanges;
    final onlyMasterChanged =
        !weekdaysChanged &&
        _draftMasterEnabled != savedBefore.masterEnabled &&
        _draftStartMinuteOfDay == savedBefore.startMinuteOfDay &&
        _draftEndMinuteOfDay == savedBefore.endMinuteOfDay &&
        _draftRemindersPerDay == savedBefore.remindersPerDay;

    final requestedWeekdays = Set<int>.unmodifiable(_draftWeekdays);

    setState(() {
      _isSubmitting = true;
      _actionError = null;
      _saveSuccessMessage = null;
    });

    try {
      // 1. Canonical Training weekday persistence when weekdays actually changed.
      if (weekdaysChanged && tracking != null) {
        final trackingSaved = await tracking.saveTrainingWeekdays(
          requestedWeekdays,
        );
        if (!mounted ||
            !_sameOwner(controller.activeOwnerUserId, capturedOwner)) {
          return;
        }
        if (!trackingSaved) {
          setState(() {
            _isSubmitting = false;
            _saveSuccessMessage = null;
            _actionError =
                tracking.errorFor(TrackingScheduleCategory.training) ??
                'Could not save workout weekdays. Your previous schedule remains active.';
          });
          return;
        }

        // Refresh observed canonical weekdays after confirmed save.
        _lastObservedCanonicalWeekdays = _resolveCanonicalWeekdays();
        _draftWeekdays = Set<int>.unmodifiable(_lastObservedCanonicalWeekdays);

        final syncResult = await controller
            .syncTrainingWeekdayScheduleFromTracking();
        if (!mounted ||
            !_sameOwner(controller.activeOwnerUserId, capturedOwner)) {
          return;
        }

        if (!settingsChanged) {
          if (syncResult is WorkoutReminderFailure<WorkoutReminderState>) {
            _handleReminderFailure(syncResult, weekdaysAlreadySaved: true);
            return;
          }
          if (controller.status == WorkoutReminderControllerStatus.error ||
              controller.scheduleStatus ==
                  WorkoutScheduleSyncStatus.scheduleFailed) {
            setState(() {
              _isSubmitting = false;
              _saveSuccessMessage = null;
              _actionError =
                  controller.errorMessage ??
                  'Workout days were saved, but native reminder scheduling could not be confirmed. Try saving again.';
            });
            return;
          }

          final currentState = controller.reminderState;
          setState(() {
            _isSubmitting = false;
            _wasCountAutoAdjusted = false;
            _actionError = null;
            _saveSuccessMessage = _successMessageForSave(
              persisted: controller.settings,
              state: currentState,
              weekdaysUpdated: true,
              pendingEntry: controller.pendingTrainingScheduleEntry,
            );
          });
          return;
        }
      }

      // 2. Persist master / active window / daily count (and weekdays if no
      // TrackingPreferencesController is bound).
      final WorkoutReminderResult<WorkoutReminderState> result;
      if (onlyMasterChanged) {
        result = await controller.setMasterEnabled(_draftMasterEnabled);
      } else {
        final baseSettings = controller.settings;
        final nextSettings = baseSettings.copyWith(
          masterEnabled: _draftMasterEnabled,
          startMinuteOfDay: _draftStartMinuteOfDay,
          endMinuteOfDay: _draftEndMinuteOfDay,
          remindersPerDay: _draftRemindersPerDay,
          weekdays: tracking != null
              ? baseSettings.weekdays
              : requestedWeekdays,
        );
        result = await controller.saveSettings(nextSettings);
      }

      if (!mounted ||
          !_sameOwner(controller.activeOwnerUserId, capturedOwner)) {
        return;
      }

      switch (result) {
        case WorkoutReminderSuccess<WorkoutReminderState>(:final value):
          if (value.scheduleStatus ==
              WorkoutScheduleSyncStatus.scheduleFailed) {
            final persisted = value.settings ?? controller.settings;
            setState(() {
              _isSubmitting = false;
              _lastObservedSavedSettings = persisted;
              _syncSettingsDrafts(persisted);
              _saveSuccessMessage = null;
              _actionError =
                  'Reminder preferences were saved, but the next Android workout alarm could not be scheduled. Please try again.';
            });
            return;
          }
          final persisted = value.settings ?? controller.settings;
          setState(() {
            _isSubmitting = false;
            _lastObservedSavedSettings = persisted;
            _syncSettingsDrafts(persisted);
            if (tracking == null) {
              _lastObservedCanonicalWeekdays = Set<int>.unmodifiable(
                persisted.weekdays,
              );
              _draftWeekdays = Set<int>.unmodifiable(persisted.weekdays);
            }
            _actionError = null;
            _saveSuccessMessage = _successMessageForSave(
              persisted: persisted,
              state: value,
              weekdaysUpdated: weekdaysChanged,
              pendingEntry: controller.pendingTrainingScheduleEntry,
            );
          });
        case WorkoutReminderFailure<WorkoutReminderState>():
          _handleReminderFailure(result, weekdaysAlreadySaved: weekdaysChanged);
      }
    } on Object {
      if (!mounted ||
          !_sameOwner(controller.activeOwnerUserId, capturedOwner)) {
        return;
      }
      setState(() {
        _isSubmitting = false;
        _saveSuccessMessage = null;
        _actionError =
            'Unable to save workout reminder settings right now. Your previous confirmed settings remain active.';
      });
    }
  }

  void _syncSettingsDrafts(WorkoutReminderSettings persisted) {
    _draftMasterEnabled = persisted.masterEnabled;
    _draftStartMinuteOfDay = persisted.startMinuteOfDay;
    _draftEndMinuteOfDay = persisted.endMinuteOfDay;
    _draftRemindersPerDay = _clampDraftCountForSettings(
      persisted.remindersPerDay,
      persisted,
    );
    _wasCountAutoAdjusted = false;
  }

  static int _clampDraftCountForSettings(
    int count,
    WorkoutReminderSettings settings,
  ) {
    final effectiveMax = settings.effectiveMaxRemindersPerDay;
    if (effectiveMax < WorkoutReminderSettings.minRemindersPerDay) {
      return count.clamp(
        WorkoutReminderSettings.minRemindersPerDay,
        WorkoutReminderSettings.maxRemindersPerDay,
      );
    }
    return count.clamp(
      WorkoutReminderSettings.minRemindersPerDay,
      effectiveMax,
    );
  }

  void _handleReminderFailure(
    WorkoutReminderFailure<WorkoutReminderState> failure, {
    required bool weekdaysAlreadySaved,
  }) {
    final partialSettings = failure.state?.settings;
    if (failure.kind == WorkoutReminderFailureKind.schedulingFailed &&
        partialSettings != null) {
      _lastObservedSavedSettings = partialSettings;
      _syncSettingsDrafts(partialSettings);
    }
    setState(() {
      _isSubmitting = false;
      _saveSuccessMessage = null;
      _actionError = _failureMessage(
        failure.kind,
        validationErrors: failure.validationErrors,
        nativeMessage: failure.message,
        weekdaysAlreadySaved: weekdaysAlreadySaved,
      );
    });
  }

  String _successMessageForSave({
    required WorkoutReminderSettings persisted,
    required WorkoutReminderState? state,
    required bool weekdaysUpdated,
    required TrackingScheduleEntry? pendingEntry,
  }) {
    if (!persisted.masterEnabled) {
      if (weekdaysUpdated && pendingEntry != null) {
        return 'Workout weekdays saved for ${formatStepsDate(pendingEntry.effectiveFrom)}. '
            'Reminders remain turned off.';
      }
      return 'Workout and cardio reminders turned off. Your preferences are saved.';
    }

    if (weekdaysUpdated &&
        pendingEntry != null &&
        pendingEntry.schedule is UnconfiguredTrackingSchedule) {
      return 'Workout days cleared effective ${formatStepsDate(pendingEntry.effectiveFrom)}. '
          'No future workout reminders will be scheduled.';
    }

    if (weekdaysUpdated && pendingEntry != null) {
      return 'Settings saved. Updated workout days take effect ${formatStepsDate(pendingEntry.effectiveFrom)}.';
    }

    final effectiveNowWeekdays = _trackingController != null
        ? _resolveCanonicalWeekdays()
        : persisted.weekdays;
    if (effectiveNowWeekdays.isEmpty && pendingEntry == null) {
      return 'Settings saved. Select at least one workout day below so reminders can be scheduled.';
    }

    if (state != null && !state.permission.canShowNotification) {
      return switch (state.permission.uiState) {
        WorkoutPermissionUiState.channelMissing ||
        WorkoutPermissionUiState.channelBlocked ||
        WorkoutPermissionUiState.notificationsDisabled ||
        WorkoutPermissionUiState.channelError =>
          'Settings saved, but Android notification settings currently block workout alerts. Check the status above.',
        _ =>
          'Settings saved. Allow notifications above so scheduled workout alerts can appear.',
      };
    }

    if (state != null && state.isTodayScheduled && state.isCompletedToday) {
      return 'Workout reminder settings saved. Today\'s activity is already logged, so alerts resume on your next workout day.';
    }

    return 'Workout and cardio reminder settings saved.';
  }

  String _failureMessage(
    WorkoutReminderFailureKind kind, {
    List<WorkoutSettingsValidationError> validationErrors =
        const <WorkoutSettingsValidationError>[],
    String? nativeMessage,
    bool weekdaysAlreadySaved = false,
  }) {
    if (validationErrors.isNotEmpty) {
      return WorkoutReminderSettings.messageForValidationError(
        validationErrors.first,
      );
    }
    if (kind == WorkoutReminderFailureKind.storageError &&
        _isUnsupportedSchema) {
      return 'Your saved workout reminder format is not supported by this version of FitTrack.';
    }
    final prefix = weekdaysAlreadySaved
        ? 'Your workout weekdays were updated, but reminder settings could not be updated: '
        : '';
    if (nativeMessage != null && nativeMessage.trim().isNotEmpty) {
      return '$prefix${nativeMessage.trim()}';
    }
    final base = switch (kind) {
      WorkoutReminderFailureKind.unsupportedPlatform ||
      WorkoutReminderFailureKind.unavailable =>
        'Workout and cardio reminders require Android scheduling and notifications and are unavailable on this platform.',
      WorkoutReminderFailureKind.invalidOwner ||
      WorkoutReminderFailureKind.ownerMismatch =>
        'Sign in again to manage workout reminders for your account.',
      WorkoutReminderFailureKind.invalidSettings ||
      WorkoutReminderFailureKind.invalidSnapshot ||
      WorkoutReminderFailureKind.invalidArguments =>
        'Check your workout reminder active window, daily count, and selected days.',
      WorkoutReminderFailureKind.schedulingFailed =>
        'Reminder preferences were saved, but the next Android workout alarm could not be scheduled. Please try again.',
      WorkoutReminderFailureKind.storageError =>
        'Could not save workout reminder settings on this device. Your previous confirmed settings remain active.',
      WorkoutReminderFailureKind.unexpected =>
        'Unable to save workout reminder settings right now. Your previous confirmed settings remain active.',
    };
    return '$prefix$base';
  }

  Future<void> _requestPermission() async {
    final controller = _controller;
    if (controller == null || controller.isRequestingPermission) return;
    await controller.requestPermission();
  }

  Future<void> _refreshStatus() async {
    final controller = _controller;
    if (controller == null) return;
    if (controller.activeOwnerUserId != null) {
      await controller.handleAppResumed();
    } else {
      await controller.refreshPermission();
    }
  }

  Future<void> _openNotificationSettings() async {
    final controller = _controller;
    if (controller == null) return;
    final result = await controller.openNotificationSettings();
    if (!mounted) return;
    final opened = switch (result) {
      WorkoutReminderSuccess<bool>(:final value) => value,
      WorkoutReminderFailure<bool>() => false,
    };
    if (!opened) {
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text(
              'Unable to open Android notification settings on this device.',
            ),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    final tracking = _trackingController;
    final theme = Theme.of(context);
    final brand = context.brandColors;
    final colors = theme.colorScheme;
    final semantic = theme.extension<AppSemanticColors>();

    final isPlatformUnavailable = _isPlatformUnavailable;
    final isUnsupportedSchema = _isUnsupportedSchema;
    final isInitialLoading = _isInitialLoading;
    final isSignedIn = controller?.activeOwnerUserId != null;
    final isBusy = _isBusy;
    final canEditControls = _canEditControls;
    final canEditWeekdays = _canEditWeekdays;
    final hasUnsavedChanges = _hasUnsavedChanges;
    final hasWindowError = _hasWindowError;
    final canSave = _canSave;

    final displayedError =
        _actionError ??
        ((controller != null &&
                controller.status == WorkoutReminderControllerStatus.error &&
                !isUnsupportedSchema)
            ? controller.errorMessage
            : null);

    final trackingReady = _isTrackingAvailableForOwner && tracking != null;
    final activeTrainingSchedule = trackingReady
        ? tracking.activeScheduleFor(TrackingScheduleCategory.training)
        : null;
    final pendingTrainingEntry = trackingReady
        ? tracking.pendingEntryFor(TrackingScheduleCategory.training)
        : null;
    final latestTrainingSchedule = trackingReady
        ? tracking.latestSavedScheduleFor(TrackingScheduleCategory.training)
        : null;

    return Scaffold(
      appBar: AppBar(title: const Text('Workout and cardio reminders')),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, viewport) => SingleChildScrollView(
            key: const Key('workout_reminder_settings_scroll'),
            padding: EdgeInsets.symmetric(
              horizontal: viewport.maxWidth < _compactPaddingBreakpoint
                  ? AppSpacing.md
                  : AppSpacing.lg,
              vertical: AppSpacing.lg,
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: AppSizes.pageContentCompact,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SectionHeader(
                      title: 'Workout and cardio reminders',
                      subtitle:
                          'Choose which weekdays to send reminders until you log a gym workout or cardio session.',
                      leading: ExcludeSemantics(
                        child: SizedBox.square(
                          dimension: AppIconSizes.large,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: brand.surface,
                              borderRadius: BorderRadius.circular(
                                AppRadii.compact,
                              ),
                            ),
                            child: Icon(
                              Icons.fitness_center_outlined,
                              size: AppIconSizes.standard,
                              color: brand.electricLime,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    if (isBusy) ...[
                      Semantics(
                        container: true,
                        liveRegion: true,
                        label: 'Saving workout reminder settings',
                        child: const LinearProgressIndicator(
                          key: Key('workout_reminder_saving_indicator'),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                    ],
                    if (isPlatformUnavailable) ...[
                      _StatusNoticeBanner(
                        key: const Key('workout_reminder_unavailable_banner'),
                        icon: Icons.phonelink_erase_outlined,
                        message:
                            'Workout and cardio reminders require Android scheduling and notifications and are unavailable on this platform.',
                        backgroundColor:
                            semantic?.warningContainer ??
                            colors.surfaceContainerHighest,
                        foregroundColor:
                            semantic?.onWarningContainer ?? colors.onSurface,
                      ),
                      const SizedBox(height: AppSpacing.md),
                    ] else if (isUnsupportedSchema) ...[
                      _StatusNoticeBanner(
                        key: const Key(
                          'workout_reminder_unsupported_schema_banner',
                        ),
                        icon: Icons.error_outline,
                        message:
                            'Your saved workout reminder format is not supported by this version of FitTrack. Update the app to manage reminders.',
                        backgroundColor: colors.errorContainer,
                        foregroundColor: colors.onErrorContainer,
                      ),
                      const SizedBox(height: AppSpacing.md),
                    ] else if (isInitialLoading) ...[
                      const AppCard(
                        key: Key('workout_reminder_loading_card'),
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            vertical: AppSpacing.lg,
                          ),
                          child: Center(
                            child: AppLoadingIndicator(
                              message: 'Loading workout reminders…',
                              presentation: LoadingPresentation.section,
                            ),
                          ),
                        ),
                      ),
                    ] else if (!isSignedIn) ...[
                      _StatusNoticeBanner(
                        key: const Key('workout_reminder_signed_out_banner'),
                        icon: Icons.person_off_outlined,
                        message:
                            'Sign in to configure workout and cardio reminders for your account.',
                        backgroundColor: colors.surfaceContainerHighest,
                        foregroundColor: colors.onSurface,
                      ),
                      const SizedBox(height: AppSpacing.md),
                    ],
                    if (!isInitialLoading &&
                        !isPlatformUnavailable &&
                        !isUnsupportedSchema &&
                        controller != null) ...[
                      if (displayedError != null) ...[
                        _StatusNoticeBanner(
                          key: const Key('workout_reminder_error_banner'),
                          icon: Icons.error_outline,
                          message: displayedError,
                          backgroundColor: colors.errorContainer,
                          foregroundColor: colors.onErrorContainer,
                        ),
                        const SizedBox(height: AppSpacing.md),
                      ] else if (_saveSuccessMessage != null) ...[
                        _StatusNoticeBanner(
                          key: const Key('workout_reminder_save_success'),
                          icon: Icons.check_circle_outline,
                          message: _saveSuccessMessage!,
                          backgroundColor:
                              semantic?.successContainer ??
                              colors.primaryContainer,
                          foregroundColor:
                              semantic?.onSuccessContainer ??
                              colors.onPrimaryContainer,
                        ),
                        const SizedBox(height: AppSpacing.md),
                      ],
                      _WorkoutPermissionCard(
                        permission: controller.permission,
                        isRequestingPermission:
                            controller.isRequestingPermission,
                        onRequestPermission: () =>
                            unawaited(_requestPermission()),
                        onOpenSettings: () =>
                            unawaited(_openNotificationSettings()),
                        onRefreshStatus: () => unawaited(_refreshStatus()),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      _MasterSwitchCard(
                        masterEnabled: _draftMasterEnabled,
                        enabled: canEditControls,
                        onChanged: (value) {
                          if (!canEditControls) return;
                          setState(() {
                            _draftMasterEnabled = value;
                            _actionError = null;
                            _saveSuccessMessage = null;
                          });
                        },
                      ),
                      const SizedBox(height: AppSpacing.md),
                      _buildWeekdaysCard(
                        context,
                        tracking: tracking,
                        isSignedIn: isSignedIn,
                        canEditWeekdays: canEditWeekdays,
                        activeTrainingSchedule: activeTrainingSchedule,
                        pendingTrainingEntry: pendingTrainingEntry,
                        latestTrainingSchedule: latestTrainingSchedule,
                      ),
                      const SizedBox(height: AppSpacing.md),
                      _buildActiveWindowCard(
                        context,
                        canEditControls: canEditControls,
                        hasWindowError: hasWindowError,
                      ),
                      const SizedBox(height: AppSpacing.md),
                      _buildDailyCountCard(
                        context,
                        canEditControls: canEditControls,
                        hasWindowError: hasWindowError,
                        effectiveMaxReminders: _draftEffectiveMaxReminders,
                      ),
                      const SizedBox(height: AppSpacing.md),
                      AppCard(
                        key: const Key('workout_reminder_actions_card'),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (hasUnsavedChanges &&
                                _validationErrors.isEmpty) ...[
                              Text(
                                'You have unsaved reminder changes.',
                                key: const Key(
                                  'workout_reminder_unsaved_indicator',
                                ),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colors.primary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: AppSpacing.sm),
                            ],
                            AppActionButton(
                              key: const Key('workout_reminder_save'),
                              label: isBusy ? 'Saving…' : 'Save settings',
                              leadingIcon: Icons.check_rounded,
                              isLoading: isBusy,
                              expand: true,
                              onPressed: canSave
                                  ? () => unawaited(_saveSettings())
                                  : null,
                            ),
                            if (hasUnsavedChanges && !isBusy) ...[
                              const SizedBox(height: AppSpacing.xs),
                              AppActionButton(
                                key: const Key('workout_reminder_reset'),
                                label: 'Discard changes',
                                variant: AppButtonVariant.text,
                                expand: true,
                                onPressed: _resetDrafts,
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
          ),
        ),
      ),
    );
  }

  Widget _buildWeekdaysCard(
    BuildContext context, {
    required TrackingPreferencesController? tracking,
    required bool isSignedIn,
    required bool canEditWeekdays,
    required TrackingSchedule? activeTrainingSchedule,
    required TrackingScheduleEntry? pendingTrainingEntry,
    required TrackingSchedule? latestTrainingSchedule,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final semantic = theme.extension<AppSemanticColors>();

    final trackingLoading =
        tracking != null && isSignedIn && tracking.loading;
    final trackingError =
        tracking != null && isSignedIn ? tracking.loadError : null;
    final isTrackingUnavailable =
        tracking != null &&
        isSignedIn &&
        !trackingLoading &&
        trackingError == null &&
        !tracking.initialized;

    return AppCard(
      key: const Key('workout_reminder_weekdays_card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Workout days',
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Select the days of the week you want to receive workout and cardio reminders.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          if (trackingLoading) ...[
            const SizedBox(height: AppSpacing.sm),
            const LinearProgressIndicator(
              key: Key('workout_reminder_tracking_loading'),
              semanticsLabel: 'Loading workout schedule',
            ),
          ] else if (tracking != null && trackingError != null) ...[
            const SizedBox(height: AppSpacing.sm),
            _StatusNoticeBanner(
              key: const Key('workout_reminder_tracking_error'),
              icon: Icons.error_outline,
              message: trackingError,
              backgroundColor: colors.errorContainer,
              foregroundColor: colors.onErrorContainer,
            ),
            const SizedBox(height: AppSpacing.sm),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton.icon(
                key: const Key('workout_reminder_tracking_retry'),
                onPressed: () => unawaited(tracking.retry()),
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Retry loading schedule'),
              ),
            ),
          ] else if (isTrackingUnavailable) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Loading your workout schedule…',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              for (final isoDay in _weekdaysMondayFirst)
                _WeekdaySelectionChip(
                  isoDay: isoDay,
                  selected: _draftWeekdays.contains(isoDay),
                  enabled: canEditWeekdays,
                  onToggle: () => _toggleWeekday(isoDay),
                ),
            ],
          ),
          if (_draftWeekdays.isEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            _StatusNoticeBanner(
              key: const Key('workout_reminder_empty_weekdays_note'),
              icon: Icons.event_busy_outlined,
              message:
                  'No workout days selected. No workout reminders will be scheduled, and unselected days are not counted as missed.',
              backgroundColor: colors.surfaceContainerHighest,
              foregroundColor: colors.onSurface,
            ),
          ],
          if (latestTrainingSchedule
              case FlexibleWeeklyTrackingSchedule(:final daysPerWeek))
            if (_draftWeekdays.isEmpty) ...[
              const SizedBox(height: AppSpacing.sm),
              _StatusNoticeBanner(
                key: const Key('workout_reminder_flexible_note'),
                icon: Icons.info_outline,
                message:
                    'Your Training preference is currently $daysPerWeek '
                    '${daysPerWeek == 1 ? 'day' : 'days'} per week without specific weekdays. '
                    'Your flexible target stays untouched unless you select specific days above and save.',
                backgroundColor:
                    semantic?.infoContainer ?? colors.surfaceContainerHighest,
                foregroundColor:
                    semantic?.onInfoContainer ?? colors.onSurface,
              ),
            ],
          if (tracking != null && _isTrackingAvailableForOwner) ...[
            const SizedBox(height: AppSpacing.sm),
            _EffectiveScheduleNotice(
              tracking: tracking,
              activeSchedule: activeTrainingSchedule,
              pendingEntry: pendingTrainingEntry,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildActiveWindowCard(
    BuildContext context, {
    required bool canEditControls,
    required bool hasWindowError,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final startText = formatWorkoutReminderMinuteOfDay(
      _draftStartMinuteOfDay,
    );
    final endText = formatWorkoutReminderMinuteOfDay(_draftEndMinuteOfDay);

    return AppCard(
      key: const Key('workout_reminder_window_card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Active reminder hours',
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Reminders are spread randomly inside this same-day window '
            '($startText–$endText) with at least ${_savedSettings.minSpacingMinutes} minutes between alerts.',
            key: const Key('workout_reminder_window_summary'),
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          LayoutBuilder(
            builder: (context, constraints) {
              final startButton = _TimeWindowButton(
                key: const Key('workout_reminder_start_time'),
                label: 'Start time',
                valueText: startText,
                icon: Icons.wb_sunny_outlined,
                onTap: canEditControls
                    ? () => unawaited(_pickTime(isStart: true))
                    : null,
              );
              final endButton = _TimeWindowButton(
                key: const Key('workout_reminder_end_time'),
                label: 'End time',
                valueText: endText,
                icon: Icons.nights_stay_outlined,
                onTap: canEditControls
                    ? () => unawaited(_pickTime(isStart: false))
                    : null,
              );

              if (constraints.maxWidth < 340) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    startButton,
                    const SizedBox(height: AppSpacing.sm),
                    endButton,
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: startButton),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(child: endButton),
                ],
              );
            },
          ),
          if (hasWindowError) ...[
            const SizedBox(height: AppSpacing.sm),
            _StatusNoticeBanner(
              key: const Key('workout_reminder_window_error'),
              icon: Icons.error_outline,
              message: WorkoutReminderSettings.messageForValidationError(
                WorkoutSettingsValidationError.invalidTimeWindow,
              ),
              backgroundColor: colors.errorContainer,
              foregroundColor: colors.onErrorContainer,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDailyCountCard(
    BuildContext context, {
    required bool canEditControls,
    required bool hasWindowError,
    required int effectiveMaxReminders,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final canDecrement =
        canEditControls &&
        !hasWindowError &&
        _draftRemindersPerDay > WorkoutReminderSettings.minRemindersPerDay;
    final canIncrement =
        canEditControls &&
        !hasWindowError &&
        _draftRemindersPerDay < effectiveMaxReminders;
    final countLabel = _draftRemindersPerDay == 1
        ? '1 reminder per day'
        : '$_draftRemindersPerDay reminders per day';

    final String helperText;
    if (hasWindowError) {
      helperText =
          'Choose valid start and end hours above to set your daily reminder count.';
    } else if (_draftRemindersPerDay >= effectiveMaxReminders) {
      final noun = effectiveMaxReminders == 1 ? 'reminder' : 'reminders';
      helperText =
          "You've reached the maximum of $effectiveMaxReminders $noun for these hours.";
    } else {
      final noun = effectiveMaxReminders == 1 ? 'reminder' : 'reminders';
      helperText =
          'You can set up to $effectiveMaxReminders $noun during these hours.';
    }

    return AppCard(
      key: const Key('workout_reminder_count_card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Daily reminder count',
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              Semantics(
                button: true,
                enabled: canDecrement,
                label: 'Decrease reminders per day',
                child: IconButton.outlined(
                  key: const Key('workout_reminder_count_decrement'),
                  onPressed: canDecrement ? () => _stepReminderCount(-1) : null,
                  tooltip: 'Decrease reminders per day',
                  icon: const Icon(Icons.remove_rounded),
                ),
              ),
              Expanded(
                child: Text(
                  countLabel,
                  key: const Key('workout_reminder_count_value'),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              Semantics(
                button: true,
                enabled: canIncrement,
                label: 'Increase reminders per day',
                child: IconButton.outlined(
                  key: const Key('workout_reminder_count_increment'),
                  onPressed: canIncrement ? () => _stepReminderCount(1) : null,
                  tooltip: 'Increase reminders per day',
                  icon: const Icon(Icons.add_rounded),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          if (!hasWindowError && _wasCountAutoAdjusted) ...[
            Text(
              'Your reminder count was adjusted to fit your selected hours.',
              key: const Key('workout_reminder_count_adjusted_note'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
          ],
          Text(
            helperText,
            key: const Key('workout_reminder_count_helper'),
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  static bool _sameOwner(String? left, String? right) {
    final normalizedLeft = normalizeWorkoutReminderOwner(left);
    final normalizedRight = normalizeWorkoutReminderOwner(right);
    return normalizedLeft != null && normalizedLeft == normalizedRight;
  }
}

class _WorkoutPermissionCard extends StatelessWidget {
  const _WorkoutPermissionCard({
    required this.permission,
    required this.isRequestingPermission,
    required this.onRequestPermission,
    required this.onOpenSettings,
    required this.onRefreshStatus,
  });

  final WorkoutNotificationPermissionSnapshot permission;
  final bool isRequestingPermission;
  final VoidCallback onRequestPermission;
  final VoidCallback onOpenSettings;
  final VoidCallback onRefreshStatus;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final semantic = theme.extension<AppSemanticColors>();

    final (
      IconData icon,
      Color badgeBg,
      Color badgeFg,
      String title,
      String description,
      bool showAllowButton,
      bool showSettingsButton,
    ) = switch (permission.uiState) {
      WorkoutPermissionUiState.granted => (
        Icons.check_circle_outline,
        semantic?.successContainer ?? colors.primaryContainer,
        semantic?.onSuccessContainer ?? colors.onPrimaryContainer,
        'Notifications allowed',
        'Workout and cardio reminders can appear on this device.',
        false,
        false,
      ),
      WorkoutPermissionUiState.notYetRequested => (
        Icons.notifications_none_outlined,
        semantic?.infoContainer ?? colors.surfaceContainerHighest,
        semantic?.onInfoContainer ?? colors.onSurface,
        'Notification permission needed',
        'Allow notifications so Android can display your workout and cardio reminders.',
        true,
        false,
      ),
      WorkoutPermissionUiState.denied => (
        Icons.notifications_off_outlined,
        semantic?.warningContainer ?? colors.errorContainer,
        semantic?.onWarningContainer ?? colors.onErrorContainer,
        'Notification permission denied',
        'Android notification permission is required for workout reminders to appear.',
        true,
        true,
      ),
      WorkoutPermissionUiState.permanentlyDenied => (
        Icons.block_outlined,
        colors.errorContainer,
        colors.onErrorContainer,
        'Notifications blocked in settings',
        'Allow notifications in Android settings so workout reminders can appear.',
        false,
        true,
      ),
      WorkoutPermissionUiState.notificationsDisabled => (
        Icons.notifications_paused_outlined,
        colors.errorContainer,
        colors.onErrorContainer,
        'App notifications are turned off',
        'Notifications are turned off for FitTrack in Android settings.',
        false,
        true,
      ),
      WorkoutPermissionUiState.channelMissing => (
        Icons.warning_amber_outlined,
        semantic?.warningContainer ?? colors.errorContainer,
        semantic?.onWarningContainer ?? colors.onErrorContainer,
        'Workout reminder channel unavailable',
        'Refresh status or open Android notification settings to check FitTrack alerts.',
        false,
        true,
      ),
      WorkoutPermissionUiState.channelBlocked => (
        Icons.tune_outlined,
        colors.errorContainer,
        colors.onErrorContainer,
        'Workout reminder channel is disabled',
        'Workout and cardio notifications are turned off in Android notification settings.',
        false,
        true,
      ),
      WorkoutPermissionUiState.channelError => (
        Icons.error_outline,
        colors.errorContainer,
        colors.onErrorContainer,
        'Could not check notification settings',
        'Refresh status to try again or review Android notification settings.',
        false,
        permission.notificationManagerAvailable,
      ),
      WorkoutPermissionUiState.unavailable => (
        Icons.info_outline,
        colors.surfaceContainerHighest,
        colors.onSurfaceVariant,
        'Notification status unavailable',
        'Notification status could not be checked right now.',
        false,
        false,
      ),
    };

    return AppCard(
      key: const Key('workout_permission_card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ExcludeSemantics(
                child: SizedBox.square(
                  dimension: AppIconSizes.large,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: badgeBg,
                      borderRadius: BorderRadius.circular(AppRadii.compact),
                    ),
                    child: Icon(
                      icon,
                      size: AppIconSizes.standard,
                      color: badgeFg,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      key: const Key('workout_permission_status'),
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      description,
                      key: const Key('workout_permission_description'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (showAllowButton ||
              showSettingsButton ||
              permission.uiState != WorkoutPermissionUiState.granted) ...[
            const SizedBox(height: AppSpacing.md),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                if (showAllowButton)
                  AppActionButton(
                    key: const Key('workout_permission_allow_button'),
                    label: isRequestingPermission
                        ? 'Requesting…'
                        : 'Allow notifications',
                    leadingIcon: Icons.notifications_active_outlined,
                    isLoading: isRequestingPermission,
                    onPressed: onRequestPermission,
                  ),
                if (showSettingsButton)
                  AppActionButton(
                    key: const Key('workout_permission_open_settings_button'),
                    label: 'Open notification settings',
                    leadingIcon: Icons.settings_outlined,
                    variant: showAllowButton
                        ? AppButtonVariant.secondary
                        : AppButtonVariant.primary,
                    onPressed: onOpenSettings,
                  ),
                AppActionButton(
                  key: const Key('workout_permission_refresh_button'),
                  label: 'Refresh status',
                  leadingIcon: Icons.refresh,
                  variant: AppButtonVariant.text,
                  onPressed: onRefreshStatus,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _MasterSwitchCard extends StatelessWidget {
  const _MasterSwitchCard({
    required this.masterEnabled,
    required this.enabled,
    required this.onChanged,
  });

  final bool masterEnabled;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final subtitle = masterEnabled
        ? 'On. Reminders are scheduled on your selected workout days.'
        : 'Off. Your selected workout days and hours are kept.';

    return AppCard(
      key: const Key('workout_reminder_master_card'),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.card,
        vertical: AppSpacing.xs,
      ),
      child: Semantics(
        container: true,
        toggled: masterEnabled,
        enabled: enabled,
        label: 'Workout and cardio reminders',
        onTap: enabled ? () => onChanged(!masterEnabled) : null,
        child: ExcludeSemantics(
          child: SwitchListTile.adaptive(
            key: const Key('workout_reminder_master_switch'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Workout and cardio reminders'),
            subtitle: Text(subtitle),
            value: masterEnabled,
            onChanged: enabled ? onChanged : null,
          ),
        ),
      ),
    );
  }
}

class _WeekdaySelectionChip extends StatelessWidget {
  const _WeekdaySelectionChip({
    required this.isoDay,
    required this.selected,
    required this.enabled,
    required this.onToggle,
  });

  final int isoDay;
  final bool selected;
  final bool enabled;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final fullName = workoutReminderWeekdayLabel(isoDay);
    final shortName = workoutReminderWeekdayShortLabel(isoDay);
    final stateLabel = selected ? 'selected for workout reminders' : 'rest day';

    return Semantics(
      container: true,
      button: true,
      selected: selected,
      enabled: enabled,
      label: '$fullName, $stateLabel',
      child: ExcludeSemantics(
        child: FilterChip(
          key: Key('workout_reminder_weekday_$isoDay'),
          label: Text(shortName),
          selected: selected,
          onSelected: enabled ? (_) => onToggle() : null,
        ),
      ),
    );
  }
}

class _EffectiveScheduleNotice extends StatelessWidget {
  const _EffectiveScheduleNotice({
    required this.tracking,
    required this.activeSchedule,
    required this.pendingEntry,
  });

  final TrackingPreferencesController tracking;
  final TrackingSchedule? activeSchedule;
  final TrackingScheduleEntry? pendingEntry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final saveDate = tracking.effectiveDateForSave(
      TrackingScheduleCategory.training,
    );
    final saveDateText = formatStepsDate(saveDate);
    final isLocked = tracking.isNextEffectiveDateLocked(
      TrackingScheduleCategory.training,
    );

    final String policyText;
    if (isLocked) {
      policyText =
          'A schedule already starts ${formatStepsDate(tracking.nextEffectiveDate)}. '
          'New weekday changes take effect Monday, $saveDateText.';
    } else if (tracking.takesEffectToday) {
      policyText = 'Weekday changes take effect today ($saveDateText).';
    } else {
      policyText =
          'Weekday changes take effect Monday, $saveDateText. This week stays unchanged.';
    }

    return DecoratedBox(
      key: const Key('workout_reminder_effective_date_notice'),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(AppRadii.control),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (activeSchedule != null) ...[
              Text(
                'Active this week: ${describeTrackingSchedule(activeSchedule!)}',
                key: const Key('workout_reminder_active_schedule_summary'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurface,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
            ],
            if (pendingEntry case final pending?) ...[
              Text(
                'Scheduled from ${formatStepsDate(pending.effectiveFrom)}: '
                '${describeTrackingSchedule(pending.schedule)}',
                key: const Key('workout_reminder_pending_schedule_note'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
            ],
            Text(
              policyText,
              key: const Key('workout_reminder_effective_policy_note'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TimeWindowButton extends StatelessWidget {
  const _TimeWindowButton({
    required this.label,
    required this.valueText,
    required this.icon,
    required this.onTap,
    super.key,
  });

  final String label;
  final String valueText;
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Semantics(
      container: true,
      button: true,
      enabled: onTap != null,
      label: '$label: $valueText',
      child: OutlinedButton(
        onPressed: onTap,
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(
            AppSizes.minimumTapTarget,
            AppSizes.minimumTapTarget,
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadii.control),
          ),
        ),
        child: ExcludeSemantics(
          child: Row(
            children: [
              Icon(
                icon,
                size: AppIconSizes.standard,
                color: onTap != null ? colors.primary : colors.onSurfaceVariant,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    Text(
                      valueText,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatusNoticeBanner extends StatelessWidget {
  const _StatusNoticeBanner({
    required this.icon,
    required this.message,
    required this.backgroundColor,
    required this.foregroundColor,
    super.key,
  });

  final IconData icon;
  final String message;
  final Color backgroundColor;
  final Color foregroundColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      container: true,
      liveRegion: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: backgroundColor,
          borderRadius: BorderRadius.circular(AppRadii.control),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ExcludeSemantics(
                child: Icon(
                  icon,
                  size: AppIconSizes.standard,
                  color: foregroundColor,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  message,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: foregroundColor,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
