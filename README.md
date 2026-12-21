# FitTrack

FitTrack is a Flutter application for personal fitness, workout, and nutrition tracking. The current application includes a five-destination shell, Supabase email/password registration and login, session management, password recovery/update screens, editable account display name, and owner-scoped fitness tracking features. Account export and a trusted-server account deletion workflow exist in source, but remain undeployed and unverified against a live project.

## Technology

- Flutter 3.47.6 / Dart 3.13.5
- Material 3 light and dark themes using FitTrack's Midnight Navy (`#101A2C`), cool slate (`#F3F6FA`), primary blue (`#315FC7`), violet/coral accents, and Electric Lime (`#A3FF12`) brand tokens with bundled Plus Jakarta Sans and Inter variable fonts
- Branded Android, iOS, and Web launcher icons, native splash/launch themes, and PWA manifest metadata
- Supabase Flutter SDK for the approved client foundation

## Local Supabase configuration

FitTrack loads `config/supabase.local.json` as its single Supabase configuration source before initializing Supabase. The existing ignored file uses these four string fields:

- `SUPABASE_URL`
- `SUPABASE_PUBLISHABLE_KEY`
- `SITE_URL`
- `REDIRECT_URL`

The JSON file is ignored by Git. `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY` configure the client. `REDIRECT_URL` is the optional explicit signup/recovery redirect and auth callback; when absent, FitTrack preserves its established callback fallback. `SITE_URL` is required, retained, and validated as the Auth site origin and accepted as a configured web callback origin. The Supabase Flutter SDK does not accept a separate `siteUrl` initialization option.

Flutter assets are bundled into the application and are inspectable by users. Use only the public publishable client key; never place a Supabase Secret key, service-role key, database password, or other privileged value in this JSON. The root `.env` is not read by application startup and is not required.

Launch normally from the project root:

```powershell
C:\flutter\bin\flutter.bat --suppress-analytics run -d chrome
```

Startup awaits JSON asset loading and validation before `Supabase.initialize`, repository construction, and the authentication gate. Missing assets, malformed JSON, unsupported fields/types, missing required values, and invalid URL/key/site/redirect values produce sanitized setup messages. Login and signup use the configured client; signup and recovery use `REDIRECT_URL` when set, and callback detection recognizes the configured redirect and site origin.

Account deletion requires migration 014 and deployment of the trusted `delete-account` Edge Function; never put a service-role key in the Flutter client.

Run `flutter pub get`, `flutter analyze`, and `flutter test` from the repository root. The source-only staging inventory and ordered runbook are in [Phase 15 Prompt 05](docs/reports/phase-15-prompt-05.md); they have not been executed against a project. See [AGENTS.md](AGENTS.md), [PROJECT_SPEC.md](PROJECT_SPEC.md), [ARCHITECTURE.md](ARCHITECTURE.md), and [IMPLEMENTATION_STATUS.md](IMPLEMENTATION_STATUS.md) for project guidance and current scope.
