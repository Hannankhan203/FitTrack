import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fittrack/core/motion/ambient_ticker_controller.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/weight/domain/weight_goal.dart';
import 'package:fittrack/features/weight/domain/weight_history_analytics.dart';
import 'package:fittrack/features/weight/domain/weight_record.dart';
import 'package:fittrack/features/weight/domain/weight_repository.dart';
import 'package:fittrack/features/weight/presentation/weight_history_page.dart';
import 'package:fittrack/features/weight/presentation/weight_management_page.dart';
import 'package:fittrack/shared/widgets/motion/fit_track_ambient_backdrop.dart';
import 'package:fittrack/shared/widgets/motion/fit_track_animated_gradient.dart';
import 'package:fittrack/shared/widgets/motion/fit_track_energy_pulse.dart';

const _owner = '123e4567-e89b-42d3-a456-426614174000';
final _now = DateTime.now();
final _today = DateTime.utc(_now.year, _now.month, _now.day);
final _audit = DateTime.utc(2026, 12, 1);

const _overviewHostKey = Key('weight_overview_motion_host');
const _overviewBackdropKey = Key('weight_overview_motion_backdrop');
const _historyHostKey = Key('weight_history_motion_host');
const _historyBackdropKey = Key('weight_history_motion_backdrop');

Future<void> _pumpSettleSafe(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump();
}

AmbientTickerController _controllerOf(WidgetTester tester, Key backdropKey) =>
    AmbientMotionScope.maybeControllerOf(
      tester.element(find.byKey(backdropKey)),
    )!;

WeightRecord _record(int index, double kg) => WeightRecord(
  id: '123e4567-e89b-42d3-a456-${(300000000000 + index).toString()}',
  ownerUserId: _owner,
  weightKg: kg,
  measuredOn: _today.subtract(Duration(days: index)),
  createdAt: _audit,
  updatedAt: _audit,
);

WeightGoal _goal(double kg) => WeightGoal(
  id: '123e4567-e89b-42d3-a456-300000000999',
  ownerUserId: _owner,
  targetWeightKg: kg,
  goalCreatedOn: _today.subtract(const Duration(days: 7)),
  createdAt: _audit,
  updatedAt: _audit,
);

class _FakeWeightRecordRepo implements WeightRecordRepository {
  _FakeWeightRecordRepo(this.values, {this.goal});
  final List<WeightRecord> values;
  WeightGoal? goal;
  late final _FakeWeightGoalRepo goalRepo = _FakeWeightGoalRepo(this);

  WeightRepositories get bundle =>
      WeightRepositories(records: this, goals: goalRepo);

  @override
  Future<WeightResult<WeightRecord>> create(WeightRecordDraft draft) async =>
      WeightSuccess(_record(values.length + 1, draft.weightKg));

  @override
  Future<WeightResult<void>> delete(
    String id, {
    required DateTime expectedUpdatedAt,
  }) async => const WeightSuccess(null);

  @override
  Future<WeightResult<WeightRecord?>> get(String id) async =>
      WeightSuccess(values.where((r) => r.id == id).firstOrNull);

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
  }) async => WeightSuccess(List.unmodifiable(values));

  @override
  Future<WeightResult<WeightRecord>> update(
    String id,
    WeightRecordDraft draft, {
    required DateTime expectedUpdatedAt,
  }) async => WeightSuccess(_record(0, draft.weightKg));
}

class _FakeWeightGoalRepo implements WeightGoalRepository {
  _FakeWeightGoalRepo(this.records);
  final _FakeWeightRecordRepo records;

  @override
  Future<WeightResult<WeightGoal>> create(WeightGoalDraft draft) async =>
      WeightSuccess(_goal(draft.targetWeightKg));

  @override
  Future<WeightResult<WeightGoal?>> getCurrent() async =>
      WeightSuccess(records.goal);

  @override
  Future<WeightResult<WeightGoal>> update(
    String id,
    WeightGoalDraft draft, {
    required DateTime expectedUpdatedAt,
  }) async => WeightSuccess(_goal(draft.targetWeightKg));
}

