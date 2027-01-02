import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../../../core/storage/owner_scoped_json_cache.dart';
import '../domain/exercise_media.dart';

/// Injectable filesystem abstraction backing device-local custom exercise video
/// storage so unit and widget tests remain fast and deterministic.
abstract interface class LocalExerciseMediaFileSystem {
  /// False on platforms where app-private local file storage/playback is not
  /// supported (for example, browser web builds).
  bool get isSupported;

  /// Resolves a validated relative path (such as
  /// `custom_exercise_videos/<owner>/<media>.mp4`) into an absolute path under
  /// FitTrack's persistent application support directory.
  Future<String> resolveAbsolutePath(String relativePath);

  /// Copies [sourcePath] into the app-private [relativePath], creating parent
  /// directories as needed.
  Future<void> copyFileToRelativePath({
    required String sourcePath,
    required String relativePath,
  });

  /// Writes [bytes] into the app-private [relativePath], creating parent
  /// directories as needed.
  Future<void> writeBytesToRelativePath({
    required Uint8List bytes,
    required String relativePath,
  });

  /// Returns `true` when the file at [relativePath] exists and is non-empty.
  Future<bool> fileExistsAndNonEmpty(String relativePath);

  /// Deletes a single file at [relativePath] if present.
  Future<void> deleteRelativeFile(String relativePath);

  /// Deletes the entire owner directory `custom_exercise_videos/<owner>/` if
  /// present.
  Future<void> deleteOwnerDirectory(String canonicalOwnerId);
}

/// Default `dart:io` + `path_provider` adapter storing custom exercise videos
/// inside FitTrack's persistent app support directory (never OS temp caches).
class IoLocalExerciseMediaFileSystem implements LocalExerciseMediaFileSystem {
  IoLocalExerciseMediaFileSystem({
    Future<Directory> Function()? supportDirectoryProvider,
    bool? isWebOverride,
  }) : _supportDirectoryProvider =
           supportDirectoryProvider ?? getApplicationSupportDirectory,
       _isWeb = isWebOverride ?? kIsWeb;

  final Future<Directory> Function() _supportDirectoryProvider;
  final bool _isWeb;

  @override
  bool get isSupported => !_isWeb;

  Future<File> _fileFor(String relativePath) async {
    final baseDir = await _supportDirectoryProvider();
    final normalized = relativePath.replaceAll('/', Platform.pathSeparator);
    return File('${baseDir.path}${Platform.pathSeparator}$normalized');
  }

  @override
  Future<String> resolveAbsolutePath(String relativePath) async {
    if (!isSupported) {
      throw UnsupportedError('Local video files are not supported on web.');
    }
    final file = await _fileFor(relativePath);
    return file.path;
  }

  @override
  Future<void> copyFileToRelativePath({
    required String sourcePath,
    required String relativePath,
  }) async {
    if (!isSupported) {
      throw UnsupportedError('Local video files are not supported on web.');
    }
    final target = await _fileFor(relativePath);
    await target.parent.create(recursive: true);
    await File(sourcePath).copy(target.path);
  }

  @override
  Future<void> writeBytesToRelativePath({
    required Uint8List bytes,
    required String relativePath,
  }) async {
    if (!isSupported) {
      throw UnsupportedError('Local video files are not supported on web.');
    }
    final target = await _fileFor(relativePath);
    await target.parent.create(recursive: true);
    await target.writeAsBytes(bytes, flush: true);
  }

  @override
  Future<bool> fileExistsAndNonEmpty(String relativePath) async {
    if (!isSupported) return false;
    try {
      final file = await _fileFor(relativePath);
      if (!await file.exists()) return false;
      return await file.length() > 0;
    } on Object {
      return false;
    }
  }

  @override
  Future<void> deleteRelativeFile(String relativePath) async {
    if (!isSupported) return;
    try {
      final file = await _fileFor(relativePath);
      if (await file.exists()) {
        await file.delete();
      }
    } on Object {
      // Best-effort cleanup of orphaned local video files.
    }
  }

  @override
  Future<void> deleteOwnerDirectory(String canonicalOwnerId) async {
    if (!isSupported) return;
    try {
      final baseDir = await _supportDirectoryProvider();
      final ownerDir = Directory(
        '${baseDir.path}${Platform.pathSeparator}custom_exercise_videos'
        '${Platform.pathSeparator}$canonicalOwnerId',
      );
      if (await ownerDir.exists()) {
        await ownerDir.delete(recursive: true);
      }
    } on Object {
      // Best-effort cleanup on account deletion.
    }
  }
}

/// Outcome of importing a user-selected custom video into persistent local
/// owner-scoped storage.
sealed class CustomExerciseVideoImportResult {
  const CustomExerciseVideoImportResult();
}

