# Phase 15 Prompt 04 — Data Synchronization, Consistency & Resilience

**Date:** 2026-12-11  
**Result:** Complete at source and automated-test level. No live backend verification is claimed.

## Executive summary

Audited synchronization and consistency paths across the persisted feature set, account identity handling, pagination, optimistic writes, dashboard aggregation, and navigation/lifecycle refresh. Existing repository, gateway, and identity-generation architecture was retained.

The confirmed stale-data gap was in the persistent five-tab `IndexedStack`: tab reactivation refreshed Home and Progress through existing logic, but Workouts, Nutrition, and Profile did not consistently refresh; there was also no common app-resume signal. Added a small refresh-version signal to the existing shell for reactivated destinations and the currently selected destination after app resume. Pages reuse their existing loaders and request guards.

Two confirmed failed-refresh behaviors were corrected. Profile and food-library refreshes now keep same-owner last-good results visible and show a refresh error instead of discarding valid information. Workouts custom-exercise refreshes now reject stale responses, preserve same-owner data for transient failures, and clear account-owned data on an identity/authorization boundary.

## Synchronization contract

| Capability | Current behavior |
| --- | --- |
| User data reads and writes | Online-first, through feature repositories and Supabase gateways, scoped to the authenticated owner. A working backend connection is required for user-data persistence. |
| Built-in exercise and food catalogs | Bundled locally and readable offline. Custom exercises and foods are server-persisted. |
| Appearance and reminder preferences | Installation-local; not synchronized to an account. |
| In-memory state | Pages retain state while mounted in the shell; select pages preserve last-good values on failed refresh. This is not a durable offline cache and is cleared/reset at account boundaries. |
| Manual refresh | Available through existing feature refresh affordances/loaders where implemented. |
| Route-return refresh | Implemented by relevant parent routes/pages after child editing/detail flows; exact behavior remains feature-specific. |
| Destination reactivation | The selected tab's refresh version advances when switching to it. Each opted-in page calls its existing refresh/load path. |
| App resume | On return from paused/hidden state, the selected tab receives one refresh-version increment. No background network work is scheduled. |
| Conflict detection | Existing conditional `updated_at`/version checks are retained on supported mutable records. Conflict errors remain distinguishable and relevant editors provide reload/recovery paths. This is not universal across immutable or append-only records. |
| Partial history/aggregates | Existing bounded pagination and partial/unavailable contracts are retained; sources that signal incomplete reads are not represented as complete totals. |
| Offline viewing of user data | Only information still held in mounted in-memory UI state may remain visible temporarily. There is no durable guarantee or offline database. |
| Offline mutation queue | Not implemented. |
| Background synchronization / automatic retry | Not implemented. Retry remains explicit and feature-specific. |

The lifecycle signal refreshes the selected tab page, not every pushed detail/history route in the navigation stack. Those routes continue to use their local refresh and route-return behaviors where provided.

## Audit findings and coverage

### Identity, writes, and retry safety

Repositories/gateways use the authenticated user identity rather than a hardcoded owner. Gateway-side owner checks and account-generation/request guards prevent late results from one identity being accepted after a switch. Successful writes generally refresh or update the owning page through its repository result and route-return contract. Existing unique constraints and atomic RPCs protect selected daily records and multi-row operations; duplicate-submit guards are present in applicable forms.

Conditional writes are used where the data model supports meaningful concurrent editing, including profile/goal and selected record/template/photo mutations. Conflict failures are not collapsed into generic network errors. The existing screens retain entered edits or offer current-data reload/retry as appropriate. The audit did not add version checks to append-only/catalog behavior where that would change its semantics.

Account export is a best-effort multi-category snapshot with explicit per-category status, not a database-wide transactionally consistent snapshot. Account deletion is staged and retryable through the trusted backend operation source. Progress-photo object and metadata changes use the existing compensating/recovery lifecycle. No automatic retry was added to potentially non-idempotent writes.

The source-level feature inventory follows. “Conditional” means that stale-write rejection exists for the relevant mutable path; it does not imply every operation in that feature has a version column.

