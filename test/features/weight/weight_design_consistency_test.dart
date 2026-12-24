import 'package:fittrack/core/constants/app_spacing.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_iconography.dart';
import 'package:fittrack/core/theme/app_semantic_colors.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/auth_session_controller.dart';
import 'package:fittrack/features/auth/presentation/auth_repository_scope.dart';
import 'package:fittrack/features/profile/domain/personal_profile.dart';
import 'package:fittrack/features/profile/domain/profile_values.dart';
import 'package:fittrack/features/profile/presentation/profile_repository_scope.dart';
import 'package:fittrack/features/weight/domain/weight_goal.dart';
import 'package:fittrack/features/weight/domain/weight_history_analytics.dart';
import 'package:fittrack/features/weight/domain/weight_record.dart';
import 'package:fittrack/features/weight/domain/weight_repository.dart';
import 'package:fittrack/features/weight/presentation/bmi_range_indicator.dart';
import 'package:fittrack/features/weight/presentation/weight_goal_form_page.dart';
import 'package:fittrack/features/weight/presentation/weight_history_page.dart';
import 'package:fittrack/features/weight/presentation/weight_management_page.dart';
import 'package:fittrack/features/weight/presentation/weight_progress_chart.dart';
import 'package:fittrack/features/weight/presentation/weight_record_form_page.dart';
import 'package:fittrack/features/weight/presentation/weight_repository_scope.dart';
import 'package:fittrack/shared/widgets/app_card.dart';
import 'package:fittrack/shared/widgets/section_header.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../fakes/fake_auth_repository.dart';
import '../../fakes/fake_profile_repositories.dart';

const _owner = fakeProfileUserId;
final _now = DateTime.now();
final _today = DateTime.utc(_now.year, _now.month, _now.day);
final _audit = DateTime.utc(2026, 12, 1);

Widget _reducedMotionApp(Widget app) => FitTrackMotionScope(
  config: const FitTrackMotionConfig(reducedMotion: true),
  child: app,
);

WeightRecord _record(int index, double kg) => WeightRecord(
  id: '123e4567-e89b-42d3-a456-${(200000000000 + index).toString()}',
  ownerUserId: _owner,
  weightKg: kg,
  measuredOn: _today.subtract(Duration(days: index)),
  createdAt: _audit,
  updatedAt: _audit,
);

WeightGoal _goal(double kg) => WeightGoal(
  id: '123e4567-e89b-42d3-a456-200000000999',
  ownerUserId: _owner,
  targetWeightKg: kg,
  goalCreatedOn: _today.subtract(const Duration(days: 7)),
  createdAt: _audit,
  updatedAt: _audit,
);

