import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'personal_data_export.dart';
import 'personal_data_report_common.dart';

abstract final class PersonalDataRestoreLimits {
  static const maxCompressedBytes = 50 * 1024 * 1024;
  static const maxUncompressedBytes = 100 * 1024 * 1024;
  static const maxEntryBytes = 10 * 1024 * 1024;
  static const maxEntries = 500;
  static const maxCompressionRatio = 100;
  static const maxPhotoBytes = 10485760;
}

final _uuidPattern = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
);
final _lowercaseUuidV4Pattern = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
);
final _knownCategoryNames = {for (final c in personalDataCategories) c.name};

abstract interface class PersonalDataRestoreGateway {
  String? get currentUserId;
  int get identityRevision;
  String? get accountEmail;

  /// Uploads a verified progress photo to the private bucket for the signed-in
  /// user with `upsert: false`. Returns `true` if a new object was created, or
  /// `false` if an object already existed at [storagePath] (so rollback never
  /// deletes pre-existing user photos).
  Future<bool> uploadPrivatePhoto({
    required String storagePath,
    required Uint8List bytes,
    required String mimeType,
  });

  /// Deletes a photo uploaded during the current restore attempt on rollback.
  Future<void> deletePrivatePhoto(String storagePath);

  /// Calls the single transactional PostgreSQL restore RPC.
  Future<Map<String, dynamic>> restorePersonalDataRpc({
    required Map<String, List<Map<String, dynamic>>> payload,
    String mode = 'skip_existing',
  });

  Future<void> onRestoreCompleted(String ownerUserId);
}

class VerifiedBackupPhoto {
  VerifiedBackupPhoto({
    required this.photoId,
    required this.mimeType,
    required this.extension,
    required this._bytes,
  });

  final String photoId;
  final String mimeType;
  final String extension;
  final Uint8List _bytes;

  Uint8List get bytes => _bytes;

  void zeroBytes() {
    if (_bytes.isNotEmpty) {
      _bytes.fillRange(0, _bytes.length, 0);
    }
  }
}

class PersonalDataBackupValidationResult {
  const PersonalDataBackupValidationResult({
    required this.isValid,
    required this.accountMismatch,
    required this.isComplete,
    required this.categoryCounts,
    required this.unavailableCategories,
    required this.warnings,
    required this.errors,
    this.sourceEmail,
    this.sourceDisplayName,
    this.generatedAt,
    this.payload = const {},
    this.photos = const [],
  });

  final bool isValid;
  final bool accountMismatch;
  final bool isComplete;
  final String? sourceEmail;
  final String? sourceDisplayName;
  final String? generatedAt;
  final Map<String, int> categoryCounts;
  final List<String> unavailableCategories;
  final List<String> warnings;
  final List<String> errors;
  final Map<String, List<Map<String, dynamic>>> payload;
  final List<VerifiedBackupPhoto> photos;

  bool get canRestore => isValid && !accountMismatch;

  int get totalRecordCount =>
      categoryCounts.values.fold<int>(0, (sum, count) => sum + count);

  void disposeBuffers() {
    for (final photo in photos) {
      photo.zeroBytes();
    }
  }
}

class PersonalDataRestoreCategoryResult {
  const PersonalDataRestoreCategoryResult({
    required this.category,
    required this.inserted,
    required this.skipped,
  });

  final String category;
  final int inserted;
  final int skipped;
}

class PersonalDataRestoreResult {
  const PersonalDataRestoreResult({
    required this.categories,
    required this.photosUploaded,
    required this.warnings,
  });

  final List<PersonalDataRestoreCategoryResult> categories;
  final int photosUploaded;
  final List<String> warnings;

  int get totalInserted =>
      categories.fold<int>(0, (sum, item) => sum + item.inserted);
  int get totalSkipped =>
      categories.fold<int>(0, (sum, item) => sum + item.skipped);
}

class PersonalDataRestoreValidationException implements Exception {
  const PersonalDataRestoreValidationException(this.message);
  final String message;

  @override
  String toString() => message;
}

