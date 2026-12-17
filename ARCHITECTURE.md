# Architecture

## Prompt 03/20 — typography and iconography — 2026-12-16

Typography and icon sizing/color roles are centralized in the core theme layer. `FitTrackIcon` is a thin Material Icon wrapper for named visual roles; the existing shell retains its five destinations and glyphs while explicitly using the 24 px navigation role. Selected dashboard/progress/nutrition metric labels use shared tabular Inter styles, including canvas chart labels. No domain, repository, persistence, or navigation structure changed.

## Prompt 04/20 — shared presentation patterns — 2026-12-16

The shared-widget layer now includes distinct feature-surface, metric-tile, timeline-row, progress-indicator, contextual-loading, and action-button patterns. `SectionHeader` supports editorial context and trailing actions; `DestinationEmptyState` supports optional headings/actions while retaining its existing required icon/message API. These components consume the existing core theme tokens and accept display values/content from callers; they do not own feature state, calculations, or repositories. Existing feature pages and navigation were not restructured or migrated.

## Prompt 05/20 — responsive application shell — 2026-12-16

`AppShell` keeps the five page widgets mounted in the same `IndexedStack`; selection and refresh-version behavior are unchanged. A responsive layout uses the labeled bottom `NavigationBar` below 840 logical pixels and an always-labeled 80 px `NavigationRail` at/above that breakpoint. Both share the same destination identities and selection callback. The shell app bar remains brand chrome; page titles remain feature-owned. `SectionHeader` supports responsive leading/action composition, and `DestinationPage` uses the centralized 720 px reading width. Secondary routes continue to use the root Navigator.

## Prompt 02/20 — shared visual identity — 2026-12-16

The core theme layer owns the brand palette, typography, surface and semantic color extensions, gradients, geometry, and light/dark Material 3 themes. Fonts are bundled locally; appearance selection and persistence remain in the existing settings boundary. No feature layer, navigation, startup, or data architecture changed. Token definitions and licensing references are documented in `docs/design/FITTRACK_VISUAL_IDENTITY_AND_DESIGN_SYSTEM.md`.

## Phase 16 Prompt 08 — final acceptance boundary

The app source retains the five-destination `IndexedStack` shell and the completed feature modules remain behind their current domain/repository/presentation boundaries. Final implementation acceptance is conditional at source/test level only: the latest completed full suite is Prompt 05's 701 passed / 1 skipped, while Prompt 08 test/analyzer invocations stalled. Migration/RLS/Storage/function contracts remain source-only. Android build/install and production signing are unverified. Live backend integration remains blocked by the Phase 16 Prompt 04 safety gate. See `docs/reports/phase-16-prompt-08.md`.

## Phase 16 Prompt 07 — Android release boundary

The main Android manifest includes INTERNET for normal-build Supabase/API access. Android namespace/application ID and the deep-link callback remain aligned development values; release signing still selects the debug configuration and must be replaced after the owner chooses the final package/callback identity and signing process. Build/install state is unverified because Flutter CLI stalled, Gradle native services failed, Android SDK API 36 is absent, and ADB could not start. No identifiers or release secrets were changed. See `docs/reports/phase-16-prompt-07.md`.

## Phase 16 Prompt 06 — performance boundaries

No runtime architecture changed. The reviewed design already uses concurrent independent dashboard reads, local-first bundled catalogs, bounded pagination for histories, per-owner in-memory signed-photo URL caching with generation invalidation, and temporary export-file cleanup. Because the Flutter CLI hung before test/analyzer output and no profiling device was available, no runtime or frame/memory performance measurements are claimed and no speculative cache/framework change was introduced. The source-only findings and verification limits are in `docs/reports/phase-16-prompt-06.md`.

## Phase 16 Prompt 05 — Auth identity guards

The app-owned Auth controller rejects a late sign-in result that conflicts with a newer Auth event and checks display-name updates against identity and generation after completion. The Supabase Auth repository also checks its observed identity revision around metadata updates. No navigation structure changed; account identity still remounts account-scoped app state. Results and the source-only verification boundary are in `docs/reports/phase-16-prompt-05.md`.

## Phase 16 Prompt 04 — staging verification boundary

No runtime architecture changed. The configured project cannot be treated as staging until an authoritative environment/billing check confirms its isolation. Supabase CLI and Deno are absent, so no remote migrations, schema checks, Auth/Storage tests, or function deployment occurred. The explicit stop decision and required prerequisites are in `docs/reports/phase-16-prompt-04.md`.

## Phase 16 Prompt 03 — UI/accessibility regression coverage

No runtime architecture or navigation structure changed. Focused widget coverage now checks keyboard/focus behavior, enlarged-text scrolling, semantics for password visibility, and cancellation of the destructive deletion route. The five-destination shell and existing route contracts remain covered by their existing tests. Results and native-device limitations are in `docs/reports/phase-16-prompt-03.md`.

## Phase 16 Prompt 02 — Dashboard data semantics

Home's goal completion uses recorded observations rather than interpreting a successful empty query as measured zero. Nutrition requires at least one saved meal and hydration requires a positive logged total; saved zero-step records remain explicit observations. No repository or navigation boundary changed. Details and regression coverage are recorded in `docs/reports/phase-16-prompt-02.md`.

## Release QA baseline (Phase 16 Prompt 01)

No runtime architecture changed in the release baseline audit. The source-level backend contract remains distinct from deployed state: migration contract tests do not prove live RLS, Auth, Storage, RPC, or Edge Function behavior. The test result, release blockers, and validation boundary are documented in `docs/reports/phase-16-prompt-01.md`.

## Staging deployment boundary (Phase 15 Prompt 05)

`supabase/migrations/` is the source of the versioned database contract and is not applied by Flutter. `supabase/config.toml` does not link a remote project by itself. `delete-account` has gateway JWT validation disabled to allow post-Auth-deletion status reads, while its POST path verifies the bearer token and recent authentication in function code. The `progress-photos` bucket and owner/freeze policies are source-defined by migrations 013/014. Edge Function server variables, including service role, are never client configuration. Auth callback allowlisting and all migration/Storage/function deployment remain manual staging steps. The exact runbook and unresolved dependency-lock issue are documented in `docs/reports/phase-15-prompt-05.md`.

Phase 15 final sign-off retains the same boundary: source and deterministic tests are complete; deployment remains conditional on dependency pin/review and future staging validation. The exact categories and unverified surfaces are in `docs/reports/phase-15-prompt-06.md`.

## Synchronization and resilience contract (Phase 15 Prompt 04)

Account data is online-first through feature repositories and owner-scoped Supabase gateways. UI state is not a durable offline store. Built-in exercise and food catalogs are bundled locally; device appearance and reminder preferences are installation-local. There is no general offline mutation queue, background sync worker, connectivity monitor, or automatic retry scheduler.

`AppShell` keeps the five destinations mounted in an `IndexedStack`. A per-destination refresh version advances on tab reactivation, and the selected destination's version advances when the app returns from a background lifecycle state. Pages opt into that signal and guard refresh results against account or request changes. Pushed feature routes retain their own route-return refresh behavior where implemented; the shell signal refreshes the selected tab's page, not every arbitrary route in the navigation stack.

Repositories preserve typed/sanitized failure states. Several edit paths compare `updated_at` to reject stale writes; conflicts require user-driven reload or retry. History and dashboard reads are bounded and cursor-checked where applicable, with partial/unavailable states retained instead of representing incomplete results as complete. Retry is explicit and feature-specific. A failed refresh should not erase same-owner last-good data where the page presents it; an account identity change clears account-scoped data before showing the new identity. The detailed feature matrix and limitations are in `docs/reports/phase-15-prompt-04.md`.

## Database contract verification

Supabase schema remains defined by the ordered SQL migrations under `supabase/migrations/`; Flutter does not carry generated database types. `test/contracts/supabase_schema_contract_test.dart` pins the source-derived relation/column/type/nullability, key and ownership constraints, RLS/grant/index assumptions, RPC signatures/security, and private Storage contract used by feature gateways. The ordered source chain now contains 18 migration files defining 20 account-data relations plus the service-only deletion-operation relation. Migration 015 explicitly revokes table grants from `PUBLIC` and `anon` on all 20 account-data relations without changing authenticated/service-role grants. Migration 016 is a separate unapplied privilege-hardening candidate; migration 017 adds nullable user-recorded workout duration, a manual-log marker, and logging/deletion RPCs; migration 018 adds the atomic template-batch manual logging RPC. Source tests detect drift but do not prove deployed schema state, and migrations 016–018 have not been applied by this implementation. See `docs/reports/phase-15-prompt-03.md` and the workout logging reports for scope and verification limits.

