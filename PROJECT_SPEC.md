# FitTrack project specification

## Identity and purpose

FitTrack is a personal fitness, workout, and nutrition tracking application. Its purpose is to provide an extensible place for people to track personal wellness activity as approved features are defined.

## Technology

- Flutter 3.47.6 and Dart 3.13.5
- Material 3
- Supabase Flutter SDK for the approved client/authentication foundation

## Design direction

Use emerald as the primary brand color, supported by teal and neutral surfaces. The interface should feel polished, calm, readable, and accessible in both light and dark appearances.

## Current integration foundation

The app accepts a Supabase project URL and publishable key through Dart compile-time defines, validates the values, and initializes the official Flutter client when valid. Email/password registration, login, logout, session restoration, password recovery/update, and editable display-name metadata are implemented through an injected repository boundary. The recovery redirect URI is an optional compile-time setting that must be chosen and allowlisted before recovery requests work. Live authentication and profile database operations have not been verified in this final QA pass. Profile and fitness data models, repository contracts/adapters, an owner-only RLS migration, first-time onboarding, Profile tab editing, and manual fitness goal/target management are implemented. No live profile data or database migrations have been executed. Existing-row writes use a returned `updated_at` value to reject stale edits. Account deletion is deferred to a trusted backend.

## Extensibility

Progress photos accept JPEG files with `.jpg` or `.jpeg` suffixes, PNG, and
WebP images with byte-signature verification and a 10 MiB maximum. They support gallery selection,
capture dates and optional notes, owner-scoped uploads, and a paginated newest-
first private gallery with date-range filters, detail, edit, and delete flows. Private storage and
source-only migration 013 remain unverified against a live project. Users can
select two distinct, same-owner photos in chronological order from a bounded
timeline and compare their original images side by side on wide layouts or
stacked on narrow layouts, with capture dates and elapsed calendar days. The
comparison shares the private signed-URL cache and clears stale selections on
account changes; no image cropping or body manipulation is applied. JPEG input
using `.jpeg` is stored under a canonical `.jpg` object path. Migration 013 is
source-only and has not been verified against a live Supabase project.

Keep feature code organized by feature and separate presentation, domain, and data responsibilities when those layers are needed. Add no unapproved detailed product behavior. Data access must be protected by Supabase Row Level Security policies; the client publishable key is not an authorization substitute.

## Phase 11 — Home dashboard (Prompts 01–05)

The Home dashboard data foundation composes existing owner-scoped workout history, cardio, meals/nutrition goals, hydration, daily steps, weight records/goals, and profile fitness-target repositories through one injected `HomeDashboardRepository`. It defines daily and weekly immutable summaries, selected local-calendar dates, typed available/unavailable/partial sections, and explicit empty-versus-zero semantics. Prompt 02 adds a responsive daily overview and feature summaries to Home, with explicit empty and unavailable states, existing feature shortcuts, refresh behavior, and account-switch protection. The five-tab shell remains unchanged. No activity or targets are inferred, and no data migration is required.

Prompt 03 adds configured calorie, macro, hydration, and step progress with a daily completion count over only configured goals whose actual data is available. Missing goals, missing step records, partial intake, and unavailable sections are kept distinct; the long-term weight target remains separate and is excluded from daily completion. No recommendation, inferred target, exercise calorie adjustment, migration, or new dependency is introduced.

Prompt 04 adds an expandable weekly activity overview to Home. It uses Monday-first local calendar weeks through today and existing owner-scoped history repositories for workouts, cardio, meal snapshots, hydration, steps, and weight. It shows recorded-day totals/averages, explicit-goal achievement only on evaluable recorded days, and weight measurements without interpolation. Missing records remain chart gaps; persisted zero-step rows remain visible. History reads are cursor-paged with deduplication and a bounded five-page safety cap; partial results are labeled. No comparisons against a complete prior week or inferred fitness score are presented.

Prompt 05 completed the integration audit and regression verification for startup wiring, owner-scoped repository reads, stale account responses, refresh behavior, five-tab navigation, partial/empty/unavailable states, accessibility, both themes, and narrow layouts. No production correction was required. Final verification results are in `docs/reports/phase-11-prompt-05.md`.

## Phase 12 — Progress analytics (Prompts 01–07)

