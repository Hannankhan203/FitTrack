import 'package:flutter/material.dart';

import '../../core/constants/app_spacing.dart';

/// A themed surface card with consistent padding and rounded corners.
class AppCard extends StatelessWidget {
  const AppCard({required this.child, this.padding, super.key});

  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: padding ?? const EdgeInsets.all(AppSpacing.card),
      child: child,
    ),
  );
}
