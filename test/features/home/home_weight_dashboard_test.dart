import 'dart:async';

import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/home/domain/home_dashboard_repository.dart';
import 'package:fittrack/features/home/presentation/home_page.dart';
import 'package:fittrack/features/weight/domain/weight_goal.dart';
import 'package:fittrack/features/weight/domain/weight_record.dart';
import 'package:fittrack/features/weight/domain/weight_repository.dart';
import 'package:fittrack/features/weight/presentation/weight_management_page.dart';
import 'package:fittrack/features/weight/presentation/weight_repository_scope.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _ownerA = '123e4567-e89b-42d3-a456-426614174000';
const _ownerB = '123e4567-e89b-42d3-a456-426614174001';
final _now = DateTime.utc(2026, 12, 9);

WeightRecord _record(double kg, {String owner = _ownerA}) => WeightRecord(
  id: '123e4567-e89b-42d3-a456-426614174100',
  ownerUserId: owner,
  weightKg: kg,
  measuredOn: DateTime.utc(_now.year, _now.month, _now.day),
  createdAt: _now,
  updatedAt: _now,
);

WeightGoal _goal(double kg, {String owner = _ownerA}) => WeightGoal(
  id: '123e4567-e89b-42d3-a456-426614174200',
  ownerUserId: owner,
  targetWeightKg: kg,
  goalCreatedOn: DateTime.utc(_now.year, _now.month, _now.day),
  createdAt: _now,
  updatedAt: _now,
);

void main() {
  group('Home weight dashboard', () {
    testWidgets('shows actual latest weight, date, goal and difference', (
      tester,
    ) async {
      final records = _Records(latest: _record(78.25));
      final goals = _Goals(_goal(75));
      await _pumpHome(tester, _repositories(records, goals));

      expect(find.textContaining('78.25 kg'), findsWidgets);
      expect(find.text('75.00 kg'), findsOneWidget);
      expect(find.text('3.25 kg above target'), findsOneWidget);
      expect(find.byKey(const Key('home_log_weight')), findsOneWidget);
      expect(
        find.byKey(const Key('home_open_weight_management')),
        findsOneWidget,
      );
    });

    testWidgets('shows empty latest state and unset goal distinctly', (
      tester,
    ) async {
      await _pumpHome(tester, _repositories(_Records(), _Goals(null)));
      expect(find.text('No measurement recorded'), findsOneWidget);
      expect(find.text('Not set'), findsOneWidget);
    });

    testWidgets('keeps latest and goal failures separate from empty values', (
      tester,
    ) async {
      await _pumpHome(
        tester,
        _repositories(_Records(failLatest: true), _Goals(null, failRead: true)),
      );
      expect(find.text('Latest weight'), findsOneWidget);
      expect(find.textContaining('unavailable'), findsWidgets);
      expect(find.text('No measurement recorded'), findsNothing);
    });

    testWidgets('missing dashboard source offers a retry state', (
      tester,
    ) async {
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            darkTheme: AppTheme.dark,
            home: const HomePage(),
          ),
        ),
      );
      await _pumpSettleSafe(tester);
      expect(find.byKey(const Key('home_dashboard_retry')), findsOneWidget);
    });

    testWidgets('refreshes after opening Weight Management and returning', (
      tester,
    ) async {
      final records = _Records(latest: _record(81));
      await _pumpHome(tester, _repositories(records, _Goals(null)));
      expect(find.bySemanticsLabel('Latest weight: 81.00 kg'), findsOneWidget);
      await tester.ensureVisible(
        find.byKey(const Key('home_open_weight_management')),
      );
      await _pumpSettleSafe(tester);
      await tester.tap(find.byKey(const Key('home_open_weight_management')));
      await _pumpSettleSafe(tester);
      expect(find.byType(WeightManagementPage), findsOneWidget);
      records.latest = _record(79.5);
      Navigator.of(tester.element(find.byType(WeightManagementPage))).pop();
      await _pumpSettleSafe(tester);
      expect(find.bySemanticsLabel('Latest weight: 79.50 kg'), findsOneWidget);
      expect(records.latestCalls, 2);
    });

    testWidgets('refresh version reloads after the Home tab becomes active', (
      tester,
    ) async {
      final records = _Records(latest: _record(81));
      final repos = _repositories(records, _Goals(null));
      await _pumpHome(tester, repos);
      records.latest = _record(80);
      await _pumpHome(tester, repos, refreshVersion: 1);
      expect(find.bySemanticsLabel('Latest weight: 80.00 kg'), findsOneWidget);
      expect(records.latestCalls, 2);
    });

    testWidgets('log shortcut saves and refreshes the Home summary', (
      tester,
    ) async {
      final records = _Records();
      await _pumpHome(tester, _repositories(records, _Goals(null)));
      await tester.ensureVisible(find.byKey(const Key('home_log_weight')));
      await _pumpSettleSafe(tester);
      await tester.tap(find.byKey(const Key('home_log_weight')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('weight_record_value')),
        '72.50',
      );
      await tester.tap(find.byKey(const Key('weight_record_save')));
      await _pumpSettleSafe(tester);
      expect(records.createCalls, 1);
      expect(find.bySemanticsLabel('Latest weight: 72.50 kg'), findsOneWidget);
    });

    testWidgets('refreshes the summary after a goal is created in management', (
      tester,
    ) async {
      final records = _Records(latest: _record(82));
      final goals = _Goals(null);
      await _pumpHome(tester, _repositories(records, goals));
      await tester.ensureVisible(
        find.byKey(const Key('home_open_weight_management')),
      );
      await _pumpSettleSafe(tester);
      await tester.tap(find.byKey(const Key('home_open_weight_management')));
      await _pumpSettleSafe(tester);
      expect(find.byType(WeightManagementPage), findsOneWidget);
      goals.value = _goal(80);
      await tester.pageBack();
      await _pumpSettleSafe(tester);
      expect(find.text('80.00 kg'), findsWidgets);
      expect(find.text('2.00 kg above target'), findsOneWidget);
      expect(goals.readCalls, greaterThanOrEqualTo(2));
    });

    testWidgets('weight summary supports dark theme and a narrow viewport', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            themeMode: ThemeMode.dark,
            theme: AppTheme.light,
            darkTheme: AppTheme.dark,
            home: Builder(
              builder: (context) {
                final repositories = _repositories(
                  _Records(latest: _record(75)),
                  _Goals(_goal(75)),
                );
                return WeightRepositoryScope(
                  repositories: repositories,
                  child: HomePage(
                    dashboardRepository: _dashboard(repositories),
                  ),
                );
              },
            ),
          ),
        ),
      );
      await _pumpSettleSafe(tester);
      expect(find.text('At your target'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('stale response from another account is cleared', (
      tester,
    ) async {
      final records = _Records();
      final pending = Completer<WeightResult<WeightRecord?>>();
      records.pendingLatest = pending;
      final repos = _repositories(records, _Goals(null));
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            darkTheme: AppTheme.dark,
            home: WeightRepositoryScope(
              repositories: repos,
              child: HomePage(dashboardRepository: _dashboard(repos)),
            ),
          ),
        ),
      );
      await tester.pump();
      records.owner = _ownerB;
      pending.complete(WeightSuccess(_record(77, owner: _ownerA)));
      await _pumpSettleSafe(tester);
      expect(find.text('77.00 kg'), findsNothing);
    });
  });
}

