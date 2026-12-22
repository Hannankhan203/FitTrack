import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_brand_colors.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../shared/widgets/fit_track_logo_mark.dart';
import '../../../shared/widgets/section_header.dart';
import 'auth_brand_header.dart';

/// Responsive visual frame shared by FitTrack's authentication flows.
/// It only composes presentation; form state and authentication actions remain
/// owned by each page.
class AuthPageLayout extends StatelessWidget {
  const AuthPageLayout({
    required this.title,
    required this.subtitle,
    required this.content,
    this.appBar,
    this.footer,
    this.brandHeader,
    this.brandPanel,
    this.compactBrandHeader = false,
    super.key,
  });

  final String title;
  final String subtitle;
  final Widget content;
  final PreferredSizeWidget? appBar;
  final Widget? footer;
  final Widget? brandHeader;
  final Widget? brandPanel;
  final bool compactBrandHeader;

  static const _desktopBreakpoint = 960.0;
  static const _desktopContentWidth = 1040.0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: appBar,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, viewport) {
            final wide = viewport.maxWidth >= _desktopBreakpoint;
            final horizontalPadding = viewport.maxWidth < 360
                ? AppSpacing.md
                : viewport.maxWidth < 600
                ? AppSpacing.lg
                : AppSpacing.xl;
            return SingleChildScrollView(
              padding: EdgeInsets.symmetric(
                horizontal: horizontalPadding,
                vertical: viewport.maxHeight < 560
                    ? AppSpacing.md
                    : AppSpacing.xl,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: wide
                        ? _desktopContentWidth
                        : AppSizes.pageContentCompact,
                  ),
                  child: wide
                      ? _desktopLayout(context)
                      : _mobileLayout(context),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _mobileLayout(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      brandHeader ?? AuthBrandHeader(compact: compactBrandHeader),
      const SizedBox(height: AppSpacing.lg),
      SectionHeader(title: title, subtitle: subtitle, prominent: true),
      const SizedBox(height: AppSpacing.lg),
      content,
      if (footer != null) ...[const SizedBox(height: AppSpacing.lg), footer!],
    ],
  );

  Widget _desktopLayout(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(
        flex: 5,
        child: Padding(
          padding: const EdgeInsetsDirectional.only(end: AppSpacing.xl),
          child: brandPanel ?? const _AuthBrandPanel(),
        ),
      ),
      Expanded(
        flex: 6,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionHeader(title: title, subtitle: subtitle, prominent: true),
            const SizedBox(height: AppSpacing.lg),
            content,
            if (footer != null) ...[
              const SizedBox(height: AppSpacing.lg),
              footer!,
            ],
          ],
        ),
      ),
    ],
  );
}

class _AuthBrandPanel extends StatelessWidget {
  const _AuthBrandPanel();

  static const _minHeight = 520.0;
  static const _logoSize = 56.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final brand = context.brandColors;
    final isDark = theme.brightness == Brightness.dark;
    return Container(
      key: const Key('auth_brand_panel'),
      constraints: const BoxConstraints(minHeight: _minHeight),
      padding: const EdgeInsets.all(AppSpacing.xl),
      decoration: BoxDecoration(
        color: brand.surface,
        borderRadius: BorderRadius.circular(AppRadii.hero),
        border: isDark ? Border.all(color: AppColors.darkOutlineVariant) : null,
      ),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const ExcludeSemantics(
              child: FitTrackLogoMark(
                size: _logoSize,
                borderRadius: AppRadii.button,
                showBorder: true,
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            Text(
              'FitTrack',
              style: theme.textTheme.headlineLarge?.copyWith(
                color: brand.onSurface,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Your fitness, in one place.',
              style: theme.textTheme.bodyLarge?.copyWith(
                color: AppColors.darkMuted,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            ExcludeSemantics(
              child: Container(
                width: AppSizes.compactIconWell,
                height: AppSpacing.xs,
                decoration: BoxDecoration(
                  color: brand.electricLime,
                  borderRadius: BorderRadius.circular(AppRadii.pill),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            const _BrandHighlight(
              text: 'Log workouts and track personal progress',
            ),
            const SizedBox(height: AppSpacing.sm),
            const _BrandHighlight(
              text: 'Monitor daily nutrition, hydration, and steps',
            ),
            const SizedBox(height: AppSpacing.sm),
            const _BrandHighlight(
              text: 'Keep your fitness profile synced across sessions',
            ),
          ],
        ),
      ),
    );
  }
}

class _BrandHighlight extends StatelessWidget {
  const _BrandHighlight({required this.text});

  static const _iconTopInset = 2.0;

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final brand = context.brandColors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ExcludeSemantics(
          child: Padding(
            padding: const EdgeInsets.only(top: _iconTopInset),
            child: Icon(
              Icons.check_circle_outline_rounded,
              color: brand.electricLime,
              size: AppIconSizes.standard,
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Text(
            text,
            style: theme.textTheme.bodyMedium?.copyWith(color: brand.onSurface),
          ),
        ),
      ],
    );
  }
}
