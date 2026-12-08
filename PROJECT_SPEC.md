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

After session restoration, authenticated users with personal and fitness profile records enter the five-destination shell (Home, Workouts, Nutrition, Progress, and Profile). First-time users complete the profile flow before entry; unauthenticated users see Login with access to registration. Workouts includes the offline 54-exercise library and owner-scoped custom exercises, reusable templates, active strength sessions, set logging, and read-only history/details. Progress shows date-ranged workout analytics and exercise performance. Profile displays authenticated account/email metadata and repository-backed personal and fitness details, including manually managed fitness goals and targets. Nutrition remains an informational destination. Workout persistence still requires reviewed migration deployment and live Supabase verification.

Cardio tracking has a separate architecture foundation: stable activity types, validated records/drafts, canonical seconds/kilometers/kcal fields, owner-scoped repository contracts and Supabase adapter, optional dependency injection, and source migration 005. Cardio logging/history screens and cardio analytics are not implemented yet. Migration 005 has not been applied; no live cardio data has been created.