class PersonalDataRestoreFailure implements Exception {
  const PersonalDataRestoreFailure(this.message, {this.compensationWarning});
  final String message;
  final String? compensationWarning;

  @override
  String toString() => message;
}

/// Validates a `fittrack-personal-data-zip-v1` backup strictly before any
/// database or Storage writes occur.
PersonalDataBackupValidationResult validatePersonalDataBackupArchive(
  List<int> zipBytes, {
  String? currentAccountEmail,
}) {
  final errors = <String>[];
  final warnings = <String>[];
  final categoryCounts = <String, int>{};
  final unavailable = <String>[];
  final payload = <String, List<Map<String, dynamic>>>{};
  final verifiedPhotos = <VerifiedBackupPhoto>[];

  PersonalDataBackupValidationResult fail(String message) {
    for (final photo in verifiedPhotos) {
      photo.zeroBytes();
    }
    errors.add(message);
    return PersonalDataBackupValidationResult(
      isValid: false,
      accountMismatch: false,
      isComplete: false,
      categoryCounts: Map.unmodifiable(categoryCounts),
      unavailableCategories: List.unmodifiable(unavailable),
      warnings: List.unmodifiable(warnings),
      errors: List.unmodifiable(errors),
    );
  }

  if (zipBytes.isEmpty) {
    return fail('The selected backup file is empty.');
  }
  if (zipBytes.length > PersonalDataRestoreLimits.maxCompressedBytes) {
    return fail(
      'The selected backup archive exceeds the maximum allowed size (50 MB).',
    );
  }

  final Archive archive;
  try {
    archive = ZipDecoder().decodeBytes(zipBytes);
  } on Object {
    return fail('The selected file is not a valid ZIP archive.');
  }

  if (archive.files.isEmpty) {
    return fail('The selected ZIP archive contains no files.');
  }
  if (archive.files.length > PersonalDataRestoreLimits.maxEntries) {
    return fail('The selected ZIP archive contains too many entries.');
  }

  final entries = <String, ArchiveFile>{};
  var totalUncompressed = 0;

  for (final file in archive.files) {
    final name = file.name;
    if (!_isSafeArchiveEntryName(name)) {
      return fail('The backup archive contains an unsafe file path.');
    }
    // Reject symlinks (POSIX mode 0120000) and non-file entries.
    final isSymlink = (file.mode & 0xF000) == 0xA000;
    if (isSymlink) {
      return fail(
        'The backup archive contains a symbolic link, which is not allowed.',
      );
    }
    if (!file.isFile) {
      continue;
    }
    if (entries.containsKey(name)) {
      return fail('The backup archive contains duplicate entries for "$name".');
    }

    final size = file.size;
    if (size < 0 || size > PersonalDataRestoreLimits.maxEntryBytes) {
      return fail(
        'An archive entry ("$name") exceeds the maximum file size limit.',
      );
    }
    totalUncompressed += size;
    if (totalUncompressed > PersonalDataRestoreLimits.maxUncompressedBytes) {
      return fail(
        'The backup archive exceeds the maximum uncompressed size (100 MB).',
      );
    }

    final content = file.content;
    if (content is! List<int>) {
      return fail('Unable to read archive entry "$name".');
    }
    if (content.length > PersonalDataRestoreLimits.maxEntryBytes) {
      return fail(
        'An archive entry ("$name") exceeds the maximum file size limit.',
      );
    }
    entries[name] = file;
  }

  if (zipBytes.isNotEmpty &&
      totalUncompressed > 1024 * 1024 &&
      totalUncompressed / zipBytes.length >
          PersonalDataRestoreLimits.maxCompressionRatio) {
    return fail('The backup archive compression ratio exceeds safe limits.');
  }

  final manifestFile = entries['manifest.json'];
  if (manifestFile == null) {
    return fail('Missing manifest.json in backup archive.');
  }

  final Map<String, dynamic> manifest;
  try {
    final decoded = jsonDecode(utf8.decode(manifestFile.content as List<int>));
    if (decoded is! Map) {
      return fail('manifest.json must contain a JSON object.');
    }
    manifest = Map<String, dynamic>.from(decoded);
  } on Object {
    return fail('manifest.json is malformed or not valid UTF-8 JSON.');
  }

  if (manifest['format'] != 'fittrack-personal-data-zip-v1') {
    return fail(
      'Unsupported backup format. Only fittrack-personal-data-zip-v1 archives are supported.',
    );
  }

  final generatedAt = manifest['generated_at']?.toString();
  if (generatedAt == null || DateTime.tryParse(generatedAt) == null) {
    return fail('manifest.json is missing a valid generated_at timestamp.');
  }

  final isComplete = manifest['complete'];
  if (isComplete is! bool) {
    return fail('manifest.json is missing a valid complete flag.');
  }
  if (!isComplete) {
    warnings.add(
      'This backup is marked partial. Unavailable categories cannot be restored.',
    );
  }

  final accountRaw = manifest['account'];
  if (accountRaw is! Map) {
    return fail('manifest.json is missing the account section.');
  }
  final sourceEmail = _nonEmptyString(accountRaw['email']);
  final sourceDisplayName = _nonEmptyString(accountRaw['display_name']);

  final normalizedSource = sourceEmail?.trim().toLowerCase();
  final normalizedCurrent = currentAccountEmail?.trim().toLowerCase();
  final accountMismatch =
      normalizedSource != null &&
      normalizedCurrent != null &&
      normalizedSource != normalizedCurrent;
  if (accountMismatch) {
    warnings.add(
      'This backup belongs to $sourceEmail, which does not match your currently signed-in account ($currentAccountEmail). Restore is blocked to prevent cross-account mixing.',
    );
  }

  final categoriesRaw = manifest['categories'];
  if (categoriesRaw is! List) {
    return fail('manifest.json is missing a valid categories list.');
  }

  final seenManifestCategories = <String>{};
  final referencedPhotoPaths = <String>{};

  for (final item in categoriesRaw) {
    if (item is! Map) {
      return fail('manifest.json contains an invalid category entry.');
    }
    final categoryName = item['category']?.toString();
    final status = item['status']?.toString();
    if (categoryName == null || categoryName.isEmpty) {
      return fail('manifest.json contains a category entry without a name.');
    }
    if (!seenManifestCategories.add(categoryName)) {
      return fail(
        'manifest.json lists category "$categoryName" more than once.',
      );
    }
    if (categoryName == 'auth_identity') {
      continue;
    }
    if (!_knownCategoryNames.contains(categoryName)) {
      return fail('Unsupported category in manifest.json: "$categoryName".');
    }
    if (status == 'unavailable') {
      unavailable.add(categoryName);
      continue;
    }
    if (status != 'exported' && status != 'empty') {
      return fail(
        'Invalid status "$status" for category "$categoryName" in manifest.json.',
      );
    }

    final expectedCount = item['record_count'];
    if (expectedCount is! int || expectedCount < 0) {
      return fail('Invalid record_count for category "$categoryName".');
    }

    final fileName = '$categoryName.json';
    final entry = entries[fileName];
    if (entry == null) {
      return fail('Missing data file "$fileName" referenced in manifest.json.');
    }

    final List<Map<String, dynamic>> rows;
    try {
      final decoded = jsonDecode(utf8.decode(entry.content as List<int>));
      if (decoded is! List) {
        return fail('"$fileName" must contain a JSON array.');
      }
      rows = <Map<String, dynamic>>[];
      for (final row in decoded) {
        if (row is! Map) {
          return fail('"$fileName" contains a non-object record.');
        }
        rows.add(Map<String, dynamic>.from(row));
      }
    } on Object {
      return fail('"$fileName" is malformed or not valid UTF-8 JSON.');
    }

    if (rows.length != expectedCount) {
      return fail(
        '"$fileName" contains ${rows.length} record(s), but manifest.json expects $expectedCount.',
      );
    }

    final validationError = _validateCategoryRows(
      categoryName: categoryName,
      rows: rows,
    );
    if (validationError != null) {
      return fail(validationError);
    }

    // Handle special category filtering before staging RPC payload.
    final List<Map<String, dynamic>> stagedRows;
    if (categoryName == 'custom_foods') {
      stagedRows = rows.where((r) => r['is_built_in'] != true).toList();
      final skippedBuiltIn = rows.length - stagedRows.length;
      if (skippedBuiltIn > 0) {
        warnings.add(
          '$skippedBuiltIn built-in food record(s) in custom_foods.json will be skipped.',
        );
      }
    } else if (categoryName == 'tracking_schedule_preferences') {
      stagedRows = rows;
      final nonTraining = rows
          .where((r) => r['category']?.toString() != 'training')
          .length;
      if (nonTraining > 0) {
        warnings.add(
          '$nonTraining legacy non-training tracking schedule row(s) are read-only under current database rules and will be skipped.',
        );
      }
    } else if (categoryName == 'progress_photos') {
      stagedRows = <Map<String, dynamic>>[];
      for (final row in rows) {
        final id = row['id']?.toString();
        final mime = row['mime_type']?.toString();
        final file = row['file']?.toString();
        final declaredSize = row['file_size_bytes'];
        if (id == null || !_lowercaseUuidV4Pattern.hasMatch(id)) {
          return fail(
            'progress_photos.json contains an invalid photo ID (must be lowercase UUIDv4).',
          );
        }
        final ext = _extensionForPhotoMime(mime);
        if (ext == null) {
          return fail(
            'progress_photos.json contains an unsupported MIME type.',
          );
        }
        final expectedPath = 'photos/$id.$ext';
        if (file != expectedPath) {
          return fail(
            'progress_photos.json references an unexpected file path "$file".',
          );
        }
        if (declaredSize is! int ||
            declaredSize < 1 ||
            declaredSize > PersonalDataRestoreLimits.maxPhotoBytes) {
          return fail(
            'progress_photos.json contains an invalid file_size_bytes value.',
          );
        }
        final photoEntry = entries[expectedPath];
        if (photoEntry == null) {
          return fail(
            'Missing progress photo file "$expectedPath" in backup archive.',
          );
        }
        final rawBytes = photoEntry.content as List<int>;
        if (rawBytes.length != declaredSize ||
            rawBytes.isEmpty ||
            rawBytes.length > PersonalDataRestoreLimits.maxPhotoBytes) {
          return fail(
            'Progress photo "$expectedPath" size does not match metadata.',
          );
        }
        final photoBytes = Uint8List.fromList(rawBytes);
        if (!_matchesImageSignature(photoBytes, mime!)) {
          photoBytes.fillRange(0, photoBytes.length, 0);
          return fail(
            'Progress photo "$expectedPath" failed image signature verification.',
          );
        }
        referencedPhotoPaths.add(expectedPath);
        verifiedPhotos.add(
          VerifiedBackupPhoto(
            photoId: id,
            mimeType: mime,
            extension: ext,
            bytes: photoBytes,
          ),
        );
        // Strip local archive path and owner ID before sending to backend RPC.
        final sanitized = Map<String, dynamic>.from(row)
          ..remove('file')
          ..remove('storage_object_path')
          ..remove('owner_user_id');
        stagedRows.add(sanitized);
      }
    } else {
      stagedRows = rows;
    }

    payload[categoryName] = stagedRows;
    categoryCounts[categoryName] = stagedRows.length;
  }

  // Warn about unreferenced files in photos/ folder.
  for (final name in entries.keys) {
    if (name.startsWith('photos/') && !referencedPhotoPaths.contains(name)) {
      warnings.add(
        'Unreferenced photo file "$name" in archive will be ignored.',
      );
    }
  }

  // Validate internal foreign-key integrity inside the archive.
  final fkError = _validateArchiveForeignKeys(payload);
  if (fkError != null) {
    return fail(fkError);
  }

  return PersonalDataBackupValidationResult(
    isValid: true,
    accountMismatch: accountMismatch,
    isComplete: isComplete && unavailable.isEmpty,
    sourceEmail: sourceEmail,
    sourceDisplayName: sourceDisplayName,
    generatedAt: generatedAt,
    categoryCounts: Map.unmodifiable(categoryCounts),
    unavailableCategories: List.unmodifiable(unavailable),
    warnings: List.unmodifiable(warnings),
    errors: const [],
    payload: payload,
    photos: verifiedPhotos,
  );
}

