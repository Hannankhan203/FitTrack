# FitTrack — Workouts Redesign: Existing Architecture Audit and Implementation Plan

**Audit date:** 2026-12-15  
**Scope:** Static local source, migration, test, and documentation inspection only  
**Conclusion:** The existing domain and persistence tables are a useful base, but their current live-session lifecycle cannot be reused unchanged for post-workout logging. A small, explicit persistence/API adaptation and coordinated Home/Progress changes are needed.

## Executive summary

The Workouts destination currently combines an offline exercise library, custom exercise management, reusable templates, a live active-workout flow, a separate cardio activity area, and completed workout history. The five-tab application shell is stable and can remain unchanged.

Strength set data already has a good shape for manual records: one session can contain ordered exercise references and any number of set rows, and each set stores its own repetitions and kg weight. Templates already group exercises and planned set/target values. Cardio also already has a separate owner-scoped activity log with duration, calories, distance, dates, filters, and history.

The mismatch is the session lifecycle. Current UI starts a persisted `unfinished` session, periodically displays elapsed wall-clock time, and only records it as completed later. Home and Progress treat `completedAt - startedAt` as exercise duration. That elapsed span can include rest, breaks, or time away, so it must not be presented as actual strength exercise duration in the proposed manual system. Current cardio activity rows are not linked to the four cardio-typed exercise catalog entries.

Recommended approach: retain the existing tables/history and exercise references, add a single atomic post-workout save operation that creates a completed strength record and all exercise/set rows together, and record strength duration only when the user explicitly supplies it. Keep duration nullable and clearly label it as user-entered/recorded. Reuse the cardio repository for cardio logs, but decide whether the selector is based on the current `CardioActivityType` catalog or whether cardio exercise IDs must be linked to cardio records. Reuse the current template data/editor, replacing its “Start” action with a manual “Log from template” flow that lets the user enter actual values for each set.

No application code, tests, migrations, configuration, or remote resources were modified. Only this audit report was created.

## Audit scope and methodology

Inspected current source and source contracts for the Workouts page, exercise catalog/model/repository, live workout page and navigation, workout templates, history/details, workout session/set/template models and repository interfaces, repository adapters/gateways, cardio models/repositories/migration, Home aggregation, Progress analytics/activity history, app shell/startup injection, workout tests, and Phase 4 implementation reports.

This is source-backed review, not runtime or database verification. No Supabase connection, SQL execution, migration, or account-data inspection occurred. Migration 004 was inspected as local SQL source. The local candidate migration 016 was inspected only to confirm that its target inventory includes the five workout tables; it is not applied by this audit. No current remote schema state is claimed.

## Existing Workouts architecture

### Navigation and user-facing areas

- `lib/app/presentation/app_shell.dart:59-116` builds the five persistent destinations and keeps them mounted in an `IndexedStack`. Workouts is destination index 1; redesign does not require another bottom-navigation item.
- `lib/features/workouts/presentation/workouts_page.dart:232-324` switches between Library and Templates inside Workouts. The Library contains search, category/body-part filters, add custom exercise, Start workout, History, and a separate Cardio activities entry.
- Library exercise selection is routed through the shell callback to `ExerciseDetailsPage` (the shell route is in `app_shell.dart:48-56`). The local catalog is served offline; custom rows are read via the existing exercise repository.
- `WorkoutTemplatesPage` already supports list, create, edit, duplicate, delete, ordering, planned sets, optional target reps/kg, and notes. Each template currently exposes a **Start** action that creates a live session (`workout_templates_page.dart:350`).
- `CardioSectionPage` and `CardioActivityFormPage` are separate from strength sessions. The current Workouts Library card opens that existing cardio experience (`workouts_page.dart:185-191`, `:319-330`).
- `WorkoutHistoryPage` is a bounded, paginated completed-session view with filters/details. It fetches sessions, exercises, and set rows through repositories (`workout_history_page.dart:10-18`, `:31-47`, `:83-158`).

### Exercise library and metadata

