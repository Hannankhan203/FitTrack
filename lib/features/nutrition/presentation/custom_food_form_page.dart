import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_iconography.dart';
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
      grams = TextEditingController(text: grams);
  final String id;
  final TextEditingController label;
  final TextEditingController grams;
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
  late final _local = TextEditingController(
    text: widget.existing?.localName ?? '',
  );
  late final _description = TextEditingController(
    text: widget.existing?.description ?? '',
  );
  late final _aliases = TextEditingController(
    text: widget.existing?.aliases.join(', ') ?? '',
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
  static TextEditingController _numeric(double? value) =>
      TextEditingController(text: value == null ? '' : value.toString());
  void _removeServing(_ServingFields serving) {
    if (!_servings.remove(serving)) return;
    _pendingDisposal.add(serving);
    if (!_disposalScheduled) {
      _disposalScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _disposalScheduled = false;
        if (!mounted) return;
        _flushPendingDisposal();
      });
    }
    setState(() {});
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
      _local,
      _description,
      _aliases,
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
    if (parsed == null || !parsed.isFinite || parsed <= 0) {
      return 'Enter a weight greater than 0.';
    }
    if (parsed > 20000) return 'Enter 20,000 g or less.';
    return null;
  }

  static final RegExp _firstStrongCharPattern = RegExp(
    r'[A-Za-z\u0600-\u06FF\u0750-\u077F\u08A0-\u08FF\uFB50-\uFDFF\uFE70-\uFEFF]',
  );
  static final RegExp _rtlScriptPattern = RegExp(
    r'[\u0600-\u06FF\u0750-\u077F\u08A0-\u08FF\uFB50-\uFDFF\uFE70-\uFEFF]',
  );

  static TextDirection _textDirectionForLocalName(String text) {
    final match = _firstStrongCharPattern.firstMatch(text);
    if (match != null && _rtlScriptPattern.hasMatch(match.group(0)!)) {
      return TextDirection.rtl;
    }
    return TextDirection.ltr;
  }

  static List<String> _parseAliases(String raw) => raw
      .split(',')
      .map((value) => value.trim())
      .where((value) => value.isNotEmpty)
      .toList();

  String? _validateAliases(String? value) {
    final aliases = _parseAliases(value ?? '');
    if (aliases.length > 20) {
      return 'Enter 20 search aliases or fewer.';
    }
    if (aliases.any((alias) => alias.length > 80)) {
      return 'Each alias must be 80 characters or fewer.';
    }
    final seen = <String>{};
    for (final alias in aliases) {
      if (!seen.add(alias.toLowerCase())) {
        return 'Remove duplicate alias "$alias".';
      }
    }
    return null;
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    final repository = _repository;
    if (repository == null) {
      setState(
        () => _error =
            'Custom foods are unavailable right now. Return and try again.',
      );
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
          () => _error =
              'Complete both the serving label and its weight, or remove the row.',
        );
        return;
      }
      try {
        servings.add(
          FoodServing(
            id: row.id,
            label: label,
            weightGrams: parsedWeight,
          ),
        );
      } on Exception {
        setState(
          () => _error =
              'Serving weights must be greater than zero and no more than 20,000 g.',
        );
        return;
      }
    }
    final CustomFoodDraft draft;
    try {
      draft = CustomFoodDraft(
        name: _name.text,
        localName: _local.text.trim().isEmpty ? null : _local.text.trim(),
        category: _category,
        description: _description.text,
        caloriesKcal: _parseOptional(_calories),
        proteinG: _parseOptional(_protein),
        carbohydratesG: _parseOptional(_carbs),
        fatG: _parseOptional(_fat),
        fiberG: _parseOptional(_fiber),
        sugarG: _parseOptional(_sugar),
        saturatedFatG: _parseOptional(_saturated),
        aliases: _parseAliases(_aliases.text),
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
      return Scaffold(
        appBar: AppBar(
          title: Text(
            widget.existing == null ? 'Create custom food' : 'Edit custom food',
          ),
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: AppSizes.pageContentCompact,
            ),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Semantics(
                container: true,
                liveRegion: true,
                child: AppCard(
                  color: colors.surfaceContainerLow,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: AppSizes.compactIconWell,
                        height: AppSizes.compactIconWell,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: colors.primaryContainer,
                          borderRadius: BorderRadius.circular(AppRadii.control),
                        ),
                        child: Icon(
                          Icons.cloud_off_outlined,
                          color: colors.primary,
                          size: AppIconSizes.standard,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Column(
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
                        ),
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
      body: Form(
        key: _form,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.md,
            AppSpacing.lg,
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
            description:
                'Name, category, and search terms. Your foods remain private to your account.',
            children: [
              Text(
                '* Required',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              LayoutBuilder(
                builder: (context, constraints) {
                  final textScale = MediaQuery.textScalerOf(context).scale(1);
                  final useTwoColumns =
                      constraints.maxWidth >= AppSizes.pageContentCompact &&
                      textScale <= 1.35;
                  if (useTwoColumns) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 3, child: nameField),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(flex: 2, child: categoryField),
                      ],
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      nameField,
                      const SizedBox(height: AppSpacing.md),
                      categoryField,
                    ],
                  );
                },
              ),
              const SizedBox(height: AppSpacing.md),
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: _local,
                builder: (context, value, _) {
                  return TextField(
                    controller: _local,
                    maxLength: 120,
                    textDirection: _textDirectionForLocalName(value.text),
                    textInputAction: TextInputAction.next,
                    buildCounter: _buildOptionalCounter,
                    decoration: const InputDecoration(
                      labelText: 'Urdu/local name (optional)',
                      hintText: 'e.g. دال or Daal',
                      hintTextDirection: TextDirection.ltr,
                      helperText:
                          'Supports searching and appears on custom-food cards.',
                      helperMaxLines: 2,
                    ),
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
                textCapitalization: TextCapitalization.sentences,
                buildCounter: _buildOptionalCounter,
                decoration: const InputDecoration(
                  labelText: 'Description (optional)',
                  hintText: 'e.g. Boiled red lentils with no added oil',
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              TextFormField(
                controller: _aliases,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Search aliases (comma separated, optional)',
                  hintText: 'e.g. daal, masoor',
                  helperText:
                      'Up to 20 aliases, max 80 characters each (e.g. daal, masoor).',
                  helperMaxLines: 2,
                ),
                validator: _validateAliases,
              ),
            ],
          ),
            const SizedBox(height: AppSpacing.md),
            _formSection(
              context,
              title: 'Nutrition · per 100 g',
              description:
                  'Enter values for 100 g of this food. Required nutrients need an explicit value; use 0 only when appropriate.',
              children: [
                for (final (index, field) in <(
                  Key?,
                  TextEditingController,
                  String,
                  FormFieldValidator<String>,
                  ValueChanged<String>?,
                )>[
                  (null, _calories, 'Calories (kcal) *', _requiredNumber, null),
                  (null, _protein, 'Protein (g) *', _requiredNumber, null),
                  (
                    null,
                    _carbs,
                    'Carbohydrates (g) *',
                    _requiredNumber,
                    (_) {
                      _fiberFieldKey.currentState?.validate();
                    },
                  ),
                  (
                    null,
                    _fat,
                    'Fat (g) *',
                    _requiredNumber,
                    (_) {
                      _saturatedFieldKey.currentState?.validate();
                    },
                  ),
                  (_fiberFieldKey, _fiber, 'Fiber (g)', _validateFiber, null),
                  (null, _sugar, 'Sugar (g)', _optionalNumber, null),
                  (
                    _saturatedFieldKey,
                    _saturated,
                    'Saturated fat (g)',
                    _validateSaturatedFat,
                    null,
                  ),
                ].indexed) ...[
                  if (index > 0) const SizedBox(height: AppSpacing.md),
                  TextFormField(
                    key: field.$1,
                    controller: field.$2,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    inputFormatters: const [
                      SingleDecimalTextInputFormatter(),
                    ],
                    decoration: InputDecoration(labelText: field.$3),
                    validator: field.$4,
                    onChanged: field.$5,
                  ),
                ],
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            _formSection(
              context,
              title: 'Optional servings',
              description:
                  'Define common portions; users can always enter grams.',
              children: [
                for (final serving in _servings)
                  Padding(
                    key: ValueKey('serving_row_${serving.id}'),
                    padding: const EdgeInsets.only(top: AppSpacing.sm),
                    child: Column(
                      children: [
                        TextFormField(
                          controller: serving.label,
                          maxLength: 80,
                          decoration: const InputDecoration(
                            labelText: 'Serving name',
                          ),
                          validator: (value) =>
                              _validateServingLabel(serving, value),
                        ),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: serving.grams,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                inputFormatters: const [
                                  SingleDecimalTextInputFormatter(),
                                ],
                                decoration: const InputDecoration(
                                  labelText: 'Weight (g)',
                                ),
                                validator: (value) =>
                                    _validateServingWeight(serving, value),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Remove serving',
                              onPressed: () => _removeServing(serving),
                              icon: const Icon(Icons.delete_outline),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    onPressed: () => setState(
                      () => _servings.add(
                        _ServingFields(id: _nextServingId()),
                      ),
                    ),
                    icon: const Icon(Icons.add),
                    label: const Text('Add serving'),
                  ),
                ),
              ],
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    _error!,
                    style: TextStyle(color: Theme.of(context).colorScheme.error),
                  ),
                ),
              ),
            const SizedBox(height: AppSpacing.md),
            FilledButton(
              onPressed: _saving ? null : _save,
              child: _saving
                  ? Semantics(
                      container: true,
                      liveRegion: true,
                      label: 'Saving food',
                      child: const SizedBox.square(
                        dimension: AppIconSizes.standard,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : Text(widget.existing == null ? 'Save food' : 'Save changes'),
            ),
                  ],
                ),
              ),
            ),
          ],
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
