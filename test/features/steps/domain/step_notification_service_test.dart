import 'package:fittrack/features/steps/domain/step_notification_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('StepNotificationPermissionState', () {
    test('defines expected states, ids, and display eligibility', () {
      expect(StepNotificationPermissionState.granted.id, 'granted');
      expect(StepNotificationPermissionState.notRequired.id, 'not_required');
      expect(StepNotificationPermissionState.denied.id, 'denied');
      expect(
        StepNotificationPermissionState.permanentlyDenied.id,
        'permanently_denied',
      );
      expect(StepNotificationPermissionState.unavailable.id, 'unavailable');

      expect(StepNotificationPermissionState.granted.canDisplay, isTrue);
      expect(StepNotificationPermissionState.notRequired.canDisplay, isTrue);
      expect(StepNotificationPermissionState.denied.canDisplay, isFalse);
      expect(
        StepNotificationPermissionState.permanentlyDenied.canDisplay,
        isFalse,
      );
      expect(StepNotificationPermissionState.unavailable.canDisplay, isFalse);
    });

    test('fromId maps known ids and fails closed to unavailable', () {
      expect(
        StepNotificationPermissionState.fromId('granted'),
        StepNotificationPermissionState.granted,
      );
      expect(
        StepNotificationPermissionState.fromId('not_required'),
        StepNotificationPermissionState.notRequired,
      );
      expect(
        StepNotificationPermissionState.fromId('denied'),
        StepNotificationPermissionState.denied,
      );
      expect(
        StepNotificationPermissionState.fromId('permanently_denied'),
        StepNotificationPermissionState.permanentlyDenied,
      );
      expect(
        StepNotificationPermissionState.fromId('unavailable'),
        StepNotificationPermissionState.unavailable,
      );
      expect(
        StepNotificationPermissionState.fromId('unknown_state'),
        StepNotificationPermissionState.unavailable,
      );
      expect(
        StepNotificationPermissionState.fromId(null),
        StepNotificationPermissionState.unavailable,
      );
      expect(
        StepNotificationPermissionState.fromId(123),
        StepNotificationPermissionState.unavailable,
      );
    });
  });

  group('StepNotificationPermissionResult', () {
    test(
      'parses valid granted, notRequired, denied, and permanentlyDenied maps',
      () {
        final granted = StepNotificationPermissionResult.fromChannelMap(
          const <String, Object>{
            'status': 'granted',
            'notificationsEnabled': true,
            'runtimePermissionGranted': true,
            'canShowNotification': true,
          },
        );
        expect(granted.state, StepNotificationPermissionState.granted);
        expect(granted.notificationsEnabled, isTrue);
        expect(granted.runtimePermissionGranted, isTrue);
        expect(granted.canShowNotification, isTrue);

        final notRequired = StepNotificationPermissionResult.fromChannelMap(
          const <String, Object>{
            'status': 'not_required',
            'notificationsEnabled': true,
            'runtimePermissionGranted': true,
            'canShowNotification': true,
          },
        );
        expect(notRequired.state, StepNotificationPermissionState.notRequired);
        expect(notRequired.canShowNotification, isTrue);

        final denied = StepNotificationPermissionResult.fromChannelMap(
          const <String, Object>{
            'status': 'denied',
            'notificationsEnabled': true,
            'runtimePermissionGranted': false,
            'canShowNotification': false,
          },
        );
        expect(denied.state, StepNotificationPermissionState.denied);
        expect(denied.canShowNotification, isFalse);

        final permanentlyDenied =
            StepNotificationPermissionResult.fromChannelMap(
              const <String, Object>{
                'status': 'permanently_denied',
                'notificationsEnabled': true,
                'runtimePermissionGranted': false,
                'canShowNotification': false,
              },
            );
        expect(
          permanentlyDenied.state,
          StepNotificationPermissionState.permanentlyDenied,
        );
        expect(permanentlyDenied.canShowNotification, isFalse);
      },
    );

    test('downgrades contradictory granted responses and fails closed on malformed maps', () {
      final contradictoryGranted =
          StepNotificationPermissionResult.fromChannelMap(
            const <String, Object>{
              'status': 'granted',
              'notificationsEnabled': false,
              'runtimePermissionGranted': true,
              'canShowNotification': true,
            },
          );
      expect(
        contradictoryGranted.state,
        StepNotificationPermissionState.denied,
      );
      expect(contradictoryGranted.canShowNotification, isFalse);

      final contradictoryNotRequired =
          StepNotificationPermissionResult.fromChannelMap(
            const <String, Object>{
              'status': 'not_required',
              'notificationsEnabled': false,
              'runtimePermissionGranted': true,
              'canShowNotification': false,
            },
          );
      expect(
        contradictoryNotRequired.state,
        StepNotificationPermissionState.denied,
      );
      expect(contradictoryNotRequired.canShowNotification, isFalse);

      final malformed = StepNotificationPermissionResult.fromChannelMap(
        const <String, Object>{
          'status': 'granted',
          'notificationsEnabled': 'yes',
          'runtimePermissionGranted': true,
          'canShowNotification': true,
        },
      );
      expect(malformed, const StepNotificationPermissionResult.unavailable());
      expect(malformed.canShowNotification, isFalse);
    });
  });

  group('StepNotificationPayload', () {
    test('accepts valid payloads, preserves null stepCount, and serializes title/body only', () {
      final withSteps = StepNotificationPayload(
        title: '  FitTrack step tracking active  ',
        body: '  4,250 steps today  ',
        stepCount: 4250,
      );
      expect(withSteps.title, 'FitTrack step tracking active');
      expect(withSteps.body, '4,250 steps today');
      expect(withSteps.stepCount, 4250);
      expect(withSteps.toChannelMap(), const <String, String>{
        'title': 'FitTrack step tracking active',
        'body': '4,250 steps today',
      });

      final withoutSteps = StepNotificationPayload(
        title: StepNotificationPayload.defaultTitle,
        body: StepNotificationPayload.fallbackBody,
      );
      expect(withoutSteps.stepCount, isNull);
      expect(withoutSteps.toChannelMap(), const <String, String>{
        'title': StepNotificationPayload.defaultTitle,
        'body': StepNotificationPayload.fallbackBody,
      });
    });

    test('rejects blank title, blank body, and negative step counts', () {
      expect(
        () => StepNotificationPayload(title: '', body: '100 steps today'),
        throwsArgumentError,
      );
      expect(
        () => StepNotificationPayload(title: '   ', body: '100 steps today'),
        throwsArgumentError,
      );
      expect(
        () => StepNotificationPayload(
          title: StepNotificationPayload.defaultTitle,
          body: '',
        ),
        throwsArgumentError,
      );
      expect(
        () => StepNotificationPayload(
          title: StepNotificationPayload.defaultTitle,
          body: '  \n\t  ',
        ),
        throwsArgumentError,
      );
      expect(
        () => StepNotificationPayload(
          title: StepNotificationPayload.defaultTitle,
          body: '0 steps today',
          stepCount: -1,
        ),
        throwsArgumentError,
      );
    });
  });

  group('StepNotificationUpdateResult', () {
    test('parses valid response maps and fails closed on malformed maps', () {
      final shown = StepNotificationUpdateResult.fromChannelMap(
        const <String, Object>{
          'shown': true,
          'deduplicated': false,
          'notificationsEnabled': true,
          'permissionStatus': 'granted',
        },
      );
      expect(shown.shown, isTrue);
      expect(shown.deduplicated, isFalse);
      expect(shown.notificationsEnabled, isTrue);
      expect(shown.permissionState, StepNotificationPermissionState.granted);

      final malformed = StepNotificationUpdateResult.fromChannelMap(
        const <String, Object>{
          'shown': true,
          'deduplicated': 'no',
          'notificationsEnabled': true,
          'permissionStatus': 'granted',
        },
      );
      expect(malformed, const StepNotificationUpdateResult.unavailable());
      expect(malformed.shown, isFalse);
    });
  });

  group('StepNotificationDisplaySnapshot', () {
    test('computes progressPercent, remainingSteps, and flags for configured goals and goal reached', () {
      final partial = StepNotificationDisplaySnapshot.create(
        stepCount: 5420,
        distanceText: '3.90 km',
        caloriesText: '140 kcal',
        measurementUnit: 'METRIC',
        dailyGoal: 10000,
      );
      expect(partial.stepCount, 5420);
      expect(partial.distanceText, '3.90 km');
      expect(partial.caloriesText, '140 kcal');
      expect(partial.measurementUnit, 'metric');
      expect(partial.dailyGoal, 10000);
      expect(partial.progressPercent, 54);
      expect(partial.remainingSteps, 4580);
      expect(partial.goalReached, isFalse);
      expect(partial.noGoalState, isFalse);
      expect(partial.toChannelMap(), const <String, Object?>{
        'stepCount': 5420,
        'distanceText': '3.90 km',
        'caloriesText': '140 kcal',
        'measurementUnit': 'metric',
        'dailyGoal': 10000,
        'progressPercent': 54,
        'remainingSteps': 4580,
        'goalReached': false,
        'noGoalState': false,
      });

      final reached = StepNotificationDisplaySnapshot.create(
        stepCount: 12500,
        distanceText: ' 5.10 mi ',
        caloriesText: null,
        measurementUnit: ' Imperial ',
        dailyGoal: 10000,
      );
      expect(reached.distanceText, '5.10 mi');
      expect(reached.caloriesText, isNull);
      expect(reached.measurementUnit, 'imperial');
      expect(reached.progressPercent, 100);
      expect(reached.remainingSteps, 0);
      expect(reached.goalReached, isTrue);
      expect(reached.noGoalState, isFalse);
    });

    test('represents no-goal state, clamps invalid goals/steps, and never fabricates calories', () {
      final noGoal = StepNotificationDisplaySnapshot.create(
        stepCount: 3200,
        distanceText: '2.30 km',
        caloriesText: '   ',
        measurementUnit: 'unknown',
        dailyGoal: null,
      );
      expect(noGoal.dailyGoal, isNull);
      expect(noGoal.progressPercent, isNull);
      expect(noGoal.remainingSteps, isNull);
      expect(noGoal.goalReached, isFalse);
      expect(noGoal.noGoalState, isTrue);
      expect(noGoal.caloriesText, isNull);
      expect(noGoal.measurementUnit, 'metric');

      final invalidGoal = StepNotificationDisplaySnapshot.create(
        stepCount: -10,
        distanceText: '',
        caloriesText: null,
        dailyGoal: 0,
      );
      expect(invalidGoal.stepCount, isNull);
      expect(invalidGoal.distanceText, isNull);
      expect(invalidGoal.dailyGoal, isNull);
      expect(invalidGoal.noGoalState, isTrue);

      final tooHighGoal = StepNotificationDisplaySnapshot.create(
        stepCount: 500,
        distanceText: '0.35 km',
        caloriesText: null,
        dailyGoal: 100001,
      );
      expect(tooHighGoal.dailyGoal, isNull);
      expect(tooHighGoal.noGoalState, isTrue);

      final payload = StepNotificationPayload(
        title: StepNotificationPayload.defaultTitle,
        body: '3,200 steps · Est. 2.30 km',
        stepCount: 3200,
        displaySnapshot: noGoal,
      );
      expect(payload.toChannelMap(), <String, Object?>{
        'title': StepNotificationPayload.defaultTitle,
        'body': '3,200 steps · Est. 2.30 km',
        'displaySnapshot': noGoal.toChannelMap(),
      });
    });
  });
}
