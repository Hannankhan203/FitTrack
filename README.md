# FitTrack

FitTrack is a Flutter application for personal fitness, workout, and nutrition tracking. The current application includes a five-destination shell, Supabase email/password registration and login, session management, password recovery/update screens, editable account display name, and owner-scoped fitness tracking features. Account export and a trusted-server account deletion workflow exist in source, but remain undeployed and unverified against a live project.

## Technology

- Flutter 3.47.6 / Dart 3.13.5
- Material 3 with system-aware light and dark themes
- Supabase Flutter SDK for the approved client foundation

## Local Supabase configuration

FitTrack loads the root `.env` file as a Flutter asset before initializing Supabase. Keep exactly these client/Auth settings in it:

- `SUPABASE_URL`
- `SUPABASE_PUBLISHABLE_KEY`
- `SITE_URL`
- `REDIRECT_URL`

The `.env` file is ignored by Git. `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY` configure the client. `REDIRECT_URL` is the explicit signup/recovery redirect and auth callback. `SITE_URL` is retained and validated as the Auth site origin and accepted as a configured web callback origin. It is not a secret. The Supabase Flutter SDK does not accept a separate `siteUrl` initialization option.

Only the publishable client key belongs in `.env`; Flutter assets are bundled into the application and are inspectable by users. Never put a Supabase Secret key, service-role key, database password, or any other privileged value in `.env`. Do not use `config/supabase.local.json` or compile-time defines; they are not runtime configuration sources.

Launch normally from the project root:

```powershell
C:\flutter\bin\flutter.bat --suppress-analytics run -d chrome
```

Startup awaits `.env` loading and validation before `Supabase.initialize`, repository construction, and the authentication gate. If the asset is missing, malformed, contains unsupported keys, or has invalid required values, authentication remains unavailable with a sanitized setup message. Login and signup use the configured client; signup and recovery use `REDIRECT_URL` when set, and callback detection recognizes the configured redirect and site origin. The old JSON examples and PowerShell launcher are removed to avoid a second configuration path. The ignored local JSON file, if present, is not read or modified.

Account deletion requires migration 014 and deployment of the trusted `delete-account` Edge Function; never put a service-role key in the Flutter client.

Run `flutter pub get`, `flutter analyze`, and `flutter test` from the repository root. The source-only staging inventory and ordered runbook are in [Phase 15 Prompt 05](docs/reports/phase-15-prompt-05.md); they have not been executed against a project. See [AGENTS.md](AGENTS.md), [PROJECT_SPEC.md](PROJECT_SPEC.md), [ARCHITECTURE.md](ARCHITECTURE.md), and [IMPLEMENTATION_STATUS.md](IMPLEMENTATION_STATUS.md) for project guidance and current scope.
