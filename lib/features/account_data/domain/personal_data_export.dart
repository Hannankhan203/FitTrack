import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

const personalDataCategories =
    <({String name, String table, String ownerColumn})>[
      (name: 'profiles', table: 'profiles', ownerColumn: 'user_id'),
      (
        name: 'fitness_profiles',
        table: 'fitness_profiles',
        ownerColumn: 'user_id',
      ),
      (
        name: 'fitness_targets',
        table: 'fitness_targets',
        ownerColumn: 'user_id',
      ),
      (
        name: 'custom_exercises',
        table: 'custom_exercises',
        ownerColumn: 'user_id',
      ),
      (
        name: 'workout_templates',
        table: 'workout_templates',
        ownerColumn: 'owner_user_id',
      ),
      (
        name: 'workout_template_exercises',
        table: 'workout_template_exercises',
        ownerColumn: 'owner_user_id',
      ),
      (
        name: 'workout_sessions',
        table: 'workout_sessions',
        ownerColumn: 'owner_user_id',
      ),
      (
        name: 'workout_session_exercises',
        table: 'workout_session_exercises',
        ownerColumn: 'owner_user_id',
      ),
      (
        name: 'workout_sets',
        table: 'workout_sets',
        ownerColumn: 'owner_user_id',
      ),
      (
        name: 'cardio_activities',
        table: 'cardio_activities',
        ownerColumn: 'owner_user_id',
      ),
      (
        name: 'daily_step_records',
        table: 'daily_step_records',
        ownerColumn: 'owner_user_id',
      ),
      (
        name: 'daily_step_goals',
        table: 'daily_step_goals',
        ownerColumn: 'user_id',
      ),
      (name: 'custom_foods', table: 'food_items', ownerColumn: 'owner_user_id'),
      (
        name: 'meal_entries',
        table: 'meal_entries',
        ownerColumn: 'owner_user_id',
      ),
      (
        name: 'nutrition_daily_goals',
        table: 'nutrition_daily_goals',
        ownerColumn: 'user_id',
      ),
      (
        name: 'hydration_entries',
        table: 'hydration_entries',
        ownerColumn: 'user_id',
      ),
      (
        name: 'hydration_daily_goals',
        table: 'hydration_daily_goals',
        ownerColumn: 'user_id',
      ),
      (
        name: 'weight_records',
        table: 'weight_records',
        ownerColumn: 'owner_user_id',
      ),
      (
        name: 'weight_goals',
        table: 'weight_goals',
        ownerColumn: 'owner_user_id',
      ),
      (
        name: 'progress_photos',
        table: 'progress_photos',
        ownerColumn: 'owner_user_id',
      ),
    ];

abstract interface class PersonalDataExportGateway {
  String? get currentUserId;
  int get identityRevision;
  String? get accountEmail;
  String? get accountCreatedAt;
  String? get accountDisplayName;
  Future<List<Map<String, dynamic>>> listOwnedRows({
    required String table,
    required String ownerColumn,
    required String ownerId,
    required int offset,
    required int limit,
  });
  Future<List<int>> downloadPrivatePhoto(String storagePath);
}

class ExportCategoryStatus {
  const ExportCategoryStatus({
    required this.category,
    required this.count,
    this.available = true,
  });
  final String category;
  final int? count;
  final bool available;
  Map<String, Object?> toJson() => {
    'category': category,
    'status': available ? (count == 0 ? 'empty' : 'exported') : 'unavailable',
    if (count != null) 'record_count': count,
  };
}

class PersonalDataExport {
  const PersonalDataExport(
    this.archiveBytes, {
    required this.isComplete,
    required this.unavailableCategories,
  });
  final List<int> archiveBytes;
  final bool isComplete;
  final List<String> unavailableCategories;
}

/// Optional loader returning portable, path-free metadata for device-local
/// custom exercise video attachments owned by [ownerUserId], keyed by
/// lowercase exercise ID.
typedef LocalExerciseMediaExportLoader =
    Future<Map<String, Map<String, Object?>>> Function(String ownerUserId);

class PersonalDataExportService {
  const PersonalDataExportService(
    this._gateway, {
    this.loadLocalExerciseMedia,
  });
  final PersonalDataExportGateway _gateway;
  final LocalExerciseMediaExportLoader? loadLocalExerciseMedia;

