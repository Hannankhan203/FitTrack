import 'dart:io';
import 'dart:typed_data';

/// Reproducible generator for FitTrack's Android, iOS, and Web raster branding
/// PNGs derived directly from the canonical FT monogram vector geometry in
/// `android/app/src/main/res/drawable/ic_launcher_foreground.xml` and
/// `lib/shared/widgets/fit_track_logo_mark.dart`.
///
/// Run from repository root:
///   dart run tool/generate_branding_assets.dart
void main() {
  const specs = <_PngSpec>[
    // Android legacy launcher mipmaps (opaque 8-bit RGB, color type 2).
    _PngSpec.opaque(
      'android/app/src/main/res/mipmap-mdpi/ic_launcher.png',
      size: 48,
      cropOrigin: 18,
      cropSpan: 72,
    ),
    _PngSpec.opaque(
      'android/app/src/main/res/mipmap-hdpi/ic_launcher.png',
      size: 72,
      cropOrigin: 18,
      cropSpan: 72,
    ),
    _PngSpec.opaque(
      'android/app/src/main/res/mipmap-xhdpi/ic_launcher.png',
      size: 96,
      cropOrigin: 18,
      cropSpan: 72,
    ),
    _PngSpec.opaque(
      'android/app/src/main/res/mipmap-xxhdpi/ic_launcher.png',
      size: 144,
      cropOrigin: 18,
      cropSpan: 72,
    ),
    _PngSpec.opaque(
      'android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png',
      size: 192,
      cropOrigin: 18,
      cropSpan: 72,
    ),

    // Android pre-API 31 splash logos (transparent 8-bit RGBA, color type 6).
    _PngSpec.transparent(
      'android/app/src/main/res/drawable-mdpi/launch_logo.png',
      size: 120,
      cropOrigin: 0,
      cropSpan: 108,
    ),
    _PngSpec.transparent(
      'android/app/src/main/res/drawable-hdpi/launch_logo.png',
      size: 180,
      cropOrigin: 0,
      cropSpan: 108,
    ),
    _PngSpec.transparent(
      'android/app/src/main/res/drawable-xhdpi/launch_logo.png',
      size: 240,
      cropOrigin: 0,
      cropSpan: 108,
    ),
    _PngSpec.transparent(
      'android/app/src/main/res/drawable-xxhdpi/launch_logo.png',
      size: 360,
      cropOrigin: 0,
      cropSpan: 108,
    ),
    _PngSpec.transparent(
      'android/app/src/main/res/drawable-xxxhdpi/launch_logo.png',
      size: 480,
      cropOrigin: 0,
      cropSpan: 108,
    ),

    // iOS AppIcon.appiconset (opaque 8-bit RGB, color type 2).
    _PngSpec.opaque(
      'ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-20x20@1x.png',
      size: 20,
      cropOrigin: 18,
      cropSpan: 72,
    ),
    _PngSpec.opaque(
      'ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-20x20@2x.png',
      size: 40,
      cropOrigin: 18,
      cropSpan: 72,
    ),
    _PngSpec.opaque(
      'ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-20x20@3x.png',
      size: 60,
      cropOrigin: 18,
      cropSpan: 72,
    ),
    _PngSpec.opaque(
      'ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-29x29@1x.png',
      size: 29,
      cropOrigin: 18,
      cropSpan: 72,
    ),
    _PngSpec.opaque(
      'ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-29x29@2x.png',
      size: 58,
      cropOrigin: 18,
      cropSpan: 72,
    ),
    _PngSpec.opaque(
      'ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-29x29@3x.png',
      size: 87,
      cropOrigin: 18,
      cropSpan: 72,
    ),
    _PngSpec.opaque(
      'ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-40x40@1x.png',
      size: 40,
      cropOrigin: 18,
      cropSpan: 72,
    ),
    _PngSpec.opaque(
      'ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-40x40@2x.png',
      size: 80,
      cropOrigin: 18,
      cropSpan: 72,
    ),
    _PngSpec.opaque(
      'ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-40x40@3x.png',
      size: 120,
      cropOrigin: 18,
      cropSpan: 72,
    ),
    _PngSpec.opaque(
      'ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-60x60@2x.png',
      size: 120,
      cropOrigin: 18,
      cropSpan: 72,
    ),
    _PngSpec.opaque(
      'ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-60x60@3x.png',
      size: 180,
      cropOrigin: 18,
      cropSpan: 72,
    ),
    _PngSpec.opaque(
      'ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-76x76@1x.png',
      size: 76,
      cropOrigin: 18,
      cropSpan: 72,
    ),
    _PngSpec.opaque(
      'ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-76x76@2x.png',
      size: 152,
      cropOrigin: 18,
      cropSpan: 72,
    ),
    _PngSpec.opaque(
      'ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-83.5x83.5@2x.png',
      size: 167,
      cropOrigin: 18,
      cropSpan: 72,
    ),
    _PngSpec.opaque(
      'ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png',
      size: 1024,
      cropOrigin: 18,
      cropSpan: 72,
    ),

    // iOS LaunchImage.imageset (transparent 8-bit RGBA, color type 6).
    _PngSpec.transparent(
      'ios/Runner/Assets.xcassets/LaunchImage.imageset/LaunchImage.png',
      size: 120,
      cropOrigin: 0,
      cropSpan: 108,
    ),
    _PngSpec.transparent(
      'ios/Runner/Assets.xcassets/LaunchImage.imageset/LaunchImage@2x.png',
      size: 240,
      cropOrigin: 0,
      cropSpan: 108,
    ),
    _PngSpec.transparent(
      'ios/Runner/Assets.xcassets/LaunchImage.imageset/LaunchImage@3x.png',
      size: 360,
      cropOrigin: 0,
      cropSpan: 108,
    ),

    // Web favicon and PWA icons (opaque 8-bit RGB, color type 2).
    _PngSpec.opaque(
      'web/favicon.png',
      size: 32,
      cropOrigin: 18,
      cropSpan: 72,
    ),
    _PngSpec.opaque(
      'web/icons/Icon-192.png',
      size: 192,
      cropOrigin: 18,
      cropSpan: 72,
    ),
    _PngSpec.opaque(
      'web/icons/Icon-512.png',
      size: 512,
      cropOrigin: 18,
      cropSpan: 72,
    ),
    _PngSpec.opaque(
      'web/icons/Icon-maskable-192.png',
      size: 192,
      cropOrigin: 0,
      cropSpan: 108,
    ),
    _PngSpec.opaque(
      'web/icons/Icon-maskable-512.png',
      size: 512,
      cropOrigin: 0,
      cropSpan: 108,
    ),
  ];

  for (final spec in specs) {
    final pngBytes = _renderPng(spec);
    final file = File(spec.path);
    file.parent.createSync(recursive: true);
    file.writeAsBytesSync(pngBytes, flush: true);
    _verifyPngHeader(spec, pngBytes);
  }

  stdout.writeln('Generated and verified ${specs.length} FitTrack PNG assets.');
}

