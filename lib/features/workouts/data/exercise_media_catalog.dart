/// Verified offline illustration catalog and verified online human
/// demonstration video catalog for FitTrack's 56 built-in exercises.
///
/// Licensing & budget policy ($0):
/// - Illustrations: Original FitTrack first-party vector start-to-end movement
///   diagrams bundled offline with zero external copyright risk and zero
///   raster bloat.
/// - Demonstration videos: Strictly curated to videos with verified free
///   Creative Commons reuse rights (CC BY 3.0 on Wikimedia Commons, creator
///   FitnessScape) and exact movement matches. Exercises without a verified
///   free licensed video intentionally return `null` rather than guessing URLs
///   or linking unverified/disputed uploads.
library;

import '../domain/exercise_media.dart';

abstract final class ExerciseMediaCatalog {
  static const MediaLicenseInfo firstPartyIllustrationLicense = MediaLicenseInfo(
    licenseName: 'First-party original (FitTrack)',
    sourceName: 'FitTrack offline vector illustrations',
    attributionText: 'Original FitTrack movement diagram (bundled offline)',
    isFirstParty: true,
    requiresAttribution: false,
  );

  static const String _ccBy30Url = 'https://creativecommons.org/licenses/by/3.0/';

  /// Returns the verified offline start-to-end illustration for a built-in
  /// exercise ID, or `null` when none exists (e.g. custom exercises).
  static ExerciseIllustrationAsset? illustrationForExerciseId(
    String exerciseId,
  ) => _illustrationsById[exerciseId];

  /// Returns the verified online human demonstration video for a built-in
  /// exercise ID, or `null` when no verified free-licensed video is registered.
  static ExerciseDemonstrationVideo? demonstrationVideoForExerciseId(
    String exerciseId,
  ) => _demonstrationVideosById[exerciseId];

  /// All registered built-in exercise illustrations keyed by stable exercise ID.
  static Map<String, ExerciseIllustrationAsset> get illustrationsById =>
      _illustrationsById;

  /// All verified online built-in demonstration videos keyed by stable exercise ID.
  static Map<String, ExerciseDemonstrationVideo> get demonstrationVideosById =>
      _demonstrationVideosById;