| Feature | Persistence, consistency, and recovery contract reviewed |
| --- | --- |
| Profile and fitness targets | Authenticated owner repositories; profile/fitness edits compare stored versions where supported. Onboarding writes personal and fitness records through separate repository operations and keeps entered values available for retry after partial failure. Profile reload-after-conflict and same-owner failed-refresh behavior are tested. |
| Exercise library | Built-in catalog is bundled/offline. Custom records are owner-scoped Supabase data. Workouts tab reactivation reloads custom data; request generations reject stale results. Search/category state remains in the mounted page. |
| Workout templates and sessions | Template replacement uses the existing atomic database RPC, with owner and exercise reference checks in the transaction. Session lifecycle uses repository/RPC boundaries and server uniqueness/ownership constraints; history is read-only and bounded. Existing conflict/duplicate-submit tests remain in place. |
| Cardio | Owner-scoped timestamped records, conditional edits/deletes, and bounded deterministic history cursors with date/type filters. Progress reads disclose unavailable/partial source results. |
| Daily steps and goals | Date-only per-owner records use uniqueness and conditional version checks for edits; missing dates remain distinct from saved zero. History is bounded and goal state is explicitly optional. |
| Food library and meals | Built-in foods are bundled/offline; custom foods and meal snapshots persist online. Meals preserve nutrient snapshots; existing write/delete version checks and duplicate-submit behavior are retained. Food browser reactivation refreshes while preserving last-good rows on transient failure. |
| Hydration | Owner-scoped date/time records and optional goal; mutable-record edits use expected-version checks. History and period aggregation are bounded, with missing records distinct from zero consumption. |
| Weight | Owner-scoped date-only records and optional goal; daily uniqueness and stale-version checks protect concurrent edits. History uses bounded reads; BMI/analytics do not fabricate missing measurements. |
| Progress photos | Private Storage plus owner-scoped metadata. Upload/delete compensation and recoverable partial-delete state are retained; metadata edits/deletes use optimistic checks. Account-generation guards prevent late results crossing users, and signed-URL cache is account-scoped. |
| Export and account deletion | Export gathers categories separately and emits empty/unavailable/exported status, so a partial export is disclosed. Deletion runs through staged trusted-server cleanup with retry-safe progress; it is not a client-side multi-table transaction. |
| Home dashboard | Parallel repository aggregation reports available, empty, unavailable, and partial sections separately. Weekly history is cursor-paged with a bounded safety cap and deduplication; Home refreshes on its existing lifecycle/selection contract. |
| Progress and unified history | Feature repositories use bounded range queries/pages; request generations reject late responses. Source-specific gaps or failures remain unavailable/partial, and unified results are deterministically merged/deduplicated rather than implying a complete set when a source is incomplete. |

Database uniqueness and RLS behavior above describe the migration source and client contracts. They do not establish that those migrations are deployed or policies are effective in a live project.

### Pagination and partial results

Feature histories use their existing deterministic date/timestamp plus stable-ID ordering and cursor validation, with configured page-size/page-count bounds. Home weekly and Progress aggregations retain their safety limits and partial/unavailable distinctions. Unified activity sources are merged with stable ordering and deduplication. When a later page/source fails, already-known rows or aggregate sections remain available with incomplete status where the contract supports it; retry is a user action. Existing bounds differ by feature because their datasets and aggregation contracts differ; this prompt did not raise those bounds.

### Lifecycle and refresh corrections

- `AppShell` observes app lifecycle and maintains one refresh counter per existing destination. It increments a destination's counter on reactivation and increments only the active destination after return from background. Observer registration is removed on disposal.
- Workouts receives reactivation/resume refresh while retaining library filters. In-flight custom-exercise reads are generation-guarded; stale completions cannot replace newer/account-switched state. Transient same-owner failures retain loaded custom rows with the error state; unauthenticated/permission/ownership failures clear private rows.
- Workout Templates refresh when shown again through the Workouts destination and retain their existing loading/error behavior.
- Nutrition, daily nutrition dashboard, and daily meals receive the shell signal and use their existing loader/future generation handling. Food-library reactivation retains loaded results during refresh and keeps them on a failed lifecycle refresh, with explicit “showing previously loaded list” messaging. A changed search/filter still loads data for the changed query rather than presenting old-query rows as current.
- Profile refreshes only when not editing/saving or awaiting conflict recovery. Same-owner refreshes preserve last-good content on failure; account changes do not expose the previous owner's information.
- Home and Progress keep their existing refresh behavior and request-generation/partial-state contracts.

