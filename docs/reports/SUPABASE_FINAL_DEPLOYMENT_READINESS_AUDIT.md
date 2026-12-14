# FitTrack — Final Supabase Deployment Readiness Audit

- **Date:** 2026-12-14
- **Scope:** Read-only audit of local migrations, application contracts, account-deletion implementation, and user-supplied remote inspection results.
- **Remote project reference supplied:** `ugbvuvjrzxqyjvyrhcxr`
- **Recommendation:** **BLOCKED — do not deploy yet.** The supplied target is designated production, its intended use has not been confirmed for this deployment, and the required account-deletion Edge Function is not deployed. The latest supplied Storage inventory reports zero buckets and objects; this is stronger evidence than the earlier empty bucket query, but remains user-supplied rather than independently verified.

## Evidence boundaries

This report separates evidence by origin:

- **Local source verified:** checked-in migrations 001–015, local Supabase config, Flutter schema contract/gateways, account-deletion Edge Function source, and relevant application flow.
- **Remote evidence supplied by the user:** project reference and target designation, migration/table/function/policy/grant/Storage/Edge Function/secret-list results, plus the latest bucket/object and exact schema ACL outputs. Codex did not repeat authentication or remote inspection and did not independently verify them.
- **Unverified:** whether production is the intended target; Edge Function configuration values; completeness of the supplied remote inventory and effective grants beyond the reported schema ACLs; and any remote fact not explicitly included in the supplied output.

No remote command or SQL was run. No credentials, tokens, passwords, or secret values were accessed. No migrations, functions, buckets, policies, grants, or data were changed.

## Executive assessment

The local migration chain and Flutter source are designed as a coordinated Supabase schema. The migrations define 20 application data tables plus the account-deletion control table, owner-scoped RLS, repository RPCs, a private progress-photo bucket, and final PUBLIC/anon table-privilege hardening. The source-only schema contract review found no known app-to-migration mismatch; that does not prove compatibility with the remote project.

The supplied remote results indicate zero applied migrations and no `public` application relations, so the project may be a fresh application schema. The latest supplied Storage inventory says `total_buckets = 0` and `total_objects = 0`; separate Storage CLI listings reportedly returned no bucket or object entries. These mutually supporting results lower the likelihood of an existing-bucket overwrite or object impact, but they have not been independently verified and do not authorize writes. The target is described as **production**, and explicit confirmation that production is intended was not supplied. Do not make a first deployment to production on this evidence.

Migration 013 can update an existing `progress-photos` bucket configuration. The latest supplied zero-bucket/zero-object inventory suggests no current bucket configuration or object set to overwrite, but source-level upsert risk remains and must be rechecked immediately before deployment. Migration 014 installs account-deletion freeze policies, while the local `delete-account` function is not reported deployed and its server configuration is unverified. Supplied exact schema ACLs show USAGE only for PUBLIC, anon, authenticated, postgres, and service_role, with CREATE and USAGE for pg_database_owner; every reported grant is not grantable. These values do not by themselves establish all table/function privileges, but no unexpected PUBLIC/anon CREATE grant on `public` is reported.

## Local migration inventory (ordered)

