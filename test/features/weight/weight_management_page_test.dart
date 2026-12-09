import 'dart:async';

import 'package:fittrack/features/home/presentation/home_page.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/auth_session_controller.dart';
import 'package:fittrack/features/auth/presentation/auth_repository_scope.dart';
import 'package:fittrack/features/profile/domain/personal_profile.dart';
import 'package:fittrack/features/profile/domain/fitness_targets.dart';
import 'package:fittrack/features/profile/domain/profile_data_result.dart';
import 'package:fittrack/features/profile/domain/profile_values.dart';
import 'package:fittrack/features/profile/presentation/profile_repository_scope.dart';
import 'package:fittrack/features/weight/domain/bmi_calculator.dart';
import 'package:fittrack/features/weight/domain/weight_goal.dart';
import 'package:fittrack/features/weight/domain/weight_record.dart';
import 'package:fittrack/features/weight/domain/weight_repository.dart';
import 'package:fittrack/features/weight/presentation/weight_management_page.dart';
import 'package:fittrack/features/weight/presentation/weight_repository_scope.dart';
import 'package:fittrack/features/weight/presentation/bmi_range_indicator.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../fakes/fake_auth_repository.dart';
import '../../fakes/fake_profile_repositories.dart';

const _owner = '123e4567-e89b-42d3-a456-426614174000';
final _today = DateTime(
  DateTime.now().year,
  DateTime.now().month,
  DateTime.now().day,
);
final _now = DateTime.now().toUtc();