class _PngSpec {
  const _PngSpec.opaque(
    this.path, {
    required this.size,
    required this.cropOrigin,
    required this.cropSpan,
  }) : transparent = false;

  const _PngSpec.transparent(
    this.path, {
    required this.size,
    required this.cropOrigin,
    required this.cropSpan,
  }) : transparent = true;

  final String path;
  final int size;
  final double cropOrigin;
  final double cropSpan;
  final bool transparent;
}

class _Point {
  const _Point(this.x, this.y);
  final double x;
  final double y;
}

// Canonical FT monogram geometry from `ic_launcher_foreground.xml`.
const List<_Point> _letterF = <_Point>[
  _Point(29, 33.5),
  _Point(52.5, 33.5),
  _Point(49.5, 41),
  _Point(36.5, 41),
  _Point(36.5, 50.5),
  _Point(49, 50.5),
  _Point(46.2, 57.5),
  _Point(36.5, 57.5),
  _Point(36.5, 74.5),
  _Point(29, 74.5),
];

const List<_Point> _kineticAccent = <_Point>[
  _Point(51.5, 50.5),
  _Point(59.5, 50.5),
  _Point(56.7, 57.5),
  _Point(48.7, 57.5),
];

const List<_Point> _letterT = <_Point>[
  _Point(56.5, 33.5),
  _Point(79, 33.5),
  _Point(79, 41),
  _Point(70, 41),
  _Point(70, 74.5),
  _Point(62.5, 74.5),
  _Point(62.5, 41),
  _Point(53.5, 41),
];

const int _navyR = 0x10;
const int _navyG = 0x1A;
const int _navyB = 0x2C;

const int _limeR = 0xA3;
const int _limeG = 0xFF;
const int _limeB = 0x12;

const int _whiteR = 0xFF;
const int _whiteG = 0xFF;
const int _whiteB = 0xFF;

bool _pointInPolygon(double px, double py, List<_Point> polygon) {
  var inside = false;
  for (var i = 0, j = polygon.length - 1; i < polygon.length; j = i++) {
    final xi = polygon[i].x;
    final yi = polygon[i].y;
    final xj = polygon[j].x;
    final yj = polygon[j].y;
    final intersects =
        ((yi > py) != (yj > py)) &&
        (px < (xj - xi) * (py - yi) / (yj - yi) + xi);
    if (intersects) {
      inside = !inside;
    }
  }
  return inside;
}