Progress remains the central historical analytics destination in the existing five-tab shell. Its shared `ProgressAnalyticsRange` contract provides 7-day, 30-day, 90-day, and all-history bounds for local timestamp and date-only records. Existing workout performance, cardio, steps, hydration, weight/BMI, nutrition, Home weekly aggregation, unified activity history, and Goal Completion calculations are reused. The Progress weekly navigator uses Monday-first local weeks, excludes future dates, compares matching weekdays against the preceding week, and suppresses comparisons when sources are incomplete, recorded-day coverage differs, or the prior total is zero. Long-term charts use persisted chronological points only and do not interpolate missing dates. Owner-scoped repositories validate bounded reads and reject stale account/range results; partial history remains distinguishable from complete data. Historical target settings are not snapshotted, so goal comparisons use current configured targets and are labeled accordingly. No persisted workout goal exists and none is inferred. Phase 12 Prompts 01–06 are implemented and Prompt 07 final QA confirms five-destination integration, data semantics, account safety, responsive themed UI, and automated verification. The full suite passed 590 tests with one compile-time Supabase configuration test skipped; analyzer, repository formatter, and diff checks passed. No live Supabase or physical-device verification was performed. Reports: `docs/reports/phase-12-prompt-01.md` through `docs/reports/phase-12-prompt-07.md`.

## Phase 13 — Settings & Preferences (Prompts 01–05)

The Prompt 01 audit established the ownership/navigation boundaries and Prompt 02 added a typed System/Light/Dark choice backed by `shared_preferences` and an app-scoped controller. Appearance restores before the auth flow is shown, updates the existing Material 3 emerald/teal themes immediately, and remains local to the device across sign-out/account changes. Prompt 03 adds a Settings screen opened from Profile without changing the five-tab shell. The screen reuses the appearance selector and links to the existing combined profile editor, fitness goals/targets, nutrition goals, and Weight Management routes; it creates no parallel settings data or forms. Account-specific rows are disabled after sign-out, and Profile reloads after Settings returns so changed or switched-account data is refreshed. Prompt 04 adds five independently persisted, device-local reminder preferences, all disabled when unset. These are saved choices only: OS permission is not queried and no reminder scheduling or delivery is implemented. Prompt 05 audited the combined navigation, ownership, controller lifecycles, theme behavior, and regression coverage; all checks passed. Phase 13 is complete at source and automated-test level. Device/platform verification, live Supabase verification, and actual notification permissions, scheduling, and delivery remain outside this phase. Reports: `docs/reports/phase-13-prompt-01.md` through `docs/reports/phase-13-prompt-05.md`.

## Current application shell

After session restoration, authenticated users with personal and fitness profile records enter the five-destination shell (Home, Workouts, Nutrition, Progress, and Profile). First-time users complete the profile flow before entry; unauthenticated users see Login with access to registration. Workouts includes the offline 54-exercise library and owner-scoped custom exercises, reusable templates, active strength sessions, set logging, and read-only history/details. Progress shows date-ranged workout analytics and exercise performance. Profile displays authenticated account/email metadata and repository-backed personal and fitness details, including manually managed fitness goals and targets. Nutrition includes a daily calorie/macronutrient dashboard, individually configured daily nutrition goals, meal breakdown/logging with immutable nutrient snapshots, an offline Pakistani food library, portion scaling, and owner-managed custom foods. Meal history stays based on its saved snapshots if source food changes or is deleted. Nutrition goal migration 010 and nutrition migrations 008–009 remain source only and require reviewed deployment plus live Supabase verification.

Cardio activities are recorded separately from strength workouts through a Workouts entry point. Users can manually create, edit, and delete cardio records with local date/time entry, canonical UTC timestamps, integer-second duration, optional kilometers, manually entered calories, and notes. The cardio history supports bounded cursor pagination, activity-type and inclusive local-date filters, and detail screens with management actions. Progress now includes separate date-ranged cardio summaries, activity-type breakdowns, and a bounded recent list while preserving strength metrics. A security-invoker aggregate through the owner-scoped repository excludes unrecorded measurements and reports missing counts; recent records link to the existing details/history routes. Migrations 005 and 006 remain source only; no live cardio data or migration has been applied.

Daily Steps is complete for Phase 6 and accessible from Home without changing the five-tab shell. Users can view today's saved count separately from an unrecorded day, manually record or edit a count for today or a past date, and set an optional daily goal. Goal progress and remaining steps are deterministic and the visual progress indicator caps at completion while achieved percentage can exceed 100%. The functional history browser provides inclusive date filters, bounded pagination, per-record details, edit, and confirmed delete. The Progress destination includes daily-step totals, recorded days, average per recorded day, highest day/date, and goal-achievement counts for its selected range. Missing dates never count as zero entries. Local calendar labels serialize directly to PostgreSQL `DATE`; supported date-only values from year 0001 are preserved without timezone shifts. Future dates, non-integer/negative counts, and out-of-range goals are rejected. Record writes use authenticated owner scoping and stale-version checks. Migration 007 remains source only; no live database operation or automatic step tracking was performed. Final QA results are documented in `docs/reports/PHASE_6_PROMPT_04_DAILY_STEPS_FINAL_QA.md`.

Hydration is implemented across all four Phase 8 prompts: selected-day logging, edit/delete, explicit daily goals, bounded filtered history, daily/period analytics, and Home/Progress integration, all within the existing five-destination shell. Persisted averages exclude dates without saved records. Goal-read failures remain distinct from an unset goal; historical comparisons use the current goal because snapshots are not stored. Migration 011 was source-reviewed and remains source-only; implementation completion does not imply live PostgreSQL/RLS or device verification.

