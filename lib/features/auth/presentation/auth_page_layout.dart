import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/motion/ambient_ticker_controller.dart';
import '../../../core/motion/fit_track_motion.dart';
import '../../../core/theme/app_brand_colors.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../shared/widgets/fit_track_logo_mark.dart';

import 'package:fittrack/core/motion/fit_track_ambient_backdrop.dart';

import '../../../shared/widgets/section_header.dart';
import 'auth_brand_header.dart';
import 'auth_motion_widgets.dart';

/// Declarative ambient animation configuration for authentication screens.
@immutable
class AuthMotionConfig {
  const AuthMotionConfig({
    this.primaryStyle = FitTrackAmbientStyle.animatedGradient,
    this.secondaryStyle = FitTrackAmbientStyle.floatingParticles,
    this.backdropIntensity = 0.55,
    this.backdropOpacity = 0.16,
    this.brandPanelIntensity = 0.85,
    this.brandPanelOpacity = 0.24,
    this.headerIntensity = 0.45,
    this.duration = FitTrackMotion.ambientDrift,
    this.showHeaderMotion = true,
    this.swapParticlePolarity = false,
  });

  /// Primary decorative ambient style behind the authentication canvas.
  final FitTrackAmbientStyle? primaryStyle;

  /// Optional secondary decorative ambient style behind the canvas.
  final FitTrackAmbientStyle? secondaryStyle;

  /// Intensity multiplier for the full-screen decorative backdrop layer.
  final double backdropIntensity;

  /// Peak opacity for the full-screen decorative backdrop layer.
  final double backdropOpacity;

  /// Intensity multiplier for the desktop Midnight Navy branding panel.
  final double brandPanelIntensity;

  /// Peak opacity for the desktop Midnight Navy branding panel.
  final double brandPanelOpacity;

  /// Intensity multiplier for the mobile header shimmer when enabled.
  final double headerIntensity;

  /// Shared ambient cycle duration for the screen's single ticker.
  final Duration duration;

  /// Whether mobile [AuthBrandHeader] displays subtle shared gradient motion.
  final bool showHeaderMotion;

  /// Swaps primary/secondary particle accent emphasis for visual variation.
  final bool swapParticlePolarity;

  /// Recognizable Login motion preset (Midnight Navy + subtle Electric Lime).
  static const login = AuthMotionConfig(
    primaryStyle: FitTrackAmbientStyle.animatedGradient,
    secondaryStyle: FitTrackAmbientStyle.floatingParticles,
    backdropIntensity: 0.72,
    backdropOpacity: 0.28,
    brandPanelIntensity: 0.85,
    brandPanelOpacity: 0.34,
    headerIntensity: 0.68,
    duration: FitTrackMotion.ambientDrift,
    showHeaderMotion: true,
    swapParticlePolarity: false,
  );

  /// Visually continuous, slightly calmer registration preset for longer forms.
  static const register = AuthMotionConfig(
    primaryStyle: FitTrackAmbientStyle.animatedGradient,
    secondaryStyle: FitTrackAmbientStyle.floatingParticles,
    backdropIntensity: 0.66,
    backdropOpacity: 0.26,
    brandPanelIntensity: 0.78,
    brandPanelOpacity: 0.31,
    headerIntensity: 0.60,
    duration: Duration(seconds: 15),
    showHeaderMotion: true,
    swapParticlePolarity: true,
  );

