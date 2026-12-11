# Phase 15 Prompt 05 — Staging Deployment Readiness & Backend Integration Preparation

**Date:** 2026-12-11  
**Status:** Source audit and preparation complete; live staging readiness is conditional on the blockers below. No Supabase project or database was contacted.

## Executive summary

Audited the repository's actual migrations, client/schema contracts, Auth callback setup, Storage policies, Edge Function, compile-time configuration, secret handling, and existing deployment instructions. Migrations 001–015 are present in lexical/numeric order with unique IDs and no gaps. The Phase 15 Prompt 02 contract tests already inventory 21 relations, required/nullability/type assumptions, RLS/grants/indexes, RPCs, and private Storage expectations. Feature-specific owner checks and source-level tests are also present.

Two confirmed preparation defects were corrected:

1. Supabase CLI configuration was absent. Added `supabase/config.toml` with the project slug and the required `verify_jwt = false` setting for `delete-account`. This endpoint has an unauthenticated operation-status GET after Auth deletion; its destructive POST independently verifies the bearer token with Supabase Auth and enforces recent authentication before it acts. Leaving the CLI gateway JWT check at its default would conflict with the status contract.
2. The tracked `config/supabase.example.json` contained a project-shaped URL and publishable-key-shaped value instead of unmistakable placeholders. Replaced both with invalid-by-design placeholders. The ignored `config/supabase.local.json` was not opened, copied, or changed.

The project is **prepared for controlled staging deployment, but not deployment-ready without remaining checks**: the Edge Function imports an unpinned `@supabase/supabase-js@2` URL and has no Deno lock/config; no Deno or Supabase CLI is installed/used here to bundle or validate it; migration SQL was source-audited but not parsed/applied by PostgreSQL; no deployed project state can be claimed. Pin and review the function dependency before relying on a repeatable release artifact.

## 1. Deployment artifact inventory

| Artifact | Repository finding | Deployment implication |
| --- | --- | --- |
| Ordered SQL | 15 files, IDs 001 through 015, unique and gap-free, under `supabase/migrations/`. | Apply in filename order to a new, empty Supabase project. Flutter startup does not run migrations. |
| CLI manifest | Added `supabase/config.toml`; project slug `fittrack`; `delete-account` gateway JWT verification disabled to preserve the function's explicit verification/status contract. | Run CLI commands only after explicitly linking the intended disposable staging project. |
| Edge Function | `supabase/functions/delete-account/index.ts`; single function; remote import from `https://esm.sh/@supabase/supabase-js@2`. | Function dependency is major-version floating and currently has no lockfile. Pin/validate before a controlled deployment. |
| Storage | Migration 013 creates the `progress-photos` bucket as private, configures MIME/size restrictions, and defines owner-folder object policies. Migration 014 adds deletion-time Storage write freeze. | Bucket source setup is migration-managed; after applying, verify bucket privacy, limits, and policies in staging. Do not create a second bucket. |
| Flutter client config | `config/supabase.example.json` contains placeholders; `config/supabase.local.json` is ignored by Git and was not read. `SupabaseConfig` reads `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY`, and optional `SUPABASE_AUTH_REDIRECT_URI`. | Copy the example locally and supply only the project URL and publishable key. Compile-time values are part of the client build and are not secrets. |
| Auth callback/platform | Development callback is `com.example.fittrack://auth-callback`. Android intent filter and iOS URL scheme match. | Exact redirect URI must be allowlisted in the target project's Auth URL configuration. Example app IDs require replacement before production. |
| Server environment | Function reads `SUPABASE_URL`, `SUPABASE_ANON_KEY`, and `SUPABASE_SERVICE_ROLE_KEY` from `Deno.env`. | Configure only in Edge Function server secrets. Never put the service-role key in Flutter, a checked-in file, CI logs, or a client define. |
| Generated types / seed / local stack | No generated Supabase database types, seed data, `deno.json`, Deno lockfile, or local Supabase stack manifest exists. `deno` and `supabase` executables are not available on PATH. | Generated Flutter DB types and seed data are not required by current architecture; the function dependency lock is a repeatability gap. CLI config is now present. |

