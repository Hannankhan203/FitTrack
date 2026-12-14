# FitTrack — Staging CLI IPv6 Connection Investigation (02-Retry)

- **Investigation date:** 2026-12-14
- **CLI:** `tools\supabase\supabase.exe`, version **3.6.0**
- **Only approved remote target for future staging work:** FitTrack-Staging `vqoefwrwvifocvmeahku`.
- **Production (never targeted):** `ugbvuvjrzxqyjvyrhcxr`.
- **Result:** CLI supports `--remote=<postgres-url>` for a database URL and documents `SUPABASE_DB_PASSWORD`, but this checkout is reported by the CLI as targeting a project other than its linked project. CLI v3 deliberately does not send `SUPABASE_DB_PASSWORD` to a different project. The URL target path requires credentials in the URL itself and the CLI does not document an stdin/password prompt or environment-based password for a custom database URL. Under the present restrictions there is no verified safe way to use the IPv4 pooler from this checkout. Do not retry the connection until a safe route is separately approved.

## Scope and evidence boundary

Local CLI `--version` and `--help` were inspected. Local report/config references were searched for connection and password handling. Official Supabase documentation was consulted on 2026-12-14. The previous connection error is quoted from the recorded user-provided/Codex CLI output; it is not a new attempt. No database connection was attempted in this investigation.

No project was linked/relinked, no configuration or network setting was changed, and no migration, SQL, dry-run, deployment, or remote mutation command was run.

## Previous exact IPv6 error

The previous explicit `migration list --remote=vqoefwrwvifocvmeahku` attempt ended with exit code 1 and reported:

```text
Error code: DbConfigIpv6Error
IPv6 is not supported on your current network
Suggestion: Pass the project's connection pooler URL with --remote=<pooler db-url> to connect over IPv4.
```

The previous command also printed the target ref as `vqoefwrwvifocvmeahku` and said it was not the linked project. It returned no migration history. This investigation did not retry it.

## CLI 3.6.0 help inspected

Actual local help commands run (not remote operations):

```powershell
& '.\tools\supabase\supabase.exe' --version
& '.\tools\supabase\supabase.exe' migration list --help
& '.\tools\supabase\supabase.exe' db push --help
```

Relevant actual help details:

- Both database commands accept `--remote[=<ref|branch|url>]`. A URL is a database connection URL, separate from a project ref.
- Both show `--password, -p string` for a database password **for a project selected with `--remote`**, and state that it is **not used for a database URL**.
- `db push` supports `--dry-run` and `--skip-vault`; neither resolves credential transport for a pooler URL. This task did not run either flag against a remote.
- Help exposes no `--stdin`, `--password-prompt`, pooler-host, or `--env-file` option for supplying a password to a URL target.

## Verified connection and credential methods

### Explicit project reference

The established command shape `--remote=vqoefwrwvifocvmeahku` safely pins the project ref and does not depend on the current linked project. In the previous attempt, the CLI resolved that exact staging ref but its database endpoint path failed because the current network did not support IPv6. The CLI-generated/passwordless temporary login-role path is associated with the project-ref target; the official CLI v3 documentation describes temporary login roles when an access token is used without a database password. No environment override for selecting the IPv4 pooler host while retaining that passwordless ref-based flow was found in CLI 3.6.0 help or official docs.

### Pooler database URL

Supabase CLI v3 supports a custom `postgres://` or `postgresql://` URL as `--remote=<url>` for database commands, so an IPv4-compatible Supavisor pooler URL is a supported target form. A database URL contains its user/host/database and normally its password. CLI help says `--password` does not apply to a database URL. Supabase's v3 migration guidance says passwords for URL targets belong in the URL; it does not document a secure password prompt or a password environment variable for that URL path. Passing such a URL on a command line can expose it through process arguments, terminal history, diagnostic capture, or process inspection. Do not do so under this task's restrictions.

### `SUPABASE_DB_PASSWORD` environment variable

Official CLI v3 documentation recognizes `SUPABASE_DB_PASSWORD` as a password input for a hosted **project-ref** target. A process-scoped environment variable avoids putting the secret literal in the command line or a file, although its value is plaintext in the process environment and inherited by the CLI child process while set. It remains visible to sufficiently privileged/same-user process-inspection tools and may be captured by environment dumps/debugging.

Crucially, official v3 documentation says that when a checkout is linked to one project and a command explicitly targets another project, the CLI does **not** send `SUPABASE_DB_PASSWORD` to the other project. The previous output identified staging as “not the linked project.” Therefore setting that variable in this current checkout is not a verified way to authenticate this staging target. Do not enter the staging database password in this checkout expecting it to fix the pooler IPv6 error.

The CLI also supports CLI authentication using an access token and may provision a temporary database login role. That is not a password for a custom database URL and does not, by itself, make the failed IPv6 project-ref route use IPv4. No token was inspected, requested, regenerated, or changed.

## Safest supported approach and feasibility without hosted changes

