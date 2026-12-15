# FitTrack — Manual Workout Logging Implementation Report

**Date:** 2026-12-15  
**Scope:** Workouts redesign, manual exercise logging and activity summaries  
**Status:** Implemented and locally verified; database migration remains unapplied.

## Summary

The existing five-destination application shell is unchanged. Workouts now has three internal sections: **Library**, **Log Workout**, and **Templates**. The logging screen supports manual strength exercise/set entry, reuses the existing cardio feature, and presents daily and weekly activity summaries with recent manual entries. User-facing Start/Resume and active-session timer controls are no longer presented in the Workouts navigation or template list; existing active-session data, repository behavior, history, and details remain available for compatibility with historical records.

Manual strength records are persisted through one authenticated RPC call that inserts the completed workout session, exercise row, and all entered sets in the same PostgreSQL transaction. This atomicity is defined by the new migration source and was **not runtime-tested** against PostgreSQL or applied to Supabase.

## Implementation

### Navigation and presentation

- `WorkoutsPage` routes its three internal selections to the existing exercise library, the new manual logger, and workout templates. It does not add a bottom-navigation destination.
- The logger lets a user select a body-part category and an existing strength/bodyweight exercise, choose the set count, and enter repetitions and weight for each set. Values begin blank; the feature does not invent a workout entry. Input can be entered in kg or lb and is stored in canonical kilograms at the supported database precision.
- The form has duplicate-submit protection, validation, a saving state, confirmation on successful save, and preserves entered values after failure. Recent manual rows can be deleted only after confirmation and are refreshed after successful changes.
- The top of the screen summarizes today's activity, provides daily and weekly charts, and refreshes after manual save/delete or return from the existing cardio flow. Activity inputs are read through existing Home, cardio, and workout-history repository boundaries; no chart data is fabricated.
- The logger adapts its dropdowns and labels to narrow widths. Existing library and template filter/state behavior remains covered by focused tests.

### Duration estimate

The value is explicitly described as an **estimate**, not measured workout time. The deterministic formula is:

```text
estimated seconds = 3 × total repetitions
                  + 60 × (set count − 1)
                  + ceil(total entered kg-reps ÷ 20)
```

The final term is the sum of `repetitions × weight_kg` across sets divided by 20 and rounded upward. For example, two sets of 8 reps at 20 kg and 6 reps at 25 kg yield `3×14 + 60×1 + ceil(310/20) = 118` seconds. This is a product heuristic chosen for deterministic summaries; it is not a personalized recommendation, physiological estimate, or measured duration. The database RPC recomputes the same value from submitted sets and rejects mismatches.

Home and Progress use `estimated_duration_seconds` for newly logged manual records. Legacy completed sessions without this field retain the previous elapsed-time calculation and presentation. History identifies manual entries as manually logged rather than presenting their same-time creation/completion timestamps as a measured duration. Cardio continues as its own activity type and is combined in existing Home summary paths without double-counting.

### Repository and migration

- `WorkoutSessionRepository` exposes manual log and manual-delete operations. The Supabase repository uses the authenticated session owner, verifies exercise ownership and returned record ownership, and maps sanitized typed failures.
- `WorkoutSessionGateway` calls `fittrack_log_manual_strength_exercise` and `fittrack_delete_manual_strength_exercise`.
- New source migration `supabase/migrations/202612150017_manual_workout_logging.sql` adds nullable `estimated_duration_seconds` with a JavaScript-safe positive integer bound for completed records, adjusts the existing session guard to keep the estimate immutable, and defines `SECURITY DEFINER` RPCs with fixed `search_path`, `auth.uid()` ownership checks, exercise-reference validation, estimate recomputation, authenticated-only execute grants, and a manual-record-only delete path.
- PostgreSQL transaction semantics make each function invocation atomic: any insert or validation error aborts the function transaction. The migration depends on the prior workout tables/functions. It is **source-only** and was not applied. Migration 016 is a separate unapplied privilege-hardening candidate, so the ordered migration/deployment plan must be resolved before any remote deployment decision.

### Files changed

**Application and tests**

