# Phase 14 Prompt 04 — Personal Data Management & Account Deletion

## Executive summary

Added a Settings-based personal data export and a secure account-deletion flow backed by source-only Supabase migration 014 and a trusted Edge Function. Export uses the authenticated Supabase client and owner filters/RLS, produces a portable ZIP, marks unavailable categories explicitly, preserves row IDs and saved meal nutrient snapshots, and includes private photo bytes only through owner-scoped authenticated Storage downloads. Deletion requires current-password reauthentication, recent Auth evidence, typed confirmation, and a server-confirmed terminal state. The backend removes private objects first, deletes records in dependency order, then removes Auth. Neither source artifact was deployed and no real export or account deletion was performed.

## Preliminary audit and inventory

Reviewed the 13 migration files present before this prompt (`001` through `013`), all source table definitions/owner columns/foreign keys/RLS and Storage policies, and the grant/revoke declarations for RPCs (including the workout RPCs in migration 004 and cardio analytics in 006). The profile, custom exercise, workout, cardio, steps, food, meal, nutrition goals, hydration, weight, and progress-photo sources enable RLS and define owner-scoped access. These are repository-source findings only; the deployed project was not queried. Migration 013 defines the `progress-photos` bucket as `public = false`; object names are constrained to `<owner UUID>/<photo UUID>.<jpg|png|webp>`, with owner-folder Storage policies. Auth-user foreign keys do not remove the bytes through the Storage API, so object cleanup is explicit.

| Account data category | Source and owner relationship | Export | Deletion dependency/order |
|---|---|---|---|
| Auth identity, account email, Auth display name and creation timestamp | Supabase Auth user, derived from the current authenticated session | Email, whitelisted `full_name`, and `created_at` in the manifest; tokens, passwords, provider secrets and arbitrary metadata excluded | Auth identity deletion is last, after object and table cleanup |
| Personal profiles | `profiles.user_id → auth.users.id ON DELETE CASCADE` | Full row, including date-only DOB, canonical height/unit preference, IDs and timestamps | Explicitly removed before Auth as a safety check |
| Fitness profiles and fitness targets | `fitness_profiles.user_id`, `fitness_targets.user_id → auth.users.id ON DELETE CASCADE` | Full rows; canonical weights and configured units/targets retained | Explicitly removed before Auth |
| Custom exercises | `custom_exercises.user_id → auth.users.id ON DELETE CASCADE`; exercise references in workout rows are polymorphic text/owner fields rather than ordinary FK rows | Full custom records and stable IDs | After workout sessions/templates that may refer to them |
| Workout templates and planned exercises | `workout_templates.owner_user_id`; `workout_template_exercises.owner_user_id`; entries FK to `(template_id, owner_user_id)` with cascade | Separate JSON records preserve template IDs, exercise IDs/source, ordering and planned fields | Templates after sessions; template entries cascade |
| Workout sessions, session exercises and sets | All owner-scoped and auth-linked; exercise/set children cascade from their parent. `workout_sessions.source_template_id` has `ON DELETE RESTRICT` to templates | Separate category JSON keeps session, exercise and set IDs/relationships, ordering, completion and timestamps | Sessions first (children/sets cascade), then templates, then custom exercises |
| Cardio activities | `cardio_activities.owner_user_id → auth.users.id ON DELETE CASCADE` | Full rows; `activity_at`, seconds, km and manually saved values retain stored units | Before Auth |
| Daily step records and goals | Records `owner_user_id`, goals `user_id`; Auth cascade | Separate record/goal files preserve date-only values and IDs | Before Auth |
| Custom foods | `food_items` mixes bundled rows (`owner_user_id IS NULL`, `is_built_in`) and owner rows (`owner_user_id → auth.users.id ON DELETE CASCADE`); RLS distinguishes these | Only rows filtered to the current `owner_user_id`; built-in catalog omitted | After meal entries; no client-provided table list is used by deletion |
| Meal entries and saved nutrient snapshots | `meal_entries.owner_user_id → auth.users.id ON DELETE CASCADE`; food ID is not a delete dependency | Full records preserve `food_id`, name snapshot, quantity, date, calories and macro snapshots without recalculation | Before custom foods and Auth |
| Daily nutrition goals | `nutrition_daily_goals.user_id → auth.users.id ON DELETE CASCADE` | Full nullable targets and timestamps | Before Auth |
| Hydration entries and goals | Entry `user_id`; goal `user_id`; Auth cascade | Full entries/goals, including consumed date/time and ml values | Before Auth |
| Weight records and goals | Owner-scoped auth FK with cascade | Full rows with canonical kg and date-only goal/measurement values | Before Auth |
| Progress-photo metadata | `progress_photos.owner_user_id → auth.users.id ON DELETE CASCADE`; metadata stores the private object path | Metadata without the Storage path; a portable `photos/<photo UUID>.<ext>` reference is included when its private bytes were retrieved | Storage object removed first, then metadata |
| Private progress-photo objects | Private `progress-photos` bucket; owner UUID folder and UUID file name in migration 013 | Authenticated download is attempted only for metadata rows returned to the same owner. Files are stored in the ZIP; no public/signed URL or raw Storage path is included | Server lists/removes the verified owner's flat folder before deleting any database row. Failure stops the workflow |
| Deletion operation status | New `account_deletion_operations`; service-role-only, no Auth FK | Not part of a user data export; it contains only operation ID, phase flags, timestamps and sanitized error code | Retained to report/reconcile completion; after Auth deletion `owner_user_id` is nulled |