`lib/features/workouts/domain/exercise.dart` models stable ID, name, category ID, description, ordered instructions, primary/secondary muscles, equipment, difficulty, exercise type, built-in/custom source, and custom owner/timestamps. IDs distinguish offline built-ins (stable slugs) from owner-scoped custom exercise UUIDs. `exercise_category.dart` supplies category metadata; `exercise_catalog.dart` contains 54 built-in records (the current widget contract asserts this count) and the `ExerciseType` values include strength, cardio, and bodyweight. Four catalog entries are typed as cardio (catalog lines 598-645). `ExerciseRepository`/`LocalExerciseRepository` preserves offline built-ins while custom exercise access is session-scoped.

The Library already provides useful search across exercise information and category filters. Exercise detail pages expose the current model's instructions and guidance. These are appropriate to retain; a manual log flow should select from the same repository and preserve source/owner identity.

### Current live workout flow

`lib/features/workouts/presentation/workout_session_navigation.dart:10-99` checks for an existing active session, offers Resume, otherwise starts a new session (optionally from a template), and pushes `ActiveWorkoutPage`.

`lib/features/workouts/presentation/active_workout_page.dart:42-57` owns a one-second periodic ticker. The page displays start time and elapsed time (`:425-430`), allows exercise add/remove/reorder and set logging, and exposes complete/abandon actions (`:330-390`, `:494-500`). There are no dedicated pause/resume controls; “Resume” means reopen the persisted unfinished session. Leaving the page leaves it active. Set entry stores per-set reps, weight in kg, `isCompleted`, and notes; the model validates positive reps, finite non-negative kg, and optional notes.

Current set rows are created during an unfinished session. Migration policies and RPCs restrict session child/set changes to that live state. The current flow is therefore not just a UI that can be removed; the storage write path also encodes active-session semantics.

### Data models and repositories

`lib/features/workouts/domain/workout_models.dart` defines `WorkoutSessionStatus` (`unfinished`, `completed`, `abandoned`), `WorkoutSession`, `WorkoutSessionExercise`, `WorkoutSet`, template counterparts, and polymorphic built-in/custom exercise references. `WorkoutSession` carries `startedAt`, optional `completedAt`/`abandonedAt`, status, name, optional source template, and notes. It has no explicit recorded-duration field. `WorkoutSet` records one set number, repetitions, kg weight, completion flag, and optional notes.

`lib/features/workouts/domain/workout_repositories.dart:83-180` separates template, session, history, batch-set, and analytics contracts. Session APIs are `startSession`, `activeSession`, update/complete/abandon, and active-session exercise operations; set APIs write/delete rows. History and analytics are read contracts over completed sessions. Owner IDs are intentionally repository-derived.

The Supabase adapters in `lib/features/workouts/data/` use the existing authenticated client/session. Their gateway/repository boundary returns typed failures and checks ownership. `WorkoutRepositoryScope` (`presentation/workout_repository_scope.dart`) injects this existing bundle.

### Database contract and security

Local migration `supabase/migrations/202612080004_workout_foundation.sql` defines five tables:

| Table | Purpose and relevant fields |
|---|---|
| `workout_templates` | UUID template, `owner_user_id`, name/description, created/updated timestamps. |
| `workout_template_exercises` | Ordered exercise references, planned set count, optional target reps/kg, notes. |
| `workout_sessions` | Owner, optional `source_template_id`, name, `started_at`, `completed_at`, `abandoned_at`, lifecycle status, notes. |
| `workout_session_exercises` | Ordered built-in/custom exercise reference plus copied plan fields. |
| `workout_sets` | Parent exercise, ordered set number, positive repetitions, numeric kg weight, completion flag and notes. |

All five use UUID identities and owner references to `auth.users(id)`. Composite parent/owner foreign keys prevent cross-owner child relationships. Built-in exercise IDs are slugs and custom IDs are owner UUID references; they are intentionally polymorphic because built-in exercises have no SQL row. Templates/session children cascade from parents; auth deletion cascades owner records. `workout_sessions.source_template_id` uses `ON DELETE RESTRICT`, so a template referenced by session history cannot be deleted unless the design preserves a source snapshot or separately resolves the restriction.