The ignored local config's file presence/ignore rule was checked without reading any contents. Secret scanning in this task was source/path based; no credential values were searched for or reported.

## 2. Migration deployment readiness

### Ordering and dependencies

The ordered source sequence is:

1. `202612080001_profile_foundation.sql`
2. `202612080002_exercise_library.sql`
3. `202612080003_custom_exercise_unique_names.sql`
4. `202612080004_workout_foundation.sql`
5. `202612080005_cardio_activities.sql`
6. `202612080006_cardio_progress_analytics.sql`
7. `202612080007_daily_steps.sql`
8. `202612090008_food_catalog.sql`
9. `202612090009_meal_logging.sql`
10. `202612090010_nutrition_daily_goals.sql`
11. `202612090011_hydration_tracking.sql`
12. `202612090012_weight_management.sql`
13. `202612090013_progress_photos.sql`
14. `202612100014_account_deletion_operations.sql`
15. `202612110015_account_table_public_grant_hardening.sql`

No numeric migration ID is missing or duplicated. The dependency order is coherent: profile foundation precedes feature tables; cardio analytics follows cardio; foods precede meal snapshots; progress-photo metadata and bucket precede deletion freeze; migration 015 revokes grants from the relations created by 001–014. Workout session/template deletion ordering is accounted for by deleting sessions before templates because the FK is `ON DELETE RESTRICT`.

All source references needed from Supabase-managed schemas are `auth.users`, `auth.uid()`, and Storage's `storage.buckets`/`storage.objects`; these are platform-provided in a Supabase project. No migration in this repository requires pre-existing FitTrack application tables beyond earlier ordered migrations. Fresh-project SQL execution was not attempted, so the audit cannot certify parser/runtime success. A staging dry run and then a fresh-project push are required before treating the sequence as deployable.

### Schema and security source checks

The migrations define 21 relations: 20 account-data tables plus the service-only account-deletion operation table. They use Auth UUID foreign keys, appropriate composite owner-safe workout references, date-only `date` fields, event/audit `timestamptz`, JSONB food servings/provenance, numeric nutrition/measurement values, unique daily step/weight rows, and ordered workout child uniqueness. `updated_at` triggers and supported optimistic conditional writes align with mapper contracts.

Every account table has RLS source. Migration 015 explicitly revokes `PUBLIC` and `anon` table grants on all 20 account-data relations without removing authenticated/service-role grants. Migration 014 removes client access to deletion-operation state, makes its helper `SECURITY DEFINER` with a fixed search path, restricts execution, freezes writes/reads through restrictive policies during active deletion, and freezes the private progress-photo bucket against new client writes during cleanup. The deletion worker removes Storage objects before database rows and Auth identity; sessions precede restricted templates.

Constraints, indexes, trigger/function dependencies, Auth cascades, deletion order, RPC function grants/search paths, and repeatable `drop policy if exists`/`create policy` patterns were reviewed against the source inventory. Migration 003 intentionally creates a case-insensitive unique index; it is safe for a fresh database but could fail if a pre-existing database contains duplicate owner/name rows. It should not be applied as a retrofit to an unmanaged schema without checking that data first. `IF NOT EXISTS`/policy replacement make several migrations rerunnable, but migrations are versioned one-time steps, not a promise that all SQL can be blindly replayed after partial manual edits.

## 3. Flutter-to-backend contract

Reused `test/contracts/supabase_schema_contract_test.dart` rather than generating DB types. It pins 21 relations and required/nullability/type assumptions from SQL source. Feature mappers use explicit database aliases for custom foods, meal snapshots, UUID identifiers, local dates vs UTC timestamps, numeric values, nullable fields, and owner columns. RPC clients and return decoders are feature-tested; history cursors use deterministic timestamp/date plus ID ordering. Owner identity comes from the authenticated session, and affected gateways reject mismatched IDs before network requests. Stale edits use `updated_at`/expected versions where that behavior is intended. No confirmed source column/type mismatch was found in the schema contract.

