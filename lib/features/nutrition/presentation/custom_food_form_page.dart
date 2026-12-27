import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../core/theme/app_surface_colors.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/section_header.dart';
import '../domain/custom_food_repository.dart';
import '../domain/food_category.dart';
import '../domain/food_item.dart';
import '../domain/food_serving.dart';
import '../domain/food_validation_exception.dart';
import 'food_repository_scope.dart';

class CustomFoodFormPage extends StatefulWidget {
  const CustomFoodFormPage({
    super.key,
    this.repository,
    this.existing,
    this.onSaved,
  });
  final CustomFoodRepository? repository;
  final FoodItem? existing;
  final ValueChanged<FoodItem>? onSaved;
  @override
  State<CustomFoodFormPage> createState() => _CustomFoodFormPageState();
}

/// Restricts numeric text input to non-negative decimal numbers with at most
/// one decimal separator.
class SingleDecimalTextInputFormatter extends TextInputFormatter {
  const SingleDecimalTextInputFormatter();

  static final RegExp _pattern = RegExp(r'^\d*\.?\d*$');

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (newValue.text.isEmpty || _pattern.hasMatch(newValue.text)) {
      return newValue;
    }
    return oldValue;
  }
}

class _ServingFields {
  _ServingFields({required this.id, String label = '', String grams = ''})
    : label = TextEditingController(text: label),
      grams = TextEditingController(text: grams),
      labelFieldKey = GlobalKey<FormFieldState<String>>(),
      gramsFieldKey = GlobalKey<FormFieldState<String>>();
  final String id;
  final TextEditingController label;
  final TextEditingController grams;
  final GlobalKey<FormFieldState<String>> labelFieldKey;
  final GlobalKey<FormFieldState<String>> gramsFieldKey;
  void dispose() {
    label.dispose();
    grams.dispose();
  }
}

class _CustomFoodFormPageState extends State<CustomFoodFormPage> {
  static const double _maxNutrientValue = 9999999.999;

  final _form = GlobalKey<FormState>();
  final _fiberFieldKey = GlobalKey<FormFieldState<String>>();
  final _saturatedFieldKey = GlobalKey<FormFieldState<String>>();
  late final _name = TextEditingController(
    text: widget.existing?.englishName ?? '',
  );
  late final _description = TextEditingController(
    text: widget.existing?.description ?? '',
  );
  late final _calories = _numeric(widget.existing?.nutrition?.caloriesKcal);
  late final _protein = _numeric(widget.existing?.nutrition?.proteinG);
  late final _carbs = _numeric(widget.existing?.nutrition?.carbohydratesG);
  late final _fat = _numeric(widget.existing?.nutrition?.fatG);
  late final _fiber = _numeric(widget.existing?.nutrition?.fiberG);
  late final _sugar = _numeric(widget.existing?.nutrition?.sugarG);
  late final _saturated = _numeric(widget.existing?.nutrition?.saturatedFatG);
  late FoodCategory _category =
      widget.existing?.category ?? FoodCategory.ingredients;
  late final List<_ServingFields> _servings = [
    for (final serving in widget.existing?.servings ?? const <FoodServing>[])
      _ServingFields(
        id: serving.id,
        label: serving.label,
        grams: _numeric(serving.weightGrams).text,
      ),
  ];
  final List<_ServingFields> _pendingDisposal = [];
  bool _disposalScheduled = false;
  bool _saving = false;
  bool _showValidationError = false;
  String? _error;

  CustomFoodRepository? get _repository {
    if (widget.repository != null) return widget.repository;
    final scope = context
        .dependOnInheritedWidgetOfExactType<FoodRepositoryScope>();
    return switch (scope?.repository) {
      final CustomFoodRepository custom => custom,
      _ => null,
    };
  }

  String _nextServingId() {
    final used = _servings.map((row) => row.id).toSet();
    var number = 1;
    while (used.contains('serving-$number')) {
      number++;
    }
    return 'serving-$number';
  }

  static String _formatNumeric(double? value) {
    if (value == null || !value.isFinite) return '';
    if (value == 0) return '0';
    if (value == value.roundToDouble() && value.abs() < 1e15) {
      return value.toStringAsFixed(0);
    }
    return value.toString();
  }

