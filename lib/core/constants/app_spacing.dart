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
  static const double pill = 999;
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