Migration 004 enables RLS and owner-scoped authenticated policies. Session exercise/set reads are owner-scoped, while child insert/update/delete policies require an unfinished parent. RPCs include template create/update/replace, start session, update active workout, add/reorder/remove active exercises, finish session, save/delete set, prior performance, and `fittrack_workout_analytics`. Function execute is revoked from PUBLIC/anon and granted to authenticated for these application RPCs. Update timestamp triggers call the shared helper from migration 001. Indexes support owner/template ordering, owner/session history and child/set ordering, and exercise-performance reads.

Separate local migration `202612080005_cardio_activities.sql` creates `cardio_activities`, with owner UUID, `activity_type_id`, activity timestamp, duration seconds, optional km distance/calories/notes, and timestamps. It has an owner/date index, updated-at trigger, owner-only RLS and authenticated CRUD. Cardio values use seconds, km, and kcal. `CardioActivityRepository` supports create/get/update/delete, analytics, and paginated/date-filtered history.

The later local candidate `202612140016_authenticated_table_privilege_hardening.sql` includes the five workout tables in its 20-table privilege target. This is local source context only; no remote permission state was queried in this audit.

## Current duration semantics and recommended treatment

There are currently two duration concepts:

1. **Strength:** no duration column exists. `WorkoutAnalyticsCalculator` (`workout_analytics.dart:124-144`) derives elapsed duration from `completedAt - startedAt` for completed sessions. Home daily and weekly aggregation similarly sums these timestamp differences (`home_dashboard_repository.dart:482-500`, `:674-686`). The active page presents a ticking elapsed clock. This is elapsed session time, not measured exercise time; it can include rests and interruptions.
2. **Cardio:** `cardio_activities.duration_seconds` is an explicitly entered required value (`202612080005_cardio_activities.sql:21-24`), represented in `CardioActivity` and used as logged duration. This is a manually recorded value, not a device measurement.

**Recommendation:** do not derive or fabricate strength duration from sets, reps, weights, or the time the form is open. Add an optional, validated `duration_seconds` (or equivalent explicitly recorded duration) for a manually logged strength workout in a future migration/domain contract. Leave it null when the user does not know or does not wish to enter it. Label display and summaries as **recorded duration** and disclose that the user entered it. Update Home/Progress duration aggregates to use that field and cardio's existing duration, and exclude null strength durations while preserving a visible unavailable/partial distinction. Do not silently reinterpret old elapsed `started_at`/`completed_at` spans as exercise duration; either retain them as legacy elapsed-session metadata or label legacy history explicitly. This approach needs a small migration and backward-compatible model/repository updates.

## Feature disposition

| Existing feature | Classification | Rationale / target disposition |
|---|---|---|
| Built-in and custom exercise library, category/body-part filters, search | **Retain** | Reuse the same catalog/repository, offline behavior, and owner checks. Keep useful exercise detail/instructions. |
| Exercise details page | **Retain** | It is a library reference experience and remains useful before logging. |
| Custom exercise create/edit/delete | **Retain** | Separate from live sessions; preserve ownership and history behavior. |
| Library/Templates internal switch and template editor | **Modify** | Keep the editor and template records; replace template “Start” with “Log from template” and prefill only planned structure/defaults. |
| Start Workout button / `startOrResumeWorkout` | **Remove** | Directly requires a live session and conflicts with the user’s manual post-workout decision. |
| ActiveWorkoutPage, live elapsed ticker, unfinished session editing, resume flow | **Remove** for new UX; **Requires user decision** for existing unfinished records | No live execution screen in final design. Do not delete records or auto-complete abandoned active sessions during redesign. Decide whether existing unfinished sessions remain read-only in history, are explicitly converted, or are only hidden from new flows. |
| Complete/abandon session controls | **Remove** from new logging | Manual Save should create completed records; no real-time session lifecycle. Preserve legacy completed/abandoned history. |
| Per-set reps/weight/set ordering | **Retain/Modify** | Existing `WorkoutSet` is a good per-set shape. New form needs actual values for every set and should persist only saved/completed sets, not planner targets as actual performance. |
| Workout history/details | **Modify** | Preserve completed historical data and add manual records. Avoid “session duration” wording for new duration; maintain legacy visibility. |
| Cardio activity logger/history/details | **Retain/Integrate** | Existing independent owner-scoped manual cardio feature already matches most requirements. Add an entry in the new Log section and preserve its history/edit safeguards. |
| Daily/weekly workout analytics in Progress | **Modify** | Keep useful trends and performance metrics, but change duration source and make naming accurately describe manually recorded workouts/exercises. |
| Home Dashboard strength/cardio metrics | **Modify** | Preserve the integration. Update completed counts/durations to reflect manual records and explicit duration only; keep cardio as a distinct observed source. |
| Existing workout/cardio data and source template references | **Retain** | Do not migrate/delete history as a side effect of navigation redesign. Respect `ON DELETE RESTRICT` and polymorphic custom exercise references. |

