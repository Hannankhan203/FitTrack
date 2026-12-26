import 'dart:async';
import 'dart:js_interop';
import 'dart:math' as math;
import 'dart:typed_data';

import 'progress_photo_values.dart';

const List<double> _webJpegQualities = [0.90, 0.85, 0.78];

@JS('document')
external _JsDocument? get _browserDocument;

@JS('createImageBitmap')
external JSAny? get _createImageBitmapHandle;

@JS('createImageBitmap')
external JSPromise<_JsImageBitmap> _createImageBitmap(
  _JsBlob image, [
  _JsImageBitmapOptions options,
]);

@JS('Blob')
extension type _JsBlob._(JSObject _) implements JSObject {
  external factory _JsBlob(JSArray<JSAny?> parts, [_JsBlobOptions options]);
  external int get size;
  external String get type;
  external JSPromise<JSArrayBuffer> arrayBuffer();
}

extension type _JsBlobOptions._(JSObject _) implements JSObject {
  external factory _JsBlobOptions({String type});
}

extension type _JsImageBitmapOptions._(JSObject _) implements JSObject {
  external factory _JsImageBitmapOptions({String imageOrientation});
}

extension type _JsImageBitmap._(JSObject _) implements JSObject {
  external int get width;
  external int get height;
  external void close();
}

extension type _JsDocument._(JSObject _) implements JSObject {
  external _JsCanvasElement createElement(String tagName);
}

extension type _JsCanvasElement._(JSObject _) implements JSObject {
  external int get width;
  external set width(int value);
  external int get height;
  external set height(int value);
  external _JsCanvasRenderingContext2D? getContext(String contextId);
  external void toBlob(JSFunction callback, [String type, num quality]);
}

extension type _JsCanvasRenderingContext2D._(JSObject _) implements JSObject {
  external void save();
  external void restore();
  external void translate(num x, num y);
  external void rotate(num angle);
  external void scale(num x, num y);
  external void drawImage(
    _JsImageBitmap image,
    num dx,
    num dy,
    num dWidth,
    num dHeight,
  );
}

/// Sanitizes JPEG bytes asynchronously using browser-native `createImageBitmap`
/// and `<canvas>.toBlob('image/jpeg', quality)` so large images do not block
/// the Flutter Web UI thread with pure-Dart decoding and encoding.
///
/// Returns `null` when the browser API is unavailable or when EXIF orientation
/// is a flip/180° (`2`, `3`, `4`) whose application cannot be verified from
/// bitmap dimensions alone—allowing the caller to fall back to the verified
/// pure-Dart sanitizer. Throws [ProgressPhotoValidationException] when a
/// browser-encoded result fails format, dimension, or size checks.
Future<Uint8List?> sanitizeJpegInBrowser(
  Uint8List input, {
  required int rawWidth,
  required int rawHeight,
  required int exifOrientation,
  required int maxOutputBytes,
}) async {
  // Orientations 2, 3, and 4 do not swap width/height, so we cannot verify
  // from bitmap dimensions alone whether an older browser auto-applied them.
  // Fall back to the deterministic pure-Dart orientation bake for those cases.
  if (exifOrientation == 2 || exifOrientation == 3 || exifOrientation == 4) {
    return null;
  }
  final document = _browserDocument;
  if (document == null || _createImageBitmapHandle == null) {
    return null;
  }

  _JsImageBitmap? bitmap;
  _JsCanvasElement? canvas;
  try {
    final sourceBlob = _JsBlob(
      <JSAny?>[input.toJS].toJS,
      _JsBlobOptions(type: 'image/jpeg'),
    );
    bitmap = await _createImageBitmap(
      sourceBlob,
      _JsImageBitmapOptions(imageOrientation: 'from-image'),
    ).toDart;

    final bw = bitmap.width;
    final bh = bitmap.height;
    final needsRotation =
        exifOrientation == 5 ||
        exifOrientation == 6 ||
        exifOrientation == 7 ||
        exifOrientation == 8;

    late final int outWidth;
    late final int outHeight;
    late final int applyOrientation;

    if (!needsRotation) {
      if (bw != rawWidth || bh != rawHeight) {
        throw const ProgressPhotoValidationException('image_dimensions');
      }
      outWidth = rawWidth;
      outHeight = rawHeight;
      applyOrientation = 1;
    } else if (bw == rawHeight && bh == rawWidth) {
      // Browser already applied the 90°/270° EXIF orientation.
      outWidth = rawHeight;
      outHeight = rawWidth;
      applyOrientation = 1;
    } else if (bw == rawWidth && bh == rawHeight) {
      // Browser did not apply EXIF orientation; rotate explicitly on canvas.
      outWidth = rawHeight;
      outHeight = rawWidth;
      applyOrientation = exifOrientation;
    } else {
      throw const ProgressPhotoValidationException('image_dimensions');
    }

    canvas = document.createElement('canvas')
      ..width = outWidth
      ..height = outHeight;
    final context = canvas.getContext('2d');
    if (context == null) {
      return null;
    }

    context.save();
    switch (applyOrientation) {
      case 5:
        context.rotate(math.pi / 2);
        context.scale(1, -1);
      case 6:
        context.translate(outWidth, 0);
        context.rotate(math.pi / 2);
      case 7:
        context.translate(outWidth, outHeight);
        context.rotate(math.pi / 2);
        context.scale(-1, 1);
      case 8:
        context.translate(0, outHeight);
        context.rotate(-math.pi / 2);
      default:
        break;
    }
    context.drawImage(bitmap, 0, 0, bw, bh);
    context.restore();

    for (final quality in _webJpegQualities) {
      final blob = await _canvasToBlob(canvas, 'image/jpeg', quality);
      if (blob == null) {
        throw const ProgressPhotoValidationException('sanitized_image');
      }
      if (blob.type != 'image/jpeg') {
        throw const ProgressPhotoValidationException('sanitized_image');
      }
      if (blob.size > 0 && blob.size <= maxOutputBytes) {
        final buffer = await blob.arrayBuffer().toDart;
        return buffer.toDart.asUint8List();
      }
    }
    throw const ProgressPhotoValidationException('sanitized_image');
  } on ProgressPhotoValidationException {
    rethrow;
  } on Object {
    // Missing/unsupported browser APIs or canvas tainting fall back to the
    // verified pure-Dart sanitizer rather than uploading unsanitized bytes.
    return null;
  } finally {
    bitmap?.close();
    if (canvas != null) {
      canvas
        ..width = 0
        ..height = 0;
    }
  }
}

Future<_JsBlob?> _canvasToBlob(
  _JsCanvasElement canvas,
  String mimeType,
  double quality,
) {
  final completer = Completer<_JsBlob?>();
  final callback = ((_JsBlob? blob) {
    if (!completer.isCompleted) {
      completer.complete(blob);
    }
  }).toJS;
  canvas.toBlob(callback, mimeType, quality);
  return completer.future;
}
