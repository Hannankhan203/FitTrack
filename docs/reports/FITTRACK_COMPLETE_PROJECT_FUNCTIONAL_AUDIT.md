# FitTrack Complete Project Functional Audit

## 1. Executive summary

**Release assessment — NOT READY for broader release.** Estimated completion **58%** under the conservative scoring method below. This is a source- and fixture-based assessment, with the Android observations supplied by the user. No live database, device, or authenticated session was accessed. The reported strength and cardio saves are high-severity failures until reproduced and verified with a dedicated test account. Nutrition meal saving reportedly succeeded on the device; this establishes one workflow observation only.

The application has substantial presentation, domain, and repository implementations. The main uncertainty is the deployed schema and the actual responses to failed writes. Local migrations describe 23 versions, including later changes to strength load normalization and cardio references. A migration file is not evidence of deployment. No application, tests, migrations, configuration, or user records were changed.

## 2. Feature inventory

Status applies to the complete workflow, not merely the presence of a screen. **UNVERIFIED** means source or fixture evidence exists but live end-to-end operation was not established. **FAIL** records the supplied device observation. No workflow is marked PASS on fixture tests alone.

Paths below are relative to `lib/features/`. Each row names the presentation and data areas responsible. Database dependencies are expanded in section 4. Unless noted, actual user-visible results and device behavior are unverified.

