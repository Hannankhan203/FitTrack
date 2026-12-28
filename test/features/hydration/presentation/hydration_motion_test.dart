import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fittrack/core/motion/ambient_ticker_controller.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_colors.dart';
import 'package:fittrack/core/theme/app_semantic_colors.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/hydration/domain/hydration_entry.dart';
import 'package:fittrack/features/hydration/domain/hydration_goal.dart';
import 'package:fittrack/features/hydration/presentation/hydration_history_page.dart';
import 'package:fittrack/features/hydration/presentation/hydration_page.dart';
import 'package:fittrack/shared/widgets/app_card.dart';
import 'package:fittrack/core/motion/fit_track_ambient_backdrop.dart';
import 'package:fittrack/core/motion/fit_track_animated_gradient.dart';
import 'package:fittrack/core/motion/fit_track_energy_pulse.dart';
import 'package:fittrack/core/motion/fit_track_heart_rate_rings.dart';

import '../support/fake_hydration_repository.dart';

Future<void> _pumpSettleSafe(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump();
}

DateTime _today() {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day);
}

AmbientTickerController _controllerOf(WidgetTester tester, Key backdropKey) =>
    AmbientMotionScope.maybeControllerOf(
      tester.element(find.byKey(backdropKey)),
    )!;

Widget _wrapHydration(
  FakeHydrationRepository repo, {
  ThemeData? theme,
  FitTrackMotionConfig? motionConfig,
  double textScale = 1.0,
  bool visible = true,
  bool tickerEnabled = true,
}) {
  Widget page = TickerMode(
    enabled: tickerEnabled,
    child: HydrationPage(
      entryRepository: repo.entryRepository,
      goalRepository: repo.goalRepository,
      initialDate: _today(),
      visible: visible,
    ),
  );
  if (motionConfig != null) {
    page = FitTrackMotionScope(config: motionConfig, child: page);
  }
  return MaterialApp(
    theme: theme ?? AppTheme.light,
    builder: (context, inner) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(textScale)),
      child: inner!,
    ),
    home: page,
  );
}

String _entryUuid(int index) =>
    '123e4567-e89b-42d3-a456-${(400000000000 + index).toString()}';

HydrationEntry _entry({String? id, int index = 1, required int amountMl}) =>
    HydrationEntry(
      id: id ?? _entryUuid(index),
      userId: hydrationUiOwner,
      amountMl: amountMl,
      consumedDate: DateTime.utc(_today().year, _today().month, _today().day),
      consumedAt: hydrationUiNow,
      createdAt: hydrationUiNow,
      updatedAt: hydrationUiNow,
    );

HydrationGoal _goal({required int targetMl}) => HydrationGoal(
  userId: hydrationUiOwner,
  targetMl: targetMl,
  createdAt: hydrationUiNow,
  updatedAt: hydrationUiNow,
);

