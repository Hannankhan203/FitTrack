# Phase 14 Prompt 01 — Security & Privacy Architecture and Integration Audit

**Date:** 2026-12-10  
**Status:** Audit and implementation plan complete; no feature implementation started.

## Executive summary

The audit reviewed the current Flutter auth/session implementation, account-owned feature repositories, all 13 SQL migration sources, RLS and private Storage policies, callback configuration, logging/error paths, and existing privacy/account-management UI. The source code has meaningful owner-scoped controls, but this repository cannot prove that any migration or policy is deployed in the user's Supabase project.

The main account-isolation gap is that app auth state contains only a status enum, not the authenticated user identity or a session generation. A direct SDK account replacement that remains `authenticated` can be suppressed as an unchanged status, leaving mounted account-owned pages without a general identity-change notification. The ordinary app flow signs out before another user signs in, but Prompt 02 should harden the invariant for all session changes. Other notable gaps are missing Android/iOS recovery callback registration, no authenticated password-change/reauthentication flow, no export or complete account-deletion flow, no declared retention policy, and no explicit image EXIF stripping.

No authentication behavior, migration, dependency, platform configuration, or remote system was changed. This report establishes the source-level findings and dependency-ordered plan for Prompts 02–06.

## Audit scope and inspected files

### Authentication and startup

- `lib/main.dart`, `lib/app/auth_startup.dart`, `lib/app/fit_track_app.dart`
- `lib/core/config/supabase_config.dart`, `lib/core/services/supabase_initializer.dart`, `lib/core/errors/app_error_handler.dart`, `lib/core/errors/supabase_setup_error.dart`
- `lib/features/auth/domain/auth_repository.dart`, `auth_session.dart`, `auth_session_controller.dart`, `registration.dart`
- `lib/features/auth/data/supabase_auth_repository.dart`
- `lib/features/auth/presentation/auth_repository_scope.dart`, `login_page.dart`, `sign_up_page.dart`, `forgot_password_page.dart`, `password_update_page.dart`
- `android/app/src/main/AndroidManifest.xml`, iOS Runner configuration, `pubspec.yaml`, README setup instructions

### Ownership, feature data, and tests

- `lib/features/profile/data/supabase_profile_repositories.dart`, `profile_table_gateway.dart`, profile/fitness domain contracts and Profile/onboarding/goal pages
- Owner-scoped feature domains, data adapters, and startup wiring for exercises, workouts, cardio, steps, foods/meals/nutrition goals, hydration, weight, progress photos, Home, and Progress
- `supabase/migrations/202612080001_profile_foundation.sql` through `202612090013_progress_photos.sql` (all 13 migration sources)
- Relevant repository/UI tests under `test/features/auth`, `test/features/profile`, and the owner-scoped feature test directories
- `PROJECT_SPEC.md`, `ARCHITECTURE.md`, `IMPLEMENTATION_STATUS.md`, `DEVELOPMENT_LOG.md`, and existing phase reports

### Files modified

- `README.md` — corrected an obsolete sentence claiming fitness tracking is not implemented; clarified that complete account deletion and user-data export are not implemented.
- `PROJECT_SPEC.md` — recorded Phase 14 audit status and high-level findings.
- `ARCHITECTURE.md` — recorded source/deployment boundaries and the account-deletion/session findings.
- `IMPLEMENTATION_STATUS.md` — recorded the audit and staged security plan.
- `DEVELOPMENT_LOG.md` — added a dated Prompt 01 audit entry.
- `docs/reports/phase-14-prompt-01.md` — this report.

No Dart source, test, dependency, migration, platform configuration, credentials, or remote resource was changed.

## Existing authentication and account protections

