import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:fittrack/core/constants/app_spacing.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/nutrition/data/nutrition_goals_gateway.dart';
import 'package:fittrack/features/nutrition/data/supabase_nutrition_goals_repository.dart';
import 'package:fittrack/features/nutrition/domain/nutrition_goals.dart';
import 'package:fittrack/features/nutrition/domain/nutrition_goals_repository.dart';
import 'package:fittrack/features/nutrition/presentation/nutrition_goals_page.dart';
import 'package:fittrack/shared/widgets/app_action_button.dart';

const _owner = '123e4567-e89b-42d3-a456-426614174000';
const _other = '123e4567-e89b-42d3-a456-426614174001';

void main() {
  test('Supabase nutrition-goal gateway rejects a non-session owner', () async {
    final client = SupabaseClient(
      'https://fittrack-test.supabase.co',
      'test-publishable-key',
    );
    addTearDown(client.dispose);
    final gateway = SupabaseNutritionGoalsGateway(client);

    await expectLater(
      gateway.selectOwned(_owner),
      throwsA(
        isA<NutritionGoalsGatewayException>().having(
          (error) => error.kind,
          'failure kind',
          NutritionGoalsGatewayFailure.permissionDenied,
        ),
      ),
    );
  });

  testWidgets('nutrition validation does not expose raw model errors', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: NutritionGoalsPage(repository: _EmptyGoalsRepository()),
      ),
    );
    await tester.pumpAndSettle();
    final saveButton = find.text('Save goals');
    await _tapVisible(tester, saveButton);
    await tester.pumpAndSettle();
    expect(
      find.text('Set at least one valid goal and check the target values.'),
      findsOneWidget,
    );
    expect(
      find.text('At least one nutrition target is required.'),
      findsNothing,
    );
    expect(find.text('Set at least one nutrition goal.'), findsNothing);
  });

  test(
    'derives owner, handles missing record, creates and updates goals',
    () async {
      final gateway = _FakeGoalsGateway()..authenticatedUserId = _owner;
      final repository = SupabaseNutritionGoalsRepository(gateway);
      expect(repository.currentUserId, _owner);
      expect(
        (await repository.loadCurrent()
                as NutritionGoalsSuccess<NutritionGoals?>)
            .value,
        isNull,
      );
      final created = await repository.save(
        NutritionGoalsDraft(dailyCaloriesKcal: 2100),
      );
      expect(created, isA<NutritionGoalsSuccess<NutritionGoals>>());
      expect(gateway.row!['user_id'], _owner);
      expect(
        (created as NutritionGoalsSuccess<NutritionGoals>).value.dailyProteinG,
        isNull,
      );
      final updated = await repository.save(
        NutritionGoalsDraft(dailyProteinG: 123.5, dailyFatG: 65),
        expectedUpdatedAt: created.value.updatedAt,
      );
      expect(updated, isA<NutritionGoalsSuccess<NutritionGoals>>());
      final saved = (updated as NutritionGoalsSuccess<NutritionGoals>).value;
      expect(saved.dailyCaloriesKcal, isNull);
      expect(saved.dailyProteinG, 123.5);
      expect(gateway.writes, 2);
    },
  );

  test(
    'rejects unauthenticated use and detects session change during read',
    () async {
      final gateway = _FakeGoalsGateway();
      final repository = SupabaseNutritionGoalsRepository(gateway);
      expect(
        (await repository.loadCurrent() as NutritionGoalsFailure).kind,
        NutritionGoalsFailureKind.unauthenticated,
      );
      gateway.authenticatedUserId = _owner;
      gateway.changeUserOnRead = true;
      expect(
        (await repository.loadCurrent() as NutritionGoalsFailure).kind,
        NutritionGoalsFailureKind.ownershipMismatch,
      );
    },
  );

  test(
    'stale writes return conflict and do not overwrite newer goals',
    () async {
      final gateway = _FakeGoalsGateway()..authenticatedUserId = _owner;
      final repository = SupabaseNutritionGoalsRepository(gateway);
      final initial = (await repository.save(
        NutritionGoalsDraft(dailyFatG: 50),
      )) as NutritionGoalsSuccess<NutritionGoals>;
      final changed = (await repository.save(
        NutritionGoalsDraft(dailyFatG: 60),
        expectedUpdatedAt: initial.value.updatedAt,
      )) as NutritionGoalsSuccess<NutritionGoals>;
      final stale = await repository.save(
        NutritionGoalsDraft(dailyFatG: 70),
        expectedUpdatedAt: initial.value.updatedAt,
      );
      expect(
        (stale as NutritionGoalsFailure<NutritionGoals>).kind,
        NutritionGoalsFailureKind.conflict,
      );
      expect(gateway.row!['daily_fat_g'], changed.value.dailyFatG);
    },
  );

  test(
    'refuses a row for another owner and rechecks session after writes',
    () async {
      final gateway = _FakeGoalsGateway()..authenticatedUserId = _owner;
      final repository = SupabaseNutritionGoalsRepository(gateway);
      final now = DateTime.now().toUtc().toIso8601String();
      gateway.row = {
        'user_id': _other,
        'daily_calories_kcal': 2000,
        'daily_protein_g': null,
        'daily_carbohydrates_g': null,
        'daily_fat_g': null,
        'created_at': now,
        'updated_at': now,
      };
      gateway.returnForeignRow = true;
      expect(
        (await repository.loadCurrent() as NutritionGoalsFailure).kind,
        NutritionGoalsFailureKind.ownershipMismatch,
      );
      gateway.row = null;
      gateway.changeUserOnInsert = true;
      expect(
        (await repository.save(
          NutritionGoalsDraft(dailyProteinG: 100),
        ) as NutritionGoalsFailure<NutritionGoals>).kind,
        NutritionGoalsFailureKind.ownershipMismatch,
      );
    },
  );

  test('sanitizes gateway failures into typed result', () async {
    final gateway = _FakeGoalsGateway()..authenticatedUserId = _owner;
    gateway.failure = NutritionGoalsGatewayFailure.unavailable;
    final result = await SupabaseNutritionGoalsRepository(gateway)
        .loadCurrent();
    expect(
      (result as NutritionGoalsFailure).kind,
      NutritionGoalsFailureKind.unavailable,
    );
  });

  test(
    'save returns invalidData when existing updated_at is not a string',
    () async {
      final gateway = _FakeGoalsGateway()
        ..authenticatedUserId = _owner
        ..row = {
          'user_id': _owner,
          'daily_calories_kcal': 2000,
          'daily_protein_g': null,
          'daily_carbohydrates_g': null,
          'daily_fat_g': null,
          'created_at': DateTime.utc(2026, 5, 1, 9).toIso8601String(),
          'updated_at': 12345,
        };
      final repository = SupabaseNutritionGoalsRepository(gateway);
      final result = await repository.save(
        NutritionGoalsDraft(dailyCaloriesKcal: 2100),
      );
      expect(
        (result as NutritionGoalsFailure<NutritionGoals>).kind,
        NutritionGoalsFailureKind.invalidData,
      );
      expect(gateway.writes, 0);
    },
  );

  test('accepts mixed-case owner UUIDs, maps ProfileValidationException to invalidData, and maps StateError to unexpected', () async {
    final nowIso = DateTime.utc(2026, 5, 1, 9).toIso8601String();
    final gateway = _FakeGoalsGateway()
      ..authenticatedUserId = _owner.toUpperCase()
      ..returnForeignRow = true
      ..row = {
        'user_id': _owner,
        'daily_calories_kcal': 2000,
        'daily_protein_g': 150,
        'daily_carbohydrates_g': null,
        'daily_fat_g': null,
        'created_at': nowIso,
        'updated_at': nowIso,
      };
    final repository = SupabaseNutritionGoalsRepository(gateway);

    final loaded = await repository.loadCurrent();
    expect(loaded, isA<NutritionGoalsSuccess<NutritionGoals?>>());
    expect(
      (loaded as NutritionGoalsSuccess<NutritionGoals?>)
          .value
          ?.dailyCaloriesKcal,
      2000,
    );

    gateway.row = {...gateway.row!, 'user_id': 'not-a-valid-uuid'};
    final invalidRow = await repository.loadCurrent();
    expect(invalidRow, isA<NutritionGoalsFailure<NutritionGoals?>>());
    expect(
      (invalidRow as NutritionGoalsFailure<NutritionGoals?>).kind,
      NutritionGoalsFailureKind.invalidData,
    );

    gateway.rawFailure = StateError('unexpected nutrition error');
    final errorResult = await repository.loadCurrent();
    expect(errorResult, isA<NutritionGoalsFailure<NutritionGoals?>>());
    expect(
      (errorResult as NutritionGoalsFailure<NutritionGoals?>).kind,
      NutritionGoalsFailureKind.unexpected,
    );
  });

  group('Daily nutrition goals UX polish', () {
    testWidgets(
      'conflict preserves draft, supports inline reload, refreshes populated values, and saves with refreshed version',
      (tester) async {
        final t1 = DateTime.utc(2026, 5, 1, 10);
        final t2 = DateTime.utc(2026, 5, 1, 11);
        final repo =
            _FakeUiGoalsRepository(
                current: _goals(
                  calories: 2000,
                  protein: 140,
                  carbs: 220,
                  fat: 65,
                  updatedAt: t1,
                ),
              )
              ..saveResult = const NutritionGoalsFailure(
                NutritionGoalsFailureKind.conflict,
              );

        await tester.pumpWidget(_themedGoalsApp(repo));
        await tester.pumpAndSettle();

        expect(_fieldText(tester, 'nutrition_goals_calories_field'), '2000');
        await _enterTextVisible(
          tester,
          find.byKey(const Key('nutrition_goals_calories_field')),
          '2350',
        );
        await tester.pump();

        // Trigger save conflict.
        await _tapVisible(
          tester,
          find.byKey(const Key('nutrition_goals_save_button')),
        );
        await tester.pumpAndSettle();

        // Draft is preserved and inline Reload goals button is shown inside a live-region error state.
        expect(_fieldText(tester, 'nutrition_goals_calories_field'), '2350');
        expect(
          find.byKey(const Key('nutrition_goals_error_banner')),
          findsOneWidget,
        );
        expect(
          find.ancestor(
            of: find.byKey(const Key('nutrition_goals_error_banner')),
            matching: find.byWidgetPredicate(
              (w) => w is Semantics && w.properties.liveRegion == true,
            ),
          ),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('nutrition_goals_reload_button')),
          findsOneWidget,
        );
        expect(
          tester
              .getSize(find.byKey(const Key('nutrition_goals_reload_button')))
              .height,
          greaterThanOrEqualTo(48),
        );
        expect(
          tester
              .getSize(find.byKey(const Key('nutrition_goals_save_button')))
              .height,
          greaterThanOrEqualTo(48),
        );

        // Editing a field during conflict does not dismiss conflict recovery.
        await _enterTextVisible(
          tester,
          find.byKey(const Key('nutrition_goals_protein_field')),
          '155',
        );
        await tester.pump();
        expect(
          find.byKey(const Key('nutrition_goals_reload_button')),
          findsOneWidget,
        );

        // Remote row updated; first reload fails and keeps draft intact.
        repo.current = _goals(
          calories: 2500,
          protein: 170,
          carbs: 260,
          fat: 70,
          updatedAt: t2,
        );
        repo.loadFailure = NutritionGoalsFailureKind.unavailable;
        await _tapVisible(
          tester,
          find.byKey(const Key('nutrition_goals_reload_button')),
        );
        await tester.pumpAndSettle();
        expect(_fieldText(tester, 'nutrition_goals_calories_field'), '2350');
        expect(_fieldText(tester, 'nutrition_goals_protein_field'), '155');
        expect(
          find.textContaining('could not be loaded. Your draft is still here'),
          findsOneWidget,
        );

        // Second reload uses a pending future to verify duplicate prevention & loading state.
        repo.loadFailure = null;
        final pendingReload =
            Completer<NutritionGoalsResult<NutritionGoals?>>();
        repo.pendingLoad = pendingReload;
        final loadsBeforeReload = repo.loadCalls;
        await _tapVisible(
          tester,
          find.byKey(const Key('nutrition_goals_reload_button')),
        );
        await tester.pump();

        expect(
          tester
              .widget<AppActionButton>(
                find.byKey(const Key('nutrition_goals_reload_button')),
              )
              .isLoading,
          isTrue,
        );
        expect(find.text('Reloading…'), findsOneWidget);
        expect(
          tester
              .widget<TextFormField>(
                find.byKey(const Key('nutrition_goals_calories_field')),
              )
              .enabled,
          isFalse,
        );
        expect(
          tester
              .widget<AppActionButton>(
                find.byKey(const Key('nutrition_goals_save_button')),
              )
              .onPressed,
          isNull,
        );

        // Duplicate tap while reloading is ignored.
        await tester.tap(
          find.byKey(const Key('nutrition_goals_reload_button')),
        );
        await tester.pump();
        expect(repo.loadCalls, loadsBeforeReload + 1);

        // Complete reload: repopulates fresh values (not blocked by _populated).
        pendingReload.complete(NutritionGoalsSuccess(repo.current));
        await tester.pumpAndSettle();

        expect(_fieldText(tester, 'nutrition_goals_calories_field'), '2500');
        expect(_fieldText(tester, 'nutrition_goals_protein_field'), '170');
        expect(_fieldText(tester, 'nutrition_goals_carbs_field'), '260');
        expect(_fieldText(tester, 'nutrition_goals_fat_field'), '70');
        expect(
          find.byKey(const Key('nutrition_goals_error_banner')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('nutrition_goals_reload_button')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('nutrition_goals_status_banner')),
          findsOneWidget,
        );
        expect(
          find.ancestor(
            of: find.byKey(const Key('nutrition_goals_status_banner')),
            matching: find.byWidgetPredicate(
              (w) => w is Semantics && w.properties.liveRegion == true,
            ),
          ),
          findsOneWidget,
        );

        // Saving again uses the freshly loaded updatedAt token.
        repo.saveResult = null;
        await _tapVisible(
          tester,
          find.byKey(const Key('nutrition_goals_save_button')),
        );
        await tester.pumpAndSettle();
        expect(repo.lastExpectedUpdatedAt, t2);
      },
    );

    testWidgets(
      'validation banner persists until all invalid fields are resolved and handles all-blank transitions',
      (tester) async {
        final repo = _FakeUiGoalsRepository();
        await tester.pumpWidget(_themedGoalsApp(repo));
        await tester.pumpAndSettle();

        await _enterTextVisible(
          tester,
          find.byKey(const Key('nutrition_goals_calories_field')),
          '0',
        );
        await _enterTextVisible(
          tester,
          find.byKey(const Key('nutrition_goals_protein_field')),
          'abc',
        );
        await _tapVisible(
          tester,
          find.byKey(const Key('nutrition_goals_save_button')),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('Review the highlighted target values above.'),
          findsOneWidget,
        );

        // Fix calories while protein remains invalid: banner must stay visible.
        await _enterTextVisible(
          tester,
          find.byKey(const Key('nutrition_goals_calories_field')),
          '2100',
        );
        await tester.pump();
        expect(
          find.text('Review the highlighted target values above.'),
          findsOneWidget,
        );

        // Fix protein: all errors resolved, so banner clears.
        await _enterTextVisible(
          tester,
          find.byKey(const Key('nutrition_goals_protein_field')),
          '140',
        );
        await tester.pump();
        expect(
          find.byKey(const Key('nutrition_goals_error_banner')),
          findsNothing,
        );

        // Clear all fields and submit: all-blank banner appears.
        await _enterTextVisible(
          tester,
          find.byKey(const Key('nutrition_goals_calories_field')),
          '',
        );
        await _enterTextVisible(
          tester,
          find.byKey(const Key('nutrition_goals_protein_field')),
          '',
        );
        await _tapVisible(
          tester,
          find.byKey(const Key('nutrition_goals_save_button')),
        );
        await tester.pumpAndSettle();
        expect(
          find.text('Set at least one valid goal and check the target values.'),
          findsOneWidget,
        );

        // Entering an invalid number updates the banner rather than clearing it.
        await _enterTextVisible(
          tester,
          find.byKey(const Key('nutrition_goals_carbs_field')),
          '-5',
        );
        await tester.pump();
        expect(
          find.text('Review the highlighted target values above.'),
          findsOneWidget,
        );

        // Fixing carbs clears the banner.
        await _enterTextVisible(
          tester,
          find.byKey(const Key('nutrition_goals_carbs_field')),
          '200',
        );
        await tester.pump();
        expect(
          find.byKey(const Key('nutrition_goals_error_banner')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'preserves calories -> protein -> carbs -> fat focus order and Done submission',
      (tester) async {
        final repo = _FakeUiGoalsRepository();
        await tester.pumpWidget(_themedGoalsApp(repo));
        await tester.pumpAndSettle();

        final calories = find.byKey(
          const Key('nutrition_goals_calories_field'),
        );
        final protein = find.byKey(const Key('nutrition_goals_protein_field'));
        final carbs = find.byKey(const Key('nutrition_goals_carbs_field'));
        final fat = find.byKey(const Key('nutrition_goals_fat_field'));

        await tester.enterText(calories, '2200');
        await tester.testTextInput.receiveAction(TextInputAction.next);
        await tester.pump();
        expect(_hasFocus(tester, protein), isTrue);

        await tester.enterText(protein, '150');
        await tester.testTextInput.receiveAction(TextInputAction.next);
        await tester.pump();
        expect(_hasFocus(tester, carbs), isTrue);

        await tester.enterText(carbs, '240');
        await tester.testTextInput.receiveAction(TextInputAction.next);
        await tester.pump();
        expect(_hasFocus(tester, fat), isTrue);

        await tester.enterText(fat, '70');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();

        expect(repo.saveCalls, 1);
        expect(repo.lastDraft?.dailyCaloriesKcal, 2200);
        expect(repo.lastDraft?.dailyProteinG, 150);
        expect(repo.lastDraft?.dailyCarbohydratesG, 240);
        expect(repo.lastDraft?.dailyFatG, 70);
      },
    );

    testWidgets(
      'signed-out copy uses Daily nutrition goals terminology consistently',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            home: const NutritionGoalsPage(repository: null),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Daily nutrition goals'), findsOneWidget);
        expect(
          find.text('Daily nutrition goals are unavailable.'),
          findsOneWidget,
        );
        expect(
          find.text('Sign in to load and update your daily nutrition goals.'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'conflict and reload layout fits 320px at 2.0x text scaling in light and dark themes',
      (tester) async {
        tester.view.physicalSize = const Size(320, 760);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        for (final theme in [AppTheme.light, AppTheme.dark]) {
          final repo =
              _FakeUiGoalsRepository(
                  current: _goals(
                    calories: 2000,
                    protein: 140,
                    carbs: 220,
                    fat: 65,
                    updatedAt: DateTime.utc(2026, 5, 1, 10),
                  ),
                )
                ..saveResult = const NutritionGoalsFailure(
                  NutritionGoalsFailureKind.conflict,
                );

          await tester.pumpWidget(
            _themedGoalsApp(repo, theme: theme, textScale: 2.0),
          );
          await tester.pumpAndSettle();

          await _tapVisible(
            tester,
            find.byKey(const Key('nutrition_goals_save_button')),
          );
          await tester.pumpAndSettle();

          expect(
            find.byKey(const Key('nutrition_goals_reload_button')),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      'exiting without genuine unsaved changes does not show discard confirmation',
      (tester) async {
        final repo = _FakeUiGoalsRepository(
          current: _goals(
            calories: 2000,
            protein: 140,
            carbs: 220,
            fat: 65,
            updatedAt: DateTime.utc(2026, 5, 1, 10),
          ),
        );
        NutritionGoals? returned;
        await tester.pumpWidget(
          _pushedGoalsApp(repo, onResult: (value) => returned = value),
        );
        await tester.pumpAndSettle();

        // Immediate back with untouched goals exits without prompting.
        await tester.tap(find.byKey(const Key('open_nutrition_goals')));
        await tester.pumpAndSettle();
        expect(find.byType(NutritionGoalsPage), findsOneWidget);
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(find.text('Discard changes?'), findsNothing);
        expect(find.byType(NutritionGoalsPage), findsNothing);
        expect(returned, isNull);
        expect(repo.saveCalls, 0);

        // Whitespace and equivalent numeric formatting do not trigger a prompt.
        await tester.tap(find.byKey(const Key('open_nutrition_goals')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('nutrition_goals_calories_field')),
          ' 2000.0 ',
        );
        await tester.pumpAndSettle();
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('Discard changes?'), findsNothing);
        expect(find.byType(NutritionGoalsPage), findsNothing);
        expect(repo.saveCalls, 0);

        // Editing and reverting back to the saved baseline exits cleanly.
        await tester.tap(find.byKey(const Key('open_nutrition_goals')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('nutrition_goals_calories_field')),
          '2500',
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('nutrition_goals_calories_field')),
          '2000',
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(find.text('Discard changes?'), findsNothing);
        expect(find.byType(NutritionGoalsPage), findsNothing);
        expect(repo.saveCalls, 0);
      },
    );

    testWidgets(
      'unsaved edits prompt on back, keep editing preserves draft, and discard exits without saving',
      (tester) async {
        final repo = _FakeUiGoalsRepository(
          current: _goals(
            calories: 2000,
            protein: 140,
            carbs: 220,
            fat: 65,
            updatedAt: DateTime.utc(2026, 5, 1, 10),
          ),
        );
        var popCompleted = false;
        NutritionGoals? returned;
        await tester.pumpWidget(
          _pushedGoalsApp(
            repo,
            onResult: (value) {
              popCompleted = true;
              returned = value;
            },
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('open_nutrition_goals')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('nutrition_goals_calories_field')),
          '2400',
        );
        await tester.pumpAndSettle();

        // System back triggers confirmation and Keep editing preserves edits.
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('Discard changes?'), findsOneWidget);
        expect(
          find.text('Your unsaved nutrition goal edits will be lost.'),
          findsOneWidget,
        );
        await tester.tap(find.text('Keep editing'));
        await tester.pumpAndSettle();
        expect(find.byType(NutritionGoalsPage), findsOneWidget);
        expect(_fieldText(tester, 'nutrition_goals_calories_field'), '2400');
        expect(popCompleted, isFalse);

        // App-bar back also triggers confirmation and Discard exits without saving.
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(find.text('Discard changes?'), findsOneWidget);
        await tester.tap(find.text('Discard'));
        await tester.pumpAndSettle();
        expect(find.byType(NutritionGoalsPage), findsNothing);
        expect(popCompleted, isTrue);
        expect(returned, isNull);
        expect(repo.saveCalls, 0);
        expect(repo.current?.dailyCaloriesKcal, 2000);
      },
    );

    testWidgets(
      'successful save exits without discard confirmation and returns saved goals',
      (tester) async {
        final repo = _FakeUiGoalsRepository(
          current: _goals(
            calories: 2000,
            protein: 140,
            carbs: 220,
            fat: 65,
            updatedAt: DateTime.utc(2026, 5, 1, 10),
          ),
        );
        NutritionGoals? returned;
        await tester.pumpWidget(
          _pushedGoalsApp(repo, onResult: (value) => returned = value),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('open_nutrition_goals')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('nutrition_goals_calories_field')),
          '2300',
        );
        await tester.pumpAndSettle();

        await _tapVisible(
          tester,
          find.byKey(const Key('nutrition_goals_save_button')),
        );
        await tester.pumpAndSettle();

        expect(find.text('Discard changes?'), findsNothing);
        expect(find.byType(NutritionGoalsPage), findsNothing);
        expect(repo.saveCalls, 1);
        expect(returned?.dailyCaloriesKcal, 2300);
      },
    );

    testWidgets(
      'conflict reload resets unsaved draft state so back exits without confirmation',
      (tester) async {
        final repo =
            _FakeUiGoalsRepository(
                current: _goals(
                  calories: 2000,
                  protein: 140,
                  carbs: 220,
                  fat: 65,
                  updatedAt: DateTime.utc(2026, 5, 1, 10),
                ),
              )
              ..saveResult = const NutritionGoalsFailure(
                NutritionGoalsFailureKind.conflict,
              );
        await tester.pumpWidget(_pushedGoalsApp(repo, onResult: (_) {}));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('open_nutrition_goals')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('nutrition_goals_calories_field')),
          '2400',
        );
        await tester.pumpAndSettle();

        await _tapVisible(
          tester,
          find.byKey(const Key('nutrition_goals_save_button')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('nutrition_goals_reload_button')),
          findsOneWidget,
        );

        repo.current = _goals(
          calories: 2100,
          protein: 145,
          carbs: 225,
          fat: 68,
          updatedAt: DateTime.utc(2026, 5, 1, 11),
        );
        await _tapVisible(
          tester,
          find.byKey(const Key('nutrition_goals_reload_button')),
        );
        await tester.pumpAndSettle();
        expect(_fieldText(tester, 'nutrition_goals_calories_field'), '2100');

        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(find.text('Discard changes?'), findsNothing);
        expect(find.byType(NutritionGoalsPage), findsNothing);
      },
    );

    testWidgets(
      'announces live-region feedback when navigation is blocked during save or reload',
      (tester) async {
        final pendingSave = Completer<NutritionGoalsResult<NutritionGoals>>();
        final repo = _FakeUiGoalsRepository(
          current: _goals(
            calories: 2000,
            protein: 140,
            carbs: 220,
            fat: 65,
            updatedAt: DateTime.utc(2026, 5, 1, 10),
          ),
        )..pendingSave = pendingSave;
        await tester.pumpWidget(_pushedGoalsApp(repo, onResult: (_) {}));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('open_nutrition_goals')));
        await tester.pumpAndSettle();
        await _enterTextVisible(
          tester,
          find.byKey(const Key('nutrition_goals_calories_field')),
          '2200',
        );
        await _tapVisible(
          tester,
          find.byKey(const Key('nutrition_goals_save_button')),
        );
        await tester.pump();

        await tester.binding.handlePopRoute();
        await tester.pump();
        expect(find.byType(NutritionGoalsPage), findsOneWidget);
        final saveNotice = find.byKey(
          const Key('nutrition_goals_blocked_navigation_notice'),
        );
        expect(saveNotice, findsOneWidget);
        expect(
          find.ancestor(
            of: saveNotice,
            matching: find.byWidgetPredicate(
              (w) => w is Semantics && w.properties.liveRegion == true,
            ),
          ),
          findsOneWidget,
        );
        expect(
          find.text(
            'Wait for daily nutrition goals to finish saving before leaving.',
          ),
          findsOneWidget,
        );

        pendingSave.complete(
          const NutritionGoalsFailure(NutritionGoalsFailureKind.conflict),
        );
        await tester.pumpAndSettle();
        expect(saveNotice, findsNothing);

        final pendingReload =
            Completer<NutritionGoalsResult<NutritionGoals?>>();
        repo.pendingLoad = pendingReload;
        await _tapVisible(
          tester,
          find.byKey(const Key('nutrition_goals_reload_button')),
        );
        await tester.pump();

        await tester.binding.handlePopRoute();
        await tester.pump();
        expect(find.byType(NutritionGoalsPage), findsOneWidget);
        final reloadNotice = find.byKey(
          const Key('nutrition_goals_blocked_navigation_notice'),
        );
        expect(reloadNotice, findsOneWidget);
        expect(
          find.ancestor(
            of: reloadNotice,
            matching: find.byWidgetPredicate(
              (w) => w is Semantics && w.properties.liveRegion == true,
            ),
          ),
          findsOneWidget,
        );
        expect(
          find.text(
            'Wait for daily nutrition goals to finish reloading before leaving.',
          ),
          findsOneWidget,
        );

        pendingReload.complete(NutritionGoalsSuccess(repo.current));
        await tester.pumpAndSettle();
        expect(reloadNotice, findsNothing);
      },
    );

    testWidgets(
      'exposes semantic section headings and constrains 1024px desktop layout',
      (tester) async {
        tester.view.physicalSize = const Size(1024, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final repo = _FakeUiGoalsRepository(
          current: _goals(
            calories: 2100,
            protein: 150,
            carbs: 220,
            fat: 70,
            updatedAt: DateTime.utc(2026, 5, 1, 10),
          ),
        );
        await tester.pumpWidget(_themedGoalsApp(repo));
        await tester.pumpAndSettle();

        expect(
          find.byWidgetPredicate(
            (w) =>
                w is Semantics &&
                w.properties.header == true &&
                w.properties.label == 'Daily energy',
          ),
          findsOneWidget,
        );
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is Semantics &&
                w.properties.header == true &&
                w.properties.label == 'Macronutrients',
          ),
          findsOneWidget,
        );
        expect(
          tester
              .getSize(find.byKey(const Key('nutrition_goals_save_button')))
              .width,
          lessThanOrEqualTo(AppSizes.pageContentCompact),
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
}

Widget _themedGoalsApp(
  NutritionGoalsRepository repo, {
  ThemeData? theme,
  double textScale = 1.0,
}) => MaterialApp(
  theme: theme ?? AppTheme.light,
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context)
        .copyWith(textScaler: TextScaler.linear(textScale)),
    child: child!,
  ),
  home: NutritionGoalsPage(repository: repo),
);

Widget _pushedGoalsApp(
  NutritionGoalsRepository repo, {
  required ValueSetter<NutritionGoals?> onResult,
}) => MaterialApp(
  theme: AppTheme.light,
  home: Builder(
    builder: (context) => Scaffold(
      body: Center(
        child: ElevatedButton(
          key: const Key('open_nutrition_goals'),
          onPressed: () async {
            final result = await Navigator.of(context).push<NutritionGoals?>(
              MaterialPageRoute<NutritionGoals?>(
                builder: (_) => NutritionGoalsPage(repository: repo),
              ),
            );
            onResult(result);
          },
          child: const Text('Open goals'),
        ),
      ),
    ),
  ),
);

String? _fieldText(WidgetTester tester, String key) =>
    tester.widget<TextFormField>(find.byKey(Key(key))).controller?.text;

bool _hasFocus(WidgetTester tester, Finder fieldFinder) {
  final editableTextFinder = find.descendant(
    of: fieldFinder,
    matching: find.byType(EditableText),
  );
  return tester.widget<EditableText>(editableTextFinder).focusNode.hasFocus;
}

Future<void> _ensureVisibleVertical(WidgetTester tester, Finder finder) async {
  await tester.pumpAndSettle();
  if (finder.evaluate().isEmpty) {
    final verticalScrollables = find
        .byWidgetPredicate(
          (widget) => widget is Scrollable && widget.axis == Axis.vertical,
        )
        .hitTestable();
    if (verticalScrollables.evaluate().isNotEmpty) {
      await tester.scrollUntilVisible(
        finder,
        200,
        scrollable: verticalScrollables.last,
      );
    }
  }
  expect(finder, findsOneWidget);
  final targetElement = tester.element(finder);
  final targetObject = targetElement.renderObject;
  if (targetObject != null) {
    var revealObject = targetObject;
    targetElement.visitAncestorElements((ancestor) {
      if (ancestor is StatefulElement && ancestor.state is ScrollableState) {
        final scrollableState = ancestor.state as ScrollableState;
        if (scrollableState.widget.axis == Axis.vertical) {
          scrollableState.position.ensureVisible(
            revealObject,
            alignment: 0.5,
            duration: Duration.zero,
          );
          final scrollableObject = ancestor.renderObject;
          if (scrollableObject != null) {
            revealObject = scrollableObject;
          }
        }
      }
      return true;
    });
  }
  await tester.pumpAndSettle();
  expect(finder, findsOneWidget);
}

Future<void> _enterTextVisible(
  WidgetTester tester,
  Finder field,
  String text,
) async {
  await _ensureVisibleVertical(tester, field);
  expect(field.hitTestable(), findsOneWidget);
  await tester.enterText(field, text);
  await tester.pumpAndSettle();
}

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await _ensureVisibleVertical(tester, finder);
  expect(finder.hitTestable(), findsOneWidget);
  await tester.tap(finder);
}