| # | Migration | Local objects and effects | Dependencies and deployment risks |
|---|---|---|---|
| 001 | `202612080001_profile_foundation.sql` | Creates `profiles`, `fitness_profiles`, `fitness_targets`; Auth-user ownership, checks, timestamps, update helper/triggers, RLS owner policies, anon revocation and authenticated grants. | Requires Supabase Auth `auth.users`. |
| 002 | `202612080002_exercise_library.sql` | Creates `custom_exercises`, text-array validation helper, owner/name index, update trigger, RLS owner policy, anon revocation and authenticated grants. | Requires Auth. Migration 003 relies on this table and index. |
| 003 | `202612080003_custom_exercise_unique_names.sql` | Drops the old non-unique owner/name index and creates a unique index on owner plus `lower(name)`. No row deletion. | Case-insensitive duplicate names per owner block index creation. If the remote table is absent and the chain never partly ran, there are no rows to conflict; otherwise run the read-only duplicate preflight. |
| 004 | `202612080004_workout_foundation.sql` | Creates `workout_templates`, `workout_template_exercises`, `workout_sessions`, `workout_session_exercises`, `workout_sets`; owner/composite foreign keys, validation/order constraints, indexes, triggers, RLS/grants, and workout/template RPCs including atomic template update. | Depends on Auth and custom exercise references. Replaces named triggers/policies. Runtime RPCs perform owner-scoped deletes/replacements. `IF NOT EXISTS` does not reconcile incompatible existing definitions. |
| 005 | `202612080005_cardio_activities.sql` | Creates `cardio_activities`, bounded duration/value checks, owner/date index and update trigger, owner RLS and authenticated access. | Requires Auth. |
| 006 | `202612080006_cardio_progress_analytics.sql` | Creates owner-scoped `fittrack_cardio_analytics(p_from timestamptz, p_through timestamptz) returns jsonb` and execute grants. | Depends on 005. |
| 007 | `202612080007_daily_steps.sql` | Creates `daily_step_records` and `daily_step_goals`, date/count checks, owner/date index, triggers, RLS and role grants. | Requires Auth; goal access is narrower than CRUD where defined. |
| 008 | `202612090008_food_catalog.sql` | Creates `food_items` with built-in/custom ownership, names/localization/category/aliases, nutrient values, serving JSON, provenance and quality fields; indexes including aliases GIN and name search; RLS and grants. | Requires Auth. Built-in catalog content is bundled by the app; this migration does not seed it. |
| 009 | `202612090009_meal_logging.sql` | Creates `meal_entries` with owner/date indexes, food/nutrient snapshots, checks, RLS and authenticated access. | Requires Auth. No FK to `food_items`, preserving snapshots after food deletion. |
| 010 | `202612090010_nutrition_daily_goals.sql` | Creates per-owner `nutrition_daily_goals`, nullable manual targets, bounds and an at-least-one-target check, RLS and select/insert/update grants. | Requires Auth; no delete grant by design. |
| 011 | `202612090011_hydration_tracking.sql` | Creates `hydration_entries` and `hydration_daily_goals`, amount/date checks, history index, update triggers, owner RLS and grants. | Requires Auth; goal operations are narrower than entry CRUD. |
| 012 | `202612090012_weight_management.sql` | Creates `weight_records` and `weight_goals`, positive bounded kilogram values, owner/date uniqueness and history index, triggers, RLS and grants. | Requires Auth. |
| 013 | `202612090013_progress_photos.sql` | Creates `progress_photos` metadata, owner/date index, path/MIME/size/dimension checks and trigger; upserts `progress-photos`; defines owner-folder Storage policies. | Requires Auth and Supabase Storage schema. Conflict upsert updates bucket name, privacy, size limit and MIME settings. Inspect existing bucket and objects first. |
| 014 | `202612100014_account_deletion_operations.sql` | Creates `account_deletion_operations`, status checks/index, enables RLS, revokes public/anon/authenticated access and grants `service_role`; adds security-definer `fittrack_account_deletion_in_progress()` and restrictive freeze policies on 20 user-data tables plus `storage.objects`. | Requires prior tables and Storage. No Auth FK preserves completion status after user deletion. Creates no operation rows and deletes no user data. Coordinate with the separate trusted Edge Function. |
| 015 | `202612110015_account_table_public_grant_hardening.sql` | Revokes all table privileges from `PUBLIC` and `anon` on the 20 user-data tables. | Requires all 20 tables from 001–013. Preserves authenticated/service-role grants; does not modify schema ACLs or function execute privileges. |

### Expected tables and ownership

The 20 application tables are `profiles`, `fitness_profiles`, `fitness_targets`, `custom_exercises`, `workout_templates`, `workout_template_exercises`, `workout_sessions`, `workout_session_exercises`, `workout_sets`, `cardio_activities`, `daily_step_records`, `daily_step_goals`, `food_items`, `meal_entries`, `nutrition_daily_goals`, `hydration_entries`, `hydration_daily_goals`, `weight_records`, `weight_goals`, and `progress_photos`. Migration 014 adds `account_deletion_operations`, for 21 expected public relations total.

Owner references generally point to `auth.users(id)`; workout children also constrain owner identity in composite foreign keys. `meal_entries` intentionally retains a food snapshot without a food FK. The deletion operation owner is nullable and has no Auth FK.

