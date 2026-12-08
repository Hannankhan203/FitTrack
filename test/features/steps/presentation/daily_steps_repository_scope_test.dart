import 'package:fittrack/features/steps/data/supabase_daily_steps_repository.dart';
import 'package:fittrack/features/steps/presentation/daily_steps_repository_scope.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_daily_steps_gateway.dart';

void main() {
  testWidgets(
    'scope exposes injected repository and safely supports no scope',
    (tester) async {
      final repository = SupabaseDailyStepsRepository(FakeDailyStepsGateway());
      Object? observed;
      await tester.pumpWidget(
        DailyStepsRepositoryScope(
          repository: repository,
          child: Builder(
            builder: (context) {
              observed = DailyStepsRepositoryScope.maybeOf(context);
              return const SizedBox();
            },
          ),
        ),
      );
      expect(observed, same(repository));
      await tester.pumpWidget(const SizedBox());
      expect(
        DailyStepsRepositoryScope.maybeOf(
          tester.element(find.byType(SizedBox)),
        ),
        isNull,
      );
    },
  );
}
