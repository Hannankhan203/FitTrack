import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../domain/custom_food_repository.dart';
import '../domain/food_category.dart';
import '../domain/food_item.dart';
import '../domain/food_serving.dart';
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

class _ServingFields {
  _ServingFields({String label = '', String grams = ''})
    : label = TextEditingController(text: label),
      grams = TextEditingController(text: grams);
  final TextEditingController label;
  final TextEditingController grams;
  void dispose() {
    label.dispose();
    grams.dispose();
  }
}

class _CustomFoodFormPageState extends State<CustomFoodFormPage> {
  final _form = GlobalKey<FormState>();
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
        label: serving.label,
        grams: _numeric(serving.weightGrams).text,
      ),
  ];
  bool _saving = false;
  String? _error;

  CustomFoodRepository get _repository =>
      widget.repository ??
      FoodRepositoryScope.of(context) as CustomFoodRepository;
  static TextEditingController _numeric(double? value) =>
      TextEditingController(text: value == null ? '' : value.toString());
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
    for (final serving in _servings) {
      serving.dispose();
    }
    super.dispose();
  }

  String? _requiredNumber(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Enter a value, including 0 if intended.';
    }
    final parsed = double.tryParse(value);
    return parsed == null || !parsed.isFinite || parsed < 0
        ? 'Enter a finite number of 0 or more.'
        : null;
  }

  String? _optionalNumber(String? value) {
    if (value == null || value.trim().isEmpty) return null;
    final parsed = double.tryParse(value);
    return parsed == null || !parsed.isFinite || parsed < 0
        ? 'Enter a finite number of 0 or more.'
        : null;
  }

  double? _parseOptional(TextEditingController controller) =>
      controller.text.trim().isEmpty
      ? null
      : double.parse(controller.text.trim());

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    final servings = <FoodServing>[];
    for (var index = 0; index < _servings.length; index++) {
      final row = _servings[index];
      final label = row.label.text.trim();
      final grams = row.grams.text.trim();
      if (label.isEmpty && grams.isEmpty) continue;
      if (label.isEmpty || double.tryParse(grams) == null) {
        setState(
          () => _error = 'Complete both the serving label and its weight, or remove the row.',
        );
        return;
      }
      try {
        servings.add(
          FoodServing(
            id: 'serving-${index + 1}',
            label: label,
            weightGrams: double.parse(grams),
          ),
        );
      } on Exception {
        setState(
          () => _error = 'Serving weights must be greater than zero and no more than 20,000 g.',
        );
        return;
      }
    }
    final draft = CustomFoodDraft(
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
      aliases: _aliases.text
          .split(',')
          .map((value) => value.trim())
          .where((value) => value.isNotEmpty)
          .toList(),
      servings: servings,
    );
    setState(() {
      _saving = true;
      _error = null;
    });
    final result = widget.existing == null
        ? await _repository.createCustom(draft)
        : await _repository.updateCustom(
            widget.existing!,
            draft,
            expectedUpdatedAt: widget.existing!.updatedAt,
          );
    if (!mounted) return;
    setState(() => _saving = false);
    switch (result) {
      case CustomFoodSuccess<FoodItem>(:final value):
        widget.onSaved?.call(value);
        Navigator.of(context).pop(value);
      case CustomFoodFailure<FoodItem>(:final kind):
        setState(() => _error = _failureMessage(kind));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.existing == null ? 'Create food' : 'Edit custom food'),
    ),
    body: Form(
      key: _form,
      autovalidateMode: AutovalidateMode.onUserInteraction,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _formSection(
            context,
            title: 'Food details',
            description: 'Your foods remain private to your account.',
            children: [
              TextFormField(
                controller: _name,
                maxLength: 120,
                decoration: const InputDecoration(labelText: 'Food name *'),
                validator: (v) =>
                    v == null || v.trim().isEmpty ? 'Enter a food name.' : null,
              ),
              TextFormField(
                controller: _local,
                maxLength: 120,
                decoration: const InputDecoration(
                  labelText: 'Urdu/local name (optional)',
                ),
              ),
              DropdownButtonFormField<FoodCategory>(
                initialValue: _category,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Category'),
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
                onChanged: (v) =>
                    v == null ? null : setState(() => _category = v),
              ),
              TextFormField(
                controller: _description,
                maxLength: 600,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Description (optional)',
                ),
              ),
              TextFormField(
                controller: _aliases,
                decoration: const InputDecoration(
                  labelText: 'Search aliases (comma separated)',
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _formSection(
            context,
            title: 'Nutrition · per 100 g',
            description: 'Enter values for 100 g of this food. Required nutrients need an explicit value; use 0 only when appropriate.',
            children: [
              for (final field in [
                (_calories, 'Calories (kcal) *'),
                (_protein, 'Protein (g) *'),
                (_carbs, 'Carbohydrates (g) *'),
                (_fat, 'Fat (g) *'),
                (_fiber, 'Fiber (g)'),
                (_sugar, 'Sugar (g)'),
                (_saturated, 'Saturated fat (g)'),
              ])
                TextFormField(
                  controller: field.$1,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                  ],
                  decoration: InputDecoration(labelText: field.$2),
                  validator: field.$2.endsWith('*')
                      ? _requiredNumber
                      : _optionalNumber,
                ),
            ],
          ),
          const SizedBox(height: 16),
          _formSection(
            context,
            title: 'Optional servings',
            description:
                'Define common portions; users can always enter grams.',
            children: [
              for (var i = 0; i < _servings.length; i++)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Column(
                    children: [
                      TextField(
                        controller: _servings[i].label,
                        decoration: const InputDecoration(
                          labelText: 'Serving name',
                        ),
                      ),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _servings[i].grams,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              inputFormatters: [
                                FilteringTextInputFormatter.allow(
                                  RegExp(r'[0-9.]'),
                                ),
                              ],
                              decoration: const InputDecoration(
                                labelText: 'Weight (g)',
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Remove serving',
                            onPressed: () =>
                                setState(() => _servings.removeAt(i).dispose()),
                            icon: const Icon(Icons.delete_outline),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () =>
                      setState(() => _servings.add(_ServingFields())),
                  icon: const Icon(Icons.add),
                  label: const Text('Add serving'),
                ),
              ),
            ],
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            ),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(widget.existing == null ? 'Save food' : 'Save changes'),
          ),
        ],
      ),
    ),
  );
}

Widget _formSection(
  BuildContext context, {
  required String title,
  required String description,
  required List<Widget> children,
}) => Card(
  child: Padding(
    padding: const EdgeInsets.all(16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 4),
        Text(description, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 12),
        ...children,
      ],
    ),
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
