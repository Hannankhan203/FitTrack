import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../core/theme/app_typography.dart';
import '../../../shared/widgets/app_action_button.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_loading_indicator.dart';
import '../../../shared/widgets/section_header.dart';
import '../domain/hydration_goal.dart';
import '../domain/hydration_repository.dart';
import '../domain/hydration_values.dart';
import 'hydration_reminder_scope.dart';

/// Formats a milliliter integer using comma thousands separators.
String formatHydrationMl(int value) => value.toString().replaceAllMapped(
  RegExp(r'(\d)(?=(\d{3})+(?!\d))'),
  (match) => '${match[1]},',
);

/// Validates raw daily hydration goal input against [validateHydrationGoal].
String? validateHydrationGoalInput(String? raw) {
  final input = raw?.trim() ?? '';
  final value = RegExp(r'^\d+$').hasMatch(input) ? int.tryParse(input) : null;
  if (value == null) {
    return 'Enter a whole-number daily target from 1 to '
        '${formatHydrationMl(maxHydrationGoalMl)} ml.';
  }
  try {
    validateHydrationGoal(value);
  } on HydrationValidationException {
    return 'Enter a whole-number daily target from 1 to '
        '${formatHydrationMl(maxHydrationGoalMl)} ml.';
  }
  return null;
}

/// Dedicated page for inspecting and updating the daily hydration target
/// without coupling goal management to daily hydration entry logging.
class HydrationGoalFormPage extends StatefulWidget {
  const HydrationGoalFormPage({required this.repository, super.key});

  final HydrationGoalRepository repository;

  @override
  State<HydrationGoalFormPage> createState() => _HydrationGoalFormPageState();
}

