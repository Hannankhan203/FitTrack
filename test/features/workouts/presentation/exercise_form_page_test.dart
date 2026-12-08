import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/workouts/data/exercise_repository.dart';
import 'package:fittrack/features/workouts/presentation/exercise_form_page.dart';
import 'package:fittrack/features/workouts/presentation/exercise_repository_scope.dart';

void main() {
  testWidgets('validates required exercise fields', (tester) async {
    await _open(tester);
    await tester.ensureVisible(find.byKey(const Key('custom_exercise_save')));
    await tester.tap(find.byKey(const Key('custom_exercise_save')));
    await tester.pumpAndSettle();
    expect(find.text('This field is required.'), findsWidgets);
  });

  testWidgets('unavailable save explains remote requirement and keeps entries', (
    tester,
  ) async {
    await _open(tester);
    await tester.enterText(
      find.byKey(const Key('custom_exercise_name')),
      'My saved movement',
    );
    await tester.ensureVisible(
      find.byKey(const Key('custom_exercise_description')),
    );
    await tester.enterText(
      find.byKey(const Key('custom_exercise_description')),
      'A description entered by the user.',
    );
    await tester.ensureVisible(
      find.byKey(const Key('custom_exercise_instructions')),
    );
    await tester.enterText(
      find.byKey(const Key('custom_exercise_instructions')),
      'Set up carefully.\nMove with control.',
    );
    await tester.ensureVisible(
      find.byKey(const Key('custom_exercise_primary_muscles')),
    );
    await tester.enterText(
      find.byKey(const Key('custom_exercise_primary_muscles')),
      'Chest',
    );
    await tester.ensureVisible(find.byKey(const Key('custom_exercise_save')));
    await tester.tap(find.byKey(const Key('custom_exercise_save')));
    await tester.pumpAndSettle();

    expect(find.textContaining('authenticated account'), findsOneWidget);
    expect(
      find.textContaining(
        'Custom exercise management requires an available Supabase connection',
      ),
      findsOneWidget,
    );
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('custom_exercise_name')))
          .controller!
          .text,
      'My saved movement',
    );
    expect(find.textContaining('Your changes are still here'), findsOneWidget);
  });
}

Future<void> _open(WidgetTester tester) async {
  await tester.pumpWidget(
    ExerciseRepositoryScope(
      repository: const LocalExerciseRepository(),
      child: MaterialApp(
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        home: const ExerciseFormPage(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}
