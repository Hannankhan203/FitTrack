import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/motion/ambient_ticker_controller.dart';
import '../../../core/motion/fit_track_motion.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../core/theme/app_semantic_colors.dart';
import '../../../core/theme/app_surface_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_loading_indicator.dart';

import 'package:fittrack/core/motion/fit_track_ambient_backdrop.dart';

import '../../../shared/widgets/section_header.dart';
import '../../steps/domain/daily_steps_values.dart';
import '../domain/food_item.dart';
import '../domain/food_nutrition.dart';
import '../domain/food_provenance.dart';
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
    this.visible = true,
    super.key,
  });
  final String foodId;
  final FoodRepository repository;
  final DateTime? date;
  final MealRepository? mealRepository;
  final ValueChanged<MealEntry>? onMealLogged;
  final bool visible;
  @override
  State<FoodDetailPage> createState() => _FoodDetailPageState();
}

class _FoodDetailPageState extends State<FoodDetailPage> {
  FoodItem? _latestFood;
  Object? _loadError;
  bool _loading = true;
  int _loadGeneration = 0;
  double _weight = 100;
  String _selection = '100';
  bool _foodChanged = false;
  bool _deleting = false;

  @override
  void initState() {
    super.initState();
    _loadFood();
  }

  @override
  void didUpdateWidget(covariant FoodDetailPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.foodId != widget.foodId ||
        oldWidget.repository != widget.repository) {
      _selection = '100';
      _weight = 100;
      _foodChanged = false;
      _deleting = false;
      _loading = true;
      _loadError = null;
      _latestFood = null;
      _loadFood();
    }
  }

  Future<void> _loadFood() async {
    final generation = ++_loadGeneration;
    try {
      final food = await widget.repository.getById(widget.foodId);
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _latestFood = food;
        _loadError = null;
        _loading = false;
      });
    } on Object catch (error) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _loadError = error;
        _loading = false;
      });
    }
  }

  void _showSnackBar(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _select(String id, double grams) {
    if (_selection == id && _weight == grams) return;
    setState(() {
      _selection = id;
      _weight = grams;
    });
  }

  void _reconcileSelection(FoodItem food) {
    if (_selection == '100') {
      _weight = 100;
      return;
    }
    if (_selection == '150') {
      _weight = 150;
      return;
    }
    for (final serving in food.servings) {
      if (serving.id == _selection) {
        _weight = serving.weightGrams;
        return;
      }
    }
    _selection = '100';
    _weight = 100;
  }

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
    final generation = ++_loadGeneration;
    setState(() {
      _foodChanged = true;
      _reconcileSelection(updated);
      _latestFood = updated;
      _loadError = null;
      _loading = false;
    });
    try {
      final refreshed = await widget.repository.getById(widget.foodId);
      if (!mounted || generation != _loadGeneration || refreshed == null) {
        return;
      }
      setState(() {
        _reconcileSelection(refreshed);
        _latestFood = refreshed;
      });
    } on Object {
      // Keep the saved food visible when background refresh fails.
    }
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
          scrollable: true,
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
      switch (result) {
        case CustomFoodSuccess<void>():
          succeeded = true;
          _foodChanged = true;
          Navigator.of(context).pop(true);
        case CustomFoodFailure<void>(:final kind):
          _showSnackBar(_deleteFailureMessage(kind));
      }
    } on Object {
      if (mounted) {
        _showSnackBar('Food could not be deleted. Refresh and try again.');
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
    _showSnackBar(
      'Logged ${saved.foodName} for ${saved.mealType.label} ($formattedDate).',
    );
  }

  @override
  Widget build(BuildContext context) {
    final mealRepository =
        widget.mealRepository ?? FoodRepositoryScope.mealOf(context);
    final hasMealRepository = mealRepository != null;
    Widget body;
    if (_loading) {
      body = const Center(
        child: AppLoadingIndicator(
          message: 'Loading food details…',
          presentation: LoadingPresentation.page,
        ),
      );
    } else if (_loadError != null) {
      final failure = _loadFailureCopy(_loadError!);
      body = _detailMessage(
        context,
        icon: failure.icon,
        iconRole: failure.iconRole,
        title: failure.title,
        message: failure.message,
        action: FilledButton.tonal(
          onPressed: () {
            setState(() {
              _loading = true;
              _loadError = null;
            });
            _loadFood();
          },
          child: const Text('Retry'),
        ),
      );
    } else if (_latestFood == null) {
      body = _detailMessage(
        context,
        icon: Icons.no_food_outlined,
        iconRole: AppIconRole.muted,
        title: 'Food not found',
        message: 'This food may have been deleted from your library.',
      );
    } else {
      final food = _latestFood!;
      final theme = Theme.of(context);
      final isDark = theme.brightness == Brightness.dark;
      final accent = _nutritionAccentColor(context);
      final nutrition = food.nutrition?.forServing(_displayServing(_weight));
      body = LayoutBuilder(
        builder: (context, constraints) {
          final horizontalPadding = constraints.maxWidth < 600
              ? AppSpacing.md
              : AppSpacing.lg;
          return ListView(
            padding: EdgeInsets.fromLTRB(
              horizontalPadding,
              AppSpacing.sm,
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
                      AmbientMotionHost(
                        key: const Key('food_detail_header_motion_host'),
                        visible: widget.visible,
                        duration: FitTrackMotion.ambientDrift,
                        isolateRepaint: false,
                        builder: (context, sharedProgress) =>
                            FitTrackAmbientBackdrop(
                              key: const Key(
                                'food_detail_header_motion_backdrop',
                              ),
                              progress: sharedProgress,
                              primaryStyle:
                                  FitTrackAmbientStyle.animatedGradient,
                              gradientColors: [
                                accent.withValues(alpha: isDark ? 0.28 : 0.14),
                                theme.colorScheme.primary.withValues(
                                  alpha: isDark ? 0.24 : 0.12,
                                ),
                                theme.colorScheme.secondary.withValues(
                                  alpha: isDark ? 0.16 : 0.08,
                                ),
                              ],
                              accentColor: accent,
                              intensity: 0.34,
                              opacity: isDark ? 0.13 : 0.08,
                              borderRadius: BorderRadius.circular(
                                AppRadii.card,
                              ),
                              padding: const EdgeInsets.all(AppSpacing.md),
                              visible: widget.visible,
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
                                  const SizedBox(height: AppSpacing.sm),
                                  Wrap(
                                    spacing: AppSpacing.sm,
                                    runSpacing: AppSpacing.xs,
                                    children: [
                                      Chip(
                                        avatar: const ExcludeSemantics(
                                          child: Icon(
                                            Icons.restaurant_menu,
                                            size: AppIconSizes.small,
                                          ),
                                        ),
                                        label: Text(food.category.label),
                                      ),
                                      Chip(
                                        label: Text(_qualityChipLabel(food)),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: AppSpacing.sm),
                                  Text(
                                    food.description,
                                    style: theme.textTheme.bodyLarge,
                                  ),
                                ],
                              ),
                            ),
                      ),
                      if (hasMealRepository)
                        Padding(
                          padding: const EdgeInsets.only(top: AppSpacing.md),
                          child: Wrap(
                            spacing: AppSpacing.sm,
                            runSpacing: AppSpacing.xs,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              FilledButton.icon(
                                onPressed: _deleting ? null : () => _log(food),
                                icon: const ExcludeSemantics(
                                  child: Icon(
                                    Icons.add,
                                    size: AppIconSizes.standard,
                                  ),
                                ),
                                label: Semantics(
                                  hint: food.nutrition == null
                                      ? 'Nutrition values are unavailable for this food'
                                      : 'Logs ${_formatServingWeight(_weight)} g serving',
                                  child: const Text('Log this food'),
                                ),
                              ),
                              Text(
                                food.nutrition == null
                                    ? 'Nutrition unavailable; complete values required to save.'
                                    : 'Pre-fills ${_formatServingWeight(_weight)} g',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (widget.repository
                          case final CustomFoodRepository custom
                          when custom.canManage(food))
                        Padding(
                          padding: EdgeInsets.only(
                            top: hasMealRepository
                                ? AppSpacing.sm
                                : AppSpacing.md,
                          ),
                          child: Wrap(
                            spacing: AppSpacing.sm,
                            runSpacing: AppSpacing.xs,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(
                                    AppSizes.minimumTapTarget,
                                    36,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: AppSpacing.xs,
                                  ),
                                  tapTargetSize: MaterialTapTargetSize.padded,
                                ),
                                onPressed: _deleting ? null : () => _edit(food),
                                icon: const ExcludeSemantics(
                                  child: Icon(
                                    Icons.edit_outlined,
                                    size: AppIconSizes.small,
                                  ),
                                ),
                                label: const Text('Edit custom food'),
                              ),
                              TextButton.icon(
                                style: TextButton.styleFrom(
                                  foregroundColor: theme.colorScheme.error,
                                  minimumSize: const Size(
                                    AppSizes.minimumTapTarget,
                                    36,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: AppSpacing.xs,
                                  ),
                                  tapTargetSize: MaterialTapTargetSize.padded,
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
                                    : const ExcludeSemantics(
                                        child: Icon(
                                          Icons.delete_outline,
                                          size: AppIconSizes.small,
                                        ),
                                      ),
                                label: _deleting
                                    ? Semantics(
                                        container: true,
                                        liveRegion: true,
                                        label: 'Deleting ${food.englishName}',
                                        child: const ExcludeSemantics(
                                          child: Text('Deleting…'),
                                        ),
                                      )
                                    : const Text('Delete'),
                              ),
                            ],
                          ),
                        ),
                      const SizedBox(height: AppSpacing.lg),
                      SectionHeader(
                        title: 'Nutrition',
                        subtitle: food.nutrition == null
                            ? 'Nutrition values are not reported for this food.'
                            : 'Values are scaled from your per 100 g entries.',
                      ),
                      if (food.nutrition != null) ...[
                        const SizedBox(height: AppSpacing.md),
                        Text('Serving size', style: theme.textTheme.labelLarge),
                        const SizedBox(height: AppSpacing.xs),
                        Semantics(
                          container: true,
                          explicitChildNodes: true,
                          label: 'Serving size options',
                          child: Wrap(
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
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Text(
                          '${_formatServingWeight(_weight)} g serving',
                          style: theme.textTheme.labelLarge?.copyWith(
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        _nutritionCard(context, nutrition!),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      );
    }

    return PopScope(
      canPop: !_foodChanged,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && mounted) {
          Navigator.of(context).pop(true);
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Food details'),
          leading: BackButton(
            onPressed: () => Navigator.of(context).maybePop(),
          ),
        ),
        body: body,
      ),
    );
  }
}

String _deleteFailureMessage(CustomFoodFailureKind kind) => switch (kind) {
  CustomFoodFailureKind.conflict =>
    'This food changed elsewhere. Refresh before deleting it.',
  CustomFoodFailureKind.notFound => 'This custom food no longer exists.',
  CustomFoodFailureKind.permissionDenied ||
  CustomFoodFailureKind.ownershipMismatch =>
    'You do not have access to this custom food.',
  CustomFoodFailureKind.unauthenticated => 'Sign in to manage custom foods.',
  CustomFoodFailureKind.invalidData =>
    'This custom food could not be deleted. Refresh and try again.',
  CustomFoodFailureKind.unavailable || CustomFoodFailureKind.unexpected =>
    'Food could not be deleted. Refresh and try again.',
};

({IconData icon, AppIconRole iconRole, String title, String message})
_loadFailureCopy(Object error) {
  if (error is FoodLookupException) {
    return switch (error.kind) {
      FoodLookupFailureKind.serviceUnavailable => (
        icon: Icons.cloud_off_outlined,
        iconRole: AppIconRole.error,
        title: 'Food service is unavailable',
        message: 'Your custom foods cannot be reached right now. Try again.',
      ),
      FoodLookupFailureKind.unauthenticated => (
        icon: Icons.lock_outline,
        iconRole: AppIconRole.muted,
        title: 'Sign in required',
        message: 'Sign in to view this custom food, then retry.',
      ),
      FoodLookupFailureKind.permissionDenied => (
        icon: Icons.block_outlined,
        iconRole: AppIconRole.error,
        title: 'Access unavailable',
        message: 'You do not have permission to view this custom food.',
      ),
      FoodLookupFailureKind.unavailable => (
        icon: Icons.cloud_off_outlined,
        iconRole: AppIconRole.error,
        title: 'Food details could not be loaded',
        message: 'Check your connection or sign-in, then retry.',
      ),
    };
  }
  return (
    icon: Icons.cloud_off_outlined,
    iconRole: AppIconRole.error,
    title: 'Food details could not be loaded',
    message: 'Check your connection or sign-in, then retry.',
  );
}

String _qualityChipLabel(FoodItem food) {
  if (food.nutrition == null ||
      food.provenance.quality == FoodDataQuality.unavailable) {
    return 'Nutrition unavailable';
  }
  return 'User-provided';
}

String _formatServingWeight(double grams) {
  if (grams == grams.roundToDouble()) return grams.toStringAsFixed(0);
  final rounded = grams.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
  final wasRounded = (grams * 100 - (grams * 100).roundToDouble()).abs() > 1e-6;
  return wasRounded ? '≈ $rounded' : rounded;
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

Color _nutritionAccentColor(BuildContext context) {
  final theme = Theme.of(context);
  final hasExtensions =
      theme.extension<AppSemanticColors>() != null &&
      theme.extension<AppSurfaceColors>() != null;
  return hasExtensions
      ? AppIconStyle.colorFor(context, AppIconRole.nutrition)
      : theme.colorScheme.tertiary;
}

Widget _nutritionCard(BuildContext context, FoodNutrition n) {
  final theme = Theme.of(context);
  final colors = theme.colorScheme;
  final primaryLabelStyle = theme.textTheme.bodyMedium?.copyWith(
    fontWeight: FontWeight.w600,
  );
  final secondaryLabelStyle = theme.textTheme.bodyMedium?.copyWith(
    color: colors.onSurfaceVariant,
  );
  return AppCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          decoration: BoxDecoration(
            color: colors.primaryContainer,
            borderRadius: BorderRadius.circular(AppRadii.compact),
          ),
          child: _nutrientRow(
            context,
            'Energy',
            n.caloriesKcal,
            'kcal',
            leadingIcon: Icons.local_fire_department_outlined,
            leadingColor: colors.onPrimaryContainer,
            labelStyle: theme.textTheme.titleSmall?.copyWith(
              color: colors.onPrimaryContainer,
            ),
            valueStyle: AppTypography.metricCompact(theme.brightness)
                .copyWith(color: colors.onPrimaryContainer),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        _nutrientRow(
          context,
          'Protein',
          n.proteinG,
          'g',
          accentColor: AppColors.dataBlueOf(theme.brightness),
          labelStyle: primaryLabelStyle,
        ),
        _nutrientRow(
          context,
          'Carbohydrates',
          n.carbohydratesG,
          'g',
          accentColor: colors.secondary,
          labelStyle: primaryLabelStyle,
        ),
        _nutrientRow(
          context,
          'Fat',
          n.fatG,
          'g',
          accentColor: _nutritionAccentColor(context),
          labelStyle: primaryLabelStyle,
        ),
        const SizedBox(height: AppSpacing.xs),
        Divider(height: AppSpacing.md, color: colors.outlineVariant),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'Other nutrients',
          style: theme.textTheme.labelMedium?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        _nutrientRow(
          context,
          'Fiber',
          n.fiberG,
          'g',
          labelStyle: secondaryLabelStyle,
        ),
        _nutrientRow(
          context,
          'Sugar',
          n.sugarG,
          'g',
          labelStyle: secondaryLabelStyle,
        ),
        _nutrientRow(
          context,
          'Saturated fat',
          n.saturatedFatG,
          'g',
          labelStyle: secondaryLabelStyle,
        ),
      ],
    ),
  );
}

Widget _nutrientRow(
  BuildContext context,
  String label,
  double? value,
  String unit, {
  Color? accentColor,
  IconData? leadingIcon,
  Color? leadingColor,
  TextStyle? labelStyle,
  TextStyle? valueStyle,
}) {
  final theme = Theme.of(context);
  final effectiveLabelStyle = labelStyle ?? theme.textTheme.bodyMedium;
  final effectiveValueStyle =
      valueStyle ?? AppTypography.metricSmall(theme.brightness);
  final display = value == null
      ? 'Not reported'
      : _formatDetailNutrientValue(value, unit);
  final textScaler = MediaQuery.textScalerOf(context);
  final textDirection = Directionality.of(context);
  final leadingWidth = leadingIcon != null
      ? AppIconSizes.small + AppSpacing.sm
      : accentColor != null
      ? AppSpacing.sm + AppSpacing.sm
      : 0.0;
  final labelWidget = Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (leadingIcon != null) ...[
        Icon(leadingIcon, size: AppIconSizes.small, color: leadingColor),
        const SizedBox(width: AppSpacing.sm),
      ] else if (accentColor != null) ...[
        Container(
          width: AppSpacing.sm,
          height: AppSpacing.sm,
          decoration: BoxDecoration(color: accentColor, shape: BoxShape.circle),
        ),
        const SizedBox(width: AppSpacing.sm),
      ],
      Flexible(child: Text(label, style: effectiveLabelStyle)),
    ],
  );
  return Semantics(
    container: true,
    label: value == null ? '$label, not reported' : '$label, $display',
    child: ExcludeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final labelPainter = TextPainter(
              text: TextSpan(text: label, style: effectiveLabelStyle),
              textDirection: textDirection,
              textScaler: textScaler,
              maxLines: 1,
            )..layout();
            final valuePainter = TextPainter(
              text: TextSpan(text: display, style: effectiveValueStyle),
              textDirection: textDirection,
              textScaler: textScaler,
              maxLines: 1,
            )..layout();
            final shouldStack =
                leadingWidth +
                    labelPainter.width.ceilToDouble() +
                    AppSpacing.md +
                    valuePainter.width.ceilToDouble() >
                constraints.maxWidth;
            labelPainter.dispose();
            valuePainter.dispose();

            if (shouldStack) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  labelWidget,
                  const SizedBox(height: AppSpacing.xs),
                  Text(display, style: effectiveValueStyle),
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Expanded(child: labelWidget),
                const SizedBox(width: AppSpacing.md),
                Text(
                  display,
                  style: effectiveValueStyle,
                  textAlign: TextAlign.end,
                ),
              ],
            );
          },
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
  final iconWellColor = iconRole == AppIconRole.error
      ? colors.errorContainer
      : (surfaces?.selected ?? colors.primaryContainer);
  return LayoutBuilder(
    builder: (context, constraints) {
      final horizontalPadding = constraints.maxWidth < 600
          ? AppSpacing.md
          : AppSpacing.lg;
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: AppSizes.pageContentCompact,
          ),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: horizontalPadding,
              vertical: AppSpacing.lg,
            ),
            child: Semantics(
              container: true,
              liveRegion: true,
              child: AppCard(
                color: surfaces?.raised ?? colors.surfaceContainerLow,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ExcludeSemantics(
                      child: Container(
                        width: AppSizes.compactIconWell + AppSpacing.sm,
                        height: AppSizes.compactIconWell + AppSpacing.sm,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: iconWellColor,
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
    },
  );
}
