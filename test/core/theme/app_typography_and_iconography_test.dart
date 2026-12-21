import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fittrack/core/theme/app_colors.dart';
import 'package:fittrack/core/theme/app_iconography.dart';
import 'package:fittrack/core/theme/app_semantic_colors.dart';
import 'package:fittrack/core/theme/app_surface_colors.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/core/theme/app_typography.dart';

void main() {
  group('AppTypography', () {
    test(
      'assigns Plus Jakarta Sans to headings and Inter to body and label roles',
      () {
        expect(AppTypography.headingFamily, 'Plus Jakarta Sans');
        expect(AppTypography.bodyFamily, 'Inter');

        for (final brightness in Brightness.values) {
          final textTheme = AppTypography.textTheme(brightness);
          final expectedForeground = brightness == Brightness.light
              ? AppColors.midnightNavy
              : AppColors.darkText;

          final headingStyles = <String, TextStyle?>{
            'displayLarge': textTheme.displayLarge,
            'displayMedium': textTheme.displayMedium,
            'displaySmall': textTheme.displaySmall,
            'headlineLarge': textTheme.headlineLarge,
            'headlineMedium': textTheme.headlineMedium,
            'headlineSmall': textTheme.headlineSmall,
            'titleLarge': textTheme.titleLarge,
          };
          for (final entry in headingStyles.entries) {
            final style = entry.value;
            expect(style, isNotNull, reason: '${entry.key} ($brightness)');
            expect(
              style!.fontFamily,
              AppTypography.headingFamily,
              reason: '${entry.key} family ($brightness)',
            );
            expect(
              style.fontWeight,
              FontWeight.w700,
              reason: '${entry.key} weight ($brightness)',
            );
            expect(
              style.color,
              expectedForeground,
              reason: '${entry.key} color ($brightness)',
            );
            expect(style.fontSize, isNotNull);
            expect(style.height, isNotNull);
          }

          final bodyStyles = <String, TextStyle?>{
            'titleMedium': textTheme.titleMedium,
            'titleSmall': textTheme.titleSmall,
            'bodyLarge': textTheme.bodyLarge,
            'bodyMedium': textTheme.bodyMedium,
            'bodySmall': textTheme.bodySmall,
            'labelLarge': textTheme.labelLarge,
            'labelMedium': textTheme.labelMedium,
            'labelSmall': textTheme.labelSmall,
          };
          for (final entry in bodyStyles.entries) {
            final style = entry.value;
            expect(style, isNotNull, reason: '${entry.key} ($brightness)');
            expect(
              style!.fontFamily,
              AppTypography.bodyFamily,
              reason: '${entry.key} family ($brightness)',
            );
            expect(
              style.color,
              expectedForeground,
              reason: '${entry.key} color ($brightness)',
            );
            expect(style.fontSize, isNotNull);
            expect(style.height, isNotNull);
            expect(
              style.fontVariations,
              [FontVariation('opsz', style.fontSize!.clamp(14, 32).toDouble())],
              reason: '${entry.key} optical size ($brightness)',
            );
          }
        }
      },
    );

    test(
      'resolvedTextTheme preserves FitTrack families with inherit false on every slot',
      () {
        for (final theme in [AppTheme.light, AppTheme.dark]) {
          final brightness = theme.brightness;
          final raw = AppTypography.textTheme(brightness);
          final resolved = AppTypography.resolvedTextTheme(
            brightness,
            theme.colorScheme,
          );

          final pairs = <(String, TextStyle?, TextStyle?, String)>[
            (
              'displayLarge',
              raw.displayLarge,
              resolved.displayLarge,
              AppTypography.headingFamily,
            ),
            (
              'displayMedium',
              raw.displayMedium,
              resolved.displayMedium,
              AppTypography.headingFamily,
            ),
            (
              'displaySmall',
              raw.displaySmall,
              resolved.displaySmall,
              AppTypography.headingFamily,
            ),
            (
              'headlineLarge',
              raw.headlineLarge,
              resolved.headlineLarge,
              AppTypography.headingFamily,
            ),
            (
              'headlineMedium',
              raw.headlineMedium,
              resolved.headlineMedium,
              AppTypography.headingFamily,
            ),
            (
              'headlineSmall',
              raw.headlineSmall,
              resolved.headlineSmall,
              AppTypography.headingFamily,
            ),
            (
              'titleLarge',
              raw.titleLarge,
              resolved.titleLarge,
              AppTypography.headingFamily,
            ),
            (
              'titleMedium',
              raw.titleMedium,
              resolved.titleMedium,
              AppTypography.bodyFamily,
            ),
            (
              'titleSmall',
              raw.titleSmall,
              resolved.titleSmall,
              AppTypography.bodyFamily,
            ),
            (
              'bodyLarge',
              raw.bodyLarge,
              resolved.bodyLarge,
              AppTypography.bodyFamily,
            ),
            (
              'bodyMedium',
              raw.bodyMedium,
              resolved.bodyMedium,
              AppTypography.bodyFamily,
            ),
            (
              'bodySmall',
              raw.bodySmall,
              resolved.bodySmall,
              AppTypography.bodyFamily,
            ),
            (
              'labelLarge',
              raw.labelLarge,
              resolved.labelLarge,
              AppTypography.bodyFamily,
            ),
            (
              'labelMedium',
              raw.labelMedium,
              resolved.labelMedium,
              AppTypography.bodyFamily,
            ),
            (
              'labelSmall',
              raw.labelSmall,
              resolved.labelSmall,
              AppTypography.bodyFamily,
            ),
          ];

          for (final (name, rawStyle, resolvedStyle, expectedFamily) in pairs) {
            expect(resolvedStyle, isNotNull, reason: '$name ($brightness)');
            expect(
              resolvedStyle!.inherit,
              isFalse,
              reason: '$name inherit ($brightness)',
            );
            expect(
              resolvedStyle.fontFamily,
              expectedFamily,
              reason: '$name family ($brightness)',
            );
            expect(
              resolvedStyle.fontSize,
              rawStyle!.fontSize,
              reason: '$name size ($brightness)',
            );
            expect(
              resolvedStyle.fontWeight,
              rawStyle.fontWeight,
              reason: '$name weight ($brightness)',
            );
          }

          final lerped = TextStyle.lerp(
            resolved.bodyMedium,
            resolved.bodyMedium!.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
            0.5,
          );
          expect(lerped, isNotNull);
          expect(lerped!.inherit, isFalse);
        }
      },
    );

    test(
      'metric styles and chartLabel use Inter with tabular figures and optical sizing',
      () {
        for (final brightness in Brightness.values) {
          final expectedColor = brightness == Brightness.light
              ? AppColors.midnightNavy
              : AppColors.darkText;
          final metrics = <(TextStyle, double)>[
            (AppTypography.metricLarge(brightness), 32),
            (AppTypography.metricMedium(brightness), 20),
            (AppTypography.metricCompact(brightness), 16),
            (AppTypography.metricSmall(brightness), 14),
          ];

          for (final (style, expectedSize) in metrics) {
            expect(style.fontFamily, AppTypography.bodyFamily);
            expect(style.fontSize, expectedSize);
            expect(style.fontWeight, FontWeight.w700);
            expect(style.color, expectedColor);
            expect(
              style.fontFeatures,
              contains(const FontFeature.tabularFigures()),
            );
            expect(style.fontVariations, [FontVariation('opsz', expectedSize)]);
          }
        }

        final compactChart = AppTypography.chartLabel(
          color: AppColors.slateMuted,
          fontSize: 11,
        );
        expect(compactChart.fontFamily, AppTypography.bodyFamily);
        expect(compactChart.fontSize, 11);
        expect(compactChart.fontWeight, FontWeight.w400);
        expect(compactChart.color, AppColors.slateMuted);
        expect(compactChart.fontVariations, const [FontVariation('opsz', 14)]);

        final largerChart = AppTypography.chartLabel(
          color: AppColors.darkMuted,
          fontSize: 18,
        );
        expect(largerChart.fontVariations, const [FontVariation('opsz', 18)]);
      },
    );

    test(
      'AppTheme input hints, elevated buttons, and list tiles stay on Inter typography',
      () {
        for (final theme in [AppTheme.light, AppTheme.dark]) {
          expect(
            theme.inputDecorationTheme.hintStyle?.fontFamily,
            AppTypography.bodyFamily,
          );
          expect(
            theme.elevatedButtonTheme.style?.textStyle
                ?.resolve(const <WidgetState>{})
                ?.fontFamily,
            AppTypography.bodyFamily,
          );
          expect(theme.listTileTheme.titleTextStyle?.inherit, isFalse);
          expect(theme.listTileTheme.subtitleTextStyle?.inherit, isFalse);
          expect(
            theme.listTileTheme.leadingAndTrailingTextStyle?.inherit,
            isFalse,
          );
          expect(
            theme.listTileTheme.titleTextStyle?.fontFamily,
            AppTypography.bodyFamily,
          );
          expect(
            theme.listTileTheme.subtitleTextStyle?.fontFamily,
            AppTypography.bodyFamily,
          );
          expect(
            theme.listTileTheme.leadingAndTrailingTextStyle?.fontFamily,
            AppTypography.bodyFamily,
          );
        }
      },
    );
  });

  group('AppIconography', () {
    test(
      'defines the full AppIconSizes scale without changing existing tokens',
      () {
        expect(AppIconSizes.small, 16);
        expect(AppIconSizes.standard, 20);
        expect(AppIconSizes.navigation, 24);
        expect(AppIconSizes.prominent, 24);
        expect(AppIconSizes.feature, 28);
        expect(AppIconSizes.large, 32);
        expect(AppIconSizes.emptyState, 40);
        expect(AppIconSizes.illustration, 48);
      },
    );

    testWidgets(
      'maps icon roles to theme colors including nutrition tertiary in both modes',
      (tester) async {
        for (final theme in [AppTheme.light, AppTheme.dark]) {
          late BuildContext capturedContext;
          await tester.pumpWidget(
            MaterialApp(
              key: ValueKey('icon-roles-${theme.brightness}'),
              theme: theme,
              home: Builder(
                builder: (context) {
                  capturedContext = context;
                  return const SizedBox.shrink();
                },
              ),
            ),
          );
          await tester.pumpAndSettle();

          final semantic = theme.extension<AppSemanticColors>()!;
          final surfaces = theme.extension<AppSurfaceColors>()!;

          expect(
            AppIconStyle.colorFor(capturedContext, AppIconRole.brand),
            theme.colorScheme.primary,
          );
          expect(
            AppIconStyle.colorFor(capturedContext, AppIconRole.activity),
            theme.colorScheme.primary,
          );
          expect(
            AppIconStyle.colorFor(capturedContext, AppIconRole.workout),
            theme.colorScheme.primary,
          );
          expect(
            AppIconStyle.colorFor(capturedContext, AppIconRole.nutrition),
            theme.colorScheme.tertiary,
          );
          expect(
            AppIconStyle.colorFor(capturedContext, AppIconRole.progress),
            theme.colorScheme.secondary,
          );
          expect(
            AppIconStyle.colorFor(capturedContext, AppIconRole.success),
            semantic.success,
          );
          expect(
            AppIconStyle.colorFor(capturedContext, AppIconRole.warning),
            semantic.warning,
          );
          expect(
            AppIconStyle.colorFor(capturedContext, AppIconRole.error),
            theme.colorScheme.error,
          );
          expect(
            AppIconStyle.colorFor(capturedContext, AppIconRole.information),
            semantic.info,
          );
          expect(
            AppIconStyle.colorFor(capturedContext, AppIconRole.muted),
            theme.colorScheme.onSurfaceVariant,
          );
          expect(
            AppIconStyle.colorFor(capturedContext, AppIconRole.disabled),
            surfaces.disabledContent,
          );
        }
      },
    );

    testWidgets(
      'resolves all AppIconRole values safely when theme extensions are absent',
      (tester) async {
        for (final brightness in Brightness.values) {
          late BuildContext capturedContext;
          await tester.pumpWidget(
            MaterialApp(
              key: ValueKey('plain-icons-$brightness'),
              theme: ThemeData(brightness: brightness, useMaterial3: true),
              home: Builder(
                builder: (context) {
                  capturedContext = context;
                  return const SizedBox.shrink();
                },
              ),
            ),
          );
          await tester.pumpAndSettle();

          final fallbackSemantic = brightness == Brightness.light
              ? AppSemanticColors.light
              : AppSemanticColors.dark;
          final fallbackSurfaces = brightness == Brightness.light
              ? AppSurfaceColors.light
              : AppSurfaceColors.dark;

          for (final role in AppIconRole.values) {
            expect(
              () => AppIconStyle.colorFor(capturedContext, role),
              returnsNormally,
            );
          }

          expect(
            AppIconStyle.colorFor(capturedContext, AppIconRole.success),
            fallbackSemantic.success,
          );
          expect(
            AppIconStyle.colorFor(capturedContext, AppIconRole.warning),
            fallbackSemantic.warning,
          );
          expect(
            AppIconStyle.colorFor(capturedContext, AppIconRole.information),
            fallbackSemantic.info,
          );
          expect(
            AppIconStyle.colorFor(capturedContext, AppIconRole.disabled),
            fallbackSurfaces.disabledContent,
          );
        }
      },
    );

    testWidgets(
      'FitTrackIcon keeps decorative icons unlabelled and exposes semanticLabel when set',
      (tester) async {
        final semantics = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.light,
              home: const Scaffold(
                body: Row(
                  children: [
                    FitTrackIcon(
                      icon: Icons.bolt_outlined,
                      size: AppIconSizes.prominent,
                      role: AppIconRole.brand,
                    ),
                    FitTrackIcon(
                      icon: Icons.directions_run_outlined,
                      size: AppIconSizes.large,
                      role: AppIconRole.activity,
                      semanticLabel: 'Running activity',
                    ),
                  ],
                ),
              ),
            ),
          );

          final decorativeIcon = tester.widget<Icon>(
            find.byIcon(Icons.bolt_outlined),
          );
          expect(decorativeIcon.size, AppIconSizes.prominent);
          expect(decorativeIcon.semanticLabel, isNull);

          final informativeIcon = tester.widget<Icon>(
            find.byIcon(Icons.directions_run_outlined),
          );
          expect(informativeIcon.size, AppIconSizes.large);
          expect(find.bySemanticsLabel('Running activity'), findsOneWidget);
        } finally {
          semantics.dispose();
        }
      },
    );
  });
}
