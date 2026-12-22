import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_brand_colors.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_surface_colors.dart';
import '../../../shared/widgets/fit_track_logo_mark.dart';

/// Shared, responsive FitTrack identity used by the authentication screens.
class AuthBrandHeader extends StatelessWidget {
  const AuthBrandHeader({this.compact = false, super.key});

  /// Uses a tighter footprint for secondary recovery screens.
  final bool compact;

  static const _compactWidthBreakpoint = 256.0;
  static const _limeSegmentWidth = 56.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final brand = context.brandColors;
    final isDark = theme.brightness == Brightness.dark;
    final surfaces =
        theme.extension<AppSurfaceColors>() ??
        (isDark ? AppSurfaceColors.dark : AppSurfaceColors.light);
    final logoSize = compact ? AppSizes.compactIconWell : AppSizes.buttonHeight;
    final verticalPadding = compact
        ? AppSpacing.sm + AppSpacing.xs
        : AppSpacing.md;

    return Container(
      key: const Key('auth_brand_header_surface'),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: surfaces.base,
        borderRadius: BorderRadius.circular(AppRadii.card),
        border: Border.all(
          color: isDark ? AppColors.darkOutlineVariant : colors.outlineVariant,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          ExcludeSemantics(
            child: SizedBox(
              key: const Key('auth_brand_accent_bar'),
              height: AppSpacing.xs,
              child: Row(
                children: [
                  SizedBox(
                    width: _limeSegmentWidth,
                    child: ColoredBox(color: brand.electricLime),
                  ),
                  Expanded(child: ColoredBox(color: brand.surface)),
                ],
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: verticalPadding,
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final narrow = constraints.maxWidth < _compactWidthBreakpoint;
                return Wrap(
                  spacing: AppSpacing.md,
                  runSpacing: AppSpacing.sm,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    ExcludeSemantics(
                      child: FitTrackLogoMark(size: logoSize, showBorder: true),
                    ),
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: constraints.maxWidth,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'FitTrack',
                            style:
                                (compact
                                        ? theme.textTheme.titleLarge
                                        : theme.textTheme.headlineSmall)
                                    ?.copyWith(
                                      fontWeight: FontWeight.w700,
                                      color: colors.onSurface,
                                    ),
                          ),
                          if (!narrow)
                            Text(
                              'Your fitness, in one place.',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
