/// Domain models for built-in offline exercise illustrations.
library;

/// Traceable licensing and attribution metadata for an exercise media asset.
final class MediaLicenseInfo {
  const MediaLicenseInfo({
    required this.licenseName,
    required this.sourceName,
    required this.attributionText,
    this.licenseUrl,
    this.sourceUrl,
    this.isFirstParty = false,
    this.requiresAttribution = true,
  });

  /// Short license identifier, e.g. `CC BY 3.0` or `First-party original (FitTrack)`.
  final String licenseName;

  /// Human-readable media source, e.g. `Wikimedia Commons` or `FitTrack`.
  final String sourceName;

  /// Exact attribution credit shown to the user when attribution applies.
  final String attributionText;

  /// Optional canonical license URL.
  final String? licenseUrl;

  /// Optional canonical source description page URL.
  final String? sourceUrl;

  /// True for original artwork authored directly within FitTrack.
  final bool isFirstParty;

  /// True when the license requires displaying creator/source attribution.
  final bool requiresAttribution;

  @override
  bool operator ==(Object other) =>
      other is MediaLicenseInfo &&
      other.licenseName == licenseName &&
      other.sourceName == sourceName &&
      other.attributionText == attributionText &&
      other.licenseUrl == licenseUrl &&
      other.sourceUrl == sourceUrl &&
      other.isFirstParty == isFirstParty &&
      other.requiresAttribution == requiresAttribution;

  @override
  int get hashCode => Object.hash(
    licenseName,
    sourceName,
    attributionText,
    licenseUrl,
    sourceUrl,
    isFirstParty,
    requiresAttribution,
  );
}

/// Biomechanical movement archetype used by FitTrack's offline vector
/// start-to-end exercise illustrations.
enum ExerciseMovementPattern {
  flatBenchPress,
  inclineBenchPress,
  pushUp,
  chestFly,
  seatedFly,
  latPulldown,
  bentOverRow,
  seatedRow,
  pullUp,
  singleArmRow,
  overheadPress,
  lateralRaise,
  facePull,
  reverseFly,
  standingCurl,
  inclineCurl,
  preacherCurl,
  tricepsPushdown,
  overheadTricepsExtension,
  benchDip,
  wristCurl,
  farmerCarry,
  deadHang,
  backSquat,
  legPress,
  splitSquat,
  romanianDeadlift,
  legExtension,
  hipThrust,
  gluteBridge,
  cableKickback,
  kettlebellSwing,
  standingCalfRaise,
  seatedCalfRaise,
  frontPlank,
  deadBug,
  cableWoodchop,
  hangingKneeRaise,
  bicycleCrunch,
  treadmillWalk,
  stationaryBike,
  rowingMachine,
  jumpRope,
  barbellDeadlift,
  gobletSquat,
  burpee,
  thruster,
}

/// Equipment prop rendered in the offline start-to-end movement illustration.
enum IllustrationEquipmentVisual {
  none,
  barbell,
  dumbbell,
  cable,
  machine,
  bench,
  pullUpBar,
  kettlebell,
  jumpRope,
  treadmill,
  stationaryBike,
  rower,
}

/// Individualized offline start-to-end movement illustration specification.
final class ExerciseIllustrationAsset {
  const ExerciseIllustrationAsset({
    required this.exerciseId,
    required this.title,
    required this.pattern,
    required this.equipmentVisual,
    required this.startCaption,
    required this.endCaption,
    required this.license,
    this.isStaticHold = false,
    this.bundledAssetPath,
  });

  final String exerciseId;
  final String title;
  final ExerciseMovementPattern pattern;
  final IllustrationEquipmentVisual equipmentVisual;
  final String startCaption;
  final String endCaption;
  final MediaLicenseInfo license;

  /// True for isometric holds (e.g., Front Plank, Dead Hang) where the second
  /// panel shows brace/alignment cues rather than a separate concentric endpoint.
  final bool isStaticHold;

  /// Optional bundled image asset path if a future static raster/vector file is
  /// added alongside the procedural diagram renderer.
  final String? bundledAssetPath;

  bool get isOfflineBundled => true;
}