void main() {
  group('Weight Management page', () {
    testWidgets('Home opens weight management without another tab', (
      tester,
    ) async {
      final records = _FakeRecords();
      final goals = _FakeGoals();
      await tester.pumpWidget(
        MaterialApp(
          home: WeightRepositoryScope(
            repositories: WeightRepositories(records: records, goals: goals),
            child: const HomePage(),
          ),
        ),
      );
      await tester.ensureVisible(
        find.byKey(const Key('home_open_weight_management')),
      );
      await tester.tap(find.byKey(const Key('home_open_weight_management')));
      await tester.pumpAndSettle();
      expect(find.text('Weight Management'), findsOneWidget);
      await _scrollDown(tester);
      expect(find.text('Recent measurements'), findsOneWidget);
    });

    testWidgets(
      'shows latest weight, target difference, and newest-first history',
      (tester) async {
        final records = _FakeRecords()
          ..values.addAll([
            _record(
              id: '123e4567-e89b-42d3-a456-426614174001',
              kg: 72.5,
              day: _today,
            ),
            _record(
              id: '123e4567-e89b-42d3-a456-426614174002',
              kg: 73.25,
              day: _today.subtract(const Duration(days: 2)),
            ),
          ]);
        final goals = _FakeGoals()..goal = _goal(target: 70, date: _today);
        await _pumpPage(tester, records, goals);
        expect(find.text('72.50 kg'), findsWidgets);
        expect(
          find.byKey(const Key('weight_target_difference')),
          findsOneWidget,
        );
        expect(find.text('2.50 kg above your target'), findsOneWidget);
        final rows = tester.widgetList<Text>(
          find.descendant(
            of: find.byType(WeightManagementPage),
            matching: find.byType(Text),
          ),
        );
        expect(
          rows.map((text) => text.data).whereType<String>(),
          contains('72.50 kg'),
        );
        await _scrollDown(tester);
        expect(find.text('73.25 kg'), findsOneWidget);
      },
    );

    testWidgets('empty records and goal are distinct and offer first actions', (
      tester,
    ) async {
      await _pumpPage(tester, _FakeRecords(), _FakeGoals());
      expect(find.text('No weight recorded'), findsOneWidget);
      await _scrollDown(tester);
      expect(find.text('Not set'), findsOneWidget);
      expect(find.byKey(const Key('weight_empty_add')), findsOneWidget);
    });

    testWidgets('history errors can be retried', (tester) async {
      final failed = _FakeRecords()..failHistory = true;
      await _pumpPage(tester, failed, _FakeGoals());
      expect(find.byKey(const Key('weight_load_error')), findsOneWidget);
      failed.failHistory = false;
      await tester.tap(find.byKey(const Key('weight_retry_load')));
      await tester.pumpAndSettle();
      expect(find.text('No weight recorded'), findsOneWidget);
    });

    testWidgets('stale older page is discarded after account changes', (
      tester,
    ) async {
      final records = _FakeRecords()
        ..values.addAll(
          List.generate(
            6,
            (i) => _record(
              id: '123e4567-e89b-42d3-a456-${(100000000000 + i).toString()}',
              kg: 70.0 + i,
              day: _today.subtract(Duration(days: i)),
            ),
          ),
        );
      final pending = Completer<WeightResult<List<WeightRecord>>>();
      records.pendingNextPage = pending;
      await _pumpPage(tester, records, _FakeGoals());
      expect(find.byKey(const Key('weight_load_error')), findsNothing);
      expect(find.text('No weight recorded'), findsNothing);
      await tester.scrollUntilVisible(
        find.byKey(const Key('weight_load_more')),
        400,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('weight_management_scroll')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.ensureVisible(find.byKey(const Key('weight_load_more')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('weight_load_more')));
      await tester.pump();
      records.activeOwner = '123e4567-e89b-42d3-a456-426614174099';
      pending.complete(
        WeightSuccess([
          _record(
            id: '123e4567-e89b-42d3-a456-426614174099',
            owner: records.activeOwner!,
            kg: 60,
            day: _today.subtract(const Duration(days: 7)),
          ),
        ]),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Your account changed while weight history was loading.'),
        findsOneWidget,
      );
      expect(find.text('70.00 kg'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('initial loading and profile read failures are distinct', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: WeightManagementPage(
            repositories: WeightRepositories(
              records: _FakeRecords(),
              goals: _FakeGoals(),
            ),
          ),
        ),
      );
      expect(find.byKey(const Key('weight_loading')), findsOneWidget);
      await tester.pumpAndSettle();

      final profiles = await _pumpPageWithProfile(
        tester,
        _FakeRecords()..values.add(_record(kg: 75, day: _today)),
        personal: _personal(heightCm: 180),
        profileLoadOverride: const ProfileDataFailure(
          ProfileFailureKind.unavailable,
        ),
      );
      await _scrollDown(tester);
      expect(find.byKey(const Key('weight_bmi_unavailable')), findsOneWidget);
      expect(find.byKey(const Key('weight_bmi_value')), findsNothing);
      profiles.profile.loadOverride = null;
      await tester.tap(find.text('Retry BMI data'));
      await tester.pumpAndSettle();
      await _scrollDown(tester);
      expect(find.byKey(const Key('weight_bmi_value')), findsOneWidget);
      expect(find.textContaining('Date of birth is not set'), findsOneWidget);
    });

    testWidgets('missing repository scope shows a safe unavailable state', (
      tester,
    ) async {
      await tester.pumpWidget(const MaterialApp(home: WeightManagementPage()));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('weight_load_error')), findsOneWidget);
      expect(find.byKey(const Key('weight_retry_load')), findsOneWidget);
    });

    testWidgets('creates a weight measurement and refreshes latest/history', (
      tester,
    ) async {
      final records = _FakeRecords();
      await _pumpPage(tester, records, _FakeGoals());
      await tester.tap(find.byKey(const Key('weight_log_measurement')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('weight_record_value')),
        '68.75',
      );
      await tester.tap(find.byKey(const Key('weight_record_save')));
      await tester.pumpAndSettle();
      expect(records.values, hasLength(1));
      expect(records.values.single.weightKg, 68.75);
      expect(find.text('68.75 kg'), findsWidgets);
    });

    testWidgets('weight writes never modify legacy Profile weight values', (
      tester,
    ) async {
      final records = _FakeRecords();
      final legacy = FakeProfileRepositories(
        existingProfile: existingPersonalProfile(),
        existingFitnessProfile: existingFitnessProfile(),
        existingTargets: FitnessTargets(
          userId: _owner,
          currentWeightKg: 65,
          targetWeightKg: 82,
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: WeightRepositoryScope(
            repositories: WeightRepositories(
              records: records,
              goals: _FakeGoals(),
            ),
            child: ProfileRepositoryScope(
              repositories: legacy.bundle,
              child: const WeightManagementPage(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('weight_log_measurement')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('weight_record_value')),
        '69.5',
      );
      await tester.tap(find.byKey(const Key('weight_record_save')));
      await tester.pumpAndSettle();

      expect(records.values.single.weightKg, 69.5);
      expect(legacy.fitness.existingProfile?.currentWeightKg, 75);
      expect(legacy.targets.existingTargets?.currentWeightKg, 65);
      expect(legacy.targets.existingTargets?.targetWeightKg, 82);
      expect(legacy.profile.saveCalls, 0);
      expect(legacy.fitness.saveCalls, 0);
      expect(legacy.targets.saveCalls, 0);
    });

    testWidgets('rejects nonpositive and excess-precision measurement values', (
      tester,
    ) async {
      await _pumpPage(tester, _FakeRecords(), _FakeGoals());
      await tester.tap(find.byKey(const Key('weight_log_measurement')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('weight_record_value')),
        '72.123',
      );
      await tester.tap(find.byKey(const Key('weight_record_save')));
      await tester.pumpAndSettle();
      expect(find.text('Use no more than two decimal places.'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('weight_record_value')), '0');
      await tester.tap(find.byKey(const Key('weight_record_save')));
      await tester.pumpAndSettle();
      expect(
        find.text('Weight must be from 0.01 to 1,000 kg.'),
        findsOneWidget,
      );
    });

    testWidgets(
      'edits with the loaded optimistic version and retries conflicts',
      (tester) async {
        final record = _record(kg: 74.25, day: _today);
        final records = _FakeRecords()..values.add(record);
        await _pumpPage(tester, records, _FakeGoals());
        await _scrollDown(tester);
        await tester.ensureVisible(find.byKey(Key('weight_edit_${record.id}')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(Key('weight_edit_${record.id}')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('weight_record_value')),
          '73.5',
        );
        records.conflictUpdates = true;
        await tester.tap(find.byKey(const Key('weight_record_save')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('weight_record_save_error')),
          findsOneWidget,
        );
        expect(find.text('73.5'), findsOneWidget);
        expect(records.lastExpectedUpdate, record.updatedAt);
      },
    );

    testWidgets('delete requires confirmation and refreshes the history', (
      tester,
    ) async {
      final record = _record(day: _today);
      final records = _FakeRecords()..values.add(record);
      await _pumpPage(tester, records, _FakeGoals());
      await _scrollDown(tester);
      await tester.ensureVisible(find.byKey(Key('weight_delete_${record.id}')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key('weight_delete_${record.id}')));
      await tester.pumpAndSettle();
      expect(find.text('Delete measurement?'), findsOneWidget);
      await tester.tap(find.byKey(const Key('weight_record_confirm_delete')));
      await tester.pumpAndSettle();
      expect(records.values, isEmpty);
      await tester.drag(
        find.byKey(const Key('weight_management_scroll')),
        const Offset(0, 700),
      );
      await tester.pumpAndSettle();
      expect(find.text('No weight recorded'), findsOneWidget);
    });

    testWidgets('creates and updates explicit goals without recommendations', (
      tester,
    ) async {
      final goals = _FakeGoals();
      await _pumpPage(tester, _FakeRecords(), goals);
      await _scrollDown(tester);
      await tester.tap(find.byKey(const Key('weight_manage_goal')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('weight_goal_target')),
        '80.25',
      );
      await tester.tap(find.byKey(const Key('weight_goal_save')));
      await tester.pumpAndSettle();
      expect(goals.goal?.targetWeightKg, 80.25);
      await _scrollDown(tester);
      expect(find.text('80.25 kg'), findsOneWidget);

      await _scrollDown(tester);
      await tester.tap(find.byKey(const Key('weight_manage_goal')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('weight_goal_target')),
        '78.5',
      );
      await tester.tap(find.byKey(const Key('weight_goal_save')));
      await tester.pumpAndSettle();
      expect(goals.goal?.targetWeightKg, 78.5);
    });

    testWidgets(
      'goal validation and optimistic conflict retain entered target',
      (tester) async {
        final goals = _FakeGoals()..goal = _goal(target: 70, date: _today);
        await _pumpPage(tester, _FakeRecords(), goals);
        await _scrollDown(tester);
        await tester.tap(find.byKey(const Key('weight_manage_goal')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('weight_goal_target')),
          '70.123',
        );
        await tester.tap(find.byKey(const Key('weight_goal_save')));
        await tester.pumpAndSettle();
        expect(
          find.text('Use no more than two decimal places.'),
          findsOneWidget,
        );
        await tester.enterText(
          find.byKey(const Key('weight_goal_target')),
          '71',
        );
        goals.conflictUpdates = true;
        await tester.tap(find.byKey(const Key('weight_goal_save')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('weight_goal_save_error')), findsOneWidget);
        expect(find.text('71'), findsOneWidget);
      },
    );

    testWidgets('goal read failure does not masquerade as unset', (
      tester,
    ) async {
      final goals = _FakeGoals()..failRead = true;
      await _pumpPage(tester, _FakeRecords(), goals);
      await _scrollDown(tester);
      expect(find.text('Unavailable'), findsOneWidget);
      expect(find.text('Not set'), findsNothing);
      expect(
        tester
            .widget<OutlinedButton>(find.byKey(const Key('weight_manage_goal')))
            .onPressed,
        isNull,
      );
    });

    testWidgets(
      'adult BMI uses latest record and displays rounded value only',
      (tester) async {
        final record = _record(kg: 72.35, day: _today);
        await _pumpPageWithProfile(
          tester,
          _FakeRecords()..values.add(record),
          personal: _personal(
            heightCm: 180,
            dateOfBirth: _birthdayYearsAgo(30),
          ),
        );
        await _scrollDown(tester);
        final result = BmiCalculator.calculate(weightKg: 72.35, heightCm: 180);
        expect(result, isA<BmiAvailable>());
        expect((result as BmiAvailable).value, closeTo(22.3302469, 0.0000001));
        expect(
          tester.widget<Text>(find.byKey(const Key('weight_bmi_value'))).data,
          '22.3',
        );
        expect(
          tester
              .widget<Text>(find.byKey(const Key('weight_bmi_category')))
              .data,
          'Healthy weight',
        );
        expect(find.byType(BmiRangeIndicator), findsOneWidget);
        expect(
          tester
              .getSemantics(find.byKey(const Key('bmi_range_semantics')))
              .label,
          contains('Healthy weight'),
        );
        expect(
          find.textContaining(
            'does not independently determine a person’s health',
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets('missing date of birth shows raw BMI without adult category', (
      tester,
    ) async {
      await _pumpPageWithProfile(
        tester,
        _FakeRecords()..values.add(_record(kg: 75, day: _today)),
        personal: _personal(heightCm: 180),
      );
      await _scrollDown(tester);
      expect(find.text('23.1'), findsOneWidget);
      expect(find.byKey(const Key('weight_bmi_category')), findsNothing);
      expect(find.byType(BmiRangeIndicator), findsNothing);
      expect(find.textContaining('Date of birth is not set'), findsOneWidget);
    });

    testWidgets('under-18 users receive no adult category or range marker', (
      tester,
    ) async {
      await _pumpPageWithProfile(
        tester,
        _FakeRecords()..values.add(_record(kg: 75, day: _today)),
        personal: _personal(heightCm: 180, dateOfBirth: _birthdayYearsAgo(16)),
      );
      await _scrollDown(tester);
      expect(find.text('23.1'), findsOneWidget);
      expect(find.byKey(const Key('weight_bmi_category')), findsNothing);
      expect(find.byType(BmiRangeIndicator), findsNothing);
      expect(
        find.textContaining('Age-specific interpretation is needed'),
        findsOneWidget,
      );
    });

    testWidgets('missing weight and invalid profile height are explicit', (
      tester,
    ) async {
      await _pumpPageWithProfile(
        tester,
        _FakeRecords(),
        personal: _personal(heightCm: 180, dateOfBirth: _birthdayYearsAgo(30)),
      );
      await _scrollDown(tester);
      expect(
        find.text('Record a weight measurement to calculate BMI.'),
        findsOneWidget,
      );

      await _pumpPageWithProfile(
        tester,
        _FakeRecords()..values.add(_record(kg: 75, day: _today)),
        personal: _personal(heightCm: 500, dateOfBirth: _birthdayYearsAgo(30)),
      );
      await _scrollDown(tester);
      expect(
        find.textContaining('outside the supported range'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('weight_bmi_value')), findsNothing);
    });

    testWidgets('historical estimates use current Profile height', (
      tester,
    ) async {
      final records = _FakeRecords()
        ..values.addAll([
          _record(kg: 75, day: _today),
          _record(
            id: '123e4567-e89b-42d3-a456-426614174222',
            kg: 80,
            day: _today.subtract(const Duration(days: 3)),
          ),
        ]);
      await _pumpPageWithProfile(
        tester,
        records,
        personal: _personal(heightCm: 200, dateOfBirth: _birthdayYearsAgo(30)),
      );
      await _scrollDown(tester);
      expect(find.text('Recent BMI estimates'), findsOneWidget);
      expect(
        find.textContaining('currently saved Profile height'),
        findsOneWidget,
      );
      expect(
        find.byKey(
          const Key('historical_bmi_123e4567-e89b-42d3-a456-426614174222'),
        ),
        findsOneWidget,
      );
      expect(find.text('20.0 BMI'), findsOneWidget);
    });

    testWidgets('returning from Profile refreshes BMI after height changes', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final auth = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
      );
      final controller = AuthSessionController(auth);
      await controller.start();
      addTearDown(controller.dispose);
      final profile = FakeProfileRepositories(
        existingProfile: _personal(heightCm: null),
        existingFitnessProfile: existingFitnessProfile(),
      );
      await tester.pumpWidget(
        AuthRepositoryScope(
          repository: auth,
          sessionController: controller,
          child: ProfileRepositoryScope(
            repositories: profile.bundle,
            child: WeightRepositoryScope(
              repositories: WeightRepositories(
                records: _FakeRecords()
                  ..values.add(_record(kg: 75, day: _today)),
                goals: _FakeGoals(),
              ),
              child: const MaterialApp(home: WeightManagementPage()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _scrollDown(tester);
      await tester.tap(find.text('Open Profile'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('profile_edit')));
      expect(find.byKey(const Key('profile_edit')), findsOneWidget);
      await tester.tap(find.byKey(const Key('profile_edit')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('profile_height')));
      await tester.enterText(find.byKey(const Key('profile_height')), '200');
      await tester.ensureVisible(find.text('Save changes'));
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();
      expect(profile.profile.existingProfile?.heightCm, 200);
      Navigator.of(tester.element(find.byKey(const Key('profile_edit')))).pop();
      await tester.pumpAndSettle();
      await _scrollDown(tester);
      expect(find.text('18.8'), findsOneWidget);
    });

    testWidgets('BMI range indicator clamps marker and announces limitation', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: BmiRangeIndicator(bmi: 55))),
      );
      expect(
        tester.getSemantics(find.byKey(const Key('bmi_range_semantics'))).label,
        contains('clamped to the displayed scale'),
      );
      expect(
        find.textContaining('BMI value above is not changed'),
        findsOneWidget,
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            colorSchemeSeed: Colors.teal,
            brightness: Brightness.dark,
          ),
          home: const Scaffold(body: BmiRangeIndicator(bmi: 22.3)),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(BmiRangeIndicator), findsOneWidget);
      expect(
        tester.getSemantics(find.byKey(const Key('bmi_range_semantics'))).label,
        contains('Healthy weight'),
      );
    });

    testWidgets('screen remains scrollable in a narrow dark viewport', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            colorSchemeSeed: Colors.teal,
            brightness: Brightness.dark,
          ),
          home: WeightManagementPage(
            repositories: WeightRepositories(
              records: _FakeRecords()..values.add(_record(day: _today)),
              goals: _FakeGoals(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('weight_management_scroll')), findsOneWidget);
    });
  });
}

Future<void> _pumpPage(
  WidgetTester tester,
  _FakeRecords records,
  _FakeGoals goals,
) async {
  await tester.pumpWidget(
    MaterialApp(
      home: WeightManagementPage(
        repositories: WeightRepositories(
          records: records,
          goals: goals,
          authenticatedUserId: () => records.activeOwner,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<FakeProfileRepositories> _pumpPageWithProfile(
  WidgetTester tester,
  _FakeRecords records, {
  required PersonalProfile personal,
  ProfileDataResult<PersonalProfile?>? profileLoadOverride,
}) async {
  final profiles = FakeProfileRepositories(
    existingProfile: personal,
    existingFitnessProfile: existingFitnessProfile(),
  )..profile.loadOverride = profileLoadOverride;
  await tester.pumpWidget(
    MaterialApp(
      home: ProfileRepositoryScope(
        repositories: profiles.bundle,
        child: WeightRepositoryScope(
          repositories: WeightRepositories(
            records: records,
            goals: _FakeGoals(),
          ),
          child: const WeightManagementPage(),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return profiles;
}

PersonalProfile _personal({required double? heightCm, DateTime? dateOfBirth}) =>
    PersonalProfile(
      userId: _owner,
      fullName: 'Test User',
      preferredMeasurementUnit: MeasurementSystem.metric,
      heightCm: heightCm,
      dateOfBirth: dateOfBirth,
    );

DateTime _birthdayYearsAgo(int years) {
  final today = DateTime.now();
  return DateTime(today.year - years, today.month, today.day);
}

Future<void> _scrollDown(WidgetTester tester) async {
  await tester.drag(
    find.byKey(const Key('weight_management_scroll')),
    const Offset(0, -650),
  );
  await tester.pumpAndSettle();
}

WeightRecord _record({
  String id = '123e4567-e89b-42d3-a456-426614174101',
  String owner = _owner,
  double kg = 72.35,
  required DateTime day,
}) => WeightRecord(
  id: id,
  ownerUserId: owner,
  weightKg: kg,
  measuredOn: day,
  createdAt: _now,
  updatedAt: _now,
);

WeightGoal _goal({required double target, required DateTime date}) =>
    WeightGoal(
      id: '123e4567-e89b-42d3-a456-426614174201',
      ownerUserId: _owner,
      targetWeightKg: target,
      goalCreatedOn: date,
      createdAt: _now,
      updatedAt: _now,
    );

class _FakeRecords implements WeightRecordRepository {
  final List<WeightRecord> values = [];
  String? activeOwner = _owner;
  Completer<WeightResult<List<WeightRecord>>>? pendingNextPage;
  bool failHistory = false;
  bool conflictUpdates = false;
  DateTime? lastExpectedUpdate;
  int nextId = 300;

  @override
  Future<WeightResult<WeightRecord>> create(WeightRecordDraft draft) async {
    final record = WeightRecord(
      id: '123e4567-e89b-42d3-a456-${(nextId++).toString().padLeft(12, '0')}',
      ownerUserId: _owner,
      weightKg: draft.weightKg,
      measuredOn: draft.measuredOn,
      createdAt: _now,
      updatedAt: _now,
    );
    values.add(record);
    _sort();
    return WeightSuccess(record);
  }

  @override
  Future<WeightResult<WeightRecord?>> get(String id) async =>
      WeightSuccess(values.where((record) => record.id == id).firstOrNull);

  @override
  Future<WeightResult<WeightRecord?>> getLatest() async =>
      WeightSuccess(values.firstOrNull);

  @override
  Future<WeightResult<List<WeightRecord>>> listHistory({
    DateTime? from,
    DateTime? through,
    DateTime? beforeDate,
    String? beforeId,
    int limit = 30,
  }) async {
    if (failHistory) {
      return const WeightFailure(WeightFailureKind.unavailable);
    }
    if (beforeDate != null && pendingNextPage != null) {
      return pendingNextPage!.future;
    }
    var result = values.where((record) {
      if (from != null && record.measuredOn.isBefore(from)) return false;
      if (through != null && record.measuredOn.isAfter(through)) return false;
      if (beforeDate != null &&
          (record.measuredOn.isAfter(beforeDate) ||
              (record.measuredOn == beforeDate &&
                  record.id.compareTo(beforeId!) >= 0))) {
        return false;
      }
      return true;
    }).toList()..sort(_compare);
    result = result.take(limit).toList();
    return WeightSuccess(List.unmodifiable(result));
  }

  @override
  Future<WeightResult<void>> delete(
    String id, {
    required DateTime expectedUpdatedAt,
  }) async {
    values.removeWhere((record) => record.id == id);
    return const WeightSuccess(null);
  }

  @override
  Future<WeightResult<WeightRecord>> update(
    String id,
    WeightRecordDraft draft, {
    required DateTime expectedUpdatedAt,
  }) async {
    lastExpectedUpdate = expectedUpdatedAt;
    if (conflictUpdates) return const WeightFailure(WeightFailureKind.conflict);
    final index = values.indexWhere((record) => record.id == id);
    final old = values[index];
    final updated = WeightRecord(
      id: old.id,
      ownerUserId: _owner,
      weightKg: draft.weightKg,
      measuredOn: draft.measuredOn,
      createdAt: old.createdAt,
      updatedAt: _now.add(const Duration(minutes: 1)),
    );
    values[index] = updated;
    _sort();
    return WeightSuccess(updated);
  }

  void _sort() => values.sort(_compare);
  int _compare(WeightRecord a, WeightRecord b) {
    final date = b.measuredOn.compareTo(a.measuredOn);
    return date != 0 ? date : b.id.compareTo(a.id);
  }
}

class _FakeGoals implements WeightGoalRepository {
  WeightGoal? goal;
  bool failRead = false;
  bool conflictUpdates = false;

  @override
  Future<WeightResult<WeightGoal?>> getCurrent() async => failRead
      ? const WeightFailure(WeightFailureKind.unavailable)
      : WeightSuccess(goal);

  @override
  Future<WeightResult<WeightGoal>> create(WeightGoalDraft draft) async {
    goal = WeightGoal(
      id: '123e4567-e89b-42d3-a456-426614174202',
      ownerUserId: _owner,
      targetWeightKg: draft.targetWeightKg,
      goalCreatedOn: draft.goalCreatedOn,
      createdAt: _now,
      updatedAt: _now,
    );
    return WeightSuccess(goal!);
  }

  @override
  Future<WeightResult<WeightGoal>> update(
    String id,
    WeightGoalDraft draft, {
    required DateTime expectedUpdatedAt,
  }) async {
    if (conflictUpdates) return const WeightFailure(WeightFailureKind.conflict);
    goal = WeightGoal(
      id: id,
      ownerUserId: _owner,
      targetWeightKg: draft.targetWeightKg,
      goalCreatedOn: draft.goalCreatedOn,
      createdAt: goal!.createdAt,
      updatedAt: _now.add(const Duration(minutes: 1)),
    );
    return WeightSuccess(goal!);
  }
}