## Phase 9 — Weight management foundation

Phase 9 Prompt 01 adds the architecture and persistence foundation only. The new weight domain uses canonical kilograms at two decimal places, one date-only measurement per authenticated user per date, and explicit optional-at-the-product-level goals represented only when the user creates one. BMI is a raw domain calculation using `PersonalProfile.heightCm` and the latest `WeightRecord`; missing/invalid inputs produce an unavailable result. Classification and medical interpretation are intentionally excluded. Repositories derive owner IDs from the authenticated Supabase session and use optimistic `updated_at` checks for edits/deletes. Migration 012 is source only. Existing `fitness_profiles.current_weight_kg` and `fitness_targets.current_weight_kg` / `target_weight_kg` remain untouched and are not auto-copied or silently synchronized; a later integration step must define a coordinated transition to the new canonical records/goals.

## Phase 9 Prompt 02 — Weight logging and goal management

Weight Management is accessible from Home without adding a navigation destination. It shows the latest value and date, an optional explicitly configured target and relative difference, plus a newest-first recent list fetched in bounded five-record pages. Users can add, edit and confirmed-delete measurements, and create/update an explicit goal. Values stay canonical kg with the Prompt 01 range/precision/date validation; edits and deletes send the loaded optimistic `updated_at`. All writes use the owner-scoped weight repositories and failures stay typed/sanitized. Existing Profile current and target weight columns remain untouched and are labeled as distinct, unsynchronized legacy Profile values. Prompt 03 adds a live BMI estimate from the latest saved weight and `PersonalProfile.heightCm`, plus estimates beside recent weight records using today's saved height. Adult categories are shown only when the saved date of birth confirms age 18 or older; absent dates provide no age assumption and users under 18 see no adult category or indicator. The BMI visualization is clamped for display only and includes a screening disclaimer. Migration 012 remains source-only.

## Phase 9 Prompt 04 — Weight history and progress

Weight history is available from Weight Management and Progress without adding a tab. It uses 7, 30, 90 day and all-history ranges, inclusive date filtering through today, newest-first rows, and sequential owner-scoped keyset reads in pages of 30 (maximum 100 pages). Duplicate record IDs are ignored. If a read fails or the safety cap is reached, loaded rows remain visible and analytics are marked partial with retry or range guidance. The screen supports loading, empty, retry, edit, and confirmed-delete states.

Progress summaries reuse the existing Progress date-range selector and include latest weight, optional explicitly chosen target, selected-period starting/latest change and percentage, minimum, maximum, average, and count. A custom theme-aware chart plots saved kg measurements at their actual date spacing; it does not interpolate between sparse observations or infer recommendations. Users can tap points for details. BMI history estimates use the current saved height and only show adult screening categories for confirmed adults; historical height is not available. Migration 012 remains source-only, and live Supabase/device behavior is unverified. See `docs/reports/phase-9-prompt-04.md`.

## Phase 9 Prompt 05 — Dashboard and cross-feature integration

Home shows the latest saved weight and measurement date, explicit weight target and relative difference, with distinct empty/unavailable states and actions to log or manage weight. It reloads on return from Weight Management and when the Home destination is reselected. The feature uses the authenticated owner-scoped weight repositories; display state is cleared on owner changes, and responses are discarded if the active account changes during a read. Progress also refreshes weight summaries when reselected. Profile links to Weight Management while retaining labels that legacy Profile weights are separate and unsynchronized. BMI continues to use Profile height; migration 012 remains source-only. See `docs/reports/phase-9-prompt-05.md`.

## Phase 9 completion status

Phase 9 is implemented across six prompts: weight architecture and owner-scoped persistence, logging and explicit goals, BMI and adult-only interpretation, range-filtered history and charts, Home/Profile/Progress integration, and final QA. Migration 012 remains source-only. The source-only status, date-only future-date validation limitation, and deferred legacy Profile weight-field transition are documented in `docs/reports/phase-9-prompt-06.md`. Live PostgreSQL/RLS, live Supabase, and physical Android verification remain release checks.

## Phase 10 — Transformation Gallery foundation

Prompt 01 establishes validated progress-photo metadata and drafts, date-only capture dates, bounded chronological repository paging, owner-derived metadata and private object-storage adapters, short-lived signed viewing URLs, and compensating upload/delete handling. Migration 013 prepares the owner-only `progress_photos` table and private `progress-photos` bucket with user-folder storage policies. The existing five-tab shell is unchanged; no gallery, camera, picker, comparison UI, image processing dependency, live bucket, or live database operation is included. Migration 013 remains source-only. See `docs/reports/phase-10-prompt-01.md`.
