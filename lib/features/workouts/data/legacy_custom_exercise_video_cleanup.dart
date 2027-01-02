import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Outcome of a one-time legacy custom-exercise video cleanup attempt.
enum LegacyVideoCleanupStatus {
  /// Cleanup already succeeded in an earlier launch; nothing was modified.
  alreadyCompleted,

  /// All legacy preferences and local files were cleaned (or absent) and the
  /// completion marker was persisted.
  completed,

  /// One or more cleanup or marker operations failed; the next launch will
  /// safely retry without blocking startup.
  incompleteWillRetry,
}

/// Key-value store abstraction used by [LegacyCustomExerciseVideoCleanup].
abstract interface class LegacyVideoCleanupPreferences {
  Future<Set<String>> getKeys();
  Future<bool?> readBool(String key);
  Future<bool> writeBool(String key, bool value);
  Future<bool> remove(String key);
}

/// Filesystem directory abstraction used by [LegacyCustomExerciseVideoCleanup].
abstract interface class LegacyVideoCleanupDirectory {
  /// Deletes the legacy `<ApplicationSupport>/custom_exercise_videos` directory
  /// if present. Returns `true` when the directory is absent or removed cleanly
  /// (including on platforms without a local application support filesystem).
  Future<bool> deleteLegacyVideoDirectory();
}

/// Default [SharedPreferences]-backed adapter for legacy cleanup.
class SharedPreferencesLegacyVideoCleanupPreferences
    implements LegacyVideoCleanupPreferences {
  const SharedPreferencesLegacyVideoCleanupPreferences();

  @override
  Future<Set<String>> getKeys() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getKeys();
  }

  @override
  Future<bool?> readBool(String key) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(key);
  }

  @override
  Future<bool> writeBool(String key, bool value) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.setBool(key, value);
  }

  @override
  Future<bool> remove(String key) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.remove(key);
  }
}

/// Default `path_provider` + `dart:io` adapter for removing the legacy
/// custom-exercise video directory.
class IoLegacyVideoCleanupDirectory implements LegacyVideoCleanupDirectory {
  const IoLegacyVideoCleanupDirectory({
    this.isWebOverride,
  });

  final bool? isWebOverride;

  @override
  Future<bool> deleteLegacyVideoDirectory() async {
    if (isWebOverride ?? kIsWeb) return true;
    try {
      final supportDirectory = await getApplicationSupportDirectory();
      final legacyPath =
          '${supportDirectory.path}${Platform.pathSeparator}'
          '${LegacyCustomExerciseVideoCleanup.legacyDirectoryName}';
      final entityType = await FileSystemEntity.type(
        legacyPath,
        followLinks: false,
      );
      if (entityType == FileSystemEntityType.notFound) {
        return true;
      }
      if (entityType == FileSystemEntityType.directory) {
        await Directory(legacyPath).delete(recursive: true);
        return true;
      }
      // Unexpected non-directory entry (file or symlink): do not follow links
      // or touch anything outside the expected legacy folder.
      return false;
    } on Object {
      return false;
    }
  }
}

/// Performs a safe, idempotent, one-time cleanup of device-local data left
/// behind by the removed Exercise Demonstration Video feature.
///
/// Specifically, it deletes only:
/// - SharedPreferences keys prefixed with
///   `fittrack.workouts.custom_exercise_media.v1.`
/// - `<ApplicationSupportDirectory>/custom_exercise_videos/`
///
/// It never touches `fittrack.workouts.custom_exercises.v1.*`, progress photos,
/// or any unrelated app data. The completion marker is written only after both
/// preference cleanup and directory cleanup succeed so partial failures retry
/// automatically on a future launch without blocking or crashing startup.
class LegacyCustomExerciseVideoCleanup {
  LegacyCustomExerciseVideoCleanup({
    LegacyVideoCleanupPreferences? preferences,
    LegacyVideoCleanupDirectory? directory,
  }) : _preferences =
           preferences ??
           const SharedPreferencesLegacyVideoCleanupPreferences(),
       _directory = directory ?? const IoLegacyVideoCleanupDirectory();

  /// Subdirectory under the OS application-support directory formerly used to
  /// store user-picked custom exercise video files.
  static const String legacyDirectoryName = 'custom_exercise_videos';

  /// SharedPreferences key prefix formerly used for owner-scoped video metadata.
  static const String legacyPreferenceKeyPrefix =
      'fittrack.workouts.custom_exercise_media.v1.';

  /// Completion marker persisted only after both cleanup steps succeed.
  static const String completionMarkerKey =
      'fittrack.workouts.legacy_video_cleanup.v1.completed';

  final LegacyVideoCleanupPreferences _preferences;
  final LegacyVideoCleanupDirectory _directory;

  Future<LegacyVideoCleanupStatus> run() async {
    try {
      final alreadyDone =
          await _preferences.readBool(completionMarkerKey) == true;
      if (alreadyDone) {
        return LegacyVideoCleanupStatus.alreadyCompleted;
      }

      final prefsOk = await _removeLegacyPreferenceKeys();
      final dirOk = await _safeDeleteDirectory();

      if (!prefsOk || !dirOk) {
        return LegacyVideoCleanupStatus.incompleteWillRetry;
      }

      final markerSaved = await _preferences.writeBool(
        completionMarkerKey,
        true,
      );
      return markerSaved
          ? LegacyVideoCleanupStatus.completed
          : LegacyVideoCleanupStatus.incompleteWillRetry;
    } on Object {
      return LegacyVideoCleanupStatus.incompleteWillRetry;
    }
  }

  Future<bool> _removeLegacyPreferenceKeys() async {
    try {
      final keys = await _preferences.getKeys();
      final legacyKeys = keys
          .where((key) => key.startsWith(legacyPreferenceKeyPrefix))
          .toList(growable: false);

      var allRemoved = true;
      for (final key in legacyKeys) {
        try {
          final removed = await _preferences.remove(key);
          if (!removed) {
            allRemoved = false;
          }
        } on Object {
          allRemoved = false;
        }
      }
      return allRemoved;
    } on Object {
      return false;
    }
  }

  Future<bool> _safeDeleteDirectory() async {
    try {
      return await _directory.deleteLegacyVideoDirectory();
    } on Object {
      return false;
    }
  }
}