class PersonalDataRestoreService {
  const PersonalDataRestoreService(this._gateway);

  final PersonalDataRestoreGateway _gateway;

  Future<PersonalDataRestoreResult> restoreFromValidatedBackup(
    String expectedUserId,
    PersonalDataBackupValidationResult validation, {
    PersonalDataExportCancellation? cancellation,
    void Function(String stage)? onStage,
    void Function()? onCommitStarted,
  }) async {
    if (!validation.isValid) {
      throw const PersonalDataRestoreValidationException(
        'This backup failed validation and cannot be restored.',
      );
    }
    if (validation.accountMismatch) {
      throw const PersonalDataRestoreValidationException(
        'This backup belongs to a different account and cannot be restored here.',
      );
    }
    final userId = _gateway.currentUserId;
    if (userId == null ||
        userId.toLowerCase() != expectedUserId.toLowerCase()) {
      throw const PersonalDataIdentityChanged();
    }
    final revision = _gateway.identityRevision;

    void guardBeforeCommit() {
      if (cancellation?.isCancelled ?? false) {
        throw const PersonalDataExportCancelled();
      }
      if (_gateway.currentUserId?.toLowerCase() !=
              expectedUserId.toLowerCase() ||
          _gateway.identityRevision != revision) {
        throw const PersonalDataIdentityChanged();
      }
    }

    final uploadedPaths = <String>[];
    final normalizedOwner = expectedUserId.toLowerCase();
    var rpcInvoked = false;

    try {
      // Phase 1: upload verified progress photos before the atomic DB RPC.
      if (validation.photos.isNotEmpty) {
        for (var i = 0; i < validation.photos.length; i++) {
          guardBeforeCommit();
          final photo = validation.photos[i];
          onStage?.call(
            'Uploading progress photo ${i + 1} of ${validation.photos.length}…',
          );
          final storagePath =
              '$normalizedOwner/${photo.photoId}.${photo.extension}';
          final created = await _gateway.uploadPrivatePhoto(
            storagePath: storagePath,
            bytes: photo.bytes,
            mimeType: photo.mimeType,
          );
          if (created) {
            uploadedPaths.add(storagePath);
          }
          guardBeforeCommit();
        }
      }

      // Phase 2: commit atomically via single PostgreSQL RPC (non-cancellable).
      guardBeforeCommit();
      rpcInvoked = true;
      onCommitStarted?.call();
      onStage?.call('Restoring records atomically…');

      final rawResponse = await _gateway.restorePersonalDataRpc(
        payload: validation.payload,
        mode: 'skip_existing',
      );

      final categoriesRaw = rawResponse['categories'];
      final results = <PersonalDataRestoreCategoryResult>[];
      if (categoriesRaw is Map) {
        for (final entry in categoriesRaw.entries) {
          final value = entry.value;
          if (value is Map) {
            results.add(
              PersonalDataRestoreCategoryResult(
                category: entry.key.toString(),
                inserted: parseIntValue(value['inserted']) ?? 0,
                skipped: parseIntValue(value['skipped']) ?? 0,
              ),
            );
          }
        }
      }

      // Refresh local owner caches after successful restore.
      try {
        await _gateway.onRestoreCompleted(expectedUserId);
      } on Object {
        // Cache invalidation failure should not report a committed restore as failed.
      }

      return PersonalDataRestoreResult(
        categories: List.unmodifiable(results),
        photosUploaded: uploadedPaths.length,
        warnings: validation.warnings,
      );
    } on PersonalDataExportCancelled {
      if (!rpcInvoked) {
        await _compensateUploadedPhotos(uploadedPaths);
      }
      rethrow;
    } on PersonalDataIdentityChanged {
      if (!rpcInvoked) {
        await _compensateUploadedPhotos(uploadedPaths);
      }
      rethrow;
    } on Object {
      final compensationWarning = await _compensateUploadedPhotos(
        uploadedPaths,
      );
      throw PersonalDataRestoreFailure(
        'Restore failed and database changes were rolled back. Existing records were not modified.',
        compensationWarning: compensationWarning,
      );
    }
  }

