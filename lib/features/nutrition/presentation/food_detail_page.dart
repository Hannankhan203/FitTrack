import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../core/theme/app_semantic_colors.dart';
import '../../../core/theme/app_surface_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_loading_indicator.dart';
import '../../../shared/widgets/section_header.dart';
import '../../steps/domain/daily_steps_values.dart';
import '../domain/food_item.dart';
import '../domain/food_nutrition.dart';
import '../domain/meal_repository.dart';
import '../domain/food_repository.dart';
import '../domain/food_serving.dart';
import '../domain/custom_food_repository.dart';
import '../domain/meal_entry.dart';
import 'custom_food_form_page.dart';
import 'food_repository_scope.dart';
import 'meal_entry_form_page.dart';

class FoodDetailPage extends StatefulWidget {
  const FoodDetailPage({
    required this.foodId,
    required this.repository,
    this.date,
    this.mealRepository,
    this.onMealLogged,
    super.key,
  });
  final String foodId;
  final FoodRepository repository;
  final DateTime? date;
  final MealRepository? mealRepository;
  final ValueChanged<MealEntry>? onMealLogged;
  @override
  State<FoodDetailPage> createState() => _FoodDetailPageState();
}

class _FoodDetailPageState extends State<FoodDetailPage> {
  late Future<FoodItem?> _food;
  double _weight = 100;
  String _selection = '100';
  bool _foodChanged = false;
  bool _deleting = false;

  @override
  void initState() {
    super.initState();
    _food = _loadFood();
  }

  Future<FoodItem?> _loadFood() => widget.repository.getById(widget.foodId);

  void _select(String id, double grams) => setState(() {
    _selection = id;
    _weight = grams;
  });

  Future<void> _edit(FoodItem food) async {
    if (_deleting) return;
    final CustomFoodRepository? repository =
        widget.repository is CustomFoodRepository
        ? widget.repository as CustomFoodRepository
        : null;
    if (repository == null || !repository.canManage(food)) return;
    final updated = await Navigator.of(context).push<FoodItem>(
      MaterialPageRoute(
        builder: (_) =>
            CustomFoodFormPage(repository: repository, existing: food),
      ),
    );
    if (!mounted || updated == null) return;
    final refreshedFood = widget.repository.getById(widget.foodId);
    setState(() {
      _foodChanged = true;
      _food = refreshedFood;
    });
  }

