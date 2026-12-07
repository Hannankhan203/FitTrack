# Architecture

## Folder structure

```text
lib/
  main.dart                    Startup entry point
  app/                         App startup composition, root, and shell
    presentation/              Persistent application navigation shell
  core/
    constants/                 Shared design tokens
    config/                    Compile-time Supabase configuration
    errors/                    Flutter and Supabase setup errors
    services/                  Supabase initialization boundary
    theme/                     Brand palette and Material 3 themes
  features/
    auth/
      data/                     Supabase Auth repository adapter
      domain/                   Auth repository, session state, and results
      presentation/             Login/sign-up pages, auth gate scope
    home/presentation/         Minimal foundation entry screen
    workouts/presentation/     Workout destination empty state
    nutrition/presentation/    Nutrition destination empty state
    progress/presentation/     Progress destination empty state
    profile/presentation/      Profile destination empty state
  shared/widgets/              Reusable app-level UI components
config/                         Placeholder and ignored local define files
```

Feature directories are added when a feature is implemented. Within a feature, keep presentation, domain, and data code distinct as complexity warrants; do not create empty layers just to satisfy a pattern.

## Responsibilities

- **Presentation:** Flutter widgets and interaction state for a feature.
- **Domain:** Feature rules and models, introduced when behavior requires them.
- **Data:** Persistence and service adapters, introduced with approved data sources.
- **Core:** Cross-feature configuration, design tokens, theme, and error foundations.
- **Shared:** Reusable presentation components without feature-specific business rules.

## Startup flow

`main()` initializes Flutter bindings and installs `AppErrorHandler`, reads `SupabaseConfig` from compile-time defines, then calls `SupabaseInitializer`. `app/auth_startup.dart` maps successful initialization to `SupabaseAuthRepository`; invalid or missing settings produce an unavailable repository. `FitTrackApp` owns one `AuthSessionController`, subscribes to repository auth changes, and restores the existing SDK session before the gate selects a screen. The controller and optional repository are injected through `AuthRepositoryScope` above `MaterialApp`; UI code does not read Supabase globals or SDK types.

## Theme architecture

`AppColors` owns palette values; `AppTheme` builds both themes and centralizes component defaults. Widgets should use `Theme.of(context)` and shared design tokens rather than define app-wide colors or sizing ad hoc.

## Navigation

`_AuthGate` shows a loading state until session restoration completes, then renders `AppShell` only for authenticated state. Unauthenticated and unavailable states show `LoginPage`, where registration remains accessible. `AppShell` uses Flutter's built-in `NavigationBar` with five destinations in order: Home, Workouts, Nutrition, Progress, and Profile. A local selected index drives an `IndexedStack`, which keeps each destination widget mounted while another tab is selected. Sign-out changes the same centralized state and removes the shell. No third-party router or global navigation state is used.

## Supabase and authentication boundary

`SupabaseConfig` reads `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY`, and optional `SUPABASE_AUTH_REDIRECT_URI` via matching `String.fromEnvironment` names, validates a root project URL, the modern publishable-key structure, and safe callback URI shape, and redacts its string representation. Login and registration do not depend on the optional recovery redirect; password recovery does. `AuthRepository` defines registration, sign-in/out, session restoration, recovery email, recovery-only password update, account metadata read/update, and app-owned auth-state events. `SupabaseAuthRepository` maps SDK sessions and failures to app-owned types; error text and credentials never reach widgets. `AuthSessionController` owns one subscription, protects restoration from stale asynchronous results, and distinguishes `passwordRecovery` from ordinary authenticated sessions. Only a recovery event with a live session reaches the password update form. The selected redirect URI must be added to Supabase Authentication → URL Configuration → Redirect URLs and matched by platform callback handling; no URI or scheme is assumed. Email-confirmation signup remains unauthenticated when Supabase returns no session.

`LoginPage`, `ForgotPasswordPage`, `PasswordUpdatePage`, and `SignUpPage` own their form controllers, validation, loading, and feedback states. Recovery requests use generic success text and require the configured redirect. Profile reads email and `full_name` from the current Supabase user metadata and updates only that display-name field. Profile offers confirmation-gated sign-out; failed sign-out leaves the shell available. Account deletion is deliberately not exposed in the client: it needs a trusted Edge Function or backend using server-held privileged credentials.

For local development, copy `config/supabase.example.json` to the Git-ignored `config/supabase.local.json`, replace placeholders with a Project URL and publishable key, then run with `--dart-define-from-file=config/supabase.local.json`. Never use a secret/service-role key in the client. RLS is required before accessing user data.
