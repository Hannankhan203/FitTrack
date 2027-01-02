import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_brand_colors.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../core/theme/app_semantic_colors.dart';
import '../../../shared/widgets/app_action_button.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_loading_indicator.dart';
import '../../../shared/widgets/section_header.dart';
import '../domain/motivational_notification_repository.dart';
import '../domain/motivational_notification_settings.dart';
import 'motivational_notification_controller.dart';
import 'motivational_notification_scope.dart';

/// User-facing permission & channel state derived from native Android
/// [MotivationalNotificationPermissionSnapshot].
enum _MotivationalPermissionUiState {
  granted,
  notYetRequested,
  denied,
  permanentlyDenied,
  notificationsDisabled,
  channelDisabled,
  channelMissing,
  channelError,
  unavailable,
}

/// Dedicated settings page for FitTrack Personalized Motivational Notifications
/// (`Settings -> Notifications -> Motivational Notifications`).
///
/// Manages only motivational notification preferences and Android notification
/// status independently of Steps, Hydration, Nutrition, and Workout reminders.
class MotivationalNotificationSettingsPage extends StatefulWidget {
  const MotivationalNotificationSettingsPage({this.controller, super.key});

  final MotivationalNotificationController? controller;

  @override
  State<MotivationalNotificationSettingsPage> createState() =>
      _MotivationalNotificationSettingsPageState();
}

