import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as image_lib;

const List<int> _pngSignature = <int>[137, 80, 78, 71, 13, 10, 26, 10];

const int _navyR = 0x10;
const int _navyG = 0x1A;
const int _navyB = 0x2C;

const int _limeR = 0xA3;
const int _limeG = 0xFF;
const int _limeB = 0x12;

const int _whiteR = 0xFF;
const int _whiteG = 0xFF;
const int _whiteB = 0xFF;

class _PixelBounds {
  const _PixelBounds({
    required this.minX,
    required this.maxX,
    required this.minY,
    required this.maxY,
    required this.maxRadiusFromCenter,
  });

  final int minX;
  final int maxX;
  final int minY;
  final int maxY;
  final double maxRadiusFromCenter;
}

int _crc32(Uint8List bytes) {
  var crc = 0xffffffff;
  for (final byte in bytes) {
    crc ^= byte;
    for (var bit = 0; bit < 8; bit++) {
      crc = (crc & 1) != 0 ? (crc >>> 1) ^ 0xedb88320 : (crc >>> 1);
    }
  }
  return (crc ^ 0xffffffff) & 0xffffffff;
}

image_lib.Image _inspectAndDecodePng(
  String relativePath, {
  required String platformLabel,
  required int expectedWidth,
  required int expectedHeight,
  required int expectedColorType,
}) {
  final file = File(relativePath);
  expect(
    file.existsSync(),
    isTrue,
    reason: '[$platformLabel] Missing PNG asset: $relativePath',
  );

  final bytes = file.readAsBytesSync();
  expect(
    bytes.length,
    greaterThanOrEqualTo(33),
    reason: '[$platformLabel] Truncated PNG asset: $relativePath',
  );
  expect(
    bytes.sublist(0, _pngSignature.length),
    _pngSignature,
    reason: '[$platformLabel] Invalid PNG signature: $relativePath',
  );

  final data = ByteData.sublistView(bytes);
  final chunkTypes = <String>[];
  final idatBytes = BytesBuilder(copy: false);

  var offset = _pngSignature.length;
  var foundIhdr = false;
  var foundIend = false;
  var width = 0;
  var height = 0;
  var bitDepth = 0;
  var colorType = -1;

  while (offset < bytes.length) {
    expect(
      bytes.length - offset,
      greaterThanOrEqualTo(12),
      reason: '[$platformLabel] Truncated PNG chunk header in $relativePath',
    );
    expect(
      foundIend,
      isFalse,
      reason: '[$platformLabel] Unexpected trailing data after IEND in '
          '$relativePath',
    );

    final length = data.getUint32(offset);
    final dataStart = offset + 8;
    final dataEnd = dataStart + length;
    final chunkEnd = dataEnd + 4;

    expect(
      chunkEnd,
      lessThanOrEqualTo(bytes.length),
      reason: '[$platformLabel] PNG chunk exceeds file length in $relativePath',
    );

    final type = String.fromCharCodes(bytes.sublist(offset + 4, dataStart));
    chunkTypes.add(type);

    final expectedCrc = _crc32(
      Uint8List.sublistView(bytes, offset + 4, dataEnd),
    );
    final actualCrc = data.getUint32(dataEnd);
    expect(
      actualCrc,
      expectedCrc,
      reason: '[$platformLabel] Invalid CRC32 for chunk $type in $relativePath',
    );

    expect(
      type,
      isNot('PLTE'),
      reason: '[$platformLabel] Unexpected PLTE chunk in $relativePath',
    );
    expect(
      type,
      isNot('tRNS'),
      reason: '[$platformLabel] Unexpected tRNS chunk in $relativePath',
    );

    if (!foundIhdr) {
      expect(
        type,
        'IHDR',
        reason: '[$platformLabel] First PNG chunk must be IHDR in '
            '$relativePath',
      );
      expect(
        length,
        13,
        reason: '[$platformLabel] Invalid IHDR length in $relativePath',
      );
      foundIhdr = true;
      width = data.getUint32(dataStart);
      height = data.getUint32(dataStart + 4);
      bitDepth = bytes[dataStart + 8];
      colorType = bytes[dataStart + 9];
      final compression = bytes[dataStart + 10];
      final filter = bytes[dataStart + 11];
      final interlace = bytes[dataStart + 12];

      expect(
        compression,
        0,
        reason: '[$platformLabel] Unsupported PNG compression in $relativePath',
      );
      expect(
        filter,
        0,
        reason: '[$platformLabel] Unsupported PNG filter method in '
            '$relativePath',
      );
      expect(
        interlace,
        0,
        reason: '[$platformLabel] PNG must be non-interlaced in $relativePath',
      );
    } else {
      expect(
        type,
        isNot('IHDR'),
        reason: '[$platformLabel] Duplicate IHDR chunk in $relativePath',
      );
    }

    if (type == 'IDAT') {
      idatBytes.add(Uint8List.sublistView(bytes, dataStart, dataEnd));
    } else if (type == 'IEND') {
      expect(
        length,
        0,
        reason: '[$platformLabel] Non-empty IEND chunk in $relativePath',
      );
      foundIend = true;
    }

    offset = chunkEnd;
  }

  expect(
    foundIhdr,
    isTrue,
    reason: '[$platformLabel] Missing IHDR chunk in $relativePath',
  );
  expect(
    chunkTypes.contains('IDAT'),
    isTrue,
    reason: '[$platformLabel] Missing IDAT chunk in $relativePath',
  );
  expect(
    foundIend,
    isTrue,
    reason: '[$platformLabel] Missing IEND chunk in $relativePath',
  );
  expect(
    offset,
    bytes.length,
    reason: '[$platformLabel] Unparsed trailing bytes in $relativePath',
  );

  expect(
    width,
    expectedWidth,
    reason: '[$platformLabel] Unexpected width in $relativePath',
  );
  expect(
    height,
    expectedHeight,
    reason: '[$platformLabel] Unexpected height in $relativePath',
  );
  expect(
    bitDepth,
    8,
    reason: '[$platformLabel] Bit depth must be 8 in $relativePath',
  );
  expect(
    colorType,
    expectedColorType,
    reason: '[$platformLabel] Unexpected PNG color type in $relativePath',
  );

  final compressedIdat = idatBytes.takeBytes();
  late final List<int> rawScanlines;
  try {
    rawScanlines = zlib.decode(compressedIdat);
  } on Object catch (error) {
    fail(
      '[$platformLabel] IDAT zlib decompression failed for $relativePath: '
      '$error',
    );
  }

  final expectedChannels = expectedColorType == 6 ? 4 : 3;
  final stride = 1 + expectedWidth * expectedChannels;
  expect(
    rawScanlines.length,
    expectedHeight * stride,
    reason: '[$platformLabel] Decompressed scanline length mismatch in '
        '$relativePath',
  );
  for (var y = 0; y < expectedHeight; y++) {
    final filterType = rawScanlines[y * stride];
    expect(
      filterType,
      inInclusiveRange(0, 4),
      reason: '[$platformLabel] Invalid PNG scanline filter type $filterType '
          'at row $y in $relativePath',
    );
  }

  final decoded = image_lib.decodePng(bytes);
  expect(
    decoded,
    isNotNull,
    reason: '[$platformLabel] package:image decodePng returned null for '
        '$relativePath',
  );
  final image = decoded!;
  expect(
    image.width,
    expectedWidth,
    reason: '[$platformLabel] Decoded width mismatch in $relativePath',
  );
  expect(
    image.height,
    expectedHeight,
    reason: '[$platformLabel] Decoded height mismatch in $relativePath',
  );
  expect(
    image.numChannels,
    expectedChannels,
    reason: '[$platformLabel] Decoded channel count mismatch in $relativePath',
  );

  return image;
}