Widget _reducedMotionApp(Widget app) => FitTrackMotionScope(
  config: const FitTrackMotionConfig(reducedMotion: true),
  child: app,
);

Future<void> _pumpHome(
  WidgetTester tester,
  WeightRepositories repositories, {
  int refreshVersion = 0,
}) async {
  await tester.pumpWidget(
    _reducedMotionApp(
      MaterialApp(
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        home: WeightRepositoryScope(
          repositories: repositories,
          child: HomePage(
            refreshVersion: refreshVersion,
            dashboardRepository: _dashboard(repositories),
          ),
        ),
      ),
    ),
  );
  await _pumpSettleSafe(tester);
}

Future<void> _pumpSettleSafe(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump();
}

HomeDashboardRepository _dashboard(WeightRepositories repositories) =>
    HomeDashboardRepository(
      currentUserId: () => repositories.currentUserId,
      weight: repositories,
    );

WeightRepositories _repositories(_Records records, _Goals goals) =>
    WeightRepositories(
      records: records,
      goals: goals,
      authenticatedUserId: () => records.owner,
    );

class _Records implements WeightRecordRepository {
  _Records({this.latest, this.failLatest = false});

  String? owner = _ownerA;
  WeightRecord? latest;
  bool failLatest;
  Completer<WeightResult<WeightRecord?>>? pendingLatest;
  int latestCalls = 0;
  int createCalls = 0;

  @override
  Future<WeightResult<WeightRecord?>> getLatest() {
    latestCalls++;
    final pending = pendingLatest;
    if (pending != null) return pending.future;
    return Future.value(
      failLatest
          ? const WeightFailure(WeightFailureKind.unavailable)
          : WeightSuccess(latest),
    );
  }

  @override
  Future<WeightResult<WeightRecord>> create(WeightRecordDraft draft) async {
    createCalls++;
    latest = WeightRecord(
      id: '123e4567-e89b-42d3-a456-426614174100',
      ownerUserId: owner!,
      weightKg: draft.weightKg,
      measuredOn: draft.measuredOn,
      createdAt: _now,
      updatedAt: _now,
    );
    return WeightSuccess(latest!);
  }

  @override
  Future<WeightResult<WeightRecord?>> get(String id) async =>
      WeightSuccess(latest?.id == id ? latest : null);

  @override
  Future<WeightResult<List<WeightRecord>>> listHistory({
    DateTime? from,
    DateTime? through,
    DateTime? beforeDate,
    String? beforeId,
    int limit = 30,
  }) async => WeightSuccess(latest == null ? const [] : [latest!]);

  @override
  Future<WeightResult<WeightRecord>> update(
    String id,
    WeightRecordDraft draft, {
    required DateTime expectedUpdatedAt,
  }) async => throw UnimplementedError();

  @override
  Future<WeightResult<void>> delete(
    String id, {
    required DateTime expectedUpdatedAt,
  }) async => throw UnimplementedError();
}

class _Goals implements WeightGoalRepository {
  _Goals(this.value, {this.failRead = false});

  WeightGoal? value;
  final bool failRead;
  int readCalls = 0;

  @override
  Future<WeightResult<WeightGoal?>> getCurrent() async {
    readCalls++;
    return failRead
        ? const WeightFailure(WeightFailureKind.unavailable)
        : WeightSuccess(value);
  }

  @override
  Future<WeightResult<WeightGoal>> create(WeightGoalDraft draft) async {
    value = WeightGoal(
      id: '123e4567-e89b-42d3-a456-426614174200',
      ownerUserId: _ownerA,
      targetWeightKg: draft.targetWeightKg,
      goalCreatedOn: draft.goalCreatedOn,
      createdAt: _now,
      updatedAt: _now,
    );
    return WeightSuccess(value!);
  }

  @override
  Future<WeightResult<WeightGoal>> update(
    String id,
    WeightGoalDraft draft, {
    required DateTime expectedUpdatedAt,
  }) async => throw UnimplementedError();
}