  /// Calm, clearly visible recovery preset aligned with Login and Register.
  static const recovery = AuthMotionConfig(
    primaryStyle: FitTrackAmbientStyle.animatedGradient,
    secondaryStyle: FitTrackAmbientStyle.floatingParticles,
    backdropIntensity: 0.60,
    backdropOpacity: 0.24,
    brandPanelIntensity: 0.72,
    brandPanelOpacity: 0.28,
    headerIntensity: 0.54,
    duration: Duration(seconds: 16),
    showHeaderMotion: true,
    swapParticlePolarity: false,
  );
}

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
    this.motionConfig,
    this.animateContent = true,
    this.footerVisible,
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
  final AuthMotionConfig? motionConfig;
  final bool animateContent;
  final bool? footerVisible;

  static const _desktopBreakpoint = 960.0;
  static const _desktopContentWidth = 1040.0;

  @override
  Widget build(BuildContext context) {
    final Widget scrollBody = SafeArea(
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
                child: wide ? _desktopLayout(context) : _mobileLayout(context),
              ),
            ),
          );
        },
      ),
    );

    final config = motionConfig;
    if (config == null) {
      return Scaffold(appBar: appBar, body: scrollBody);
    }

    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final brand = context.brandColors;
    final accentColor = config.swapParticlePolarity
        ? (isDark ? AppColors.darkDataBlue : AppColors.dataBlue)
        : (isDark ? brand.electricLime : AppColors.dataBlue);
    final secondaryAccent = config.swapParticlePolarity
        ? (isDark ? brand.electricLime : AppColors.lightLimeAccent)
        : (isDark ? AppColors.darkDataBlue : AppColors.lightLimeAccent);
    final gradientColors = isDark
        ? [
            AppColors.midnightNavy.withValues(alpha: 0.72),
            AppColors.darkSurfaceElevated.withValues(alpha: 0.48),
            brand.electricLime.withValues(alpha: 0.14),
          ]
        : [
            AppColors.lightSurfaceRaised.withValues(alpha: 0.72),
            AppColors.dataBlue.withValues(alpha: 0.18),
            AppColors.lightLimeAccent.withValues(alpha: 0.12),
          ];

    return Scaffold(
      appBar: appBar,
      body: AmbientMotionHost(
        duration: config.duration,
        isolateRepaint: false,
        child: SizedBox.expand(
          child: FitTrackAmbientBackdrop(
            primaryStyle: config.primaryStyle,
            secondaryStyle: config.secondaryStyle,
            accentColor: accentColor,
            secondaryAccentColor: secondaryAccent,
            gradientColors: gradientColors,
            intensity: config.backdropIntensity,
            opacity: config.backdropOpacity,
            child: AuthEntranceHost(child: scrollBody),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    final header = SectionHeader(
      title: title,
      subtitle: subtitle,
      prominent: true,
    );
    if (motionConfig == null) {
      return header;
    }
    return AuthEntranceItem(
      begin: 0.10,
      end: 0.78,
      curve: FitTrackMotion.standard,
      offsetY: 10.0,
      child: AuthAnimatedStateSwitch(
        duration: const Duration(milliseconds: 220),
        exitDuration: FitTrackMotion.fast,
        offsetY: 4.0,
        animateSize: false,
        alignment: AlignmentDirectional.topStart,
        child: KeyedSubtree(
          key: ValueKey<String>('$title|$subtitle'),
          child: header,
        ),
      ),
    );
  }

  Widget _buildContent() {
    if (motionConfig == null || !animateContent) {
      return content;
    }
    return AuthEntranceItem(
      begin: 0.18,
      end: 0.94,
      curve: FitTrackMotion.standard,
      offsetY: 14.0,
      child: content,
    );
  }

  Widget? _buildFooter() {
    final footerWidget = footer;
    if (footerWidget == null) {
      return null;
    }
    if (motionConfig == null) {
      return Padding(
        padding: const EdgeInsets.only(top: AppSpacing.lg),
        child: footerWidget,
      );
    }
    final footerContent = Padding(
      padding: const EdgeInsets.only(top: AppSpacing.lg),
      child: AuthEntranceItem(
        begin: 0.28,
        end: 1.0,
        curve: FitTrackMotion.standard,
        offsetY: 12.0,
        child: footerWidget,
      ),
    );
    final visibility = footerVisible;
    if (visibility == null) {
      return footerContent;
    }
    return AuthAnimatedVisibility(visible: visibility, child: footerContent);
  }

  Widget _mobileLayout(BuildContext context) {
    final headerWidget =
        brandHeader ??
        AuthBrandHeader(
          compact: compactBrandHeader,
          showAmbientMotion: motionConfig?.showHeaderMotion ?? false,
          ambientIntensity:
              motionConfig?.headerIntensity ??
              FitTrackMotion.subtleAmbientIntensity,
        );
    final footerSection = _buildFooter();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (motionConfig != null)
          AuthEntranceItem(
            begin: 0.0,
            end: 0.72,
            curve: FitTrackMotion.standard,
            offsetY: 14.0,
            child: headerWidget,
          )
        else
          headerWidget,
        const SizedBox(height: AppSpacing.lg),
        _buildHeader(context),
        const SizedBox(height: AppSpacing.lg),
        _buildContent(),
        ?footerSection,
      ],
    );
  }

  Widget _desktopLayout(BuildContext context) {
    final panelWidget =
        brandPanel ?? _AuthBrandPanel(motionConfig: motionConfig);
    final footerSection = _buildFooter();
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 5,
          child: Padding(
            padding: const EdgeInsetsDirectional.only(end: AppSpacing.xl),
            child: motionConfig != null
                ? AuthEntranceItem(
                    begin: 0.0,
                    end: 0.72,
                    curve: FitTrackMotion.standard,
                    offsetY: 14.0,
                    child: panelWidget,
                  )
                : panelWidget,
          ),
        ),
        Expanded(
          flex: 6,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildHeader(context),
              const SizedBox(height: AppSpacing.lg),
              _buildContent(),
              ?footerSection,
            ],
          ),
        ),
      ],
    );
  }
}

class _AuthBrandPanel extends StatelessWidget {
  const _AuthBrandPanel({this.motionConfig});

  final AuthMotionConfig? motionConfig;

  static const _minHeight = 520.0;
  static const _logoSize = 56.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final brand = context.brandColors;
    final isDark = theme.brightness == Brightness.dark;
    final sharedProgress = motionConfig != null
        ? AmbientMotionScope.maybeProgressOf(context)
        : null;

    final Widget panelContent = Align(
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
    );

    final config = motionConfig;
    return Container(
      key: const Key('auth_brand_panel'),
      constraints: const BoxConstraints(minHeight: _minHeight),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: brand.surface,
        borderRadius: BorderRadius.circular(AppRadii.hero),
        border: isDark ? Border.all(color: AppColors.darkOutlineVariant) : null,
      ),
      child: config != null && sharedProgress != null
          ? ConstrainedBox(
              constraints: const BoxConstraints(minHeight: _minHeight),
              child: FitTrackAmbientBackdrop(
                primaryStyle: config.primaryStyle,
                secondaryStyle: config.secondaryStyle,
                progress: sharedProgress,
                accentColor: config.swapParticlePolarity
                    ? AppColors.darkDataBlue
                    : brand.electricLime,
                secondaryAccentColor: config.swapParticlePolarity
                    ? brand.electricLime
                    : AppColors.darkDataBlue,
                gradientColors: [
                  AppColors.midnightNavy.withValues(alpha: 0.75),
                  AppColors.darkSurfaceElevated.withValues(alpha: 0.60),
                  brand.electricLime.withValues(alpha: 0.22),
                ],
                intensity: config.brandPanelIntensity,
                opacity: config.brandPanelOpacity,
                padding: const EdgeInsets.all(AppSpacing.xl),
                child: panelContent,
              ),
            )
          : Padding(
              padding: const EdgeInsets.all(AppSpacing.xl),
              child: panelContent,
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