## Folder structure

```text
lib/
  main.dart                    Startup entry point
  app/                         App startup composition, root, and shell
    presentation/              Persistent application navigation shell
  core/
    constants/                 Shared design tokens
    config/                    Validated local JSON Supabase config and loader
    errors/                    Flutter and Supabase setup errors
    services/                  Supabase initialization boundary
    theme/                     Brand palette and Material 3 themes
  features/
    auth/
      data/                     Supabase Auth repository adapter
      domain/                   Auth repository, session state, and results
      presentation/             Login/sign-up pages, auth gate scope
    home/                       Daily overview UI, aggregate domain contracts and repository
    workouts/domain/            Exercise and workout models/repository contracts
    workouts/data/              Bundled exercise catalog and custom Supabase reader
    workouts/presentation/      Exercise UI and injectable exercise/workout scopes
    nutrition/
      data/                     Bundled Pakistani catalog, combined/custom and meal repositories
      domain/                   Validated food, serving, meal snapshots and repository contracts
      presentation/             Food/meal views, entry forms and repository scope
    progress/presentation/     Separate strength and cardio analytics dashboard
    progress_photos/
      domain/                   Validated private photo records and lifecycle contracts
      data/                     Owner-scoped metadata and private Storage adapters
      presentation/             Gallery picker, upload, paginated history, detail, comparison and photo management
    profile/
      data/                     Supabase profile table gateway/repositories
      domain/                   Validated profile and target models/contracts
      presentation/             Onboarding, profile editor, and repository scope
    settings/
      domain/                   Typed device appearance preference contract
      data/                     Local appearance preference adapter
      presentation/             Appearance/notification controllers, selectors, Settings route
    cardio/
      data/                     Owner-scoped Supabase activity gateway/repository
      domain/                   Validated activity and aggregate analytics contracts
      presentation/             Repository injection scope; UI follows later
    steps/
      data/                     Owner-scoped Supabase gateway and repository
      domain/                   Date-only step records, source and daily goal
    hydration/
      data/                     Owner-scoped Supabase gateway and repositories
      domain/                   Integer-ml entries, drafts, daily goal and contracts
      presentation/             Home-linked daily logging, entry and goal management; repository scope
      presentation/             Daily steps, history, record detail and goal screens
  shared/widgets/              Reusable app-level UI components
config/                         Placeholder and ignored local define files
```

## Settings & preferences architecture (Phase 13 Prompts 01–05)

`AppTheme.light` and `AppTheme.dark` centralize the Material 3 emerald/teal palettes and component defaults. `features/settings` contains the appearance and notification preference domain/repository contracts, local `shared_preferences` adapters, app-scoped controllers, reusable preference panels, and `SettingsPage`. The appearance controller loads before the auth flow is shown; the app displays a startup progress state until the stored mode is restored or a safe system fallback is ready. Notification preferences load independently and never block startup. Signed-out users retain the appearance selector on Login. Authenticated users open the consolidated Settings route from Profile; it embeds the shared appearance and notification preference panels and is not a sixth navigation destination.

## Backend architecture and integration readiness (Phase 15 Prompt 01)

`main()` awaits `config/supabase.local.json` as a Flutter asset and then calls `SupabaseInitializer` once. The JSON loader accepts only the established `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY`, `SITE_URL`, and optional `REDIRECT_URL` fields, coalesces concurrent reads, and fails closed on missing fields, unsupported schema, or invalid values. Startup factory functions build feature-specific repositories over the same authenticated `SupabaseClient`; presentation and domain layers depend on repository contracts, while gateways own PostgREST/RPC/Storage operations and translate service errors into typed failures. `REDIRECT_URL` configures signup/recovery and auth callback handling; `SITE_URL` is retained, validated, and accepted as the configured site-origin callback. Supabase session and PKCE state use the secure auth storage adapter. Local exercise/food catalogs remain usable without Supabase; account records do not have an offline write queue or background synchronizer. The ignored root `.env`, if present, is not read.

Before invoking the Supabase SDK singleton, startup probes the configured secure auth storage adapter. Asset-load, JSON-parse/schema, configuration, browser/native storage, and SDK failures become typed sanitized setup errors; only a safe category/runtime type is retained for diagnostics. The Login and Create Account screens show the startup-provided message instead of collapsing every startup problem into the same generic text. The ignored JSON asset is client-visible and must contain only public configuration; privileged values must never be placed in it.

Migration sources 001–015 define 20 owner-scoped account-data tables and a service-only deletion-operation table, along with RLS, constraints, indexes, update/lifecycle triggers, workout/cardio RPCs, and the private photo bucket. Owner identity is derived from Auth at the data boundary; RLS is the server-side authority and client identity/generation checks prevent accidental cross-account access and stale display. Supabase gateways reject requested owner IDs that differ from their current authenticated user before issuing queries. Database table/column shapes are translated explicitly by feature mappers; generated database types and local Supabase deployment configuration are not present. All migrations and the deletion Edge Function remain source-only until an approved staging deployment. The authorization and grant review is recorded in `docs/reports/phase-15-prompt-03.md`.

## Authentication identity and account isolation (Phase 14 Prompt 02)

`AuthSessionController` owns a credential-free `AuthSession` containing auth status, optional authenticated user ID, and an identity generation. Supabase remains the authority for credentials. Auth events participate in restoration race ordering, while the generation increments only when the user ID changes. The root keys `MaterialApp` by this generation, clearing the five-tab stack and mounted account pages on account replacement or sign-out. Same-user token events do not reset navigation. Sign-out displays a blocking pending overlay until Supabase reports success; a failed operation does not claim that the user is signed out. Local appearance and installation-local notification controllers sit outside the keyed navigator and survive identity resets.

Feature owner checks, RLS, and stale-request guards remain the data authorization and response-safety mechanisms. Home and progress-photo identity streams filter repeated owner IDs. Profile reads and writes check that the authenticated owner is unchanged after each asynchronous gateway operation. Client-side invalidation prevents stale UI responses; Supabase RLS remains the server-side authorization boundary.

Appearance and general device behavior are install-local preferences: an absent/invalid value maps to `ThemeMode.system`, while an explicit `system`/`light`/`dark` selection is stored under one app key. The preference is not associated with a Supabase account, does not change on sign-out/account switch, and is not written to profile records. `shared_preferences` is now declared directly at the resolved compatible version. Controller saves are ordered so rapid selections persist in order; the active mode changes immediately, and failures retain the in-memory selection while exposing sanitized feedback. Missing/invalid stored values do not cause a default write.

Personal settings are account data, not device preferences. Existing `PersonalProfile` and `FitnessProfile` models include personal details, measurement preferences, activity/experience, and fitness goal. Their repositories derive and check ownership against the authenticated user; the Profile page edits those fields, Fitness Goals manages weight/nutrition targets, Nutrition Goals manages daily nutrition goals, and Weight Management manages weight history/goals. `SettingsPage` links to these existing routes and uses the combined Profile editor through a return callback; it creates no parallel forms or personal-value cache. Settings account rows react to sign-out and are disabled without a matching authenticated profile owner. Profile reloads on return and verifies the owner before opening the editor, clearing displayed profile/account data while loading or after failure. Auth email remains read-only in Profile and sign-out remains confirmation-gated there.

Notification choices are installation-local preferences stored independently for workout, nutrition, hydration, steps, and weight reminders. Unset or invalid values default to disabled; unavailable storage is surfaced through sanitized feedback, and a failed change is rolled back. These preferences are available regardless of sign-in and are not account-specific. No notification package, scheduler, push infrastructure, service, or platform permission declarations exist. The UI does not report OS permission status and clearly states that no scheduling or delivery occurs. No account synchronization is warranted for the current scope; if cross-device synchronization is later required, define owner-scoped storage, RLS, switching, and migration behavior first.

## Security and privacy audit architecture (Phase 14 Prompt 01)

The current client uses the Supabase publishable key from compile-time configuration; no service-role key or separate authentication system is used. `SupabaseAuthRepository` adapts SDK session, registration, login, sign-out, metadata, and recovery events to sanitized app-owned results. The session controller subscribes once and protects startup restoration against superseding auth events. Feature repositories generally derive the active user ID at operation time and RLS policies in migration sources use `auth.uid()`; these are complementary controls. Client-side owner checks are not an authorization boundary. The repository contains migration source only; live schema, grants, bucket settings, and deployed RLS have not been queried or certified.

