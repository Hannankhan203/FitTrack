# Phase 15 Prompt 01 — Backend Architecture & Integration-Readiness Audit

**Date:** 2026-12-11  
**Scope:** Source-only audit of the current Flutter/Supabase integration. No application behavior, database, or backend source was changed.

## Executive summary

The app has a coherent layered Supabase client architecture: startup validates compile-time configuration and initializes one shared client; feature repositories translate domain models to database operations through gateways; owner IDs come from the authenticated client; typed results hide raw service errors; and migration source defines owner RLS, constraints, history indexes, triggers, RPC routines, private Storage, and trusted account deletion.

The repository contains 14 ordered migration sources, 21 tables (20 account-data tables plus one service-only deletion table), a private progress-photo bucket, one Edge Function, and no `supabase/config.toml`, seed file, generated database types, or local deployment manifest. Built-in exercise and food catalogs are bundled in Flutter. Migration source and repository tests are not proof that any schema, policy, bucket, or function is deployed. No live project state was queried.

**Readiness decision:** Structurally ready for a controlled staging integration, subject to deployment and contract verification. It is **not yet verified as live-integration or production ready**: schema, migrations, auth callback configuration, Storage settings, and deletion function are source-only; the local environment lacks Deno and Supabase CLI. No confirmed source-level schema/serializer mismatch or critical/high source defect was found during this audit. Risks and the staged work order appear below.

## Architecture and data flow

The startup path is `main()` → `SupabaseConfig.fromEnvironment()` → `SupabaseInitializer.initialize()` → `authRepositoryForStartup` and feature-specific `...ForStartup` factories → `FitTrackApp` and repository scopes. A valid configuration creates one `SupabaseClient`; all remote feature adapters share it. Invalid configuration produces explicit unavailable repositories while local exercise and food catalogs remain usable. `SupabaseConfig.toString()` is redacted. URL and publishable key are Dart compile-time values, not source constants.

Feature flow follows presentation → domain contract/model → feature repository → gateway → Supabase Auth/PostgREST/Storage. Widgets receive repository interfaces through feature scopes. Gateways own Supabase query construction and map SDK exceptions to typed failures. Models validate values and use explicit `toJson`/`fromJson` or database-specific mapper methods. This is intentionally feature-local: profile, meal, workout, photos, and account-data repositories have different operations and are not redundant copies of one generic repository. Similar guard/error boilerplate exists in multiple feature gateways; it is not currently a demonstrated behavior defect and a broad consolidation would add risk without a shared contract.

Auth and secure storage are separately layered. `SupabaseInitializer` installs `SecureSupabaseAuthStorage` for session and PKCE values. `SupabaseAuthRepository` adapts SDK events/operations to typed auth state and results. `AuthSessionController` publishes credential-free identity/generation. The root navigation is keyed to identity generation, so account replacement/sign-out removes mounted account pages; same-user refresh avoids a reset. Device appearance and notification preferences are outside this account-scoped reset.

Home and Progress compose existing repositories rather than introduce parallel persistence. Their loaders use owner/request generation checks, explicit empty/partial/unavailable results, refresh hooks and bounded page reads. Profile and feature pages reload on route return or destination activation. Built-in catalogs are local/offline; custom records and user history require a live backend.

## Migration inventory

Migration files are ordered from `202612080001` through `202612100014`. They are source only and are not automatically applied by the Flutter app. In the table below, all omitted `created_at`/`updated_at` columns are `timestamptz not null` with `now()` defaults where present; update triggers refresh `updated_at` except on the service-owned operation table.

