/// Deterministic mapping between canonical [MuscleGroup] identifiers and
/// stylized 2D front/back anatomical surface regions.
///
/// Handles all 30 canonical [MuscleGroup] values, broad anatomical groupings
/// (such as [MuscleGroup.forearms], [MuscleGroup.calves], and
/// [MuscleGroup.trapezius]), deep/supporting muscles with honest disclosures,
/// and legacy free-text exercises via [MuscleTaxonomy.resolveWithUnmatched].
library;

import '../domain/exercise.dart';
import '../domain/muscle_group.dart';

/// Viewing orientation rendered by the interactive anatomy map.
enum AnatomyViewSide { front, back }

/// Distinct hit-testable surface regions drawn on the 2D anatomy silhouette.
enum AnatomyRegionId {
  // Front regions
  upperChest(
    view: AnatomyViewSide.front,
    defaultMuscle: MuscleGroup.upperChest,
  ),
  chest(
    view: AnatomyViewSide.front,
    defaultMuscle: MuscleGroup.chest,
  ),
  anteriorDeltoids(
    view: AnatomyViewSide.front,
    defaultMuscle: MuscleGroup.anteriorDeltoids,
  ),
  lateralDeltoidsFront(
    view: AnatomyViewSide.front,
    defaultMuscle: MuscleGroup.lateralDeltoids,
  ),
  biceps(
    view: AnatomyViewSide.front,
    defaultMuscle: MuscleGroup.biceps,
  ),
  brachialis(
    view: AnatomyViewSide.front,
    defaultMuscle: MuscleGroup.brachialis,
    isDeepOrSupporting: true,
  ),
  brachioradialisFront(
    view: AnatomyViewSide.front,
    defaultMuscle: MuscleGroup.brachioradialis,
  ),
  forearmFlexors(
    view: AnatomyViewSide.front,
    defaultMuscle: MuscleGroup.forearmFlexors,
  ),
  core(
    view: AnatomyViewSide.front,
    defaultMuscle: MuscleGroup.core,
  ),
  obliques(
    view: AnatomyViewSide.front,
    defaultMuscle: MuscleGroup.obliques,
  ),
  hipFlexors(
    view: AnatomyViewSide.front,
    defaultMuscle: MuscleGroup.hipFlexors,
    isDeepOrSupporting: true,
  ),
  quadriceps(
    view: AnatomyViewSide.front,
    defaultMuscle: MuscleGroup.quadriceps,
  ),
  adductors(
    view: AnatomyViewSide.front,
    defaultMuscle: MuscleGroup.adductors,
  ),
  footStabilizersFront(
    view: AnatomyViewSide.front,
    defaultMuscle: MuscleGroup.footStabilizers,
    isDeepOrSupporting: true,
  ),

  // Back regions
  upperTrapezius(
    view: AnatomyViewSide.back,
    defaultMuscle: MuscleGroup.upperTrapezius,
  ),
  posteriorDeltoids(
    view: AnatomyViewSide.back,
    defaultMuscle: MuscleGroup.posteriorDeltoids,
  ),
  lateralDeltoidsBack(
    view: AnatomyViewSide.back,
    defaultMuscle: MuscleGroup.lateralDeltoids,
  ),
  rotatorCuff(
    view: AnatomyViewSide.back,
    defaultMuscle: MuscleGroup.rotatorCuff,
    isDeepOrSupporting: true,
  ),
  upperBack(
    view: AnatomyViewSide.back,
    defaultMuscle: MuscleGroup.upperBack,
  ),
  midBack(
    view: AnatomyViewSide.back,
    defaultMuscle: MuscleGroup.midBack,
  ),
  lats(
    view: AnatomyViewSide.back,
    defaultMuscle: MuscleGroup.lats,
  ),
  erectorSpinae(
    view: AnatomyViewSide.back,
    defaultMuscle: MuscleGroup.erectorSpinae,
  ),
  triceps(
    view: AnatomyViewSide.back,
    defaultMuscle: MuscleGroup.triceps,
  ),
  brachioradialisBack(
    view: AnatomyViewSide.back,
    defaultMuscle: MuscleGroup.brachioradialis,
  ),
  forearmExtensors(
    view: AnatomyViewSide.back,
    defaultMuscle: MuscleGroup.forearmExtensors,
  ),
  glutes(
    view: AnatomyViewSide.back,
    defaultMuscle: MuscleGroup.glutes,
  ),
  hamstrings(
    view: AnatomyViewSide.back,
    defaultMuscle: MuscleGroup.hamstrings,
  ),
  gastrocnemius(
    view: AnatomyViewSide.back,
    defaultMuscle: MuscleGroup.gastrocnemius,
  ),
  soleus(
    view: AnatomyViewSide.back,
    defaultMuscle: MuscleGroup.soleus,
    isDeepOrSupporting: true,
  ),
  footStabilizersBack(
    view: AnatomyViewSide.back,
    defaultMuscle: MuscleGroup.footStabilizers,
    isDeepOrSupporting: true,
  );

