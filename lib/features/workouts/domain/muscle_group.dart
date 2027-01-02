/// Canonical muscle taxonomy for built-in and custom exercises.
///
/// Provides stable identifiers, display labels, broad anatomical regions,
/// primary viewing orientation (for future anatomical diagrams), and
/// deterministic normalization from legacy free-text muscle strings.
library;

/// Broad anatomical region grouping for filtering and summaries.
enum MuscleRegion {
  chest,
  back,
  shoulders,
  arms,
  forearms,
  legs,
  glutes,
  calves,
  core,
  stabilizers,
}

/// Primary anatomical view where a muscle is most clearly depicted.
enum AnatomicalView { front, back, both }

/// Role a muscle plays in an exercise.
enum MuscleRole { primary, secondary }

/// Strongly typed canonical muscle identifiers covering all built-in exercises
/// and common strength-training muscle groups.
enum MuscleGroup {
  chest(
    id: 'chest',
    displayName: 'Chest',
    region: MuscleRegion.chest,
    primaryView: AnatomicalView.front,
  ),
  upperChest(
    id: 'upper_chest',
    displayName: 'Upper Chest',
    region: MuscleRegion.chest,
    primaryView: AnatomicalView.front,
  ),
  anteriorDeltoids(
    id: 'anterior_deltoids',
    displayName: 'Front Deltoids',
    region: MuscleRegion.shoulders,
    primaryView: AnatomicalView.front,
  ),
  lateralDeltoids(
    id: 'lateral_deltoids',
    displayName: 'Lateral Deltoids',
    region: MuscleRegion.shoulders,
    primaryView: AnatomicalView.both,
  ),
  posteriorDeltoids(
    id: 'posterior_deltoids',
    displayName: 'Rear Deltoids',
    region: MuscleRegion.shoulders,
    primaryView: AnatomicalView.back,
  ),
  rotatorCuff(
    id: 'rotator_cuff',
    displayName: 'Rotator Cuff',
    region: MuscleRegion.shoulders,
    primaryView: AnatomicalView.back,
  ),
  lats(
    id: 'lats',
    displayName: 'Lats',
    region: MuscleRegion.back,
    primaryView: AnatomicalView.back,
  ),
  upperBack(
    id: 'upper_back',
    displayName: 'Upper Back',
    region: MuscleRegion.back,
    primaryView: AnatomicalView.back,
  ),
  midBack(
    id: 'mid_back',
    displayName: 'Mid Back',
    region: MuscleRegion.back,
    primaryView: AnatomicalView.back,
  ),
  trapezius(
    id: 'trapezius',
    displayName: 'Trapezius',
    region: MuscleRegion.back,
    primaryView: AnatomicalView.back,
  ),
  upperTrapezius(
    id: 'upper_trapezius',
    displayName: 'Upper Trapezius',
    region: MuscleRegion.back,
    primaryView: AnatomicalView.back,
  ),
  erectorSpinae(
    id: 'erector_spinae',
    displayName: 'Lower Back',
    region: MuscleRegion.back,
    primaryView: AnatomicalView.back,
  ),
  biceps(
    id: 'biceps',
    displayName: 'Biceps',
    region: MuscleRegion.arms,
    primaryView: AnatomicalView.front,
  ),
  brachialis(
    id: 'brachialis',
    displayName: 'Brachialis',
    region: MuscleRegion.arms,
    primaryView: AnatomicalView.front,
  ),
  brachioradialis(
    id: 'brachioradialis',
    displayName: 'Brachioradialis',
    region: MuscleRegion.forearms,
    primaryView: AnatomicalView.both,
  ),
  triceps(
    id: 'triceps',
    displayName: 'Triceps',
    region: MuscleRegion.arms,
    primaryView: AnatomicalView.back,
  ),
  forearms(
    id: 'forearms',
    displayName: 'Forearms',
    region: MuscleRegion.forearms,
    primaryView: AnatomicalView.both,
  ),
  forearmFlexors(
    id: 'forearm_flexors',
    displayName: 'Forearm Flexors',
    region: MuscleRegion.forearms,
    primaryView: AnatomicalView.front,
  ),
  forearmExtensors(
    id: 'forearm_extensors',
    displayName: 'Forearm Extensors',
    region: MuscleRegion.forearms,
    primaryView: AnatomicalView.back,
  ),
  quadriceps(
    id: 'quadriceps',
    displayName: 'Quadriceps',
    region: MuscleRegion.legs,
    primaryView: AnatomicalView.front,
  ),
  hamstrings(
    id: 'hamstrings',
    displayName: 'Hamstrings',
    region: MuscleRegion.legs,
    primaryView: AnatomicalView.back,
  ),
  glutes(
    id: 'glutes',
    displayName: 'Glutes',
    region: MuscleRegion.glutes,
    primaryView: AnatomicalView.back,
  ),
  adductors(
    id: 'adductors',
    displayName: 'Adductors',
    region: MuscleRegion.legs,
    primaryView: AnatomicalView.front,
  ),
  hipFlexors(
    id: 'hip_flexors',
    displayName: 'Hip Flexors',
    region: MuscleRegion.core,
    primaryView: AnatomicalView.front,
  ),
  calves(
    id: 'calves',
    displayName: 'Calves',
    region: MuscleRegion.calves,
    primaryView: AnatomicalView.back,
  ),
  gastrocnemius(
    id: 'gastrocnemius',
    displayName: 'Gastrocnemius',
    region: MuscleRegion.calves,
    primaryView: AnatomicalView.back,
  ),
  soleus(
    id: 'soleus',
    displayName: 'Soleus',
    region: MuscleRegion.calves,
    primaryView: AnatomicalView.back,
  ),
  footStabilizers(
    id: 'foot_stabilizers',
    displayName: 'Foot Stabilizers',
    region: MuscleRegion.stabilizers,
    primaryView: AnatomicalView.both,
  ),
  core(
    id: 'core',
    displayName: 'Core',
    region: MuscleRegion.core,
    primaryView: AnatomicalView.front,
  ),
  obliques(
    id: 'obliques',
    displayName: 'Obliques',
    region: MuscleRegion.core,
    primaryView: AnatomicalView.front,
  );

