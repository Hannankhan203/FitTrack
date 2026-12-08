import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/features/workouts/domain/workout_models.dart';
import 'package:fittrack/features/workouts/domain/workout_repositories.dart';
import 'package:fittrack/features/workouts/presentation/workout_repository_scope.dart';

class _Templates implements WorkoutTemplateRepository {
  @override
  Future<WorkoutResult<List<WorkoutTemplate>>> listTemplates() async =>
      const WorkoutSuccess([]);
  @override
  Future<WorkoutResult<WorkoutTemplate?>> getTemplate(String id) async =>
      const WorkoutSuccess(null);
  @override
  Future<WorkoutResult<WorkoutTemplate>> createTemplate(
    WorkoutTemplateDraft draft,
  ) async => throw UnimplementedError();
  @override
  Future<WorkoutResult<WorkoutTemplate>> updateTemplate(
    String id,
    WorkoutTemplateDraft draft,
  ) async => throw UnimplementedError();
  @override
  Future<WorkoutResult<void>> deleteTemplate(String id) async =>
      const WorkoutSuccess(null);
}

void main() {
  testWidgets(
    'scope exposes injected repositories and supports unconfigured startup',
    (tester) async {
      final repos = WorkoutRepositories(templates: _Templates());
      WorkoutRepositories? observed;
      await tester.pumpWidget(
        WorkoutRepositoryScope(
          repositories: repos,
          child: Builder(
            builder: (context) {
              observed = WorkoutRepositoryScope.maybeOf(context);
              return const SizedBox();
            },
          ),
        ),
      );
      expect(observed, same(repos));
      await tester.pumpWidget(
        const WorkoutRepositoryScope(repositories: null, child: SizedBox()),
      );
      expect(
        WorkoutRepositoryScope.maybeOf(tester.element(find.byType(SizedBox))),
        isNull,
      );
    },
  );
}
