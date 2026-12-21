import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

class _PngHeader {
  const _PngHeader({
    required this.width,
    required this.height,
    required this.bitDepth,
    required this.colorType,
  });

  final int width;
  final int height;
  final int bitDepth;
  final int colorType;
}

_PngHeader _readPngHeader(String relativePath) {
  final file = File(relativePath);
  expect(file.existsSync(), isTrue, reason: 'Missing PNG asset: $relativePath');
  final bytes = file.readAsBytesSync();
  expect(
    bytes.length,
    greaterThanOrEqualTo(26),
    reason: 'Truncated PNG asset: $relativePath',
  );
  expect(bytes.sublist(0, 8), const <int>[
    137,
    80,
    78,
    71,
    13,
    10,
    26,
    10,
  ], reason: 'Invalid PNG signature: $relativePath');
  final data = ByteData.sublistView(bytes);
  return _PngHeader(
    width: data.getUint32(16),
    height: data.getUint32(20),
    bitDepth: bytes[24],
    colorType: bytes[25],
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

        final foregroundXml = File(
          'android/app/src/main/res/drawable/ic_launcher_foreground.xml',
        ).readAsStringSync();
        expect(foregroundXml, contains('#FFFFFF'));
        expect(foregroundXml, contains('#A3FF12'));

        final monochromeXml = File(
          'android/app/src/main/res/drawable/ic_launcher_monochrome.xml',
        ).readAsStringSync();
        expect(monochromeXml, contains('android:fillColor="#FFFFFF"'));
        expect(monochromeXml, contains('android:fillAlpha="0.60"'));
        expect(monochromeXml, isNot(contains('#101A2C')));
      },
    );

    test('legacy mipmaps and launch logos exist with exact dimensions', () {
      const expectedMipmaps = <String, int>{
        'android/app/src/main/res/mipmap-mdpi/ic_launcher.png': 48,
        'android/app/src/main/res/mipmap-hdpi/ic_launcher.png': 72,
        'android/app/src/main/res/mipmap-xhdpi/ic_launcher.png': 96,
        'android/app/src/main/res/mipmap-xxhdpi/ic_launcher.png': 144,
        'android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png': 192,
      };
      for (final entry in expectedMipmaps.entries) {
        final header = _readPngHeader(entry.key);
        expect(header.width, entry.value, reason: entry.key);
        expect(header.height, entry.value, reason: entry.key);
        expect(header.bitDepth, 8, reason: entry.key);
        expect(header.colorType, 2, reason: 'Opaque RGB: ${entry.key}');
      }

      const expectedSplashLogos = <String, int>{
        'android/app/src/main/res/drawable-mdpi/launch_logo.png': 120,
        'android/app/src/main/res/drawable-hdpi/launch_logo.png': 180,
        'android/app/src/main/res/drawable-xhdpi/launch_logo.png': 240,
        'android/app/src/main/res/drawable-xxhdpi/launch_logo.png': 360,
        'android/app/src/main/res/drawable-xxxhdpi/launch_logo.png': 480,
      };
      for (final entry in expectedSplashLogos.entries) {
        final header = _readPngHeader(entry.key);
        expect(header.width, entry.value, reason: entry.key);
        expect(header.height, entry.value, reason: entry.key);
        expect(header.bitDepth, 8, reason: entry.key);
        expect(header.colorType, 6, reason: 'Transparent RGBA: ${entry.key}');
      }
    });

    test('launch splash configs and manifest identifiers are aligned', () {
      for (final path in const [
        'android/app/src/main/res/drawable/launch_background.xml',
        'android/app/src/main/res/drawable-v21/launch_background.xml',
      ]) {
        final xml = File(path).readAsStringSync();
        expect(xml, contains('@color/launch_background_color'));
        expect(xml, contains('@drawable/launch_logo'));
      }

      for (final path in const [
        'android/app/src/main/res/values-v31/styles.xml',
        'android/app/src/main/res/values-night-v31/styles.xml',
      ]) {
        final xml = File(path).readAsStringSync();
        expect(xml, contains('android:windowSplashScreenBackground'));
        expect(xml, contains('@color/launch_background_color'));
        expect(xml, contains('@drawable/ic_splash_monogram'));
      }

      final manifest = File('android/app/src/main/AndroidManifest.xml')
          .readAsStringSync();
      expect(manifest, contains('android:label="FitTrack"'));
      expect(manifest, contains('android:icon="@mipmap/ic_launcher"'));
      expect(manifest, contains('android:scheme="com.example.fittrack"'));
    });
  });

  group('iOS branding assets and metadata', () {
    test(
      'AppIcon.appiconset entries exist as opaque RGB PNGs at exact sizes',
      () {
        const iconDir = 'ios/Runner/Assets.xcassets/AppIcon.appiconset';
        final contents = jsonDecode(
          File('$iconDir/Contents.json').readAsStringSync(),
        ) as Map<String, dynamic>;
        final images = (contents['images'] as List<dynamic>)
            .cast<Map<String, dynamic>>();
        expect(images, isNotEmpty);

        for (final image in images) {
          final filename = image['filename'] as String;
          final sizePts = double.parse(
            (image['size'] as String).split('x').first,
          );
          final scale = int.parse(
            (image['scale'] as String).replaceAll('x', ''),
          );
          final expectedPx = (sizePts * scale).round();
          final header = _readPngHeader('$iconDir/$filename');
          expect(header.width, expectedPx, reason: filename);
          expect(header.height, expectedPx, reason: filename);
          expect(header.bitDepth, 8, reason: filename);
          expect(
            header.colorType,
            2,
            reason: 'iOS AppIcon must be opaque RGB without alpha: $filename',
          );
        }
      },
    );

    test(
      'LaunchImage, LaunchScreen.storyboard, and Info.plist match brand',
      () {
        const launchDir = 'ios/Runner/Assets.xcassets/LaunchImage.imageset';
        final contents = jsonDecode(
          File('$launchDir/Contents.json').readAsStringSync(),
        ) as Map<String, dynamic>;
        final images = (contents['images'] as List<dynamic>)
            .cast<Map<String, dynamic>>();
        expect(images.length, 3);

        const expectedSizes = <String, int>{
          'LaunchImage.png': 120,
          'LaunchImage@2x.png': 240,
          'LaunchImage@3x.png': 360,
        };
        for (final image in images) {
          final filename = image['filename'] as String;
          final header = _readPngHeader('$launchDir/$filename');
          expect(header.width, expectedSizes[filename], reason: filename);
          expect(header.height, expectedSizes[filename], reason: filename);
          expect(header.colorType, 6, reason: 'Transparent RGBA: $filename');
        }

        final storyboard = File('ios/Runner/Base.lproj/LaunchScreen.storyboard')
            .readAsStringSync();
        expect(
          storyboard,
          contains(
            'red="0.062745098039215685" green="0.10196078431372549" blue="0.17254901960784313"',
          ),
        );
        expect(
          storyboard,
          contains('<image name="LaunchImage" width="120" height="120"/>'),
        );

        final infoPlist = File('ios/Runner/Info.plist').readAsStringSync();
        expect(
          infoPlist,
          contains(
            '<key>CFBundleDisplayName</key>\n\t<string>FitTrack</string>',
          ),
        );
        expect(
          infoPlist,
          contains(
            '<key>CFBundleIdentifier</key>\n\t<string>\$(PRODUCT_BUNDLE_IDENTIFIER)</string>',
          ),
        );
      },
    );
  });

  group('Web branding icons and metadata', () {
    test('manifest, index.html, and icons align with FitTrack identity', () {
      final manifest = jsonDecode(
        File('web/manifest.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      expect(manifest['name'], 'FitTrack');
      expect(manifest['short_name'], 'FitTrack');
      expect(manifest['background_color'], '#101A2C');
      expect(manifest['theme_color'], '#101A2C');

      final indexHtml = File('web/index.html').readAsStringSync();
      expect(indexHtml, contains('<title>FitTrack</title>'));
      expect(
        indexHtml,
        contains('<meta name="apple-mobile-web-app-title" content="FitTrack">'),
      );

      const expectedWebIcons = <String, int>{
        'web/favicon.png': 32,
        'web/icons/Icon-192.png': 192,
        'web/icons/Icon-512.png': 512,
        'web/icons/Icon-maskable-192.png': 192,
        'web/icons/Icon-maskable-512.png': 512,
      };
      for (final entry in expectedWebIcons.entries) {
        final header = _readPngHeader(entry.key);
        expect(header.width, entry.value, reason: entry.key);
        expect(header.height, entry.value, reason: entry.key);
        expect(header.colorType, 2, reason: entry.key);
      }
    });
  });
}
