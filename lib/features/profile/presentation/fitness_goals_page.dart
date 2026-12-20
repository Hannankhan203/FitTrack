import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../shared/widgets/app_card.dart';
import '../../nutrition/presentation/food_repository_scope.dart';
import '../../nutrition/presentation/nutrition_goals_page.dart';
import '../domain/fitness_profile.dart';
import '../domain/fitness_targets.dart';
import '../domain/profile_data_result.dart';
import '../domain/profile_unit_conversion.dart';
import '../domain/profile_values.dart';
import 'profile_repository_scope.dart';

/// Lets the authenticated user manage their manually chosen goal and targets.
class FitnessGoalsPage extends StatefulWidget {
  const FitnessGoalsPage({super.key});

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
  String? _success;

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
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadFailed = true;
          _error =
              'We could not load your goals. Check your connection and retry.';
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
    try {
      final text = controller.text.trim();
      final value = text.isEmpty
          ? null
          : profilePositiveNumber(
              double.parse(text),
              current ? 'current_weight' : 'target_weight',
            );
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
      _error = error.message;
    } on FormatException catch (error) {
      _error = error.message.isEmpty ? 'Enter a valid weight.' : error.message;
    } catch (_) {
      _error = 'Enter a valid weight.';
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
      _error = null;
    });
  }

  bool _readInteger(
    TextEditingController controller,
    String label, {
    required bool allowZero,
  }) {
    if (controller.text.trim().isEmpty) return true;
    final value = int.tryParse(controller.text.trim());
    if (value == null || value < (allowZero ? 0 : 1)) {
      _error = allowZero
          ? '$label must be a whole number of zero or more, or left blank.'
          : '$label must be a positive whole number, or left blank.';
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
      return (value - baseline).abs() > 1e-6;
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
        _calories.text.trim() !=
            (targets?.dailyCalorieTarget?.toString() ?? '') ||
        _protein.text.trim() !=
            (targets?.dailyProteinTargetGrams?.toString() ?? '') ||
        _carbs.text.trim() !=
            (targets?.dailyCarbohydrateTargetGrams?.toString() ?? '') ||
        _fat.text.trim() != (targets?.dailyFatTargetGrams?.toString() ?? '');
  }

  Future<void> _cancel() async {
    if (_hasChanges()) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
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
      _reloadRequired = false;
    });
  }

  Future<void> _handlePop() async {
    if (_saving || _allowPop) return;
    if (_editing && _hasChanges()) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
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
              child: const Text('Discard and leave'),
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
    if (_saving) return;
    if (_unit == null) {
      setState(() => _error = 'Choose a preferred weight unit before saving.');
      return;
    }
    if (_currentWeightDirty && !_captureWeight(_currentWeight, current: true) ||
        _targetWeightDirty && !_captureWeight(_targetWeight, current: false)) {
      setState(() {});
      return;
    }
    if (!_readInteger(_calories, 'Daily calories', allowZero: false) ||
        !_readInteger(_protein, 'Protein', allowZero: true) ||
        !_readInteger(_carbs, 'Carbohydrates', allowZero: true) ||
        !_readInteger(_fat, 'Fat', allowZero: true)) {
      setState(() {});
      return;
    }
    final repositories = ProfileRepositoryScope.maybeOf(context);
    final userId = repositories?.fitnessProfile.currentUserId;
    if (repositories == null ||
        userId == null ||
        repositories.profile.currentUserId != userId ||
        repositories.fitnessTargets.currentUserId != userId) {
      setState(
        () =>
            _error = 'Your signed-in session changed. Sign in again and retry.',
      );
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
      setState(
        () => _error =
            'Please check ${error.field.replaceAll('_', ' ')}: ${error.message}',
      );
      return;
    }

    final profileChanged =
        oldProfile == null ||
        oldProfile.currentWeightKg != nextProfile.currentWeightKg ||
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
              nextTargets.currentWeightKg != _effectiveCurrentKg
        : oldTargets.currentWeightKg != nextTargets.currentWeightKg ||
              oldTargets.targetWeightKg != nextTargets.targetWeightKg ||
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
      _success = null;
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
          );
        }
        if (result is! ProfileDataSuccess<FitnessProfile>) {
          throw const _GoalsFailure(
            'Your fitness goal could not be saved. Please retry.',
          );
        }
        _profileVersion = result.value;
        profileSaved = true;
      }
      if (targetsChanged) {
        if (repositories.fitnessProfile.currentUserId != userId ||
            repositories.profile.currentUserId != userId ||
            repositories.fitnessTargets.currentUserId != userId) {
          throw const _GoalsFailure(
            'Your signed-in session changed while saving. Sign in again and retry.',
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
          );
        }
        if (result is! ProfileDataSuccess<FitnessTargets>) {
          throw const _GoalsFailure(
            'Your fitness goal may be saved, but targets were not. Retry to finish saving.',
          );
        }
        _targetsVersion = result.value;
      }
      if (!mounted) return;
      setState(() {
        _profile = nextProfile;
        if (targetsChanged) _targets = nextTargets;
        _editing = false;
        _saving = false;
        _success = 'Fitness goals and targets saved.';
      });
      await _load();
      if (mounted) {
        setState(() {
          _editing = false;
          _success = 'Fitness goals and targets saved.';
        });
      }
    } on _GoalsFailure catch (failure) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = failure.message;
          _reloadRequired = failure.reloadRequired;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = profileSaved
              ? 'Your fitness goal was saved, but targets could not be saved. Check your connection and retry.'
              : 'We could not save your goals. Check your connection and retry.';
        });
      }
    }
  }

  Future<void> _reloadLatest() async {
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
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
    setState(() => _editing = false);
    await _load();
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

  Widget _value(String title, String value) => ListTile(
    contentPadding: EdgeInsets.zero,
    dense: true,
    title: Text(title),
    subtitle: Text(value.isEmpty ? 'Not set' : value),
  );

  Widget _field(
    String label,
    TextEditingController controller, {
    String? keyName,
    bool decimal = false,
    ValueChanged<String>? onChanged,
  }) => TextFormField(
    key: keyName == null ? null : Key(keyName),
    controller: controller,
    enabled: !_saving,
    keyboardType: decimal
        ? const TextInputType.numberWithOptions(decimal: true)
        : TextInputType.number,
    onChanged: onChanged,
    decoration: InputDecoration(
      labelText: label,
      border: const OutlineInputBorder(),
    ),
  );

  DropdownMenuItem<T> _item<T>(T value, String label) =>
      DropdownMenuItem(value: value, child: Text(label));
  Widget _select<T>({
    required String label,
    required T? value,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?> onChanged,
    String? keyName,
  }) => DropdownButtonFormField<T>(
    key: keyName == null ? null : Key(keyName),
    initialValue: value,
    isExpanded: true,
    decoration: InputDecoration(
      labelText: label,
      border: const OutlineInputBorder(),
    ),
    items: items,
    onChanged: _saving ? null : onChanged,
  );

  @override
  Widget build(BuildContext context) {
    final goalLabel = _goalLabel(_profile?.goalCategory);
    return PopScope(
      canPop: _allowPop || (!_saving && (!_editing || !_hasChanges())),
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _handlePop();
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Fitness goals & targets')),
        body: SafeArea(
          child: _loading && !_hasLoadedData
              ? const Center(child: CircularProgressIndicator())
              : _loadFailed && !_hasLoadedData
              ? SingleChildScrollView(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 600),
                      child: AppCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Semantics(
                              key: const Key('goals_error'),
                              container: true,
                              liveRegion: true,
                              label:
                                  _error ??
                                  'We could not load your goals. Check your connection and retry.',
                              child: ExcludeSemantics(
                                child: Text(
                                  _error ??
                                      'We could not load your goals. Check your connection and retry.',
                                  style: TextStyle(
                                    color: Theme.of(context).colorScheme.error,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: AppSpacing.md),
                            TextButton.icon(
                              key: const Key('goals_retry_load'),
                              onPressed: _loading ? null : _load,
                              icon: const Icon(Icons.refresh),
                              label: const Text('Retry loading goals'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                )
              : SingleChildScrollView(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 600),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            'Set goals that are right for you. Targets are optional and entered by you.',
                            style: Theme.of(context).textTheme.bodyLarge,
                          ),
                          const SizedBox(height: AppSpacing.lg),
                          AppCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                  'Fitness goal',
                                  style: Theme.of(context).textTheme.titleLarge,
                                ),
                                const SizedBox(height: AppSpacing.sm),
                                if (!_editing)
                                  _value('Selected goal', goalLabel)
                                else
                                  _select<FitnessGoalCategory>(
                                    label: 'Goal category (optional)',
                                    value: _goal,
                                    keyName: 'goal_category',
                                    onChanged: (value) =>
                                        setState(() => _goal = value),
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
                                Text(
                                  'Weight targets',
                                  style: Theme.of(context).textTheme.titleLarge,
                                ),
                                const SizedBox(height: AppSpacing.xs),
                                Text(
                                  'Profile weight values are separate from Weight Management records and goals; they are not synchronized.',
                                  style: Theme.of(context).textTheme.bodySmall,
                                  key: const Key(
                                    'profile_weight_legacy_notice',
                                  ),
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
                                    onChanged: (_) => setState(() {
                                      _currentWeightDirty = true;
                                      _currentWeightEditUnit = _unit;
                                    }),
                                  ),
                                  const SizedBox(height: AppSpacing.md),
                                  _field(
                                    'Profile target weight (optional)',
                                    _targetWeight,
                                    keyName: 'target_weight',
                                    decimal: true,
                                    onChanged: (_) => setState(() {
                                      _targetWeightDirty = true;
                                      _targetWeightEditUnit = _unit;
                                    }),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(height: AppSpacing.md),
                          AppCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                  'Profile nutrition targets',
                                  style: Theme.of(context).textTheme.titleLarge,
                                ),
                                const SizedBox(height: AppSpacing.sm),
                                Text(
                                  'These optional profile targets are stored with Fitness Targets. Home daily nutrition progress uses separate Daily Nutrition Goals, managed in Settings. Changes here do not update Home progress.',
                                  style: Theme.of(context).textTheme.bodyMedium,
                                ),
                                const SizedBox(height: AppSpacing.sm),
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: OutlinedButton.icon(
                                    key: const Key(
                                      'fitness_targets_manage_home_nutrition_goals',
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
                                    icon: const Icon(Icons.restaurant_outlined),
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
                                    onChanged: (_) => setState(() {}),
                                  ),
                                  const SizedBox(height: AppSpacing.md),
                                  _field(
                                    'Protein (grams, optional)',
                                    _protein,
                                    keyName: 'daily_protein',
                                    onChanged: (_) => setState(() {}),
                                  ),
                                  const SizedBox(height: AppSpacing.md),
                                  _field(
                                    'Carbohydrates (grams, optional)',
                                    _carbs,
                                    keyName: 'daily_carbohydrates',
                                    onChanged: (_) => setState(() {}),
                                  ),
                                  const SizedBox(height: AppSpacing.md),
                                  _field(
                                    'Fat (grams, optional)',
                                    _fat,
                                    keyName: 'daily_fat',
                                    onChanged: (_) => setState(() {}),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          if (_success != null)
                            Padding(
                              padding: const EdgeInsets.all(AppSpacing.sm),
                              child: Semantics(
                                key: const Key('goals_status_success'),
                                container: true,
                                liveRegion: true,
                                label: _success,
                                child: ExcludeSemantics(
                                  child: Text(
                                    _success!,
                                    style: TextStyle(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .primary,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          if (_error != null)
                            Padding(
                              padding: const EdgeInsets.all(AppSpacing.sm),
                              child: Semantics(
                                key: const Key('goals_error'),
                                container: true,
                                liveRegion: true,
                                label: _error,
                                child: ExcludeSemantics(
                                  child: Text(
                                    _error!,
                                    style: TextStyle(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .error,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          if (_loadFailed)
                            TextButton.icon(
                              key: const Key('goals_retry_load'),
                              onPressed: _loading ? null : _load,
                              icon: const Icon(Icons.refresh),
                              label: const Text('Retry loading goals'),
                            ),
                          if (_reloadRequired)
                            TextButton.icon(
                              key: const Key('goals_reload_latest'),
                              onPressed: _saving ? null : _reloadLatest,
                              icon: const Icon(Icons.sync),
                              label: const Text('Reload latest goals'),
                            ),
                          const SizedBox(height: AppSpacing.md),
                          if (_editing)
                            LayoutBuilder(
                              builder: (context, constraints) {
                                final vertical =
                                    constraints.maxWidth < 380 ||
                                    MediaQuery.textScalerOf(context).scale(14) >
                                        18;
                                final cancel = OutlinedButton(
                                  onPressed: _saving ? null : _cancel,
                                  child: const Text('Cancel'),
                                );
                                final save = FilledButton(
                                  key: const Key('goals_save'),
                                  onPressed: _saving ? null : _save,
                                  child: _saving
                                      ? const SizedBox.square(
                                          dimension: 18,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : const Text('Save changes'),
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
                            FilledButton.icon(
                              key: const Key('goals_edit'),
                              onPressed: _loadFailed || _loading || _saving
                                  ? null
                                  : () => setState(() {
                                      _fillForm();
                                      _editing = true;
                                      _error = null;
                                      _reloadRequired = false;
                                      _success = null;
                                    }),
                              icon: const Icon(Icons.edit_outlined),
                              label: const Text('Edit goals and targets'),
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

class _GoalsFailure implements Exception {
  const _GoalsFailure(this.message, {this.reloadRequired = false});
  final String message;
  final bool reloadRequired;
}
