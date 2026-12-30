import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/motion/ambient_ticker_controller.dart';
import '../../../core/motion/fit_track_motion.dart';
import '../../../core/theme/app_brand_colors.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../core/theme/app_semantic_colors.dart';
import '../../../shared/widgets/app_action_button.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_progress_indicator.dart';

import 'package:fittrack/core/motion/fit_track_ambient_backdrop.dart';

import '../../../shared/widgets/section_header.dart';
import '../../steps/presentation/step_notification_coordinator_scope.dart';
import '../domain/fitness_profile.dart';
import '../domain/personal_profile.dart';
import '../domain/profile_data_repositories.dart';
import '../domain/profile_data_result.dart';
import '../domain/profile_values.dart';
import '../domain/profile_unit_conversion.dart';

class ProfileOnboardingPage extends StatefulWidget {
  const ProfileOnboardingPage({
    required this.repositories,
    required this.onCompleted,
    this.initialProfile,
    this.initialFitnessProfile,
    this.onReload,
    this.visible = true,
    super.key,
  });

  final ProfileDataRepositories repositories;
  final PersonalProfile? initialProfile;
  final FitnessProfile? initialFitnessProfile;
  final Future<void> Function()? onReload;
  final VoidCallback onCompleted;
  final bool visible;

  @override
  State<ProfileOnboardingPage> createState() => _ProfileOnboardingPageState();
}