The Prompt 01 audit found that session identity was not represented and Profile repositories did not recheck the owner after awaiting the gateway. Prompt 02 resolves these gaps with an identity generation, root account-state reset, and post-await profile-owner validation; the implementation and regression results are recorded below and in `docs/reports/phase-14-prompt-02.md`.

Prompt 03 adds a Settings password-change route that verifies the current email/password through Supabase Auth, then updates only if the original user identity still matches. The recovery and signed-in update forms share one password policy; credentials remain only in local text controllers and SDK call arguments, and controllers clear them on success/disposal. Supabase Flutter 2.18.3 handles app links and PKCE exchange; GoTrue 2.27.3 reports a distinct `passwordRecovery` event, and only that event with a live session reaches the reset form. Other signed-in callback events remain ordinary authenticated sessions. Malformed/unmatched links are filtered by the configured endpoint and auth parameter shape; SDK errors enter the safe unavailable state without showing the reset form. The registered development callback is `com.example.fittrack://auth-callback`, declared in Android and iOS source configuration and supplied when the compile-time redirect is empty. The project owner must add it to Supabase Authentication → URL Configuration → Redirect URLs. This current example application ID is not a production-domain claim; production builds must register and allowlist the final verified application URI. Email delivery and device-level callback exchange have not been tested. No token/password values are deliberately logged by feature code; startup diagnostics use a sanitized setup error.

Prompt 04 implements account export and source for trusted deletion. The injected `PersonalDataRepository` uses the active Supabase session and RLS owner filters for 20 account-owned table categories. It creates a temporary ZIP with `manifest.json`, separate category JSON files, `README.md`, and safely downloaded private photo files; unavailable categories are explicit and no Storage paths/public URLs or auth secrets are exported. The OS share sheet is used, then the temporary archive is deleted. Device-local preferences and bundled catalogs are omitted.

Deletion is never an administrative client call. Migration 014 defines a service-only operation table and a `SECURITY DEFINER` owner-freeze predicate used by restrictive policies on account tables. The trusted `supabase/functions/delete-account` function derives the user only from a verified JWT, requires recent `auth_time` plus explicit delete intent, removes flat owner-folder objects from the private `progress-photos` bucket, then deletes account rows in a server-defined order with workout sessions before templates (`ON DELETE RESTRICT`), and removes Auth last. The operation status is retryable/idempotent; a completed row keeps only a random operation ID, status/timestamps, and no owner UUID. Service-role credentials are read only from Edge Function environment variables. Migration 014 and the function are source only and need manual deployment/configuration. Live RLS, Storage, deletion, export delivery, and platform share behavior are unverified. Provider backup retention is not controlled here. The complete table and dependency inventory is in `docs/reports/phase-14-prompt-04.md`.

Prompt 05 adds `PrivacyInformationPage` under Settings, linking to existing profile and personal-data controls. Export ZIPs are temporary share-sheet files; cleanup failures remain visible and retryable while the page is mounted. Export-service buffers are wiped after archive encoding or abort, and the page wipes returned archive bytes after use. `SecureSupabaseAuthStorage` implements Supabase's local session and PKCE storage interfaces using platform secure storage, migrates legacy values from SharedPreferences only after secure writes succeed, and can retry initialization after a failed migration. Supabase SDK debug logs are disabled; FitTrack startup errors remain sanitized. The photo sanitizer validates JPEG/PNG/WebP containers, strips metadata, enforces a 16-megapixel decode limit, and runs at the lifecycle and Supabase Storage adapter boundaries. Existing gallery objects are not rewritten. Signed photo URLs remain short-lived and memory-only; identity changes and disposal clear photo view state. Migration 014 source now also restricts authenticated writes to the `progress-photos` bucket while deletion is active, closing the race between Storage cleanup and Auth deletion. Trusted `service_role` cleanup remains able to proceed. No platform-device behavior or deployed Supabase policy was verified. See `docs/reports/phase-14-prompt-06.md`.

Feature directories are added when a feature is implemented. Within a feature, keep presentation, domain, and data code distinct as complexity warrants; do not create empty layers just to satisfy a pattern.

Progress nutrition trends use `MealRepository.listHistory` and the current
`NutritionGoalsRepository` through the existing nutrition scope. The meal
repository exposes its authenticated `currentUserId` so the Progress loader can
discard responses after account changes. `NutritionRangeAnalytics` groups
persisted `MealEntry` nutrient snapshots by date-only calendar day, excludes
future entries, deduplicates IDs, and compares only against current configured
goals. The Progress page validates date range, ownership, stable descending
cursor order and page boundaries while reading at most 100 pages of 100
entries. If a later page fails, loaded history is retained and marked partial;
goal day counts are suppressed for partial history. `NutritionProgressSection`
is a presentation-only renderer for totals, recorded-day averages, daily
calorie/macro charts, goal summaries and meal-type distribution. No navigation
destination or database migration was added.

The existing Progress destination mounts `ProgressPhotoSection` through the
photo repository scope. It links to a bounded newest-first history and provides
upload. `ProgressPhotoHistoryPage` supports inclusive capture-date ranges and
uses an exclusive `(capture_date, id)` cursor, deduplicates page results and opens `ProgressPhotoDetailPage`; edits and deletes
remain in the detail flow. Private signed URLs are held only in a per-owner
memory cache, requested for visible tiles, expired conservatively and refreshed
after image load failures. Owner changes clear metadata and URL state and stale
requests are discarded. `ProgressPhotoUploadPage` delegates metadata and
private object mutations to the lifecycle service. Captured bytes are zeroed
after upload.

## Food catalog foundation

`FoodRepositoryScope` injects the local `BuiltInFoodRepository` by default;
the bundled catalog remains available without Supabase or network access. The
repository supports stable ID lookup, normalized name/local-name/alias search,
deterministic ordering, and bounded pages. Category remains persisted metadata
for custom foods and is selectable when creating/editing a custom food; the
browsing contract filters by source rather than category. Domain values
store nutrients per 100 g and scale them using explicit serving weights.
Catalog entries preserve source and quality notes; entries without sourced
values carry null nutrition. After Supabase initialization, the combined
repository merges the offline catalog with the authenticated user's custom
foods. Custom-food writes derive ownership from the active Supabase session and
use optimistic `updated_at` checks. Nutrition keeps the Food Library and daily
meal sections mounted in the existing tab; offset pages preserve stable search
and source-view state. Meal records store a complete per-entry nutrient snapshot
and source name so history remains stable after foods change or are deleted.
Daily summary aggregation lives in `DailyNutritionSummary`, which reads only
the immutable nutrient snapshots on logged meal entries and groups counts and
calories by meal. Its progress model keeps numeric values unrounded, computes
remaining/percentage, and clamps only the visual value. `NutritionGoals` and
its draft keep independently optional manual targets; the Supabase repository
derives ownership from the current auth user and uses `updated_at` for
optimistic writes. The Nutrition destination uses in-tab Overview, Foods, and
Meals sections and shares a date-only selection between the dashboard and meal
management. The dashboard fetches bounded history pages so daily totals include
all date entries while rejecting stale date results.

The current bundled catalog contains only Banana, Apple with skin, and Mango;
their IDs, nutrition values, servings, aliases, and FAO/INFOODS provenance are
retained. The Food Library has independent All Foods, Fruits, and Custom Foods
source views. Fruits is restricted to bundled fruit rows; Custom Foods includes
all categories from the active owner's custom rows, including custom fruit
category records. Source selection is not represented as a `FoodCategory`.
Custom rows are fetched owner-scoped in deterministic `english_name`, `food_id`
pages (100 rows per request), then cached for 30 seconds per owner and
invalidated after writes. The cache is bounded at 10,000 rows. Because exact
local-name and alias substring matching plus combined alphabetical ordering
are part of the existing repository contract, a cold cache scans those bounded
pages before client-side filtering; this is not server-side search and catalogs
over 10,000 custom rows are reported unavailable. UI paging reads the sorted
combined result in 30-row increments and request generations discard stale
search results. Food detail and meal logging carry the Nutrition selected date.
When editing a meal, the saved food name and nutrient snapshot remain the
source of truth unless a different food is deliberately selected; a quantity
change scales that historical snapshot to the new quantity. A failed original
catalog lookup remains distinct from a confirmed missing row.

