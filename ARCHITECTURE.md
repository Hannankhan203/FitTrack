# Architecture

## Folder structure

```text
lib/
  main.dart                    Startup entry point
  app/                         App root, product configuration, and shell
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
      domain/                   Auth repository and registration results
      presentation/             Sign-up page and repository scope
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

`main()` initializes Flutter bindings and installs `AppErrorHandler`, reads `SupabaseConfig` from compile-time defines, then calls `SupabaseInitializer`. Valid settings initialize the official SDK and produce a client-backed `AuthRepository`. Missing, invalid, or failed initialization is reported with a sanitized debug diagnostic; startup continues into `FitTrackApp` and the existing `AppShell`. `FitTrackApp` wraps `MaterialApp` in `AuthRepositoryScope`, so both shell pages and pushed routes inherit the optional repository. UI code does not read the global Supabase singleton.

## Theme architecture

`AppColors` owns palette values; `AppTheme` builds both themes and centralizes component defaults. Widgets should use `Theme.of(context)` and shared design tokens rather than define app-wide colors or sizing ad hoc.

## Navigation

`AppShell` uses Flutter's built-in `NavigationBar` with five destinations in order: Home, Workouts, Nutrition, Progress, and Profile. A local selected index drives an `IndexedStack`, which keeps each destination widget mounted while another tab is selected. The shell owns the common app bar and navigation; destination pages share a responsive content layout and branded empty-state card. No third-party router or global navigation state is used.

## Supabase and authentication boundary

`SupabaseConfig` reads `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY` via `String.fromEnvironment`, validates the modern publishable key format and URL, and redacts its string representation. `SupabaseInitializer` wraps SDK startup and accepts an injected client factory for tests. It returns typed success/unavailable results and safe setup errors rather than leaking SDK exception text. `AuthRepository` is a domain interface; `SupabaseAuthRepository` implements it using the SDK and returns typed registration success/failure variants. It normalizes email/name, submits `full_name` metadata, distinguishes a returned session from email-confirmation-required signup, and maps SDK failures to sanitized app errors. `AuthRepositoryScope` makes the optional repository available without a global. Login and other account operations remain deferred.

The `SignUpPage` owns form controllers, validation, loading and feedback states. It depends only on `AuthRepository` and remains testable with a fake; it has no Supabase SDK dependency. The Profile destination opens it using Flutter's built-in `MaterialPageRoute`.

For local development, copy `config/supabase.example.json` to the Git-ignored `config/supabase.local.json`, replace placeholders with a Project URL and publishable key, then run with `--dart-define-from-file=config/supabase.local.json`. Never use a secret/service-role key in the client. RLS is required before accessing user data.
