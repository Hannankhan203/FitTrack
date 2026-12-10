import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'progress_photo_values.dart';

const _pngSignature = [137, 80, 78, 71, 13, 10, 26, 10];
const _maxImagePixels = 16_000_000;

/// A sanitized payload can only be constructed in this library, after the
/// supported container has been validated and its privacy metadata removed.
final class SanitizedProgressPhotoPayload {
  const SanitizedProgressPhotoPayload._(this.bytes, this.mimeType);

  final Uint8List bytes;
  final String mimeType;
}

SanitizedProgressPhotoPayload prepareProgressPhotoUpload(
  Uint8List input, {
  required String mimeType,
}) => SanitizedProgressPhotoPayload._(
  sanitizeProgressPhotoMetadata(input, mimeType: mimeType),
  mimeType,
);

/// Re-encodes JPEGs and removes privacy-bearing metadata chunks from the
/// supported lossless container formats before any bytes reach Storage.
/// Existing remote images are deliberately not touched.
Uint8List sanitizeProgressPhotoMetadata(
  Uint8List input, {
  required String mimeType,
}) {
  if (input.length > maxProgressPhotoBytes) {
    throw const ProgressPhotoValidationException('file_size_bytes');
  }
  if (!progressPhotoContentMatches(input, mimeType)) {
    throw const ProgressPhotoValidationException('content');
  }
  try {
    final output = switch (mimeType) {
      'image/jpeg' => _sanitizeJpeg(input),
      'image/png' => _sanitizePng(input),
      'image/webp' => _sanitizeWebp(input),
      _ => throw const ProgressPhotoValidationException('mime_type'),
    };
    if (output.length > maxProgressPhotoBytes ||
        !progressPhotoContentMatches(output, mimeType)) {
      throw const ProgressPhotoValidationException('sanitized_image');
    }
    return output;
  } on ProgressPhotoValidationException {
    rethrow;
  } on RangeError {
    throw const ProgressPhotoValidationException('image_metadata');
  } on Exception {
    throw const ProgressPhotoValidationException('image_metadata');
  }
}

Uint8List _sanitizeJpeg(Uint8List input) {
  final decoder = img.JpegDecoder();
  final info = decoder.startDecode(input);
  if (info == null || info.width < 1 || info.height < 1) {
    throw const ProgressPhotoValidationException('image_decode');
  }
  final pixels = info.width * info.height;
  if (pixels > _maxImagePixels) {
    throw const ProgressPhotoValidationException('image_dimensions');
  }
  final decoded = decoder.decode(input);
  if (decoded == null) {
    throw const ProgressPhotoValidationException('image_decode');
  }
  final oriented = img.bakeOrientation(decoded)
    ..exif = img.ExifData()
    ..iccProfile = null
    ..textData = null;
  return img.encodeJpg(oriented, quality: 95);
}

Uint8List _sanitizePng(Uint8List input) {
  if (input.length < _pngSignature.length ||
      !_pngSignature.asMap().entries.every(
        (entry) => input[entry.key] == entry.value,
      )) {
    throw const ProgressPhotoValidationException('image_decode');
  }
  final decoder = img.PngDecoder();
  final info = decoder.startDecode(input);
  if (info == null || info.width < 1 || info.height < 1) {
    throw const ProgressPhotoValidationException('image_decode');
  }
  if (info.width * info.height > _maxImagePixels) {
    throw const ProgressPhotoValidationException('image_dimensions');
  }
  if (decoder.decode(input) == null) {
    throw const ProgressPhotoValidationException('image_decode');
  }
  final output = BytesBuilder(copy: false)..add(_pngSignature);
  var offset = _pngSignature.length;
  var foundHeader = false;
  var foundData = false;
  var foundEnd = false;
  while (offset < input.length) {
    if (input.length - offset < 12) {
      throw const ProgressPhotoValidationException('image_metadata');
    }
    final length = _readBigEndian(input, offset);
    final dataStart = offset + 8;
    final dataEnd = dataStart + length;
    final chunkEnd = dataEnd + 4;
    if (length < 0 || chunkEnd < dataEnd || chunkEnd > input.length) {
      throw const ProgressPhotoValidationException('image_metadata');
    }
    final type = String.fromCharCodes(input.sublist(offset + 4, offset + 8));
    if (!foundHeader) {
      if (type != 'IHDR' || length != 13 || offset != _pngSignature.length) {
        throw const ProgressPhotoValidationException('image_metadata');
      }
      foundHeader = true;
      final width = _readBigEndian(input, dataStart);
      final height = _readBigEndian(input, dataStart + 4);
      if (width < 1 || height < 1 || width * height > _maxImagePixels) {
        throw const ProgressPhotoValidationException('image_dimensions');
      }
    } else if (type == 'IHDR') {
      throw const ProgressPhotoValidationException('image_metadata');
    }
    if (_readBigEndian(input, dataEnd) !=
        _pngChunkCrc(input, offset + 4, dataEnd)) {
      throw const ProgressPhotoValidationException('image_checksum');
    }
    if (type == 'IDAT') foundData = true;
    if (type == 'IEND' && length != 0) {
      throw const ProgressPhotoValidationException('image_metadata');
    }
    final isMetadata = const {
      'eXIf',
      'tEXt',
      'iTXt',
      'zTXt',
      'tIME',
    }.contains(type);
    if (!isMetadata) output.add(input.sublist(offset, chunkEnd));
    offset = chunkEnd;
    if (type == 'IEND') {
      foundEnd = true;
      break;
    }
  }
  if (!foundHeader || !foundData || !foundEnd || offset != input.length) {
    throw const ProgressPhotoValidationException('image_metadata');
  }
  return output.takeBytes();
}