Widget _wrapApp(
  Widget home, {
  ThemeMode themeMode = ThemeMode.light,
  FitTrackMotionConfig? motionConfig,
  double textScale = 1.0,
}) {
  Widget wrapped = home;
  if (motionConfig != null) {
    wrapped = FitTrackMotionScope(config: motionConfig, child: wrapped);
  }
  return MaterialApp(
    theme: AppTheme.light,
    darkTheme: AppTheme.dark,
    themeMode: themeMode,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(textScale)),
      child: child ?? const SizedBox.shrink(),
    ),
    home: wrapped,
  );
}

void main() {
  testWidgets(
    'WeightManagementPage applies Style E only when target not met and shares Style A pulse when target reached',
    (tester) async {
      final pendingRepo = _FakeWeightRecordRepo(
        [_record(0, 74.0), _record(2, 75.0)],
        goal: _goal(70.0),
      );
      await tester.pumpWidget(
        _wrapApp(WeightManagementPage(repositories: pendingRepo.bundle)),
      );
      await _pumpSettleSafe(tester);

      expect(find.byType(AmbientMotionHost), findsOneWidget);
      expect(find.byKey(_overviewHostKey), findsOneWidget);
      final pendingBackdrop = tester.widget<FitTrackAmbientBackdrop>(
        find.byKey(_overviewBackdropKey),
      );
      expect(
        pendingBackdrop.primaryStyle,
        FitTrackAmbientStyle.animatedGradient,
      );
      expect(pendingBackdrop.secondaryStyle, isNull);
      expect(find.byType(FitTrackEnergyPulse), findsNothing);
      expect(find.text('74.00 kg'), findsWidgets);

      // Weight value and entry controls remain static outside the backdrop.
      expect(
        find.descendant(
          of: find.byKey(_overviewBackdropKey),
          matching: find.byKey(const Key('weight_latest_value')),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byKey(_overviewBackdropKey),
          matching: find.byKey(const Key('weight_log_measurement')),
        ),
        findsNothing,
      );

      // Pointer & semantic pass-through on decorative layers.
      expect(
        find.descendant(
          of: find.byKey(_overviewBackdropKey),
          matching: find.byType(IgnorePointer),
        ),
        findsWidgets,
      );
      expect(
        find.descendant(
          of: find.byKey(_overviewBackdropKey),
          matching: find.byType(ExcludeSemantics),
        ),
        findsWidgets,
      );

      // Achieved target adds Style A energy pulse sharing the single controller.
      final achievedRepo = _FakeWeightRecordRepo(
        [_record(0, 70.0), _record(2, 72.0)],
        goal: _goal(70.0),
      );
      await tester.pumpWidget(
        _wrapApp(
          WeightManagementPage(
            key: const ValueKey('achieved_weight'),
            repositories: achievedRepo.bundle,
          ),
        ),
      );
      await _pumpSettleSafe(tester);

      expect(find.byType(AmbientMotionHost), findsOneWidget);
      final achievedBackdrop = tester.widget<FitTrackAmbientBackdrop>(
        find.byKey(_overviewBackdropKey),
      );
      expect(
        achievedBackdrop.primaryStyle,
        FitTrackAmbientStyle.animatedGradient,
      );
      expect(achievedBackdrop.secondaryStyle, FitTrackAmbientStyle.energyPulse);
      expect(find.byType(FitTrackEnergyPulse), findsOneWidget);

      final controller = _controllerOf(tester, _overviewBackdropKey);
      final gradient = tester.widget<FitTrackAnimatedGradient>(
        find.byType(FitTrackAnimatedGradient),
      );
      final pulse = tester.widget<FitTrackEnergyPulse>(
        find.byType(FitTrackEnergyPulse),
      );
      expect(identical(gradient.progress, controller.progress), isTrue);
      expect(identical(pulse.progress, controller.progress), isTrue);
      expect(find.text('At your target'), findsOneWidget);
    },
  );

  testWidgets(
    'WeightHistoryPage uses Style E on Period summary header while keeping chart and range filters static and interactive',
    (tester) async {
      final repo = _FakeWeightRecordRepo(
        [_record(0, 73.5), _record(4, 75.0)],
        goal: _goal(70.0),
      );
      await tester.pumpWidget(
        _wrapApp(
          WeightHistoryPage(
            repositories: repo.bundle,
            initialRange: WeightHistoryRange.thirtyDays,
          ),
        ),
      );
      await _pumpSettleSafe(tester);

      expect(find.byType(AmbientMotionHost), findsOneWidget);
      expect(find.byKey(_historyHostKey), findsOneWidget);
      final backdrop = tester.widget<FitTrackAmbientBackdrop>(
        find.byKey(_historyBackdropKey),
      );
      expect(backdrop.primaryStyle, FitTrackAmbientStyle.animatedGradient);
      expect(backdrop.secondaryStyle, isNull);

      expect(
        find.descendant(
          of: find.byKey(const Key('weight_chart_plot')),
          matching: find.byType(AmbientMotionHost),
        ),
        findsNothing,
      );

      final ninetyDays = find.byKey(const Key('weight_history_range_ninetyDays'));
      await tester.ensureVisible(ninetyDays);
      await tester.tap(ninetyDays);
      await _pumpSettleSafe(tester);
      expect(find.textContaining('90 days'), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'reduced motion, visible gate, app lifecycle, opaque route, and disposal work on WeightManagementPage',
    (tester) async {
      final repo = _FakeWeightRecordRepo(
        [_record(0, 70.0), _record(2, 72.0)],
        goal: _goal(70.0),
      );

      // Reduced motion holds static progress.
      await tester.pumpWidget(
        _wrapApp(
          WeightManagementPage(repositories: repo.bundle),
          motionConfig: const FitTrackMotionConfig(reducedMotion: true),
        ),
      );
      await _pumpSettleSafe(tester);
      final reducedController = _controllerOf(tester, _overviewBackdropKey);
      expect(reducedController.isAnimating, isFalse);
      expect(
        reducedController.value,
        FitTrackMotion.reducedMotionStaticProgress,
      );

      // Normal motion lifecycle, visibility identity, route pause, and disposal.
      await tester.pumpWidget(
        _wrapApp(
          WeightManagementPage(
            key: const ValueKey('live_weight'),
            repositories: repo.bundle,
            visible: true,
          ),
        ),
      );
      await _pumpSettleSafe(tester);
      final controller = _controllerOf(tester, _overviewBackdropKey);
      expect(controller.isAnimating, isTrue);

      await tester.pumpWidget(
        _wrapApp(
          WeightManagementPage(
            key: const ValueKey('live_weight'),
            repositories: repo.bundle,
            visible: false,
          ),
        ),
      );
      await _pumpSettleSafe(tester);
      expect(
        identical(_controllerOf(tester, _overviewBackdropKey), controller),
        isTrue,
      );
      expect(controller.isAnimating, isFalse);

      await tester.pumpWidget(
        _wrapApp(
          WeightManagementPage(
            key: const ValueKey('live_weight'),
            repositories: repo.bundle,
            visible: true,
          ),
        ),
      );
      await _pumpSettleSafe(tester);
      expect(controller.isAnimating, isTrue);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await _pumpSettleSafe(tester);
      expect(controller.isAnimating, isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _pumpSettleSafe(tester);
      expect(controller.isAnimating, isTrue);

      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('Overlay')),
        ),
      );
      await _pumpSettleSafe(tester);
      expect(controller.isAnimating, isFalse);
      navigator.pop();
      await _pumpSettleSafe(tester);
      expect(controller.isAnimating, isTrue);

      await tester.pumpWidget(_wrapApp(const SizedBox.shrink()));
      await _pumpSettleSafe(tester);
      expect(controller.isDisposed, isTrue);
    },
  );

  testWidgets(
    'Weight screens render cleanly across light/dark themes and compact, Galaxy A55, and Chrome viewports',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repo = _FakeWeightRecordRepo(
        [_record(0, 72.5), _record(3, 74.0)],
        goal: _goal(70.0),
      );
      const viewports = [
        (size: Size(320, 640), scale: 2.0),
        (size: Size(412, 915), scale: 1.0),
        (size: Size(720, 1600), scale: 1.0),
      ];
      for (final mode in const [ThemeMode.light, ThemeMode.dark]) {
        for (final vp in viewports) {
          tester.view.devicePixelRatio = 1.0;
          tester.view.physicalSize = vp.size;
          await tester.pumpWidget(
            _wrapApp(
              WeightManagementPage(repositories: repo.bundle),
              themeMode: mode,
              textScale: vp.scale,
            ),
          );
          await _pumpSettleSafe(tester);
          expect(tester.takeException(), isNull);
          expect(find.byType(AmbientMotionHost), findsOneWidget);
        }
      }
    },
  );
}
