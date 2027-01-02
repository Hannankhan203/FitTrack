import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_brand_colors.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_iconography.dart';
import '../domain/exercise.dart';
import '../domain/muscle_group.dart';
import 'muscle_anatomy_mapping.dart';

/// Normalized logical canvas size used for all anatomical silhouette and
/// muscle-region paths.
const Size anatomyCanvasSize = Size(200, 360);

/// Offline-first, interactive front/back 2D muscle anatomy map rendered with
/// Flutter [CustomPainter].
///
/// Highlights primary and secondary canonical [MuscleGroup] involvement,
/// supports switching between front and back body views, and allows tapping
/// any muscle region to identify its canonical muscle name and role.
class MuscleAnatomyMap extends StatefulWidget {
  const MuscleAnatomyMap({
    required this.anatomy,
    this.initialView,
    this.onRegionSelected,
    super.key,
  });

  factory MuscleAnatomyMap.forExercise({
    required Exercise exercise,
    AnatomyViewSide? initialView,
    ValueChanged<AnatomyRegionInspection?>? onRegionSelected,
    Key? key,
  }) => MuscleAnatomyMap(
    key: key,
    anatomy: ResolvedExerciseAnatomy.fromExercise(exercise),
    initialView: initialView,
    onRegionSelected: onRegionSelected,
  );

  final ResolvedExerciseAnatomy anatomy;
  final AnatomyViewSide? initialView;
  final ValueChanged<AnatomyRegionInspection?>? onRegionSelected;

  @override
  State<MuscleAnatomyMap> createState() => _MuscleAnatomyMapState();
}

class _MuscleAnatomyMapState extends State<MuscleAnatomyMap> {
  late AnatomyViewSide _view;
  AnatomyRegionId? _selectedRegion;

  @override
  void initState() {
    super.initState();
    _view = widget.initialView ?? widget.anatomy.defaultView;
  }

