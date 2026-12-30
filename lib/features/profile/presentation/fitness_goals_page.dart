import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/motion/ambient_ticker_controller.dart';
import '../../../core/motion/fit_track_motion.dart';
import '../../../core/theme/app_brand_colors.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../core/theme/app_semantic_colors.dart';
import '../../../shared/widgets/app_action_button.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_loading_indicator.dart';

import 'package:fittrack/core/motion/fit_track_ambient_backdrop.dart';

import '../../../shared/widgets/section_header.dart';
import '../../nutrition/presentation/food_repository_scope.dart';
import '../../nutrition/presentation/nutrition_goals_page.dart';
import '../../steps/presentation/step_notification_coordinator_scope.dart';
import '../domain/fitness_profile.dart';
import '../domain/fitness_targets.dart';
import '../domain/profile_data_result.dart';
import '../domain/profile_unit_conversion.dart';
import '../domain/profile_values.dart';
import 'profile_repository_scope.dart';

/// Lets the authenticated user manage their manually chosen goal and targets.
class FitnessGoalsPage extends StatefulWidget {
  const FitnessGoalsPage({this.visible = true, super.key});

  final bool visible;

  @override
  State<FitnessGoalsPage> createState() => _FitnessGoalsPageState();
}

class _FitnessGoalsPageState extends State<FitnessGoalsPage> {
  final _currentWeight = TextEditingController();
  final _targetWeight = TextEditingController();
  final _calories = TextEditingController();
  final _protein = TextEditingController();
  final _carbs = TextEditingController();
  final _fat = TextEditingController();

