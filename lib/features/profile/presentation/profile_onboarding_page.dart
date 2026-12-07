import 'package:flutter/material.dart';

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
    super.key,
  });

  final ProfileDataRepositories repositories;
  final PersonalProfile? initialProfile;
  final FitnessProfile? initialFitnessProfile;
  final Future<void> Function()? onReload;
  final VoidCallback onCompleted;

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
    keyboardType: keyboard,
    onChanged: onChanged,
    decoration: InputDecoration(
      labelText: label,
      border: const OutlineInputBorder(),
    ),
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
    decoration: InputDecoration(
      labelText: label,
      border: const OutlineInputBorder(),
    ),
    items: items,
    onChanged: onChanged,
  );

  DropdownMenuItem<T> _item<T>(T value, String label) =>
      DropdownMenuItem(value: value, child: Text(label));

  Widget _personalStep() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        'Personal information',
        style: Theme.of(context).textTheme.headlineSmall,
      ),
      const SizedBox(height: 8),
      const Text('Your name is required. The rest is optional.'),
      const SizedBox(height: 20),
      _field('Full name *', _name, keyName: 'full-name'),
      const SizedBox(height: 16),
      OutlinedButton.icon(
        onPressed: () async {
          final selected = await showDatePicker(
            context: context,
            initialDate: _birthDate ?? DateTime(2000),
            firstDate: DateTime(1900),
            lastDate: DateTime.now(),
          );
          if (selected != null) setState(() => _birthDate = selected);
        },
        icon: const Icon(Icons.calendar_today_outlined),
        label: Text(
          _birthDate == null
              ? 'Date of birth (optional)'
              : 'Date of birth: ${_birthDate!.year}-${_birthDate!.month.toString().padLeft(2, '0')}-${_birthDate!.day.toString().padLeft(2, '0')}',
        ),
      ),
      if (_birthDate != null)
        TextButton(
          onPressed: () => setState(() => _birthDate = null),
          child: const Text('Clear date'),
        ),
      const SizedBox(height: 12),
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
        const SizedBox(height: 12),
        _field('Describe (optional)', _gender, keyName: 'gender-custom'),
      ],
    ],
  );

  Widget _physicalStep() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        'Physical details',
        style: Theme.of(context).textTheme.headlineSmall,
      ),
      const SizedBox(height: 8),
      const Text('These details are optional and can be updated later.'),
      const SizedBox(height: 20),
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
      const SizedBox(height: 12),
      if (_heightUnit == MeasurementSystem.metric)
        _field(
          'Height in cm (optional)',
          _height,
          keyboard: const TextInputType.numberWithOptions(decimal: true),
          keyName: 'height-cm',
          onChanged: (_) => _heightEdited = true,
        )
      else if (_heightUnit == MeasurementSystem.imperial)
        Row(
          children: [
            Expanded(
              child: _field(
                'Feet',
                _feet,
                keyboard: TextInputType.number,
                keyName: 'height-feet',
                onChanged: (_) => _heightEdited = true,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _field(
                'Inches',
                _inches,
                keyboard: const TextInputType.numberWithOptions(decimal: true),
                keyName: 'height-inches',
                onChanged: (_) => _heightEdited = true,
              ),
            ),
          ],
        ),
      const SizedBox(height: 20),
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
      const SizedBox(height: 12),
      _field(
        'Current weight (optional)',
        _weight,
        keyboard: const TextInputType.numberWithOptions(decimal: true),
        keyName: 'weight',
        onChanged: (_) => _weightEdited = true,
      ),
    ],
  );

  Widget _fitnessStep() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        'Fitness background',
        style: Theme.of(context).textTheme.headlineSmall,
      ),
      const SizedBox(height: 8),
      const Text('Choose what fits, or leave any answer blank.'),
      const SizedBox(height: 20),
      _dropdown<ActivityLevel>(
        label: 'Activity level',
        value: _activity,
        keyName: 'activity',
        onChanged: (v) => setState(() => _activity = v),
        items: [for (final v in ActivityLevel.values) _item(v, _label(v))],
      ),
      const SizedBox(height: 16),
      _dropdown<FitnessExperience>(
        label: 'Fitness experience',
        value: _experience,
        keyName: 'experience',
        onChanged: (v) => setState(() => _experience = v),
        items: [for (final v in FitnessExperience.values) _item(v, _label(v))],
      ),
      const SizedBox(height: 16),
      _dropdown<FitnessGoalCategory>(
        label: 'Fitness goal',
        value: _goal,
        keyName: 'goal',
        onChanged: (v) => setState(() => _goal = v),
        items: [
          for (final v in FitnessGoalCategory.values) _item(v, _label(v)),
        ],
      ),
      Align(
        alignment: Alignment.centerRight,
        child: TextButton(
          onPressed: () => setState(() {
            _activity = null;
            _experience = null;
            _goal = null;
          }),
          child: const Text('Skip for now'),
        ),
      ),
    ],
  );

  Widget _reviewStep() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        'Review your profile',
        style: Theme.of(context).textTheme.headlineSmall,
      ),
      const SizedBox(height: 8),
      const Text('You can go back to edit any answer.'),
      const SizedBox(height: 20),
      _summary('Name', _name.text.trim()),
      _summary(
        'Date of birth',
        _birthDate == null
            ? null
            : '${_birthDate!.year}-${_birthDate!.month.toString().padLeft(2, '0')}-${_birthDate!.day.toString().padLeft(2, '0')}',
      ),
      _summary(
        'Gender',
        _genderChoice == 'self_describe'
            ? _gender.text.trim()
            : _genderChoice?.replaceAll('_', ' '),
      ),
      _summary(
        'Height',
        _heightCm == null
            ? null
            : '${formatProfileMeasurement(_heightCm!, fractionDigits: 1)} cm',
      ),
      _summary(
        'Current weight',
        _weightKg == null
            ? null
            : '${formatProfileMeasurement(_weightKg!, fractionDigits: 2)} kg',
      ),
      _summary('Activity', _label(_activity)),
      _summary('Experience', _label(_experience)),
      _summary('Goal', _label(_goal)),
    ],
  );

  Widget _summary(String label, String? value) => ListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(label),
    subtitle: Text(value == null || value.isEmpty ? 'Not provided' : value),
  );

  @override
  Widget build(BuildContext context) {
    if (_saved) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.check_circle_outline, size: 56),
                const SizedBox(height: 16),
                Text(
                  'Profile saved',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                const Text('Your profile and fitness details are ready.'),
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: widget.onCompleted,
                  child: const Text('Continue to FitTrack'),
                ),
              ],
            ),
          ),
        ),
      );
    }
    final stepWidget = switch (_step) {
      0 => _personalStep(),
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
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Step ${_step + 1} of 4',
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                    const SizedBox(height: 8),
                    LinearProgressIndicator(value: (_step + 1) / 4),
                  ],
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 640),
                    child: stepWidget,
                  ),
                ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Text(
                    _error!,
                    key: const ValueKey('onboarding-error'),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              if (_reloadRequired && widget.onReload != null)
                TextButton.icon(
                  key: const Key('onboarding_reload_latest'),
                  onPressed: _saving ? null : _reloadLatest,
                  icon: const Icon(Icons.sync),
                  label: const Text('Reload latest saved profile'),
                ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    if (_step > 0)
                      OutlinedButton(
                        onPressed: _saving
                            ? null
                            : () => setState(() {
                                _step--;
                                _error = null;
                              }),
                        child: const Text('Back'),
                      ),
                    const Spacer(),
                    if (_step < 3)
                      FilledButton(
                        onPressed: _continue,
                        child: const Text('Continue'),
                      )
                    else
                      FilledButton(
                        onPressed: _saving ? null : _save,
                        child: Text(_saving ? 'Saving…' : 'Save profile'),
                      ),
                  ],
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
