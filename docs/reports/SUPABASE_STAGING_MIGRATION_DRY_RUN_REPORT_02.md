# FitTrack — Staging Migration Dry-Run Verification (02)

- **Investigation date:** 2026-12-14
- **Scope:** Staging migration-history preflight and dry-run. The original attempt failed at the IPv6 connection step; a later successful retry and its results are recorded below as user-supplied verified evidence, not as commands independently rerun by this report update.
- **Production (never targeted):** `Hannankhan203's Project`, `ugbvuvjrzxqyjvyrhcxr`.
- **Staging (only explicit remote target used):** `FitTrack-Staging`, `vqoefwrwvifocvmeahku`, Singapore, Free plan (project name/region/plan are user-provided).

> **Latest status:** User reports the checkout was subsequently linked to staging, the IPv4 Shared Session Pooler was reachable, two history checks showed all 15 migrations pending, and the required dry-run completed successfully with all 15 migrations listed and no push performed. No migration has been applied; the full chain remains pending. These retry outcomes were supplied by the user and were not independently rerun while updating this document.

## Preflight results

| Check | Actual result |
|---|---|
| Working directory | `D:\University Work\MAD Project\fittrack` |
| Project-local CLI | `tools\supabase\supabase.exe` exists. |
| CLI version | `3.6.0`, matching expected. |
| Project-local CLI home | Process-scoped `SUPABASE_HOME` was resolved to `D:\University Work\MAD Project\fittrack\tools\supabase\.supabase-home`; `SUPABASE_NO_UPDATE_NOTIFIER=1` was set for each invocation. No auth files were inspected or changed. |
| Migration inventory | Exactly 15 filenames, in the expected chronological order below. |
| Preflight result | Passed (exit code 0). |

### Confirmed local migration filenames

1. `202612080001_profile_foundation.sql`
2. `202612080002_exercise_library.sql`
3. `202612080003_custom_exercise_unique_names.sql`
4. `202612080004_workout_foundation.sql`
5. `202612080005_cardio_activities.sql`
6. `202612080006_cardio_progress_analytics.sql`
7. `202612080007_daily_steps.sql`
8. `202612090008_food_catalog.sql`
9. `202612090009_meal_logging.sql`
10. `202612090010_nutrition_daily_goals.sql`
11. `202612090011_hydration_tracking.sql`
12. `202612090012_weight_management.sql`
13. `202612090013_progress_photos.sql`
14. `202612100014_account_deletion_operations.sql`
15. `202612110015_account_table_public_grant_hardening.sql`

## Remote history command and actual result

### Initial attempt — failed before history was read

The only remote command attempted was the required explicit staging history inspection:

```powershell
& '.\tools\supabase\supabase.exe' migration list --remote=vqoefwrwvifocvmeahku
```

**Exit code: 1.** The CLI identified the explicit target as `vqoefwrwvifocvmeahku` and said it was not the linked project. It did not return a migration history table. Sanitized output (terminal control codes removed):

```text
Target: project vqoefwrwvifocvmeahku (not the linked project)
{"target":{"kind":"linked","project_ref":"vqoefwrwvifocvmeahku","environment":"unverified"},"_tag":"Error","error":{"code":"DbConfigIpv6Error","message":"IPv6 is not supported on your current network","suggestion":"Pass the project's connection pooler URL with --remote=<pooler db-url> to connect over IPv4."}}
[PostHog] 1 event(s) were not delivered to /i/v1/analytics/events: 1 failed with an unreadable response (HTTP 200)
```

The PostHog line is a CLI telemetry delivery notice, not a migration-history result. No credentials or connection strings were present in the output. The CLI did not report an authentication error; because database connection failed, authentication success is not established by this command either.

### History interpretation

- **Target check:** The command output named exactly the allowed staging reference, and explicitly said it was not using the linked project.
- **Remote history:** **UNVERIFIED.** The network error prevented retrieval. Therefore it cannot be confirmed that all 15 remote entries are blank or that no unexpected version exists.
- **Stop condition:** Since remote history could not be validated, no dry-run was attempted. Do not repair history or infer an empty history from this failure.

### Successful retry — user-supplied verified outcome

The user reports that, after the IPv4 connection was resolved and the local checkout was linked to staging, both a pre-dry-run and post-dry-run history check succeeded. The sanitized result was:

