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

Keep feature code organized by feature and separate presentation, domain, and data responsibilities when those layers are needed. Add no unapproved detailed product behavior. Data access must be protected by Supabase Row Level Security policies; the client publishable key is not an authorization substitute.

## Current application shell

After session restoration, authenticated users with personal and fitness profile records enter the five-destination shell (Home, Workouts, Nutrition, Progress, and Profile). First-time users complete the profile flow before entry; unauthenticated users see Login with access to registration. Workouts includes the offline 54-exercise library and owner-scoped custom exercises, reusable templates, active strength sessions, set logging, and read-only history/details. Progress shows date-ranged workout analytics and exercise performance. Profile displays authenticated account/email metadata and repository-backed personal and fitness details, including manually managed fitness goals and targets. Nutrition includes a daily calorie/macronutrient dashboard, individually configured daily nutrition goals, meal breakdown/logging with immutable nutrient snapshots, an offline Pakistani food library, portion scaling, and owner-managed custom foods. Meal history stays based on its saved snapshots if source food changes or is deleted. Nutrition goal migration 010 and nutrition migrations 008–009 remain source only and require reviewed deployment plus live Supabase verification.

Cardio activities are recorded separately from strength workouts through a Workouts entry point. Users can manually create, edit, and delete cardio records with local date/time entry, canonical UTC timestamps, integer-second duration, optional kilometers, manually entered calories, and notes. The cardio history supports bounded cursor pagination, activity-type and inclusive local-date filters, and detail screens with management actions. Progress now includes separate date-ranged cardio summaries, activity-type breakdowns, and a bounded recent list while preserving strength metrics. A security-invoker aggregate through the owner-scoped repository excludes unrecorded measurements and reports missing counts; recent records link to the existing details/history routes. Migrations 005 and 006 remain source only; no live cardio data or migration has been applied.

Daily Steps is complete for Phase 6 and accessible from Home without changing the five-tab shell. Users can view today's saved count separately from an unrecorded day, manually record or edit a count for today or a past date, and set an optional daily goal. Goal progress and remaining steps are deterministic and the visual progress indicator caps at completion while achieved percentage can exceed 100%. The functional history browser provides inclusive date filters, bounded pagination, per-record details, edit, and confirmed delete. The Progress destination includes daily-step totals, recorded days, average per recorded day, highest day/date, and goal-achievement counts for its selected range. Missing dates never count as zero entries. Local calendar labels serialize directly to PostgreSQL `DATE`; supported date-only values from year 0001 are preserved without timezone shifts. Future dates, non-integer/negative counts, and out-of-range goals are rejected. Record writes use authenticated owner scoping and stale-version checks. Migration 007 remains source only; no live database operation or automatic step tracking was performed. Final QA results are documented in `docs/reports/PHASE_6_PROMPT_04_DAILY_STEPS_FINAL_QA.md`.

Hydration Prompt 01 establishes immutable entry and daily-goal models, typed owner-scoped repository contracts/adapters, and migration `202612090011_hydration_tracking.sql`. Amounts are canonical integer millilitres (entry range 1–5,000 ml; manually chosen goal range 1–15,000 ml); no goal is inferred or automatically populated. Local calendar dates use the existing Daily Steps date-only conversion and PostgreSQL `DATE`, separate from UTC consumption timestamps. The repositories are injected from the initialized Supabase client, but no hydration UI or live migration/data operation is included yet.
