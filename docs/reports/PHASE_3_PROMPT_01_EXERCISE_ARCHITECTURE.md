# Phase 3 Prompt 1 — Exercise Library Architecture & Built-in Catalog

**Date:** 2026-12-08  
**Status:** Implemented; ready for Prompt 02.  
**Scope:** Domain/data foundation, local built-in catalog, repository wiring, tests, and a source-only custom exercise migration. No catalog UI or custom exercise authoring was added.

## Executive summary

Verified the existing Flutter feature structure, authentication/profile startup composition, and five-tab shell before changing files. Added exactly 12 stable exercise categories and 54 complete built-in exercises as local Dart data. The immutable model validates IDs, text, instructions, muscle lists, source/owner relationship, and timestamps. The repository can return built-ins synchronously/offline and optionally read authenticated custom exercises through a Supabase adapter. The exercise repository is injected independently of the auth/profile repositories, so it exists even when Supabase initialization is unavailable.

The built-in catalog is never inserted into the custom exercise table. A migration for custom records is prepared only; it was not executed. Existing authentication, onboarding, profile, goals, theming, and five-tab navigation remain in place. Workouts remains its existing empty presentation destination until a later prompt adds browsing UI.

## Files created

- `lib/features/workouts/domain/exercise_category.dart`
- `lib/features/workouts/domain/exercise.dart`
- `lib/features/workouts/domain/exercise_repository.dart`
- `lib/features/workouts/data/exercise_catalog.dart`
- `lib/features/workouts/data/exercise_repository.dart`
- `lib/features/workouts/data/custom_exercise_gateway.dart`
- `lib/features/workouts/presentation/exercise_repository_scope.dart`
- `lib/features/workouts/presentation/exercise_category_icons.dart`
- `supabase/migrations/202612080002_exercise_library.sql`
- `test/features/workouts/domain/exercise_catalog_test.dart`
- `test/features/workouts/data/exercise_repository_test.dart`

## Files modified

- `lib/app/auth_startup.dart` — selects local-only repository on unavailable startup and local-plus-Supabase custom reader on initialized startup.
- `lib/app/fit_track_app.dart` — injects `ExerciseRepositoryScope` above `MaterialApp`; defaults to the local catalog for test and offline construction.
- `lib/main.dart` — passes exercise repository selected from startup.
- `test/app/auth_startup_test.dart` — verifies built-ins are available in initialized and unavailable startup branches.
- `ARCHITECTURE.md`
- `PROJECT_SPEC.md`
- `IMPLEMENTATION_STATUS.md`
- `DEVELOPMENT_LOG.md`

No dependencies or platform settings were changed.

## Categories and stable IDs

| Stable ID | Category | Icon representation |
| --- | --- | --- |
| `chest` | Chest | `fitness_center` |
| `back` | Back | `accessibility_new` |
| `shoulders` | Shoulders | `sports_gymnastics` |
| `biceps` | Biceps | `sports_martial_arts` |
| `triceps` | Triceps | `sports_handball` |
| `forearms` | Forearms | `front_hand` |
| `legs` | Legs | `directions_walk` |
| `glutes` | Glutes | `accessibility` |
| `calves` | Calves | `directions_run` |
| `core` | Core | `self_improvement` |
| `cardio` | Cardio | `directions_bike` |
| `full_body` | Full Body | `electric_bolt` |

These icon names map to built-in Material icons and require no image assets or network access.

## Built-in catalog and distribution

The Dart catalog and tests assert exactly **54 unique entries**, each assigned to one of the 12 valid category IDs. Counts are Chest 5, Back 5, Shoulders 5, Biceps 5, Triceps 4, Forearms 4, Legs 5, Glutes 4, Calves 4, Core 5, Cardio 4, and Full Body 4.

### Chest (5)

1. Barbell Bench Press
2. Incline Bench Press
3. Push-Up
4. Cable Chest Fly
5. Pec Deck

### Back (5)

1. Lat Pulldown
2. Barbell Bent-Over Row
3. Seated Cable Row
4. Assisted Pull-Up
5. Single-Arm Dumbbell Row

### Shoulders (5)

1. Seated Dumbbell Shoulder Press
2. Dumbbell Lateral Raise
3. Face Pull
4. Arnold Press
5. Reverse Pec Deck

### Biceps (5)

1. Barbell Curl
2. Incline Dumbbell Curl
3. Hammer Curl
4. Preacher Curl
5. Cable Biceps Curl

### Triceps (4)

1. Cable Triceps Pushdown
2. Overhead Dumbbell Triceps Extension
3. Close-Grip Bench Press
4. Bench Dip

### Forearms (4)

1. Seated Wrist Curl
2. Reverse Wrist Curl
3. Farmer Carry
4. Dead Hang

### Legs (5)

1. Barbell Back Squat
2. Leg Press
3. Bulgarian Split Squat
4. Dumbbell Romanian Deadlift
5. Leg Extension

