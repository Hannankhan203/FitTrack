import 'package:flutter/material.dart';

import '../domain/nutrition_goals.dart';
import '../domain/nutrition_goals_repository.dart';

class NutritionGoalsPage extends StatefulWidget {
  const NutritionGoalsPage({required this.repository, super.key});
  final NutritionGoalsRepository? repository;

  @override
  State<NutritionGoalsPage> createState() => _NutritionGoalsPageState();
}

class _NutritionGoalsPageState extends State<NutritionGoalsPage> {
  final _calories = TextEditingController();
  final _protein = TextEditingController();
  final _carbs = TextEditingController();
  final _fat = TextEditingController();
  late Future<NutritionGoalsResult<NutritionGoals?>> _load;
  NutritionGoals? _existing;
  bool _populated = false;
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
    final future = _loadGoals();
    setState(() {
      _load = future;
    });
  }

  void _populate(NutritionGoals? goals) {
    if (_populated) return;
    _existing = goals;
    _calories.text = goals?.dailyCaloriesKcal?.toString() ?? '';
    _protein.text = goals?.dailyProteinG?.toString() ?? '';
    _carbs.text = goals?.dailyCarbohydratesG?.toString() ?? '';
    _fat.text = goals?.dailyFatG?.toString() ?? '';
    _populated = true;
  }

  double? _parse(TextEditingController controller) {
    final text = controller.text.trim();
    if (text.isEmpty) return null;
    final value = double.tryParse(text);
    if (value == null || !value.isFinite) throw const FormatException();
    return value;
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
      _saving = true;
      _message = null;
    });
    try {
      final draft = NutritionGoalsDraft(
        dailyCaloriesKcal: _parse(_calories),
        dailyProteinG: _parse(_protein),
        dailyCarbohydratesG: _parse(_carbs),
        dailyFatG: _parse(_fat),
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
    } on ArgumentError catch (error) {
      setState(() {
        _saving = false;
        _message = error.message?.toString() ?? 'Set at least one valid goal.';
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
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Daily nutrition goals')),
    body: SafeArea(
      child: FutureBuilder<NutritionGoalsResult<NutritionGoals?>>(
        future: _load,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final result = snapshot.data;
          if (result is! NutritionGoalsSuccess<NutritionGoals?>) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Saved goals could not be loaded.'),
                    const SizedBox(height: 12),
                    FilledButton.tonal(
                      onPressed: _retryLoad,
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            );
          }
          _populate(result.value);
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                'Choose what you want to track. Targets are never generated automatically.',
                style: Theme.of(context).textTheme.bodyLarge,
              ),
              const SizedBox(height: 16),
              _field(_calories, 'Daily calories', 'kcal', max: 100000),
              _field(_protein, 'Daily protein', 'g', max: 10000),
              _field(_carbs, 'Daily carbohydrates', 'g', max: 10000),
              _field(_fat, 'Daily fat', 'g', max: 10000),
              const SizedBox(height: 6),
              Text(
                'Each target is optional. Leave a field blank to leave it unset. Set at least one. Limits: 100,000 kcal and 10,000 g per macro per day.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              if (_message != null) ...[
                const SizedBox(height: 12),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    _message!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: _saving
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.save),
                label: Text(_saving ? 'Saving…' : 'Save goals'),
              ),
            ],
          );
        },
      ),
    ),
  );

  Widget _field(
    TextEditingController controller,
    String label,
    String unit, {
    required double max,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(
      controller: controller,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(
        labelText: '$label (optional)',
        suffixText: unit,
        helperText: 'Greater than 0 and at most ${max.toStringAsFixed(0)}',
      ),
    ),
  );
}
