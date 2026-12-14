# Supabase Staging SQL Migration Final Validation — Prompt 03

**Date:** 2026-12-14  
**Scope:** Corrected migrations 005 and 007, their focused schema contract test, and the Prompt 03 safety audit.  
**Recommendation:** **Do not approve remote deployment yet.** The two static findings are corrected, but Flutter test/analyzer and PostgreSQL execution remain unverified.

## Corrections reviewed

### Migration 007 — daily step record dates

`record_date` is a non-null `date` without a volatile CHECK. The migration defines `fittrack_validate_daily_step_record_date()` and a `BEFORE INSERT OR UPDATE OF record_date` row trigger. The trigger compares `NEW.record_date` to the UTC date derived from `statement_timestamp()` plus one day and raises SQLSTATE `check_violation` for later dates. This retains the SQL source's former inclusive UTC-tomorrow tolerance while evaluating at statement time. The Flutter validator rejects future local calendar dates, which is narrower. The timestamp update trigger does not change the checked date; same-kind triggers are ordered alphabetically, so the separate trigger timing does not conflict. A statement starting at the UTC date transition uses one consistent statement timestamp; no shared state or cross-row race is involved.

### Migration 005 — cardio duration

Duration units are seconds. The `bigint` column now requires `1..9007199254740991`. The lower bound rejects zero and negatives; the upper bound is JavaScript's exact integer maximum (`2^53-1`) and matches Dart's `maxSafeJavaScriptInteger` validation. Existing domain serialization writes Dart `int` directly; no float conversion was identified. The bound protects Web/JSON exactness and is not an arbitrary application duration recommendation. The existing type and API field remain unchanged.

## Flutter environment diagnosis

The earlier `.bat` wrapper commands stalled with no output. In this validation:

- The Dart/Flutter SDK commands exist at `C:\flutter\bin`.
- `.dart_tool/package_config.json` exists, parses successfully, and contains 121 package entries.
- No running `dart` or `flutter` process was found during process inspection.
- Direct Dart VM invocation worked and reported Dart SDK 3.13.5.
- The Flutter SDK lockfile exists at `C:\flutter\bin\cache\lockfile`. The direct Flutter-tool entry point fails to open it. Although the directory ACL lists inherited Modify permission for Authenticated Users, this execution context still cannot access the SDK lock file. No SDK cache or lockfile was deleted or changed. Evidence points to the Codex execution sandbox's SDK-path access restriction; no project dependency-resolution or test assertion failure was returned.
- `psql`, `pg_ctl`, and `docker` are unavailable as local commands, so PostgreSQL runtime validation was not practical without adding infrastructure.

## Commands and results

Commands were run separately. Exit codes are the actual shell results.

| Command | Exit | Result |
|---|---:|---|
| `dart format --output=none --set-exit-if-changed test/contracts/supabase_schema_contract_test.dart` (earlier wrapper invocation) | 1 | Stalled without output; interrupted. Not a completed check. |
| `flutter test --concurrency=1 test/contracts/supabase_schema_contract_test.dart` (earlier wrapper invocation) | 1 | Stalled without output; interrupted. Not a completed test. |
| `flutter analyze` (earlier wrapper invocation) | 1 | Stalled without output; interrupted. Not a completed analysis. |
| `& 'C:\flutter\bin\cache\dart-sdk\bin\dart.exe' --version` | 0 | Dart SDK 3.13.5 launched. |
| `& 'C:\flutter\bin\cache\dart-sdk\bin\dart.exe' format --output=none --set-exit-if-changed test/contracts/supabase_schema_contract_test.dart` (before formatting) | 1 | Reported the file needed formatting. |
| `& 'C:\flutter\bin\cache\dart-sdk\bin\dart.exe' format test/contracts/supabase_schema_contract_test.dart` | 0 | Formatted the in-scope contract test. |
| `& 'C:\flutter\bin\cache\dart-sdk\bin\dart.exe' format --output=none --set-exit-if-changed test/contracts/supabase_schema_contract_test.dart` (final) | 0 | Formatted 1 file, 0 changed. |
| `& 'C:\flutter\bin\cache\dart-sdk\bin\dart.exe' --packages='C:\flutter\packages\flutter_tools\.dart_tool\package_config.json' 'C:\flutter\bin\cache\flutter_tools.snapshot' test --concurrency=1 test/contracts/supabase_schema_contract_test.dart` | 1 | Flutter could not open `C:\flutter\bin\cache\lockfile`; test did not run. |
| `& 'C:\flutter\bin\cache\dart-sdk\bin\dart.exe' --packages='C:\flutter\packages\flutter_tools\.dart_tool\package_config.json' 'C:\flutter\bin\cache\flutter_tools.snapshot' analyze` | 1 | Same SDK lockfile access error; analysis did not run. |
| Inline PowerShell static source assertions | 0 | Six textual checks passed: no volatile date CHECK, trigger/function present, INSERT/UPDATE event, UTC+1 boundary, bigint type, exact upper bound. This is not SQL parsing/execution. |
| `git diff --check` | 0 | Passed; Git emitted line-ending conversion warnings only. |

The direct Flutter error was: `Flutter failed to open a file at "C:\flutter\bin\cache\lockfile". The flutter tool cannot access the file or directory.` No commands connected to Supabase or ran SQL.

## PostgreSQL runtime status

No local PostgreSQL-compatible executable/container was available (`psql`, `pg_ctl`, and `docker` were not found). Trigger function syntax, trigger installation, boundary behavior, and the full migration chain therefore have **not** been runtime validated. Static inspection is not a substitute for that validation.

## Files changed by this validation task

- `supabase/migrations/202612080005_cardio_activities.sql`
- `supabase/migrations/202612080007_daily_steps.sql`
- `test/contracts/supabase_schema_contract_test.dart`
- `docs/reports/SUPABASE_STAGING_SQL_MIGRATION_SAFETY_AUDIT_03.md`
- `docs/reports/SUPABASE_STAGING_SQL_MIGRATION_FINAL_VALIDATION_REPORT_03.md`
- `DEVELOPMENT_LOG.md`

Unrelated pre-existing working-tree changes were preserved. The earlier Prompt 03 standalone audit/fix reports were not rewritten by this final-validation task.

## Remaining blockers and next steps

1. Run the focused contract test and `flutter analyze` from an environment that can access the Flutter SDK cache lockfile.
2. Validate migrations 005 and 007, then the ordered chain, against an isolated PostgreSQL-compatible environment.
3. Recheck migration 003 duplicate names and migration 013 bucket configuration before any deployment review; keep account deletion disabled until migration 014 and the Edge Function are coordinated.

**Prompt 03 is not fully verified.** The corrected migration source is ready for isolated validation only. No remote project was accessed, no migration was applied, and Production was untouched.
