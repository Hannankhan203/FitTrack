import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'progress_photo_jpeg_sanitizer_stub.dart'
    if (dart.library.js_interop) 'progress_photo_jpeg_sanitizer_web.dart'
    as jpeg_platform;
import 'progress_photo_values.dart';

const _pngSignature = [137, 80, 78, 71, 13, 10, 26, 10];
const _maxImagePixels = 16_000_000;

final Uint32List _crc32Table = _buildCrc32Table();

Uint32List _buildCrc32Table() {
  final table = Uint32List(256);
  for (var i = 0; i < 256; i++) {
    var crc = i;
    for (var bit = 0; bit < 8; bit++) {
      crc = (crc & 1) == 1 ? (crc >>> 1) ^ 0xedb88320 : crc >>> 1;
    }
    table[i] = crc & 0xffffffff;
  }
  return table;
}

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

/// Async upload preparation that uses the browser-native JPEG canvas pipeline
/// on Flutter Web when safe, falling back to the verified Dart sanitizer on
/// native platforms or when orientation/API checks require it.
Future<SanitizedProgressPhotoPayload> prepareProgressPhotoUploadAsync(
  Uint8List input, {
  required String mimeType,
}) async {
  if (input.length > maxProgressPhotoBytes) {
    throw const ProgressPhotoValidationException('file_size_bytes');
  }
  if (!progressPhotoContentMatches(input, mimeType)) {
    throw const ProgressPhotoValidationException('content');
  }
  if (mimeType == 'image/jpeg') {
    try {
      final output = await _sanitizeJpegAsync(input);
      if (output.length > maxProgressPhotoBytes ||
          !progressPhotoContentMatches(output, mimeType)) {
        output.fillRange(0, output.length, 0);
        throw const ProgressPhotoValidationException('sanitized_image');
      }
      return SanitizedProgressPhotoPayload._(output, mimeType);
    } on ProgressPhotoValidationException {
      rethrow;
    } on Object {
      throw const ProgressPhotoValidationException('image_metadata');
    }
  }
  return prepareProgressPhotoUpload(input, mimeType: mimeType);
}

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
  } on Object {
    throw const ProgressPhotoValidationException('image_metadata');
  }
}

Future<Uint8List> _sanitizeJpegAsync(Uint8List input) async {
  final info = img.JpegDecoder().startDecode(input);
  if (info == null || info.width < 1 || info.height < 1) {
    throw const ProgressPhotoValidationException('image_decode');
  }
  if (info.width > maxProgressPhotoDimension ||
      info.height > maxProgressPhotoDimension ||
      info.width * info.height > _maxImagePixels) {
    throw const ProgressPhotoValidationException('image_dimensions');
  }
  final orientation = readJpegExifOrientation(input);
  if (orientation != null) {
    final browserOutput = await jpeg_platform.sanitizeJpegInBrowser(
      input,
      rawWidth: info.width,
      rawHeight: info.height,
      exifOrientation: orientation,
      maxOutputBytes: maxProgressPhotoBytes,
    );
    if (browserOutput != null) {
      final swapsDimensions =
          orientation == 5 ||
          orientation == 6 ||
          orientation == 7 ||
          orientation == 8;
      final expectedWidth = swapsDimensions ? info.height : info.width;
      final expectedHeight = swapsDimensions ? info.width : info.height;
      final outputInfo = img.JpegDecoder().startDecode(browserOutput);
      if (outputInfo == null ||
          outputInfo.width != expectedWidth ||
          outputInfo.height != expectedHeight ||
          outputInfo.width * outputInfo.height > _maxImagePixels ||
          !progressPhotoContentMatches(browserOutput, 'image/jpeg') ||
          hasJpegPrivacyMetadata(browserOutput)) {
        browserOutput.fillRange(0, browserOutput.length, 0);
        throw const ProgressPhotoValidationException('sanitized_image');
      }
      return browserOutput;
    }
  }
  return _sanitizeJpeg(input);
}