void main() {
  testWidgets(
    'HydrationPage summary uses water-inspired Style E + Style A ripples (no heart-rate rings) sharing one controller in light and dark themes',
    (tester) async {
      for (final theme in [AppTheme.light, AppTheme.dark]) {
        final entryId = _entryUuid(1);
        final repo = FakeHydrationRepository()
          ..goal = _goal(targetMl: 2000)
          ..records.add(_entry(id: entryId, amountMl: 750));

        await tester.pumpWidget(_wrapHydration(repo, theme: theme));
        await _pumpSettleSafe(tester);

        final backdropKey = const Key('hydration_summary_motion_backdrop');
        final backdrop = tester.widget<FitTrackAmbientBackdrop>(
          find.byKey(backdropKey),
        );
        expect(backdrop.primaryStyle, FitTrackAmbientStyle.animatedGradient);
        expect(backdrop.secondaryStyle, FitTrackAmbientStyle.energyPulse);
        expect(find.byType(FitTrackHeartRateRings), findsNothing);

        final controller = _controllerOf(tester, backdropKey);
        final gradient = tester.widget<FitTrackAnimatedGradient>(
          find.byType(FitTrackAnimatedGradient),
        );
        final ripple = tester.widget<FitTrackEnergyPulse>(
          find.byType(FitTrackEnergyPulse),
        );
        expect(identical(gradient.progress, controller.progress), isTrue);
        expect(identical(ripple.progress, controller.progress), isTrue);
        expect(controller.isAnimating, isTrue);

        // Existing water container color and intake readouts remain intact.
        final summaryCard = tester.widget<AppCard>(
          find.ancestor(
            of: find.byKey(const Key('hydration_total')),
            matching: find.byType(AppCard),
          ),
        );
        expect(
          summaryCard.color,
          AppColors.dataBlueContainerOf(theme.brightness),
        );
        expect(
          tester.widget<Text>(find.byKey(const Key('hydration_total'))).data,
          '750 ml',
        );
        expect(find.text('750 of 2000 ml goal'), findsOneWidget);
        expect(find.text('1250 ml remaining'), findsOneWidget);

        // Pointer and semantics pass-through.
        expect(
          find.descendant(
            of: find.byKey(backdropKey),
            matching: find.ancestor(
              of: find.byType(FitTrackEnergyPulse),
              matching: find.byType(IgnorePointer),
            ),
          ),
          findsWidgets,
        );
        expect(
          find.descendant(
            of: find.byKey(backdropKey),
            matching: find.ancestor(
              of: find.byType(FitTrackEnergyPulse),
              matching: find.byType(ExcludeSemantics),
            ),
          ),
          findsWidgets,
        );

        // Add-water form and entries remain static without ambient hosts.
        expect(
          find.descendant(
            of: find.byKey(Key('hydration_entry_$entryId')),
            matching: find.byType(AmbientMotionHost),
          ),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'goal-achieved hydration summary applies semantic success ripple accent while preserving accurate totals',
    (tester) async {
      final repo = FakeHydrationRepository()
        ..goal = _goal(targetMl: 2000)
        ..records.add(_entry(id: _entryUuid(1), amountMl: 2250));

      await tester.pumpWidget(_wrapHydration(repo, theme: AppTheme.light));
      await _pumpSettleSafe(tester);

      final backdrop = tester.widget<FitTrackAmbientBackdrop>(
        find.byKey(const Key('hydration_summary_motion_backdrop')),
      );
      expect(backdrop.accentColor, AppSemanticColors.light.success);
      expect(
        tester.widget<Text>(find.byKey(const Key('hydration_total'))).data,
        '2250 ml',
      );
      expect(find.byKey(const Key('hydration_goal_achieved')), findsOneWidget);
    },
  );

  testWidgets(
    'reduced motion keeps logging interactive and preserves accurate water intake totals',
    (tester) async {
      final repo = FakeHydrationRepository()
        ..goal = _goal(targetMl: 2000)
        ..records.add(_entry(id: _entryUuid(1), amountMl: 500));

      await tester.pumpWidget(
        _wrapHydration(
          repo,
          motionConfig: const FitTrackMotionConfig(reducedMotion: true),
        ),
      );
      await _pumpSettleSafe(tester);

      final backdropKey = const Key('hydration_summary_motion_backdrop');
      final controller = _controllerOf(tester, backdropKey);
      expect(controller.isAnimating, isFalse);
      expect(
        controller.progress.value,
        FitTrackMotion.reducedMotionStaticProgress,
      );

      // Select preset and log water through static controls.
      final preset250 = find.byKey(const Key('hydration_preset_250'));
      await tester.ensureVisible(preset250);
      await tester.pump();
      await tester.tap(preset250);
      await tester.pump();
      final addEntry = find.byKey(const Key('hydration_add_entry'));
      await tester.ensureVisible(addEntry);
      await tester.pump();
      await tester.tap(addEntry);
      await _pumpSettleSafe(tester);

      expect(
        tester.widget<Text>(find.byKey(const Key('hydration_total'))).data,
        '750 ml',
      );
      expect(find.text('1250 ml remaining'), findsOneWidget);
      expect(controller.isAnimating, isFalse);
    },
  );

  testWidgets(
    'pauses/resumes for visible gate, lifecycle changes, and opaque history route pushes, then disposes cleanly',
    (tester) async {
      final repo = FakeHydrationRepository()
        ..goal = _goal(targetMl: 2000)
        ..records.add(_entry(id: _entryUuid(1), amountMl: 600));

      await tester.pumpWidget(_wrapHydration(repo, visible: false));
      await _pumpSettleSafe(tester);
      final backdropKey = const Key('hydration_summary_motion_backdrop');
      final controller = _controllerOf(tester, backdropKey);
      expect(controller.isAnimating, isFalse);

      await tester.pumpWidget(_wrapHydration(repo, visible: true));
      await _pumpSettleSafe(tester);
      expect(identical(_controllerOf(tester, backdropKey), controller), isTrue);
      expect(controller.isAnimating, isTrue);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(controller.isAnimating, isFalse);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(controller.isAnimating, isTrue);

      // Pushing HydrationHistoryPage pauses the covered HydrationPage ticker via TickerMode.
      await tester.tap(find.byKey(const Key('hydration_open_history')));
      await _pumpSettleSafe(tester);
      expect(find.byType(HydrationHistoryPage), findsOneWidget);
      expect(controller.isAnimating, isFalse);
      expect(
        find.descendant(
          of: find.byType(HydrationHistoryPage),
          matching: find.byType(AmbientMotionHost),
        ),
        findsNothing,
      );

      // Clean disposal.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expect(controller.isDisposed, isTrue);
    },
  );

  testWidgets(
    'renders cleanly across 320px/2.0x text scale, 412px phone, and 720x1600 Chrome viewports',
    (tester) async {
      final viewports = <(Size, double)>[
        (const Size(320, 640), 2.0),
        (const Size(412, 915), 1.0),
        (const Size(720, 1600), 1.0),
      ];
      final repo = FakeHydrationRepository()
        ..goal = _goal(targetMl: 2000)
        ..records.add(_entry(id: _entryUuid(1), amountMl: 1200));

      for (final (size, scale) in viewports) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        for (final theme in [AppTheme.light, AppTheme.dark]) {
          await tester.pumpWidget(
            _wrapHydration(repo, theme: theme, textScale: scale),
          );
          await _pumpSettleSafe(tester);
          expect(tester.takeException(), isNull);
        }
      }
    },
  );

  testWidgets(
    'water progress bar and totals animate smoothly across updates, retarget mid-flight, and keep authoritative semantics',
    (tester) async {
      final repo = FakeHydrationRepository()
        ..goal = _goal(targetMl: 2000)
        ..records.add(_entry(id: _entryUuid(1), amountMl: 500));

      await tester.pumpWidget(_wrapHydration(repo));
      await _pumpSettleSafe(tester);
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byKey(const Key('hydration_summary_progress')),
            )
            .value,
        closeTo(0.25, 1e-6),
      );

      // First update: 500 -> 1000 ml (0.25 -> 0.50).
      repo.records.add(_entry(id: _entryUuid(2), amountMl: 500));
      await tester.tap(find.byKey(const Key('hydration_refresh')));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 110));
      final midValue = tester
          .widget<LinearProgressIndicator>(
            find.byKey(const Key('hydration_summary_progress')),
          )
          .value!;
      expect(midValue, greaterThan(0.25));
      expect(midValue, lessThan(0.5));
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byKey(const Key('hydration_summary_progress')),
            )
            .semanticsLabel,
        'Water goal progress: 1000 of 2000 ml, not met, 1000 ml remaining',
      );

      // Settle and verify final values.
      await _pumpSettleSafe(tester);
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byKey(const Key('hydration_summary_progress')),
            )
            .value,
        closeTo(0.5, 1e-6),
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('hydration_total'))).data,
        '1000 ml',
      );

      // Over-target updates keep status row mounted and animate over-target readout cleanly.
      repo.records.add(_entry(id: _entryUuid(3), amountMl: 1300));
      await tester.tap(find.byKey(const Key('hydration_refresh')));
      await _pumpSettleSafe(tester);
      final overTargetWrapBefore = find.byKey(
        const ValueKey('hydration_status_true'),
      );
      expect(overTargetWrapBefore, findsOneWidget);
      expect(
        tester
            .widget<Text>(find.byKey(const Key('hydration_goal_over_target')))
            .data,
        '300 ml over target',
      );

      repo.records.add(_entry(id: _entryUuid(4), amountMl: 250));
      await tester.tap(find.byKey(const Key('hydration_refresh')));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 110));
      expect(
        find.byKey(const ValueKey('hydration_status_true')),
        findsOneWidget,
      );
      await _pumpSettleSafe(tester);
      expect(
        tester
            .widget<Text>(find.byKey(const Key('hydration_goal_over_target')))
            .data,
        '550 ml over target',
      );
    },
  );

  testWidgets(
    'water progress snaps cleanly under TickerMode disabled and switches cleanly to empty day on date change',
    (tester) async {
      final repo = FakeHydrationRepository()
        ..goal = _goal(targetMl: 2000)
        ..records.add(_entry(id: _entryUuid(1), amountMl: 600));

      await tester.pumpWidget(_wrapHydration(repo, tickerEnabled: false));
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byKey(const Key('hydration_summary_progress')),
            )
            .value,
        closeTo(0.3, 1e-6),
      );

      repo.records.add(_entry(id: _entryUuid(2), amountMl: 600));
      await tester.tap(find.byKey(const Key('hydration_refresh')));
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byKey(const Key('hydration_summary_progress')),
            )
            .value,
        closeTo(0.6, 1e-6),
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('hydration_total'))).data,
        '1200 ml',
      );

      // Previous day has no entries; resets cleanly to 0 without animating from today's 1200 ml.
      await tester.tap(find.byKey(const Key('hydration_previous_day')));
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(
        tester.widget<Text>(find.byKey(const Key('hydration_total'))).data,
        '0 ml',
      );
      expect(
        find.byKey(const Key('hydration_goal_no_entries')),
        findsOneWidget,
      );
    },
  );
}