NutritionGoals _goals({
  double? calories,
  double? protein,
  double? carbs,
  double? fat,
  required DateTime updatedAt,
}) => NutritionGoals(
  userId: _owner,
  dailyCaloriesKcal: calories,
  dailyProteinG: protein,
  dailyCarbohydratesG: carbs,
  dailyFatG: fat,
  createdAt: DateTime.utc(2026, 5, 1, 9),
  updatedAt: updatedAt,
);

class _EmptyGoalsRepository implements NutritionGoalsRepository {
  @override
  String? get currentUserId => _owner;

  @override
  Future<NutritionGoalsResult<NutritionGoals?>> loadCurrent() async =>
      const NutritionGoalsSuccess(null);

  @override
  Future<NutritionGoalsResult<NutritionGoals>> save(
    NutritionGoalsDraft draft, {
    DateTime? expectedUpdatedAt,
  }) async => const NutritionGoalsFailure(NutritionGoalsFailureKind.unexpected);
}

class _FakeGoalsGateway implements NutritionGoalsGateway {
  @override
  String? authenticatedUserId;
  bool changeUserOnRead = false;
  bool changeUserOnInsert = false;
  bool returnForeignRow = false;
  NutritionGoalsGatewayFailure? failure;
  Object? rawFailure;
  NutritionGoalRow? row;
  int writes = 0;