  static TextEditingController _numeric(double? value) =>
      TextEditingController(text: _formatNumeric(value));
  void _removeServing(_ServingFields serving) {
    if (!_servings.remove(serving)) return;
    _pendingDisposal.add(serving);
    if (!_disposalScheduled) {
      _disposalScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _disposalScheduled = false;
        if (!mounted) return;
        _flushPendingDisposal();
        if (_showValidationError && _form.currentState?.validate() == true) {
          setState(() => _showValidationError = false);
        }
      });
    } else if (_showValidationError) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_showValidationError) return;
        if (_form.currentState?.validate() == true) {
          setState(() => _showValidationError = false);
        }
      });
    }
    setState(() {});
  }

  void _handleFormChanged() {
    if (!_showValidationError) return;
    if (_form.currentState?.validate() == true) {
      setState(() => _showValidationError = false);
    }
  }

  void _flushPendingDisposal() {
    if (_pendingDisposal.isEmpty) return;
    final toDispose = List<_ServingFields>.of(_pendingDisposal);
    _pendingDisposal.clear();
    for (final serving in toDispose) {
      serving.dispose();
    }
  }

  @override
  void dispose() {
    for (final controller in [
      _name,
      _description,
      _calories,
      _protein,
      _carbs,
      _fat,
      _fiber,
      _sugar,
      _saturated,
    ]) {
      controller.dispose();
    }
    _flushPendingDisposal();
    for (final serving in _servings) {
      serving.dispose();
    }
    super.dispose();
  }

  String? _validateNutrientValue(String? value, {required bool required}) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) {
      return required ? 'Enter a value, including 0 if intended.' : null;
    }
    final parsed = double.tryParse(trimmed);
    if (parsed == null || parsed.isNaN || parsed < 0) {
      return 'Enter a valid number of 0 or more.';
    }
    if (!parsed.isFinite || parsed > _maxNutrientValue) {
      return 'Enter 9,999,999.999 or less.';
    }
    return null;
  }

  String? _requiredNumber(String? value) =>
      _validateNutrientValue(value, required: true);

  String? _optionalNumber(String? value) =>
      _validateNutrientValue(value, required: false);

  double? _parseOptional(TextEditingController controller) =>
      controller.text.trim().isEmpty
      ? null
      : double.tryParse(controller.text.trim());

  String? _validateFiber(String? value) {
    final base = _optionalNumber(value);
    if (base != null) return base;
    if (value == null || value.trim().isEmpty) return null;
    final fiber = double.tryParse(value.trim());
    final carbs = _parseOptional(_carbs);
    if (fiber != null && carbs != null && carbs.isFinite && fiber > carbs) {
      return 'Fiber cannot exceed carbohydrates.';
    }
    return null;
  }

  String? _validateSaturatedFat(String? value) {
    final base = _optionalNumber(value);
    if (base != null) return base;
    if (value == null || value.trim().isEmpty) return null;
    final saturated = double.tryParse(value.trim());
    final fat = _parseOptional(_fat);
    if (saturated != null && fat != null && fat.isFinite && saturated > fat) {
      return 'Saturated fat cannot exceed total fat.';
    }
    return null;
  }

  String? _validateServingLabel(_ServingFields row, String? value) {
    final label = (value ?? '').trim();
    final grams = row.grams.text.trim();
    if (label.isEmpty && grams.isEmpty) return null;
    if (label.isEmpty) return 'Enter a serving name.';
    if (label.length > 80) return 'Use 80 characters or fewer.';
    return null;
  }

  String? _validateServingWeight(_ServingFields row, String? value) {
    final label = row.label.text.trim();
    final grams = (value ?? '').trim();
    if (label.isEmpty && grams.isEmpty) return null;
    if (grams.isEmpty) return 'Enter a weight in grams.';
    final parsed = double.tryParse(grams);
    if (parsed == null || parsed.isNaN) {
      return 'Enter a valid weight greater than 0.';
    }
    if (!parsed.isFinite || parsed > 20000) {
      return 'Enter 20,000 g or less.';
    }
    if (parsed <= 0) {
      return 'Enter a weight greater than 0.';
    }
    return null;
  }

  Future<void> _save() async {
    if (_saving) return;
    if (_form.currentState?.validate() != true) {
      setState(() {
        _showValidationError = true;
        _error = null;
      });
      return;
    }
    final repository = _repository;
    if (repository == null) {
      setState(() {
        _showValidationError = false;
        _error =
            'Custom foods are unavailable right now. Return and try again.';
      });
      return;
    }
    final servings = <FoodServing>[];
    for (final row in _servings) {
      final label = row.label.text.trim();
      final grams = row.grams.text.trim();
      if (label.isEmpty && grams.isEmpty) continue;
      final parsedWeight = double.tryParse(grams);
      if (label.isEmpty || parsedWeight == null) {
        setState(
          () => _error = 'Complete both the serving label and its weight, or remove the row.',
        );
        return;
      }
      try {
        servings.add(
          FoodServing(id: row.id, label: label, weightGrams: parsedWeight),
        );
      } on Exception {
        setState(
          () => _error = 'Serving weights must be greater than zero and no more than 20,000 g.',
        );
        return;
      }
    }
    final CustomFoodDraft draft;
    final existingLocalName = widget.existing?.localName?.trim();
    try {
      draft = CustomFoodDraft(
        name: _name.text,
        localName: existingLocalName == null || existingLocalName.isEmpty
            ? null
            : existingLocalName,
        category: _category,
        description: _description.text,
        caloriesKcal: _parseOptional(_calories),
        proteinG: _parseOptional(_protein),
        carbohydratesG: _parseOptional(_carbs),
        fatG: _parseOptional(_fat),
        fiberG: _parseOptional(_fiber),
        sugarG: _parseOptional(_sugar),
        saturatedFatG: _parseOptional(_saturated),
        aliases: widget.existing?.aliases ?? const [],
        servings: servings,
      );
    } on FoodValidationException {
      setState(
        () => _error = _failureMessage(CustomFoodFailureKind.invalidData),
      );
      return;
    }
    setState(() {
      _saving = true;
      _showValidationError = false;
      _error = null;
    });
    var succeeded = false;
    try {
      final result = widget.existing == null
          ? await repository.createCustom(draft)
          : await repository.updateCustom(
              widget.existing!,
              draft,
              expectedUpdatedAt: widget.existing!.updatedAt,
            );
      if (!mounted) return;
      switch (result) {
        case CustomFoodSuccess<FoodItem>(:final value):
          succeeded = true;
          widget.onSaved?.call(value);
          Navigator.of(context).pop(value);
        case CustomFoodFailure<FoodItem>(:final kind):
          setState(() => _error = _failureMessage(kind));
      }
    } on Object {
      if (mounted) {
        setState(
          () => _error = _failureMessage(CustomFoodFailureKind.unexpected),
        );
      }
    } finally {
      if (mounted && !succeeded) {
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final repository = _repository;
    if (repository == null) {
      final theme = Theme.of(context);
      final colors = theme.colorScheme;
      final surfaces = theme.extension<AppSurfaceColors>();
      return Scaffold(
        appBar: AppBar(
          title: Text(
            widget.existing == null ? 'Create custom food' : 'Edit custom food',
          ),
        ),
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final horizontalPadding = constraints.maxWidth < 600
                  ? AppSpacing.md
                  : AppSpacing.lg;
              final textScale = MediaQuery.textScalerOf(context).scale(1);
              final useVerticalLayout =
                  constraints.maxWidth < 420 || textScale > 1.5;

              final icon = Container(
                width: AppSizes.compactIconWell,
                height: AppSizes.compactIconWell,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: colors.primaryContainer,
                  borderRadius: BorderRadius.circular(AppRadii.control),
                ),
                child: ExcludeSemantics(
                  child: Icon(
                    Icons.cloud_off_outlined,
                    color: colors.primary,
                    size: AppIconSizes.standard,
                  ),
                ),
              );
              final copy = Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Custom foods are unavailable',
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'Sign in or open this form from your Nutrition library to manage custom foods.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              );

              return SingleChildScrollView(
                padding: EdgeInsets.symmetric(
                  horizontal: horizontalPadding,
                  vertical: AppSpacing.lg,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: AppSizes.pageContentCompact,
                    ),
                    child: Semantics(
                      container: true,
                      liveRegion: true,
                      child: AppCard(
                        color: surfaces?.raised ?? colors.surfaceContainerLow,
                        child: useVerticalLayout
                            ? Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  icon,
                                  const SizedBox(height: AppSpacing.md),
                                  copy,
                                ],
                              )
                            : Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  icon,
                                  const SizedBox(width: AppSpacing.md),
                                  Expanded(child: copy),
                                ],
                              ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      );
    }
    final nameField = TextFormField(
      controller: _name,
      maxLength: 120,
      textInputAction: TextInputAction.next,
      textCapitalization: TextCapitalization.sentences,
      buildCounter: _buildOptionalCounter,
      decoration: const InputDecoration(
        labelText: 'Food name *',
        hintText: 'e.g. Homemade dal',
      ),
      validator: (v) =>
          v == null || v.trim().isEmpty ? 'Enter a food name.' : null,
    );
    final categoryField = DropdownButtonFormField<FoodCategory>(
      initialValue: _category,
      isExpanded: true,
      decoration: const InputDecoration(
        labelText: 'Category *',
        helperText: 'Organizes and labels this food.',
        helperMaxLines: 2,
      ),
      items: [
        for (final item in FoodCategory.values)
          DropdownMenuItem(
            value: item,
            child: Text(
              item.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      selectedItemBuilder: (context) => [
        for (final item in FoodCategory.values)
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              item.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: (v) => v == null ? null : setState(() => _category = v),
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.existing == null ? 'Create custom food' : 'Edit custom food',
        ),
      ),
      body: SafeArea(
        child: Form(
          key: _form,
          autovalidateMode: AutovalidateMode.onUserInteraction,
          onChanged: _handleFormChanged,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final horizontalPadding = constraints.maxWidth < 600
                  ? AppSpacing.md
                  : AppSpacing.lg;
              return ListView(
                padding: EdgeInsets.fromLTRB(
                  horizontalPadding,
                  AppSpacing.md,
                  horizontalPadding,
                  AppSpacing.xl,
                ),
                children: [
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: AppSizes.pageContentReading,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _formSection(
                            context,
                            title: 'Food details',
                            description: 'Name, category, and description. Your foods remain private to your account.',
                            children: [
                              Text(
                                '* Required',
                                style: Theme.of(context).textTheme.labelSmall
                                    ?.copyWith(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant,
                                    ),
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              LayoutBuilder(
                                builder: (context, constraints) {
                                  final textScale = MediaQuery.textScalerOf(
                                    context,
                                  ).scale(1);
                                  final useTwoColumns =
                                      constraints.maxWidth >=
                                          AppSizes.pageContentCompact &&
                                      textScale <= 1.35;
                                  if (useTwoColumns) {
                                    return Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Expanded(flex: 3, child: nameField),
                                        const SizedBox(width: AppSpacing.md),
                                        Expanded(flex: 2, child: categoryField),
                                      ],
                                    );
                                  }
                                  return Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      nameField,
                                      const SizedBox(height: AppSpacing.md),
                                      categoryField,
                                    ],
                                  );
                                },
                              ),
                              const SizedBox(height: AppSpacing.md),
                              TextFormField(
                                controller: _description,
                                maxLength: 600,
                                minLines: 2,
                                maxLines: 4,
                                textInputAction: TextInputAction.newline,
                                textCapitalization:
                                    TextCapitalization.sentences,
                                buildCounter: _buildOptionalCounter,
                                decoration: const InputDecoration(
                                  labelText: 'Description (optional)',
                                  hintText: 'e.g. Boiled red lentils with no added oil',
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: AppSpacing.md),
                          _formSection(
                            context,
                            title: 'Nutrition · per 100 g',
                            description: 'Enter values for 100 g of this food. Required nutrients need an explicit value; use 0 only when appropriate.',
                            children: [
                              LayoutBuilder(
                                builder: (context, constraints) {
                                  final theme = Theme.of(context);
                                  final textScale = MediaQuery.textScalerOf(
                                    context,
                                  ).scale(1);
                                  final useTwoColumns =
                                      constraints.maxWidth >=
                                          AppSizes.pageContentCompact &&
                                      textScale <= 1.35;
                                  final headingStyle = theme
                                      .textTheme
                                      .labelMedium
                                      ?.copyWith(
                                        color:
                                            theme.colorScheme.onSurfaceVariant,
                                        fontWeight: FontWeight.w600,
                                      );

                                  Widget nutrientField({
                                    Key? fieldKey,
                                    required TextEditingController controller,
                                    required String label,
                                    required String hint,
                                    required FormFieldValidator<String>
                                    validator,
                                    TextInputAction textInputAction =
                                        TextInputAction.next,
                                    String? helperText,
                                    ValueChanged<String>? onChanged,
                                  }) => TextFormField(
                                    key: fieldKey,
                                    controller: controller,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                          decimal: true,
                                        ),
                                    textInputAction: textInputAction,
                                    inputFormatters: const [
                                      SingleDecimalTextInputFormatter(),
                                    ],
                                    decoration: InputDecoration(
                                      labelText: label,
                                      hintText: hint,
                                      helperText: helperText,
                                      helperMaxLines: helperText == null
                                          ? null
                                          : 2,
                                    ),
                                    validator: validator,
                                    onChanged: onChanged,
                                  );

                                  Widget buildGroup(List<Widget> fields) {
                                    if (!useTwoColumns) {
                                      return Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          for (final (index, field)
                                              in fields.indexed) ...[
                                            if (index > 0)
                                              const SizedBox(
                                                height: AppSpacing.md,
                                              ),
                                            field,
                                          ],
                                        ],
                                      );
                                    }
                                    return Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        for (
                                          var i = 0;
                                          i < fields.length;
                                          i += 2
                                        ) ...[
                                          if (i > 0)
                                            const SizedBox(
                                              height: AppSpacing.md,
                                            ),
                                          Row(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Expanded(child: fields[i]),
                                              const SizedBox(
                                                width: AppSpacing.md,
                                              ),
                                              Expanded(
                                                child: i + 1 < fields.length
                                                    ? fields[i + 1]
                                                    : const SizedBox.shrink(),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ],
                                    );
                                  }

                                  final coreFields = <Widget>[
                                    nutrientField(
                                      controller: _calories,
                                      label: 'Calories (kcal) *',
                                      hint: 'e.g. 120',
                                      validator: _requiredNumber,
                                    ),
                                    nutrientField(
                                      controller: _protein,
                                      label: 'Protein (g) *',
                                      hint: 'e.g. 8',
                                      validator: _requiredNumber,
                                    ),
                                    nutrientField(
                                      controller: _carbs,
                                      label: 'Carbohydrates (g) *',
                                      hint: 'e.g. 15',
                                      validator: _requiredNumber,
                                      onChanged: (_) {
                                        _fiberFieldKey.currentState?.validate();
                                      },
                                    ),
                                    nutrientField(
                                      controller: _fat,
                                      label: 'Fat (g) *',
                                      hint: 'e.g. 4',
                                      validator: _requiredNumber,
                                      onChanged: (_) {
                                        _saturatedFieldKey.currentState
                                            ?.validate();
                                      },
                                    ),
                                  ];

                                  final optionalFields = <Widget>[
                                    nutrientField(
                                      fieldKey: _fiberFieldKey,
                                      controller: _fiber,
                                      label: 'Fiber (g)',
                                      hint: 'e.g. 2',
                                      helperText:
                                          'Cannot exceed carbohydrates.',
                                      validator: _validateFiber,
                                    ),
                                    nutrientField(
                                      controller: _sugar,
                                      label: 'Sugar (g)',
                                      hint: 'e.g. 1',
                                      validator: _optionalNumber,
                                    ),
                                    nutrientField(
                                      fieldKey: _saturatedFieldKey,
                                      controller: _saturated,
                                      label: 'Saturated fat (g)',
                                      hint: 'e.g. 1',
                                      helperText: 'Cannot exceed total fat.',
                                      textInputAction: _servings.isEmpty
                                          ? TextInputAction.done
                                          : TextInputAction.next,
                                      validator: _validateSaturatedFat,
                                    ),
                                  ];

                                  return Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Core nutrients · * Required',
                                        style: headingStyle,
                                      ),
                                      const SizedBox(height: AppSpacing.sm),
                                      buildGroup(coreFields),
                                      const SizedBox(height: AppSpacing.lg),
                                      Text(
                                        'Optional nutrients',
                                        style: headingStyle,
                                      ),
                                      const SizedBox(height: AppSpacing.sm),
                                      buildGroup(optionalFields),
                                    ],
                                  );
                                },
                              ),
                            ],
                          ),
                          const SizedBox(height: AppSpacing.md),
                          _formSection(
                            context,
                            title: 'Optional servings',
                            description: 'Add portions like 1 bowl or 1 scoop. You can always log in grams.',
                            children: [
                              if (_servings.isNotEmpty)
                                LayoutBuilder(
                                  builder: (context, constraints) {
                                    final textScale = MediaQuery.textScalerOf(
                                      context,
                                    ).scale(1);
                                    final useTwoColumns =
                                        constraints.maxWidth >=
                                            AppSizes.pageContentCompact &&
                                        textScale <= 1.35;
                                    return Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        for (final (index, serving)
                                            in _servings.indexed) ...[
                                          if (index > 0)
                                            const Divider(
                                              height: AppSpacing.lg,
                                            ),
                                          Builder(
                                            builder: (context) {
                                              final labelField = TextFormField(
                                                key: serving.labelFieldKey,
                                                controller: serving.label,
                                                maxLength: 80,
                                                textInputAction:
                                                    TextInputAction.next,
                                                textCapitalization:
                                                    TextCapitalization
                                                        .sentences,
                                                buildCounter:
                                                    _buildOptionalCounter,
                                                decoration:
                                                    const InputDecoration(
                                                      labelText: 'Serving name',
                                                      hintText: 'e.g. 1 bowl',
                                                    ),
                                                validator: (value) =>
                                                    _validateServingLabel(
                                                      serving,
                                                      value,
                                                    ),
                                                onChanged: (_) {
                                                  serving
                                                      .gramsFieldKey
                                                      .currentState
                                                      ?.validate();
                                                },
                                              );
                                              final gramsField = TextFormField(
                                                key: serving.gramsFieldKey,
                                                controller: serving.grams,
                                                keyboardType:
                                                    const TextInputType.numberWithOptions(
                                                      decimal: true,
                                                    ),
                                                textInputAction:
                                                    index < _servings.length - 1
                                                    ? TextInputAction.next
                                                    : TextInputAction.done,
                                                inputFormatters: const [
                                                  SingleDecimalTextInputFormatter(),
                                                ],
                                                decoration:
                                                    const InputDecoration(
                                                      labelText: 'Weight (g)',
                                                      hintText: 'e.g. 50',
                                                    ),
                                                validator: (value) =>
                                                    _validateServingWeight(
                                                      serving,
                                                      value,
                                                    ),
                                                onChanged: (_) {
                                                  serving
                                                      .labelFieldKey
                                                      .currentState
                                                      ?.validate();
                                                },
                                              );
                                              final removeButton = IconButton(
                                                tooltip:
                                                    'Remove serving ${index + 1}',
                                                onPressed: () =>
                                                    _removeServing(serving),
                                                icon: Icon(
                                                  Icons.delete_outline,
                                                  size: AppIconSizes.standard,
                                                  color: Theme.of(context)
                                                      .colorScheme
                                                      .error,
                                                ),
                                              );
                                              if (useTwoColumns) {
                                                return Row(
                                                  key: ValueKey(
                                                    'serving_row_${serving.id}',
                                                  ),
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    Expanded(
                                                      flex: 3,
                                                      child: labelField,
                                                    ),
                                                    const SizedBox(
                                                      width: AppSpacing.md,
                                                    ),
                                                    Expanded(
                                                      flex: 2,
                                                      child: gramsField,
                                                    ),
                                                    const SizedBox(
                                                      width: AppSpacing.sm,
                                                    ),
                                                    removeButton,
                                                  ],
                                                );
                                              }
                                              return Column(
                                                key: ValueKey(
                                                  'serving_row_${serving.id}',
                                                ),
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.stretch,
                                                children: [
                                                  labelField,
                                                  const SizedBox(
                                                    height: AppSpacing.md,
                                                  ),
                                                  Row(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                      Expanded(
                                                        child: gramsField,
                                                      ),
                                                      const SizedBox(
                                                        width: AppSpacing.sm,
                                                      ),
                                                      removeButton,
                                                    ],
                                                  ),
                                                ],
                                              );
                                            },
                                          ),
                                        ],
                                      ],
                                    );
                                  },
                                ),
                              if (_servings.isNotEmpty)
                                const SizedBox(height: AppSpacing.md),
                              Align(
                                alignment: AlignmentDirectional.centerStart,
                                child: TextButton.icon(
                                  style: TextButton.styleFrom(
                                    minimumSize: const Size(
                                      AppSizes.minimumTapTarget,
                                      AppSizes.minimumTapTarget,
                                    ),
                                    tapTargetSize: MaterialTapTargetSize.padded,
                                  ),
                                  onPressed: () => setState(
                                    () => _servings.add(
                                      _ServingFields(id: _nextServingId()),
                                    ),
                                  ),
                                  icon: const ExcludeSemantics(
                                    child: Icon(
                                      Icons.add,
                                      size: AppIconSizes.standard,
                                    ),
                                  ),
                                  label: const Text('Add serving'),
                                ),
                              ),
                            ],
                          ),
                          if (_error != null) ...[
                            const SizedBox(height: AppSpacing.md),
                            Semantics(
                              container: true,
                              liveRegion: true,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .errorContainer,
                                  borderRadius: BorderRadius.circular(
                                    AppRadii.control,
                                  ),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.all(AppSpacing.md),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      ExcludeSemantics(
                                        child: Icon(
                                          Icons.error_outline,
                                          size: AppIconSizes.standard,
                                          color: Theme.of(context)
                                              .colorScheme
                                              .onErrorContainer,
                                        ),
                                      ),
                                      const SizedBox(width: AppSpacing.sm),
                                      Expanded(
                                        child: Text(
                                          _error!,
                                          style: Theme.of(context)
                                              .textTheme
                                              .bodyMedium
                                              ?.copyWith(
                                                color: Theme.of(context)
                                                    .colorScheme
                                                    .onErrorContainer,
                                              ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                          if (_error == null && _showValidationError)
                            Padding(
                              padding: const EdgeInsets.only(
                                top: AppSpacing.md,
                              ),
                              child: Semantics(
                                container: true,
                                liveRegion: true,
                                child: Text(
                                  'Review the highlighted fields above.',
                                  style: Theme.of(context).textTheme.bodyMedium
                                      ?.copyWith(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .error,
                                      ),
                                ),
                              ),
                            ),
                          const SizedBox(height: AppSpacing.lg),
                          FilledButton(
                            style: FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(
                                AppSizes.buttonHeight,
                              ),
                            ),
                            onPressed: _saving ? null : _save,
                            child: _saving
                                ? Semantics(
                                    container: true,
                                    liveRegion: true,
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        SizedBox.square(
                                          dimension: AppIconSizes.small,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: Theme.of(context)
                                                .colorScheme
                                                .onSurfaceVariant,
                                          ),
                                        ),
                                        const SizedBox(width: AppSpacing.sm),
                                        const Flexible(
                                          child: Text(
                                            'Saving…',
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ],
                                    ),
                                  )
                                : Text(
                                    widget.existing == null
                                        ? 'Save food'
                                        : 'Save changes',
                                  ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

Widget? _buildOptionalCounter(
  BuildContext context, {
  required int currentLength,
  required bool isFocused,
  required int? maxLength,
}) {
  if (maxLength == null) return null;
  final approachingLimit = currentLength >= (maxLength * 0.8).ceil();
  if (!isFocused && !approachingLimit) return null;
  final theme = Theme.of(context);
  final colors = theme.colorScheme;
  return Semantics(
    liveRegion: approachingLimit,
    label: '$currentLength of $maxLength characters',
    child: ExcludeSemantics(
      child: Text(
        '$currentLength/$maxLength',
        style: theme.textTheme.bodySmall?.copyWith(
          color: currentLength >= maxLength
              ? colors.error
              : approachingLimit
              ? colors.onSurface
              : colors.onSurfaceVariant,
        ),
      ),
    ),
  );
}

Widget _formSection(
  BuildContext context, {
  required String title,
  required String description,
  required List<Widget> children,
}) => AppCard(
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SectionHeader(title: title, subtitle: description),
      const SizedBox(height: AppSpacing.md),
      ...children,
    ],
  ),
);

String _failureMessage(CustomFoodFailureKind kind) => switch (kind) {
  CustomFoodFailureKind.conflict =>
    'This food changed elsewhere. Reload it before saving again.',
  CustomFoodFailureKind.notFound => 'This custom food no longer exists.',
  CustomFoodFailureKind.permissionDenied ||
  CustomFoodFailureKind.ownershipMismatch =>
    'You do not have access to this custom food.',
  CustomFoodFailureKind.unauthenticated => 'Sign in to manage custom foods.',
  CustomFoodFailureKind.invalidData =>
    'Some food information is invalid. Review the fields and try again.',
  CustomFoodFailureKind.unavailable || CustomFoodFailureKind.unexpected =>
    'Food could not be saved. Your entries are still here; try again.',
};