## Local implementation compatibility

The existing source contract review covers repository table/column names, RPC signatures, policy/grant expectations, and photo bucket/path behavior. The application derives ownership from its authenticated session. Progress photos use a private `progress-photos` bucket and owner UUID folder with a photo UUID filename/extension. The account-deletion repository calls `delete-account` and exposes status recovery using the same operation ID.

No local source-to-migration mismatch is identified by the checked-in contract. This establishes only compatibility between checked-in code and SQL, not remote compatibility.

## Supplied remote inspection evidence (not independently verified)

| Area | Supplied result | Audit interpretation |
|---|---|---|
| Target | `ugbvuvjrzxqyjvyrhcxr`; CLI called environment `production` | Project reference was user-confirmed; production intent for this deployment still needs explicit confirmation. |
| Migration history | Zero applied versions | Suggests no migrations applied, but query role/source and complete result were not independently checked. |
| Public relations | No public base tables, views, materialized views, or foreign tables | Consistent with a fresh application schema if visibility is complete. Does not imply all schemas are empty; Supabase Storage relations exist. |
| Public objects | No reported public functions, policies, table grants, function privileges, columns, constraints, indexes or triggers | Query scope and role visibility are unverified. “No public functions” does not mean no managed functions outside `public`. |
| Schema ACLs | PUBLIC: USAGE; anon: USAGE; authenticated: USAGE; pg_database_owner: CREATE and USAGE; postgres: USAGE; service_role: USAGE. Every reported privilege has `is_grantable = false`. | User-supplied exact output. It reports no PUBLIC/anon CREATE grant. Migration 015 does not alter schema ACLs. Confirm this output was taken from the intended database/role and review table/function privileges separately. |
| Deletion control table | `account_deletion_operations` absent | Consistent with zero migrations; does not rule out differently named objects or other schemas. |
| Storage | Inventory reports `total_buckets = 0` and `total_objects = 0`; `storage ls --remote=... --experimental` listed no buckets; recursive listing of `progress-photos` listed no objects. | Converging supplied evidence indicates no current bucket/object data. Codex did not execute these commands; confirm query success/permissions and recheck target immediately before migration 013. |
| Edge Functions | No deployed functions | Supplied evidence indicates `delete-account` is absent. |
| Function secrets | No configured secret names reported | Names alone do not validate values and may omit platform-provided standard variables. Cannot establish readiness. |
| Remote modifications | None reported | No remote write was performed in this audit. |

## Critical migration risk assessment

### Migration 003 — case-insensitive uniqueness

The unique index is on `(user_id, lower(name))`; duplicates per owner ignoring case block creation. The reported absent table would eliminate that conflict only if the remote inventory is complete and no partial/untracked objects exist. Use the read-only duplicate preflight in the existing [inspection plan](SUPABASE_READ_ONLY_REMOTE_INSPECTION_PLAN.md) if the table exists. Do not repair duplicates without separate authorization.

### Migration 013 — Storage bucket and policies

Local source configures `progress-photos` as private (`public = false`), with a 10 MiB maximum (`10,485,760` bytes), and JPEG, PNG and WebP MIME types. Storage policies restrict object paths to the authenticated owner folder. The bucket upsert overwrites those settings when the bucket ID already exists; it does not delete existing objects. The latest supplied inventory reports zero buckets and objects, corroborated by empty Storage CLI listings. Before migration 013, recheck the correct project and query success. If a bucket or object appears, stop and obtain an explicit decision; if zero is confirmed, record that there is no existing bucket configuration/object data to overwrite.

### Migration 014 — account-deletion freeze and Edge Function

The local Edge Function is separate from SQL and is not reported deployed. It checks recent authentication (15-minute maximum age), validates the bearer token with Auth, derives owner identity only from the verified user, rejects caller-supplied owner/table/object selectors, and uses the service role for a fixed cleanup workflow. It records an operation, cleans photo objects under the owner folder, deletes data in a fixed dependency-aware order, then deletes the Auth identity. Sanitized retryable failures and status recovery by operation UUID are implemented. The local config sets `verify_jwt = false` because the handler verifies requests itself; actual remote configuration is unknown.