  @override
  Future<NutritionGoalRow?> selectOwned(String userId) async {
    _throwIfFailed();
    if (changeUserOnRead) authenticatedUserId = _other;
    if (row?['user_id'] != userId && !returnForeignRow) return null;
    return row;
  }

  @override
  Future<NutritionGoalRow> insertOwned(
    String userId,
    NutritionGoalRow values,
  ) async {
    _throwIfFailed();
    row = {...values, 'user_id': userId};
    writes++;
    if (changeUserOnInsert) authenticatedUserId = _other;
    return row!;
  }

  @override
  Future<NutritionGoalRow?> updateOwned(
    String userId,
    NutritionGoalRow values, {
    required DateTime expectedUpdatedAt,
  }) async {
    _throwIfFailed();
    if (row?['user_id'] != userId ||
        DateTime.parse(row!['updated_at'] as String) != expectedUpdatedAt) {
      return null;
    }
    final now = DateTime.now().toUtc().add(Duration(milliseconds: writes + 1));
    row = {...row!, ...values, 'updated_at': now.toIso8601String()};
    writes++;
    return row;
  }

  void _throwIfFailed() {
    if (rawFailure case final error?) throw error;
    if (failure case final kind?) throw NutritionGoalsGatewayException(kind);
  }
}

class _FakeUiGoalsRepository implements NutritionGoalsRepository {
  _FakeUiGoalsRepository({this.current});

