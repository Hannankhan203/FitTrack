import 'dart:async';

import 'package:fittrack/core/constants/app_spacing.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/hydration/domain/hydration_goal.dart';
import 'package:fittrack/features/hydration/domain/hydration_repository.dart';
import 'package:fittrack/features/hydration/presentation/hydration_goal_form_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_hydration_repository.dart';

Widget _reducedMotionApp(
  Widget home, {
  ThemeData? theme,
  double textScale = 1.0,
}) => FitTrackMotionScope(
  config: const FitTrackMotionConfig(reducedMotion: true),
  child: MaterialApp(
    theme: theme ?? AppTheme.light,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(textScale)),
      child: child ?? const SizedBox.shrink(),
    ),
    home: home,
  ),
);

class _ControlledHydrationGoalRepository implements HydrationGoalRepository {
  _ControlledHydrationGoalRepository({
    this.loadGate,
    required this.delegate,
  });

  Completer<void>? loadGate;
  bool throwOnSave = false;
  final HydrationGoalRepository delegate;
  DateTime? lastExpectedUpdatedAt;
  int getCalls = 0;

  @override
  Future<HydrationResult<HydrationGoal?>> getCurrent() async {
    getCalls++;
    await loadGate?.future;
    return delegate.getCurrent();
  }

  @override
  Future<HydrationResult<HydrationGoal>> create(
    HydrationGoalDraft draft,
  ) async {
    if (throwOnSave) {
      throw StateError('create boom');
    }
    return delegate.create(draft);
  }

  @override
  Future<HydrationResult<HydrationGoal>> update(
    HydrationGoalDraft draft, {
    required DateTime expectedUpdatedAt,
  }) async {
    lastExpectedUpdatedAt = expectedUpdatedAt;
    if (throwOnSave) {
      throw StateError('update boom');
    }
    return delegate.update(draft, expectedUpdatedAt: expectedUpdatedAt);
  }
}

