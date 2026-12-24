# FitTrack

FitTrack is a Flutter application for personal fitness, workout, and nutrition tracking. The current application includes a five-destination shell, Supabase email/password registration and login, session management, password recovery/update screens, editable account display name, and owner-scoped fitness tracking features. Account export and a trusted-server account deletion workflow exist in source, but remain undeployed and unverified against a live project.

## Technology

- Flutter 3.47.6 / Dart 3.13.5
- Material 3 light and dark themes using FitTrack's Midnight Navy (`#101A2C`), cool slate (`#F3F6FA`), primary blue (`#315FC7`), violet/coral accents, and Electric Lime (`#A3FF12`) brand tokens with bundled Plus Jakarta Sans and Inter variable fonts
- Branded Android, iOS, and Web launcher icons, native splash/launch themes, and PWA manifest metadata
- Supabase Flutter SDK for the approved client foundation

## Local Supabase configuration

FitTrack loads Supabase client settings from Dart compile-time defines supplied via `--dart-define-from-file` before initializing Supabase. The legacy bundled `config/supabase.local.json` asset has been removed from `pubspec.yaml` and is no longer read by the application.

Two redacted templates are tracked under `config/`:
- `config/supabase.chrome.local.json.example` — copy to Git-ignored `config/supabase.chrome.local.json` for local Chrome development (`SITE_URL` and `LOCAL_WEB_CALLBACK_URL` on `http://localhost:5000`, `AUTH_CALLBACK_MODE`: `pkce`).
- `config/supabase.android.release.json.example` — copy to Git-ignored `config/supabase.android.release.json` for Android release builds (`MOBILE_APP_CALLBACK_URL`: `com.example.fittrack://auth-callback`, `AUTH_CALLBACK_MODE`: `pkce`, omitting Chrome dev URLs and `SITE_URL`).

Supported string fields:
- `SUPABASE_URL` (required) — HTTPS project root URL (loopback HTTP allowed only in non-release builds)
- `SUPABASE_PUBLISHABLE_KEY` (required) — public `sb_publishable_...` client key
- `SITE_URL` (required except native release builds with empty `WEB_AUTH_CALLBACK_URL`, empty `LOCAL_WEB_CALLBACK_URL`, and valid registered `MOBILE_APP_CALLBACK_URL`) — canonical HTTPS Auth site origin (loopback HTTP allowed only in non-release builds)
- `WEB_AUTH_CALLBACK_URL` (required for release Web builds) — deployed HTTPS callback URL matching the `SITE_URL` origin (e.g. `https://<WEB_ORIGIN>/auth/callback`)
- `LOCAL_WEB_CALLBACK_URL` (optional, non-release only) — fixed loopback HTTP callback URL for local Flutter Web development (rejected in release builds)
- `MOBILE_APP_CALLBACK_URL` (optional) — FitTrack's explicitly registered native callback URI (`com.example.fittrack://auth-callback` during interim development)
- `AUTH_CALLBACK_MODE` (optional, defaults to `pkce`) — only `pkce` is enabled in this build, and `SupabaseInitializer` explicitly configures `FlutterAuthClientOptions(authFlowType: AuthFlowType.pkce, ...)`

The legacy `REDIRECT_URL` field is deprecated and rejected with a sanitized configuration error so it cannot silently control runtime redirects. The profile files are ignored by Git. The Supabase Flutter SDK does not accept a separate `siteUrl` initialization option.

Compile-time defines are embedded into the compiled application and are inspectable by users—never treat them as secret storage. Use only the public publishable client key; never place a Supabase Secret key, service-role key, database password, or other privileged value in these profiles. The root `.env` / `.env.example` file is **not** read by application startup.

For local Flutter Web development, run Chrome on port `5000` with the Chrome profile:

```powershell
flutter run -d chrome --web-port=5000 --dart-define-from-file=config/supabase.chrome.local.json
```

For signed Android release builds, supply the Android release profile explicitly:

