/// Domain models and validation helpers for built-in exercise illustrations,
/// verified online demonstration videos, and device-local custom exercise video
/// attachments.
library;

import 'dart:typed_data';

/// Traceable licensing and attribution metadata for an exercise media asset.
final class MediaLicenseInfo {
  const MediaLicenseInfo({
    required this.licenseName,
    required this.sourceName,
    required this.attributionText,
    this.licenseUrl,
    this.sourceUrl,
    this.isFirstParty = false,
    this.requiresAttribution = true,
  });

  /// Short license identifier, e.g. `CC BY 3.0` or `First-party original (FitTrack)`.
  final String licenseName;

  /// Human-readable media source, e.g. `Wikimedia Commons` or `FitTrack`.
  final String sourceName;

  /// Exact attribution credit shown to the user when attribution applies.
  final String attributionText;

  /// Optional canonical license URL.
  final String? licenseUrl;

  /// Optional canonical source description page URL.
  final String? sourceUrl;

  /// True for original artwork authored directly within FitTrack.
  final bool isFirstParty;

  /// True when the license requires displaying creator/source attribution.
  final bool requiresAttribution;

  @override
  bool operator ==(Object other) =>
      other is MediaLicenseInfo &&
      other.licenseName == licenseName &&
      other.sourceName == sourceName &&
      other.attributionText == attributionText &&
      other.licenseUrl == licenseUrl &&
      other.sourceUrl == sourceUrl &&
      other.isFirstParty == isFirstParty &&
      other.requiresAttribution == requiresAttribution;

  @override
  int get hashCode => Object.hash(
    licenseName,
    sourceName,
    attributionText,
    licenseUrl,
    sourceUrl,
    isFirstParty,
    requiresAttribution,
  );
}

/// Biomechanical movement archetype used by FitTrack's offline vector
/// start-to-end exercise illustrations.
enum ExerciseMovementPattern {
  flatBenchPress,
  inclineBenchPress,
  pushUp,
  chestFly,
  seatedFly,
  latPulldown,
  bentOverRow,
  seatedRow,
  pullUp,
  singleArmRow,
  overheadPress,
  lateralRaise,
  facePull,
  reverseFly,
  standingCurl,
  inclineCurl,
  preacherCurl,
  tricepsPushdown,
  overheadTricepsExtension,
  benchDip,
  wristCurl,
  farmerCarry,
  deadHang,
  backSquat,
  legPress,
  splitSquat,
  romanianDeadlift,
  legExtension,
  hipThrust,
  gluteBridge,
  cableKickback,
  kettlebellSwing,
  standingCalfRaise,
  seatedCalfRaise,
  frontPlank,
  deadBug,
  cableWoodchop,
  hangingKneeRaise,
  bicycleCrunch,
  treadmillWalk,
  stationaryBike,
  rowingMachine,
  jumpRope,
  barbellDeadlift,
  gobletSquat,
  burpee,
  thruster,
}

/// Equipment prop rendered in the offline start-to-end movement illustration.
enum IllustrationEquipmentVisual {
  none,
  barbell,
  dumbbell,
  cable,
  machine,
  bench,
  pullUpBar,
  kettlebell,
  jumpRope,
  treadmill,
  stationaryBike,
  rower,
}

/// Individualized offline start-to-end movement illustration specification.
final class ExerciseIllustrationAsset {
  const ExerciseIllustrationAsset({
    required this.exerciseId,
    required this.title,
    required this.pattern,
    required this.equipmentVisual,
    required this.startCaption,
    required this.endCaption,
    required this.license,
    this.isStaticHold = false,
    this.bundledAssetPath,
  });

  final String exerciseId;
  final String title;
  final ExerciseMovementPattern pattern;
  final IllustrationEquipmentVisual equipmentVisual;
  final String startCaption;
  final String endCaption;
  final MediaLicenseInfo license;