  const AnatomyRegionId({
    required this.view,
    required this.defaultMuscle,
    this.isDeepOrSupporting = false,
  });

  final AnatomyViewSide view;
  final MuscleGroup defaultMuscle;

  /// True when the muscle lies deep beneath surface musculature or acts as a
  /// small stabilizing complex, so the map shows its approximate anatomical area.
  final bool isDeepOrSupporting;
}

/// Canonical muscle groups whose surface depiction is approximate because they
/// lie deep beneath superficial muscles or represent joint stabilizers.
const Set<MuscleGroup> deepOrSupportingMuscles = {
  MuscleGroup.rotatorCuff,
  MuscleGroup.hipFlexors,
  MuscleGroup.brachialis,
  MuscleGroup.soleus,
  MuscleGroup.footStabilizers,
};

/// Returns the anatomical surface regions representing [muscle].
///
/// Broad canonical groups ([MuscleGroup.trapezius], [MuscleGroup.forearms],
/// [MuscleGroup.calves]) map to their constituent surface regions so no muscle
/// is silently dropped or misrepresented.
List<AnatomyRegionId> anatomyRegionsForMuscle(MuscleGroup muscle) =>
    switch (muscle) {
      MuscleGroup.chest => const [AnatomyRegionId.chest],
      MuscleGroup.upperChest => const [AnatomyRegionId.upperChest],
      MuscleGroup.anteriorDeltoids => const [AnatomyRegionId.anteriorDeltoids],
      MuscleGroup.lateralDeltoids => const [
        AnatomyRegionId.lateralDeltoidsFront,
        AnatomyRegionId.lateralDeltoidsBack,
      ],
      MuscleGroup.posteriorDeltoids => const [
        AnatomyRegionId.posteriorDeltoids,
      ],
      MuscleGroup.rotatorCuff => const [AnatomyRegionId.rotatorCuff],
      MuscleGroup.lats => const [AnatomyRegionId.lats],
      MuscleGroup.upperBack => const [AnatomyRegionId.upperBack],
      MuscleGroup.midBack => const [AnatomyRegionId.midBack],
      MuscleGroup.trapezius => const [
        AnatomyRegionId.upperTrapezius,
        AnatomyRegionId.upperBack,
      ],
      MuscleGroup.upperTrapezius => const [AnatomyRegionId.upperTrapezius],
      MuscleGroup.erectorSpinae => const [AnatomyRegionId.erectorSpinae],
      MuscleGroup.biceps => const [AnatomyRegionId.biceps],
      MuscleGroup.brachialis => const [AnatomyRegionId.brachialis],
      MuscleGroup.brachioradialis => const [
        AnatomyRegionId.brachioradialisFront,
        AnatomyRegionId.brachioradialisBack,
      ],
      MuscleGroup.triceps => const [AnatomyRegionId.triceps],
      MuscleGroup.forearms => const [
        AnatomyRegionId.forearmFlexors,
        AnatomyRegionId.forearmExtensors,
        AnatomyRegionId.brachioradialisFront,
        AnatomyRegionId.brachioradialisBack,
      ],
      MuscleGroup.forearmFlexors => const [AnatomyRegionId.forearmFlexors],
      MuscleGroup.forearmExtensors => const [AnatomyRegionId.forearmExtensors],
      MuscleGroup.quadriceps => const [AnatomyRegionId.quadriceps],
      MuscleGroup.hamstrings => const [AnatomyRegionId.hamstrings],
      MuscleGroup.glutes => const [AnatomyRegionId.glutes],
      MuscleGroup.adductors => const [AnatomyRegionId.adductors],
      MuscleGroup.hipFlexors => const [AnatomyRegionId.hipFlexors],
      MuscleGroup.calves => const [
        AnatomyRegionId.gastrocnemius,
        AnatomyRegionId.soleus,
      ],
      MuscleGroup.gastrocnemius => const [AnatomyRegionId.gastrocnemius],
      MuscleGroup.soleus => const [AnatomyRegionId.soleus],
      MuscleGroup.footStabilizers => const [
        AnatomyRegionId.footStabilizersFront,
        AnatomyRegionId.footStabilizersBack,
      ],
      MuscleGroup.core => const [AnatomyRegionId.core],
      MuscleGroup.obliques => const [AnatomyRegionId.obliques],
    };

