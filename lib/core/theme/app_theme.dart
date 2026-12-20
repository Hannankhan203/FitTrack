import 'package:flutter/material.dart';

import '../constants/app_spacing.dart';
import 'app_colors.dart';
import 'app_semantic_colors.dart';
import 'app_surface_colors.dart';
import 'app_typography.dart';

/// Material 3 light and dark themes used throughout FitTrack.
abstract final class AppTheme {
  static ThemeData get light => _buildTheme(Brightness.light);
  static ThemeData get dark => _buildTheme(Brightness.dark);

  static ThemeData _buildTheme(Brightness brightness) {
    final isLight = brightness == Brightness.light;
    final surfaces = isLight ? AppSurfaceColors.light : AppSurfaceColors.dark;
    final text = isLight ? AppColors.midnightNavy : AppColors.darkText;
    final muted = isLight ? AppColors.muted : AppColors.darkMuted;
    final scheme =
        ColorScheme.fromSeed(
          seedColor: isLight ? AppColors.primary : AppColors.darkPrimary,
          brightness: brightness,
          surface: surfaces.base,
        ).copyWith(
          primary: isLight ? AppColors.primary : AppColors.darkPrimary,
          onPrimary: isLight ? Colors.white : AppColors.darkOnPrimary,
          primaryContainer: isLight
              ? AppColors.softBlue
              : AppColors.darkPrimaryContainer,
          onPrimaryContainer: isLight
              ? AppColors.onSoftBlue
              : AppColors.darkOnPrimaryContainer,
          secondary: isLight ? AppColors.deepViolet : AppColors.darkSecondary,
          onSecondary: isLight ? Colors.white : AppColors.darkOnSecondary,
          secondaryContainer: isLight
              ? AppColors.softViolet
              : AppColors.darkSecondaryContainer,
          onSecondaryContainer: isLight
              ? AppColors.onSoftViolet
              : AppColors.darkOnSecondaryContainer,
          tertiary: isLight ? AppColors.coral : AppColors.darkTertiary,
          onTertiary: isLight
              ? AppColors.midnightNavy
              : AppColors.darkOnTertiary,
          tertiaryContainer: isLight
              ? const Color(0xFFFFE2D8)
              : AppColors.darkTertiaryContainer,
          onTertiaryContainer: isLight
              ? const Color(0xFF4C2114)
              : AppColors.darkOnTertiaryContainer,
          error: isLight ? AppColors.error : AppColors.darkError,
          onError: isLight ? AppColors.onError : AppColors.darkOnError,
          errorContainer: isLight
              ? AppColors.errorContainer
              : AppColors.darkErrorContainer,
          onErrorContainer: isLight
              ? AppColors.onErrorContainer
              : AppColors.darkOnErrorContainer,
          surface: surfaces.base,
          onSurface: text,
          surfaceContainerLowest: isLight ? surfaces.base : surfaces.canvas,
          surfaceContainerLow: isLight
              ? AppColors.lightSurfaceLow
              : surfaces.base,
          surfaceContainer: surfaces.raised,
          surfaceContainerHigh: isLight
              ? AppColors.lightSurfaceHigh
              : surfaces.interactive,
          surfaceContainerHighest: isLight
              ? AppColors.lightSurfaceHighest
              : AppColors.darkSurfaceHighest,
          onSurfaceVariant: muted,
          outline: isLight ? AppColors.outline : AppColors.darkOutline,
          outlineVariant: isLight
              ? AppColors.outlineVariant
              : AppColors.darkOutlineVariant,
          inverseSurface: isLight
              ? AppColors.midnightNavy
              : AppColors.lightSurfaceHigh,
          onInverseSurface: isLight
              ? AppColors.darkText
              : AppColors.midnightNavy,
          inversePrimary: isLight ? AppColors.darkPrimary : AppColors.primary,
          surfaceTint: isLight ? AppColors.primary : AppColors.darkPrimary,
        );
    final textTheme = AppTypography.textTheme(brightness);

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: surfaces.canvas,
      textTheme: textTheme,
      extensions: [
        isLight ? AppSemanticColors.light : AppSemanticColors.dark,
        surfaces,
      ],
      appBarTheme: AppBarTheme(
        backgroundColor: surfaces.canvas,
        foregroundColor: text,
        centerTitle: false,
        elevation: AppElevation.flat,
        titleTextStyle: textTheme.titleLarge,
      ),
      cardTheme: CardThemeData(
        color: surfaces.base,
        elevation: AppElevation.flat,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.card),
          side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.6)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surfaces.interactive,
        hintStyle: TextStyle(color: muted),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: AppSizes.inputVerticalPadding,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadii.control),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadii.control),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadii.control),
          borderSide: BorderSide(color: scheme.primary, width: 1.5),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          minimumSize: const Size(
            AppSizes.minimumTapTarget,
            AppSizes.buttonHeight,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadii.button),
          ),
          textStyle: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(
            AppSizes.minimumTapTarget,
            AppSizes.buttonHeight,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadii.button),
          ),
        ),
      ),
      // Keep this as a minimal ButtonStyle. State variants must retain
      // compatible TextStyle inheritance for Material's theme interpolation.
      filledButtonTheme: FilledButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(
            Size(AppSizes.minimumTapTarget, AppSizes.buttonHeight),
          ),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadii.button),
            ),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(
            AppSizes.minimumTapTarget,
            AppSizes.buttonHeight,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadii.compact),
          ),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          minimumSize: const Size(AppSizes.iconButton, AppSizes.iconButton),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadii.compact),
          ),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: surfaces.base,
        indicatorColor: scheme.primaryContainer,
        height: 80,
        elevation: AppElevation.flat,
        surfaceTintColor: Colors.transparent,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        indicatorShape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.control),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return textTheme.labelSmall?.copyWith(
            color: selected ? scheme.onSurface : scheme.onSurfaceVariant,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          );
        }),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: surfaces.base,
        elevation: AppElevation.flat,
        useIndicator: true,
        indicatorColor: scheme.primaryContainer,
        indicatorShape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.control),
        ),
        selectedIconTheme: IconThemeData(color: scheme.primary, size: 24),
        unselectedIconTheme: IconThemeData(
          color: scheme.onSurfaceVariant,
          size: 24,
        ),
        selectedLabelTextStyle: textTheme.labelSmall?.copyWith(
          color: scheme.onSurface,
          fontWeight: FontWeight.w700,
        ),
        unselectedLabelTextStyle: textTheme.labelSmall?.copyWith(
          color: scheme.onSurfaceVariant,
          fontWeight: FontWeight.w500,
        ),
      ),
      chipTheme: ChipThemeData(
        labelStyle: textTheme.labelLarge,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.compact),
        ),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surfaces.base,
        titleTextStyle: textTheme.titleLarge,
        contentTextStyle: textTheme.bodyMedium,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.card),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: surfaces.base,
        surfaceTintColor: Colors.transparent,
        clipBehavior: Clip.antiAlias,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppRadii.card),
          ),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: scheme.inverseSurface,
        contentTextStyle: textTheme.bodyMedium?.copyWith(
          color: scheme.onInverseSurface,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.compact),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: surfaces.base,
        textStyle: textTheme.bodyMedium,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.control),
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: scheme.primary,
        linearTrackColor: scheme.surfaceContainerHighest,
        circularTrackColor: scheme.surfaceContainerHighest,
        linearMinHeight: 6,
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: scheme.primary,
        selectionColor: scheme.primary.withValues(alpha: 0.25),
        selectionHandleColor: scheme.primary,
      ),
      dividerTheme: DividerThemeData(color: scheme.outlineVariant),
    );
  }
}