`202612090008_food_catalog.sql`, `202612090009_meal_logging.sql`, and
`202612090010_nutrition_daily_goals.sql` define custom food, meal, and goal
tables/RLS as source only. The goal table has one row per auth user, optional
positive bounded targets, an at-least-one-target check, and timestamp trigger.
No migration is applied during implementation; live database behavior requires
reviewed deployment and separate connectivity verification.

## Responsibilities

- **Presentation:** Flutter widgets and interaction state for a feature.
- **Domain:** Feature rules and models, introduced when behavior requires them.
- **Data:** Persistence and service adapters, introduced with approved data sources.
- **Core:** Cross-feature configuration, design tokens, theme, and error foundations.
- **Shared:** Reusable presentation components without feature-specific business rules.

## Workout foundation

Workout domain records and repository contracts live in
`lib/features/workouts/domain/`. `WorkoutRepositoryScope` accepts optional
template, session, and set repository interfaces at app composition. Prompt 2
connects template persistence; Prompt 4 composes the session and set
repositories from the same initialized Supabase client. The Workouts section
launches an empty workout or a template snapshot, offers resume when a session
is already active, and routes to `ActiveWorkoutPage`. Session and set writes
use owner-scoped RPC operations and repositories; presentation code never
supplies owner IDs. Persisted weights are canonical kilograms.
Exercise references distinguish bundled stable-slug built-ins from UUID
custom exercises owned by the active user. Migration
`202612080004_workout_foundation.sql` follows profile and exercise migrations,
relies on the profile migration's updated-at trigger function, and defines
atomic template creation/child replacement functions using `auth.uid()`. The
same undeployed migration atomically starts sessions from templates, adds and
reorders session exercises, updates the session lifecycle, and saves/deletes
sets. It carries planned sets/repetitions/kg targets into session exercise
rows, enforces one unfinished session per owner, active-only child-write RLS,
and sequential set-number compaction after deletion. Session snapshots remain
independent from later template edits.
template editor uses the same owner-scoped repository for create/edit/delete;
duplication creates a new template through the create operation so IDs and
ownership come from persistence/session context. Template list summaries are
presentation-only and derive exercise names/configuration from repository
records and the exercise repository. Missing custom exercise references stay
visible as unavailable and prevent a destructive re-save. Migration 004 is
source only and has not been applied.
Template listing fetches owner-scoped parent rows and their child rows in one
owner-filtered `IN` query, then groups by template ID locally. This avoids one
child query per template while retaining owner/parent validation. Single-template
detail and post-save refresh remain bounded to one parent and one child query.

## Workout history and session details

`WorkoutHistoryRepository` extends the existing session adapter with bounded,
authenticated-user history reads, batch session-exercise reads, and exact
identity previous-performance lookup. `WorkoutSetBatchRepository` loads sets
for all exercises in a page through one owner-filtered `IN` query. The
Workouts destination pushes `WorkoutHistoryPage` without changing the five-tab
shell. It filters completed or abandoned sessions by date range, refreshes, and
loads older pages using a stable `(started_at, id)` cursor. Unfinished sessions
remain available through the existing resume path and are excluded by the
history query and repository validation.

Historical details are read-only and reuse existing session, ordered exercise,
and set records. Built-in names, categories, and muscles resolve from the
offline catalog; custom names resolve from the owner's current custom catalog.
Deleted custom references are labeled unavailable while their saved plan and
set values remain readable. Migration 004 adds an abandonment timestamp and an
RPC that finds the most recent earlier completed session by exact source,
exercise ID, and custom-owner identity. The screen displays previous date and
set values without inferring improvement. Migration 004 remains source only;
no live migration or Supabase operation was performed.

## Workout analytics and performance summaries

The existing Progress destination uses `WorkoutAnalyticsRepository`, exposed
through the same authenticated `SupabaseWorkoutSessionRepository`; it reuses
`WorkoutSession`, `WorkoutSessionExercise`, `WorkoutSet`, and existing exact
exercise references. Its migration 004
`fittrack_workout_analytics` security-invoker RPC derives `auth.uid()`, filters
completed sessions and the chosen date window, excludes future sessions,
returns joined session/exercise/set JSON rows plus a custom category when
available, and relies on RLS as well as explicit owner predicates. The gateway
and repository
read ordered pages of at most 50 sessions using a stable `(started_at, id)`
cursor and stop at 100 pages. They validate ownership, joined rows and cursor
advancement, deduplicate results, and discard a response after an account
change. If a later page fails or pagination cannot be trusted, known records
remain available with an explicit partial state; a first-page error remains a
typed failure. Existing owner/start, session/order, and parent/set indexes
cover the joins; no new index was needed. Built-in category metadata is
resolved locally from the offline catalog; deleted custom references remain
in saved workout rows and display as unavailable.

`WorkoutAnalyticsCalculator` is pure and deterministic. It applies the selected
date boundaries, ignores abandoned/unfinished sessions, calculates completed
session counts/duration/sets/repetitions/weighted volume, and groups exercise
and category frequency by source + stable ID + custom owner identity. Training
volume uses completed sets with positive kg loads only. Performance summaries
count logged sets/repetitions within completed sessions; best-set records use
completed sets. Epley estimated 1RM is `kg × (1 + reps / 30)` and only uses
positive-weight sets of 1–12 reps. Results are shown as bests in the selected
period, with date and workout attached; the UI does not call them newly
achieved. Bodyweight/zero-load sets do not produce a weight or 1RM estimate.
Duration totals and averages use only sessions with valid persisted completion
timestamps; coverage and distinct active local-calendar workout days are
shown. When the repository reports incomplete pages, the UI labels the data
partial, suppresses derived weekly frequency, and charts only known buckets
instead of representing unobserved intervals as zero.

Progress defaults to 30 local calendar days and offers 7, 30, 90 days, or all
history. Local boundaries are sent as a UTC inclusive start/exclusive end.
All-history reads are requested only when selected; charts use daily buckets
for ranges up to 30 days and weekly buckets otherwise, downsampling longer
series into at most 600 points. Frequency and volume charts position points by
their actual date span. Flutter `CustomPainter` renders frequency,
weighted volume, and 1RM trends with date/unit labels and chart semantics;
category distribution uses labeled Material progress bars. Charts use theme
colors and have data-aware empty states. No chart dependency was added, and the
five-tab shell remains unchanged.

## Cardio tracking and management

Cardio activities are separate from strength `WorkoutSession` records. The
`features/cardio/domain` layer defines stable activity type IDs and validated
activity/draft models. Duration is integer seconds, distance is canonical
kilometers when present, and calories use nullable integer kcal so unavailable
data differs from an explicitly recorded zero. Title and notes are optional
and trimmed. The repository contract owns CRUD plus newest-first, date-bounded
cursor reads; callers cannot supply user IDs. The Supabase repository derives
the owner from the active auth session, filters every query by that owner,
checks returned owner identity, rechecks the session after asynchronous work,
and maps SDK/database errors to sanitized cardio failure kinds.

`CardioRepositoryScope` exposes the optional repository to presentation code.
Startup builds it from the already initialized Supabase client, alongside the
existing repositories. When Supabase startup is unavailable the scope contains
null. Workouts exposes a distinct Cardio action without adding a tab. The
cardio section is a bounded newest-first history browser with explicit
load-more and pull-to-refresh. It supports repository-side activity-type and
UTC date-bound filtering, safe load/pagination errors, and opens a read-only
detail route for any loaded record. The details route supports edit through
the existing form and confirmed delete through the owner-scoped repository.
`CardioActivityFormPage` owns presentation state and validation feedback while
persisting through `CardioActivityRepository`. Local date/time values are
serialized to UTC; duration is entered as integer hours/minutes/seconds and
stored as seconds. Distance stays optional in canonical kilometers, blank
calories remain null (entered zero remains zero), and errors do not expose raw
database messages. Filter dates are interpreted as local calendar days; the
start boundary is local midnight and the exclusive through boundary is the
local midnight after the selected end day, both converted to UTC. The five-tab
shell remains unchanged. Progress adds cardio analytics separately from
strength metrics. `CardioActivityRepository.analytics` obtains a typed summary
through the cardio gateway; a security-invoker SQL aggregate filters by
`auth.uid()` and the selected UTC inclusive-start/exclusive-end window, so the
dashboard does not load full history to calculate totals. A separate bounded
five-row page supplies recent activities. Recorded measurement counts travel
with sums so missing values differ from explicitly saved zeroes and incomplete
totals can be labeled. Migration
`202612080006_cardio_progress_analytics.sql` depends on migration 005 and is
source only; neither migration was applied in this task.