### Glutes (4)

1. Barbell Hip Thrust
2. Glute Bridge
3. Cable Glute Kickback
4. Kettlebell Swing

### Calves (4)

1. Standing Calf Raise
2. Seated Calf Raise
3. Single-Leg Calf Raise
4. Leg Press Calf Press

### Core (5)

1. Front Plank
2. Dead Bug
3. Cable Woodchop
4. Hanging Knee Raise
5. Bicycle Crunch

### Cardio (4)

1. Treadmill Brisk Walk
2. Stationary Bike
3. Rowing Machine
4. Jump Rope

### Full Body (4)

1. Barbell Deadlift
2. Kettlebell Goblet Squat
3. Burpee
4. Dumbbell Thruster

Each entry has a stable slug ID, a concise description, setup and movement steps plus practical form guidance, primary and secondary muscle labels, equipment, difficulty, exercise type, and built-in source. Built-ins have no owner ID or creation/update timestamps because they are versioned with the app. All names are distinct and none are placeholders.

## Model and repository architecture

- `ExerciseCategory` has stable ID, display name, and Material icon key with JSON serialization.
- `Exercise` is immutable; list fields are copied and unmodifiable. It contains stable ID, category ID, name, description, instructions, primary/secondary muscles, equipment, difficulty, type, source, optional owner, and optional UTC creation/update timestamps.
- Enums are `ExerciseDifficulty` (beginner/intermediate/advanced), `ExerciseType` (strength/cardio/bodyweight), `ExerciseSource` (builtIn/custom), and `Equipment`.
- Constructor and deserializer validation normalize text/list values and reject invalid IDs, blank required values, empty instructions/muscles, invalid owner/source combinations, and reversed timestamps. Invalid serialized fields are normalized to a safe `FormatException`.
- `ExerciseRepository` returns local built-ins synchronously (all, by category, and direct by built-in ID) and defines async ID lookup and current-user custom collection retrieval with typed success/failure results.
- `LocalExerciseRepository` is network-independent for built-ins. Optional `SupabaseCustomExerciseGateway` reads `custom_exercises` with an explicit active-user filter; repository validates owner UUID, returned owner, and category. A session change during the request is rejected. Query failures are mapped to safe categories.
- Startup composition adds `ExerciseRepositoryScope` without coupling it to auth availability. Built-ins remain retrievable after failed/missing Supabase setup. Custom retrieval reports unavailable or unauthenticated as appropriate.

## Database migration status

`supabase/migrations/202612080002_exercise_library.sql` creates a user-owned `public.custom_exercises` table. It includes UUID identity and `auth.users(id)` owner foreign key, category/value constraints, instruction/muscle/equipment arrays, difficulty/type constraints, creation/update timestamps and the previously defined timestamp trigger, an owner/name index, and authenticated-only RLS with `auth.uid() = user_id` in `USING` and `WITH CHECK`. Built-ins are deliberately not stored in this table.

The SQL was reviewed as a source file only. It was **not applied** to local or live Supabase. The custom reader requires the migration to be applied before custom rows can be read in a real deployment.

## Tests and verification

- `flutter pub get` — completed; dependency resolution succeeded and no package changes were needed.
- `dart format lib test` — completed; final pass formatted 74 Dart files with no remaining changes.
- `flutter analyze` — **No issues found**.
- Focused `flutter test test/features/workouts --concurrency=1` — **12 tests passed**.
- Full `flutter test --concurrency=1` — **120 tests: 119 passed, 1 skipped**. The single skipped test requires compile-time defines from `config/supabase.local.json` and is intentionally skipped by the default test command.
- `git diff --check` — passed; Git may print Windows line-ending conversion notices, which are not whitespace errors.
- Tests cover category IDs/names/icon metadata, exact catalog count and distribution, unique IDs/names, required detail completeness, required named exercises, model serialization and invalid values, equipment normalization, repository lookup, offline availability, custom owner scoping, session changes, empty custom results, startup injection, and safe errors.

No live Supabase request, database migration, or physical-device verification was performed.

## Existing feature preservation

The current auth repository/session controller, profile repositories/onboarding/editor, Fitness Goals implementation, Material 3 themes, and five destinations were left intact. Startup only gained an independent exercise repository dependency. The Workouts screen remains its previous empty-state widget, so this prompt establishes its data foundation without starting the next UI prompt.

## Limitations and remaining work

- No exercise browsing, search, filtering UI, detail screen, or custom exercise authoring was added.
- Custom table permissions and RLS need verification after the migration is applied in an approved Supabase environment.
- Exercise wording provides general form guidance, not individualized coaching.

## Completion

The requested architecture, 12 categories, 54 offline catalog entries, repository foundation, migration source, automated tests, and permanent documentation are implemented. **Prompt 01/05 is complete.**