  @override
  void didUpdateWidget(covariant MuscleAnatomyMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.anatomy.primaryMuscles != widget.anatomy.primaryMuscles ||
        oldWidget.anatomy.secondaryMuscles != widget.anatomy.secondaryMuscles ||
        oldWidget.initialView != widget.initialView) {
      _view = widget.initialView ?? widget.anatomy.defaultView;
      _selectedRegion = null;
    }
  }

  void _setView(AnatomyViewSide nextView) {
    if (_view == nextView) return;
    setState(() {
      _view = nextView;
      _selectedRegion = null;
    });
    widget.onRegionSelected?.call(null);
  }

  void _handleCanvasTap(Offset localPosition, Size renderedSize) {
    final normalized = Offset(
      localPosition.dx * (anatomyCanvasSize.width / renderedSize.width),
      localPosition.dy * (anatomyCanvasSize.height / renderedSize.height),
    );
    final hit = hitTestAnatomyRegion(_view, normalized);
    setState(() {
      if (hit == null) {
        _selectedRegion = null;
      } else if (_selectedRegion == hit) {
        _selectedRegion = null;
      } else {
        _selectedRegion = hit;
      }
    });
    final inspection = _selectedRegion == null
        ? null
        : widget.anatomy.inspectRegion(_selectedRegion!);
    widget.onRegionSelected?.call(inspection);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final brand =
        theme.extension<AppBrandColors>() ??
        (isDark ? AppBrandColors.dark : AppBrandColors.light);

    // High-contrast athletic palette grounded in FitTrack's Midnight Navy and
    // Electric Lime design system.
    const canvasBackground = AppColors.midnightNavy;
    final primaryFill = brand.electricLime;
    const secondaryFill = AppColors.darkDataBlue;
    const neutralMuscleFill = Color(0xFF233554);
    const neutralMuscleStroke = Color(0xFF3E567D);
    const silhouetteFill = Color(0xFF17253D);
    const silhouetteStroke = Color(0xFF334B72);
    const selectedOutline = Colors.white;

    final oppositeView = _view == AnatomyViewSide.front
        ? AnatomyViewSide.back
        : AnatomyViewSide.front;
    final oppositeHasHighlights = widget.anatomy.hasHighlightsOn(oppositeView);
    final selectedInspection = _selectedRegion == null
        ? null
        : widget.anatomy.inspectRegion(_selectedRegion!);

    return Column(
      key: const Key('muscle_anatomy_map'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Front / Back view toggle
        LayoutBuilder(
          builder: (context, constraints) {
            final textScale = math.max(
              1.0,
              MediaQuery.textScalerOf(context).scale(14) / 14,
            );
            final compact =
                constraints.maxWidth < math.max(300.0, 140.0 * textScale + 60.0);
            return Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _AnatomyViewToggle(
                  selectedView: _view,
                  hasFrontHighlights: widget.anatomy.hasFrontHighlights,
                  hasBackHighlights: widget.anatomy.hasBackHighlights,
                  compact: compact,
                  onChanged: _setView,
                ),
                _AnatomyLegend(
                  primaryColor: primaryFill,
                  secondaryColor: secondaryFill,
                ),
              ],
            );
          },
        ),
        const SizedBox(height: AppSpacing.sm),
        // Interactive stylized 2D vector figure
        DecoratedBox(
          decoration: BoxDecoration(
            color: canvasBackground,
            borderRadius: BorderRadius.circular(AppRadii.control),
            border: Border.all(
              color: isDark
                  ? colors.outlineVariant.withValues(alpha: 0.7)
                  : AppColors.midnightNavy,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.md,
            ),
            child: Column(
              children: [
                LayoutBuilder(
                  builder: (context, constraints) {
                    final maxWidth = math.min(constraints.maxWidth, 230.0);
                    final width = math.max(140.0, maxWidth);
                    final height =
                        width *
                        (anatomyCanvasSize.height / anatomyCanvasSize.width);
                    final renderedSize = Size(width, height);
                    return Center(
                      child: Semantics(
                        key: const Key('anatomy_canvas_semantics'),
                        container: true,
                        button: true,
                        label:
                            '${widget.anatomy.describeViewForSemantics(_view)} Tap a muscle region to identify it.',
                        child: GestureDetector(
                          key: const Key('anatomy_canvas_tap_target'),
                          behavior: HitTestBehavior.opaque,
                          onTapUp: (details) => _handleCanvasTap(
                            details.localPosition,
                            renderedSize,
                          ),
                          child: SizedBox(
                            width: renderedSize.width,
                            height: renderedSize.height,
                            child: CustomPaint(
                              key: Key('anatomy_painter_${_view.name}'),
                              size: renderedSize,
                              painter: MuscleAnatomyPainter(
                                view: _view,
                                regionRoles: widget.anatomy.regionRoles,
                                selectedRegion: _selectedRegion,
                                primaryColor: primaryFill,
                                secondaryColor: secondaryFill,
                                neutralFillColor: neutralMuscleFill,
                                neutralStrokeColor: neutralMuscleStroke,
                                silhouetteFillColor: silhouetteFill,
                                silhouetteStrokeColor: silhouetteStroke,
                                selectedOutlineColor: selectedOutline,
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
                if (oppositeHasHighlights) ...[
                  const SizedBox(height: AppSpacing.xs),
                  TextButton.icon(
                    key: const Key('anatomy_switch_opposite_hint'),
                    style: TextButton.styleFrom(
                      foregroundColor: Colors.white.withValues(alpha: 0.9),
                      minimumSize: const Size(
                        AppSizes.minimumTapTarget,
                        AppSizes.minimumTapTarget,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.sm,
                      ),
                      tapTargetSize: MaterialTapTargetSize.padded,
                    ),
                    onPressed: () => _setView(oppositeView),
                    icon: const ExcludeSemantics(
                      child: Icon(
                        Icons.flip_camera_android_outlined,
                        size: AppIconSizes.small,
                      ),
                    ),
                    label: Text(
                      oppositeView == AnatomyViewSide.back
                          ? 'Also highlights muscles on Back view'
                          : 'Also highlights muscles on Front view',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        // Selected region inspector (live region for accessibility)
        Semantics(
          liveRegion: true,
          container: true,
          child: _AnatomyInspectionBanner(
            inspection: selectedInspection,
            primaryColor: primaryFill,
            secondaryColor: secondaryFill,
            onClear: _selectedRegion == null
                ? null
                : () {
                    setState(() => _selectedRegion = null);
                    widget.onRegionSelected?.call(null);
                  },
          ),
        ),
        if (widget.anatomy.deepMusclesInvolved.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.xs),
          _AnatomyFootnote(
            key: const Key('anatomy_deep_muscle_note'),
            icon: Icons.layers_outlined,
            text:
                'Includes deep or stabilizing muscles shown in their approximate anatomical area.',
          ),
        ],
        if (widget.anatomy.unmappedLabels.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.xs),
          _AnatomyFootnote(
            key: const Key('anatomy_unmapped_muscles_note'),
            icon: Icons.info_outline,
            text:
                'Additional listed labels not mapped to the diagram: ${widget.anatomy.unmappedLabels.join(', ')}.',
          ),
        ],
      ],
    );
  }
}

class _AnatomyViewToggle extends StatelessWidget {
  const _AnatomyViewToggle({
    required this.selectedView,
    required this.hasFrontHighlights,
    required this.hasBackHighlights,
    required this.compact,
    required this.onChanged,
  });

  final AnatomyViewSide selectedView;
  final bool hasFrontHighlights;
  final bool hasBackHighlights;
  final bool compact;
  final ValueChanged<AnatomyViewSide> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    Widget buildButton({
      required Key key,
      required AnatomyViewSide view,
      required String label,
      required bool hasHighlights,
    }) {
      final isSelected = selectedView == view;
      return Semantics(
        button: true,
        selected: isSelected,
        label: hasHighlights
            ? '$label view, has highlighted muscles'
            : '$label view',
        child: ChoiceChip(
          key: key,
          selected: isSelected,
          showCheckmark: false,
          label: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(child: Text(label)),
              if (hasHighlights) ...[
                const SizedBox(width: AppSpacing.xs),
                ExcludeSemantics(
                  child: Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: isSelected
                          ? colors.onSecondaryContainer
                          : colors.primary,
                    ),
                  ),
                ),
              ],
            ],
          ),
          onSelected: (_) => onChanged(view),
        ),
      );
    }

    return Wrap(
      spacing: AppSpacing.xs,
      runSpacing: AppSpacing.xs,
      children: [
        buildButton(
          key: const Key('anatomy_view_front'),
          view: AnatomyViewSide.front,
          label: compact ? 'Front' : 'Front view',
          hasHighlights: hasFrontHighlights,
        ),
        buildButton(
          key: const Key('anatomy_view_back'),
          view: AnatomyViewSide.back,
          label: compact ? 'Back' : 'Back view',
          hasHighlights: hasBackHighlights,
        ),
      ],
    );
  }
}

class _AnatomyLegend extends StatelessWidget {
  const _AnatomyLegend({
    required this.primaryColor,
    required this.secondaryColor,
  });

  final Color primaryColor;
  final Color secondaryColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textStyle = theme.textTheme.labelMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Wrap(
      key: const Key('anatomy_legend'),
      spacing: AppSpacing.md,
      runSpacing: AppSpacing.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        _LegendSwatch(
          color: primaryColor,
          label: 'Primary',
          striped: false,
          textStyle: textStyle,
        ),
        _LegendSwatch(
          color: secondaryColor,
          label: 'Secondary',
          striped: true,
          textStyle: textStyle,
        ),
      ],
    );
  }
}

class _LegendSwatch extends StatelessWidget {
  const _LegendSwatch({
    required this.color,
    required this.label,
    required this.striped,
    required this.textStyle,
  });

  final Color color;
  final String label;
  final bool striped;
  final TextStyle? textStyle;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ExcludeSemantics(
          child: Container(
            width: 14,
            height: 14,
            decoration: BoxDecoration(
              color: AppColors.midnightNavy,
              borderRadius: BorderRadius.circular(4),
              border: Border.all(
                color: color,
                width: striped ? 1.2 : 1.5,
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: CustomPaint(
                painter: _SwatchPainter(color: color, striped: striped),
              ),
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.xs),
        Flexible(child: Text(label, style: textStyle)),
      ],
    );
  }
}

class _SwatchPainter extends CustomPainter {
  const _SwatchPainter({required this.color, required this.striped});

  final Color color;
  final bool striped;

  @override
  void paint(Canvas canvas, Size size) {
    final fillPaint = Paint()
      ..color = color.withValues(alpha: striped ? 0.52 : 0.88)
      ..style = PaintingStyle.fill;
    canvas.drawRect(Offset.zero & size, fillPaint);
    if (striped) {
      final linePaint = Paint()
        ..color = Colors.white.withValues(alpha: 0.45)
        ..strokeWidth = 1.2;
      for (double offset = -size.height; offset < size.width + size.height; offset += 5) {
        canvas.drawLine(
          Offset(offset, size.height),
          Offset(offset + size.height, 0),
          linePaint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SwatchPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.striped != striped;
}

class _AnatomyInspectionBanner extends StatelessWidget {
  const _AnatomyInspectionBanner({
    required this.inspection,
    required this.primaryColor,
    required this.secondaryColor,
    this.onClear,
  });

  final AnatomyRegionInspection? inspection;
  final Color primaryColor;
  final Color secondaryColor;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final current = inspection;

    if (current == null) {
      return DecoratedBox(
        key: const Key('anatomy_inspection_hint'),
        decoration: BoxDecoration(
          color: colors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(AppRadii.control),
          border: Border.all(
            color: colors.outlineVariant.withValues(alpha: 0.7),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          child: Row(
            children: [
              ExcludeSemantics(
                child: Icon(
                  Icons.touch_app_outlined,
                  size: AppIconSizes.small,
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  'Tap a muscle region to identify it.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final roleLabel = switch (current.role) {
      MuscleRole.primary => 'Primary muscle',
      MuscleRole.secondary => 'Secondary muscle',
      null => 'Not targeted',
    };
    final indicatorColor = switch (current.role) {
      MuscleRole.primary => primaryColor,
      MuscleRole.secondary => secondaryColor,
      null => colors.outline,
    };

    return DecoratedBox(
      key: const Key('anatomy_selection_callout'),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(AppRadii.control),
        border: Border.all(
          color: current.role == null ? colors.outlineVariant : colors.primary,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(
              child: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: indicatorColor,
                    border: Border.all(color: AppColors.midnightNavy, width: 1),
                  ),
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    current.muscle.displayName,
                    key: const Key('anatomy_selected_muscle_name'),
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    current.isDeepOrSupporting
                        ? '$roleLabel · Deep/stabilizing region'
                        : roleLabel,
                    key: const Key('anatomy_selected_muscle_role'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            if (onClear != null)
              IconButton(
                key: const Key('anatomy_clear_selection'),
                tooltip: 'Clear selected muscle',
                constraints: const BoxConstraints(
                  minWidth: AppSizes.minimumTapTarget,
                  minHeight: AppSizes.minimumTapTarget,
                ),
                onPressed: onClear,
                icon: const Icon(Icons.close, size: AppIconSizes.small),
              ),
          ],
        ),
      ),
    );
  }
}

class _AnatomyFootnote extends StatelessWidget {
  const _AnatomyFootnote({
    required this.icon,
    required this.text,
    super.key,
  });

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ExcludeSemantics(
          child: Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(
              icon,
              size: AppIconSizes.small,
              color: colors.onSurfaceVariant,
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.xs),
        Expanded(
          child: Text(
            text,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}

/// Returns the hit-tested [AnatomyRegionId] at [normalizedPoint] in the
/// `200 × 360` anatomy coordinate space for [view], or `null` if outside
/// all regions.
AnatomyRegionId? hitTestAnatomyRegion(
  AnatomyViewSide view,
  Offset normalizedPoint,
) {
  final regions = _regionsForView(view);
  // Test in reverse draw order so smaller/foreground regions win over broader ones.
  for (var i = regions.length - 1; i >= 0; i--) {
    final entry = regions[i];
    for (final path in entry.paths) {
      if (path.contains(normalizedPoint)) {
        return entry.id;
      }
    }
  }
  return null;
}

/// Returns the representative normalized tap point (`200 × 360` coordinate
/// space) inside [region], useful for deterministic widget tests and focus
/// indicators.
Offset anatomyRegionTapCenter(AnatomyRegionId region) {
  final entry = _regionsForView(
    region.view,
  ).firstWhere((item) => item.id == region);
  return entry.paths.first.getBounds().center;
}

/// CustomPainter rendering the stylized front or back human figure and
/// color-coded primary/secondary muscle regions.
class MuscleAnatomyPainter extends CustomPainter {
  const MuscleAnatomyPainter({
    required this.view,
    required this.regionRoles,
    required this.selectedRegion,
    required this.primaryColor,
    required this.secondaryColor,
    required this.neutralFillColor,
    required this.neutralStrokeColor,
    required this.silhouetteFillColor,
    required this.silhouetteStrokeColor,
    required this.selectedOutlineColor,
  });

  final AnatomyViewSide view;
  final Map<AnatomyRegionId, MuscleRole> regionRoles;
  final AnatomyRegionId? selectedRegion;
  final Color primaryColor;
  final Color secondaryColor;
  final Color neutralFillColor;
  final Color neutralStrokeColor;
  final Color silhouetteFillColor;
  final Color silhouetteStrokeColor;
  final Color selectedOutlineColor;

  @override
  void paint(Canvas canvas, Size size) {
    final scaleX = size.width / anatomyCanvasSize.width;
    final scaleY = size.height / anatomyCanvasSize.height;
    canvas.save();
    canvas.scale(scaleX, scaleY);

    // 1. Base silhouette (head, neck, torso, limbs, hands, feet)
    final silhouetteFill = Paint()
      ..color = silhouetteFillColor
      ..style = PaintingStyle.fill;
    final silhouetteStroke = Paint()
      ..color = silhouetteStrokeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeJoin = StrokeJoin.round;

    for (final path in _baseSilhouettePaths) {
      canvas.drawPath(path, silhouetteFill);
      canvas.drawPath(path, silhouetteStroke);
    }

    // Centerline anatomy guide (subtle)
    final guidePaint = Paint()
      ..color = silhouetteStrokeColor.withValues(alpha: 0.35)
      ..strokeWidth = 0.8;
    canvas.drawLine(const Offset(100, 56), const Offset(100, 178), guidePaint);

    // 2. Muscle regions
    final regions = _regionsForView(view);
    for (final entry in regions) {
      final role = regionRoles[entry.id];
      final isSelected = selectedRegion == entry.id;
      final fillPaint = Paint()..style = PaintingStyle.fill;
      final strokePaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round;

      switch (role) {
        case MuscleRole.primary:
          fillPaint.color = primaryColor.withValues(alpha: 0.84);
          strokePaint
            ..color = primaryColor
            ..strokeWidth = 1.5;
        case MuscleRole.secondary:
          fillPaint.color = secondaryColor.withValues(alpha: 0.48);
          strokePaint
            ..color = secondaryColor.withValues(alpha: 0.95)
            ..strokeWidth = 1.2;
        case null:
          fillPaint.color = neutralFillColor;
          strokePaint
            ..color = neutralStrokeColor.withValues(alpha: 0.72)
            ..strokeWidth = 0.9;
      }

      for (final path in entry.paths) {
        canvas.drawPath(path, fillPaint);

        // Add subtle diagonal stripe overlay for secondary muscles so primary
        // and secondary involvement remain distinguishable without color alone.
        if (role == MuscleRole.secondary) {
          canvas.save();
          canvas.clipPath(path);
          final bounds = path.getBounds();
          final hatchPaint = Paint()
            ..color = Colors.white.withValues(alpha: 0.28)
            ..strokeWidth = 1.0;
          final span = bounds.width + bounds.height;
          for (double d = -bounds.height; d <= span; d += 6.0) {
            canvas.drawLine(
              Offset(bounds.left + d, bounds.bottom),
              Offset(bounds.left + d + bounds.height, bounds.top),
              hatchPaint,
            );
          }
          canvas.restore();
        }

        canvas.drawPath(path, strokePaint);

        if (isSelected) {
          final selectionPaint = Paint()
            ..color = selectedOutlineColor
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.2
            ..strokeJoin = StrokeJoin.round;
          canvas.drawPath(path, selectionPaint);
        }
      }
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant MuscleAnatomyPainter oldDelegate) =>
      oldDelegate.view != view ||
      oldDelegate.selectedRegion != selectedRegion ||
      oldDelegate.primaryColor != primaryColor ||
      oldDelegate.secondaryColor != secondaryColor ||
      !_sameRoleMap(oldDelegate.regionRoles, regionRoles);

  bool _sameRoleMap(
    Map<AnatomyRegionId, MuscleRole> a,
    Map<AnatomyRegionId, MuscleRole> b,
  ) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (final entry in a.entries) {
      if (b[entry.key] != entry.value) return false;
    }
    return true;
  }
}

final class _AnatomyRegionGeometry {
  const _AnatomyRegionGeometry({required this.id, required this.paths});

  final AnatomyRegionId id;
  final List<Path> paths;
}

List<Path> _bilateralPolygon(List<Offset> leftPoints) => [
  _polygon(leftPoints),
  _polygon([
    for (final point in leftPoints)
      Offset(anatomyCanvasSize.width - point.dx, point.dy),
  ]),
];

Path _polygon(List<Offset> points) {
  final path = Path()..moveTo(points.first.dx, points.first.dy);
  for (var i = 1; i < points.length; i++) {
    path.lineTo(points[i].dx, points[i].dy);
  }
  path.close();
  return path;
}

Path _ovalRect(double left, double top, double width, double height) =>
    Path()..addOval(Rect.fromLTWH(left, top, width, height));

Path _roundedRect(
  double left,
  double top,
  double width,
  double height,
  double radius,
) =>
    Path()..addRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(left, top, width, height),
        Radius.circular(radius),
      ),
    );

final List<Path> _baseSilhouettePaths = List<Path>.unmodifiable([
  // Head
  _ovalRect(84, 10, 32, 36),
  // Neck
  _roundedRect(91, 44, 18, 16, 4),
  // Torso & Pelvis
  _polygon(const [
    Offset(66, 60),
    Offset(134, 60),
    Offset(142, 76),
    Offset(132, 126),
    Offset(128, 166),
    Offset(133, 186),
    Offset(100, 198),
    Offset(67, 186),
    Offset(72, 166),
    Offset(68, 126),
    Offset(58, 76),
  ]),
  // Arms (upper arm, forearm, hand)
  ..._bilateralPolygon(const [
    Offset(66, 62),
    Offset(52, 68),
    Offset(42, 104),
    Offset(34, 148),
    Offset(28, 182),
    Offset(38, 192),
    Offset(46, 178),
    Offset(54, 142),
    Offset(60, 106),
    Offset(68, 86),
  ]),
  // Legs (thigh, knee, lower leg, foot)
  ..._bilateralPolygon(const [
    Offset(68, 184),
    Offset(98, 194),
    Offset(95, 256),
    Offset(92, 322),
    Offset(95, 342),
    Offset(70, 348),
    Offset(66, 338),
    Offset(73, 322),
    Offset(68, 258),
    Offset(64, 206),
  ]),
]);

final List<_AnatomyRegionGeometry> _frontRegions = List.unmodifiable([
  // Upper chest (clavicular band)
  _AnatomyRegionGeometry(
    id: AnatomyRegionId.upperChest,
    paths: _bilateralPolygon(const [
      Offset(70, 64),
      Offset(98, 63),
      Offset(98, 75),
      Offset(67, 77),
    ]),
  ),
  // Main chest (pectorals)
  _AnatomyRegionGeometry(
    id: AnatomyRegionId.chest,
    paths: _bilateralPolygon(const [
      Offset(67, 78),
      Offset(98, 76),
      Offset(98, 102),
      Offset(82, 104),
      Offset(67, 96),
    ]),
  ),
  // Anterior deltoids
  _AnatomyRegionGeometry(
    id: AnatomyRegionId.anteriorDeltoids,
    paths: _bilateralPolygon(const [
      Offset(56, 67),
      Offset(68, 63),
      Offset(66, 86),
      Offset(55, 86),
    ]),
  ),
  // Lateral deltoids (outer cap)
  _AnatomyRegionGeometry(
    id: AnatomyRegionId.lateralDeltoidsFront,
    paths: _bilateralPolygon(const [
      Offset(50, 72),
      Offset(57, 67),
      Offset(55, 92),
      Offset(46, 89),
    ]),
  ),
  // Biceps
  _AnatomyRegionGeometry(
    id: AnatomyRegionId.biceps,
    paths: _bilateralPolygon(const [
      Offset(51, 91),
      Offset(62, 90),
      Offset(57, 126),
      Offset(46, 122),
    ]),
  ),
  // Brachialis (deep/lateral lower upper arm)
  _AnatomyRegionGeometry(
    id: AnatomyRegionId.brachialis,
    paths: _bilateralPolygon(const [
      Offset(45, 108),
      Offset(51, 108),
      Offset(47, 130),
      Offset(41, 127),
    ]),
  ),
  // Brachioradialis (upper outer forearm)
  _AnatomyRegionGeometry(
    id: AnatomyRegionId.brachioradialisFront,
    paths: _bilateralPolygon(const [
      Offset(41, 130),
      Offset(49, 130),
      Offset(43, 158),
      Offset(35, 154),
    ]),
  ),
  // Forearm flexors (inner forearm)
  _AnatomyRegionGeometry(
    id: AnatomyRegionId.forearmFlexors,
    paths: _bilateralPolygon(const [
      Offset(49, 131),
      Offset(56, 134),
      Offset(47, 174),
      Offset(38, 172),
      Offset(43, 158),
    ]),
  ),
  // Core (central abdominals)
  _AnatomyRegionGeometry(
    id: AnatomyRegionId.core,
    paths: [
      _roundedRect(84, 106, 32, 66, 6),
    ],
  ),
  // Obliques (lateral waist)
  _AnatomyRegionGeometry(
    id: AnatomyRegionId.obliques,
    paths: _bilateralPolygon(const [
      Offset(70, 104),
      Offset(83, 108),
      Offset(82, 162),
      Offset(71, 160),
    ]),
  ),
  // Hip flexors (upper anterior hip crease — deep/supporting)
  _AnatomyRegionGeometry(
    id: AnatomyRegionId.hipFlexors,
    paths: _bilateralPolygon(const [
      Offset(71, 164),
      Offset(87, 172),
      Offset(83, 187),
      Offset(68, 180),
    ]),
  ),
  // Quadriceps (front thighs)
  _AnatomyRegionGeometry(
    id: AnatomyRegionId.quadriceps,
    paths: _bilateralPolygon(const [
      Offset(67, 186),
      Offset(84, 190),
      Offset(86, 254),
      Offset(70, 254),
      Offset(65, 214),
    ]),
  ),
  // Adductors (inner thighs)
  _AnatomyRegionGeometry(
    id: AnatomyRegionId.adductors,
    paths: _bilateralPolygon(const [
      Offset(85, 192),
      Offset(97, 196),
      Offset(94, 246),
      Offset(86, 246),
    ]),
  ),
  // Foot stabilizers (ankle / foot area — deep/supporting)
  _AnatomyRegionGeometry(
    id: AnatomyRegionId.footStabilizersFront,
    paths: _bilateralPolygon(const [
      Offset(73, 320),
      Offset(92, 320),
      Offset(94, 344),
      Offset(69, 346),
    ]),
  ),
]);

final List<_AnatomyRegionGeometry> _backRegions = List.unmodifiable([
  // Upper trapezius (neck-to-shoulder slope)
  _AnatomyRegionGeometry(
    id: AnatomyRegionId.upperTrapezius,
    paths: _bilateralPolygon(const [
      Offset(92, 54),
      Offset(100, 54),
      Offset(100, 72),
      Offset(68, 66),
      Offset(74, 59),
    ]),
  ),
  // Rear deltoids (posterior shoulder caps)
  _AnatomyRegionGeometry(
    id: AnatomyRegionId.posteriorDeltoids,
    paths: _bilateralPolygon(const [
      Offset(56, 67),
      Offset(68, 65),
      Offset(68, 86),
      Offset(56, 86),
    ]),
  ),
  // Lateral deltoids (outer cap)
  _AnatomyRegionGeometry(
    id: AnatomyRegionId.lateralDeltoidsBack,
    paths: _bilateralPolygon(const [
      Offset(50, 72),
      Offset(57, 67),
      Offset(55, 92),
      Offset(46, 89),
    ]),
  ),
  // Rotator cuff (deep posterior scapular stabilizer region)
  _AnatomyRegionGeometry(
    id: AnatomyRegionId.rotatorCuff,
    paths: _bilateralPolygon(const [
      Offset(68, 70),
      Offset(81, 74),
      Offset(79, 88),
      Offset(67, 86),
    ]),
  ),
  // Upper back (rhomboids / middle traps)
  _AnatomyRegionGeometry(
    id: AnatomyRegionId.upperBack,
    paths: _bilateralPolygon(const [
      Offset(82, 72),
      Offset(99, 72),
      Offset(99, 98),
      Offset(79, 94),
    ]),
  ),
  // Mid back (lower traps / thoracic spine zone)
  _AnatomyRegionGeometry(
    id: AnatomyRegionId.midBack,
    paths: _bilateralPolygon(const [
      Offset(80, 99),
      Offset(99, 99),
      Offset(99, 128),
      Offset(82, 124),
    ]),
  ),
  // Lats (lateral back wings)
  _AnatomyRegionGeometry(
    id: AnatomyRegionId.lats,
    paths: _bilateralPolygon(const [
      Offset(65, 89),
      Offset(80, 96),
      Offset(82, 138),
      Offset(71, 140),
      Offset(65, 114),
    ]),
  ),
  // Erector spinae / Lower back
  _AnatomyRegionGeometry(
    id: AnatomyRegionId.erectorSpinae,
    paths: _bilateralPolygon(const [
      Offset(76, 130),
      Offset(99, 130),
      Offset(99, 166),
      Offset(74, 162),
    ]),
  ),
  // Triceps (posterior upper arm)
  _AnatomyRegionGeometry(
    id: AnatomyRegionId.triceps,
    paths: _bilateralPolygon(const [
      Offset(48, 91),
      Offset(61, 90),
      Offset(56, 128),
      Offset(43, 124),
    ]),
  ),
  // Brachioradialis (upper outer forearm)
  _AnatomyRegionGeometry(
    id: AnatomyRegionId.brachioradialisBack,
    paths: _bilateralPolygon(const [
      Offset(41, 130),
      Offset(49, 130),
      Offset(43, 158),
      Offset(35, 154),
    ]),
  ),
  // Forearm extensors (posterior forearm)
  _AnatomyRegionGeometry(
    id: AnatomyRegionId.forearmExtensors,
    paths: _bilateralPolygon(const [
      Offset(49, 131),
      Offset(56, 134),
      Offset(47, 174),
      Offset(38, 172),
      Offset(43, 158),
    ]),
  ),
  // Glutes
  _AnatomyRegionGeometry(
    id: AnatomyRegionId.glutes,
    paths: _bilateralPolygon(const [
      Offset(71, 164),
      Offset(99, 168),
      Offset(99, 200),
      Offset(70, 198),
      Offset(66, 182),
    ]),
  ),
  // Hamstrings
  _AnatomyRegionGeometry(
    id: AnatomyRegionId.hamstrings,
    paths: _bilateralPolygon(const [
      Offset(69, 201),
      Offset(96, 202),
      Offset(94, 254),
      Offset(70, 254),
    ]),
  ),
  // Gastrocnemius (upper calf)
  _AnatomyRegionGeometry(
    id: AnatomyRegionId.gastrocnemius,
    paths: _bilateralPolygon(const [
      Offset(71, 260),
      Offset(93, 260),
      Offset(92, 294),
      Offset(72, 294),
    ]),
  ),
  // Soleus (lower / deep calf)
  _AnatomyRegionGeometry(
    id: AnatomyRegionId.soleus,
    paths: _bilateralPolygon(const [
      Offset(73, 295),
      Offset(91, 295),
      Offset(90, 319),
      Offset(74, 319),
    ]),
  ),
  // Foot stabilizers (ankle / heel area — deep/supporting)
  _AnatomyRegionGeometry(
    id: AnatomyRegionId.footStabilizersBack,
    paths: _bilateralPolygon(const [
      Offset(73, 320),
      Offset(92, 320),
      Offset(94, 344),
      Offset(69, 346),
    ]),
  ),
]);

List<_AnatomyRegionGeometry> _regionsForView(AnatomyViewSide view) =>
    switch (view) {
      AnatomyViewSide.front => _frontRegions,
      AnatomyViewSide.back => _backRegions,
    };