Source migration `202612080005_cardio_activities.sql` follows migration 004.
It creates one owner-scoped activity table, type/value/text checks,
owner/date ordering index, timestamp trigger using
`fittrack_set_updated_at()`, and authenticated owner-only RLS. The stable type
ID allowlist is mirrored in the migration so unsupported identifiers are
rejected at both Dart and database boundaries. The migration has not been run.

## Daily Steps foundation

`features/steps/domain` defines immutable validated daily records, record
drafts, recording-source IDs, bounded per-user goals, and typed repository
results. Stored calendar dates are `DateTime.utc(year, month, day)` carriers
for a date-only value: conversion copies the user's local year/month/day
components and serialization emits `YYYY-MM-DD` without calling `toUtc()` on
local midnight. Parsing accepts only a valid date-only string. A draft rejects
a date later than the device's local calendar day at entry time; existing
stored date labels are never shifted when the device timezone changes. The
database uses `DATE` and permits at most one UTC-day skew in its future boundary
so a valid current date from a UTC+14 device is accepted. Device-local draft
validation is stricter. No timezone identifier is persisted, so a date remains
the calendar label originally recorded while travelling.

`DailyStepsRepository` supports date lookup, inclusive date-window reads with
exclusive pagination cursor and limits, create/update/delete, explicit
date-keyed save, and goal lookup/save. It derives owner identity from the
current session, verifies returned ownership, and rechecks the session after
each asynchronous gateway operation. A date-keyed save inserts if absent; if a
row already exists, callers must pass its current ID to update it. A duplicate
without that explicit identity returns conflict, preventing a count from being
silently overwritten. Goal storage is one row per user and uses a separate
bounded target model rather than duplicating values in fitness profile data.
`SupabaseDailyStepsGateway` performs owner-filtered queries and maps database
errors to sanitized typed failures. `DailyStepsRepositoryScope` is optional and
is composed from the same initialized Supabase client at startup; unavailable
configuration keeps the app bootable with a null scope.

Migration `202612080007_daily_steps.sql` follows source migration 006 and
defines one record per owner/date, a PostgreSQL signed-integer step count
(non-negative, maximum 2,147,483,647), a checked recording source, one goal
per auth user (1–100,000), timestamp triggers, grants, and owner-only RLS.
The `(owner_user_id, record_date DESC, id DESC)` index serves owner-scoped
date retrieval and pagination; the unique owner/date constraint supplies
date uniqueness. Records are limited to UTC calendar date + 1 so that a
valid current date from a UTC+14 device is accepted. `auth.uid()` must match
the owner on every policy operation, and `anon`/`public` table access is
revoked. The migration is source only and has not been deployed.

`DailyStepsPage` is pushed from a Home action, leaving the five tab destinations
untouched. It loads today's record and goal through the injected repository,
distinguishes a missing row from an explicitly recorded zero, and supports
refresh, manual recording, and goal management. `DailyStepsRecordFormPage`
uses the local current date by default, allows past dates only, and calls the
date-keyed repository save. Existing edits carry the loaded row ID and
`updated_at`; the gateway applies both owner/ID and timestamp filters to prevent
overwriting a record changed after the form opened. A conflict or deleted row
keeps the draft available for an explicit reload. `StepGoalFormPage` creates or
updates the optional positive integer goal without suggesting a default.
`StepGoalProgress` is a pure calculation: missing count/goal stays unavailable,
remaining steps bottom at zero, and only the visual indicator clamps to 100%.
`DailyStepsHistoryPage` reuses `DailyStepsRepository.list` with 30-row bounded
pages and the exclusive `beforeDate` cursor. Date ranges are inclusive local
calendar labels, with 7/30/90-day, all-history, and custom-range filters. The
date-only converter preserves the supported PostgreSQL year range (0001–9999)
without Dart's special constructor remapping for years 0001–0099; all-history
queries begin at 0001-01-01. Source
filtering is applied to each fetched page without changing the repository
contract. Filter changes and refresh invalidate earlier requests, load-more
requests cannot overlap, and cursor order is checked before appending. The
detail route displays the saved date/count/source and uses the existing record
form for edits; edit mode requires the row to still exist, preventing a stale
history action from silently creating a replacement. Delete is confirmed and
owner-scoped; a row already removed triggers a history refresh.

`DailyStepsAnalytics` calculates inclusive range totals, count of saved days,
average over recorded days only, highest record/date, and saved-goal achievement
days. Progress uses the same 7/30/90/all-history selector as strength and cardio.
For all-history, it processes 100-row repository pages sequentially and merges
summary values, so the UI does not fetch the full dataset in one unbounded
query or retain every row. Missing goal state is distinct from zero achieved
days, and a missing record is never treated as a zero-step day. No sensor or
health-platform collection is involved. Repositories remain the only
persistence boundary and presentation does not receive owner IDs or Supabase
types.

## Startup flow

`main()` initializes Flutter bindings and installs `AppErrorHandler`, then awaits `config/supabase.local.json` through Flutter's asset bundle before calling `SupabaseInitializer`. The JSON loader permits only the established public client/Auth fields and fails closed on missing fields, malformed JSON, unsupported fields/types, or invalid values. `app/auth_startup.dart` maps a successful initialization to `SupabaseAuthRepository`, profile repositories, custom-exercise and workout-template gateways, and workout session/set repositories, all backed by the same initialized `SupabaseClient`; invalid or missing settings produce unavailable repositories while built-in exercises remain available offline. `FitTrackApp` owns one `AuthSessionController`, subscribes to repository auth changes, and restores the existing SDK session before the gate selects a screen. Repository contracts are injected above `MaterialApp`; UI code does not read Supabase globals or SDK types.

## Theme architecture

`AppColors` owns palette values; `AppTheme` builds both themes and centralizes component defaults. Widgets should use `Theme.of(context)` and shared design tokens rather than define app-wide colors or sizing ad hoc.

## Navigation

`_AuthGate` shows a loading state until session restoration completes. Authenticated state enters `ProfileCompletionGate`, which loads the personal and fitness profile records using the scoped repositories. Existing users with both records enter `AppShell`; users missing either record enter the resumable four-step onboarding flow. Read failures expose retry and sign-out actions. Unauthenticated and unavailable auth states show `LoginPage`, where registration remains accessible. `AppShell` uses Flutter's built-in `NavigationBar` with five destinations in order: Home, Workouts, Nutrition, Progress, and Profile. A local selected index drives an `IndexedStack`, which keeps each destination widget mounted while another tab is selected. Sign-out changes the same centralized state and removes the shell. No third-party router or global navigation state is used.

## Supabase and authentication boundary

`SupabaseConfig` is constructed from the `config/supabase.local.json` asset by `SupabaseEnvironmentLoader`; only `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY`, `SITE_URL`, and optional `REDIRECT_URL` string fields are supported. URL/key/site/redirect values are validated and `toString()` remains redacted. `REDIRECT_URL`, when supplied, feeds signup confirmation, password recovery, and auth callback matching. If it is unset, signup leaves the SDK default intact and recovery/callback matching retain the registered development URI `com.example.fittrack://auth-callback`. Callback recognition checks both the explicit redirect and configured site origin for Auth response parameters. The SDK exchanges PKCE callback codes and emits either `passwordRecovery` or ordinary `signedIn` based on the stored flow state; the app never infers recovery from a generic sign-in or arbitrary deep link. The repository supports recovery requests, recovery-only update, and signed-in password change. The latter reauthenticates with current credentials, verifies the returned identity, then passes the current password to GoTrue's supported `UserAttributes.currentPassword` field and checks ownership around the async update. Reset updates are likewise owner-guarded. The project owner must allowlist the redirect in Supabase Auth settings. Local automated tests cover callback filtering and event routing; email delivery, dashboard configuration, and cold/warm native deep links are not verified. Email-confirmation signup remains unauthenticated when Supabase returns no session.

`LoginPage`, `ForgotPasswordPage`, `PasswordUpdatePage`, `ChangePasswordPage`, and `SignUpPage` own form controllers, validation, loading, and sanitized feedback. Recovery requests use generic success text; changing a password is only shown to authenticated users in Settings. Current/new/confirmation fields are obscured by default, duplicate submissions are blocked, and password values are cleared on completion or disposal. Profile reads email and `full_name` from current Supabase metadata and updates only the display name. Profile sign-out remains confirmation-gated. Account deletion is deliberately not exposed in the client: it needs a trusted Edge Function/backend with server-held privileged credentials.

## Profile data foundation

