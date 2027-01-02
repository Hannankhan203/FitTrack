import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_iconography.dart';
import '../domain/exercise_media.dart';

/// Offline-first, start-to-end movement illustration widget rendered with crisp
/// FitTrack vector geometry (`CustomPainter`).
///
/// Adapts between a side-by-side Start -> Finish card on wider viewports and a
/// stacked layout on narrow screens or enlarged text scales (`320 px` / `2.0x`).
class ExerciseIllustrationView extends StatelessWidget {
  const ExerciseIllustrationView({required this.asset, super.key});

  final ExerciseIllustrationAsset asset;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final startLabel = asset.isStaticHold ? '1. Setup' : '1. Start';
    final endLabel = asset.isStaticHold ? '2. Hold' : '2. Finish';

    return Semantics(
      container: true,
      label:
          '${asset.title} offline movement diagram. $startLabel: ${asset.startCaption} $endLabel: ${asset.endCaption}',
      child: Column(
        key: const Key('exercise_illustration_view'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              DecoratedBox(
                key: const Key('exercise_illustration_offline_badge'),
                decoration: BoxDecoration(
                  color: colors.primaryContainer,
                  borderRadius: BorderRadius.circular(AppRadii.control),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                    vertical: AppSpacing.xs,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ExcludeSemantics(
                        child: Icon(
                          Icons.offline_pin_outlined,
                          size: AppIconSizes.small,
                          color: colors.onPrimaryContainer,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      Flexible(
                        child: Text(
                          'Offline movement diagram',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: colors.onPrimaryContainer,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(AppRadii.control),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                    vertical: AppSpacing.xs,
                  ),
                  child: Text(
                    asset.isStaticHold ? 'Setup -> Hold' : 'Start -> Finish',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          LayoutBuilder(
            builder: (context, constraints) {
              final textScale = math.max(
                1.0,
                MediaQuery.textScalerOf(context).scale(14) / 14,
              );
              final useTwoColumns =
                  constraints.maxWidth >= 340 && textScale < 1.6;
              final startPanel = _MovementPhasePanel(
                key: const Key('exercise_illustration_start_panel'),
                phaseLabel: startLabel,
                caption: asset.startCaption,
                pattern: asset.pattern,
                equipment: asset.equipmentVisual,
                isEndPhase: false,
              );
              final endPanel = _MovementPhasePanel(
                key: const Key('exercise_illustration_end_panel'),
                phaseLabel: endLabel,
                caption: asset.endCaption,
                pattern: asset.pattern,
                equipment: asset.equipmentVisual,
                isEndPhase: true,
              );
              if (!useTwoColumns) {
                return Column(
                  key: const Key('exercise_illustration_stacked'),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    startPanel,
                    const SizedBox(height: AppSpacing.sm),
                    endPanel,
                  ],
                );
              }
              return IntrinsicHeight(
                key: const Key('exercise_illustration_two_column'),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: startPanel),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(child: endPanel),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            '${asset.license.attributionText} · ${asset.license.licenseName}',
            key: const Key('exercise_illustration_attribution'),
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

/// Neutral fallback shown when no verified exercise illustration is available
/// (for example, user-created custom exercises without a bundled diagram).
class ExerciseIllustrationFallback extends StatelessWidget {
  const ExerciseIllustrationFallback({
    required this.exerciseName,
    this.isCustomExercise = false,
    super.key,
  });

  final String exerciseName;
  final bool isCustomExercise;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Semantics(
      container: true,
      label: 'No built-in movement illustration available for $exerciseName.',
      child: DecoratedBox(
        key: const Key('exercise_illustration_fallback'),
        decoration: BoxDecoration(
          color: colors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(AppRadii.control),
          border: Border.all(
            color: colors.outlineVariant.withValues(alpha: 0.6),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ExcludeSemantics(
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(AppRadii.control),
                  ),
                  child: Icon(
                    Icons.fitness_center_outlined,
                    size: AppIconSizes.standard,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'No built-in diagram',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      isCustomExercise
                          ? 'Custom exercises rely on your written steps, muscle anatomy, and any optional local video you attach.'
                          : 'Use the muscle anatomy map and step-by-step instructions below to guide this movement.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MovementPhasePanel extends StatelessWidget {
  const _MovementPhasePanel({
    required this.phaseLabel,
    required this.caption,
    required this.pattern,
    required this.equipment,
    required this.isEndPhase,
    super.key,
  });

  final String phaseLabel;
  final String caption;
  final ExerciseMovementPattern pattern;
  final IllustrationEquipmentVisual equipment;
  final bool isEndPhase;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final badgeBg = isEndPhase
        ? AppColors.electricLime
        : colors.surfaceContainerHighest;
    final badgeFg = isEndPhase
        ? AppColors.darkBackground
        : colors.onSurface;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(AppRadii.control),
        border: Border.all(
          color: colors.outlineVariant.withValues(alpha: 0.6),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: badgeBg,
                  borderRadius: BorderRadius.circular(AppRadii.control),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                    vertical: 3,
                  ),
                  child: Text(
                    phaseLabel,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: badgeFg,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            ClipRRect(
              borderRadius: BorderRadius.circular(AppRadii.control),
              child: AspectRatio(
                aspectRatio: 16 / 10,
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: ExerciseMovementPainter(
                      pattern: pattern,
                      equipment: equipment,
                      isEndPhase: isEndPhase,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              caption,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
                height: 1.35,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Articulated figure joint coordinates in normalized `[0..1]` canvas space.
final class _PoseFrame {
  const _PoseFrame({
    required this.head,
    required this.shoulder,
    required this.hip,
    required this.elbow,
    required this.hand,
    required this.knee,
    required this.foot,
    this.backElbow,
    this.backHand,
    this.backKnee,
    this.backFoot,
    this.arrowFrom,
    this.arrowTo,
  });

  final Offset head;
  final Offset shoulder;
  final Offset hip;
  final Offset elbow;
  final Offset hand;
  final Offset knee;
  final Offset foot;
  final Offset? backElbow;
  final Offset? backHand;
  final Offset? backKnee;
  final Offset? backFoot;
  final Offset? arrowFrom;
  final Offset? arrowTo;
}

/// Draws a clean biomechanical Start or Finish movement frame on FitTrack's
/// Midnight Navy stage with Electric Lime motion cues and equipment geometry.
class ExerciseMovementPainter extends CustomPainter {
  const ExerciseMovementPainter({
    required this.pattern,
    required this.equipment,
    required this.isEndPhase,
  });

  final ExerciseMovementPattern pattern;
  final IllustrationEquipmentVisual equipment;
  final bool isEndPhase;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    // Midnight Navy stage background with subtle horizontal floor/grid cue.
    canvas.drawRect(rect, Paint()..color = AppColors.darkSurface);

    final floorY = size.height * 0.86;
    canvas.drawLine(
      Offset(size.width * 0.08, floorY),
      Offset(size.width * 0.92, floorY),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.16)
        ..strokeWidth = 1.4,
    );

    final frame = _poseFor(pattern, isEndPhase);
    Offset pt(Offset normalized) =>
        Offset(normalized.dx * size.width, normalized.dy * size.height);

    // Draw background equipment / bench / machine structure first.
    _paintStageEquipment(canvas, size, frame, pt, floorY);

    // Draw far/back limbs with muted tone for depth clarity.
    final backLimbPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.38)
      ..strokeWidth = size.height * 0.055
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    if (frame.backKnee != null && frame.backFoot != null) {
      canvas.drawLine(pt(frame.hip), pt(frame.backKnee!), backLimbPaint);
      canvas.drawLine(pt(frame.backKnee!), pt(frame.backFoot!), backLimbPaint);
    }
    if (frame.backElbow != null && frame.backHand != null) {
      canvas.drawLine(pt(frame.shoulder), pt(frame.backElbow!), backLimbPaint);
      canvas.drawLine(pt(frame.backElbow!), pt(frame.backHand!), backLimbPaint);
    }

    // Draw main articulated figure (torso, near leg, near arm, head).
    final torsoPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.92)
      ..strokeWidth = size.height * 0.085
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final limbPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.86)
      ..strokeWidth = size.height * 0.06
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    canvas.drawLine(pt(frame.shoulder), pt(frame.hip), torsoPaint);
    canvas.drawLine(pt(frame.hip), pt(frame.knee), limbPaint);
    canvas.drawLine(pt(frame.knee), pt(frame.foot), limbPaint);
    canvas.drawLine(pt(frame.shoulder), pt(frame.elbow), limbPaint);
    canvas.drawLine(pt(frame.elbow), pt(frame.hand), limbPaint);

    // Joint accents for clear biomechanical landmarks.
    final jointPaint = Paint()
      ..color = isEndPhase ? AppColors.electricLime : AppColors.darkDataBlue;
    for (final joint in [frame.shoulder, frame.hip, frame.elbow, frame.knee]) {
      canvas.drawCircle(pt(joint), size.height * 0.024, jointPaint);
    }

    // Head silhouette.
    canvas.drawCircle(
      pt(frame.head),
      size.height * 0.072,
      Paint()..color = Colors.white.withValues(alpha: 0.94),
    );

    // Draw handheld/load equipment on top of hands.
    _paintHeldEquipment(canvas, size, frame, pt);

    // Draw Electric Lime directional movement cue arrow.
    if (frame.arrowFrom != null && frame.arrowTo != null) {
      _paintMotionArrow(canvas, pt(frame.arrowFrom!), pt(frame.arrowTo!), size);
    }
  }

  void _paintStageEquipment(
    Canvas canvas,
    Size size,
    _PoseFrame frame,
    Offset Function(Offset) pt,
    double floorY,
  ) {
    final structPaint = Paint()
      ..color = AppColors.darkDataBlue.withValues(alpha: 0.45)
      ..strokeWidth = 3.0
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    switch (pattern) {
      case ExerciseMovementPattern.flatBenchPress:
        canvas.drawLine(
          Offset(size.width * 0.20, size.height * 0.68),
          Offset(size.width * 0.72, size.height * 0.68),
          structPaint..strokeWidth = 5,
        );
        canvas.drawLine(
          Offset(size.width * 0.28, size.height * 0.68),
          Offset(size.width * 0.28, floorY),
          structPaint..strokeWidth = 3,
        );
        canvas.drawLine(
          Offset(size.width * 0.64, size.height * 0.68),
          Offset(size.width * 0.64, floorY),
          structPaint,
        );
      case ExerciseMovementPattern.inclineBenchPress:
      case ExerciseMovementPattern.inclineCurl:
        canvas.drawLine(
          Offset(size.width * 0.24, size.height * 0.42),
          Offset(size.width * 0.52, size.height * 0.70),
          structPaint..strokeWidth = 5,
        );
        canvas.drawLine(
          Offset(size.width * 0.52, size.height * 0.70),
          Offset(size.width * 0.68, size.height * 0.70),
          structPaint..strokeWidth = 5,
        );
        canvas.drawLine(
          Offset(size.width * 0.36, size.height * 0.55),
          Offset(size.width * 0.36, floorY),
          structPaint..strokeWidth = 3,
        );
        canvas.drawLine(
          Offset(size.width * 0.62, size.height * 0.70),
          Offset(size.width * 0.62, floorY),
          structPaint,
        );
      case ExerciseMovementPattern.benchDip:
      case ExerciseMovementPattern.hipThrust:
      case ExerciseMovementPattern.singleArmRow:
      case ExerciseMovementPattern.splitSquat:
        canvas.drawLine(
          Offset(size.width * 0.16, size.height * 0.64),
          Offset(size.width * 0.44, size.height * 0.64),
          structPaint..strokeWidth = 5,
        );
        canvas.drawLine(
          Offset(size.width * 0.22, size.height * 0.64),
          Offset(size.width * 0.22, floorY),
          structPaint..strokeWidth = 3,
        );
        canvas.drawLine(
          Offset(size.width * 0.38, size.height * 0.64),
          Offset(size.width * 0.38, floorY),
          structPaint,
        );
      case ExerciseMovementPattern.pullUp:
      case ExerciseMovementPattern.deadHang:
      case ExerciseMovementPattern.hangingKneeRaise:
        canvas.drawLine(
          Offset(size.width * 0.22, size.height * 0.14),
          Offset(size.width * 0.78, size.height * 0.14),
          structPaint..strokeWidth = 4.5,
        );
      case ExerciseMovementPattern.latPulldown:
      case ExerciseMovementPattern.tricepsPushdown:
        final anchor = Offset(size.width * 0.50, size.height * 0.10);
        canvas.drawLine(
          Offset(size.width * 0.26, size.height * 0.10),
          Offset(size.width * 0.74, size.height * 0.10),
          structPaint..strokeWidth = 4,
        );
        canvas.drawLine(
          anchor,
          pt(frame.hand),
          Paint()
            ..color = AppColors.electricLime.withValues(alpha: 0.65)
            ..strokeWidth = 1.6,
        );
      case ExerciseMovementPattern.seatedRow:
      case ExerciseMovementPattern.facePull:
      case ExerciseMovementPattern.chestFly:
      case ExerciseMovementPattern.cableWoodchop:
      case ExerciseMovementPattern.cableKickback:
        final anchor = Offset(size.width * 0.84, size.height * 0.46);
        canvas.drawLine(
          Offset(size.width * 0.84, size.height * 0.14),
          Offset(size.width * 0.84, floorY),
          structPaint..strokeWidth = 4,
        );
        final target = pattern == ExerciseMovementPattern.cableKickback
            ? pt(frame.foot)
            : pt(frame.hand);
        canvas.drawLine(
          anchor,
          target,
          Paint()
            ..color = AppColors.electricLime.withValues(alpha: 0.65)
            ..strokeWidth = 1.6,
        );
      case ExerciseMovementPattern.treadmillWalk:
        canvas.drawLine(
          Offset(size.width * 0.18, floorY - 3),
          Offset(size.width * 0.82, floorY - 3),
          structPaint..strokeWidth = 5,
        );
        canvas.drawLine(
          Offset(size.width * 0.76, floorY - 3),
          Offset(size.width * 0.80, size.height * 0.38),
          structPaint..strokeWidth = 3,
        );
      case ExerciseMovementPattern.stationaryBike:
        canvas.drawCircle(
          Offset(size.width * 0.68, size.height * 0.72),
          size.height * 0.13,
          structPaint..strokeWidth = 3,
        );
        canvas.drawLine(
          Offset(size.width * 0.38, size.height * 0.62),
          Offset(size.width * 0.68, size.height * 0.72),
          structPaint,
        );
        canvas.drawLine(
          Offset(size.width * 0.68, size.height * 0.72),
          Offset(size.width * 0.64, size.height * 0.38),
          structPaint,
        );
      case ExerciseMovementPattern.rowingMachine:
        canvas.drawLine(
          Offset(size.width * 0.20, size.height * 0.78),
          Offset(size.width * 0.80, size.height * 0.78),
          structPaint..strokeWidth = 4,
        );
        canvas.drawCircle(
          Offset(size.width * 0.80, size.height * 0.66),
          size.height * 0.10,
          structPaint..strokeWidth = 3,
        );
        canvas.drawLine(
          Offset(size.width * 0.76, size.height * 0.62),
          pt(frame.hand),
          Paint()
            ..color = AppColors.electricLime.withValues(alpha: 0.7)
            ..strokeWidth = 1.6,
        );
      case ExerciseMovementPattern.jumpRope:
        final ropePath = Path()
          ..moveTo(pt(frame.hand).dx, pt(frame.hand).dy)
          ..quadraticBezierTo(
            size.width * 0.50,
            isEndPhase ? size.height * 0.94 : size.height * 0.12,
            size.width * 0.64,
            pt(frame.hand).dy,
          );
        canvas.drawPath(
          ropePath,
          Paint()
            ..color = AppColors.electricLime.withValues(alpha: 0.72)
            ..strokeWidth = 2
            ..style = PaintingStyle.stroke,
        );
      case ExerciseMovementPattern.legPress:
      case ExerciseMovementPattern.legExtension:
      case ExerciseMovementPattern.seatedFly:
      case ExerciseMovementPattern.reverseFly:
      case ExerciseMovementPattern.seatedCalfRaise:
      case ExerciseMovementPattern.preacherCurl:
        canvas.drawLine(
          Offset(size.width * 0.28, size.height * 0.66),
          Offset(size.width * 0.52, size.height * 0.66),
          structPaint..strokeWidth = 4.5,
        );
        canvas.drawLine(
          Offset(size.width * 0.36, size.height * 0.66),
          Offset(size.width * 0.36, floorY),
          structPaint..strokeWidth = 3,
        );
      default:
        break;
    }
  }

  void _paintHeldEquipment(
    Canvas canvas,
    Size size,
    _PoseFrame frame,
    Offset Function(Offset) pt,
  ) {
    final hand = pt(frame.hand);
    final platePaint = Paint()..color = AppColors.electricLime;
    final barPaint = Paint()
      ..color = Colors.white70
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round;

    switch (equipment) {
      case IllustrationEquipmentVisual.barbell:
        final anchor = pattern == ExerciseMovementPattern.hipThrust
            ? pt(frame.hip)
            : hand;
        canvas.drawLine(
          Offset(anchor.dx - size.width * 0.08, anchor.dy),
          Offset(anchor.dx + size.width * 0.08, anchor.dy),
          barPaint,
        );
        canvas.drawCircle(anchor, size.height * 0.055, platePaint);
        canvas.drawCircle(
          anchor,
          size.height * 0.022,
          Paint()..color = AppColors.darkSurface,
        );
      case IllustrationEquipmentVisual.dumbbell:
        canvas.drawRect(
          Rect.fromCenter(
            center: hand,
            width: size.width * 0.075,
            height: size.height * 0.045,
          ),
          platePaint,
        );
        if (frame.backHand != null) {
          canvas.drawRect(
            Rect.fromCenter(
              center: pt(frame.backHand!),
              width: size.width * 0.065,
              height: size.height * 0.04,
            ),
            platePaint..color = AppColors.electricLime.withValues(alpha: 0.65),
          );
        }
      case IllustrationEquipmentVisual.kettlebell:
        canvas.drawCircle(
          Offset(hand.dx, hand.dy + size.height * 0.04),
          size.height * 0.052,
          platePaint,
        );
      case IllustrationEquipmentVisual.cable:
        if (pattern != ExerciseMovementPattern.cableKickback) {
          canvas.drawCircle(hand, size.height * 0.03, platePaint);
        }
      case IllustrationEquipmentVisual.none:
      case IllustrationEquipmentVisual.machine:
      case IllustrationEquipmentVisual.bench:
      case IllustrationEquipmentVisual.pullUpBar:
      case IllustrationEquipmentVisual.jumpRope:
      case IllustrationEquipmentVisual.treadmill:
      case IllustrationEquipmentVisual.stationaryBike:
      case IllustrationEquipmentVisual.rower:
        break;
    }
  }

  void _paintMotionArrow(Canvas canvas, Offset from, Offset to, Size size) {
    final paint = Paint()
      ..color = AppColors.electricLime
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    canvas.drawLine(from, to, paint);
    final angle = math.atan2(to.dy - from.dy, to.dx - from.dx);
    const headLen = 7.0;
    const spread = 0.55;
    final p1 = Offset(
      to.dx - headLen * math.cos(angle - spread),
      to.dy - headLen * math.sin(angle - spread),
    );
    final p2 = Offset(
      to.dx - headLen * math.cos(angle + spread),
      to.dy - headLen * math.sin(angle + spread),
    );
    canvas.drawLine(to, p1, paint);
    canvas.drawLine(to, p2, paint);
  }

  @override
  bool shouldRepaint(covariant ExerciseMovementPainter oldDelegate) =>
      oldDelegate.pattern != pattern ||
      oldDelegate.equipment != equipment ||
      oldDelegate.isEndPhase != isEndPhase;
}

_PoseFrame _poseFor(ExerciseMovementPattern pattern, bool end) =>
    switch (pattern) {
      ExerciseMovementPattern.flatBenchPress => end
          ? const _PoseFrame(
              head: Offset(0.24, 0.56),
              shoulder: Offset(0.35, 0.61),
              hip: Offset(0.60, 0.62),
              elbow: Offset(0.35, 0.44),
              hand: Offset(0.35, 0.28),
              knee: Offset(0.74, 0.68),
              foot: Offset(0.74, 0.86),
              arrowFrom: Offset(0.46, 0.48),
              arrowTo: Offset(0.46, 0.28),
            )
          : const _PoseFrame(
              head: Offset(0.24, 0.56),
              shoulder: Offset(0.35, 0.61),
              hip: Offset(0.60, 0.62),
              elbow: Offset(0.30, 0.72),
              hand: Offset(0.36, 0.53),
              knee: Offset(0.74, 0.68),
              foot: Offset(0.74, 0.86),
              arrowFrom: Offset(0.46, 0.34),
              arrowTo: Offset(0.46, 0.52),
            ),
      ExerciseMovementPattern.inclineBenchPress => end
          ? const _PoseFrame(
              head: Offset(0.30, 0.34),
              shoulder: Offset(0.38, 0.44),
              hip: Offset(0.56, 0.64),
              elbow: Offset(0.41, 0.30),
              hand: Offset(0.44, 0.16),
              knee: Offset(0.72, 0.68),
              foot: Offset(0.74, 0.86),
              arrowFrom: Offset(0.54, 0.38),
              arrowTo: Offset(0.54, 0.18),
            )
          : const _PoseFrame(
              head: Offset(0.30, 0.34),
              shoulder: Offset(0.38, 0.44),
              hip: Offset(0.56, 0.64),
              elbow: Offset(0.32, 0.56),
              hand: Offset(0.44, 0.40),
              knee: Offset(0.72, 0.68),
              foot: Offset(0.74, 0.86),
              arrowFrom: Offset(0.54, 0.22),
              arrowTo: Offset(0.54, 0.40),
            ),
      ExerciseMovementPattern.pushUp => end
          ? const _PoseFrame(
              head: Offset(0.24, 0.44),
              shoulder: Offset(0.34, 0.50),
              hip: Offset(0.58, 0.64),
              elbow: Offset(0.34, 0.68),
              hand: Offset(0.34, 0.85),
              knee: Offset(0.72, 0.74),
              foot: Offset(0.84, 0.85),
              arrowFrom: Offset(0.46, 0.62),
              arrowTo: Offset(0.46, 0.44),
            )
          : const _PoseFrame(
              head: Offset(0.22, 0.68),
              shoulder: Offset(0.34, 0.72),
              hip: Offset(0.58, 0.76),
              elbow: Offset(0.42, 0.66),
              hand: Offset(0.34, 0.85),
              knee: Offset(0.72, 0.80),
              foot: Offset(0.84, 0.85),
              arrowFrom: Offset(0.46, 0.54),
              arrowTo: Offset(0.46, 0.70),
            ),
      ExerciseMovementPattern.chestFly ||
      ExerciseMovementPattern.seatedFly => end
          ? const _PoseFrame(
              head: Offset(0.42, 0.24),
              shoulder: Offset(0.42, 0.36),
              hip: Offset(0.42, 0.60),
              elbow: Offset(0.55, 0.40),
              hand: Offset(0.66, 0.38),
              knee: Offset(0.50, 0.74),
              foot: Offset(0.50, 0.86),
              arrowFrom: Offset(0.48, 0.28),
              arrowTo: Offset(0.66, 0.28),
            )
          : const _PoseFrame(
              head: Offset(0.42, 0.24),
              shoulder: Offset(0.42, 0.36),
              hip: Offset(0.42, 0.60),
              elbow: Offset(0.30, 0.40),
              hand: Offset(0.22, 0.38),
              knee: Offset(0.50, 0.74),
              foot: Offset(0.50, 0.86),
              arrowFrom: Offset(0.26, 0.28),
              arrowTo: Offset(0.44, 0.28),
            ),
      ExerciseMovementPattern.latPulldown => end
          ? const _PoseFrame(
              head: Offset(0.46, 0.30),
              shoulder: Offset(0.48, 0.42),
              hip: Offset(0.50, 0.66),
              elbow: Offset(0.40, 0.54),
              hand: Offset(0.50, 0.38),
              knee: Offset(0.62, 0.68),
              foot: Offset(0.62, 0.86),
              arrowFrom: Offset(0.60, 0.22),
              arrowTo: Offset(0.60, 0.40),
            )
          : const _PoseFrame(
              head: Offset(0.46, 0.30),
              shoulder: Offset(0.48, 0.42),
              hip: Offset(0.50, 0.66),
              elbow: Offset(0.49, 0.28),
              hand: Offset(0.50, 0.16),
              knee: Offset(0.62, 0.68),
              foot: Offset(0.62, 0.86),
              arrowFrom: Offset(0.60, 0.18),
              arrowTo: Offset(0.60, 0.36),
            ),
      ExerciseMovementPattern.bentOverRow => end
          ? const _PoseFrame(
              head: Offset(0.28, 0.36),
              shoulder: Offset(0.38, 0.44),
              hip: Offset(0.60, 0.52),
              elbow: Offset(0.48, 0.34),
              hand: Offset(0.44, 0.50),
              knee: Offset(0.56, 0.70),
              foot: Offset(0.58, 0.86),
              arrowFrom: Offset(0.34, 0.64),
              arrowTo: Offset(0.38, 0.48),
            )
          : const _PoseFrame(
              head: Offset(0.28, 0.36),
              shoulder: Offset(0.38, 0.44),
              hip: Offset(0.60, 0.52),
              elbow: Offset(0.38, 0.58),
              hand: Offset(0.38, 0.72),
              knee: Offset(0.56, 0.70),
              foot: Offset(0.58, 0.86),
              arrowFrom: Offset(0.30, 0.70),
              arrowTo: Offset(0.34, 0.52),
            ),
      ExerciseMovementPattern.seatedRow => end
          ? const _PoseFrame(
              head: Offset(0.36, 0.30),
              shoulder: Offset(0.38, 0.42),
              hip: Offset(0.42, 0.68),
              elbow: Offset(0.28, 0.52),
              hand: Offset(0.46, 0.52),
              knee: Offset(0.60, 0.74),
              foot: Offset(0.76, 0.78),
              arrowFrom: Offset(0.64, 0.40),
              arrowTo: Offset(0.48, 0.40),
            )
          : const _PoseFrame(
              head: Offset(0.42, 0.32),
              shoulder: Offset(0.46, 0.44),
              hip: Offset(0.42, 0.68),
              elbow: Offset(0.58, 0.48),
              hand: Offset(0.70, 0.48),
              knee: Offset(0.60, 0.74),
              foot: Offset(0.76, 0.78),
              arrowFrom: Offset(0.66, 0.38),
              arrowTo: Offset(0.50, 0.38),
            ),
      ExerciseMovementPattern.pullUp => end
          ? const _PoseFrame(
              head: Offset(0.50, 0.18),
              shoulder: Offset(0.50, 0.28),
              hip: Offset(0.50, 0.54),
              elbow: Offset(0.38, 0.34),
              hand: Offset(0.42, 0.14),
              knee: Offset(0.50, 0.70),
              foot: Offset(0.52, 0.82),
              backElbow: Offset(0.62, 0.34),
              backHand: Offset(0.58, 0.14),
              arrowFrom: Offset(0.70, 0.48),
              arrowTo: Offset(0.70, 0.24),
            )
          : const _PoseFrame(
              head: Offset(0.50, 0.34),
              shoulder: Offset(0.50, 0.44),
              hip: Offset(0.50, 0.66),
              elbow: Offset(0.44, 0.28),
              hand: Offset(0.42, 0.14),
              knee: Offset(0.50, 0.78),
              foot: Offset(0.50, 0.86),
              backElbow: Offset(0.56, 0.28),
              backHand: Offset(0.58, 0.14),
              arrowFrom: Offset(0.70, 0.54),
              arrowTo: Offset(0.70, 0.32),
            ),
      ExerciseMovementPattern.singleArmRow => end
          ? const _PoseFrame(
              head: Offset(0.28, 0.36),
              shoulder: Offset(0.38, 0.44),
              hip: Offset(0.60, 0.48),
              elbow: Offset(0.52, 0.36),
              hand: Offset(0.50, 0.52),
              knee: Offset(0.64, 0.70),
              foot: Offset(0.68, 0.86),
              backElbow: Offset(0.32, 0.54),
              backHand: Offset(0.30, 0.64),
              arrowFrom: Offset(0.46, 0.70),
              arrowTo: Offset(0.50, 0.50),
            )
          : const _PoseFrame(
              head: Offset(0.28, 0.36),
              shoulder: Offset(0.38, 0.44),
              hip: Offset(0.60, 0.48),
              elbow: Offset(0.44, 0.58),
              hand: Offset(0.44, 0.72),
              knee: Offset(0.64, 0.70),
              foot: Offset(0.68, 0.86),
              backElbow: Offset(0.32, 0.54),
              backHand: Offset(0.30, 0.64),
              arrowFrom: Offset(0.52, 0.72),
              arrowTo: Offset(0.52, 0.52),
            ),
      ExerciseMovementPattern.overheadPress => end
          ? const _PoseFrame(
              head: Offset(0.48, 0.34),
              shoulder: Offset(0.48, 0.44),
              hip: Offset(0.48, 0.66),
              elbow: Offset(0.48, 0.28),
              hand: Offset(0.48, 0.14),
              knee: Offset(0.60, 0.70),
              foot: Offset(0.60, 0.86),
              arrowFrom: Offset(0.62, 0.36),
              arrowTo: Offset(0.62, 0.14),
            )
          : const _PoseFrame(
              head: Offset(0.48, 0.34),
              shoulder: Offset(0.48, 0.44),
              hip: Offset(0.48, 0.66),
              elbow: Offset(0.38, 0.50),
              hand: Offset(0.40, 0.34),
              knee: Offset(0.60, 0.70),
              foot: Offset(0.60, 0.86),
              arrowFrom: Offset(0.62, 0.38),
              arrowTo: Offset(0.62, 0.18),
            ),
      ExerciseMovementPattern.lateralRaise => end
          ? const _PoseFrame(
              head: Offset(0.50, 0.22),
              shoulder: Offset(0.50, 0.34),
              hip: Offset(0.50, 0.58),
              elbow: Offset(0.34, 0.34),
              hand: Offset(0.22, 0.34),
              backElbow: Offset(0.66, 0.34),
              backHand: Offset(0.78, 0.34),
              knee: Offset(0.46, 0.72),
              foot: Offset(0.46, 0.86),
              backKnee: Offset(0.54, 0.72),
              backFoot: Offset(0.54, 0.86),
              arrowFrom: Offset(0.26, 0.52),
              arrowTo: Offset(0.22, 0.38),
            )
          : const _PoseFrame(
              head: Offset(0.50, 0.22),
              shoulder: Offset(0.50, 0.34),
              hip: Offset(0.50, 0.58),
              elbow: Offset(0.42, 0.48),
              hand: Offset(0.40, 0.60),
              backElbow: Offset(0.58, 0.48),
              backHand: Offset(0.60, 0.60),
              knee: Offset(0.46, 0.72),
              foot: Offset(0.46, 0.86),
              backKnee: Offset(0.54, 0.72),
              backFoot: Offset(0.54, 0.86),
              arrowFrom: Offset(0.34, 0.56),
              arrowTo: Offset(0.24, 0.38),
            ),
      ExerciseMovementPattern.facePull ||
      ExerciseMovementPattern.reverseFly => end
          ? const _PoseFrame(
              head: Offset(0.38, 0.26),
              shoulder: Offset(0.38, 0.38),
              hip: Offset(0.40, 0.60),
              elbow: Offset(0.28, 0.34),
              hand: Offset(0.42, 0.28),
              knee: Offset(0.44, 0.74),
              foot: Offset(0.46, 0.86),
              arrowFrom: Offset(0.66, 0.32),
              arrowTo: Offset(0.48, 0.32),
            )
          : const _PoseFrame(
              head: Offset(0.38, 0.26),
              shoulder: Offset(0.38, 0.38),
              hip: Offset(0.40, 0.60),
              elbow: Offset(0.54, 0.38),
              hand: Offset(0.68, 0.38),
              knee: Offset(0.44, 0.74),
              foot: Offset(0.46, 0.86),
              arrowFrom: Offset(0.66, 0.28),
              arrowTo: Offset(0.48, 0.28),
            ),
      ExerciseMovementPattern.standingCurl => end
          ? const _PoseFrame(
              head: Offset(0.46, 0.22),
              shoulder: Offset(0.46, 0.34),
              hip: Offset(0.46, 0.58),
              elbow: Offset(0.46, 0.50),
              hand: Offset(0.56, 0.36),
              knee: Offset(0.46, 0.72),
              foot: Offset(0.48, 0.86),
              arrowFrom: Offset(0.62, 0.58),
              arrowTo: Offset(0.60, 0.38),
            )
          : const _PoseFrame(
              head: Offset(0.46, 0.22),
              shoulder: Offset(0.46, 0.34),
              hip: Offset(0.46, 0.58),
              elbow: Offset(0.46, 0.50),
              hand: Offset(0.48, 0.64),
              knee: Offset(0.46, 0.72),
              foot: Offset(0.48, 0.86),
              arrowFrom: Offset(0.56, 0.62),
              arrowTo: Offset(0.58, 0.42),
            ),
      ExerciseMovementPattern.inclineCurl ||
      ExerciseMovementPattern.preacherCurl => end
          ? const _PoseFrame(
              head: Offset(0.32, 0.34),
              shoulder: Offset(0.40, 0.44),
              hip: Offset(0.54, 0.64),
              elbow: Offset(0.44, 0.58),
              hand: Offset(0.52, 0.44),
              knee: Offset(0.68, 0.68),
              foot: Offset(0.70, 0.86),
              arrowFrom: Offset(0.58, 0.60),
              arrowTo: Offset(0.56, 0.44),
            )
          : const _PoseFrame(
              head: Offset(0.32, 0.34),
              shoulder: Offset(0.40, 0.44),
              hip: Offset(0.54, 0.64),
              elbow: Offset(0.40, 0.60),
              hand: Offset(0.42, 0.74),
              knee: Offset(0.68, 0.68),
              foot: Offset(0.70, 0.86),
              arrowFrom: Offset(0.52, 0.70),
              arrowTo: Offset(0.54, 0.48),
            ),
      ExerciseMovementPattern.tricepsPushdown => end
          ? const _PoseFrame(
              head: Offset(0.40, 0.22),
              shoulder: Offset(0.40, 0.34),
              hip: Offset(0.40, 0.58),
              elbow: Offset(0.42, 0.48),
              hand: Offset(0.50, 0.64),
              knee: Offset(0.42, 0.72),
              foot: Offset(0.42, 0.86),
              arrowFrom: Offset(0.60, 0.44),
              arrowTo: Offset(0.60, 0.64),
            )
          : const _PoseFrame(
              head: Offset(0.40, 0.22),
              shoulder: Offset(0.40, 0.34),
              hip: Offset(0.40, 0.58),
              elbow: Offset(0.42, 0.48),
              hand: Offset(0.52, 0.38),
              knee: Offset(0.42, 0.72),
              foot: Offset(0.42, 0.86),
              arrowFrom: Offset(0.60, 0.40),
              arrowTo: Offset(0.60, 0.60),
            ),
      ExerciseMovementPattern.overheadTricepsExtension => end
          ? const _PoseFrame(
              head: Offset(0.46, 0.32),
              shoulder: Offset(0.46, 0.42),
              hip: Offset(0.46, 0.64),
              elbow: Offset(0.46, 0.26),
              hand: Offset(0.46, 0.12),
              knee: Offset(0.46, 0.76),
              foot: Offset(0.46, 0.86),
              arrowFrom: Offset(0.58, 0.32),
              arrowTo: Offset(0.58, 0.14),
            )
          : const _PoseFrame(
              head: Offset(0.46, 0.32),
              shoulder: Offset(0.46, 0.42),
              hip: Offset(0.46, 0.64),
              elbow: Offset(0.46, 0.24),
              hand: Offset(0.36, 0.34),
              knee: Offset(0.46, 0.76),
              foot: Offset(0.46, 0.86),
              arrowFrom: Offset(0.34, 0.30),
              arrowTo: Offset(0.44, 0.14),
            ),
      ExerciseMovementPattern.benchDip => end
          ? const _PoseFrame(
              head: Offset(0.46, 0.32),
              shoulder: Offset(0.46, 0.42),
              hip: Offset(0.50, 0.64),
              elbow: Offset(0.40, 0.52),
              hand: Offset(0.38, 0.64),
              knee: Offset(0.66, 0.72),
              foot: Offset(0.80, 0.85),
              arrowFrom: Offset(0.58, 0.64),
              arrowTo: Offset(0.58, 0.44),
            )
          : const _PoseFrame(
              head: Offset(0.48, 0.48),
              shoulder: Offset(0.48, 0.58),
              hip: Offset(0.52, 0.76),
              elbow: Offset(0.34, 0.54),
              hand: Offset(0.38, 0.64),
              knee: Offset(0.68, 0.76),
              foot: Offset(0.82, 0.85),
              arrowFrom: Offset(0.58, 0.52),
              arrowTo: Offset(0.58, 0.70),
            ),
      ExerciseMovementPattern.wristCurl => end
          ? const _PoseFrame(
              head: Offset(0.36, 0.28),
              shoulder: Offset(0.40, 0.40),
              hip: Offset(0.38, 0.64),
              elbow: Offset(0.48, 0.56),
              hand: Offset(0.62, 0.52),
              knee: Offset(0.56, 0.66),
              foot: Offset(0.56, 0.86),
              arrowFrom: Offset(0.68, 0.60),
              arrowTo: Offset(0.68, 0.48),
            )
          : const _PoseFrame(
              head: Offset(0.36, 0.28),
              shoulder: Offset(0.40, 0.40),
              hip: Offset(0.38, 0.64),
              elbow: Offset(0.48, 0.56),
              hand: Offset(0.62, 0.62),
              knee: Offset(0.56, 0.66),
              foot: Offset(0.56, 0.86),
              arrowFrom: Offset(0.68, 0.62),
              arrowTo: Offset(0.68, 0.50),
            ),
      ExerciseMovementPattern.farmerCarry => end
          ? const _PoseFrame(
              head: Offset(0.54, 0.20),
              shoulder: Offset(0.54, 0.32),
              hip: Offset(0.52, 0.56),
              elbow: Offset(0.52, 0.46),
              hand: Offset(0.52, 0.60),
              knee: Offset(0.60, 0.70),
              foot: Offset(0.66, 0.86),
              backKnee: Offset(0.44, 0.72),
              backFoot: Offset(0.38, 0.86),
              arrowFrom: Offset(0.30, 0.32),
              arrowTo: Offset(0.46, 0.32),
            )
          : const _PoseFrame(
              head: Offset(0.46, 0.20),
              shoulder: Offset(0.46, 0.32),
              hip: Offset(0.46, 0.56),
              elbow: Offset(0.46, 0.46),
              hand: Offset(0.46, 0.60),
              knee: Offset(0.46, 0.72),
              foot: Offset(0.46, 0.86),
              arrowFrom: Offset(0.56, 0.32),
              arrowTo: Offset(0.72, 0.32),
            ),
      ExerciseMovementPattern.deadHang => const _PoseFrame(
        head: Offset(0.50, 0.32),
        shoulder: Offset(0.50, 0.42),
        hip: Offset(0.50, 0.64),
        elbow: Offset(0.44, 0.26),
        hand: Offset(0.42, 0.14),
        backElbow: Offset(0.56, 0.26),
        backHand: Offset(0.58, 0.14),
        knee: Offset(0.50, 0.76),
        foot: Offset(0.50, 0.86),
        arrowFrom: Offset(0.66, 0.34),
        arrowTo: Offset(0.66, 0.48),
      ),
      ExerciseMovementPattern.backSquat ||
      ExerciseMovementPattern.gobletSquat => end
          ? const _PoseFrame(
              head: Offset(0.48, 0.22),
              shoulder: Offset(0.48, 0.34),
              hip: Offset(0.48, 0.56),
              elbow: Offset(0.42, 0.44),
              hand: Offset(0.48, 0.34),
              knee: Offset(0.50, 0.72),
              foot: Offset(0.50, 0.86),
              arrowFrom: Offset(0.64, 0.58),
              arrowTo: Offset(0.64, 0.34),
            )
          : const _PoseFrame(
              head: Offset(0.44, 0.40),
              shoulder: Offset(0.42, 0.50),
              hip: Offset(0.36, 0.68),
              elbow: Offset(0.40, 0.58),
              hand: Offset(0.46, 0.48),
              knee: Offset(0.56, 0.68),
              foot: Offset(0.52, 0.86),
              arrowFrom: Offset(0.66, 0.44),
              arrowTo: Offset(0.66, 0.66),
            ),
      ExerciseMovementPattern.legPress => end
          ? const _PoseFrame(
              head: Offset(0.28, 0.52),
              shoulder: Offset(0.34, 0.60),
              hip: Offset(0.48, 0.68),
              elbow: Offset(0.40, 0.68),
              hand: Offset(0.46, 0.68),
              knee: Offset(0.62, 0.50),
              foot: Offset(0.76, 0.34),
              arrowFrom: Offset(0.56, 0.38),
              arrowTo: Offset(0.74, 0.24),
            )
          : const _PoseFrame(
              head: Offset(0.28, 0.52),
              shoulder: Offset(0.34, 0.60),
              hip: Offset(0.48, 0.68),
              elbow: Offset(0.40, 0.68),
              hand: Offset(0.46, 0.68),
              knee: Offset(0.50, 0.50),
              foot: Offset(0.64, 0.44),
              arrowFrom: Offset(0.72, 0.26),
              arrowTo: Offset(0.56, 0.38),
            ),
      ExerciseMovementPattern.splitSquat => end
          ? const _PoseFrame(
              head: Offset(0.56, 0.22),
              shoulder: Offset(0.56, 0.34),
              hip: Offset(0.54, 0.56),
              elbow: Offset(0.54, 0.48),
              hand: Offset(0.54, 0.60),
              knee: Offset(0.62, 0.70),
              foot: Offset(0.64, 0.86),
              backKnee: Offset(0.42, 0.66),
              backFoot: Offset(0.32, 0.64),
              arrowFrom: Offset(0.72, 0.58),
              arrowTo: Offset(0.72, 0.34),
            )
          : const _PoseFrame(
              head: Offset(0.54, 0.36),
              shoulder: Offset(0.54, 0.46),
              hip: Offset(0.50, 0.66),
              elbow: Offset(0.50, 0.58),
              hand: Offset(0.50, 0.70),
              knee: Offset(0.66, 0.68),
              foot: Offset(0.66, 0.86),
              backKnee: Offset(0.44, 0.80),
              backFoot: Offset(0.32, 0.64),
              arrowFrom: Offset(0.74, 0.44),
              arrowTo: Offset(0.74, 0.66),
            ),
      ExerciseMovementPattern.romanianDeadlift => end
          ? const _PoseFrame(
              head: Offset(0.48, 0.20),
              shoulder: Offset(0.48, 0.32),
              hip: Offset(0.48, 0.56),
              elbow: Offset(0.48, 0.46),
              hand: Offset(0.50, 0.58),
              knee: Offset(0.48, 0.72),
              foot: Offset(0.48, 0.86),
              arrowFrom: Offset(0.34, 0.54),
              arrowTo: Offset(0.48, 0.54),
            )
          : const _PoseFrame(
              head: Offset(0.62, 0.42),
              shoulder: Offset(0.54, 0.48),
              hip: Offset(0.38, 0.54),
              elbow: Offset(0.54, 0.60),
              hand: Offset(0.54, 0.72),
              knee: Offset(0.46, 0.72),
              foot: Offset(0.48, 0.86),
              arrowFrom: Offset(0.48, 0.52),
              arrowTo: Offset(0.34, 0.52),
            ),
      ExerciseMovementPattern.legExtension => end
          ? const _PoseFrame(
              head: Offset(0.38, 0.28),
              shoulder: Offset(0.38, 0.40),
              hip: Offset(0.40, 0.64),
              elbow: Offset(0.38, 0.56),
              hand: Offset(0.44, 0.64),
              knee: Offset(0.56, 0.64),
              foot: Offset(0.74, 0.64),
              arrowFrom: Offset(0.64, 0.78),
              arrowTo: Offset(0.74, 0.68),
            )
          : const _PoseFrame(
              head: Offset(0.38, 0.28),
              shoulder: Offset(0.38, 0.40),
              hip: Offset(0.40, 0.64),
              elbow: Offset(0.38, 0.56),
              hand: Offset(0.44, 0.64),
              knee: Offset(0.56, 0.64),
              foot: Offset(0.56, 0.84),
              arrowFrom: Offset(0.62, 0.82),
              arrowTo: Offset(0.74, 0.68),
            ),
      ExerciseMovementPattern.hipThrust => end
          ? const _PoseFrame(
              head: Offset(0.28, 0.50),
              shoulder: Offset(0.36, 0.56),
              hip: Offset(0.54, 0.56),
              elbow: Offset(0.42, 0.58),
              hand: Offset(0.52, 0.56),
              knee: Offset(0.70, 0.58),
              foot: Offset(0.72, 0.86),
              arrowFrom: Offset(0.54, 0.74),
              arrowTo: Offset(0.54, 0.60),
            )
          : const _PoseFrame(
              head: Offset(0.28, 0.52),
              shoulder: Offset(0.36, 0.58),
              hip: Offset(0.52, 0.74),
              elbow: Offset(0.42, 0.66),
              hand: Offset(0.50, 0.72),
              knee: Offset(0.68, 0.64),
              foot: Offset(0.72, 0.86),
              arrowFrom: Offset(0.54, 0.72),
              arrowTo: Offset(0.54, 0.58),
            ),
      ExerciseMovementPattern.gluteBridge => end
          ? const _PoseFrame(
              head: Offset(0.22, 0.80),
              shoulder: Offset(0.32, 0.82),
              hip: Offset(0.52, 0.62),
              elbow: Offset(0.42, 0.84),
              hand: Offset(0.52, 0.84),
              knee: Offset(0.68, 0.56),
              foot: Offset(0.74, 0.85),
              arrowFrom: Offset(0.52, 0.78),
              arrowTo: Offset(0.52, 0.64),
            )
          : const _PoseFrame(
              head: Offset(0.22, 0.80),
              shoulder: Offset(0.32, 0.82),
              hip: Offset(0.52, 0.82),
              elbow: Offset(0.42, 0.84),
              hand: Offset(0.52, 0.84),
              knee: Offset(0.66, 0.62),
              foot: Offset(0.74, 0.85),
              arrowFrom: Offset(0.52, 0.78),
              arrowTo: Offset(0.52, 0.62),
            ),
      ExerciseMovementPattern.cableKickback => end
          ? const _PoseFrame(
              head: Offset(0.58, 0.24),
              shoulder: Offset(0.56, 0.36),
              hip: Offset(0.50, 0.58),
              elbow: Offset(0.66, 0.40),
              hand: Offset(0.76, 0.42),
              knee: Offset(0.38, 0.64),
              foot: Offset(0.24, 0.68),
              backKnee: Offset(0.52, 0.72),
              backFoot: Offset(0.52, 0.86),
              arrowFrom: Offset(0.38, 0.78),
              arrowTo: Offset(0.24, 0.70),
            )
          : const _PoseFrame(
              head: Offset(0.58, 0.24),
              shoulder: Offset(0.56, 0.36),
              hip: Offset(0.50, 0.58),
              elbow: Offset(0.66, 0.40),
              hand: Offset(0.76, 0.42),
              knee: Offset(0.52, 0.72),
              foot: Offset(0.54, 0.85),
              backKnee: Offset(0.50, 0.72),
              backFoot: Offset(0.50, 0.86),
              arrowFrom: Offset(0.46, 0.80),
              arrowTo: Offset(0.28, 0.70),
            ),
      ExerciseMovementPattern.kettlebellSwing => end
          ? const _PoseFrame(
              head: Offset(0.42, 0.22),
              shoulder: Offset(0.42, 0.34),
              hip: Offset(0.44, 0.56),
              elbow: Offset(0.56, 0.36),
              hand: Offset(0.70, 0.38),
              knee: Offset(0.44, 0.72),
              foot: Offset(0.44, 0.86),
              arrowFrom: Offset(0.60, 0.62),
              arrowTo: Offset(0.72, 0.42),
            )
          : const _PoseFrame(
              head: Offset(0.58, 0.42),
              shoulder: Offset(0.50, 0.48),
              hip: Offset(0.36, 0.58),
              elbow: Offset(0.46, 0.60),
              hand: Offset(0.40, 0.70),
              knee: Offset(0.46, 0.72),
              foot: Offset(0.48, 0.86),
              arrowFrom: Offset(0.52, 0.68),
              arrowTo: Offset(0.68, 0.44),
            ),
      ExerciseMovementPattern.standingCalfRaise => end
          ? const _PoseFrame(
              head: Offset(0.48, 0.16),
              shoulder: Offset(0.48, 0.28),
              hip: Offset(0.48, 0.52),
              elbow: Offset(0.46, 0.42),
              hand: Offset(0.46, 0.54),
              knee: Offset(0.48, 0.68),
              foot: Offset(0.48, 0.80),
              arrowFrom: Offset(0.62, 0.82),
              arrowTo: Offset(0.62, 0.66),
            )
          : const _PoseFrame(
              head: Offset(0.48, 0.22),
              shoulder: Offset(0.48, 0.34),
              hip: Offset(0.48, 0.58),
              elbow: Offset(0.46, 0.48),
              hand: Offset(0.46, 0.60),
              knee: Offset(0.48, 0.74),
              foot: Offset(0.48, 0.86),
              arrowFrom: Offset(0.62, 0.84),
              arrowTo: Offset(0.62, 0.68),
            ),
      ExerciseMovementPattern.seatedCalfRaise => end
          ? const _PoseFrame(
              head: Offset(0.40, 0.26),
              shoulder: Offset(0.40, 0.38),
              hip: Offset(0.40, 0.62),
              elbow: Offset(0.46, 0.52),
              hand: Offset(0.56, 0.58),
              knee: Offset(0.58, 0.58),
              foot: Offset(0.58, 0.80),
              arrowFrom: Offset(0.68, 0.78),
              arrowTo: Offset(0.68, 0.60),
            )
          : const _PoseFrame(
              head: Offset(0.40, 0.26),
              shoulder: Offset(0.40, 0.38),
              hip: Offset(0.40, 0.62),
              elbow: Offset(0.46, 0.52),
              hand: Offset(0.56, 0.64),
              knee: Offset(0.58, 0.64),
              foot: Offset(0.58, 0.86),
              arrowFrom: Offset(0.68, 0.82),
              arrowTo: Offset(0.68, 0.64),
            ),
      ExerciseMovementPattern.frontPlank => const _PoseFrame(
        head: Offset(0.22, 0.62),
        shoulder: Offset(0.32, 0.66),
        hip: Offset(0.56, 0.68),
        elbow: Offset(0.32, 0.82),
        hand: Offset(0.22, 0.84),
        knee: Offset(0.70, 0.74),
        foot: Offset(0.84, 0.84),
        arrowFrom: Offset(0.34, 0.56),
        arrowTo: Offset(0.76, 0.56),
      ),
      ExerciseMovementPattern.deadBug => end
          ? const _PoseFrame(
              head: Offset(0.24, 0.78),
              shoulder: Offset(0.34, 0.82),
              hip: Offset(0.56, 0.82),
              elbow: Offset(0.24, 0.72),
              hand: Offset(0.14, 0.68),
              knee: Offset(0.70, 0.76),
              foot: Offset(0.84, 0.74),
              backElbow: Offset(0.36, 0.64),
              backHand: Offset(0.36, 0.50),
              backKnee: Offset(0.56, 0.62),
              backFoot: Offset(0.68, 0.62),
              arrowFrom: Offset(0.68, 0.64),
              arrowTo: Offset(0.82, 0.70),
            )
          : const _PoseFrame(
              head: Offset(0.24, 0.78),
              shoulder: Offset(0.34, 0.82),
              hip: Offset(0.56, 0.82),
              elbow: Offset(0.36, 0.64),
              hand: Offset(0.36, 0.50),
              knee: Offset(0.56, 0.62),
              foot: Offset(0.68, 0.62),
              arrowFrom: Offset(0.32, 0.50),
              arrowTo: Offset(0.18, 0.62),
            ),
      ExerciseMovementPattern.cableWoodchop => end
          ? const _PoseFrame(
              head: Offset(0.46, 0.22),
              shoulder: Offset(0.46, 0.34),
              hip: Offset(0.48, 0.58),
              elbow: Offset(0.36, 0.50),
              hand: Offset(0.28, 0.62),
              knee: Offset(0.46, 0.72),
              foot: Offset(0.44, 0.86),
              arrowFrom: Offset(0.64, 0.32),
              arrowTo: Offset(0.30, 0.58),
            )
          : const _PoseFrame(
              head: Offset(0.46, 0.22),
              shoulder: Offset(0.48, 0.34),
              hip: Offset(0.48, 0.58),
              elbow: Offset(0.60, 0.32),
              hand: Offset(0.70, 0.26),
              knee: Offset(0.50, 0.72),
              foot: Offset(0.52, 0.86),
              arrowFrom: Offset(0.66, 0.30),
              arrowTo: Offset(0.34, 0.56),
            ),
      ExerciseMovementPattern.hangingKneeRaise => end
          ? const _PoseFrame(
              head: Offset(0.46, 0.32),
              shoulder: Offset(0.46, 0.42),
              hip: Offset(0.48, 0.62),
              elbow: Offset(0.46, 0.28),
              hand: Offset(0.46, 0.14),
              knee: Offset(0.64, 0.54),
              foot: Offset(0.60, 0.70),
              arrowFrom: Offset(0.62, 0.78),
              arrowTo: Offset(0.66, 0.58),
            )
          : const _PoseFrame(
              head: Offset(0.46, 0.32),
              shoulder: Offset(0.46, 0.42),
              hip: Offset(0.46, 0.62),
              elbow: Offset(0.46, 0.28),
              hand: Offset(0.46, 0.14),
              knee: Offset(0.46, 0.74),
              foot: Offset(0.46, 0.86),
              arrowFrom: Offset(0.56, 0.78),
              arrowTo: Offset(0.64, 0.56),
            ),
      ExerciseMovementPattern.bicycleCrunch => end
          ? const _PoseFrame(
              head: Offset(0.34, 0.64),
              shoulder: Offset(0.40, 0.72),
              hip: Offset(0.56, 0.82),
              elbow: Offset(0.48, 0.64),
              hand: Offset(0.38, 0.62),
              knee: Offset(0.54, 0.64),
              foot: Offset(0.64, 0.70),
              backKnee: Offset(0.72, 0.76),
              backFoot: Offset(0.84, 0.74),
              arrowFrom: Offset(0.42, 0.56),
              arrowTo: Offset(0.54, 0.56),
            )
          : const _PoseFrame(
              head: Offset(0.28, 0.72),
              shoulder: Offset(0.36, 0.78),
              hip: Offset(0.56, 0.82),
              elbow: Offset(0.38, 0.68),
              hand: Offset(0.30, 0.68),
              knee: Offset(0.60, 0.64),
              foot: Offset(0.72, 0.64),
              arrowFrom: Offset(0.42, 0.58),
              arrowTo: Offset(0.56, 0.58),
            ),
      ExerciseMovementPattern.treadmillWalk => end
          ? const _PoseFrame(
              head: Offset(0.48, 0.22),
              shoulder: Offset(0.48, 0.34),
              hip: Offset(0.48, 0.56),
              elbow: Offset(0.56, 0.44),
              hand: Offset(0.64, 0.42),
              knee: Offset(0.56, 0.70),
              foot: Offset(0.62, 0.82),
              backKnee: Offset(0.40, 0.70),
              backFoot: Offset(0.34, 0.82),
              arrowFrom: Offset(0.28, 0.46),
              arrowTo: Offset(0.42, 0.46),
            )
          : const _PoseFrame(
              head: Offset(0.48, 0.22),
              shoulder: Offset(0.48, 0.34),
              hip: Offset(0.48, 0.56),
              elbow: Offset(0.40, 0.44),
              hand: Offset(0.48, 0.48),
              knee: Offset(0.44, 0.70),
              foot: Offset(0.42, 0.82),
              backKnee: Offset(0.54, 0.70),
              backFoot: Offset(0.56, 0.82),
              arrowFrom: Offset(0.28, 0.46),
              arrowTo: Offset(0.42, 0.46),
            ),
      ExerciseMovementPattern.stationaryBike => end
          ? const _PoseFrame(
              head: Offset(0.48, 0.24),
              shoulder: Offset(0.46, 0.36),
              hip: Offset(0.38, 0.58),
              elbow: Offset(0.54, 0.38),
              hand: Offset(0.64, 0.38),
              knee: Offset(0.52, 0.68),
              foot: Offset(0.56, 0.82),
              arrowFrom: Offset(0.54, 0.60),
              arrowTo: Offset(0.62, 0.76),
            )
          : const _PoseFrame(
              head: Offset(0.48, 0.24),
              shoulder: Offset(0.46, 0.36),
              hip: Offset(0.38, 0.58),
              elbow: Offset(0.54, 0.38),
              hand: Offset(0.64, 0.38),
              knee: Offset(0.54, 0.56),
              foot: Offset(0.50, 0.72),
              arrowFrom: Offset(0.54, 0.60),
              arrowTo: Offset(0.62, 0.76),
            ),
      ExerciseMovementPattern.rowingMachine => end
          ? const _PoseFrame(
              head: Offset(0.28, 0.42),
              shoulder: Offset(0.34, 0.50),
              hip: Offset(0.42, 0.72),
              elbow: Offset(0.26, 0.58),
              hand: Offset(0.44, 0.58),
              knee: Offset(0.58, 0.72),
              foot: Offset(0.72, 0.76),
              arrowFrom: Offset(0.62, 0.46),
              arrowTo: Offset(0.44, 0.46),
            )
          : const _PoseFrame(
              head: Offset(0.56, 0.40),
              shoulder: Offset(0.56, 0.50),
              hip: Offset(0.48, 0.72),
              elbow: Offset(0.64, 0.56),
              hand: Offset(0.72, 0.60),
              knee: Offset(0.60, 0.60),
              foot: Offset(0.72, 0.76),
              arrowFrom: Offset(0.54, 0.34),
              arrowTo: Offset(0.36, 0.34),
            ),
      ExerciseMovementPattern.jumpRope => end
          ? const _PoseFrame(
              head: Offset(0.50, 0.16),
              shoulder: Offset(0.50, 0.28),
              hip: Offset(0.50, 0.50),
              elbow: Offset(0.40, 0.40),
              hand: Offset(0.36, 0.44),
              knee: Offset(0.50, 0.64),
              foot: Offset(0.50, 0.76),
              arrowFrom: Offset(0.66, 0.78),
              arrowTo: Offset(0.66, 0.62),
            )
          : const _PoseFrame(
              head: Offset(0.50, 0.22),
              shoulder: Offset(0.50, 0.34),
              hip: Offset(0.50, 0.56),
              elbow: Offset(0.40, 0.46),
              hand: Offset(0.36, 0.50),
              knee: Offset(0.52, 0.72),
              foot: Offset(0.50, 0.86),
              arrowFrom: Offset(0.66, 0.82),
              arrowTo: Offset(0.66, 0.66),
            ),
      ExerciseMovementPattern.barbellDeadlift => end
          ? const _PoseFrame(
              head: Offset(0.48, 0.20),
              shoulder: Offset(0.48, 0.32),
              hip: Offset(0.48, 0.56),
              elbow: Offset(0.48, 0.46),
              hand: Offset(0.50, 0.58),
              knee: Offset(0.48, 0.72),
              foot: Offset(0.48, 0.86),
              arrowFrom: Offset(0.64, 0.76),
              arrowTo: Offset(0.64, 0.52),
            )
          : const _PoseFrame(
              head: Offset(0.58, 0.44),
              shoulder: Offset(0.52, 0.52),
              hip: Offset(0.36, 0.64),
              elbow: Offset(0.54, 0.66),
              hand: Offset(0.54, 0.80),
              knee: Offset(0.50, 0.72),
              foot: Offset(0.48, 0.86),
              arrowFrom: Offset(0.64, 0.78),
              arrowTo: Offset(0.64, 0.54),
            ),
      ExerciseMovementPattern.burpee => end
          ? const _PoseFrame(
              head: Offset(0.50, 0.16),
              shoulder: Offset(0.50, 0.28),
              hip: Offset(0.50, 0.50),
              elbow: Offset(0.44, 0.18),
              hand: Offset(0.44, 0.08),
              knee: Offset(0.50, 0.64),
              foot: Offset(0.50, 0.78),
              arrowFrom: Offset(0.66, 0.68),
              arrowTo: Offset(0.66, 0.28),
            )
          : const _PoseFrame(
              head: Offset(0.24, 0.58),
              shoulder: Offset(0.34, 0.62),
              hip: Offset(0.58, 0.70),
              elbow: Offset(0.34, 0.74),
              hand: Offset(0.34, 0.85),
              knee: Offset(0.72, 0.78),
              foot: Offset(0.84, 0.85),
              arrowFrom: Offset(0.48, 0.56),
              arrowTo: Offset(0.48, 0.34),
            ),
      ExerciseMovementPattern.thruster => end
          ? const _PoseFrame(
              head: Offset(0.48, 0.28),
              shoulder: Offset(0.48, 0.38),
              hip: Offset(0.48, 0.60),
              elbow: Offset(0.48, 0.24),
              hand: Offset(0.48, 0.12),
              knee: Offset(0.48, 0.74),
              foot: Offset(0.48, 0.86),
              arrowFrom: Offset(0.64, 0.56),
              arrowTo: Offset(0.64, 0.14),
            )
          : const _PoseFrame(
              head: Offset(0.44, 0.40),
              shoulder: Offset(0.44, 0.50),
              hip: Offset(0.36, 0.68),
              elbow: Offset(0.48, 0.58),
              hand: Offset(0.50, 0.46),
              knee: Offset(0.56, 0.68),
              foot: Offset(0.52, 0.86),
              arrowFrom: Offset(0.64, 0.60),
              arrowTo: Offset(0.64, 0.22),
            ),
    };