  Future<String?> _compensateUploadedPhotos(List<String> uploadedPaths) async {
    var failedDeletes = 0;
    for (final path in uploadedPaths) {
      try {
        await _gateway.deletePrivatePhoto(path);
      } on Object {
        failedDeletes++;
      }
    }
    if (failedDeletes == 0) return null;
    return '$failedDeletes newly uploaded photo file(s) could not be removed automatically after rollback.';
  }
}

bool _isSafeArchiveEntryName(String name) {
  if (name.isEmpty || name.length > 240) return false;
  if (name.startsWith('/') || name.startsWith('\\')) return false;
  if (name.contains('\\') || name.contains(':') || name.contains('\u0000')) {
    return false;
  }
  final segments = name.split('/');
  for (final segment in segments) {
    if (segment.isEmpty || segment == '.' || segment == '..') return false;
  }
  for (final code in name.codeUnits) {
    if (code < 0x20 || code == 0x7F) return false;
  }
  return true;
}

String? _extensionForPhotoMime(String? mime) => switch (mime) {
  'image/jpeg' => 'jpg',
  'image/png' => 'png',
  'image/webp' => 'webp',
  _ => null,
};

bool _matchesImageSignature(Uint8List bytes, String mimeType) {
  switch (mimeType) {
    case 'image/jpeg':
      return bytes.length >= 3 &&
          bytes[0] == 0xFF &&
          bytes[1] == 0xD8 &&
          bytes[2] == 0xFF;
    case 'image/png':
      return bytes.length >= 8 &&
          bytes[0] == 0x89 &&
          bytes[1] == 0x50 &&
          bytes[2] == 0x4E &&
          bytes[3] == 0x47 &&
          bytes[4] == 0x0D &&
          bytes[5] == 0x0A &&
          bytes[6] == 0x1A &&
          bytes[7] == 0x0A;
    case 'image/webp':
      return bytes.length >= 12 &&
          bytes[0] == 0x52 &&
          bytes[1] == 0x49 &&
          bytes[2] == 0x46 &&
          bytes[3] == 0x46 &&
          bytes[8] == 0x57 &&
          bytes[9] == 0x45 &&
          bytes[10] == 0x42 &&
          bytes[11] == 0x50;
    default:
      return false;
  }
}

