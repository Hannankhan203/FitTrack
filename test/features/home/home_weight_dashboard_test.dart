import 'dart:async';

import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/home/domain/home_dashboard_repository.dart';
import 'package:fittrack/features/home/presentation/home_page.dart';
import 'package:fittrack/features/profile/domain/fitness_profile.dart';
import 'package:fittrack/features/profile/domain/profile_data_result.dart';
import 'package:fittrack/features/profile/domain/profile_values.dart';
import 'package:fittrack/features/profile/presentation/profile_repository_scope.dart';
import 'package:fittrack/features/weight/domain/weight_goal.dart';
import 'package:fittrack/features/weight/domain/weight_record.dart';
import 'package:fittrack/features/weight/domain/weight_repository.dart';
import 'package:fittrack/features/weight/presentation/weight_management_page.dart';
import 'package:fittrack/features/weight/presentation/weight_repository_scope.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../fakes/fake_profile_repositories.dart';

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
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('Home weight dashboard', () {
    testWidgets(
      'shows actual latest weight in Daily overview without Quick actions or redundant Weight management card',
      (tester) async {
        final records = _Records(latest: _record(78.25));
        final goals = _Goals(_goal(75));
        await _pumpHome(tester, _repositories(records, goals));

        expect(
          find.descendant(
            of: find.byKey(const Key('home_overview_weight')),
            matching: find.text('78.25 kg'),
          ),
          findsOneWidget,
        );
        expect(find.byKey(const Key('home_log_weight')), findsNothing);
        expect(find.text('Quick actions'), findsNothing);
        expect(
          find.byKey(const Key('home_open_weight_management')),
          findsNothing,
        );
        expect(find.text('Weight management'), findsNothing);
      },
    );

    testWidgets(
      'shows empty latest state in Daily overview without Log Weight shortcut',
      (tester) async {
        await _pumpHome(tester, _repositories(_Records(), _Goals(null)));
        expect(
          find.descendant(
            of: find.byKey(const Key('home_overview_weight')),
            matching: find.text('Not recorded'),
          ),
          findsOneWidget,
        );
        expect(find.byKey(const Key('home_log_weight')), findsNothing);
        expect(find.text('Weight management'), findsNothing);
      },
    );

    testWidgets('keeps latest weight failure separate from empty values', (
      tester,
    ) async {
      await _pumpHome(
        tester,
        _repositories(_Records(failLatest: true), _Goals(null, failRead: true)),
      );
      expect(find.text('Latest weight'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('home_overview_weight')),
          matching: find.text('Temporarily unavailable'),
        ),
        findsOneWidget,
      );
      expect(find.text('Not recorded'), findsNothing);
      expect(find.byKey(const Key('home_log_weight')), findsNothing);
      expect(find.text('Weight management'), findsNothing);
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
      await tester.ensureVisible(find.byKey(const Key('home_overview_weight')));
      await _pumpSettleSafe(tester);
      await tester.tap(find.byKey(const Key('home_overview_weight')));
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

    testWidgets('refreshes the summary after a goal is created in management', (
      tester,
    ) async {
      final records = _Records(latest: _record(82));
      final goals = _Goals(null);
      await _pumpHome(tester, _repositories(records, goals));
      await tester.ensureVisible(find.byKey(const Key('home_overview_weight')));
      await _pumpSettleSafe(tester);
      await tester.tap(find.byKey(const Key('home_overview_weight')));
      await _pumpSettleSafe(tester);
      expect(find.byType(WeightManagementPage), findsOneWidget);
      goals.value = _goal(80);
      await tester.pageBack();
      await _pumpSettleSafe(tester);
      expect(find.bySemanticsLabel('Latest weight: 82.00 kg'), findsOneWidget);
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
      expect(find.bySemanticsLabel('Latest weight: 75.00 kg'), findsOneWidget);
      expect(find.byKey(const Key('home_log_weight')), findsNothing);
      expect(find.text('Weight management'), findsNothing);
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

    testWidgets(
      'tapping Daily overview Latest weight opens Weight Management and refreshes on return',
      (tester) async {
        final records = _Records(latest: _record(81));
        await _pumpHome(tester, _repositories(records, _Goals(null)));

        await tester.tap(find.byKey(const Key('home_overview_weight')));
        await _pumpSettleSafe(tester);
        expect(find.byType(WeightManagementPage), findsOneWidget);

        records.latest = _record(79.5);
        Navigator.of(tester.element(find.byType(WeightManagementPage))).pop();
        await _pumpSettleSafe(tester);

        expect(
          find.bySemanticsLabel('Latest weight: 79.50 kg'),
          findsOneWidget,
        );
        expect(records.latestCalls, 2);
      },
    );

    testWidgets('displays preferred pound weight unit in Daily overview', (
      tester,
    ) async {
      final records = _Records(latest: _record(78.25));
      final repositories = _repositories(records, _Goals(null));
      final profiles = FakeProfileRepositories(
        existingFitnessProfile: FitnessProfile(
          userId: _ownerA,
          preferredWeightUnit: WeightUnit.lb,
        ),
      )..fitness.ownerUserId = _ownerA;

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            darkTheme: AppTheme.dark,
            home: ProfileRepositoryScope(
              repositories: profiles.bundle,
              child: WeightRepositoryScope(
                repositories: repositories,
                child: HomePage(dashboardRepository: _dashboard(repositories)),
              ),
            ),
          ),
        ),
      );
      await _pumpSettleSafe(tester);

      expect(find.bySemanticsLabel('Latest weight: 172.51 lb'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('home_overview_weight')),
          matching: find.text('172.51 lb'),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const Key('home_log_weight')), findsNothing);
    });

    testWidgets(
      'falls back safely to kg when profile weight unit settings are unavailable',
      (tester) async {
        final records = _Records(latest: _record(78.25));
        final repositories = _repositories(records, _Goals(null));
        final profiles = FakeProfileRepositories()
          ..fitness.ownerUserId = _ownerA
          ..fitness.loadOverride = const ProfileDataFailure(
            ProfileFailureKind.unavailable,
          );

        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              theme: AppTheme.light,
              darkTheme: AppTheme.dark,
              home: ProfileRepositoryScope(
                repositories: profiles.bundle,
                child: WeightRepositoryScope(
                  repositories: repositories,
                  child: HomePage(
                    dashboardRepository: _dashboard(repositories),
                  ),
                ),
              ),
            ),
          ),
        );
        await _pumpSettleSafe(tester);

        expect(
          find.bySemanticsLabel('Latest weight: 78.25 kg'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'prevents accidental double push when Daily overview Weight tile is tapped rapidly',
      (tester) async {
        final records = _Records(latest: _record(80));
        final repositories = _repositories(records, _Goals(null));
        var pushedRoutes = 0;
        final observer = _CountingNavigatorObserver(
          onPush: () => pushedRoutes++,
        );

        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              theme: AppTheme.light,
              navigatorObservers: [observer],
              home: WeightRepositoryScope(
                repositories: repositories,
                child: HomePage(dashboardRepository: _dashboard(repositories)),
              ),
            ),
          ),
        );
        await _pumpSettleSafe(tester);
        pushedRoutes = 0;

        final weightTile = find.byKey(const Key('home_overview_weight'));
        await tester.ensureVisible(weightTile);
        await _pumpSettleSafe(tester);
        await tester.tap(weightTile);
        await tester.tap(weightTile, warnIfMissed: false);
        await _pumpSettleSafe(tester);

        expect(pushedRoutes, 1);
        expect(find.byType(WeightManagementPage), findsOneWidget);
      },
    );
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

final class _CountingNavigatorObserver extends NavigatorObserver {
  _CountingNavigatorObserver({required this.onPush});

  final VoidCallback onPush;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPush(route, previousRoute);
    onPush();
  }
}