  static final Map<String, ExerciseIllustrationAsset> _illustrationsById =
      Map<String, ExerciseIllustrationAsset>.unmodifiable({
        // Chest (7)
        'barbell_bench_press': const ExerciseIllustrationAsset(
          exerciseId: 'barbell_bench_press',
          title: 'Barbell Bench Press',
          pattern: ExerciseMovementPattern.flatBenchPress,
          equipmentVisual: IllustrationEquipmentVisual.barbell,
          startCaption: 'Lower bar with control to mid-chest, elbows ~45°.',
          endCaption: 'Press smoothly upward to stacked lockout over shoulders.',
          license: firstPartyIllustrationLicense,
        ),
        'incline_bench_press': const ExerciseIllustrationAsset(
          exerciseId: 'incline_bench_press',
          title: 'Incline Bench Press',
          pattern: ExerciseMovementPattern.inclineBenchPress,
          equipmentVisual: IllustrationEquipmentVisual.barbell,
          startCaption: 'Lower bar to upper chest on a 30–45° incline bench.',
          endCaption: 'Drive bar vertically to locked-out upper-chest finish.',
          license: firstPartyIllustrationLicense,
        ),
        'incline_dumbbell_chest_press': const ExerciseIllustrationAsset(
          exerciseId: 'incline_dumbbell_chest_press',
          title: 'Incline Dumbbell Chest Press',
          pattern: ExerciseMovementPattern.inclineBenchPress,
          equipmentVisual: IllustrationEquipmentVisual.dumbbell,
          startCaption: 'Lower dumbbells beside upper chest with wrists neutral.',
          endCaption: 'Press upward in a gentle arc without clanking weights.',
          license: firstPartyIllustrationLicense,
        ),
        'push_up': const ExerciseIllustrationAsset(
          exerciseId: 'push_up',
          title: 'Push-Up',
          pattern: ExerciseMovementPattern.pushUp,
          equipmentVisual: IllustrationEquipmentVisual.none,
          startCaption: 'Brace straight plank line and lower chest near floor.',
          endCaption: 'Press evenly through palms back to full arm extension.',
          license: firstPartyIllustrationLicense,
        ),
        'cable_chest_fly': const ExerciseIllustrationAsset(
          exerciseId: 'cable_chest_fly',
          title: 'Cable Chest Fly',
          pattern: ExerciseMovementPattern.chestFly,
          equipmentVisual: IllustrationEquipmentVisual.cable,
          startCaption: 'Open arms wide with soft elbows and braced torso.',
          endCaption: 'Sweep handles together in front of mid-chest.',
          license: firstPartyIllustrationLicense,
        ),
        'pec_deck': const ExerciseIllustrationAsset(
          exerciseId: 'pec_deck',
          title: 'Pec Deck',
          pattern: ExerciseMovementPattern.seatedFly,
          equipmentVisual: IllustrationEquipmentVisual.machine,
          startCaption: 'Sit tall with forearms/handles wide to chest stretch.',
          endCaption: 'Squeeze arms smoothly together at chest height.',
          license: firstPartyIllustrationLicense,
        ),
        'butterfly': const ExerciseIllustrationAsset(
          exerciseId: 'butterfly',
          title: 'Butterfly',
          pattern: ExerciseMovementPattern.seatedFly,
          equipmentVisual: IllustrationEquipmentVisual.machine,
          startCaption: 'Align pads at shoulder height and open under control.',
          endCaption: 'Bring pads together cleanly while keeping back planted.',
          license: firstPartyIllustrationLicense,
        ),

        // Back (5)
        'lat_pulldown': const ExerciseIllustrationAsset(
          exerciseId: 'lat_pulldown',
          title: 'Lat Pulldown',
          pattern: ExerciseMovementPattern.latPulldown,
          equipmentVisual: IllustrationEquipmentVisual.cable,
          startCaption: 'Reach tall overhead with slight torso lean and braced core.',
          endCaption: 'Drive elbows down toward ribs, bar to upper chest.',
          license: firstPartyIllustrationLicense,
        ),
        'barbell_bent_over_row': const ExerciseIllustrationAsset(
          exerciseId: 'barbell_bent_over_row',
          title: 'Barbell Bent-Over Row',
          pattern: ExerciseMovementPattern.bentOverRow,
          equipmentVisual: IllustrationEquipmentVisual.barbell,
          startCaption: 'Hinge to a flat back with bar hanging below shoulders.',
          endCaption: 'Pull bar toward lower ribs while squeezing upper back.',
          license: firstPartyIllustrationLicense,
        ),
        'seated_cable_row': const ExerciseIllustrationAsset(
          exerciseId: 'seated_cable_row',
          title: 'Seated Cable Row',
          pattern: ExerciseMovementPattern.seatedRow,
          equipmentVisual: IllustrationEquipmentVisual.cable,
          startCaption: 'Sit upright with extended arms and neutral spine.',
          endCaption: 'Draw handle to mid-torso and retract shoulder blades.',
          license: firstPartyIllustrationLicense,
        ),
        'assisted_pull_up': const ExerciseIllustrationAsset(
          exerciseId: 'assisted_pull_up',
          title: 'Assisted Pull-Up',
          pattern: ExerciseMovementPattern.pullUp,
          equipmentVisual: IllustrationEquipmentVisual.pullUpBar,
          startCaption: 'Begin from active hang with assistance pad/band set.',
          endCaption: 'Pull chest toward bar while driving elbows downward.',
          license: firstPartyIllustrationLicense,
        ),
        'single_arm_dumbbell_row': const ExerciseIllustrationAsset(
          exerciseId: 'single_arm_dumbbell_row',
          title: 'Single-Arm Dumbbell Row',
          pattern: ExerciseMovementPattern.singleArmRow,
          equipmentVisual: IllustrationEquipmentVisual.dumbbell,
          startCaption: 'Brace one hand on bench with dumbbell hanging straight.',
          endCaption: 'Row dumbbell back toward hip without twisting torso.',
          license: firstPartyIllustrationLicense,
        ),

        // Shoulders (5)
        'seated_dumbbell_shoulder_press': const ExerciseIllustrationAsset(
          exerciseId: 'seated_dumbbell_shoulder_press',
          title: 'Seated Dumbbell Shoulder Press',
          pattern: ExerciseMovementPattern.overheadPress,
          equipmentVisual: IllustrationEquipmentVisual.dumbbell,
          startCaption: 'Hold dumbbells at ear height with stacked forearms.',
          endCaption: 'Press overhead without flaring lower ribs.',
          license: firstPartyIllustrationLicense,
        ),
        'dumbbell_lateral_raise': const ExerciseIllustrationAsset(
          exerciseId: 'dumbbell_lateral_raise',
          title: 'Dumbbell Lateral Raise',
          pattern: ExerciseMovementPattern.lateralRaise,
          equipmentVisual: IllustrationEquipmentVisual.dumbbell,
          startCaption: 'Stand tall with dumbbells at sides and soft elbows.',
          endCaption: 'Raise arms out to shoulder height slightly forward.',
          license: firstPartyIllustrationLicense,
        ),
        'face_pull': const ExerciseIllustrationAsset(
          exerciseId: 'face_pull',
          title: 'Face Pull',
          pattern: ExerciseMovementPattern.facePull,
          equipmentVisual: IllustrationEquipmentVisual.cable,
          startCaption: 'Hold high rope attachment with arms extended forward.',
          endCaption: 'Pull rope apart toward brow with external rotation.',
          license: firstPartyIllustrationLicense,
        ),
        'arnold_press': const ExerciseIllustrationAsset(
          exerciseId: 'arnold_press',
          title: 'Arnold Press',
          pattern: ExerciseMovementPattern.overheadPress,
          equipmentVisual: IllustrationEquipmentVisual.dumbbell,
          startCaption: 'Start palms facing you in front of shoulders.',
          endCaption: 'Rotate palms forward while pressing smoothly overhead.',
          license: firstPartyIllustrationLicense,
        ),
        'reverse_pec_deck': const ExerciseIllustrationAsset(
          exerciseId: 'reverse_pec_deck',
          title: 'Reverse Pec Deck',
          pattern: ExerciseMovementPattern.reverseFly,
          equipmentVisual: IllustrationEquipmentVisual.machine,
          startCaption: 'Face chest pad and grip handles straight in front.',
          endCaption: 'Sweep arms outward in line with rear deltoids.',
          license: firstPartyIllustrationLicense,
        ),

        // Biceps (5)
        'barbell_curl': const ExerciseIllustrationAsset(
          exerciseId: 'barbell_curl',
          title: 'Barbell Curl',
          pattern: ExerciseMovementPattern.standingCurl,
          equipmentVisual: IllustrationEquipmentVisual.barbell,
          startCaption: 'Stand tall with bar at thighs and elbows tucked.',
          endCaption: 'Curl bar smoothly toward shoulders without swinging.',
          license: firstPartyIllustrationLicense,
        ),
        'incline_dumbbell_curl': const ExerciseIllustrationAsset(
          exerciseId: 'incline_dumbbell_curl',
          title: 'Incline Dumbbell Curl',
          pattern: ExerciseMovementPattern.inclineCurl,
          equipmentVisual: IllustrationEquipmentVisual.dumbbell,
          startCaption: 'Let arms hang behind torso on a 45° incline bench.',
          endCaption: 'Curl dumbbells upward while keeping upper arms still.',
          license: firstPartyIllustrationLicense,
        ),
        'hammer_curl': const ExerciseIllustrationAsset(
          exerciseId: 'hammer_curl',
          title: 'Hammer Curl',
          pattern: ExerciseMovementPattern.standingCurl,
          equipmentVisual: IllustrationEquipmentVisual.dumbbell,
          startCaption: 'Hold dumbbells at sides with neutral palms-in grip.',
          endCaption: 'Curl straight up keeping wrists firm and elbows fixed.',
          license: firstPartyIllustrationLicense,
        ),
        'preacher_curl': const ExerciseIllustrationAsset(
          exerciseId: 'preacher_curl',
          title: 'Preacher Curl',
          pattern: ExerciseMovementPattern.preacherCurl,
          equipmentVisual: IllustrationEquipmentVisual.barbell,
          startCaption: 'Rest upper arms flat on pad with controlled extension.',
          endCaption: 'Curl upward cleanly while keeping triceps anchored.',
          license: firstPartyIllustrationLicense,
        ),
        'cable_biceps_curl': const ExerciseIllustrationAsset(
          exerciseId: 'cable_biceps_curl',
          title: 'Cable Biceps Curl',
          pattern: ExerciseMovementPattern.standingCurl,
          equipmentVisual: IllustrationEquipmentVisual.cable,
          startCaption: 'Grip low cable bar with steady tension at full reach.',
          endCaption: 'Curl handle up toward shoulders keeping elbows pinned.',
          license: firstPartyIllustrationLicense,
        ),

        // Triceps (4)
        'cable_triceps_pushdown': const ExerciseIllustrationAsset(
          exerciseId: 'cable_triceps_pushdown',
          title: 'Cable Triceps Pushdown',
          pattern: ExerciseMovementPattern.tricepsPushdown,
          equipmentVisual: IllustrationEquipmentVisual.cable,
          startCaption: 'Tuck elbows at sides with forearms bent above parallel.',
          endCaption: 'Extend elbows downward to full triceps lockout.',
          license: firstPartyIllustrationLicense,
        ),
        'overhead_dumbbell_triceps_extension': const ExerciseIllustrationAsset(
          exerciseId: 'overhead_dumbbell_triceps_extension',
          title: 'Overhead Dumbbell Triceps Extension',
          pattern: ExerciseMovementPattern.overheadTricepsExtension,
          equipmentVisual: IllustrationEquipmentVisual.dumbbell,
          startCaption: 'Lower dumbbell behind head keeping elbows pointed up.',
          endCaption: 'Extend elbows smoothly until weight is stacked overhead.',
          license: firstPartyIllustrationLicense,
        ),
        'close_grip_bench_press': const ExerciseIllustrationAsset(
          exerciseId: 'close_grip_bench_press',
          title: 'Close-Grip Bench Press',
          pattern: ExerciseMovementPattern.flatBenchPress,
          equipmentVisual: IllustrationEquipmentVisual.barbell,
          startCaption: 'Grip shoulder-width and lower bar with tucked elbows.',
          endCaption: 'Press vertically to lockout emphasizing triceps.',
          license: firstPartyIllustrationLicense,
        ),
        'bench_dip': const ExerciseIllustrationAsset(
          exerciseId: 'bench_dip',
          title: 'Bench Dip',
          pattern: ExerciseMovementPattern.benchDip,
          equipmentVisual: IllustrationEquipmentVisual.bench,
          startCaption: 'Keep hips close to bench and lower to ~90° elbows.',
          endCaption: 'Press through heels of palms to straight arms.',
          license: firstPartyIllustrationLicense,
        ),

        // Forearms (4)
        'seated_wrist_curl': const ExerciseIllustrationAsset(
          exerciseId: 'seated_wrist_curl',
          title: 'Seated Wrist Curl',
          pattern: ExerciseMovementPattern.wristCurl,
          equipmentVisual: IllustrationEquipmentVisual.dumbbell,
          startCaption: 'Rest forearms palms-up on thighs and lower wrists.',
          endCaption: 'Flex wrists upward smoothly through full range.',
          license: firstPartyIllustrationLicense,
        ),
        'reverse_wrist_curl': const ExerciseIllustrationAsset(
          exerciseId: 'reverse_wrist_curl',
          title: 'Reverse Wrist Curl',
          pattern: ExerciseMovementPattern.wristCurl,
          equipmentVisual: IllustrationEquipmentVisual.dumbbell,
          startCaption: 'Rest forearms palms-down on thighs and lower knuckles.',
          endCaption: 'Extend wrists upward slowly without lifting forearms.',
          license: firstPartyIllustrationLicense,
        ),
        'farmer_carry': const ExerciseIllustrationAsset(
          exerciseId: 'farmer_carry',
          title: 'Farmer Carry',
          pattern: ExerciseMovementPattern.farmerCarry,
          equipmentVisual: IllustrationEquipmentVisual.dumbbell,
          startCaption: 'Stand tall with heavy weights gripped tightly at sides.',
          endCaption: 'Walk brisk, controlled steps with packed shoulders.',
          license: firstPartyIllustrationLicense,
        ),
        'dead_hang': const ExerciseIllustrationAsset(
          exerciseId: 'dead_hang',
          title: 'Dead Hang',
          pattern: ExerciseMovementPattern.deadHang,
          equipmentVisual: IllustrationEquipmentVisual.pullUpBar,
          startCaption: 'Grip overhead bar shoulder-width with straight arms.',
          endCaption: 'Hold steady with relaxed neck and active shoulder pack.',
          isStaticHold: true,
          license: firstPartyIllustrationLicense,
        ),

        // Legs (5)
        'barbell_back_squat': const ExerciseIllustrationAsset(
          exerciseId: 'barbell_back_squat',
          title: 'Barbell Back Squat',
          pattern: ExerciseMovementPattern.backSquat,
          equipmentVisual: IllustrationEquipmentVisual.barbell,
          startCaption: 'Brace torso and descend until thighs reach parallel.',
          endCaption: 'Drive through mid-foot to full upright lockout.',
          license: firstPartyIllustrationLicense,
        ),
        'leg_press': const ExerciseIllustrationAsset(
          exerciseId: 'leg_press',
          title: 'Leg Press',
          pattern: ExerciseMovementPattern.legPress,
          equipmentVisual: IllustrationEquipmentVisual.machine,
          startCaption: 'Lower sled until knees bend ~90° with hips planted.',
          endCaption: 'Press platform smoothly without hyperextending knees.',
          license: firstPartyIllustrationLicense,
        ),
        'bulgarian_split_squat': const ExerciseIllustrationAsset(
          exerciseId: 'bulgarian_split_squat',
          title: 'Bulgarian Split Squat',
          pattern: ExerciseMovementPattern.splitSquat,
          equipmentVisual: IllustrationEquipmentVisual.dumbbell,
          startCaption: 'Elevate rear foot and lower back knee straight down.',
          endCaption: 'Drive through front foot back to balanced stance.',
          license: firstPartyIllustrationLicense,
        ),
        'dumbbell_romanian_deadlift': const ExerciseIllustrationAsset(
          exerciseId: 'dumbbell_romanian_deadlift',
          title: 'Dumbbell Romanian Deadlift',
          pattern: ExerciseMovementPattern.romanianDeadlift,
          equipmentVisual: IllustrationEquipmentVisual.dumbbell,
          startCaption: 'Hinge hips back keeping weights close and spine neutral.',
          endCaption: 'Drive hips forward to tall lockout without leaning back.',
          license: firstPartyIllustrationLicense,
        ),
        'leg_extension': const ExerciseIllustrationAsset(
          exerciseId: 'leg_extension',
          title: 'Leg Extension',
          pattern: ExerciseMovementPattern.legExtension,
          equipmentVisual: IllustrationEquipmentVisual.machine,
          startCaption: 'Align knee joint with machine pivot, shins behind pad.',
          endCaption: 'Extend knees smoothly to a brief controlled squeeze.',
          license: firstPartyIllustrationLicense,
        ),

        // Glutes (4)
        'barbell_hip_thrust': const ExerciseIllustrationAsset(
          exerciseId: 'barbell_hip_thrust',
          title: 'Barbell Hip Thrust',
          pattern: ExerciseMovementPattern.hipThrust,
          equipmentVisual: IllustrationEquipmentVisual.barbell,
          startCaption: 'Anchor upper back on bench with padded bar across hips.',
          endCaption: 'Drive hips up until torso and thighs form a level line.',
          license: firstPartyIllustrationLicense,
        ),
        'glute_bridge': const ExerciseIllustrationAsset(
          exerciseId: 'glute_bridge',
          title: 'Glute Bridge',
          pattern: ExerciseMovementPattern.gluteBridge,
          equipmentVisual: IllustrationEquipmentVisual.none,
          startCaption: 'Lie supine with knees bent and feet hip-width apart.',
          endCaption: 'Lift hips through heels to straight shoulder-to-knee line.',
          license: firstPartyIllustrationLicense,
        ),
        'cable_glute_kickback': const ExerciseIllustrationAsset(
          exerciseId: 'cable_glute_kickback',
          title: 'Cable Glute Kickback',
          pattern: ExerciseMovementPattern.cableKickback,
          equipmentVisual: IllustrationEquipmentVisual.cable,
          startCaption: 'Secure ankle cuff, brace frame, and keep hips square.',
          endCaption: 'Extend working leg straight back without arching lower back.',
          license: firstPartyIllustrationLicense,
        ),
        'kettlebell_swing': const ExerciseIllustrationAsset(
          exerciseId: 'kettlebell_swing',
          title: 'Kettlebell Swing',
          pattern: ExerciseMovementPattern.kettlebellSwing,
          equipmentVisual: IllustrationEquipmentVisual.kettlebell,
          startCaption: 'Hike kettlebell back between thighs with sharp hip hinge.',
          endCaption: 'Snap hips to tall plank, floating bell to chest height.',
          license: firstPartyIllustrationLicense,
        ),

        // Calves (4)
        'standing_calf_raise': const ExerciseIllustrationAsset(
          exerciseId: 'standing_calf_raise',
          title: 'Standing Calf Raise',
          pattern: ExerciseMovementPattern.standingCalfRaise,
          equipmentVisual: IllustrationEquipmentVisual.machine,
          startCaption: 'Lower heels below platform for a controlled calf stretch.',
          endCaption: 'Rise high onto balls of feet and pause briefly at top.',
          license: firstPartyIllustrationLicense,
        ),
        'seated_calf_raise': const ExerciseIllustrationAsset(
          exerciseId: 'seated_calf_raise',
          title: 'Seated Calf Raise',
          pattern: ExerciseMovementPattern.seatedCalfRaise,
          equipmentVisual: IllustrationEquipmentVisual.machine,
          startCaption: 'Sit with knees at ~90° and lower heels under control.',
          endCaption: 'Press balls of feet down to lift pad cleanly upward.',
          license: firstPartyIllustrationLicense,
        ),
        'single_leg_calf_raise': const ExerciseIllustrationAsset(
          exerciseId: 'single_leg_calf_raise',
          title: 'Single-Leg Calf Raise',
          pattern: ExerciseMovementPattern.standingCalfRaise,
          equipmentVisual: IllustrationEquipmentVisual.none,
          startCaption: 'Balance on one forefoot and lower heel with control.',
          endCaption: 'Drive straight upward onto toes without rolling ankle.',
          license: firstPartyIllustrationLicense,
        ),
        'leg_press_calf_press': const ExerciseIllustrationAsset(
          exerciseId: 'leg_press_calf_press',
          title: 'Leg Press Calf Press',
          pattern: ExerciseMovementPattern.legPress,
          equipmentVisual: IllustrationEquipmentVisual.machine,
          startCaption: 'Place forefeet on lower sled edge with soft unlocked knees.',
          endCaption: 'Push sled forward through ankles and return slowly.',
          license: firstPartyIllustrationLicense,
        ),

        // Core (5)
        'front_plank': const ExerciseIllustrationAsset(
          exerciseId: 'front_plank',
          title: 'Front Plank',
          pattern: ExerciseMovementPattern.frontPlank,
          equipmentVisual: IllustrationEquipmentVisual.none,
          startCaption: 'Stack elbows beneath shoulders and set straight body line.',
          endCaption: 'Hold rib-to-pelvis brace steady with steady breathing.',
          isStaticHold: true,
          license: firstPartyIllustrationLicense,
        ),
        'dead_bug': const ExerciseIllustrationAsset(
          exerciseId: 'dead_bug',
          title: 'Dead Bug',
          pattern: ExerciseMovementPattern.deadBug,
          equipmentVisual: IllustrationEquipmentVisual.none,
          startCaption: 'Start arms up and knees at 90° with lower back pressed flat.',
          endCaption: 'Extend opposite arm and leg slowly while keeping trunk still.',
          license: firstPartyIllustrationLicense,
        ),
        'cable_woodchop': const ExerciseIllustrationAsset(
          exerciseId: 'cable_woodchop',
          title: 'Cable Woodchop',
          pattern: ExerciseMovementPattern.cableWoodchop,
          equipmentVisual: IllustrationEquipmentVisual.cable,
          startCaption: 'Stand side-on gripping handle with tall braced posture.',
          endCaption: 'Rotate torso diagonally across body under full control.',
          license: firstPartyIllustrationLicense,
        ),
        'hanging_knee_raise': const ExerciseIllustrationAsset(
          exerciseId: 'hanging_knee_raise',
          title: 'Hanging Knee Raise',
          pattern: ExerciseMovementPattern.hangingKneeRaise,
          equipmentVisual: IllustrationEquipmentVisual.pullUpBar,
          startCaption: 'Hang steadily with legs together and zero body swing.',
          endCaption: 'Curl knees and pelvis upward toward chest smoothly.',
          license: firstPartyIllustrationLicense,
        ),
        'bicycle_crunch': const ExerciseIllustrationAsset(
          exerciseId: 'bicycle_crunch',
          title: 'Bicycle Crunch',
          pattern: ExerciseMovementPattern.bicycleCrunch,
          equipmentVisual: IllustrationEquipmentVisual.none,
          startCaption: 'Lift shoulder blades lightly with hands beside ears.',
          endCaption: 'Rotate ribcage toward opposite knee while extending other leg.',
          license: firstPartyIllustrationLicense,
        ),

        // Cardio (4)
        'treadmill_brisk_walk': const ExerciseIllustrationAsset(
          exerciseId: 'treadmill_brisk_walk',
          title: 'Treadmill Brisk Walk',
          pattern: ExerciseMovementPattern.treadmillWalk,
          equipmentVisual: IllustrationEquipmentVisual.treadmill,
          startCaption: 'Walk tall near center of belt with relaxed arm swing.',
          endCaption: 'Maintain steady brisk stride with mid-foot landing.',
          license: firstPartyIllustrationLicense,
        ),
        'stationary_bike': const ExerciseIllustrationAsset(
          exerciseId: 'stationary_bike',
          title: 'Stationary Bike',
          pattern: ExerciseMovementPattern.stationaryBike,
          equipmentVisual: IllustrationEquipmentVisual.stationaryBike,
          startCaption: 'Set seat height for a slight knee bend at pedal bottom.',
          endCaption: 'Pedal smoothly in full circles with steady cadence.',
          license: firstPartyIllustrationLicense,
        ),
        'rowing_machine': const ExerciseIllustrationAsset(
          exerciseId: 'rowing_machine',
          title: 'Rowing Machine',
          pattern: ExerciseMovementPattern.rowingMachine,
          equipmentVisual: IllustrationEquipmentVisual.rower,
          startCaption: 'Catch: shins vertical, arms straight, slight forward hinge.',
          endCaption: 'Drive legs first, then hinge back and pull handle to ribs.',
          license: firstPartyIllustrationLicense,
        ),
        'jump_rope': const ExerciseIllustrationAsset(
          exerciseId: 'jump_rope',
          title: 'Jump Rope',
          pattern: ExerciseMovementPattern.jumpRope,
          equipmentVisual: IllustrationEquipmentVisual.jumpRope,
          startCaption: 'Keep elbows tucked and turn rope using compact wrists.',
          endCaption: 'Rebound lightly on balls of feet with soft knees.',
          license: firstPartyIllustrationLicense,
        ),

        // Full Body (4)
        'barbell_deadlift': const ExerciseIllustrationAsset(
          exerciseId: 'barbell_deadlift',
          title: 'Barbell Deadlift',
          pattern: ExerciseMovementPattern.barbellDeadlift,
          equipmentVisual: IllustrationEquipmentVisual.barbell,
          startCaption: 'Set bar over mid-foot, brace lats, and wedge hips.',
          endCaption: 'Push floor away and stand tall to locked hips and knees.',
          license: firstPartyIllustrationLicense,
        ),
        'kettlebell_goblet_squat': const ExerciseIllustrationAsset(
          exerciseId: 'kettlebell_goblet_squat',
          title: 'Kettlebell Goblet Squat',
          pattern: ExerciseMovementPattern.gobletSquat,
          equipmentVisual: IllustrationEquipmentVisual.kettlebell,
          startCaption: 'Hold kettlebell close to chest and sit between knees.',
          endCaption: 'Drive evenly through feet back to upright posture.',
          license: firstPartyIllustrationLicense,
        ),
        'burpee': const ExerciseIllustrationAsset(
          exerciseId: 'burpee',
          title: 'Burpee',
          pattern: ExerciseMovementPattern.burpee,
          equipmentVisual: IllustrationEquipmentVisual.none,
          startCaption: 'Drop hands down and step or jump cleanly into plank.',
          endCaption: 'Return feet under hips and stand or jump upright.',
          license: firstPartyIllustrationLicense,
        ),
        'dumbbell_thruster': const ExerciseIllustrationAsset(
          exerciseId: 'dumbbell_thruster',
          title: 'Dumbbell Thruster',
          pattern: ExerciseMovementPattern.thruster,
          equipmentVisual: IllustrationEquipmentVisual.dumbbell,
          startCaption: 'Rack dumbbells on shoulders and descend into full squat.',
          endCaption: 'Drive up explosively and press dumbbells straight overhead.',
          license: firstPartyIllustrationLicense,
        ),
      });