bool _isExactColor(int r, int g, int b, int targetR, int targetG, int targetB) =>
    r == targetR && g == targetG && b == targetB;

bool _isPaletteBlend(int r, int g, int b) {
  // Any convex combination of Midnight Navy (#101A2C), White (#FFFFFF), and
  // Electric Lime (#A3FF12) stays within [16..255, 26..255, 18..255], satisfies
  // B - R <= 28, and satisfies R - G <= 0. Allowing small integer rounding
  // margin cleanly rejects Flutter template blue (B - R > 80) and off-brand
  // colors while permitting anti-aliased edge transitions.
  return r >= 15 && g >= 25 && b >= 17 && (b - r) <= 32 && (r - g) <= 3;
}

_PixelBounds _verifyOpaqueBrandingAsset(
  String relativePath, {
  required String platformLabel,
  required int expectedSize,
}) {
  final image = _inspectAndDecodePng(
    relativePath,
    platformLabel: platformLabel,
    expectedWidth: expectedSize,
    expectedHeight: expectedSize,
    expectedColorType: 2,
  );
  final width = image.width;
  final height = image.height;
  final centerX = width / 2.0;
  final centerY = height / 2.0;

  var navyPixels = 0;
  var whitePixels = 0;
  var limePixels = 0;
  var whiteInLeftHalf = false;
  var whiteInRightHalf = false;
  var limeInCenterBand = false;

  var minX = width;
  var maxX = -1;
  var minY = height;
  var maxY = -1;
  var maxRadius = 0.0;

  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final pixel = image.getPixel(x, y);
      final r = pixel.r.toInt();
      final g = pixel.g.toInt();
      final b = pixel.b.toInt();
      final a = pixel.a.toInt();

      expect(
        a,
        255,
        reason: '[$platformLabel] Opaque asset $relativePath contains '
            'transparent pixel at ($x, $y)',
      );

      final isBorder = x == 0 || x == width - 1 || y == 0 || y == height - 1;
      final isNavy = _isExactColor(r, g, b, _navyR, _navyG, _navyB);
      if (isBorder) {
        expect(
          isNavy,
          isTrue,
          reason: '[$platformLabel] Outer border pixel ($x, $y) in '
              '$relativePath is not Midnight Navy #101A2C '
              '(got #$r/$g/$b)',
        );
      }

      if (isNavy) {
        navyPixels++;
        continue;
      }

      minX = math.min(minX, x);
      maxX = math.max(maxX, x);
      minY = math.min(minY, y);
      maxY = math.max(maxY, y);
      final dx = (x + 0.5) - centerX;
      final dy = (y + 0.5) - centerY;
      final radius = math.sqrt(dx * dx + dy * dy);
      maxRadius = math.max(maxRadius, radius);

      if (_isExactColor(r, g, b, _whiteR, _whiteG, _whiteB)) {
        whitePixels++;
        if (x < width / 2) {
          whiteInLeftHalf = true;
        } else {
          whiteInRightHalf = true;
        }
      } else if (_isExactColor(r, g, b, _limeR, _limeG, _limeB)) {
        limePixels++;
        if (x >= width * 0.25 &&
            x <= width * 0.75 &&
            y >= height * 0.35 &&
            y <= height * 0.70) {
          limeInCenterBand = true;
        }
      } else {
        expect(
          _isPaletteBlend(r, g, b),
          isTrue,
          reason: '[$platformLabel] Off-palette pixel ($r, $g, $b) at '
              '($x, $y) in $relativePath (possible residual template artwork)',
        );
      }
    }
  }

  final totalPixels = width * height;
  expect(
    navyPixels / totalPixels,
    greaterThanOrEqualTo(0.50),
    reason: '[$platformLabel] Expected Midnight Navy background majority in '
        '$relativePath (navy=$navyPixels/$totalPixels)',
  );
  expect(
    whitePixels,
    greaterThan(0),
    reason: '[$platformLabel] Missing #FFFFFF monogram pixels in $relativePath',
  );
  expect(
    whiteInLeftHalf && whiteInRightHalf,
    isTrue,
    reason: '[$platformLabel] White FT monogram does not span both halves in '
        '$relativePath',
  );
  expect(
    limePixels,
    greaterThan(0),
    reason: '[$platformLabel] Missing #A3FF12 kinetic accent pixels in '
        '$relativePath',
  );
  expect(
    limeInCenterBand,
    isTrue,
    reason: '[$platformLabel] Electric Lime accent is outside expected central '
        'band in $relativePath',
  );

  return _PixelBounds(
    minX: minX,
    maxX: maxX,
    minY: minY,
    maxY: maxY,
    maxRadiusFromCenter: maxRadius,
  );
}