| Area | Verified source behavior | Limits / remaining work |
|---|---|---|
| Supabase configuration | URL and modern `sb_publishable_` client key are compile-time values; validation rejects placeholders/invalid values; `SupabaseConfig.toString()` is redacted. No service-role key is required by the client. | Configuration shape does not prove network reachability or the deployed project's settings. No credential values were read for this audit. |
| Startup and repository selection | `SupabaseInitializer` validates configuration, returns a typed success/unavailable result, sanitizes initialization exceptions, and startup injects feature repositories only when a client exists. | No live Supabase initialization or database operation was performed. |
| Registration | Required fields are validated; password is obscured and cleared after submission; email-confirmation-without-session is represented as success. Duplicate/disabled registration results use a generic rejection. | Server-side password policy and rate limits remain authoritative; live provider behavior was not checked. |
| Login and logout | Credentials are passed through the auth repository; raw `AuthException` messages are mapped to app-owned failure kinds. Logout is confirmation-gated in Profile; a failed sign-out does not falsely remove the shell. | No session/device listing, revoke-other-sessions UI, MFA, or device lock is implemented. |
| Session restoration | `AuthSessionController` subscribes once, restores from the SDK, and ignores a late restoration result superseded by an auth-state event. The Supabase SDK owns token refresh/expiration behavior; auth stream errors move app state to unavailable. | The app stores only `AuthSessionStatus`, not user ID/session generation. Same-state identity replacement may not notify mounted views. Explicit account sign-out/in follows separate status transitions. |
| Owner isolation | Feature adapters commonly derive the current owner from the SDK session, scope reads/writes by that owner, validate returned ownership, and use current-user/RLS checks. Some repositories also reject stale async responses. | Client checks are defense in depth, not authorization. Profile repository operations do not independently recheck the owner after every awaited gateway call; the Profile UI performs load checks. Same-status account replacement is not globally broadcast. |
| Auth errors and logs | Auth failures are represented by generic typed messages; recovery requests use non-enumerating feedback. Startup diagnostics include only a sanitized setup category/message. No explicit auth password/token logging call was found. | `AppErrorHandler` delegates Flutter framework errors to the standard diagnostic presenter; no remote crash reporter is configured. Future telemetry must avoid raw auth exceptions and personal values. |

### Password management and recovery

- Registration, password sign-in, sign-out, reset-email request, and password update are mediated by `SupabaseAuthRepository`.
- Password update is currently accepted only in an SDK password-recovery session with a current user. There is no signed-in “change password” flow that first reauthenticates with the current password, and no general step-up-authentication control for sensitive actions.
- Reset-request success text is generic. Password-update input is confirmed, validated, obscured, and cleared after success. Invalid/expired recovery state has a safe unavailable page and a return-to-login path.
- Recovery requires `SUPABASE_AUTH_REDIRECT_URI`; it is passed to `resetPasswordForEmail` after URI-shape validation. No URL scheme, Android callback intent filter, iOS URL type, or universal-link association is configured in the repository. The same redirect also needs Supabase dashboard allowlisting. Therefore end-to-end callback delivery is configuration-dependent and has not been device-verified.
- Password validation in Flutter is usability feedback; Supabase Auth provider policy remains the enforcement boundary. Raw SDK errors are not presented to users.

## User-owned data inventory and access boundaries

The SQL names below describe repository migration **sources**. RLS/deployed grants and bucket configuration in the live project were not queried. All user-owned SQL categories have explicit owner columns tied to `auth.users(id)` and source policies using `auth.uid()`; most top-level owner FKs use `ON DELETE CASCADE`.

