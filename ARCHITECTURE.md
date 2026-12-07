# Architecture

## Folder structure

```text
lib/
  app/                         App root, product configuration, and shell
    presentation/              Persistent application navigation shell
  core/
    constants/                 Shared design tokens
    errors/                    Top-level Flutter error hook
    theme/                     Brand palette and Material 3 themes
  features/
    home/presentation/         Minimal foundation entry screen
    workouts/presentation/     Workout destination empty state
    nutrition/presentation/    Nutrition destination empty state
    progress/presentation/     Progress destination empty state
    profile/presentation/      Profile destination empty state
  shared/widgets/              Reusable app-level UI components
  main.dart                    Startup entry point
```

Feature directories are added when a feature is implemented. Within a feature, keep presentation, domain, and data code distinct as complexity warrants; do not create empty layers just to satisfy a pattern.

## Responsibilities

- **Presentation:** Flutter widgets and interaction state for a feature.
- **Domain:** Feature rules and models, introduced when behavior requires them.
- **Data:** Persistence and service adapters, introduced with approved data sources.
- **Core:** Cross-feature configuration, design tokens, theme, and error foundations.
- **Shared:** Reusable presentation components without feature-specific business rules.

## Startup flow

`main()` initializes Flutter bindings, installs `AppErrorHandler`, then runs `FitTrackApp`. The app root configures the title and system-aware light/dark Material 3 themes, and opens `AppShell`.

## Theme architecture

`AppColors` owns palette values; `AppTheme` builds both themes and centralizes component defaults. Widgets should use `Theme.of(context)` and shared design tokens rather than define app-wide colors or sizing ad hoc.

## Navigation

`AppShell` uses Flutter's built-in `NavigationBar` with five destinations in order: Home, Workouts, Nutrition, Progress, and Profile. A local selected index drives an `IndexedStack`, which keeps each destination widget mounted while another tab is selected. The shell owns the common app bar and navigation; destination pages share a responsive content layout and branded empty-state card. No third-party router or global navigation state is used.