  const MuscleGroup({
    required this.id,
    required this.displayName,
    required this.region,
    required this.primaryView,
  });

  /// Stable snake_case identifier for persistence, analytics, and diagrams.
  final String id;

  /// Human-readable canonical display label.
  final String displayName;

  /// Broad anatomical region.
  final MuscleRegion region;

  /// Anatomical side where this muscle is most visible.
  final AnatomicalView primaryView;

  /// Parses a canonical [id] or throws a [FormatException].
  static MuscleGroup fromId(String id) {
    final resolved = tryFromId(id);
    if (resolved == null) {
      throw FormatException('Unknown muscle group ID: $id');
    }
    return resolved;
  }

  /// Parses a canonical [id], returning `null` if unrecognized.
  static MuscleGroup? tryFromId(String id) => _byId[id.trim().toLowerCase()];

  static final Map<String, MuscleGroup> _byId = Map.unmodifiable({
    for (final group in MuscleGroup.values) group.id: group,
  });
}

/// Associates a canonical [muscle] with its [role] in an exercise.
final class MuscleInvolvement {
  const MuscleInvolvement({required this.muscle, required this.role});

  final MuscleGroup muscle;
  final MuscleRole role;

  @override
  bool operator ==(Object other) =>
      other is MuscleInvolvement &&
      other.muscle == muscle &&
      other.role == role;

  @override
  int get hashCode => Object.hash(muscle, role);

  @override
  String toString() => 'MuscleInvolvement(${muscle.id}, ${role.name})';
}

/// Result of resolving free-text muscle labels into canonical identifiers.
final class MuscleResolutionResult {
  const MuscleResolutionResult({
    required this.matched,
    required this.unmatched,
  });

