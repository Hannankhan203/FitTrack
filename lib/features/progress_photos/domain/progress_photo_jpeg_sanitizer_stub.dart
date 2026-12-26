import 'dart:typed_data';

/// Non-Web stub: callers use the verified pure-Dart JPEG sanitizer directly.
Future<Uint8List?> sanitizeJpegInBrowser(
  Uint8List input, {
  required int rawWidth,
  required int rawHeight,
  required int exifOrientation,
  required int maxOutputBytes,
}) async => null;