Migration 014's restrictive policies deny authenticated access while an owner has a non-completed operation row. The migration creates the table and policies but no operation rows, so applying it alone does not freeze all accounts. Account deletion must nevertheless remain disabled until the function is deployed with valid server-side configuration and monitoring/recovery procedures. A `retryable_failure` remains non-completed and continues the freeze until recovery resolves it. Do not test deletion against a real account.

The reported empty secret-name list does not establish whether required server configuration is available: Supabase may inject standard environment variables automatically, and names cannot validate values. Do not disclose or request secret values in this process.

### Migration 015 — privilege hardening

Migration 015 revokes table privileges from `PUBLIC` and `anon` on the 20 application tables. It preserves authenticated and service-role grants and does not change public-schema ACLs or function execute grants. Review the reported schema-level privileges separately. Verify that authenticated repository operations remain granted and RLS is enabled before release.

### Other replacement/destructive behavior

No migration contains `DROP TABLE`, `TRUNCATE`, or an unscoped migration-time delete of application data. Narrow replacement operations include migration 003's old index drop and migrations 004/013/014 named trigger/policy replacements. Migration 013's bucket upsert is the explicit configuration overwrite risk. Workout RPCs and the account-deletion function perform destructive operations only as runtime workflows, not as migration-time cleanup. `IF NOT EXISTS` does not reconcile incompatible existing objects.

## Ordered migration execution and verification plan

The following is a proposal for a separately authorized deployment. It is **not** an instruction to execute now. Never skip or reorder versions. Preserve migration filenames and checksums. Before any deployment, validate the CLI's exact version-specific batch/target behavior from local help; do not use repair, reset, `--include-all`, or a guessed flag to force history.

### Safest isolated rehearsal

1. Provision a dedicated, disposable Supabase **staging** project under the user's account. Confirm its project reference and environment designation explicitly; never reuse production for rehearsal.
2. Use an isolated checkout of this exact FitTrack revision and a separate project-local CLI home/config link to staging. Keep secrets outside the repository, use only the staging project's client/public config for the test build, and never copy production credentials or user data.
3. Confirm staging migration history is empty and inspect its schema/Storage baseline. If it is not empty or does not match the expected clean baseline, stop and choose a clean staging project rather than reset/repair it.
4. Run a dry-run/preview first, inspect the complete ordered pending list and DDL impact, and verify the target reference again. Then, only with separate staging-write authorization, apply the exact 15 committed migration files through the supported migration runner in timestamp order so migration history is tracked. Do not hand-run SQL in the Dashboard as a substitute for migration application: doing so can leave the migration ledger out of sync.
5. If the supported runner can apply a bounded version range without altering files or ledger state, apply and verify these batches: 001–003, 004–006, 007–012, 013, 014, then 015. Confirm the exact syntax in the installed CLI help first. If it cannot safely bound ranges, do not invent a mechanism: run the complete chain on the disposable staging project in one ordered operation, then perform all checkpoints below against the resulting state. A migration failure must stop the run; preserve logs and resolve the source/target issue before retry, with no repair command.
6. Run schema contract tests and read-only verification on staging, then build/install the Android app and complete the manual checklist below. Reset the disposable staging project only if its owner separately authorizes destructive reset; otherwise provision a fresh staging project for another rehearsal.

### Exact production order and checkpoints

Production is not approved. After the user confirms target and separately authorizes the work, apply the migrations using the same tracked, timestamp-ordered migration runner and verified batching approach as staging. At each checkpoint compare applied version history, expected schema, RLS, grants, indexes, constraints, triggers, functions and application behavior. Stop on any mismatch; never repair or continue past a failed checkpoint without review.