void _verifyTransparentSplashAsset(
  String relativePath, {
  required String platformLabel,
  required int expectedSize,
}) {
  final image = _inspectAndDecodePng(
    relativePath,
    platformLabel: platformLabel,
    expectedWidth: expectedSize,
    expectedHeight: expectedSize,
    expectedColorType: 6,
  );
  final width = image.width;
  final height = image.height;

  final marginX = (width * 0.20).floor();
  final marginY = (height * 0.20).floor();

  var transparentPixels = 0;
  var opaqueWhitePixels = 0;
  var opaqueLimePixels = 0;
  var whiteInLeftHalf = false;
  var whiteInRightHalf = false;
  var limeInCenterBand = false;

  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final pixel = image.getPixel(x, y);
      final r = pixel.r.toInt();
      final g = pixel.g.toInt();
      final b = pixel.b.toInt();
      final a = pixel.a.toInt();

      final inOuterMargin =
          x < marginX ||
          x >= width - marginX ||
          y < marginY ||
          y >= height - marginY;

      if (inOuterMargin) {
        expect(
          a,
          0,
          reason: '[$platformLabel] Expected transparent outer margin at '
              '($x, $y) in $relativePath (got alpha=$a)',
        );
      }

      if (a == 0) {
        transparentPixels++;
        expect(
          r == 0 && g == 0 && b == 0,
          isTrue,
          reason: '[$platformLabel] Transparent pixel ($x, $y) in '
              '$relativePath contains non-zero RGB ($r, $g, $b)',
        );
        continue;
      }

      expect(
        _isExactColor(r, g, b, _navyR, _navyG, _navyB),
        isFalse,
        reason: '[$platformLabel] Transparent splash $relativePath contains '
            'unexpected Midnight Navy background pixel at ($x, $y)',
      );
      expect(
        g >= 254 && r >= 162,
        isTrue,
        reason: '[$platformLabel] Unexpected non-monogram color ($r, $g, $b, '
            'a=$a) at ($x, $y) in transparent splash $relativePath',
      );

      if (a == 255) {
        if (_isExactColor(r, g, b, _whiteR, _whiteG, _whiteB)) {
          opaqueWhitePixels++;
          if (x < width / 2) {
            whiteInLeftHalf = true;
          } else {
            whiteInRightHalf = true;
          }
        } else if (_isExactColor(r, g, b, _limeR, _limeG, _limeB)) {
          opaqueLimePixels++;
          if (x >= width * 0.25 &&
              x <= width * 0.75 &&
              y >= height * 0.35 &&
              y <= height * 0.70) {
            limeInCenterBand = true;
          }
        } else {
          fail(
            '[$platformLabel] Unexpected opaque color ($r, $g, $b) at '
            '($x, $y) in $relativePath',
          );
        }
      }
    }
  }

  expect(
    transparentPixels,
    greaterThan(0),
    reason: '[$platformLabel] Expected transparent pixels in $relativePath',
  );
  expect(
    opaqueWhitePixels,
    greaterThan(0),
    reason: '[$platformLabel] Missing opaque #FFFFFF monogram pixels in '
        '$relativePath',
  );
  expect(
    whiteInLeftHalf && whiteInRightHalf,
    isTrue,
    reason: '[$platformLabel] White FT monogram does not span both halves in '
        '$relativePath',
  );
  expect(
    opaqueLimePixels,
    greaterThan(0),
    reason: '[$platformLabel] Missing opaque #A3FF12 kinetic accent pixels in '
        '$relativePath',
  );
  expect(
    limeInCenterBand,
    isTrue,
    reason: '[$platformLabel] Electric Lime accent is outside expected central '
        'band in $relativePath',
  );
}