| Relation | Purpose and data columns | Primary key, ownership, references, and unique rules |
| --- | --- | --- |
| `profiles` | Full name, date of birth, optional gender/height, measurement unit, timestamps | `user_id uuid` PK/FK → `auth.users(id) ON DELETE CASCADE` |
| `fitness_profiles` | Optional current kg weight, weight unit, activity, experience, goal, timestamps | `user_id uuid` PK/FK → Auth cascade |
| `fitness_targets` | Optional current/target kg, integer calories/protein/carbs/fat, timestamps | `user_id uuid` PK/FK → Auth cascade |
| `custom_exercises` | Name, category, description, instruction/muscle/equipment arrays, difficulty/type, timestamps | `id uuid` PK default UUID; `user_id uuid` FK → Auth cascade |
| `workout_templates` | Name, optional description, timestamps | `id uuid` PK; `owner_user_id` FK → Auth cascade; `(id, owner_user_id)` unique for composite references |
| `workout_template_exercises` | Exercise ID/source/owner, order, sets, reps, kg target, notes, timestamps | `id uuid` PK; owner FK; `(template_id, owner_user_id)` FK → template cascade; unique template order and no duplicate exercise identity per template |
| `workout_sessions` | Source template, workout name/times/status/notes, timestamps | `id uuid` PK; owner FK; `(source_template_id, owner_user_id)` → template **ON DELETE RESTRICT**; unique `(id, owner_user_id)` |
| `workout_session_exercises` | Exercise identity/source/owner, order, notes, timestamps | `id uuid` PK; composite session FK cascade; unique session order and owner-safe composite IDs |
| `workout_sets` | Set number, reps, weight kg, completion flag, notes, timestamps | `id uuid` PK; composite session-exercise FK cascade; unique `(session_exercise_id, set_number)` |
| `cardio_activities` | Type, optional title, `activity_at`, integer seconds, optional km/calories/notes, timestamps | `id uuid` PK; `owner_user_id` FK → Auth cascade; `(id, owner_user_id)` unique |
| `daily_step_records` | Date, nonnegative count, source, timestamps | `id uuid` PK; owner FK; unique `(owner_user_id, record_date)` |
| `daily_step_goals` | Daily target and timestamps | `user_id uuid` PK/FK → Auth cascade |
| `food_items` | Text `food_id`, built-in flag, nullable owner, names/category/description/aliases, nutrients, JSONB servings/provenance, timestamps | `food_id text` PK; nullable owner FK → Auth cascade; checks require built-ins to have null owner and custom entries to have an owner/UUID ID |
| `meal_entries` | Food ID/name snapshot, meal/date/quantity/nutrient snapshot, timestamps | Client-supplied `id uuid` PK; `owner_user_id` FK → Auth cascade; deliberately no food FK so built-ins need no seed and deleting a custom food preserves historical snapshots |
| `nutrition_daily_goals` | Optional calorie and macro values, timestamps | `user_id uuid` PK/FK → Auth cascade; at least one configured field required |
| `hydration_entries` | Amount ml, local calendar date, consumed timestamp, timestamps | `id uuid` PK; `user_id` FK → Auth cascade |
| `hydration_daily_goals` | Target ml and timestamps | `user_id uuid` PK/FK → Auth cascade |
| `weight_records` | Canonical kg value, measured date, timestamps | `id uuid` PK; owner FK; unique one measurement per owner/date |
| `weight_goals` | Target kg and goal date, timestamps | `id uuid` PK; unique owner FK → Auth cascade |
| `progress_photos` | Owner object path, date, MIME/size/dimensions/note, timestamps | Client-supplied `id uuid` PK; owner FK; globally unique path constrained to owner/ID/extension |
| `account_deletion_operations` | Operation ID, nullable owner, staged status/flags/safe error code/timestamps | `operation_id uuid` PK; unique nullable owner; intentionally no Auth FK so terminal status survives Auth deletion |

### Migration-by-migration map