`features/profile/domain` contains validated personal profile, fitness profile, and fitness target models plus repository contracts and typed results. Height is stored canonically in centimeters, weights in kilograms, and macro targets as whole grams; preferred display units remain explicit. Optional personal and fitness values stay null until supplied. Repositories derive the owner UUID from the current user on the shared Supabase client, filter reads by that UUID, reject model/owner mismatches, and rely on database RLS as the final access boundary. A missing row is a successful nullable read result; network, permission, validation, conflict, and unexpected failures have typed categories. `ProfileRepositoryScope` makes contracts available without exposing Supabase details. `ProfileCompletionGate` selects shell versus first-time onboarding based on presence of both user-owned profile records. Saves use insert for a new row and conditional update against the loaded `updated_at` for an existing row; a conflict is returned when another session has changed the row. Onboarding saves personal details and then fitness details; if the second write fails, it stays on review and retries while retaining form state and the first row's returned timestamp. Profile and Fitness Goals screens also retain returned row versions after partial saves. Conflict recovery offers an explicit reload before replacing edits. The Profile tab loads auth account metadata and both profile records through existing contracts, then offers a cancelable editor for personal and fitness fields. It writes only changed records, syncs changed profile names to existing Auth metadata, keeps email read-only, and provides safe retry messages. Its goals and targets shortcut opens a dedicated, scrollable screen that reuses `FitnessProfileRepository` for goal/unit/current weight and `FitnessTargetsRepository` for current/target weight and manually entered daily nutrition amounts. Current weight is synchronized to both existing model fields when edited; preferred unit remains in fitness profile. Goal edits preserve activity/experience. Writes remain owner-scoped and use the same insert/conditional-update guard. Height and weight are canonical cm/kg; unit changes preserve physical values unless the measurement is edited. Optional values remain null, and no target calculations run here.

`supabase/migrations/202612080001_profile_foundation.sql` defines the three user-owned tables, constraints, timestamp triggers, grants, and owner-only RLS policies. The migration has not been run against a live project. Each table's `user_id` primary key provides the per-user lookup index. Conditional writes depend on the trigger-maintained `updated_at` value returned by reads and writes.

## Exercise library foundation

`features/workouts/domain` defines immutable exercise/category models, a creation draft, validated difficulty/type/source/equipment enums, and typed repository results. The 12 stable category IDs and exactly 54 built-in entries are bundled in `ExerciseCatalog`; these synchronous local reads do not depend on authentication, Supabase startup, or network availability. `LocalExerciseRepository` serves built-ins and optionally reads custom rows through `SupabaseCustomExerciseGateway`. The repository is injected above `MaterialApp` with `ExerciseRepositoryScope`, even when Supabase is unavailable; built-ins remain usable offline. Custom reads and mutations use the active auth UUID, recheck session ownership after asynchronous reads/writes, and validate returned model ownership/category. Updates/deletes filter by both record ID and user ID, while RLS remains authoritative. Custom names are checked per user before writes and a unique case-insensitive owner/name index also prevents concurrent duplicates. The migration source constrains trimmed non-empty fields and steps. Built-in entries are never copied into a user table.

`features/workouts/presentation` renders the exercise library in the existing Workouts tab. It combines the offline built-in catalog with the current user's custom rows, filters both by name, description, muscle, equipment, and category, and shows source labels and counts. Its add form creates and edits through the repository; the detail page exposes edit/delete only when its custom source and owner match the active session. Deletion is confirmed. Returning from create/detail refreshes custom rows while the shell's `IndexedStack` preserves query/category state. The detail page presents existing model fields and numbered instructions; built-ins are retrieved locally without network access. The five-tab shell order remains unchanged.

The Workouts destination retains Library, Log Workout, and Templates as three internal sections. The manual logger writes a completed exercise and its sets with one authenticated RPC, offers the existing cardio flow, and reads existing Home/history repositories for daily and weekly summaries. Actual strength duration is optional and user-entered; blank remains unknown, and downstream summaries include only recorded strength duration and actual cardio duration. Legacy started/completed timestamps remain available as history metadata. The client repository derives ownership from the authenticated session and validates the returned owner. Migrations 017 and 018 define the storage fields and atomic RPCs; source-only presence is not evidence of database deployment.

`supabase/migrations/202612080002_exercise_library.sql` defines only the user-owned `custom_exercises` table, validation constraints, owner/name index, shared timestamp trigger, and `auth.uid() = user_id` RLS. It depends on `fittrack_set_updated_at()` from migration 001. `202612080003_custom_exercise_unique_names.sql` removes the earlier non-unique owner/name index and replaces it with the unique per-user case-insensitive index required for race-safe duplicate prevention. Apply migration sources in order 001, 002, 003. None has been deployed from this task. Migration 003 will fail if duplicate names already exist for a user; review and resolve those rows before applying it. If migration 002 was already applied to a different database, its updated constraints require a forward migration there.

Migration 004 also enforces unique exercise references per template and caps
template-entry notes and target weights at the same finite/non-negative rules
used by the domain models. Exercise IDs for built-ins are checked against the
bundled catalog by the Flutter repository; the SQL schema validates their
stable slug shape but does not maintain a duplicate SQL catalog. Treat catalog
membership parity as part of deployment/release review for future built-in
catalog changes.

For local development, retain the four established public/Auth fields in the Git-ignored `config/supabase.local.json` asset and run Flutter normally. The root `.env` is not required or read. Flutter assets are client-visible: never include a Secret/service-role key, database password, or other privileged setting. RLS is required before accessing user data.

## Hydration data foundation

`features/hydration/domain` defines validated `HydrationEntry`/`HydrationEntryDraft` and `HydrationGoal`/`HydrationGoalDraft` values plus typed entry and goal repository results. Entry and goal quantities are integer millilitres, bounded to 1–5,000 ml per entry and 1–15,000 ml per explicitly supplied daily goal. These upper bounds are database safety constraints, not recommended intake values. Drafts have no owner field.

The Supabase gateway and repositories derive `user_id` from the initialized client's current authenticated user, verify owner-scoped reads/writes, check the session again after asynchronous calls, decode returned ownership, and use `updated_at` for stale updates/deletes. A missing goal is `HydrationSuccess(null)`, distinct from typed failures. Entry history uses bounded date/ID cursor pagination; date totals sum only validated rows. `HydrationPeriodAnalytics` groups persisted rows by date, deduplicates IDs, checks integer aggregate bounds, excludes unrecorded dates from its average, and compares each recorded day with the current explicit goal. Home shows today's persisted total and optional goal without preventing entry logging when only the goal read fails. Progress reuses its existing period selector and preserves workout/cardio/step analytics. History opens the established date-specific logging/editor route, so mutations retain existing ownership and concurrency behavior. Since goals are not snapshotted, historic achievement comparisons reflect the current goal. Phase 8 implementation is complete; migration 011 remains source-only and still needs deployment/live RLS verification. No reminders or sensor integrations are included.

Date-only values reuse `stepsCalendarDate`, `formatStepsDate`, and `parseStepsDate`: local year/month/day components are carried at UTC midnight and serialized as `YYYY-MM-DD` for PostgreSQL `DATE`, without converting the date-only carrier through a timezone. The consumption event timestamp is stored separately as `timestamptz` and normalized to UTC. Migration 011 adds owner/date/history index, timestamp triggers, authenticated grants and `auth.uid() = user_id` RLS; it is source-only and has not been applied.

## Weight management foundation (Phase 9 Prompt 01)

`features/weight/domain` contains immutable validated measurement and goal models, drafts, typed repository contracts/results, and the raw `BmiCalculator`. Weight is canonical kilograms to two decimal places; measurement dates reuse the Daily Steps date-only utilities and reject future values. BMI reuses `PersonalProfile.heightCm` and accepts the latest weight record as input; it does not persist a derived BMI or classify it. `features/weight/data` provides owner-scoped Supabase gateway/repository adapters with authenticated-session derivation, explicit owner filters, safe typed database errors, session rechecks, deterministic date/ID pagination and optimistic versions. `WeightRepositoryScope` exposes contracts without UI-to-Supabase coupling. Startup builds both repositories only after Supabase initialization and passes them through app composition; no tab or UI is added.

Migration `202612090012_weight_management.sql` defines `weight_records` and one-per-user `weight_goals`, `auth.users` foreign keys, numeric constraints, one-measurement-per-day uniqueness, owner history index, timestamp triggers, authenticated grants and `auth.uid()` RLS. The migration has not been executed. Legacy Phase 2 current/target weight columns remain intact with no automatic migration or synchronization; future feature integration must resolve the transition explicitly.

