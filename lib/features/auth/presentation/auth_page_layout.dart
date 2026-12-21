import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../shared/widgets/section_header.dart';
import 'auth_brand_header.dart';

/// Responsive visual frame shared by the public login and registration forms.
/// It only composes presentation; form state and authentication actions remain
/// owned by each page.
class AuthPageLayout extends StatelessWidget {
  const AuthPageLayout({
    required this.title,
    required this.subtitle,
    required this.content,
    this.footer,
    this.brandHeader,
    this.brandPanel,
    super.key,
  });

  final String title;
  final String subtitle;
  final Widget content;
  final Widget? footer;
  final Widget? brandHeader;
  final Widget? brandPanel;

  static const _desktopBreakpoint = 960.0;
  static const _desktopContentWidth = 1040.0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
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
      brandHeader ?? const AuthBrandHeader(),
      const SizedBox(height: AppSpacing.xl),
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      key: const Key('auth_brand_panel'),
      constraints: const BoxConstraints(minHeight: 480),
      padding: const EdgeInsets.all(AppSpacing.xl),
      decoration: BoxDecoration(
        color: colors.primaryContainer,
        borderRadius: BorderRadius.circular(AppRadii.hero),
      ),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(
              child: Container(
                width: AppSizes.iconButton,
                height: AppSizes.iconButton,
                decoration: BoxDecoration(
                  color: colors.primary,
                  borderRadius: BorderRadius.circular(AppRadii.control),
                ),
                child: Icon(
                  Icons.fitness_center_rounded,
                  color: colors.onPrimary,
                  size: 24,
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            Text(
              'FitTrack',
              style: theme.textTheme.headlineLarge?.copyWith(
                color: colors.onPrimaryContainer,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Your fitness, in one place.',
              style: theme.textTheme.bodyLarge?.copyWith(
                color: colors.onPrimaryContainer,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