| Data category | Storage and owner | Source access / relationships | Delete and export observations |
|---|---|---|---|
| Auth identity | Supabase `auth.users`; provider-managed email/identity and `user_metadata.full_name`. The app reads the current user's email/name through the SDK. | Auth service boundary; not an app-readable general SQL table. Client never receives a service-role credential. | No client account deletion. Export could include user email/name only after identity verification; never include password hashes, access/refresh tokens, or internal auth secrets. |
| Personal profile | `public.profiles`, keyed by `user_id → auth.users.id`. Name, optional birth date/gender/height, unit choice, timestamps. | RLS owner policy (`auth.uid() = user_id`); app repository derives owner and filters read/write; updated-at trigger and optimistic update. | No dedicated profile-delete interface. Candidate for user export. Auth-user deletion cascades the row if deployed as written. |
| Fitness profile and targets | `public.fitness_profiles`, `public.fitness_targets`, keyed by user ID. Weight, activity/experience/goal and manually entered targets. | Owner RLS; client models validate and repositories enforce current owner; timestamps and optimistic writes. | No dedicated complete deletion workflow. Exportable as personal health/fitness data. Auth-user deletion cascades. |
| Custom exercises | `public.custom_exercises`; `user_id` owner; UUID records. Built-in exercise catalog is bundled offline and not user-owned. | RLS owner policy for custom rows. Workout references are polymorphic; custom-reference validation/owner checks are in repository/RPC logic rather than a single FK to the bundled/custom catalog union. | Custom exercise deletion exists, but historical workout snapshots/references require care. Export owned custom definitions and any user-authored notes. Auth-user FK cascades. |
| Workout templates and history | `workout_templates`, `workout_template_exercises`, `workout_sessions`, `workout_session_exercises`, `workout_sets`; each carries an owner ID. | RLS owner policies; composite owner/parent FKs cascade child rows; active-session write policies constrain edits; RPC functions use `auth.uid()`, pinned search paths, and source is not `SECURITY DEFINER`. | Templates and set/record management vary by status. `workout_sessions.source_template_id` references a template with `ON DELETE RESTRICT`; deletion must explicitly remove/detach sessions before template deletion. Export template definitions and full session/set history. Auth-user cascade ordering must be verified. |
| Cardio records | `public.cardio_activities`, keyed by `owner_user_id`. | RLS owner policy; source analytics function is `SECURITY INVOKER` and filters by `auth.uid()`. | Per-record edit/delete exists. Export all user-recorded activity fields. Auth-user FK cascades. |
| Daily steps and goals | `public.daily_step_records` and `public.daily_step_goals`. | Separate owner RLS policies; repository uses owner-scoped reads/writes and date/ID constraints. | Record-level delete exists; goal lifecycle has limited deletion support. Export records and explicit goal. Auth-user FK cascades. |
| Food catalog and custom foods | Bundled built-in food catalog is offline. SQL `public.food_items` supports built-in rows (`owner_user_id` null) and custom rows (`owner_user_id` set). | RLS permits authenticated reads of built-in or current-owner rows; mutations require custom, current-owner rows. | Custom food CRUD exists. Built-ins are not user data. Custom food data is exportable. Auth-user FK cascades custom rows. |
| Meal history | `public.meal_entries`, owned by `owner_user_id`; stores food name and nutrient snapshots plus a food ID string. | RLS owner policy; no FK to `food_items` intentionally, so source-food deletion/edit does not rewrite saved meal snapshots. | Per-entry delete exists. Export snapshots and dates; retain food-name/nutrient fields even if custom food was deleted. Auth-user FK cascades. |
| Nutrition goals | `public.nutrition_daily_goals`, keyed by `user_id`. | Owner RLS and user FK. | Update supported; SQL grants omit DELETE. Exportable as user configuration. Auth-user cascade. Separate from profile `fitness_targets` values. |
| Hydration | `public.hydration_entries`, `public.hydration_daily_goals`, owned by `user_id`. | RLS owner policies; date/amount constraints and updated-at triggers. | Entry records can be deleted; goal delete is not granted in source. Export entries and explicit goal. Auth-user FK cascades. |
| Weight | `public.weight_records`, `public.weight_goals`, owned by `owner_user_id`. | RLS owner policies; record-per-day constraint, canonical kg, optimistic update/delete. | Record management is available; goal deletion is not granted in source. Export records/goals. Legacy Profile weight/target fields are separate profile values and are not automatically synchronized with this feature. |
| Transformation photos | `public.progress_photos` metadata plus objects in private `progress-photos` Storage bucket. Object path is owner-prefixed; database row references a path but Storage has no SQL FK/cascade. | Metadata RLS by owner. Storage select/insert/update/delete policies require authenticated owner folder and UUID filename; bucket source is `public=false`, size/MIME restricted. App creates bounded-lived signed URLs in memory and validates owner. | App has managed upload/edit/delete with compensation/recovery. Auth-user deletion cascades metadata only; objects can remain orphaned. Export must include original photo bytes and metadata or clearly state exclusions. No explicit EXIF/GPS metadata stripping was found; original picker bytes may retain embedded metadata. |
| Appearance/reminder preferences | `shared_preferences` installation-local `fittrack.appearance` and notification preference keys; not Supabase/account data. | Device-local; independent of sign-in/account; UI represents reminder preference only, not permission/delivery. | Not part of a per-account server export. Device reset/uninstall and platform backup behavior depend on OS storage/backup semantics and were not tested. |
| Derived analytics | Home, Progress, BMI, goal progress, and charts aggregate the source records; no separate account-owned analytics table was found. | Reads use source feature repositories. | Export can be reconstructed from source data; no separate persisted analytics rows found. |