  /// Deduplicated canonical muscle groups matched in input order.
  final List<MuscleGroup> matched;

  /// Original trimmed labels that did not match any known canonical muscle.
  final List<String> unmatched;
}

/// Deterministic normalization and mapping between free-text muscle labels
/// and canonical [MuscleGroup] identifiers.
abstract final class MuscleTaxonomy {
  /// Normalizes a free-text muscle label for alias lookup.
  static String normalizeLabel(String raw) {
    return raw
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[_/\-]+'), ' ')
        .replaceAll(RegExp(r'[^a-z0-9\s]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  /// Resolves a single label to a single canonical [MuscleGroup], or `null`
  /// when the label is unknown or represents a multi-muscle broad alias.
  static MuscleGroup? tryResolveSingle(String rawLabel) {
    final normalized = normalizeLabel(rawLabel);
    if (normalized.isEmpty) return null;
    final byId = MuscleGroup.tryFromId(rawLabel);
    if (byId != null) return byId;
    return _singleAliases[normalized];
  }

  /// Resolves a single label to one or more canonical [MuscleGroup] entries.
  ///
  /// Broad legacy labels (such as `'Shoulders'` or `'Back'`) expand to their
  /// representative canonical muscle groups. Unknown labels return an empty
  /// list without throwing.
  static List<MuscleGroup> resolveLabel(String rawLabel) {
    final single = tryResolveSingle(rawLabel);
    if (single != null) return [single];
    final normalized = normalizeLabel(rawLabel);
    if (normalized.isEmpty) return const <MuscleGroup>[];
    return _multiAliases[normalized] ?? const <MuscleGroup>[];
  }

  /// Resolves an iterable of free-text labels into a deduplicated,
  /// order-preserving list of canonical [MuscleGroup] identifiers.
  ///
  /// Unknown legacy strings are ignored safely.
  static List<MuscleGroup> resolveLabels(Iterable<String> labels) {
    return resolveWithUnmatched(labels).matched;
  }

  /// Resolves an iterable of free-text labels while preserving any unrecognized
  /// legacy labels in [MuscleResolutionResult.unmatched].
  static MuscleResolutionResult resolveWithUnmatched(Iterable<String> labels) {
    final matched = <MuscleGroup>[];
    final seen = <MuscleGroup>{};
    final unmatched = <String>[];

    for (final raw in labels) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty) continue;
      final resolved = resolveLabel(trimmed);
      if (resolved.isEmpty) {
        unmatched.add(trimmed);
        continue;
      }
      for (final group in resolved) {
        if (seen.add(group)) {
          matched.add(group);
        }
      }
    }

    return MuscleResolutionResult(
      matched: List<MuscleGroup>.unmodifiable(matched),
      unmatched: List<String>.unmodifiable(unmatched),
    );
  }

  static final Map<String, MuscleGroup> _singleAliases = Map.unmodifiable({
    // Chest
    'chest': MuscleGroup.chest,
    'pec': MuscleGroup.chest,
    'pecs': MuscleGroup.chest,
    'pectoral': MuscleGroup.chest,
    'pectorals': MuscleGroup.chest,
    'pectoralis': MuscleGroup.chest,
    'pectoralis major': MuscleGroup.chest,
    'mid chest': MuscleGroup.chest,
    'lower chest': MuscleGroup.chest,
    'upper chest': MuscleGroup.upperChest,
    'upper pec': MuscleGroup.upperChest,
    'upper pecs': MuscleGroup.upperChest,
    'clavicular chest': MuscleGroup.upperChest,
    'clavicular pectoralis': MuscleGroup.upperChest,

    // Shoulders
    'front deltoid': MuscleGroup.anteriorDeltoids,
    'front deltoids': MuscleGroup.anteriorDeltoids,
    'front delt': MuscleGroup.anteriorDeltoids,
    'front delts': MuscleGroup.anteriorDeltoids,
    'anterior deltoid': MuscleGroup.anteriorDeltoids,
    'anterior deltoids': MuscleGroup.anteriorDeltoids,
    'anterior delt': MuscleGroup.anteriorDeltoids,
    'anterior delts': MuscleGroup.anteriorDeltoids,
    'front shoulder': MuscleGroup.anteriorDeltoids,
    'front shoulders': MuscleGroup.anteriorDeltoids,
    'lateral deltoid': MuscleGroup.lateralDeltoids,
    'lateral deltoids': MuscleGroup.lateralDeltoids,
    'lateral delt': MuscleGroup.lateralDeltoids,
    'lateral delts': MuscleGroup.lateralDeltoids,
    'side deltoid': MuscleGroup.lateralDeltoids,
    'side deltoids': MuscleGroup.lateralDeltoids,
    'side delt': MuscleGroup.lateralDeltoids,
    'side delts': MuscleGroup.lateralDeltoids,
    'middle deltoid': MuscleGroup.lateralDeltoids,
    'middle deltoids': MuscleGroup.lateralDeltoids,
    'medial deltoid': MuscleGroup.lateralDeltoids,
    'medial deltoids': MuscleGroup.lateralDeltoids,
    'rear deltoid': MuscleGroup.posteriorDeltoids,
    'rear deltoids': MuscleGroup.posteriorDeltoids,
    'rear delt': MuscleGroup.posteriorDeltoids,
    'rear delts': MuscleGroup.posteriorDeltoids,
    'posterior deltoid': MuscleGroup.posteriorDeltoids,
    'posterior deltoids': MuscleGroup.posteriorDeltoids,
    'posterior delt': MuscleGroup.posteriorDeltoids,
    'posterior delts': MuscleGroup.posteriorDeltoids,
    'rear shoulder': MuscleGroup.posteriorDeltoids,
    'rear shoulders': MuscleGroup.posteriorDeltoids,
    'rotator cuff': MuscleGroup.rotatorCuff,
    'external rotators': MuscleGroup.rotatorCuff,

    // Back
    'lat': MuscleGroup.lats,
    'lats': MuscleGroup.lats,
    'latissimus': MuscleGroup.lats,
    'latissimus dorsi': MuscleGroup.lats,
    'upper back': MuscleGroup.upperBack,
    'rhomboid': MuscleGroup.upperBack,
    'rhomboids': MuscleGroup.upperBack,
    'mid back': MuscleGroup.midBack,
    'middle back': MuscleGroup.midBack,
    'trapezius': MuscleGroup.trapezius,
    'trap': MuscleGroup.trapezius,
    'traps': MuscleGroup.trapezius,
    'upper trapezius': MuscleGroup.upperTrapezius,
    'upper trap': MuscleGroup.upperTrapezius,
    'upper traps': MuscleGroup.upperTrapezius,
    'lower back': MuscleGroup.erectorSpinae,
    'low back': MuscleGroup.erectorSpinae,
    'erector spinae': MuscleGroup.erectorSpinae,
    'spinal erectors': MuscleGroup.erectorSpinae,
    'erectors': MuscleGroup.erectorSpinae,
    'lumbar': MuscleGroup.erectorSpinae,

    // Arms & Forearms
    'bicep': MuscleGroup.biceps,
    'biceps': MuscleGroup.biceps,
    'biceps brachii': MuscleGroup.biceps,
    'brachialis': MuscleGroup.brachialis,
    'brachioradialis': MuscleGroup.brachioradialis,
    'tricep': MuscleGroup.triceps,
    'triceps': MuscleGroup.triceps,
    'triceps brachii': MuscleGroup.triceps,
    'forearm': MuscleGroup.forearms,
    'forearms': MuscleGroup.forearms,
    'grip': MuscleGroup.forearms,
    'forearm flexor': MuscleGroup.forearmFlexors,
    'forearm flexors': MuscleGroup.forearmFlexors,
    'wrist flexor': MuscleGroup.forearmFlexors,
    'wrist flexors': MuscleGroup.forearmFlexors,
    'forearm extensor': MuscleGroup.forearmExtensors,
    'forearm extensors': MuscleGroup.forearmExtensors,
    'wrist extensor': MuscleGroup.forearmExtensors,
    'wrist extensors': MuscleGroup.forearmExtensors,

    // Lower Body
    'quad': MuscleGroup.quadriceps,
    'quads': MuscleGroup.quadriceps,
    'quadricep': MuscleGroup.quadriceps,
    'quadriceps': MuscleGroup.quadriceps,
    'thigh': MuscleGroup.quadriceps,
    'thighs': MuscleGroup.quadriceps,
    'hamstring': MuscleGroup.hamstrings,
    'hamstrings': MuscleGroup.hamstrings,
    'ham': MuscleGroup.hamstrings,
    'hams': MuscleGroup.hamstrings,
    'glute': MuscleGroup.glutes,
    'glutes': MuscleGroup.glutes,
    'gluteus': MuscleGroup.glutes,
    'gluteus maximus': MuscleGroup.glutes,
    'gluteus medius': MuscleGroup.glutes,
    'adductor': MuscleGroup.adductors,
    'adductors': MuscleGroup.adductors,
    'inner thigh': MuscleGroup.adductors,
    'inner thighs': MuscleGroup.adductors,
    'hip flexor': MuscleGroup.hipFlexors,
    'hip flexors': MuscleGroup.hipFlexors,
    'iliopsoas': MuscleGroup.hipFlexors,
    'calf': MuscleGroup.calves,
    'calves': MuscleGroup.calves,
    'gastrocnemius': MuscleGroup.gastrocnemius,
    'upper calf': MuscleGroup.gastrocnemius,
    'soleus': MuscleGroup.soleus,
    'lower calf': MuscleGroup.soleus,
    'foot stabilizer': MuscleGroup.footStabilizers,
    'foot stabilizers': MuscleGroup.footStabilizers,
    'ankle stabilizer': MuscleGroup.footStabilizers,
    'ankle stabilizers': MuscleGroup.footStabilizers,

    // Core
    'core': MuscleGroup.core,
    'ab': MuscleGroup.core,
    'abs': MuscleGroup.core,
    'abdominals': MuscleGroup.core,
    'abdominal': MuscleGroup.core,
    'rectus abdominis': MuscleGroup.core,
    'transverse abdominis': MuscleGroup.core,
    'lower abs': MuscleGroup.core,
    'upper abs': MuscleGroup.core,
    'trunk': MuscleGroup.core,
    'oblique': MuscleGroup.obliques,
    'obliques': MuscleGroup.obliques,
    'side abs': MuscleGroup.obliques,
  });

  static const Map<String, List<MuscleGroup>> _multiAliases = {
    'shoulder': [MuscleGroup.anteriorDeltoids, MuscleGroup.lateralDeltoids],
    'shoulders': [MuscleGroup.anteriorDeltoids, MuscleGroup.lateralDeltoids],
    'deltoid': [
      MuscleGroup.anteriorDeltoids,
      MuscleGroup.lateralDeltoids,
      MuscleGroup.posteriorDeltoids,
    ],
    'deltoids': [
      MuscleGroup.anteriorDeltoids,
      MuscleGroup.lateralDeltoids,
      MuscleGroup.posteriorDeltoids,
    ],
    'delt': [
      MuscleGroup.anteriorDeltoids,
      MuscleGroup.lateralDeltoids,
      MuscleGroup.posteriorDeltoids,
    ],
    'delts': [
      MuscleGroup.anteriorDeltoids,
      MuscleGroup.lateralDeltoids,
      MuscleGroup.posteriorDeltoids,
    ],
    'back': [
      MuscleGroup.lats,
      MuscleGroup.upperBack,
      MuscleGroup.erectorSpinae,
    ],
    'legs': [
      MuscleGroup.quadriceps,
      MuscleGroup.hamstrings,
      MuscleGroup.glutes,
    ],
    'arms': [MuscleGroup.biceps, MuscleGroup.triceps],
  };
}