The 20 exported account table categories are listed in `personalDataCategories` and checked against the migration inventory by a test. Bundled exercise/food catalogs are application data. Home/Progress charts and summaries are derived and reconstructable rather than separate account rows. Appearance and reminder preferences use installation-local `shared_preferences`; they are deliberately preserved after account deletion. Supabase provider internals, session/access/refresh tokens, passwords, publishable/service keys, and other credentials are never exported.

## Export format and behavior

- Settings → **Data export and account deletion** starts the export for the current `AuthSessionController` identity.
- ZIP contents: `manifest.json`, one structured JSON file for each successfully read category, `README.md`, and `photos/` files for privately downloaded images. The manifest records export generation time, available Auth email/whitelisted name/creation time, category count, and `empty`, `exported`, or `unavailable` status. An unavailable query is never reported as an empty table.
- Reads use explicit owner columns (`user_id` or `owner_user_id`) plus normal Supabase RLS. Pages are bounded at 500 rows; IDs remain unchanged so cross-file links remain stable. Meal values are the saved nutrient snapshots. Date-only strings, timestamps, numeric values, canonical units, and unit preferences are serialized as returned by PostgREST.
- Photo metadata paths are stripped from JSON and replaced by archive-relative file names. The authenticated Storage API downloads each owner-scoped object; no public URL is created. If any photo read fails, the whole photo category is marked unavailable rather than claiming a complete photo export.
- A repository identity revision and expected user ID guard each awaited page/photo operation; account switching invalidates the export. Export cancellation, duplicate-submit blocking, progress, error/partial status, and temporary archive cleanup are implemented. The ZIP is written under the OS temporary directory solely while invoking the share sheet and deleted after it returns or when the page is disposed. ZIP memory is cleared after writing.
- A JSON README explains canonical height (cm), weight (kg), hydration (ml), cardio distance (km), meal macro grams, timestamp/date-only representation, saved meal snapshots, relationships, and omitted application/local data. (The archive file names match the category names in the manifest.)
- The platform share sheet is source-integrated through `share_plus`. Actual platform transfer, destination selection, and OS file access were not device-tested.

## Account deletion design

### Confirmation and authorization

Settings clearly describes permanent deletion and its categories, including private photos and provider-retention limitations. The confirmation screen requires the current password and the exact word `DELETE`, blocks duplicate submits, clears the password controller after submit/disposal, and captures the authenticated user ID/generation so late results are discarded after an account switch. Supabase Auth `signInWithPassword` reauthenticates the same email/user; the password is not included in the Edge request. The resulting signed JWT is verified again by the function, which requires an `auth_time` no more than 15 minutes old. The request body carries only explicit intent plus a random UUID operation ID; arbitrary user IDs, table names and Storage paths are rejected/not accepted.

### Migration and account-write freeze

Migration `supabase/migrations/202612100014_account_deletion_operations.sql` (source only) creates the progress table without an Auth FK so terminal status can survive identity removal. It revokes `PUBLIC`, `anon`, and `authenticated`; only `service_role` receives table access. The function `fittrack_account_deletion_in_progress()` has no target-user argument, checks `auth.uid()`, is `SECURITY DEFINER` with a fixed search path, revokes default public/anon execution and grants only `authenticated`. Restrictive policies on all 20 user-data tables pause ordinary authenticated select/insert/update/delete once an active operation exists; the service-role Edge Function bypasses RLS to finish. Once complete, the status row keeps its random operation UUID and sanitized phase/timestamps but sets `owner_user_id` to null.

### Trusted server ordering and retry

The `supabase/functions/delete-account/index.ts` function uses the verified Auth user returned by `auth.getUser(token)`, never a client-selected target. It uses a hard-coded server-side table/owner-column inventory. The sequence is:

1. Create or resume one active per-user deletion operation; a repeated request with a new client UUID resolves to the already active operation.
2. Set storage-cleanup progress. Repeatedly list the verified user's flat folder in the private `progress-photos` bucket and remove batches. Any list/removal error stops before database/Auth deletion.
3. Explicitly delete meal entries, photo metadata, weight records/goals, hydration entries/goals, step records/goals, nutrition goals, cardio activities, workout sessions, workout templates, custom exercises, owner-owned food rows, fitness targets/profiles, and personal profiles. Child workout sets/session exercises and template entries cascade. Sessions precede templates to satisfy the `ON DELETE RESTRICT` foreign key. Each deletion filters by verified owner ID; built-in foods have null owner and are untouched.
4. Record database completion and only then call `auth.admin.deleteUser(verifiedUserId)`.
5. Record completed status and clear the owner UUID. If Auth deletion succeeded but the terminal status write failed, the status endpoint checks whether the Auth user still exists and repairs completion without revealing user data.