String? _validateCategoryRows({
  required String categoryName,
  required List<Map<String, dynamic>> rows,
}) {
  for (final row in rows) {
    switch (categoryName) {
      case 'profiles':
        if (_nonEmptyString(row['full_name']) == null) {
          return 'profiles.json contains a record without full_name.';
        }
        final unit = row['preferred_measurement_unit']?.toString();
        if (unit != 'metric' && unit != 'imperial') {
          return 'profiles.json contains an invalid preferred_measurement_unit.';
        }
        if (row['date_of_birth'] != null &&
            parseDateOnly(row['date_of_birth']?.toString()) == null) {
          return 'profiles.json contains an invalid date_of_birth.';
        }
      case 'fitness_profiles':
        final unit = row['preferred_weight_unit']?.toString();
        if (unit != 'kg' && unit != 'lb') {
          return 'fitness_profiles.json contains an invalid preferred_weight_unit.';
        }
        final w = parseFiniteDouble(row['current_weight_kg']);
        if (row['current_weight_kg'] != null && (w == null || w <= 0)) {
          return 'fitness_profiles.json contains an invalid current_weight_kg.';
        }
      case 'fitness_targets':
        final cal = parseIntValue(row['daily_calorie_target']);
        if (row['daily_calorie_target'] != null && (cal == null || cal <= 0)) {
          return 'fitness_targets.json contains an invalid daily_calorie_target.';
        }
      case 'custom_exercises':
        if (!_isValidUuid(row['id'])) {
          return 'custom_exercises.json contains an invalid id.';
        }
        if (_nonEmptyString(row['name']) == null ||
            _nonEmptyString(row['category_id']) == null ||
            _nonEmptyString(row['difficulty']) == null ||
            _nonEmptyString(row['exercise_type']) == null) {
          return 'custom_exercises.json is missing required fields.';
        }
        final rest = parseIntValue(row['default_rest_seconds']);
        if (row['default_rest_seconds'] != null &&
            (rest == null || rest < 15 || rest > 600)) {
          return 'custom_exercises.json contains an out-of-range default_rest_seconds.';
        }
      case 'custom_foods':
        if (_nonEmptyString(row['food_id']) == null ||
            _nonEmptyString(row['english_name']) == null) {
          return 'custom_foods.json is missing required fields.';
        }
      case 'workout_templates':
        if (!_isValidUuid(row['id']) || _nonEmptyString(row['name']) == null) {
          return 'workout_templates.json contains an invalid record.';
        }
      case 'workout_template_exercises':
        if (!_isValidUuid(row['id']) ||
            !_isValidUuid(row['template_id']) ||
            _nonEmptyString(row['exercise_id']) == null ||
            _nonEmptyString(row['exercise_source']) == null ||
            (parseIntValue(row['exercise_order']) ?? -1) < 0) {
          return 'workout_template_exercises.json contains an invalid record.';
        }
      case 'workout_sessions':
        if (!_isValidUuid(row['id']) ||
            _nonEmptyString(row['workout_name']) == null ||
            _nonEmptyString(row['status']) == null ||
            DateTime.tryParse(row['started_at']?.toString() ?? '') == null) {
          return 'workout_sessions.json contains an invalid record.';
        }
      case 'workout_session_exercises':
        if (!_isValidUuid(row['id']) ||
            !_isValidUuid(row['session_id']) ||
            _nonEmptyString(row['exercise_id']) == null ||
            _nonEmptyString(row['exercise_source']) == null ||
            (parseIntValue(row['exercise_order']) ?? -1) < 0) {
          return 'workout_session_exercises.json contains an invalid record.';
        }
      case 'workout_sets':
        if (!_isValidUuid(row['id']) ||
            !_isValidUuid(row['session_exercise_id']) ||
            (parseIntValue(row['set_number']) ?? 0) < 1) {
          return 'workout_sets.json contains an invalid record.';
        }
      case 'cardio_activities':
        final dur = parseIntValue(row['duration_seconds']);
        if (!_isValidUuid(row['id']) ||
            _nonEmptyString(row['activity_type_id']) == null ||
            _nonEmptyString(row['title']) == null ||
            DateTime.tryParse(row['activity_at']?.toString() ?? '') == null ||
            dur == null ||
            dur < 1) {
          return 'cardio_activities.json contains an invalid record.';
        }
      case 'daily_step_goals':
        final target = parseIntValue(row['daily_target']);
        if (target == null || target < 1 || target > 100000) {
          return 'daily_step_goals.json contains an out-of-range daily_target.';
        }
      case 'daily_step_goal_history':
        final target = parseIntValue(row['daily_target']);
        if (!_isValidUuid(row['id']) ||
            parseDateOnly(row['effective_date']?.toString()) == null ||
            target == null ||
            target < 1 ||
            target > 100000) {
          return 'daily_step_goal_history.json contains an invalid record.';
        }
      case 'daily_step_records':
        final steps = parseIntValue(row['step_count']);
        if (!_isValidUuid(row['id']) ||
            parseDateOnly(row['record_date']?.toString()) == null ||
            steps == null ||
            steps < 0 ||
            _nonEmptyString(row['recording_source']) == null) {
          return 'daily_step_records.json contains an invalid record.';
        }
      case 'nutrition_daily_goals':
        final kcal = parseFiniteDouble(row['daily_calories_kcal']);
        if (kcal == null || kcal <= 0) {
          return 'nutrition_daily_goals.json contains an invalid daily_calories_kcal.';
        }
      case 'meal_entries':
        final qty = parseFiniteDouble(row['quantity_grams']);
        final kcal = parseFiniteDouble(row['calories_kcal']);
        if (!_isValidUuid(row['id']) ||
            _nonEmptyString(row['food_id']) == null ||
            _nonEmptyString(row['food_name_snapshot']) == null ||
            _nonEmptyString(row['meal_type']) == null ||
            parseDateOnly(row['calendar_date']?.toString()) == null ||
            qty == null ||
            qty <= 0 ||
            kcal == null ||
            kcal < 0) {
          return 'meal_entries.json contains an invalid record.';
        }
      case 'hydration_daily_goals':
        final target = parseIntValue(row['target_ml']);
        if (target == null || target <= 0) {
          return 'hydration_daily_goals.json contains an invalid target_ml.';
        }
      case 'hydration_entries':
        final ml = parseIntValue(row['amount_ml']);
        if (!_isValidUuid(row['id']) ||
            ml == null ||
            ml <= 0 ||
            parseDateOnly(row['consumed_date']?.toString()) == null ||
            DateTime.tryParse(row['consumed_at']?.toString() ?? '') == null) {
          return 'hydration_entries.json contains an invalid record.';
        }
      case 'weight_records':
        final kg = parseFiniteDouble(row['weight_kg']);
        if (!_isValidUuid(row['id']) ||
            kg == null ||
            kg <= 0 ||
            parseDateOnly(row['measured_on']?.toString()) == null) {
          return 'weight_records.json contains an invalid record.';
        }
      case 'weight_goals':
        final target = parseFiniteDouble(row['target_weight_kg']);
        if (!_isValidUuid(row['id']) ||
            target == null ||
            target <= 0 ||
            parseDateOnly(row['goal_created_on']?.toString()) == null) {
          return 'weight_goals.json contains an invalid record.';
        }
      case 'tracking_schedule_preferences':
        if (!_isValidUuid(row['id']) ||
            _nonEmptyString(row['category']) == null ||
            _nonEmptyString(row['schedule_kind']) == null ||
            parseDateOnly(row['effective_from']?.toString()) == null) {
          return 'tracking_schedule_preferences.json contains an invalid record.';
        }
      case 'progress_photos':
        if (parseDateOnly(row['capture_date']?.toString()) == null) {
          return 'progress_photos.json contains an invalid capture_date.';
        }
    }
  }
  return null;
}