void _verifyMaskableSafeZone(
  String relativePath,
  _PixelBounds bounds,
  int size,
) {
  expect(
    bounds.minX <= bounds.maxX && bounds.minY <= bounds.maxY,
    isTrue,
    reason: '[Web maskable] No visible non-background branding found in '
        '$relativePath',
  );

  // Central 80% safe zone leaves 10% inset on every side (and an inscribed
  // circle of radius 0.40 * size). Allow 1 px tolerance for anti-aliasing.
  final minSafeCoord = size * 0.10 - 1.0;
  final maxSafeCoord = size * 0.90;
  final maxSafeRadius = size * 0.40 + 1.0;

  expect(
    bounds.minX.toDouble(),
    greaterThanOrEqualTo(minSafeCoord),
    reason: '[Web maskable] Left branding edge (${bounds.minX}) leaves 80% '
        'safe zone (>= ${minSafeCoord.toStringAsFixed(1)}) in $relativePath',
  );
  expect(
    bounds.maxX.toDouble(),
    lessThanOrEqualTo(maxSafeCoord),
    reason: '[Web maskable] Right branding edge (${bounds.maxX}) leaves 80% '
        'safe zone (<= ${maxSafeCoord.toStringAsFixed(1)}) in $relativePath',
  );
  expect(
    bounds.minY.toDouble(),
    greaterThanOrEqualTo(minSafeCoord),
    reason: '[Web maskable] Top branding edge (${bounds.minY}) leaves 80% '
        'safe zone (>= ${minSafeCoord.toStringAsFixed(1)}) in $relativePath',
  );
  expect(
    bounds.maxY.toDouble(),
    lessThanOrEqualTo(maxSafeCoord),
    reason: '[Web maskable] Bottom branding edge (${bounds.maxY}) leaves 80% '
        'safe zone (<= ${maxSafeCoord.toStringAsFixed(1)}) in $relativePath',
  );
  expect(
    bounds.maxRadiusFromCenter,
    lessThanOrEqualTo(maxSafeRadius),
    reason: '[Web maskable] Branding radial extent '
        '(${bounds.maxRadiusFromCenter.toStringAsFixed(2)}) exceeds W3C 80% '
        'circular safe zone (${maxSafeRadius.toStringAsFixed(2)}) in '
        '$relativePath',
  );
}