  NutritionGoals? current;
  NutritionGoalsFailureKind? loadFailure;
  Completer<NutritionGoalsResult<NutritionGoals?>>? pendingLoad;
  Completer<NutritionGoalsResult<NutritionGoals>>? pendingSave;
  NutritionGoalsResult<NutritionGoals>? saveResult;
  NutritionGoalsDraft? lastDraft;
  DateTime? lastExpectedUpdatedAt;
  int loadCalls = 0;
  int saveCalls = 0;

  @override
  String? get currentUserId => _owner;

  @override
  Future<NutritionGoalsResult<NutritionGoals?>> loadCurrent() async {
    loadCalls++;
    if (pendingLoad != null) return pendingLoad!.future;
    if (loadFailure case final kind?) return NutritionGoalsFailure(kind);
    return NutritionGoalsSuccess(current);
  }

  @override
  Future<NutritionGoalsResult<NutritionGoals>> save(
    NutritionGoalsDraft draft, {
    DateTime? expectedUpdatedAt,
  }) async {
    saveCalls++;
    lastDraft = draft;
    lastExpectedUpdatedAt = expectedUpdatedAt;
    final pending = pendingSave;
    pendingSave = null;
    if (pending != null) return pending.future;
    if (saveResult case final result?) return result;
    final saved = NutritionGoals(
      userId: _owner,
      dailyCaloriesKcal: draft.dailyCaloriesKcal,
      dailyProteinG: draft.dailyProteinG,
      dailyCarbohydratesG: draft.dailyCarbohydratesG,
      dailyFatG: draft.dailyFatG,
      createdAt: current?.createdAt ?? DateTime.utc(2026, 5, 1, 9),
      updatedAt: (expectedUpdatedAt ?? DateTime.utc(2026, 5, 1, 9)).add(
        const Duration(minutes: 1),
      ),
    );
    current = saved;
    return NutritionGoalsSuccess(saved);
  }
}
