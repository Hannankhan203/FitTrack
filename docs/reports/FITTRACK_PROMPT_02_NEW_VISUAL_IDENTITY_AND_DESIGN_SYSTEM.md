# FitTrack Prompt 02/20 — New Visual Identity & Design System

**Date:** 2026-12-16  
**Status:** Implemented and locally verified

## Summary

Replaced the shared emerald/teal Material 3 palette with a navy/ivory base and blue, violet, and coral accents. Centralized type roles, status and surface colors, local variable-font assets, gradients, and elevation tokens. Preserved the existing light/dark preference controller, navigation, feature screens, and data/authentication behavior. This is a design foundation only; individual pages were not redesigned.

## Design decisions

- The palette keeps electric blue (`#4778E8`) as an expressive accent and uses a darker primary blue (`#315FC7`) for light-theme interactive surfaces with white text. Its calculated contrast is approximately 5.85:1. Coral uses a dark foreground; violet and semantic colors have separate foreground/container roles.
- Dark and light ColorSchemes explicitly set Material 3 interactive, surface, outline, inverse, and error roles. Semantic success/warning/info pairs remain available through `AppSemanticColors`; selected, disabled, interactive, raised, and base surfaces are available through `AppSurfaceColors`.
- Headings use Plus Jakarta Sans and UI/body/labels use Inter. Both variable font files are bundled so typography works offline; official OFL 1.1 license notices ship alongside them. Metrics use tabular figures. No runtime font download or dependency was added.
- Existing spacing and 48 px control target tokens remain. Added a 24 px hero radius and named flat/subtle/raised/overlay elevation steps. `AppGradients` defines reusable blue/violet and warm decorative accents; it is not applied over text in this foundation.
- Appearance preference selection, persistence, system appearance following, app-shell destinations, and screen layouts are unchanged.

Official font sources and licenses were checked on 2026-12-16: [Plus Jakarta Sans source](https://github.com/google/fonts/tree/main/ofl/plusjakartasans), [Plus Jakarta Sans OFL](https://github.com/google/fonts/blob/main/ofl/plusjakartasans/OFL.txt), [Inter source](https://github.com/google/fonts/tree/main/ofl/inter), [Inter metadata](https://github.com/google/fonts/blob/main/ofl/inter/METADATA.pb), and [Inter OFL](https://github.com/google/fonts/blob/main/ofl/inter/OFL.txt). Flutter typography and variable-weight support were checked against [Flutter typography docs](https://docs.flutter.dev/ui/design/text/typography) and [variable font weight behavior](https://docs.flutter.dev/release/breaking-changes/font-weight-variation). The detailed token reference is [FITTRACK_VISUAL_IDENTITY_AND_DESIGN_SYSTEM.md](../design/FITTRACK_VISUAL_IDENTITY_AND_DESIGN_SYSTEM.md).

## Files changed

- `assets/fonts/PlusJakartaSans-Variable.ttf`
- `assets/fonts/PlusJakartaSans-OFL.txt`
- `assets/fonts/Inter-Variable.ttf`
- `assets/fonts/Inter-OFL.txt`
- `pubspec.yaml`
- `lib/core/theme/app_colors.dart`
- `lib/core/theme/app_theme.dart`
- `lib/core/theme/app_semantic_colors.dart`
- `lib/core/theme/app_surface_colors.dart` (new)
- `lib/core/theme/app_typography.dart` (new)
- `lib/core/theme/app_gradients.dart` (new)
- `lib/core/constants/app_spacing.dart`
- `test/widget_test.dart`
- `docs/design/FITTRACK_VISUAL_IDENTITY_AND_DESIGN_SYSTEM.md` (new)
- `PROJECT_SPEC.md`
- `ARCHITECTURE.md`
- `IMPLEMENTATION_STATUS.md`
- `DEVELOPMENT_LOG.md`
- This report.

`pubspec.lock` and application dependencies were not changed.

## Verification

Commands were run from the FitTrack repository with the installed `C:\flutter\bin` SDK. Sandboxed Flutter/Dart attempts stalled before output; the same project-local checks completed through the normal local Windows user context. No Supabase endpoint, project, or credentials were accessed.

| Command | Result |
| --- | --- |
| `C:\flutter\bin\flutter.bat --suppress-analytics pub get --offline` | Exit 0 — dependency resolution completed; no dependency or lockfile change. |
| `C:\flutter\bin\dart.bat format` on the 8 changed Dart files | Exit 0 — 8 files checked, 0 changed in the final formatting run. |
| `C:\flutter\bin\flutter.bat --suppress-analytics test --concurrency=1 test\widget_test.dart` | Exit 0 — 9 tests passed, including theme roles, brand contrast pairs, metric figures, interpolation, and narrow 200% text layout. |
| `C:\flutter\bin\flutter.bat --suppress-analytics test --concurrency=1 test\features\cardio\presentation\cardio_section_page_test.dart` | Exit 0 — 9 tests passed. |
| `C:\flutter\bin\flutter.bat --suppress-analytics test --concurrency=1` | Exit 0 — **779 tests passed**, 0 failures. |
| `C:\flutter\bin\flutter.bat --suppress-analytics analyze` | Exit 0 — no issues found after final corrections. |
| `C:\flutter\bin\flutter.bat --suppress-analytics build web --debug` | Exit 0 — Web build succeeded. Flutter emitted Wasm dry-run compatibility warnings in the existing `image` package (`avoid_double_and_int_checks`); normal JavaScript Web compilation succeeded. |
| `C:\flutter\bin\dart.bat format --output=none --set-exit-if-changed` on the 8 changed Dart files | Exit 0 — formatted; 0 changes required. |
| `git diff --check` | Exit 0 — no whitespace errors. Git printed only line-ending normalization warnings for modified text files. |

The first full-suite attempt surfaced two Cardio widget failures. Focused diagnostics showed `TextStyle.lerp` assertions because an explicit outlined-button text style had a different `inherit` value from Flutter's Material text style. The explicit button typography override was removed; typography remains centralized in `TextTheme`. The Cardio test file then passed 9/9, and the subsequent complete suite passed 779/779. No Cardio screen code or test assertion was changed.

## Limitations

- No browser session, physical device, or visual snapshot review was performed. Contrast ratios are token-pair calculations and do not constitute a complete rendered UI accessibility audit.
- The debug Web build warns about Wasm compatibility in the existing `image` dependency; the requested normal Web build succeeded.
- No database, Storage, Supabase Auth, or account operation was performed.