  Future<void> _delete(FoodItem food) async {
    if (_deleting) return;
    final CustomFoodRepository? repository =
        widget.repository is CustomFoodRepository
        ? widget.repository as CustomFoodRepository
        : null;
    if (repository == null || !repository.canManage(food)) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final colors = Theme.of(dialogContext).colorScheme;
        return AlertDialog(
          title: const Text('Delete custom food?'),
          content: Text(
            'Delete ${food.englishName}? Existing meal entries remain in your history.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: colors.error,
                foregroundColor: colors.onError,
              ),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Delete'),
            ),
          ],
        );
      },
    );
    if (confirm != true || !mounted || _deleting) return;
    setState(() => _deleting = true);
    var succeeded = false;
    try {
      final result = await repository.deleteCustom(
        food.id,
        expectedUpdatedAt: food.updatedAt,
      );
      if (!mounted) return;
      if (result is CustomFoodSuccess<void>) {
        succeeded = true;
        _foodChanged = true;
        Navigator.of(context).pop(true);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Food could not be deleted. Refresh and try again.'),
          ),
        );
      }
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Food could not be deleted. Refresh and try again.'),
          ),
        );
      }
    } finally {
      if (mounted && !succeeded) {
        setState(() => _deleting = false);
      }
    }
  }

  Future<void> _log(FoodItem food) async {
    if (_deleting) return;
    final repository =
        widget.mealRepository ?? FoodRepositoryScope.mealOf(context);
    if (repository == null) return;
    final saved = await Navigator.of(context).push<MealEntry>(
      MaterialPageRoute(
        builder: (_) => MealEntryFormPage(
          date: stepsCalendarDate(widget.date ?? DateTime.now()),
          repository: widget.repository,
          mealRepository: repository,
          initialFood: food,
          initialQuantityGrams: _weight,
        ),
      ),
    );
    if (!mounted || saved == null) return;
    widget.onMealLogged?.call(saved);
    final formattedDate = MaterialLocalizations.of(context)
        .formatMediumDate(saved.calendarDate);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            'Logged ${saved.foodName} for ${saved.mealType.label} ($formattedDate).',
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_foodChanged,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop && mounted) {
        Navigator.of(context).pop(true);
      }
    },
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Food details'),
        leading: BackButton(onPressed: () => Navigator.of(context).maybePop()),
      ),
      body: FutureBuilder<FoodItem?>(
        future: _food,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(
              child: AppLoadingIndicator(
                message: 'Loading food details…',
                presentation: LoadingPresentation.page,
              ),
            );
          }
          if (snapshot.hasError) {
            return _detailMessage(
              context,
              icon: Icons.cloud_off_outlined,
              iconRole: AppIconRole.error,
              title: 'Food details could not be loaded',
              message: 'Check your connection or sign-in, then retry.',
              action: FilledButton.tonal(
                onPressed: () => setState(() => _food = _loadFood()),
                child: const Text('Retry'),
              ),
            );
          }
          final food = snapshot.data;
          if (food == null) {
            return _detailMessage(
              context,
              icon: Icons.no_food_outlined,
              iconRole: AppIconRole.muted,
              title: 'Food not found',
              message: 'This food may have been removed from the catalog.',
            );
          }
          final theme = Theme.of(context);
          final nutrition = food.nutrition?.forServing(
            _displayServing(_weight),
          );
          return ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.sm,
              AppSpacing.lg,
              AppSpacing.xl,
            ),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: AppSizes.pageContentWide,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Semantics(
                        container: true,
                        header: true,
                        label: food.englishName,
                        child: ExcludeSemantics(
                          child: Text(
                            food.englishName,
                            style: theme.textTheme.headlineSmall,
                          ),
                        ),
                      ),
                      if (food.localName != null)
                        Padding(
                          padding: const EdgeInsets.only(top: AppSpacing.xs),
                          child: Text(
                            food.localName!,
                            textDirection: TextDirection.rtl,
                            style: theme.textTheme.titleMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      const SizedBox(height: AppSpacing.sm),
                      Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.xs,
                        children: [
                          Chip(
                            avatar: const Icon(Icons.restaurant_menu, size: 18),
                            label: Text(food.category.label),
                          ),
                          if (!food.isBuiltIn)
                            const Chip(label: Text('Custom · user provided')),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Text(food.description, style: theme.textTheme.bodyLarge),
                      if (widget.repository
                          case final CustomFoodRepository custom
                          when custom.canManage(food))
                        Padding(
                          padding: const EdgeInsets.only(top: AppSpacing.md),
                          child: Wrap(
                            spacing: AppSpacing.sm,
                            runSpacing: AppSpacing.xs,
                            children: [
                              OutlinedButton.icon(
                                onPressed: _deleting ? null : () => _edit(food),
                                icon: const Icon(Icons.edit_outlined),
                                label: const Text('Edit custom food'),
                              ),
                              TextButton.icon(
                                style: TextButton.styleFrom(
                                  foregroundColor: theme.colorScheme.error,
                                ),
                                onPressed: _deleting
                                    ? null
                                    : () => _delete(food),
                                icon: _deleting
                                    ? const SizedBox.square(
                                        dimension: AppIconSizes.small,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Icon(Icons.delete_outline),
                                label: Text(_deleting ? 'Deleting…' : 'Delete'),
                              ),
                            ],
                          ),
                        ),
                      if ((widget.mealRepository ??
                              FoodRepositoryScope.mealOf(context)) !=
                          null)
                        Padding(
                          padding: const EdgeInsets.only(top: AppSpacing.sm),
                          child: Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: FilledButton.icon(
                              onPressed: _deleting ? null : () => _log(food),
                              icon: const Icon(Icons.add),
                              label: const Text('Log this food'),
                            ),
                          ),
                        ),
                      const SizedBox(height: AppSpacing.lg),
                      SectionHeader(
                        title: 'Nutrition',
                        subtitle: food.nutrition == null
                            ? 'Nutrition values are not reported for this food.'
                            : 'Values are calculated from the canonical per 100 g reference.',
                      ),
                      if (food.nutrition != null) ...[
                        const SizedBox(height: AppSpacing.md),
                        Wrap(
                          spacing: AppSpacing.sm,
                          runSpacing: AppSpacing.xs,
                          children: [
                            ChoiceChip(
                              label: const Text('100 g'),
                              selected: _selection == '100',
                              onSelected: (_) => _select('100', 100),
                            ),
                            ChoiceChip(
                              label: const Text('150 g'),
                              selected: _selection == '150',
                              onSelected: (_) => _select('150', 150),
                            ),
                            for (final serving in food.servings)
                              ChoiceChip(
                                label: Text(serving.label),
                                selected: _selection == serving.id,
                                onSelected: (_) =>
                                    _select(serving.id, serving.weightGrams),
                              ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Text(
                          '${_formatServingWeight(_weight)} g serving',
                          style: theme.textTheme.labelLarge,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        _nutritionCard(context, nutrition!),
                      ],
                      const SizedBox(height: AppSpacing.lg),
                      const SectionHeader(title: 'Data source'),
                      const SizedBox(height: AppSpacing.xs),
                      AppCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              food.provenance.sourceName,
                              style: theme.textTheme.titleSmall,
                            ),
                            const SizedBox(height: AppSpacing.xs),
                            Text(
                              food.provenance.notes,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            SelectableText(
                              food.provenance.sourceReference,
                              style: theme.textTheme.bodySmall,
                            ),
                          ],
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
  );
}

String _formatServingWeight(double grams) {
  if (grams == grams.roundToDouble()) return grams.toStringAsFixed(0);
  return grams.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
}

String _formatDetailNutrientValue(double value, String unit) {
  final fixed = value.toStringAsFixed(1);
  if (value.abs() < 10000) return '$fixed $unit';
  final parts = fixed.split('.');
  final whole = parts[0].replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => ',',
  );
  return '$whole.${parts[1]} $unit';
}

FoodServing _displayServing(double grams) =>
    FoodServing(id: 'display', label: 'Selected portion', weightGrams: grams);

Widget _nutritionCard(BuildContext context, FoodNutrition n) => AppCard(
  child: Column(
    children: [
      _nutrientRow(context, 'Energy', n.caloriesKcal, 'kcal'),
      _nutrientRow(context, 'Protein', n.proteinG, 'g'),
      _nutrientRow(context, 'Carbohydrates', n.carbohydratesG, 'g'),
      _nutrientRow(context, 'Fat', n.fatG, 'g'),
      _nutrientRow(context, 'Fiber', n.fiberG, 'g'),
      _nutrientRow(context, 'Sugar', n.sugarG, 'g'),
      _nutrientRow(context, 'Saturated fat', n.saturatedFatG, 'g'),
    ],
  ),
);

Widget _nutrientRow(
  BuildContext context,
  String label,
  double? value,
  String unit,
) {
  final theme = Theme.of(context);
  final display = value == null
      ? 'Not reported'
      : _formatDetailNutrientValue(value, unit);
  return Semantics(
    container: true,
    label: value == null ? '$label, not reported' : '$label, $display',
    child: ExcludeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm - 1),
        child: Row(
          children: [
            Expanded(child: Text(label, style: theme.textTheme.bodyMedium)),
            Text(display, style: AppTypography.metricSmall(theme.brightness)),
          ],
        ),
      ),
    ),
  );
}

