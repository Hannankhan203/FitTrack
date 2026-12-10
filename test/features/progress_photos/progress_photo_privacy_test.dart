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
    final source = _png([
      _pngChunk('IHDR', List<int>.filled(13, 0)),
      _pngChunk('eXIf', 'GPS_PRIVATE_MARKER'.codeUnits),
      _pngChunk('iTXt', 'location=private'.codeUnits),
      _pngChunk('IDAT', [1, 2, 3, 4]),
      _pngChunk('IEND', []),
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
  });

  test('WebP removes EXIF/XMP and clears feature flags', () {
    final extendedHeader = List<int>.filled(10, 0)..[0] = 0x0c;
    final source = _webp([
      _webpChunk('VP8X', extendedHeader),
      _webpChunk('EXIF', 'GPS_PRIVATE_MARKER'.codeUnits),
      _webpChunk('XMP ', 'location=private'.codeUnits),
      _webpChunk('VP8 ', [1, 2, 3]),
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
  });
}

bool _contains(List<int> bytes, String value) =>
    String.fromCharCodes(bytes).contains(value);

Uint8List _png(List<List<int>> chunks) {
  final output = BytesBuilder()..add([137, 80, 78, 71, 13, 10, 26, 10]);
  for (final chunk in chunks) {
    output.add(chunk);
  }
  return output.takeBytes();
}

List<int> _pngChunk(String type, List<int> data) => [
  ..._be32(data.length),
  ...type.codeUnits,
  ...data,
  0,
  0,
  0,
  0,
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
