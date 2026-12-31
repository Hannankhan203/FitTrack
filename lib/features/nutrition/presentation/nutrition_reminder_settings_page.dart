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
import '../domain/meal_entry.dart';
import '../domain/nutrition_reminder_repository.dart';
import '../domain/nutrition_reminder_settings.dart';
import 'nutrition_reminder_controller.dart';
import 'nutrition_reminder_scope.dart';

/// User-facing settings screen for Nutrition Meal Reminders.
///
/// Reads and updates reminder preferences exclusively through
/// [NutritionReminderController]. Never accesses `MethodChannel` directly,
/// never maintains a secondary preferences store, and never prompts for OS
/// notification permission automatically.
class NutritionReminderSettingsPage extends StatefulWidget {
  const NutritionReminderSettingsPage({this.controller, super.key});

  final NutritionReminderController? controller;

  @override
  State<NutritionReminderSettingsPage> createState() =>
      _NutritionReminderSettingsPageState();
}

class _NutritionReminderSettingsPageState
    extends State<NutritionReminderSettingsPage>
    with WidgetsBindingObserver {
  static const double _compactPaddingBreakpoint = 360;

  NutritionReminderController? _controller;
  String? _lastOwnerUserId;
  bool _actionInFlight = false;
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
      widget.controller ?? NutritionReminderScope.maybeOf(context),
    );
  }

  @override
  void didUpdateWidget(covariant NutritionReminderSettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      _bindController(
        widget.controller ?? NutritionReminderScope.maybeOf(context),
      );
    }
  }

  void _bindController(NutritionReminderController? nextController) {
    if (identical(_controller, nextController)) return;
    _controller?.removeListener(_handleControllerChanged);
    _controller = nextController;
    _lastOwnerUserId = nextController?.activeOwnerUserId;
    _actionError = null;
    _saveSuccessMessage = null;
    _controller?.addListener(_handleControllerChanged);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      final controller = _controller;
      if (controller != null &&
          controller.status != NutritionReminderControllerStatus.unavailable) {
        unawaited(controller.handleAppResumed());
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
    final nextOwner = _controller?.activeOwnerUserId;
    if (_lastOwnerUserId != nextOwner) {
      _lastOwnerUserId = nextOwner;
      _actionInFlight = false;
      _actionError = null;
      _saveSuccessMessage = null;
    }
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
    return controller.status == NutritionReminderControllerStatus.unavailable;
  }

  bool get _isInitialLoading {
    final controller = _controller;
    return controller != null &&
        controller.status == NutritionReminderControllerStatus.loading &&
        controller.reminderState == null;
  }

  bool get _isBusy {
    final controller = _controller;
    return _actionInFlight || (controller?.isSaving ?? false);
  }

  bool get _canMutate {
    final controller = _controller;
    return controller != null &&
        !_isPlatformUnavailable &&
        !_isUnsupportedSchema &&
        !_isInitialLoading &&
        controller.activeOwnerUserId != null &&
        !_isBusy;
  }

  Future<void> _setMasterEnabled(bool enabled) async {
    final controller = _controller;
    if (controller == null || !_canMutate) return;

    final capturedOwner = controller.activeOwnerUserId;
    setState(() {
      _actionInFlight = true;
      _actionError = null;
      _saveSuccessMessage = null;
    });

    final NutritionReminderResult<NutritionReminderState> result;
    try {
      result = await controller.setMasterEnabled(enabled);
    } on Object {
      if (!mounted || _controller?.activeOwnerUserId != capturedOwner) return;
      setState(() {
        _actionInFlight = false;
        _actionError =
            'Unable to update nutrition reminders right now. Your previous settings remain active.';
        _saveSuccessMessage = null;
      });
      return;
    }

    if (!mounted || _controller?.activeOwnerUserId != capturedOwner) return;
    _handleMutationResult(
      result,
      successMessage: (state) {
        if (!enabled) {
          return 'Nutrition reminders turned off. Your meal times are saved.';
        }
        if (!state.permission.canShowNotification) {
          return 'Nutrition reminders turned on. Enable notifications above so alerts can appear.';
        }
        return 'Nutrition reminders turned on.';
      },
    );
  }

  Future<void> _pickMealTime(MealType mealType) async {
    final controller = _controller;
    if (controller == null || !_canMutate || !controller.settings.masterEnabled) {
      return;
    }
    final currentConfig = controller.settings.configFor(mealType);
    final selectedMinute = await showNutritionMealTimePickerDialog(
      context: context,
      mealType: mealType,
      initialMinuteOfDay: currentConfig.minuteOfDay,
    );
    if (!mounted ||
        selectedMinute == null ||
        selectedMinute == currentConfig.minuteOfDay) {
      return;
    }
    await _updateMealConfig(
      mealType: mealType,
      enabled: currentConfig.enabled,
      minuteOfDay: selectedMinute,
      successMessage: (state) {
        final formatted = formatNutritionMinuteOfDay(selectedMinute);
        if (!state.permission.canShowNotification) {
          return '${mealType.label} reminder set to $formatted. Enable notifications above so alerts can appear.';
        }
        return '${mealType.label} reminder updated to $formatted.';
      },
    );
  }

  Future<void> _toggleMealEnabled(MealType mealType, bool enabled) async {
    final controller = _controller;
    if (controller == null || !_canMutate || !controller.settings.masterEnabled) {
      return;
    }
    final currentConfig = controller.settings.configFor(mealType);
    await _updateMealConfig(
      mealType: mealType,
      enabled: enabled,
      minuteOfDay: currentConfig.minuteOfDay,
      successMessage: (state) {
        if (!enabled) {
          return '${mealType.label} reminder turned off.';
        }
        if (!state.permission.canShowNotification) {
          return '${mealType.label} reminder turned on. Enable notifications above so alerts can appear.';
        }
        return '${mealType.label} reminder turned on.';
      },
    );
  }

  Future<void> _updateMealConfig({
    required MealType mealType,
    required bool enabled,
    required int minuteOfDay,
    required String Function(NutritionReminderState state) successMessage,
  }) async {
    final controller = _controller;
    if (controller == null || !_canMutate) return;

    final capturedOwner = controller.activeOwnerUserId;
    setState(() {
      _actionInFlight = true;
      _actionError = null;
      _saveSuccessMessage = null;
    });

    final NutritionReminderResult<NutritionReminderState> result;
    try {
      result = await controller.updateMealConfig(
        mealType: mealType,
        enabled: enabled,
        minuteOfDay: minuteOfDay,
      );
    } on Object {
      if (!mounted || _controller?.activeOwnerUserId != capturedOwner) return;
      setState(() {
        _actionInFlight = false;
        _actionError =
            'Unable to save ${mealType.label.toLowerCase()} reminder right now. Your previous setting was kept.';
        _saveSuccessMessage = null;
      });
      return;
    }

    if (!mounted || _controller?.activeOwnerUserId != capturedOwner) return;
    _handleMutationResult(result, successMessage: successMessage);
  }

  void _handleMutationResult(
    NutritionReminderResult<NutritionReminderState> result, {
    required String Function(NutritionReminderState state) successMessage,
  }) {
    switch (result) {
      case NutritionReminderSuccess<NutritionReminderState>(:final value):
        if (value.scheduleStatus ==
            NutritionScheduleSyncStatus.scheduleFailed) {
          setState(() {
            _actionInFlight = false;
            _saveSuccessMessage = null;
            _actionError =
                'Your settings were saved, but one or more reminders could not be scheduled. Try again shortly.';
          });
          return;
        }
        setState(() {
          _actionInFlight = false;
          _actionError = null;
          _saveSuccessMessage = successMessage(value);
        });
      case NutritionReminderFailure<NutritionReminderState>(
        :final kind,
        :final validationError,
        :final mealType,
        :final message,
      ):
        setState(() {
          _actionInFlight = false;
          _saveSuccessMessage = null;
          _actionError = _failureMessage(
            kind,
            validationError: validationError,
            mealType: mealType,
            nativeMessage: message,
          );
        });
    }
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
      NutritionReminderSuccess<bool>(:final value) => value,
      NutritionReminderFailure<bool>() => false,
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

  String _failureMessage(
    NutritionReminderFailureKind kind, {
    NutritionReminderValidationError? validationError,
    MealType? mealType,
    String? nativeMessage,
  }) {
    if (validationError != null) {
      return NutritionMealReminderConfig.messageForError(
        validationError,
        mealType: mealType,
      );
    }
    if (kind == NutritionReminderFailureKind.storageError &&
        _isUnsupportedSchema) {
      return 'Your saved meal reminder format is not supported by this version of FitTrack.';
    }
    if (nativeMessage != null && nativeMessage.trim().isNotEmpty) {
      return nativeMessage.trim();
    }
    return switch (kind) {
      NutritionReminderFailureKind.unsupportedPlatform ||
      NutritionReminderFailureKind.unavailable =>
        'Meal reminders require Android scheduling and notifications and are unavailable on this platform.',
      NutritionReminderFailureKind.invalidOwner ||
      NutritionReminderFailureKind.ownerMismatch =>
        'Sign in again to update meal reminders for your account.',
      NutritionReminderFailureKind.invalidMealType =>
        'Select a valid meal reminder.',
      NutritionReminderFailureKind.invalidSettings ||
      NutritionReminderFailureKind.invalidArguments =>
        'Choose a valid reminder time within the permitted window.',
      NutritionReminderFailureKind.schedulingFailed =>
        'Your settings were saved, but one or more reminders could not be scheduled.',
      NutritionReminderFailureKind.storageError =>
        'Meal reminder settings could not be saved on this device. Your previous settings were kept.',
      NutritionReminderFailureKind.unexpected =>
        'Unable to update meal reminders right now. Your previous settings were kept.',
    };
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
    final settings =
        controller?.settings ?? NutritionReminderSettings.defaults();
    final canMutate = _canMutate;

    final displayedError =
        _actionError ??
        ((controller != null &&
                controller.status == NutritionReminderControllerStatus.error &&
                !isUnsupportedSchema)
            ? controller.errorMessage
            : null);

    return Scaffold(
      appBar: AppBar(title: const Text('Meal reminders')),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, viewport) => SingleChildScrollView(
            key: const Key('nutrition_reminder_settings_scroll'),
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
                      title: 'Meal reminders',
                      subtitle:
                          'Daily reminders for breakfast, lunch, dinner, and snacks.',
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
                              Icons.restaurant_menu_outlined,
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
                        label: 'Saving meal reminder settings',
                        child: const LinearProgressIndicator(
                          key: Key('nutrition_reminder_saving_indicator'),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                    ],
                    if (isPlatformUnavailable) ...[
                      _StatusNoticeBanner(
                        key: const Key('nutrition_reminder_unavailable_banner'),
                        icon: Icons.phonelink_erase_outlined,
                        message:
                            'Meal reminders require Android scheduling and notifications and are unavailable on this platform.',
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
                          'nutrition_reminder_unsupported_schema_banner',
                        ),
                        icon: Icons.error_outline,
                        message:
                            'Your saved meal reminder format is not supported by this version of FitTrack. Update the app to manage reminders.',
                        backgroundColor: colors.errorContainer,
                        foregroundColor: colors.onErrorContainer,
                      ),
                      const SizedBox(height: AppSpacing.md),
                    ] else if (isInitialLoading) ...[
                      const AppCard(
                        key: Key('nutrition_reminder_loading_card'),
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            vertical: AppSpacing.lg,
                          ),
                          child: Center(
                            child: AppLoadingIndicator(
                              message: 'Loading meal reminders…',
                              presentation: LoadingPresentation.section,
                            ),
                          ),
                        ),
                      ),
                    ] else if (!isSignedIn) ...[
                      _StatusNoticeBanner(
                        key: const Key('nutrition_reminder_signed_out_banner'),
                        icon: Icons.person_off_outlined,
                        message:
                            'Sign in to manage meal reminders for your account.',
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
                          key: const Key('nutrition_reminder_error_banner'),
                          icon: Icons.error_outline,
                          message: displayedError,
                          backgroundColor: colors.errorContainer,
                          foregroundColor: colors.onErrorContainer,
                        ),
                        const SizedBox(height: AppSpacing.md),
                      ] else if (_saveSuccessMessage != null) ...[
                        _StatusNoticeBanner(
                          key: const Key('nutrition_reminder_save_success'),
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
                      _NutritionPermissionCard(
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
                        masterEnabled: settings.masterEnabled,
                        enabled: canMutate,
                        onChanged: (value) =>
                            unawaited(_setMasterEnabled(value)),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      AppCard(
                        key: const Key('nutrition_reminder_meals_card'),
                        padding: EdgeInsets.zero,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(
                                AppSpacing.card,
                                AppSpacing.card,
                                AppSpacing.card,
                                AppSpacing.sm,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Daily meal schedule',
                                    style: theme.textTheme.titleMedium,
                                  ),
                                  const SizedBox(height: AppSpacing.xs),
                                  Text(
                                    settings.masterEnabled
                                        ? 'Choose which meals send reminders and when.'
                                        : 'Turn on Nutrition reminders above to edit or activate these alerts. Your saved preferences are kept.',
                                    key: const Key(
                                      'nutrition_reminder_meals_helper',
                                    ),
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            for (
                              var i = 0;
                              i < MealType.values.length;
                              i++
                            ) ...[
                              if (i > 0)
                                const Divider(
                                  height: 1,
                                  indent: AppSpacing.card,
                                  endIndent: AppSpacing.card,
                                ),
                              _MealReminderRow(
                                config: settings.configFor(MealType.values[i]),
                                mealState: controller.mealStateFor(
                                  MealType.values[i],
                                ),
                                masterEnabled: settings.masterEnabled,
                                interactive: canMutate && settings.masterEnabled,
                                onToggle: (value) => unawaited(
                                  _toggleMealEnabled(MealType.values[i], value),
                                ),
                                onPickTime: () => unawaited(
                                  _pickMealTime(MealType.values[i]),
                                ),
                              ),
                            ],
                            const SizedBox(height: AppSpacing.xs),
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
}

/// Opens a scrollable Material 3 dialog restricted strictly to the approved
/// inclusive window and 15-minute increment for [mealType].
///
/// Returns `null` when canceled or dismissed without confirming.
Future<int?> showNutritionMealTimePickerDialog({
  required BuildContext context,
  required MealType mealType,
  required int initialMinuteOfDay,
}) {
  final window = NutritionMealTimeWindow.forMeal(mealType);
  return showDialog<int>(
    context: context,
    builder: (dialogContext) => _MealTimePickerDialog(
      mealType: mealType,
      window: window,
      initialMinuteOfDay: initialMinuteOfDay,
    ),
  );
}

class _MealTimePickerDialog extends StatefulWidget {
  const _MealTimePickerDialog({
    required this.mealType,
    required this.window,
    required this.initialMinuteOfDay,
  });

  final MealType mealType;
  final NutritionMealTimeWindow window;
  final int initialMinuteOfDay;

  @override
  State<_MealTimePickerDialog> createState() => _MealTimePickerDialogState();
}

class _MealTimePickerDialogState extends State<_MealTimePickerDialog> {
  late int _selectedMinute = widget.initialMinuteOfDay;
  late final List<int> _options = widget.window.allowedMinutes;
  final Map<int, GlobalKey> _optionKeys = <int, GlobalKey>{};
  String? _validationMessage;

  @override
  void initState() {
    super.initState();
    for (final minute in _options) {
      _optionKeys[minute] = GlobalKey();
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final selectedContext = _optionKeys[_selectedMinute]?.currentContext;
      if (selectedContext == null) return;
      Scrollable.ensureVisible(selectedContext, alignment: 0.4);
    });
  }

  void _confirm() {
    final error = NutritionMealReminderConfig.validate(
      mealType: widget.mealType,
      minuteOfDay: _selectedMinute,
    );
    if (error != null) {
      setState(() {
        _validationMessage = NutritionMealReminderConfig.messageForError(
          error,
          mealType: widget.mealType,
        );
      });
      return;
    }
    Navigator.of(context).pop(_selectedMinute);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final windowLabel =
        '${formatNutritionMinuteOfDay(widget.window.minMinuteOfDay)}–${formatNutritionMinuteOfDay(widget.window.maxMinuteOfDay)}';

    return AlertDialog(
      key: Key('nutrition_time_picker_dialog_${widget.mealType.id}'),
      title: Text('${widget.mealType.label} reminder time'),
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Select a time between $windowLabel (${widget.window.stepMinutes}-minute increments).',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            if (_validationMessage != null) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(
                _validationMessage!,
                key: const Key('nutrition_time_picker_validation_error'),
                style: theme.textTheme.bodySmall?.copyWith(color: colors.error),
              ),
            ],
            const SizedBox(height: AppSpacing.sm),
            Flexible(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 300),
                child: SingleChildScrollView(
                  key: const Key('nutrition_time_picker_list'),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final minute in _options)
                        _TimeOptionTile(
                          key: Key('nutrition_time_option_$minute'),
                          scrollKey: _optionKeys[minute]!,
                          label: formatNutritionMinuteOfDay(minute),
                          selected: minute == _selectedMinute,
                          onTap: () => setState(() {
                            _selectedMinute = minute;
                            _validationMessage = null;
                          }),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const Key('nutrition_time_picker_cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('nutrition_time_picker_confirm'),
          onPressed: _confirm,
          child: const Text('Save'),
        ),
      ],
    );
  }
}

class _TimeOptionTile extends StatelessWidget {
  const _TimeOptionTile({
    required this.scrollKey,
    required this.label,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final GlobalKey scrollKey;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return KeyedSubtree(
      key: scrollKey,
      child: Semantics(
        container: true,
        button: true,
        selected: selected,
        label: label,
        onTap: onTap,
        child: ExcludeSemantics(
          child: ListTile(
            dense: true,
            selected: selected,
            minTileHeight: AppSizes.minimumTapTarget,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadii.compact),
            ),
            leading: Icon(
              selected
                  ? Icons.radio_button_checked_rounded
                  : Icons.radio_button_off_rounded,
              color: selected ? colors.primary : colors.onSurfaceVariant,
            ),
            title: Text(
              label,
              style: theme.textTheme.bodyLarge?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
            onTap: onTap,
          ),
        ),
      ),
    );
  }
}

class _NutritionPermissionCard extends StatelessWidget {
  const _NutritionPermissionCard({
    required this.permission,
    required this.isRequestingPermission,
    required this.onRequestPermission,
    required this.onOpenSettings,
    required this.onRefreshStatus,
  });

  final NutritionNotificationPermissionSnapshot permission;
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
      NutritionPermissionUiState.granted => (
        Icons.check_circle_outline,
        semantic?.successContainer ?? colors.primaryContainer,
        semantic?.onSuccessContainer ?? colors.onPrimaryContainer,
        'Notifications allowed',
        'Meal reminders can appear on this device.',
        false,
        false,
      ),
      NutritionPermissionUiState.notYetRequested => (
        Icons.notifications_none_outlined,
        semantic?.infoContainer ?? colors.surfaceContainerHighest,
        semantic?.onInfoContainer ?? colors.onSurface,
        'Notification permission needed',
        'Allow notifications so Android can display your scheduled meal reminders.',
        true,
        false,
      ),
      NutritionPermissionUiState.denied => (
        Icons.notifications_off_outlined,
        semantic?.warningContainer ?? colors.errorContainer,
        semantic?.onWarningContainer ?? colors.onErrorContainer,
        'Notification permission denied',
        'Android notification permission is needed for meal reminders to appear.',
        true,
        true,
      ),
      NutritionPermissionUiState.permanentlyDenied => (
        Icons.block_outlined,
        colors.errorContainer,
        colors.onErrorContainer,
        'Notifications blocked in settings',
        'Allow notifications in Android settings so meal reminders can appear.',
        false,
        true,
      ),
      NutritionPermissionUiState.notificationsDisabled => (
        Icons.notifications_paused_outlined,
        colors.errorContainer,
        colors.onErrorContainer,
        'App notifications are turned off',
        'Notifications are turned off for FitTrack in Android settings.',
        false,
        true,
      ),
      NutritionPermissionUiState.channelMissing => (
        Icons.warning_amber_outlined,
        semantic?.warningContainer ?? colors.errorContainer,
        semantic?.onWarningContainer ?? colors.onErrorContainer,
        'Meal reminder channel unavailable',
        'Refresh status or open Android notification settings to check FitTrack alerts.',
        false,
        true,
      ),
      NutritionPermissionUiState.channelBlocked => (
        Icons.tune_outlined,
        colors.errorContainer,
        colors.onErrorContainer,
        'Meal reminder channel is disabled',
        'Meal reminder notifications are turned off in Android notification settings.',
        false,
        true,
      ),
      NutritionPermissionUiState.channelError => (
        Icons.error_outline,
        colors.errorContainer,
        colors.onErrorContainer,
        'Could not check notification settings',
        'Refresh status to try again or review Android notification settings.',
        false,
        permission.notificationManagerAvailable,
      ),
      NutritionPermissionUiState.unavailable => (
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
      key: const Key('nutrition_permission_card'),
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
                      key: const Key('nutrition_permission_status'),
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      description,
                      key: const Key('nutrition_permission_description'),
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
              permission.uiState != NutritionPermissionUiState.granted) ...[
            const SizedBox(height: AppSpacing.md),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                if (showAllowButton)
                  AppActionButton(
                    key: const Key('nutrition_permission_allow_button'),
                    label: isRequestingPermission
                        ? 'Requesting…'
                        : 'Allow notifications',
                    leadingIcon: Icons.notifications_active_outlined,
                    isLoading: isRequestingPermission,
                    onPressed: onRequestPermission,
                  ),
                if (showSettingsButton)
                  AppActionButton(
                    key: const Key('nutrition_permission_open_settings_button'),
                    label: 'Open notification settings',
                    leadingIcon: Icons.settings_outlined,
                    variant: showAllowButton
                        ? AppButtonVariant.secondary
                        : AppButtonVariant.primary,
                    onPressed: onOpenSettings,
                  ),
                AppActionButton(
                  key: const Key('nutrition_permission_refresh_button'),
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
        ? 'Active for enabled meals below.'
        : 'Off. Your saved meal times and switches are kept.';

    return AppCard(
      key: const Key('nutrition_reminder_master_card'),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.card,
        vertical: AppSpacing.xs,
      ),
      child: Semantics(
        container: true,
        toggled: masterEnabled,
        enabled: enabled,
        label: 'Nutrition reminders',
        onTap: enabled ? () => onChanged(!masterEnabled) : null,
        child: ExcludeSemantics(
          child: SwitchListTile.adaptive(
            key: const Key('nutrition_reminder_master_switch'),
            contentPadding: EdgeInsets.zero,
            value: masterEnabled,
            onChanged: enabled ? onChanged : null,
            title: const Text('Nutrition reminders'),
            subtitle: Text(subtitle),
          ),
        ),
      ),
    );
  }
}

class _MealReminderRow extends StatelessWidget {
  const _MealReminderRow({
    required this.config,
    required this.mealState,
    required this.masterEnabled,
    required this.interactive,
    required this.onToggle,
    required this.onPickTime,
  });

  final NutritionMealReminderConfig config;
  final NutritionMealReminderState? mealState;
  final bool masterEnabled;
  final bool interactive;
  final ValueChanged<bool> onToggle;
  final VoidCallback onPickTime;

  static IconData _mealIcon(MealType meal) => switch (meal) {
    MealType.breakfast => Icons.wb_sunny_outlined,
    MealType.lunch => Icons.lunch_dining_outlined,
    MealType.dinner => Icons.dinner_dining_outlined,
    MealType.snacks => Icons.cookie_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final meal = config.mealType;
    final window = config.window;
    final timeText = formatNutritionMinuteOfDay(config.minuteOfDay);
    final windowText =
        '${formatNutritionMinuteOfDay(window.minMinuteOfDay)}–${formatNutritionMinuteOfDay(window.maxMinuteOfDay)}';
    final hasScheduleError =
        mealState?.scheduleStatus == NutritionScheduleSyncStatus.scheduleFailed;
    final isMuted = !masterEnabled;
    final textScale = MediaQuery.textScalerOf(context).scale(1);

    final timeButton = Semantics(
      container: true,
      button: true,
      enabled: interactive,
      label: '${meal.label} reminder time, $timeText. Allowed $windowText',
      onTap: interactive ? onPickTime : null,
      child: OutlinedButton(
        key: Key('nutrition_reminder_time_${meal.id}'),
        onPressed: interactive ? onPickTime : null,
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(
            AppSizes.minimumTapTarget,
            AppSizes.minimumTapTarget,
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.xs,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadii.control),
          ),
        ),
        child: ExcludeSemantics(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.schedule_outlined,
                size: AppIconSizes.small,
                color: interactive ? colors.primary : colors.onSurfaceVariant,
              ),
              const SizedBox(width: AppSpacing.xs),
              Text(
                timeText,
                style: theme.textTheme.titleMedium?.copyWith(
                  color: interactive ? colors.onSurface : colors.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );

    final toggleSwitch = Semantics(
      container: true,
      toggled: config.enabled,
      enabled: interactive,
      label: '${meal.label} reminder',
      onTap: interactive ? () => onToggle(!config.enabled) : null,
      child: ExcludeSemantics(
        child: Switch.adaptive(
          key: Key('nutrition_reminder_switch_${meal.id}'),
          value: config.enabled,
          onChanged: interactive ? onToggle : null,
        ),
      ),
    );

    return Padding(
      key: Key('nutrition_reminder_row_${meal.id}'),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.card,
        vertical: AppSpacing.md,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final stackTimeBelow =
              constraints.maxWidth < 340 || textScale > 1.35;
          final headerInfo = Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ExcludeSemantics(
                child: Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(
                    _mealIcon(meal),
                    size: AppIconSizes.standard,
                    color: isMuted ? colors.onSurfaceVariant : colors.primary,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      meal.label,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: isMuted
                            ? colors.onSurfaceVariant
                            : colors.onSurface,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Allowed $windowText',
                      key: Key('nutrition_reminder_window_${meal.id}'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    if (hasScheduleError) ...[
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        'Could not schedule this reminder.',
                        key: Key('nutrition_reminder_meal_error_${meal.id}'),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.error,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          );

          if (stackTimeBelow) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(child: headerInfo),
                    const SizedBox(width: AppSpacing.sm),
                    toggleSwitch,
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: timeButton,
                ),
              ],
            );
          }

          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(child: headerInfo),
              const SizedBox(width: AppSpacing.sm),
              timeButton,
              const SizedBox(width: AppSpacing.xs),
              toggleSwitch,
            ],
          );
        },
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