```text
Target: FitTrack-Staging (vqoefwrwvifocvmeahku)
Local migrations: 15 expected versions, in chronological order.
Remote migration history: empty.
Status: all 15 local migrations pending.
```

The second history check again showed all 15 still pending. This is user-supplied outcome evidence; the raw history command output was not included with the update and has not been independently re-captured here.

## Dry-run status

Required syntax, previously confirmed from local CLI 3.6.0 help, is:

```powershell
& '.\tools\supabase\supabase.exe' db push --dry-run --skip-vault --remote=vqoefwrwvifocvmeahku
```

**Initial attempt:** This command was not run because the first history query failed with the IPv6 error.

**Successful retry — user-supplied verified outcome:** The user reports the following exact command completed successfully:

```powershell
supabase db push --dry-run --skip-vault --remote=vqoefwrwvifocvmeahku
```

The reported sanitized result is:

```text
Target: FitTrack-Staging (vqoefwrwvifocvmeahku)
Pending migrations listed in chronological order:
202612080001_profile_foundation.sql
202612080002_exercise_library.sql
202612080003_custom_exercise_unique_names.sql
202612080004_workout_foundation.sql
202612080005_cardio_activities.sql
202612080006_cardio_progress_analytics.sql
202612080007_daily_steps.sql
202612090008_food_catalog.sql
202612090009_meal_logging.sql
202612090010_nutrition_daily_goals.sql
202612090011_hydration_tracking.sql
202612090012_weight_management.sql
202612090013_progress_photos.sql
202612100014_account_deletion_operations.sql
202612110015_account_table_public_grant_hardening.sql
Migrations would not be pushed.
```

The list above is the sanitized filename inventory corresponding to the user-reported 15-migration preview; it is not a verbatim copy of the raw CLI stream. The reported post-dry-run history check again found all 15 versions pending. This confirms the reported pending set and dry-run behavior, **not** successful SQL execution. No claim is made that the migrations will execute successfully.

## Warnings, prompts, and blockers

- The initial failure was `DbConfigIpv6Error`; the later user-supplied retry reports successful IPv4 TCP reachability to the Shared Session Pooler host `aws-0-ap-southeast-1.pooler.supabase.com` on port `5432`.
- User reports authentication used a hidden PowerShell `SecureString` prompt; `SUPABASE_DB_PASSWORD` was process-scoped and removed immediately afterward. No password or credential-bearing connection string was placed in command arguments, files, reports, or Git-tracked files. These handling details are user-supplied and were not independently observed in this documentation-only update.
- The initial attempt emitted a CLI telemetry delivery notice; it does not affect the successful retry result.
- No migration error or migration push was reported. Raw successful CLI output was not supplied, so the report records the sanitized result summary rather than claiming a verbatim transcript.

## Recommended next step

The staging-only preview is complete according to the supplied retry results. All 15 migrations remain pending. The next step is a separate review and explicit authorization decision for actual staging migration deployment. Do not apply anything based solely on this dry-run. Actual deployment must use a separately approved staging-only plan and stop on any target, history, permission, or output discrepancy. Production remains out of scope.

## Safety and completion statement

No migrations were applied. No remote schema changes occurred; no SQL was executed manually. The successful history and dry-run operations are reported as read-only. No Edge Function was deployed, no account deletion was enabled or tested, no production configuration was changed, and no credential values are included. The user reports the local checkout was linked to staging during the successful retry; the original failed attempt did not link or modify project state.

Actual migration deployment still requires separate explicit authorization. The CLI's inability to apply a version-bounded migration group remains a limitation: `db push` previews/applies the pending chain, not A–F selectable ranges. A dry-run does not establish SQL runtime success. The raw full stdout/stderr of the successful retry was not provided for this documentation amendment.

## Files inspected and changed

For this dry-run task, the CLI executable was invoked only for `--version` and the explicit `migration list` command. The `supabase/migrations/` directory was enumerated (filenames only) and compared to the exact expected list; migration SQL contents were not read or changed.

Created initially: `docs/reports/SUPABASE_STAGING_MIGRATION_DRY_RUN_REPORT_02.md`. This update preserves the original failure and adds the later successful retry as user-supplied evidence.

`DEVELOPMENT_LOG.md` is updated with this verification attempt. No other file was intentionally changed by this task.