| Feature / expected workflow | Source and evidence | Status |
| --- | --- | --- |
| Login, validation, invalid credentials, session restore and logout | `auth/presentation/login_page.dart`, `auth/domain/auth_session_controller.dart`, `auth/data/supabase_auth_repository.dart`; session tests use fakes | UNVERIFIED |
| Register, confirmation, duplicate-safe feedback | `auth/presentation/sign_up_page.dart`, `auth/domain/registration.dart`; SDK registration and confirmation handling | UNVERIFIED |
| Recovery, callback, password update and signed-in password change | `auth/presentation/{forgot_password_page,password_update_page,change_password_page}.dart`, auth repository and startup | UNVERIFIED |
| Profile onboarding, edit personal and fitness information, account metadata | `profile/presentation/profile_onboarding_page.dart`, `profile_page.dart`, `profile/data/supabase_profile_repositories.dart` | UNVERIFIED |
| Fitness targets create/edit/complete | `profile/presentation/fitness_goals_page.dart`, `profile/domain/fitness_targets.dart`, profile repositories | UNVERIFIED |
| Home greeting, daily goals, activity, meals, water, steps, weight, quick actions and refresh | `home/presentation/home_page.dart`, `home_dashboard_content.dart`, `home/domain/home_dashboard_repository.dart`; partial results represented separately | UNVERIFIED |
| Home weekly summaries and date rollover | `home/presentation/home_dashboard_weekly_section.dart`, home repository; focused fixture tests passed | UNVERIFIED |
| Exercise library search, filters, details, custom create/edit/delete | `workouts/presentation/{workouts_page,exercise_details_page,exercise_form_page}.dart`, `workouts/data/exercise_repository.dart`, bundled catalog and custom gateway | UNVERIFIED |
| Manual strength/bodyweight logging, sets, repetitions, mass and per-hand/load basis | `workouts/presentation/workout_logging_page.dart`, session repository and gateway; reported three-set save failed | FAIL |
| Workout templates, edit, batch manual logging and handoff | `workouts/presentation/{workout_templates_page,workout_template_editor_page}.dart`, template repository/gateway and session repository | UNVERIFIED |
| Active session and completion, history, details, record edits/deletion | `workouts/presentation/{active_workout_page,workout_history_page}.dart`, `workouts/data/workout_session_gateway.dart`; current logging also uses manual completed records | UNVERIFIED |
| Workout volume, estimated duration and personal records | `workouts/domain/{workout_analytics,workout_load,strength_duration_estimator}.dart`; completed sets and load metadata determine calculations | UNVERIFIED |
| Cardio types, duration, distance, calories and save | `workouts/presentation/workout_logging_page.dart`, `cardio/domain/cardio_activity.dart`, `cardio/data/supabase_cardio_activity_repository.dart`; stationary cycling save reported failed | FAIL |
| Cardio history, detail edit/delete, pace/speed, aggregate | `cardio/presentation/{cardio_section_page,cardio_activity_details_page,cardio_activity_form_page}.dart`, `cardio/domain/cardio_analytics.dart` | UNVERIFIED |
| Nutrition overview, calorie/macronutrient targets and trends | `nutrition/presentation/{daily_nutrition_dashboard_page,nutrition_goals_page}.dart`, `nutrition/data/supabase_nutrition_goals_repository.dart`, nutrition analytics | UNVERIFIED |
| Food search, details, serving selection and custom foods | `nutrition/presentation/{food_page,food_detail_page,custom_food_form_page}.dart`, `nutrition/data/{combined_food_repository,supabase_custom_food_repository,built_in_food_catalog}.dart` | UNVERIFIED |
| Meal add/edit/delete and history, breakfast/lunch/dinner/snacks | `nutrition/presentation/{daily_meals_page,meal_entry_form_page}.dart`, `nutrition/data/supabase_meal_repository.dart`; one apple breakfast reportedly saved | UNVERIFIED |
| Hydration logging, unit conversion, goals, history and edit/delete | `hydration/presentation/{hydration_page,hydration_history_page}.dart`, `hydration/data/supabase_hydration_repositories.dart` | UNVERIFIED |
| Weight records, units, history, edit/delete, target and trend | `weight/presentation/{weight_management_page,weight_record_form_page,weight_history_page,weight_goal_form_page}.dart`, `weight/data/supabase_weight_repositories.dart` | UNVERIFIED |
| Daily steps record, goal, history and details | `steps/presentation/{daily_steps_page,daily_steps_record_form_page,daily_steps_history_page,step_record_details_page,step_goal_form_page}.dart`, `steps/data/supabase_daily_steps_repository.dart` | UNVERIFIED |
| Progress weekly, weight, activity, workout, nutrition and cardio analytics, range selection | `progress/presentation/progress_page.dart`, `progress/data/progress_activity_history_repository.dart`, `progress/domain/weekly_progress_analytics.dart`; partial source states and date ranges | UNVERIFIED |
| Progress history and goal completion | `progress/domain/{activity_history,goal_completion_analytics,progress_analytics_range}.dart`, progress page; multiple independent source repositories | UNVERIFIED |
| Progress photo gallery, upload, comparison, detail and deletion | `progress_photos/presentation/{progress_photo_history_page,progress_photo_upload_page,progress_photo_detail_page,progress_photo_comparison_page}.dart`, photo repositories and gateway; separate object and metadata operations | UNVERIFIED |
| Appearance selection and persistence | `settings/presentation/settings_page.dart`, `settings/data/appearance_preference_repository.dart`; local preferences | UNVERIFIED |
| Reminder preferences and privacy information | `settings/presentation/{notification_preferences_panel,privacy_information_page}.dart`, `settings/data/notification_preferences_repository.dart`; local preference persistence alone does not prove notification delivery | PARTIAL |
| Personal data export and account controls | `account_data/presentation/personal_data_page.dart`, `account_data/data/supabase_personal_data_repository.dart`; export collects categories and private photos; deletion depends on deployed function | UNVERIFIED |

The app shell and repository wiring are in `lib/app/presentation/app_shell.dart` and `lib/app/auth_startup.dart`. Startup initializes a validated client through `lib/core/config/supabase_config.dart` and `lib/core/services/supabase_initializer.dart`. The local JSON asset is declared in `pubspec.yaml` and ignored by Git. Configuration values were not printed. No remote configuration was inspected.

## 3. Reported save failures

### Strength

The reported three-set save ends in the generic unavailable message. In `workout_logging_page.dart` `_save` validates the form and exercise, resolves the chosen load type, unit and basis, constructs completed `WorkoutSetDraft`s, estimates duration, then constructs `WorkoutManualExerciseDraft`. `WorkoutLoadNormalizer` converts mass to total kg with fixed-point rounding; bodyweight, plate and resistance loads carry distinct metadata. A built-in exercise uses its catalog ID, not a database exercise UUID. Custom references carry the current owner's ID.

