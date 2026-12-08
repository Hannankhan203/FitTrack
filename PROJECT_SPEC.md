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

After session restoration, authenticated users with personal and fitness profile records enter the five-destination shell (Home, Workouts, Nutrition, Progress, and Profile). First-time users complete an optional-details profile flow before entry; unauthenticated users see Login with access to registration. Workouts presents the completed offline Exercise Library with 12 categories and 54 bundled exercises, searchable and filterable alongside owner-scoped custom exercises when Supabase is available. Users can create, view, edit, and delete their custom exercises; source labels distinguish built-ins and custom records, and built-ins remain immutable. Selecting an exercise opens a scrollable detail page, and returning preserves library filters. The existing Workouts destination also includes owner-scoped reusable templates with create/edit/delete, exercise configuration, and reordering; persistence needs the prepared workout migration and authenticated Supabase. Active workout logging is not yet provided. Nutrition and Progress remain informational empty states. Profile displays authenticated account/email metadata and repository-backed personal and fitness details with an edit/save/cancel flow. Its Goals and targets shortcut opens a screen for user-selected fitness goals and manually entered weight/calorie/macro targets; no calculated recommendations or progress tracking are provided.
