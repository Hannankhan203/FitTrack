import 'progress_photo_values.dart';
import '../../steps/domain/daily_steps_values.dart';

/// Persisted private photo metadata. [captureDate] is a date-only UTC carrier;
/// [storageObjectPath] is never a URL and is always owner-prefixed.
final class ProgressPhoto {
  ProgressPhoto({
    required String id,
    required String ownerUserId,
    required String storageObjectPath,
    required DateTime captureDate,
    required DateTime createdAt,
    required DateTime updatedAt,
    required String mimeType,
    required int fileSizeBytes,
    required int? imageWidth,
    required int? imageHeight,
    required String? note,
  }) : id = progressPhotoUuid(id, 'id'),
       ownerUserId = progressPhotoUuid(ownerUserId, 'owner_user_id'),
       storageObjectPath = validateProgressPhotoPath(
         storageObjectPath,
         ownerUserId,
         id,
       ),
       captureDate = validateProgressPhotoDate(captureDate),
       createdAt = createdAt.toUtc(),
       updatedAt = updatedAt.toUtc(),
       mimeType = validateProgressPhotoMime(mimeType),
       fileSizeBytes = validateProgressPhotoSize(fileSizeBytes),
       note = validateProgressPhotoNote(note),
       imageWidth = validateProgressPhotoDimensions(
         imageWidth,
         imageHeight,
       ).width,
       imageHeight = validateProgressPhotoDimensions(
         imageWidth,
         imageHeight,
       ).height {
    validateProgressPhotoMime(
      this.mimeType,
      extension: this.storageObjectPath.split('.').last,
    );
    if (this.updatedAt.isBefore(this.createdAt)) {
      throw const ProgressPhotoValidationException('timestamps');
    }
  }

  final String id;
  final String ownerUserId;
  final String storageObjectPath;
  final DateTime captureDate;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String mimeType;
  final int fileSizeBytes;
  final int? imageWidth;
  final int? imageHeight;
  final String? note;

  String get fileExtension => progressPhotoExtensions[mimeType]!;

  Map<String, Object?> toJson() => {
    'id': id,
    'owner_user_id': ownerUserId,
    'storage_object_path': storageObjectPath,
    'capture_date': formatStepsDate(captureDate),
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
    'mime_type': mimeType,
    'file_size_bytes': fileSizeBytes,
    'image_width': imageWidth,
    'image_height': imageHeight,
    'note': note,
  };

  factory ProgressPhoto.fromJson(Map<String, dynamic> json) => ProgressPhoto(
    id: progressPhotoRequiredString(json, 'id'),
    ownerUserId: progressPhotoRequiredString(json, 'owner_user_id'),
    storageObjectPath: progressPhotoRequiredString(json, 'storage_object_path'),
    captureDate: parseProgressPhotoDate(json['capture_date']),
    createdAt: progressPhotoTimestamp(json, 'created_at'),
    updatedAt: progressPhotoTimestamp(json, 'updated_at'),
    mimeType: progressPhotoRequiredString(json, 'mime_type'),
    fileSizeBytes: progressPhotoRequiredInt(json, 'file_size_bytes'),
    imageWidth: progressPhotoOptionalInt(json, 'image_width'),
    imageHeight: progressPhotoOptionalInt(json, 'image_height'),
    note: progressPhotoOptionalString(json, 'note'),
  );
}

/// New photo metadata input. It contains no owner, ID, URL, or storage path;
/// identity and object location are produced by the repository.
final class ProgressPhotoDraft {
  ProgressPhotoDraft({
    required DateTime captureDate,
    required String mimeType,
    required int fileSizeBytes,
    int? imageWidth,
    int? imageHeight,
    String? note,
    String? fileExtension,
  }) : captureDate = validateProgressPhotoDate(captureDate),
       mimeType = validateProgressPhotoMime(mimeType, extension: fileExtension),
       fileSizeBytes = validateProgressPhotoSize(fileSizeBytes),
       note = validateProgressPhotoNote(note),
       imageWidth = validateProgressPhotoDimensions(
         imageWidth,
         imageHeight,
       ).width,
       imageHeight = validateProgressPhotoDimensions(
         imageWidth,
         imageHeight,
       ).height;

  final DateTime captureDate;
  final String mimeType;
  final int fileSizeBytes;
  final int? imageWidth;
  final int? imageHeight;
  final String? note;

  Map<String, Object?> toDatabaseJson({
    required String id,
    required String ownerUserId,
  }) {
    final extension = progressPhotoExtensions[mimeType]!;
    return {
      'id': progressPhotoUuid(id, 'id'),
      'owner_user_id': progressPhotoUuid(ownerUserId, 'owner_user_id'),
      'storage_object_path': '$ownerUserId/$id.$extension',
      'capture_date': formatStepsDate(captureDate),
      'mime_type': mimeType,
      'file_size_bytes': fileSizeBytes,
      'image_width': imageWidth,
      'image_height': imageHeight,
      'note': note,
    };
  }
}

/// Editable metadata only; owner, ID, image data and storage path are immutable.
final class ProgressPhotoUpdate {
  ProgressPhotoUpdate({required DateTime captureDate, String? note})
    : captureDate = validateProgressPhotoDate(captureDate),
      note = validateProgressPhotoNote(note);

  final DateTime captureDate;
  final String? note;

  Map<String, Object?> toDatabaseJson() => {
    'capture_date': formatStepsDate(captureDate),
    'note': note,
  };
}

final class ProgressPhotoFilter {
  ProgressPhotoFilter({
    DateTime? from,
    DateTime? through,
    this.limit = 30,
    DateTime? beforeDate,
    this.beforeId,
  }) : from = from == null ? null : stepsCalendarDate(from),
       through = through == null ? null : stepsCalendarDate(through),
       beforeDate = beforeDate == null ? null : stepsCalendarDate(beforeDate) {
    if (limit < 1 ||
        limit > 100 ||
        (this.from != null &&
            this.through != null &&
            this.from!.isAfter(this.through!)) ||
        ((this.beforeDate == null) != (beforeId == null)) ||
        (beforeId != null &&
            !RegExp(
              r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
            ).hasMatch(beforeId!))) {
      throw const ProgressPhotoValidationException('filter');
    }
  }

  final DateTime? from;
  final DateTime? through;
  final int limit;
  final DateTime? beforeDate;
  final String? beforeId;
}

final class ProgressPhotoPage {
  ProgressPhotoPage({
    required List<ProgressPhoto> photos,
    required this.hasMore,
    required this.nextDate,
    required this.nextId,
  }) : photos = List.unmodifiable(photos) {
    if (hasMore != (nextDate != null && nextId != null)) {
      throw const ProgressPhotoValidationException('page_cursor');
    }
  }

  final List<ProgressPhoto> photos;
  final bool hasMore;
  final DateTime? nextDate;
  final String? nextId;
}