`SupabaseWorkoutSessionRepository.logManualExercise` checks the session identity and known reference, validates load metadata, and sends the ordered set payload to `SupabaseWorkoutSessionGateway.logManualExercise`. The gateway calls `fittrack_log_manual_strength_exercise_v2` with exercise ID/source/owner/name, duration and provenance, and `p_sets`. Migration 023 defines the RPC, which inserts a completed session, session exercise and sets in one database operation. It checks set counts, repetitions and canonical load consistency. The repository parses the returned session and checks status, manual flag, name and duration. Only after success does the UI clear the form and refresh summaries and recent history. A refresh failure is therefore separate from the displayed save failure.

**High-confidence source concern, unconfirmed device cause** — the gateway casts the RPC response to `Map` without requesting a singular representation. The RPC returns the composite table type `public.workout_sessions`. PostgREST documents array responses by default and `.single()` requests an object. If the deployed endpoint returns a one-element array, the cast throws after the database operation has succeeded. The repository catches the error as unexpected and the UI reports the generic failure. This could leave a saved record and make a retry duplicate it. The mocked gateway tests return a map directly and cannot resolve the wire-format question. Confirm the actual response shape and check history before retrying. The observed generic message alone does not prove this cause.

Other possibilities include missing migration 023 or stale RPC metadata, network failure, and a backend response error. The gateway maps SQLSTATE classes and unexpected exceptions into coarse categories. No live response or deployed migration history was available. See [PostgREST resource representation](https://docs.postgrest.org/en/stable/references/api/resource_representation.html).

### Cardio

`workout_logging_page.dart` `_saveCardio` validates the form and combines hours, minutes and seconds. The example is 600 seconds, 2 km and 20 kcal. The selected stationary bike is represented by `stationary_bike` and `stationary_cycling`; an optional reference and name snapshot accompany the activity. `CardioActivityDraft.toDatabaseJson` emits the column names, UTC timestamp and nullable optional values. The repository validates the reference and calls `SupabaseCardioActivityGateway.insertOwned`, which inserts into `cardio_activities` and requests the returned row. The repository decodes it before reporting success. The success branch refreshes summaries and history separately.

Migration 005 defines the base columns and duration bound, 019 adds reference columns and validation, and 020 validates built-in IDs and canonical names. The local catalog and 020 both contain `stationary_bike` / `Stationary Bike`. The example values fit the source constraints. A deployment lacking the newer columns or trigger definitions can reject the insert. The generic unavailable message can also represent connectivity or unexpected failures. A successful insert followed by decode failure would instead ordinarily map to invalid data. The reported message does not establish which stage failed. No live insert or read was attempted.

### Nutrition comparison

`MealEntryDraft` snapshots nutrients for the consumed quantity and the calendar date. `SupabaseMealRepository.add` creates an ID and owner-scoped row, and `SupabaseMealGateway.insert` writes `meal_entries` with `.select().single()`. The repository decodes the returned row. Migration 009 stores food and nutrient snapshots without requiring a live food foreign key. This path differs from the strength RPC and cardio's newer reference columns. The successful meal observation suggests the app had some working connectivity and session context at that time. It cannot establish that all workout migrations, RPCs or subsequent requests succeeded.

## 4. Backend and data contracts

Source migration sequence and dependencies are listed below. Actual remote migration history, function availability and runtime responses remain unverified. Application paths obtain the current authenticated user and pass owner-scoped operations; policies and ownership columns are defined in the migrations. This is a functional compatibility review of ordinary application access, not an access-control assessment.

| Versions | Source-defined objects and functional role |
| --- | --- |
| 001 | `profiles`, `fitness_profiles`, `fitness_targets`, shared timestamp helper |
| 002–003 | `custom_exercises`, validation and per-owner name uniqueness; built-ins remain in the Dart catalog |
| 004 | `workout_templates`, `workout_template_exercises`, `workout_sessions`, `workout_session_exercises`, `workout_sets`; session/template RPCs and ordering triggers |
| 005–006 | `cardio_activities`, time and distance constraints, cardio aggregate RPC |
| 007 | `daily_step_records`, `daily_step_goals`; calendar-date storage and validation |
| 008–010 | `food_items`, `meal_entries`, `nutrition_daily_goals`; nutrient snapshots and separate goals |
| 011–012 | `hydration_entries`, `hydration_daily_goals`, `weight_records`, `weight_goals` |
| 013 | `progress_photos` and private `progress-photos` storage integration |
| 014–016 | `account_deletion_operations`, table privilege adjustments; account deletion also requires the separately deployed function |
| 017–018 | Manual strength and template logging RPCs, manual session fields |
| 019–021 | Optional cardio exercise references, built-in validation and custom cardio optional fields |
| 022–023 | Load type/unit/basis and duration provenance, canonical mass normalization and versioned strength RPCs |

The source uses explicit owner fields, current-user checks and owner-scoped reads. The migrations define row policies for normal authenticated access. Actual grants, policy deployment, function signatures and storage configuration were not queried. Photo upload and metadata are separate operations, so interruption and cleanup need integration testing. Do not infer database state from the local migration list.

## 5. Issue register

| ID / severity | Evidence, impact and reproduction | Recommendation and confidence |
| --- | --- | --- |
| FT-01 HIGH | Reported strength save fails after selecting a strength exercise and entering three sets. Expected completed session and sets. Actual generic retry message. `workout_session_gateway.dart:118`, repository `logManualExercise`, migration 023. Possible successful write followed by response cast failure; live cause unknown. | Check the response shape and history with a dedicated account, then align response handling and add an HTTP-contract regression test if confirmed. High confidence in the source assumption, unverified as device cause. |
| FT-02 HIGH | Reported stationary cycling save with 10 min, 20 kcal, 2 km fails. Expected saved activity. Generic unavailable message. `cardio_activity_gateway.dart:65`, `supabase_cardio_activity_repository.dart:26`, migrations 005/019/020. | Confirm deployed columns and sanitized response category in a dedicated environment; verify insert and read-back. Root cause unknown. High confidence in reported impact, low in cause. |
| FT-03 MEDIUM | Both save paths collapse several backend failures into broad UI messages. A user cannot distinguish a retryable outage from a response-processing failure. Relevant gateway `_guard` methods and `workout_logging_page.dart` error mapping. | Preserve safe diagnostic categories and distinguish confirmed persistence from refresh/parse failure. High confidence from source; no sensitive payload logging. |
| FT-04 MEDIUM | Local mocked repository tests do not exercise the actual PostgREST response for the strength RPC. A map-only fake can hide response-shape differences. `test/features/workouts/data/supabase_workout_session_repositories_test.dart:80`. | Add transport-contract coverage after confirming the actual response, including retry behavior. High confidence. |
| FT-05 MEDIUM | Existing auth tests have 7 failures and Workouts tests 81 timeouts on the committed baseline and current tree, documented in `FITTRACK_MOTION_FINAL_AUDIT_REPORT.md`. These obscure functional regressions. | Repair ambiguous finders and route waiting; replace settling against continuous motion in the Workouts test harness. High confidence in test failures, underlying app behavior not proven by them. |
| FT-06 INFORMATIONAL | Notification preferences persist locally; the inspected repository stores booleans. Persistence does not demonstrate scheduling or delivery. `settings/data/notification_preferences_repository.dart`. | Verify actual notification delivery separately on supported platforms before advertising reminders as operational. High confidence about storage, delivery unverified. |
| FT-07 INFORMATIONAL | Local migrations 022/023 contain reconstructed schema assumptions and changes to existing records. Deployment status is unknown. | Compare the intended deployment history and schema in an authorized staging environment before release. No deployment performed. |

## 6. Completion scorecard

Scores are conservative judgment estimates of operational readiness, not measured percentages of code. Fixture evidence earns partial credit; missing live evidence and the reported failed saves reduce reliability and integration scores.

| Area | Weight | Score | Weighted points | Basis |
| --- | ---: | ---: | ---: | --- |
| Core feature implementation | 25 | 84% | 21 | Broad source inventory, with manual/device workflows unverified |
| End-to-end reliability | 25 | 40% | 10 | Two essential save failures; only one reported successful meal |
| Backend/database integration | 20 | 55% | 11 | Local schema and gateways present; live deployment and response contracts unverified |
| Data accuracy and analytics | 10 | 70% | 7 | Deterministic calculations and fixture tests, no real-data reconciliation |
| Error handling and resilience | 10 | 50% | 5 | Typed failures and partial states exist; ambiguous save outcomes remain |
| Testing and QA | 5 | 80% | 4 | Focused fixture tests pass; broader baseline failures and no live persistence test |
| Security and access control | 5 | Not assessed | 0 | Outside this functional review; no security assurance awarded |
| **Total** | **100** | | **58 / 100** | |

Core implementation 84%, backend integration 55%, functional reliability 40%, testing confidence 80%. These are category estimates. The unassessed category contributes no points to this conservative score and does not indicate a demonstrated defect.

## 7. Test and quality assessment

`C:\flutter\bin\flutter.bat --suppress-analytics test --no-pub --concurrency=1 <targets> --reporter expanded` was used for local fixture tests.

- `test/features/workouts/data/supabase_workout_session_repositories_test.dart`, `test/features/cardio/data/supabase_cardio_activity_repository_test.dart`, `test/features/nutrition/custom_meal_repositories_test.dart` — **47 passed**, exit 0.
- Home repository/content, nutrition meal/goals/analytics, cardio domain, workout domain, progress activity history, steps data and settings data targets — **205 passed**, exit 0. The 47-test run overlaps this group.
- Previous audit evidence in `FITTRACK_MOTION_FINAL_AUDIT_REPORT.md` — Auth 80 passed/7 failed, Workouts 0/81, Home 61 passed, motion 23 passed. The 88 failures were reproduced at baseline `8e724d3`. Workouts `_open` waits for settling while an ambient host ticks; auth failures include ambiguous finders and route assertions. These runs were not repeated here. The failing Workouts bodies did not reach their assertions.
- No live integration tests, SQL execution, device tests, full suite, or analyzer were run for this audit. Mocked gateway tests do not establish actual database writes or deployed response shape. Static migration contract tests cannot establish the installed schema.

## 8. Data integrity and normal access

`auth_startup.dart` constructs feature repositories from the initialized client. Repositories generally obtain the current user, check identity around asynchronous operations and validate returned owner fields. Gateways use owner filters or authenticated RPCs for normal operations. This does not establish deployed policy behavior. The strength RPC groups related writes in a single transaction; the post-write parsing risk is outside that transaction. Meal snapshots preserve historical nutrition values after catalog changes. Photo storage and metadata have separate failure and cleanup paths. Local preferences do not synchronize automatically across devices.

Date-only records use calendar dates while activity timestamps are UTC. Home and Progress collect independent sources and can present partial data. Workout estimates are heuristic, not measured duration. Only loaded mass contributes to weighted volume; per-hand mass is normalized to total kg. Verify calculations with representative records after persistence is confirmed. No live application data, credentials, or remote project resources were accessed.

## 9. Remediation roadmap

| Phase | Action and dependency |
| --- | --- |
| 0 | Resolve FT-01/02 using a dedicated test account and approved staging access. Check whether the failed save already created a record before retrying. Confirm deployed migration versions, response shape and safe error category. |
| 1 | Correct confirmed persistence contract defects and add transport-level tests covering write, response and read-back. Verify strength, cardio and meal lifecycles independently. Depends on Phase 0 evidence. |
| 2 | Verify photo upload/metadata recovery, date boundaries, unit conversions, partial summaries and analytics against controlled records. Depends on reliable writes. |
| 3 | Repair baseline test harness failures and verify reminder delivery and platform-specific behavior. Preserve assertions and keep tests independent of continuous animation. |
| 4 | Consider optional diagnostics and technical cleanup after core workflows are verified. Avoid changing data or configuration during this audit. |

## 10. Final verdict

Implemented source and passing fixture tests support many intended workflows. The two reported workout/cardio saves failed on the device, and their precise runtime causes remain unknown. Nutrition's one successful save does not validate other workflows. The release gate requires controlled save/read-back evidence, deployed schema compatibility, and resolution or explicit assessment of the remaining verification gaps. **Estimated completion 58%.**