Uint8List _renderPng(_PngSpec spec) {
  final size = spec.size;
  final bpp = spec.transparent ? 4 : 3;
  final stride = 1 + size * bpp;
  final scanlines = Uint8List(size * stride);

  const samples = 8;
  const totalSamples = samples * samples;

  for (var y = 0; y < size; y++) {
    final rowOffset = y * stride;
    scanlines[rowOffset] = 0; // PNG filter type 0 (None).

    for (var x = 0; x < size; x++) {
      var covered = 0;
      var sumR = 0;
      var sumG = 0;
      var sumB = 0;

      for (var sy = 0; sy < samples; sy++) {
        final vy =
            spec.cropOrigin +
            ((y + (sy + 0.5) / samples) / size) * spec.cropSpan;
        for (var sx = 0; sx < samples; sx++) {
          final vx =
              spec.cropOrigin +
              ((x + (sx + 0.5) / samples) / size) * spec.cropSpan;

          if (_pointInPolygon(vx, vy, _kineticAccent)) {
            covered++;
            sumR += _limeR;
            sumG += _limeG;
            sumB += _limeB;
          } else if (_pointInPolygon(vx, vy, _letterF) ||
              _pointInPolygon(vx, vy, _letterT)) {
            covered++;
            sumR += _whiteR;
            sumG += _whiteG;
            sumB += _whiteB;
          } else if (!spec.transparent) {
            sumR += _navyR;
            sumG += _navyG;
            sumB += _navyB;
          }
        }
      }

      final pixelOffset = rowOffset + 1 + x * bpp;
      if (spec.transparent) {
        if (covered == 0) {
          scanlines[pixelOffset] = 0;
          scanlines[pixelOffset + 1] = 0;
          scanlines[pixelOffset + 2] = 0;
          scanlines[pixelOffset + 3] = 0;
        } else {
          scanlines[pixelOffset] = (sumR + covered ~/ 2) ~/ covered;
          scanlines[pixelOffset + 1] = (sumG + covered ~/ 2) ~/ covered;
          scanlines[pixelOffset + 2] = (sumB + covered ~/ 2) ~/ covered;
          scanlines[pixelOffset + 3] =
              (covered * 255 + totalSamples ~/ 2) ~/ totalSamples;
        }
      } else {
        scanlines[pixelOffset] = (sumR + totalSamples ~/ 2) ~/ totalSamples;
        scanlines[pixelOffset + 1] = (sumG + totalSamples ~/ 2) ~/ totalSamples;
        scanlines[pixelOffset + 2] = (sumB + totalSamples ~/ 2) ~/ totalSamples;
      }
    }
  }

  return _encodePng(
    width: size,
    height: size,
    colorType: spec.transparent ? 6 : 2,
    scanlines: scanlines,
  );
}

Uint8List _encodePng({
  required int width,
  required int height,
  required int colorType,
  required Uint8List scanlines,
}) {
  final ihdr = ByteData(13)
    ..setUint32(0, width)
    ..setUint32(4, height)
    ..setUint8(8, 8) // bit depth = 8
    ..setUint8(9, colorType) // 2 = RGB, 6 = RGBA
    ..setUint8(10, 0) // compression = deflate
    ..setUint8(11, 0) // filter = adaptive
    ..setUint8(12, 0); // interlace = none

  final idatData = Uint8List.fromList(ZLibCodec(level: 9).encode(scanlines));

  final out = BytesBuilder(copy: false)
    ..add(const <int>[137, 80, 78, 71, 13, 10, 26, 10])
    ..add(_chunk('IHDR', ihdr.buffer.asUint8List()))
    ..add(_chunk('IDAT', idatData))
    ..add(_chunk('IEND', Uint8List(0)));

  return out.takeBytes();
}

Uint8List _chunk(String type, Uint8List data) {
  final header = ByteData(8)
    ..setUint32(0, data.length)
    ..setUint8(4, type.codeUnitAt(0))
    ..setUint8(5, type.codeUnitAt(1))
    ..setUint8(6, type.codeUnitAt(2))
    ..setUint8(7, type.codeUnitAt(3));
  final crcInput = Uint8List(4 + data.length)
    ..setRange(0, 4, header.buffer.asUint8List(4, 4))
    ..setRange(4, 4 + data.length, data);
  final crcBytes = ByteData(4)..setUint32(0, _crc32(crcInput));
  return (BytesBuilder(copy: false)
        ..add(header.buffer.asUint8List())
        ..add(data)
        ..add(crcBytes.buffer.asUint8List()))
      .takeBytes();
}

int _crc32(Uint8List bytes) {
  var crc = 0xffffffff;
  for (final byte in bytes) {
    crc ^= byte;
    for (var bit = 0; bit < 8; bit++) {
      crc = (crc & 1) != 0 ? (crc >>> 1) ^ 0xedb88320 : (crc >>> 1);
    }
  }
  return crc ^ 0xffffffff;
}

void _verifyPngHeader(_PngSpec spec, Uint8List bytes) {
  final data = ByteData.sublistView(bytes);
  final width = data.getUint32(16);
  final height = data.getUint32(20);
  final bitDepth = bytes[24];
  final colorType = bytes[25];
  final expectedColorType = spec.transparent ? 6 : 2;
  if (width != spec.size ||
      height != spec.size ||
      bitDepth != 8 ||
      colorType != expectedColorType) {
    throw StateError(
      'Invalid PNG header for ${spec.path}: '
      '${width}x$height bd=$bitDepth ct=$colorType',
    );
  }
}