void main() {
  group('Android branding assets and configuration', () {
    test(
      'adaptive icon XML references background, foreground, and monochrome',
      () {
        final adaptiveXml = File(
          'android/app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml',
        ).readAsStringSync();
        expect(adaptiveXml, contains('@drawable/ic_launcher_background'));
        expect(adaptiveXml, contains('@drawable/ic_launcher_foreground'));
        expect(adaptiveXml, contains('@drawable/ic_launcher_monochrome'));

        final colorsXml = File('android/app/src/main/res/values/colors.xml')
            .readAsStringSync();
        expect(
          colorsXml,
          contains('<color name="ic_launcher_background">#101A2C</color>'),
        );
        expect(
          colorsXml,
          contains('<color name="launch_background_color">#101A2C</color>'),
        );

        final backgroundXml = File(
          'android/app/src/main/res/drawable/ic_launcher_background.xml',
        ).readAsStringSync();
        expect(backgroundXml, contains('@color/ic_launcher_background'));

        final foregroundXml = File(
          'android/app/src/main/res/drawable/ic_launcher_foreground.xml',
        ).readAsStringSync();
        expect(foregroundXml, contains('#FFFFFF'));
        expect(foregroundXml, contains('#A3FF12'));
        expect(foregroundXml, contains('M29,33.5'));
        expect(foregroundXml, contains('M51.5,50.5'));
        expect(foregroundXml, contains('M56.5,33.5'));

        final monochromeXml = File(
          'android/app/src/main/res/drawable/ic_launcher_monochrome.xml',
        ).readAsStringSync();
        expect(monochromeXml, contains('android:fillColor="#FFFFFF"'));
        expect(monochromeXml, contains('android:fillAlpha="0.60"'));
        expect(monochromeXml, isNot(contains('#101A2C')));
      },
    );

    test(
      'launcher mipmap PNGs pass structural and canonical pixel validation',
      () {
        const expectedMipmaps = <String, int>{
          'android/app/src/main/res/mipmap-mdpi/ic_launcher.png': 48,
          'android/app/src/main/res/mipmap-hdpi/ic_launcher.png': 72,
          'android/app/src/main/res/mipmap-xhdpi/ic_launcher.png': 96,
          'android/app/src/main/res/mipmap-xxhdpi/ic_launcher.png': 144,
          'android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png': 192,
        };
        for (final entry in expectedMipmaps.entries) {
          _verifyOpaqueBrandingAsset(
            entry.key,
            platformLabel: 'Android launcher',
            expectedSize: entry.value,
          );
        }
      },
    );

    test(
      'legacy splash logo PNGs pass structural and transparent pixel '
      'validation',
      () {
        const expectedSplashLogos = <String, int>{
          'android/app/src/main/res/drawable-mdpi/launch_logo.png': 120,
          'android/app/src/main/res/drawable-hdpi/launch_logo.png': 180,
          'android/app/src/main/res/drawable-xhdpi/launch_logo.png': 240,
          'android/app/src/main/res/drawable-xxhdpi/launch_logo.png': 360,
          'android/app/src/main/res/drawable-xxxhdpi/launch_logo.png': 480,
        };
        for (final entry in expectedSplashLogos.entries) {
          _verifyTransparentSplashAsset(
            entry.key,
            platformLabel: 'Android splash',
            expectedSize: entry.value,
          );
        }
      },
    );

    test(
      'launch splash configs, Android 12+ monogram, and manifest align',
      () {
        for (final path in const <String>[
          'android/app/src/main/res/drawable/launch_background.xml',
          'android/app/src/main/res/drawable-v21/launch_background.xml',
        ]) {
          final xml = File(path).readAsStringSync();
          expect(xml, contains('@color/launch_background_color'), reason: path);
          expect(xml, contains('@drawable/launch_logo'), reason: path);
        }

        for (final path in const <String>[
          'android/app/src/main/res/values/styles.xml',
          'android/app/src/main/res/values-night/styles.xml',
        ]) {
          final xml = File(path).readAsStringSync();
          expect(xml, contains('name="LaunchTheme"'), reason: path);
          expect(
            xml,
            contains('@drawable/launch_background'),
            reason: path,
          );
        }

        for (final path in const <String>[
          'android/app/src/main/res/values-v31/styles.xml',
          'android/app/src/main/res/values-night-v31/styles.xml',
        ]) {
          final xml = File(path).readAsStringSync();
          expect(
            xml,
            contains('android:windowBackground">@drawable/launch_background'),
            reason: path,
          );
          expect(
            xml,
            contains('android:windowSplashScreenBackground'),
            reason: path,
          );
          expect(
            xml,
            contains('@color/launch_background_color'),
            reason: path,
          );
          expect(
            xml,
            contains('android:windowSplashScreenAnimatedIcon'),
            reason: path,
          );
          expect(xml, contains('@drawable/ic_splash_monogram'), reason: path);
        }

        final splashMonogramXml = File(
          'android/app/src/main/res/drawable/ic_splash_monogram.xml',
        ).readAsStringSync();
        expect(splashMonogramXml, contains('#FFFFFF'));
        expect(splashMonogramXml, contains('#A3FF12'));
        expect(splashMonogramXml, isNot(contains('#101A2C')));
        expect(splashMonogramXml, contains('M29,33.5'));
        expect(splashMonogramXml, contains('M51.5,50.5'));
        expect(splashMonogramXml, contains('M56.5,33.5'));

        final manifest = File('android/app/src/main/AndroidManifest.xml')
            .readAsStringSync();
        expect(manifest, contains('android:label="FitTrack"'));
        expect(manifest, contains('android:icon="@mipmap/ic_launcher"'));
        expect(manifest, contains('android:scheme="com.example.fittrack"'));
      },
    );
  });

  group('iOS branding assets and metadata', () {
    test(
      'AppIcon.appiconset Contents.json and all 15 referenced PNGs pass '
      'structural and pixel validation',
      () {
        const iconDir = 'ios/Runner/Assets.xcassets/AppIcon.appiconset';
        final contents =
            jsonDecode(File('$iconDir/Contents.json').readAsStringSync())
                as Map<String, dynamic>;

        final info = contents['info'] as Map<String, dynamic>?;
        expect(info, isNotNull, reason: 'AppIcon Contents.json missing info');
        expect(info!['version'], 1);
        expect(info['author'], 'xcode');

        final images = (contents['images'] as List<dynamic>)
            .cast<Map<String, dynamic>>();
        expect(images, isNotEmpty);

        final verifiedFiles = <String, int>{};
        final idioms = <String>{};

        for (final image in images) {
          final filename = image['filename'] as String?;
          final sizeStr = image['size'] as String?;
          final scaleStr = image['scale'] as String?;
          final idiom = image['idiom'] as String?;

          expect(filename, isNotNull);
          expect(sizeStr, isNotNull);
          expect(scaleStr, isNotNull);
          expect(idiom, isNotNull);
          idioms.add(idiom!);

          final sizePts = double.parse(sizeStr!.split('x').first);
          final scale = int.parse(scaleStr!.replaceAll('x', ''));
          final expectedPx = (sizePts * scale).round();

          final existingPx = verifiedFiles[filename!];
          if (existingPx != null) {
            expect(
              existingPx,
              expectedPx,
              reason: 'Conflicting scale/size for shared iOS AppIcon $filename',
            );
            continue;
          }

          _verifyOpaqueBrandingAsset(
            '$iconDir/$filename',
            platformLabel: 'iOS AppIcon',
            expectedSize: expectedPx,
          );
          verifiedFiles[filename] = expectedPx;
        }

        expect(
          verifiedFiles.length,
          15,
          reason: 'Expected 15 unique iOS AppIcon PNG files',
        );
        expect(
          idioms,
          containsAll(const <String>['iphone', 'ipad', 'ios-marketing']),
        );
      },
    );

    test(
      'LaunchImage.imageset, LaunchScreen.storyboard, and Info.plist match '
      'FitTrack brand',
      () {
        const launchDir = 'ios/Runner/Assets.xcassets/LaunchImage.imageset';
        final contents =
            jsonDecode(File('$launchDir/Contents.json').readAsStringSync())
                as Map<String, dynamic>;

        final info = contents['info'] as Map<String, dynamic>?;
        expect(
          info,
          isNotNull,
          reason: 'LaunchImage Contents.json missing info',
        );
        expect(info!['version'], 1);
        expect(info['author'], 'xcode');

        final images = (contents['images'] as List<dynamic>)
            .cast<Map<String, dynamic>>();
        expect(images.length, 3);

        const expectedByScale = <String, ({String filename, int size})>{
          '1x': (filename: 'LaunchImage.png', size: 120),
          '2x': (filename: 'LaunchImage@2x.png', size: 240),
          '3x': (filename: 'LaunchImage@3x.png', size: 360),
        };
        final seenScales = <String>{};

        for (final image in images) {
          final scale = image['scale'] as String?;
          final filename = image['filename'] as String?;
          expect(scale, isNotNull);
          expect(expectedByScale.containsKey(scale), isTrue);
          seenScales.add(scale!);

          final expected = expectedByScale[scale]!;
          expect(filename, expected.filename);

          _verifyTransparentSplashAsset(
            '$launchDir/${expected.filename}',
            platformLabel: 'iOS LaunchImage',
            expectedSize: expected.size,
          );
        }
        expect(seenScales, expectedByScale.keys.toSet());

        final storyboard = File('ios/Runner/Base.lproj/LaunchScreen.storyboard')
            .readAsStringSync();
        expect(
          storyboard,
          contains(
            'red="0.062745098039215685" green="0.10196078431372549" '
            'blue="0.17254901960784313"',
          ),
        );
        expect(storyboard, contains('image="LaunchImage"'));
        expect(
          storyboard,
          contains('<image name="LaunchImage" width="120" height="120"/>'),
        );

        final infoPlist = File('ios/Runner/Info.plist')
            .readAsStringSync()
            .replaceAll('\r\n', '\n');
        expect(
          infoPlist,
          contains(
            '<key>CFBundleDisplayName</key>\n\t<string>FitTrack</string>',
          ),
        );
        expect(
          infoPlist,
          contains(
            '<key>UILaunchStoryboardName</key>\n\t<string>LaunchScreen</string>',
          ),
        );
        expect(
          infoPlist,
          contains(
            '<key>CFBundleIdentifier</key>\n\t'
            '<string>\$(PRODUCT_BUNDLE_IDENTIFIER)</string>',
          ),
        );
      },
    );
  });

  group('Web branding icons and metadata', () {
    test(
      'manifest.json and index.html declare FitTrack identity, colors, and '
      'icon links',
      () {
        final manifest =
            jsonDecode(File('web/manifest.json').readAsStringSync())
                as Map<String, dynamic>;
        expect(manifest['name'], 'FitTrack');
        expect(manifest['short_name'], 'FitTrack');
        expect(manifest['background_color'], '#101A2C');
        expect(manifest['theme_color'], '#101A2C');

        final icons = (manifest['icons'] as List<dynamic>)
            .cast<Map<String, dynamic>>();
        expect(icons.length, 4);

        final bySrc = <String, Map<String, dynamic>>{};
        for (final icon in icons) {
          final src = icon['src'] as String?;
          expect(src, isNotNull);
          expect(
            File('web/$src').existsSync(),
            isTrue,
            reason: '[Web manifest] Referenced icon does not exist: web/$src',
          );
          expect(icon['type'], 'image/png', reason: src);
          bySrc[src!] = icon;
        }

        expect(bySrc['icons/Icon-192.png']?['sizes'], '192x192');
        expect(bySrc['icons/Icon-192.png']?['purpose'], anyOf(isNull, 'any'));
        expect(bySrc['icons/Icon-512.png']?['sizes'], '512x512');
        expect(bySrc['icons/Icon-512.png']?['purpose'], anyOf(isNull, 'any'));
        expect(bySrc['icons/Icon-maskable-192.png']?['sizes'], '192x192');
        expect(bySrc['icons/Icon-maskable-192.png']?['purpose'], 'maskable');
        expect(bySrc['icons/Icon-maskable-512.png']?['sizes'], '512x512');
        expect(bySrc['icons/Icon-maskable-512.png']?['purpose'], 'maskable');

        final indexHtml = File('web/index.html').readAsStringSync();
        expect(indexHtml, contains('<title>FitTrack</title>'));
        expect(
          indexHtml,
          contains(
            '<meta name="apple-mobile-web-app-title" content="FitTrack">',
          ),
        );
        expect(
          indexHtml,
          contains('<meta name="theme-color" content="#101A2C">'),
        );
        expect(
          indexHtml,
          contains('<link rel="icon" type="image/png" href="favicon.png"/>'),
        );
        expect(
          indexHtml,
          contains('<link rel="manifest" href="manifest.json">'),
        );
        expect(
          indexHtml,
          contains('<link rel="apple-touch-icon" href="icons/Icon-192.png">'),
        );
      },
    );

    test(
      'favicon and standard PWA icons pass structural and canonical pixel '
      'validation',
      () {
        const expectedStandardIcons = <String, int>{
          'web/favicon.png': 32,
          'web/icons/Icon-192.png': 192,
          'web/icons/Icon-512.png': 512,
        };
        for (final entry in expectedStandardIcons.entries) {
          _verifyOpaqueBrandingAsset(
            entry.key,
            platformLabel: 'Web standard',
            expectedSize: entry.value,
          );
        }
      },
    );

    test(
      'maskable PWA icons fit complete FT monogram and accent within 80% '
      'safe zone',
      () {
        const expectedMaskableIcons = <String, int>{
          'web/icons/Icon-maskable-192.png': 192,
          'web/icons/Icon-maskable-512.png': 512,
        };
        for (final entry in expectedMaskableIcons.entries) {
          final bounds = _verifyOpaqueBrandingAsset(
            entry.key,
            platformLabel: 'Web maskable',
            expectedSize: entry.value,
          );
          _verifyMaskableSafeZone(entry.key, bounds, entry.value);
        }
      },
    );
  });
}