Uint8List _sanitizeJpeg(Uint8List input) {
  final decoder = img.JpegDecoder();
  final info = decoder.startDecode(input);
  if (info == null || info.width < 1 || info.height < 1) {
    throw const ProgressPhotoValidationException('image_decode');
  }
  final pixels = info.width * info.height;
  if (info.width > maxProgressPhotoDimension ||
      info.height > maxProgressPhotoDimension ||
      pixels > _maxImagePixels) {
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
  final output = img.encodeJpg(oriented, quality: 95);
  if (hasJpegPrivacyMetadata(output)) {
    output.fillRange(0, output.length, 0);
    throw const ProgressPhotoValidationException('sanitized_image');
  }
  return output;
}

/// Parses the EXIF Orientation tag (`0x0112`) from a JPEG APP1 segment without
/// decoding pixels. Returns `1` when absent, `1..8` when valid, or `null` if
/// an orientation tag is present with an invalid value.
int? readJpegExifOrientation(Uint8List input) {
  if (!progressPhotoContentMatches(input, 'image/jpeg')) return 1;
  var offset = 2;
  while (offset + 1 < input.length) {
    while (offset < input.length && input[offset] == 0xff) {
      offset++;
    }
    if (offset >= input.length) break;
    final marker = input[offset++];
    if (marker == 0xda || marker == 0xd9) break;
    if (marker == 0x00 ||
        marker == 0x01 ||
        (marker >= 0xd0 && marker <= 0xd7)) {
      continue;
    }
    if (offset + 2 > input.length) break;
    final segmentLength = (input[offset] << 8) | input[offset + 1];
    final segmentStart = offset + 2;
    final segmentEnd = offset + segmentLength;
    if (segmentLength < 2 || segmentEnd > input.length) break;

    if (marker == 0xe1 &&
        segmentEnd - segmentStart >= 14 &&
        input[segmentStart] == 0x45 && // E
        input[segmentStart + 1] == 0x78 && // x
        input[segmentStart + 2] == 0x69 && // i
        input[segmentStart + 3] == 0x66 && // f
        input[segmentStart + 4] == 0x00 &&
        input[segmentStart + 5] == 0x00) {
      final tiff = segmentStart + 6;
      final isLittleEndian = input[tiff] == 0x49 && input[tiff + 1] == 0x49;
      final isBigEndian = input[tiff] == 0x4d && input[tiff + 1] == 0x4d;
      if (!isLittleEndian && !isBigEndian) return 1;

      int readU16(int pos) => isLittleEndian
          ? input[pos] | (input[pos + 1] << 8)
          : (input[pos] << 8) | input[pos + 1];
      int readU32(int pos) => isLittleEndian
          ? _readLittleEndian(input, pos)
          : _readBigEndian(input, pos);

      if (readU16(tiff + 2) != 0x002a) return 1;
      final ifd0 = tiff + readU32(tiff + 4);
      if (ifd0 < tiff || ifd0 + 2 > segmentEnd) return 1;
      final entryCount = readU16(ifd0);
      for (var i = 0; i < entryCount; i++) {
        final entry = ifd0 + 2 + i * 12;
        if (entry + 12 > segmentEnd) break;
        if (readU16(entry) == 0x0112 &&
            readU16(entry + 2) == 3 &&
            readU32(entry + 4) == 1) {
          final value = readU16(entry + 8);
          return (value >= 1 && value <= 8) ? value : null;
        }
      }
      return 1;
    }
    offset = segmentEnd;
  }
  return 1;
}

/// Scans JPEG marker segments prior to image scan data (`SOS`) and reports
/// whether privacy-bearing metadata segments (EXIF/GPS/XMP `APP1`, IPTC
/// `APP13`, comments `COM`, or known metadata signatures in `APP2..APP15`)
/// are present.
bool hasJpegPrivacyMetadata(Uint8List input) {
  if (!progressPhotoContentMatches(input, 'image/jpeg')) return true;
  var offset = 2;
  while (offset + 1 < input.length) {
    while (offset < input.length && input[offset] == 0xff) {
      offset++;
    }
    if (offset >= input.length) break;
    final marker = input[offset++];
    if (marker == 0xda || marker == 0xd9) break;
    if (marker == 0x00 ||
        marker == 0x01 ||
        (marker >= 0xd0 && marker <= 0xd7)) {
      continue;
    }
    if (offset + 2 > input.length) return true;
    final segmentLength = (input[offset] << 8) | input[offset + 1];
    final segmentStart = offset + 2;
    final segmentEnd = offset + segmentLength;
    if (segmentLength < 2 || segmentEnd > input.length) return true;

    if (marker == 0xe1 || marker == 0xed || marker == 0xfe) {
      return true;
    }
    if (marker >= 0xe2 && marker <= 0xef) {
      final header = String.fromCharCodes(
        Uint8List.sublistView(
          input,
          segmentStart,
          segmentEnd - segmentStart > 32 ? segmentStart + 32 : segmentEnd,
        ),
      );
      if (header.startsWith('Exif\u0000') ||
          header.startsWith('http://ns.adobe.com/xap') ||
          header.startsWith('Photoshop ')) {
        return true;
      }
    }
    offset = segmentEnd;
  }
  return false;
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
  // Retain full pixel decode verification so zlib-corrupted IDAT payloads with
  // valid chunk CRCs continue to fail closed.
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
    final type = _readAscii4(input, offset + 4);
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
    if (!isMetadata) {
      output.add(Uint8List.sublistView(input, offset, chunkEnd));
    }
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
      !_matchesAscii4(input, 0, 0x52, 0x49, 0x46, 0x46) || // RIFF
      !_matchesAscii4(input, 8, 0x57, 0x45, 0x42, 0x50) || // WEBP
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
  final chunks = <({String type, Uint8List view})>[];
  var offset = 12;
  var removedExif = false;
  var removedXmp = false;
  while (offset < input.length) {
    if (input.length - offset < 8) {
      throw const ProgressPhotoValidationException('image_metadata');
    }
    final type = _readAscii4(input, offset);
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
      chunks.add((type: type, view: Uint8List.sublistView(input, offset, end)));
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
    if (chunk.type == 'VP8X' &&
        chunk.view.length >= 9 &&
        (removedExif || removedXmp)) {
      final headerCopy = Uint8List.fromList(chunk.view);
      if (removedXmp) headerCopy[8] &= ~0x04;
      if (removedExif) headerCopy[8] &= ~0x08;
      output.add(headerCopy);
    } else {
      output.add(chunk.view);
    }
  }
  final result = output.takeBytes();
  _writeLittleEndian(result, 4, result.length - 8);
  return result;
}

bool _matchesAscii4(
  Uint8List bytes,
  int offset,
  int b0,
  int b1,
  int b2,
  int b3,
) =>
    bytes[offset] == b0 &&
    bytes[offset + 1] == b1 &&
    bytes[offset + 2] == b2 &&
    bytes[offset + 3] == b3;

String _readAscii4(Uint8List bytes, int offset) =>
    String.fromCharCodes(Uint8List.sublistView(bytes, offset, offset + 4));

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
    crc = _crc32Table[(crc ^ bytes[offset]) & 0xff] ^ (crc >>> 8);
  }
  return (crc ^ 0xffffffff) & 0xffffffff;
}

void _writeLittleEndian(Uint8List bytes, int offset, int value) {
  bytes[offset] = value & 0xff;
  bytes[offset + 1] = (value >> 8) & 0xff;
  bytes[offset + 2] = (value >> 16) & 0xff;
  bytes[offset + 3] = (value >> 24) & 0xff;
}