  bool _started = false;
  int _loadRevision = 0;
  bool _loading = true;
  bool _loadFailed = false;
  bool _editing = false;
  bool _saving = false;
  bool _reloading = false;
  bool _reloadRequired = false;
  bool _allowPop = false;
  bool _hasLoadedData = false;
  bool _currentWeightDirty = false;
  bool _targetWeightDirty = false;
  FitnessProfile? _profile;
  FitnessTargets? _targets;
  FitnessProfile? _profileVersion;
  FitnessTargets? _targetsVersion;
  WeightUnit? _unit;
  WeightUnit? _currentWeightEditUnit;
  WeightUnit? _targetWeightEditUnit;
  FitnessGoalCategory? _goal;
  double? _currentKg;
  double? _targetKg;
  String? _error;
  String? _errorField;
  String? _success;
  String? _blockedNavigationMessage;
  final _topFeedbackKey = GlobalKey();
  final _scrollTargets = <String, GlobalKey>{
    'weight_unit': GlobalKey(),
    'current_weight': GlobalKey(),
    'target_weight': GlobalKey(),
    'daily_calories': GlobalKey(),
    'daily_protein': GlobalKey(),
    'daily_carbohydrates': GlobalKey(),
    'daily_fat': GlobalKey(),
  };

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _load();
    }
  }

  @override
  void dispose() {
    _currentWeight.dispose();
    _targetWeight.dispose();
    _calories.dispose();
    _protein.dispose();
    _carbs.dispose();
    _fat.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final revision = ++_loadRevision;
    final repositories = ProfileRepositoryScope.maybeOf(context);
    setState(() {
      _loading = true;
      _loadFailed = false;
      _error = null;
      _errorField = null;
      _reloadRequired = false;
    });
    final userId = repositories?.fitnessProfile.currentUserId;
    if (repositories == null ||
        userId == null ||
        repositories.profile.currentUserId != userId ||
        repositories.fitnessTargets.currentUserId != userId) {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadFailed = true;
          _error =
              'Your signed-in profile is unavailable. Sign in again and retry.';
        });
      }
      return;
    }
    try {
      final profileFuture = repositories.fitnessProfile
          .loadCurrentFitnessProfile();
      final targetsFuture = repositories.fitnessTargets
          .loadCurrentFitnessTargets();
      final profileResult = await profileFuture;
      final targetsResult = await targetsFuture;
      if (!mounted || revision != _loadRevision) return;
      if (repositories.fitnessProfile.currentUserId != userId ||
          repositories.profile.currentUserId != userId ||
          repositories.fitnessTargets.currentUserId != userId) {
        throw const _GoalsFailure(
          'Your signed-in account changed while loading. Reopen Fitness goals to continue.',
        );
      }
      final FitnessProfile? loadedProfile;
      final FitnessTargets? loadedTargets;
      if (profileResult case ProfileDataSuccess<FitnessProfile?>(
        :final value,
      )) {
        loadedProfile = value;
      } else if (profileResult case ProfileDataFailure<FitnessProfile?>(
        :final kind,
      )) {
        throw _GoalsFailure(_failureMessage(kind, 'fitness profile'));
      } else {
        throw const _GoalsFailure(
          'We could not load your fitness profile. Retry to try again.',
        );
      }
      if (targetsResult case ProfileDataSuccess<FitnessTargets?>(
        :final value,
      )) {
        loadedTargets = value;
      } else if (targetsResult case ProfileDataFailure<FitnessTargets?>(
        :final kind,
      )) {
        throw _GoalsFailure(_failureMessage(kind, 'fitness targets'));
      } else {
        throw const _GoalsFailure(
          'We could not load your fitness targets. Retry to try again.',
        );
      }
      if ((loadedProfile != null && loadedProfile.userId != userId) ||
          (loadedTargets != null && loadedTargets.userId != userId)) {
        _profile = null;
        _targets = null;
        _profileVersion = null;
        _targetsVersion = null;
        _hasLoadedData = false;
        throw const _GoalsFailure(
          'The loaded goals do not match the signed-in account.',
        );
      }
      _profile = loadedProfile;
      _profileVersion = loadedProfile;
      _targets = loadedTargets;
      _targetsVersion = loadedTargets;
      _hasLoadedData = true;
      _fillForm();
      setState(() => _loading = false);
    } on _GoalsFailure catch (failure) {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadFailed = true;
          _error = failure.message;
          _errorField = 'general';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadFailed = true;
          _error =
              'We could not load your goals. Check your connection and retry.';
          _errorField = 'general';
        });
      }
    }
  }

  String _failureMessage(
    ProfileFailureKind kind,
    String record,
  ) => switch (kind) {
    ProfileFailureKind.unauthenticated => 'Sign in again to access $record.',
    ProfileFailureKind.ownershipMismatch =>
      'The $record does not belong to the signed-in account.',
    ProfileFailureKind.permissionDenied =>
      'You do not have permission to access $record.',
    ProfileFailureKind.unavailable =>
      'The service is unavailable. Check your connection and retry.',
    ProfileFailureKind.invalidData => 'Some saved $record values are invalid.',
    ProfileFailureKind.conflict =>
      'These $record changed in another session. Cancel and reopen Fitness goals to load the latest values before saving.',
    ProfileFailureKind.unexpected =>
      'We could not complete this $record request. Please retry.',
  };

  double? get _effectiveCurrentKg =>
      _profile?.currentWeightKg ?? _targets?.currentWeightKg;

  void _fillForm() {
    _unit = _profile?.preferredWeightUnit;
    _goal = _profile?.goalCategory;
    _currentKg = _effectiveCurrentKg;
    _targetKg = _targets?.targetWeightKg;
    _currentWeight.clear();
    _targetWeight.clear();
    _calories.text = _targets?.dailyCalorieTarget?.toString() ?? '';
    _protein.text = _targets?.dailyProteinTargetGrams?.toString() ?? '';
    _carbs.text = _targets?.dailyCarbohydrateTargetGrams?.toString() ?? '';
    _fat.text = _targets?.dailyFatTargetGrams?.toString() ?? '';
    if (_unit != null) {
      _showWeight(_currentWeight, _currentKg);
      _showWeight(_targetWeight, _targetKg);
    }
    _currentWeightDirty = false;
    _targetWeightDirty = false;
    _currentWeightEditUnit = null;
    _targetWeightEditUnit = null;
  }

  void _showWeight(TextEditingController controller, double? kilograms) {
    if (kilograms == null) return;
    final value = _unit == WeightUnit.lb
        ? poundsFromKilograms(kilograms)
        : kilograms;
    controller.text = formatProfileMeasurement(value, fractionDigits: 2);
  }

  bool _captureWeight(
    TextEditingController controller, {
    required bool current,
  }) {
    final field = current ? 'current_weight' : 'target_weight';
    try {
      final text = controller.text.trim();
      final value = text.isEmpty
          ? null
          : profilePositiveNumber(double.parse(text), field);
      final canonical = value == null
          ? null
          : _unit == WeightUnit.lb
          ? kilogramsFromPounds(value)
          : value;
      if (current) {
        _currentKg = canonical;
      } else {
        _targetKg = canonical;
      }
      return true;
    } on ProfileValidationException catch (error) {
      final label = current ? 'Current weight' : 'Target weight';
      _error = '$label ${error.message}';
      _errorField = field;
    } on FormatException catch (error) {
      _error = error.message.isEmpty ? 'Enter a valid weight.' : error.message;
      _errorField = field;
    } catch (_) {
      _error = 'Enter a valid weight.';
      _errorField = field;
    }
    return false;
  }

  void _changeUnit(WeightUnit? unit) {
    if (unit == null || unit == _unit) return;
    final editedCurrent = _currentWeightDirty;
    final editedTarget = _targetWeightDirty;
    if (editedCurrent && !_captureWeight(_currentWeight, current: true) ||
        editedTarget && !_captureWeight(_targetWeight, current: false)) {
      setState(() {});
      _revealScrollTarget(_errorField);
      return;
    }
    setState(() {
      if (editedCurrent) _currentWeightEditUnit = _unit;
      if (editedTarget) _targetWeightEditUnit = _unit;
      _unit = unit;
      _currentWeightDirty = false;
      _targetWeightDirty = false;
      _showWeight(_currentWeight, _currentKg);
      _showWeight(_targetWeight, _targetKg);
      _clearFieldError('weight_unit', section: 'profile');
      if (_errorField == 'current_weight' || _errorField == 'target_weight') {
        _error = null;
        _errorField = null;
      }
    });
  }

  void _clearFieldError(String field, {String? section}) {
    if (_errorField == field ||
        (!_reloadRequired && section != null && _errorField == section)) {
      _error = null;
      _errorField = null;
    }
  }

  void _revealScrollTarget(String? targetKey) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final context = targetKey == null
          ? _topFeedbackKey.currentContext
          : _scrollTargets[targetKey]?.currentContext;
      if (context != null) {
        Scrollable.ensureVisible(
          context,
          alignment: 0.25,
          duration: Duration.zero,
        );
      }
    });
  }

  bool _readInteger(
    TextEditingController controller,
    String label, {
    required bool allowZero,
    required String field,
  }) {
    if (controller.text.trim().isEmpty) return true;
    final value = int.tryParse(controller.text.trim());
    if (value == null || value < (allowZero ? 0 : 1)) {
      _error = allowZero
          ? '$label must be a whole number of zero or more, or left blank.'
          : '$label must be a positive whole number, or left blank.';
      _errorField = field;
      return false;
    }
    return true;
  }

  ({bool valid, double? value}) _peekWeightKg({
    required bool dirty,
    required TextEditingController controller,
    required double? canonical,
    required bool current,
  }) {
    if (!dirty) return (valid: true, value: canonical);
    try {
      final text = controller.text.trim();
      if (text.isEmpty) return (valid: true, value: null);
      if (_unit == null) return (valid: false, value: null);
      final value = profilePositiveNumber(
        double.parse(text),
        current ? 'current_weight' : 'target_weight',
      )!;
      return (
        valid: true,
        value: _unit == WeightUnit.lb ? kilogramsFromPounds(value) : value,
      );
    } on ProfileValidationException {
      return (valid: false, value: null);
    } on FormatException {
      return (valid: false, value: null);
    } catch (_) {
      return (valid: false, value: null);
    }
  }

  static const double _weightComparisonToleranceKg = 1e-6;

  bool _weightsEqualKg(double? a, double? b) {
    if (a == null || b == null) return a == b;
    return (a - b).abs() <= _weightComparisonToleranceKg;
  }

  bool _hasIntegerChanged(TextEditingController controller, int? baseline) {
    final text = controller.text.trim();
    if (text.isEmpty) return baseline != null;
    final parsed = int.tryParse(text);
    if (parsed == null) return true;
    return parsed != baseline;
  }

  bool _hasWeightChanged({
    required bool dirty,
    required TextEditingController controller,
    required double? canonical,
    required double? baseline,
    required WeightUnit? editUnit,
    required bool current,
  }) {
    if (!dirty && editUnit == null) return false;
    final parsed = _peekWeightKg(
      dirty: dirty,
      controller: controller,
      canonical: canonical,
      current: current,
    );
    if (!parsed.valid) return true;
    final value = parsed.value;
    if (baseline == null || value == null) return value != baseline;
    final effectiveEditUnit =
        (dirty ? _unit : editUnit) ?? _profile?.preferredWeightUnit;
    final baselineUnit = _profile?.preferredWeightUnit;
    if (effectiveEditUnit == baselineUnit || effectiveEditUnit == null) {
      return !_weightsEqualKg(value, baseline);
    }
    if (effectiveEditUnit == WeightUnit.lb) {
      return formatProfileMeasurement(
            poundsFromKilograms(value),
            fractionDigits: 2,
          ) !=
          formatProfileMeasurement(
            poundsFromKilograms(baseline),
            fractionDigits: 2,
          );
    }
    return formatProfileMeasurement(value, fractionDigits: 2) !=
        formatProfileMeasurement(baseline, fractionDigits: 2);
  }

  bool _hasChanges() {
    final current = _profile;
    final targets = _targets;
    return _goal != current?.goalCategory ||
        _unit != current?.preferredWeightUnit ||
        _hasWeightChanged(
          dirty: _currentWeightDirty,
          controller: _currentWeight,
          canonical: _currentKg,
          baseline: _effectiveCurrentKg,
          editUnit: _currentWeightEditUnit,
          current: true,
        ) ||
        _hasWeightChanged(
          dirty: _targetWeightDirty,
          controller: _targetWeight,
          canonical: _targetKg,
          baseline: targets?.targetWeightKg,
          editUnit: _targetWeightEditUnit,
          current: false,
        ) ||
        _hasIntegerChanged(_calories, targets?.dailyCalorieTarget) ||
        _hasIntegerChanged(_protein, targets?.dailyProteinTargetGrams) ||
        _hasIntegerChanged(_carbs, targets?.dailyCarbohydrateTargetGrams) ||
        _hasIntegerChanged(_fat, targets?.dailyFatTargetGrams);
  }

  Future<void> _cancel() async {
    if (_hasChanges()) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg,
            vertical: AppSpacing.lg,
          ),
          title: const Text('Discard changes?'),
          content: const Text(
            'Your unsaved goal and target edits will be lost.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Keep editing'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Discard'),
            ),
          ],
        ),
      );
      if (discard != true || !mounted) return;
    }
    setState(() {
      _fillForm();
      _editing = false;
      _error = null;
      _errorField = null;
      _reloadRequired = false;
      _blockedNavigationMessage = null;
    });
  }

  Future<void> _handlePop() async {
    if (_allowPop) return;
    if (_saving || _reloading) {
      final message = _saving
          ? 'Wait for your fitness goals to finish saving before leaving.'
          : 'Wait for the latest fitness goals to finish loading before leaving.';
      if (_blockedNavigationMessage != message) {
        setState(() => _blockedNavigationMessage = message);
      }
      _revealScrollTarget(null);
      return;
    }
    if (_editing && _hasChanges()) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg,
            vertical: AppSpacing.lg,
          ),
          title: const Text('Discard changes?'),
          content: const Text(
            'Your unsaved goal and target edits will be lost.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Keep editing'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Discard'),
            ),
          ],
        ),
      );
      if (discard != true || !mounted) return;
    }
    setState(() => _allowPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Navigator.of(context).maybePop();
      if (mounted) setState(() => _allowPop = false);
    });
  }

  Future<void> _save() async {
    if (_saving || _reloading) return;
    if (_unit == null) {
      setState(() {
        _error = 'Choose a preferred weight unit before saving.';
        _errorField = 'weight_unit';
      });
      _revealScrollTarget('weight_unit');
      return;
    }
    if (_currentWeightDirty && !_captureWeight(_currentWeight, current: true) ||
        _targetWeightDirty && !_captureWeight(_targetWeight, current: false)) {
      setState(() {});
      _revealScrollTarget(_errorField);
      return;
    }
    if (!_readInteger(
          _calories,
          'Daily calories',
          allowZero: false,
          field: 'daily_calories',
        ) ||
        !_readInteger(
          _protein,
          'Protein',
          allowZero: true,
          field: 'daily_protein',
        ) ||
        !_readInteger(
          _carbs,
          'Carbohydrates',
          allowZero: true,
          field: 'daily_carbohydrates',
        ) ||
        !_readInteger(_fat, 'Fat', allowZero: true, field: 'daily_fat')) {
      setState(() {});
      _revealScrollTarget(_errorField);
      return;
    }
    final repositories = ProfileRepositoryScope.maybeOf(context);
    final userId = repositories?.fitnessProfile.currentUserId;
    if (repositories == null ||
        userId == null ||
        repositories.profile.currentUserId != userId ||
        repositories.fitnessTargets.currentUserId != userId) {
      setState(() {
        _error = 'Your signed-in session changed. Sign in again and retry.';
        _errorField = 'general';
      });
      _revealScrollTarget(null);
      return;
    }

    final oldProfile = _profile;
    final oldTargets = _targets;
    late final FitnessProfile nextProfile;
    late final FitnessTargets nextTargets;
    try {
      nextProfile = FitnessProfile(
        userId: userId,
        currentWeightKg: _currentKg,
        preferredWeightUnit: _unit!,
        activityLevel: oldProfile?.activityLevel,
        experienceLevel: oldProfile?.experienceLevel,
        goalCategory: _goal,
        createdAt: _profileVersion?.createdAt ?? oldProfile?.createdAt,
        updatedAt: _profileVersion?.updatedAt ?? oldProfile?.updatedAt,
      );
      nextTargets = FitnessTargets(
        userId: userId,
        currentWeightKg: _currentKg,
        targetWeightKg: _targetKg,
        dailyCalorieTarget: _optionalInt(_calories),
        dailyProteinTargetGrams: _optionalInt(_protein),
        dailyCarbohydrateTargetGrams: _optionalInt(_carbs),
        dailyFatTargetGrams: _optionalInt(_fat),
        createdAt: _targetsVersion?.createdAt ?? oldTargets?.createdAt,
        updatedAt: _targetsVersion?.updatedAt ?? oldTargets?.updatedAt,
      );
    } on ProfileValidationException catch (error) {
      setState(() {
        _error =
            'Please check ${error.field.replaceAll('_', ' ')}: ${error.message}';
        _errorField = switch (error.field) {
          'current_weight_kg' => 'current_weight',
          'target_weight_kg' => 'target_weight',
          'daily_calorie_target' => 'daily_calories',
          'daily_protein_target_grams' => 'daily_protein',
          'daily_carbohydrate_target_grams' => 'daily_carbohydrates',
          'daily_fat_target_grams' => 'daily_fat',
          _ => 'general',
        };
      });
      _revealScrollTarget(_errorField == 'general' ? null : _errorField);
      return;
    }

    final profileChanged =
        oldProfile == null ||
        !_weightsEqualKg(
          oldProfile.currentWeightKg,
          nextProfile.currentWeightKg,
        ) ||
        oldProfile.preferredWeightUnit != nextProfile.preferredWeightUnit ||
        oldProfile.goalCategory != nextProfile.goalCategory;
    final targetHasUserValues =
        _targetKg != null ||
        _optionalInt(_calories) != null ||
        _optionalInt(_protein) != null ||
        _optionalInt(_carbs) != null ||
        _optionalInt(_fat) != null;
    final targetsChanged = oldTargets == null
        ? targetHasUserValues ||
              !_weightsEqualKg(nextTargets.currentWeightKg, _effectiveCurrentKg)
        : !_weightsEqualKg(
                oldTargets.currentWeightKg,
                nextTargets.currentWeightKg,
              ) ||
              !_weightsEqualKg(
                oldTargets.targetWeightKg,
                nextTargets.targetWeightKg,
              ) ||
              oldTargets.dailyCalorieTarget != nextTargets.dailyCalorieTarget ||
              oldTargets.dailyProteinTargetGrams !=
                  nextTargets.dailyProteinTargetGrams ||
              oldTargets.dailyCarbohydrateTargetGrams !=
                  nextTargets.dailyCarbohydrateTargetGrams ||
              oldTargets.dailyFatTargetGrams != nextTargets.dailyFatTargetGrams;

    var profileSaved = false;
    setState(() {
      _saving = true;
      _error = null;
      _errorField = null;
      _success = null;
      _blockedNavigationMessage = null;
    });
    try {
      if (profileChanged) {
        final result = await repositories.fitnessProfile.saveFitnessProfile(
          nextProfile,
        );
        if (result case ProfileDataFailure<FitnessProfile>(:final kind)) {
          throw _GoalsFailure(
            _failureMessage(kind, 'fitness profile'),
            reloadRequired: kind == ProfileFailureKind.conflict,
            field: 'profile',
          );
        }
        if (result is! ProfileDataSuccess<FitnessProfile>) {
          throw const _GoalsFailure(
            'Your fitness goal could not be saved. Please retry.',
            field: 'profile',
          );
        }
        _profile = result.value;
        _profileVersion = result.value;
        profileSaved = true;
        if (mounted) {
          StepNotificationCoordinatorScope.refreshMetricsIfPresent(context);
        }
      }
      if (targetsChanged) {
        if (repositories.fitnessProfile.currentUserId != userId ||
            repositories.profile.currentUserId != userId ||
            repositories.fitnessTargets.currentUserId != userId) {
          throw const _GoalsFailure(
            'Your signed-in session changed while saving. Sign in again and retry.',
            field: 'general',
          );
        }
        final result = await repositories.fitnessTargets.saveFitnessTargets(
          nextTargets,
        );
        if (result case ProfileDataFailure<FitnessTargets>(:final kind)) {
          throw _GoalsFailure(
            profileSaved
                ? 'Your fitness goal was saved, but targets were not: ${_failureMessage(kind, 'targets')}'
                : _failureMessage(kind, 'targets'),
            reloadRequired: kind == ProfileFailureKind.conflict,
            field: 'targets',
          );
        }
        if (result is! ProfileDataSuccess<FitnessTargets>) {
          throw const _GoalsFailure(
            'Your fitness goal may be saved, but targets were not. Retry to finish saving.',
            field: 'targets',
          );
        }
        _targets = result.value;
        _targetsVersion = result.value;
      }
      if (!mounted) return;
      setState(() {
        _editing = false;
        _saving = false;
        _errorField = null;
        _blockedNavigationMessage = null;
        _success = 'Fitness goals and targets saved.';
      });
      await _load();
      if (mounted) {
        setState(() {
          _editing = false;
          _blockedNavigationMessage = null;
          _success = _loadFailed ? null : 'Fitness goals and targets saved.';
        });
        _revealScrollTarget(null);
      }
    } on _GoalsFailure catch (failure) {
      if (mounted) {
        setState(() {
          _saving = false;
          _blockedNavigationMessage = null;
          _error = failure.message;
          _errorField = failure.field;
          _reloadRequired = failure.reloadRequired;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _blockedNavigationMessage = null;
          _error = profileSaved
              ? 'Your fitness goal was saved, but targets could not be saved. Check your connection and retry.'
              : 'We could not save your goals. Check your connection and retry.';
          _errorField = profileSaved ? 'targets' : 'profile';
        });
      }
    }
  }

  Future<void> _reloadLatest() async {
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        insetPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.lg,
        ),
        title: const Text('Reload latest goals?'),
        content: const Text(
          'This replaces your current form with the latest saved goal and targets. Unsaved edits will be lost.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep editing'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Reload'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;
    setState(() {
      _editing = false;
      _reloading = true;
      _blockedNavigationMessage = null;
    });
    try {
      await _load();
    } finally {
      if (mounted) {
        setState(() {
          _reloading = false;
          _blockedNavigationMessage = null;
        });
      }
    }
  }

  int? _optionalInt(TextEditingController controller) =>
      controller.text.trim().isEmpty ? null : int.parse(controller.text.trim());

  String _goalLabel(FitnessGoalCategory? goal) => switch (goal) {
    FitnessGoalCategory.loseWeight => 'Lose weight',
    FitnessGoalCategory.gainMuscle => 'Gain muscle',
    FitnessGoalCategory.maintainWeight => 'Maintain weight',
    FitnessGoalCategory.improveGeneralFitness => 'Improve general fitness',
    null => 'Not set',
  };

  String _weightLabel(double? kilograms) {
    if (kilograms == null) return 'Not set';
    final pounds = _unit == WeightUnit.lb;
    final value = pounds ? poundsFromKilograms(kilograms) : kilograms;
    return '${formatProfileMeasurement(value, fractionDigits: 2)} ${pounds ? 'lb' : 'kg'}';
  }

  bool get _hasWeightError =>
      !_loadFailed &&
      _error != null &&
      const {
        'weight_unit',
        'current_weight',
        'target_weight',
      }.contains(_errorField);

  bool get _hasNutritionError =>
      !_loadFailed &&
      _error != null &&
      const {
        'daily_calories',
        'daily_protein',
        'daily_carbohydrates',
        'daily_fat',
        'targets',
      }.contains(_errorField);

  bool get _hasGeneralError =>
      !_loadFailed && _error != null && !_hasWeightError && !_hasNutritionError;

  Widget _sectionErrorBanner({bool includeReload = false}) => Padding(
    padding: const EdgeInsets.only(top: AppSpacing.md),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _GoalsErrorBanner(
          messageKey: const Key('goals_error'),
          message: _error!,
        ),
        if (includeReload && _reloadRequired) ...[
          const SizedBox(height: AppSpacing.xs),
          Align(
            alignment: Alignment.centerLeft,
            child: AppActionButton(
              key: const Key('goals_reload_latest'),
              label: 'Reload latest goals',
              leadingIcon: Icons.sync,
              variant: AppButtonVariant.text,
              onPressed: _saving || _reloading ? null : _reloadLatest,
            ),
          ),
        ],
      ],
    ),
  );

  Widget _value(String title, String? value) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final trimmed = value?.trim();
    final isEmpty = trimmed == null || trimmed.isEmpty || trimmed == 'Not set';
    return SizedBox(
      width: double.infinity,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs + 2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              isEmpty ? 'Not set' : trimmed,
              style: theme.textTheme.bodyLarge?.copyWith(
                color: isEmpty ? colors.onSurfaceVariant : colors.onSurface,
                fontStyle: isEmpty ? FontStyle.italic : null,
                fontFeatures: isEmpty
                    ? null
                    : const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _field(
    String label,
    TextEditingController controller, {
    String? keyName,
    bool decimal = false,
    String? suffixText,
    String? helperText,
    String? errorText,
    ValueChanged<String>? onChanged,
  }) {
    final input = TextFormField(
      key: keyName == null ? null : Key(keyName),
      controller: controller,
      enabled: !_saving,
      keyboardType: decimal
          ? const TextInputType.numberWithOptions(decimal: true)
          : TextInputType.number,
      onChanged: onChanged,
      decoration: InputDecoration(
        labelText: label,
        suffixText: suffixText,
        helperText: helperText,
        helperMaxLines: 4,
        errorText: errorText,
        errorMaxLines: 3,
      ),
    );
    final targetKey = keyName == null ? null : _scrollTargets[keyName];
    return targetKey == null
        ? input
        : KeyedSubtree(key: targetKey, child: input);
  }

  DropdownMenuItem<T> _item<T>(T value, String label) =>
      DropdownMenuItem(value: value, child: Text(label));
  Widget _select<T>({
    required String label,
    required T? value,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?> onChanged,
    String? keyName,
    String? helperText,
    String? errorText,
  }) {
    final dropdown = DropdownButtonFormField<T>(
      key: keyName == null ? null : Key(keyName),
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: label,
        helperText: helperText,
        helperMaxLines: 4,
        errorText: errorText,
        errorMaxLines: 3,
      ),
      items: items,
      onChanged: _saving ? null : onChanged,
    );
    final targetKey = keyName == null ? null : _scrollTargets[keyName];
    return targetKey == null
        ? dropdown
        : KeyedSubtree(key: targetKey, child: dropdown);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final brand =
        theme.extension<AppBrandColors>() ??
        (isDark ? AppBrandColors.dark : AppBrandColors.light);
    final successColor =
        theme.extension<AppSemanticColors>()?.success ?? colors.primary;
    final hasSavedFeedback =
        _success != null && !_editing && !_loadFailed && !_hasGeneralError;
    final goalLabel = _goalLabel(_profile?.goalCategory);
    final weightUnitLabel = _unit == WeightUnit.lb
        ? 'lb'
        : _unit == WeightUnit.kg
        ? 'kg'
        : null;
    final weightUnitDescription = weightUnitLabel ?? 'kg or lb';

    return PopScope(
      canPop:
          _allowPop ||
          (!_saving && !_reloading && (!_editing || !_hasChanges())),
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _handlePop();
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Fitness goals & targets')),
        body: SafeArea(
          child: _loading && !_hasLoadedData
              ? const Padding(
                  padding: EdgeInsets.symmetric(vertical: AppSpacing.xxl),
                  child: Center(
                    child: AppLoadingIndicator(
                      key: Key('goals_loading'),
                      presentation: LoadingPresentation.page,
                      message: 'Loading fitness goals…',
                    ),
                  ),
                )
              : _loadFailed && !_hasLoadedData
              ? SingleChildScrollView(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: AppSizes.pageContentReading,
                      ),
                      child: AppCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _GoalsErrorBanner(
                              messageKey: const Key('goals_error'),
                              message: _error ?? 'We could not load your goals. Check your connection and retry.',
                            ),
                            const SizedBox(height: AppSpacing.md),
                            AppActionButton(
                              key: const Key('goals_retry_load'),
                              label: 'Retry loading goals',
                              leadingIcon: Icons.refresh,
                              variant: AppButtonVariant.secondary,
                              expand: true,
                              onPressed: _loading ? null : _load,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                )
              : SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: AppSizes.pageContentReading,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          AmbientMotionHost(
                            key: const Key('fitness_goals_intro_motion_host'),
                            visible: widget.visible,
                            duration: hasSavedFeedback
                                ? FitTrackMotion.ambientPulse
                                : FitTrackMotion.ambientDrift,
                            isolateRepaint: false,
                            builder: (context, sharedProgress) =>
                                FitTrackAmbientBackdrop(
                                  key: const Key(
                                    'fitness_goals_intro_motion_backdrop',
                                  ),
                                  progress: sharedProgress,
                                  primaryStyle:
                                      FitTrackAmbientStyle.animatedGradient,
                                  secondaryStyle: hasSavedFeedback
                                      ? FitTrackAmbientStyle.energyPulse
                                      : null,
                                  gradientColors: hasSavedFeedback
                                      ? [
                                          successColor.withValues(
                                            alpha: isDark ? 0.28 : 0.16,
                                          ),
                                          colors.primary.withValues(
                                            alpha: isDark ? 0.24 : 0.14,
                                          ),
                                          brand.electricLime.withValues(
                                            alpha: isDark ? 0.14 : 0.08,
                                          ),
                                        ]
                                      : [
                                          colors.primary.withValues(
                                            alpha: isDark ? 0.28 : 0.14,
                                          ),
                                          colors.secondary.withValues(
                                            alpha: isDark ? 0.22 : 0.12,
                                          ),
                                          brand.electricLime.withValues(
                                            alpha: isDark ? 0.12 : 0.06,
                                          ),
                                        ],
                                  accentColor: hasSavedFeedback
                                      ? successColor
                                      : colors.primary,
                                  intensity: hasSavedFeedback ? 0.48 : 0.32,
                                  opacity: isDark
                                      ? (hasSavedFeedback ? 0.17 : 0.12)
                                      : (hasSavedFeedback ? 0.11 : 0.07),
                                  borderRadius: BorderRadius.circular(
                                    AppRadii.control,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: AppSpacing.md,
                                    vertical: AppSpacing.sm,
                                  ),
                                  visible: widget.visible,
                                  child: Text(
                                    'Set goals that are right for you. Targets are optional and entered by you.',
                                    style: theme.textTheme.bodyLarge,
                                  ),
                                ),
                          ),
                          KeyedSubtree(
                            key: _topFeedbackKey,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (_blockedNavigationMessage != null)
                                  Padding(
                                    padding: const EdgeInsets.only(
                                      top: AppSpacing.md,
                                    ),
                                    child: Semantics(
                                      key: const Key(
                                        'goals_blocked_navigation_notice',
                                      ),
                                      container: true,
                                      liveRegion: true,
                                      label: _blockedNavigationMessage,
                                      child: ExcludeSemantics(
                                        child: DecoratedBox(
                                          decoration: BoxDecoration(
                                            color: colors.primaryContainer,
                                            borderRadius: BorderRadius.circular(
                                              AppRadii.control,
                                            ),
                                          ),
                                          child: Padding(
                                            padding: const EdgeInsets.all(
                                              AppSpacing.sm,
                                            ),
                                            child: Row(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Icon(
                                                  Icons.info_outline,
                                                  size: AppIconSizes.standard,
                                                  color:
                                                      colors.onPrimaryContainer,
                                                ),
                                                const SizedBox(
                                                  width: AppSpacing.xs,
                                                ),
                                                Expanded(
                                                  child: Text(
                                                    _blockedNavigationMessage!,
                                                    style: theme
                                                        .textTheme
                                                        .bodyMedium
                                                        ?.copyWith(
                                                          color: colors
                                                              .onPrimaryContainer,
                                                        ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                if (_success != null)
                                  Padding(
                                    padding: const EdgeInsets.only(
                                      top: AppSpacing.md,
                                    ),
                                    child: Semantics(
                                      key: const Key('goals_status_success'),
                                      container: true,
                                      liveRegion: true,
                                      label: _success,
                                      child: ExcludeSemantics(
                                        child: Row(
                                          children: [
                                            Icon(
                                              Icons.check_circle_outline,
                                              size: AppIconSizes.standard,
                                              color: successColor,
                                            ),
                                            const SizedBox(
                                              width: AppSpacing.xs,
                                            ),
                                            Expanded(
                                              child: Text(
                                                _success!,
                                                style: theme
                                                    .textTheme
                                                    .bodyMedium
                                                    ?.copyWith(
                                                      color: successColor,
                                                    ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                if (_loadFailed && _error != null) ...[
                                  const SizedBox(height: AppSpacing.md),
                                  _GoalsErrorBanner(
                                    messageKey: const Key('goals_error'),
                                    message: _error!,
                                  ),
                                  const SizedBox(height: AppSpacing.xs),
                                  Align(
                                    alignment: Alignment.centerLeft,
                                    child: AppActionButton(
                                      key: const Key('goals_retry_load'),
                                      label: 'Retry loading goals',
                                      leadingIcon: Icons.refresh,
                                      variant: AppButtonVariant.text,
                                      onPressed: _loading ? null : _load,
                                    ),
                                  ),
                                ] else if (_hasGeneralError)
                                  _sectionErrorBanner(includeReload: true),
                              ],
                            ),
                          ),
                          const SizedBox(height: AppSpacing.md),
                          AppCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                const SectionHeader(title: 'Fitness goal'),
                                const SizedBox(height: AppSpacing.sm),
                                if (!_editing)
                                  _value('Selected goal', goalLabel)
                                else
                                  _select<FitnessGoalCategory>(
                                    label: 'Goal category (optional)',
                                    value: _goal,
                                    keyName: 'goal_category',
                                    onChanged: (value) => setState(() {
                                      _goal = value;
                                      if (!_reloadRequired &&
                                          _errorField == 'profile') {
                                        _error = null;
                                        _errorField = null;
                                      }
                                    }),
                                    items: [
                                      const DropdownMenuItem<
                                        FitnessGoalCategory
                                      >(value: null, child: Text('Not set')),
                                      for (final goal
                                          in FitnessGoalCategory.values)
                                        _item(goal, _goalLabel(goal)),
                                    ],
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(height: AppSpacing.md),
                          AppCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                const SectionHeader(title: 'Weight targets'),
                                const SizedBox(height: AppSpacing.xs),
                                _GoalsNoticeBox(
                                  key: const Key(
                                    'profile_weight_legacy_notice',
                                  ),
                                  message: 'Profile weight values are separate from Weight Management records and goals; they are not synchronized.',
                                ),
                                const SizedBox(height: AppSpacing.sm),
                                if (!_editing) ...[
                                  _value(
                                    'Current weight',
                                    _weightLabel(_effectiveCurrentKg),
                                  ),
                                  _value(
                                    'Target weight',
                                    _weightLabel(_targets?.targetWeightKg),
                                  ),
                                  _value(
                                    'Preferred unit',
                                    _unit == null
                                        ? 'Not set'
                                        : _unit == WeightUnit.kg
                                        ? 'Kilograms (kg)'
                                        : 'Pounds (lb)',
                                  ),
                                ] else ...[
                                  _select<WeightUnit>(
                                    label: 'Preferred weight unit',
                                    value: _unit,
                                    keyName: 'weight_unit',
                                    errorText: _errorField == 'weight_unit'
                                        ? _error
                                        : null,
                                    onChanged: _changeUnit,
                                    items: [
                                      _item(WeightUnit.kg, 'Kilograms (kg)'),
                                      _item(WeightUnit.lb, 'Pounds (lb)'),
                                    ],
                                  ),
                                  const SizedBox(height: AppSpacing.md),
                                  _field(
                                    'Profile current weight (optional)',
                                    _currentWeight,
                                    keyName: 'current_weight',
                                    decimal: true,
                                    suffixText: weightUnitLabel,
                                    helperText:
                                        'Optional. Enter a value above 0 and up to 9,999,999.99 $weightUnitDescription.',
                                    errorText: _errorField == 'current_weight'
                                        ? _error
                                        : null,
                                    onChanged: (_) => setState(() {
                                      _currentWeightDirty = true;
                                      _currentWeightEditUnit = _unit;
                                      _clearFieldError(
                                        'current_weight',
                                        section: 'profile',
                                      );
                                    }),
                                  ),
                                  const SizedBox(height: AppSpacing.md),
                                  _field(
                                    'Profile target weight (optional)',
                                    _targetWeight,
                                    keyName: 'target_weight',
                                    decimal: true,
                                    suffixText: weightUnitLabel,
                                    helperText:
                                        'Optional. Enter a value above 0 and up to 9,999,999.99 $weightUnitDescription.',
                                    errorText: _errorField == 'target_weight'
                                        ? _error
                                        : null,
                                    onChanged: (_) => setState(() {
                                      _targetWeightDirty = true;
                                      _targetWeightEditUnit = _unit;
                                      _clearFieldError(
                                        'target_weight',
                                        section: 'targets',
                                      );
                                    }),
                                  ),
                                  if (_hasWeightError && _reloadRequired)
                                    _sectionErrorBanner(includeReload: true),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(height: AppSpacing.md),
                          AppCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                const SectionHeader(
                                  title: 'Profile nutrition targets',
                                ),
                                const SizedBox(height: AppSpacing.sm),
                                Text(
                                  'Stored with Fitness Targets and separate from Home daily nutrition progress. Use Daily nutrition goals to update Home progress.',
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                                const SizedBox(height: AppSpacing.sm),
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: OutlinedButton.icon(
                                    key: const Key(
                                      'fitness_targets_manage_home_nutrition_goals',
                                    ),
                                    style: OutlinedButton.styleFrom(
                                      minimumSize: const Size(
                                        AppSizes.minimumTapTarget,
                                        AppSizes.buttonHeight,
                                      ),
                                    ),
                                    onPressed: _editing || _saving
                                        ? null
                                        : () => Navigator.of(context).push<void>(
                                            MaterialPageRoute<void>(
                                              builder: (_) => NutritionGoalsPage(
                                                repository:
                                                    FoodRepositoryScope.goalsOf(
                                                      context,
                                                    ),
                                              ),
                                            ),
                                          ),
                                    icon: const ExcludeSemantics(
                                      child: Icon(
                                        Icons.restaurant_outlined,
                                        size: AppIconSizes.standard,
                                      ),
                                    ),
                                    label: const Text(
                                      'Manage Home daily nutrition goals',
                                    ),
                                  ),
                                ),
                                const SizedBox(height: AppSpacing.sm),
                                if (!_editing) ...[
                                  _value(
                                    'Calories',
                                    _targets?.dailyCalorieTarget == null
                                        ? 'Not set'
                                        : '${_targets!.dailyCalorieTarget} kcal',
                                  ),
                                  _value(
                                    'Protein',
                                    _targets?.dailyProteinTargetGrams == null
                                        ? 'Not set'
                                        : '${_targets!.dailyProteinTargetGrams} g',
                                  ),
                                  _value(
                                    'Carbohydrates',
                                    _targets?.dailyCarbohydrateTargetGrams ==
                                            null
                                        ? 'Not set'
                                        : '${_targets!.dailyCarbohydrateTargetGrams} g',
                                  ),
                                  _value(
                                    'Fat',
                                    _targets?.dailyFatTargetGrams == null
                                        ? 'Not set'
                                        : '${_targets!.dailyFatTargetGrams} g',
                                  ),
                                ] else ...[
                                  _field(
                                    'Daily calories (kcal, optional)',
                                    _calories,
                                    keyName: 'daily_calories',
                                    suffixText: 'kcal',
                                    helperText: 'Optional. Enter a whole number of 1 or more.',
                                    errorText: _errorField == 'daily_calories'
                                        ? _error
                                        : null,
                                    onChanged: (_) => setState(
                                      () => _clearFieldError(
                                        'daily_calories',
                                        section: 'targets',
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: AppSpacing.md),
                                  _field(
                                    'Protein (grams, optional)',
                                    _protein,
                                    keyName: 'daily_protein',
                                    suffixText: 'g',
                                    helperText: 'Optional. Enter a whole number of 0 or more.',
                                    errorText: _errorField == 'daily_protein'
                                        ? _error
                                        : null,
                                    onChanged: (_) => setState(
                                      () => _clearFieldError(
                                        'daily_protein',
                                        section: 'targets',
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: AppSpacing.md),
                                  _field(
                                    'Carbohydrates (grams, optional)',
                                    _carbs,
                                    keyName: 'daily_carbohydrates',
                                    suffixText: 'g',
                                    helperText: 'Optional. Enter a whole number of 0 or more.',
                                    errorText:
                                        _errorField == 'daily_carbohydrates'
                                        ? _error
                                        : null,
                                    onChanged: (_) => setState(
                                      () => _clearFieldError(
                                        'daily_carbohydrates',
                                        section: 'targets',
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: AppSpacing.md),
                                  _field(
                                    'Fat (grams, optional)',
                                    _fat,
                                    keyName: 'daily_fat',
                                    suffixText: 'g',
                                    helperText: 'Optional. Enter a whole number of 0 or more.',
                                    errorText: _errorField == 'daily_fat'
                                        ? _error
                                        : null,
                                    onChanged: (_) => setState(
                                      () => _clearFieldError(
                                        'daily_fat',
                                        section: 'targets',
                                      ),
                                    ),
                                  ),
                                ],
                                if (_hasNutritionError)
                                  _sectionErrorBanner(includeReload: true),
                              ],
                            ),
                          ),
                          const SizedBox(height: AppSpacing.md),
                          if (_editing)
                            LayoutBuilder(
                              builder: (context, constraints) {
                                final vertical =
                                    constraints.maxWidth < 380 ||
                                    MediaQuery.textScalerOf(context).scale(14) >
                                        18;
                                final cancel = AppActionButton(
                                  key: const Key('goals_cancel'),
                                  label: 'Cancel',
                                  variant: AppButtonVariant.secondary,
                                  expand: vertical,
                                  onPressed: _saving || _reloading
                                      ? null
                                      : _cancel,
                                );
                                final save = AppActionButton(
                                  key: const Key('goals_save'),
                                  label: _saving ? 'Saving…' : 'Save changes',
                                  variant: AppButtonVariant.primary,
                                  isLoading: _saving,
                                  expand: vertical,
                                  onPressed: _saving ? null : _save,
                                );
                                if (vertical) {
                                  return Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      cancel,
                                      const SizedBox(height: AppSpacing.sm),
                                      save,
                                    ],
                                  );
                                }
                                return Row(
                                  children: [
                                    Expanded(child: cancel),
                                    const SizedBox(width: AppSpacing.md),
                                    Expanded(child: save),
                                  ],
                                );
                              },
                            )
                          else
                            AppActionButton(
                              key: const Key('goals_edit'),
                              label: 'Edit goals and targets',
                              leadingIcon: Icons.edit_outlined,
                              variant: AppButtonVariant.primary,
                              expand: true,
                              onPressed: _loadFailed || _loading || _saving
                                  ? null
                                  : () => setState(() {
                                      _fillForm();
                                      _editing = true;
                                      _error = null;
                                      _errorField = null;
                                      _reloadRequired = false;
                                      _success = null;
                                    }),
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
}

class _GoalsErrorBanner extends StatelessWidget {
  const _GoalsErrorBanner({required this.message, this.messageKey});

  final String message;
  final Key? messageKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Semantics(
      key: messageKey,
      container: true,
      liveRegion: true,
      label: message,
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.errorContainer,
            borderRadius: BorderRadius.circular(AppRadii.control),
          ),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.error_outline,
                  size: AppIconSizes.standard,
                  color: colors.onErrorContainer,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    message,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onErrorContainer,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _GoalsNoticeBox extends StatelessWidget {
  const _GoalsNoticeBox({required this.message, super.key});

  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(AppRadii.control),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.6)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.sm),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              Icons.info_outline,
              size: AppIconSizes.small,
              color: colors.onSurfaceVariant,
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                message,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GoalsFailure implements Exception {
  const _GoalsFailure(
    this.message, {
    this.reloadRequired = false,
    this.field = 'general',
  });
  final String message;
  final bool reloadRequired;
  final String field;
}