class _HydrationGoalFormPageState extends State<HydrationGoalFormPage> {
  final _formKey = GlobalKey<FormState>();
  final _targetController = TextEditingController();
  HydrationGoal? _currentGoal;
  bool _loading = true;
  bool _saving = false;
  bool _loadFailed = false;
  HydrationFailureKind? _saveErrorKind;
  String? _error;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_saving) return;
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
      _saveErrorKind = null;
    });
    final HydrationResult<HydrationGoal?> result;
    try {
      result = await widget.repository.getCurrent();
    } on Object {
      if (!mounted || request != _request) return;
      setState(() {
        _loading = false;
        _loadFailed = true;
        _error = _loadFailureMessage(HydrationFailureKind.unexpected);
      });
      return;
    }
    if (!mounted || request != _request) return;
    switch (result) {
      case HydrationSuccess<HydrationGoal?>(:final value):
        _currentGoal = value;
        _targetController.text = value?.targetMl.toString() ?? '';
        setState(() {
          _loading = false;
          _loadFailed = false;
          _error = null;
          _saveErrorKind = null;
        });
      case HydrationFailure<HydrationGoal?>(:final kind):
        setState(() {
          _loading = false;
          _loadFailed = true;
          _error = _loadFailureMessage(kind);
        });
    }
  }

  Future<void> _save() async {
    if (_saving ||
        _loading ||
        _loadFailed ||
        !(_formKey.currentState?.validate() ?? false)) {
      return;
    }
    final targetMl = int.parse(_targetController.text.trim());
    final HydrationGoalDraft draft;
    try {
      draft = HydrationGoalDraft(targetMl: targetMl);
    } on HydrationValidationException {
      setState(() {
        _error =
            'Enter a whole-number daily target from 1 to '
            '${formatHydrationMl(maxHydrationGoalMl)} ml.';
        _saveErrorKind = HydrationFailureKind.invalidData;
      });
      return;
    }
    final priorGoal = _currentGoal;
    final isCreate = priorGoal == null;
    setState(() {
      _saving = true;
      _error = null;
      _saveErrorKind = null;
    });
    final HydrationResult<HydrationGoal> result;
    try {
      result = isCreate
          ? await widget.repository.create(draft)
          : await widget.repository.update(
              draft,
              expectedUpdatedAt: priorGoal.updatedAt,
            );
    } on Object {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveErrorKind = HydrationFailureKind.unexpected;
        _error = _saveFailureMessage(HydrationFailureKind.unexpected);
      });
      return;
    }
    if (!mounted) return;
    switch (result) {
      case HydrationSuccess<HydrationGoal>(:final value):
        _currentGoal = value;
        HydrationReminderScope.syncProgressIfPresent(
          context,
          knownGoal: value,
          hasKnownGoal: true,
        );
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                isCreate
                    ? 'Daily hydration goal set.'
                    : 'Daily hydration goal updated.',
              ),
            ),
          );
        if (Navigator.of(context).canPop()) {
          Navigator.of(context).pop(true);
        } else {
          setState(() => _saving = false);
        }
      case HydrationFailure<HydrationGoal>(:final kind):
        // Preserve the user's entered value and keep _loadFailed false so
        // they can retry saving directly without losing their input.
        setState(() {
          _saving = false;
          _saveErrorKind = kind;
          _error = _saveFailureMessage(kind);
        });
    }
  }

  void _cancel() {
    if (_saving) return;
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop(false);
    }
  }

  String _loadFailureMessage(HydrationFailureKind kind) => switch (kind) {
    HydrationFailureKind.unauthenticated =>
      'Sign in again to load your daily hydration goal.',
    HydrationFailureKind.permissionDenied ||
    HydrationFailureKind.ownershipMismatch =>
      'Your account changed. Reopen goal management to load your goal.',
    HydrationFailureKind.notFound =>
      'Your saved goal could not be found. Retry loading to try again.',
    HydrationFailureKind.invalidData =>
      'Your saved goal could not be read. Retry loading to try again.',
    HydrationFailureKind.conflict =>
      'Your goal changed while loading. Retry loading to try again.',
    HydrationFailureKind.unavailable || HydrationFailureKind.unexpected =>
      'Your current goal could not be loaded. Retry loading when ready.',
  };

  String _saveFailureMessage(HydrationFailureKind kind) => switch (kind) {
    HydrationFailureKind.unauthenticated => 'Sign in again before saving your goal. Your entered value is still here.',
    HydrationFailureKind.permissionDenied ||
    HydrationFailureKind.ownershipMismatch => 'Your account changed. Reopen goal management to continue. Your entered value is still here.',
    HydrationFailureKind.invalidData =>
      'Enter a whole-number daily target from 1 to '
          '${formatHydrationMl(maxHydrationGoalMl)} ml.',
    HydrationFailureKind.notFound =>
      'The goal could not be updated because it is no longer available. '
          'Your entered value is still here; retry when ready.',
    HydrationFailureKind.conflict =>
      'The goal changed elsewhere. Your entered value is still here; '
          'reload to review the latest saved target.',
    HydrationFailureKind.unavailable || HydrationFailureKind.unexpected =>
      'The goal could not be saved. Your entered value is still here; '
          'retry when ready.',
  };

  @override
  void dispose() {
    _request++;
    _targetController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final formattedMax = formatHydrationMl(maxHydrationGoalMl);
    final currentGoal = _currentGoal;
    final hasGoal = currentGoal != null;
    final currentTargetText = hasGoal
        ? '${formatHydrationMl(currentGoal.targetMl)} ml'
        : 'Not set';
    final showConflictReload =
        !_loadFailed &&
        !_saving &&
        _saveErrorKind == HydrationFailureKind.conflict;

    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        appBar: AppBar(title: const Text('Daily hydration goal')),
        body: SafeArea(
          child: SingleChildScrollView(
            key: const Key('hydration_goal_scroll'),
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: AppSizes.pageContentCompact,
                ),
                child: Form(
                  key: _formKey,
                  child: AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SectionHeader(
                          title: hasGoal
                              ? 'Update your daily target'
                              : 'Set your daily target',
                          subtitle:
                              'Choose a daily hydration target in milliliters. '
                              'No goal is selected automatically.',
                          leading: ExcludeSemantics(
                            child: Icon(
                              Icons.water_drop_outlined,
                              color: colors.primary,
                              size: AppIconSizes.standard,
                            ),
                          ),
                        ),
                        if (_loading) ...[
                          const SizedBox(height: AppSpacing.md),
                          const AppLoadingIndicator(
                            key: Key('hydration_goal_form_loading'),
                            presentation: LoadingPresentation.inline,
                            message: 'Loading current goal…',
                          ),
                        ] else if (!_loadFailed) ...[
                          const SizedBox(height: AppSpacing.md),
                          DecoratedBox(
                            decoration: BoxDecoration(
                              color: colors.surfaceContainerHighest.withValues(
                                alpha: 0.55,
                              ),
                              borderRadius: BorderRadius.circular(
                                AppRadii.control,
                              ),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(AppSpacing.md),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Current daily target',
                                    style: theme.textTheme.labelMedium
                                        ?.copyWith(
                                          color: colors.onSurfaceVariant,
                                        ),
                                  ),
                                  const SizedBox(height: AppSpacing.xs),
                                  Text(
                                    currentTargetText,
                                    key: const Key(
                                      'hydration_goal_current_value',
                                    ),
                                    style: hasGoal
                                        ? AppTypography.metricCompact(
                                            theme.brightness,
                                          )
                                        : theme.textTheme.bodyLarge?.copyWith(
                                            color: colors.onSurfaceVariant,
                                          ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: AppSpacing.md),
                        TextFormField(
                          key: const Key('hydration_goal_field'),
                          controller: _targetController,
                          enabled: !_saving && !_loading && !_loadFailed,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: false,
                            signed: false,
                          ),
                          textInputAction: TextInputAction.done,
                          onFieldSubmitted: (_) => _save(),
                          onChanged: (_) {
                            if (_error != null && !_loadFailed) {
                              setState(() {
                                _error = null;
                                _saveErrorKind = null;
                              });
                            }
                          },
                          decoration: InputDecoration(
                            labelText: 'Daily target (ml)',
                            suffixText: 'ml',
                            helperText:
                                'Enter a whole number from 1 to $formattedMax ml. '
                                'Storage limit only, not a recommendation.',
                            helperMaxLines: 3,
                            errorMaxLines: 3,
                          ),
                          validator: validateHydrationGoalInput,
                        ),
                        if (_error != null) ...[
                          const SizedBox(height: AppSpacing.md),
                          _HydrationGoalErrorBanner(
                            message: _error!,
                            textKey: _loadFailed
                                ? const Key('hydration_goal_load_error')
                                : const Key('hydration_goal_save_error'),
                            actionKey: _loadFailed
                                ? const Key('retry_load_hydration_goal')
                                : const Key('reload_hydration_goal'),
                            actionLabel: _loadFailed
                                ? 'Retry loading'
                                : 'Reload goal',
                            onAction:
                                (_loadFailed && !_loading) || showConflictReload
                                ? _load
                                : null,
                          ),
                        ],
                        const SizedBox(height: AppSpacing.lg),
                        AppActionButton(
                          key: const Key('save_hydration_goal'),
                          label: _saving
                              ? 'Saving…'
                              : (hasGoal ? 'Save goal' : 'Set goal'),
                          leadingIcon: Icons.water_drop_outlined,
                          isLoading: _saving,
                          expand: true,
                          onPressed: _saving || _loading || _loadFailed
                              ? null
                              : _save,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        AppActionButton(
                          key: const Key('cancel_hydration_goal'),
                          label: 'Cancel',
                          variant: AppButtonVariant.secondary,
                          expand: true,
                          onPressed: _saving ? null : _cancel,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _HydrationGoalErrorBanner extends StatelessWidget {
  const _HydrationGoalErrorBanner({
    required this.message,
    required this.textKey,
    required this.actionKey,
    required this.actionLabel,
    this.onAction,
  });

  final String message;
  final Key textKey;
  final Key actionKey;
  final String actionLabel;
  final VoidCallback? onAction;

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
                      key: textKey,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onErrorContainer,
                      ),
                    ),
                  ),
                ],
              ),
              if (onAction != null) ...[
                const SizedBox(height: AppSpacing.sm),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: AppActionButton(
                    key: actionKey,
                    label: actionLabel,
                    leadingIcon: Icons.refresh,
                    variant: AppButtonVariant.secondary,
                    onPressed: onAction,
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
