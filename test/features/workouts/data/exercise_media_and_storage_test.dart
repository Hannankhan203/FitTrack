import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/features/workouts/data/exercise_catalog.dart';
import 'package:fittrack/features/workouts/data/exercise_media_catalog.dart';
import 'package:fittrack/features/workouts/data/legacy_custom_exercise_video_cleanup.dart';
import 'package:fittrack/features/workouts/domain/exercise.dart';

void main() {
  const ownerA = '123e4567-e89b-42d3-a456-426614174000';
  const ownerB = '123e4567-e89b-42d3-a456-426614174999';
  const exerciseId1 = '223e4567-e89b-42d3-a456-426614174011';

  group('ExerciseMediaCatalog built-in coverage & licensing', () {
    test('provides verified offline illustrations for all 56 built-in exercises', () {
      expect(ExerciseCatalog.builtInExercises, hasLength(56));
      expect(ExerciseMediaCatalog.illustrationsById, hasLength(56));

      for (final exercise in ExerciseCatalog.builtInExercises) {
        final asset = ExerciseMediaCatalog.illustrationForExerciseId(exercise.id);
        expect(asset, isNotNull, reason: 'Missing illustration for ${exercise.id}');
        expect(asset!.exerciseId, exercise.id);
        expect(asset.isOfflineBundled, isTrue);
        expect(asset.startCaption.trim(), isNotEmpty);
        expect(asset.endCaption.trim(), isNotEmpty);
        expect(asset.license.isFirstParty, isTrue);
        expect(asset.license.licenseName, contains('First-party'));
      }

      expect(ExerciseMediaCatalog.illustrationForExerciseId(exerciseId1), isNull);
      expect(ExerciseMediaCatalog.illustrationForExerciseId('unknown_id'), isNull);
    });
  });

  group('Exercise legacy cache compatibility', () {
    test('fromJson ignores legacy local_video_attachment field from older caches', () {
      final legacyJson = <String, dynamic>{
        'id': exerciseId1,
        'name': 'My Cable Fly',
        'category_id': 'chest',
        'description': 'Controlled cable fly.',
        'instructions': const ['Set pulleys at chest height.', 'Squeeze smoothly together.'],
        'primary_muscles': const ['Chest'],
        'difficulty': ExerciseDifficulty.intermediate.name,
        'exercise_type': ExerciseType.strength.name,
        'source': ExerciseSource.custom.name,
        'owner_user_id': ownerA,
        'local_video_attachment': <String, dynamic>{
          'media_id': '323e4567-e89b-42d3-a456-426614174001',
          'relative_path': 'custom_exercise_videos/$ownerA/323e4567-e89b-42d3-a456-426614174001.mp4',
          'file_name': 'clip.mp4',
          'mime_type': 'video/mp4',
          'file_size_bytes': 2048,
          'created_at': '2026-06-01T00:00:00.000Z',
        },
      };

      final parsed = Exercise.fromJson(legacyJson);
      expect(parsed.id, exerciseId1);
      expect(parsed.name, 'My Cable Fly');
      expect(parsed.source, ExerciseSource.custom);
      expect(parsed.ownerUserId, ownerA);
      expect(parsed.toJson().containsKey('local_video_attachment'), isFalse);
    });
  });

  group('LegacyCustomExerciseVideoCleanup', () {
    test('removes only legacy media keys and video directory, preserving custom exercises', () async {
      final prefs = _FakeCleanupPreferences({
        '${LegacyCustomExerciseVideoCleanup.legacyPreferenceKeyPrefix}$ownerA': '{"v":1}',
        '${LegacyCustomExerciseVideoCleanup.legacyPreferenceKeyPrefix}$ownerB': '{"v":1}',
        'fittrack.workouts.custom_exercises.v1.$ownerA': '{"exercises":[]}',
        'fittrack.preferences.theme_mode': 'dark',
      });
      final directory = _FakeCleanupDirectory();
      final cleanup = LegacyCustomExerciseVideoCleanup(
        preferences: prefs,
        directory: directory,
      );

      final result = await cleanup.run();

      expect(result, LegacyVideoCleanupStatus.completed);
      expect(directory.deleteCalls, 1);
      expect(
        prefs.values.containsKey(
          '${LegacyCustomExerciseVideoCleanup.legacyPreferenceKeyPrefix}$ownerA',
        ),
        isFalse,
      );
      expect(
        prefs.values.containsKey(
          '${LegacyCustomExerciseVideoCleanup.legacyPreferenceKeyPrefix}$ownerB',
        ),
        isFalse,
      );
      expect(
        prefs.values['fittrack.workouts.custom_exercises.v1.$ownerA'],
        '{"exercises":[]}',
      );
      expect(prefs.values['fittrack.preferences.theme_mode'], 'dark');
      expect(
        prefs.values[LegacyCustomExerciseVideoCleanup.completionMarkerKey],
        isTrue,
      );
    });

    test('skips work once completion marker is persisted', () async {
      final prefs = _FakeCleanupPreferences({
        LegacyCustomExerciseVideoCleanup.completionMarkerKey: true,
        '${LegacyCustomExerciseVideoCleanup.legacyPreferenceKeyPrefix}$ownerA': '{"v":1}',
      });
      final directory = _FakeCleanupDirectory();
      final cleanup = LegacyCustomExerciseVideoCleanup(
        preferences: prefs,
        directory: directory,
      );

      final result = await cleanup.run();

      expect(result, LegacyVideoCleanupStatus.alreadyCompleted);
      expect(prefs.getKeysCalls, 0);
      expect(directory.deleteCalls, 0);
    });

    test('completes cleanly when no legacy data exists', () async {
      final prefs = _FakeCleanupPreferences({});
      final directory = _FakeCleanupDirectory();
      final cleanup = LegacyCustomExerciseVideoCleanup(
        preferences: prefs,
        directory: directory,
      );

      final result = await cleanup.run();

      expect(result, LegacyVideoCleanupStatus.completed);
      expect(directory.deleteCalls, 1);
      expect(
        prefs.values[LegacyCustomExerciseVideoCleanup.completionMarkerKey],
        isTrue,
      );
    });

    test('does not persist marker on directory failure and retries safely next launch', () async {
      final prefs = _FakeCleanupPreferences({
        '${LegacyCustomExerciseVideoCleanup.legacyPreferenceKeyPrefix}$ownerA': '{"v":1}',
      });
      final directory = _FakeCleanupDirectory()..nextResult = false;
      final cleanup = LegacyCustomExerciseVideoCleanup(
        preferences: prefs,
        directory: directory,
      );

      final first = await cleanup.run();
      expect(first, LegacyVideoCleanupStatus.incompleteWillRetry);
      expect(
        prefs.values.containsKey(
          LegacyCustomExerciseVideoCleanup.completionMarkerKey,
        ),
        isFalse,
      );

      directory.nextResult = true;
      final second = await cleanup.run();
      expect(second, LegacyVideoCleanupStatus.completed);
      expect(directory.deleteCalls, 2);
      expect(
        prefs.values[LegacyCustomExerciseVideoCleanup.completionMarkerKey],
        isTrue,
      );
    });

    test('attempts remaining items and retries when a preference removal fails', () async {
      final failingKey =
          '${LegacyCustomExerciseVideoCleanup.legacyPreferenceKeyPrefix}$ownerA';
      final removableKey =
          '${LegacyCustomExerciseVideoCleanup.legacyPreferenceKeyPrefix}$ownerB';
      final prefs = _FakeCleanupPreferences({
        failingKey: '{"v":1}',
        removableKey: '{"v":1}',
      })..failingRemoveKeys.add(failingKey);
      final directory = _FakeCleanupDirectory();
      final cleanup = LegacyCustomExerciseVideoCleanup(
        preferences: prefs,
        directory: directory,
      );

      final first = await cleanup.run();
      expect(first, LegacyVideoCleanupStatus.incompleteWillRetry);
      expect(prefs.values.containsKey(failingKey), isTrue);
      expect(prefs.values.containsKey(removableKey), isFalse);
      expect(directory.deleteCalls, 1);
      expect(
        prefs.values.containsKey(
          LegacyCustomExerciseVideoCleanup.completionMarkerKey,
        ),
        isFalse,
      );

      prefs.failingRemoveKeys.clear();
      final second = await cleanup.run();
      expect(second, LegacyVideoCleanupStatus.completed);
      expect(prefs.values.containsKey(failingKey), isFalse);
      expect(
        prefs.values[LegacyCustomExerciseVideoCleanup.completionMarkerKey],
        isTrue,
      );
    });

    test('never throws when preferences throw unexpectedly', () async {
      final prefs = _FakeCleanupPreferences({})..throwOnReadBool = true;
      final directory = _FakeCleanupDirectory();
      final cleanup = LegacyCustomExerciseVideoCleanup(
        preferences: prefs,
        directory: directory,
      );

      expect(
        await cleanup.run(),
        LegacyVideoCleanupStatus.incompleteWillRetry,
      );
      expect(directory.deleteCalls, 0);
    });

    test('IoLegacyVideoCleanupDirectory is a safe no-op on web', () async {
      const directory = IoLegacyVideoCleanupDirectory(isWebOverride: true);
      expect(await directory.deleteLegacyVideoDirectory(), isTrue);
    });
  });
}

class _FakeCleanupPreferences implements LegacyVideoCleanupPreferences {
  _FakeCleanupPreferences(Map<String, Object> initial)
    : values = Map<String, Object>.from(initial);

  final Map<String, Object> values;
  final Set<String> failingRemoveKeys = {};
  int getKeysCalls = 0;
  bool throwOnReadBool = false;

  @override
  Future<Set<String>> getKeys() async {
    getKeysCalls++;
    return values.keys.toSet();
  }

  @override
  Future<bool?> readBool(String key) async {
    if (throwOnReadBool) {
      throw StateError('Simulated read failure');
    }
    final value = values[key];
    return value is bool ? value : null;
  }

  @override
  Future<bool> writeBool(String key, bool value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    if (failingRemoveKeys.contains(key)) {
      return false;
    }
    values.remove(key);
    return true;
  }
}

class _FakeCleanupDirectory implements LegacyVideoCleanupDirectory {
  int deleteCalls = 0;
  bool nextResult = true;

  @override
  Future<bool> deleteLegacyVideoDirectory() async {
    deleteCalls++;
    return nextResult;
  }
}