## Weight logging and goal UI (Phase 9 Prompt 02)

Home pushes `WeightManagementPage` from a Weight Management card; the persistent five-tab shell is unchanged. The page reads bounded newest-first record pages and the explicit goal from `WeightRepositories`. Its latest-measurement summary comes from the first history result; absent records/goal remain explicit empty states, while repository failures and an unavailable scope are shown distinctly. Recent rows open `WeightRecordFormPage` for create/edit and require confirmation before optimistic delete. `WeightGoalFormPage` requires a manually entered canonical kg target and goal creation date; it does not recommend values or expose a delete operation. Both forms reuse Prompt 01 drafts and validation, retain entries on failure, and use repository optimistic timestamps.

The Phase 2 Profile/fitness-goal current and target weight values remain separate legacy fields. Existing editors continue to save only those legacy values, and now explain that they are not synchronized with Weight Management history/goals. New measurement/goal screens only use the Phase 9 repositories. No data is copied, cleared, or synchronized. Migration 012 remains source-only.

## BMI presentation (Phase 9 Prompt 03)

`WeightManagementPage` reads the signed-in user's personal profile through the existing `ProfileRepositoryScope` at the same time it loads weight history and the optional goal. It checks the session owner before and after the asynchronous profile read and rejects mismatched profile ownership; UI text is sanitized by typed profile failure category. BMI is derived by the existing `BmiCalculator` from the latest canonical kg measurement and current `PersonalProfile.heightCm`; it is not persisted. The raw value is kept at full precision in domain code and rounded only for display. Recent-record estimates are derived with the currently saved height and labeled accordingly because historical height records are not modeled.

Age eligibility is separate domain logic: it uses the exact date-of-birth calendar date and the current date to determine whether the user is an adult. Missing/future dates remain unknown. The standard adult screening bands are displayed only for confirmed adults; under-18 users see no adult band or marker, and are told that age-specific interpretation is needed. Unknown age shows the numeric BMI without an adult label and offers the existing Profile editor. Missing/invalid measurements and profile read failures remain explicit states. The segmented indicator uses theme colors, clamps its marker to its 15–40 visual range without changing the BMI, and announces clamping through semantics. The BMI value and disclaimer are available to screen readers. Returning from the Profile editor reloads profile and weight data; repository scope changes also trigger a refresh.

## Weight history and Progress integration (Phase 9 Prompt 04)

`WeightHistoryAnalytics` aggregates canonical kg records for a selected range. Its loader issues sequential bounded `listHistory` requests with the existing exclusive date/ID cursor, 30 records per page and a 100-page safety limit; it deduplicates IDs and reports partial results on truncation or subsequent-page failures. The history page owns the filter, cursor, displayed rows, and retry state, while `WeightProgressChart` is a presentation-only custom painter with tap selection, date-scaled x positions, accessible point labels, and no dependency or synthetic interpolation.

`WeightProgressSummaryCard` is reused by the existing Progress destination and Weight History. Progress maps its current 7/30/90/all selector to the weight range and preserves the other activity summaries and five-tab shell. Goal progress uses an explicit saved goal and the selected-period starting weight; missing goals remain distinct from repository failures. The history page retains the existing edit/delete forms and optimistic version handling. Historical BMI uses current profile height and follows the same adult eligibility guard as Prompt 03.

## Weight dashboard integration (Phase 9 Prompt 05)

The Home weight card reads `getLatest()` and `getCurrent()` from the injected owner-scoped weight repositories. It offers shortcuts to the existing measurement form and Weight Management; successful route returns trigger a refresh. `AppShell` increments lightweight refresh versions when Home or Progress becomes active again, letting retained `IndexedStack` pages refresh without polling. Progress also reloads after goal and history routes return.

The weight bundle exposes the authenticated user ID from the same Supabase client used by its adapters. Home, Weight Management, Weight History, and Progress clear data when the owner changes, reject stale asynchronous responses, and verify returned record/goal ownership before display. Auth/session ownership stays with the existing app controller and Supabase repositories.

Profile links to Weight Management and keeps Phase 2 current/target weight fields explicitly labeled as legacy, separate values. No mirroring, backfill, duplicate height field, or migration change is made. A future reviewed transition must decide whether to retire the legacy weight fields or keep them as independent Profile preferences; until then, both stores remain separate.

## Phase 9 final audit and status

Phase 9's model, repositories, UI, navigation, and migration source were reviewed together. Repository adapters derive the owner from the initialized Supabase auth client, add explicit owner predicates, decode/check returned ownership, recheck session identity after asynchronous operations, and use `updated_at` for stale writes. The migration grants authenticated row operations as needed and enforces owner-only RLS in source. Automated fakes and unit/widget tests cover these contracts; no PostgreSQL or RLS runtime test occurred.

`WeightRecord`/`WeightGoal` values use canonical kg and two decimal places, while BMI stays derived from the current Profile height. Adult BMI categories require a known DOB confirming age 18+. The date-only model's future-date rule is validated by Dart/UI; strict database enforcement would require a user timezone contract that this application does not currently store. No timezone-dependent SQL rule was added. The history loader remains bounded to 3,000 rows and labels partial analytics. Phase 9 is complete; migration deployment, live RLS verification, physical-device verification, and a reviewed legacy Profile weight-field transition remain deferred.

## Transformation Gallery foundation (Phase 10 Prompt 01)

`features/progress_photos/domain` defines immutable `ProgressPhoto`, owner-free `ProgressPhotoDraft`, metadata-only `ProgressPhotoUpdate`, bounded date/cursor filters and immutable pages. Capture dates reuse the existing date-only calendar utilities; image types are restricted to JPEG/PNG/WebP with signature and extension checks, a 10 MiB byte cap, paired positive dimensions, and bounded notes. The metadata contract stores only the private owner-prefixed object path, never a signed/public URL.

The metadata and object repositories are separate. Supabase adapters use the existing initialized client, derive the active user from its auth session, scope metadata queries by owner, validate returned ownership, reject stale async session responses and use optimistic `updated_at` values for edits/deletes. Object operations enforce session identity and exact owner-prefixed paths. Signed read URLs are returned only in memory and have a 60–3,600 second expiration bound. `ProgressPhotoLifecycleService` uploads object content after metadata creation and compensates on failures; it does not delete metadata unless storage deletion succeeded. Partial cleanup failure remains explicit for retry/recovery. Repositories are injected through `ProgressPhotoRepositoryScope`; no screen, camera, picker, tab, or second Supabase client was added.

Migration `202612090013_progress_photos.sql` adds the auth-owned metadata table and constraints/index/updated-at trigger, RLS and authenticated grants, plus an idempotently provisioned private `progress-photos` bucket with 10 MiB and MIME restrictions. Metadata and Storage policies permit the canonical `jpg`, `png`, and `webp` owner/UUID paths; `.jpeg` picker files are stored as `.jpg`. The migration is source-only and has not been executed. `ProgressPhotoComparisonPage` consumes the existing metadata repository and owner-scoped signed-URL cache. It presents an oldest-to-newest bounded timeline, validates selected pairs through owner-scoped reads, and clears account-bound state on session changes. Original image pixels are displayed with `BoxFit.contain` in equal-ratio panels, side by side on wider layouts and stacked on narrow layouts; capture dates and elapsed calendar days are shown without image editing or generated transformation claims. The comparison is reachable from the Progress photo card and photo history, preserving the five-tab shell and history filters. Detail-route edits/deletes clear the signed-URL cache, advance image state, and refresh history/comparison data. No live Supabase operation has been performed.

## Home dashboard aggregation foundation (Phase 11 Prompt 01)

`features/home/domain/home_dashboard.dart` defines daily and weekly immutable dashboard contracts. Each feature section carries an available value (which may be zero or explicitly nullable) or an unavailable reason; partial sections preserve independent results. Empty activity is reported only when the activity sources loaded and confirm no activity, so missing goals do not fabricate activity or turn a valid empty day into a load failure. Weekly day contracts retain nullable per-day values and expose only meaningful aggregates.