1. `202612080001_profile_foundation.sql`: profiles, fitness profiles/targets, timestamp trigger, owner grants/RLS.
2. `202612080002_exercise_library.sql`: custom exercise constraints/helper/index/trigger/RLS.
3. `202612080003_custom_exercise_unique_names.sql`: replaces the non-unique owner/name index with case-insensitive unique index.
4. `202612080004_workout_foundation.sql`: templates, template items, sessions, session items, sets; ownership-safe composite foreign keys, lifecycle policies/triggers, atomic template RPCs, session/set RPCs, and analytics/performance RPCs.
5. `202612080005_cardio_activities.sql`: owner-scoped cardio rows and history index.
6. `202612080006_cardio_progress_analytics.sql`: bounded `fittrack_cardio_analytics` security-invoker aggregate.
7. `202612080007_daily_steps.sql`: daily rows and goals with owner/date uniqueness and history index.
8. `202612090008_food_catalog.sql`: custom/built-in food shape, nutrition/provenance JSONB, search indexes, and differentiated built-in read/custom owner-write RLS.
9. `202612090009_meal_logging.sql`: snapshot-based meals and date/meal/history indexes.
10. `202612090010_nutrition_daily_goals.sql`: one manually configured target row per user.
11. `202612090011_hydration_tracking.sql`: dated/timestamped entries and daily goals.
12. `202612090012_weight_management.sql`: kg records and goals with date/history constraints.
13. `202612090013_progress_photos.sql`: photo metadata and private `progress-photos` bucket with MIME/size rules and four owner-folder Storage policies.
14. `202612100014_account_deletion_operations.sql`: service-only deletion progress, security-definer deletion predicate, restrictive freezes on 20 user-data relations and the photo Storage bucket.

### Constraints, indexes, RPCs, triggers, grants, policies

Check constraints mirror core domain validation: enum/text lengths, positive/finite numeric measurements and quantities, calorie/macro ranges, valid array contents, meal snapshot consistency, date bounds, photo MIME/size/path/dimension rules, workout status/timestamp relationships, and operation status/error-code rules. Numeric values use Postgres `numeric` where precision matters; cardio distance uses finite-checked `double precision`; counters and calories use integer/bigint. Date-only data uses `date`; event instants and audit fields use `timestamptz`.

History/query indexes cover custom exercise owner/name, workout owner/update/start and child order/performance, cardio owner/time, step owner/date, food owner/category/name plus aliases/name GIN search, meal owner/date/meal/time/ID, hydration owner/date, weight owner/date, photo owner/capture date, and deletion owner. Unique indexes/constraints cover per-owner exercise names, per-day step/weight records, template/session order, workout exercise identity and sets, and one goal per owner. Profile/goal rows use the owner PK as their query index. No obvious missing index was identified for the inspected gateway query shapes; deployed query plans remain unmeasured.

There are 19 SQL functions in the sources: shared `fittrack_set_updated_at`, text-array validation helper, `fittrack_cardio_analytics`, `fittrack_account_deletion_in_progress`, and workout template/session/set/analytics/performance functions (`fittrack_replace_workout_template_exercises`, `fittrack_create_workout_template`, `fittrack_update_workout_template`, `fittrack_protect_workout_session`, `fittrack_compact_workout_set_numbers`, `fittrack_start_workout_session`, `fittrack_update_active_workout`, `fittrack_add_workout_session_exercise`, `fittrack_reorder_workout_session_exercises`, `fittrack_remove_workout_session_exercise`, `fittrack_finish_workout_session`, `fittrack_previous_workout_performance`, `fittrack_workout_analytics`, `fittrack_save_workout_set`, `fittrack_delete_workout_set`). Workout RPCs derive ownership from `auth.uid()` and restrict mutation to owned records; analytics RPCs use caller identity/security-invoker where appropriate. Function execute grants are explicitly narrowed for callable routines. Trigger functions handle updated timestamps, workout lifecycle transition protection, and set-number compaction.

Authenticated roles receive only feature-required table CRUD (some goal tables intentionally omit delete), while public/anon grants are revoked. Owner tables enable RLS and constrain to `auth.uid()`. Food catalog select permits built-ins or the caller's own custom rows; writes require custom rows owned by the caller. Workout lifecycle policies add active-session restrictions to ordinary owner checks. Photo table and Storage policies require same-owner metadata and a flat `<auth.uid>/<uuid>.<extension>` path; bucket is private. Deletion operation table access is revoked from public/anon/authenticated and granted to `service_role`; its helper has a fixed search path and authenticated execute permission. Migration 014's restrictive policies leave service-role cleanup able to bypass RLS.

## Flutter model and database contract review