## Data integrity and integration risks

1. **Atomic manual save:** current insert/write rules are built around an unfinished session. A form that makes separate calls to insert session, exercises, and sets risks leaving partial records. Add one authenticated owner-derived RPC or equivalent transaction boundary to save a completed strength log and all its sets atomically. Validate exercise source/owner and every set server-side; do not trust client owner IDs.
2. **Elapsed duration misclassification:** Home and Progress currently use session timestamp differences. New strength duration must be explicit/nullable and those aggregators must not continue counting wall-clock spans as actual training time.
3. **Cardio catalog mismatch:** the exercise catalog has four `ExerciseType.cardio` entries, while `CardioActivityType` has 12 types. `cardio_activities` stores only the activity type, not an exercise catalog ID/reference. Choose whether cardio selection uses the 12 activity types (simplest and schema-compatible), or extend the cardio model/schema with an optional exercise reference and define built-in/custom ownership rules. Avoid duplicating cardio logs into `workout_sets`.
4. **Template/history dependency:** `source_template_id ON DELETE RESTRICT` can prevent deleting a used template; this protects history but needs an understandable UI/message. Template values are plans, not actual per-set performance. The log-from-template flow must copy exercise identity/order and use target reps/kg only as optional starting values; users enter actual reps/weights for each individual set.
5. **Custom exercise deletion:** workout exercise references are polymorphic and have no FK to custom exercises. Existing sessions preserve copied references if a custom exercise is later removed. Details/history must show an unavailable label without erasing set data. Preserve that behavior.
6. **Owner isolation:** all new forms must use injected repositories, auth-derived owner identity, owner-scoped queries/RLS, stale-session handling, and sanitized failures. Do not introduce user ID inputs or a second auth/client path.
7. **Date and summary consistency:** strength sessions use timestamps while steps/meals use date-only semantics and cardio uses `activity_at`. Define local-day inclusion and timezone conversion once, consistently with Home/Progress. A “today” summary must reflect the selected/logged activity timestamp, not just form-save time.
8. **Legacy unfinished sessions:** the one-active-session partial unique index applies only to `unfinished`. New completed-record creation can coexist, but existing active rows must not be silently deleted or treated as logged completed activity.
9. **Migration status:** source migration definitions and earlier user-supplied Staging execution reports are not a substitute for live verification in this audit. Any required schema changes need a newly reviewed migration and separately approved deployment. No remote checks were attempted.

## Recommended logging design

### Strength

1. Select **Strength**.
2. Select a current `ExerciseCategory`/body-part and a `type == strength` exercise from the existing exercise repository; optionally include bodyweight where the user intends strength logging.
3. Enter set count and create a distinct set row per set. Each row has its own positive repetition count and finite non-negative weight in canonical kg (with a display preference only if supported elsewhere). Support zero/no external load for bodyweight without inventing a weight.
4. Optionally enter a date/time and optional duration. Clearly identify duration as user-entered/recorded. Empty duration remains unset.
5. Save the exercise as a completed manual log; show success only after transaction completion. Preserve entered values on safe retry after failure.

Model a single saved workout record as a group containing one or more completed exercise entries. Whether one save supports a single exercise or a multi-exercise workout is a UX decision; templates make the latter useful. In either case, atomic persistence should prevent partially logged sets.

### Cardio

1. Select **Cardio**.
2. Select an activity from the existing cardio types or make an explicit decision to link the four cardio library exercises.
3. Enter duration (required by current cardio contract), calories (optional), distance where meaningful, and activity date/time. Keep values in seconds/km/kcal internally, preserve null for unavailable values, and keep the current finite/positive validation.
4. Reuse the existing cardio create/history/details/edit/delete repository flows. Do not add a second cardio table.