```powershell
flutter build apk --release --dart-define-from-file=config/supabase.android.release.json
```

Startup awaits compile-time configuration loading and validation before `Supabase.initialize`, repository construction, and the authentication gate. Missing defines, unsupported keys, missing required values, and invalid URL/key/site/callback values produce sanitized setup messages. Signup and password recovery both resolve explicit platform-appropriate redirects and fail closed if unavailable; callback detection validates scheme, host, normalized port, normalized path, and recognized auth parameters while ignoring Flutter hash routes (`/#/route`).

Account deletion requires migration 014 and deployment of the trusted `delete-account` Edge Function; never put a service-role key in the Flutter client.

## Web authentication hosting and `/auth/callback`

No Web hosting provider is configured in this repository yet (no `firebase.json`, `vercel.json`, `netlify.toml`, `wrangler.toml`, `_redirects`, or GitHub Pages workflow is present). Provider-specific rewrite rules are therefore **blocked** until a hosting provider and production HTTPS domain (`<WEB_ORIGIN>`) are selected.

### Production deployment requirements (pending owner inputs)

- Supply the real HTTPS origin `<WEB_ORIGIN>` (never use `localhost` in production).
- Set `SITE_URL` to `https://<WEB_ORIGIN>` and `WEB_AUTH_CALLBACK_URL` to `https://<WEB_ORIGIN>/auth/callback` in the build/deployment configuration (do not commit secrets to Git).
- Configure the selected hosting provider with an SPA **rewrite** (not an HTTP redirect, so origin, path, query parameters, and fragments remain intact) serving `/index.html` for `/auth/callback` and direct refreshes.
- Do not let the rewrite swallow static assets (`/assets/*`, `/icons/*`, `/canvaskit/*`, `/main.dart.js`, `/flutter_bootstrap.js`, `/manifest.json`), API/function routes, or future `/.well-known/*` verification files.
- Add the exact `https://<WEB_ORIGIN>/auth/callback` URL to the Supabase Dashboard Auth Redirect URL allowlist (and align the Site URL during Prompt 06).
- Recommended HTTP response headers for `/auth/callback`: `Referrer-Policy: no-referrer`, `X-Content-Type-Options: nosniff`, `X-Frame-Options: DENY` (or CSP `frame-ancestors 'none'`), and `Cache-Control: no-store`.

### Static cross-device fallback page

`web/auth-callback-fallback.html` is a self-contained, zero-script static fallback page for browsers where Flutter cannot load (also linked from `<noscript>` in `web/index.html`). It contains no Supabase credentials, never inspects or exchanges auth parameters, never claims verification succeeded, and links back to `/`. It is intentionally **not** placed at `web/auth/callback/index.html` so static file resolution never shadows live Flutter Web PKCE callback processing on `/auth/callback`.

### Local development and cross-device PKCE limitations

- Keep `LOCAL_WEB_CALLBACK_URL` explicitly configured and start Chrome with the matching `--web-port=<LOCAL_WEB_PORT>`. Opening a callback targeting a different loopback port triggers Prompt 04's recoverable port-mismatch notice without attempting code exchange.
- Same-device email verification can complete when the original browser/device still holds the PKCE verifier. Opening a verification link on another device may not complete the original PKCE exchange; users may need to return to the original device or try signing in directly.
- Cross-device password recovery is **not supported** under the current PKCE-only build (`AUTH_CALLBACK_MODE=pkce`). A `token_hash` recovery flow has not been implemented and requires a separate architecture approval.

Run `flutter pub get`, `flutter analyze`, and `flutter test` from the repository root. The source-only staging inventory and ordered runbook are in [Phase 15 Prompt 05](docs/reports/phase-15-prompt-05.md); they have not been executed against a project. See [AGENTS.md](AGENTS.md), [PROJECT_SPEC.md](PROJECT_SPEC.md), [ARCHITECTURE.md](ARCHITECTURE.md), and [IMPLEMENTATION_STATUS.md](IMPLEMENTATION_STATUS.md) for project guidance and current scope.