  /// True for isometric holds (e.g., Front Plank, Dead Hang) where the second
  /// panel shows brace/alignment cues rather than a separate concentric endpoint.
  final bool isStaticHold;

  /// Optional bundled image asset path if a future static raster/vector file is
  /// added alongside the procedural diagram renderer.
  final String? bundledAssetPath;

  bool get isOfflineBundled => true;
}

/// Verified, optional human demonstration video metadata for a built-in exercise.
final class ExerciseDemonstrationVideo {
  const ExerciseDemonstrationVideo({
    required this.exerciseId,
    required this.title,
    required this.mediaUrl,
    required this.formatLabel,
    required this.license,
    this.isOnlineOnly = true,
    this.notes,
  });

  final String exerciseId;
  final String title;

  /// Canonical HTTPS media URL (must be `https://`).
  final String mediaUrl;

  /// Container/codec label shown transparently (e.g. `WebM`).
  final String formatLabel;

  /// Verified license and attribution metadata.
  final MediaLicenseInfo license;

  /// True when playback requires an active internet connection.
  final bool isOnlineOnly;

  /// Optional user-facing playback or movement note.
  final String? notes;

  Uri? get resolvedUri {
    final uri = Uri.tryParse(mediaUrl);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      return null;
    }
    return uri;
  }
}

/// Validation result returned when inspecting a user-selected custom video file.
sealed class CustomVideoValidationResult {
  const CustomVideoValidationResult();
}

final class CustomVideoValid extends CustomVideoValidationResult {
  const CustomVideoValid({
    required this.extension,
    required this.mimeType,
    required this.sanitizedFileName,
  });

  final String extension;
  final String mimeType;
  final String sanitizedFileName;
}

final class CustomVideoInvalid extends CustomVideoValidationResult {
  const CustomVideoInvalid(this.code, this.message);

  final CustomVideoValidationErrorCode code;
  final String message;
}

enum CustomVideoValidationErrorCode {
  emptyFile,
  fileTooLarge,
  unsupportedFormat,
  corruptedHeader,
}

/// Immutable, validated metadata for a user's device-local custom exercise
/// demonstration video attachment.
///
/// Stores only a canonical relative path inside FitTrack's owner-scoped app
/// support directory — never an OS temporary picker path and never a cloud URL.
final class CustomExerciseVideoAttachment {
  static const String deviceLocalScope = 'device_local';
  static const int maxFileSizeBytes = 50 * 1024 * 1024; // 50 MiB
  static const int maxFileNameLength = 120;
  static const Set<String> supportedExtensions = {'mp4', 'mov', 'webm', 'm4v'};
  static const Set<String> supportedMimeTypes = {
    'video/mp4',
    'video/quicktime',
    'video/webm',
  };

  CustomExerciseVideoAttachment({
    required this.mediaId,
    required this.relativePath,
    required this.fileName,
    required this.mimeType,
    required this.fileSizeBytes,
    required DateTime createdAt,
    this.durationMs,
    this.storageScope = deviceLocalScope,
  }) : createdAt = createdAt.toUtc() {
    _validate();
  }

  final String mediaId;
  final String relativePath;
  final String fileName;
  final String mimeType;
  final int fileSizeBytes;
  final DateTime createdAt;
  final int? durationMs;
  final String storageScope;

  void _validate() {
    if (!_uuidPattern.hasMatch(mediaId)) {
      throw const FormatException('Invalid custom exercise video media_id.');
    }
    if (!_relativePathPattern.hasMatch(relativePath)) {
      throw const FormatException(
        'Invalid custom exercise video relative_path.',
      );
    }
    final cleanedName = fileName.trim();
    if (cleanedName.isEmpty || cleanedName.length > maxFileNameLength) {
      throw const FormatException('Invalid custom exercise video file_name.');
    }
    if (!supportedMimeTypes.contains(mimeType)) {
      throw const FormatException(
        'Unsupported custom exercise video MIME type.',
      );
    }
    if (fileSizeBytes <= 0 || fileSizeBytes > maxFileSizeBytes) {
      throw const FormatException(
        'Custom exercise video file size is out of bounds.',
      );
    }
    if (durationMs != null && durationMs! <= 0) {
      throw const FormatException('Invalid custom exercise video duration_ms.');
    }
    if (storageScope != deviceLocalScope) {
      throw const FormatException(
        'Custom exercise videos only support device_local storage_scope.',
      );
    }
  }