### Daily/weekly summary

At the top of the Log area, summarize **recorded** exercise duration for the local current day, with separate strength/cardio contributions and an unavailable/partial state when source reads fail. A daily chart can show actual logged activity by day without filling absent days with fabricated records; a week view can group the actual logged records into the app’s existing local-week convention. Use the existing cardio analytics and workout/Home aggregators where they fit, but correct the strength duration source first. The summary is not a sensor, live timer, or assertion about unrecorded activity.

## Template strategy

Reuse `WorkoutTemplate`, `WorkoutTemplateExercise`, `WorkoutTemplateDraft`, the existing atomic template CRUD RPCs, repository, editor, ordering, source/owner checks, and `WorkoutTemplatesPage`. Retain template create/edit/duplicate/delete and empty/loading/error/retry states. Replace the live **Start** action with **Log from template**. It should open the manual strength form with the template’s exercises in order and planned set count. Target reps/weight may prefill fields, but must be visibly editable and never recorded as actual completed performance without user confirmation/entry. One save should create the set-level actuals atomically. Preserve `source_template_id` if the product wants attribution; if templates can later be deleted, either keep the current restrictive history behavior or add a durable source-name snapshot in a separately reviewed migration.

## Three-prompt implementation plan

### Prompt 2 — Manual strength/cardio logging and summaries

**Scope:** introduce the three-section Workouts structure (Library, Log Workout/Exercise, Templates); implement completed manual strength entry with per-set reps/kg; integrate existing cardio logging; show daily/weekly logged activity and recorded durations; remove entry points to live sessions from the primary UX while preserving historical data; update Home and Progress duration/count mappings.

**Likely files:**

- `lib/features/workouts/presentation/workouts_page.dart`, new focused manual logger page/widgets under `presentation/`, and `workout_session_navigation.dart`/`active_workout_page.dart` only to disconnect or retire active navigation safely.
- `lib/features/workouts/domain/workout_models.dart`, `workout_repositories.dart`, `workout_analytics.dart`; new or adapted owner-scoped repository/gateway methods in `lib/features/workouts/data/`.
- Existing cardio entry points/pages and `CardioActivityRepository` integration, only where necessary.
- `lib/features/home/domain/home_dashboard_repository.dart` and relevant Home model/widget tests; Progress analytics/activity history and tests.
- A new ordered SQL migration under `supabase/migrations/` only if explicit duration and/or atomic post-workout RPC cannot be achieved safely within the existing schema/RPC contract.
- Focused existing `test/features/workouts/`, Home, Progress, and cardio suites; architecture/status/spec/development docs and a Prompt 2 report.

**Dependency/order:** agree on cardio type mapping and duration semantics first. Implement domain contracts and atomic persistence, then UI. Update aggregation contracts before changing their labels. Keep migration source changes separate from remote deployment.

### Prompt 3 — Templates and batch logging

**Scope:** use saved templates to populate the manual logger, collect actual per-set values for every exercise, edit/reorder/remove draft exercises, save the whole workout atomically, retain template CRUD, and test failed/retry and stale-owner behavior. Replace remaining template Start actions; do not restore a live session screen.

**Likely files:** `workout_templates_page.dart`, manual logger widgets, template domain/repository adapter only if a batch contract is needed, migration RPC source if batch save needs transactional support, and workout template/manual logger tests. Preserve library filter/state and existing template JSON/API compatibility where practical.

### Prompt 4 — Integration audit, UI refinement, regressions, documentation

**Scope:** audit the three sections and complete cross-feature flows; verify Home, Progress, and Activity History aggregates and labels; test light/dark, narrow layouts/text scale, loading/error/empty/retry, permissions/owner changes, duplicate submissions, partial-save prevention, legacy session rendering, and date boundaries; resolve only demonstrated defects; finalize architecture/spec/status/reports.

**Likely files:** targeted Workouts presentation/domain/data files, relevant existing tests across workouts/cardio/Home/Progress, `ARCHITECTURE.md`, `PROJECT_SPEC.md`, `IMPLEMENTATION_STATUS.md`, `DEVELOPMENT_LOG.md`, and the Prompt 4 report. No new navigation destination, dependency, remote migration, or data cleanup should be assumed.

