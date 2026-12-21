import 'package:flutter/material.dart';

import '../constants/app_spacing.dart';
import 'app_brand_colors.dart';
import 'app_colors.dart';
import 'app_iconography.dart';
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
          tertiary: isLight ? AppColors.deepCoral : AppColors.darkTertiary,
          onTertiary: isLight ? Colors.white : AppColors.darkOnTertiary,
          tertiaryContainer: isLight
              ? AppColors.softCoral
              : AppColors.darkTertiaryContainer,
          onTertiaryContainer: isLight
              ? AppColors.onSoftCoral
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
    final overlaySurface = surfaces.raised;
    final inputDecorationTheme = InputDecorationTheme(
      filled: true,
      fillColor: surfaces.interactive,
      hintStyle: textTheme.bodyLarge?.copyWith(color: muted),
      contentPadding: const EdgeInsets.symmetric(
        horizontal: 16,
        vertical: AppSizes.inputVerticalPadding,
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadii.control),
        borderSide: BorderSide(color: scheme.outline),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadii.control),
        borderSide: BorderSide(color: scheme.outline),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadii.control),
        borderSide: BorderSide(color: scheme.primary, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadii.control),
        borderSide: BorderSide(color: scheme.error, width: 1.5),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadii.control),
        borderSide: BorderSide(color: scheme.error, width: 2),
      ),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: surfaces.canvas,
      textTheme: textTheme,
      extensions: [
        isLight ? AppSemanticColors.light : AppSemanticColors.dark,
        surfaces,
        isLight ? AppBrandColors.light : AppBrandColors.dark,
      ],
      appBarTheme: AppBarTheme(
        backgroundColor: surfaces.canvas,
        foregroundColor: text,
        centerTitle: false,
        elevation: AppElevation.flat,
        scrolledUnderElevation: AppElevation.flat,
        surfaceTintColor: Colors.transparent,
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
      inputDecorationTheme: inputDecorationTheme,
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          minimumSize: const Size(
            AppSizes.minimumTapTarget,
            AppSizes.buttonHeight,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadii.button),
          ),
          textStyle: textTheme.labelLarge,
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
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            color: selected ? scheme.primary : scheme.onSurfaceVariant,
            size: AppIconSizes.navigation,
          );
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return textTheme.labelSmall?.copyWith(
            color: selected ? scheme.onSurface : scheme.onSurfaceVariant,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          );
        }),
        overlayColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.pressed) ||
              states.contains(WidgetState.focused) ||
              states.contains(WidgetState.hovered)) {
            return scheme.primary.withValues(alpha: 0.08);
          }
          return null;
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
        selectedIconTheme: IconThemeData(
          color: scheme.primary,
          size: AppIconSizes.navigation,
        ),
        unselectedIconTheme: IconThemeData(
          color: scheme.onSurfaceVariant,
          size: AppIconSizes.navigation,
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
        backgroundColor: surfaces.base,
        selectedColor: scheme.primaryContainer,
        disabledColor: surfaces.disabled,
        checkmarkColor: scheme.onPrimaryContainer,
        labelStyle: textTheme.labelLarge?.copyWith(color: scheme.onSurface),
        secondaryLabelStyle: textTheme.labelLarge?.copyWith(
          color: scheme.onPrimaryContainer,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.compact),
        ),
        side: WidgetStateBorderSide.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return BorderSide(color: surfaces.disabled);
          }
          if (states.contains(WidgetState.selected)) {
            return BorderSide(color: scheme.primary);
          }
          return BorderSide(color: scheme.outline);
        }),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: overlaySurface,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: textTheme.titleLarge,
        contentTextStyle: textTheme.bodyMedium,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.card),
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: overlaySurface,
        surfaceTintColor: Colors.transparent,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(AppRadii.card),
          ),
          side: BorderSide(color: scheme.outlineVariant),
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
        color: overlaySurface,
        surfaceTintColor: Colors.transparent,
        textStyle: textTheme.bodyMedium,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.control),
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      listTileTheme: _buildListTileTheme(
        brightness: brightness,
        scheme: scheme,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return surfaces.disabledContent;
          }
          if (states.contains(WidgetState.selected)) {
            return scheme.onPrimary;
          }
          return scheme.outline;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return surfaces.disabled;
          }
          if (states.contains(WidgetState.selected)) {
            return scheme.primary;
          }
          return surfaces.interactive;
        }),
        trackOutlineColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return surfaces.disabled;
          }
          if (states.contains(WidgetState.selected)) {
            return Colors.transparent;
          }
          return scheme.outline;
        }),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return states.contains(WidgetState.selected)
                ? surfaces.disabled
                : Colors.transparent;
          }
          if (states.contains(WidgetState.selected)) {
            return scheme.primary;
          }
          return Colors.transparent;
        }),
        checkColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? surfaces.disabledContent
              : scheme.onPrimary,
        ),
        side: WidgetStateBorderSide.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return BorderSide(color: surfaces.disabledContent, width: 1.5);
          }
          if (states.contains(WidgetState.selected)) {
            return BorderSide(color: scheme.primary, width: 1.5);
          }
          return BorderSide(color: scheme.outline, width: 1.5);
        }),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(
            Size(AppSizes.minimumTapTarget, AppSizes.buttonHeight),
          ),
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) {
              return surfaces.disabled;
            }
            if (states.contains(WidgetState.selected)) {
              return scheme.primaryContainer;
            }
            return surfaces.base;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) {
              return surfaces.disabledContent;
            }
            if (states.contains(WidgetState.selected)) {
              return scheme.onPrimaryContainer;
            }
            return scheme.onSurface;
          }),
          side: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) {
              return BorderSide(color: surfaces.disabled);
            }
            if (states.contains(WidgetState.selected)) {
              return BorderSide(color: scheme.primary);
            }
            return BorderSide(color: scheme.outline);
          }),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadii.control),
            ),
          ),
          textStyle: WidgetStatePropertyAll(textTheme.labelLarge),
        ),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: scheme.inverseSurface,
          borderRadius: BorderRadius.circular(AppRadii.compact),
        ),
        textStyle: textTheme.bodySmall?.copyWith(
          color: scheme.onInverseSurface,
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: AppSpacing.sm,
        ),
        waitDuration: const Duration(milliseconds: 500),
      ),
      dropdownMenuTheme: DropdownMenuThemeData(
        textStyle: textTheme.bodyMedium,
        inputDecorationTheme: inputDecorationTheme,
        menuStyle: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(overlaySurface),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          side: WidgetStatePropertyAll(
            BorderSide(color: scheme.outlineVariant),
          ),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadii.control),
            ),
          ),
        ),
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: scheme.primary,
        unselectedLabelColor: scheme.onSurfaceVariant,
        labelStyle: textTheme.labelLarge,
        unselectedLabelStyle: textTheme.labelLarge,
        indicatorColor: scheme.primary,
        dividerColor: scheme.outlineVariant,
        indicatorSize: TabBarIndicatorSize.tab,
        overlayColor: WidgetStatePropertyAll(
          scheme.primary.withValues(alpha: 0.08),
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

  static ListTileThemeData _buildListTileTheme({
    required Brightness brightness,
    required ColorScheme scheme,
  }) {
    final resolvedTextTheme = AppTypography.resolvedTextTheme(
      brightness,
      scheme,
    );
    return ListTileThemeData(
      iconColor: scheme.onSurfaceVariant,
      textColor: scheme.onSurface,
      selectedColor: scheme.primary,
      selectedTileColor: scheme.primaryContainer,
      titleTextStyle: resolvedTextTheme.titleMedium,
      subtitleTextStyle: resolvedTextTheme.bodyMedium?.copyWith(
        inherit: false,
        color: scheme.onSurfaceVariant,
      ),
      leadingAndTrailingTextStyle: resolvedTextTheme.labelMedium?.copyWith(
        inherit: false,
        color: scheme.onSurfaceVariant,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadii.control),
      ),
    );
  }
}
