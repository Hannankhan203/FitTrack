import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fittrack/core/constants/app_spacing.dart';
import 'package:fittrack/core/theme/app_brand_colors.dart';
import 'package:fittrack/core/theme/app_colors.dart';
import 'package:fittrack/core/theme/app_semantic_colors.dart';
import 'package:fittrack/core/theme/app_surface_colors.dart';
import 'package:fittrack/core/theme/app_theme.dart';

const double _wcagAaTextContrast = 4.5;
const double _wcagNonTextUiContrast = 3.0;

void main() {
  group('AppBrandColors extension', () {
    test('defines approved light and dark brand values', () {
      final lightBrand = AppTheme.light.extension<AppBrandColors>();
      final darkBrand = AppTheme.dark.extension<AppBrandColors>();

      expect(lightBrand, isNotNull);
      expect(darkBrand, isNotNull);

      expect(lightBrand!.surface, const Color(0xFF101A2C));
      expect(lightBrand.onSurface, Colors.white);
      expect(lightBrand.electricLime, const Color(0xFFA3FF12));
      expect(lightBrand.onElectricLime, const Color(0xFF101A2C));
      expect(lightBrand.accent, const Color(0xFF3E6600));
      expect(lightBrand.onAccent, Colors.white);
      expect(lightBrand.accentContainer, const Color(0xFFE9F7CE));
      expect(lightBrand.onAccentContainer, const Color(0xFF264000));

      expect(darkBrand!.surface, const Color(0xFF101A2C));
      expect(darkBrand.onSurface, Colors.white);
      expect(darkBrand.electricLime, const Color(0xFFA3FF12));
      expect(darkBrand.onElectricLime, const Color(0xFF101A2C));
      expect(darkBrand.accent, const Color(0xFFA3FF12));
      expect(darkBrand.onAccent, const Color(0xFF101A2C));
      expect(darkBrand.accentContainer, const Color(0xFF1D331B));
      expect(darkBrand.onAccentContainer, const Color(0xFFD9FF8C));
    });

    test('supports copyWith, lerp, and ThemeData.lerp interpolation', () {
      const customAccent = Color(0xFF4F7A00);
      final copied = AppBrandColors.light.copyWith(accent: customAccent);
      expect(copied.accent, customAccent);
      expect(copied.surface, AppBrandColors.light.surface);
      expect(copied.accentContainer, AppBrandColors.light.accentContainer);

      final unchanged = AppBrandColors.light.lerp(null, 0.5);
      expect(unchanged.accent, AppBrandColors.light.accent);

      final midpoint = AppBrandColors.light.lerp(AppBrandColors.dark, 0.5);
      expect(
        midpoint.accent,
        Color.lerp(
          AppBrandColors.light.accent,
          AppBrandColors.dark.accent,
          0.5,
        ),
      );
      expect(
        midpoint.accentContainer,
        Color.lerp(
          AppBrandColors.light.accentContainer,
          AppBrandColors.dark.accentContainer,
          0.5,
        ),
      );

      final lerpedTheme = ThemeData.lerp(AppTheme.light, AppTheme.dark, 0.5);
      final lerpedBrand = lerpedTheme.extension<AppBrandColors>();
      expect(lerpedBrand, isNotNull);
      expect(lerpedBrand!.accent, midpoint.accent);
    });

    testWidgets(
      'BuildContext.brandColors reads registered extension and falls back by brightness',
      (tester) async {
        late AppBrandColors resolvedLight;
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            home: Builder(
              builder: (context) {
                resolvedLight = context.brandColors;
                return const SizedBox.shrink();
              },
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(resolvedLight.accent, AppBrandColors.light.accent);
        expect(
          resolvedLight.accentContainer,
          AppBrandColors.light.accentContainer,
        );

        // In-place theme transition settles from light to dark.
        late AppBrandColors resolvedDark;
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.dark,
            home: Builder(
              builder: (context) {
                resolvedDark = context.brandColors;
                return const SizedBox.shrink();
              },
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(resolvedDark.accent, AppBrandColors.dark.accent);
        expect(
          resolvedDark.accentContainer,
          AppBrandColors.dark.accentContainer,
        );

        const customOverride = Color(0xFF2E4D00);
        late AppBrandColors resolvedCustom;
        await tester.pumpWidget(
          MaterialApp(
            key: const ValueKey('brand_custom'),
            theme: AppTheme.light.copyWith(
              extensions: [
                AppSemanticColors.light,
                AppSurfaceColors.light,
                AppBrandColors.light.copyWith(accent: customOverride),
              ],
            ),
            home: Builder(
              builder: (context) {
                resolvedCustom = context.brandColors;
                return const SizedBox.shrink();
              },
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(resolvedCustom.accent, customOverride);

        late AppBrandColors fallbackLight;
        await tester.pumpWidget(
          MaterialApp(
            key: const ValueKey('brand_fallback_light'),
            theme: ThemeData(brightness: Brightness.light, useMaterial3: true),
            home: Builder(
              builder: (context) {
                fallbackLight = context.brandColors;
                return const SizedBox.shrink();
              },
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(fallbackLight.accent, AppBrandColors.light.accent);

        late AppBrandColors fallbackDark;
        await tester.pumpWidget(
          MaterialApp(
            key: const ValueKey('brand_fallback_dark'),
            theme: ThemeData(brightness: Brightness.dark, useMaterial3: true),
            home: Builder(
              builder: (context) {
                fallbackDark = context.brandColors;
                return const SizedBox.shrink();
              },
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(fallbackDark.accent, AppBrandColors.dark.accent);
      },
    );
  });

  group('AppTheme foundational hardening', () {
    test('constructs light and dark themes with approved core and tertiary mappings', () {
      final light = AppTheme.light;
      final dark = AppTheme.dark;

      expect(light.useMaterial3, isTrue);
      expect(light.brightness, Brightness.light);
      expect(light.colorScheme.primary, AppColors.primary);
      expect(light.colorScheme.onPrimary, AppColors.onPrimary);
      expect(light.colorScheme.primaryContainer, AppColors.primaryContainer);
      expect(
        light.colorScheme.onPrimaryContainer,
        AppColors.onPrimaryContainer,
      );
      expect(light.colorScheme.inversePrimary, AppColors.electricLime);
      expect(light.colorScheme.surfaceTint, Colors.transparent);
      expect(light.colorScheme.secondary, AppColors.deepViolet);
      expect(light.colorScheme.tertiary, AppColors.deepCoral);
      expect(light.colorScheme.onTertiary, Colors.white);
      expect(light.colorScheme.tertiaryContainer, AppColors.softCoral);
      expect(light.colorScheme.onTertiaryContainer, AppColors.onSoftCoral);
      expect(light.scaffoldBackgroundColor, const Color(0xFFF3F6FA));
      expect(light.appBarTheme.backgroundColor, const Color(0xFFF3F6FA));
      expect(light.colorScheme.surface, const Color(0xFFFFFFFF));
      expect(light.colorScheme.surfaceContainerLowest, const Color(0xFFFFFFFF));
      expect(light.colorScheme.surfaceContainer, const Color(0xFFEAEFF6));
      expect(light.extension<AppSurfaceColors>(), isNotNull);
      expect(
        light.extension<AppSurfaceColors>()!.canvas,
        const Color(0xFFF3F6FA),
      );
      expect(
        light.extension<AppSurfaceColors>()!.base,
        const Color(0xFFFFFFFF),
      );
      expect(
        light.extension<AppSurfaceColors>()!.raised,
        const Color(0xFFEAEFF6),
      );
      expect(light.extension<AppSemanticColors>(), isNotNull);
      expect(light.extension<AppBrandColors>(), isNotNull);
      expect(
        light.extension<AppBrandColors>()!.surface,
        const Color(0xFF101A2C),
      );

      expect(dark.useMaterial3, isTrue);
      expect(dark.brightness, Brightness.dark);
      expect(dark.colorScheme.primary, AppColors.darkPrimary);
      expect(dark.colorScheme.onPrimary, AppColors.darkOnPrimary);
      expect(dark.colorScheme.primaryContainer, AppColors.darkPrimaryContainer);
      expect(
        dark.colorScheme.onPrimaryContainer,
        AppColors.darkOnPrimaryContainer,
      );
      expect(dark.colorScheme.inversePrimary, AppColors.midnightNavy);
      expect(dark.colorScheme.surfaceTint, Colors.transparent);
      expect(dark.colorScheme.secondary, AppColors.darkSecondary);
      expect(dark.colorScheme.tertiary, AppColors.darkTertiary);
      expect(dark.colorScheme.onTertiary, AppColors.darkOnTertiary);
      expect(
        dark.colorScheme.tertiaryContainer,
        AppColors.darkTertiaryContainer,
      );
      expect(
        dark.colorScheme.onTertiaryContainer,
        AppColors.darkOnTertiaryContainer,
      );
      expect(dark.scaffoldBackgroundColor, AppColors.darkBackground);
      expect(dark.scaffoldBackgroundColor, const Color(0xFF0B1220));
      expect(dark.appBarTheme.backgroundColor, const Color(0xFF0B1220));
      expect(dark.colorScheme.surfaceContainerLowest, const Color(0xFF0B1220));
      expect(dark.colorScheme.surface, AppColors.darkSurface);
      expect(dark.colorScheme.surface, const Color(0xFF162238));
      expect(dark.colorScheme.surfaceContainer, AppColors.darkSurfaceElevated);
      expect(dark.colorScheme.surfaceContainer, const Color(0xFF1E2E4A));
      expect(dark.colorScheme.surfaceContainerHigh, AppColors.darkInteractive);
      expect(dark.colorScheme.surfaceContainerHigh, const Color(0xFF243554));
      expect(
        dark.colorScheme.surfaceContainerHighest,
        AppColors.darkSurfaceHighest,
      );
      expect(dark.colorScheme.surfaceContainerHighest, const Color(0xFF2B3D5E));
      expect(dark.extension<AppSurfaceColors>(), isNotNull);
      expect(
        dark.extension<AppSurfaceColors>()!.canvas,
        const Color(0xFF0B1220),
      );
      expect(dark.extension<AppSemanticColors>(), isNotNull);
      expect(dark.extension<AppBrandColors>(), isNotNull);
      expect(
        dark.extension<AppBrandColors>()!.surface,
        const Color(0xFF101A2C),
      );
    });

    test('uses outline for resting input borders and keeps outlineVariant for dividers', () {
      for (final theme in [AppTheme.light, AppTheme.dark]) {
        final input = theme.inputDecorationTheme;
        final border = input.border! as OutlineInputBorder;
        final enabledBorder = input.enabledBorder! as OutlineInputBorder;
        final focusedBorder = input.focusedBorder! as OutlineInputBorder;
        final errorBorder = input.errorBorder! as OutlineInputBorder;

        expect(border.borderSide.color, theme.colorScheme.outline);
        expect(enabledBorder.borderSide.color, theme.colorScheme.outline);
        expect(
          enabledBorder.borderSide.color,
          isNot(theme.colorScheme.outlineVariant),
        );
        expect(focusedBorder.borderSide.color, theme.colorScheme.primary);
        expect(errorBorder.borderSide.color, theme.colorScheme.error);
        expect(theme.dividerTheme.color, theme.colorScheme.outlineVariant);
      }
    });

    test('configures raised overlay surfaces and subtle 1px outlines in light and dark themes', () {
      for (final theme in [AppTheme.light, AppTheme.dark]) {
        final surfaces = theme.extension<AppSurfaceColors>()!;
        final expectedOverlay = surfaces.raised;

        expect(theme.dialogTheme.backgroundColor, expectedOverlay);
        final dialogShape = theme.dialogTheme.shape! as RoundedRectangleBorder;
        expect(dialogShape.side.color, theme.colorScheme.outlineVariant);
        expect(dialogShape.side.width, 1.0);

        expect(theme.bottomSheetTheme.backgroundColor, expectedOverlay);
        final sheetShape =
            theme.bottomSheetTheme.shape! as RoundedRectangleBorder;
        expect(sheetShape.side.color, theme.colorScheme.outlineVariant);
        expect(sheetShape.side.width, 1.0);

        expect(theme.popupMenuTheme.color, expectedOverlay);
        final menuShape = theme.popupMenuTheme.shape! as RoundedRectangleBorder;
        expect(menuShape.side.color, theme.colorScheme.outlineVariant);
        expect(menuShape.side.width, 1.0);

        final dropdownStyle = theme.dropdownMenuTheme.menuStyle!;
        expect(dropdownStyle.backgroundColor!.resolve({}), expectedOverlay);
        expect(
          dropdownStyle.side!.resolve({})!.color,
          theme.colorScheme.outlineVariant,
        );
      }

      expect(
        AppTheme.light.dialogTheme.backgroundColor,
        AppSurfaceColors.light.raised,
      );
      expect(
        AppTheme.dark.dialogTheme.backgroundColor,
        AppSurfaceColors.dark.raised,
      );
    });

    test('registers all seven centralized Material 3 component themes', () {
      for (final theme in [AppTheme.light, AppTheme.dark]) {
        final scheme = theme.colorScheme;
        final surfaces = theme.extension<AppSurfaceColors>()!;

        // 1. ListTileThemeData
        expect(theme.listTileTheme.iconColor, scheme.onSurfaceVariant);
        expect(theme.listTileTheme.textColor, scheme.onSurface);
        expect(theme.listTileTheme.selectedColor, scheme.primary);
        expect(theme.listTileTheme.selectedTileColor, scheme.primaryContainer);
        expect(theme.listTileTheme.shape, isA<RoundedRectangleBorder>());

        // 2. SwitchThemeData
        expect(
          theme.switchTheme.thumbColor!.resolve({WidgetState.selected}),
          scheme.onPrimary,
        );
        expect(
          theme.switchTheme.trackColor!.resolve({WidgetState.selected}),
          scheme.primary,
        );
        expect(theme.switchTheme.trackColor!.resolve({}), surfaces.interactive);
        expect(
          theme.switchTheme.trackOutlineColor!.resolve({}),
          scheme.outline,
        );

        // 3. CheckboxThemeData
        expect(
          theme.checkboxTheme.fillColor!.resolve({WidgetState.selected}),
          scheme.primary,
        );
        expect(
          theme.checkboxTheme.checkColor!.resolve({WidgetState.selected}),
          scheme.onPrimary,
        );
        final checkboxSide = WidgetStateProperty.resolveAs<BorderSide?>(
          theme.checkboxTheme.side,
          const <WidgetState>{},
        );
        expect(checkboxSide?.color, scheme.outline);

        // 4. SegmentedButtonThemeData
        final segmentedStyle = theme.segmentedButtonTheme.style!;
        expect(
          segmentedStyle.minimumSize!.resolve({}),
          const Size(AppSizes.minimumTapTarget, AppSizes.buttonHeight),
        );
        expect(
          segmentedStyle.backgroundColor!.resolve({WidgetState.selected}),
          scheme.primaryContainer,
        );
        expect(
          segmentedStyle.foregroundColor!.resolve({WidgetState.selected}),
          scheme.onPrimaryContainer,
        );
        expect(segmentedStyle.side!.resolve({})!.color, scheme.outline);

        // 5. TooltipThemeData
        final tooltipDecoration =
            theme.tooltipTheme.decoration! as BoxDecoration;
        expect(tooltipDecoration.color, scheme.inverseSurface);
        expect(theme.tooltipTheme.textStyle?.color, scheme.onInverseSurface);

        // 6. DropdownMenuThemeData
        expect(theme.dropdownMenuTheme.textStyle, isNotNull);
        expect(theme.dropdownMenuTheme.inputDecorationTheme, isNotNull);
        final dropdownBorder =
            theme.dropdownMenuTheme.inputDecorationTheme!.enabledBorder!
                as OutlineInputBorder;
        expect(dropdownBorder.borderSide.color, scheme.outline);
        expect(theme.dropdownMenuTheme.menuStyle, isNotNull);

        // 7. TabBarThemeData
        expect(theme.tabBarTheme.labelColor, scheme.primary);
        expect(theme.tabBarTheme.unselectedLabelColor, scheme.onSurfaceVariant);
        expect(theme.tabBarTheme.indicatorColor, scheme.primary);
        expect(theme.tabBarTheme.dividerColor, scheme.outlineVariant);
        expect(theme.tabBarTheme.indicatorSize, TabBarIndicatorSize.tab);
      }
    });

    testWidgets(
      'ListTile text styles interpolate safely across enabled, disabled, and ListTileTheme.merge transitions',
      (tester) async {
        for (final theme in [AppTheme.light, AppTheme.dark]) {
          expect(theme.listTileTheme.titleTextStyle?.inherit, isFalse);
          expect(theme.listTileTheme.subtitleTextStyle?.inherit, isFalse);
          expect(
            theme.listTileTheme.leadingAndTrailingTextStyle?.inherit,
            isFalse,
          );

          TextStyle? capturedDisabledSubtitleStyle;

          Widget buildHarness({required bool locked}) => MaterialApp(
            key: ValueKey('list_tile_${theme.brightness.name}'),
            theme: theme,
            home: Scaffold(
              body: Builder(
                builder: (context) {
                  final resolvedTheme = Theme.of(context);
                  final disabledColor = resolvedTheme.colorScheme.onSurface
                      .withValues(alpha: 0.38);
                  final disabledSubtitleStyle =
                      (resolvedTheme.listTileTheme.subtitleTextStyle ??
                              resolvedTheme.textTheme.bodyMedium)
                          ?.copyWith(inherit: false, color: disabledColor);
                  if (locked) {
                    capturedDisabledSubtitleStyle = disabledSubtitleStyle;
                  }
                  return ListTileTheme.merge(
                    iconColor: locked ? disabledColor : null,
                    textColor: locked ? disabledColor : null,
                    subtitleTextStyle: locked ? disabledSubtitleStyle : null,
                    child: ListTile(
                      leading: const Icon(Icons.settings_outlined),
                      title: const Text('Settings'),
                      subtitle: const Text(
                        'Appearance, notifications, privacy, and account',
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: locked ? null : () {},
                    ),
                  );
                },
              ),
            ),
          );

          await tester.pumpWidget(buildHarness(locked: false));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          // Transition from enabled theme default to locked ListTileTheme.merge override.
          await tester.pumpWidget(buildHarness(locked: true));
          expect(capturedDisabledSubtitleStyle, isNotNull);
          expect(capturedDisabledSubtitleStyle!.inherit, isFalse);
          await tester.pump(const Duration(milliseconds: 100));
          expect(tester.takeException(), isNull);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          // Transition back to enabled theme default.
          await tester.pumpWidget(buildHarness(locked: false));
          await tester.pump(const Duration(milliseconds: 100));
          expect(tester.takeException(), isNull);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
      },
    );
  });

  group('WCAG 2.1 contrast verification on resolved themes', () {
    test('meets WCAG AA text contrast (>= 4.5:1) for light and dark text/brand/semantic pairs', () {
      final light = AppTheme.light;
      final dark = AppTheme.dark;
      final lightSurfaces = light.extension<AppSurfaceColors>()!;
      final darkSurfaces = dark.extension<AppSurfaceColors>()!;
      final lightBrand = light.extension<AppBrandColors>()!;
      final darkBrand = dark.extension<AppBrandColors>()!;

      // Light tertiary against white base and light canvas
      expect(
        _wcagContrast(light.colorScheme.tertiary, lightSurfaces.base),
        greaterThanOrEqualTo(_wcagAaTextContrast),
      );
      expect(
        _wcagContrast(light.colorScheme.tertiary, lightSurfaces.canvas),
        greaterThanOrEqualTo(_wcagAaTextContrast),
      );
      expect(
        _wcagContrast(light.colorScheme.onTertiary, light.colorScheme.tertiary),
        greaterThanOrEqualTo(_wcagAaTextContrast),
      );
      expect(
        _wcagContrast(
          light.colorScheme.onTertiaryContainer,
          light.colorScheme.tertiaryContainer,
        ),
        greaterThanOrEqualTo(_wcagAaTextContrast),
      );

      // Electric Lime against Midnight Navy brand surface and dark surfaces
      expect(
        _wcagContrast(lightBrand.electricLime, lightBrand.surface),
        greaterThanOrEqualTo(_wcagAaTextContrast),
      );
      expect(
        _wcagContrast(lightBrand.onElectricLime, lightBrand.electricLime),
        greaterThanOrEqualTo(_wcagAaTextContrast),
      );
      expect(
        _wcagContrast(darkBrand.electricLime, darkBrand.surface),
        greaterThanOrEqualTo(_wcagAaTextContrast),
      );
      expect(
        _wcagContrast(darkBrand.accent, darkSurfaces.base),
        greaterThanOrEqualTo(_wcagAaTextContrast),
      );
      expect(
        _wcagContrast(darkBrand.accent, darkSurfaces.raised),
        greaterThanOrEqualTo(_wcagAaTextContrast),
      );
      expect(
        _wcagContrast(darkBrand.onAccent, darkBrand.accent),
        greaterThanOrEqualTo(_wcagAaTextContrast),
      );
      expect(
        _wcagContrast(darkBrand.onAccentContainer, darkBrand.accentContainer),
        greaterThanOrEqualTo(_wcagAaTextContrast),
      );

      // Accessible light lime against white base and light canvas
      expect(
        _wcagContrast(lightBrand.accent, lightSurfaces.base),
        greaterThanOrEqualTo(_wcagAaTextContrast),
      );
      expect(
        _wcagContrast(lightBrand.accent, lightSurfaces.canvas),
        greaterThanOrEqualTo(_wcagAaTextContrast),
      );
      expect(
        _wcagContrast(lightBrand.onAccent, lightBrand.accent),
        greaterThanOrEqualTo(_wcagAaTextContrast),
      );
      expect(
        _wcagContrast(lightBrand.onAccentContainer, lightBrand.accentContainer),
        greaterThanOrEqualTo(_wcagAaTextContrast),
      );

      // Semantic, functional, and disabled pairs across both modes
      for (final theme in [light, dark]) {
        final scheme = theme.colorScheme;
        final surfaces = theme.extension<AppSurfaceColors>()!;
        final semantic = theme.extension<AppSemanticColors>()!;

        // Functional primary, secondary, tertiary, error, and dataBlue pairs
        expect(
          _wcagContrast(scheme.primary, surfaces.base),
          greaterThanOrEqualTo(_wcagAaTextContrast),
        );
        expect(
          _wcagContrast(scheme.primary, surfaces.canvas),
          greaterThanOrEqualTo(_wcagAaTextContrast),
        );
        expect(
          _wcagContrast(scheme.primary, surfaces.selected),
          greaterThanOrEqualTo(_wcagAaTextContrast),
        );
        expect(
          _wcagContrast(scheme.onPrimary, scheme.primary),
          greaterThanOrEqualTo(_wcagAaTextContrast),
        );
        expect(
          _wcagContrast(scheme.onPrimaryContainer, scheme.primaryContainer),
          greaterThanOrEqualTo(_wcagAaTextContrast),
        );
        expect(
          _wcagContrast(AppColors.dataBlueOf(theme.brightness), surfaces.base),
          greaterThanOrEqualTo(_wcagAaTextContrast),
        );
        expect(
          _wcagContrast(
            AppColors.onDataBlueOf(theme.brightness),
            AppColors.dataBlueOf(theme.brightness),
          ),
          greaterThanOrEqualTo(_wcagAaTextContrast),
        );
        expect(
          _wcagContrast(
            AppColors.onDataBlueContainerOf(theme.brightness),
            AppColors.dataBlueContainerOf(theme.brightness),
          ),
          greaterThanOrEqualTo(_wcagAaTextContrast),
        );
        expect(
          _wcagContrast(scheme.secondary, surfaces.base),
          greaterThanOrEqualTo(_wcagAaTextContrast),
        );
        expect(
          _wcagContrast(scheme.onSecondary, scheme.secondary),
          greaterThanOrEqualTo(_wcagAaTextContrast),
        );
        expect(
          _wcagContrast(scheme.onSecondaryContainer, scheme.secondaryContainer),
          greaterThanOrEqualTo(_wcagAaTextContrast),
        );
        expect(
          _wcagContrast(scheme.tertiary, surfaces.base),
          greaterThanOrEqualTo(_wcagAaTextContrast),
        );
        expect(
          _wcagContrast(scheme.onTertiary, scheme.tertiary),
          greaterThanOrEqualTo(_wcagAaTextContrast),
        );
        expect(
          _wcagContrast(scheme.onTertiaryContainer, scheme.tertiaryContainer),
          greaterThanOrEqualTo(_wcagAaTextContrast),
        );
        expect(
          _wcagContrast(scheme.error, surfaces.base),
          greaterThanOrEqualTo(_wcagAaTextContrast),
        );
        expect(
          _wcagContrast(scheme.onError, scheme.error),
          greaterThanOrEqualTo(_wcagAaTextContrast),
        );
        expect(
          _wcagContrast(scheme.onErrorContainer, scheme.errorContainer),
          greaterThanOrEqualTo(_wcagAaTextContrast),
        );

        // Semantic success, warning, info
        expect(
          _wcagContrast(semantic.success, surfaces.base),
          greaterThanOrEqualTo(_wcagAaTextContrast),
        );
        expect(
          _wcagContrast(semantic.onSuccess, semantic.success),
          greaterThanOrEqualTo(_wcagAaTextContrast),
        );
        expect(
          _wcagContrast(semantic.onSuccessContainer, semantic.successContainer),
          greaterThanOrEqualTo(_wcagAaTextContrast),
        );

        expect(
          _wcagContrast(semantic.warning, surfaces.base),
          greaterThanOrEqualTo(_wcagAaTextContrast),
        );
        expect(
          _wcagContrast(semantic.onWarning, semantic.warning),
          greaterThanOrEqualTo(_wcagAaTextContrast),
        );
        expect(
          _wcagContrast(semantic.onWarningContainer, semantic.warningContainer),
          greaterThanOrEqualTo(_wcagAaTextContrast),
        );

        expect(
          _wcagContrast(semantic.info, surfaces.base),
          greaterThanOrEqualTo(_wcagAaTextContrast),
        );
        expect(
          _wcagContrast(semantic.onInfo, semantic.info),
          greaterThanOrEqualTo(_wcagAaTextContrast),
        );
        expect(
          _wcagContrast(semantic.onInfoContainer, semantic.infoContainer),
          greaterThanOrEqualTo(_wcagAaTextContrast),
        );

        // Disabled content against disabled surfaces
        expect(
          _wcagContrast(surfaces.disabledContent, surfaces.disabled),
          greaterThanOrEqualTo(_wcagAaTextContrast),
        );
      }
    });

    test('meets WCAG 1.4.11 non-text UI contrast (>= 3.0:1) for resting input and control boundaries', () {
      for (final theme in [AppTheme.light, AppTheme.dark]) {
        final surfaces = theme.extension<AppSurfaceColors>()!;
        final inputTheme = theme.inputDecorationTheme;
        final restingInputBorder =
            (inputTheme.enabledBorder! as OutlineInputBorder).borderSide.color;
        final inputFill = inputTheme.fillColor!;

        // Resting input border against input fill surface and card base
        expect(
          _wcagContrast(restingInputBorder, inputFill),
          greaterThanOrEqualTo(_wcagNonTextUiContrast),
        );
        expect(
          _wcagContrast(restingInputBorder, surfaces.base),
          greaterThanOrEqualTo(_wcagNonTextUiContrast),
        );

        // Unselected switch thumb & track outline against unselected track
        final switchThumb = theme.switchTheme.thumbColor!.resolve({});
        final switchTrack = theme.switchTheme.trackColor!.resolve({});
        final switchOutline = theme.switchTheme.trackOutlineColor!.resolve({});
        expect(
          _wcagContrast(switchThumb!, switchTrack!),
          greaterThanOrEqualTo(_wcagNonTextUiContrast),
        );
        expect(
          _wcagContrast(switchOutline!, switchTrack),
          greaterThanOrEqualTo(_wcagNonTextUiContrast),
        );

        // Unselected checkbox & segmented button outlines against base surface
        final checkboxBorder = WidgetStateProperty.resolveAs<BorderSide?>(
          theme.checkboxTheme.side,
          const <WidgetState>{},
        )!.color;
        expect(
          _wcagContrast(checkboxBorder, surfaces.base),
          greaterThanOrEqualTo(_wcagNonTextUiContrast),
        );

        final segmentedBorder = theme.segmentedButtonTheme.style!.side!
            .resolve({})!
            .color;
        expect(
          _wcagContrast(segmentedBorder, surfaces.base),
          greaterThanOrEqualTo(_wcagNonTextUiContrast),
        );
      }
    });

    test('unifies interactive button, FAB, radio, slider, input, overlay, and progress themes across light and dark modes', () {
      for (final theme in [AppTheme.light, AppTheme.dark]) {
        final isLight = theme.brightness == Brightness.light;
        final scheme = theme.colorScheme;
        final surfaces = theme.extension<AppSurfaceColors>()!;
        final brand = theme.extension<AppBrandColors>()!;
        final expectedSecondaryFg = isLight ? scheme.primary : scheme.onSurface;

        // Primary FilledButton
        final filled = theme.filledButtonTheme.style!;
        expect(filled.backgroundColor!.resolve({}), scheme.primary);
        expect(filled.foregroundColor!.resolve({}), scheme.onPrimary);
        expect(filled.iconColor!.resolve({}), scheme.onPrimary);
        expect(
          filled.backgroundColor!.resolve({WidgetState.disabled}),
          surfaces.disabled,
        );
        expect(
          filled.foregroundColor!.resolve({WidgetState.disabled}),
          surfaces.disabledContent,
        );
        expect(
          filled.overlayColor!.resolve({WidgetState.pressed}),
          scheme.onPrimary.withValues(alpha: 0.16),
        );
        expect(
          filled.side!.resolve({WidgetState.focused})!.color,
          isLight ? brand.electricLime : scheme.onSurface,
        );

        // Secondary OutlinedButton and ElevatedButton
        final outlined = theme.outlinedButtonTheme.style!;
        expect(outlined.backgroundColor!.resolve({}), Colors.transparent);
        expect(outlined.foregroundColor!.resolve({}), expectedSecondaryFg);
        expect(
          outlined.foregroundColor!.resolve({WidgetState.disabled}),
          surfaces.disabledContent,
        );
        expect(
          outlined.side!.resolve({WidgetState.focused})!.color,
          scheme.primary,
        );
        expect(
          outlined.overlayColor!.resolve({WidgetState.hovered}),
          scheme.primary.withValues(alpha: 0.08),
        );

        final elevated = theme.elevatedButtonTheme.style!;
        expect(elevated.backgroundColor!.resolve({}), surfaces.raised);
        expect(elevated.foregroundColor!.resolve({}), expectedSecondaryFg);
        expect(
          elevated.backgroundColor!.resolve({WidgetState.disabled}),
          surfaces.disabled,
        );
        expect(
          elevated.side!.resolve({WidgetState.focused})!.color,
          scheme.primary,
        );

        // TextButton, IconButton, FloatingActionButton
        final textButton = theme.textButtonTheme.style!;
        expect(textButton.foregroundColor!.resolve({}), scheme.primary);
        expect(
          textButton.foregroundColor!.resolve({WidgetState.disabled}),
          surfaces.disabledContent,
        );
        expect(
          textButton.overlayColor!.resolve({WidgetState.focused}),
          scheme.primary.withValues(alpha: 0.12),
        );

        final iconButton = theme.iconButtonTheme.style!;
        expect(iconButton.foregroundColor!.resolve({}), scheme.onSurface);
        expect(
          iconButton.foregroundColor!.resolve({WidgetState.disabled}),
          surfaces.disabledContent,
        );
        expect(
          iconButton.overlayColor!.resolve({WidgetState.pressed}),
          scheme.primary.withValues(alpha: 0.16),
        );

        final fab = theme.floatingActionButtonTheme;
        expect(fab.backgroundColor, scheme.primary);
        expect(fab.foregroundColor, scheme.onPrimary);
        expect(fab.shape, isA<RoundedRectangleBorder>());

        // Selection controls: Switch, Checkbox, Radio, Slider
        expect(
          theme.switchTheme.overlayColor!.resolve({
            WidgetState.selected,
            WidgetState.pressed,
          }),
          scheme.primary.withValues(alpha: 0.16),
        );
        expect(
          theme.switchTheme.overlayColor!.resolve({WidgetState.hovered}),
          scheme.onSurface.withValues(alpha: 0.08),
        );
        expect(
          theme.checkboxTheme.overlayColor!.resolve({
            WidgetState.selected,
            WidgetState.focused,
          }),
          scheme.primary.withValues(alpha: 0.12),
        );
        expect(
          theme.radioTheme.fillColor!.resolve({WidgetState.selected}),
          scheme.primary,
        );
        expect(theme.radioTheme.fillColor!.resolve({}), scheme.outline);
        expect(
          theme.radioTheme.fillColor!.resolve({WidgetState.disabled}),
          surfaces.disabledContent,
        );
        expect(theme.sliderTheme.activeTrackColor, scheme.primary);
        expect(
          theme.sliderTheme.inactiveTrackColor,
          scheme.surfaceContainerHighest,
        );
        expect(theme.sliderTheme.disabledThumbColor, surfaces.disabledContent);
        expect(theme.sliderTheme.trackHeight, 6);

        // Chip, SegmentedButton, TabBar focus/overlay states
        final focusedChipSide = WidgetStateProperty.resolveAs<BorderSide?>(
          theme.chipTheme.side,
          const <WidgetState>{WidgetState.focused},
        );
        expect(focusedChipSide?.color, scheme.primary);
        expect(focusedChipSide?.width, 1.5);
        expect(
          theme.segmentedButtonTheme.style!.side!.resolve({
            WidgetState.focused,
          })!.color,
          scheme.primary,
        );
        expect(
          theme.tabBarTheme.overlayColor!.resolve({WidgetState.pressed}),
          scheme.primary.withValues(alpha: 0.16),
        );

        // Input disabled, hover, and floating label states
        final input = theme.inputDecorationTheme;
        final disabledInputBorder = input.disabledBorder! as OutlineInputBorder;
        expect(disabledInputBorder.borderSide.color, scheme.outlineVariant);
        expect(input.hoverColor, scheme.primary.withValues(alpha: 0.04));
        expect(
          WidgetStateProperty.resolveAs<TextStyle?>(
            input.floatingLabelStyle,
            const <WidgetState>{WidgetState.focused},
          )?.color,
          scheme.primary,
        );
        expect(
          WidgetStateProperty.resolveAs<TextStyle?>(
            input.floatingLabelStyle,
            const <WidgetState>{WidgetState.error},
          )?.color,
          scheme.error,
        );
        expect(
          WidgetStateProperty.resolveAs<TextStyle?>(
            input.floatingLabelStyle,
            const <WidgetState>{WidgetState.disabled},
          )?.color,
          surfaces.disabledContent,
        );

        // Progress indicator pill border radius
        expect(
          theme.progressIndicatorTheme.borderRadius,
          BorderRadius.circular(AppRadii.pill),
        );
      }

      // Theme interpolation stays safe across all updated component themes.
      expect(
        () => ThemeData.lerp(AppTheme.light, AppTheme.dark, 0.5),
        returnsNormally,
      );
    });
  });
}

double _wcagContrast(Color foreground, Color background) {
  final l1 = _relativeLuminance(foreground);
  final l2 = _relativeLuminance(background);
  final lighter = math.max(l1, l2);
  final darker = math.min(l1, l2);
  return (lighter + 0.05) / (darker + 0.05);
}

double _relativeLuminance(Color color) {
  final r = _linearizeChannel(color.r);
  final g = _linearizeChannel(color.g);
  final b = _linearizeChannel(color.b);
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

double _linearizeChannel(double channel) => channel <= 0.03928
    ? channel / 12.92
    : math.pow((channel + 0.055) / 1.055, 2.4).toDouble();