Widget _detailMessage(
  BuildContext context, {
  required IconData icon,
  required AppIconRole iconRole,
  required String title,
  required String message,
  Widget? action,
}) {
  final theme = Theme.of(context);
  final colors = theme.colorScheme;
  final surfaces = theme.extension<AppSurfaceColors>();
  final hasIconTheme =
      theme.extension<AppSemanticColors>() != null && surfaces != null;
  final fallbackIconColor = switch (iconRole) {
    AppIconRole.error => colors.error,
    AppIconRole.muted => colors.onSurfaceVariant,
    _ => colors.primary,
  };
  return Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: AppSizes.pageContentCompact),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Semantics(
          container: true,
          liveRegion: true,
          child: AppCard(
            color: surfaces?.raised ?? colors.surfaceContainerLow,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: AppSizes.compactIconWell + AppSpacing.sm,
                  height: AppSizes.compactIconWell + AppSpacing.sm,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: surfaces?.selected ?? colors.primaryContainer,
                    borderRadius: BorderRadius.circular(AppRadii.control),
                  ),
                  child: hasIconTheme
                      ? FitTrackIcon(
                          icon: icon,
                          role: iconRole,
                          size: AppIconSizes.navigation,
                        )
                      : Icon(
                          icon,
                          color: fallbackIconColor,
                          size: AppIconSizes.navigation,
                        ),
                ),
                const SizedBox(height: AppSpacing.md),
                Text(
                  title,
                  style: theme.textTheme.titleLarge,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                if (action != null) ...[
                  const SizedBox(height: AppSpacing.md),
                  action,
                ],
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
