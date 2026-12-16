/// Consistent spacing values used across the application.
abstract final class AppSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 16;
  static const double lg = 24;
  static const double xl = 32;
  static const double xxl = 48;

  /// Default inset for reusable information cards.
  static const double card = 20;
}

/// Shared shape sizes. Smaller radii are intended for nested controls and
/// decorative wells; [card] is reserved for top-level surfaces.
abstract final class AppRadii {
  static const double compact = 10;
  static const double control = 14;
  static const double button = 16;
  static const double card = 20;
  static const double hero = 24;
  static const double pill = 999;
}

/// Material surface elevation steps used by reusable components.
abstract final class AppElevation {
  static const double flat = 0;
  static const double subtle = 1;
  static const double raised = 3;
  static const double overlay = 8;
}

/// Shared minimum dimensions for interactive controls and common layouts.
abstract final class AppSizes {
  static const double minimumTapTarget = 48;
  static const double buttonHeight = 48;
  static const double iconButton = 48;
  static const double compactIconWell = 40;
  static const double inputVerticalPadding = 8;
  static const double pageContentCompact = 560;
  static const double pageContentReading = 720;
  static const double pageContentWide = 840;
}

/// Width thresholds for application-level responsive composition.
abstract final class AppBreakpoints {
  /// Switches from the labeled bottom bar to the compact desktop rail.
  static const double desktopNavigation = 840;
}
