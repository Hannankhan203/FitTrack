import 'dart:async';

import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/home/domain/home_dashboard_repository.dart';
import 'package:fittrack/features/home/presentation/home_page.dart';
import 'package:fittrack/features/steps/data/automatic_step_sync_coordinator.dart';
import 'package:fittrack/features/steps/data/local_step_checkpoint_store.dart';
import 'package:fittrack/features/steps/data/local_step_tracking_preferences_store.dart';
import 'package:fittrack/features/steps/domain/daily_step_record.dart';
import 'package:fittrack/features/steps/domain/daily_steps_repository.dart';
import 'package:fittrack/features/steps/domain/step_sensor_source.dart';
import 'package:fittrack/features/steps/domain/step_tracking_models.dart';
import 'package:fittrack/features/steps/presentation/automatic_step_tracker_controller.dart';
import 'package:fittrack/features/steps/presentation/automatic_step_tracker_scope.dart';
import 'package:fittrack/features/steps/presentation/daily_steps_page.dart';
import 'package:fittrack/features/steps/presentation/daily_steps_record_form_page.dart';
import 'package:fittrack/features/steps/presentation/step_record_details_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_daily_steps_repository.dart';

const _owner = fakeStepsOwner;
const _otherOwner = '123e4567-e89b-42d3-a456-426614174088';

class _MemCheckpointKv implements StepCheckpointKeyValueStore {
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

class _MemPrefsKv implements StepTrackingPreferenceKeyValueStore {
  final Map<String, Object> values = <String, Object>{};
  @override
  Future<Object?> read(String key) async => values[key];
  @override
  Future<bool> writeBool(String key, bool value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    values.remove(key);
    return true;
  }
}

class _FakeSensorSource implements StepSensorSource {
  final StreamController<StepSensorReading> _stream =
      StreamController<StepSensorReading>.broadcast();

  StepSensorCapabilities capabilities = const StepSensorCapabilities(
    isSupported: true,
    hasStepCounter: true,
    hasStepDetector: false,
    preferredSensor: StepSensorKind.stepCounter,
  );
  StepPermissionState permission = StepPermissionState.granted;

  @override
  Future<StepSensorCapabilities> getCapabilities() async => capabilities;

  @override
  Future<StepPermissionState> checkPermission() async => permission;

  @override
  Future<StepPermissionState> requestPermission() async => permission;

  @override
  Future<bool> openAppSettings() async => true;

  @override
  Future<StepSensorStartResult> startListening() async =>
      StepSensorStartResult(
        started: capabilities.isSupported && permission.isAllowed,
        status: !capabilities.isSupported
            ? StepTrackingStatus.unsupported
            : permission.isAllowed
            ? StepTrackingStatus.listening
            : permission == StepPermissionState.permanentlyDenied
            ? StepTrackingStatus.permissionPermanentlyDenied
            : StepTrackingStatus.permissionRequired,
        activeSensor: capabilities.preferredSensor,
        permissionState: permission,
      );

  @override
  Future<void> stopListening() async {}

  @override
  Stream<StepSensorReading> get readings => _stream.stream;

  void emit(StepSensorReading reading) => _stream.add(reading);

  Future<void> close() => _stream.close();
}

Widget _wrap({
  required Widget child,
  required AutomaticStepTrackerController controller,
}) => FitTrackMotionScope(
  config: const FitTrackMotionConfig(reducedMotion: true),
  child: AutomaticStepTrackerScope(
    controller: controller,
    child: MaterialApp(
      theme: AppTheme.light,
      home: child,
    ),
  ),
);

DateTime _todayLocal() {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day);
}

