import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/cardio/domain/cardio_activity.dart';
import 'package:fittrack/features/cardio/domain/cardio_activity_repository.dart';
import 'package:fittrack/features/cardio/presentation/cardio_activity_details_page.dart';
import 'package:fittrack/features/cardio/presentation/cardio_section_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_cardio_activity_repository.dart';

void main() {
  testWidgets('details display all fields and distinguish blank from zero', (
    tester,
  ) async {
    final activity = _activity(
      title: 'River walk',
      distance: 0,
      calories: 0,
      notes: 'Flat path',
    );
    final repository = FakeCardioActivityRepository(initial: [activity]);
    await _openDetails(tester, repository, activity.id);

    expect(find.text('River walk'), findsOneWidget);
    expect(find.text('Walking'), findsWidgets);
    expect(find.textContaining('Date and time'), findsOneWidget);
    final localDate = MaterialLocalizations.of(
      tester.element(find.text('Activity details')),
    ).formatMediumDate(activity.activityAt.toLocal());
    final localTime = MaterialLocalizations.of(
      tester.element(find.text('Activity details')),
    ).formatTimeOfDay(TimeOfDay.fromDateTime(activity.activityAt.toLocal()));
    expect(find.textContaining('$localDate · $localTime'), findsOneWidget);
    expect(find.text('30m 0s'), findsOneWidget);
    expect(find.text('0.0 km'), findsOneWidget);
    expect(find.text('0 kcal'), findsOneWidget);
    expect(find.text('Flat path'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('null optional values and title fallback render readably', (
    tester,
  ) async {
    final activity = _activity(
      title: null,
      distance: null,
      calories: null,
      notes: null,
    );
    await _openDetails(
      tester,
      FakeCardioActivityRepository(initial: [activity]),
      activity.id,
    );
    expect(find.text('Walking'), findsWidgets);
    expect(find.text('Not recorded'), findsNWidgets(2));
    expect(find.text('No notes'), findsOneWidget);
  });

  testWidgets('missing activity offers a safe route back to history', (
    tester,
  ) async {
    final foreign = _activity(ownerId: '223e4567-e89b-42d3-a456-426614174000');
    await _openDetails(
      tester,
      FakeCardioActivityRepository(initial: [foreign]),
      foreign.id,
    );
    expect(find.text('This cardio activity is unavailable'), findsOneWidget);
    await tester.tap(find.byKey(const Key('back_to_cardio_history')));
    await tester.pumpAndSettle();
    expect(find.text('History parent'), findsOneWidget);
  });

  testWidgets('editing from details refreshes details and history values', (
    tester,
  ) async {
    final activity = _activity(title: 'Earlier walk');
    final repository = FakeCardioActivityRepository(initial: [activity]);
    await tester.pumpWidget(
      _reducedMotionApp(
        MaterialApp(
          theme: AppTheme.light,
          home: CardioSectionPage(repository: repository),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key('cardio_history_item_${activity.id}')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('edit_cardio_detail')));
    await tester.pumpAndSettle();
    await _enter(tester, 'cardio_title', 'Updated older walk');
    await _visible(tester, 'save_cardio_activity');
    await tester.tap(find.byKey(const Key('save_cardio_activity')));
    await tester.pumpAndSettle();

    expect(repository.updateCalls, 1);
    expect(find.text('Cardio history'), findsOneWidget);
    expect(find.text('Updated older walk'), findsOneWidget);
    await tester.tap(find.byKey(Key('cardio_history_item_${activity.id}')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('cardio_details_title')), findsOneWidget);
    expect(find.text('Updated older walk'), findsOneWidget);
  });

  testWidgets('failed edit keeps the draft visible for retry', (tester) async {
    final activity = _activity(title: 'Keep me');
    final repository = FakeCardioActivityRepository(initial: [activity])
      ..updateFailure = CardioFailureKind.unavailable;
    await _openDetails(tester, repository, activity.id);
    await tester.tap(find.byKey(const Key('edit_cardio_detail')));
    await tester.pumpAndSettle();
    await _enter(tester, 'cardio_title', 'Attempted edit');
    await _visible(tester, 'save_cardio_activity');
    await tester.tap(find.byKey(const Key('save_cardio_activity')));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Cardio activities are temporarily unavailable. Please try again.',
      ),
      findsOneWidget,
    );
    expect(repository.activities.single.title, 'Keep me');
    repository.updateFailure = null;
    await tester.tap(find.byKey(const Key('save_cardio_activity')));
    await tester.pumpAndSettle();
    expect(repository.activities.single.title, 'Attempted edit');
  });

  testWidgets('confirmed delete returns to history with the record removed', (
    tester,
  ) async {
    final activity = _activity(title: 'Delete from history');
    final repository = FakeCardioActivityRepository(initial: [activity]);
    await tester.pumpWidget(
      _reducedMotionApp(
        MaterialApp(
          theme: AppTheme.light,
          home: CardioSectionPage(repository: repository),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key('cardio_history_item_${activity.id}')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('delete_cardio_detail')));
    await tester.pumpAndSettle();
    expect(repository.deleteCalls, 0);
    await tester.tap(find.byKey(const Key('confirm_delete_cardio_detail')));
    await tester.pumpAndSettle();
    expect(repository.deleteCalls, 1);
    expect(find.text('No cardio activities yet'), findsOneWidget);
    expect(repository.activities, isEmpty);
  });

  testWidgets('failed delete keeps the detail and offers another attempt', (
    tester,
  ) async {
    final activity = _activity(title: 'Keep after failure');
    final repository = FakeCardioActivityRepository(initial: [activity])
      ..deleteFailure = CardioFailureKind.unavailable;
    await _openDetails(tester, repository, activity.id);
    await tester.tap(find.byKey(const Key('delete_cardio_detail')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm_delete_cardio_detail')));
    await tester.pumpAndSettle();
    expect(repository.activities.single.title, 'Keep after failure');
    await tester.dragUntilVisible(
      find.byKey(const Key('cardio_details_error')),
      find.byKey(const Key('cardio_details_scroll')),
      const Offset(0, -300),
    );
    expect(find.byKey(const Key('cardio_details_error')), findsOneWidget);
    expect(find.byKey(const Key('delete_cardio_detail')), findsOneWidget);
  });

  testWidgets('details supports dark appearance and narrow scrolling', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final activity = _activity(notes: 'Long route details ' * 20);
    await tester.pumpWidget(
      _reducedMotionApp(
        MaterialApp(
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          themeMode: ThemeMode.dark,
          home: CardioActivityDetailsPage(
            repository: FakeCardioActivityRepository(initial: [activity]),
            activityId: activity.id,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('cardio_details_scroll')), findsOneWidget);
    expect(
      Theme.of(tester.element(find.text('Activity details'))).brightness,
      Brightness.dark,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('throwing get exits loading with a safe unavailable state', (
    tester,
  ) async {
    final activity = _activity();
    final repository = _ThrowingCardioDetailsRepository(initial: [activity])
      ..throwOnGet = true;
    await _openDetails(tester, repository, activity.id);

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('This cardio activity is unavailable'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('throwing delete resets busy state and shows recoverable error', (
    tester,
  ) async {
    final activity = _activity(title: 'Keep after thrown delete');
    final repository = _ThrowingCardioDetailsRepository(initial: [activity])
      ..throwOnDelete = true;
    await _openDetails(tester, repository, activity.id);
    await tester.tap(find.byKey(const Key('delete_cardio_detail')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm_delete_cardio_detail')));
    await tester.pumpAndSettle();

    expect(repository.activities.single.title, 'Keep after thrown delete');
    await tester.dragUntilVisible(
      find.byKey(const Key('cardio_details_error')),
      find.byKey(const Key('cardio_details_scroll')),
      const Offset(0, -300),
    );
    expect(find.byKey(const Key('cardio_details_error')), findsOneWidget);
    expect(find.byKey(const Key('delete_cardio_detail')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('failed reload after edit does not pop stale pre-edit activity', (
    tester,
  ) async {
    final activity = _activity(title: 'Before edit');
    final repository = _ThrowingCardioDetailsRepository(initial: [activity]);
    CardioActivityDetailsResult? poppedResult;
    await tester.pumpWidget(
      _reducedMotionApp(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  poppedResult = await Navigator.of(context)
                      .push<CardioActivityDetailsResult>(
                        MaterialPageRoute<CardioActivityDetailsResult>(
                          builder: (_) => CardioActivityDetailsPage(
                            repository: repository,
                            activityId: activity.id,
                          ),
                        ),
                      );
                },
                child: const Text('Open details'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open details'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('edit_cardio_detail')));
    await tester.pumpAndSettle();
    await _enter(tester, 'cardio_title', 'After edit');
    // Fail the details reload immediately after the form save succeeds.
    repository.failGetAfterUpdate = true;
    await _visible(tester, 'save_cardio_activity');
    await tester.tap(find.byKey(const Key('save_cardio_activity')));
    await tester.pumpAndSettle();

    expect(poppedResult, isNull);
    expect(find.text('Activity details'), findsOneWidget);
    await tester.dragUntilVisible(
      find.byKey(const Key('cardio_details_error')),
      find.byKey(const Key('cardio_details_scroll')),
      const Offset(0, -300),
    );
    expect(find.byKey(const Key('cardio_details_error')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

class _ThrowingCardioDetailsRepository extends FakeCardioActivityRepository {
  _ThrowingCardioDetailsRepository({super.initial});

  bool throwOnGet = false;
  bool throwOnDelete = false;
  bool failGetAfterUpdate = false;
  bool _updated = false;

  @override
  Future<CardioResult<CardioActivity?>> get(String id) async {
    if (throwOnGet) throw StateError('cardio get crashed');
    if (failGetAfterUpdate && _updated) {
      return const CardioFailure(CardioFailureKind.unavailable);
    }
    return super.get(id);
  }

  @override
  Future<CardioResult<CardioActivity>> update(
    String id,
    CardioActivityDraft draft,
  ) async {
    final result = await super.update(id, draft);
    if (result is CardioSuccess<CardioActivity>) {
      _updated = true;
    }
    return result;
  }

  @override
  Future<CardioResult<void>> delete(String id) async {
    if (throwOnDelete) throw StateError('cardio delete crashed');
    return super.delete(id);
  }
}

Widget _reducedMotionApp(Widget app) => FitTrackMotionScope(
  config: const FitTrackMotionConfig(reducedMotion: true),
  child: app,
);

Future<void> _openDetails(
  WidgetTester tester,
  FakeCardioActivityRepository repository,
  String id,
) async {
  await tester.pumpWidget(
    _reducedMotionApp(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          appBar: AppBar(title: const Text('History parent')),
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute<void>(
                  builder: (_) => CardioActivityDetailsPage(
                    repository: repository,
                    activityId: id,
                  ),
                ),
              ),
              child: const Text('Open details'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open details'));
  await tester.pumpAndSettle();
}

Future<void> _enter(WidgetTester tester, String key, String value) async {
  await _visible(tester, key);
  await tester.enterText(find.byKey(Key(key)), value);
}

Future<void> _visible(WidgetTester tester, String key) async {
  if (key == 'save_cardio_activity') {
    tester.testTextInput.hide();
    await tester.pumpAndSettle();
  }
  final target = find.byKey(Key(key));
  if (target.evaluate().isEmpty) {
    await tester.dragUntilVisible(
      target,
      find.byKey(const Key('cardio_activity_form_scroll')),
      const Offset(0, -360),
    );
  } else {
    await tester.ensureVisible(target);
  }
}

CardioActivity _activity({
  String? title = 'Evening walk',
  double? distance = 0,
  int? calories = 0,
  String? notes = 'Walk notes',
  String ownerId = cardioTestOwner,
}) => CardioActivity(
  id: '123e4567-e89b-42d3-a456-426614174100',
  ownerUserId: ownerId,
  activityType: CardioActivityType.walking,
  activityAt: DateTime.utc(2026, 12, 7, 10, 30),
  durationSeconds: 1800,
  distanceKm: distance,
  caloriesBurnedKcal: calories,
  title: title,
  notes: notes,
  createdAt: DateTime.utc(2026, 12, 7, 10, 30),
  updatedAt: DateTime.utc(2026, 12, 7, 10, 30),
);
