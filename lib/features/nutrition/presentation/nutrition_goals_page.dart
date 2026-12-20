import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../core/theme/app_surface_colors.dart';
import '../../../shared/widgets/app_action_button.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_loading_indicator.dart';
import '../../../shared/widgets/section_header.dart';
import '../domain/nutrition_goals.dart';
import '../domain/nutrition_goals_repository.dart';

class NutritionGoalsPage extends StatefulWidget {
  const NutritionGoalsPage({required this.repository, super.key});
  final NutritionGoalsRepository? repository;

  @override
  State<NutritionGoalsPage> createState() => _NutritionGoalsPageState();
}

class _NutritionGoalsPageState extends State<NutritionGoalsPage> {
  static const double _maxCaloriesKcal = 100000;
  static const double _maxMacroGrams = 10000;

  final _formKey = GlobalKey<FormState>();
  final _calories = TextEditingController();
  final _protein = TextEditingController();
  final _carbs = TextEditingController();
  final _fat = TextEditingController();
  final _caloriesFocus = FocusNode();
  final _proteinFocus = FocusNode();
  final _carbsFocus = FocusNode();
  final _fatFocus = FocusNode();
  late Future<NutritionGoalsResult<NutritionGoals?>> _load;
  NutritionGoals? _existing;
  bool _populated = false;
  bool _submitted = false;
  bool _saving = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    _load = _loadGoals();
  }

  Future<NutritionGoalsResult<NutritionGoals?>> _loadGoals() =>
      widget.repository?.loadCurrent() ??
      Future.value(
        const NutritionGoalsFailure<NutritionGoals?>(
          NutritionGoalsFailureKind.unauthenticated,
        ),
      );

  void _retryLoad() {
    if (widget.repository == null) return;
    final future = _loadGoals();
    setState(() {
      _load = future;
    });
  }

  void _populate(NutritionGoals? goals) {
    if (_populated) return;
    _existing = goals;
    _calories.text = _formatTargetInput(goals?.dailyCaloriesKcal);
    _protein.text = _formatTargetInput(goals?.dailyProteinG);
    _carbs.text = _formatTargetInput(goals?.dailyCarbohydratesG);
    _fat.text = _formatTargetInput(goals?.dailyFatG);
    _populated = true;
  }

  double? _parse(TextEditingController controller) {
    final text = controller.text.trim();
    if (text.isEmpty) return null;
    final value = double.tryParse(text);
    if (value == null || !value.isFinite) throw const FormatException();
    return value;
  }

  String? _validateTargetInput(
    String? raw, {
    required String label,
    required String unit,
    required double max,
  }) {
    final trimmed = raw?.trim() ?? '';
    if (trimmed.isEmpty) return null;
    final maxText = max == _maxCaloriesKcal ? '100,000' : '10,000';
    final value = double.tryParse(trimmed);
    if (value == null || !value.isFinite) {
      return 'Enter a number greater than 0 and at most $maxText $unit.';
    }
    if (value <= 0 || value > max) {
      return '$label must be greater than 0 and at most $maxText $unit.';
    }
    return null;
  }

  void _onFieldChanged(String _) {
    if (_message != null) {
      setState(() => _message = null);
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    final repository = widget.repository;
    if (repository == null) {
      setState(
        () => _message = 'Saving goals is unavailable. Sign in and try again.',
      );
      return;
    }
    setState(() {
      _submitted = true;
      _message = null;
    });
    final fieldsValid = _formKey.currentState?.validate() ?? false;
    if (!fieldsValid) {
      setState(() {
        _message = 'Review the highlighted target values above.';
      });
      return;
    }
    final double? calories;
    final double? protein;
    final double? carbs;
    final double? fat;
    try {
      calories = _parse(_calories);
      protein = _parse(_protein);
      carbs = _parse(_carbs);
      fat = _parse(_fat);
    } on FormatException {
      setState(() {
        _message = 'Enter a valid positive number, or leave the field blank.';
      });
      return;
    }
    if (calories == null && protein == null && carbs == null && fat == null) {
      setState(() {
        _message = _existing != null
            ? 'At least one target must remain configured. Enter a goal to save.'
            : 'Set at least one valid goal and check the target values.';
      });
      return;
    }

    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      final draft = NutritionGoalsDraft(
        dailyCaloriesKcal: calories,
        dailyProteinG: protein,
        dailyCarbohydratesG: carbs,
        dailyFatG: fat,
      );
      final result = await repository.save(
        draft,
        expectedUpdatedAt: _existing?.updatedAt,
      );
      if (!mounted) return;
      if (result case NutritionGoalsSuccess<NutritionGoals>(:final value)) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Daily nutrition goals saved.')),
        );
        Navigator.of(context).pop(value);
      } else {
        final failure = result as NutritionGoalsFailure<NutritionGoals>;
        setState(() {
          _saving = false;
          _message = switch (failure.kind) {
            NutritionGoalsFailureKind.conflict =>
              'Goals changed elsewhere. Reload them before saving again.',
            NutritionGoalsFailureKind.invalidData =>
              'One or more targets are invalid or outside the allowed range.',
            NutritionGoalsFailureKind.unauthenticated ||
            NutritionGoalsFailureKind.ownershipMismatch =>
              'Your session changed. Sign in again to save goals.',
            NutritionGoalsFailureKind.permissionDenied =>
              'You do not have permission to save these goals.',
            _ => 'Goals could not be saved. Check your connection and retry.',
          };
        });
      }
    } on FormatException {
      setState(() {
        _saving = false;
        _message = 'Enter a valid positive number, or leave the field blank.';
      });
    } on ArgumentError {
      setState(() {
        _saving = false;
        _message = 'Set at least one valid goal and check the target values.';
      });
    } on Exception {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _message = 'Goals could not be saved. Check your connection and retry.';
      });
    }
  }

  @override
  void dispose() {
    _calories.dispose();
    _protein.dispose();
    _carbs.dispose();
    _fat.dispose();
    _caloriesFocus.dispose();
    _proteinFocus.dispose();
    _carbsFocus.dispose();
    _fatFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = theme.extension<AppSurfaceColors>();
    final canRetryLoad = widget.repository != null;

    return Scaffold(
      appBar: AppBar(title: const Text('Daily nutrition goals')),
      body: SafeArea(
        child: FutureBuilder<NutritionGoalsResult<NutritionGoals?>>(
          future: _load,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: AppSizes.pageContentCompact,
                  ),
                  child: const Padding(
                    padding: EdgeInsets.all(AppSpacing.lg),
                    child: AppLoadingIndicator(
                      key: Key('nutrition_goals_loading'),
                      presentation: LoadingPresentation.page,
                      message: 'Loading daily nutrition goals…',
                    ),
                  ),
                ),
              );
            }
            final result = snapshot.data;
            if (result is! NutritionGoalsSuccess<NutritionGoals?>) {
              return Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: AppSizes.pageContentCompact,
                    ),
                    child: AppCard(
                      key: const Key('nutrition_goals_status_card'),
                      color: surfaces?.raised,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                width: AppSizes.compactIconWell,
                                height: AppSizes.compactIconWell,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: colors.primaryContainer,
                                  borderRadius: BorderRadius.circular(
                                    AppRadii.control,
                                  ),
                                ),
                                child: ExcludeSemantics(
                                  child: Icon(
                                    Icons.cloud_off_outlined,
                                    color: colors.primary,
                                    size: AppIconSizes.standard,
                                  ),
                                ),
                              ),
                              const SizedBox(width: AppSpacing.md),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      canRetryLoad
                                          ? 'Saved goals could not be loaded.'
                                          : 'Daily nutrition goals are unavailable.',
                                      style: theme.textTheme.titleMedium,
                                    ),
                                    const SizedBox(height: AppSpacing.xs),
                                    Text(
                                      canRetryLoad
                                          ? 'Check your connection and try again.'
                                          : 'Sign in to load and update your daily nutrition targets.',
                                      style: theme.textTheme.bodyMedium
                                          ?.copyWith(
                                            color: colors.onSurfaceVariant,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          if (canRetryLoad) ...[
                            const SizedBox(height: AppSpacing.md),
                            Align(
                              alignment: AlignmentDirectional.centerEnd,
                              child: AppActionButton(
                                key: const Key('nutrition_goals_retry'),
                                label: 'Retry',
                                leadingIcon: Icons.refresh,
                                variant: AppButtonVariant.secondary,
                                onPressed: _retryLoad,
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
            _populate(result.value);
            return ListView(
              padding: const EdgeInsets.all(AppSpacing.md),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: AppSizes.pageContentCompact,
                    ),
                    child: Form(
                      key: _formKey,
                      autovalidateMode: _submitted
                          ? AutovalidateMode.onUserInteraction
                          : AutovalidateMode.disabled,
                      child: FocusTraversalGroup(
                        policy: OrderedTraversalPolicy(),
                        child: Column(
                          key: const Key('nutrition_goals_form_content'),
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              'Set daily calorie and macro targets. Leave any field blank to skip it, and set at least one.',
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                            if (_existing == null) ...[
                              const SizedBox(height: AppSpacing.md),
                              _InlineNotice(
                                key: const Key('nutrition_goals_unconfigured'),
                                icon: Icons.info_outline,
                                backgroundColor:
                                    surfaces?.selected ??
                                    colors.primaryContainer,
                                foregroundColor: colors.onPrimaryContainer,
                                iconColor: colors.onPrimaryContainer,
                                text: 'No targets saved yet. Enter at least one goal below.',
                              ),
                            ],
                            const SizedBox(height: AppSpacing.md),
                            AppCard(
                              key: const Key(
                                'nutrition_goals_calories_section',
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  const SectionHeader(
                                    title: 'Daily energy',
                                    subtitle: 'Up to 100,000 kcal',
                                    semanticHeader: true,
                                  ),
                                  const SizedBox(height: AppSpacing.sm),
                                  _field(
                                    fieldKey: const Key(
                                      'nutrition_goals_calories_field',
                                    ),
                                    controller: _calories,
                                    focusNode: _caloriesFocus,
                                    nextFocusNode: _proteinFocus,
                                    order: 1,
                                    label: 'Daily calories',
                                    unit: 'kcal',
                                    max: _maxCaloriesKcal,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: AppSpacing.md),
                            AppCard(
                              key: const Key('nutrition_goals_macros_section'),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  const SectionHeader(
                                    title: 'Macronutrients',
                                    subtitle: 'Up to 10,000 g each',
                                    semanticHeader: true,
                                  ),
                                  const SizedBox(height: AppSpacing.sm),
                                  _field(
                                    fieldKey: const Key(
                                      'nutrition_goals_protein_field',
                                    ),
                                    controller: _protein,
                                    focusNode: _proteinFocus,
                                    nextFocusNode: _carbsFocus,
                                    order: 2,
                                    label: 'Protein',
                                    unit: 'g',
                                    max: _maxMacroGrams,
                                  ),
                                  const SizedBox(
                                    height: AppSpacing.sm + AppSpacing.xs,
                                  ),
                                  _field(
                                    fieldKey: const Key(
                                      'nutrition_goals_carbs_field',
                                    ),
                                    controller: _carbs,
                                    focusNode: _carbsFocus,
                                    nextFocusNode: _fatFocus,
                                    order: 3,
                                    label: 'Carbohydrates',
                                    unit: 'g',
                                    max: _maxMacroGrams,
                                  ),
                                  const SizedBox(
                                    height: AppSpacing.sm + AppSpacing.xs,
                                  ),
                                  _field(
                                    fieldKey: const Key(
                                      'nutrition_goals_fat_field',
                                    ),
                                    controller: _fat,
                                    focusNode: _fatFocus,
                                    order: 4,
                                    label: 'Fat',
                                    unit: 'g',
                                    max: _maxMacroGrams,
                                    textInputAction: TextInputAction.done,
                                  ),
                                ],
                              ),
                            ),
                            if (_message != null) ...[
                              const SizedBox(height: AppSpacing.md),
                              Semantics(
                                container: true,
                                liveRegion: true,
                                child: DecoratedBox(
                                  key: const Key(
                                    'nutrition_goals_error_banner',
                                  ),
                                  decoration: BoxDecoration(
                                    color: colors.errorContainer,
                                    borderRadius: BorderRadius.circular(
                                      AppRadii.control,
                                    ),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.all(
                                      AppSpacing.md,
                                    ),
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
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
                                            _message!,
                                            style: theme.textTheme.bodyMedium
                                                ?.copyWith(
                                                  color:
                                                      colors.onErrorContainer,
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
                              key: const Key('nutrition_goals_save_button'),
                              label: _saving ? 'Saving…' : 'Save goals',
                              leadingIcon: Icons.save_outlined,
                              isLoading: _saving,
                              expand: true,
                              onPressed: _saving ? null : _save,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _field({
    required Key fieldKey,
    required TextEditingController controller,
    required FocusNode focusNode,
    FocusNode? nextFocusNode,
    required double order,
    required String label,
    required String unit,
    required double max,
    TextInputAction textInputAction = TextInputAction.next,
  }) => FocusTraversalOrder(
    order: NumericFocusOrder(order),
    child: TextFormField(
      key: fieldKey,
      controller: controller,
      focusNode: focusNode,
      enabled: !_saving,
      keyboardType: const TextInputType.numberWithOptions(
        decimal: true,
        signed: false,
      ),
      textInputAction: textInputAction,
      onChanged: _onFieldChanged,
      onFieldSubmitted: _saving
          ? null
          : (_) {
              if (nextFocusNode != null) {
                nextFocusNode.requestFocus();
              } else {
                _save();
              }
            },
      validator: (raw) =>
          _validateTargetInput(raw, label: label, unit: unit, max: max),
      decoration: InputDecoration(
        labelText: label,
        suffixText: unit,
        errorMaxLines: 4,
      ),
    ),
  );
}

class _InlineNotice extends StatelessWidget {
  const _InlineNotice({
    required this.icon,
    required this.backgroundColor,
    required this.foregroundColor,
    required this.iconColor,
    required this.text,
    super.key,
  });

  final IconData icon;
  final Color backgroundColor;
  final Color foregroundColor;
  final Color iconColor;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(AppRadii.control),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm + AppSpacing.xs,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: ExcludeSemantics(
                child: Icon(
                  icon,
                  size: AppIconSizes.standard,
                  color: iconColor,
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                text,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: foregroundColor,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _formatTargetInput(double? value) {
  if (value == null || !value.isFinite) return '';
  if (value.abs() <= 1e15 && value == value.roundToDouble()) {
    return value.toInt().toString();
  }
  final text = value.toString();
  if (!text.contains('.') || text.contains('e') || text.contains('E')) {
    return text;
  }
  return text.replaceFirst(RegExp(r'\.?0+$'), '');
}
