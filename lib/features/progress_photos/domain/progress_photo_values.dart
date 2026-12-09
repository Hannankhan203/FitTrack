import 'dart:math';

import '../../steps/domain/daily_steps_values.dart';

const int maxProgressPhotoBytes = 10 * 1024 * 1024;
const int maxProgressPhotoNoteLength = 1000;
const int maxProgressPhotoDimension = 100000;

final class ProgressPhotoValidationException implements Exception {
  const ProgressPhotoValidationException(this.field);
  final String field;
}

const Map<String, String> progressPhotoExtensions = {
  'image/jpeg': 'jpg',
  'image/png': 'png',
  'image/webp': 'webp',
};

String validateProgressPhotoMime(String value, {String? extension}) {
  final expected = progressPhotoExtensions[value];
  final extensionMatches =
      extension == null ||
      extension == expected ||
      (value == 'image/jpeg' && extension == 'jpeg');
  if (expected == null || !extensionMatches) {
    throw const ProgressPhotoValidationException('mime_type');
  }
  return value;
}

bool progressPhotoContentMatches(List<int> bytes, String mimeType) {
  if (bytes.isEmpty) return false;
  return switch (mimeType) {
    'image/jpeg' =>
      bytes.length >= 3 &&
          bytes[0] == 0xff &&
          bytes[1] == 0xd8 &&
          bytes[2] == 0xff,
    'image/png' =>
      bytes.length >= 8 &&
          const [
            0x89,
            0x50,
            0x4e,
            0x47,
            0x0d,
            0x0a,
            0x1a,
            0x0a,
          ].asMap().entries.every((entry) => bytes[entry.key] == entry.value),
    'image/webp' =>
      bytes.length >= 12 &&
          String.fromCharCodes(bytes.sublist(0, 4)) == 'RIFF' &&
          String.fromCharCodes(bytes.sublist(8, 12)) == 'WEBP',
    _ => false,
  };
}

int validateProgressPhotoSize(int value) {
  if (value < 1 || value > maxProgressPhotoBytes) {
    throw const ProgressPhotoValidationException('file_size_bytes');
  }
  return value;
}

DateTime validateProgressPhotoDate(DateTime value) {
  try {
    return validateStepsEntryDate(value);
  } on DailyStepsValidationException {
    throw const ProgressPhotoValidationException('capture_date');
  }
}

String? validateProgressPhotoNote(String? value) {
  if (value != null && value.runes.length > maxProgressPhotoNoteLength) {
    throw const ProgressPhotoValidationException('note');
  }
  return value;
}

({int? width, int? height}) validateProgressPhotoDimensions(
  int? width,
  int? height,
) {
  if ((width == null) != (height == null) ||
      (width != null && (width < 1 || width > maxProgressPhotoDimension)) ||
      (height != null && (height < 1 || height > maxProgressPhotoDimension))) {
    throw const ProgressPhotoValidationException('dimensions');
  }
  return (width: width, height: height);
}

String progressPhotoUuid(String value, String field) {
  if (!RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
  ).hasMatch(value)) {
    throw ProgressPhotoValidationException(field);
  }
  return value.toLowerCase();
}

/// Generates a UUID v4 without adding a runtime dependency.
String newProgressPhotoUuid() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes.map((value) => value.toRadixString(16).padLeft(2, '0'));
  final value = hex.join();
  return '${value.substring(0, 8)}-${value.substring(8, 12)}-'
      '${value.substring(12, 16)}-${value.substring(16, 20)}-'
      '${value.substring(20)}';
}

String validateProgressPhotoPath(String path, String ownerId, String photoId) {
  final owner = progressPhotoUuid(ownerId, 'owner_user_id');
  final id = progressPhotoUuid(photoId, 'id');
  if (!RegExp(
    '^${RegExp.escape(owner)}/${RegExp.escape(id)}\\.(jpg|png|webp)\$',
  ).hasMatch(path)) {
    throw const ProgressPhotoValidationException('storage_object_path');
  }
  return path;
}

String progressPhotoDateString(DateTime value) {
  final date = validateProgressPhotoDate(value);
  return formatStepsDate(date);
}

DateTime parseProgressPhotoDate(Object? value) {
  try {
    return parseStepsDate(value);
  } on DailyStepsValidationException {
    throw const ProgressPhotoValidationException('capture_date');
  }
}

DateTime progressPhotoTimestamp(Map<String, dynamic> json, String field) {
  final value = json[field];
  if (value is! String) {
    throw ProgressPhotoValidationException(field);
  }
  try {
    return DateTime.parse(value).toUtc();
  } on FormatException {
    throw ProgressPhotoValidationException(field);
  }
}

String progressPhotoRequiredString(Map<String, dynamic> json, String field) {
  final value = json[field];
  if (value is! String || value.trim().isEmpty) {
    throw ProgressPhotoValidationException(field);
  }
  return value;
}

String? progressPhotoOptionalString(Map<String, dynamic> json, String field) {
  final value = json[field];
  if (value == null) return null;
  if (value is! String) throw ProgressPhotoValidationException(field);
  return value;
}

int progressPhotoRequiredInt(Map<String, dynamic> json, String field) {
  final value = json[field];
  if (value is! int) throw ProgressPhotoValidationException(field);
  return value;
}

int? progressPhotoOptionalInt(Map<String, dynamic> json, String field) {
  final value = json[field];
  if (value == null) return null;
  if (value is! int) throw ProgressPhotoValidationException(field);
  return value;
}