`HomeDashboardRepository` composes existing authenticated repositories and their aggregates. It accepts the current session ID only as a stale-response identity guard; repository reads still enforce the owner scope. Daily reads use local calendar components, local day bounds for timestamp records, and date-only contracts for meals and steps. Future daily/weekly selections are rejected. Reads are bounded (workout history 100, meal entries 200); reaching a cap marks data partial. Unauthenticated calls return explicit unavailable sections without issuing reads. Auth-state events invalidate in-flight results. Startup injects one service built from the already-initialized Supabase client; no second client or auth manager is added. `HomeDashboardRepositoryScope` and `HomePage.dashboardRepository` inject the aggregate service. Home loads one daily summary for the local calendar date and renders overview metrics plus readable Workouts, Nutrition, Hydration, Steps, and Weight sections. Each section retains its own unavailable/empty state so partial failures do not hide available data. Refresh and the shell's Home activation version reload the current day; logging/management actions return through existing routes. The page invalidates in-flight requests and clears displayed data when the authenticated owner changes. Responsive wrapping, scrollable content, semantic metric labels, and theme colors support narrow layouts and both appearances; the five destinations are unchanged.

Prompt 04 extends that same repository with a current-week bounded aggregator, not a second data layer. It applies Monday-first local week bounds through today, translates timestamp bounds back to local midnights, and uses date-only bounds for date repositories. Existing cursor contracts are followed sequentially for workout, cardio, meal, hydration, step, and weight history, deduplicating IDs and validating descending order/cursor progress. Each source is capped at five 100-row pages; partial data is retained and labeled when a page fails or the safety cap is reached. Goal reads are shared while daily and weekly loads are concurrent. Summary values distinguish unavailable sources, absent records, and recorded zeroes; hydration/step goal counts include only days with saved measurements and explicit configured goals. Home loads weekly data independently from daily data and refreshes both on pull/retry, destination reactivation, and return from feature routes. A page-level generation guard plus repository owner/request checks prevent stale weekly responses after refreshes or account changes. Compact charts render only persisted values, with semantic text for missing/unavailable days; weight points remain discrete and are not interpolated.

Prompt 05 audited the complete Home integration without changing layer boundaries: startup still composes the dashboard from the initialized shared Supabase client and existing feature repositories; account identity is used only to discard stale results while each feature repository enforces ownership. Home daily and weekly requests remain independently refreshable and account-scoped. Final regression and static checks are recorded in `docs/reports/phase-11-prompt-05.md`.

The Home Daily Goals card consumes goal values already present in `HomeDashboardDailySummary`: NutritionGoals for calorie/macronutrient targets, HydrationGoal for ml, and StepGoal for steps. It deliberately does not fall back to the older duplicated nutrition fields on `FitnessTargets`; nutrition goal entry remains owned by the Nutrition dashboard. NutritionProgress and StepGoalProgress remain the calculation sources, while HydrationGoalProgress centralizes actual/target, remaining/exceeded, percentage, and visual clamping and is reused by Hydration. Completion counts only known positive goals with available actuals; an unrecorded step day is awaiting data, while a successful empty meal or hydration total is an actual zero. Goal-read and activity-read failures remain unavailable rather than becoming unset or zero. The weight target remains on its existing separate management card and is not counted as a daily goal. The Nutrition, Hydration, and Steps buttons route to their existing management experiences; no new form, repository, or navigation destination is added.

The Home screen's outer vertical surface is a single `SingleChildScrollView` with one content `Column`, a state-owned `ScrollController`, and the surrounding pull-to-refresh indicator. The finite Dashboard content is intentionally box-backed to avoid the earlier variable-height `SliverList` extent-estimation behavior; its visual scrollbar remains supplied by the default Material scroll behavior. Temporary scroll metric logging and keyboard markers used during investigation have been removed. Loading, error/retry, partial-data, and populated views use the same Material 3 theme tokens in both brightness modes; no dashboard calculations or data contracts were changed by the UI refinement.

## Progress analytics foundation (Phase 12 Prompt 01)

The Progress destination uses `ProgressAnalyticsRange` as the shared window contract for existing analytics sources. It yields local midnight/exclusive-next-day bounds for timestamp queries, inclusive date-only calendar bounds for Steps and Hydration, and open timestamp history with a supported earliest date for date-only all-history queries. The enum lives in the Progress domain; workout-specific analytics summaries remain in Workouts. Existing workout, cardio, Steps, Hydration, Weight/BMI, and Home weekly calculations remain their respective sources of truth. Progress reactivation refreshes all retained sections; the retained page listens to the existing auth session controller, clears analytics on sign-out, and reloads on sign-in. Steps and Hydration history aggregation validate descending page order and strict cursor advancement, deduplicate by record ID (and date for the one-record-per-day Steps contract), stop at 100 pages, and retain known results with an explicit partial-history message when a later page fails or continuation cannot be trusted. Repositories remain responsible for session ownership and rechecking the active owner; this shared contract does not carry authorization state.

Phase 12 Prompt 04 adds Unified Activity History as a coordinator over the existing owner-scoped history repositories, not a second persistence layer. Each source keeps its native cursor and reads at most five pages of 30 rows; records merge newest-first by local calendar date, with timestamped events ahead of date-only entries on same-date ties and stable category/ID tie breakers. Date-only records do not gain a displayed time. Duplicate IDs are removed within each source while equal IDs from different source categories remain distinct. Missing/unavailable and partial sources are explicit, and known results survive later-page failure. Owner changes discard the whole stale aggregate. Transformation photos contribute metadata only: no object path or signed URL is included in the timeline. Selecting an event navigates to its existing source detail/history screen, preserving the five-tab shell. See `docs/reports/phase-12-prompt-04.md`.

Phase 12 Prompt 05 adds a read-only Goal Completion section over existing NutritionGoals, HydrationGoal, StepGoal, saved per-day source aggregates, and WeightGoal/WeightRecord history. Daily completion uses only dates with persisted rows as its eligible denominator; explicitly saved zero values remain eligible, while absent dates do not become zeroes. Rates and consecutive recorded-day streaks are withheld for partial histories; known completed/eligible counts are presented as lower bounds. Current targets are applied consistently across the selected historical range because the data model stores no target snapshots, and the UI states that limitation. Weight progress is separate and long-term: it uses the first recorded weight on/after `goalCreatedOn` and the latest record, determines direction only from that baseline and the explicit target, and marks an unseen baseline unavailable when bounded history is partial. Goal editing continues through existing Nutrition, Hydration, Steps, and Weight flows. No workout-goal model exists, so none is displayed or inferred. See `docs/reports/phase-12-prompt-05.md`.

Phase 12 Prompt 06 adds a weekly navigator and a date-ranged long-term view inside the same Progress destination. The weekly section reuses a page-local `HomeDashboardRepository` composition over the same feature repositories so Home and Progress requests have independent generation guards while sharing existing aggregation logic. It caches bounded week results per local Monday, clears that cache on account changes and refresh, clamps the current week to today, and compares only matching weekdays. Comparisons require complete source reads and matching recorded-day coverage; a zero prior total has no percentage calculation. Weekly summaries include source-specific counts/totals for completed strength, cardio sessions, workout/cardio durations and available cardio distance, nutrition snapshots, hydration, steps, and weight. `HomeDashboardWeeklyDay` now carries separate strength/cardio duration and cardio distance fields while retaining the existing combined duration field for Home compatibility. Long-term Progress retains the shared 7/30/90/all-history selectors and existing workout, nutrition, hydration, steps, weight/BMI, and goal-completion charts. Cardio long-term charts use actual local-date points from a cursor-validated five-page/100-row bounded read; missing distance remains omitted and later-page failure retains known chart data with a partial label. Account changes invalidate page requests and clear account-specific weekly state. No navigation destination, persistence, or migration was introduced. See `docs/reports/phase-12-prompt-06.md`.

Phase 12 Prompt 07 audited the integrated implementation from source and test coverage. Progress remains destination four in the existing five-tab shell; its workout, cardio, nutrition, hydration, Steps, weight/BMI, private transformation gallery, unified activity history, Goal Completion, and weekly/long-term views consume the established repositories and analytics. Review found no confirmed material defect requiring a production correction. Existing records retain their source semantics: absent values remain missing, persisted zero remains explicit, unconfigured goals differ from source failures, partial pages retain known rows without claiming completeness, date-only records are not shifted into timestamps, and charts do not interpolate absent dates. Existing owner checks, cursor bounds, route callbacks, current-target disclosure, and sign-out/account-change invalidation remain in place. Final verification: focused Phase 12/integration set **412 passed**; full suite **590 passed, 1 skipped**; `flutter analyze` clean; `dart format --output=none --set-exit-if-changed lib test` checked 260 files with 0 changes; `git diff --check` passed. Live Supabase/deployed RLS and physical-device checks remain deferred. No production code, migration, or dependency was added in this sign-off. See `docs/reports/phase-12-prompt-07.md`.