/// Details surfaced when the user inspects a specific [AnatomyRegionId].
final class AnatomyRegionInspection {
  const AnatomyRegionInspection({
    required this.region,
    required this.muscle,
    required this.role,
    required this.isDeepOrSupporting,
  });

  final AnatomyRegionId region;
  final MuscleGroup muscle;

  /// `null` when the tapped region is not targeted by the current exercise.
  final MuscleRole? role;

  /// True when the inspected muscle is deep or stabilizing rather than a
  /// superficial prime silhouette.
  final bool isDeepOrSupporting;

  @override
  bool operator ==(Object other) =>
      other is AnatomyRegionInspection &&
      other.region == region &&
      other.muscle == muscle &&
      other.role == role &&
      other.isDeepOrSupporting == isDeepOrSupporting;

  @override
  int get hashCode => Object.hash(region, muscle, role, isDeepOrSupporting);
}

/// Resolved anatomical state for rendering and inspecting an exercise's muscles.
final class ResolvedExerciseAnatomy {
  const ResolvedExerciseAnatomy({
    required this.primaryMuscles,
    required this.secondaryMuscles,
    required this.regionRoles,
    required this.regionMuscles,
    required this.defaultView,
    required this.hasFrontHighlights,
    required this.hasBackHighlights,
    required this.deepMusclesInvolved,
    required this.unmappedLabels,
  });