## Existing test coverage and gaps

Existing tests include:

- `test/features/workouts/domain/workout_models_test.dart` — serialization, validation, references, timestamps, sets, and template/session model invariants.
- `test/features/workouts/data/exercise_repository_test.dart` and `test/features/workouts/domain/exercise_catalog_test.dart` — offline built-ins, custom owner behavior, catalog shape/search.
- `test/features/workouts/presentation/workouts_page_test.dart` — all 54 entries/categories, search/filter behavior, custom exercises, Cardio entry point, refresh/filter retention, navigation callbacks.
- `test/features/workouts/presentation/exercise_details_page_test.dart` — instructions/details/offline lookup.
- `test/features/workouts/presentation/active_workout_page_test.dart` and `test/features/workouts/data/supabase_workout_session_repositories_test.dart` — live lifecycle, timer page, sets, ownership, conflicts, retry, completion/abandonment.
- `test/features/workouts/presentation/workout_templates_page_test.dart` and `test/features/workouts/data/supabase_workout_template_repository_test.dart` — template CRUD/editor, owner rules, atomic template update behavior, missing references.
- `test/features/workouts/domain/workout_analytics_test.dart` — completed-session counts, duration from elapsed timestamps, set/volume/performance aggregation.
- `test/features/workouts/presentation/workout_history_page_test.dart` was not present in the inspected test file inventory; history presentation-specific regression coverage appears limited.
- Cardio has its own model, repository, analytics, form, history, detail, and integration tests under `test/features/cardio/`.
- Home/Progress tests cover existing workout aggregation and integration but will need explicit expected values for nullable/manual duration and legacy session treatment.

**Main coverage gaps for redesign:** no post-workout manual logger tests; no atomic batch logging test across session/exercise/set records; no test proving each set can have unique reps/weight through the UI; no test for optional user-entered strength duration and null semantics; no template-to-manual-log actual-value distinction; no direct cross-source daily/weekly total test preventing double counting; and little/no history-page widget coverage. Existing active-session tests should be retained only as legacy storage/repository regression tests or revised intentionally; do not delete data-safety assertions just because the UI changes.

## Blockers and decisions for implementation

1. **Strength duration:** approve optional user-entered duration (recommended) or decide that strength duration remains unavailable. It must not be inferred from session timestamps or set count.
2. **Cardio selection:** choose existing `CardioActivityType` as the user-facing cardio selector, or approve an optional link to catalog cardio exercises (requires schema/API work). The current 4 catalog cardio exercises and 12 activity types are distinct contracts.
3. **Logging unit/date details:** decide whether each manual record captures only an activity date or a date/time; current workout and cardio schemas use timestamps. User-facing weight conversion should reuse any established kg/lb preference while storing kg.
4. **Legacy unfinished sessions:** decide how to present existing unfinished rows after live UI removal. Recommendation: preserve records untouched and make them non-resumable/read-only or provide a separately approved one-time conversion; never auto-delete or auto-complete them.
5. **Used-template deletion:** determine whether a template referenced by a saved workout remains undeletable (current FK behavior), or whether the new flow should snapshot template name and permit later deletion with a reviewed schema change.

## Checks and modifications

- Initial `git status --short` was clean.
- Source/migration/report/test reads and targeted `rg` searches were performed locally.
- No Flutter tests, formatter, analyzer, SQL parser, or build were run because this prompt is audit-only and no implementation edits were requested.
- No application/test/migration/configuration files were modified. Only `docs/reports/FITTRACK_WORKOUTS_REDESIGN_AUDIT_REPORT.md` was created.
- No remote Supabase access, credentials, SQL execution, migration deployment, commit, or push occurred.

## Final recommendation

Proceed with Prompt 2 only after the duration policy and cardio selector decision are recorded. Use the existing workout tables as the primary storage candidate, but add a backward-compatible explicit duration field and atomic manual-log RPC if chosen. Keep all live-session historical rows intact while removing the live session experience from the new user-facing flow. Reuse the current template and cardio repositories; update Dashboard and Progress as part of the first logging integration, then use Prompts 3 and 4 for template batch logging and broad regression/integration sign-off.