| Checkpoint | Ordered migration files | Required post-apply verification before proceeding |
|---|---|---|
| A | `202612080001`–`202612080003` | History contains exactly these three versions. Verify three profile/fitness tables plus `custom_exercises`, expected Auth FKs/columns/checks, owner RLS/policies, grants, updated-at/array helper, and `custom_exercises_owner_name_uidx` definition. Run duplicate preflight before 003 if any existing table/data was found; verify no duplicate owner + lowercase name remains and unique index is valid. |
| B | `202612080004`–`202612080006` | History through 006 only. Verify five workout relations, composite ownership FKs, constraints/indexes/triggers, template and workout RPC signatures/security grants, atomic template update behavior from staging tests, `cardio_activities`, and cardio analytics RPC. |
| C | `202612080007`–`202612090012` | History through 012 only. Verify step record/goal, food catalog, meal snapshot, nutrition goals, hydration entry/goal, weight record/goal tables; exact columns/types/checks/unique indexes; RLS policies/grants and analytics/query RPC contracts. Run repository/schema contract and staging integration checks. |
| D | `202612090013` | Immediately before application, recheck bucket and object counts/configuration against project ref. Confirm no pre-existing `progress-photos` bucket or objects, or stop for explicit overwrite decision. After apply verify bucket ID, private setting, 10 MiB limit, JPEG/PNG/WebP allowlist, owner folder policies, metadata table RLS, signed URL behavior, and unauthorized cross-owner access denial using staging accounts only. |
| E | `202612100014` | Keep account deletion UI/function unavailable. Verify `account_deletion_operations` schema, unique nullable owner semantics, RLS and service-role-only table grants, status check, `fittrack_account_deletion_in_progress()` security/search path/execute grants, and all 21 restrictive freeze policies (20 tables plus Storage). Confirm no operation rows exist. Do not create a deletion operation against a real account. |
| F | `202612110015` | Verify history through 015. Confirm PUBLIC and anon have no privileges on all 20 application tables; authenticated and service-role grants remain exactly as intended; account operation table stays service-role-only; RLS remains enabled; confirm migration did not change public schema ACLs or RPC grants. Re-run read-only schema/RLS/grant contract queries and app integration checks. |

If staged as a single operation, treat A–F as **post-run audit checkpoints**: inspect each expected object and migration definition after all versions complete, then use the Android milestone sequence for behavioral verification. Production should only follow a clean, reproducible staging rehearsal and successful checkpoint review.

## Account-deletion enablement conditions

Do not expose or enable the delete-account action until all conditions below are met:

1. Migration 014 is applied and verified; migration 015 and final RLS/grant audit are complete.
2. The reviewed `delete-account` Edge Function is deployed to the same confirmed project with the intended `verify_jwt = false` setting because the handler performs its own bearer-token/user verification. Confirm deployment metadata and runtime logs without exposing secrets.
3. Required server-side environment is present and operationally validated without displaying values. Never use client-exposed keys for privileged operations; never place the service-role key in Flutter configuration.
4. Function checks pass in staging: valid authenticated owner only, recent-auth enforcement, no caller-selected owner/tables/objects, photo folder cleanup, fixed dependency order, idempotent retry with same operation ID, terminal status recovery, sanitized errors, and cross-user denial.
5. Monitoring and an operator recovery procedure exist for `retryable_failure`; such a status leaves restrictive freeze policies active. Confirm alerting and an owner for stuck-operation recovery.
6. App release gates the action off until the function and database are ready; an approved manual test account is used in staging only. Never test account deletion against a real production account during this milestone.

## Manual Android testing milestones

The previous Codex execution environment could not detect an Android SDK. The user's local Windows environment previously reported Android SDK 37 and a physical Android device. Android build/install readiness still needs confirmation through a fresh local debug build and install; this audit does not claim the user's machine lacks an SDK.

After migrations **001–013** are successfully applied to the isolated staging backend, the following authenticated features become candidates for manual integration testing. Feature visibility still depends on app configuration/build and a controlled staging account. Built-in catalogs remain bundled and can be browsed offline; user-persisted behavior requires the matching backend tables.

### Milestone 0 — Device and environment readiness

- Confirm Android debug build and installation on a physical device or emulator; record device/API level and app revision.
- Launch with staging Supabase compile-time configuration only; verify the displayed project/environment is staging and no production credentials are used.
- Verify signup/login/session restoration and logout with a controlled test account; confirm email-confirmation flow as configured. Do not use production accounts for destructive tests.

### Milestone 1 — migrations 001–003 (profile and exercise foundation)

- Complete first-time profile onboarding; reopen app and verify profile persistence and authenticated ownership.
- Edit personal and fitness profile fields; confirm null optional values and unit preferences round-trip.
- Browse/search/filter the offline built-in exercise library and open detail screens.
- Create/edit/delete custom exercises; verify per-owner isolation and case-insensitive duplicate rejection.