void main() {
  late _FakeSensorSource sensor;
  late FakeDailyStepsRepository stepsRepo;
  late AutomaticStepSyncCoordinator sync;
  late AutomaticStepTrackerController tracker;
  late DateTime today;

  setUp(() {
    today = _todayLocal();
    sensor = _FakeSensorSource();
    stepsRepo = FakeDailyStepsRepository();
    sync = AutomaticStepSyncCoordinator(
      repository: stepsRepo,
      checkpointStore: LocalStepCheckpointStore(store: _MemCheckpointKv()),
      policy: const AutomaticStepSyncPolicy(
        stepThreshold: 25,
        debounceInterval: Duration(seconds: 30),
      ),
      clock: () => DateTime(today.year, today.month, today.day, 12, 0),
    );
    tracker = AutomaticStepTrackerController(
      sensorSource: sensor,
      preferencesStore: LocalStepTrackingPreferencesStore(store: _MemPrefsKv()),
      syncCoordinator: sync,
      clock: () => DateTime(today.year, today.month, today.day, 12, 0),
    );
  });

  tearDown(() async {
    tracker.dispose();
    await sensor.close();
  });

  testWidgets('DailyStepsPage displays automatic tracking card states and updates live without reload', (tester) async {
    await tracker.syncWithAuthSession(
      status: AuthSessionStatus.authenticated,
      userId: _owner,
      generation: 1,
    );

    await tester.pumpWidget(
      _wrap(
        controller: tracker,
        child: DailyStepsPage(
          repository: stepsRepo,
          trackingController: tracker,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('automatic_steps_card')), findsOneWidget);
    expect(find.text('Off'), findsOneWidget);
    expect(find.text('Enable automatic tracking'), findsOneWidget);

    await tester.tap(find.byKey(const Key('automatic_steps_toggle')));
    await tester.pumpAndSettle();
    expect(find.text('Active (foreground)'), findsOneWidget);

    final initialReads = stepsRepo.getForDateCalls;
    final t0 = DateTime(today.year, today.month, today.day, 12, 0);
    sensor.emit(
      StepSensorReading(
        sensorKind: StepSensorKind.stepCounter,
        rawValue: 1000,
        timestamp: t0,
        elapsedRealtimeMs: 1000,
      ),
    );
    sensor.emit(
      StepSensorReading(
        sensorKind: StepSensorKind.stepCounter,
        rawValue: 1015,
        timestamp: t0.add(const Duration(seconds: 10)),
        elapsedRealtimeMs: 11000,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('daily_steps_count')), findsOneWidget);
    expect(find.text('15'), findsOneWidget);
    expect(find.text('Automatic device tracking'), findsOneWidget);
    expect(stepsRepo.getForDateCalls, initialReads);
  });

  testWidgets('unsupported sensor and permanentlyDenied states preserve manual tracking', (tester) async {
    sensor.capabilities = const StepSensorCapabilities.unsupported();
    await tracker.syncWithAuthSession(
      status: AuthSessionStatus.authenticated,
      userId: _owner,
      generation: 1,
    );

    await tester.pumpWidget(
      _wrap(
        controller: tracker,
        child: DailyStepsPage(
          repository: stepsRepo,
          trackingController: tracker,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Sensor unavailable'), findsOneWidget);
    expect(find.byKey(const Key('record_daily_steps')), findsOneWidget);

    sensor.capabilities = const StepSensorCapabilities(
      isSupported: true,
      hasStepCounter: true,
      hasStepDetector: false,
      preferredSensor: StepSensorKind.stepCounter,
    );
    sensor.permission = StepPermissionState.permanentlyDenied;
    await tracker.refreshCapabilities();
    await tester.pumpAndSettle();

    expect(find.text('Permission denied'), findsOneWidget);
    expect(find.byKey(const Key('automatic_steps_open_settings')), findsOneWidget);
  });

  testWidgets('manual save notifies controller only on success and delete resets baseline', (tester) async {
    await tracker.syncWithAuthSession(
      status: AuthSessionStatus.authenticated,
      userId: _owner,
      generation: 1,
    );
    await tracker.enable();

    // Failed save must NOT mutate tracking snapshot.
    stepsRepo.saveRecordFailure = DailyStepsFailureKind.unavailable;
    await tester.pumpWidget(
      _wrap(
        controller: tracker,
        child: DailyStepsRecordFormPage(
          repository: stepsRepo,
          initialDate: today,
          trackingController: tracker,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('step_count_field')), '2500');
    await tester.tap(find.byKey(const Key('save_step_record')));
    await tester.pumpAndSettle();
    expect(tracker.snapshot.todaySteps, isNull);

    // Succeeding save re-anchors controller immediately.
    stepsRepo.saveRecordFailure = null;
    await tester.tap(find.byKey(const Key('save_step_record')));
    await tester.pumpAndSettle();
    expect(tracker.snapshot.todaySteps, 2500);
    expect(tracker.snapshot.isManualBaseline, isTrue);

    // Delete from details page resets today's automatic baseline.
    final savedRecord = stepsRepo.records.values.single;
    await tester.pumpWidget(
      _wrap(
        controller: tracker,
        child: StepRecordDetailsPage(
          repository: stepsRepo,
          record: savedRecord,
          trackingController: tracker,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Delete record'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();

    expect(tracker.snapshot.todaySteps, isNull);
    expect(stepsRepo.records, isEmpty);
  });

  testWidgets('HomePage overlays live device steps without reloading dashboard and enforces owner isolation', (tester) async {
    final homeRepo = HomeDashboardRepository(
      currentUserId: () => _owner,
      steps: stepsRepo,
    );
    addTearDown(homeRepo.dispose);

    await tracker.syncWithAuthSession(
      status: AuthSessionStatus.authenticated,
      userId: _owner,
      generation: 1,
    );
    await tracker.enable();

    await tester.pumpWidget(
      _wrap(
        controller: tracker,
        child: Scaffold(
          body: HomePage(
            dashboardRepository: homeRepo,
            trackingController: tracker,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final initialLoads = stepsRepo.getForDateCalls;
    final t0 = DateTime(today.year, today.month, today.day, 12, 0);
    sensor.emit(
      StepSensorReading(
        sensorKind: StepSensorKind.stepCounter,
        rawValue: 4000,
        timestamp: t0,
        elapsedRealtimeMs: 5000,
      ),
    );
    sensor.emit(
      StepSensorReading(
        sensorKind: StepSensorKind.stepCounter,
        rawValue: 4018,
        timestamp: t0.add(const Duration(seconds: 5)),
        elapsedRealtimeMs: 10000,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('18 steps'), findsOneWidget);
    expect(stepsRepo.getForDateCalls, initialLoads);

    // Switching tracker to a different owner must NOT leak Owner B steps into Owner A's Home dashboard.
    await tracker.syncWithAuthSession(
      status: AuthSessionStatus.authenticated,
      userId: _otherOwner,
      generation: 2,
    );
    await tracker.enable();
    sensor.emit(
      StepSensorReading(
        sensorKind: StepSensorKind.stepCounter,
        rawValue: 9000,
        timestamp: t0.add(const Duration(seconds: 20)),
        elapsedRealtimeMs: 25000,
      ),
    );
    sensor.emit(
      StepSensorReading(
        sensorKind: StepSensorKind.stepCounter,
        rawValue: 9999,
        timestamp: t0.add(const Duration(seconds: 25)),
        elapsedRealtimeMs: 30000,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('999 steps'), findsNothing);
  });

  testWidgets('HomePage does not let stale automatic snapshot overwrite newer manual record', (tester) async {
    final baseTime = DateTime.utc(today.year, today.month, today.day, 12, 0);
    final manualRecord = DailyStepRecord(
      id: '123e4567-e89b-42d3-a456-426614174050',
      ownerUserId: _owner,
      calendarDate: today,
      stepCount: 3200,
      source: StepRecordingSource.manual,
      createdAt: baseTime,
      updatedAt: baseTime.add(const Duration(minutes: 10)),
    );
    stepsRepo.records['${today.year.toString().padLeft(4, '0')}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}'] =
        manualRecord;

    final homeRepo = HomeDashboardRepository(
      currentUserId: () => _owner,
      steps: stepsRepo,
    );
    addTearDown(homeRepo.dispose);

    await tracker.syncWithAuthSession(
      status: AuthSessionStatus.authenticated,
      userId: _owner,
      generation: 1,
    );
    await tracker.enable();
    sensor.emit(
      StepSensorReading(
        sensorKind: StepSensorKind.stepCounter,
        rawValue: 5000,
        timestamp: DateTime(today.year, today.month, today.day, 12, 0),
        elapsedRealtimeMs: 1000,
      ),
    );
    sensor.emit(
      StepSensorReading(
        sensorKind: StepSensorKind.stepCounter,
        rawValue: 5020,
        timestamp: DateTime(today.year, today.month, today.day, 12, 0, 5),
        elapsedRealtimeMs: 6000,
      ),
    );
    await tester.pumpAndSettle();

    await tester.pumpWidget(
      _wrap(
        controller: tracker,
        child: Scaffold(
          body: HomePage(
            dashboardRepository: homeRepo,
            trackingController: tracker,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Newer manual record remains displayed verbatim.
    expect(find.text('3,200 steps'), findsOneWidget);
    expect(find.text('20 steps'), findsNothing);
  });
}