  /// Extracts the lowercase owner UUID embedded in [relativePath].
  String? get ownerUserIdFromPath {
    final segments = relativePath.split('/');
    if (segments.length != 3 || segments.first != 'custom_exercise_videos') {
      return null;
    }
    return segments[1].toLowerCase();
  }

  /// Formats [fileSizeBytes] cleanly for UI display.
  String get formattedFileSize {
    if (fileSizeBytes < 1024) return '$fileSizeBytes B';
    final kb = fileSizeBytes / 1024;
    if (kb < 1024) return '${kb.toStringAsFixed(kb >= 100 ? 0 : 1)} KB';
    final mb = kb / 1024;
    return '${mb.toStringAsFixed(mb >= 10 ? 1 : 2)} MB';
  }

  Map<String, Object?> toJson() => {
    'media_id': mediaId,
    'relative_path': relativePath,
    'file_name': fileName.trim(),
    'mime_type': mimeType,
    'file_size_bytes': fileSizeBytes,
    'created_at': createdAt.toIso8601String(),
    if (durationMs != null) 'duration_ms': durationMs,
    'storage_scope': storageScope,
  };

  /// Portable metadata representation for Personal Data Export.
  ///
  /// Explicitly omits local filesystem paths and marks that the video binary
  /// itself is NOT packaged in the ZIP archive.
  Map<String, Object?> toExportJson({required String exerciseId}) => {
    'exercise_id': exerciseId,
    'media_id': mediaId,
    'file_name': fileName.trim(),
    'mime_type': mimeType,
    'file_size_bytes': fileSizeBytes,
    if (durationMs != null) 'duration_ms': durationMs,
    'created_at': createdAt.toIso8601String(),
    'storage_scope': storageScope,
    'video_binary_included': false,
    'export_note': 'Metadata only. Device-local video files remain on the device and are not included in this ZIP archive.',
  };

  factory CustomExerciseVideoAttachment.fromJson(Map<String, dynamic> json) {
    final rawDuration = json['duration_ms'];
    final int? durationMs = switch (rawDuration) {
      null => null,
      final int value => value,
      _ => throw const FormatException('Invalid duration_ms.'),
    };
    final rawSize = json['file_size_bytes'];
    if (rawSize is! int) {
      throw const FormatException('Invalid file_size_bytes.');
    }
    return CustomExerciseVideoAttachment(
      mediaId: json['media_id'] as String,
      relativePath: json['relative_path'] as String,
      fileName: json['file_name'] as String,
      mimeType: json['mime_type'] as String,
      fileSizeBytes: rawSize,
      createdAt: DateTime.parse(json['created_at'] as String).toUtc(),
      durationMs: durationMs,
      storageScope: (json['storage_scope'] as String?) ?? deviceLocalScope,
    );
  }

