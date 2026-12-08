import 'package:fittrack/features/steps/domain/daily_step_record.dart';
import 'package:fittrack/features/steps/domain/daily_steps_values.dart';
import 'package:fittrack/features/steps/domain/step_goal.dart';
import 'package:flutter_test/flutter_test.dart';

const recordId = '123e4567-e89b-42d3-a456-426614174001';
const ownerId = '123e4567-e89b-42d3-a456-426614174002';
final today = DateTime.now();
final localCalendarDate = DateTime(today.year, today.month, today.day);
final created = DateTime.utc(2026, 12, 8, 11);

DailyStepRecord _record({
  int steps = 0,
  DateTime? date,
  StepRecordingSource source = StepRecordingSource.manual,
}) => DailyStepRecord(
  id: recordId,
  ownerUserId: ownerId,
  calendarDate: date ?? localCalendarDate,
  stepCount: steps,
  source: source,
  createdAt: created,
  updatedAt: created,
);

void main() {
  test(
    'serializes date-only value without a timezone shift and round trips',
    () {
      final record = _record(steps: 8200, source: StepRecordingSource.device);
      final json = record.toJson();
      expect(json['record_date'], formatStepsDate(localCalendarDate));
      expect(json['recording_source'], 'device');
      expect(DailyStepRecord.fromJson(json).toJson(), json);
      expect(record.calendarDate.isUtc, isTrue);
      expect(record.calendarDate.hour, 0);
    },
  );

  test(
    'date-only conversion preserves years below Dart constructor remapping',
    () {
      final earlyDate = parseStepsDate('0004-02-29');
      expect(earlyDate.year, 4);
      expect(formatStepsDate(earlyDate), '0004-02-29');
      expect(formatStepsDate(earliestStepsCalendarDate), '0001-01-01');
      expect(
        () => parseStepsDate('0001-02-29'),
        throwsA(isA<DailyStepsValidationException>()),
      );
    },
  );

  test('allows zero steps and rejects negative/overflow counts', () {
    expect(_record().stepCount, 0);
    expect(
      () => _record(steps: -1),
      throwsA(isA<DailyStepsValidationException>()),
    );
    expect(
      () => _record(steps: maxStepCount + 1),
      throwsA(isA<DailyStepsValidationException>()),
    );
    expect(
      () =>
          DailyStepRecord.fromJson({..._record().toJson(), 'step_count': 2.5}),
      throwsA(isA<DailyStepsValidationException>()),
    );
  });

  test('draft validates non-future local dates and source serialization', () {
    final draft = DailyStepRecordDraft(
      calendarDate: DateTime(today.year, today.month, today.day, 23, 45),
      stepCount: 0,
    );
    expect(draft.toDatabaseJson()['record_date'], formatStepsDate(today));
    expect(draft.toDatabaseJson()['recording_source'], 'manual');
    final tomorrow = DateTime(today.year, today.month, today.day + 1);
    expect(
      () => DailyStepRecordDraft(calendarDate: tomorrow, stepCount: 1),
      throwsA(isA<DailyStepsValidationException>()),
    );
    expect(
      () => StepRecordingSource.fromId('unknown'),
      throwsA(isA<DailyStepsValidationException>()),
    );
  });

  test(
    'date decoder rejects timestamps, invalid calendar dates and bad source',
    () {
      expect(
        () => parseStepsDate('2026-02-30'),
        throwsA(isA<DailyStepsValidationException>()),
      );
      expect(
        () => parseStepsDate('2026-12-08T00:00:00Z'),
        throwsA(isA<DailyStepsValidationException>()),
      );
      expect(
        () => DailyStepRecord.fromJson({
          ..._record().toJson(),
          'recording_source': 'gps',
        }),
        throwsA(isA<DailyStepsValidationException>()),
      );
    },
  );

  test('step goal requires a bounded positive integer and round trips', () {
    final goal = StepGoal(
      userId: ownerId,
      dailyTarget: maxDailyStepGoal,
      createdAt: created,
      updatedAt: created,
    );
    expect(StepGoal.fromJson(goal.toJson()).dailyTarget, maxDailyStepGoal);
    for (final target in [0, -1, maxDailyStepGoal + 1]) {
      expect(
        () => StepGoalDraft(dailyTarget: target),
        throwsA(isA<DailyStepsValidationException>()),
      );
    }
  });

  test('record identity and creation timestamp remain immutable values', () {
    final original = _record(steps: 100);
    final updated = DailyStepRecord(
      id: original.id,
      ownerUserId: original.ownerUserId,
      calendarDate: original.calendarDate,
      stepCount: 200,
      source: original.source,
      createdAt: original.createdAt,
      updatedAt: created.add(const Duration(minutes: 1)),
    );
    expect(updated.id, original.id);
    expect(updated.createdAt, original.createdAt);
    expect(updated.stepCount, 200);
  });
}
