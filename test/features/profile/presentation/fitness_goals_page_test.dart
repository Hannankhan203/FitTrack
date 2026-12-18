import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/features/profile/domain/fitness_targets.dart';
import 'package:fittrack/features/profile/domain/profile_data_result.dart';
import 'package:fittrack/features/profile/domain/profile_values.dart';
import 'package:fittrack/features/profile/presentation/fitness_goals_page.dart';
import 'package:fittrack/features/profile/presentation/profile_repository_scope.dart';
import 'package:fittrack/features/nutrition/presentation/nutrition_goals_page.dart';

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
        'Home daily nutrition progress uses separate Daily Nutrition Goals',
      ),
      findsOneWidget,
    );
    await tester.ensureVisible(
      find.byKey(const Key('fitness_targets_manage_home_nutrition_goals')),
    );
    await tester.tap(
      find.byKey(const Key('fitness_targets_manage_home_nutrition_goals')),
    );
    await tester.pumpAndSettle();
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
      await tester.pumpAndSettle();
      await tester.tap(find.text('Gain muscle').last);
      await tester.pumpAndSettle();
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
      await tester.pumpAndSettle();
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
    await tester.pumpAndSettle();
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
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pounds (lb)').last);
      await tester.pumpAndSettle();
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
      await tester.pumpAndSettle();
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
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('goals_error')), findsOneWidget);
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
      await tester.pumpAndSettle();
      await tester.tap(find.text('Improve general fitness').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('daily_calories')), '1900');
      await tester.ensureVisible(find.byKey(const Key('goals_save')));
      await tester.tap(find.byKey(const Key('goals_save')));
      await tester.pumpAndSettle();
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
      await tester.pumpAndSettle();
      expect(data.fitness.saveCalls, 2);
      expect(data.targets.saveCalls, 2);
      expect(
        data.fitness.existingProfile?.goalCategory,
        FitnessGoalCategory.improveGeneralFitness,
      );
      expect(data.targets.existingTargets?.dailyCalorieTarget, 1900);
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
    await tester.pumpAndSettle();
    expect(find.text('Discard changes?'), findsOneWidget);
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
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
    await tester.pumpAndSettle();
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
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('goals_reload_latest')), findsOneWidget);
    expect(data.targets.existingTargets?.dailyCalorieTarget, 2000);

    data.targets.existingTargets = FitnessTargets(
      userId: fakeProfileUserId,
      dailyCalorieTarget: 2300,
    );
    await tester.ensureVisible(find.byKey(const Key('goals_reload_latest')));
    await tester.tap(find.byKey(const Key('goals_reload_latest')));
    await tester.pumpAndSettle();
    expect(find.text('Reload latest goals?'), findsOneWidget);
    await tester.tap(find.text('Reload'));
    await tester.pumpAndSettle();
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
    await tester.pumpAndSettle();
    await _tapEdit(tester);
    await tester.ensureVisible(find.byKey(const Key('goals_save')));
    expect(tester.takeException(), isNull);
    expect(
      Theme.of(tester.element(find.byKey(const Key('goals_save')))).brightness,
      Brightness.dark,
    );
  });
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
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      home: ProfileRepositoryScope(
        repositories: data.bundle,
        child: const FitnessGoalsPage(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tapEdit(WidgetTester tester) async {
  await tester.ensureVisible(find.byKey(const Key('goals_edit')));
  await tester.tap(find.byKey(const Key('goals_edit')));
  await tester.pumpAndSettle();
}