final class CustomExerciseVideoImportSuccess
    extends CustomExerciseVideoImportResult {
  const CustomExerciseVideoImportSuccess(this.attachment);

  final CustomExerciseVideoAttachment attachment;
}

final class CustomExerciseVideoImportFailure
    extends CustomExerciseVideoImportResult {
  const CustomExerciseVideoImportFailure(this.message);

  final String message;
}

/// Outcome of resolving a custom exercise video attachment for playback.
sealed class ResolvedCustomExerciseMedia {
  const ResolvedCustomExerciseMedia();
}

final class CustomExerciseMediaReady extends ResolvedCustomExerciseMedia {
  const CustomExerciseMediaReady({
    required this.absolutePath,
    required this.attachment,
  });

  final String absolutePath;
  final CustomExerciseVideoAttachment attachment;
}

final class CustomExerciseMediaAccessDenied
    extends ResolvedCustomExerciseMedia {
  const CustomExerciseMediaAccessDenied();
}

final class CustomExerciseMediaMissing extends ResolvedCustomExerciseMedia {
  const CustomExerciseMediaMissing();
}

final class CustomExerciseMediaUnsupportedPlatform
    extends ResolvedCustomExerciseMedia {
  const CustomExerciseMediaUnsupportedPlatform();
}

/// Owner-scoped persistent local store for custom exercise video attachments.
///
/// Design invariants:
/// - Videos remain strictly on this device (`device_local`) and are never
///   uploaded to external cloud services.
/// - Files are copied out of temporary OS picker locations into
///   `custom_exercise_videos/<owner_uuid>/<media_id>.<ext>` under app support
///   storage so references survive app restarts.
/// - Metadata bindings (`exercise_id -> CustomExerciseVideoAttachment`) are
///   stored in a versioned, owner-scoped JSON envelope via
///   [OwnerScopedJsonCache].
/// - Reference counting prevents deleting a file that is still referenced by
///   another custom exercise owned by the same user.
/// - Signed-out sessions and cross-account requests always fail closed.
class LocalCustomExerciseMediaStore {
  LocalCustomExerciseMediaStore({
    LocalJsonKeyValueStore? keyValueStore,
    LocalExerciseMediaFileSystem? fileSystem,
    DateTime Function()? nowUtc,
    String Function()? uuidGenerator,
  }) : _store = keyValueStore ?? SharedPreferencesJsonKeyValueStore(),
       _fileSystem = fileSystem ?? IoLocalExerciseMediaFileSystem(),
       _nowUtc = nowUtc ?? _defaultNowUtc,
       _uuidGenerator = uuidGenerator ?? _generateUuid;

  static const int schemaVersion = 1;
  static const String _keyPrefix =
      'fittrack.workouts.custom_exercise_media.v1.';

  final LocalJsonKeyValueStore _store;
  final LocalExerciseMediaFileSystem _fileSystem;
  final DateTime Function() _nowUtc;
  final String Function() _uuidGenerator;

  bool get isLocalStorageSupported => _fileSystem.isSupported;

  /// Validates and copies a user-selected video into persistent owner-scoped
  /// app storage, returning a portable [CustomExerciseVideoAttachment].
  ///
  /// The returned attachment is staged on disk until bound via
  /// [setExerciseAttachment]; if the user cancels before saving, call
  /// [discardUnboundAttachment].
  Future<CustomExerciseVideoImportResult> importPickedVideo({
    required String? ownerUserId,
    required String fileName,
    required int fileSizeBytes,
    required Uint8List headerBytes,
    String? sourceFilePath,
    Future<Uint8List> Function()? readAllBytes,
    int? durationMs,
  }) async {
    if (!_fileSystem.isSupported) {
      return const CustomExerciseVideoImportFailure(
        'Device-local custom videos are available on mobile and desktop apps.',
      );
    }
    final canonicalOwner = OwnerScopedJsonCache.canonicalOwnerId(ownerUserId);
    if (canonicalOwner == null) {
      return const CustomExerciseVideoImportFailure(
        'Sign in to attach a demonstration video to your custom exercise.',
      );
    }
    final validation = CustomExerciseVideoAttachment.validateCandidate(
      fileName: fileName,
      fileSizeBytes: fileSizeBytes,
      headerBytes: headerBytes,
    );
    switch (validation) {
      case CustomVideoInvalid(:final message):
        return CustomExerciseVideoImportFailure(message);
      case CustomVideoValid(
        :final extension,
        :final mimeType,
        :final sanitizedFileName,
      ):
        final mediaId = _uuidGenerator().toLowerCase();
        final relativePath = CustomExerciseVideoAttachment.buildRelativePath(
          canonicalOwnerId: canonicalOwner,
          mediaId: mediaId,
          extension: extension,
        );
        try {
          if (sourceFilePath != null && sourceFilePath.trim().isNotEmpty) {
            await _fileSystem.copyFileToRelativePath(
              sourcePath: sourceFilePath,
              relativePath: relativePath,
            );
          } else if (readAllBytes != null) {
            final bytes = await readAllBytes();
            await _fileSystem.writeBytesToRelativePath(
              bytes: bytes,
              relativePath: relativePath,
            );
          } else {
            return const CustomExerciseVideoImportFailure(
              'The selected video could not be read from this device.',
            );
          }
          final exists = await _fileSystem.fileExistsAndNonEmpty(relativePath);
          if (!exists) {
            await _fileSystem.deleteRelativeFile(relativePath);
            return const CustomExerciseVideoImportFailure(
              'The copied video file could not be verified on this device.',
            );
          }
          final attachment = CustomExerciseVideoAttachment(
            mediaId: mediaId,
            relativePath: relativePath,
            fileName: sanitizedFileName,
            mimeType: mimeType,
            fileSizeBytes: fileSizeBytes,
            createdAt: _nowUtc(),
            durationMs: durationMs != null && durationMs > 0
                ? durationMs
                : null,
          );
          return CustomExerciseVideoImportSuccess(attachment);
        } on Object {
          await _fileSystem.deleteRelativeFile(relativePath);
          return const CustomExerciseVideoImportFailure(
            'Could not save the selected video to device storage. Please try again.',
          );
        }
    }
  }