  /// Curated registry of verified CC BY 3.0 Wikimedia Commons human exercise
  /// demonstration videos (creator: FitnessScape). Only exact movement matches
  /// with verified Creative Commons licensing are included.
  static final Map<String, ExerciseDemonstrationVideo> _demonstrationVideosById =
      Map<String, ExerciseDemonstrationVideo>.unmodifiable({
        'barbell_bench_press': const ExerciseDemonstrationVideo(
          exerciseId: 'barbell_bench_press',
          title: 'Barbell Bench Press demonstration',
          mediaUrl:
              'https://commons.wikimedia.org/wiki/Special:FilePath/Bench_press_-_exercise_demonstration_video.webm',
          formatLabel: 'WebM',
          isOnlineOnly: true,
          license: MediaLicenseInfo(
            licenseName: 'CC BY 3.0',
            licenseUrl: _ccBy30Url,
            sourceName: 'Wikimedia Commons',
            sourceUrl:
                'https://commons.wikimedia.org/wiki/File:Bench_press_-_exercise_demonstration_video.webm',
            attributionText: 'FitnessScape, via Wikimedia Commons (CC BY 3.0)',
          ),
          notes:
              'Online demonstration clip. Plays on devices supporting WebM video.',
        ),
        'incline_bench_press': const ExerciseDemonstrationVideo(
          exerciseId: 'incline_bench_press',
          title: 'Incline Bench Press demonstration',
          mediaUrl:
              'https://commons.wikimedia.org/wiki/Special:FilePath/Incline_press_-_exercise_demonstration_video.webm',
          formatLabel: 'WebM',
          isOnlineOnly: true,
          license: MediaLicenseInfo(
            licenseName: 'CC BY 3.0',
            licenseUrl: _ccBy30Url,
            sourceName: 'Wikimedia Commons',
            sourceUrl:
                'https://commons.wikimedia.org/wiki/File:Incline_press_-_exercise_demonstration_video.webm',
            attributionText: 'FitnessScape, via Wikimedia Commons (CC BY 3.0)',
          ),
          notes:
              'Online demonstration clip. Plays on devices supporting WebM video.',
        ),
        'barbell_back_squat': const ExerciseDemonstrationVideo(
          exerciseId: 'barbell_back_squat',
          title: 'Barbell Back Squat demonstration',
          mediaUrl:
              'https://commons.wikimedia.org/wiki/Special:FilePath/Squat_-_exercise_demonstration_video.webm',
          formatLabel: 'WebM',
          isOnlineOnly: true,
          license: MediaLicenseInfo(
            licenseName: 'CC BY 3.0',
            licenseUrl: _ccBy30Url,
            sourceName: 'Wikimedia Commons',
            sourceUrl:
                'https://commons.wikimedia.org/wiki/File:Squat_-_exercise_demonstration_video.webm',
            attributionText: 'FitnessScape, via Wikimedia Commons (CC BY 3.0)',
          ),
          notes:
              'Online demonstration clip. Plays on devices supporting WebM video.',
        ),
        'barbell_deadlift': const ExerciseDemonstrationVideo(
          exerciseId: 'barbell_deadlift',
          title: 'Barbell Deadlift demonstration',
          mediaUrl:
              'https://commons.wikimedia.org/wiki/Special:FilePath/Deadlift_-_exercise_demonstration_video.webm',
          formatLabel: 'WebM',
          isOnlineOnly: true,
          license: MediaLicenseInfo(
            licenseName: 'CC BY 3.0',
            licenseUrl: _ccBy30Url,
            sourceName: 'Wikimedia Commons',
            sourceUrl:
                'https://commons.wikimedia.org/wiki/File:Deadlift_-_exercise_demonstration_video.webm',
            attributionText: 'FitnessScape, via Wikimedia Commons (CC BY 3.0)',
          ),
          notes:
              'Online demonstration clip. Plays on devices supporting WebM video.',
        ),
      });
}