  /// Validates extension, file size bounds, and container magic bytes before
  /// accepting a user-picked video into app-private storage.
  static CustomVideoValidationResult validateCandidate({
    required String fileName,
    required int fileSizeBytes,
    required Uint8List headerBytes,
  }) {
    if (fileSizeBytes <= 0 || headerBytes.isEmpty) {
      return const CustomVideoInvalid(
        CustomVideoValidationErrorCode.emptyFile,
        'The selected video file is empty or unreadable.',
      );
    }
    if (fileSizeBytes > maxFileSizeBytes) {
      return const CustomVideoInvalid(
        CustomVideoValidationErrorCode.fileTooLarge,
        'Videos must be 50 MB or smaller. Trim or choose a shorter clip.',
      );
    }

    final sanitized = sanitizeDisplayFileName(fileName);
    final rawExt = _extractExtension(sanitized);
    if (rawExt == null || !supportedExtensions.contains(rawExt)) {
      return const CustomVideoInvalid(
        CustomVideoValidationErrorCode.unsupportedFormat,
        'Supported video formats are MP4, MOV, M4V, and WebM.',
      );
    }

    final normalizedExt = rawExt == 'm4v' ? 'mp4' : rawExt;
    final mimeType = switch (normalizedExt) {
      'mp4' => 'video/mp4',
      'mov' => 'video/quicktime',
      'webm' => 'video/webm',
      _ => '',
    };

    final validSignature = switch (normalizedExt) {
      'mp4' || 'mov' => _hasIsoBmffHeader(headerBytes),
      'webm' => _hasWebmHeader(headerBytes),
      _ => false,
    };
    if (!validSignature) {
      return const CustomVideoInvalid(
        CustomVideoValidationErrorCode.corruptedHeader,
        'This file does not appear to be a valid MP4, MOV, or WebM video.',
      );
    }

    return CustomVideoValid(
      extension: normalizedExt,
      mimeType: mimeType,
      sanitizedFileName: sanitized,
    );
  }

  static String sanitizeDisplayFileName(String raw) {
    final trimmed = raw.trim();
    final base = trimmed.split(RegExp(r'[/\\]')).last.trim();
    final cleaned = base.replaceAll(RegExp(r'[\x00-\x1F\x7F]'), '');
    if (cleaned.isEmpty) return 'custom_video.mp4';
    if (cleaned.length <= maxFileNameLength) return cleaned;
    final ext = _extractExtension(cleaned);
    if (ext == null) return cleaned.substring(0, maxFileNameLength);
    final suffix = '.$ext';
    final maxStem = maxFileNameLength - suffix.length;
    if (maxStem <= 0) return 'video$suffix';
    return '${cleaned.substring(0, maxStem)}$suffix';
  }

  static String buildRelativePath({
    required String canonicalOwnerId,
    required String mediaId,
    required String extension,
  }) =>
      'custom_exercise_videos/${canonicalOwnerId.toLowerCase()}/${mediaId.toLowerCase()}.${extension.toLowerCase()}';

  static String? _extractExtension(String fileName) {
    final dot = fileName.lastIndexOf('.');
    if (dot <= 0 || dot == fileName.length - 1) return null;
    return fileName.substring(dot + 1).toLowerCase();
  }

  static bool _hasIsoBmffHeader(Uint8List bytes) {
    if (bytes.length < 8) return false;
    final boxType = String.fromCharCodes(bytes.sublist(4, 8));
    return boxType == 'ftyp' ||
        boxType == 'moov' ||
        boxType == 'mdat' ||
        boxType == 'free' ||
        boxType == 'wide';
  }

  static bool _hasWebmHeader(Uint8List bytes) {
    if (bytes.length < 4) return false;
    return bytes[0] == 0x1A &&
        bytes[1] == 0x45 &&
        bytes[2] == 0xDF &&
        bytes[3] == 0xA3;
  }

  @override
  bool operator ==(Object other) =>
      other is CustomExerciseVideoAttachment &&
      other.mediaId == mediaId &&
      other.relativePath == relativePath &&
      other.fileName == fileName &&
      other.mimeType == mimeType &&
      other.fileSizeBytes == fileSizeBytes &&
      other.createdAt == createdAt &&
      other.durationMs == durationMs &&
      other.storageScope == storageScope;

  @override
  int get hashCode => Object.hash(
    mediaId,
    relativePath,
    fileName,
    mimeType,
    fileSizeBytes,
    createdAt,
    durationMs,
    storageScope,
  );
}

final RegExp _uuidPattern = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
);

final RegExp _relativePathPattern = RegExp(
  r'^custom_exercise_videos/[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}/[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}\.(mp4|mov|webm)$',
);
