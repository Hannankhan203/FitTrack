import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_brand_colors.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../core/theme/app_semantic_colors.dart';
import '../../../shared/widgets/app_action_button.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/section_header.dart';
import '../domain/hydration_goal.dart';
import '../domain/hydration_reminder_repository.dart';
import '../domain/hydration_reminder_settings.dart';
import '../domain/hydration_repository.dart';
import 'hydration_reminder_controller.dart';
import 'hydration_reminder_scope.dart';
import 'hydration_repository_scope.dart';

/// User-facing settings screen for FitTrack Smart Hydration Reminders.
///
/// Manages only hydration reminder configuration and Android notification
/// status independently of step-tracking notifications and daily water goals.
class HydrationReminderSettingsPage extends StatefulWidget {
  const HydrationReminderSettingsPage({
    this.controller,
    this.goalRepository,
    super.key,
  });

  final HydrationReminderController? controller;
  final HydrationGoalRepository? goalRepository;

  @override
  State<HydrationReminderSettingsPage> createState() =>
      _HydrationReminderSettingsPageState();
}

class _HydrationReminderSettingsPageState
    extends State<HydrationReminderSettingsPage>
    with WidgetsBindingObserver {
  static const double _compactPaddingBreakpoint = 360;

  HydrationReminderController? _controller;
  HydrationGoalRepository? _goalRepository;
  String? _draftOwnerUserId;
  HydrationReminderSettings? _lastObservedSavedSettings;

  late bool _draftEnabled;
  late int _draftStartMinuteOfDay;
  late int _draftEndMinuteOfDay;
  late int _draftIntervalMinutes;
  late bool _draftPauseWhenDailyGoalReached;

  int? _loadedGoalMl;
  bool _hasAttemptedGoalLoad = false;
  int _goalLoadGeneration = 0;

  bool _isSubmitting = false;
  String? _saveError;
  String? _saveSuccessMessage;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    const defaults = HydrationReminderSettings.defaults();
    _applyDraftFromSettings(defaults);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextController =
        widget.controller ?? HydrationReminderScope.maybeOf(context);
    final nextGoalRepo =
        widget.goalRepository ?? HydrationRepositoryScope.goalsOf(context);
    final controllerChanged = !identical(_controller, nextController);
    if (controllerChanged) {
      _controller?.removeListener(_handleControllerChanged);
      _controller = nextController;
      _controller?.addListener(_handleControllerChanged);
      _syncFromController(forceDraftReset: true);
      if (nextController != null &&
          nextController.status != HydrationReminderControllerStatus.unavailable &&
          nextController.activeOwnerUserId != null) {
        unawaited(nextController.refreshSchedulingState());
      }
    }
    if (!identical(_goalRepository, nextGoalRepo)) {
      _goalRepository = nextGoalRepo;
      _hasAttemptedGoalLoad = false;
    }
    _maybeLoadGoalOnce();
  }

  @override
  void didUpdateWidget(covariant HydrationReminderSettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      final nextController =
          widget.controller ?? HydrationReminderScope.maybeOf(context);
      _controller?.removeListener(_handleControllerChanged);
      _controller = nextController;
      _controller?.addListener(_handleControllerChanged);
      _syncFromController(forceDraftReset: true);
      if (nextController != null &&
          nextController.status != HydrationReminderControllerStatus.unavailable &&
          nextController.activeOwnerUserId != null) {
        unawaited(nextController.refreshSchedulingState());
      }
    }
    if (!identical(oldWidget.goalRepository, widget.goalRepository)) {
      _goalRepository =
          widget.goalRepository ?? HydrationRepositoryScope.goalsOf(context);
      _hasAttemptedGoalLoad = false;
      _maybeLoadGoalOnce();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      final controller = _controller;
      if (controller != null &&
          controller.status != HydrationReminderControllerStatus.unavailable) {
        unawaited(controller.refreshSchedulingState());
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller?.removeListener(_handleControllerChanged);
    super.dispose();
  }

  void _handleControllerChanged() {
    if (!mounted) return;
    final previousOwner = _draftOwnerUserId;
    final ownerChanged = previousOwner != _controller?.activeOwnerUserId;
    _syncFromController(forceDraftReset: ownerChanged);
    if (ownerChanged) {
      _hasAttemptedGoalLoad = false;
      _maybeLoadGoalOnce();
    }
    setState(() {});
  }

  void _applyDraftFromSettings(HydrationReminderSettings settings) {
    _draftEnabled = settings.enabled;
    _draftStartMinuteOfDay = settings.startMinuteOfDay;
    _draftEndMinuteOfDay = settings.endMinuteOfDay;
    _draftIntervalMinutes = settings.intervalMinutes;
    _draftPauseWhenDailyGoalReached = settings.pauseWhenDailyGoalReached;
  }

  void _syncFromController({bool forceDraftReset = false}) {
    final controller = _controller;
    if (controller == null) return;
    final nextOwner = controller.activeOwnerUserId;
    final saved = controller.settings;
    final ownerChanged = _draftOwnerUserId != nextOwner;
    if (forceDraftReset || ownerChanged) {
      _draftOwnerUserId = nextOwner;
      _lastObservedSavedSettings = saved;
      _applyDraftFromSettings(saved);
      _loadedGoalMl = null;
      _saveError = null;
      _saveSuccessMessage = null;
      return;
    }

    final previousSaved = _lastObservedSavedSettings;
    if (previousSaved != saved) {
      final hadUnsavedBefore =
          previousSaved != null && _differsFrom(previousSaved);
      _lastObservedSavedSettings = saved;
      if (!hadUnsavedBefore) {
        _applyDraftFromSettings(saved);
      }
    }
  }

  void _maybeLoadGoalOnce() {
    final controller = _controller;
    final goalRepo = _goalRepository;
    final owner = controller?.activeOwnerUserId;
    if (_hasAttemptedGoalLoad ||
        controller == null ||
        goalRepo == null ||
        owner == null) {
      return;
    }
    if (controller.hydrationSnapshot?.validGoalMl != null) {
      _hasAttemptedGoalLoad = true;
      return;
    }
    _hasAttemptedGoalLoad = true;
    final generation = ++_goalLoadGeneration;
    unawaited(_loadGoal(goalRepo, owner, generation));
  }

  Future<void> _loadGoal(
    HydrationGoalRepository goalRepo,
    String expectedOwner,
    int generation,
  ) async {
    try {
      final result = await goalRepo.getCurrent();
      if (!mounted ||
          generation != _goalLoadGeneration ||
          _controller?.activeOwnerUserId != expectedOwner) {
        return;
      }
      if (result case HydrationSuccess<HydrationGoal?>(:final value)) {
        final goalOwner = value?.userId.trim().toLowerCase();
        if (value == null || goalOwner == expectedOwner) {
          setState(() => _loadedGoalMl = value?.targetMl);
        }
      }
    } on Object {
      // Missing goal lookup falls back safely without inventing a default goal.
    }
  }

  bool _differsFrom(HydrationReminderSettings saved) =>
      _draftEnabled != saved.enabled ||
      _draftStartMinuteOfDay != saved.startMinuteOfDay ||
      _draftEndMinuteOfDay != saved.endMinuteOfDay ||
      _draftIntervalMinutes != saved.intervalMinutes ||
      _draftPauseWhenDailyGoalReached != saved.pauseWhenDailyGoalReached;

  bool get _hasUnsavedChanges {
    final controller = _controller;
    if (controller == null) return false;
    return _differsFrom(controller.settings);
  }

  HydrationReminderValidationError? get _validationError =>
      HydrationReminderSettings.validateFields(
        startMinuteOfDay: _draftStartMinuteOfDay,
        endMinuteOfDay: _draftEndMinuteOfDay,
        intervalMinutes: _draftIntervalMinutes,
      );

  bool get _isUnsupported {
    final controller = _controller;
    return controller == null ||
        controller.status == HydrationReminderControllerStatus.unavailable;
  }

  int? get _effectiveGoalMl =>
      _controller?.hydrationSnapshot?.validGoalMl ?? _loadedGoalMl;

  Future<void> _openNotificationSettings() async {
    final controller = _controller;
    if (controller == null) return;
    final result = await controller.openNotificationSettings();
    if (!mounted) return;
    final opened = switch (result) {
      HydrationReminderSuccess<bool>(:final value) => value,
      HydrationReminderFailure<bool>() => false,
    };
    if (!opened) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text(
              'Unable to open Android notification settings on this device.',
            ),
          ),
        );
    }
  }

  Future<void> _pickTime({required bool isStart}) async {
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
    final nextMinute = HydrationReminderSettings.minuteOfDay(
      picked.hour,
      picked.minute,
    );
    setState(() {
      if (isStart) {
        _draftStartMinuteOfDay = nextMinute;
      } else {
        _draftEndMinuteOfDay = nextMinute;
      }
      _saveError = null;
      _saveSuccessMessage = null;
    });
  }

  void _resetDraft() {
    final controller = _controller;
    if (controller == null || _isSubmitting || controller.isSaving) return;
    setState(() {
      _applyDraftFromSettings(controller.settings);
      _saveError = null;
      _saveSuccessMessage = null;
    });
  }

  Future<void> _saveSettings() async {
    final controller = _controller;
    if (controller == null ||
        _isSubmitting ||
        controller.isSaving ||
        _isUnsupported ||
        controller.activeOwnerUserId == null) {
      return;
    }

    final validationError = _validationError;
    if (validationError != null) {
      setState(() {
        _saveError = HydrationReminderSettings.messageForValidationError(
          validationError,
        );
        _saveSuccessMessage = null;
      });
      return;
    }

    final saved = controller.settings;
    final nextSettings = HydrationReminderSettings(
      enabled: _draftEnabled,
      startMinuteOfDay: _draftStartMinuteOfDay,
      endMinuteOfDay: _draftEndMinuteOfDay,
      intervalMinutes: _draftIntervalMinutes,
      pauseWhenDailyGoalReached: _draftPauseWhenDailyGoalReached,
      scheduleRevision: saved.scheduleRevision,
    );

    final isDisableOnlyChange =
        saved.enabled &&
        !nextSettings.enabled &&
        nextSettings.startMinuteOfDay == saved.startMinuteOfDay &&
        nextSettings.endMinuteOfDay == saved.endMinuteOfDay &&
        nextSettings.intervalMinutes == saved.intervalMinutes &&
        nextSettings.pauseWhenDailyGoalReached ==
            saved.pauseWhenDailyGoalReached;

    setState(() {
      _isSubmitting = true;
      _saveError = null;
      _saveSuccessMessage = null;
    });

    final HydrationReminderResult<HydrationReminderSchedulingState> result;
    try {
      result = isDisableOnlyChange
          ? await controller.disableReminders()
          : await controller.saveSettings(nextSettings);
    } on Object {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _saveError =
            'Could not save hydration reminder settings. Your previous saved settings remain active.';
        _saveSuccessMessage = null;
      });
      return;
    }

    if (!mounted) return;
    switch (result) {
      case HydrationReminderSuccess<HydrationReminderSchedulingState>(
        :final value,
      ):
        if (value.scheduleStatus == HydrationScheduleSyncStatus.scheduleFailed) {
          setState(() {
            _isSubmitting = false;
            _saveError =
                'Reminder preferences could not be scheduled right now. Please try saving again.';
            _saveSuccessMessage = null;
          });
          return;
        }
        final persisted = value.settings ?? controller.settings;
        setState(() {
          _isSubmitting = false;
          _lastObservedSavedSettings = persisted;
          _applyDraftFromSettings(persisted);
          _saveError = null;
          _saveSuccessMessage = _successMessageForState(
            persisted: persisted,
            state: value,
          );
        });
      case HydrationReminderFailure<HydrationReminderSchedulingState>(
        :final kind,
        :final validationError,
      ):
        setState(() {
          _isSubmitting = false;
          _saveSuccessMessage = null;
          _saveError = _failureMessage(kind, validationError: validationError);
        });
    }
  }

  String _successMessageForState({
    required HydrationReminderSettings persisted,
    required HydrationReminderSchedulingState state,
  }) {
    if (!persisted.enabled) {
      return 'Hydration reminders turned off and pending alerts cancelled.';
    }
    if (state.isDailyGoalPaused) {
      return 'Settings saved. Reminders are paused for the rest of today because your daily goal is met and will resume tomorrow.';
    }
    if (!state.permission.canShowNotification) {
      return switch (state.permission.uiState) {
        HydrationPermissionUiState.channelMissing ||
        HydrationPermissionUiState.channelBlocked ||
        HydrationPermissionUiState.notificationsDisabled ||
        HydrationPermissionUiState.channelError =>
          'Settings saved, but Android notification settings currently block hydration reminders. Check the notification status above.',
        _ =>
          'Settings saved. Allow notification access above so scheduled reminders can be displayed.',
      };
    }
    if (state.hasPendingAlarm != true ||
        state.nextPlannedTriggerEpochMs == null ||
        state.scheduleStatus != HydrationScheduleSyncStatus.scheduled) {
      return 'Settings saved, but the next Android reminder alarm could not be confirmed. Refresh status or save again.';
    }
    return 'Hydration reminder settings saved and schedule updated.';
  }

  String _failureMessage(
    HydrationReminderFailureKind kind, {
    HydrationReminderValidationError? validationError,
  }) {
    if (validationError != null) {
      return HydrationReminderSettings.messageForValidationError(
        validationError,
      );
    }
    return switch (kind) {
      HydrationReminderFailureKind.unsupportedPlatform ||
      HydrationReminderFailureKind.unavailable =>
        'Hydration reminder scheduling is not supported on this device.',
      HydrationReminderFailureKind.invalidOwner ||
      HydrationReminderFailureKind.ownerMismatch =>
        'Sign in again to update hydration reminders for your account.',
      HydrationReminderFailureKind.invalidSettings ||
      HydrationReminderFailureKind.invalidArguments =>
        'Please review your reminder time window and interval settings.',
      HydrationReminderFailureKind.schedulingFailed =>
        'Could not reconcile the next Android reminder alarm. Previous active scheduling may still apply—please retry.',
      HydrationReminderFailureKind.storageError =>
        'Could not save hydration reminder settings on this device. Previous saved settings were kept.',
      HydrationReminderFailureKind.unexpected =>
        'Unable to save hydration reminder settings right now. Previous saved settings were kept.',
    };
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    final theme = Theme.of(context);
    final brand = context.brandColors;
    final colors = theme.colorScheme;
    final semantic = theme.extension<AppSemanticColors>();
    final waterBlue = AppColors.dataBlueOf(theme.brightness);

    final isSignedIn = controller?.activeOwnerUserId != null;
    final isUnsupported = _isUnsupported;
    final isBusy = _isSubmitting || (controller?.isSaving ?? false);
    final validationError = _validationError;
    final hasUnsaved = _hasUnsavedChanges;
    final canEditControls =
        controller != null && !isUnsupported && isSignedIn && !isBusy;
    final canSave =
        canEditControls && validationError == null && hasUnsaved;

    return Scaffold(
      appBar: AppBar(title: const Text('Hydration reminders')),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, viewport) => SingleChildScrollView(
            key: const Key('hydration_reminder_settings_scroll'),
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
                      title: 'Smart hydration reminders',
                      subtitle:
                          'Customize recurring Android alerts for drinking water. Separate from step-tracking notifications.',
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
                              Icons.notifications_active_outlined,
                              size: AppIconSizes.standard,
                              color: brand.electricLime,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    if (isUnsupported) ...[
                      _StatusNoticeBanner(
                        key: const Key('hydration_reminder_unsupported_banner'),
                        icon: Icons.phonelink_erase_outlined,
                        message:
                            'Smart Hydration Reminders require Android system scheduling and notifications and are unavailable on this platform.',
                        backgroundColor:
                            semantic?.warningContainer ??
                            colors.surfaceContainerHighest,
                        foregroundColor:
                            semantic?.onWarningContainer ?? colors.onSurface,
                      ),
                      const SizedBox(height: AppSpacing.md),
                    ] else if (!isSignedIn) ...[
                      _StatusNoticeBanner(
                        key: const Key('hydration_reminder_signed_out_banner'),
                        icon: Icons.person_off_outlined,
                        message:
                            'Sign in to configure hydration reminders for your account.',
                        backgroundColor: colors.surfaceContainerHighest,
                        foregroundColor: colors.onSurface,
                      ),
                      const SizedBox(height: AppSpacing.md),
                    ],
                    if (controller != null &&
                        controller.status ==
                            HydrationReminderControllerStatus.error &&
                        controller.errorMessage != null &&
                        _saveError == null) ...[
                      _StatusNoticeBanner(
                        key: const Key('hydration_reminder_controller_error'),
                        icon: Icons.error_outline,
                        message: controller.errorMessage!,
                        backgroundColor: colors.errorContainer,
                        foregroundColor: colors.onErrorContainer,
                      ),
                      const SizedBox(height: AppSpacing.md),
                    ],
                    if (controller != null)
                      _PermissionStatusCard(
                        permission: controller.permission,
                        isUnsupported: isUnsupported,
                        isRequestingPermission:
                            controller.isRequestingPermission,
                        onRequestPermission: () =>
                            unawaited(controller.requestPermission()),
                        onOpenSettings: () =>
                            unawaited(_openNotificationSettings()),
                        onRefreshPermission: () =>
                            unawaited(controller.refreshSchedulingState()),
                      ),
                    if (controller != null) const SizedBox(height: AppSpacing.md),
                    _ReminderConfigurationCard(
                      enabled: _draftEnabled,
                      startMinuteOfDay: _draftStartMinuteOfDay,
                      endMinuteOfDay: _draftEndMinuteOfDay,
                      intervalMinutes: _draftIntervalMinutes,
                      pauseWhenDailyGoalReached:
                          _draftPauseWhenDailyGoalReached,
                      canEdit: canEditControls,
                      canSave: canSave,
                      isSaving: isBusy,
                      hasUnsavedChanges: hasUnsaved,
                      validationError: validationError,
                      goalMl: _effectiveGoalMl,
                      hasKnownIntake:
                          controller?.hydrationSnapshot?.consumedMl != null,
                      saveError: _saveError,
                      saveSuccessMessage: _saveSuccessMessage,
                      waterBlue: waterBlue,
                      onEnabledChanged: (value) => setState(() {
                        _draftEnabled = value;
                        _saveError = null;
                        _saveSuccessMessage = null;
                      }),
                      onPickStartTime: () => unawaited(_pickTime(isStart: true)),
                      onPickEndTime: () => unawaited(_pickTime(isStart: false)),
                      onIntervalSelected: (minutes) => setState(() {
                        _draftIntervalMinutes = minutes;
                        _saveError = null;
                        _saveSuccessMessage = null;
                      }),
                      onPauseGoalChanged: (value) => setState(() {
                        _draftPauseWhenDailyGoalReached = value;
                        _saveError = null;
                        _saveSuccessMessage = null;
                      }),
                      onReset: _resetDraft,
                      onSave: () => unawaited(_saveSettings()),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    _ScheduleStatusAndInfoCard(
                      controller: controller,
                      isUnsupported: isUnsupported,
                      isSignedIn: isSignedIn,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PermissionStatusCard extends StatelessWidget {
  const _PermissionStatusCard({
    required this.permission,
    required this.isUnsupported,
    required this.isRequestingPermission,
    required this.onRequestPermission,
    required this.onOpenSettings,
    required this.onRefreshPermission,
  });

  final HydrationNotificationPermissionSnapshot permission;
  final bool isUnsupported;
  final bool isRequestingPermission;
  final VoidCallback onRequestPermission;
  final VoidCallback onOpenSettings;
  final VoidCallback onRefreshPermission;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final semantic = theme.extension<AppSemanticColors>();
    final effectiveUiState = isUnsupported
        ? HydrationPermissionUiState.unavailable
        : permission.uiState;

    final (
      IconData icon,
      Color badgeBg,
      Color badgeFg,
      String title,
      String description,
      bool showAllowButton,
      bool showSettingsButton,
    ) = switch (effectiveUiState) {
      HydrationPermissionUiState.granted => (
        Icons.check_circle_outline,
        semantic?.successContainer ?? colors.primaryContainer,
        semantic?.onSuccessContainer ?? colors.onPrimaryContainer,
        'Notifications allowed',
        permission.status == HydrationNotificationPermissionStatus.notRequired
            ? 'FitTrack can display hydration reminders on this Android version without a separate runtime prompt.'
            : 'FitTrack has permission and an active Android channel to display hydration reminders.',
        false,
        false,
      ),
      HydrationPermissionUiState.notYetRequested => (
        Icons.notifications_none_outlined,
        semantic?.infoContainer ?? colors.surfaceContainerHighest,
        semantic?.onInfoContainer ?? colors.onSurface,
        'Permission not yet requested',
        'Android notification permission has not been requested yet. Reminders cannot be displayed until you allow notifications.',
        true,
        false,
      ),
      HydrationPermissionUiState.denied => (
        Icons.notifications_off_outlined,
        semantic?.warningContainer ?? colors.errorContainer,
        semantic?.onWarningContainer ?? colors.onErrorContainer,
        'Notification permission denied',
        'Hydration reminders cannot be displayed while notification permission is denied. Allow notifications or adjust access in system settings.',
        true,
        true,
      ),
      HydrationPermissionUiState.permanentlyDenied => (
        Icons.block_outlined,
        colors.errorContainer,
        colors.onErrorContainer,
        'Permission blocked in system settings',
        'Notification permission was permanently denied. Open Android notification settings to allow notifications before reminders can appear.',
        false,
        true,
      ),
      HydrationPermissionUiState.notificationsDisabled => (
        Icons.notifications_paused_outlined,
        colors.errorContainer,
        colors.onErrorContainer,
        'App notifications are turned off',
        'All notifications for FitTrack are turned off in Android settings. Hydration reminders cannot appear until FitTrack notifications are enabled.',
        false,
        true,
      ),
      HydrationPermissionUiState.channelMissing => (
        Icons.warning_amber_outlined,
        semantic?.warningContainer ?? colors.errorContainer,
        semantic?.onWarningContainer ?? colors.onErrorContainer,
        'Hydration notification channel is missing',
        'The Hydration reminders notification channel has not been created or was removed on this device. Save settings again or refresh status to restore it.',
        false,
        true,
      ),
      HydrationPermissionUiState.channelBlocked => (
        Icons.tune_outlined,
        colors.errorContainer,
        colors.onErrorContainer,
        'Hydration notification channel is blocked',
        'The Hydration reminders notification channel is turned off in Android settings. Enable the channel so reminders can appear.',
        false,
        true,
      ),
      HydrationPermissionUiState.channelError => (
        Icons.error_outline,
        permission.notificationManagerAvailable
            ? (semantic?.warningContainer ?? colors.errorContainer)
            : colors.errorContainer,
        permission.notificationManagerAvailable
            ? (semantic?.onWarningContainer ?? colors.onErrorContainer)
            : colors.onErrorContainer,
        !permission.notificationManagerAvailable ||
                permission.errorCategory ==
                    HydrationDiagnosticErrorCategory
                        .notificationManagerUnavailable
            ? 'Notification service unavailable'
            : 'Could not verify notification channel',
        !permission.notificationManagerAvailable ||
                permission.errorCategory ==
                    HydrationDiagnosticErrorCategory
                        .notificationManagerUnavailable
            ? 'Android notification services are currently unavailable on this device. Refresh status to check again.'
            : 'Android could not verify the Hydration reminders notification channel right now. Refresh status or open notification settings to check.',
        false,
        permission.notificationManagerAvailable,
      ),
      HydrationPermissionUiState.unavailable => (
        Icons.info_outline,
        colors.surfaceContainerHighest,
        colors.onSurfaceVariant,
        isUnsupported
            ? 'Unsupported on this platform'
            : 'Notification status unavailable',
        isUnsupported
            ? 'Android notification permission and channels are not available on this platform.'
            : 'Unable to verify Android notification permission right now. Refresh status to check again.',
        false,
        false,
      ),
    };

    return AppCard(
      key: const Key('hydration_permission_card'),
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
                      'Notification permission & channel',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      title,
                      key: const Key('hydration_permission_status'),
                      style: theme.textTheme.titleMedium,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            description,
            key: const Key('hydration_permission_description'),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          if (!isUnsupported) ...[
            const SizedBox(height: AppSpacing.md),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                if (showAllowButton)
                  AppActionButton(
                    key: const Key('hydration_permission_allow_button'),
                    label: isRequestingPermission
                        ? 'Requesting…'
                        : 'Allow notifications',
                    leadingIcon: Icons.notifications_active_outlined,
                    isLoading: isRequestingPermission,
                    onPressed: onRequestPermission,
                  ),
                if (showSettingsButton)
                  AppActionButton(
                    key: const Key('hydration_permission_open_settings_button'),
                    label: 'Open notification settings',
                    leadingIcon: Icons.settings_outlined,
                    variant: showAllowButton
                        ? AppButtonVariant.secondary
                        : AppButtonVariant.primary,
                    onPressed: onOpenSettings,
                  ),
                AppActionButton(
                  key: const Key('hydration_permission_refresh_button'),
                  label: 'Refresh status',
                  leadingIcon: Icons.refresh,
                  variant: AppButtonVariant.text,
                  onPressed: onRefreshPermission,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _ReminderConfigurationCard extends StatelessWidget {
  const _ReminderConfigurationCard({
    required this.enabled,
    required this.startMinuteOfDay,
    required this.endMinuteOfDay,
    required this.intervalMinutes,
    required this.pauseWhenDailyGoalReached,
    required this.canEdit,
    required this.canSave,
    required this.isSaving,
    required this.hasUnsavedChanges,
    required this.validationError,
    required this.goalMl,
    required this.hasKnownIntake,
    required this.saveError,
    required this.saveSuccessMessage,
    required this.waterBlue,
    required this.onEnabledChanged,
    required this.onPickStartTime,
    required this.onPickEndTime,
    required this.onIntervalSelected,
    required this.onPauseGoalChanged,
    required this.onReset,
    required this.onSave,
  });

  final bool enabled;
  final int startMinuteOfDay;
  final int endMinuteOfDay;
  final int intervalMinutes;
  final bool pauseWhenDailyGoalReached;
  final bool canEdit;
  final bool canSave;
  final bool isSaving;
  final bool hasUnsavedChanges;
  final HydrationReminderValidationError? validationError;
  final int? goalMl;
  final bool hasKnownIntake;
  final String? saveError;
  final String? saveSuccessMessage;
  final Color waterBlue;
  final ValueChanged<bool> onEnabledChanged;
  final VoidCallback onPickStartTime;
  final VoidCallback onPickEndTime;
  final ValueChanged<int> onIntervalSelected;
  final ValueChanged<bool> onPauseGoalChanged;
  final VoidCallback onReset;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final semantic = theme.extension<AppSemanticColors>();
    final localizations = MaterialLocalizations.of(context);

    final startTimeText = localizations.formatTimeOfDay(
      TimeOfDay(hour: startMinuteOfDay ~/ 60, minute: startMinuteOfDay % 60),
    );
    final endTimeText = localizations.formatTimeOfDay(
      TimeOfDay(hour: endMinuteOfDay ~/ 60, minute: endMinuteOfDay % 60),
    );
    final crossesMidnight = startMinuteOfDay > endMinuteOfDay;
    final hasEqualTimes =
        validationError == HydrationReminderValidationError.equalStartAndEnd;
    final windowMinutes = !crossesMidnight
        ? endMinuteOfDay - startMinuteOfDay
        : (HydrationReminderSettings.minutesPerDay - startMinuteOfDay) +
              endMinuteOfDay;

    return AppCard(
      key: const Key('hydration_reminder_config_card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Reminder schedule',
                  style: theme.textTheme.titleMedium,
                ),
              ),
              if (hasUnsavedChanges)
                DecoratedBox(
                  key: const Key('hydration_reminder_unsaved_indicator'),
                  decoration: BoxDecoration(
                    color:
                        semantic?.warningContainer ??
                        colors.secondaryContainer,
                    borderRadius: BorderRadius.circular(AppRadii.compact),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                      vertical: AppSpacing.xs,
                    ),
                    child: Text(
                      'Unsaved changes',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color:
                            semantic?.onWarningContainer ??
                            colors.onSecondaryContainer,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          SwitchListTile.adaptive(
            key: const Key('hydration_reminder_enabled_switch'),
            contentPadding: EdgeInsets.zero,
            value: enabled,
            onChanged: canEdit ? onEnabledChanged : null,
            title: const Text('Enable hydration reminders'),
            subtitle: const Text(
              'Alerts repeat inside your chosen time window. Separate from step-tracking notifications.',
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Active time window',
            style: theme.textTheme.titleSmall,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Choose when hydration reminders are allowed to sound. Overnight windows crossing midnight are supported.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          LayoutBuilder(
            builder: (context, constraints) {
              final stackVertically = constraints.maxWidth < 340;
              final startTile = _TimeWindowSelectorTile(
                key: const Key('hydration_reminder_start_time'),
                label: 'Start time',
                valueText: startTimeText,
                icon: Icons.wb_sunny_outlined,
                accentColor: waterBlue,
                onTap: canEdit ? onPickStartTime : null,
              );
              final endTile = _TimeWindowSelectorTile(
                key: const Key('hydration_reminder_end_time'),
                label: 'End time',
                valueText: endTimeText,
                icon: Icons.nights_stay_outlined,
                accentColor: waterBlue,
                onTap: canEdit ? onPickEndTime : null,
              );
              if (stackVertically) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    startTile,
                    const SizedBox(height: AppSpacing.sm),
                    endTile,
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: startTile),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(child: endTile),
                ],
              );
            },
          ),
          if (hasEqualTimes) ...[
            const SizedBox(height: AppSpacing.sm),
            _StatusNoticeBanner(
              key: const Key('hydration_reminder_window_error'),
              icon: Icons.error_outline,
              message:
                  'Start time and end time must be different. Choose a distinct start or end time to save.',
              backgroundColor: colors.errorContainer,
              foregroundColor: colors.onErrorContainer,
            ),
          ] else if (crossesMidnight) ...[
            const SizedBox(height: AppSpacing.sm),
            _StatusNoticeBanner(
              key: const Key('hydration_reminder_overnight_badge'),
              icon: Icons.bedtime_outlined,
              message:
                  'Overnight window · Ends next morning (${_formatDuration(windowMinutes)} active window).',
              backgroundColor:
                  semantic?.infoContainer ?? colors.surfaceContainerHighest,
              foregroundColor: semantic?.onInfoContainer ?? colors.onSurface,
            ),
          ] else ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Active window length: ${_formatDuration(windowMinutes)}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          Text(
            'Reminder interval',
            style: theme.textTheme.titleSmall,
          ),
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final preset
                  in HydrationReminderIntervalPreset.productionValues)
                ChoiceChip(
                  key: Key('hydration_reminder_interval_${preset.minutes}'),
                  label: Text(preset.label),
                  selected: intervalMinutes == preset.minutes,
                  onSelected: canEdit
                      ? (_) => onIntervalSelected(preset.minutes)
                      : null,
                ),
            ],
          ),
          // TEMPORARY DIAGNOSTIC MODE: Remove this separated diagnostic block
          // when disabling the temporary 5-minute verification interval.
          const SizedBox(height: AppSpacing.md),
          DecoratedBox(
            key: const Key('hydration_reminder_diagnostic_section'),
            decoration: BoxDecoration(
              color: colors.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(AppRadii.control),
              border: Border.all(
                color: semantic?.warning ?? colors.outlineVariant,
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.sm),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Diagnostic testing (Temporary)',
                    style: theme.textTheme.labelLarge,
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'For real-device notification reliability checks without waiting 30 minutes. Switch back to 30 minutes–3 hours after testing.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.sm,
                    children: [
                      ChoiceChip(
                        key: Key(
                          'hydration_reminder_interval_${HydrationReminderIntervalPreset.every5MinutesDiagnostic.minutes}',
                        ),
                        label: Text(
                          HydrationReminderIntervalPreset
                              .every5MinutesDiagnostic
                              .label,
                        ),
                        selected:
                            intervalMinutes ==
                            HydrationReminderIntervalPreset
                                .every5MinutesDiagnostic
                                .minutes,
                        onSelected: canEdit
                            ? (_) => onIntervalSelected(
                                HydrationReminderIntervalPreset
                                    .every5MinutesDiagnostic
                                    .minutes,
                              )
                            : null,
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'Android uses inexact alarms and may defer 5-minute reminders during Doze mode or battery restrictions. Exact 5-minute delivery cannot be guaranteed.',
                    key: const Key('hydration_reminder_diagnostic_notice'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          SwitchListTile.adaptive(
            key: const Key('hydration_reminder_pause_goal_switch'),
            contentPadding: EdgeInsets.zero,
            value: pauseWhenDailyGoalReached,
            onChanged: canEdit ? onPauseGoalChanged : null,
            title: const Text('Pause after reaching daily goal'),
            subtitle: const Text(
              'Stops reminders for the rest of today once your goal is met and resumes automatically tomorrow.',
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          DecoratedBox(
            key: const Key('hydration_reminder_goal_summary'),
            decoration: BoxDecoration(
              color: colors.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(AppRadii.control),
            ),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.sm),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    goalMl != null
                        ? 'Current daily hydration goal: ${_formatMl(goalMl!)} ml'
                        : 'Current daily hydration goal: Not set',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  if (goalMl == null) ...[
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      'No daily hydration goal is configured yet. Goal-based pausing has no effect until you set a daily goal on the Hydration screen.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ] else if (pauseWhenDailyGoalReached && !hasKnownIntake) ...[
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      'Today\'s logged intake is not synced yet. Pausing applies once today\'s intake meets your goal.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (saveError != null) ...[
            const SizedBox(height: AppSpacing.md),
            _StatusNoticeBanner(
              key: const Key('hydration_reminder_save_error'),
              icon: Icons.error_outline,
              message: saveError!,
              backgroundColor: colors.errorContainer,
              foregroundColor: colors.onErrorContainer,
            ),
          ],
          if (saveSuccessMessage != null) ...[
            const SizedBox(height: AppSpacing.md),
            _StatusNoticeBanner(
              key: const Key('hydration_reminder_save_success'),
              icon: Icons.check_circle_outline,
              message: saveSuccessMessage!,
              backgroundColor:
                  semantic?.successContainer ?? colors.primaryContainer,
              foregroundColor:
                  semantic?.onSuccessContainer ?? colors.onPrimaryContainer,
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            alignment: WrapAlignment.end,
            children: [
              if (hasUnsavedChanges)
                AppActionButton(
                  key: const Key('hydration_reminder_reset'),
                  label: 'Reset changes',
                  variant: AppButtonVariant.text,
                  onPressed: isSaving ? null : onReset,
                ),
              AppActionButton(
                key: const Key('hydration_reminder_save'),
                label: isSaving ? 'Saving…' : 'Save reminder settings',
                leadingIcon: Icons.save_outlined,
                isLoading: isSaving,
                onPressed: canSave ? onSave : null,
              ),
            ],
          ),
        ],
      ),
    );
  }

  static String _formatDuration(int totalMinutes) {
    final hours = totalMinutes ~/ 60;
    final minutes = totalMinutes % 60;
    if (hours == 0) return '${minutes}m';
    if (minutes == 0) return '${hours}h';
    return '${hours}h ${minutes}m';
  }
}

class _TimeWindowSelectorTile extends StatelessWidget {
  const _TimeWindowSelectorTile({
    required this.label,
    required this.valueText,
    required this.icon,
    required this.accentColor,
    required this.onTap,
    super.key,
  });

  final String label;
  final String valueText;
  final IconData icon;
  final Color accentColor;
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
                color: onTap != null ? accentColor : colors.onSurfaceVariant,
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

class _ScheduleStatusSummary {
  const _ScheduleStatusSummary({
    required this.message,
    this.backgroundColor,
    this.foregroundColor,
  });

  final String message;
  final Color? backgroundColor;
  final Color? foregroundColor;
}

class _ScheduleStatusAndInfoCard extends StatelessWidget {
  const _ScheduleStatusAndInfoCard({
    required this.controller,
    required this.isUnsupported,
    required this.isSignedIn,
  });

  final HydrationReminderController? controller;
  final bool isUnsupported;
  final bool isSignedIn;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final statusSummary = _scheduleSummary(context);
    final diagnosticSummary = _deliveryDiagnosticSummary(context);
    final historyEvents = _chronologicalHistory();
    final showEmptyDiagnostics =
        controller != null &&
        !isUnsupported &&
        isSignedIn &&
        diagnosticSummary == null &&
        historyEvents.isEmpty;

    return AppCard(
      key: const Key('hydration_reminder_explanation_card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'How reminders work',
            style: theme.textTheme.titleMedium,
          ),
          if (statusSummary != null) ...[
            const SizedBox(height: AppSpacing.sm),
            DecoratedBox(
              key: const Key('hydration_reminder_schedule_status'),
              decoration: BoxDecoration(
                color:
                    statusSummary.backgroundColor ??
                    colors.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(AppRadii.control),
              ),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.sm),
                child: Text(
                  statusSummary.message,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: statusSummary.foregroundColor ?? colors.onSurface,
                  ),
                ),
              ),
            ),
          ],
          if (diagnosticSummary != null) ...[
            const SizedBox(height: AppSpacing.sm),
            DecoratedBox(
              key: const Key('hydration_reminder_delivery_diagnostics'),
              decoration: BoxDecoration(
                color: colors.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(AppRadii.control),
              ),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.sm),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Recent delivery status',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      diagnosticSummary,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurface,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          if (historyEvents.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            DecoratedBox(
              key: const Key('hydration_reminder_delivery_history'),
              decoration: BoxDecoration(
                color: colors.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(AppRadii.control),
              ),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.sm),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Recent reminder activity',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    for (var i = 0; i < historyEvents.length; i++)
                      _buildHistoryRow(context, historyEvents[i], i),
                  ],
                ),
              ),
            ),
          ] else if (showEmptyDiagnostics) ...[
            const SizedBox(height: AppSpacing.sm),
            DecoratedBox(
              key: const Key('hydration_reminder_delivery_empty'),
              decoration: BoxDecoration(
                color: colors.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(AppRadii.control),
              ),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.sm),
                child: Text(
                  'No reminder scheduling or delivery activity recorded yet.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.sm),
          Text(
            '• Manual logging only: tapping a reminder opens FitTrack\'s Hydration screen so you can review or log water intake.\n'
            '• Notification snooze: each Android reminder notification offers 15 min, 30 min, and 1 hour snooze actions directly from the notification shade.\n'
            '• Android timing: FitTrack uses inexact Android alarms, so Doze mode and battery restrictions may defer deliveries (including temporary 5-minute diagnostic reminders).\n'
            '• Lockscreen privacy: lockscreen alerts avoid exposing personal intake totals unless unlocked.\n'
            '• Goal-based pausing: works only when you have configured a daily hydration goal and today\'s intake is available.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }

  List<HydrationDeliveryEvent> _chronologicalHistory() {
    final ctrl = controller;
    if (ctrl == null || isUnsupported || !isSignedIn) {
      return const <HydrationDeliveryEvent>[];
    }
    final valid = ctrl.deliveryEventHistory
        .where((event) => event.eventEpochMs > 0)
        .toList();
    if (valid.isEmpty) {
      return const <HydrationDeliveryEvent>[];
    }
    valid.sort((a, b) => a.eventEpochMs.compareTo(b.eventEpochMs));
    if (valid.length > HydrationReminderSchedulingState.maxDeliveryEventHistory) {
      return valid.sublist(
        valid.length - HydrationReminderSchedulingState.maxDeliveryEventHistory,
      );
    }
    return valid;
  }

  Widget _buildHistoryRow(
    BuildContext context,
    HydrationDeliveryEvent event,
    int index,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final eventTime = _formatLocalTimestamp(context, event.eventEpochMs);
    final slotTime = _formatLocalTimestamp(context, event.plannedSlotEpochMs);
    final description = _historyEventDescription(
      event,
      slotTime: slotTime,
    );
    final label = eventTime != null ? '$eventTime — $description' : description;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xs),
      child: Text(
        label,
        key: Key('hydration_delivery_event_$index'),
        style: theme.textTheme.bodySmall?.copyWith(
          color: colors.onSurface,
          fontFeatures: const [FontFeature.tabularFigures()],
          height: 1.35,
        ),
      ),
    );
  }

  _ScheduleStatusSummary? _scheduleSummary(BuildContext context) {
    final ctrl = controller;
    if (ctrl == null || isUnsupported || !isSignedIn) return null;

    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final semantic = theme.extension<AppSemanticColors>();

    // 1. Disabled.
    if (!ctrl.settings.enabled) {
      return const _ScheduleStatusSummary(
        message: 'Current status: Hydration reminders are turned off.',
      );
    }

    // 2. Goal reached (paused for the rest of today).
    if (ctrl.isDailyGoalPaused) {
      return const _ScheduleStatusSummary(
        message:
            'Current status: Paused for the rest of today because your daily goal is met. Reminders resume tomorrow.',
      );
    }

    // 3. Notification permission denied / not yet requested / permanently denied.
    final permissionUiState = ctrl.permission.uiState;
    if (permissionUiState == HydrationPermissionUiState.notYetRequested ||
        permissionUiState == HydrationPermissionUiState.denied ||
        permissionUiState == HydrationPermissionUiState.permanentlyDenied) {
      return _ScheduleStatusSummary(
        message:
            'Current status: Android notification permission is required before hydration reminders can be displayed.',
        backgroundColor:
            semantic?.warningContainer ?? colors.errorContainer,
        foregroundColor:
            semantic?.onWarningContainer ?? colors.onErrorContainer,
      );
    }

    // 4. App notifications or hydration channel disabled / missing / error / unavailable.
    if (permissionUiState == HydrationPermissionUiState.notificationsDisabled) {
      return _ScheduleStatusSummary(
        message:
            'Current status: Blocked because FitTrack notifications are turned off in Android settings.',
        backgroundColor: colors.errorContainer,
        foregroundColor: colors.onErrorContainer,
      );
    }
    if (permissionUiState == HydrationPermissionUiState.channelMissing) {
      return _ScheduleStatusSummary(
        message:
            'Current status: Blocked because the Hydration reminders notification channel is missing on this device.',
        backgroundColor: colors.errorContainer,
        foregroundColor: colors.onErrorContainer,
      );
    }
    if (permissionUiState == HydrationPermissionUiState.channelBlocked) {
      return _ScheduleStatusSummary(
        message:
            'Current status: Blocked because the Hydration reminders notification channel is turned off in Android settings.',
        backgroundColor: colors.errorContainer,
        foregroundColor: colors.onErrorContainer,
      );
    }
    if (permissionUiState == HydrationPermissionUiState.channelError) {
      final isManagerUnavailable =
          !ctrl.permission.notificationManagerAvailable ||
          ctrl.permission.errorCategory ==
              HydrationDiagnosticErrorCategory.notificationManagerUnavailable;
      return _ScheduleStatusSummary(
        message: isManagerUnavailable
            ? 'Current status: Unable to verify reminders because Android notification services are unavailable. Refresh status to check again.'
            : 'Current status: Unable to verify the Hydration reminders notification channel right now. Refresh status to check again.',
        backgroundColor:
            semantic?.warningContainer ?? colors.surfaceContainerHighest,
        foregroundColor: semantic?.onWarningContainer ?? colors.onSurface,
      );
    }
    if (permissionUiState == HydrationPermissionUiState.unavailable) {
      return _ScheduleStatusSummary(
        message:
            'Current status: Unable to verify Android notification permission right now. Refresh status to check again.',
        backgroundColor:
            semantic?.warningContainer ?? colors.surfaceContainerHighest,
        foregroundColor: semantic?.onWarningContainer ?? colors.onSurface,
      );
    }

    // 5. Missing pending alarm, missing persisted trigger, or native scheduling failure.
    final plannedEpochMs = ctrl.nextPlannedTriggerEpochMs;
    final scheduleFailureCategory =
        ctrl.lastScheduleErrorCategory ?? ctrl.lastErrorCategory;
    if (ctrl.status == HydrationReminderControllerStatus.error ||
        ctrl.scheduleStatus == HydrationScheduleSyncStatus.scheduleFailed ||
        ctrl.lastScheduleOutcome ==
            HydrationDeliveryOutcome.nextAlarmScheduleFailed ||
        ctrl.hasPendingAlarm != true ||
        plannedEpochMs == null ||
        plannedEpochMs <= 0 ||
        ctrl.scheduleStatus != HydrationScheduleSyncStatus.scheduled) {
      final String message;
      if (ctrl.scheduleStatus == HydrationScheduleSyncStatus.scheduleFailed ||
          ctrl.lastScheduleOutcome ==
              HydrationDeliveryOutcome.nextAlarmScheduleFailed ||
          scheduleFailureCategory ==
              HydrationDiagnosticErrorCategory.alarmScheduleFailed ||
          scheduleFailureCategory ==
              HydrationDiagnosticErrorCategory.alarmManagerUnavailable ||
          scheduleFailureCategory ==
              HydrationDiagnosticErrorCategory.pendingIntentFailed ||
          scheduleFailureCategory ==
              HydrationDiagnosticErrorCategory.alarmCancelFailed ||
          scheduleFailureCategory ==
              HydrationDiagnosticErrorCategory.securityException) {
        message =
            'Current status: Scheduling problem. Android could not confirm the next reminder alarm. Save settings again or refresh status.';
      } else if (ctrl.hasPendingAlarm == false ||
          scheduleFailureCategory ==
              HydrationDiagnosticErrorCategory.alarmMissing) {
        message =
            'Current status: Scheduling problem. No pending Android reminder alarm is currently registered. Save settings again or refresh status.';
      } else {
        message =
            'Current status: Scheduling problem. Could not verify the next scheduled reminder alarm. Save settings again or refresh status.';
      }
      return _ScheduleStatusSummary(
        message: message,
        backgroundColor: colors.errorContainer,
        foregroundColor: colors.onErrorContainer,
      );
    }

    // 6. Active only when a pending alarm and persisted planned trigger exist with no blocks.
    final timeText = _formatLocalTimestamp(context, plannedEpochMs)!;
    if (ctrl.nextTriggerKind == HydrationTriggerKind.snooze) {
      return _ScheduleStatusSummary(
        message:
            'Current status: Snoozed. Next reminder is planned around $timeText.',
      );
    }
    return _ScheduleStatusSummary(
      message:
          'Current status: Active. Next reminder is planned around $timeText.',
    );
  }

  String? _deliveryDiagnosticSummary(BuildContext context) {
    final ctrl = controller;
    if (ctrl == null || isUnsupported || !isSignedIn) return null;

    final outcome = ctrl.lastDeliveryOutcome;
    final deliveryErrorCategory = ctrl.lastErrorCategory;
    final scheduleOutcome = ctrl.lastScheduleOutcome;
    final scheduleErrorCategory = ctrl.lastScheduleErrorCategory;
    final receivedTime = _formatLocalTimestamp(
      context,
      ctrl.lastAlarmReceivedEpochMs,
    );
    final postedTime = _formatLocalTimestamp(
      context,
      ctrl.lastNotificationPostedEpochMs,
    );
    final plannedTime = _formatLocalTimestamp(
      context,
      ctrl.lastAlarmPlannedEpochMs,
    );
    final attemptTime = _formatLocalTimestamp(
      context,
      ctrl.lastDeliveryAttemptEpochMs,
    );
    final scheduleUpdatedTime = _formatLocalTimestamp(
      context,
      ctrl.lastScheduleUpdatedEpochMs,
    );

    if (outcome == null &&
        deliveryErrorCategory == null &&
        scheduleOutcome == null &&
        scheduleErrorCategory == null &&
        receivedTime == null &&
        postedTime == null &&
        plannedTime == null &&
        attemptTime == null &&
        scheduleUpdatedTime == null) {
      return null;
    }

    final lines = <String>[];
    if (outcome != null) {
      lines.add(
        _outcomeSummaryLine(
          outcome: outcome,
          errorCategory: deliveryErrorCategory,
          scheduleErrorCategory: scheduleErrorCategory,
          receivedTime: receivedTime,
          postedTime: postedTime,
          permission: ctrl.permission,
        ),
      );
    } else if (deliveryErrorCategory != null) {
      lines.add(_standaloneErrorMessage(deliveryErrorCategory));
    }

    if (scheduleOutcome == HydrationDeliveryOutcome.nextAlarmScheduleFailed ||
        scheduleErrorCategory != null) {
      final hasDifferentScheduleIssue =
          outcome != HydrationDeliveryOutcome.nextAlarmScheduleFailed ||
          (scheduleErrorCategory != null &&
              scheduleErrorCategory != deliveryErrorCategory);
      if (hasDifferentScheduleIssue) {
        lines.add(
          _scheduleFailureMessage(
            scheduleErrorCategory ?? deliveryErrorCategory,
          ),
        );
      }
    } else if (scheduleOutcome == HydrationDeliveryOutcome.alarmScheduled &&
        outcome != HydrationDeliveryOutcome.alarmScheduled) {
      lines.add(
        scheduleUpdatedTime != null
            ? 'Next reminder alarm updated at $scheduleUpdatedTime.'
            : 'Next reminder alarm registered with Android.',
      );
    }

    if (receivedTime != null &&
        outcome != HydrationDeliveryOutcome.alarmReceived) {
      lines.add('Last alarm received: $receivedTime.');
    }
    if (postedTime != null &&
        outcome != HydrationDeliveryOutcome.notificationPosted) {
      lines.add('Last notification posted: $postedTime.');
    }
    if (plannedTime != null &&
        ctrl.lastAlarmPlannedEpochMs != ctrl.lastAlarmReceivedEpochMs) {
      lines.add('Last planned slot: $plannedTime.');
    }
    if (attemptTime != null &&
        ctrl.lastDeliveryAttemptEpochMs != ctrl.lastAlarmReceivedEpochMs &&
        ctrl.lastDeliveryAttemptEpochMs != ctrl.lastNotificationPostedEpochMs) {
      lines.add('Last delivery attempt: $attemptTime.');
    }

    return lines.isEmpty ? null : lines.join('\n');
  }

  static String _outcomeSummaryLine({
    required HydrationDeliveryOutcome outcome,
    required HydrationDiagnosticErrorCategory? errorCategory,
    required HydrationDiagnosticErrorCategory? scheduleErrorCategory,
    required String? receivedTime,
    required String? postedTime,
    required HydrationNotificationPermissionSnapshot permission,
  }) => switch (outcome) {
    HydrationDeliveryOutcome.alarmScheduled =>
      'Next reminder alarm registered with Android.',
    HydrationDeliveryOutcome.alarmReceived =>
      receivedTime != null
          ? 'Last reminder alarm received by Android at $receivedTime.'
          : 'Last reminder alarm was received by Android.',
    HydrationDeliveryOutcome.suppressedNoActiveOwner =>
      'Last reminder was skipped because no signed-in account was active.',
    HydrationDeliveryOutcome.suppressedOwnerMismatch =>
      'Last reminder was skipped because the active account changed.',
    HydrationDeliveryOutcome.suppressedDisabled =>
      'Last reminder was skipped because hydration reminders were turned off.',
    HydrationDeliveryOutcome.suppressedStaleRevision =>
      'Last reminder was skipped because reminder settings were updated.',
    HydrationDeliveryOutcome.suppressedGoalReached =>
      'Last reminder was paused because your daily hydration goal was reached.',
    HydrationDeliveryOutcome.suppressedOutsideActiveWindow =>
      'Last reminder was skipped because it fell outside your active time window.',
    HydrationDeliveryOutcome.suppressedSnoozeActive =>
      'Last reminder was deferred because a snooze timer was active.',
    HydrationDeliveryOutcome.suppressedDuplicateSlot =>
      'A duplicate trigger for the same reminder slot was skipped.',
    HydrationDeliveryOutcome.suppressedPermissionDenied =>
      'Last reminder could not be shown because Android notification permission was denied.',
    HydrationDeliveryOutcome.suppressedChannelDisabled =>
      _channelSuppressionMessage(
        errorCategory ??
            (permission.uiState == HydrationPermissionUiState.channelMissing
                ? HydrationDiagnosticErrorCategory.channelMissing
                : null),
      ),
    HydrationDeliveryOutcome.notificationPosted =>
      postedTime != null
          ? 'Last hydration notification posted at $postedTime.'
          : 'Last hydration notification was posted.',
    HydrationDeliveryOutcome.notificationPostFailed =>
      _postFailureMessage(errorCategory),
    HydrationDeliveryOutcome.nextAlarmScheduleFailed =>
      _scheduleFailureMessage(scheduleErrorCategory ?? errorCategory),
  };

  static String _historyEventDescription(
    HydrationDeliveryEvent event, {
    String? slotTime,
  }) {
    final base = switch (event.outcome) {
      HydrationDeliveryOutcome.alarmScheduled =>
        'Reminder alarm scheduled',
      HydrationDeliveryOutcome.alarmReceived =>
        'Reminder alarm received',
      HydrationDeliveryOutcome.suppressedNoActiveOwner =>
        'Skipped (no active signed-in user)',
      HydrationDeliveryOutcome.suppressedOwnerMismatch =>
        'Skipped (account changed)',
      HydrationDeliveryOutcome.suppressedDisabled =>
        'Skipped (reminders turned off)',
      HydrationDeliveryOutcome.suppressedStaleRevision =>
        'Skipped (outdated settings revision)',
      HydrationDeliveryOutcome.suppressedGoalReached =>
        'Paused (daily goal reached)',
      HydrationDeliveryOutcome.suppressedOutsideActiveWindow =>
        'Skipped (outside active window)',
      HydrationDeliveryOutcome.suppressedSnoozeActive =>
        'Deferred (snooze active)',
      HydrationDeliveryOutcome.suppressedDuplicateSlot =>
        'Skipped (duplicate reminder slot)',
      HydrationDeliveryOutcome.suppressedPermissionDenied =>
        'Blocked (notification permission denied)',
      HydrationDeliveryOutcome.suppressedChannelDisabled =>
        switch (event.errorCategory) {
          HydrationDiagnosticErrorCategory.appNotificationsDisabled =>
            'Blocked (app notifications turned off)',
          HydrationDiagnosticErrorCategory.channelMissing =>
            'Blocked (notification channel missing)',
          HydrationDiagnosticErrorCategory.channelCheckFailed =>
            'Blocked (could not check notification channel)',
          _ => 'Blocked (notification channel turned off)',
        },
      HydrationDeliveryOutcome.notificationPosted =>
        'Notification posted',
      HydrationDeliveryOutcome.notificationPostFailed =>
        'Notification failed to post',
      HydrationDeliveryOutcome.nextAlarmScheduleFailed =>
        'Next reminder alarm failed to schedule',
    };
    final slotNote = slotTime != null ? ' (slot $slotTime)' : '';
    final errorNote = _historyErrorNote(event);
    return '$base$slotNote$errorNote';
  }

  static String _historyErrorNote(HydrationDeliveryEvent event) {
    final category = event.errorCategory;
    if (category == null) return '';
    if (event.outcome == HydrationDeliveryOutcome.suppressedChannelDisabled) {
      return '';
    }
    return switch (category) {
      HydrationDiagnosticErrorCategory.alarmMissing =>
        ' · no pending alarm',
      HydrationDiagnosticErrorCategory.alarmManagerUnavailable ||
      HydrationDiagnosticErrorCategory.pendingIntentFailed ||
      HydrationDiagnosticErrorCategory.alarmCancelFailed ||
      HydrationDiagnosticErrorCategory.alarmScheduleFailed =>
        ' · alarm service issue',
      HydrationDiagnosticErrorCategory.notificationManagerUnavailable =>
        ' · notification service unavailable',
      HydrationDiagnosticErrorCategory.postNotificationsDenied ||
      HydrationDiagnosticErrorCategory.permissionDenied =>
        ' · permission denied',
      HydrationDiagnosticErrorCategory.securityException =>
        ' · Android permission restriction',
      HydrationDiagnosticErrorCategory.channelMissing =>
        ' · channel missing',
      HydrationDiagnosticErrorCategory.channelDisabled =>
        ' · channel disabled',
      HydrationDiagnosticErrorCategory.channelCheckFailed =>
        ' · channel check failed',
      HydrationDiagnosticErrorCategory.appNotificationsDisabled =>
        ' · app notifications off',
      HydrationDiagnosticErrorCategory.receiverRuntimeError ||
      HydrationDiagnosticErrorCategory.systemRecoveryError ||
      HydrationDiagnosticErrorCategory.snoozeRuntimeError ||
      HydrationDiagnosticErrorCategory.runtimeException =>
        ' · device runtime issue',
    };
  }

  static String _channelSuppressionMessage(
    HydrationDiagnosticErrorCategory? category,
  ) => switch (category) {
    HydrationDiagnosticErrorCategory.appNotificationsDisabled =>
      'Last reminder could not be shown because FitTrack notifications are turned off.',
    HydrationDiagnosticErrorCategory.channelMissing =>
      'Last reminder could not be shown because the Hydration reminders notification channel is missing.',
    HydrationDiagnosticErrorCategory.channelCheckFailed =>
      'Last reminder could not be shown because Android could not verify the Hydration reminders notification channel.',
    _ =>
      'Last reminder could not be shown because the Hydration reminders notification channel is turned off.',
  };

  static String _postFailureMessage(
    HydrationDiagnosticErrorCategory? category,
  ) => switch (category) {
    HydrationDiagnosticErrorCategory.postNotificationsDenied ||
    HydrationDiagnosticErrorCategory.permissionDenied ||
    HydrationDiagnosticErrorCategory.securityException =>
      'Last notification failed to display because Android denied posting permission.',
    HydrationDiagnosticErrorCategory.notificationManagerUnavailable =>
      'Last notification failed to display because Android notification services were unavailable.',
    HydrationDiagnosticErrorCategory.channelMissing =>
      'Last notification failed to display because the Hydration reminders notification channel is missing.',
    HydrationDiagnosticErrorCategory.channelDisabled =>
      'Last notification failed to display because the Hydration reminders notification channel is turned off.',
    _ =>
      'Last hydration notification failed to display on this device.',
  };

  static String _scheduleFailureMessage(
    HydrationDiagnosticErrorCategory? category,
  ) => switch (category) {
    HydrationDiagnosticErrorCategory.alarmManagerUnavailable ||
    HydrationDiagnosticErrorCategory.pendingIntentFailed =>
      'Android could not schedule the next reminder alarm because system alarm services were unavailable.',
    HydrationDiagnosticErrorCategory.securityException =>
      'Android denied permission to schedule the next reminder alarm.',
    HydrationDiagnosticErrorCategory.alarmMissing =>
      'Android did not report a pending reminder alarm after scheduling.',
    _ =>
      'Android could not schedule the next reminder alarm.',
  };

  static String _standaloneErrorMessage(
    HydrationDiagnosticErrorCategory category,
  ) => switch (category) {
    HydrationDiagnosticErrorCategory.permissionDenied ||
    HydrationDiagnosticErrorCategory.postNotificationsDenied =>
      'Android notification permission is currently denied.',
    HydrationDiagnosticErrorCategory.appNotificationsDisabled =>
      'FitTrack notifications are turned off in Android settings.',
    HydrationDiagnosticErrorCategory.channelDisabled =>
      'The Hydration reminders notification channel is turned off.',
    HydrationDiagnosticErrorCategory.channelMissing =>
      'The Hydration reminders notification channel is missing.',
    HydrationDiagnosticErrorCategory.channelCheckFailed =>
      'Android could not verify the Hydration reminders notification channel.',
    HydrationDiagnosticErrorCategory.alarmMissing =>
      'No pending Android reminder alarm is currently registered.',
    HydrationDiagnosticErrorCategory.alarmScheduleFailed ||
    HydrationDiagnosticErrorCategory.alarmManagerUnavailable ||
    HydrationDiagnosticErrorCategory.pendingIntentFailed ||
    HydrationDiagnosticErrorCategory.alarmCancelFailed =>
      'Android could not update the reminder alarm.',
    HydrationDiagnosticErrorCategory.securityException =>
      'Android restricted access needed for hydration reminders.',
    HydrationDiagnosticErrorCategory.notificationManagerUnavailable =>
      'Android notification services were unavailable.',
    HydrationDiagnosticErrorCategory.receiverRuntimeError ||
    HydrationDiagnosticErrorCategory.systemRecoveryError ||
    HydrationDiagnosticErrorCategory.snoozeRuntimeError ||
    HydrationDiagnosticErrorCategory.runtimeException =>
      'A device scheduling issue occurred. Refresh status or save settings again.',
  };

  static String? _formatLocalTimestamp(
    BuildContext context,
    int? epochMs,
  ) {
    if (epochMs == null || epochMs <= 0) return null;
    final local = DateTime.fromMillisecondsSinceEpoch(epochMs);
    final localizations = MaterialLocalizations.of(context);
    final timeText = localizations.formatTimeOfDay(
      TimeOfDay.fromDateTime(local),
    );
    final now = DateTime.now();
    final isSameDay =
        local.year == now.year &&
        local.month == now.month &&
        local.day == now.day;
    if (isSameDay) {
      return timeText;
    }
    return '${localizations.formatShortDate(local)}, $timeText';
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

String _formatMl(int value) {
  final digits = value.toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    final remaining = digits.length - i;
    buffer.write(digits[i]);
    if (remaining > 1 && remaining % 3 == 1) {
      buffer.write(',');
    }
  }
  return buffer.toString();
}
