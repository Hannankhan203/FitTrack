import 'package:flutter/material.dart';

import 'app_colors.dart';

/// Reusable, decorative gradients for future screen-level compositions.
///
/// These are accent surfaces; text should use a separately selected theme
/// foreground with verified contrast instead of relying on gradient contrast.
abstract final class AppGradients {
  static const LinearGradient brand = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [AppColors.electricBlue, AppColors.violet],
  );

  static const LinearGradient warmAccent = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [AppColors.coral, AppColors.violet],
  );

  static const LinearGradient darkBrand = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF263D70), Color(0xFF49366E)],
  );
}
