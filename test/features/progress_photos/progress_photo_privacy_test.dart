import 'dart:typed_data';

import 'package:fittrack/features/progress_photos/domain/progress_photo_privacy.dart';
import 'package:fittrack/features/progress_photos/domain/progress_photo_values.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as image_lib;

void main() {
  test('JPEG re-encoding removes EXIF and bakes orientation', () {
    final source = image_lib.Image(width: 3, height: 2)
      ..exif.imageIfd[0x0112] = 6
      ..exif.imageIfd[0x010e] = 'GPS_PRIVATE_MARKER';
    final bytes = image_lib.encodeJpg(source);

    final sanitized = sanitizeProgressPhotoMetadata(
      bytes,
      mimeType: 'image/jpeg',
    );
    final info = image_lib.JpegDecoder().startDecode(sanitized);

    expect(info, isNotNull);
    expect(info!.width, 2);
    expect(info.height, 3);
    expect(_contains(sanitized, 'GPS_PRIVATE_MARKER'), isFalse);
    expect(_contains(sanitized, 'Exif'), isFalse);
  });

  test('PNG removes EXIF and text metadata without changing image data', () {
    final pixels = image_lib.Image(width: 2, height: 2)
      ..setPixelRgb(0, 0, 22, 44, 66);
    final source = _insertPngChunks(image_lib.encodePng(pixels), [
      _pngChunk('eXIf', 'GPS_PRIVATE_MARKER'.codeUnits),
      _pngChunk('iTXt', 'location=private'.codeUnits),
    ]);

    final sanitized = sanitizeProgressPhotoMetadata(
      source,
      mimeType: 'image/png',
    );
    final text = String.fromCharCodes(sanitized);

    expect(text, contains('IDAT'));
    expect(text, isNot(contains('eXIf')));
    expect(text, isNot(contains('GPS_PRIVATE_MARKER')));
    expect(text, isNot(contains('location=private')));
    final decoded = image_lib.decodePng(sanitized);
    expect(decoded, isNotNull);
    expect(decoded!.getPixel(0, 0).r, closeTo(22, 1));
    expect(decoded.getPixel(0, 0).g, closeTo(44, 1));
    expect(decoded.getPixel(0, 0).b, closeTo(66, 1));
  });

  test('PNG invalid chunk checksums fail closed', () {
    final source = Uint8List.fromList(
      image_lib.encodePng(image_lib.Image(width: 1, height: 1)),
    );
    var offset = 8;
    while (String.fromCharCodes(source.sublist(offset + 4, offset + 8)) !=
        'IDAT') {
      offset += 12 + _readBe(source, offset);
    }
    source[offset + 8 + _readBe(source, offset)] ^= 0xff;
    expect(
      () => sanitizeProgressPhotoMetadata(source, mimeType: 'image/png'),
      throwsA(isA<ProgressPhotoValidationException>()),
    );
  });

  test('WebP removes EXIF/XMP and clears feature flags', () {
    final extendedHeader = List<int>.filled(10, 0)
      ..[0] = 0x0c
      ..[4] = 1
      ..[7] = 1;
    final source = _webp([
      _webpChunk('VP8X', extendedHeader),
      _webpChunk('EXIF', 'GPS_PRIVATE_MARKER'.codeUnits),
      _webpChunk('XMP ', 'location=private'.codeUnits),
      _webpChunk('VP8 ', [0x10, 0, 0, 0x9d, 0x01, 0x2a, 2, 0, 2, 0]),
    ]);

    final sanitized = sanitizeProgressPhotoMetadata(
      source,
      mimeType: 'image/webp',
    );
    final text = String.fromCharCodes(sanitized);

    expect(text, contains('VP8 '));
    expect(text, isNot(contains('EXIF')));
    expect(text, isNot(contains('XMP ')));
    expect(text, isNot(contains('GPS_PRIVATE_MARKER')));
    expect(sanitized[20] & 0x0c, 0);
    expect(_readLe(sanitized, 4), sanitized.length - 8);
  });

  test('malformed metadata containers fail closed', () {
    expect(
      () => sanitizeProgressPhotoMetadata(
        Uint8List.fromList([0xff, 0xd8, 0xff]),
        mimeType: 'image/jpeg',
      ),
      throwsA(isA<ProgressPhotoValidationException>()),
    );
    expect(
      () => sanitizeProgressPhotoMetadata(
        Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10]),
        mimeType: 'image/png',
      ),
      throwsA(isA<ProgressPhotoValidationException>()),
    );
    expect(
      () => sanitizeProgressPhotoMetadata(
        Uint8List.fromList([
          ...'RIFF'.codeUnits,
          4,
          0,
          0,
          0,
          ...'WEBP'.codeUnits,
          ...'VP8 '.codeUnits,
          100,
          0,
          0,
          0,
        ]),
        mimeType: 'image/webp',
      ),
      throwsA(isA<ProgressPhotoValidationException>()),
    );
  });
}

bool _contains(List<int> bytes, String value) =>
    String.fromCharCodes(bytes).contains(value);

Uint8List _insertPngChunks(List<int> source, List<List<int>> chunks) {
  final output = BytesBuilder()..add(source.sublist(0, 8));
  var offset = 8;
  var inserted = false;
  while (offset < source.length) {
    final length = _readBe(source, offset);
    final end = offset + 12 + length;
    final type = String.fromCharCodes(source.sublist(offset + 4, offset + 8));
    if (type == 'IDAT' && !inserted) {
      for (final chunk in chunks) {
        output.add(chunk);
      }
      inserted = true;
    }
    output.add(source.sublist(offset, end));
    offset = end;
  }
  return output.takeBytes();
}

List<int> _pngChunk(String type, List<int> data) => [
  ..._be32(data.length),
  ...type.codeUnits,
  ...data,
  ..._be32(_crc32([...type.codeUnits, ...data])),
];

Uint8List _webp(List<List<int>> chunks) {
  final payload = <int>[...'WEBP'.codeUnits, ...chunks.expand((e) => e)];
  return Uint8List.fromList([
    ...'RIFF'.codeUnits,
    ..._le32(payload.length),
    ...payload,
  ]);
}

List<int> _webpChunk(String type, List<int> data) => [
  ...type.codeUnits,
  ..._le32(data.length),
  ...data,
  if (data.length.isOdd) 0,
];

List<int> _be32(int value) => [
  (value >> 24) & 0xff,
  (value >> 16) & 0xff,
  (value >> 8) & 0xff,
  value & 0xff,
];

int _readBe(List<int> bytes, int offset) =>
    (bytes[offset] << 24) |
    (bytes[offset + 1] << 16) |
    (bytes[offset + 2] << 8) |
    bytes[offset + 3];

int _crc32(List<int> bytes) {
  var crc = 0xffffffff;
  for (final byte in bytes) {
    crc ^= byte;
    for (var bit = 0; bit < 8; bit++) {
      crc = (crc & 1) == 1 ? (crc >> 1) ^ 0xedb88320 : crc >> 1;
    }
  }
  return (crc ^ 0xffffffff) & 0xffffffff;
}

List<int> _le32(int value) => [
  value & 0xff,
  (value >> 8) & 0xff,
  (value >> 16) & 0xff,
  (value >> 24) & 0xff,
];

int _readLe(Uint8List bytes, int offset) =>
    bytes[offset] |
    (bytes[offset + 1] << 8) |
    (bytes[offset + 2] << 16) |
    (bytes[offset + 3] << 24);