Profile enums, units, optional values, canonical kg/cm values, integer fitness targets, timestamps, and owner identifiers align with migration 001. Workout domain types keep polymorphic built-in/custom exercise references; composite owner foreign keys protect child ownership, and RPCs validate custom references/active session state. Cardio fields and event timestamps align with migration 005; its analytics RPC returns numeric aggregates decoded by the cardio analytics model. Steps use a date-only key and integer counts matching migration 007. Food and meal contracts intentionally have explicit database mappers: the domain's nested `nutrition`/`provenance` and `id` shape is translated to scalar `food_items` nutrient columns and `food_id`; meal records serialize stored per-meal nutrient snapshots and `food_name_snapshot`. Hydration distinguishes local date from UTC instant, weight uses canonical kg and date-only measurements, and photo metadata uses UUID/path/MIME/byte counts matching the schema. Account export uses the same 20 user-data tables and their actual owner columns.

Focused source tests cover serializers, gateways, owner queries, stale versions, migration invariants, and model validation, but most use deterministic fakes and cannot establish that deployed PostgreSQL columns, RLS, PostgREST return shapes, or RPC signatures match. No generated Supabase database type file is present. No confirmed source-level column/type mismatch was found in the reviewed mappers. Specific items for staging contract tests are: JSONB/array round trips, PostgREST numeric decoding (`numeric` may arrive as number/string depending on SDK response), exact `updated_at` equality comparisons, composite workout RPC return JSON, date-only local-calendar serialization, and storage path/metadata consistency.

The database permits valid-format built-in exercise/food identifiers without an authoritative SQL catalog FK/seed because those catalogs are bundled locally. This matches current client behavior, but cannot guarantee that a stale client catalog identifier is still supported by another app version. Treat built-in catalog versioning as an application contract, not database referential integrity.

## Access control, account isolation, and errors

Remote gateways generally compare the requested owner to `client.auth.currentUser?.id`, filter by the owner column, and recheck identity after awaits. Server-side RLS remains the actual security boundary; client checks prevent accidental cross-account calls and stale UI results but are not a substitute. Session generation remounts account-owned UI. Home/Progress, profile, account export, and photos maintain additional request-generation/owner checks; photo URL caches bind to the owner and clear on owner change/disposal. Sign-out clears protected UI while preserving installation-local preferences.

Raw SDK/database errors are converted to typed, sanitized feature failures. Startup configuration and auth failures are sanitized; `SupabaseConfig.toString()` redacts values; startup diagnostics print only a sanitized error in debug mode; Supabase SDK debug logging is disabled. Flutter source contains no service-role key. The Edge Function obtains its service credential only from `Deno.env`.

## Synchronization and consistency

Remote reads and writes are online requests. No offline mutation queue, background worker, local database replication, retry scheduler, or guaranteed background synchronization was found. Bundled exercise/food catalogs are available offline, but user account data and writes are not. UI provides local loading/error/retry states; network errors are not generally converted to empty values. Read pagination is bounded and some aggregators explicitly label partial results at failure/page caps. Queries use stable date/timestamp plus ID cursors where needed; smaller current-day reads use bounded limits.

Concurrent edits use `updated_at` optimistic comparisons where the feature supports them, with conflict states/reload rather than silently replacing. Unique database constraints arbitrate daily duplicate records and ordered child rows. UI submission locks prevent common rapid duplicate writes. Multi-record onboarding saves and the progress-photo storage/metadata lifecycle have explicit partial-failure recovery/compensation rather than a cross-table transaction. Workout template create/update and session mutations use SQL RPCs where atomicity is required. No app-wide cache synchronization is implied; pages refresh on explicit retry/refresh, route return, destination activation, or identity changes. A global foreground/resume refresh coordinator was not found, so a long-lived mounted screen may require one of those refresh events after background changes.

## Progress-photo storage lifecycle

