import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/core/constants/app_spacing.dart';
import 'package:fittrack/core/theme/app_semantic_colors.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/profile/domain/fitness_profile.dart';
import 'package:fittrack/features/profile/domain/fitness_profile_repository.dart';
import 'package:fittrack/features/profile/domain/fitness_targets.dart';
import 'package:fittrack/features/profile/domain/profile_data_repositories.dart';
import 'package:fittrack/features/profile/domain/profile_data_result.dart';
import 'package:fittrack/features/profile/domain/profile_values.dart';
import 'package:fittrack/features/profile/presentation/fitness_goals_page.dart';
import 'package:fittrack/features/profile/presentation/profile_repository_scope.dart';
import 'package:fittrack/features/nutrition/presentation/nutrition_goals_page.dart';
import 'package:fittrack/shared/widgets/app_action_button.dart';
import 'package:fittrack/shared/widgets/app_card.dart';
import 'package:fittrack/shared/widgets/app_loading_indicator.dart';
import 'package:fittrack/shared/widgets/section_header.dart';

import '../../../fakes/fake_profile_repositories.dart';

void main() {
  testWidgets('shows missing targets as not set without invented values', (
    tester,
  ) async {
    final data = FakeProfileRepositories(
      existingFitnessProfile: existingFitnessProfile(),
    );
    await _open(tester, data);
    expect(find.text('Lose weight'), findsNothing);
    expect(find.text('Not set'), findsWidgets);
    expect(find.text('75 kg'), findsOneWidget);
    expect(data.targets.loadCalls, 1);
  });

  testWidgets('distinguishes fitness targets from Home nutrition goals', (
    tester,
  ) async {
    final data = FakeProfileRepositories(
      existingFitnessProfile: existingFitnessProfile(),
    );
    await _open(tester, data);
    expect(find.text('Fitness goal'), findsOneWidget);
    expect(find.text('Profile nutrition targets'), findsOneWidget);
    expect(
      find.textContaining(
        'Stored with Fitness Targets and separate from Home daily nutrition progress. Use Daily nutrition goals to update Home progress.',
      ),
      findsOneWidget,
    );
    await tester.ensureVisible(
      find.byKey(const Key('fitness_targets_manage_home_nutrition_goals')),
    );
    await tester.tap(
      find.byKey(const Key('fitness_targets_manage_home_nutrition_goals')),
    );
    await _pumpSettleSafe(tester);
    expect(find.byType(NutritionGoalsPage), findsOneWidget);
  });

  testWidgets(
    'creates manual targets and changes goal while preserving fitness details',
    (tester) async {
      final data = FakeProfileRepositories(
        existingFitnessProfile: existingFitnessProfile(),
      );
      await _open(tester, data);
      await _tapEdit(tester);
      await tester.ensureVisible(find.byKey(const Key('goal_category')));
      await tester.tap(find.byKey(const Key('goal_category')));
      await _pumpSettleSafe(tester);
      await tester.tap(find.text('Gain muscle').last);
      await _pumpSettleSafe(tester);
      await tester.enterText(find.byKey(const Key('target_weight')), '68.5');
      await tester.enterText(find.byKey(const Key('daily_calories')), '2200');
      await tester.enterText(find.byKey(const Key('daily_protein')), '140');
      await tester.enterText(
        find.byKey(const Key('daily_carbohydrates')),
        '260',
      );
      await tester.enterText(find.byKey(const Key('daily_fat')), '70');
      await tester.ensureVisible(find.byKey(const Key('goals_save')));
      await tester.tap(find.byKey(const Key('goals_save')));
      await _pumpSettleSafe(tester);
      expect(data.fitness.saveCalls, 1);
      expect(
        data.fitness.existingProfile?.goalCategory,
        FitnessGoalCategory.gainMuscle,
      );
      expect(
        data.fitness.existingProfile?.activityLevel,
        ActivityLevel.moderatelyActive,
      );
      expect(
        data.fitness.existingProfile?.experienceLevel,
        FitnessExperience.beginner,
      );
      expect(data.fitness.existingProfile?.currentWeightKg, 75);
      expect(data.targets.saveCalls, 1);
      expect(data.targets.existingTargets?.userId, fakeProfileUserId);
      expect(data.targets.existingTargets?.currentWeightKg, 75);
      expect(data.targets.existingTargets?.targetWeightKg, 68.5);
      expect(data.targets.existingTargets?.dailyCalorieTarget, 2200);
      expect(data.targets.existingTargets?.dailyProteinTargetGrams, 140);
      expect(data.targets.existingTargets?.dailyCarbohydrateTargetGrams, 260);
      expect(data.targets.existingTargets?.dailyFatTargetGrams, 70);
      expect(find.text('Fitness goals and targets saved.'), findsOneWidget);
      _expectLiveRegion(tester, find.byKey(const Key('goals_status_success')));
    },
  );

  testWidgets('updates existing targets and clears fields to null', (
    tester,
  ) async {
    final data = FakeProfileRepositories(
      existingFitnessProfile: existingFitnessProfile(),
      existingTargets: FitnessTargets(
        userId: fakeProfileUserId,
        currentWeightKg: 75,
        targetWeightKg: 70,
        dailyCalorieTarget: 2000,
        dailyProteinTargetGrams: 120,
        dailyCarbohydrateTargetGrams: 220,
        dailyFatTargetGrams: 65,
      ),
    );
    await _open(tester, data);
    await _tapEdit(tester);
    await tester.enterText(find.byKey(const Key('daily_calories')), '');
    await tester.enterText(find.byKey(const Key('daily_protein')), '');
    await tester.ensureVisible(find.byKey(const Key('goals_save')));
    await tester.tap(find.byKey(const Key('goals_save')));
    await _pumpSettleSafe(tester);
    expect(data.targets.saveCalls, 1);
    expect(data.targets.existingTargets?.dailyCalorieTarget, isNull);
    expect(data.targets.existingTargets?.dailyProteinTargetGrams, isNull);
    expect(data.targets.existingTargets?.targetWeightKg, 70);
    expect(data.targets.existingTargets?.dailyCarbohydrateTargetGrams, 220);
    expect(data.targets.existingTargets?.dailyFatTargetGrams, 65);
  });

  testWidgets(
    'unit preference change preserves canonical current and target weight',
    (tester) async {
      final data = FakeProfileRepositories(
        existingFitnessProfile: existingFitnessProfile(),
        existingTargets: FitnessTargets(
          userId: fakeProfileUserId,
          currentWeightKg: 75,
          targetWeightKg: 68,
        ),
      );
      await _open(tester, data);
      await _tapEdit(tester);
      await tester.ensureVisible(find.byKey(const Key('weight_unit')));
      await tester.tap(find.byKey(const Key('weight_unit')));
      await _pumpSettleSafe(tester);
      await tester.tap(find.text('Pounds (lb)').last);
      await _pumpSettleSafe(tester);
      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('current_weight')))
            .controller!
            .text,
        '165.35',
      );
      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('target_weight')))
            .controller!
            .text,
        '149.91',
      );
      await tester.ensureVisible(find.byKey(const Key('goals_save')));
      await tester.tap(find.byKey(const Key('goals_save')));
      await _pumpSettleSafe(tester);
      expect(data.fitness.saveCalls, 1);
      expect(data.targets.saveCalls, 0);
      expect(data.fitness.existingProfile?.currentWeightKg, 75);
      expect(data.fitness.existingProfile?.preferredWeightUnit, WeightUnit.lb);
      expect(data.targets.existingTargets?.targetWeightKg, 68);
      expect(find.text('165.35 lb'), findsOneWidget);
      expect(find.text('149.91 lb'), findsOneWidget);
    },
  );

  testWidgets(
    'rejects invalid weight, calorie, and macro entries before saving',
    (tester) async {
      final data = FakeProfileRepositories(
        existingFitnessProfile: existingFitnessProfile(),
      );
      await _open(tester, data);
      await _tapEdit(tester);
      await tester.enterText(find.byKey(const Key('current_weight')), '0');
      await tester.enterText(find.byKey(const Key('daily_calories')), '0');
      await tester.enterText(find.byKey(const Key('daily_protein')), '-2');
      await tester.ensureVisible(find.byKey(const Key('goals_save')));
      await tester.tap(find.byKey(const Key('goals_save')));
      await _pumpSettleSafe(tester);
      expect(find.byKey(const Key('goals_error')), findsNothing);
      expect(
        tester
            .widget<TextField>(
              find.descendant(
                of: find.byKey(const Key('current_weight')),
                matching: find.byType(TextField),
              ),
            )
            .decoration
            ?.errorText,
        contains('Current weight'),
      );
      expect(data.fitness.saveCalls, 0);
      expect(data.targets.saveCalls, 0);
    },
  );

  testWidgets(
    'partial goal save reports failure and retains targets for retry',
    (tester) async {
      final data = FakeProfileRepositories(
        existingFitnessProfile: existingFitnessProfile(),
      );
      data.targets.saveResults.add(
        const ProfileDataFailure(ProfileFailureKind.unavailable),
      );
      await _open(tester, data);
      await _tapEdit(tester);
      await tester.ensureVisible(find.byKey(const Key('goal_category')));
      await tester.tap(find.byKey(const Key('goal_category')));
      await _pumpSettleSafe(tester);
      await tester.tap(find.text('Improve general fitness').last);
      await _pumpSettleSafe(tester);
      await tester.enterText(find.byKey(const Key('daily_calories')), '1900');
      await tester.ensureVisible(find.byKey(const Key('goals_save')));
      await tester.tap(find.byKey(const Key('goals_save')));
      await _pumpSettleSafe(tester);
      expect(
        find.textContaining('fitness goal was saved, but targets were not'),
        findsOneWidget,
      );
      _expectLiveRegion(tester, find.byKey(const Key('goals_error')));
      expect(
        data.fitness.existingProfile?.goalCategory,
        FitnessGoalCategory.improveGeneralFitness,
      );
      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('daily_calories')))
            .controller!
            .text,
        '1900',
      );
      await tester.ensureVisible(find.byKey(const Key('goals_save')));
      await tester.tap(find.byKey(const Key('goals_save')));
      await _pumpSettleSafe(tester);
      expect(data.fitness.saveCalls, 1);
      expect(data.targets.saveCalls, 2);
      expect(
        data.fitness.existingProfile?.goalCategory,
        FitnessGoalCategory.improveGeneralFitness,
      );
      expect(data.targets.existingTargets?.dailyCalorieTarget, 1900);
      expect(find.text('Improve general fitness'), findsOneWidget);
      expect(find.text('1900 kcal'), findsOneWidget);
    },
  );

  testWidgets('cancel asks before discarding unsaved target edits', (
    tester,
  ) async {
    final data = FakeProfileRepositories(
      existingFitnessProfile: existingFitnessProfile(),
    );
    await _open(tester, data);
    await _tapEdit(tester);
    await tester.enterText(find.byKey(const Key('daily_calories')), '2100');
    await tester.ensureVisible(find.text('Cancel'));
    await tester.tap(find.text('Cancel'));
    await _pumpSettleSafe(tester);
    expect(find.text('Discard changes?'), findsOneWidget);
    await tester.tap(find.text('Discard'));
    await _pumpSettleSafe(tester);
    expect(data.targets.saveCalls, 0);
    expect(find.byKey(const Key('goals_edit')), findsOneWidget);
  });

  testWidgets('target load errors can retry safely', (tester) async {
    final data = FakeProfileRepositories(
      existingFitnessProfile: existingFitnessProfile(),
    );
    data.targets.loadOverride = const ProfileDataFailure(
      ProfileFailureKind.permissionDenied,
    );
    await _open(tester, data);
    expect(
      find.textContaining('permission to access fitness targets'),
      findsOneWidget,
    );
    data.targets.loadOverride = null;
    await tester.ensureVisible(find.byKey(const Key('goals_retry_load')));
    await tester.tap(find.byKey(const Key('goals_retry_load')));
    await _pumpSettleSafe(tester);
    expect(find.byKey(const Key('goals_edit')), findsOneWidget);
    expect(data.targets.loadCalls, 2);
  });

  testWidgets('target conflict offers confirmed reload of latest values', (
    tester,
  ) async {
    final data = FakeProfileRepositories(
      existingFitnessProfile: existingFitnessProfile(),
      existingTargets: FitnessTargets(
        userId: fakeProfileUserId,
        dailyCalorieTarget: 2000,
      ),
    );
    data.targets.saveResults.add(
      const ProfileDataFailure(ProfileFailureKind.conflict),
    );
    await _open(tester, data);
    await _tapEdit(tester);
    await tester.enterText(find.byKey(const Key('daily_calories')), '2100');
    await tester.ensureVisible(find.byKey(const Key('goals_save')));
    await tester.tap(find.byKey(const Key('goals_save')));
    await _pumpSettleSafe(tester);
    expect(find.byKey(const Key('goals_reload_latest')), findsOneWidget);
    expect(data.targets.existingTargets?.dailyCalorieTarget, 2000);

    data.targets.existingTargets = FitnessTargets(
      userId: fakeProfileUserId,
      dailyCalorieTarget: 2300,
    );
    await tester.ensureVisible(find.byKey(const Key('goals_reload_latest')));
    await tester.tap(find.byKey(const Key('goals_reload_latest')));
    await _pumpSettleSafe(tester);
    expect(find.text('Reload latest goals?'), findsOneWidget);
    await tester.tap(find.text('Reload'));
    await _pumpSettleSafe(tester);
    expect(find.text('2300 kcal'), findsOneWidget);
    expect(data.targets.saveCalls, 1);
  });

  testWidgets('Fitness Goals fits narrow dark layout with larger text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final data = FakeProfileRepositories(
      existingFitnessProfile: existingFitnessProfile(),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(useMaterial3: true),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(1.5)),
          child: child!,
        ),
        home: ProfileRepositoryScope(
          repositories: data.bundle,
          child: const FitnessGoalsPage(),
        ),
      ),
    );
    await _pumpSettleSafe(tester);
    await _tapEdit(tester);
    await tester.ensureVisible(find.byKey(const Key('goals_save')));
    expect(tester.takeException(), isNull);
    expect(
      Theme.of(tester.element(find.byKey(const Key('goals_save')))).brightness,
      Brightness.dark,
    );
  });

  testWidgets(
    'preserves genuine weight edits across kg/lb unit switches without false warnings',
    (tester) async {
      final data = FakeProfileRepositories(
        existingFitnessProfile: existingFitnessProfile(),
        existingTargets: FitnessTargets(
          userId: fakeProfileUserId,
          currentWeightKg: 75,
          targetWeightKg: 68,
        ),
      );
      await tester.pumpWidget(
        ProfileRepositoryScope(
          repositories: data.bundle,
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () => Navigator.of(context).push<void>(
                      MaterialPageRoute<void>(
                        builder: (_) => const FitnessGoalsPage(),
                      ),
                    ),
                    child: const Text('Go to Goals'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await _pumpSettleSafe(tester);
      await tester.tap(find.text('Go to Goals'));
      await _pumpSettleSafe(tester);

      // Harmless unit round-trips do not trigger false discard warnings.
      await _tapEdit(tester);
      await tester.ensureVisible(find.byKey(const Key('weight_unit')));
      await tester.tap(find.byKey(const Key('weight_unit')));
      await _pumpSettleSafe(tester);
      await tester.tap(find.text('Pounds (lb)').last);
      await _pumpSettleSafe(tester);
      await tester.ensureVisible(find.byKey(const Key('weight_unit')));
      await tester.tap(find.byKey(const Key('weight_unit')));
      await _pumpSettleSafe(tester);
      await tester.tap(find.text('Kilograms (kg)').last);
      await _pumpSettleSafe(tester);
      await tester.ensureVisible(find.text('Cancel'));
      await tester.tap(find.text('Cancel'));
      await _pumpSettleSafe(tester);
      expect(find.text('Discard changes?'), findsNothing);
      expect(find.byKey(const Key('goals_edit')), findsOneWidget);

      // Re-entering equivalent rounded display values across units causes no false warning.
      await _tapEdit(tester);
      await tester.ensureVisible(find.byKey(const Key('weight_unit')));
      await tester.tap(find.byKey(const Key('weight_unit')));
      await _pumpSettleSafe(tester);
      await tester.tap(find.text('Pounds (lb)').last);
      await _pumpSettleSafe(tester);
      await tester.enterText(find.byKey(const Key('current_weight')), '165.35');
      await tester.enterText(find.byKey(const Key('target_weight')), '149.91');
      await tester.ensureVisible(find.byKey(const Key('weight_unit')));
      await tester.tap(find.byKey(const Key('weight_unit')));
      await _pumpSettleSafe(tester);
      await tester.tap(find.text('Kilograms (kg)').last);
      await _pumpSettleSafe(tester);
      await tester.ensureVisible(find.text('Cancel'));
      await tester.tap(find.text('Cancel'));
      await _pumpSettleSafe(tester);
      expect(find.text('Discard changes?'), findsNothing);

      // Genuine edits survive unit round-trips for Cancel, system Back, and Save.
      await _tapEdit(tester);
      await tester.enterText(find.byKey(const Key('current_weight')), '77');
      await tester.enterText(find.byKey(const Key('target_weight')), '66');
      await tester.ensureVisible(find.byKey(const Key('weight_unit')));
      await tester.tap(find.byKey(const Key('weight_unit')));
      await _pumpSettleSafe(tester);
      await tester.tap(find.text('Pounds (lb)').last);
      await _pumpSettleSafe(tester);
      await tester.ensureVisible(find.byKey(const Key('weight_unit')));
      await tester.tap(find.byKey(const Key('weight_unit')));
      await _pumpSettleSafe(tester);
      await tester.tap(find.text('Kilograms (kg)').last);
      await _pumpSettleSafe(tester);

      await tester.ensureVisible(find.text('Cancel'));
      await tester.tap(find.text('Cancel'));
      await _pumpSettleSafe(tester);
      expect(find.text('Discard changes?'), findsOneWidget);
      await tester.tap(find.text('Keep editing'));
      await _pumpSettleSafe(tester);

      await tester.binding.handlePopRoute();
      await _pumpSettleSafe(tester);
      expect(find.text('Discard changes?'), findsOneWidget);
      await tester.tap(find.text('Keep editing'));
      await _pumpSettleSafe(tester);

      await tester.ensureVisible(find.byKey(const Key('goals_save')));
      await tester.tap(find.byKey(const Key('goals_save')));
      await _pumpSettleSafe(tester);
      expect(data.fitness.existingProfile?.currentWeightKg, 77);
      expect(data.targets.existingTargets?.currentWeightKg, 77);
      expect(data.targets.existingTargets?.targetWeightKg, 66);
    },
  );

  testWidgets(
    'current weight edit with null targets persists after unit conversion',
    (tester) async {
      final data = FakeProfileRepositories(
        existingFitnessProfile: existingFitnessProfile(),
      );
      await _open(tester, data);
      await _tapEdit(tester);
      await tester.enterText(find.byKey(const Key('current_weight')), '77');
      await tester.ensureVisible(find.byKey(const Key('weight_unit')));
      await tester.tap(find.byKey(const Key('weight_unit')));
      await _pumpSettleSafe(tester);
      await tester.tap(find.text('Pounds (lb)').last);
      await _pumpSettleSafe(tester);
      await tester.ensureVisible(find.byKey(const Key('goals_save')));
      await tester.tap(find.byKey(const Key('goals_save')));
      await _pumpSettleSafe(tester);

      expect(data.fitness.saveCalls, 1);
      expect(data.targets.saveCalls, 1);
      expect(data.targets.existingTargets?.currentWeightKg, 77);
    },
  );

  testWidgets('blocks editing on initial load failure until retry succeeds', (
    tester,
  ) async {
    final data = FakeProfileRepositories(
      existingFitnessProfile: existingFitnessProfile(),
    );
    data.targets.loadOverride = const ProfileDataFailure(
      ProfileFailureKind.unavailable,
    );
    await _open(tester, data);

    expect(find.byKey(const Key('goals_error')), findsOneWidget);
    expect(find.byKey(const Key('goals_retry_load')), findsOneWidget);
    expect(find.byKey(const Key('goals_edit')), findsNothing);
    expect(find.text('Selected goal'), findsNothing);

    data.targets.loadOverride = null;
    await tester.ensureVisible(find.byKey(const Key('goals_retry_load')));
    await tester.tap(find.byKey(const Key('goals_retry_load')));
    await _pumpSettleSafe(tester);

    expect(find.byKey(const Key('goals_edit')), findsOneWidget);
    expect(find.text('75 kg'), findsOneWidget);
  });

  testWidgets(
    'disables fields, dropdowns, and nutrition navigation while editing and saving',
    (tester) async {
      final pendingSave = Completer<ProfileDataResult<FitnessProfile>>();
      final data = FakeProfileRepositories(
        existingFitnessProfile: existingFitnessProfile(),
      );
      final gatedFitness = _GatedFitnessProfileRepository(
        data.fitness,
        pendingSave: pendingSave,
      );
      final bundle = ProfileDataRepositories(
        profile: data.profile,
        fitnessProfile: gatedFitness,
        fitnessTargets: data.targets,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: ProfileRepositoryScope(
            repositories: bundle,
            child: const FitnessGoalsPage(),
          ),
        ),
      );
      await _pumpSettleSafe(tester);

      expect(
        tester
            .widget<OutlinedButton>(
              find.byKey(
                const Key('fitness_targets_manage_home_nutrition_goals'),
              ),
            )
            .onPressed,
        isNotNull,
      );

      await _tapEdit(tester);
      expect(
        tester
            .widget<OutlinedButton>(
              find.byKey(
                const Key('fitness_targets_manage_home_nutrition_goals'),
              ),
            )
            .onPressed,
        isNull,
      );

      await tester.ensureVisible(find.byKey(const Key('goal_category')));
      await tester.tap(find.byKey(const Key('goal_category')));
      await _pumpSettleSafe(tester);
      await tester.tap(find.text('Gain muscle').last);
      await _pumpSettleSafe(tester);
      await tester.enterText(find.byKey(const Key('daily_calories')), '2150');
      await tester.ensureVisible(find.byKey(const Key('goals_save')));
      await tester.tap(find.byKey(const Key('goals_save')));
      await tester.pump();

      for (final key in const [
        'current_weight',
        'target_weight',
        'daily_calories',
        'daily_protein',
        'daily_carbohydrates',
        'daily_fat',
      ]) {
        expect(
          tester.widget<TextFormField>(find.byKey(Key(key))).enabled,
          isFalse,
          reason: '$key should be disabled while saving',
        );
      }
      expect(
        tester
            .widget<DropdownButtonFormField<FitnessGoalCategory>>(
              find.byKey(const Key('goal_category')),
            )
            .onChanged,
        isNull,
      );
      expect(
        tester
            .widget<DropdownButtonFormField<WeightUnit>>(
              find.byKey(const Key('weight_unit')),
            )
            .onChanged,
        isNull,
      );
      expect(
        tester
            .widget<OutlinedButton>(
              find.byKey(
                const Key('fitness_targets_manage_home_nutrition_goals'),
              ),
            )
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<FilledButton>(
              find.descendant(
                of: find.byKey(const Key('goals_save')),
                matching: find.byType(FilledButton),
              ),
            )
            .onPressed,
        isNull,
      );
      _expectLiveRegion(tester, find.byKey(const Key('goals_save')));
      final semantics = tester.ensureSemantics();
      try {
        expect(
          tester
              .getSemantics(find.byKey(const Key('goals_save')))
              .getSemanticsData()
              .label,
          'Saving…',
        );
      } finally {
        semantics.dispose();
      }

      final updated = FitnessProfile(
        userId: fakeProfileUserId,
        currentWeightKg: 75,
        preferredWeightUnit: WeightUnit.kg,
        activityLevel: ActivityLevel.moderatelyActive,
        experienceLevel: FitnessExperience.beginner,
        goalCategory: FitnessGoalCategory.gainMuscle,
      );
      data.fitness.existingProfile = updated;
      pendingSave.complete(ProfileDataSuccess(updated));
      await _pumpSettleSafe(tester);

      expect(
        tester
            .widget<OutlinedButton>(
              find.byKey(
                const Key('fitness_targets_manage_home_nutrition_goals'),
              ),
            )
            .onPressed,
        isNotNull,
      );
      expect(find.text('Fitness goals and targets saved.'), findsOneWidget);
    },
  );

  testWidgets('cancelling edit clears reloadRequired after conflict', (
    tester,
  ) async {
    final data = FakeProfileRepositories(
      existingFitnessProfile: existingFitnessProfile(),
      existingTargets: FitnessTargets(
        userId: fakeProfileUserId,
        dailyCalorieTarget: 2000,
      ),
    );
    data.targets.saveResults.add(
      const ProfileDataFailure(ProfileFailureKind.conflict),
    );
    await _open(tester, data);
    await _tapEdit(tester);
    await tester.enterText(find.byKey(const Key('daily_calories')), '2100');
    await tester.ensureVisible(find.byKey(const Key('goals_save')));
    await tester.tap(find.byKey(const Key('goals_save')));
    await _pumpSettleSafe(tester);
    expect(find.byKey(const Key('goals_reload_latest')), findsOneWidget);

    await tester.ensureVisible(find.text('Cancel'));
    await tester.tap(find.text('Cancel'));
    await _pumpSettleSafe(tester);
    expect(find.text('Discard changes?'), findsOneWidget);
    await tester.tap(find.text('Discard'));
    await _pumpSettleSafe(tester);

    expect(find.byKey(const Key('goals_reload_latest')), findsNothing);
    expect(find.byKey(const Key('goals_error')), findsNothing);
    expect(find.byKey(const Key('goals_edit')), findsOneWidget);
  });

  testWidgets(
    'uses shared loading, section headers, action buttons, layout width, and semantic success color',
    (tester) async {
      final pendingLoad = Completer<ProfileDataResult<FitnessProfile?>>();
      final data = FakeProfileRepositories(
        existingFitnessProfile: existingFitnessProfile(),
      );
      final gatedFitness = _GatedFitnessProfileRepository(
        data.fitness,
        pendingLoad: pendingLoad,
      );
      final bundle = ProfileDataRepositories(
        profile: data.profile,
        fitnessProfile: gatedFitness,
        fitnessTargets: data.targets,
      );

      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: ProfileRepositoryScope(
            repositories: bundle,
            child: const FitnessGoalsPage(),
          ),
        ),
      );
      await tester.pump();

      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is AppLoadingIndicator &&
              widget.key == const Key('goals_loading') &&
              widget.presentation == LoadingPresentation.page,
        ),
        findsOneWidget,
      );

      pendingLoad.complete(ProfileDataSuccess(existingFitnessProfile()));
      await _pumpSettleSafe(tester);

      expect(
        find.ancestor(
          of: find.byType(AppCard).first,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is ConstrainedBox &&
                widget.constraints.maxWidth == AppSizes.pageContentReading,
          ),
        ),
        findsOneWidget,
      );

      final semantics = tester.ensureSemantics();
      try {
        for (final title in const [
          'Fitness goal',
          'Weight targets',
          'Profile nutrition targets',
        ]) {
          expect(
            find.byWidgetPredicate(
              (widget) => widget is SectionHeader && widget.title == title,
            ),
            findsOneWidget,
          );
          expect(
            tester
                .getSemantics(find.text(title))
                .getSemanticsData()
                .flagsCollection
                .isHeader,
            isTrue,
            reason: '$title should expose semantic header flag',
          );
        }
      } finally {
        semantics.dispose();
      }

      expect(
        tester.widget<AppActionButton>(find.byKey(const Key('goals_edit'))),
        isA<AppActionButton>(),
      );
      final editSize = tester.getSize(find.byKey(const Key('goals_edit')));
      expect(editSize.width, greaterThanOrEqualTo(AppSizes.minimumTapTarget));
      expect(editSize.height, greaterThanOrEqualTo(AppSizes.minimumTapTarget));

      await _tapEdit(tester);
      expect(
        tester.widget<AppActionButton>(find.byKey(const Key('goals_cancel'))),
        isA<AppActionButton>(),
      );
      expect(
        tester.widget<AppActionButton>(find.byKey(const Key('goals_save'))),
        isA<AppActionButton>(),
      );

      await tester.enterText(find.byKey(const Key('daily_calories')), '2200');
      await tester.ensureVisible(find.byKey(const Key('goals_save')));
      await tester.tap(find.byKey(const Key('goals_save')));
      await _pumpSettleSafe(tester);

      final expectedSuccess = AppTheme.light
          .extension<AppSemanticColors>()!
          .success;
      final successIcon = tester.widget<Icon>(
        find.descendant(
          of: find.byKey(const Key('goals_status_success')),
          matching: find.byIcon(Icons.check_circle_outline),
        ),
      );
      final successText = tester.widget<Text>(
        find.descendant(
          of: find.byKey(const Key('goals_status_success')),
          matching: find.text('Fitness goals and targets saved.'),
        ),
      );
      expect(successIcon.color, expectedSuccess);
      expect(successText.style?.color, expectedSuccess);
      _expectLiveRegion(tester, find.byKey(const Key('goals_status_success')));
    },
  );

  testWidgets('retry and reload action buttons meet minimum tap target sizes', (
    tester,
  ) async {
    final data = FakeProfileRepositories(
      existingFitnessProfile: existingFitnessProfile(),
      existingTargets: FitnessTargets(
        userId: fakeProfileUserId,
        dailyCalorieTarget: 2000,
      ),
    );
    data.targets.loadOverride = const ProfileDataFailure(
      ProfileFailureKind.unavailable,
    );
    await _open(tester, data, theme: AppTheme.light);

    expect(
      tester.widget<AppActionButton>(find.byKey(const Key('goals_retry_load'))),
      isA<AppActionButton>(),
    );
    final retrySize = tester.getSize(find.byKey(const Key('goals_retry_load')));
    expect(retrySize.width, greaterThanOrEqualTo(AppSizes.minimumTapTarget));
    expect(retrySize.height, greaterThanOrEqualTo(AppSizes.minimumTapTarget));

    data.targets.loadOverride = null;
    await tester.tap(find.byKey(const Key('goals_retry_load')));
    await _pumpSettleSafe(tester);

    data.targets.saveResults.add(
      const ProfileDataFailure(ProfileFailureKind.conflict),
    );
    await _tapEdit(tester);
    await tester.enterText(find.byKey(const Key('daily_calories')), '2100');
    await tester.ensureVisible(find.byKey(const Key('goals_save')));
    await tester.tap(find.byKey(const Key('goals_save')));
    await _pumpSettleSafe(tester);

    expect(
      tester.widget<AppActionButton>(
        find.byKey(const Key('goals_reload_latest')),
      ),
      isA<AppActionButton>(),
    );
    final reloadSize = tester.getSize(
      find.byKey(const Key('goals_reload_latest')),
    );
    expect(reloadSize.width, greaterThanOrEqualTo(AppSizes.minimumTapTarget));
    expect(reloadSize.height, greaterThanOrEqualTo(AppSizes.minimumTapTarget));
  });

  testWidgets(
    'shows validation errors near fields, scrolls invalid field into view, and clears on correction',
    (tester) async {
      final data = FakeProfileRepositories(
        existingFitnessProfile: existingFitnessProfile(),
      );
      await _open(
        tester,
        data,
        size: const Size(360, 640),
        theme: AppTheme.light,
      );
      await _tapEdit(tester);

      await tester.enterText(find.byKey(const Key('current_weight')), '0');
      await tester.enterText(find.byKey(const Key('daily_calories')), '0');
      await tester.ensureVisible(find.byKey(const Key('goals_save')));
      await tester.tap(find.byKey(const Key('goals_save')));
      await _pumpSettleSafe(tester);

      final weightCard = find.ancestor(
        of: find.byKey(const Key('current_weight')),
        matching: find.byType(AppCard),
      );
      expect(
        find.descendant(
          of: weightCard,
          matching: find.byKey(const Key('goals_error')),
        ),
        findsNothing,
      );
      expect(
        tester
            .widget<TextField>(
              find.descendant(
                of: find.byKey(const Key('current_weight')),
                matching: find.byType(TextField),
              ),
            )
            .decoration
            ?.errorText,
        contains('Current weight'),
      );
      final weightFieldTop = tester
          .getTopLeft(find.byKey(const Key('current_weight')))
          .dy;
      expect(weightFieldTop, greaterThanOrEqualTo(0));
      expect(weightFieldTop, lessThan(640));

      // Correcting current_weight clears its inline and section errors immediately.
      await tester.enterText(find.byKey(const Key('current_weight')), '74');
      await tester.pump();
      expect(
        tester
            .widget<TextField>(
              find.descendant(
                of: find.byKey(const Key('current_weight')),
                matching: find.byType(TextField),
              ),
            )
            .decoration
            ?.errorText,
        isNull,
      );
      expect(find.byKey(const Key('goals_error')), findsNothing);

      // Re-submitting now catches daily_calories inline and inside nutrition card.
      await tester.ensureVisible(find.byKey(const Key('goals_save')));
      await tester.tap(find.byKey(const Key('goals_save')));
      await _pumpSettleSafe(tester);

      final nutritionCard = find.ancestor(
        of: find.byKey(const Key('daily_calories')),
        matching: find.byType(AppCard),
      );
      expect(
        find.descendant(
          of: nutritionCard,
          matching: find.byKey(const Key('goals_error')),
        ),
        findsOneWidget,
      );
      expect(
        tester
            .widget<TextField>(
              find.descendant(
                of: find.byKey(const Key('daily_calories')),
                matching: find.byType(TextField),
              ),
            )
            .decoration
            ?.errorText,
        contains('Daily calories must be a positive whole number'),
      );

      // Correcting daily_calories clears its inline and section errors immediately.
      await tester.enterText(find.byKey(const Key('daily_calories')), '2100');
      await tester.pump();
      expect(
        tester
            .widget<TextField>(
              find.descendant(
                of: find.byKey(const Key('daily_calories')),
                matching: find.byType(TextField),
              ),
            )
            .decoration
            ?.errorText,
        isNull,
      );
      expect(find.byKey(const Key('goals_error')), findsNothing);
    },
  );

  testWidgets(
    'equivalent integer target representations do not trigger false discard or redundant saves',
    (tester) async {
      final data = FakeProfileRepositories(
        existingFitnessProfile: existingFitnessProfile(),
        existingTargets: FitnessTargets(
          userId: fakeProfileUserId,
          currentWeightKg: 75,
          targetWeightKg: 68,
          dailyCalorieTarget: 2000,
          dailyProteinTargetGrams: 120,
          dailyCarbohydrateTargetGrams: 220,
          dailyFatTargetGrams: 65,
        ),
      );
      await tester.pumpWidget(
        ProfileRepositoryScope(
          repositories: data.bundle,
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () => Navigator.of(context).push<void>(
                      MaterialPageRoute<void>(
                        builder: (_) => const FitnessGoalsPage(),
                      ),
                    ),
                    child: const Text('Open Goals'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await _pumpSettleSafe(tester);
      await tester.tap(find.text('Open Goals'));
      await _pumpSettleSafe(tester);

      await _tapEdit(tester);
      await tester.enterText(find.byKey(const Key('daily_calories')), '02000');
      await tester.enterText(find.byKey(const Key('daily_protein')), '0120');
      await tester.ensureVisible(find.text('Cancel'));
      await tester.tap(find.text('Cancel'));
      await _pumpSettleSafe(tester);
      expect(find.text('Discard changes?'), findsNothing);
      expect(find.byKey(const Key('goals_edit')), findsOneWidget);

      await _tapEdit(tester);
      await tester.enterText(find.byKey(const Key('daily_calories')), '02000');
      await tester.ensureVisible(find.byKey(const Key('goals_save')));
      await tester.tap(find.byKey(const Key('goals_save')));
      await _pumpSettleSafe(tester);
      expect(data.fitness.saveCalls, 0);
      expect(data.targets.saveCalls, 0);

      await _tapEdit(tester);
      await tester.enterText(find.byKey(const Key('daily_calories')), '02000');
      await tester.binding.handlePopRoute();
      await _pumpSettleSafe(tester);
      expect(find.text('Discard changes?'), findsNothing);
      expect(find.byType(FitnessGoalsPage), findsNothing);
    },
  );

  testWidgets(
    'kg/lb unit round trip avoids redundant saves while genuine weight changes persist',
    (tester) async {
      final data = FakeProfileRepositories(
        existingFitnessProfile: existingFitnessProfile(),
        existingTargets: FitnessTargets(
          userId: fakeProfileUserId,
          currentWeightKg: 75,
          targetWeightKg: 68,
        ),
      );
      await _open(tester, data);

      await _tapEdit(tester);
      await tester.ensureVisible(find.byKey(const Key('weight_unit')));
      await tester.tap(find.byKey(const Key('weight_unit')));
      await _pumpSettleSafe(tester);
      await tester.tap(find.text('Pounds (lb)').last);
      await _pumpSettleSafe(tester);
      await tester.ensureVisible(find.byKey(const Key('weight_unit')));
      await tester.tap(find.byKey(const Key('weight_unit')));
      await _pumpSettleSafe(tester);
      await tester.tap(find.text('Kilograms (kg)').last);
      await _pumpSettleSafe(tester);
      await tester.ensureVisible(find.byKey(const Key('goals_save')));
      await tester.tap(find.byKey(const Key('goals_save')));
      await _pumpSettleSafe(tester);

      expect(data.fitness.saveCalls, 0);
      expect(data.targets.saveCalls, 0);

      await _tapEdit(tester);
      await tester.enterText(find.byKey(const Key('current_weight')), '75.25');
      await tester.enterText(find.byKey(const Key('target_weight')), '67.75');
      await tester.ensureVisible(find.byKey(const Key('goals_save')));
      await tester.tap(find.byKey(const Key('goals_save')));
      await _pumpSettleSafe(tester);

      expect(data.fitness.saveCalls, 1);
      expect(data.targets.saveCalls, 1);
      expect(data.fitness.existingProfile?.currentWeightKg, 75.25);
      expect(data.targets.existingTargets?.currentWeightKg, 75.25);
      expect(data.targets.existingTargets?.targetWeightKg, 67.75);
    },
  );

  testWidgets(
    'announces live-region feedback when back navigation is blocked during save or reload',
    (tester) async {
      final pendingSave = Completer<ProfileDataResult<FitnessProfile>>();
      final pendingReload = Completer<ProfileDataResult<FitnessProfile?>>();
      final data = FakeProfileRepositories(
        existingFitnessProfile: existingFitnessProfile(),
        existingTargets: FitnessTargets(
          userId: fakeProfileUserId,
          dailyCalorieTarget: 2000,
        ),
      );
      final gatedFitness = _GatedFitnessProfileRepository(
        data.fitness,
        pendingSave: pendingSave,
      );
      final bundle = ProfileDataRepositories(
        profile: data.profile,
        fitnessProfile: gatedFitness,
        fitnessTargets: data.targets,
      );

      await tester.pumpWidget(
        ProfileRepositoryScope(
          repositories: bundle,
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () => Navigator.of(context).push<void>(
                      MaterialPageRoute<void>(
                        builder: (_) => const FitnessGoalsPage(),
                      ),
                    ),
                    child: const Text('Open Goals'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await _pumpSettleSafe(tester);
      await tester.tap(find.text('Open Goals'));
      await _pumpSettleSafe(tester);

      await _tapEdit(tester);
      await tester.ensureVisible(find.byKey(const Key('goal_category')));
      await tester.tap(find.byKey(const Key('goal_category')));
      await _pumpSettleSafe(tester);
      await tester.tap(find.text('Gain muscle').last);
      await _pumpSettleSafe(tester);
      await tester.ensureVisible(find.byKey(const Key('goals_save')));
      await tester.tap(find.byKey(const Key('goals_save')));
      await tester.pump();

      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.byType(FitnessGoalsPage), findsOneWidget);
      final saveNotice = find.byKey(
        const Key('goals_blocked_navigation_notice'),
      );
      expect(saveNotice, findsOneWidget);
      _expectLiveRegion(tester, saveNotice);
      expect(
        find.text(
          'Wait for your fitness goals to finish saving before leaving.',
        ),
        findsOneWidget,
      );

      final updated = FitnessProfile(
        userId: fakeProfileUserId,
        currentWeightKg: 75,
        preferredWeightUnit: WeightUnit.kg,
        activityLevel: ActivityLevel.moderatelyActive,
        experienceLevel: FitnessExperience.beginner,
        goalCategory: FitnessGoalCategory.gainMuscle,
      );
      data.fitness.existingProfile = updated;
      pendingSave.complete(ProfileDataSuccess(updated));
      await _pumpSettleSafe(tester);
      expect(saveNotice, findsNothing);

      // Trigger conflict to test blocked navigation notice during reload.
      data.targets.saveResults.add(
        const ProfileDataFailure(ProfileFailureKind.conflict),
      );
      await _tapEdit(tester);
      await tester.enterText(find.byKey(const Key('daily_calories')), '2100');
      await tester.ensureVisible(find.byKey(const Key('goals_save')));
      await tester.tap(find.byKey(const Key('goals_save')));
      await _pumpSettleSafe(tester);

      gatedFitness.pendingLoad = pendingReload;
      await tester.ensureVisible(find.byKey(const Key('goals_reload_latest')));
      await tester.tap(find.byKey(const Key('goals_reload_latest')));
      await _pumpSettleSafe(tester);
      await tester.tap(find.text('Reload'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.byType(FitnessGoalsPage), findsOneWidget);
      final reloadNotice = find.byKey(
        const Key('goals_blocked_navigation_notice'),
      );
      expect(reloadNotice, findsOneWidget);
      _expectLiveRegion(tester, reloadNotice);
      expect(
        find.text(
          'Wait for the latest fitness goals to finish loading before leaving.',
        ),
        findsOneWidget,
      );

      pendingReload.complete(ProfileDataSuccess(updated));
      await _pumpSettleSafe(tester);
      expect(reloadNotice, findsNothing);
    },
  );

  testWidgets(
    'uses consistent Discard action label when leaving with unsaved changes',
    (tester) async {
      final data = FakeProfileRepositories(
        existingFitnessProfile: existingFitnessProfile(),
      );
      await tester.pumpWidget(
        ProfileRepositoryScope(
          repositories: data.bundle,
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () => Navigator.of(context).push<void>(
                      MaterialPageRoute<void>(
                        builder: (_) => const FitnessGoalsPage(),
                      ),
                    ),
                    child: const Text('Open Goals'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await _pumpSettleSafe(tester);
      await tester.tap(find.text('Open Goals'));
      await _pumpSettleSafe(tester);

      await _tapEdit(tester);
      await tester.ensureVisible(find.byKey(const Key('daily_calories')));
      await tester.enterText(find.byKey(const Key('daily_calories')), '2400');
      FocusManager.instance.primaryFocus?.unfocus();
      tester.testTextInput.hide();
      await _pumpSettleSafe(tester);

      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('daily_calories')))
            .controller
            ?.text,
        '2400',
      );
      expect(
        find.descendant(
          of: find.byType(FitnessGoalsPage),
          matching: find.byWidgetPredicate(
            (widget) => widget is PopScope && !widget.canPop,
          ),
        ),
        findsOneWidget,
      );

      await tester.binding.handlePopRoute();
      await _pumpSettleSafe(tester);

      expect(find.text('Discard changes?'), findsOneWidget);
      expect(find.text('Keep editing'), findsOneWidget);
      expect(find.text('Discard'), findsOneWidget);
      expect(find.text('Discard and leave'), findsNothing);
      await tester.tap(find.text('Discard'));
      await _pumpSettleSafe(tester);
      expect(find.byType(FitnessGoalsPage), findsNothing);
      expect(find.text('Open Goals'), findsOneWidget);
    },
  );
}

void _expectLiveRegion(WidgetTester tester, Finder finder) {
  final semantics = tester.ensureSemantics();
  try {
    expect(
      tester
          .getSemantics(finder)
          .getSemanticsData()
          .flagsCollection
          .isLiveRegion,
      isTrue,
    );
  } finally {
    semantics.dispose();
  }
}

Future<void> _open(
  WidgetTester tester,
  FakeProfileRepositories data, {
  Size size = const Size(420, 900),
  ThemeData? theme,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: theme,
      home: ProfileRepositoryScope(
        repositories: data.bundle,
        child: const FitnessGoalsPage(),
      ),
    ),
  );
  await _pumpSettleSafe(tester);
}

Future<void> _tapEdit(WidgetTester tester) async {
  await tester.ensureVisible(find.byKey(const Key('goals_edit')));
  await tester.tap(find.byKey(const Key('goals_edit')));
  await _pumpSettleSafe(tester);
}

class _GatedFitnessProfileRepository implements FitnessProfileRepository {
  _GatedFitnessProfileRepository(
    this._inner, {
    this.pendingLoad,
    this.pendingSave,
  });

  final FakeFitnessProfileRepository _inner;
  Completer<ProfileDataResult<FitnessProfile?>>? pendingLoad;
  final Completer<ProfileDataResult<FitnessProfile>>? pendingSave;

  @override
  String? get currentUserId => _inner.currentUserId;

  @override
  Future<ProfileDataResult<FitnessProfile?>> loadCurrentFitnessProfile() {
    if (pendingLoad != null && !pendingLoad!.isCompleted) {
      return pendingLoad!.future;
    }
    return _inner.loadCurrentFitnessProfile();
  }

  @override
  Future<ProfileDataResult<FitnessProfile>> saveFitnessProfile(
    FitnessProfile profile,
  ) {
    if (pendingSave != null && !pendingSave!.isCompleted) {
      return pendingSave!.future;
    }
    return _inner.saveFitnessProfile(profile);
  }
}

Future<void> _pumpSettleSafe(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump();
}