Known duplicate work remains possible where independent destinations aggregate overlapping source repositories (for example Home and Progress weekly analytics). They have separate display lifecycles and no shared in-flight cache; the audit did not add a global cache or deduplication layer. This is a potential efficiency improvement, not a correctness defect established by these tests.

### Network and error behavior

Repositories and gateways map SDK/network/database outcomes to feature failures; user-facing errors are sanitized rather than displaying credentials or raw Supabase exceptions. Connection and server failures require explicit retry. Constraint/permission and optimistic conflicts are treated separately where the repository contract exposes them. A failed read is not a successful empty result. The new profile/food behavior preserves prior same-owner data on transient refresh errors. There is no connectivity monitor, global retry loop, queued offline work, or guaranteed refresh for a route that remains on top of the stack during app resume.

## Files changed

- `lib/app/presentation/app_shell.dart` — destination activation and active-tab resume refresh signal.
- `lib/features/workouts/presentation/workouts_page.dart` — refresh integration, stale-read rejection, and last-good custom exercise handling.
- `lib/features/workouts/presentation/workout_templates_page.dart` — destination refresh integration.
- `lib/features/nutrition/presentation/nutrition_page.dart`, `daily_nutrition_dashboard_page.dart`, `daily_meals_page.dart` — existing loaders respond to shell refresh versions.
- `lib/features/profile/presentation/profile_page.dart` — guarded refresh and same-owner last-good preservation.
- `test/widget_test.dart` — tab reactivation and app-resume lifecycle regression.
- `test/features/workouts/presentation/workouts_page_test.dart` — filter preservation, stale/failed refresh regression.
- `test/features/nutrition/food_library_test.dart` — failed lifecycle refresh keeps prior result regression.
- `test/features/profile/presentation/profile_page_test.dart` — failed same-owner refresh retains profile regression.
- `PROJECT_SPEC.md`, `ARCHITECTURE.md`, `IMPLEMENTATION_STATUS.md`, `DEVELOPMENT_LOG.md` — synchronization contract and implementation status.
- `docs/reports/phase-15-prompt-04.md` — this audit and verification report.

No migration, dependency, or temporary QA utility was added.

## Verification

- `flutter pub get` — passed; dependency resolution completed (the tool noted newer incompatible package versions, and no dependency was intentionally added or upgraded).
- Focused command: `flutter test --concurrency=1 test/widget_test.dart test/features/profile/presentation/profile_page_test.dart test/features/workouts/presentation/workouts_page_test.dart test/features/workouts/presentation/workout_templates_page_test.dart test/features/nutrition/food_library_test.dart test/features/nutrition/nutrition_dashboard_ui_test.dart` — **55 passed**.
- Full command: `flutter test --concurrency=1 --reporter compact` — **690 passed, 1 skipped, 0 failed**. The skip is the existing test requiring local compile-time Supabase configuration.
- `flutter analyze` — passed: **No issues found**.
- `dart format --output=none --set-exit-if-changed lib test` — passed: **301 files, 0 changed**.
- `git diff --check` — passed. Git printed only working-copy LF-to-CRLF advisory warnings.

## Limitations and scope

The audit and tests validate local source contracts and deterministic fakes. No live Supabase project, credentials, accounts, database, Storage bucket, migration, or Edge Function was accessed or changed. Deployed RLS/grants, live network failures, and physical-device lifecycle behavior remain unverified. No durable offline user-data cache, offline write queue, background sync, or Prompt 05 work was introduced. Existing authentication, five-tab navigation destinations, local preferences, and feature functionality were preserved. No commit was created.
