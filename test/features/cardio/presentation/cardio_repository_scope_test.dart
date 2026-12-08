import 'package:fittrack/features/cardio/domain/cardio_activity.dart';
import 'package:fittrack/features/cardio/domain/cardio_activity_repository.dart';
import 'package:fittrack/features/cardio/domain/cardio_analytics.dart';
import 'package:fittrack/features/cardio/presentation/cardio_repository_scope.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

class _Repository implements CardioActivityRepository {
  @override
  Future<CardioResult<CardioAnalytics>> analytics({
    DateTime? from,
    DateTime? through,
  }) => throw UnimplementedError();
  @override
  Future<CardioResult<CardioActivity>> create(CardioActivityDraft draft) =>
      throw UnimplementedError();
  @override
  Future<CardioResult<void>> delete(String id) => throw UnimplementedError();
  @override
  Future<CardioResult<CardioActivity?>> get(String id) =>
      throw UnimplementedError();
  @override
  Future<CardioResult<List<CardioActivity>>> list({
    CardioActivityType? activityType,
    DateTime? from,
    DateTime? through,
    CardioActivity? before,
    int limit = 20,
  }) => throw UnimplementedError();
  @override
  Future<CardioResult<CardioActivity>> update(
    String id,
    CardioActivityDraft draft,
  ) => throw UnimplementedError();
}

void main() {
  testWidgets('scope exposes configured and unavailable repositories', (
    tester,
  ) async {
    final repository = _Repository();
    CardioActivityRepository? observed;
    await tester.pumpWidget(
      CardioRepositoryScope(
        repository: repository,
        child: Builder(
          builder: (context) {
            observed = CardioRepositoryScope.maybeOf(context);
            return const SizedBox();
          },
        ),
      ),
    );
    expect(observed, same(repository));

    await tester.pumpWidget(
      const CardioRepositoryScope(repository: null, child: SizedBox()),
    );
    expect(
      CardioRepositoryScope.maybeOf(tester.element(find.byType(SizedBox))),
      isNull,
    );
  });
}