Source tests cannot prove deployed PostgREST numeric decoding, RLS, RPC execute grants, or exact database transaction behavior. Validate these with disposable staging records after migration application. The existing contract tests are extended only with the function deployment setting and tracked example-config placeholder assertions; no generated types or broad test harness were added.

## 4. Auth and platform configuration

The app uses Supabase email/password Auth and secure storage for session and PKCE state. Startup configuration uses only a Supabase project URL and publishable key. Password changes reauthenticate with the current password; recovery expects a validated session callback and its exact redirect URI. Android registers the callback scheme/host; iOS registers the scheme. Repository source does not allowlist the URI in a remote project.

For staging, set the email provider and desired email-confirmation behavior in the Auth dashboard; configure the exact `SUPABASE_AUTH_REDIRECT_URI` under Auth URL Configuration → Redirect URLs and the permitted site URL/redirect policy. Use a dedicated staging identity. Email delivery and callback exchange remain unverified. Never claim the development callback works until tested against the specific staging project and installed app.

## 5. Storage and Edge Function

The photo bucket is private and named `progress-photos`; objects use a flat `<owner-uuid>/<photo-uuid>.<jpg|png|webp>` path. Client writes validate/sanitize images; migrations constrain owner folder, object path, MIME, and size; reads use authenticated download/signed URLs; deletion removes object and metadata with recovery semantics. Personal-data export downloads only owner-prefixed private objects and reports incomplete categories. Migration 014 blocks bucket access during deletion.

The Edge Function verifies the bearer token with `auth.getUser`, derives the target user from the verified result, requires a recent `auth_time`, rejects client-supplied owner/table/object lists, and uses service role only from `Deno.env`. It deletes the fixed Storage owner folder first, then the fixed database inventory, and Auth last. Retry resumes the active operation; operation status GET exposes only random operation ID and state. `verify_jwt = false` is intentionally configured at the gateway so that the status GET still works after Auth deletion; destructive POST authorization is enforced in function code. Review that this source contract remains intact whenever changing the gateway setting.

