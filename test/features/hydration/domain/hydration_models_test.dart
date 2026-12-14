import 'package:fittrack/core/constants/safe_integer.dart';
import 'package:fittrack/features/hydration/domain/hydration_analytics.dart';
import 'package:fittrack/features/hydration/domain/hydration_entry.dart';
import 'package:fittrack/features/hydration/domain/hydration_goal.dart';
import 'package:fittrack/features/hydration/domain/hydration_values.dart';
import 'package:flutter_test/flutter_test.dart';

const owner = '123e4567-e89b-42d3-a456-426614174099';
const entryId = '123e4567-e89b-42d3-a456-426614174001';
final at = DateTime.utc(2026, 3, 8, 7, 30);

HydrationEntry entry({int ml = 350, DateTime? date}) => HydrationEntry(
  id: entryId,
  userId: owner,
  amountMl: ml,
  consumedDate: date ?? DateTime(2026, 3, 8, 23),
  consumedAt: at,
  createdAt: at,
  updatedAt: at,
);

void main() {
  test('hydration goal progress preserves actuals and clamps only the bar', () {
    final zero = HydrationGoalProgress.calculate(consumedMl: 0, targetMl: 2000);
    expect(zero.achievedPercent, 0);
    expect(zero.visualProgress, 0);
    expect(zero.remainingMl, 2000);
    expect(zero.isAchieved, isFalse);

    final reached = HydrationGoalProgress.calculate(
      consumedMl: 2000,
      targetMl: 2000,
    );
    expect(reached.achievedPercent, 100);
    expect(reached.remainingMl, 0);
    expect(reached.exceededMl, 0);
    expect(reached.isAchieved, isTrue);

    final over = HydrationGoalProgress.calculate(
      consumedMl: 4500,
      targetMl: 1500,
    );
    expect(over.achievedPercent, 300);
    expect(over.visualProgress, 1);
    expect(over.exceededMl, 3000);
    expect(over.isAchieved, isTrue);
  });

  test('hydration goal progress rejects invalid actual and target values', () {
    expect(
      () => HydrationGoalProgress.calculate(consumedMl: -1, targetMl: 1000),
      throwsA(isA<HydrationValidationException>()),
    );
    expect(
      () => HydrationGoalProgress.calculate(consumedMl: 0, targetMl: 0),
      throwsA(isA<HydrationValidationException>()),
    );
  });

  test(
    'hydration period metrics count only recorded days and deduplicate ids',
    () {
      final second = HydrationEntry(
        id: '123e4567-e89b-42d3-a456-426614174002',
        userId: owner,
        amountMl: 650,
        consumedDate: DateTime(2026, 3, 8),
        consumedAt: at,
        createdAt: at,
        updatedAt: at,
      );
      final nextDay = HydrationEntry(
        id: '123e4567-e89b-42d3-a456-426614174003',
        userId: owner,
        amountMl: 1200,
        consumedDate: DateTime(2026, 3, 9),
        consumedAt: at,
        createdAt: at,
        updatedAt: at,
      );
      final result = HydrationPeriodAnalytics.calculate(
        entries: [entry(ml: 350), second, second, nextDay],
        from: DateTime(2026, 3, 8),
        through: DateTime(2026, 3, 10),
        dailyGoalMl: 1000,
      );
      expect(result.totalMl, 2200);
      expect(result.recordedDays, 2);
      expect(result.averageMlPerRecordedDay, 1100);
      expect(result.goalAchievedDays, 2);
      expect(result.bestDay?.totalMl, 1200);
      expect(result.days.first.goalAchieved, isTrue);
      expect(result.days.first.percentage, 100);
      expect(result.days.last.percentage, 120);
      expect(result.days.last.visualProgress, 1);
      expect(result.days.last.remainingMl, 0);
      expect(result.days.last.exceededMl, 200);
    },
  );

  test('empty period and missing goal retain null average and achievement', () {
    final result = HydrationPeriodAnalytics.calculate(
      entries: const [],
      from: DateTime(2026, 3, 8),
      through: DateTime(2026, 3, 9),
    );
    expect(result.totalMl, 0);
    expect(result.averageMlPerRecordedDay, isNull);
    expect(result.goalAchievedDays, isNull);
    expect(result.bestDay, isNull);
  });
  test(
    'entry serializes canonical integer ml and date-only local components',
    () {
      final value = entry();
      expect(value.toJson()['amount_ml'], 350);
      expect(value.toJson()['consumed_date'], '2026-03-08');
      expect(HydrationEntry.fromJson(value.toJson()), value);
      expect(value.consumedDate.isUtc, isTrue);
    },
  );

  test('date-only parse does not shift when a UTC timestamp is supplied', () {
    final date = parseHydrationDate('2026-03-08');
    expect(formatHydrationDate(date), '2026-03-08');
    expect(hydrationCalendarDate(DateTime(2026, 3, 8, 23, 59)), date);
    expect(
      () => parseHydrationDate('2026-02-30'),
      throwsA(isA<HydrationValidationException>()),
    );
    expect(
      () => parseHydrationDate('2026-03-08T00:00:00Z'),
      throwsA(isA<HydrationValidationException>()),
    );
  });

  test('draft rejects future calendar dates while preserving boundary dates', () {
    final now = DateTime.now();
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    expect(
      () => HydrationEntryDraft(
        amountMl: 200,
        consumedDate: tomorrow,
        consumedAt: at,
      ),
      throwsA(isA<HydrationValidationException>()),
    );
    for (final date in [
      DateTime(2026, 3, 8, 23, 59),
      DateTime(2026, 11, 1, 0, 1),
    ]) {
      final draft = HydrationEntryDraft(
        amountMl: 200,
        consumedDate: date,
        consumedAt: at,
      );
      expect(
        formatHydrationDate(draft.consumedDate),
        '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}',
      );
    }
  });

  test('entry bounds reject zero, negative and above 5 L', () {
    expect(entry(ml: maxHydrationEntryMl).amountMl, 5000);
    for (final value in [0, -1, maxHydrationEntryMl + 1]) {
      expect(
        () => entry(ml: value),
        throwsA(isA<HydrationValidationException>()),
      );
      expect(
        () => HydrationEntryDraft(
          amountMl: value,
          consumedDate: at,
          consumedAt: at,
        ),
        throwsA(isA<HydrationValidationException>()),
      );
    }
  });

  test(
    'aggregate integer millilitres reject totals beyond safe integer bounds',
    () {
      expect(maxHydrationTotalMl, maxSafeJavaScriptInteger);
      expect(
        addHydrationTotal(maxHydrationTotalMl - 5000, 5000),
        maxHydrationTotalMl,
      );
      expect(
        () => addHydrationTotal(maxHydrationTotalMl, 1),
        throwsA(isA<HydrationValidationException>()),
      );
      expect(
        () => addHydrationTotal(maxHydrationTotalMl + 1, 0),
        throwsA(isA<HydrationValidationException>()),
      );
      expect(
        () => addHydrationTotal(0, maxHydrationTotalMl + 1),
        throwsA(isA<HydrationValidationException>()),
      );
      expect(
        () => HydrationGoalProgress.calculate(
          consumedMl: maxHydrationTotalMl + 1,
          targetMl: 1000,
        ),
        throwsA(isA<HydrationValidationException>()),
      );
    },
  );

  test('editing draft retains original local date and timestamp', () {
    final original = entry(date: DateTime(2026, 11, 1, 23));
    final draft = HydrationEntryDraft.editing(original, amountMl: 400);
    expect(draft.consumedDate, original.consumedDate);
    expect(draft.consumedAt, original.consumedAt);
    expect(draft.toDatabaseJson()['amount_ml'], 400);
  });

  test('goal requires explicit bounded integer target', () {
    final goal = HydrationGoal(
      userId: owner,
      targetMl: maxHydrationGoalMl,
      createdAt: at,
      updatedAt: at,
    );
    expect(HydrationGoal.fromJson(goal.toJson()).targetMl, maxHydrationGoalMl);
    for (final value in [0, -5, maxHydrationGoalMl + 1]) {
      expect(
        () => HydrationGoalDraft(targetMl: value),
        throwsA(isA<HydrationValidationException>()),
      );
    }
    expect(
      () => HydrationGoal.fromJson({...goal.toJson(), 'target_ml': 12.4}),
      throwsA(isA<HydrationValidationException>()),
    );
  });

  test('rejects malformed IDs and invalid timestamp ordering', () {
    expect(
      () => HydrationEntry(
        id: 'bad',
        userId: owner,
        amountMl: 1,
        consumedDate: at,
        consumedAt: at,
        createdAt: at,
        updatedAt: at,
      ),
      throwsA(isA<HydrationValidationException>()),
    );
    expect(
      () => HydrationGoal(
        userId: owner,
        targetMl: 1,
        createdAt: at,
        updatedAt: at.subtract(const Duration(seconds: 1)),
      ),
      throwsA(isA<HydrationValidationException>()),
    );
  });
}