  /// Resolves canonical and legacy free-text muscles from an [Exercise].
  factory ResolvedExerciseAnatomy.fromExercise(Exercise exercise) {
    final primary = <MuscleGroup>[];
    final secondary = <MuscleGroup>[];
    final primarySeen = <MuscleGroup>{};
    final secondarySeen = <MuscleGroup>{};
    final unmapped = <String>[];
    final unmappedSeen = <String>{};

    void addUnmatched(Iterable<String> labels) {
      for (final label in labels) {
        final normalized = label.trim().toLowerCase();
        if (normalized.isNotEmpty && unmappedSeen.add(normalized)) {
          unmapped.add(label.trim());
        }
      }
    }

    if (exercise.primaryMuscleGroups.isNotEmpty) {
      for (final group in exercise.primaryMuscleGroups) {
        if (primarySeen.add(group)) primary.add(group);
      }
      // Preserve any legacy free-text entries that could not be mapped.
      final textResolution = MuscleTaxonomy.resolveWithUnmatched(
        exercise.primaryMuscles,
      );
      addUnmatched(textResolution.unmatched);
    } else {
      final textResolution = MuscleTaxonomy.resolveWithUnmatched(
        exercise.primaryMuscles,
      );
      for (final group in textResolution.matched) {
        if (primarySeen.add(group)) primary.add(group);
      }
      addUnmatched(textResolution.unmatched);
    }

    if (exercise.secondaryMuscleGroups.isNotEmpty) {
      for (final group in exercise.secondaryMuscleGroups) {
        if (!primarySeen.contains(group) && secondarySeen.add(group)) {
          secondary.add(group);
        }
      }
      final textResolution = MuscleTaxonomy.resolveWithUnmatched(
        exercise.secondaryMuscles,
      );
      addUnmatched(textResolution.unmatched);
    } else {
      final textResolution = MuscleTaxonomy.resolveWithUnmatched(
        exercise.secondaryMuscles,
      );
      for (final group in textResolution.matched) {
        if (!primarySeen.contains(group) && secondarySeen.add(group)) {
          secondary.add(group);
        }
      }
      addUnmatched(textResolution.unmatched);
    }

    return ResolvedExerciseAnatomy.fromMuscleGroups(
      primaryMuscles: primary,
      secondaryMuscles: secondary,
      unmappedLabels: unmapped,
    );
  }

  /// Resolves directly from canonical primary and secondary [MuscleGroup] lists.
  factory ResolvedExerciseAnatomy.fromMuscleGroups({
    required Iterable<MuscleGroup> primaryMuscles,
    Iterable<MuscleGroup> secondaryMuscles = const [],
    Iterable<String> unmappedLabels = const [],
  }) {
    final primaryList = <MuscleGroup>[];
    final primarySet = <MuscleGroup>{};
    for (final group in primaryMuscles) {
      if (primarySet.add(group)) primaryList.add(group);
    }

    final secondaryList = <MuscleGroup>[];
    final secondarySet = <MuscleGroup>{};
    for (final group in secondaryMuscles) {
      if (!primarySet.contains(group) && secondarySet.add(group)) {
        secondaryList.add(group);
      }
    }

    final regionRoles = <AnatomyRegionId, MuscleRole>{};
    final regionMuscles = <AnatomyRegionId, MuscleGroup>{};

    // Populate secondary first so primary involvement always wins precedence.
    for (final group in secondaryList) {
      for (final region in anatomyRegionsForMuscle(group)) {
        regionRoles.putIfAbsent(region, () => MuscleRole.secondary);
        if (!regionMuscles.containsKey(region) ||
            region.defaultMuscle == group) {
          regionMuscles[region] = group;
        }
      }
    }
    for (final group in primaryList) {
      for (final region in anatomyRegionsForMuscle(group)) {
        final existingRole = regionRoles[region];
        regionRoles[region] = MuscleRole.primary;
        if (existingRole != MuscleRole.primary ||
            region.defaultMuscle == group) {
          regionMuscles[region] = group;
        }
      }
    }

    var frontPrimaryScore = 0;
    var backPrimaryScore = 0;
    for (final group in primaryList) {
      switch (group.primaryView) {
        case AnatomicalView.front:
          frontPrimaryScore += 2;
        case AnatomicalView.back:
          backPrimaryScore += 2;
        case AnatomicalView.both:
          frontPrimaryScore += 1;
          backPrimaryScore += 1;
      }
    }
    if (frontPrimaryScore == backPrimaryScore) {
      for (final group in secondaryList) {
        switch (group.primaryView) {
          case AnatomicalView.front:
            frontPrimaryScore += 1;
          case AnatomicalView.back:
            backPrimaryScore += 1;
          case AnatomicalView.both:
            break;
        }
      }
    }

    final defaultView = backPrimaryScore > frontPrimaryScore
        ? AnatomyViewSide.back
        : AnatomyViewSide.front;

    final hasFrontHighlights = regionRoles.keys.any(
      (region) => region.view == AnatomyViewSide.front,
    );
    final hasBackHighlights = regionRoles.keys.any(
      (region) => region.view == AnatomyViewSide.back,
    );

    final deepInvolved = <MuscleGroup>[
      for (final group in [...primaryList, ...secondaryList])
        if (deepOrSupportingMuscles.contains(group)) group,
    ];

    return ResolvedExerciseAnatomy(
      primaryMuscles: List<MuscleGroup>.unmodifiable(primaryList),
      secondaryMuscles: List<MuscleGroup>.unmodifiable(secondaryList),
      regionRoles: Map<AnatomyRegionId, MuscleRole>.unmodifiable(regionRoles),
      regionMuscles: Map<AnatomyRegionId, MuscleGroup>.unmodifiable(
        regionMuscles,
      ),
      defaultView: defaultView,
      hasFrontHighlights: hasFrontHighlights,
      hasBackHighlights: hasBackHighlights,
      deepMusclesInvolved: List<MuscleGroup>.unmodifiable(deepInvolved),
      unmappedLabels: List<String>.unmodifiable(
        unmappedLabels.map((l) => l.trim()).where((l) => l.isNotEmpty),
      ),
    );
  }

