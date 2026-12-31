import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/motion/ambient_ticker_controller.dart';
import '../../../core/motion/fit_track_motion.dart';
import '../../../core/theme/app_brand_colors.dart';
import '../../../core/theme/app_semantic_colors.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../shared/widgets/app_action_button.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_loading_indicator.dart';

import 'package:fittrack/core/motion/fit_track_ambient_backdrop.dart';

import '../../../shared/widgets/section_header.dart';
import '../../auth/domain/auth_session.dart';
import '../../auth/presentation/auth_repository_scope.dart';
import '../domain/fitness_profile.dart';
import '../domain/personal_profile.dart';
import '../domain/profile_data_result.dart';
import '../domain/profile_unit_conversion.dart';
import '../domain/profile_values.dart';
import 'fitness_goals_page.dart';
import '../../../core/motion/fit_track_entrance.dart';
import 'profile_repository_scope.dart';
import '../../weight/presentation/weight_management_page.dart';
import '../../weight/presentation/weight_repository_scope.dart';
import '../../settings/presentation/settings_page.dart';
import '../../steps/presentation/step_notification_coordinator_scope.dart';
import '../../nutrition/presentation/food_repository_scope.dart';
import '../../nutrition/presentation/nutrition_goals_page.dart';

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key, this.refreshVersion = 0, this.visible = true});

  final int refreshVersion;
  final bool visible;

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  final _name = TextEditingController();
  final _gender = TextEditingController();
  final _height = TextEditingController();
  final _feet = TextEditingController();
  final _inches = TextEditingController();
  final _weight = TextEditingController();
  bool _started = false;
  int _loadRevision = 0;
  bool _loading = true;
  bool _reloading = false;
  bool _loadFailed = false;
  bool _editing = false;
  bool _saving = false;
  bool _signingOut = false;
  bool _heightDirty = false;
  bool _weightDirty = false;
  bool _reloadRequired = false;
  bool _postSaveRefreshFailed = false;
  bool _allowPop = false;
  bool _handlingPop = false;
  final _signOutSectionKey = GlobalKey();
  String? _email;
  String? _error;
  String? _errorField;
  String? _signOutError;
  String? _success;
  PersonalProfile? _profile;
  FitnessProfile? _fitness;
  PersonalProfile? _profileVersion;
  FitnessProfile? _fitnessVersion;
  String? _originalAccountName;
  DateTime? _birthDate;
  String? _genderChoice;
  MeasurementSystem? _heightUnit;
  WeightUnit? _weightUnit;
  double? _heightCm;
  double? _weightKg;
  MeasurementSystem? _heightEditUnit;
  WeightUnit? _weightEditUnit;
  ActivityLevel? _activity;
  FitnessExperience? _experience;
  FitnessGoalCategory? _goal;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _load();
    }
  }

  @override
  void didUpdateWidget(covariant ProfilePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshVersion != widget.refreshVersion &&
        !_editing &&
        !_saving &&
        !_reloadRequired) {
      _load(preserveCurrent: true);
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _gender.dispose();
    _height.dispose();
    _feet.dispose();
    _inches.dispose();
    _weight.dispose();
    super.dispose();
  }

  Future<void> _load({
    bool preserveCurrent = false,
    bool preservePostSaveRefreshWarning = false,
  }) async {
    final revision = ++_loadRevision;
    final repositories = ProfileRepositoryScope.maybeOf(context);
    final auth = AuthRepositoryScope.controllerOf(context);
    final previousOwner = _profile?.userId;
    final keepCurrent =
        preserveCurrent &&
        previousOwner != null &&
        previousOwner == repositories?.profile.currentUserId &&
        previousOwner == repositories?.fitnessProfile.currentUserId;
    final keepPostSaveWarning =
        preservePostSaveRefreshWarning && keepCurrent && _success != null;
    setState(() {
      _loading = true;
      _loadFailed = false;
      _error = null;
      _errorField = null;
      _reloadRequired = false;
      _postSaveRefreshFailed = keepPostSaveWarning;
      if (!keepCurrent) {
        _email = null;
        _profile = null;
        _fitness = null;
        _profileVersion = null;
        _fitnessVersion = null;
        _originalAccountName = null;
        _signOutError = null;
        _success = null;
      }
    });
    try {
      if (repositories == null ||
          repositories.profile.currentUserId == null ||
          repositories.fitnessProfile.currentUserId !=
              repositories.profile.currentUserId) {
        throw const _ProfileUiFailure(
          'Your signed-in profile is unavailable. Sign in again and retry.',
        );
      }
      final accountFuture = auth.getAccountProfile();
      final profileFuture = repositories.profile.loadCurrentProfile();
      final fitnessFuture = repositories.fitnessProfile
          .loadCurrentFitnessProfile();
      final account = await accountFuture;
      final personal = await profileFuture;
      final fitness = await fitnessFuture;
      if (!mounted || revision != _loadRevision) return;
      final currentUserId = repositories.profile.currentUserId;
      if (currentUserId == null ||
          repositories.fitnessProfile.currentUserId != currentUserId) {
        throw const _ProfileUiFailure(
          'Your signed-in account changed while loading. Retry to load the current profile.',
        );
      }
      if (account case AuthAccountLoaded(:final profile)) {
        _email = profile.email;
        _originalAccountName = profile.fullName;
      } else if (account case AuthAccountFailed(:final failure)) {
        throw _ProfileUiFailure(failure.userMessage);
      }
      if (personal case ProfileDataSuccess<PersonalProfile?>(:final value)) {
        _profile = value;
        _profileVersion = value;
      } else if (personal case ProfileDataFailure<PersonalProfile?>(
        :final kind,
      )) {
        throw _ProfileUiFailure(_failureMessage(kind, 'personal profile'));
      } else {
        throw const _ProfileUiFailure(
          'We could not load your personal details. Please retry.',
        );
      }
      if (fitness case ProfileDataSuccess<FitnessProfile?>(:final value)) {
        _fitness = value;
        _fitnessVersion = value;
      } else if (fitness case ProfileDataFailure<FitnessProfile?>(
        :final kind,
      )) {
        throw _ProfileUiFailure(_failureMessage(kind, 'fitness profile'));
      } else {
        throw const _ProfileUiFailure(
          'We could not load your fitness details. Please retry.',
        );
      }
      if ((_profile != null &&
              _profile!.userId != repositories.profile.currentUserId) ||
          (_fitness != null &&
              _fitness!.userId != repositories.profile.currentUserId)) {
        _profile = null;
        _fitness = null;
        _profileVersion = null;
        _fitnessVersion = null;
        throw const _ProfileUiFailure(
          'The loaded profile does not match the signed-in account.',
        );
      }
      final ownerChanged =
          previousOwner != null && currentUserId != previousOwner;
      _fillForm();
      if (mounted) {
        setState(() {
          _loading = false;
          _postSaveRefreshFailed = false;
          if (ownerChanged) _success = null;
        });
      }
    } on _ProfileUiFailure catch (failure) {
      if (!mounted || revision != _loadRevision) return;
      final stillSameOwner =
          keepCurrent &&
          repositories?.profile.currentUserId == previousOwner &&
          repositories?.fitnessProfile.currentUserId == previousOwner;
      setState(() {
        _loading = false;
        _loadFailed = true;
        _error = failure.message;
        _postSaveRefreshFailed = stillSameOwner && keepPostSaveWarning;
        if (!stillSameOwner) {
          _email = null;
          _profile = null;
          _fitness = null;
          _profileVersion = null;
          _fitnessVersion = null;
          _originalAccountName = null;
          _success = null;
        }
      });
    } catch (_) {
      if (!mounted || revision != _loadRevision) return;
      final stillSameOwner =
          keepCurrent &&
          repositories?.profile.currentUserId == previousOwner &&
          repositories?.fitnessProfile.currentUserId == previousOwner;
      setState(() {
        _loading = false;
        _loadFailed = true;
        _error =
            'We could not load your profile. Check your connection and retry.';
        _postSaveRefreshFailed = stillSameOwner && keepPostSaveWarning;
        if (!stillSameOwner) {
          _email = null;
          _profile = null;
          _fitness = null;
          _profileVersion = null;
          _fitnessVersion = null;
          _originalAccountName = null;
          _success = null;
        }
      });
    }
  }

  void _fillForm() {
    final profile = _profile;
    final fitness = _fitness;
    _name.text = profile?.fullName ?? '';
    _birthDate = profile?.dateOfBirth;
    _genderChoice = profile?.gender;
    if (_genderChoice != null &&
        !const [
          'woman',
          'man',
          'nonbinary',
          'prefer_not_to_say',
        ].contains(_genderChoice)) {
      _gender.text = _genderChoice!;
      _genderChoice = 'self_describe';
    } else {
      _gender.clear();
    }
    _heightCm = profile?.heightCm;
    _heightUnit = profile?.preferredMeasurementUnit;
    _weightKg = fitness?.currentWeightKg;
    _weightUnit = fitness?.preferredWeightUnit;
    _activity = fitness?.activityLevel;
    _experience = fitness?.experienceLevel;
    _goal = fitness?.goalCategory;
    _height.clear();
    _feet.clear();
    _inches.clear();
    _weight.clear();
    if (_heightCm != null && _heightUnit != null) _showHeight();
    if (_weightKg != null && _weightUnit != null) _showWeight();
    _heightDirty = false;
    _weightDirty = false;
    _heightEditUnit = null;
    _weightEditUnit = null;
  }

  void _showHeight() {
    if (_heightCm == null) return;
    if (_heightUnit == MeasurementSystem.imperial) {
      final value = feetAndInchesFromCentimeters(_heightCm!);
      _feet.text = '${value.feet}';
      _inches.text = formatProfileMeasurement(value.inches, fractionDigits: 1);
    } else {
      _height.text = formatProfileMeasurement(_heightCm!, fractionDigits: 1);
    }
  }

  void _showWeight() {
    if (_weightKg == null) return;
    _weight.text = formatProfileMeasurement(
      _weightUnit == WeightUnit.lb
          ? poundsFromKilograms(_weightKg!)
          : _weightKg!,
      fractionDigits: 2,
    );
  }

  bool _captureHeight() {
    try {
      if (_heightUnit == MeasurementSystem.metric) {
        _heightCm = _height.text.trim().isEmpty
            ? null
            : profilePositiveNumber(
                double.parse(_height.text.trim()),
                'height_cm',
                maximum: 99999.99,
              );
      } else if (_heightUnit == MeasurementSystem.imperial) {
        _heightCm = _feet.text.trim().isEmpty && _inches.text.trim().isEmpty
            ? null
            : centimetersFromFeetAndInches(
                int.parse(_feet.text.trim().isEmpty ? '0' : _feet.text.trim()),
                double.parse(
                  _inches.text.trim().isEmpty ? '0' : _inches.text.trim(),
                ),
              );
      }
      return true;
    } on ProfileValidationException catch (error) {
      _error = error.message;
      _errorField = 'height';
    } on FormatException catch (error) {
      _error = error.message.isEmpty ? 'Enter a valid height.' : error.message;
      _errorField = 'height';
    } catch (_) {
      _error = 'Enter a valid height.';
      _errorField = 'height';
    }
    return false;
  }

  bool _captureWeight() {
    try {
      if (_weight.text.trim().isEmpty) {
        _weightKg = null;
      } else {
        final value = profilePositiveNumber(
          double.parse(_weight.text.trim()),
          'weight',
        )!;
        _weightKg = _weightUnit == WeightUnit.lb
            ? kilogramsFromPounds(value)
            : value;
      }
      return true;
    } on ProfileValidationException catch (error) {
      _error = error.message;
      _errorField = 'weight';
    } on FormatException catch (error) {
      _error = error.message.isEmpty ? 'Enter a valid weight.' : error.message;
      _errorField = 'weight';
    } catch (_) {
      _error = 'Enter a valid weight.';
      _errorField = 'weight';
    }
    return false;
  }

  void _beginEdit() {
    setState(() {
      _fillForm();
      _editing = true;
      _error = null;
      _errorField = null;
      _success = null;
      _reloadRequired = false;
      _postSaveRefreshFailed = false;
    });
  }

  Future<bool?> _confirmDiscardChanges() => showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.lg,
      ),
      title: const Text('Discard changes?'),
      content: const Text('Your unsaved profile edits will be lost.'),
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

  void _resetEditState() {
    _editing = false;
    _error = null;
    _errorField = null;
    _reloadRequired = false;
    _postSaveRefreshFailed = false;
    _fillForm();
  }

  void _clearFieldError(String field) {
    if (_errorField == field) {
      _error = null;
      _errorField = null;
    }
  }

  Future<void> _cancelEdit() async {
    if (_saving || _reloading) return;
    if (_hasUnsavedChanges()) {
      final discard = await _confirmDiscardChanges();
      if (discard != true || !mounted) return;
    }
    setState(_resetEditState);
  }

  Future<void> _handlePop() async {
    if (_saving || _handlingPop || _allowPop) return;
    if (_editing && _hasUnsavedChanges()) {
      _handlingPop = true;
      final discard = await _confirmDiscardChanges();
      _handlingPop = false;
      if (discard != true || !mounted) return;
      setState(_resetEditState);
    }
    if (!mounted || !Navigator.of(context).canPop()) return;
    setState(() => _allowPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Navigator.of(context).maybePop();
      if (mounted) setState(() => _allowPop = false);
    });
  }

  Future<void> _reloadLatest() async {
    if (_saving || _loading || _reloading) return;
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        insetPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.lg,
        ),
        title: const Text('Reload saved profile?'),
        content: const Text(
          'This replaces your current form with the latest saved values. Unsaved edits will be lost.',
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
    final repositories = ProfileRepositoryScope.maybeOf(context);
    final auth = AuthRepositoryScope.controllerOf(context);
    final previousErrorField = _errorField;
    setState(() {
      _reloading = true;
      _error = null;
    });
    try {
      final userId = repositories?.profile.currentUserId;
      if (repositories == null ||
          userId == null ||
          repositories.fitnessProfile.currentUserId != userId) {
        throw const _ProfileUiFailure(
          'Your signed-in profile is unavailable. Sign in again and retry.',
        );
      }
      final account = await auth.getAccountProfile();
      final personal = await repositories.profile.loadCurrentProfile();
      final fitness = await repositories.fitnessProfile
          .loadCurrentFitnessProfile();
      if (!mounted) return;
      final currentUserId = repositories.profile.currentUserId;
      if (currentUserId == null ||
          repositories.fitnessProfile.currentUserId != currentUserId) {
        throw const _ProfileUiFailure(
          'Your signed-in account changed while reloading. Your unsaved edits are still here.',
        );
      }
      if (account is AuthAccountFailed) {
        throw _ProfileUiFailure(account.failure.userMessage);
      }
      if (personal is ProfileDataFailure<PersonalProfile?>) {
        throw _ProfileUiFailure(
          _failureMessage(personal.kind, 'personal profile'),
        );
      }
      if (fitness is ProfileDataFailure<FitnessProfile?>) {
        throw _ProfileUiFailure(
          _failureMessage(fitness.kind, 'fitness profile'),
        );
      }
      if (account is! AuthAccountLoaded ||
          personal is! ProfileDataSuccess<PersonalProfile?> ||
          fitness is! ProfileDataSuccess<FitnessProfile?>) {
        throw const _ProfileUiFailure(
          'We could not reload your profile. Your unsaved edits are still here.',
        );
      }
      if ((personal.value != null && personal.value!.userId != currentUserId) ||
          (fitness.value != null && fitness.value!.userId != currentUserId)) {
        throw const _ProfileUiFailure(
          'The reloaded profile does not match the signed-in account. Your unsaved edits are still here.',
        );
      }
      setState(() {
        _email = account.profile.email;
        _originalAccountName = account.profile.fullName;
        _profile = personal.value;
        _profileVersion = personal.value;
        _fitness = fitness.value;
        _fitnessVersion = fitness.value;
        _reloading = false;
        _loadFailed = false;
        _editing = false;
        _reloadRequired = false;
        _error = null;
        _errorField = null;
        _fillForm();
      });
    } on _ProfileUiFailure catch (failure) {
      if (mounted) {
        setState(() {
          _reloading = false;
          _error = failure.message;
          _errorField = previousErrorField ?? 'general';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _reloading = false;
          _error = 'We could not reload your profile. Your unsaved edits are still here.';
          _errorField = previousErrorField ?? 'general';
        });
      }
    }
  }

  ({bool valid, double? value}) _peekHeightCm() {
    if (!_heightDirty) return (valid: true, value: _heightCm);
    try {
      if (_heightUnit == MeasurementSystem.metric) {
        final text = _height.text.trim();
        return (
          valid: true,
          value: text.isEmpty
              ? null
              : profilePositiveNumber(
                  double.parse(text),
                  'height_cm',
                  maximum: 99999.99,
                ),
        );
      }
      if (_heightUnit == MeasurementSystem.imperial) {
        final feetText = _feet.text.trim();
        final inchesText = _inches.text.trim();
        if (feetText.isEmpty && inchesText.isEmpty) {
          return (valid: true, value: null);
        }
        return (
          valid: true,
          value: centimetersFromFeetAndInches(
            int.parse(feetText.isEmpty ? '0' : feetText),
            double.parse(inchesText.isEmpty ? '0' : inchesText),
          ),
        );
      }
      return (valid: true, value: _heightCm);
    } on ProfileValidationException {
      return (valid: false, value: null);
    } on FormatException {
      return (valid: false, value: null);
    } catch (_) {
      return (valid: false, value: null);
    }
  }

  ({bool valid, double? value}) _peekWeightKg() {
    if (!_weightDirty) return (valid: true, value: _weightKg);
    try {
      final text = _weight.text.trim();
      if (text.isEmpty) return (valid: true, value: null);
      final value = profilePositiveNumber(double.parse(text), 'weight')!;
      return (
        valid: true,
        value: _weightUnit == WeightUnit.lb
            ? kilogramsFromPounds(value)
            : value,
      );
    } on ProfileValidationException {
      return (valid: false, value: null);
    } on FormatException {
      return (valid: false, value: null);
    } catch (_) {
      return (valid: false, value: null);
    }
  }

  bool _hasHeightChanged() {
    if (!_heightDirty && _heightEditUnit == null) return false;
    final parsed = _peekHeightCm();
    if (!parsed.valid) return true;
    final baseline = _profile?.heightCm;
    final current = parsed.value;
    if (baseline == null || current == null) return current != baseline;
    final editUnit =
        (_heightDirty ? _heightUnit : _heightEditUnit) ??
        _profile?.preferredMeasurementUnit;
    final baselineUnit = _profile?.preferredMeasurementUnit;
    if (editUnit == baselineUnit || editUnit == null) {
      return (current - baseline).abs() > 1e-6;
    }
    if (editUnit == MeasurementSystem.imperial) {
      final a = feetAndInchesFromCentimeters(current);
      final b = feetAndInchesFromCentimeters(baseline);
      return a.feet != b.feet ||
          formatProfileMeasurement(a.inches, fractionDigits: 1) !=
              formatProfileMeasurement(b.inches, fractionDigits: 1);
    }
    return formatProfileMeasurement(current, fractionDigits: 1) !=
        formatProfileMeasurement(baseline, fractionDigits: 1);
  }

  bool _hasWeightChanged() {
    if (!_weightDirty && _weightEditUnit == null) return false;
    final parsed = _peekWeightKg();
    if (!parsed.valid) return true;
    final baseline = _fitness?.currentWeightKg;
    final current = parsed.value;
    if (baseline == null || current == null) return current != baseline;
    final editUnit =
        (_weightDirty ? _weightUnit : _weightEditUnit) ??
        _fitness?.preferredWeightUnit;
    final baselineUnit = _fitness?.preferredWeightUnit;
    if (editUnit == baselineUnit || editUnit == null) {
      return (current - baseline).abs() > 1e-6;
    }
    if (editUnit == WeightUnit.lb) {
      return formatProfileMeasurement(
            poundsFromKilograms(current),
            fractionDigits: 2,
          ) !=
          formatProfileMeasurement(
            poundsFromKilograms(baseline),
            fractionDigits: 2,
          );
    }
    return formatProfileMeasurement(current, fractionDigits: 2) !=
        formatProfileMeasurement(baseline, fractionDigits: 2);
  }

  bool _hasUnsavedChanges() =>
      _name.text.trim() != (_profile?.fullName ?? '') ||
      !_sameDate(_birthDate, _profile?.dateOfBirth) ||
      _genderValue != _profile?.gender ||
      _hasHeightChanged() ||
      _hasWeightChanged() ||
      _activity != _fitness?.activityLevel ||
      _experience != _fitness?.experienceLevel ||
      _goal != _fitness?.goalCategory ||
      _heightUnit != _profile?.preferredMeasurementUnit ||
      _weightUnit != _fitness?.preferredWeightUnit;

  bool _sameDate(DateTime? left, DateTime? right) =>
      left == null || right == null
      ? left == right
      : left.year == right.year &&
            left.month == right.month &&
            left.day == right.day;

  String _failureMessage(
    ProfileFailureKind kind,
    String record,
  ) => switch (kind) {
    ProfileFailureKind.unauthenticated =>
      'Sign in again to load or save $record.',
    ProfileFailureKind.ownershipMismatch =>
      'The $record does not belong to the signed-in account.',
    ProfileFailureKind.permissionDenied =>
      'You do not have permission to access $record.',
    ProfileFailureKind.unavailable =>
      'The service is unavailable. Check your connection and retry.',
    ProfileFailureKind.invalidData =>
      'Some $record values are invalid. Review them and retry.',
    ProfileFailureKind.conflict =>
      'This $record changed in another session. Your unsaved edits are still here. Use Reload latest profile to load the newest values before saving.',
    ProfileFailureKind.unexpected =>
      'We could not complete this $record request. Please retry.',
  };

  String? get _genderValue => switch (_genderChoice) {
    'woman' => 'woman',
    'man' => 'man',
    'nonbinary' => 'nonbinary',
    'prefer_not_to_say' => 'prefer_not_to_say',
    'self_describe' => _gender.text.trim().isEmpty ? null : _gender.text.trim(),
    _ => null,
  };

  Future<void> _save() async {
    if (_saving || _loading || _reloading) return;
    if (_name.text.trim().isEmpty || _name.text.trim().length > 80) {
      setState(() {
        _error = 'Enter a name between 1 and 80 characters.';
        _errorField = 'full_name';
      });
      return;
    }
    if (_genderChoice == 'self_describe' && _gender.text.trim().isEmpty) {
      setState(() {
        _error = 'Enter your gender description or choose another option.';
        _errorField = 'gender';
      });
      return;
    }
    if (_heightUnit == null || _weightUnit == null) {
      setState(() {
        _error = 'Choose a height and weight unit preference.';
        _errorField = _heightUnit == null ? 'height_unit' : 'weight_unit';
      });
      return;
    }
    if (_heightDirty && !_captureHeight() ||
        _weightDirty && !_captureWeight()) {
      setState(() {});
      return;
    }
    final repositories = ProfileRepositoryScope.maybeOf(context);
    final sessionController = AuthRepositoryScope.controllerOf(context);
    final userId = repositories?.profile.currentUserId;
    if (repositories == null ||
        userId == null ||
        repositories.fitnessProfile.currentUserId != userId) {
      setState(() {
        _error = 'Your signed-in session changed. Sign in again and retry.';
        _errorField = 'general';
      });
      return;
    }
    final currentProfile = _profile;
    final currentFitness = _fitness;
    late final PersonalProfile personal;
    late final FitnessProfile fitness;
    try {
      personal = PersonalProfile(
        userId: userId,
        fullName: _name.text,
        dateOfBirth: _birthDate,
        gender: _genderValue,
        heightCm: _heightCm,
        preferredMeasurementUnit: _heightUnit!,
        createdAt: _profileVersion?.createdAt ?? currentProfile?.createdAt,
        updatedAt: _profileVersion?.updatedAt ?? currentProfile?.updatedAt,
      );
      fitness = FitnessProfile(
        userId: userId,
        currentWeightKg: _weightKg,
        preferredWeightUnit: _weightUnit!,
        activityLevel: _activity,
        experienceLevel: _experience,
        goalCategory: _goal,
        createdAt: _fitnessVersion?.createdAt ?? currentFitness?.createdAt,
        updatedAt: _fitnessVersion?.updatedAt ?? currentFitness?.updatedAt,
      );
    } on ProfileValidationException catch (error) {
      setState(() {
        _error =
            'Please check ${error.field.replaceAll('_', ' ')}: ${error.message}';
        _errorField = switch (error.field) {
          'full_name' => 'full_name',
          'date_of_birth' => 'date_of_birth',
          'gender' => 'gender',
          'height_cm' => 'height',
          'current_weight_kg' => 'weight',
          _ => 'general',
        };
      });
      return;
    }

    final personalChanged =
        currentProfile == null ||
        !_sameJson(personal.toJson(), currentProfile.toJson());
    final fitnessChanged =
        currentFitness == null ||
        !_sameJson(fitness.toJson(), currentFitness.toJson());
    final currentAccountName = _originalAccountName?.trim() ?? '';
    final accountNameChanged =
        personal.fullName != currentAccountName &&
        personal.fullName.length <= 80;
    var personalSavedDuringAttempt = false;
    var fitnessSavedDuringAttempt = false;
    setState(() {
      _saving = true;
      _error = null;
      _errorField = null;
      _success = null;
      _postSaveRefreshFailed = false;
    });
    var activeSection = 'personal';
    try {
      if (personalChanged) {
        activeSection = 'personal';
        final result = await repositories.profile.saveProfile(personal);
        if (result is ProfileDataFailure<PersonalProfile>) {
          throw _ProfileUiFailure(
            _failureMessage(result.kind, 'personal profile'),
            reloadRequired: result.kind == ProfileFailureKind.conflict,
          );
        }
        if (result is! ProfileDataSuccess<PersonalProfile>) {
          throw const _ProfileUiFailure(
            'Your personal details could not be saved. Please retry.',
          );
        }
        _profileVersion = result.value;
        _profile = result.value;
        personalSavedDuringAttempt = true;
      }
      if (fitnessChanged) {
        activeSection = 'fitness';
        final result = await repositories.fitnessProfile.saveFitnessProfile(
          fitness,
        );
        if (result is ProfileDataFailure<FitnessProfile>) {
          throw _ProfileUiFailure(
            personalSavedDuringAttempt
                ? 'Personal information was saved, but fitness details were not: ${_failureMessage(result.kind, 'fitness details')}'
                : _failureMessage(result.kind, 'fitness details'),
            reloadRequired: result.kind == ProfileFailureKind.conflict,
          );
        }
        if (result is! ProfileDataSuccess<FitnessProfile>) {
          throw const _ProfileUiFailure(
            'Personal information may be saved, but fitness details were not. Retry to finish saving.',
          );
        }
        _fitnessVersion = result.value;
        _fitness = result.value;
        fitnessSavedDuringAttempt = true;
      }
      if (accountNameChanged) {
        activeSection = 'account';
        if (repositories.profile.currentUserId != userId ||
            repositories.fitnessProfile.currentUserId != userId) {
          throw const _ProfileUiFailure(
            'Your signed-in session changed while saving. Sign in again and retry.',
          );
        }
        final result = await sessionController.updateDisplayName(
          personal.fullName,
        );
        if (result is! AuthOperationSuccess) {
          throw const _ProfileUiFailure(
            'Profile details were saved, but account display name was not. Retry to finish updating it.',
          );
        }
      }
      final successMessage = accountNameChanged
          ? 'Display name saved.'
          : 'Profile changes saved.';
      if (!mounted) return;
      setState(() {
        _profile = _profileVersion ?? personal;
        _fitness = _fitnessVersion ?? fitness;
        if (accountNameChanged) _originalAccountName = personal.fullName;
        _editing = false;
        _saving = false;
        _errorField = null;
        _success = successMessage;
        _postSaveRefreshFailed = false;
      });
      await _load(preserveCurrent: true);
      if (!mounted || _loading) return;
      final currentRepositories = ProfileRepositoryScope.maybeOf(context);
      final currentOwner = currentRepositories?.profile.currentUserId;
      final sameOwner =
          currentOwner == userId &&
          currentRepositories?.fitnessProfile.currentUserId == userId;
      setState(() {
        _editing = false;
        if (!sameOwner) {
          _success = null;
          _postSaveRefreshFailed = false;
        } else if (_loadFailed) {
          _success = successMessage;
          _postSaveRefreshFailed = true;
        } else {
          _success = successMessage;
          _postSaveRefreshFailed = false;
        }
      });
    } on _ProfileUiFailure catch (failure) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = failure.message;
          _errorField = activeSection;
          _reloadRequired = failure.reloadRequired;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = personalSavedDuringAttempt
              ? 'Personal information was saved, but fitness details could not be saved. Check your connection and retry.'
              : 'We could not save your changes. Check your connection and retry.';
          _errorField = activeSection;
        });
      }
    } finally {
      if (mounted &&
          (personalSavedDuringAttempt || fitnessSavedDuringAttempt)) {
        StepNotificationCoordinatorScope.refreshMetricsIfPresent(context);
      }
    }
  }

  bool _sameJson(Map<String, Object?> a, Map<String, Object?> b) {
    final ignored = {'created_at', 'updated_at'};
    for (final key in a.keys) {
      if (ignored.contains(key)) continue;
      if (a[key] != b[key]) return false;
    }
    return true;
  }

  String _enumLabel(Enum? value) => value == null
      ? 'Not set'
      : switch (value) {
          ActivityLevel.sedentary => 'Sedentary',
          ActivityLevel.lightlyActive => 'Lightly active',
          ActivityLevel.moderatelyActive => 'Moderately active',
          ActivityLevel.veryActive => 'Very active',
          ActivityLevel.extraActive => 'Extra active',
          FitnessExperience.beginner => 'Beginner',
          FitnessExperience.intermediate => 'Intermediate',
          FitnessExperience.advanced => 'Advanced',
          FitnessGoalCategory.loseWeight => 'Lose weight',
          FitnessGoalCategory.gainMuscle => 'Gain muscle',
          FitnessGoalCategory.maintainWeight => 'Maintain weight',
          FitnessGoalCategory.improveGeneralFitness =>
            'Improve general fitness',
          _ => 'Not set',
        };

  String _goalLabel(FitnessGoalCategory? value) =>
      value == null ? 'Not set' : _enumLabel(value);

  String? _formattedBirthDate(BuildContext context, DateTime? value) {
    if (value == null) return null;
    return MaterialLocalizations.of(context)
        .formatMediumDate(DateTime(value.year, value.month, value.day));
  }

  static const _inlinePersonalErrorFields = {
    'full_name',
    'date_of_birth',
    'gender',
    'height_unit',
    'height',
  };

  static const _inlineFitnessErrorFields = {'weight_unit', 'weight'};

  bool get _hasPersonalError =>
      !_loadFailed &&
      _error != null &&
      (_errorField == 'personal' ||
          (_reloadRequired &&
              _inlinePersonalErrorFields.contains(_errorField)));

  bool get _hasFitnessError =>
      !_loadFailed &&
      _error != null &&
      (_errorField == 'fitness' ||
          (_reloadRequired && _inlineFitnessErrorFields.contains(_errorField)));

  bool get _hasAccountError =>
      !_loadFailed && _error != null && _errorField == 'account';

  bool get _hasGeneralError =>
      !_loadFailed &&
      _error != null &&
      !_hasPersonalError &&
      !_hasFitnessError &&
      !_hasAccountError &&
      !_inlinePersonalErrorFields.contains(_errorField) &&
      !_inlineFitnessErrorFields.contains(_errorField);

  Widget _sectionErrorBanner({bool includeReload = false}) => Padding(
    padding: const EdgeInsets.only(top: AppSpacing.md),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ProfileErrorBanner(
          messageKey: const Key('profile_error'),
          message: _error!,
        ),
        if (includeReload && _reloadRequired) ...[
          const SizedBox(height: AppSpacing.xs),
          Align(
            alignment: Alignment.centerLeft,
            child: AppActionButton(
              key: const Key('profile_reload_latest'),
              label: _reloading ? 'Reloading…' : 'Reload latest profile',
              leadingIcon: Icons.sync,
              variant: AppButtonVariant.text,
              isLoading: _reloading,
              onPressed: _saving || _reloading ? null : _reloadLatest,
            ),
          ),
        ],
      ],
    ),
  );

  String? _genderLabel(String? value) => switch (value) {
    null || '' => null,
    'woman' => 'Woman',
    'man' => 'Man',
    'nonbinary' => 'Non-binary',
    'prefer_not_to_say' => 'Prefer not to say',
    _ => value,
  };

  static const _twoColumnMinWidth = 280.0;
  static const _twoColumnMaxScaledBody = 18.0;

  bool _useTwoColumns(BuildContext context, BoxConstraints constraints) =>
      constraints.maxWidth >= _twoColumnMinWidth &&
      MediaQuery.textScalerOf(context).scale(14) <= _twoColumnMaxScaledBody;

  Widget _infoPair(Widget left, Widget right, {required bool useTwoColumns}) {
    if (!useTwoColumns) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [left, right],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: left),
        const SizedBox(width: AppSpacing.md),
        Expanded(child: right),
      ],
    );
  }

  Widget _info(
    String title,
    String? value, {
    String emptyLabel = 'Not provided',
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final trimmed = value?.trim();
    final isEmpty = trimmed == null || trimmed.isEmpty;
    return SizedBox(
      width: double.infinity,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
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
              isEmpty ? emptyLabel : trimmed,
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

  Widget _textField(
    String label,
    TextEditingController controller, {
    String? keyName,
    TextInputType? keyboard,
    int? maxLength,
    bool showCounter = false,
    String? suffixText,
    String? helperText,
    String? errorText,
    ValueChanged<String>? onChanged,
  }) => TextFormField(
    key: keyName == null ? null : Key(keyName),
    controller: controller,
    enabled: !_saving && !_reloading,
    keyboardType: keyboard,
    maxLength: maxLength,
    buildCounter: maxLength == null
        ? null
        : showCounter
        ? (context, {required currentLength, required isFocused, maxLength}) =>
              Text(
                '$currentLength/$maxLength characters',
                key: keyName == null ? null : Key('${keyName}_counter'),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: maxLength != null && currentLength > maxLength
                      ? Theme.of(context).colorScheme.error
                      : Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              )
        : (context, {required currentLength, required isFocused, maxLength}) =>
              null,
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
  }) => DropdownButtonFormField<T>(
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
    onChanged: _saving || _reloading ? null : onChanged,
  );

  Widget _personalContent() {
    if (!_editing) {
      final profile = _profile;
      return LayoutBuilder(
        builder: (context, constraints) {
          final twoColumns = _useTwoColumns(context, constraints);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _info('Full name', profile?.fullName),
              _infoPair(
                _info(
                  'Date of birth',
                  _formattedBirthDate(context, profile?.dateOfBirth),
                ),
                _info('Gender', _genderLabel(profile?.gender)),
                useTwoColumns: twoColumns,
              ),
              _infoPair(
                _info('Height', _formattedHeight(profile)),
                _info(
                  'Height preference',
                  profile == null
                      ? null
                      : profile.preferredMeasurementUnit ==
                            MeasurementSystem.metric
                      ? 'Centimeters (cm)'
                      : 'Feet and inches',
                ),
                useTwoColumns: twoColumns,
              ),
            ],
          );
        },
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _textField(
          'Full name *',
          _name,
          keyName: 'profile_display_name',
          maxLength: 80,
          showCounter: true,
          helperText:
              'Required. 1 to 80 characters. Syncs with Account display name.',
          errorText: _errorField == 'full_name' ? _error : null,
          onChanged: (_) => setState(() => _clearFieldError('full_name')),
        ),
        const SizedBox(height: AppSpacing.md),
        Semantics(
          container: true,
          button: true,
          enabled: !_saving && !_reloading,
          label: [
            _birthDate == null
                ? 'Date of birth (optional)'
                : 'Date of birth: ${_formattedBirthDate(context, _birthDate)}',
            if (_errorField == 'date_of_birth' && _error != null) _error!,
          ].join('. '),
          onTapHint: 'Choose date',
          child: InkWell(
            key: const Key('profile_birth_date'),
            borderRadius: BorderRadius.circular(AppRadii.control),
            onTap: _saving || _reloading
                ? null
                : () async {
                    final now = DateTime.now();
                    final today = DateTime(now.year, now.month, now.day);
                    final firstDate = DateTime(1900);
                    final candidate = _birthDate ?? DateTime(2000);
                    final initialDate = candidate.isBefore(firstDate)
                        ? firstDate
                        : candidate.isAfter(today)
                        ? today
                        : candidate;
                    final chosen = await showDatePicker(
                      context: context,
                      initialDate: initialDate,
                      firstDate: firstDate,
                      lastDate: today,
                    );
                    if (chosen != null && mounted) {
                      setState(() {
                        _birthDate = chosen;
                        _clearFieldError('date_of_birth');
                      });
                    }
                  },
            child: ExcludeSemantics(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: AppSizes.buttonHeight,
                ),
                child: InputDecorator(
                  isEmpty: _birthDate == null,
                  decoration: InputDecoration(
                    labelText: 'Date of birth (optional)',
                    suffixIcon: const Icon(Icons.calendar_today_outlined),
                    enabled: !_saving && !_reloading,
                    errorText: _errorField == 'date_of_birth' ? _error : null,
                    errorMaxLines: 3,
                  ),
                  child: _birthDate == null
                      ? const SizedBox(height: 24)
                      : Text(
                          _formattedBirthDate(context, _birthDate)!,
                          style: Theme.of(context).textTheme.bodyLarge
                              ?.copyWith(
                                color: _saving || _reloading
                                    ? Theme.of(context).colorScheme.onSurface
                                          .withValues(alpha: 0.38)
                                    : null,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                        ),
                ),
              ),
            ),
          ),
        ),
        if (_birthDate != null)
          Align(
            alignment: Alignment.centerLeft,
            child: AppActionButton(
              key: const Key('profile_clear_birth_date'),
              label: 'Clear date',
              variant: AppButtonVariant.text,
              onPressed: _saving || _reloading
                  ? null
                  : () => setState(() {
                      _birthDate = null;
                      _clearFieldError('date_of_birth');
                    }),
            ),
          ),
        const SizedBox(height: AppSpacing.md),
        _select<String>(
          label: 'Gender (optional)',
          value: _genderChoice,
          keyName: 'profile_gender',
          errorText: _errorField == 'gender' && _genderChoice != 'self_describe'
              ? _error
              : null,
          onChanged: (v) => setState(() {
            _genderChoice = v;
            _clearFieldError('gender');
          }),
          items: [
            const DropdownMenuItem<String>(
              value: null,
              child: Text('Not provided'),
            ),
            _item('woman', 'Woman'),
            _item('man', 'Man'),
            _item('nonbinary', 'Non-binary'),
            _item('prefer_not_to_say', 'Prefer not to say'),
            _item('self_describe', 'Self-describe'),
          ],
        ),
        if (_genderChoice == 'self_describe') ...[
          const SizedBox(height: AppSpacing.md),
          _textField(
            'Describe gender',
            _gender,
            helperText: 'Optional unless Self-describe is selected (1 to 80 characters).',
            errorText: _errorField == 'gender' ? _error : null,
            maxLength: 80,
            onChanged: (_) => setState(() => _clearFieldError('gender')),
          ),
        ],
        const SizedBox(height: AppSpacing.md),
        _select<MeasurementSystem>(
          label: 'Height unit preference',
          value: _heightUnit,
          keyName: 'profile_height_unit',
          errorText: _errorField == 'height_unit' ? _error : null,
          onChanged: _changeHeightUnit,
          items: [
            _item(MeasurementSystem.metric, 'Centimeters (cm)'),
            _item(MeasurementSystem.imperial, 'Feet and inches'),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        if (_heightUnit == MeasurementSystem.metric)
          _textField(
            'Height (optional)',
            _height,
            keyName: 'profile_height',
            suffixText: 'cm',
            helperText: 'Enter a value above 0 and up to 99,999.99 cm.',
            errorText: _errorField == 'height' ? _error : null,
            keyboard: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => setState(() {
              _heightDirty = true;
              _heightEditUnit = _heightUnit;
              _clearFieldError('height');
            }),
          )
        else if (_heightUnit == MeasurementSystem.imperial)
          LayoutBuilder(
            builder: (context, constraints) {
              final scaledBody = MediaQuery.textScalerOf(context).scale(14);
              final stackHeightFields =
                  constraints.maxWidth < 300 || scaledBody > 18;
              final feetField = _textField(
                'Feet',
                _feet,
                keyName: 'profile_height_feet',
                suffixText: 'ft',
                helperText: '0 or more',
                keyboard: TextInputType.number,
                onChanged: (_) => setState(() {
                  _heightDirty = true;
                  _heightEditUnit = _heightUnit;
                  _clearFieldError('height');
                }),
              );
              final inchesField = _textField(
                'Inches',
                _inches,
                keyName: 'profile_height_inches',
                suffixText: 'in',
                helperText: '0 to less than 12',
                keyboard: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setState(() {
                  _heightDirty = true;
                  _heightEditUnit = _heightUnit;
                  _clearFieldError('height');
                }),
              );
              if (stackHeightFields) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    feetField,
                    const SizedBox(height: AppSpacing.md),
                    inchesField,
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: feetField),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(child: inchesField),
                ],
              );
            },
          ),
        if (_heightUnit == MeasurementSystem.imperial &&
            _errorField == 'height' &&
            _error != null)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xs),
            child: Semantics(
              container: true,
              liveRegion: true,
              child: Text(
                _error!,
                key: const Key('profile_height_imperial_error'),
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: Theme.of(context).colorScheme.error),
              ),
            ),
          ),
        if (_hasPersonalError) _sectionErrorBanner(includeReload: true),
      ],
    );
  }

  Widget _fitnessContent() {
    if (!_editing) {
      final formattedWeight = _formattedWeight(_fitness);
      return LayoutBuilder(
        builder: (context, constraints) {
          final twoColumns = _useTwoColumns(context, constraints);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _infoPair(
                _info('Profile weight', formattedWeight, emptyLabel: 'Not set'),
                _info(
                  'Weight unit preference',
                  _fitness == null
                      ? null
                      : _fitness!.preferredWeightUnit == WeightUnit.kg
                      ? 'Kilograms (kg)'
                      : 'Pounds (lb)',
                  emptyLabel: 'Not set',
                ),
                useTwoColumns: twoColumns,
              ),
              const SizedBox(height: AppSpacing.xs),
              const _ProfileNoticeBox(
                key: Key('profile_weight_legacy_notice'),
                message: 'Profile weight is separate from Weight management records and is not synchronized.',
              ),
              const SizedBox(height: AppSpacing.xs),
              _infoPair(
                _info(
                  'Activity level',
                  _enumLabel(_fitness?.activityLevel),
                  emptyLabel: 'Not set',
                ),
                _info(
                  'Fitness experience',
                  _enumLabel(_fitness?.experienceLevel),
                  emptyLabel: 'Not set',
                ),
                useTwoColumns: twoColumns,
              ),
              _info(
                'Fitness goal',
                _goalLabel(_fitness?.goalCategory),
                emptyLabel: 'Not set',
              ),
            ],
          );
        },
      );
    }
    final isPounds = _weightUnit == WeightUnit.lb;
    final weightUnitLabel = isPounds ? 'lb' : 'kg';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _textField(
          'Profile weight (optional)',
          _weight,
          keyName: 'profile_weight',
          suffixText: weightUnitLabel,
          helperText:
              'Optional. Enter a value above 0 and up to 9,999,999.99 $weightUnitLabel.',
          errorText: _errorField == 'weight' ? _error : null,
          keyboard: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => setState(() {
            _weightDirty = true;
            _weightEditUnit = _weightUnit;
            _clearFieldError('weight');
          }),
        ),
        const SizedBox(height: AppSpacing.md),
        _select<WeightUnit>(
          label: 'Weight unit preference',
          value: _weightUnit,
          keyName: 'profile_weight_unit',
          errorText: _errorField == 'weight_unit' ? _error : null,
          onChanged: _changeWeightUnit,
          items: [
            _item(WeightUnit.kg, 'Kilograms (kg)'),
            _item(WeightUnit.lb, 'Pounds (lb)'),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        const _ProfileNoticeBox(
          key: Key('profile_weight_legacy_notice'),
          message: 'Edits to Profile weight do not update Weight management records or weight goals.',
        ),
        const SizedBox(height: AppSpacing.md),
        _select<ActivityLevel>(
          label: 'Activity level (optional)',
          value: _activity,
          keyName: 'profile_activity',
          onChanged: (v) => setState(() {
            _activity = v;
            if (!_reloadRequired) _clearFieldError('fitness');
          }),
          items: [
            const DropdownMenuItem(value: null, child: Text('Not set')),
            for (final v in ActivityLevel.values) _item(v, _enumLabel(v)),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        _select<FitnessExperience>(
          label: 'Fitness experience (optional)',
          value: _experience,
          keyName: 'profile_experience',
          onChanged: (v) => setState(() {
            _experience = v;
            if (!_reloadRequired) _clearFieldError('fitness');
          }),
          items: [
            const DropdownMenuItem(value: null, child: Text('Not set')),
            for (final v in FitnessExperience.values) _item(v, _enumLabel(v)),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        _select<FitnessGoalCategory>(
          label: 'Fitness goal (optional)',
          value: _goal,
          keyName: 'profile_goal',
          onChanged: (v) => setState(() {
            _goal = v;
            if (!_reloadRequired) _clearFieldError('fitness');
          }),
          items: [
            const DropdownMenuItem(value: null, child: Text('Not set')),
            for (final v in FitnessGoalCategory.values) _item(v, _goalLabel(v)),
          ],
        ),
        if (_hasFitnessError) _sectionErrorBanner(includeReload: true),
      ],
    );
  }

  String? _formattedHeight(PersonalProfile? profile) {
    final centimeters = profile?.heightCm;
    if (centimeters == null) return null;
    if (profile!.preferredMeasurementUnit == MeasurementSystem.metric) {
      return '${formatProfileMeasurement(centimeters, fractionDigits: 1)} cm';
    }
    final imperial = feetAndInchesFromCentimeters(centimeters);
    return "${imperial.feet} ft ${formatProfileMeasurement(imperial.inches, fractionDigits: 1)} in";
  }

  String? _formattedWeight(FitnessProfile? profile) {
    final kilograms = profile?.currentWeightKg;
    if (kilograms == null) return null;
    final pounds = profile!.preferredWeightUnit == WeightUnit.lb;
    final value = pounds ? poundsFromKilograms(kilograms) : kilograms;
    return '${formatProfileMeasurement(value, fractionDigits: 2)} ${pounds ? 'lb' : 'kg'}';
  }

  void _changeHeightUnit(MeasurementSystem? unit) {
    if (unit == null || unit == _heightUnit) return;
    final editedInCurrentUnit = _heightDirty;
    if (editedInCurrentUnit && !_captureHeight()) {
      setState(() {});
      return;
    }
    setState(() {
      if (editedInCurrentUnit) _heightEditUnit = _heightUnit;
      _heightUnit = unit;
      _height.clear();
      _feet.clear();
      _inches.clear();
      _heightDirty = false;
      _clearFieldError('height_unit');
      _clearFieldError('height');
      _showHeight();
    });
  }

  void _changeWeightUnit(WeightUnit? unit) {
    if (unit == null || unit == _weightUnit) return;
    final editedInCurrentUnit = _weightDirty;
    if (editedInCurrentUnit && !_captureWeight()) {
      setState(() {});
      return;
    }
    setState(() {
      if (editedInCurrentUnit) _weightEditUnit = _weightUnit;
      _weightUnit = unit;
      _weightDirty = false;
      _clearFieldError('weight_unit');
      _clearFieldError('weight');
      _showWeight();
    });
  }

  Future<void> _confirmSignOut() async {
    final approved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final colors = Theme.of(dialogContext).colorScheme;
        return AlertDialog(
          scrollable: true,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg,
            vertical: AppSpacing.lg,
          ),
          title: const Text('Sign out?'),
          content: const Text(
            'You will return to the FitTrack sign-in screen.',
          ),
          actions: [
            TextButton(
              key: const Key('profile_sign_out_cancel'),
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              key: const Key('profile_sign_out_confirm'),
              style: FilledButton.styleFrom(
                backgroundColor: colors.error,
                foregroundColor: colors.onError,
              ),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Sign out'),
            ),
          ],
        );
      },
    );
    if (approved != true || !mounted) return;
    setState(() {
      _signingOut = true;
      _signOutError = null;
    });
    try {
      final result = await AuthRepositoryScope.controllerOf(context).signOut();
      if (result case AuthOperationFailed(:final failure)) {
        if (mounted) {
          setState(() => _signOutError = failure.userMessage);
          _revealSignOutSection();
        }
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _signOutError = 'We could not sign you out. Please retry.',
        );
        _revealSignOutSection();
      }
    } finally {
      if (mounted) setState(() => _signingOut = false);
    }
  }

  void _revealSignOutSection() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final target = _signOutSectionKey.currentContext;
      if (target != null) {
        Scrollable.ensureVisible(
          target,
          alignment: 1.0,
          duration: Duration.zero,
        );
      }
    });
  }

  Future<void> _openSettings() async {
    final repositories = ProfileRepositoryScope.maybeOf(context);
    final ownerAtOpen = repositories?.profile.currentUserId;
    final editRequested = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) =>
            SettingsPage(onEditProfile: () => Navigator.of(context).pop(true)),
      ),
    );
    if (!mounted) return;

    final currentRepositories = ProfileRepositoryScope.maybeOf(context);
    final currentOwner = currentRepositories?.profile.currentUserId;
    final ownerStillMatches =
        ownerAtOpen != null &&
        currentOwner == ownerAtOpen &&
        currentRepositories?.fitnessProfile.currentUserId == ownerAtOpen;
    if (editRequested == true && ownerStillMatches) {
      await _load(preserveCurrent: true);
      if (!mounted || _loading || _loadFailed) return;
      final refreshedRepositories = ProfileRepositoryScope.maybeOf(context);
      final refreshedOwner = refreshedRepositories?.profile.currentUserId;
      if (refreshedOwner == ownerAtOpen &&
          refreshedRepositories?.fitnessProfile.currentUserId == ownerAtOpen) {
        _beginEdit();
      }
      return;
    }

    // Settings does not cache personal summaries; refresh Profile before
    // showing values after a nested management route or account change.
    await _load(preserveCurrent: true);
  }

  Future<void> _openDestination(Widget page) async {
    await Navigator.of(context)
        .push<Object?>(MaterialPageRoute<Object?>(builder: (_) => page));
    if (!mounted) return;
    await _load(preserveCurrent: true);
  }

  Future<void> _openWeightManagement() async {
    final navigator = Navigator.of(context);
    final repositories = ProfileRepositoryScope.maybeOf(context);
    final owner = repositories?.profile.currentUserId;
    final initialPersonalProfile = owner != null && _profile?.userId == owner
        ? _profile
        : null;
    final initialFitnessProfile = owner != null && _fitness?.userId == owner
        ? _fitness
        : null;
    var returnedToProfile = false;
    await _openDestination(
      WeightManagementPage(
        repositories: WeightRepositoryScope.maybeOf(context),
        initialPersonalProfile: initialPersonalProfile,
        initialFitnessProfile: initialFitnessProfile,
        onOpenProfile: () {
          if (returnedToProfile || !mounted || !navigator.mounted) return;
          returnedToProfile = true;
          navigator.pop();
        },
      ),
    );
  }

  Widget _buildSignOutSection({required bool disabled}) => Column(
    key: _signOutSectionKey,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (_signOutError != null) ...[
        _ProfileErrorBanner(
          messageKey: const Key('profile_sign_out_error'),
          message: _signOutError!,
        ),
        const SizedBox(height: AppSpacing.sm),
      ],
      AppActionButton(
        key: const Key('profile_sign_out'),
        label: _signingOut ? 'Signing out…' : 'Sign out',
        leadingIcon: Icons.logout_rounded,
        variant: AppButtonVariant.destructive,
        isLoading: _signingOut,
        expand: true,
        onPressed: disabled ? null : _confirmSignOut,
      ),
    ],
  );

  bool get _hasLoadedData =>
      _profile != null || _fitness != null || _email != null;

  Widget _buildInitialFailure() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _ProfileErrorBanner(
              messageKey: const Key('profile_error'),
              message: _error ?? 'We could not load your profile. Check your connection and retry.',
            ),
            const SizedBox(height: AppSpacing.md),
            AppActionButton(
              key: const Key('profile_retry_load'),
              label: 'Retry loading profile',
              leadingIcon: Icons.refresh,
              variant: AppButtonVariant.secondary,
              expand: true,
              onPressed: _loading ? null : _load,
            ),
          ],
        ),
      ),
      const SizedBox(height: AppSpacing.md),
      _buildSignOutSection(disabled: _signingOut),
    ],
  );

  Widget _buildProfileHeader(BuildContext context, ThemeData theme) => AppCard(
    key: const Key('profile_header_card'),
    padding: const EdgeInsets.all(AppSpacing.md),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final scaledBody = MediaQuery.textScalerOf(context).scale(14);
        final stackEditAction =
            constraints.maxWidth < 290 ||
            (scaledBody > 19 && constraints.maxWidth < 460);
        final stackAvatarAboveText =
            constraints.maxWidth < 310 && scaledBody >= 21;

        final brand = context.brandColors;
        final isDark = theme.brightness == Brightness.dark;
        final avatar = AmbientMotionHost(
          key: const Key('profile_avatar_halo_host'),
          visible: widget.visible,
          duration: FitTrackMotion.ambientDrift,
          isolateRepaint: false,
          builder: (context, sharedProgress) => FitTrackAmbientBackdrop(
            key: const Key('profile_avatar_halo_backdrop'),
            progress: sharedProgress,
            primaryStyle: FitTrackAmbientStyle.animatedGradient,
            secondaryStyle: FitTrackAmbientStyle.energyPulse,
            accentColor: isDark
                ? brand.electricLime
                : theme.colorScheme.primary,
            intensity: 0.34,
            opacity: isDark ? 0.22 : 0.14,
            borderRadius: BorderRadius.circular(AppRadii.pill),
            padding: const EdgeInsets.all(AppSpacing.xs),
            visible: widget.visible,
            child: _ProfileAvatar(name: _profile?.fullName),
          ),
        );
        final identity = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _profile?.fullName.trim().isNotEmpty == true
                  ? _profile!.fullName.trim()
                  : 'Profile',
              key: const Key('profile_header_name'),
              style: theme.textTheme.headlineSmall,
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              _email?.isNotEmpty == true
                  ? _email!
                  : 'Email address unavailable.',
              key: const Key('profile_header_email'),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        );

        final editCallback = _loading || _saving || _loadFailed
            ? null
            : _beginEdit;
        final showInlineEditLabel =
            constraints.maxWidth >= 560 ||
            (constraints.maxWidth >= 480 && scaledBody <= 22);

        if (stackEditAction) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (stackAvatarAboveText) ...[
                Align(alignment: Alignment.centerLeft, child: avatar),
                const SizedBox(height: AppSpacing.md),
                identity,
              ] else
                Row(
                  children: [
                    avatar,
                    const SizedBox(width: AppSpacing.md),
                    Expanded(child: identity),
                  ],
                ),
              if (!_editing) ...[
                const SizedBox(height: AppSpacing.md),
                Tooltip(
                  message: 'Edit profile',
                  excludeFromSemantics: true,
                  child: FilledButton.tonalIcon(
                    key: const Key('profile_edit'),
                    onPressed: editCallback,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(
                        AppSizes.minimumTapTarget,
                        AppSizes.buttonHeight,
                      ),
                    ),
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('Edit profile'),
                  ),
                ),
              ],
            ],
          );
        }

        return Row(
          children: [
            avatar,
            const SizedBox(width: AppSpacing.md),
            Expanded(child: identity),
            if (!_editing) ...[
              const SizedBox(width: AppSpacing.sm),
              if (showInlineEditLabel)
                Tooltip(
                  message: 'Edit profile',
                  excludeFromSemantics: true,
                  child: FilledButton.tonalIcon(
                    key: const Key('profile_edit'),
                    onPressed: editCallback,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(
                        AppSizes.minimumTapTarget,
                        AppSizes.buttonHeight,
                      ),
                    ),
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('Edit profile'),
                  ),
                )
              else
                IconButton.filledTonal(
                  key: const Key('profile_edit'),
                  tooltip: 'Edit profile',
                  constraints: const BoxConstraints(
                    minWidth: AppSizes.iconButton,
                    minHeight: AppSizes.iconButton,
                  ),
                  onPressed: editCallback,
                  icon: const Icon(Icons.edit_outlined),
                ),
            ],
          ],
        );
      },
    ),
  );

  Widget _sectionIconWell(ColorScheme colors, IconData icon) =>
      ExcludeSemantics(
        child: SizedBox.square(
          dimension: AppIconSizes.large,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: colors.primaryContainer,
              borderRadius: BorderRadius.circular(AppRadii.compact),
            ),
            child: Icon(
              icon,
              size: AppIconSizes.standard,
              color: colors.onPrimaryContainer,
            ),
          ),
        ),
      );

  Widget _cardTitle(ThemeData theme, String title, {IconData? icon}) =>
      Semantics(
        container: true,
        header: true,
        label: title,
        child: ExcludeSemantics(
          child: Row(
            children: [
              if (icon != null) ...[
                _sectionIconWell(theme.colorScheme, icon),
                const SizedBox(width: AppSpacing.sm),
              ],
              Expanded(child: Text(title, style: theme.textTheme.titleMedium)),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final isStandaloneRoute = Scaffold.maybeOf(context) == null;
    final navigationLocked = _editing || _saving;
    final canPop =
        _allowPop || (!_saving && (!_editing || !_hasUnsavedChanges()));
    final theme = Theme.of(context);
    final disabledColor = theme.colorScheme.onSurface.withValues(alpha: 0.38);
    final successColor =
        theme.extension<AppSemanticColors>()?.success ??
        theme.colorScheme.primary;

    final Widget bodyContent = _loading && !_hasLoadedData
        ? const Padding(
            padding: EdgeInsets.symmetric(vertical: AppSpacing.xxl),
            child: Center(
              child: AppLoadingIndicator(
                key: Key('profile_loading'),
                presentation: LoadingPresentation.page,
                message: 'Loading profile…',
              ),
            ),
          )
        : _loadFailed && !_hasLoadedData
        ? _buildInitialFailure()
        : FitTrackEntranceHost(
            duration: const Duration(milliseconds: 480),
            visible: widget.visible,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_loading && _hasLoadedData)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                    child: Semantics(
                      container: true,
                      liveRegion: true,
                      label: 'Refreshing profile',
                      child: const ExcludeSemantics(
                        child: LinearProgressIndicator(
                          key: Key('profile_refreshing'),
                        ),
                      ),
                    ),
                  ),
                FitTrackEntranceItem(
                  begin: 0.00,
                  end: 0.54,
                  offsetY: 10.0,
                  child: _buildProfileHeader(context, theme),
                ),
                if (_loadFailed && _error != null) ...[
                  const SizedBox(height: AppSpacing.md),
                  if (_postSaveRefreshFailed)
                    Builder(
                      builder: (context) {
                        final colors = theme.colorScheme;
                        final semantic = theme.extension<AppSemanticColors>();
                        final background =
                            semantic?.warningContainer ?? colors.errorContainer;
                        final foreground =
                            semantic?.onWarningContainer ??
                            colors.onErrorContainer;
                        const message =
                            'The latest profile view could not be refreshed. Retry to load the newest values.';
                        return Semantics(
                          key: const Key('profile_refresh_warning'),
                          container: true,
                          liveRegion: true,
                          label: message,
                          child: ExcludeSemantics(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: background,
                                borderRadius: BorderRadius.circular(
                                  AppRadii.control,
                                ),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(AppSpacing.md),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Icon(
                                      Icons.warning_amber_rounded,
                                      size: AppIconSizes.standard,
                                      color: foreground,
                                    ),
                                    const SizedBox(width: AppSpacing.sm),
                                    Expanded(
                                      child: Text(
                                        message,
                                        style: theme.textTheme.bodyMedium
                                            ?.copyWith(color: foreground),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    )
                  else
                    _ProfileErrorBanner(
                      messageKey: const Key('profile_error'),
                      message: _error!,
                    ),
                  const SizedBox(height: AppSpacing.xs),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: AppActionButton(
                      key: const Key('profile_retry_load'),
                      label: 'Retry loading profile',
                      leadingIcon: Icons.refresh,
                      variant: AppButtonVariant.text,
                      onPressed: _loading
                          ? null
                          : _postSaveRefreshFailed
                          ? () => _load(
                              preserveCurrent: true,
                              preservePostSaveRefreshWarning: true,
                            )
                          : _load,
                    ),
                  ),
                ],
                const SizedBox(height: AppSpacing.md),
                AmbientMotionHost(
                  key: const Key('profile_header_motion_host'),
                  visible: widget.visible,
                  duration: FitTrackMotion.ambientDrift,
                  isolateRepaint: false,
                  builder: (context, sharedProgress) => FitTrackAmbientBackdrop(
                    key: const Key('profile_header_motion_backdrop'),
                    progress: sharedProgress,
                    primaryStyle: FitTrackAmbientStyle.animatedGradient,
                    secondaryStyle: FitTrackAmbientStyle.flowingLines,
                    accentColor: theme.colorScheme.primary,
                    intensity: 0.28,
                    opacity: theme.brightness == Brightness.dark ? 0.12 : 0.07,
                    borderRadius: BorderRadius.circular(AppRadii.control),
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                      vertical: AppSpacing.xs,
                    ),
                    visible: widget.visible,
                    child: SectionHeader(
                      title: 'Your profile',
                      subtitle: 'Personal information and fitness details saved to your profile.',
                      leading: _sectionIconWell(
                        theme.colorScheme,
                        Icons.badge_outlined,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                FitTrackEntranceItem(
                  begin: 0.11,
                  end: 0.65,
                  offsetY: 10.0,
                  child: AppCard(
                    key: const Key('profile_personal_card'),
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _cardTitle(
                          theme,
                          'Personal information',
                          icon: Icons.person_outline_rounded,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        _personalContent(),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                FitTrackEntranceItem(
                  begin: 0.22,
                  end: 0.76,
                  offsetY: 10.0,
                  child: AppCard(
                    key: const Key('profile_fitness_card'),
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _cardTitle(
                          theme,
                          'Fitness details',
                          icon: Icons.fitness_center_outlined,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        _fitnessContent(),
                      ],
                    ),
                  ),
                ),
                if (_success != null)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.sm),
                    child: Semantics(
                      key: const Key('profile_status_success'),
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
                            const SizedBox(width: AppSpacing.xs),
                            Expanded(
                              child: Text(
                                _success!,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: successColor,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                if (_hasGeneralError) _sectionErrorBanner(includeReload: true),
                if (_editing) ...[
                  const SizedBox(height: AppSpacing.md),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final vertical =
                          constraints.maxWidth < 380 ||
                          MediaQuery.textScalerOf(context).scale(14) > 18;
                      final cancel = AppActionButton(
                        key: const Key('profile_cancel_edit'),
                        label: 'Cancel',
                        variant: AppButtonVariant.secondary,
                        expand: vertical,
                        onPressed: _saving || _reloading ? null : _cancelEdit,
                      );
                      final save = AppActionButton(
                        key: const Key('profile_save_name'),
                        label: _saving ? 'Saving…' : 'Save changes',
                        variant: AppButtonVariant.primary,
                        isLoading: _saving,
                        expand: vertical,
                        onPressed: _saving || _reloading ? null : _save,
                      );
                      if (vertical) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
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
                  ),
                ],
                const SizedBox(height: AppSpacing.lg),
                SectionHeader(
                  title: 'Goals and settings',
                  subtitle: 'Manage app preferences, nutrition, weight, and fitness targets.',
                  leading: _sectionIconWell(
                    theme.colorScheme,
                    Icons.tune_rounded,
                  ),
                ),
                if (navigationLocked) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    _saving
                        ? 'Saving profile changes. Navigation is temporarily locked.'
                        : 'Save or cancel your edits to open these pages.',
                    key: const Key('profile_navigation_locked_note'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
                const SizedBox(height: AppSpacing.sm),
                FitTrackEntranceItem(
                  begin: 0.33,
                  end: 0.87,
                  offsetY: 10.0,
                  child: AppCard(
                    key: const Key('profile_goals_settings_card'),
                    padding: EdgeInsets.zero,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(AppRadii.card),
                      child: ListTileTheme.merge(
                        iconColor: navigationLocked ? disabledColor : null,
                        textColor: navigationLocked ? disabledColor : null,
                        subtitleTextStyle: navigationLocked
                            ? (theme.listTileTheme.subtitleTextStyle ??
                                      theme.textTheme.bodyMedium)
                                  ?.copyWith(
                                    inherit: false,
                                    color: disabledColor,
                                  )
                            : null,
                        child: Column(
                          children: [
                            SettingsNavigationTile(
                              key: const Key('profile_open_settings'),
                              icon: Icons.settings_outlined,
                              title: 'Settings',
                              subtitle: 'Appearance, notifications, privacy, and account',
                              onTap: navigationLocked ? null : _openSettings,
                            ),
                            const Divider(height: 1, indent: 56),
                            SettingsNavigationTile(
                              key: const Key('profile_open_nutrition_goals'),
                              icon: Icons.restaurant_outlined,
                              title: 'Daily nutrition goals',
                              subtitle: 'Calories and macros for Home daily progress, separate from Fitness targets',
                              onTap: navigationLocked
                                  ? null
                                  : () => _openDestination(
                                      NutritionGoalsPage(
                                        repository: FoodRepositoryScope.goalsOf(
                                          context,
                                        ),
                                      ),
                                    ),
                            ),
                            const Divider(height: 1, indent: 56),
                            SettingsNavigationTile(
                              key: const Key('profile_open_weight_management'),
                              icon: Icons.monitor_weight_outlined,
                              title: 'Weight management',
                              subtitle: 'Weight records and target, separate from Profile weight',
                              onTap: navigationLocked
                                  ? null
                                  : _openWeightManagement,
                            ),
                            const Divider(height: 1, indent: 56),
                            SettingsNavigationTile(
                              key: const Key('open_fitness_goals'),
                              icon: Icons.flag_outlined,
                              title: 'Fitness goals and targets',
                              subtitle: 'Fitness goal, profile weight, and separate nutrition targets',
                              onTap: navigationLocked
                                  ? null
                                  : () => _openDestination(
                                      const FitnessGoalsPage(),
                                    ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                FitTrackEntranceItem(
                  begin: 0.44,
                  end: 1.00,
                  offsetY: 10.0,
                  child: AppCard(
                    key: const Key('profile_account_card'),
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _cardTitle(
                          theme,
                          'Account',
                          icon: Icons.manage_accounts_outlined,
                        ),
                        Builder(
                          builder: (context) {
                            final accountName =
                                _originalAccountName?.trim() ?? '';
                            final profileName = _profile?.fullName.trim() ?? '';
                            final showAccountNameValue =
                                accountName.isEmpty ||
                                accountName != profileName;
                            if (!showAccountNameValue) {
                              return const SizedBox.shrink();
                            }
                            return Padding(
                              padding: const EdgeInsets.only(
                                top: AppSpacing.xs,
                              ),
                              child: LayoutBuilder(
                                builder: (context, constraints) {
                                  final stacked =
                                      constraints.maxWidth < 280 ||
                                      MediaQuery.textScalerOf(context)
                                              .scale(14) >
                                          18;
                                  final label = Text(
                                    'Account display name',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  );
                                  final value = Text(
                                    accountName.isEmpty
                                        ? 'Not provided'
                                        : accountName,
                                    textAlign: stacked
                                        ? TextAlign.start
                                        : TextAlign.end,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      color: accountName.isEmpty
                                          ? theme.colorScheme.onSurfaceVariant
                                          : theme.colorScheme.onSurface,
                                      fontStyle: accountName.isEmpty
                                          ? FontStyle.italic
                                          : null,
                                    ),
                                  );
                                  if (stacked) {
                                    return Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        label,
                                        const SizedBox(height: 2),
                                        value,
                                      ],
                                    );
                                  }
                                  return Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Expanded(child: label),
                                      const SizedBox(width: AppSpacing.md),
                                      Flexible(child: value),
                                    ],
                                  );
                                },
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Semantics(
                          key: const Key('profile_account_name_note'),
                          container: true,
                          label: 'Synchronized automatically from Personal information to Full name.',
                          child: ExcludeSemantics(
                            child: Text.rich(
                              TextSpan(
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                                children: [
                                  const TextSpan(
                                    text: 'Synchronized automatically from Personal information ',
                                  ),
                                  WidgetSpan(
                                    alignment: PlaceholderAlignment.middle,
                                    child: Icon(
                                      Icons.arrow_forward_rounded,
                                      size: AppIconSizes.small,
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                  const TextSpan(text: ' Full name.'),
                                ],
                              ),
                            ),
                          ),
                        ),
                        if ((_profile?.fullName.length ?? 0) > 80)
                          Padding(
                            padding: const EdgeInsets.only(top: AppSpacing.sm),
                            child: Semantics(
                              container: true,
                              label: 'This saved profile name is longer than the supported account display-name limit. Edit it to 80 characters or fewer to synchronize the account name.',
                              child: ExcludeSemantics(
                                child: DecoratedBox(
                                  key: const Key('profile_name_length_warning'),
                                  decoration: BoxDecoration(
                                    color:
                                        theme
                                            .extension<AppSemanticColors>()
                                            ?.warningContainer ??
                                        theme.colorScheme.errorContainer,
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
                                          Icons.warning_amber_rounded,
                                          size: AppIconSizes.standard,
                                          color:
                                              theme
                                                  .extension<
                                                    AppSemanticColors
                                                  >()
                                                  ?.onWarningContainer ??
                                              theme
                                                  .colorScheme
                                                  .onErrorContainer,
                                        ),
                                        const SizedBox(width: AppSpacing.xs),
                                        Expanded(
                                          child: Text(
                                            'This saved profile name is longer than the supported account display-name limit. Edit it to 80 characters or fewer to synchronize the account name.',
                                            style: theme.textTheme.bodySmall
                                                ?.copyWith(
                                                  color:
                                                      theme
                                                          .extension<
                                                            AppSemanticColors
                                                          >()
                                                          ?.onWarningContainer ??
                                                      theme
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
                            ),
                          ),
                        if (_hasAccountError) _sectionErrorBanner(),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                _buildSignOutSection(disabled: _signingOut || navigationLocked),
              ],
            ),
          );

    final scrollView = SingleChildScrollView(
      key: const Key('profile_scroll'),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: AppSizes.pageContentReading,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!isStandaloneRoute) ...[
                const SectionHeader(title: 'Profile', prominent: true),
                const SizedBox(height: AppSpacing.md),
              ],
              bodyContent,
            ],
          ),
        ),
      ),
    );

    return PopScope(
      canPop: canPop,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _handlePop();
      },
      child: isStandaloneRoute
          ? Scaffold(
              appBar: AppBar(title: const Text('Profile')),
              body: SafeArea(child: scrollView),
            )
          : scrollView,
    );
  }
}

class _ProfileAvatar extends StatelessWidget {
  const _ProfileAvatar({required this.name});

  final String? name;

  @override
  Widget build(BuildContext context) {
    final words = name?.trim().split(RegExp(r'\s+')) ?? const <String>[];
    final initials = words
        .where((word) => word.isNotEmpty)
        .take(2)
        .map((word) => String.fromCharCode(word.runes.first).toUpperCase())
        .join();
    final theme = Theme.of(context);
    final brand = context.brandColors;
    final isDark = theme.brightness == Brightness.dark;
    return Semantics(
      key: const Key('profile_header_avatar'),
      container: true,
      image: true,
      label: initials.isEmpty ? 'Profile avatar' : 'Profile avatar, $initials',
      child: ExcludeSemantics(
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: isDark
                ? Border.all(
                    color: brand.electricLime.withValues(alpha: 0.35),
                    width: 1.5,
                  )
                : null,
          ),
          child: CircleAvatar(
            radius: 28,
            backgroundColor: brand.surface,
            foregroundColor: brand.electricLime,
            child: initials.isEmpty
                ? const Icon(Icons.person_outline_rounded, size: 28)
                : Text(
                    initials,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: brand.electricLime,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

class _ProfileErrorBanner extends StatelessWidget {
  const _ProfileErrorBanner({required this.message, this.messageKey});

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

class _ProfileNoticeBox extends StatelessWidget {
  const _ProfileNoticeBox({required this.message, super.key});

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

class _ProfileUiFailure implements Exception {
  const _ProfileUiFailure(this.message, {this.reloadRequired = false});
  final String message;
  final bool reloadRequired;
}
