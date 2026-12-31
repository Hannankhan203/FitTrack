import 'dart:async';

import 'package:fittrack/core/constants/app_spacing.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/storage/owner_scoped_json_cache.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/shared/widgets/app_card.dart';
import 'package:fittrack/shared/widgets/section_header.dart';
import 'package:fittrack/features/home/presentation/home_page.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/auth_session_controller.dart';
import 'package:fittrack/features/auth/presentation/auth_repository_scope.dart';
import 'package:fittrack/features/profile/domain/fitness_profile.dart';
import 'package:fittrack/features/profile/domain/personal_profile.dart';
import 'package:fittrack/features/profile/domain/fitness_targets.dart';
import 'package:fittrack/features/profile/domain/profile_data_result.dart';
import 'package:fittrack/features/profile/domain/profile_values.dart';
import 'package:fittrack/features/profile/presentation/profile_repository_scope.dart';
import 'package:fittrack/features/weight/data/local_latest_weight_cache.dart';
import 'package:fittrack/features/weight/domain/bmi_calculator.dart';
import 'package:fittrack/features/weight/domain/weight_goal.dart';
import 'package:fittrack/features/weight/domain/weight_record.dart';
import 'package:fittrack/features/weight/domain/weight_repository.dart';
import 'package:fittrack/features/weight/presentation/bmi_range_indicator.dart';
import 'package:fittrack/features/weight/presentation/weight_formatters.dart';
import 'package:fittrack/features/weight/presentation/weight_goal_form_page.dart';
import 'package:fittrack/features/weight/presentation/weight_management_page.dart';
import 'package:fittrack/features/weight/presentation/weight_record_form_page.dart';
import 'package:fittrack/features/weight/presentation/weight_repository_scope.dart';
import 'package:fittrack/shared/widgets/app_action_button.dart';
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
        _reducedMotionApp(
          MaterialApp(
            home: WeightRepositoryScope(
              repositories: WeightRepositories(records: records, goals: goals),
              child: const HomePage(),
            ),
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
        expect(find.text('72.5 kg'), findsWidgets);
        expect(
          find.byKey(const Key('weight_target_difference')),
          findsOneWidget,
        );
        expect(find.text('2.5 kg above your target'), findsOneWidget);
        final rows = tester.widgetList<Text>(
          find.descendant(
            of: find.byType(WeightManagementPage),
            matching: find.byType(Text),
          ),
        );
        expect(
          rows.map((text) => text.data).whereType<String>(),
          contains('72.5 kg'),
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
      expect(find.text('70 kg'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('initial loading and profile read failures are distinct', (
      tester,
    ) async {
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            home: WeightManagementPage(
              repositories: WeightRepositories(
                records: _FakeRecords(),
                goals: _FakeGoals(),
              ),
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
      await tester.ensureVisible(find.text('Retry BMI data'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Retry BMI data'));
      await tester.pumpAndSettle();
      await _scrollDown(tester);
      expect(find.byKey(const Key('weight_bmi_value')), findsOneWidget);
      expect(find.textContaining('Date of birth is not set'), findsOneWidget);
    });

    testWidgets('missing repository scope shows a safe unavailable state', (
      tester,
    ) async {
      await tester.pumpWidget(
        _reducedMotionApp(const MaterialApp(home: WeightManagementPage())),
      );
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
        _reducedMotionApp(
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
        expect(
          find.ancestor(
            of: find.byKey(const Key('weight_record_save_error')),
            matching: find.byWidgetPredicate(
              (w) => w is Semantics && w.properties.liveRegion == true,
            ),
          ),
          findsOneWidget,
        );
        expect(find.text('73.5'), findsOneWidget);
        expect(records.lastExpectedUpdate, record.updatedAt);
      },
    );

    testWidgets(
      'record form locks fields while saving, announces loading, and reports save errors as live regions',
      (tester) async {
        final pendingCreate = Completer<WeightResult<WeightRecord>>();
        final records = _FakeRecords()..pendingCreate = pendingCreate;
        await tester.pumpWidget(
          _themedApp(WeightRecordFormPage(repository: records)),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('weight_record_value')),
          '71.25',
        );
        await tester.tap(find.byKey(const Key('weight_record_save')));
        await tester.pump();

        expect(records.createCalls, 1);
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('weight_record_value')))
              .enabled,
          isFalse,
        );
        expect(
          tester
              .widget<OutlinedButton>(
                find.byKey(const Key('weight_record_choose_date')),
              )
              .onPressed,
          isNull,
        );
        final saveButton = tester.widget<AppActionButton>(
          find.byKey(const Key('weight_record_save')),
        );
        expect(saveButton.isLoading, isTrue);
        expect(
          find.descendant(
            of: find.byKey(const Key('weight_record_save')),
            matching: find.byWidgetPredicate(
              (w) =>
                  w is Semantics &&
                  w.properties.liveRegion == true &&
                  w.properties.label == 'Saving…',
            ),
          ),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const Key('weight_record_save')));
        await tester.pump();
        expect(records.createCalls, 1);

        pendingCreate.complete(
          const WeightFailure(WeightFailureKind.unavailable),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('weight_record_save_error')),
          findsOneWidget,
        );
        expect(
          find.ancestor(
            of: find.byKey(const Key('weight_record_save_error')),
            matching: find.byWidgetPredicate(
              (w) => w is Semantics && w.properties.liveRegion == true,
            ),
          ),
          findsOneWidget,
        );
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('weight_record_value')))
              .enabled,
          isTrue,
        );
        expect(find.text('71.25'), findsOneWidget);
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
      await tester.ensureVisible(find.byKey(const Key('weight_manage_goal')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('weight_manage_goal')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('weight_goal_target')),
        '80.25',
      );
      await tester.ensureVisible(find.byKey(const Key('weight_goal_save')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('weight_goal_save')));
      await tester.pumpAndSettle();
      expect(goals.goal?.targetWeightKg, 80.25);
      await _scrollDown(tester);
      expect(find.text('80.25 kg'), findsOneWidget);

      await tester.ensureVisible(find.byKey(const Key('weight_manage_goal')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('weight_manage_goal')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('weight_goal_target')),
        '78.5',
      );
      await tester.ensureVisible(find.byKey(const Key('weight_goal_save')));
      await tester.pumpAndSettle();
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
            .widget<AppActionButton>(
              find.byKey(const Key('weight_manage_goal')),
            )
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
              child: _reducedMotionApp(
                const MaterialApp(home: WeightManagementPage()),
              ),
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

    testWidgets(
      'onOpenProfile callback delegates Open Profile without pushing a duplicate route',
      (tester) async {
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
        var openProfileCalls = 0;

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
                child: _reducedMotionApp(
                  MaterialApp(
                    home: WeightManagementPage(
                      onOpenProfile: () => openProfileCalls++,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await _scrollDown(tester);
        await tester.tap(find.text('Open Profile'));
        await tester.pumpAndSettle();

        expect(openProfileCalls, 1);
        expect(find.byType(WeightManagementPage), findsOneWidget);
        expect(find.byKey(const Key('profile_edit')), findsNothing);
        expect(
          Navigator.of(tester.element(find.byType(WeightManagementPage)))
              .canPop(),
          isFalse,
        );
      },
    );

    testWidgets('BMI range indicator clamps marker and announces limitation', (
      tester,
    ) async {
      await tester.pumpWidget(
        _reducedMotionApp(
          const MaterialApp(home: Scaffold(body: BmiRangeIndicator(bmi: 55))),
        ),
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
        _reducedMotionApp(
          MaterialApp(
            theme: ThemeData(
              colorSchemeSeed: Colors.teal,
              brightness: Brightness.dark,
            ),
            home: const Scaffold(body: BmiRangeIndicator(bmi: 22.3)),
          ),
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
        _reducedMotionApp(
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
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('weight_management_scroll')), findsOneWidget);
    });
  });

  group('weight formatters', () {
    test('drops unnecessary trailing zeros and formats display values', () {
      expect(formatWeightInput(70.0), '70');
      expect(formatWeightInput(72.5), '72.5');
      expect(formatWeightInput(73.25), '73.25');
      expect(formatWeightInput(1000.0), '1000');
      expect(formatWeightInput(-0.0), '0');

      expect(formatWeightKg(70.0), '70 kg');
      expect(formatWeightKg(72.5), '72.5 kg');
      expect(formatWeightKg(73.25), '73.25 kg');
      expect(formatWeightKg(1000.0), '1,000 kg');

      expect(formatSignedWeightDeltaKg(0.0), '0 kg');
      expect(formatSignedWeightDeltaKg(2.5), '+2.5 kg');
      expect(formatSignedWeightDeltaKg(-1.25), '-1.25 kg');
    });

    test(
      'converts and formats kg and lb consistently without parallel math',
      () {
        expect(weightUnitSuffix(WeightUnit.kg), 'kg');
        expect(weightUnitSuffix(WeightUnit.lb), 'lb');
        expect(weightUnitName(WeightUnit.kg), 'kilograms');
        expect(weightUnitName(WeightUnit.lb), 'pounds');

        expect(hasAtMostTwoWeightDecimals(75), isTrue);
        expect(hasAtMostTwoWeightDecimals(165.35), isTrue);
        expect(hasAtMostTwoWeightDecimals(165.123), isFalse);

        expect(minWeightForUnit(WeightUnit.kg), 0.01);
        expect(maxWeightForUnit(WeightUnit.kg), 1000.0);
        expect(minWeightForUnit(WeightUnit.lb), 0.02);
        expect(maxWeightForUnit(WeightUnit.lb), 2204.62);

        expect(formatWeight(75.0, unit: WeightUnit.kg), '75 kg');
        expect(formatWeight(75.0, unit: WeightUnit.lb), '165.35 lb');
        expect(formatWeight(1000.0, unit: WeightUnit.lb), '2,204.62 lb');
        expect(formatWeightInputInUnit(75.0, WeightUnit.lb), '165.35');
        expect(formatWeightInputInUnit(70.0, WeightUnit.lb), '154.32');

        expect(formatSignedWeightDelta(0.0, unit: WeightUnit.lb), '0 lb');
        expect(formatSignedWeightDelta(5.0, unit: WeightUnit.lb), '+11.02 lb');
        expect(formatSignedWeightDelta(-5.0, unit: WeightUnit.lb), '-11.02 lb');

        expect(weightKgFromInput(150.5, WeightUnit.lb), 68.27);
        expect(weightKgFromInput(165.35, WeightUnit.lb), 75.0);
        expect(weightKgFromInput(154.32, WeightUnit.lb), 70.0);
        expect(weightKgFromInput(0.02, WeightUnit.lb), 0.01);
        expect(weightKgFromInput(2204.62, WeightUnit.lb), 1000.0);
        expect(
          () => weightKgFromInput(0, WeightUnit.lb),
          throwsA(isA<FormatException>()),
        );
        expect(
          () => weightKgFromInput(-5, WeightUnit.lb),
          throwsA(isA<FormatException>()),
        );
      },
    );
  });

  group('Set Weight Goal form refinements', () {
    testWidgets(
      'shows current-weight context passed from WeightManagementPage and live preview',
      (tester) async {
        final records = _FakeRecords()
          ..values.add(_record(kg: 75, day: _today));
        final goals = _FakeGoals();
        await _pumpPage(tester, records, goals);
        await _scrollDown(tester);
        await tester.tap(find.byKey(const Key('weight_manage_goal')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('weight_goal_current_value')),
          findsOneWidget,
        );
        expect(find.text('75 kg'), findsOneWidget);
        expect(find.text('Current weight'), findsOneWidget);
        expect(find.text('Target weight'), findsOneWidget);
        expect(find.byKey(const Key('weight_goal_preview')), findsNothing);

        await tester.enterText(
          find.byKey(const Key('weight_goal_target')),
          '70',
        );
        await tester.pump();
        expect(find.text('Weight loss target'), findsOneWidget);
        expect(find.textContaining('5 kg below'), findsOneWidget);
        expect(goals.createCalls, 0);

        await tester.enterText(
          find.byKey(const Key('weight_goal_target')),
          '80.5',
        );
        await tester.pump();
        expect(find.text('Weight gain target'), findsOneWidget);
        expect(find.textContaining('5.5 kg above'), findsOneWidget);

        await tester.enterText(
          find.byKey(const Key('weight_goal_target')),
          '75',
        );
        await tester.pump();
        expect(find.text('At current weight'), findsOneWidget);

        await tester.enterText(
          find.byKey(const Key('weight_goal_target')),
          '0',
        );
        await tester.pump();
        expect(find.byKey(const Key('weight_goal_preview')), findsNothing);
      },
    );

    testWidgets(
      'loads latest weight from recordsRepository and handles failure gracefully',
      (tester) async {
        final records = _FakeRecords()
          ..values.add(_record(kg: 72.5, day: _today));
        await tester.pumpWidget(
          _themedApp(
            WeightGoalFormPage(
              repository: _FakeGoals(),
              recordsRepository: records,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('72.5 kg'), findsOneWidget);

        final failingRecords = _FakeRecords()..failLatest = true;
        final goals = _FakeGoals();
        await tester.pumpWidget(_themedApp(const SizedBox.shrink()));
        await tester.pumpWidget(
          _themedApp(
            WeightGoalFormPage(
              repository: goals,
              recordsRepository: failingRecords,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('weight_goal_current_unavailable')),
          findsOneWidget,
        );
        await tester.enterText(
          find.byKey(const Key('weight_goal_target')),
          '68',
        );
        await tester.ensureVisible(find.byKey(const Key('weight_goal_save')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('weight_goal_save')));
        await tester.pumpAndSettle();
        expect(goals.goal?.targetWeightKg, 68);
        expect(goals.goal?.startingWeightKg, isNull);
        expect(goals.goal?.startingWeightSource, isNull);
      },
    );

    testWidgets(
      'captures starting baseline snapshot using weight_record <= goalDate before profile weight and preserves existing snapshot on edit',
      (tester) async {
        // Case 1: Empty weight_records + saved profile current weight (96.7 kg).
        final profiles = FakeProfileRepositories(
          existingFitnessProfile: FitnessProfile(
            userId: _owner,
            currentWeightKg: 96.7,
            preferredWeightUnit: WeightUnit.kg,
            activityLevel: ActivityLevel.moderatelyActive,
            experienceLevel: FitnessExperience.beginner,
            goalCategory: FitnessGoalCategory.loseWeight,
          ),
        );
        final profileFallbackGoals = _FakeGoals();
        await tester.pumpWidget(
          _themedApp(
            ProfileRepositoryScope(
              repositories: profiles.bundle,
              child: WeightGoalFormPage(
                repository: profileFallbackGoals,
                recordsRepository: _FakeRecords(),
              ),
            ),
            key: const ValueKey('goal_baseline_profile_fallback'),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('96.7 kg'), findsOneWidget);
        expect(find.text('Starting baseline (from Profile)'), findsOneWidget);
        expect(
          find.textContaining('Using your saved profile weight'),
          findsOneWidget,
        );
        await tester.enterText(
          find.byKey(const Key('weight_goal_target')),
          '80',
        );
        await tester.pump();
        await tester.ensureVisible(find.byKey(const Key('weight_goal_save')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('weight_goal_save')));
        await tester.pumpAndSettle();

        expect(profileFallbackGoals.goal?.targetWeightKg, 80);
        expect(profileFallbackGoals.goal?.startingWeightKg, 96.7);
        expect(
          profileFallbackGoals.goal?.startingWeightSource,
          WeightGoalStartingWeightSource.profileCurrentWeight,
        );

        // Case 2: Pre-goal weight_record <= goalDate overrides profile weight (98 kg > 96.7 kg).
        final recordsWithPreGoal = _FakeRecords()
          ..values.add(_record(kg: 98.0, day: _today));
        final recordPriorityGoals = _FakeGoals();
        await tester.pumpWidget(
          _themedApp(
            ProfileRepositoryScope(
              repositories: profiles.bundle,
              child: WeightGoalFormPage(
                repository: recordPriorityGoals,
                recordsRepository: recordsWithPreGoal,
              ),
            ),
            key: const ValueKey('goal_baseline_record_priority'),
          ),
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('weight_goal_target')),
          '80',
        );
        await tester.pump();
        await tester.ensureVisible(find.byKey(const Key('weight_goal_save')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('weight_goal_save')));
        await tester.pumpAndSettle();

        expect(recordPriorityGoals.goal?.startingWeightKg, 98.0);
        expect(
          recordPriorityGoals.goal?.startingWeightSource,
          WeightGoalStartingWeightSource.weightRecord,
        );

        // Case 3: Editing a goal with an existing starting snapshot preserves it.
        final existingWithSnapshot = WeightGoal(
          id: '123e4567-e89b-42d3-a456-426614174201',
          ownerUserId: _owner,
          targetWeightKg: 80,
          goalCreatedOn: _today.subtract(const Duration(days: 3)),
          startingWeightKg: 96.7,
          startingWeightSource:
              WeightGoalStartingWeightSource.profileCurrentWeight,
          createdAt: _now,
          updatedAt: _now,
        );
        final editGoals = _FakeGoals()..goal = existingWithSnapshot;
        final editRecords = _FakeRecords()
          ..values.add(_record(kg: 90.0, day: _today));
        await tester.pumpWidget(
          _themedApp(
            WeightGoalFormPage(
              repository: editGoals,
              recordsRepository: editRecords,
              goal: existingWithSnapshot,
            ),
            key: const ValueKey('goal_baseline_edit_preserve'),
          ),
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('weight_goal_target')),
          '78',
        );
        await tester.pump();
        await tester.ensureVisible(find.byKey(const Key('weight_goal_save')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('weight_goal_save')));
        await tester.pumpAndSettle();

        expect(editGoals.goal?.targetWeightKg, 78);
        expect(editGoals.goal?.startingWeightKg, 96.7);
        expect(
          editGoals.goal?.startingWeightSource,
          WeightGoalStartingWeightSource.profileCurrentWeight,
        );
      },
    );

    testWidgets(
      'uses Goal start date terminology, domain helper text, and pre-fills without trailing zeros',
      (tester) async {
        final existing = _goal(target: 70.0, date: _today);
        await tester.pumpWidget(
          _themedApp(
            WeightGoalFormPage(repository: _FakeGoals(), goal: existing),
          ),
        );
        await tester.pumpAndSettle();

        final field = tester.widget<TextField>(
          find.byKey(const Key('weight_goal_target')),
        );
        expect(field.controller?.text, '70');
        expect(
          find.textContaining('0.01–1,000 kg (up to 2 decimal places).'),
          findsOneWidget,
        );
        expect(find.text('Goal start date'), findsOneWidget);
        expect(find.textContaining('Goal creation date'), findsNothing);
        expect(find.textContaining('not a completion date'), findsOneWidget);
      },
    );

    testWidgets(
      'locks controls while saving, prevents duplicates, and preserves target and date on save failure',
      (tester) async {
        final pendingSave = Completer<WeightResult<WeightGoal>>();
        final goals = _FakeGoals()..pendingSave = pendingSave;
        await tester.pumpWidget(
          _themedApp(WeightGoalFormPage(repository: goals)),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('weight_goal_choose_date')));
        await tester.pumpAndSettle();
        final earlierDay = _today.day > 1 ? _today.day - 1 : _today.day;
        await tester.tap(find.text('$earlierDay').last);
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();

        final expectedDateLabel = MaterialLocalizations.of(
          tester.element(find.byKey(const Key('weight_goal_choose_date'))),
        ).formatMediumDate(DateTime(_today.year, _today.month, earlierDay));

        await tester.enterText(
          find.byKey(const Key('weight_goal_target')),
          '66.5',
        );
        await tester.tap(find.byKey(const Key('weight_goal_save')));
        await tester.pump();

        expect(
          tester
              .widget<TextField>(find.byKey(const Key('weight_goal_target')))
              .enabled,
          isFalse,
        );
        expect(
          tester
              .widget<OutlinedButton>(
                find.byKey(const Key('weight_goal_choose_date')),
              )
              .onPressed,
          isNull,
        );
        expect(
          tester
              .widget<AppActionButton>(
                find.byKey(const Key('weight_goal_save')),
              )
              .isLoading,
          isTrue,
        );
        expect(find.text('Saving…'), findsOneWidget);

        await tester.tap(find.byKey(const Key('weight_goal_save')));
        await tester.pump();
        expect(goals.createCalls, 1);

        pendingSave.complete(const WeightFailure(WeightFailureKind.conflict));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('weight_goal_save_error')), findsOneWidget);
        expect(
          find.ancestor(
            of: find.byKey(const Key('weight_goal_save_error')),
            matching: find.byWidgetPredicate(
              (w) => w is Semantics && w.properties.liveRegion == true,
            ),
          ),
          findsOneWidget,
        );
        expect(find.text('66.5'), findsOneWidget);
        expect(find.text(expectedDateLabel), findsOneWidget);
      },
    );

    testWidgets('disposing during pending getLatest does not throw', (
      tester,
    ) async {
      final pendingLatest = Completer<WeightResult<WeightRecord?>>();
      final records = _FakeRecords()..pendingLatest = pendingLatest;
      await tester.pumpWidget(
        _themedApp(
          WeightGoalFormPage(
            repository: _FakeGoals(),
            recordsRepository: records,
          ),
        ),
      );
      await tester.pump();
      expect(
        find.byKey(const Key('weight_goal_current_loading')),
        findsOneWidget,
      );

      await tester.pumpWidget(_themedApp(const SizedBox.shrink()));
      pendingLatest.complete(WeightSuccess(_record(kg: 72, day: _today)));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'WeightManagementPage constrains wide content, uses live-region errors, and meets 48px targets',
      (tester) async {
        tester.view.physicalSize = const Size(1024, 768);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final records = _FakeRecords()
          ..values.add(_record(kg: 75, day: _today));
        final goals = _FakeGoals()..goal = _goal(target: 70, date: _today);
        await tester.pumpWidget(
          _themedApp(
            WeightManagementPage(
              repositories: WeightRepositories(records: records, goals: goals),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final logButtonSize = tester.getSize(
          find.byKey(const Key('weight_log_measurement')),
        );
        expect(
          logButtonSize.width,
          lessThanOrEqualTo(AppSizes.pageContentReading),
        );
        expect(logButtonSize.height, greaterThanOrEqualTo(48));
        expect(
          tester.getSize(find.byKey(const Key('weight_manage_goal'))).height,
          greaterThanOrEqualTo(48),
        );
        expect(
          find.text(
            'Goal start date: ${MaterialLocalizations.of(tester.element(find.byType(WeightManagementPage))).formatMediumDate(_today)}',
          ),
          findsOneWidget,
        );

        final failingRecords = _FakeRecords()..failHistory = true;
        await tester.pumpWidget(
          _themedApp(
            WeightManagementPage(
              repositories: WeightRepositories(
                records: failingRecords,
                goals: _FakeGoals(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.ancestor(
            of: find.byKey(const Key('weight_load_error')),
            matching: find.byWidgetPredicate(
              (w) => w is Semantics && w.properties.liveRegion == true,
            ),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'goal form and management fit 320px at 2.0x text scaling in light and dark themes',
      (tester) async {
        tester.view.physicalSize = const Size(320, 760);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        for (final theme in [AppTheme.light, AppTheme.dark]) {
          final goals = _FakeGoals()
            ..saveFailure = WeightFailureKind.unavailable;
          await tester.pumpWidget(
            _themedApp(
              WeightGoalFormPage(
                repository: goals,
                latestWeight: _record(kg: 75, day: _today),
              ),
              theme: theme,
              textScale: 2.0,
            ),
          );
          await tester.pumpAndSettle();
          await tester.enterText(
            find.byKey(const Key('weight_goal_target')),
            '68.5',
          );
          await tester.pump();
          expect(find.byKey(const Key('weight_goal_preview')), findsOneWidget);
          await tester.ensureVisible(find.byKey(const Key('weight_goal_save')));
          await tester.tap(find.byKey(const Key('weight_goal_save')));
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('weight_goal_save_error')),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);

          final records = _FakeRecords()
            ..values.addAll([
              _record(
                id: '123e4567-e89b-42d3-a456-426614174101',
                kg: 75,
                day: _today,
              ),
              _record(
                id: '123e4567-e89b-42d3-a456-426614174102',
                kg: 76.25,
                day: _today.subtract(const Duration(days: 2)),
              ),
            ]);
          final mgmtGoals = _FakeGoals()
            ..goal = _goal(target: 70, date: _today);
          await tester.pumpWidget(
            _themedApp(
              WeightManagementPage(
                repositories: WeightRepositories(
                  records: records,
                  goals: mgmtGoals,
                ),
              ),
              theme: theme,
              textScale: 2.0,
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      'record form pre-fills whole and decimal weights without unnecessary trailing zeros',
      (tester) async {
        final whole = _record(kg: 75.0, day: _today);
        await tester.pumpWidget(
          _themedApp(
            WeightRecordFormPage(repository: _FakeRecords(), record: whole),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('weight_record_value')))
              .controller
              ?.text,
          '75',
        );

        final oneDecimal = _record(kg: 72.5, day: _today);
        await tester.pumpWidget(_themedApp(const SizedBox.shrink()));
        await tester.pumpWidget(
          _themedApp(
            WeightRecordFormPage(
              repository: _FakeRecords(),
              record: oneDecimal,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('weight_record_value')))
              .controller
              ?.text,
          '72.5',
        );

        final twoDecimals = _record(kg: 73.25, day: _today);
        await tester.pumpWidget(_themedApp(const SizedBox.shrink()));
        await tester.pumpWidget(
          _themedApp(
            WeightRecordFormPage(
              repository: _FakeRecords(),
              record: twoDecimals,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('weight_record_value')))
              .controller
              ?.text,
          '73.25',
        );
      },
    );

    testWidgets(
      'record form protects unsaved changes and blocks navigation during save',
      (tester) async {
        final pendingCreate = Completer<WeightResult<WeightRecord>>();
        final records = _FakeRecords()..pendingCreate = pendingCreate;
        await tester.pumpWidget(
          _themedApp(
            Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () => Navigator.of(context).push<void>(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            WeightRecordFormPage(repository: records),
                      ),
                    ),
                    child: const Text('Open record form'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Clean form exits via Cancel and system back without confirmation.
        await tester.tap(find.text('Open record form'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(find.text('Discard changes?'), findsNothing);
        expect(find.byType(WeightRecordFormPage), findsNothing);

        await tester.tap(find.text('Open record form'));
        await tester.pumpAndSettle();
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('Discard changes?'), findsNothing);
        expect(find.byType(WeightRecordFormPage), findsNothing);

        // Modified form prompts on Cancel, app-bar back, and system back.
        await tester.tap(find.text('Open record form'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('weight_record_value')),
          '74.5',
        );
        await tester.pump();

        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(find.text('Discard changes?'), findsOneWidget);
        await tester.tap(find.text('Keep editing'));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('weight_record_value')))
              .controller
              ?.text,
          '74.5',
        );

        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(find.text('Discard changes?'), findsOneWidget);
        await tester.tap(find.text('Keep editing'));
        await tester.pumpAndSettle();

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('Discard changes?'), findsOneWidget);
        await tester.tap(find.text('Discard'));
        await tester.pumpAndSettle();
        expect(find.byType(WeightRecordFormPage), findsNothing);
        expect(records.createCalls, 0);

        // Active save blocks system back and disables app-bar back and Cancel.
        await tester.tap(find.text('Open record form'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('weight_record_value')),
          '74.5',
        );
        await tester.tap(find.byKey(const Key('weight_record_save')));
        await tester.pump();

        expect(records.createCalls, 1);
        expect(
          tester.widget<BackButton>(find.byType(BackButton)).onPressed,
          isNull,
        );
        await tester.binding.handlePopRoute();
        await tester.pump();
        expect(find.byType(WeightRecordFormPage), findsOneWidget);

        pendingCreate.complete(
          const WeightFailure(WeightFailureKind.unavailable),
        );
        await tester.pumpAndSettle();

        expect(
          tester.widget<BackButton>(find.byType(BackButton)).onPressed,
          isNotNull,
        );
      },
    );

    testWidgets(
      'goal form protects unsaved changes, blocks navigation during save, and disables keyboard submit while saving',
      (tester) async {
        final pendingSave = Completer<WeightResult<WeightGoal>>();
        final goals = _FakeGoals()..pendingSave = pendingSave;
        await tester.pumpWidget(
          _themedApp(
            Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () => Navigator.of(context).push<void>(
                      MaterialPageRoute<void>(
                        builder: (_) => WeightGoalFormPage(repository: goals),
                      ),
                    ),
                    child: const Text('Open goal form'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Clean form exits without confirmation.
        await tester.tap(find.text('Open goal form'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Cancel'));
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(find.text('Discard changes?'), findsNothing);
        expect(find.byType(WeightGoalFormPage), findsNothing);

        await tester.tap(find.text('Open goal form'));
        await tester.pumpAndSettle();
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('Discard changes?'), findsNothing);
        expect(find.byType(WeightGoalFormPage), findsNothing);

        // Modified form prompts on Cancel, app-bar back, and system back.
        await tester.tap(find.text('Open goal form'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('weight_goal_target')),
          '68.5',
        );
        await tester.pump();

        await tester.ensureVisible(find.text('Cancel'));
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(find.text('Discard changes?'), findsOneWidget);
        await tester.tap(find.text('Keep editing'));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('weight_goal_target')))
              .controller
              ?.text,
          '68.5',
        );

        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(find.text('Discard changes?'), findsOneWidget);
        await tester.tap(find.text('Keep editing'));
        await tester.pumpAndSettle();

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('Discard changes?'), findsOneWidget);
        await tester.tap(find.text('Discard'));
        await tester.pumpAndSettle();
        expect(find.byType(WeightGoalFormPage), findsNothing);
        expect(goals.createCalls, 0);

        // Active save blocks back navigation and disables onSubmitted.
        await tester.tap(find.text('Open goal form'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('weight_goal_target')),
          '68.5',
        );
        await tester.ensureVisible(find.byKey(const Key('weight_goal_save')));
        await tester.tap(find.byKey(const Key('weight_goal_save')));
        await tester.pump();

        expect(goals.createCalls, 1);
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('weight_goal_target')))
              .onSubmitted,
          isNull,
        );
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
        expect(goals.createCalls, 1);
        expect(
          tester.widget<BackButton>(find.byType(BackButton)).onPressed,
          isNull,
        );
        await tester.binding.handlePopRoute();
        await tester.pump();
        expect(find.byType(WeightGoalFormPage), findsOneWidget);

        pendingSave.complete(const WeightFailure(WeightFailureKind.conflict));
        await tester.pumpAndSettle();

        expect(
          tester.widget<BackButton>(find.byType(BackButton)).onPressed,
          isNotNull,
        );
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('weight_goal_target')))
              .onSubmitted,
          isNotNull,
        );
      },
    );

    testWidgets(
      'WeightRecordFormPage constrains width, uses AppCard and semantic heading, and shows semantic save error banner',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final pendingCreate = Completer<WeightResult<WeightRecord>>();
        final records = _FakeRecords()..pendingCreate = pendingCreate;
        await tester.pumpWidget(
          _themedApp(WeightRecordFormPage(repository: records)),
        );
        await tester.pumpAndSettle();

        expect(find.byType(AppCard), findsOneWidget);
        expect(find.byType(SectionHeader), findsOneWidget);
        expect(
          tester.getSize(find.byType(AppCard)).width,
          lessThanOrEqualTo(AppSizes.pageContentCompact),
        );
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is Semantics &&
                w.properties.header == true &&
                w.properties.label == 'Record a measurement',
          ),
          findsOneWidget,
        );

        await tester.enterText(
          find.byKey(const Key('weight_record_value')),
          '74.5',
        );
        await tester.tap(find.byKey(const Key('weight_record_save')));
        await tester.pump();
        pendingCreate.complete(
          const WeightFailure(WeightFailureKind.unavailable),
        );
        await tester.pumpAndSettle();

        final errorBanner = find.byKey(const Key('weight_record_save_error'));
        expect(errorBanner, findsOneWidget);
        final errorBox = tester.widget<DecoratedBox>(
          find
              .ancestor(of: errorBanner, matching: find.byType(DecoratedBox))
              .first,
        );
        expect(
          (errorBox.decoration as BoxDecoration).color,
          AppTheme.light.colorScheme.errorContainer,
        );
        expect(find.byIcon(Icons.error_outline), findsOneWidget);
        expect(
          find.ancestor(
            of: errorBanner,
            matching: find.byWidgetPredicate(
              (w) => w is Semantics && w.properties.liveRegion == true,
            ),
          ),
          findsOneWidget,
        );
      },
    );
  });

  group('Weight Management lb unit support', () {
    testWidgets(
      'displays records, goal, target delta, and delete dialog in lb while storing canonical kg',
      (tester) async {
        final record = _record(
          id: '123e4567-e89b-42d3-a456-426614174151',
          kg: 75,
          day: _today,
        );
        final records = _FakeRecords()..values.add(record);
        final goals = _FakeGoals()..goal = _goal(target: 70, date: _today);
        final profiles = FakeProfileRepositories(
          existingProfile: _personal(heightCm: 180),
          existingFitnessProfile: _fitnessWithUnit(WeightUnit.lb),
        );

        await tester.pumpWidget(
          _themedApp(
            ProfileRepositoryScope(
              repositories: profiles.bundle,
              child: WeightRepositoryScope(
                repositories: WeightRepositories(
                  records: records,
                  goals: goals,
                  authenticatedUserId: () => _owner,
                ),
                child: WeightManagementPage(
                  cache: LocalLatestWeightCache(store: _MemKv()),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('165.35 lb'), findsWidgets);
        expect(find.text('11.02 lb above your target'), findsOneWidget);
        expect(find.text('75 kg'), findsNothing);

        await _scrollDown(tester);
        expect(find.text('154.32 lb'), findsOneWidget);

        await tester.ensureVisible(
          find.byKey(Key('weight_delete_${record.id}')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(Key('weight_delete_${record.id}')));
        await tester.pumpAndSettle();
        expect(find.textContaining('165.35 lb'), findsWidgets);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();

        // Stored canonical value remains kilograms.
        expect(records.values.single.weightKg, 75);
      },
    );

    testWidgets(
      'creates new lb measurement as canonical kg and refreshes display in lb',
      (tester) async {
        final records = _FakeRecords();
        final profiles = FakeProfileRepositories(
          existingProfile: _personal(heightCm: 180),
          existingFitnessProfile: _fitnessWithUnit(WeightUnit.lb),
        );

        await tester.pumpWidget(
          _themedApp(
            ProfileRepositoryScope(
              repositories: profiles.bundle,
              child: WeightRepositoryScope(
                repositories: WeightRepositories(
                  records: records,
                  goals: _FakeGoals(),
                  authenticatedUserId: () => _owner,
                ),
                child: WeightManagementPage(
                  cache: LocalLatestWeightCache(store: _MemKv()),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('weight_log_measurement')));
        await tester.pumpAndSettle();
        expect(find.text('lb'), findsOneWidget);
        await tester.enterText(
          find.byKey(const Key('weight_record_value')),
          '150.5',
        );
        await tester.tap(find.byKey(const Key('weight_record_save')));
        await tester.pumpAndSettle();

        expect(records.values, hasLength(1));
        expect(records.values.single.weightKg, 68.27);
        expect(find.text('150.51 lb'), findsWidgets);
      },
    );

    testWidgets(
      'editing record in lb avoids double conversion and false discard warning',
      (tester) async {
        final record = _record(
          id: '123e4567-e89b-42d3-a456-426614174152',
          kg: 75,
          day: _today,
        );
        final records = _FakeRecords()..values.add(record);
        await tester.pumpWidget(
          _themedApp(
            Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () => Navigator.of(context).push<void>(
                      MaterialPageRoute<void>(
                        builder: (_) => WeightRecordFormPage(
                          repository: records,
                          record: record,
                          weightUnit: WeightUnit.lb,
                        ),
                      ),
                    ),
                    child: const Text('Open edit form'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Open edit form'));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('weight_record_value')))
              .controller
              ?.text,
          '165.35',
        );

        // Immediately backing out must NOT prompt to discard changes.
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(find.text('Discard changes?'), findsNothing);
        expect(find.byType(WeightRecordFormPage), findsNothing);

        // Re-open and save without drift/double conversion.
        await tester.tap(find.text('Open edit form'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('weight_record_save')));
        await tester.pumpAndSettle();
        expect(records.values.single.weightKg, 75.0);
      },
    );

    testWidgets(
      'validates empty, invalid, decimal precision, and boundary inputs in lb',
      (tester) async {
        final records = _FakeRecords();
        await tester.pumpWidget(
          _themedApp(
            WeightRecordFormPage(
              repository: records,
              weightUnit: WeightUnit.lb,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('weight_record_save')));
        await tester.pumpAndSettle();
        expect(find.text('Enter a valid weight in pounds.'), findsOneWidget);

        await tester.enterText(
          find.byKey(const Key('weight_record_value')),
          '165.123',
        );
        await tester.tap(find.byKey(const Key('weight_record_save')));
        await tester.pumpAndSettle();
        expect(
          find.text('Use no more than two decimal places.'),
          findsOneWidget,
        );

        await tester.enterText(
          find.byKey(const Key('weight_record_value')),
          '0.01',
        );
        await tester.tap(find.byKey(const Key('weight_record_save')));
        await tester.pumpAndSettle();
        expect(
          find.text('Weight must be from 0.02 to 2,204.62 lb.'),
          findsOneWidget,
        );

        await tester.enterText(
          find.byKey(const Key('weight_record_value')),
          '2204.63',
        );
        await tester.tap(find.byKey(const Key('weight_record_save')));
        await tester.pumpAndSettle();
        expect(
          find.text('Weight must be from 0.02 to 2,204.62 lb.'),
          findsOneWidget,
        );

        await tester.enterText(
          find.byKey(const Key('weight_record_value')),
          '2204.62',
        );
        await tester.tap(find.byKey(const Key('weight_record_save')));
        await tester.pumpAndSettle();
        expect(records.values.single.weightKg, 1000.0);
      },
    );

    testWidgets(
      'goal form displays context and preview in lb, saves canonical kg, and avoids false dirty prompt',
      (tester) async {
        final goals = _FakeGoals()..goal = _goal(target: 70, date: _today);
        await tester.pumpWidget(
          _themedApp(
            Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () => Navigator.of(context).push<void>(
                      MaterialPageRoute<void>(
                        builder: (_) => WeightGoalFormPage(
                          repository: goals,
                          goal: goals.goal,
                          latestWeight: _record(kg: 75, day: _today),
                          weightUnit: WeightUnit.lb,
                        ),
                      ),
                    ),
                    child: const Text('Open goal form'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Open goal form'));
        await tester.pumpAndSettle();
        expect(find.text('165.35 lb'), findsOneWidget);
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('weight_goal_target')))
              .controller
              ?.text,
          '154.32',
        );
        expect(find.text('Weight loss target'), findsOneWidget);
        expect(find.textContaining('11.02 lb below'), findsOneWidget);
        expect(
          find.textContaining('0.02–2,204.62 lb (up to 2 decimal places).'),
          findsOneWidget,
        );

        // No false discard dialog when closing unchanged lb goal.
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(find.text('Discard changes?'), findsNothing);

        // Switch to a gain target in lb and verify canonical kg saved.
        await tester.tap(find.text('Open goal form'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('weight_goal_target')),
          '180.25',
        );
        await tester.pump();
        expect(find.text('Weight gain target'), findsOneWidget);
        await tester.ensureVisible(find.byKey(const Key('weight_goal_save')));
        await tester.tap(find.byKey(const Key('weight_goal_save')));
        await tester.pumpAndSettle();
        expect(goals.goal?.targetWeightKg, 81.76);
      },
    );

    testWidgets(
      'preference change refreshes display between kg and lb without corrupting records',
      (tester) async {
        final records = _FakeRecords()
          ..values.add(_record(kg: 75, day: _today));
        final profiles = FakeProfileRepositories(
          existingProfile: _personal(heightCm: 180),
          existingFitnessProfile: _fitnessWithUnit(WeightUnit.kg),
        );

        await tester.pumpWidget(
          _themedApp(
            ProfileRepositoryScope(
              repositories: profiles.bundle,
              child: WeightRepositoryScope(
                repositories: WeightRepositories(
                  records: records,
                  goals: _FakeGoals(),
                  authenticatedUserId: () => _owner,
                ),
                child: WeightManagementPage(
                  cache: LocalLatestWeightCache(store: _MemKv()),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('75 kg'), findsWidgets);

        profiles.fitness.existingProfile = _fitnessWithUnit(WeightUnit.lb);
        await _scrollDown(tester);
        await tester.ensureVisible(find.byTooltip('Refresh measurements'));
        await tester.tap(find.byTooltip('Refresh measurements'));
        await tester.pumpAndSettle();
        expect(find.text('165.35 lb'), findsWidgets);
        expect(records.values.single.weightKg, 75);

        profiles.fitness.existingProfile = _fitnessWithUnit(WeightUnit.kg);
        await tester.ensureVisible(find.byTooltip('Refresh measurements'));
        await tester.tap(find.byTooltip('Refresh measurements'));
        await tester.pumpAndSettle();
        expect(find.text('75 kg'), findsWidgets);
        expect(records.values.single.weightKg, 75);
      },
    );

    testWidgets(
      'ignores initialFitnessProfile with mismatched userId and loads owner preference',
      (tester) async {
        final records = _FakeRecords()
          ..values.add(_record(kg: 75, day: _today));
        final profiles = FakeProfileRepositories(
          existingProfile: _personal(heightCm: 180),
          existingFitnessProfile: _fitnessWithUnit(WeightUnit.kg),
        );

        await tester.pumpWidget(
          _themedApp(
            ProfileRepositoryScope(
              repositories: profiles.bundle,
              child: WeightRepositoryScope(
                repositories: WeightRepositories(
                  records: records,
                  goals: _FakeGoals(),
                  authenticatedUserId: () => _owner,
                ),
                child: WeightManagementPage(
                  cache: LocalLatestWeightCache(store: _MemKv()),
                  initialFitnessProfile: _fitnessWithUnit(
                    WeightUnit.lb,
                    userId: '123e4567-e89b-42d3-a456-426614174999',
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(profiles.fitness.loadCalls, 1);
        expect(find.text('75 kg'), findsWidgets);
        expect(find.text('165.35 lb'), findsNothing);
      },
    );

    testWidgets(
      'WeightRecordFormPage recovers from throwing create without getting stuck',
      (tester) async {
        final records = _FakeRecords()..createError = StateError('boom');
        await tester.pumpWidget(
          _themedApp(WeightRecordFormPage(repository: records)),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('weight_record_value')),
          '72.5',
        );
        await tester.tap(find.byKey(const Key('weight_record_save')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('weight_record_save_error')),
          findsOneWidget,
        );
        expect(
          tester
              .widget<AppActionButton>(
                find.byKey(const Key('weight_record_save')),
              )
              .isLoading,
          isFalse,
        );
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('weight_record_value')))
              .controller
              ?.text,
          '72.5',
        );
      },
    );

    testWidgets(
      'WeightGoalFormPage recovers from throwing create without getting stuck',
      (tester) async {
        final goals = _FakeGoals()..createError = StateError('boom');
        await tester.pumpWidget(
          _themedApp(WeightGoalFormPage(repository: goals)),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('weight_goal_target')),
          '68.5',
        );
        await tester.tap(find.byKey(const Key('weight_goal_save')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('weight_goal_save_error')), findsOneWidget);
        expect(
          tester
              .widget<AppActionButton>(
                find.byKey(const Key('weight_goal_save')),
              )
              .isLoading,
          isFalse,
        );
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('weight_goal_target')))
              .controller
              ?.text,
          '68.5',
        );
      },
    );
  });
}

Widget _reducedMotionApp(Widget app) => FitTrackMotionScope(
  config: const FitTrackMotionConfig(reducedMotion: true),
  child: app,
);

Widget _themedApp(
  Widget home, {
  Key? key,
  ThemeData? theme,
  double textScale = 1.0,
}) => _reducedMotionApp(
  MaterialApp(
    key: key,
    theme: theme ?? AppTheme.light,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(textScale)),
      child: child!,
    ),
    home: home,
  ),
);

Future<void> _pumpPage(
  WidgetTester tester,
  _FakeRecords records,
  _FakeGoals goals,
) async {
  await tester.pumpWidget(
    _reducedMotionApp(
      MaterialApp(
        home: WeightManagementPage(
          repositories: WeightRepositories(
            records: records,
            goals: goals,
            authenticatedUserId: () => records.activeOwner,
          ),
          cache: LocalLatestWeightCache(store: _MemKv()),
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
    _reducedMotionApp(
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

FitnessProfile _fitnessWithUnit(WeightUnit unit, {String userId = _owner}) =>
    FitnessProfile(
      userId: userId,
      currentWeightKg: 75,
      preferredWeightUnit: unit,
      activityLevel: ActivityLevel.moderatelyActive,
      experienceLevel: FitnessExperience.beginner,
      goalCategory: FitnessGoalCategory.maintainWeight,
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
  Completer<WeightResult<WeightRecord?>>? pendingLatest;
  Completer<WeightResult<WeightRecord>>? pendingCreate;
  bool failHistory = false;
  bool failLatest = false;
  bool conflictUpdates = false;
  Object? createError;
  DateTime? lastExpectedUpdate;
  int createCalls = 0;
  int nextId = 300;

  @override
  Future<WeightResult<WeightRecord>> create(WeightRecordDraft draft) async {
    createCalls++;
    if (createError case final error?) throw error;
    if (pendingCreate != null) return pendingCreate!.future;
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
  Future<WeightResult<WeightRecord?>> getLatest() async {
    if (pendingLatest != null) return pendingLatest!.future;
    if (failLatest) return const WeightFailure(WeightFailureKind.unavailable);
    return WeightSuccess(values.firstOrNull);
  }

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
  WeightFailureKind? saveFailure;
  Object? createError;
  Completer<WeightResult<WeightGoal>>? pendingSave;
  int createCalls = 0;
  int updateCalls = 0;

  @override
  Future<WeightResult<WeightGoal?>> getCurrent() async => failRead
      ? const WeightFailure(WeightFailureKind.unavailable)
      : WeightSuccess(goal);

  @override
  Future<WeightResult<WeightGoal>> create(WeightGoalDraft draft) async {
    createCalls++;
    if (createError case final error?) throw error;
    if (pendingSave != null) return pendingSave!.future;
    if (saveFailure != null) return WeightFailure(saveFailure!);
    goal = WeightGoal(
      id: '123e4567-e89b-42d3-a456-426614174202',
      ownerUserId: _owner,
      targetWeightKg: draft.targetWeightKg,
      goalCreatedOn: draft.goalCreatedOn,
      startingWeightKg: draft.startingWeightKg,
      startingWeightSource: draft.startingWeightSource,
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
    updateCalls++;
    if (pendingSave != null) return pendingSave!.future;
    if (saveFailure != null) return WeightFailure(saveFailure!);
    if (conflictUpdates) return const WeightFailure(WeightFailureKind.conflict);
    goal = WeightGoal(
      id: id,
      ownerUserId: _owner,
      targetWeightKg: draft.targetWeightKg,
      goalCreatedOn: draft.goalCreatedOn,
      startingWeightKg: draft.startingWeightKg,
      startingWeightSource: draft.startingWeightSource,
      createdAt: goal!.createdAt,
      updatedAt: _now.add(const Duration(minutes: 1)),
    );
    return WeightSuccess(goal!);
  }
}

class _MemKv implements LocalJsonKeyValueStore {
  final Map<String, String> values = <String, String>{};

  @override
  Future<String?> readString(String key) async => values[key];

  @override
  Future<bool> writeString(String key, String value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    values.remove(key);
    return true;
  }
}