Server secrets required: `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `SUPABASE_SERVICE_ROLE_KEY`. Only the last is privileged; all three belong in Edge Function secret storage. Confirm function deployment region/runtime, dependency bundle, and server environment from the staging dashboard/CLI. No secrets were set.

## 6. Configuration and secret safety

`.gitignore` excludes `.env` and `config/supabase.local.json`; the local file was not opened. The tracked example now uses unmistakable invalid placeholders. No service-role-key reference exists in Flutter Dart source; the Edge Function is the only implementation location for that environment variable. Flutter compile-time configuration is client-visible by design and must contain only a publishable key. The server-only service-role secret must never be placed in `--dart-define`, the example/local Flutter config, app resources, or repository history.

The migration/function source currently lacks a Deno lockfile and imports the `@2` major range through esm.sh. Pin the exact reviewed function dependency and produce a repeatable bundle/lock before production release. This remains a staging-readiness limitation; no unverified version was selected in this source audit.

## 7. Ordered staging integration runbook (not executed)

Perform this only in a dedicated, disposable staging project. Verify the project name/ref at every CLI prompt. Do not use production credentials, accounts, photos, or data.

| Step | Action and environment | Expected result | Verification and safety |
| --- | --- | --- | --- |
| 1. Select/create project | **Dashboard-only:** create/select a project on a zero-cost plan if currently offered and sufficient; verify current plan limits/pricing before creation. Keep it separate from production. | A dedicated project and project ref exist. | Confirm project name/ref in dashboard. Do not use an existing production project. |
| 2. Obtain client config | **Dashboard-only:** locate Project URL and publishable key in Connect/API keys. | Client-safe URL and publishable key only. | Never copy secret/service-role key into Flutter. Do not place values in a ticket or terminal transcript. |
| 3. Configure Flutter locally | **Local:** copy `config/supabase.example.json` to ignored `config/supabase.local.json`; replace placeholders and choose the platform callback. Run `flutter run --dart-define-from-file=config/supabase.local.json`. | Config validation succeeds and app initializes against the selected staging project. | Verify project host and sanitized startup state; keep local config ignored. This is an online connection check, not schema proof. |
| 4. Link and inspect migrations | **Local CLI:** install a current Supabase CLI, run `supabase --version`, `supabase login`, then `supabase link --project-ref <staging-project-ref>`. Review `supabase/migrations` order and inspect the linked dashboard project identity. Run `supabase db push --dry-run` if supported by the installed CLI version. | CLI links only to the intended empty staging project and lists 001–015 in order. | Abort on any unexpected remote migration/history or schema. Never use `--include-all` to conceal history mismatch. Do not apply from an unreviewed checkout. |
| 5. Apply migrations | **Local CLI against staging:** after reviewing the dry run and confirming project ref, run `supabase db push`. This applies migrations 001–015 to the linked project. | All migration versions apply without SQL/constraint errors. | Inspect CLI output and migration history in dashboard. Stop on the first error; do not manually skip or reorder a migration. No migration was run in this task. |
| 6. Configure Auth | **Dashboard-only:** enable Email provider, decide sign-up/email confirmation, and add the exact callback URI to Auth URL Configuration → Redirect URLs. Set the staging Site URL/redirect policy as appropriate. | Email/password and callback policy match the test plan. | Test only with a dedicated staging address/account and controlled inbox. Verify provider and URL settings before sending any email. |
| 7. Verify photo bucket | **Dashboard-only after migration 013:** confirm `progress-photos` exists, is private, and has the configured size/MIME limits. Review Storage policies from migrations 013/014. Do not create a duplicate bucket. | Private bucket plus owner-folder policy is present. | Inspect policy definitions and test with two disposable accounts; one owner must not read/write the other's path. |
| 8. Set function secrets | **Dashboard-only recommended:** in Edge Function secrets set `SUPABASE_URL`, `SUPABASE_ANON_KEY`, and `SUPABASE_SERVICE_ROLE_KEY` for the staging project only. If CLI is used, use `supabase secrets set --env-file <protected-file> --project-ref <staging-project-ref>` with that file outside the repository and protected from shell/log capture. | Function runtime has required server values; none are in client config. | Verify secret names only, never print values. Confirm project ref before saving. |
| 9. Deploy function | **Local CLI:** after pinning/reviewing the Deno dependency and verifying `supabase/config.toml`, run `supabase functions deploy delete-account --project-ref <staging-project-ref>`. Keep configured `verify_jwt = false` only because function POST performs explicit Auth verification and GET must reconcile post-deletion status. | Function is deployed and reachable in staging. | Inspect deployment logs for bundle/runtime errors; confirm no secret values are logged. Test unauthenticated POST rejection and status response behavior before any destructive use. |
| 10. Verify ownership/RLS | **Dashboard + app with two test accounts:** create two disposable staging users; perform representative reads/writes for profile, workouts, meals, cardio, steps, hydration, weight, and photos. Attempt cross-owner access using account B to account A's known test IDs. | Owner sees own records; the other user is denied/gets no rows. | Inspect RLS policies and server responses; do not use production identities. Verify failed writes are surfaced and not shown as saved. |
| 11. Verify Auth flows | **App + staging inbox:** register, confirm if enabled, sign out/in, restore session, request reset, use callback, change password. | Auth state and redirect behavior match settings. | Use a disposable account; check callback URI exactly. No test emails/accounts were created in this task. |
| 12. Verify image lifecycle | **App + staging bucket:** upload a synthetic non-personal test image, view it, edit metadata, and delete it; test an owner mismatch with the second account. | Object and metadata lifecycle succeeds; private access is owner-scoped. | Use no personal photos. Confirm deleted object and metadata in staging; only test compensating/retry states on disposable data. |
| 13. Verify export | **App:** request export for a disposable user and inspect manifest/category statuses and archive contents. | Export includes owned rows and only retrievable owned photos; incomplete categories are labeled. | Store archive securely and delete it after review. Never export production/user data. |
| 14. Verify account deletion last | **App/function:** use only a dedicated disposable account containing only test records. Reauthenticate, explicitly confirm, then call deletion once. Test status reconciliation only with its returned random operation ID. | Storage, rows, and Auth identity are deleted in order; retries report completion safely. | This is irreversible. Confirm project and account immediately before action; never test against a production account. |
| 15. Close staging test | **Dashboard:** verify expected test records/objects are gone and review Auth logs/function logs for safe errors. Remove disposable project if no longer needed. | No test data is mistaken for production data; test artifacts are cleaned up. | Keep a record of migration versions and settings without recording keys, passwords, or tokens. |

## 8. Confirmed corrections and files

- Added `supabase/config.toml` with `project_id = "fittrack"` and the function JWT-verification setting described above.
- Replaced project-shaped values in `config/supabase.example.json` with invalid placeholders; local ignored configuration was untouched and unread.
- Extended `test/features/account_data/deletion_backend_source_test.dart` to pin the gateway/function JWT contract and example placeholders.
- Updated `README.md`, `PROJECT_SPEC.md`, `ARCHITECTURE.md`, `IMPLEMENTATION_STATUS.md`, and `DEVELOPMENT_LOG.md` with the correct source-only readiness and deployment instructions.
- Added this report.

No migration, UI, five-destination navigation, theme, dependency, or live configuration was changed.

## 9. Verification

Exact results are recorded after completion:

- Migration inventory: **15 ordered files**, IDs 001–015, unique/gap-free.
- `flutter pub get` — passed; dependencies resolved. The tool reported 26 packages with newer versions unavailable under current constraints; no dependency was added or upgraded.
- Focused command: `flutter test --concurrency=1 --reporter compact test/contracts/supabase_schema_contract_test.dart test/features/account_data test/features/progress_photos test/core/config test/core/services/secure_auth_storage_test.dart test/core/services/supabase_initializer_test.dart test/features/auth/data/supabase_auth_repository_test.dart test/features/auth/domain/auth_session_controller_test.dart test/features/profile/data/supabase_profile_repositories_test.dart test/features/cardio/data/supabase_cardio_activity_repository_test.dart test/features/hydration/data/supabase_hydration_repositories_test.dart test/features/steps/data/supabase_daily_steps_repository_test.dart test/features/workouts/data/supabase_workout_template_repository_test.dart test/features/workouts/data/supabase_workout_session_repositories_test.dart` — **194 passed, 1 skipped, 0 failed**.
- `flutter test --concurrency=1 --reporter compact` — **692 passed, 1 skipped, 0 failed**. The skip is the existing compile-time Supabase configuration environment test, which requires local defines; no local config was read or passed to the test run.
- `flutter analyze` — passed: **No issues found** (ran in 47.9 seconds).
- `dart format --output=none --set-exit-if-changed lib test` — passed: **301 files, 0 changed**.
- `git diff --check` — passed with exit code 0; Git emitted only LF-to-CRLF working-copy advisory warnings.
- Migration inventory check — passed: **15 files; IDs 001–015 unique, ordered, and gap-free**.
- Secret/config check — tracked example contains only placeholders, local config remains ignored and was not read or modified, no Dart source contains the service-role environment variable, and no live Supabase settings/credentials were introduced.

The `deno` and `supabase` commands were not found on PATH. No local database, network request to Supabase, migration execution, account, email, Storage object, deployment, or secret-setting command was run. This report describes repository source only, not deployed staging state.