class _ProfileOnboardingPageState extends State<ProfileOnboardingPage> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _gender;
  late final TextEditingController _height;
  late final TextEditingController _feet;
  late final TextEditingController _inches;
  late final TextEditingController _weight;
  int _step = 0;
  DateTime? _birthDate;
  String? _genderChoice;
  MeasurementSystem? _heightUnit;
  WeightUnit? _weightUnit;
  double? _heightCm;
  double? _weightKg;
  ActivityLevel? _activity;
  FitnessExperience? _experience;
  FitnessGoalCategory? _goal;
  String? _error;
  bool _saving = false;
  bool _saved = false;
  bool _personalSavedInAttempt = false;
  bool _reloadRequired = false;
  PersonalProfile? _savedPersonalVersion;
  FitnessProfile? _savedFitnessVersion;
  bool _heightEdited = false;
  bool _weightEdited = false;

  @override
  void initState() {
    super.initState();
    final profile = widget.initialProfile;
    final fitness = widget.initialFitnessProfile;
    _name = TextEditingController(text: profile?.fullName ?? '');
    _gender = TextEditingController();
    _height = TextEditingController();
    _feet = TextEditingController();
    _inches = TextEditingController();
    _weight = TextEditingController();
    _birthDate = profile?.dateOfBirth;
    _heightCm = profile?.heightCm;
    _heightUnit = profile?.preferredMeasurementUnit;
    _weightKg = fitness?.currentWeightKg;
    _weightUnit = fitness?.preferredWeightUnit;
    _activity = fitness?.activityLevel;
    _experience = fitness?.experienceLevel;
    _goal = fitness?.goalCategory;
    _genderChoice = profile?.gender;
    if (_heightCm != null) _showHeightInSelectedUnit();
    if (_weightKg != null) _showWeightInSelectedUnit();
    if (_genderChoice != null &&
        !const [
          'woman',
          'man',
          'nonbinary',
          'prefer_not_to_say',
        ].contains(_genderChoice)) {
      _gender.text = _genderChoice!;
      _genderChoice = 'self_describe';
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

  void _showHeightInSelectedUnit() {
    final value = _heightCm;
    if (value == null) return;
    if (_heightUnit == MeasurementSystem.imperial) {
      final parts = feetAndInchesFromCentimeters(value);
      _feet.text = '${parts.feet}';
      _inches.text = formatProfileMeasurement(parts.inches, fractionDigits: 1);
    } else {
      _height.text = formatProfileMeasurement(value, fractionDigits: 1);
    }
  }

  void _showWeightInSelectedUnit() {
    final value = _weightKg;
    if (value == null) return;
    _weight.text = formatProfileMeasurement(
      _weightUnit == WeightUnit.lb ? poundsFromKilograms(value) : value,
      fractionDigits: 2,
    );
  }

  void _changeHeightUnit(MeasurementSystem? unit) {
    if (unit == null) return;
    if (_heightEdited && !_readHeight()) return;
    setState(() {
      _heightUnit = unit;
      _height.clear();
      _feet.clear();
      _inches.clear();
      _heightEdited = false;
      _showHeightInSelectedUnit();
    });
  }

  void _changeWeightUnit(WeightUnit? unit) {
    if (unit == null) return;
    if (_weightEdited && !_readWeight()) return;
    setState(() {
      _weightUnit = unit;
      _weightEdited = false;
      _showWeightInSelectedUnit();
    });
  }

  bool _readHeight() {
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
        if (_feet.text.trim().isEmpty && _inches.text.trim().isEmpty) {
          _heightCm = null;
        } else {
          _heightCm = centimetersFromFeetAndInches(
            int.parse(_feet.text.trim().isEmpty ? '0' : _feet.text.trim()),
            double.parse(
              _inches.text.trim().isEmpty ? '0' : _inches.text.trim(),
            ),
          );
        }
      }
      return true;
    } on ProfileValidationException catch (error) {
      _error = error.message;
    } on FormatException catch (error) {
      _error = error.message.isEmpty ? 'Enter a valid height.' : error.message;
    } catch (_) {
      _error = 'Enter a valid height.';
    }
    setState(() {});
    return false;
  }

  bool _readWeight() {
    try {
      _weightKg = _weight.text.trim().isEmpty
          ? null
          : _weightUnit == WeightUnit.lb
          ? kilogramsFromPounds(
              profilePositiveNumber(
                double.parse(_weight.text.trim()),
                'weight',
              )!,
            )
          : profilePositiveNumber(double.parse(_weight.text.trim()), 'weight');
      return true;
    } on ProfileValidationException catch (error) {
      _error = error.message;
    } on FormatException catch (error) {
      _error = error.message.isEmpty ? 'Enter a valid weight.' : error.message;
    } catch (_) {
      _error = 'Enter a valid weight.';
    }
    setState(() {});
    return false;
  }

  bool _validateStep() {
    try {
      if (_step == 0) {
        profileText(_name.text, 'full_name', maxLength: 100);
        if (_genderChoice == 'self_describe') {
          profileText(_gender.text, 'gender', maxLength: 80);
        }
      } else if (_step == 1) {
        if (_heightUnit == null || _weightUnit == null) {
          throw const FormatException('Choose a unit for height and weight.');
        }
        if (_heightEdited && !_readHeight()) return false;
        if (_weightEdited && !_readWeight()) return false;
      }
      setState(() => _error = null);
      return true;
    } on ProfileValidationException catch (error) {
      setState(() => _error = error.message);
    } on FormatException catch (error) {
      setState(
        () => _error = error.message.isEmpty
            ? 'Enter valid numeric values.'
            : error.message,
      );
    } catch (_) {
      setState(() => _error = 'Enter valid numeric values.');
    }
    return false;
  }

  void _continue() {
    if (!_validateStep()) return;
    if (_step < 3) setState(() => _step++);
  }

  Future<void> _save() async {
    if (_saving) return;
    if (!_validateStep()) return;
    final profileRepo = widget.repositories.profile;
    final fitnessRepo = widget.repositories.fitnessProfile;
    final userId = profileRepo.currentUserId;
    if (userId == null || fitnessRepo.currentUserId != userId) {
      setState(
        () => _error =
            'Your session changed. Sign in again to save your profile.',
      );
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
      _personalSavedInAttempt = false;
      _reloadRequired = false;
    });
    try {
      final profile = PersonalProfile(
        userId: userId,
        fullName: _name.text,
        dateOfBirth: _birthDate,
        gender: switch (_genderChoice) {
          'woman' => 'woman',
          'man' => 'man',
          'nonbinary' => 'nonbinary',
          'prefer_not_to_say' => 'prefer_not_to_say',
          'self_describe' => profileText(_gender.text, 'gender', maxLength: 80),
          _ => null,
        },
        heightCm: _heightCm,
        preferredMeasurementUnit: _heightUnit!,
        createdAt:
            _savedPersonalVersion?.createdAt ??
            widget.initialProfile?.createdAt,
        updatedAt:
            _savedPersonalVersion?.updatedAt ??
            widget.initialProfile?.updatedAt,
      );
      final fitness = FitnessProfile(
        userId: userId,
        currentWeightKg: _weightKg,
        preferredWeightUnit: _weightUnit!,
        activityLevel: _activity,
        experienceLevel: _experience,
        goalCategory: _goal,
        createdAt:
            _savedFitnessVersion?.createdAt ??
            widget.initialFitnessProfile?.createdAt,
        updatedAt:
            _savedFitnessVersion?.updatedAt ??
            widget.initialFitnessProfile?.updatedAt,
      );
      final profileResult = await profileRepo.saveProfile(profile);
      if (profileResult case ProfileDataFailure<PersonalProfile>(:final kind)) {
        throw _SaveFailure(
          kind == ProfileFailureKind.conflict
              ? 'Your profile changed in another session. Reload the latest saved profile before continuing.'
              : 'Your personal details could not be saved. Please retry.',
          reloadRequired: kind == ProfileFailureKind.conflict,
        );
      }
      if (profileResult is! ProfileDataSuccess<PersonalProfile>) {
        throw const _SaveFailure(
          'Your personal details could not be saved. Please retry.',
        );
      }
      _savedPersonalVersion = profileResult.value;
      _personalSavedInAttempt = true;
      if (profileRepo.currentUserId != userId ||
          fitnessRepo.currentUserId != userId) {
        throw const _SaveFailure(
          'Your session changed. Sign in again to finish saving your profile.',
        );
      }
      final fitnessResult = await fitnessRepo.saveFitnessProfile(fitness);
      if (fitnessResult case ProfileDataFailure<FitnessProfile>(:final kind)) {
        throw _SaveFailure(
          kind == ProfileFailureKind.conflict
              ? 'Your fitness details changed in another session. Reload the latest saved profile before continuing.'
              : 'Your personal details were saved, but fitness details were not. Retry to finish saving.',
          reloadRequired: kind == ProfileFailureKind.conflict,
        );
      }
      if (fitnessResult is! ProfileDataSuccess<FitnessProfile>) {
        throw const _SaveFailure(
          'Your personal details were saved, but fitness details were not. Retry to finish saving.',
        );
      }
      _savedFitnessVersion = fitnessResult.value;
      if (mounted) {
        StepNotificationCoordinatorScope.refreshMetricsIfPresent(context);
        setState(() {
          _saving = false;
          _saved = true;
        });
      }
    } on _SaveFailure catch (failure) {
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
          _error = _personalSavedInAttempt
              ? 'Your personal details were saved, but fitness details were not. Retry to finish saving.'
              : 'We could not save your profile. Please retry.';
        });
      }
    }
  }

  Future<void> _reloadLatest() async {
    final reload = widget.onReload;
    if (reload == null) return;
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
          'This replaces your current onboarding answers with the latest saved profile. Unsaved answers will be lost.',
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
    if (approved == true && mounted) await reload();
  }

  String _label(Enum? value) => value == null
      ? 'Not provided'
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
          FitnessGoalCategory.improveGeneralFitness => 'General fitness',
          _ => 'Not provided',
        };

  Widget _field(
    String label,
    TextEditingController controller, {
    TextInputType? keyboard,
    String? keyName,
    ValueChanged<String>? onChanged,
  }) => TextFormField(
    key: keyName == null ? null : ValueKey(keyName),
    controller: controller,
    enabled: !_saving,
    keyboardType: keyboard,
    onChanged: onChanged,
    decoration: InputDecoration(labelText: label),
  );

  Widget _dropdown<T>({
    required String label,
    required T? value,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?> onChanged,
    String? keyName,
  }) => DropdownButtonFormField<T>(
    key: keyName == null ? null : ValueKey(keyName),
    initialValue: value,
    isExpanded: true,
    decoration: InputDecoration(labelText: label),
    items: items,
    onChanged: _saving ? null : onChanged,
  );

  DropdownMenuItem<T> _item<T>(T value, String label) =>
      DropdownMenuItem(value: value, child: Text(label));

  Widget _personalStep(ThemeData theme) {
    final birthDateText = _birthDate == null
        ? 'Date of birth (optional)'
        : 'Date of birth: ${_birthDate!.year}-${_birthDate!.month.toString().padLeft(2, '0')}-${_birthDate!.day.toString().padLeft(2, '0')}';
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionHeader(
            title: 'Personal information',
            subtitle: 'Your name is required. The rest is optional.',
            prominent: true,
          ),
          const SizedBox(height: AppSpacing.md),
          _field('Full name *', _name, keyName: 'full-name'),
          const SizedBox(height: AppSpacing.md),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton.icon(
              onPressed: _saving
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
                      final selected = await showDatePicker(
                        context: context,
                        initialDate: initialDate,
                        firstDate: firstDate,
                        lastDate: today,
                      );
                      if (selected != null && mounted) {
                        setState(() => _birthDate = selected);
                      }
                    },
              icon: const ExcludeSemantics(
                child: Icon(
                  Icons.calendar_today_outlined,
                  size: AppIconSizes.standard,
                ),
              ),
              label: Text(
                birthDateText,
                style: _birthDate == null
                    ? null
                    : const TextStyle(
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
              ),
            ),
          ),
          if (_birthDate != null)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: AppActionButton(
                label: 'Clear date',
                variant: AppButtonVariant.text,
                onPressed: _saving
                    ? null
                    : () => setState(() => _birthDate = null),
              ),
            ),
          const SizedBox(height: AppSpacing.md),
          _dropdown<String>(
            label: 'Gender (optional)',
            value: _genderChoice,
            keyName: 'gender',
            onChanged: (value) => setState(() => _genderChoice = value),
            items: [
              _item('woman', 'Woman'),
              _item('man', 'Man'),
              _item('nonbinary', 'Non-binary'),
              _item('prefer_not_to_say', 'Prefer not to say'),
              _item('self_describe', 'Self-describe'),
            ],
          ),
          if (_genderChoice == 'self_describe') ...[
            const SizedBox(height: AppSpacing.md),
            _field('Describe (optional)', _gender, keyName: 'gender-custom'),
          ],
        ],
      ),
    );
  }

  Widget _physicalStep() => AppCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader(
          title: 'Physical details',
          subtitle: 'These details are optional and can be updated later.',
          prominent: true,
        ),
        const SizedBox(height: AppSpacing.md),
        _dropdown<MeasurementSystem>(
          label: 'Height unit',
          value: _heightUnit,
          keyName: 'height-unit',
          onChanged: _changeHeightUnit,
          items: [
            _item(MeasurementSystem.metric, 'Centimeters (cm)'),
            _item(MeasurementSystem.imperial, 'Feet and inches'),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        if (_heightUnit == MeasurementSystem.metric)
          _field(
            'Height in cm (optional)',
            _height,
            keyboard: const TextInputType.numberWithOptions(decimal: true),
            keyName: 'height-cm',
            onChanged: (_) => _heightEdited = true,
          )
        else if (_heightUnit == MeasurementSystem.imperial)
          LayoutBuilder(
            builder: (context, constraints) {
              final scaledBody = MediaQuery.textScalerOf(context).scale(14);
              final stackHeightFields =
                  constraints.maxWidth < 300 || scaledBody > 18;
              final feetField = _field(
                'Feet',
                _feet,
                keyboard: TextInputType.number,
                keyName: 'height-feet',
                onChanged: (_) => _heightEdited = true,
              );
              final inchesField = _field(
                'Inches',
                _inches,
                keyboard: const TextInputType.numberWithOptions(decimal: true),
                keyName: 'height-inches',
                onChanged: (_) => _heightEdited = true,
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
                children: [
                  Expanded(child: feetField),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(child: inchesField),
                ],
              );
            },
          ),
        const SizedBox(height: AppSpacing.lg),
        _dropdown<WeightUnit>(
          label: 'Weight unit',
          value: _weightUnit,
          keyName: 'weight-unit',
          onChanged: _changeWeightUnit,
          items: [
            _item(WeightUnit.kg, 'Kilograms (kg)'),
            _item(WeightUnit.lb, 'Pounds (lb)'),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        _field(
          'Current weight (optional)',
          _weight,
          keyboard: const TextInputType.numberWithOptions(decimal: true),
          keyName: 'weight',
          onChanged: (_) => _weightEdited = true,
        ),
      ],
    ),
  );

  Widget _fitnessStep() => AppCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader(
          title: 'Fitness background',
          subtitle: 'Choose what fits, or leave any answer blank.',
          prominent: true,
        ),
        const SizedBox(height: AppSpacing.md),
        _dropdown<ActivityLevel>(
          label: 'Activity level',
          value: _activity,
          keyName: 'activity',
          onChanged: (v) => setState(() => _activity = v),
          items: [for (final v in ActivityLevel.values) _item(v, _label(v))],
        ),
        const SizedBox(height: AppSpacing.md),
        _dropdown<FitnessExperience>(
          label: 'Fitness experience',
          value: _experience,
          keyName: 'experience',
          onChanged: (v) => setState(() => _experience = v),
          items: [
            for (final v in FitnessExperience.values) _item(v, _label(v)),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        _dropdown<FitnessGoalCategory>(
          label: 'Fitness goal',
          value: _goal,
          keyName: 'goal',
          onChanged: (v) => setState(() => _goal = v),
          items: [
            for (final v in FitnessGoalCategory.values) _item(v, _label(v)),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: AppActionButton(
            label: 'Skip for now',
            variant: AppButtonVariant.text,
            onPressed: _saving
                ? null
                : () => setState(() {
                    _activity = null;
                    _experience = null;
                    _goal = null;
                  }),
          ),
        ),
      ],
    ),
  );

  Widget _reviewStep() => AppCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader(
          title: 'Review your profile',
          subtitle: 'You can go back to edit any answer.',
          prominent: true,
        ),
        const SizedBox(height: AppSpacing.md),
        _summary('Name', _name.text.trim()),
        const Divider(height: AppSpacing.md),
        _summary(
          'Date of birth',
          _birthDate == null
              ? null
              : '${_birthDate!.year}-${_birthDate!.month.toString().padLeft(2, '0')}-${_birthDate!.day.toString().padLeft(2, '0')}',
          numeric: true,
        ),
        const Divider(height: AppSpacing.md),
        _summary(
          'Gender',
          _genderChoice == 'self_describe'
              ? _gender.text.trim()
              : _genderChoice?.replaceAll('_', ' '),
        ),
        const Divider(height: AppSpacing.md),
        _summary(
          'Height',
          _heightCm == null
              ? null
              : '${formatProfileMeasurement(_heightCm!, fractionDigits: 1)} cm',
          numeric: true,
        ),
        const Divider(height: AppSpacing.md),
        _summary(
          'Current weight',
          _weightKg == null
              ? null
              : '${formatProfileMeasurement(_weightKg!, fractionDigits: 2)} kg',
          numeric: true,
        ),
        const Divider(height: AppSpacing.md),
        _summary('Activity', _label(_activity)),
        const Divider(height: AppSpacing.md),
        _summary('Experience', _label(_experience)),
        const Divider(height: AppSpacing.md),
        _summary('Goal', _label(_goal)),
      ],
    ),
  );

  Widget _summary(String label, String? value, {bool numeric = false}) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final trimmed = value?.trim();
    final isEmpty = trimmed == null || trimmed.isEmpty;
    final display = isEmpty ? 'Not provided' : trimmed;
    return Semantics(
      container: true,
      label: '$label: $display',
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: AppSpacing.xs / 2),
              Text(
                display,
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: isEmpty ? colors.onSurfaceVariant : colors.onSurface,
                  fontStyle: isEmpty ? FontStyle.italic : null,
                  fontFeatures: numeric && !isEmpty
                      ? const [FontFeature.tabularFigures()]
                      : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _errorBanner(ThemeData theme) {
    final colors = theme.colorScheme;
    return Semantics(
      container: true,
      liveRegion: true,
      label: _error,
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
                    _error!,
                    key: const ValueKey('onboarding-error'),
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final brand =
        theme.extension<AppBrandColors>() ??
        (isDark ? AppBrandColors.dark : AppBrandColors.light);
    final semantic =
        theme.extension<AppSemanticColors>() ??
        (isDark ? AppSemanticColors.dark : AppSemanticColors.light);

    if (_saved) {
      return Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: AppSizes.pageContentCompact,
                ),
                child: AppCard(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      AmbientMotionHost(
                        key: const Key('onboarding_complete_motion_host'),
                        visible: widget.visible,
                        duration: FitTrackMotion.ambient,
                        isolateRepaint: false,
                        builder: (context, sharedProgress) =>
                            FitTrackAmbientBackdrop(
                              key: const Key(
                                'onboarding_complete_motion_backdrop',
                              ),
                              progress: sharedProgress,
                              primaryStyle:
                                  FitTrackAmbientStyle.animatedGradient,
                              secondaryStyle:
                                  FitTrackAmbientStyle.floatingParticles,
                              gradientColors: [
                                semantic.successContainer,
                                colors.primary,
                                semantic.successContainer,
                              ],
                              accentColor: semantic.success,
                              secondaryAccentColor: brand.electricLime,
                              intensity: 0.44,
                              opacity: isDark ? 0.16 : 0.11,
                              borderRadius: BorderRadius.circular(
                                AppRadii.control,
                              ),
                              padding: const EdgeInsets.all(AppSpacing.md),
                              visible: widget.visible,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Center(
                                    child: ExcludeSemantics(
                                      child: Container(
                                        width: 72,
                                        height: 72,
                                        decoration: BoxDecoration(
                                          color: semantic.successContainer,
                                          shape: BoxShape.circle,
                                        ),
                                        child: Icon(
                                          Icons.check_circle_outline,
                                          size: AppIconSizes.illustration,
                                          color: semantic.onSuccessContainer,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: AppSpacing.md),
                                  Semantics(
                                    container: true,
                                    header: true,
                                    child: Text(
                                      'Profile saved',
                                      textAlign: TextAlign.center,
                                      style: theme.textTheme.headlineSmall,
                                    ),
                                  ),
                                  const SizedBox(height: AppSpacing.sm),
                                  Text(
                                    'Your profile and fitness details are ready.',
                                    textAlign: TextAlign.center,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      AppActionButton(
                        label: 'Continue to FitTrack',
                        leadingIcon: Icons.arrow_forward_rounded,
                        expand: true,
                        onPressed: widget.onCompleted,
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

    final stepWidget = switch (_step) {
      0 => _personalStep(theme),
      1 => _physicalStep(),
      2 => _fitnessStep(),
      _ => _reviewStep(),
    };

    return Scaffold(
      appBar: AppBar(title: const Text('Set up your profile')),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md,
                  AppSpacing.sm,
                  AppSpacing.md,
                  AppSpacing.sm,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: AppSizes.pageContentReading,
                    ),
                    child: AmbientMotionHost(
                      key: const Key('onboarding_header_motion_host'),
                      visible: widget.visible,
                      duration: FitTrackMotion.ambientDrift,
                      isolateRepaint: false,
                      builder: (context, sharedProgress) =>
                          FitTrackAmbientBackdrop(
                            key: const Key('onboarding_header_motion_backdrop'),
                            progress: sharedProgress,
                            primaryStyle: FitTrackAmbientStyle.animatedGradient,
                            secondaryStyle: FitTrackAmbientStyle.flowingLines,
                            gradientColors: [
                              brand.surface.withValues(
                                alpha: isDark ? 0.45 : 0.08,
                              ),
                              colors.primary.withValues(
                                alpha: isDark ? 0.22 : 0.14,
                              ),
                              brand.electricLime.withValues(
                                alpha: isDark ? 0.14 : 0.08,
                              ),
                            ],
                            accentColor: colors.primary,
                            secondaryAccentColor: colors.secondary,
                            intensity: 0.34,
                            opacity: isDark ? 0.14 : 0.08,
                            borderRadius: BorderRadius.circular(
                              AppRadii.control,
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.md,
                              vertical: AppSpacing.sm,
                            ),
                            visible: widget.visible,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                  'Step ${_step + 1} of 4',
                                  style: theme.textTheme.labelLarge?.copyWith(
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: AppSpacing.sm),
                                AppProgressIndicator(
                                  semanticsLabel: 'Profile setup progress',
                                  progress: (_step + 1) / 4,
                                  semanticsValue: 'Step ${_step + 1} of 4',
                                ),
                              ],
                            ),
                          ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.md,
                    AppSpacing.sm,
                    AppSpacing.md,
                    AppSpacing.lg,
                  ),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: AppSizes.pageContentReading,
                      ),
                      child: stepWidget,
                    ),
                  ),
                ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.md,
                    AppSpacing.xs,
                    AppSpacing.md,
                    0,
                  ),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: AppSizes.pageContentReading,
                      ),
                      child: _errorBanner(theme),
                    ),
                  ),
                ),
              if (_reloadRequired && widget.onReload != null)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                  ),
                  child: AppActionButton(
                    key: const Key('onboarding_reload_latest'),
                    label: 'Reload latest saved profile',
                    leadingIcon: Icons.sync,
                    variant: AppButtonVariant.text,
                    onPressed: _saving ? null : _reloadLatest,
                  ),
                ),
              Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: AppSizes.pageContentReading,
                    ),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final hasBack = _step > 0;
                        final vertical =
                            hasBack &&
                            (constraints.maxWidth < 360 ||
                                MediaQuery.textScalerOf(context).scale(14) >
                                    20);
                        final backButton = AppActionButton(
                          label: 'Back',
                          variant: AppButtonVariant.secondary,
                          expand: vertical,
                          onPressed: _saving
                              ? null
                              : () => setState(() {
                                  _step--;
                                  _error = null;
                                }),
                        );
                        final primaryButton = _step < 3
                            ? AppActionButton(
                                label: 'Continue',
                                expand: vertical,
                                onPressed: _continue,
                              )
                            : AppActionButton(
                                label: _saving ? 'Saving…' : 'Save profile',
                                isLoading: _saving,
                                expand: vertical,
                                onPressed: _saving ? null : _save,
                              );
                        if (vertical) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              primaryButton,
                              const SizedBox(height: AppSpacing.sm),
                              backButton,
                            ],
                          );
                        }
                        return Row(
                          children: [
                            if (hasBack) backButton,
                            const Spacer(),
                            primaryButton,
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SaveFailure implements Exception {
  const _SaveFailure(this.message, {this.reloadRequired = false});
  final String message;
  final bool reloadRequired;
}
