import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/features/account_data/domain/personal_data_export.dart';

void main() {
  const owner = '123e4567-e89b-42d3-a456-426614174000';

  test('inventory includes all account-owned categories from migrations', () {
    final categories = personalDataCategories.map((item) => item.name).toSet();
    expect(
      categories,
      containsAll([
        'profiles',
        'fitness_profiles',
        'fitness_targets',
        'custom_exercises',
        'workout_templates',
        'workout_template_exercises',
        'workout_sessions',
        'workout_session_exercises',
        'workout_sets',
        'cardio_activities',
        'daily_step_records',
        'daily_step_goals',
        'custom_foods',
        'meal_entries',
        'nutrition_daily_goals',
        'hydration_entries',
        'hydration_daily_goals',
        'weight_records',
        'weight_goals',
        'progress_photos',
      ]),
    );
    expect(categories.length, 20);
  });

  test(
    'preserves IDs, historical meal snapshots, dates, units, and empty status',
    () async {
      final gateway = _FakeGateway(owner);
      gateway.rows['meal_entries'] = [
        {
          'id': 'meal-1',
          'food_id': 'food-1',
          'calendar_date': '2026-12-10',
          'quantity_grams': 125.5,
          'calories_kcal': 222.25,
          'protein_g': 12.125,
          'carbohydrates_g': 31.5,
          'fat_g': 4.0,
          'food_name_snapshot': 'Saved meal name',
        },
      ];
      gateway.rows['weight_records'] = [
        {'id': 'weight-1', 'weight_kg': 72.25, 'measured_on': '2026-12-09'},
      ];
      gateway.rows['workout_templates'] = [
        {'id': 'template-1', 'name': 'Strength'},
      ];
      gateway.rows['workout_sessions'] = [
        {
          'id': 'session-1',
          'source_template_id': 'template-1',
          'started_at': '2026-12-10T12:34:56Z',
        },
      ];
      gateway.rows['cardio_activities'] = [
        {
          'id': 'cardio-1',
          'activity_at': '2026-12-10T12:34:56Z',
          'distance_km': 3.25,
          'exercise_id': '123e4567-e89b-42d3-a456-426614174055',
          'exercise_source': 'custom',
          'exercise_owner_id': owner,
          'exercise_name_snapshot': 'Morning Stair Run',
        },
        {
          'id': 'cardio-2',
          'activity_at': '2026-12-09T10:00:00Z',
          'distance_km': 1.5,
          'exercise_id': 'stationary_bike',
          'exercise_source': 'built_in',
          'exercise_owner_id': null,
          'exercise_name_snapshot': 'Stationary Bike',
        },
        {
          'id': 'cardio-3',
          'activity_at': '2026-12-08T08:00:00Z',
          'activity_type_id': 'other',
          'distance_km': null,
          'exercise_id': null,
          'exercise_source': null,
          'exercise_owner_id': null,
          'exercise_name_snapshot': null,
        },
      ];
      final result = await PersonalDataExportService(gateway).export(owner);
      final archive = ZipDecoder().decodeBytes(result.archiveBytes);
      final meals =
          (_readJson(archive, 'meal_entries.json') as List).single as Map;
      expect(meals['food_id'], 'food-1');
      expect(meals['food_name_snapshot'], 'Saved meal name');
      expect(meals['calories_kcal'], 222.25);
      expect(meals['calendar_date'], '2026-12-10');
      expect(
        (_readJson(archive, 'weight_records.json') as List).single['weight_kg'],
        72.25,
      );
      final session =
          (_readJson(archive, 'workout_sessions.json') as List).single as Map;
      expect(session['source_template_id'], 'template-1');
      expect(session['started_at'], '2026-12-10T12:34:56Z');
      final cardioRows = (_readJson(archive, 'cardio_activities.json') as List)
          .cast<Map>();
      expect(cardioRows, hasLength(3));
      final cardio = cardioRows.first;
      expect(cardio['activity_at'], '2026-12-10T12:34:56Z');
      expect(cardio['distance_km'], 3.25);
      expect(cardio['exercise_id'], '123e4567-e89b-42d3-a456-426614174055');
      expect(cardio['exercise_source'], 'custom');
      expect(cardio['exercise_owner_id'], owner);
      expect(cardio['exercise_name_snapshot'], 'Morning Stair Run');
      final builtInCardio = cardioRows[1];
      expect(builtInCardio['exercise_id'], 'stationary_bike');
      expect(builtInCardio['exercise_source'], 'built_in');
      expect(builtInCardio['exercise_owner_id'], isNull);
      expect(builtInCardio['exercise_name_snapshot'], 'Stationary Bike');
      final legacyCardio = cardioRows[2];
      expect(legacyCardio['activity_type_id'], 'other');
      expect(legacyCardio['exercise_id'], isNull);
      expect(legacyCardio['exercise_source'], isNull);
      expect(legacyCardio['exercise_owner_id'], isNull);
      expect(legacyCardio['exercise_name_snapshot'], isNull);
      final readme = utf8.decode(
        archive.findFile('README.md')!.content as List<int>,
      );
      expect(readme, contains('exercise_name_snapshot'));
      expect(readme, contains('exercise_source'));
      final manifest = _readJson(archive, 'manifest.json') as Map;
      expect(manifest['complete'], isTrue);
      final empty = (manifest['categories'] as List).cast<Map>().singleWhere(
        (row) => row['category'] == 'profiles',
      );
      expect(empty['status'], 'empty');
    },
  );

  test(
    'marks failed category unavailable rather than empty and omits credentials',
    () async {
      final gateway = _FakeGateway(owner)..failedTables.add('profiles');
      final result = await PersonalDataExportService(gateway).export(owner);
      final archive = ZipDecoder().decodeBytes(result.archiveBytes);
      final manifest = _readJson(archive, 'manifest.json') as Map;
      expect(result.isComplete, isFalse);
      expect(result.unavailableCategories, contains('profiles'));
      final status = (manifest['categories'] as List).cast<Map>().singleWhere(
        (row) => row['category'] == 'profiles',
      );
      expect(status['status'], 'unavailable');
      expect(status.containsKey('record_count'), isFalse);
      final archiveText = archive.files
          .where((file) => file.isFile)
          .map((file) => utf8.decode(file.content as List<int>))
          .join('\n');
      expect(archiveText, isNot(contains('access_token')));
      expect(archiveText, isNot(contains('refresh_token')));
      expect(archiveText, isNot(contains('password')));
      expect(archiveText, isNot(contains('service_role')));
    },
  );

  test(
    'private photo export contains bytes but not storage paths or public URLs',
    () async {
      final gateway = _FakeGateway(owner)
        ..rows['progress_photos'] = [
          {
            'id': 'photo-1',
            'owner_user_id': owner,
            'storage_object_path': '$owner/photo-1.jpg',
            'capture_date': '2026-12-01',
            'mime_type': 'image/jpeg',
            'file_size_bytes': 3,
          },
        ];
      final downloadedBytes = Uint8List.fromList([1, 2, 3]);
      gateway.photoBytes['$owner/photo-1.jpg'] = downloadedBytes;
      final result = await PersonalDataExportService(gateway).export(owner);
      final archive = ZipDecoder().decodeBytes(result.archiveBytes);
      final metadata =
          (_readJson(archive, 'progress_photos.json') as List).single as Map;
      expect(metadata['file'], 'photos/photo-1.jpg');
      expect(metadata.containsKey('storage_object_path'), isFalse);
      expect(archive.findFile('photos/photo-1.jpg')?.content, [1, 2, 3]);
      expect(downloadedBytes, [0, 0, 0]);
      final allText = archive.files
          .where((file) => file.isFile && file.name.endsWith('.json'))
          .map((file) => utf8.decode(file.content as List<int>))
          .join('\n');
      expect(allText, isNot(contains('$owner/photo-1.jpg')));
      expect(allText, isNot(contains('https://')));
      expect(archive.findFile('README.md'), isNotNull);
      expect(archive.findFile('manifest.json'), isNotNull);
    },
  );

  test('account switch during a pending page invalidates export', () async {
    final gateway = _FakeGateway(owner);
    final pending = Completer<List<Map<String, dynamic>>>();
    gateway.pendingTable = 'profiles';
    gateway.pending = pending;
    final future = PersonalDataExportService(gateway).export(owner);
    gateway.currentUserId = '123e4567-e89b-42d3-a456-426614174001';
    gateway.identityRevision++;
    pending.complete([]);
    await expectLater(future, throwsA(isA<PersonalDataIdentityChanged>()));
  });

  test('cancellation does not return partial account data', () async {
    final gateway = _FakeGateway(owner);
    final cancellation = PersonalDataExportCancellation();
    gateway.beforeReturn = cancellation.cancel;
    await expectLater(
      PersonalDataExportService(gateway)
          .export(owner, cancellation: cancellation),
      throwsA(isA<PersonalDataExportCancelled>()),
    );
  });

  test(
    'exports unmodifiable Uint8List photo bytes without failing zeroing',
    () async {
      final gateway = _FakeGateway(owner)
        ..rows['progress_photos'] = [
          {
            'id': 'photo-ro',
            'owner_user_id': owner,
            'storage_object_path': '$owner/photo-ro.png',
            'capture_date': '2026-12-01',
            'mime_type': 'image/png',
            'file_size_bytes': 3,
          },
        ];
      gateway.photoBytes['$owner/photo-ro.png'] = Uint8List.fromList([4, 5, 6])
          .asUnmodifiableView();

      final result = await PersonalDataExportService(gateway).export(owner);
      final archive = ZipDecoder().decodeBytes(result.archiveBytes);
      expect(result.isComplete, isTrue);
      expect(archive.findFile('photos/photo-ro.png')?.content, [4, 5, 6]);
    },
  );

  test(
    'exports Phase 2 custom_exercises parity fields and legacy null fields accurately',
    () async {
      final gateway = _FakeGateway(owner)
        ..rows['custom_exercises'] = [
          {
            'id': '223e4567-e89b-42d3-a456-426614174011',
            'user_id': owner,
            'name': 'Incline Cable Fly',
            'category_id': 'chest',
            'description': 'Controlled upper-chest fly.',
            'instructions': ['Set bench incline.', 'Bring handles together.'],
            'primary_muscles': ['Upper Chest'],
            'secondary_muscles': ['Front Deltoids'],
            'primary_muscle_groups': ['upper_chest'],
            'secondary_muscle_groups': ['anterior_deltoids'],
            'equipment': ['cable_machine', 'bench'],
            'difficulty': 'intermediate',
            'exercise_type': 'strength',
            'default_load_type': 'mass',
            'default_load_basis': 'per_hand',
            'default_rest_seconds': 90,
            'safety_tips': ['Keep a slight bend in your elbows.'],
            'common_mistakes': ['Overstretching the shoulders at the bottom.'],
          },
          {
            'id': '223e4567-e89b-42d3-a456-426614174012',
            'user_id': owner,
            'name': 'Easy Trail Jog',
            'category_id': 'cardio',
            'description': 'Aerobic trail jog.',
            'instructions': [],
            'primary_muscles': [],
            'secondary_muscles': [],
            'primary_muscle_groups': null,
            'secondary_muscle_groups': null,
            'equipment': [],
            'difficulty': 'beginner',
            'exercise_type': 'cardio',
            'default_load_type': null,
            'default_load_basis': null,
            'default_rest_seconds': null,
            'safety_tips': [],
            'common_mistakes': [],
          },
        ];

      final result = await PersonalDataExportService(gateway).export(owner);
      final archive = ZipDecoder().decodeBytes(result.archiveBytes);
      final exported = (_readJson(archive, 'custom_exercises.json') as List)
          .cast<Map>();
      expect(exported, hasLength(2));
      expect(exported.first['default_rest_seconds'], 90);
      expect(exported.first['default_load_type'], 'mass');
      expect(exported.first['default_load_basis'], 'per_hand');
      expect(exported.first['primary_muscle_groups'], ['upper_chest']);
      expect(exported.first['secondary_muscle_groups'], ['anterior_deltoids']);
      expect(exported.first['safety_tips'], [
        'Keep a slight bend in your elbows.',
      ]);
      expect(exported.first['common_mistakes'], [
        'Overstretching the shoulders at the bottom.',
      ]);
      expect(exported[1]['default_rest_seconds'], isNull);
      expect(exported[1]['primary_muscle_groups'], isNull);
      expect(exported[1]['safety_tips'], isEmpty);
    },
  );

  test(
    'includes path-free local custom exercise video metadata and marks binaries excluded',
    () async {
      const exerciseId = '223e4567-e89b-42d3-a456-426614174011';
      const mediaId = '323e4567-e89b-42d3-a456-426614174099';
      final gateway = _FakeGateway(owner)
        ..rows['custom_exercises'] = [
          {
            'id': exerciseId,
            'user_id': owner,
            'name': 'Incline Cable Fly',
            'category_id': 'chest',
            'description': 'Controlled upper-chest fly.',
          },
        ];

      final result = await PersonalDataExportService(
        gateway,
        loadLocalExerciseMedia: (ownerId) async {
          expect(ownerId, owner);
          return {
            exerciseId: {
              'exercise_id': exerciseId,
              'media_id': mediaId,
              'file_name': 'incline_fly.mp4',
              'mime_type': 'video/mp4',
              'file_size_bytes': 1048576,
              'created_at': '2026-06-15T12:00:00.000Z',
              'storage_scope': 'device_local',
              'video_binary_included': false,
              'export_note':
                  'Metadata only. Device-local video files remain on the device and are not included in this ZIP archive.',
            },
          };
        },
      ).export(owner);

      final archive = ZipDecoder().decodeBytes(result.archiveBytes);
      expect(personalDataCategories.length, 20);

      final customExercises = (_readJson(archive, 'custom_exercises.json') as List)
          .cast<Map>();
      final videoMeta = customExercises.single['local_video_metadata'] as Map;
      expect(videoMeta['media_id'], mediaId);
      expect(videoMeta['file_name'], 'incline_fly.mp4');
      expect(videoMeta['video_binary_included'], isFalse);
      expect(videoMeta.containsKey('relative_path'), isFalse);

      final mediaIndex =
          _readJson(archive, 'local_custom_exercise_media.json') as Map;
      expect(mediaIndex['storage_scope'], 'device_local');
      expect(mediaIndex['video_binaries_included'], isFalse);
      final records = (mediaIndex['records'] as List).cast<Map>();
      expect(records, hasLength(1));
      expect(records.single['exercise_id'], exerciseId);
      expect(records.single['media_id'], mediaId);
      expect(records.single['video_binary_included'], isFalse);
      expect(records.single.containsKey('relative_path'), isFalse);

      final readme = utf8.decode(
        archive.findFile('README.md')!.content as List<int>,
      );
      expect(readme, contains('local_custom_exercise_media.json'));
      expect(readme, contains('NOT included in this ZIP archive'));
      expect(readme, contains('not a backup of local video files'));
    },
  );
}