  /// Reads all valid custom exercise video bindings for [ownerUserId].
  /// Returns an empty map when absent, invalid, or owner-mismatched.
  Future<Map<String, CustomExerciseVideoAttachment>> readOwnerAttachments(
    String? ownerUserId,
  ) async {
    final canonicalOwner = OwnerScopedJsonCache.canonicalOwnerId(ownerUserId);
    if (canonicalOwner == null) return const {};

    final envelope = await OwnerScopedJsonCache.readEnvelope(
      store: _store,
      key: _key(canonicalOwner),
      ownerUserId: canonicalOwner,
      schemaVersion: schemaVersion,
    );
    if (envelope == null) return const {};

    final rawMap = envelope.payload['attachments'];
    if (rawMap is! Map) return const {};

    final result = <String, CustomExerciseVideoAttachment>{};
    for (final entry in rawMap.entries) {
      final rawExerciseId = entry.key;
      final rawValue = entry.value;
      if (rawExerciseId is! String || rawValue is! Map) continue;
      final canonicalExerciseId = OwnerScopedJsonCache.canonicalOwnerId(
        rawExerciseId,
      );
      if (canonicalExerciseId == null) continue;
      try {
        final attachment = CustomExerciseVideoAttachment.fromJson(
          Map<String, dynamic>.from(rawValue),
        );
        if (attachment.ownerUserIdFromPath != canonicalOwner) continue;
        result[canonicalExerciseId] = attachment;
      } on Object {
        // Ignore malformed individual entries without breaking other videos.
      }
    }
    return Map<String, CustomExerciseVideoAttachment>.unmodifiable(result);
  }

  /// Returns the attachment bound to [exerciseId] for [ownerUserId], if any.
  Future<CustomExerciseVideoAttachment?> readAttachmentForExercise({
    required String? ownerUserId,
    required String exerciseId,
  }) async {
    final canonicalExerciseId = OwnerScopedJsonCache.canonicalOwnerId(
      exerciseId,
    );
    if (canonicalExerciseId == null) return null;
    final map = await readOwnerAttachments(ownerUserId);
    return map[canonicalExerciseId];
  }

  /// Binds [attachment] (or removes binding when `null`) for [exerciseId]
  /// owned by [ownerUserId].
  ///
  /// When replacing or removing a binding, the previous underlying local file
  /// is deleted ONLY if no other custom exercise of the same owner still
  /// references that path.
  Future<bool> setExerciseAttachment({
    required String? ownerUserId,
    required String exerciseId,
    required CustomExerciseVideoAttachment? attachment,
  }) async {
    final canonicalOwner = OwnerScopedJsonCache.canonicalOwnerId(ownerUserId);
    final canonicalExerciseId = OwnerScopedJsonCache.canonicalOwnerId(
      exerciseId,
    );
    if (canonicalOwner == null || canonicalExerciseId == null) return false;
    if (attachment != null &&
        attachment.ownerUserIdFromPath != canonicalOwner) {
      return false;
    }

    final current = Map<String, CustomExerciseVideoAttachment>.of(
      await readOwnerAttachments(canonicalOwner),
    );
    final previous = current[canonicalExerciseId];
    if (attachment == null) {
      current.remove(canonicalExerciseId);
    } else {
      current[canonicalExerciseId] = attachment;
    }

    final wrote = await _writeOwnerAttachments(canonicalOwner, current);
    if (!wrote) return false;

    if (previous != null && previous.relativePath != attachment?.relativePath) {
      final stillReferenced = current.values.any(
        (other) => other.relativePath == previous.relativePath,
      );
      if (!stillReferenced) {
        await _fileSystem.deleteRelativeFile(previous.relativePath);
      }
    }
    return true;
  }