  Future<PersonalDataExport> export(
    String expectedUserId, {
    PersonalDataExportCancellation? cancellation,
    void Function(int completedCategories, int totalCategories)? onProgress,
  }) async {
    final userId = _gateway.currentUserId;
    if (userId == null || userId != expectedUserId) {
      throw const PersonalDataIdentityChanged();
    }
    final revision = _gateway.identityRevision;
    void guard() {
      if (cancellation?.isCancelled ?? false) {
        throw const PersonalDataExportCancelled();
      }
      if (_gateway.currentUserId != expectedUserId ||
          _gateway.identityRevision != revision) {
        throw const PersonalDataIdentityChanged();
      }
    }

    final files = <String, List<int>>{};
    final statuses = <ExportCategoryStatus>[];
    final unavailable = <String>[];
    final photoObjects = <Map<String, Object?>>[];
    final transientBuffers = <Uint8List>[];
    final transientRows = <Map<String, dynamic>>[];
    void addFile(String name, List<int> contents) {
      final owned = Uint8List.fromList(contents);
      files[name] = owned;
      transientBuffers.add(owned);
    }

    try {
      for (
        var categoryIndex = 0;
        categoryIndex < personalDataCategories.length;
        categoryIndex++
      ) {
        final category = personalDataCategories[categoryIndex];
        guard();
        try {
          final rows = <Map<String, dynamic>>[];
          var offset = 0;
          while (true) {
            final page = await _gateway.listOwnedRows(
              table: category.table,
              ownerColumn: category.ownerColumn,
              ownerId: expectedUserId,
              offset: offset,
              limit: 500,
            );
            guard();
            rows.addAll(page);
            transientRows.addAll(page);
            if (page.length < 500) break;
            offset += page.length;
          }

          if (category.name == 'progress_photos') {
            final portableRows = <Map<String, Object?>>[];
            final categoryPhotos = <Map<String, Object?>>[];
            for (final row in rows) {
              guard();
              final id = row['id']?.toString() ?? 'photo';
              final path = row.remove('storage_object_path')?.toString();
              final ext = switch (row['mime_type']) {
                'image/png' => 'png',
                'image/webp' => 'webp',
                _ => 'jpg',
              };
              final name = 'photos/$id.$ext';
              final portable = Map<String, Object?>.from(row)..['file'] = name;
              portableRows.add(portable);
              if (path == null) throw const _PersonalDataExportException();
              final bytes = await _gateway.downloadPrivatePhoto(path);
              final privateBytes = Uint8List.fromList(bytes);
              transientBuffers.add(privateBytes);
              _zeroIfMutable(bytes);
              guard();
              categoryPhotos.add({'path': name, 'contents': privateBytes});
            }
            addFile(
              'progress_photos.json',
              utf8.encode(
                const JsonEncoder.withIndent('  ').convert(portableRows),
              ),
            );
            photoObjects.addAll(categoryPhotos);
            statuses.add(
              ExportCategoryStatus(category: category.name, count: rows.length),
            );
          } else if (category.name == 'custom_exercises' &&
              loadLocalExerciseMedia != null) {
            final localMediaByExercise = await loadLocalExerciseMedia!(
              expectedUserId,
            );
            guard();
            final enrichedRows = <Map<String, Object?>>[];
            for (final row in rows) {
              final copy = Map<String, Object?>.from(row);
              final rawId = row['id']?.toString().toLowerCase();
              final localMeta = rawId == null
                  ? null
                  : localMediaByExercise[rawId];
              if (localMeta != null) {
                copy['local_video_metadata'] = Map<String, Object?>.from(
                  localMeta,
                );
              }
              enrichedRows.add(copy);
            }
            addFile(
              '${category.name}.json',
              utf8.encode(
                const JsonEncoder.withIndent('  ').convert(enrichedRows),
              ),
            );
            if (localMediaByExercise.isNotEmpty) {
              addFile(
                'local_custom_exercise_media.json',
                utf8.encode(
                  const JsonEncoder.withIndent('  ').convert({
                    'storage_scope': 'device_local',
                    'video_binaries_included': false,
                    'note':
                        'Metadata only. Device-local custom exercise video files remain on this device and are not included in this ZIP archive.',
                    'records': localMediaByExercise.values.toList(
                      growable: false,
                    ),
                  }),
                ),
              );
            }
            statuses.add(
              ExportCategoryStatus(category: category.name, count: rows.length),
            );
          } else {
            addFile(
              '${category.name}.json',
              utf8.encode(const JsonEncoder.withIndent('  ').convert(rows)),
            );
            statuses.add(
              ExportCategoryStatus(category: category.name, count: rows.length),
            );
          }
        } on PersonalDataIdentityChanged {
          rethrow;
        } on PersonalDataExportCancelled {
          rethrow;
        } on AssertionError {
          rethrow;
        } on Object {
          unavailable.add(category.name);
          statuses.add(
            ExportCategoryStatus(
              category: category.name,
              count: null,
              available: false,
            ),
          );
        }
        onProgress?.call(categoryIndex + 1, personalDataCategories.length);
      }
      guard();
      statuses.insert(
        0,
        const ExportCategoryStatus(category: 'auth_identity', count: 1),
      );
      addFile(
        'manifest.json',
        utf8.encode(
          const JsonEncoder.withIndent('  ').convert({
            'format': 'fittrack-personal-data-zip-v1',
            'generated_at': DateTime.now().toUtc().toIso8601String(),
            'account': {
              'email': _gateway.accountEmail,
              'display_name': _gateway.accountDisplayName,
              'created_at': _gateway.accountCreatedAt,
            },
            'complete': unavailable.isEmpty,
            'categories': statuses.map((value) => value.toJson()).toList(),
          }),
        ),
      );
      addFile(
        'README.md',
        utf8.encode(
          'FitTrack personal data export. Dates retain their stored date-only or timestamp form.\n'
          'Each successfully exported table category is a separate JSON file named for that category; Auth identity fields are in the manifest account object. Database IDs and timestamps are preserved. Profiles store height in cm and weight in kg; cardio distance is km, hydration is ml, and meal quantities/macronutrients use grams. Date-only database fields remain date-only strings.\n'
          'Workout links use source_template_id, template_id, session_id, and session_exercise_id in their respective records. Meal entries preserve their saved food_name_snapshot and nutrient values; they are not recomputed from current food records. Cardio activities preserve optional exercise_id, exercise_source, exercise_owner_id, and exercise_name_snapshot values; historical names are not recomputed from current exercise records.\n'
          'Built-in exercise and food catalogs and derived analytics are not account-owned data and are omitted. Device-local appearance preferences and feature-specific local notification and tracking settings are stored on this device and are omitted.\n'
          'Progress photo metadata includes a `file` path for safely retrieved image files in the `photos/` folder. No Storage URL or raw Storage object path is included.\n'
          'Custom exercises with device-local video attachments include only portable attachment metadata (`local_video_metadata` in `custom_exercises.json` and `local_custom_exercise_media.json` when present). Local video binaries and device filesystem paths are NOT included in this ZIP archive; this export is not a backup of local video files.\n'
          'A category marked unavailable failed to export; it must not be interpreted as empty.',
        ),
      );
      for (final photo in photoObjects) {
        files[photo['path']! as String] = photo['contents']! as List<int>;
      }
      final archive = Archive();
      for (final file in files.entries) {
        archive.addFile(ArchiveFile(file.key, file.value.length, file.value));
      }
      final encoded = ZipEncoder().encode(archive);
      if (encoded == null) throw const _PersonalDataExportException();
      return PersonalDataExport(
        encoded,
        isComplete: unavailable.isEmpty,
        unavailableCategories: List.unmodifiable(unavailable),
      );
    } finally {
      for (final bytes in transientBuffers) {
        bytes.fillRange(0, bytes.length, 0);
      }
      files.clear();
      photoObjects.clear();
      for (final row in transientRows) {
        row.clear();
      }
      transientRows.clear();
      statuses.clear();
      unavailable.clear();
    }
  }
}

class PersonalDataIdentityChanged implements Exception {
  const PersonalDataIdentityChanged();
}

class PersonalDataExportCancellation {
  bool isCancelled = false;
  void cancel() => isCancelled = true;
}

class PersonalDataExportCancelled implements Exception {
  const PersonalDataExportCancelled();
}

class _PersonalDataExportException implements Exception {
  const _PersonalDataExportException();
}

void _zeroIfMutable(List<int> bytes) {
  if (bytes is! Uint8List || bytes.isEmpty) return;
  try {
    bytes.fillRange(0, bytes.length, 0);
  } on UnsupportedError {
    // Unmodifiable byte views cannot be overwritten in place.
  }
}