### RLS and database-source findings

- Migrations `202612080001_profile_foundation.sql` through `202612090013_progress_photos.sql` enable RLS on the user-owned tables and define owner-specific policies. Profile/fitness, custom exercise, workout, cardio, steps, food/custom food, meal, nutrition-goal, hydration, weight, and progress-photo metadata tables are covered in source.
- SQL constraints, foreign keys, composite owner/parent keys, grants, and `auth.uid()` predicates provide server-side enforcement when deployed. App repository owner checks improve safe behavior but can be bypassed by a modified client; only server-side RLS/constraints protect direct API requests.
- The food read policy intentionally exposes built-in food rows to authenticated app users and limits custom rows to their owner. Photo Storage is separate from Postgres and private by source configuration.
- Workout RPCs inspected use `auth.uid()` ownership logic, pin `search_path`, and are not declared `SECURITY DEFINER`; analytics functions are `SECURITY INVOKER`. Source grants authenticated execution, but the migrations do not explicitly revoke default `EXECUTE` from `PUBLIC`/`anon` on every RPC. Project default privileges may differ; verify deployed grants and harden source with explicit least-privilege revokes before relying on grants alone. No live database privilege query was performed.
- Source migrations specify Auth-user cascades, but those statements are not evidence that the live schema matches them. The workout session/template `ON DELETE RESTRICT` relation is an ordering constraint for a future deletion backend. Several goal tables do not grant DELETE to `authenticated`, and there is no account-wide erase workflow.

## Privacy controls and enforceable limits

### Present in source

- Owner-scoped RLS definitions for user rows and current-user checks in data adapters.
- Private photo bucket and owner-folder Storage policies; expiring signed URLs are only obtained on demand and kept in memory.
- Client-facing auth errors are sanitized; registration/reset feedback avoids exposing whether an email exists. No explicit feature-code logging of passwords, tokens, photo bytes, or signed URLs was found.
- Device-local appearance and notification preferences are not user-profile data; notification toggles do not claim OS permission or delivery.

### Missing or not remotely verifiable

- No user-facing personal-data export, complete account deletion, retention schedule, or account-level privacy controls were found.
- Feature-level record deletion is inconsistent; profile/goals and some goal tables have no deletion operation/grant. Local preferences are not part of account export/deletion.
- RLS, Storage bucket privacy, backups/retention, Auth provider options, leaked-password protections, and redirect allowlists are not verified in the live project. Source migrations remain local review artifacts.
- The photo UI accepts original picker bytes and no EXIF/GPS stripping path was found. The app should not promise photo metadata removal until a tested image sanitation step is designed.
- Supabase/Auth-managed transport, storage-at-rest, and backup guarantees depend on project/provider configuration; this code audit does not certify them. No app-level field encryption or biometric/app-lock layer was found.

## Account deletion feasibility and requirements

Complete Auth-user deletion is not a normal client operation. Calling an admin deletion API requires a service-role credential and must stay in a trusted server/Edge Function, never the Flutter app or its compile-time defines. Auth-user FK cascades may remove relational owner rows when deployed, but they do not remove Supabase Storage objects. A trusted process must enumerate/capture photo object paths and delete those objects before database metadata cascades erase the paths. Cleanup must be idempotent and retryable across partial failures.