### Milestone 2 — migrations 004–006 (workouts and cardio)

- Create/edit workout templates with ordered exercises; verify atomic update and retry behavior.
- Start, edit, log sets, finish, and inspect workout history/details; verify performance and analytics queries.
- Log/edit/delete cardio activities and inspect cardio history/analytics; confirm bounds and date filtering.

### Milestone 3 — migrations 007–012 (steps, nutrition, hydration, weight)

- Record daily steps and goal; inspect history/progress.
- Search the bundled food catalog; log meals and daily macro totals; edit/delete entries and verify saved snapshots.
- Record water and set a manual hydration goal; inspect history/progress.
- Record weight, manage a weight goal, inspect BMI/health metrics and history charts; verify no fabricated target values.
- Review Home/Progress daily summaries and weekly analytics against the underlying staging records.

### Milestone 4 — migration 013 (progress photos)

- Upload allowed JPEG/PNG/WebP image within the 10 MiB limit; verify private object access and owner-scoped path.
- Confirm photo metadata/list/detail/gallery, editing/deletion, before/after comparison, retry and partial-failure recovery.
- Verify signed URLs expire and another staging user cannot read or mutate the object/metadata.

Migrations 014–015 are security/deletion controls rather than prerequisites for the feature checklist above. Validate them using staging-only security tests and read-only audits; only enable account deletion after every condition in the previous section passes.

## Remaining user approvals and decisions

1. Confirm whether `ugbvuvjrzxqyjvyrhcxr` is intentionally the production target; choose/provide the isolated staging project reference for rehearsal.
2. Authorize separately the creation of a disposable staging project and its schema writes, if not already available.
3. After staging success, provide explicit authorization for production migrations 001–015, stating target project and approved maintenance window. No authorization is implied by this audit.
4. Confirm the zero-bucket/zero-object and schema ACL outputs were produced against the exact intended project with successful query/CLI permissions; require a fresh preflight immediately before migration 013.
5. Decide whether existing production data or manually-created objects require backup/export and how rollback/recovery will be handled. Migration rollback is not assumed safe.
6. Approve coordinated deployment/configuration of the `delete-account` function and required server-side environment, and appoint monitoring/recovery ownership. Keep deletion disabled until approved and verified.
7. Run a fresh local Android debug build and install using the user's reported SDK 37/device before claiming Android manual verification. The prior Codex environment limitation is not evidence that the user's machine lacks an SDK.

## User Decisions Required Before Deployment

1. Confirm whether project `ugbvuvjrzxqyjvyrhcxr`, identified as **production**, is intentionally the deployment target or provide the isolated staging project reference for rehearsal.
2. Separately authorize creation/use of a disposable staging project and its schema writes, if needed. No authorization is implied here.
3. After staging success, separately authorize production migrations 001–015 for the exact target and maintenance window. This report grants no deployment authorization.
4. Confirm the supplied zero-bucket/zero-object and schema ACL results came from the intended project with successful permissions; repeat read-only preflight immediately before migration 013.
5. Decide the backup/export, rollback/recovery plan, maintenance window, and post-deployment verification owner. Migration rollback is not assumed safe.
6. Approve coordinated deployment/configuration of `delete-account` and its required server-side environment; appoint monitoring/recovery ownership. Keep deletion disabled until every enablement condition passes.
7. Perform a fresh local Android debug build and install using the previously reported SDK 37 and physical device before claiming manual Android verification.

## Final readiness decision

**BLOCKED.** Local source is internally contract-checked. Latest user-supplied evidence reports zero Storage buckets/objects and public-schema ACLs of USAGE for PUBLIC/anon/authenticated/postgres/service_role and CREATE+USAGE for `pg_database_owner`; Codex did not independently query those results. Deployment remains blocked by unconfirmed production intent, staging rehearsal and fresh target preflight, plus the undeployed/unverified account-deletion Edge Function. Obtain separate explicit authorization before any remote write.

### Scope confirmation

No remote CLI or SQL was executed. No login, link, migration, database mutation, Storage mutation, policy/grant change, Edge Function operation, credential inspection, or account operation was performed. Local Supabase config, migrations and application source were not modified. The latest Storage and ACL results above are the user's evidence only.
