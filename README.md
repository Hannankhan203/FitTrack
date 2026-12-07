# FitTrack

FitTrack is a Flutter application for personal fitness, workout, and nutrition tracking. The current application includes a five-destination shell, Supabase email/password registration and login, session management, password recovery/update screens, and editable account display name. Account deletion and fitness tracking are not implemented.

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

`config/supabase.local.json` is ignored by Git. The example file contains placeholders only. Compile-time defines are included in the client build, so use only Supabase's publishable key and protect database access with Row Level Security policies.

Password recovery will not send a request until `SUPABASE_AUTH_REDIRECT_URI` is configured. Recovery email feedback is generic so the interface does not disclose whether the email belongs to an account. Account deletion is deferred until a trusted server-side operation (for example, a Supabase Edge Function) is available; never put a service-role key in the Flutter client.

The configuration validator checks the modern `sb_publishable_` key form and rejects secret/service-role keys. Without valid defines, FitTrack still starts and prints a safe configuration diagnostic in debug mode. With valid configuration, the SDK initializes and the auth gate restores session state before exposing the shell. A real project connection has not yet been verified.

Run `flutter pub get`, `flutter analyze`, and `flutter test` from the repository root. See [AGENTS.md](AGENTS.md), [PROJECT_SPEC.md](PROJECT_SPEC.md), [ARCHITECTURE.md](ARCHITECTURE.md), and [IMPLEMENTATION_STATUS.md](IMPLEMENTATION_STATUS.md) for project guidance and current scope.