void main() {
  group('HydrationGoalFormPage', () {
    testWidgets('shows loading indicator while fetching the current goal', (
      tester,
    ) async {
      final gate = Completer<void>();
      final fake = FakeHydrationRepository()
        ..goal = HydrationGoal(
          userId: hydrationUiOwner,
          targetMl: 2250,
          createdAt: hydrationUiNow,
          updatedAt: hydrationUiNow,
        );
      final repo = _ControlledHydrationGoalRepository(
        loadGate: gate,
        delegate: fake.goalRepository,
      );

      await tester.pumpWidget(
        _reducedMotionApp(HydrationGoalFormPage(repository: repo)),
      );
      await tester.pump();

      expect(
        find.byKey(const Key('hydration_goal_form_loading')),
        findsOneWidget,
      );
      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('hydration_goal_field')))
            .enabled,
        isFalse,
      );
      expect(
        tester
            .widget<FilledButton>(
              find.descendant(
                of: find.byKey(const Key('save_hydration_goal')),
                matching: find.byType(FilledButton),
              ),
            )
            .onPressed,
        isNull,
      );

      gate.complete();
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('hydration_goal_form_loading')), findsNothing);
      expect(
        tester
            .widget<Text>(
              find.byKey(const Key('hydration_goal_current_value')),
            )
            .data,
        '2,250 ml',
      );
      expect(find.text('2,250 ml'), findsOneWidget);
      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('hydration_goal_field')))
            .controller
            ?.text,
        '2250',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'creates a new goal when unset and pops true with feedback',
      (tester) async {
        final fake = FakeHydrationRepository();
        bool? result;

        await tester.pumpWidget(
          _reducedMotionApp(
            Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () async {
                    result = await Navigator.of(context).push<bool>(
                      MaterialPageRoute<bool>(
                        builder: (_) => HydrationGoalFormPage(
                          repository: fake.goalRepository,
                        ),
                      ),
                    );
                  },
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        expect(find.text('Daily hydration goal'), findsOneWidget);
        expect(find.text('Not set'), findsOneWidget);
        expect(find.text('Set goal'), findsOneWidget);
        expect(
          tester
              .widget<TextFormField>(
                find.byKey(const Key('hydration_goal_field')),
              )
              .controller
              ?.text,
          isEmpty,
        );

        await tester.enterText(
          find.byKey(const Key('hydration_goal_field')),
          '2400',
        );
        await tester.tap(find.byKey(const Key('save_hydration_goal')));
        await tester.pumpAndSettle();

        expect(result, isTrue);
        expect(fake.goalCreateCalls, 1);
        expect(fake.goalUpdateCalls, 0);
        expect(fake.goal?.targetMl, 2400);
        expect(find.text('Daily hydration goal set.'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'updates existing goal with optimistic concurrency timestamp and pops true',
      (tester) async {
        final initialUpdatedAt = hydrationUiNow.add(const Duration(hours: 2));
        final fake = FakeHydrationRepository()
          ..goal = HydrationGoal(
            userId: hydrationUiOwner,
            targetMl: 2000,
            createdAt: hydrationUiNow,
            updatedAt: initialUpdatedAt,
          );
        final controlled = _ControlledHydrationGoalRepository(
          delegate: fake.goalRepository,
        );
        bool? result;

        await tester.pumpWidget(
          _reducedMotionApp(
            Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () async {
                    result = await Navigator.of(context).push<bool>(
                      MaterialPageRoute<bool>(
                        builder: (_) =>
                            HydrationGoalFormPage(repository: controlled),
                      ),
                    );
                  },
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        expect(find.text('2,000 ml'), findsOneWidget);
        expect(find.text('Save goal'), findsOneWidget);

        await tester.enterText(
          find.byKey(const Key('hydration_goal_field')),
          '2750',
        );
        await tester.tap(find.byKey(const Key('save_hydration_goal')));
        await tester.pumpAndSettle();

        expect(result, isTrue);
        expect(fake.goalCreateCalls, 0);
        expect(fake.goalUpdateCalls, 1);
        expect(controlled.lastExpectedUpdatedAt, initialUpdatedAt);
        expect(fake.goal?.targetMl, 2750);
        expect(find.text('Daily hydration goal updated.'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'validates empty, non-positive, decimal, non-numeric, overflow, and out-of-range inputs without writing',
      (tester) async {
        final fake = FakeHydrationRepository()
          ..goal = HydrationGoal(
            userId: hydrationUiOwner,
            targetMl: 2000,
            createdAt: hydrationUiNow,
            updatedAt: hydrationUiNow,
          );

        await tester.pumpWidget(
          _reducedMotionApp(
            HydrationGoalFormPage(repository: fake.goalRepository),
          ),
        );
        await tester.pumpAndSettle();

        const invalidInputs = [
          '',
          '   ',
          '0',
          '-100',
          '1500.5',
          'abc',
          '15001',
          '999999999999999999999999999',
        ];
        for (final raw in invalidInputs) {
          await tester.enterText(
            find.byKey(const Key('hydration_goal_field')),
            raw,
          );
          await tester.tap(find.byKey(const Key('save_hydration_goal')));
          await tester.pumpAndSettle();
          expect(
            find.text(
              'Enter a whole-number daily target from 1 to 15,000 ml.',
            ),
            findsOneWidget,
            reason: 'invalid="$raw"',
          );
        }

        expect(fake.goalCreateCalls, 0);
        expect(fake.goalUpdateCalls, 0);
        expect(fake.goal?.targetMl, 2000);

        // Domain boundaries 1 and 15000 pass validation.
        expect(validateHydrationGoalInput('1'), isNull);
        expect(validateHydrationGoalInput('15000'), isNull);
        expect(validateHydrationGoalInput('15001'), isNotNull);
        expect(validateHydrationGoalInput('0'), isNotNull);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('cancel pops false without persisting changes', (tester) async {
      final fake = FakeHydrationRepository()
        ..goal = HydrationGoal(
          userId: hydrationUiOwner,
          targetMl: 2000,
          createdAt: hydrationUiNow,
          updatedAt: hydrationUiNow,
        );
      bool? result;

      await tester.pumpWidget(
        _reducedMotionApp(
          Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  result = await Navigator.of(context).push<bool>(
                    MaterialPageRoute<bool>(
                      builder: (_) => HydrationGoalFormPage(
                        repository: fake.goalRepository,
                      ),
                    ),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('hydration_goal_field')),
        '3200',
      );
      await tester.tap(find.byKey(const Key('cancel_hydration_goal')));
      await tester.pumpAndSettle();

      expect(result, isFalse);
      expect(fake.goalCreateCalls, 0);
      expect(fake.goalUpdateCalls, 0);
      expect(fake.goal?.targetMl, 2000);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'blocks duplicate submissions and dismissal while saving',
      (tester) async {
        final gate = Completer<void>();
        final fake = FakeHydrationRepository()
          ..goalSaveGate = gate
          ..goal = HydrationGoal(
            userId: hydrationUiOwner,
            targetMl: 2000,
            createdAt: hydrationUiNow,
            updatedAt: hydrationUiNow,
          );
        bool? result;

        await tester.pumpWidget(
          _reducedMotionApp(
            Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () async {
                    result = await Navigator.of(context).push<bool>(
                      MaterialPageRoute<bool>(
                        builder: (_) => HydrationGoalFormPage(
                          repository: fake.goalRepository,
                        ),
                      ),
                    );
                  },
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('hydration_goal_field')),
          '2600',
        );
        await tester.tap(find.byKey(const Key('save_hydration_goal')));
        await tester.pump();

        expect(find.text('Saving…'), findsOneWidget);
        expect(
          tester
              .widget<TextFormField>(
                find.byKey(const Key('hydration_goal_field')),
              )
              .enabled,
          isFalse,
        );
        expect(
          tester
              .widget<OutlinedButton>(
                find.descendant(
                  of: find.byKey(const Key('cancel_hydration_goal')),
                  matching: find.byType(OutlinedButton),
                ),
              )
              .onPressed,
          isNull,
        );

        // Duplicate tap and back dismissal are ignored during save.
        await tester.tap(
          find.byKey(const Key('save_hydration_goal')),
          warnIfMissed: false,
        );
        expect(
          find.descendant(
            of: find.byType(HydrationGoalFormPage),
            matching: find.byWidgetPredicate(
              (widget) => widget is PopScope && !widget.canPop,
            ),
          ),
          findsOneWidget,
        );
        final navigator = tester.state<NavigatorState>(find.byType(Navigator));
        // With PopScope(canPop: false), maybePop() returns true because the
        // route handled and vetoed the pop request instead of bubbling it.
        final popHandled = await navigator.maybePop();
        await tester.pump();
        expect(popHandled, isTrue);
        expect(find.byType(HydrationGoalFormPage), findsOneWidget);
        expect(result, isNull);
        expect(fake.goalUpdateCalls, 1);

        gate.complete();
        await tester.pumpAndSettle();

        expect(find.byType(HydrationGoalFormPage), findsNothing);
        expect(result, isTrue);
        expect(fake.goal?.targetMl, 2600);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'preserves entered value and shows live-region error on save failures, allowing retry',
      (tester) async {
        final fake = FakeHydrationRepository()
          ..writeGoalFailure = HydrationFailureKind.unavailable
          ..goal = HydrationGoal(
            userId: hydrationUiOwner,
            targetMl: 2000,
            createdAt: hydrationUiNow,
            updatedAt: hydrationUiNow,
          );
        final controlled = _ControlledHydrationGoalRepository(
          delegate: fake.goalRepository,
        );

        await tester.pumpWidget(
          _reducedMotionApp(HydrationGoalFormPage(repository: controlled)),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('hydration_goal_field')),
          '3100',
        );
        await tester.tap(find.byKey(const Key('save_hydration_goal')));
        await tester.pumpAndSettle();

        final saveErrorFinder = find.byKey(
          const Key('hydration_goal_save_error'),
        );
        expect(saveErrorFinder, findsOneWidget);
        expect(
          find.ancestor(
            of: saveErrorFinder,
            matching: find.byWidgetPredicate(
              (w) => w is Semantics && w.properties.liveRegion == true,
            ),
          ),
          findsOneWidget,
        );
        expect(
          tester
              .widget<TextFormField>(
                find.byKey(const Key('hydration_goal_field')),
              )
              .controller
              ?.text,
          '3100',
        );
        expect(find.text('Daily hydration goal updated.'), findsNothing);

        // Thrown unexpected error also preserves input and shows error banner.
        fake.writeGoalFailure = null;
        controlled.throwOnSave = true;
        await tester.tap(find.byKey(const Key('save_hydration_goal')));
        await tester.pumpAndSettle();
        expect(saveErrorFinder, findsOneWidget);
        expect(
          tester
              .widget<TextFormField>(
                find.byKey(const Key('hydration_goal_field')),
              )
              .controller
              ?.text,
          '3100',
        );

        // Retry succeeds cleanly.
        controlled.throwOnSave = false;
        await tester.tap(find.byKey(const Key('save_hydration_goal')));
        await tester.pumpAndSettle();
        expect(fake.goal?.targetMl, 3100);
        expect(find.text('Daily hydration goal updated.'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'conflict save failure offers Reload goal action and preserves input until reloaded',
      (tester) async {
        final fake = FakeHydrationRepository()
          ..writeGoalFailure = HydrationFailureKind.conflict
          ..goal = HydrationGoal(
            userId: hydrationUiOwner,
            targetMl: 2000,
            createdAt: hydrationUiNow,
            updatedAt: hydrationUiNow,
          );

        await tester.pumpWidget(
          _reducedMotionApp(
            HydrationGoalFormPage(repository: fake.goalRepository),
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('hydration_goal_field')),
          '3300',
        );
        await tester.tap(find.byKey(const Key('save_hydration_goal')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('hydration_goal_save_error')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('reload_hydration_goal')), findsOneWidget);
        expect(
          tester
              .widget<TextFormField>(
                find.byKey(const Key('hydration_goal_field')),
              )
              .controller
              ?.text,
          '3300',
        );

        // Another device updated the saved target to 2800 ml.
        fake
          ..writeGoalFailure = null
          ..goal = HydrationGoal(
            userId: hydrationUiOwner,
            targetMl: 2800,
            createdAt: hydrationUiNow,
            updatedAt: hydrationUiNow.add(const Duration(minutes: 5)),
          );

        await tester.tap(find.byKey(const Key('reload_hydration_goal')));
        await tester.pumpAndSettle();

        expect(find.text('2,800 ml'), findsOneWidget);
        expect(
          tester
              .widget<TextFormField>(
                find.byKey(const Key('hydration_goal_field')),
              )
              .controller
              ?.text,
          '2800',
        );
        expect(find.byKey(const Key('hydration_goal_save_error')), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'initial load failure disables input and save, exposes live region, and retries',
      (tester) async {
        final fake = FakeHydrationRepository()
          ..readGoalFailure = HydrationFailureKind.unavailable
          ..goal = HydrationGoal(
            userId: hydrationUiOwner,
            targetMl: 2100,
            createdAt: hydrationUiNow,
            updatedAt: hydrationUiNow,
          );

        await tester.pumpWidget(
          _reducedMotionApp(
            HydrationGoalFormPage(repository: fake.goalRepository),
          ),
        );
        await tester.pumpAndSettle();

        final loadErrorFinder = find.byKey(
          const Key('hydration_goal_load_error'),
        );
        expect(loadErrorFinder, findsOneWidget);
        expect(
          find.ancestor(
            of: loadErrorFinder,
            matching: find.byWidgetPredicate(
              (w) => w is Semantics && w.properties.liveRegion == true,
            ),
          ),
          findsOneWidget,
        );
        expect(
          tester
              .widget<TextFormField>(
                find.byKey(const Key('hydration_goal_field')),
              )
              .enabled,
          isFalse,
        );
        expect(
          tester
              .widget<FilledButton>(
                find.descendant(
                  of: find.byKey(const Key('save_hydration_goal')),
                  matching: find.byType(FilledButton),
                ),
              )
              .onPressed,
          isNull,
        );

        fake.readGoalFailure = null;
        await tester.tap(find.byKey(const Key('retry_load_hydration_goal')));
        await tester.pumpAndSettle();

        expect(loadErrorFinder, findsNothing);
        expect(find.text('2,100 ml'), findsOneWidget);
        expect(
          tester
              .widget<TextFormField>(
                find.byKey(const Key('hydration_goal_field')),
              )
              .enabled,
          isTrue,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'renders cleanly at 320px width and 2.0x text scale across light and dark themes with 48px targets',
      (tester) async {
        addTearDown(() => tester.binding.setSurfaceSize(null));
        for (final theme in [AppTheme.light, AppTheme.dark]) {
          final fake = FakeHydrationRepository()
            ..goal = HydrationGoal(
              userId: hydrationUiOwner,
              targetMl: 2500,
              createdAt: hydrationUiNow,
              updatedAt: hydrationUiNow,
            );
          await tester.binding.setSurfaceSize(const Size(320, 740));
          await tester.pumpWidget(
            _reducedMotionApp(
              HydrationGoalFormPage(repository: fake.goalRepository),
              theme: theme,
              textScale: 2.0,
            ),
          );
          await tester.pumpAndSettle();

          final saveSize = tester.getSize(
            find.byKey(const Key('save_hydration_goal')),
          );
          final cancelSize = tester.getSize(
            find.byKey(const Key('cancel_hydration_goal')),
          );
          expect(saveSize.height, greaterThanOrEqualTo(AppSizes.minimumTapTarget));
          expect(
            cancelSize.height,
            greaterThanOrEqualTo(AppSizes.minimumTapTarget),
          );
          expect(
            tester.takeException(),
            isNull,
            reason: 'brightness=${theme.brightness}',
          );
        }
      },
    );
  });
}