Uint8List _sanitizeWebp(Uint8List input) {
  if (input.length < 12 ||
      String.fromCharCodes(input.sublist(0, 4)) != 'RIFF' ||
      String.fromCharCodes(input.sublist(8, 12)) != 'WEBP' ||
      _readLittleEndian(input, 4) != input.length - 8) {
    throw const ProgressPhotoValidationException('image_decode');
  }
  final info = img.WebPDecoder().startDecode(input);
  if (info == null || info.width < 1 || info.height < 1) {
    throw const ProgressPhotoValidationException('image_decode');
  }
  if (info.width * info.height > _maxImagePixels) {
    throw const ProgressPhotoValidationException('image_dimensions');
  }
  final chunks = <({String type, Uint8List bytes})>[];
  var offset = 12;
  var removedExif = false;
  var removedXmp = false;
  while (offset < input.length) {
    if (input.length - offset < 8) {
      throw const ProgressPhotoValidationException('image_metadata');
    }
    final type = String.fromCharCodes(input.sublist(offset, offset + 4));
    final length = _readLittleEndian(input, offset + 4);
    final paddedLength = length + (length.isOdd ? 1 : 0);
    final end = offset + 8 + paddedLength;
    if (end < offset || end > input.length) {
      throw const ProgressPhotoValidationException('image_metadata');
    }
    if (type == 'EXIF') {
      removedExif = true;
    } else if (type == 'XMP ') {
      removedXmp = true;
    } else {
      chunks.add((type: type, bytes: input.sublist(offset, end)));
    }
    offset = end;
  }
  if (offset != input.length) {
    throw const ProgressPhotoValidationException('image_metadata');
  }
  final output = BytesBuilder(copy: false)
    ..add('RIFF'.codeUnits)
    ..add([0, 0, 0, 0])
    ..add('WEBP'.codeUnits);
  for (final chunk in chunks) {
    final bytes = Uint8List.fromList(chunk.bytes);
    if (chunk.type == 'VP8X' &&
        bytes.length >= 9 &&
        (removedExif || removedXmp)) {
      if (removedXmp) bytes[8] &= ~0x04;
      if (removedExif) bytes[8] &= ~0x08;
    }
    output.add(bytes);
  }
  final result = output.takeBytes();
  _writeLittleEndian(result, 4, result.length - 8);
  return result;
}

int _readBigEndian(Uint8List bytes, int offset) =>
    (bytes[offset] << 24) |
    (bytes[offset + 1] << 16) |
    (bytes[offset + 2] << 8) |
    bytes[offset + 3];

int _readLittleEndian(Uint8List bytes, int offset) =>
    bytes[offset] |
    (bytes[offset + 1] << 8) |
    (bytes[offset + 2] << 16) |
    (bytes[offset + 3] << 24);

int _pngChunkCrc(Uint8List bytes, int typeOffset, int dataEnd) {
  var crc = 0xffffffff;
  for (var offset = typeOffset; offset < dataEnd; offset++) {
    crc ^= bytes[offset];
    for (var bit = 0; bit < 8; bit++) {
      crc = (crc & 1) == 1 ? (crc >> 1) ^ 0xedb88320 : crc >> 1;
    }
  }
  return (crc ^ 0xffffffff) & 0xffffffff;
}

void _writeLittleEndian(Uint8List bytes, int offset, int value) {
  bytes[offset] = value & 0xff;
  bytes[offset + 1] = (value >> 8) & 0xff;
  bytes[offset + 2] = (value >> 16) & 0xff;
  bytes[offset + 3] = (value >> 24) & 0xff;
}
