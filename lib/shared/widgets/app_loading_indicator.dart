import 'package:flutter/material.dart';

import '../../core/constants/app_spacing.dart';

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
    final diameter = switch (presentation) {
      LoadingPresentation.inline => 18.0,
      LoadingPresentation.section => 24.0,
      LoadingPresentation.page => 32.0,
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
            children: [spinner, Text(message!)],
          )
        : Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              spinner,
              if (message != null) ...[
                const SizedBox(height: AppSpacing.md),
                Text(message!, textAlign: TextAlign.center),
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