  final List<MuscleGroup> primaryMuscles;
  final List<MuscleGroup> secondaryMuscles;
  final Map<AnatomyRegionId, MuscleRole> regionRoles;
  final Map<AnatomyRegionId, MuscleGroup> regionMuscles;
  final AnatomyViewSide defaultView;
  final bool hasFrontHighlights;
  final bool hasBackHighlights;
  final List<MuscleGroup> deepMusclesInvolved;
  final List<String> unmappedLabels;

  bool get hasAnyMappedMuscles => regionRoles.isNotEmpty;

  bool get hasHighlightsOnBothViews => hasFrontHighlights && hasBackHighlights;

  bool hasHighlightsOn(AnatomyViewSide view) => switch (view) {
    AnatomyViewSide.front => hasFrontHighlights,
    AnatomyViewSide.back => hasBackHighlights,
  };

  /// Returns inspection metadata for a tapped [region].
  AnatomyRegionInspection inspectRegion(AnatomyRegionId region) {
    final role = regionRoles[region];
    final muscle = regionMuscles[region] ?? region.defaultMuscle;
    return AnatomyRegionInspection(
      region: region,
      muscle: muscle,
      role: role,
      isDeepOrSupporting:
          region.isDeepOrSupporting || deepOrSupportingMuscles.contains(muscle),
    );
  }

  /// Summarizes muscles highlighted on [view] for screen readers.
  String describeViewForSemantics(AnatomyViewSide view) {
    final sideLabel = view == AnatomyViewSide.front ? 'Front' : 'Back';
    final primaryOnView = <String>[];
    final secondaryOnView = <String>[];
    final seenPrimary = <MuscleGroup>{};
    final seenSecondary = <MuscleGroup>{};

    for (final entry in regionRoles.entries) {
      if (entry.key.view != view) continue;
      final muscle = regionMuscles[entry.key] ?? entry.key.defaultMuscle;
      if (entry.value == MuscleRole.primary) {
        if (seenPrimary.add(muscle)) primaryOnView.add(muscle.displayName);
      } else {
        if (seenSecondary.add(muscle)) secondaryOnView.add(muscle.displayName);
      }
    }

    if (primaryOnView.isEmpty && secondaryOnView.isEmpty) {
      return '$sideLabel body view. No muscles highlighted on this side.';
    }
    final parts = <String>['$sideLabel body view.'];
    if (primaryOnView.isNotEmpty) {
      parts.add('Primary: ${primaryOnView.join(', ')}.');
    }
    if (secondaryOnView.isNotEmpty) {
      parts.add('Secondary: ${secondaryOnView.join(', ')}.');
    }
    return parts.join(' ');
  }
}
