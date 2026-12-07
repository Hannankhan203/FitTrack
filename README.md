# FitTrack

FitTrack is a Flutter application for personal fitness, workout, and nutrition tracking. The current application includes a five-destination presentation shell, a Supabase registration foundation, and a responsive sign-up screen. Login and other account flows, plus fitness tracking, are not implemented yet.

## Technology

- Flutter 3.47.6 / Dart 3.13.5
- Material 3 with system-aware light and dark themes
- Supabase Flutter SDK for the approved client foundation

## Local Supabase configuration

1. Copy `config/supabase.example.json` to `config/supabase.local.json`.
2. In your Supabase project, get the **Project URL** and **publishable key** from the project's Connect dialog, or from **Settings → API Keys**. The publishable key is intended for client apps. Never use a secret/service-role key here.
3. Replace both placeholders in `config/supabase.local.json` with those values.
4. Run the app with:

   ```sh
   flutter run --dart-define-from-file=config/supabase.local.json
   ```

`config/supabase.local.json` is ignored by Git. The example file contains placeholders only. Compile-time defines are included in the client build, so use only Supabase's publishable key and protect database access with Row Level Security policies.

The configuration validator requires the modern `sb_publishable_` key format and rejects secret/service-role keys. Without valid defines, FitTrack still starts and prints a safe configuration diagnostic in debug mode. With valid configuration, the SDK initializes before the shell starts. A real project connection has not yet been verified.

Run `flutter pub get`, `flutter analyze`, and `flutter test` from the repository root. See [AGENTS.md](AGENTS.md), [PROJECT_SPEC.md](PROJECT_SPEC.md), [ARCHITECTURE.md](ARCHITECTURE.md), and [IMPLEMENTATION_STATUS.md](IMPLEMENTATION_STATUS.md) for project guidance and current scope.
