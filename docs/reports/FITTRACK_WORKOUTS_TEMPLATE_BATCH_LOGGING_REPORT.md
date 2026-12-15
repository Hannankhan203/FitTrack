# FitTrack — Workout Templates and Batch Manual Logging (Prompt 3 of 4)

**Date:** 2026-12-15  
**Status:** Implemented and locally verified; database migration remains unapplied.

## Summary

The existing Templates section remains the third internal Workouts section and retains template creation, editing, and management. Its former start action now offers **Log from Template**. This opens the manual logger with every referenced exercise in the saved order. Planned set counts, reps, and weights are shown only as plan context; actual completed sets begin empty and users enter their own reps and weights for each exercise.

The complete exercise/set batch is saved through one authenticated, owner-scoped repository operation and one PostgreSQL RPC transaction. A successful record retains its source template. An unsuccessful save leaves the entered values available for retry. Existing individual manual strength logging, cardio logging/history, and the five-tab application shell are preserved. No live workout start/resume behavior was added.

## Implementation

### Domain, repository, and database boundary

- Added `WorkoutManualTemplateDraft` to the workout domain. It requires a valid template identifier and a nonempty, duplicate-free ordered list of manual exercise drafts, and it bounds the aggregate estimated duration to the cross-platform safe integer maximum.
- Added `logManualTemplate` to the existing session repository and gateway contracts. The Supabase-backed repository uses the current authenticated owner, retrieves and validates the authoritative template and its exercise order, checks built-in/custom exercise references, and rejects missing, foreign-owned, cardio, or changed references instead of silently dropping them.
- Added `supabase/migrations/202612150018_workout_template_batch_manual_logging.sql`. Its `fittrack_log_manual_strength_template` function validates template ownership and complete membership, validates actual per-exercise sets, and inserts the completed session, exercises, and sets within one database function call/transaction. It stores actual values, does not copy planned target values into completed reps/weights, associates the session with the template, and restricts RPC execution to authenticated callers.
- The estimate is validated against the existing deterministic estimate rule; it is not presented as measured workout duration or as a recommendation.

### User interface and recovery

- The logger resolves all template entries and presents them in order. A template containing an unavailable exercise or cardio entry is surfaced as a blocking issue; the app does not save a partial batch.
- Each planned exercise has its own explicitly entered actual-set controls. Blank actual values are not synthesized from the plan.
- The user can add multiple actual sets per exercise and choose kg or lb input; persisted weight remains canonical kg.
- Submission is one batch call. Errors retain the current exercise/set inputs so the user can correct or retry. On success, the saved template reference is kept and the existing summaries/history are refreshed.

## Files created or modified for Prompt 3

- `lib/features/workouts/domain/workout_models.dart`
- `lib/features/workouts/domain/workout_repositories.dart`
- `lib/features/workouts/data/workout_session_gateway.dart`
- `lib/features/workouts/data/supabase_workout_session_repositories.dart`
- `lib/features/workouts/presentation/workout_templates_page.dart`
- `lib/features/workouts/presentation/workouts_page.dart`
- `lib/features/workouts/presentation/workout_logging_page.dart` (created)
- `supabase/migrations/202612150018_workout_template_batch_manual_logging.sql` (created; not applied)
- `test/features/workouts/domain/workout_models_test.dart`
- `test/features/workouts/data/supabase_workout_session_repositories_test.dart`
- `test/features/workouts/presentation/workout_templates_page_test.dart`
- `test/features/workouts/presentation/active_workout_page_test.dart`
- `test/contracts/supabase_schema_contract_test.dart`
- `PROJECT_SPEC.md`
- `IMPLEMENTATION_STATUS.md`
- `ARCHITECTURE.md`
- `DEVELOPMENT_LOG.md`
- `docs/reports/FITTRACK_WORKOUTS_TEMPLATE_BATCH_LOGGING_REPORT.md` (created)

Existing uncommitted Prompt 2 files and the prior Workouts redesign audit report were preserved. No unrelated changes were intentionally reverted.

## Regression coverage

Coverage was added or extended for:

- Batch draft validation, aggregate estimates, empty input, and duplicate exercise rejection.
- Successful multi-exercise persistence with distinct actual sets and preservation of the template reference.
- Ensuring planned reps/weights are not submitted as actual values.
- Foreign template ownership rejection and an atomic replacement failure that leaves no partial parent/child records.
- UI submission of multiple exercises and independently entered sets, failure/retry retaining values, and successful retry.
- Migration/RPC signature and schema-contract assertions.
- Compatibility of the existing active-workout test fake with the expanded repository interface.

## Verification results

All commands ran locally; no Supabase or PostgreSQL connection was made.

1. Focused template batch UI regression:

   `C:\flutter\bin\flutter.bat --suppress-analytics test --concurrency=1 test/features/workouts/presentation/workout_templates_page_test.dart --plain-name "Log from Template records every actual set together and preserves retry values"`

   **Exit 0 — 1 test passed.**

2. Focused Workouts/Home/Progress/schema regression suite:

   `C:\flutter\bin\flutter.bat --suppress-analytics test --concurrency=1 test/features/workouts/data/supabase_workout_session_repositories_test.dart test/features/workouts/domain/workout_models_test.dart test/features/workouts/domain/workout_analytics_test.dart test/features/workouts/presentation/workouts_page_test.dart test/features/workouts/presentation/workout_templates_page_test.dart test/features/workouts/presentation/active_workout_page_test.dart test/features/home/home_dashboard_repository_test.dart test/features/home/home_dashboard_test.dart test/features/progress/presentation/progress_page_test.dart test/features/progress/progress_activity_history_repository_test.dart test/contracts/supabase_schema_contract_test.dart`

   **Exit 0 — 112 tests passed; no failures or skips.**

3. Static analysis:

   `C:\flutter\bin\flutter.bat --suppress-analytics analyze`

   **Exit 0 — No issues found.**

4. Formatting verification:

   `C:\flutter\bin\cache\dart-sdk\bin\dart.exe format --output=none --set-exit-if-changed <22 changed Dart files>`

   **Exit 0 — 22 files checked, 0 changed.** Git emitted existing line-ending normalization warnings for modified files; Dart reported no formatting changes.

5. `git diff --check` is run after the documentation/report updates; its actual result is included in the completion summary.

## Safety and remaining limitations

- Migration 018 is a local migration source only. No SQL runtime execution, migration application, remote database operation, secret configuration, or account action occurred.
- The batch transaction has source and fake-backed repository/contract coverage, but the PostgreSQL function has not been executed against a PostgreSQL-compatible runtime. Migration ordering and the unresolved state of migration 016 must be reviewed before any separately authorized deployment.
- No physical-device or browser visual verification was performed. Automated widget coverage validates the multi-exercise interaction and retry state.
- Existing cardio template content is not coerced into strength logging; it blocks batch submission with a visible issue. Cardio logging remains on the existing individual cardio path.

## Conclusion

Prompt 3's application changes are implemented and the focused automated suite and analyzer pass. The code is ready for review, not for database use: migration 018 remains unapplied, PostgreSQL runtime validation is outstanding, and no deployment is authorized by this report.

## Prompt 4 correction — duration semantics superseded (2026-12-15)

The aggregate estimate behavior described earlier is historical and superseded. Template batches no longer estimate duration from planned or entered sets. Users may enter an optional actual whole-session duration; blank remains unknown. Only actual sets entered for each template exercise are persisted, in the current template order, while the source template remains unchanged. Migration 018 accepts nullable `p_recorded_duration_seconds`; it remains source-only and has not been runtime validated. See the final integration audit report for current verification status.
