import 'package:fittrack/features/workouts/data/exercise_catalog.dart';
import 'package:fittrack/features/workouts/domain/exercise.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('MuscleGroup', () {
    test('defines unique stable snake_case IDs and non-empty labels', () {
      final ids = <String>{};
      for (final group in MuscleGroup.values) {
        expect(group.id, matches(RegExp(r'^[a-z]+(?:_[a-z]+)*$')));
        expect(ids.add(group.id), isTrue, reason: 'Duplicate ID: ${group.id}');
        expect(group.displayName.trim(), isNotEmpty);
        expect(MuscleGroup.fromId(group.id), group);
        expect(MuscleGroup.tryFromId(group.id.toUpperCase()), group);
      }
      expect(MuscleGroup.tryFromId('unknown_muscle'), isNull);
      expect(
        () => MuscleGroup.fromId('unknown_muscle'),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('MuscleTaxonomy', () {
    test('maps every muscle label across all 56 built-in exercises cleanly', () {
      for (final exercise in ExerciseCatalog.builtInExercises) {
        final primaryResult = MuscleTaxonomy.resolveWithUnmatched(
          exercise.primaryMuscles,
        );
        final secondaryResult = MuscleTaxonomy.resolveWithUnmatched(
          exercise.secondaryMuscles,
        );

        expect(
          primaryResult.unmatched,
          isEmpty,
          reason:
              'Unmatched primary muscle labels on ${exercise.id}: '
              '${primaryResult.unmatched}',
        );
        expect(
          secondaryResult.unmatched,
          isEmpty,
          reason:
              'Unmatched secondary muscle labels on ${exercise.id}: '
              '${secondaryResult.unmatched}',
        );
        expect(primaryResult.matched, exercise.primaryMuscleGroups);
        expect(secondaryResult.matched, exercise.secondaryMuscleGroups);
      }
    });

    test('normalizes known aliases, punctuation, whitespace, and casing', () {
      expect(
        MuscleTaxonomy.tryResolveSingle('  Anterior-Deltoid  '),
        MuscleGroup.anteriorDeltoids,
      );
      expect(
        MuscleTaxonomy.tryResolveSingle('FRONT_DELTS'),
        MuscleGroup.anteriorDeltoids,
      );
      expect(
        MuscleTaxonomy.tryResolveSingle('Side Delts'),
        MuscleGroup.lateralDeltoids,
      );
      expect(
        MuscleTaxonomy.tryResolveSingle('Rear Deltoid'),
        MuscleGroup.posteriorDeltoids,
      );
      expect(
        MuscleTaxonomy.tryResolveSingle('Erector Spinae'),
        MuscleGroup.erectorSpinae,
      );
      expect(
        MuscleTaxonomy.tryResolveSingle('Lower Back'),
        MuscleGroup.erectorSpinae,
      );
      expect(
        MuscleTaxonomy.tryResolveSingle('Latissimus Dorsi'),
        MuscleGroup.lats,
      );
      expect(
        MuscleTaxonomy.tryResolveSingle('Quads'),
        MuscleGroup.quadriceps,
      );
      expect(
        MuscleTaxonomy.tryResolveSingle('Hams'),
        MuscleGroup.hamstrings,
      );
      expect(
        MuscleTaxonomy.tryResolveSingle('Upper Pecs'),
        MuscleGroup.upperChest,
      );
      expect(
        MuscleTaxonomy.tryResolveSingle('Wrist Flexors'),
        MuscleGroup.forearmFlexors,
      );
      expect(
        MuscleTaxonomy.tryResolveSingle('Wrist Extensors'),
        MuscleGroup.forearmExtensors,
      );
      expect(
        MuscleTaxonomy.tryResolveSingle('Abdominals'),
        MuscleGroup.core,
      );
    });

    test('expands broad legacy aliases while deduplicating in order', () {
      expect(MuscleTaxonomy.resolveLabels(const ['Shoulders', 'Front Delts']), [
        MuscleGroup.anteriorDeltoids,
        MuscleGroup.lateralDeltoids,
      ]);
      expect(MuscleTaxonomy.resolveLabels(const ['Back']), [
        MuscleGroup.lats,
        MuscleGroup.upperBack,
        MuscleGroup.erectorSpinae,
      ]);
      expect(MuscleTaxonomy.resolveLabels(const ['Legs']), [
        MuscleGroup.quadriceps,
        MuscleGroup.hamstrings,
        MuscleGroup.glutes,
      ]);
    });

    test('handles unknown legacy custom muscle strings gracefully without throwing', () {
      final result = MuscleTaxonomy.resolveWithUnmatched(const [
        'Chest',
        'Serratus Anterior Custom',
        '   ',
        'My Mystery Muscle 123',
        'Triceps',
      ]);
      expect(result.matched, [MuscleGroup.chest, MuscleGroup.triceps]);
      expect(result.unmatched, [
        'Serratus Anterior Custom',
        'My Mystery Muscle 123',
      ]);

      final custom = Exercise(
        id: '223e4567-e89b-42d3-a456-426614174099',
        name: 'Legacy Custom Movement',
        categoryId: 'core',
        description: 'Custom exercise with legacy free-text muscle names.',
        instructions: const ['Set up safely.', 'Move under control.'],
        primaryMuscles: const ['Mystery Stabilizer', 'Abs'],
        secondaryMuscles: const ['Core', 'Another Custom Label', 'Glutes'],
        difficulty: ExerciseDifficulty.beginner,
        type: ExerciseType.bodyweight,
        source: ExerciseSource.custom,
        ownerUserId: '123e4567-e89b-42d3-a456-426614174000',
      );
      expect(custom.primaryMuscles, ['Mystery Stabilizer', 'Abs']);
      expect(custom.primaryMuscleGroups, [MuscleGroup.core]);
      // Inferred secondary groups exclude muscles already mapped as primary.
      expect(custom.secondaryMuscleGroups, [MuscleGroup.glutes]);
      expect(custom.muscleInvolvements, const [
        MuscleInvolvement(muscle: MuscleGroup.core, role: MuscleRole.primary),
        MuscleInvolvement(
          muscle: MuscleGroup.glutes,
          role: MuscleRole.secondary,
        ),
      ]);
    });
  });
}