void main() {
  group('Weight and BMI design consistency', () {
    testWidgets(
      'BmiRangeIndicator uses semantic container track, bold active legend, tabular labels, and clamped guidance across themes',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 640);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        for (final theme in [AppTheme.light, AppTheme.dark]) {
          await tester.pumpWidget(
            _reducedMotionApp(
              MaterialApp(
                theme: theme,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: const TextScaler.linear(2.0)),
                  child: child!,
                ),
                home: const Scaffold(
                  body: SingleChildScrollView(
                    padding: EdgeInsets.all(AppSpacing.md),
                    child: BmiRangeIndicator(bmi: 55),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final obesityLegend = tester.widget<Text>(find.text('Obesity ≥30'));
          expect(obesityLegend.style?.fontWeight, FontWeight.w700);
          expect(obesityLegend.style?.color, theme.colorScheme.onSurface);

          final healthyLegend = tester.widget<Text>(
            find.text('Healthy 18.5–<25'),
          );
          expect(
            healthyLegend.style?.fontWeight,
            theme.textTheme.labelSmall?.fontWeight,
          );
          expect(healthyLegend.style?.fontWeight, isNot(FontWeight.w700));
          expect(
            healthyLegend.style?.color,
            theme.colorScheme.onSurfaceVariant,
          );

          final minAxis = tester.widget<Text>(find.text('15'));
          expect(
            minAxis.style?.fontFeatures,
            contains(const FontFeature.tabularFigures()),
          );
          expect(
            find.textContaining('marker is clamped to the 15–40 display scale'),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      'WeightProgressChart supports tap inspection, tabular readouts, and narrow dark 2.0x text without overflow',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 640);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final records = [_record(3, 78.2), _record(1, 76.4), _record(0, 75.8)];

        for (final theme in [AppTheme.light, AppTheme.dark]) {
          await tester.pumpWidget(
            _reducedMotionApp(
              MaterialApp(
                theme: theme,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: const TextScaler.linear(2.0)),
                  child: child!,
                ),
                home: Scaffold(
                  body: SingleChildScrollView(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: WeightProgressChart(
                      records: records,
                      unit: WeightUnit.lb,
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final selectedText = tester.widget<Text>(
            find.byKey(const Key('weight_chart_selected_value')),
          );
          expect(
            selectedText.style?.fontFeatures,
            contains(const FontFeature.tabularFigures()),
          );
          expect(selectedText.data, contains('lb'));

          await tester.tap(find.byKey(const Key('weight_chart_plot')));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      'WeightManagementPage displays semantic BMI icon + label, tabular figures, and fits 320px dark 2.0x viewport',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 640);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final auth = FakeAuthRepository(
          initialStatus: AuthSessionStatus.authenticated,
        );
        final session = AuthSessionController(auth);
        await session.start();
        addTearDown(session.dispose);

        final birthDate = DateTime.utc(_today.year - 30, 5, 10);
        final profile = FakeProfileRepositories(
          existingProfile: PersonalProfile(
            userId: _owner,
            fullName: 'Alex Morgan',
            preferredMeasurementUnit: MeasurementSystem.metric,
            heightCm: 180,
            dateOfBirth: birthDate,
          ),
          existingFitnessProfile: existingFitnessProfile(),
        );

        final records = _FakeWeightRepo([_record(0, 72.3), _record(2, 73.1)])
          ..goal = _goal(70);

        for (final theme in [AppTheme.light, AppTheme.dark]) {
          await tester.pumpWidget(
            _reducedMotionApp(
              MaterialApp(
                theme: theme,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: const TextScaler.linear(2.0)),
                  child: child!,
                ),
                home: AuthRepositoryScope(
                  repository: auth,
                  sessionController: session,
                  child: ProfileRepositoryScope(
                    repositories: profile.bundle,
                    child: WeightRepositoryScope(
                      repositories: records.bundle,
                      child: const WeightManagementPage(),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.byType(AppCard), findsWidgets);
          expect(find.byType(SectionHeader), findsWidgets);

          final targetDiff = tester.widget<Text>(
            find.byKey(const Key('weight_target_difference')),
          );
          expect(
            targetDiff.style?.fontFeatures,
            contains(const FontFeature.tabularFigures()),
          );

          await tester.ensureVisible(
            find.byKey(const Key('weight_bmi_category')),
          );
          await tester.pumpAndSettle();
          expect(
            tester
                .widget<Text>(find.byKey(const Key('weight_bmi_category')))
                .data,
            'Healthy weight',
          );
          final bmiCategoryRow = find.ancestor(
            of: find.byKey(const Key('weight_bmi_category')),
            matching: find.byType(Row),
          );
          final bmiIcon = tester.widget<Icon>(
            find.descendant(
              of: bmiCategoryRow.first,
              matching: find.byIcon(Icons.check_circle_outline),
            ),
          );
          expect(bmiIcon.size, AppIconSizes.standard);
          expect(bmiIcon.color, theme.extension<AppSemanticColors>()!.success);
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      'WeightHistoryPage, WeightRecordFormPage, and WeightGoalFormPage follow theme tokens at narrow 2.0x text scale',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 640);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final records = _FakeWeightRepo([
          _record(0, 72),
          _record(5, 76),
          _record(7, 77),
        ])..goal = _goal(70);

        for (final theme in [AppTheme.light, AppTheme.dark]) {
          await tester.pumpWidget(
            _reducedMotionApp(
              MaterialApp(
                theme: theme,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: const TextScaler.linear(2.0)),
                  child: child!,
                ),
                home: WeightHistoryPage(
                  repositories: records.bundle,
                  initialRange: WeightHistoryRange.thirtyDays,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.byType(AppCard), findsWidgets);
          expect(
            find.byWidgetPredicate(
              (w) => w is Semantics && w.properties.label == 'Goal progress',
            ),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);

          await tester.pumpWidget(
            _reducedMotionApp(
              MaterialApp(
                theme: theme,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: const TextScaler.linear(2.0)),
                  child: child!,
                ),
                home: WeightRecordFormPage(
                  repository: records,
                  record: records.values.first,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          await tester.pumpWidget(
            _reducedMotionApp(
              MaterialApp(
                theme: theme,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: const TextScaler.linear(2.0)),
                  child: child!,
                ),
                home: WeightGoalFormPage(
                  repository: records.goalRepo,
                  goal: records.goal,
                  latestWeight: records.values.first,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
      },
    );
  });
}

class _FakeWeightRepo implements WeightRecordRepository {
  _FakeWeightRepo(this.values);

  final List<WeightRecord> values;
  WeightGoal? goal;

  late final goalRepo = _FakeWeightGoalRepo(this);

  WeightRepositories get bundle =>
      WeightRepositories(records: this, goals: goalRepo);

  @override
  Future<WeightResult<WeightRecord>> create(WeightRecordDraft draft) async =>
      WeightSuccess(_record(values.length + 1, draft.weightKg));

  @override
  Future<WeightResult<void>> delete(
    String id, {
    required DateTime expectedUpdatedAt,
  }) async {
    values.removeWhere((r) => r.id == id);
    return const WeightSuccess(null);
  }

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
  }) async {
    DateTime dayOnly(DateTime d) => DateTime.utc(d.year, d.month, d.day);

    final fromDay = from == null ? null : dayOnly(from);
    final throughDay = through == null ? null : dayOnly(through);
    final beforeDay = beforeDate == null ? null : dayOnly(beforeDate);

    final sorted = List<WeightRecord>.from(values)
      ..sort((a, b) {
        final byDate = dayOnly(b.measuredOn).compareTo(dayOnly(a.measuredOn));
        return byDate != 0 ? byDate : b.id.compareTo(a.id);
      });

    final filtered = sorted.where((record) {
      final day = dayOnly(record.measuredOn);
      if (fromDay != null && day.isBefore(fromDay)) return false;
      if (throughDay != null && day.isAfter(throughDay)) return false;
      if (beforeDay != null) {
        if (day.isAfter(beforeDay)) return false;
        if (day == beforeDay &&
            beforeId != null &&
            record.id.compareTo(beforeId) >= 0) {
          return false;
        }
      }
      return true;
    });

    return WeightSuccess(List.unmodifiable(filtered.take(limit)));
  }

  @override
  Future<WeightResult<WeightRecord>> update(
    String id,
    WeightRecordDraft draft, {
    required DateTime expectedUpdatedAt,
  }) async => WeightSuccess(_record(0, draft.weightKg));
}

class _FakeWeightGoalRepo implements WeightGoalRepository {
  _FakeWeightGoalRepo(this.records);
  final _FakeWeightRepo records;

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
