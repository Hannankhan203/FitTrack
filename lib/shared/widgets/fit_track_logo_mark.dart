import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';

/// Custom Midnight Navy FT monogram badge matching FitTrack's Android launcher
/// icon (`ic_launcher_foreground.xml`).
class FitTrackLogoMark extends StatelessWidget {
  const FitTrackLogoMark({
    super.key,
    this.size = 28,
    this.borderRadius,
    this.showBorder,
    this.semanticLabel,
  }) : assert(size > 0);

  /// Square dimensions in logical pixels. Defaults to the 28 px header size.
  final double size;

  /// Optional corner radius override. Defaults to `8 px` at `size == 28`.
  final double? borderRadius;

  /// Whether to draw the `1 px` `#2C3C59` edge border. When null, follows
  /// `Theme.of(context).brightness == Brightness.dark`.
  final bool? showBorder;

  /// Optional semantic label for standalone logo placements.
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final effectiveRadius = borderRadius ?? (size * (8 / 28));
    final effectiveShowBorder =
        showBorder ?? (Theme.of(context).brightness == Brightness.dark);

    final Widget mark = SizedBox.square(
      dimension: size,
      child: CustomPaint(
        size: Size.square(size),
        painter: _FitTrackLogoPainter(
          cornerRadius: effectiveRadius,
          showBorder: effectiveShowBorder,
          borderColor: AppColors.darkOutlineVariant,
          borderWidth: 1,
        ),
      ),
    );

    if (semanticLabel == null) {
      return mark;
    }

    return Semantics(
      label: semanticLabel,
      image: true,
      excludeSemantics: true,
      child: mark,
    );
  }
}

class _FitTrackLogoPainter extends CustomPainter {
  const _FitTrackLogoPainter({
    required this.cornerRadius,
    required this.showBorder,
    required this.borderColor,
    required this.borderWidth,
  });

  final double cornerRadius;
  final bool showBorder;
  final Color borderColor;
  final double borderWidth;

  // Adaptive launcher icon safe-zone core (`[18..90]` within `108x108`).
  static const double _coreOrigin = 18;
  static const double _coreViewportSize = 72;

  // Source geometry from `android/app/src/main/res/drawable/ic_launcher_foreground.xml`.
  static final Path _letterFPath = Path()
    ..moveTo(29, 33.5)
    ..lineTo(52.5, 33.5)
    ..lineTo(49.5, 41)
    ..lineTo(36.5, 41)
    ..lineTo(36.5, 50.5)
    ..lineTo(49, 50.5)
    ..lineTo(46.2, 57.5)
    ..lineTo(36.5, 57.5)
    ..lineTo(36.5, 74.5)
    ..lineTo(29, 74.5)
    ..close();

  static final Path _kineticAccentPath = Path()
    ..moveTo(51.5, 50.5)
    ..lineTo(59.5, 50.5)
    ..lineTo(56.7, 57.5)
    ..lineTo(48.7, 57.5)
    ..close();

  static final Path _letterTPath = Path()
    ..moveTo(56.5, 33.5)
    ..lineTo(79, 33.5)
    ..lineTo(79, 41)
    ..lineTo(70, 41)
    ..lineTo(70, 74.5)
    ..lineTo(62.5, 74.5)
    ..lineTo(62.5, 41)
    ..lineTo(53.5, 41)
    ..close();

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    final badgeRRect = RRect.fromRectAndRadius(
      bounds,
      Radius.circular(cornerRadius),
    );

    canvas.drawRRect(
      badgeRRect,
      Paint()
        ..color = AppColors.midnightNavy
        ..style = PaintingStyle.fill
        ..isAntiAlias = true,
    );

    canvas.save();
    canvas.clipRRect(badgeRRect);
    canvas.scale(
      size.width / _coreViewportSize,
      size.height / _coreViewportSize,
    );
    canvas.translate(-_coreOrigin, -_coreOrigin);

    final letterPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;
    final accentPaint = Paint()
      ..color = AppColors.electricLime
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    canvas.drawPath(_letterFPath, letterPaint);
    canvas.drawPath(_kineticAccentPath, accentPaint);
    canvas.drawPath(_letterTPath, letterPaint);
    canvas.restore();

    if (showBorder) {
      canvas.drawRRect(
        badgeRRect.deflate(borderWidth / 2),
        Paint()
          ..color = borderColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = borderWidth
          ..isAntiAlias = true,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _FitTrackLogoPainter oldDelegate) =>
      oldDelegate.cornerRadius != cornerRadius ||
      oldDelegate.showBorder != showBorder ||
      oldDelegate.borderColor != borderColor ||
      oldDelegate.borderWidth != borderWidth;
}