Before relying on cascades, the deletion implementation must explicitly handle `workout_sessions.source_template_id → workout_templates` (`ON DELETE RESTRICT`): delete or detach referencing sessions before deleting the template. It must account for child ordering and verify the full cascade against a disposable database or automated PostgreSQL integration environment. It should require recent reauthentication/explicit confirmation, invalidate or disable the session promptly, expose only a safe job status, and preserve no unnecessary deletion-request PII. If storage cleanup fails, keep enough server-side job state/path data to retry safely; do not report completion or lose the only object references. Auth deletion should be the final stage after data cleanup is confirmed. No deletion or destructive operation was performed.

## Dependency-ordered implementation plan for Prompts 02–06

### Prompt 02 — Account Security & Session Management

1. Introduce an app-owned session snapshot or identity generation containing at least authenticated user ID and status; notify on every identity change even when status remains authenticated.
2. Make account-owned shells/pages clear and reload on identity/session-generation changes; audit requests that finish after owner changes and prevent stale data from being saved under a new owner.
3. Verify sign-out clears SDK session and app state, expiration/revocation reaches a safe login/unavailable state, and retry behavior does not restore a stale identity. Keep SDK refresh as the token source of truth.
4. Add focused deterministic tests for same-status identity replacement, stale requests, all retained pages, sign-out failure/success, and session restore races. Keep migration changes out unless a server enforcement need is demonstrated.

### Prompt 03 — Password Management & Recovery

1. Define and document a supported Android/iOS/web callback URI scheme/link, wire platform link registration, and require the matching Supabase redirect allowlist as an external deployment prerequisite. Do not assume a URI or expose tokens in route/log output.
2. Implement signed-in password change with an explicit reauthentication step (or documented Supabase-supported reauth method), current/new password validation, confirmation, safe rate-limit/network/expired feedback, and session invalidation on failure as appropriate.
3. Preserve generic reset-request messaging; test malformed, expired, reused, and valid recovery sessions with fakes. Device callback verification is a later authorized platform check; no dashboard changes are implied by source code.

### Prompt 04 — Personal Data Management & Account Deletion

1. Define the export contract and data inventory from this report; include owned rows, immutable meal snapshots, account profile metadata, and original progress-photo objects with a manifest. Exclude secrets/tokens and built-in catalogs. Verify bounded export behavior and consistency under RLS.
2. Design a trusted Edge Function/backend deletion job. Keep service-role credentials server-side; authenticate/re-authenticate the request; make cleanup idempotent; enumerate and remove private photo objects; handle the workout template restriction and all cascade dependencies; delete the Auth user only after cleanup.
3. Add a source-only migration only if a durable deletion-job/tombstone or audit state is necessary, with strict RLS/privilege grants and no service-role exposure. Test failure/retry stages in an isolated backend/database environment. Never execute against the user's live project in these implementation prompts.

### Prompt 05 — Privacy Controls & Data Protection

1. Add clear privacy/data-management UI only after export/deletion contracts exist; distinguish preferences from enforceable protections and remote provider settings.
2. Decide and test photo EXIF/GPS stripping before upload, including orientation correctness and file-size limits; do not claim stripped metadata until transformed bytes are verified.
3. Document what is stored, local versus account data, export/deletion scope, retention limitations, and backup/provider limitations. Align app copy and settings; do not add biometric or permission gates without an explicit product requirement.

### Prompt 06 — Final QA, Security Audit & Documentation Sign-Off

Re-audit the resulting code and every changed source migration; confirm no service key/PII leaks, verify identity-switch behavior across all account-owned surfaces, check effective RLS/grants in isolated test/deployment evidence, test deletion/export failure recovery, callback/password flows, private photo cleanup, and theme/navigation regressions. Run focused/full tests, analyzer, formatter, and diff checks. Live project changes/device checks remain separately authorized release steps.

## Verification and limitations

- This was a documentation/source audit only. No tests or analyzer were run because no executable code changed.
- `git diff --check` — final result recorded after documentation edits.
- No live Supabase call, dashboard review, migration execution/deployment, credentials, test account, real email, deletion, export, platform build, or physical-device test occurred.
- No deployed schema or actual `anon`/`authenticated` grants were remotely inspected. All database/security statements in this report are source review findings and require live deployment verification before release.

Prompt 01 is complete. Prompt 02 has not started.