  /// Removes any attachment binding for [exerciseId] and deletes the underlying
  /// file when unreferenced by any other exercise of [ownerUserId].
  Future<bool> removeExerciseAttachment({
    required String? ownerUserId,
    required String exerciseId,
  }) => setExerciseAttachment(
    ownerUserId: ownerUserId,
    exerciseId: exerciseId,
    attachment: null,
  );

  /// Cleans up a newly staged attachment that was never committed (for example,
  /// when the user cancels the exercise form), unless another saved exercise
  /// still references the same relative path.
  Future<void> discardUnboundAttachment({
    required String? ownerUserId,
    required CustomExerciseVideoAttachment attachment,
  }) async {
    final canonicalOwner = OwnerScopedJsonCache.canonicalOwnerId(ownerUserId);
    if (canonicalOwner == null) return;
    if (attachment.ownerUserIdFromPath != canonicalOwner) return;
    final current = await readOwnerAttachments(canonicalOwner);
    final stillReferenced = current.values.any(
      (entry) => entry.relativePath == attachment.relativePath,
    );
    if (!stillReferenced) {
      await _fileSystem.deleteRelativeFile(attachment.relativePath);
    }
  }

  /// Verifies ownership, platform support, and file existence before returning
  /// a playable local file path.
  Future<ResolvedCustomExerciseMedia> resolvePlayableAttachment({
    required String? activeUserId,
    required String? exerciseOwnerUserId,
    required CustomExerciseVideoAttachment attachment,
  }) async {
    if (!_fileSystem.isSupported) {
      return const CustomExerciseMediaUnsupportedPlatform();
    }
    final canonicalActive = OwnerScopedJsonCache.canonicalOwnerId(activeUserId);
    final canonicalExerciseOwner = OwnerScopedJsonCache.canonicalOwnerId(
      exerciseOwnerUserId,
    );
    final pathOwner = attachment.ownerUserIdFromPath;
    if (canonicalActive == null ||
        canonicalExerciseOwner == null ||
        pathOwner == null ||
        canonicalActive != canonicalExerciseOwner ||
        canonicalActive != pathOwner) {
      return const CustomExerciseMediaAccessDenied();
    }
    final exists = await _fileSystem.fileExistsAndNonEmpty(
      attachment.relativePath,
    );
    if (!exists) {
      return const CustomExerciseMediaMissing();
    }
    try {
      final absolutePath = await _fileSystem.resolveAbsolutePath(
        attachment.relativePath,
      );
      return CustomExerciseMediaReady(
        absolutePath: absolutePath,
        attachment: attachment,
      );
    } on Object {
      return const CustomExerciseMediaMissing();
    }
  }

  /// Returns portable, path-free export metadata for [ownerUserId]'s device-local
  /// custom exercise videos.
  Future<Map<String, CustomExerciseVideoAttachment>> listOwnerExportMetadata(
    String? ownerUserId,
  ) => readOwnerAttachments(ownerUserId);

  /// Permanently removes all local custom exercise videos and metadata bindings
  /// belonging to [ownerUserId] (used upon confirmed account deletion).
  Future<void> purgeOwnerData(String? ownerUserId) async {
    final canonicalOwner = OwnerScopedJsonCache.canonicalOwnerId(ownerUserId);
    if (canonicalOwner == null) return;
    final current = await readOwnerAttachments(canonicalOwner);
    for (final attachment in current.values) {
      await _fileSystem.deleteRelativeFile(attachment.relativePath);
    }
    await _fileSystem.deleteOwnerDirectory(canonicalOwner);
    await OwnerScopedJsonCache.removeKey(
      store: _store,
      key: _key(canonicalOwner),
    );
  }

  Future<bool> _writeOwnerAttachments(
    String canonicalOwner,
    Map<String, CustomExerciseVideoAttachment> attachments,
  ) => OwnerScopedJsonCache.writeEnvelope(
    store: _store,
    key: _key(canonicalOwner),
    ownerUserId: canonicalOwner,
    schemaVersion: schemaVersion,
    cachedAt: _nowUtc().toUtc(),
    payload: {
      'attachments': {
        for (final entry in attachments.entries)
          entry.key: entry.value.toJson(),
      },
    },
  );

  static String _key(String canonicalOwner) => '$_keyPrefix$canonicalOwner';

  static DateTime _defaultNowUtc() => DateTime.now().toUtc();

  static String _generateUuid() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }
}