Object? _readJson(Archive archive, String fileName) =>
    jsonDecode(utf8.decode(archive.findFile(fileName)!.content as List<int>));

class _FakeGateway implements PersonalDataExportGateway {
  _FakeGateway(this.currentUserId);
  @override
  String? currentUserId;
  @override
  int identityRevision = 0;
  @override
  String? accountEmail = 'person@example.invalid';
  @override
  String? accountCreatedAt = '2026-01-01T00:00:00Z';
  @override
  String? accountDisplayName = 'Test Person';
  final Map<String, List<Map<String, dynamic>>> rows = {};
  final Set<String> failedTables = {};
  final Map<String, List<int>> photoBytes = {};
  String? pendingTable;
  Completer<List<Map<String, dynamic>>>? pending;
  void Function()? beforeReturn;

  @override
  Future<List<Map<String, dynamic>>> listOwnedRows({
    required String table,
    required String ownerColumn,
    required String ownerId,
    required int offset,
    required int limit,
  }) async {
    expect(ownerId, currentUserId);
    if (failedTables.contains(table)) throw Exception('sanitized by service');
    final currentPending = pendingTable == table ? pending : null;
    if (currentPending != null) return currentPending.future;
    beforeReturn?.call();
    return (rows[table] ?? []).skip(offset).take(limit).toList();
  }

  @override
  Future<List<int>> downloadPrivatePhoto(String storagePath) async =>
      photoBytes[storagePath] ?? <int>[];
}