String? _validateArchiveForeignKeys(
  Map<String, List<Map<String, dynamic>>> payload,
) {
  final templateIds = {
    for (final row in payload['workout_templates'] ?? const [])
      if (row['id'] is String) row['id'] as String,
  };
  if (payload.containsKey('workout_templates')) {
    for (final row in payload['workout_template_exercises'] ?? const []) {
      final tid = row['template_id']?.toString();
      if (tid == null || !templateIds.contains(tid)) {
        return 'workout_template_exercises.json references a missing workout_templates record.';
      }
    }
  }

  final sessionIds = {
    for (final row in payload['workout_sessions'] ?? const [])
      if (row['id'] is String) row['id'] as String,
  };
  if (payload.containsKey('workout_sessions')) {
    for (final row in payload['workout_session_exercises'] ?? const []) {
      final sid = row['session_id']?.toString();
      if (sid == null || !sessionIds.contains(sid)) {
        return 'workout_session_exercises.json references a missing workout_sessions record.';
      }
    }
  }

  final sessionExerciseIds = {
    for (final row in payload['workout_session_exercises'] ?? const [])
      if (row['id'] is String) row['id'] as String,
  };
  if (payload.containsKey('workout_session_exercises')) {
    for (final row in payload['workout_sets'] ?? const []) {
      final eid = row['session_exercise_id']?.toString();
      if (eid == null || !sessionExerciseIds.contains(eid)) {
        return 'workout_sets.json references a missing workout_session_exercises record.';
      }
    }
  }
  return null;
}

bool _isValidUuid(Object? raw) =>
    raw is String && _uuidPattern.hasMatch(raw.trim());

String? _nonEmptyString(Object? raw) {
  if (raw is! String) return null;
  final trimmed = raw.trim();
  return trimmed.isEmpty ? null : trimmed;
}
