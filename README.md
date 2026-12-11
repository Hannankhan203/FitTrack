# FitTrack

FitTrack is a Flutter application for personal fitness, workout, and nutrition tracking. The current application includes a five-destination shell, Supabase email/password registration and login, session management, password recovery/update screens, editable account display name, and owner-scoped fitness tracking features. Account export and a trusted-server account deletion workflow exist in source, but remain undeployed and unverified against a live project.

## Technology

- Flutter 3.47.6 / Dart 3.13.5
- Material 3 with system-aware light and dark themes
- Supabase Flutter SDK for the approved client foundation

## Local Supabase configuration

1. Copy `config/supabase.example.json` to `config/supabase.local.json`.
2. In your Supabase project, get the **Project URL** and **publishable key** from the project's Connect dialog, or from **Settings → API Keys**. The publishable key is intended for client apps. Never use a secret/service-role key here.
3. Replace both placeholders in `config/supabase.local.json` with those values.
4. After choosing and configuring a real app callback URI, set `SUPABASE_AUTH_REDIRECT_URI` to that exact value. Add the same URI to Supabase **Authentication → URL Configuration → Redirect URLs**, and configure the corresponding platform link handling. FitTrack intentionally does not assume a scheme or supply a production callback.
5. Run the app with:

   ```sh
   flutter run --dart-define-from-file=config/supabase.local.json
   ```

`config/supabase.local.json` is ignored by Git. Keep project-specific settings in that local file and leave the example file as a placeholder template. Compile-time defines are included in the client build, so use only Supabase's publishable key and protect database access with Row Level Security policies.

Password recovery will not send a request until `SUPABASE_AUTH_REDIRECT_URI` is configured. Recovery email feedback is generic so the interface does not disclose whether the email belongs to an account. Account deletion requires migration 014 and deployment of the trusted `delete-account` Edge Function; never put a service-role key in the Flutter client.

The configuration validator checks the modern `sb_publishable_` key form, requires the project root URL, and rejects secret/service-role keys. Without valid defines, FitTrack still starts in a safe unavailable state and prints only a sanitized configuration diagnostic in debug mode. With valid configuration, the SDK initializes, `SupabaseAuthRepository` is injected, and the auth gate restores session state before exposing the shell. Login and registration do not require a recovery redirect; password recovery does. A valid publishable key is required before a real project connection can be verified.

Run `flutter pub get`, `flutter analyze`, and `flutter test` from the repository root. The source-only staging inventory and ordered runbook are in [Phase 15 Prompt 05](docs/reports/phase-15-prompt-05.md); they have not been executed against a project. See [AGENTS.md](AGENTS.md), [PROJECT_SPEC.md](PROJECT_SPEC.md), [ARCHITECTURE.md](ARCHITECTURE.md), and [IMPLEMENTATION_STATUS.md](IMPLEMENTATION_STATUS.md) for project guidance and current scope.
