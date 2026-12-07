# FitTrack development instructions

## Technology

- Build with Flutter and Dart only. Preserve compatibility with Flutter 3.47.6 and Dart 3.13.5.
- Use Material 3 and the centralized theme. Add dependencies only when a concrete approved requirement needs them.
- Do not change Android identifiers, permissions, or platform configuration without a demonstrated need.

## Coding and architecture

- Keep widgets focused and reasonably small. Prefer immutable widgets and local state where appropriate; do not add a state-management framework without a demonstrated need.
- Keep presentation, domain, and data responsibilities separate as features grow. Avoid abstractions that have no current use.
- Put shared UI in `lib/shared/widgets/`, design tokens and theme in `lib/core/`, and feature code under `lib/features/<feature>/`.
- Avoid global mutable state. Document architectural entry points and keep behavior within the user's currently approved scope.
- Supabase may be used when explicitly approved. Use client-side publishable keys from compile-time configuration, never request or use a service-role key, never log credentials, and do not commit local secrets.
- Do not implement authentication flows or fitness functionality until each is explicitly approved.

## Verification and tests

- For implementation changes, run `flutter pub get`, `flutter analyze`, and `flutter test` when available. Fix issues introduced by the change and report exact results.
- Add or update focused tests for changed behavior. Do not claim platform build verification unless that build ran.
- Include relevant navigation, theme, accessibility, and narrow-layout behavior in widget tests when those areas change.

## Git safety

- Inspect `git status` before editing. Preserve user changes; do not reset, clean, overwrite unrelated work, or modify Git history.
- Do not commit unless explicitly requested.

## Documentation

- Keep `PROJECT_SPEC.md`, `ARCHITECTURE.md`, `IMPLEMENTATION_STATUS.md`, and `DEVELOPMENT_LOG.md` aligned with implemented behavior.
- Add a dated entry to `DEVELOPMENT_LOG.md` and a detailed prompt report under `docs/reports/` for each implementation prompt.
- Update `ARCHITECTURE.md` whenever startup, navigation, or layer structure materially changes.