The operation records accepted, storage in progress/completed, database in progress/completed, Auth in progress, retryable failure, and completed states. Error messages shown to Flutter are sanitized. The service function is synchronous per request; a timeout leaves a persisted stage for a repeat call. Storage remove is safe when objects were already removed, and repeated database deletes are idempotent. One active owner operation is enforced by the migration unique constraint and the Edge function resumes it on retry. Auth remains until all preceding cleanup is successful. There is no client-side administrative deletion fallback.

## Files created and modified

- Created: `lib/features/account_data/domain/personal_data_export.dart`, `lib/features/account_data/domain/account_data_repository.dart`, `lib/features/account_data/data/supabase_personal_data_repository.dart`, `lib/features/account_data/presentation/personal_data_repository_scope.dart`, `lib/features/account_data/presentation/personal_data_page.dart`.
- Created: `supabase/migrations/202612100014_account_deletion_operations.sql`, `supabase/functions/delete-account/index.ts`.
- Created tests: `test/features/account_data/personal_data_export_test.dart`, `test/features/account_data/personal_data_page_test.dart`, `test/features/account_data/deletion_backend_source_test.dart`.
- Modified integration: `lib/app/auth_startup.dart`, `lib/app/fit_track_app.dart`, `lib/main.dart`, `lib/features/settings/presentation/settings_page.dart`, `test/features/settings/presentation/settings_page_test.dart`.
- Modified dependencies: `pubspec.yaml`, `pubspec.lock`; added `archive` for ZIP encoding and `share_plus` for native sharing. `cross_file` remains a transitive dependency of `share_plus`; it is not a direct dependency. No other packages were introduced intentionally.
- Permanent docs: `PROJECT_SPEC.md`, `ARCHITECTURE.md`, `IMPLEMENTATION_STATUS.md`, `DEVELOPMENT_LOG.md`.
- This report: `docs/reports/phase-14-prompt-04.md`.

## Deployment and manual configuration required

Nothing in this prompt was deployed or run against Supabase. Before enabling deletion in a real app, a project administrator must review and apply migration 014 after the prerequisite migrations, deploy the `delete-account` Edge Function, and set the following **server-only** function environment variables by name:

- `SUPABASE_URL`
- `SUPABASE_ANON_KEY`
- `SUPABASE_SERVICE_ROLE_KEY`

Never place the service-role value in Flutter, compile-time defines, local client JSON, or committed docs. Review Edge Function JWT verification remains enabled, confirm its Auth URL and Storage service configuration, and run staged project integration tests with non-production data before enabling destructive access. No dashboard allowlist, schema setting, bucket, secret, migration, or function was changed by this task. Provider backup/log retention schedules are project/provider controlled and deletion cannot guarantee immediate purge from backups.

## Verification

### Automated source-level verification

- `flutter pub get` — succeeded after adding the ZIP and sharing dependencies.
- Focused account-data, deletion, and Settings tests (`flutter test test/features/account_data/personal_data_export_test.dart test/features/account_data/personal_data_page_test.dart test/features/account_data/deletion_backend_source_test.dart test/features/settings/presentation/settings_page_test.dart`) — **25 passed, 0 failed**.
- Date-sensitive weight repository regression (`flutter test test/features/weight/weight_foundation_test.dart`) — **11 passed, 0 failed**. One pre-existing assertion used fixed calendar-day numbers; it now compares dates relative to the test's own `_date` fixture so it remains stable across run dates/time zones.
- Full suite (`flutter test --concurrency=1`) — **654 passed, 1 skipped, 0 failed**. The skipped test requires local `config/supabase.local.json` compile-time defines.
- `flutter analyze` — **No issues found**.
- `dart format --output=none --set-exit-if-changed lib test` — **passed**, 293 files checked, 0 changed.
- `git diff --check` — **passed**, exit code 0. Git printed its standard LF-to-CRLF working-copy notices for several edited files; no whitespace errors were reported.
- The deletion Edge Function is covered by Flutter source assertions for identity verification, cleanup ordering, retries, status freeze and service-only access. `deno` and `supabase` CLIs were unavailable, so TypeScript/Deno compilation and deployment validation were not run. Fake-based tests do not use a real Supabase connection.

### Not verified against deployment or device

- No live Supabase request, Auth account, migration execution, Edge deployment, dashboard setting, storage/database deletion, export, or email.
- No Android/iOS build or physical device share-sheet test.
- The tracked migration and TypeScript Edge Function must be reviewed/deployed manually before any live feature works. The app cannot confirm real deletion until that backend is deployed and configured.
- Storage backups and provider-managed retention periods are not controlled by this code. Successful Auth/database/Storage API cleanup is not evidence of immediate purge from provider backups.
- Prompt 05 has not started; no commit was created.
