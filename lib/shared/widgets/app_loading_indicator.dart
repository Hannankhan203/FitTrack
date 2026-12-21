import 'package:flutter/material.dart';

import '../../core/constants/app_spacing.dart';
import '../../core/theme/app_iconography.dart';

enum LoadingPresentation { inline, section, page }

/// Small, non-blocking loading presentation for actions and content regions.
class AppLoadingIndicator extends StatelessWidget {
  const AppLoadingIndicator({
    this.message,
    this.presentation = LoadingPresentation.inline,
    super.key,
  });

  final String? message;
  final LoadingPresentation presentation;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final messageStyle = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final diameter = switch (presentation) {
      LoadingPresentation.inline => 18.0,
      LoadingPresentation.section => AppIconSizes.prominent,
      LoadingPresentation.page => AppIconSizes.large,
    };
    final spinner = SizedBox.square(
      dimension: diameter,
      child: const CircularProgressIndicator(strokeWidth: 2.5),
    );
    final label = message ?? 'Loading';
    final child = presentation == LoadingPresentation.inline && message != null
        ? Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpacing.sm,
            children: [
              spinner,
              Text(message!, style: messageStyle),
            ],
          )
        : Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              spinner,
              if (message != null) ...[
                const SizedBox(height: AppSpacing.md),
                Text(
                  message!,
                  textAlign: TextAlign.center,
                  style: messageStyle,
                ),
              ],
            ],
          );

    return Semantics(
      container: true,
      liveRegion: true,
      label: label,
      child: ExcludeSemantics(
        child: presentation == LoadingPresentation.inline
            ? child
            : Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: child,
              ),
      ),
    );
  }
}