- `lib/features/home/domain/home_dashboard_repository.dart`
- `lib/features/home/presentation/home_dashboard_content.dart`
- `lib/features/home/presentation/home_dashboard_weekly_section.dart`
- `lib/features/progress/data/progress_activity_history_repository.dart`
- `lib/features/progress/presentation/progress_page.dart`
- `lib/features/workouts/data/supabase_workout_session_repositories.dart`
- `lib/features/workouts/data/workout_session_gateway.dart`
- `lib/features/workouts/domain/workout_analytics.dart`
- `lib/features/workouts/domain/workout_models.dart`
- `lib/features/workouts/domain/workout_repositories.dart`
- `lib/features/workouts/presentation/workout_history_page.dart`
- `lib/features/workouts/presentation/workout_logging_page.dart` *(new)*
- `lib/features/workouts/presentation/workout_templates_page.dart`
- `lib/features/workouts/presentation/workouts_page.dart`
- `test/contracts/supabase_schema_contract_test.dart`
- `test/features/progress/presentation/progress_page_test.dart`
- `test/features/workouts/data/supabase_workout_session_repositories_test.dart`
- `test/features/workouts/domain/workout_analytics_test.dart`
- `test/features/workouts/domain/workout_models_test.dart`
- `test/features/workouts/presentation/active_workout_page_test.dart`
- `test/features/workouts/presentation/workouts_page_test.dart`
- `supabase/migrations/202612150017_manual_workout_logging.sql` *(new, not applied)*

**Documentation**

- `PROJECT_SPEC.md`
- `ARCHITECTURE.md`
- `IMPLEMENTATION_STATUS.md`
- `DEVELOPMENT_LOG.md`
- `docs/reports/FITTRACK_WORKOUTS_MANUAL_LOGGING_IMPLEMENTATION_REPORT.md` *(new)*

The pre-existing untracked `docs/reports/FITTRACK_WORKOUTS_REDESIGN_AUDIT_REPORT.md` was preserved and not edited.

## Regression coverage

Focused tests cover deterministic estimate calculation and serialization, invalid estimate/status combinations, atomic repository submission and deletion, rejection of a foreign-owner custom exercise, estimates in analytics, the three-section navigation, narrow logger layout, cardio history reuse, retained library filters, historical Start/Resume controls not being presented, Home aggregate compatibility, Progress activity descriptions, and migration/RPC source contracts.

## Verification performed

| Check | Result |
|---|---|
| `C:\flutter\bin\flutter.bat --suppress-analytics pub get --offline` | Exit 0, dependencies resolved. No dependency version was changed by this task. Seven newer versions were reported as incompatible with current constraints. |
| Previously failing focused navigation test (`workouts_page_test.dart --plain-name "Log Workout reuses cardio history and preserves the library filters"`) | Exit 0; 1 passed. |
| Focused test command covering workout repositories/models/analytics/UI, Home, Progress, and schema contract | Exit 0; **107 passed**, no failures or skips. |
| `C:\flutter\bin\flutter.bat --suppress-analytics analyze` | Final exit 0; `No issues found!`. The initial run exited 1 on lint findings; these were corrected, then the final run passed. |
| Dart format verification for all 21 changed Dart files (`dart format --output=none --set-exit-if-changed …`) | Exit 0; `Formatted 21 files (0 changed)`. |
| `git diff --check` | Exit 0; no whitespace errors. |

No full repository test suite was run. No physical-device or Chrome visual verification was performed.

## Remaining limitations and next steps

1. Review migration 017's PostgreSQL syntax, security-definer behavior, deployed role privileges, and compatibility with the actual migration state. Static source contract tests do not execute SQL.
2. Do not use this persistence flow against a database until migration 017 is deployed in order. Migration 016 remains a separate source candidate and must be resolved by the authorized migration plan.
3. Confirm the exercise catalog/custom-exercise RPC behavior and manual UI in a separately authorized staging validation after the migration is reviewed and applied. No Supabase connection, SQL execution, migration, account change, or remote write occurred here.
4. Validate layout and charts in Chrome and on a physical Android device if those platform checks are required. Automated narrow-layout widget coverage is not a device/browser visual check.
5. The estimate formula is a deterministic application heuristic. Users should interpret it as an estimate and may prefer to use the existing cardio duration entry for timed cardio activities.

## Scope confirmation

No Supabase credentials, remote project settings, database state, Storage, Edge Functions, or accounts were accessed or changed. No migrations were applied. No commit or push was created. The existing five-tab navigation and unrelated working-tree changes were preserved.

## Prompt 4 correction — duration semantics superseded (2026-12-15)

The estimate behavior described earlier in this report is historical and has been superseded. The set-derived duration formula and `estimated_duration_seconds` field were removed from the current implementation. Individual strength entries may include an explicitly user-entered duration; leaving it blank persists an unknown duration. Neither sets nor legacy started/completed timestamps are used to derive strength duration. Downstream summaries count only explicitly recorded strength duration together with actual cardio duration. Migration 017 now uses nullable `recorded_duration_seconds` and an `is_manual_log` marker so deletion/history selection does not depend on duration being present. Migration 017 remains unapplied; SQL has not been runtime validated. See the final integration audit report for current verification status.
