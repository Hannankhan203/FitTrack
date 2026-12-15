# FitTrack

FitTrack is a Flutter application for personal fitness, workout, and nutrition tracking. The current application includes a five-destination shell, Supabase email/password registration and login, session management, password recovery/update screens, editable account display name, and owner-scoped fitness tracking features. Account export and a trusted-server account deletion workflow exist in source, but remain undeployed and unverified against a live project.

## Technology

- Flutter 3.47.6 / Dart 3.13.5
- Material 3 with system-aware light and dark themes
- Supabase Flutter SDK for the approved client foundation

## Local Supabase Staging configuration

One-time setup in PowerShell, from the FitTrack project root:

1. Copy the safe example: `Copy-Item config/supabase.local.example.json config/supabase.local.json`.
2. Keep the four canonical fields exactly named `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY`, `SITE_URL`, and `REDIRECT_URL`. The example pre-fills the Staging URL. Get the **Publishable key** from the [FitTrack-Staging API Keys page](https://supabase.com/dashboard/project/vqoefwrwvifocvmeahku/settings/api-keys); verify it is the key for that project rather than copying a key whose project is uncertain. The existing local key is retained but has not been verified as Staging; replace it from that Dashboard before relying on a live connection. The root `.env` Supabase URL is not the specified Staging URL, so do not copy its Supabase URL/key pair into the Staging config without independent confirmation.
3. Preserve the intended `SITE_URL` (the site/base URL) and `REDIRECT_URL` (the explicit auth callback) values from the root `.env`. They are distinct settings and are not derived from one another. FitTrack currently consumes the callback for authentication but does not use `SITE_URL` in Dart. The launcher passes `REDIRECT_URL` through the app's existing optional auth-redirect compile-time define, preserving the current Dart contract without adding another field to either environment file.
4. Save the local file. Both `.env` and `/config/supabase.local.json` are excluded by the root `.gitignore`; do not commit them or copy their values into source or documentation.

Never use a Supabase Secret key or service-role key in the Flutter client. The key is passed to the client build as a compile-time define, so database access must remain protected by Row Level Security.

Launch FitTrack against Staging in Chrome from the project root with:

```powershell
.\tool\run_staging.ps1
```

The launcher validates the expected Staging URL and publishable-key format without printing the key. `REDIRECT_URL` may be blank when no callback is configured; when set, it must be a supported callback URI that is allow-listed in Supabase. FitTrack does not invent a callback URI.

Password recovery will not send a request until `REDIRECT_URL` is configured. Recovery email feedback is generic so the interface does not disclose whether the email belongs to an account. Account deletion requires migration 014 and deployment of the trusted `delete-account` Edge Function; never put a service-role key in the Flutter client.

The configuration validator checks the modern `sb_publishable_` key form, requires the project root URL, and rejects secret/service-role keys. Without valid defines, FitTrack still starts in a safe unavailable state and prints only a sanitized configuration diagnostic in debug mode. With valid configuration, the SDK initializes, `SupabaseAuthRepository` is injected, and the auth gate restores session state before exposing the shell. Login and registration do not require a recovery redirect; password recovery does. A valid publishable key is required before a real project connection can be verified.

Run `flutter pub get`, `flutter analyze`, and `flutter test` from the repository root. The source-only staging inventory and ordered runbook are in [Phase 15 Prompt 05](docs/reports/phase-15-prompt-05.md); they have not been executed against a project. See [AGENTS.md](AGENTS.md), [PROJECT_SPEC.md](PROJECT_SPEC.md), [ARCHITECTURE.md](ARCHITECTURE.md), and [IMPLEMENTATION_STATUS.md](IMPLEMENTATION_STATUS.md) for project guidance and current scope.