The IPv4 pooler endpoint is a supported Supabase database connection route, so changing hosted configuration is not inherently required to reach it. However, in the currently observed CLI/link state, the verified pooler URL route requires credentials in the URL, and the safer environment-variable mechanism is explicitly not sent to a different project. This makes the pooler route unsuitable under the no-credentials-in-arguments/files/logs rule.

The safest no-secret-on-command-line option would be to resolve IPv6 reachability for the CLI's project-ref connection so the existing CLI authentication/temporary-role flow can work. That may involve local network support and is outside this investigation; do not change Windows network settings or hosted project settings here. Alternatively, a separately authorized, staging-only local workspace/link plus process-scoped password flow could be reviewed, but linking is expressly prohibited in this task and that would not by itself prove that the resulting connection uses the IPv4 pooler.

**Conclusion:** The connection problem cannot be resolved safely from this task's currently authorized state without either restoring supported IPv6 connectivity or separately approving and reviewing a different credential/target arrangement. No connection attempt should be made now.

## Exact next steps for the user

1. Do not send a connection string, database password, CLI token, or other secret to ChatGPT/Codex.
2. Ask the local network administrator whether IPv6 connectivity to Supabase's database endpoint can be enabled through the normal approved network configuration. This report does not authorize or perform that change.
3. If IPv6 cannot be enabled, stop and request a separate review of an isolated staging-only CLI workspace and credential handoff. The current checkout is not to be relinked in this task. Any proposed method must first establish that the supplied secret is confined to a process-scoped environment variable, is targeted only at staging, is not silently ignored, and does not place a URL/password in process arguments or history.
4. If a future reviewed method is approved and a staging password is required, the user must enter it only in their own local PowerShell session using the approved local secure-input method; do not paste it into chat, source, a report, or a command argument. Clear the process-scoped value immediately after the authorized operation. This is conditional guidance only; no password entry or connection is requested here.
5. Only after the connection method is reviewed and explicitly approved should Prompt 02 resume with the required staging migration-history inspection, followed by the mandatory dry-run if history matches.

## Commands that remain prohibited

- **`supabase db push` without `--dry-run`:** writes schema/migration history and is outside authorization.
- **`supabase migration up`:** applies migrations; prohibited.
- **`supabase db reset` / `supabase migration repair`:** destructive or changes migration history; prohibited.
- **Any SQL:** not needed to resolve the connection route and prohibited here.
- **Any dry-run / migration-list retry:** explicitly deferred until this investigation is reviewed and separately approved; no remote command was run.
- **Any link/relink, `--yes`, `SUPABASE_YES`, network-ban removal, project setting/permission/billing change, function deployment, or secret configuration:** expressly prohibited.

## Sources consulted (official)

- [Supabase CLI v3: running commands against local and hosted projects](https://supabase.com/docs/guides/local-development/local-and-hosted-projects) — `--remote=<ref|url>`, target selection, `SUPABASE_DB_PASSWORD`, and the linked-project mismatch behavior.
- [Migrating to Supabase CLI v3](https://supabase.com/docs/guides/local-development/cli/migrating-to-v3) — password behavior for database URLs, project-ref targets, and environment-variable limitations.
- [Supabase CLI `db push` reference](https://supabase.com/docs/reference/cli/supabase-db-push) — dry-run, remote target, password and Vault flags.
- [Supabase CLI database connection troubleshooting](https://supabase.com/kb/troubleshooting/supabase-cli-failed-sasl-auth-or-invalid-scram-server-final-message) — documents `SUPABASE_DB_PASSWORD` as an alternative password-based project connection; not evidence that it works for this different linked project or a custom pooler URL.

All URLs checked on **2026-12-14**. Installed binary help is the authoritative source used here for exact local version 3.6.0 syntax; public docs may describe newer CLI builds where behaviors have changed.

## Files inspected

- `tools/supabase/supabase.exe` — local `--version`, `migration list --help`, and `db push --help` only.
- `supabase/config.toml` and text-search results under local `docs/` and `supabase/` for pooler, CLI, password and environment-variable documentation; search excluded `supabase/.temp/` and `supabase/functions/`.
- Specifically relevant reports: `docs/reports/SUPABASE_READ_ONLY_REMOTE_INSPECTION_PLAN.md`, `docs/reports/SUPABASE_STAGING_MIGRATION_REHEARSAL_PREPARATION_01.md`, and `docs/reports/SUPABASE_STAGING_MIGRATION_DRY_RUN_REPORT_02.md`.

## Checks, files changed, and safety confirmation

- CLI version: `3.6.0` (exit code 0).
- CLI local help commands: completed (exit code 0); no remote target resolution was requested by these help invocations.
- Local documentation search: completed; it found the v3 password/target guidance summarized above.
- `git diff --check`: run after writing this report; result recorded in the final response.
- Created this report and appended a concise `DEVELOPMENT_LOG.md` entry. No other file was intentionally changed.

No database connection, migration-history query, dry-run, SQL, migration, deployment, or remote modification was performed during this investigation. No credentials or secrets were accessed or exposed. Production was never targeted.