The photo UI selects/captures supported JPEG/PNG/WebP images, verifies byte content/size, and runs metadata sanitization before creating an upload lifecycle. The lifecycle creates owner-scoped metadata and the concrete Supabase Storage adapter independently enforces sanitized content before upload. Path is the authenticated owner folder plus generated UUID and canonical extension. Storage bucket is private; reads use short-lived signed URLs (held in an owner-bound in-memory cache), not public URLs. Paginated metadata and signed URL creation recheck owner; cache clears on identity change/disposal. Detail edits change metadata only; upload does not replace an existing image. Delete coordinates object and metadata operations with compensation/partial-recovery state. Export retrieves private bytes using owner-checked Storage access and omits raw object paths/URLs. Account deletion removes the entire verified owner folder before database rows; migration 014 freezes further photo-bucket access during cleanup. No other feature currently uses user-uploaded file storage.

Image sanitation validates JPEG orientation, PNG chunk lengths/CRCs and metadata chunks, and WebP decoder header/RIFF/chunk structure; processing is capped at 16 megapixels. Existing remote photos are not rewritten. Source-level tests exercise these behaviors but not native decoder differences or actual Supabase Storage policy enforcement.

## Configuration and deployment readiness

Present in source:

- Flutter compile-time `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY`, optional `SUPABASE_AUTH_REDIRECT_URI`; config validates HTTPS/localhost URL and the current `sb_publishable_...` shape without echoing values.
- Supabase Flutter resolved package line is 2.18.3 in `pubspec.yaml`/lock; GoTrue APIs are those resolved transitively. Secure-storage package and other dependencies are locked; no dependency was changed for this audit.
- Development auth callback fallback `com.example.fittrack://auth-callback` and Android/iOS URL registrations. The example identifier is not a production app identity.
- Edge Function environment requirements: `SUPABASE_URL`, `SUPABASE_ANON_KEY`, and `SUPABASE_SERVICE_ROLE_KEY`. Service role is server-only.
- Source migration order 001–014 and one `delete-account` function.

Not present/verified:

- No `supabase/config.toml`, migration ledger, seed data, generated database type snapshot, or deployment automation is present. There is no local Supabase configuration proving function JWT/CORS/runtime settings.
- Deno and Supabase CLI are unavailable in this environment; SQL/Deno source could not be validated by their tooling. No SQL linter/`psql` validation or live migration dry run was performed.
- No deployed project schema, auth provider settings, SMTP/email confirmation behavior, redirect allowlist, Storage bucket/policies, RPC grants, or function secrets were queried.
- Android/iOS project source contains the current development callback and photo picker description. Production bundle identifiers/redirects and live deep-link exchange need a planned platform/device step.

Manual integration steps, in order: select final Android/iOS identifiers and callback URI; provision a disposable staging Supabase project; review and apply migration sources in numeric order; verify auth email/confirmation/redirect settings; deploy function with server-only secrets and required database grants; inspect RLS/bucket policies from authenticated, anon, and service roles; then exercise repository CRUD, conflicts, pagination, Storage lifecycle, export, and test-account deletion on staging. Do not use production personal data during acceptance tests. These operations were not performed here.

## Confirmed strengths

- One Supabase client is shared by all remote adapters; startup preserves unavailable states and bundled catalogs if initialization fails.
- Compile-time client configuration is validated/redacted; no Flutter service-role credential is present.
- Domain contracts are injected, data adapters are feature-scoped, and repositories map service errors to typed safe outcomes.
- RLS, owner columns, composite owner foreign keys, finite/range constraints, history indexes, timestamps, unique rules, and explicit grants are present in source.
- Sensitive mutation paths use owner-derived identity; account switching invalidates account-owned navigation and in-flight views.
- Explicit cursor bounds, ordering validation, partial-history semantics, optimistic edit conflict handling, and duplicate-submit controls exist across features.
- Auth/PKCE use secure storage; progress photos use a private bucket and signed URLs; deletion is server-trusted and staged; export excludes credentials and private URLs.
- The five-tab shell and Material 3 light/dark themes remain separate from data persistence layers.

## Findings and risk classification