class _MotivationalNotificationSettingsPageState
    extends State<MotivationalNotificationSettingsPage>
    with WidgetsBindingObserver {
  static const double _compactPaddingBreakpoint = 360;

  // Static example taken directly from Kotlin MotivationalMessageCatalog
  // (`consistency_01`) because the native MethodChannel contract does not
  // expose a preview method. We intentionally avoid duplicating the catalog.
  static const String _previewCategoryLabel = 'Consistency';
  static const String _previewTitle = 'Small sessions still count';
  static const String _previewBody =
      'Showing up for ten minutes today keeps your rhythm alive better than '
      'waiting for a free hour.';
  static const String _previewHabitTip =
      "Pick the shortest version of today's routine and start.";

  MotivationalNotificationController? _controller;
  String? _lastOwnerUserId;
  MotivationalNotificationSettings? _lastObservedSavedSettings;

  bool _draftEnabled = MotivationalNotificationSettings.defaultEnabled;
  int _draftStartMinuteOfDay =
      MotivationalNotificationSettings.defaultStartMinuteOfDay;
  int _draftEndMinuteOfDay =
      MotivationalNotificationSettings.defaultEndMinuteOfDay;
  int _draftNotificationsPerDay =
      MotivationalNotificationSettings.defaultNotificationsPerDay;
  int _draftMinSpacingMinutes =
      MotivationalNotificationSettings.defaultMinSpacingMinutes;
  bool _wasCountAutoAdjusted = false;

  bool _isSubmitting = false;
  bool _allowPopAfterDiscard = false;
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
    _bindController(
      widget.controller ?? MotivationalNotificationScope.maybeOf(context),
    );
  }

  @override
  void didUpdateWidget(
    covariant MotivationalNotificationSettingsPage oldWidget,
  ) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      _bindController(
        widget.controller ?? MotivationalNotificationScope.maybeOf(context),
      );
    }
  }

  void _bindController(MotivationalNotificationController? nextController) {
    if (identical(_controller, nextController)) return;
    _controller?.removeListener(_handleControllerChanged);
    _controller?.markSettingsPageClosed();
    _controller = nextController;
    _controller?.markSettingsPageOpened();
    _controller?.addListener(_handleControllerChanged);
    _lastOwnerUserId = _controller?.activeOwnerUserId;
    _actionError = null;
    _saveSuccessMessage = null;
    _resetDraftsFromController();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      final controller = _controller;
      if (controller != null &&
          controller.status !=
              MotivationalNotificationControllerStatus.unavailable) {
        unawaited(controller.handleAppResumed());
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final controller = _controller;
    _controller = null;
    controller?.removeListener(_handleControllerChanged);
    controller?.markSettingsPageClosed();
    super.dispose();
  }

  void _resetDraftsFromController() {
    final saved =
        _controller?.settings ??
        const MotivationalNotificationSettings.defaults();
    _lastObservedSavedSettings = saved;
    _syncDrafts(saved);
  }

  void _syncDrafts(MotivationalNotificationSettings saved) {
    _draftEnabled = saved.enabled;
    _draftStartMinuteOfDay = saved.startMinuteOfDay;
    _draftEndMinuteOfDay = saved.endMinuteOfDay;
    _draftMinSpacingMinutes = saved.minSpacingMinutes;
    _draftNotificationsPerDay = _clampCountForSettings(
      saved.notificationsPerDay,
      saved,
    );
    _wasCountAutoAdjusted = false;
  }

  static int _clampCountForSettings(
    int count,
    MotivationalNotificationSettings settings,
  ) {
    final effectiveMax = settings.effectiveMaxNotificationsPerDay;
    if (effectiveMax <
        MotivationalNotificationSettings.minNotificationsPerDay) {
      return count.clamp(
        MotivationalNotificationSettings.minNotificationsPerDay,
        MotivationalNotificationSettings.maxNotificationsPerDay,
      );
    }
    return count.clamp(
      MotivationalNotificationSettings.minNotificationsPerDay,
      effectiveMax,
    );
  }

  void _handleControllerChanged() {
    if (!mounted) return;
    final nextOwner = _controller?.activeOwnerUserId;
    if (_lastOwnerUserId != nextOwner) {
      _lastOwnerUserId = nextOwner;
      _isSubmitting = false;
      _actionError = null;
      _saveSuccessMessage = null;
      _resetDraftsFromController();
      setState(() {});
      return;
    }

    final nextSaved = _controller?.settings;
    if (nextSaved != null && nextSaved != _lastObservedSavedSettings) {
      final previousSaved = _lastObservedSavedSettings;
      final hadUnsavedBefore =
          previousSaved != null && _differsFrom(previousSaved);
      _lastObservedSavedSettings = nextSaved;
      if (!hadUnsavedBefore) {
        _syncDrafts(nextSaved);
      } else if (!_hasWindowError) {
        final effectiveMax = _draftEffectiveMax;
        if (effectiveMax >=
                MotivationalNotificationSettings.minNotificationsPerDay &&
            _draftNotificationsPerDay > effectiveMax) {
          _draftNotificationsPerDay = effectiveMax;
          _wasCountAutoAdjusted = true;
        }
      }
    }

    setState(() {});
  }

  bool get _isUnsupportedSchema {
    final state = _controller?.notificationState;
    return state != null && !state.isSchemaSupported;
  }

  bool get _isPlatformUnavailable {
    final controller = _controller;
    if (controller == null) return true;
    if (_isUnsupportedSchema) return false;
    return controller.status ==
        MotivationalNotificationControllerStatus.unavailable;
  }

  bool get _isInitialLoading {
    final controller = _controller;
    return controller != null &&
        controller.status == MotivationalNotificationControllerStatus.loading &&
        controller.notificationState == null;
  }

  bool get _isBusy => _isSubmitting || (_controller?.isSaving ?? false);

  bool get _canEditControls {
    final controller = _controller;
    return controller != null &&
        !_isPlatformUnavailable &&
        !_isUnsupportedSchema &&
        !_isInitialLoading &&
        controller.activeOwnerUserId != null &&
        !_isBusy;
  }

  MotivationalNotificationSettings get _savedSettings =>
      _controller?.settings ??
      const MotivationalNotificationSettings.defaults();

  MotivationalNotificationSettings get _draftSettings =>
      MotivationalNotificationSettings(
        enabled: _draftEnabled,
        startMinuteOfDay: _draftStartMinuteOfDay,
        endMinuteOfDay: _draftEndMinuteOfDay,
        notificationsPerDay: _draftNotificationsPerDay,
        minSpacingMinutes: _draftMinSpacingMinutes,
        scheduleRevision: _savedSettings.scheduleRevision,
      );

  bool _differsFrom(MotivationalNotificationSettings saved) =>
      _draftEnabled != saved.enabled ||
      _draftStartMinuteOfDay != saved.startMinuteOfDay ||
      _draftEndMinuteOfDay != saved.endMinuteOfDay ||
      _draftNotificationsPerDay != saved.notificationsPerDay ||
      _draftMinSpacingMinutes != saved.minSpacingMinutes;

  bool get _hasUnsavedChanges => _differsFrom(_savedSettings);

  List<MotivationalSettingsValidationError> get _validationErrors =>
      _draftSettings.validate();

  bool get _hasWindowError => _validationErrors.contains(
    MotivationalSettingsValidationError.invalidTimeWindow,
  );

  int get _draftEffectiveMax {
    if (_hasWindowError) return 0;
    return MotivationalNotificationSettings.effectiveMaxNotificationsForWindow(
      _draftEndMinuteOfDay - _draftStartMinuteOfDay,
      _draftMinSpacingMinutes,
    );
  }

  bool get _canSave =>
      _canEditControls && _validationErrors.isEmpty && _hasUnsavedChanges;

  String _formatMinute(BuildContext context, int minuteOfDay) {
    final clamped = minuteOfDay.clamp(
      MotivationalNotificationSettings.minMinuteOfDay,
      MotivationalNotificationSettings.maxMinuteOfDay,
    );
    return MaterialLocalizations.of(context)
        .formatTimeOfDay(TimeOfDay(hour: clamped ~/ 60, minute: clamped % 60));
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
        // Preserve valid draft count during intermediate invalid editing states.
        _wasCountAutoAdjusted = false;
      } else {
        final effectiveMax =
            MotivationalNotificationSettings.effectiveMaxNotificationsForWindow(
              nextEnd - nextStart,
              _draftMinSpacingMinutes,
            );
        if (effectiveMax >=
                MotivationalNotificationSettings.minNotificationsPerDay &&
            _draftNotificationsPerDay > effectiveMax) {
          _draftNotificationsPerDay = effectiveMax;
          _wasCountAutoAdjusted = true;
        } else {
          _wasCountAutoAdjusted = false;
        }
      }
      _actionError = null;
      _saveSuccessMessage = null;
    });
  }

  void _stepNotificationCount(int delta) {
    if (!_canEditControls || _hasWindowError) return;
    final effectiveMax = _draftEffectiveMax;
    if (effectiveMax <
        MotivationalNotificationSettings.minNotificationsPerDay) {
      return;
    }
    final next = (_draftNotificationsPerDay + delta).clamp(
      MotivationalNotificationSettings.minNotificationsPerDay,
      effectiveMax,
    );
    if (next == _draftNotificationsPerDay) return;
    setState(() {
      _draftNotificationsPerDay = next;
      _wasCountAutoAdjusted = false;
      _actionError = null;
      _saveSuccessMessage = null;
    });
  }

  void _discardChanges() {
    if (_isBusy) return;
    setState(() {
      _resetDraftsFromController();
      _actionError = null;
      _saveSuccessMessage = null;
    });
  }

  Future<void> _confirmDiscardAndPop() async {
    final shouldDiscard = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Discard unsaved changes?'),
        content: const Text(
          'Your motivational notification edits have not been saved yet.',
        ),
        actions: [
          TextButton(
            key: const Key('motivation_discard_dialog_keep'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Keep editing'),
          ),
          FilledButton(
            key: const Key('motivation_discard_dialog_confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Discard changes'),
          ),
        ],
      ),
    );
    if (shouldDiscard == true && mounted) {
      setState(() => _allowPopAfterDiscard = true);
      Navigator.of(context).pop();
    }
  }

  Future<void> _saveSettings() async {
    final controller = _controller;
    if (controller == null || !_canSave) return;
    final capturedOwner = controller.activeOwnerUserId;
    if (capturedOwner == null) return;

    final errors = _validationErrors;
    if (errors.isNotEmpty) {
      setState(() {
        _actionError = _messageForValidationError(errors.first);
        _saveSuccessMessage = null;
      });
      return;
    }

    setState(() {
      _isSubmitting = true;
      _actionError = null;
      _saveSuccessMessage = null;
    });

    try {
      final result = await controller.saveSettings(_draftSettings);
      if (!mounted || controller.activeOwnerUserId != capturedOwner) return;

      switch (result) {
        case MotivationalNotificationSuccess<MotivationalNotificationState>(
          :final value,
        ):
          final persisted = value.settings ?? controller.settings;
          if (value.scheduleStatus ==
              MotivationalScheduleSyncStatus.scheduleFailed) {
            setState(() {
              _isSubmitting = false;
              _lastObservedSavedSettings = persisted;
              _syncDrafts(persisted);
              _saveSuccessMessage = null;
              _actionError =
                  'Preferences were saved, but the next Android motivational '
                  'notification could not be scheduled. Please try again.';
            });
            return;
          }
          setState(() {
            _isSubmitting = false;
            _lastObservedSavedSettings = persisted;
            _syncDrafts(persisted);
            _actionError = null;
            _saveSuccessMessage = _successMessageForSave(
              persisted: persisted,
              state: value,
            );
          });
        case MotivationalNotificationFailure<MotivationalNotificationState>(
          :final kind,
          :final state,
          :final validationErrors,
          :final message,
        ):
          final partialSettings = state?.settings;
          if (kind == MotivationalNotificationFailureKind.schedulingFailed &&
              partialSettings != null) {
            _lastObservedSavedSettings = partialSettings;
            _syncDrafts(partialSettings);
          }
          setState(() {
            _isSubmitting = false;
            _saveSuccessMessage = null;
            _actionError = _failureMessage(
              kind,
              validationErrors: validationErrors,
              nativeMessage: message,
            );
          });
      }
    } on Object {
      if (!mounted || controller.activeOwnerUserId != capturedOwner) return;
      setState(() {
        _isSubmitting = false;
        _saveSuccessMessage = null;
        _actionError =
            'Unable to save motivational notification settings right now. '
            'Your previous settings remain active.';
      });
    }
  }

  String _successMessageForSave({
    required MotivationalNotificationSettings persisted,
    required MotivationalNotificationState state,
  }) {
    if (!persisted.enabled) {
      return 'Motivational notifications turned off. Your schedule is saved.';
    }
    if (!state.permission.canShowNotification) {
      final uiState = _derivePermissionUiState(state.permission);
      return switch (uiState) {
        _MotivationalPermissionUiState.notificationsDisabled ||
        _MotivationalPermissionUiState.channelDisabled ||
        _MotivationalPermissionUiState.channelMissing ||
        _MotivationalPermissionUiState.channelError =>
          'Settings saved, but Android notification settings currently block '
              'motivational alerts. Check the status above.',
        _ =>
          'Settings saved. Allow notifications above so motivational alerts '
              'can appear.',
      };
    }
    return 'Motivational notification settings saved.';
  }

  static String _messageForValidationError(
    MotivationalSettingsValidationError error,
  ) => switch (error) {
    MotivationalSettingsValidationError.invalidTimeWindow =>
      'Start time must be earlier than end time on the same day.',
    MotivationalSettingsValidationError.invalidNotificationsPerDay =>
      'Choose a daily count that fits within your selected hours.',
    MotivationalSettingsValidationError.invalidMinSpacing =>
      'Minimum spacing must be between '
          '${MotivationalNotificationSettings.minSpacingLowerBound} and '
          '${MotivationalNotificationSettings.minSpacingUpperBound} minutes.',
    MotivationalSettingsValidationError.invalidScheduleRevision =>
      'Saved schedule information is invalid. Try reloading this page.',
  };

  String _failureMessage(
    MotivationalNotificationFailureKind kind, {
    List<MotivationalSettingsValidationError> validationErrors =
        const <MotivationalSettingsValidationError>[],
    String? nativeMessage,
  }) {
    if (validationErrors.isNotEmpty) {
      return _messageForValidationError(validationErrors.first);
    }
    if (nativeMessage != null && nativeMessage.trim().isNotEmpty) {
      return nativeMessage.trim();
    }
    return switch (kind) {
      MotivationalNotificationFailureKind.unsupportedPlatform ||
      MotivationalNotificationFailureKind.unavailable =>
        'Motivational notifications require Android scheduling and are '
            'unavailable on this platform.',
      MotivationalNotificationFailureKind.invalidOwner ||
      MotivationalNotificationFailureKind.ownerMismatch =>
        'Sign in again to manage motivational notifications.',
      MotivationalNotificationFailureKind.invalidSettings ||
      MotivationalNotificationFailureKind.invalidArguments =>
        'Check your selected hours and daily notification count.',
      MotivationalNotificationFailureKind.schedulingFailed =>
        'Preferences were saved, but the next Android notification could not '
            'be scheduled. Please try again.',
      MotivationalNotificationFailureKind.storageError =>
        'Could not save motivational notification settings on this device. '
            'Your previous settings remain active.',
      MotivationalNotificationFailureKind.unexpected =>
        'Unable to save motivational notification settings right now. '
            'Your previous settings remain active.',
    };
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
      MotivationalNotificationSuccess<bool>(:final value) => value,
      MotivationalNotificationFailure<bool>() => false,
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
    final hasUnsavedChanges = _hasUnsavedChanges;
    final hasWindowError = _hasWindowError;
    final canSave = _canSave;

    final displayedError =
        _actionError ??
        ((controller != null &&
                controller.status ==
                    MotivationalNotificationControllerStatus.error &&
                !isUnsupportedSchema)
            ? controller.errorMessage
            : null);

    return PopScope(
      canPop: _allowPopAfterDiscard || !hasUnsavedChanges || isBusy,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || _allowPopAfterDiscard || !hasUnsavedChanges || isBusy) {
          return;
        }
        unawaited(_confirmDiscardAndPop());
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Motivational Notifications')),
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, viewport) => SingleChildScrollView(
              key: const Key('motivation_settings_scroll'),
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
                        title: 'Motivational Notifications',
                        subtitle:
                            'A separate category of calm, encouraging check-ins '
                            'independent of your step, hydration, meal, and '
                            'workout reminders.',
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
                                Icons.auto_awesome_outlined,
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
                          label: 'Saving motivational notification settings',
                          child: const LinearProgressIndicator(
                            key: Key('motivation_saving_indicator'),
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),
                      ],
                      if (isPlatformUnavailable) ...[
                        _StatusNoticeBanner(
                          key: const Key('motivation_unavailable_banner'),
                          icon: Icons.phonelink_erase_outlined,
                          message:
                              'Motivational notifications require Android '
                              'scheduling and are unavailable on this platform.',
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
                            'motivation_unsupported_schema_banner',
                          ),
                          icon: Icons.error_outline,
                          message:
                              'Your saved motivational notification format is '
                              'not supported by this version of FitTrack. '
                              'Update the app to manage settings.',
                          backgroundColor: colors.errorContainer,
                          foregroundColor: colors.onErrorContainer,
                        ),
                        const SizedBox(height: AppSpacing.md),
                      ] else if (isInitialLoading) ...[
                        const AppCard(
                          key: Key('motivation_loading_card'),
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              vertical: AppSpacing.lg,
                            ),
                            child: Center(
                              child: AppLoadingIndicator(
                                message: 'Loading motivational notifications…',
                                presentation: LoadingPresentation.section,
                              ),
                            ),
                          ),
                        ),
                      ] else if (!isSignedIn) ...[
                        _StatusNoticeBanner(
                          key: const Key('motivation_signed_out_banner'),
                          icon: Icons.person_off_outlined,
                          message:
                              'Sign in to configure motivational notifications '
                              'for your account.',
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
                            key: const Key('motivation_error_banner'),
                            icon: Icons.error_outline,
                            message: displayedError,
                            backgroundColor: colors.errorContainer,
                            foregroundColor: colors.onErrorContainer,
                          ),
                          const SizedBox(height: AppSpacing.md),
                        ] else if (_saveSuccessMessage != null) ...[
                          _StatusNoticeBanner(
                            key: const Key('motivation_save_success'),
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
                        _MotivationalPermissionCard(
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
                          enabledValue: _draftEnabled,
                          interactive: canEditControls,
                          permissionBlocksDelivery:
                              !controller.permission.canShowNotification,
                          onChanged: (value) {
                            if (!canEditControls) return;
                            setState(() {
                              _draftEnabled = value;
                              _actionError = null;
                              _saveSuccessMessage = null;
                            });
                          },
                        ),
                        const SizedBox(height: AppSpacing.md),
                        _buildTimeWindowCard(
                          context,
                          canEditControls: canEditControls,
                          hasWindowError: hasWindowError,
                        ),
                        const SizedBox(height: AppSpacing.md),
                        _buildFrequencyCard(
                          context,
                          canEditControls: canEditControls,
                          hasWindowError: hasWindowError,
                          effectiveMax: _draftEffectiveMax,
                        ),
                        const SizedBox(height: AppSpacing.md),
                        _MotivationalPreviewCard(
                          categoryLabel: _previewCategoryLabel,
                          title: _previewTitle,
                          body: _previewBody,
                          habitTip: _previewHabitTip,
                        ),
                        const SizedBox(height: AppSpacing.md),
                        AppCard(
                          key: const Key('motivation_actions_card'),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (hasUnsavedChanges &&
                                  _validationErrors.isEmpty) ...[
                                Text(
                                  'You have unsaved changes.',
                                  key: const Key(
                                    'motivation_unsaved_indicator',
                                  ),
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: colors.primary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: AppSpacing.sm),
                              ],
                              AppActionButton(
                                key: const Key('motivation_save_button'),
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
                                  key: const Key('motivation_discard_button'),
                                  label: 'Discard changes',
                                  variant: AppButtonVariant.text,
                                  expand: true,
                                  onPressed: _discardChanges,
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
      ),
    );
  }

  Widget _buildTimeWindowCard(
    BuildContext context, {
    required bool canEditControls,
    required bool hasWindowError,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final startText = _formatMinute(context, _draftStartMinuteOfDay);
    final endText = _formatMinute(context, _draftEndMinuteOfDay);

    return AppCard(
      key: const Key('motivation_window_card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Daily time window', style: theme.textTheme.titleMedium),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Messages are spaced out randomly between $startText and $endText '
            'with at least $_draftMinSpacingMinutes minutes apart.',
            key: const Key('motivation_window_summary'),
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          LayoutBuilder(
            builder: (context, constraints) {
              final startButton = _TimeWindowButton(
                key: const Key('motivation_start_time'),
                label: 'Start time',
                valueText: startText,
                icon: Icons.wb_sunny_outlined,
                onTap: canEditControls
                    ? () => unawaited(_pickTime(isStart: true))
                    : null,
              );
              final endButton = _TimeWindowButton(
                key: const Key('motivation_end_time'),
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
              key: const Key('motivation_window_error'),
              icon: Icons.error_outline,
              message: _messageForValidationError(
                MotivationalSettingsValidationError.invalidTimeWindow,
              ),
              backgroundColor: colors.errorContainer,
              foregroundColor: colors.onErrorContainer,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildFrequencyCard(
    BuildContext context, {
    required bool canEditControls,
    required bool hasWindowError,
    required int effectiveMax,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final canDecrement =
        canEditControls &&
        !hasWindowError &&
        _draftNotificationsPerDay >
            MotivationalNotificationSettings.minNotificationsPerDay;
    final canIncrement =
        canEditControls &&
        !hasWindowError &&
        _draftNotificationsPerDay < effectiveMax;
    final countLabel = _draftNotificationsPerDay == 1
        ? '1 notification per day'
        : '$_draftNotificationsPerDay notifications per day';

    final String helperText;
    if (hasWindowError) {
      helperText =
          'Choose valid start and end times above to set your daily count.';
    } else if (_draftNotificationsPerDay >= effectiveMax) {
      final noun = effectiveMax == 1 ? 'notification' : 'notifications';
      helperText =
          "You've reached the maximum of $effectiveMax $noun for this window "
          '($_draftMinSpacingMinutes min minimum spacing).';
    } else {
      final noun = effectiveMax == 1 ? 'notification' : 'notifications';
      helperText =
          'Up to $effectiveMax $noun fit in this window '
          '($_draftMinSpacingMinutes min minimum spacing).';
    }

    return AppCard(
      key: const Key('motivation_frequency_card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Daily frequency', style: theme.textTheme.titleMedium),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              Semantics(
                button: true,
                enabled: canDecrement,
                label: 'Decrease notifications per day',
                child: IconButton.outlined(
                  key: const Key('motivation_count_decrement'),
                  onPressed: canDecrement
                      ? () => _stepNotificationCount(-1)
                      : null,
                  tooltip: 'Decrease notifications per day',
                  icon: const Icon(Icons.remove_rounded),
                ),
              ),
              Expanded(
                child: Text(
                  countLabel,
                  key: const Key('motivation_count_value'),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              Semantics(
                button: true,
                enabled: canIncrement,
                label: 'Increase notifications per day',
                child: IconButton.outlined(
                  key: const Key('motivation_count_increment'),
                  onPressed: canIncrement
                      ? () => _stepNotificationCount(1)
                      : null,
                  tooltip: 'Increase notifications per day',
                  icon: const Icon(Icons.add_rounded),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          if (!hasWindowError && _wasCountAutoAdjusted) ...[
            Text(
              'Daily count was adjusted to fit your selected time window.',
              key: const Key('motivation_count_adjusted_note'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
          ],
          Text(
            helperText,
            key: const Key('motivation_count_helper'),
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

_MotivationalPermissionUiState _derivePermissionUiState(
  MotivationalNotificationPermissionSnapshot permission,
) {
  if (!permission.notificationManagerAvailable ||
      permission.status ==
          MotivationalNotificationPermissionStatus.unavailable) {
    return _MotivationalPermissionUiState.unavailable;
  }
  if (permission.canShowNotification &&
      (permission.status == MotivationalNotificationPermissionStatus.granted ||
          permission.status ==
              MotivationalNotificationPermissionStatus.notRequired)) {
    return _MotivationalPermissionUiState.granted;
  }
  if (!permission.notificationsEnabled) {
    return _MotivationalPermissionUiState.notificationsDisabled;
  }
  switch (permission.channelState) {
    case MotivationalNotificationChannelState.disabled:
      return _MotivationalPermissionUiState.channelDisabled;
    case MotivationalNotificationChannelState.missing:
      return _MotivationalPermissionUiState.channelMissing;
    case MotivationalNotificationChannelState.error:
      return _MotivationalPermissionUiState.channelError;
    case MotivationalNotificationChannelState.enabled:
      break;
  }
  if (permission.status ==
      MotivationalNotificationPermissionStatus.permanentlyDenied) {
    return _MotivationalPermissionUiState.permanentlyDenied;
  }
  if (!permission.runtimePermissionGranted &&
      !permission.hasRequestedPermission) {
    return _MotivationalPermissionUiState.notYetRequested;
  }
  return _MotivationalPermissionUiState.denied;
}

class _MotivationalPermissionCard extends StatelessWidget {
  const _MotivationalPermissionCard({
    required this.permission,
    required this.isRequestingPermission,
    required this.onRequestPermission,
    required this.onOpenSettings,
    required this.onRefreshStatus,
  });

  final MotivationalNotificationPermissionSnapshot permission;
  final bool isRequestingPermission;
  final VoidCallback onRequestPermission;
  final VoidCallback onOpenSettings;
  final VoidCallback onRefreshStatus;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final semantic = theme.extension<AppSemanticColors>();
    final uiState = _derivePermissionUiState(permission);

    final (
      IconData icon,
      Color badgeBg,
      Color badgeFg,
      String title,
      String description,
      bool showAllowButton,
      bool showSettingsButton,
    ) = switch (uiState) {
      _MotivationalPermissionUiState.granted => (
        Icons.check_circle_outline,
        semantic?.successContainer ?? colors.primaryContainer,
        semantic?.onSuccessContainer ?? colors.onPrimaryContainer,
        'Notifications allowed',
        'Permission is granted and the motivational notification channel is enabled.',
        false,
        false,
      ),
      _MotivationalPermissionUiState.notYetRequested => (
        Icons.notifications_none_outlined,
        semantic?.infoContainer ?? colors.surfaceContainerHighest,
        semantic?.onInfoContainer ?? colors.onSurface,
        'Permission not yet granted',
        'Allow notifications so Android can show your motivational messages.',
        true,
        false,
      ),
      _MotivationalPermissionUiState.denied => (
        Icons.notifications_off_outlined,
        semantic?.warningContainer ?? colors.errorContainer,
        semantic?.onWarningContainer ?? colors.onErrorContainer,
        'Permission denied',
        'Android notification permission is needed for motivational messages to appear.',
        true,
        true,
      ),
      _MotivationalPermissionUiState.permanentlyDenied => (
        Icons.block_outlined,
        colors.errorContainer,
        colors.onErrorContainer,
        'Notifications blocked in settings',
        'Allow notifications in Android settings so motivational messages can appear.',
        false,
        true,
      ),
      _MotivationalPermissionUiState.notificationsDisabled => (
        Icons.notifications_paused_outlined,
        colors.errorContainer,
        colors.onErrorContainer,
        'App notifications disabled',
        'Notifications are turned off for FitTrack in Android settings.',
        false,
        true,
      ),
      _MotivationalPermissionUiState.channelDisabled => (
        Icons.tune_outlined,
        colors.errorContainer,
        colors.onErrorContainer,
        'Motivational channel disabled',
        'Motivational notifications are turned off in Android notification settings.',
        false,
        true,
      ),
      _MotivationalPermissionUiState.channelMissing => (
        Icons.warning_amber_outlined,
        semantic?.warningContainer ?? colors.errorContainer,
        semantic?.onWarningContainer ?? colors.onErrorContainer,
        'Motivational channel unavailable',
        'Refresh status or open Android notification settings to check FitTrack alerts.',
        false,
        true,
      ),
      _MotivationalPermissionUiState.channelError => (
        Icons.error_outline,
        colors.errorContainer,
        colors.onErrorContainer,
        'Could not check notification settings',
        'Refresh status to try again or review Android notification settings.',
        false,
        permission.notificationManagerAvailable,
      ),
      _MotivationalPermissionUiState.unavailable => (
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
      key: const Key('motivation_permission_card'),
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
                      key: const Key('motivation_permission_status'),
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      description,
                      key: const Key('motivation_permission_description'),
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
              uiState != _MotivationalPermissionUiState.granted) ...[
            const SizedBox(height: AppSpacing.md),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                if (showAllowButton)
                  AppActionButton(
                    key: const Key('motivation_allow_notifications_button'),
                    label: isRequestingPermission
                        ? 'Requesting…'
                        : 'Allow notifications',
                    leadingIcon: Icons.notifications_active_outlined,
                    isLoading: isRequestingPermission,
                    onPressed: onRequestPermission,
                  ),
                if (showSettingsButton)
                  AppActionButton(
                    key: const Key('motivation_open_settings_button'),
                    label: 'Open Android notification settings',
                    leadingIcon: Icons.settings_outlined,
                    variant: showAllowButton
                        ? AppButtonVariant.secondary
                        : AppButtonVariant.primary,
                    onPressed: onOpenSettings,
                  ),
                AppActionButton(
                  key: const Key('motivation_refresh_status_button'),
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
    required this.enabledValue,
    required this.interactive,
    required this.permissionBlocksDelivery,
    required this.onChanged,
  });

  final bool enabledValue;
  final bool interactive;
  final bool permissionBlocksDelivery;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final subtitle = enabledValue
        ? (permissionBlocksDelivery
              ? 'On. Allow notifications above so messages can appear. Other reminders are unaffected.'
              : 'On. Separate from Steps, Hydration, Nutrition, and Workouts.')
        : 'Off. Turning off cancels only motivational alerts and keeps your saved schedule.';

    return AppCard(
      key: const Key('motivation_master_card'),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.card,
        vertical: AppSpacing.xs,
      ),
      child: Semantics(
        container: true,
        toggled: enabledValue,
        enabled: interactive,
        label: 'Motivational Notifications',
        onTap: interactive ? () => onChanged(!enabledValue) : null,
        child: ExcludeSemantics(
          child: SwitchListTile.adaptive(
            key: const Key('motivation_master_switch'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Motivational Notifications'),
            subtitle: Text(subtitle),
            value: enabledValue,
            onChanged: interactive ? onChanged : null,
          ),
        ),
      ),
    );
  }
}

class _MotivationalPreviewCard extends StatelessWidget {
  const _MotivationalPreviewCard({
    required this.categoryLabel,
    required this.title,
    required this.body,
    this.habitTip,
  });

  final String categoryLabel;
  final String title;
  final String body;
  final String? habitTip;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final brand = context.brandColors;
    final tip = habitTip?.trim();

    return Semantics(
      container: true,
      label:
          'Sample motivational notification. Category: $categoryLabel. $title. $body'
          '${tip != null && tip.isNotEmpty ? ' Tip: $tip' : ''}',
      child: ExcludeSemantics(
        child: DecoratedBox(
          key: const Key('motivation_preview_card'),
          decoration: BoxDecoration(
            color: brand.surface,
            borderRadius: BorderRadius.circular(AppRadii.card),
          ),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.card),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.auto_awesome_outlined,
                      size: AppIconSizes.small,
                      color: brand.electricLime,
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(
                      child: Text(
                        'SAMPLE NOTIFICATION',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: brand.electricLime,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.8,
                        ),
                      ),
                    ),
                    Text(
                      categoryLabel,
                      key: const Key('motivation_preview_category'),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: brand.onSurface.withValues(alpha: 0.78),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  title,
                  key: const Key('motivation_preview_title'),
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: brand.onSurface,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  body,
                  key: const Key('motivation_preview_body'),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: brand.onSurface.withValues(alpha: 0.86),
                  ),
                ),
                if (tip != null && tip.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    'Tip: $tip',
                    key: const Key('motivation_preview_tip'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: brand.electricLime.withValues(alpha: 0.92),
                    ),
                  ),
                ],
              ],
            ),
          ),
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
