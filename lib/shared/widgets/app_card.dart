import 'package:flutter/material.dart';

import '../../core/constants/app_spacing.dart';

/// A themed surface card with consistent padding and rounded corners.
class AppCard extends StatelessWidget {
  const AppCard({required this.child, this.padding, this.color, super.key});

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final Color? color;

  @override
  Widget build(BuildContext context) => Card(
    color: color,
    child: Padding(
      padding: padding ?? const EdgeInsets.all(AppSpacing.card),
      child: child,
    ),
  );
}