| Severity | Finding | Assessment and response |
| --- | --- | --- |
| **Critical** | None confirmed in source review. | No live deployment assessment is implied. |
| **High** | Live schema, RLS, Storage, RPC grants, Auth configuration, and Edge Function deployment are unverified. | This is a release/integration gate, not evidence of a source defect. Complete staged deployment verification before production use. |
| **Medium** | No generated DB type contract or automated schema comparison is present. | Feature mappers are explicit, but source tests cannot prevent deployed drift. Add an approved schema snapshot/type-generation or contract test step in Prompt 02. |
| **Medium** | No offline outbox/background synchronization; account-data writes require an active remote service. | Current UI has loading/error/retry states, and the product source does not claim sync. Confirm this is the intended integration contract in Prompt 03. |
| **Medium** | Bounded page caps and multi-source partial results can omit older data by design. | UI/repository contracts distinguish partial results. Verify operational limits with realistic staging volumes in Prompt 04. |
| **Low** | No universal app-resume refresh coordinator. | Individual pages refresh on route return, reactivation, or explicit retry; assess stale-on-resume behavior during Prompt 04 without broad refactor. |
| **Low** | Built-in catalog referential integrity is client-contract based. | SQL validates ID shape but no SQL catalog FK exists; bundled catalogs are intentional. Add version/compatibility strategy only if catalog changes require persisted cross-version guarantees. |
| **Low** | Edge Function imports `@supabase/supabase-js@2` from esm.sh without an exact patch pin. | Local Deno tooling is unavailable and the function was not deployed. Pin/validate a reviewed compatible version in the backend deployment prompt if reproducibility requirements call for it. |

## Recommended implementation order for Prompts 02–06

These are audit recommendations, not authorization to execute deployment:

1. **Prompt 02 — Schema contract:** build an explicit migration-to-model/RPC map, add generated type or schema contract validation without changing live state, resolve confirmed drift only.
2. **Prompt 03 — Access-control verification:** add testable RLS/Storage role scenarios and review table/function grants, deletion freeze and private-bucket enforcement.
3. **Prompt 04 — Consistency and resilience:** verify conflict/duplicate behavior, pagination, account-switch and foreground refresh behavior, and document the online-only write model.
4. **Prompt 05 — Staging deployment readiness:** add/review CLI project configuration, required environment names, migration order, function runtime/version, auth redirect and bucket setup; use a disposable staging project only if expressly authorized later.
5. **Prompt 06 — Final integration acceptance:** execute approved staging smoke tests for auth, CRUD, RLS isolation, Storage, export/deletion recovery, then record exact environment/version evidence and remaining production checklist.

## Deferred to final live Supabase integration

No Supabase dashboard, network, account, or storage operation was accessed. Still required are deployed-schema introspection; migration application and status verification; Auth email/confirmation/redirect verification; signed-in and anonymous RLS checks for every table; RPC permission/signature tests; private bucket MIME/size/path tests; Edge Function environment and retry/status verification; cross-account negative tests; actual profile/workout/nutrition/cardio/steps/hydration/weight/photo/export flows; and Android/iOS secure-storage, callback, picker, and share-sheet device tests. Production callback identifiers and privacy/email policies must be supplied through the project owner's approved configuration process. Do not place service-role credentials in Flutter or local committed files.

## Verification

- Source review: all 14 files under `supabase/migrations/`, `supabase/functions/delete-account/index.ts`, Flutter startup/config/session/storage, feature repositories/gateways/models, owner checks, photo/export/deletion paths, and Android/iOS configuration. No production files were changed.
- `flutter analyze` — **passed**, `No issues found!` (completed in 126.9 seconds).
- Focused existing test command for Supabase configuration/initializer/storage, profile/workout/cardio/steps repositories, and deletion source invariants — attempted; runner remained at the first test's loading line and was interrupted. No pass/fail result is claimed.
- `git diff --check` — passed for documentation changes (Git may show LF-to-CRLF advisory messages only).
- `supabase/config.toml` — absent. Deno and Supabase CLI — unavailable. No backend validation/deployment or live operation occurred.
- Audit-only constraint observed: no production behavior, migrations, credentials, dependencies, account data, or navigation were changed.
