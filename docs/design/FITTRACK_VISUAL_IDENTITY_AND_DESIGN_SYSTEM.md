# FitTrack Visual Identity and Design System

**Introduced:** 2026-12-16  
**Scope:** Shared visual foundation for the approved UI redesign series. This document does not define screen-specific redesigns.

## Identity

FitTrack uses a calm, high-contrast midnight navy and warm ivory foundation, with blue as its primary interactive color and violet/coral as expressive accents. Light and dark Material 3 themes share the same semantic roles. Bright accent colors are not automatically treated as text colors: the theme supplies foreground pairings for primary, secondary, tertiary, and semantic surfaces.

## Color roles

Canonical definitions live in `lib/core/theme/app_colors.dart`; `AppTheme` maps them into Material 3 `ColorScheme` roles. Do not define feature-local brand colors.

| Role | Light value | Dark value / use |
| --- | --- | --- |
| Midnight canvas | `#F7F5F0` | `#101A2C` |
| Base surface | `#FFFEFB` | `#17243A` |
| Raised surface | `#F1EFEA` | `#202E47` |
| Main text | `#142033` | `#F3F5FA` |
| Muted text | `#596678` | `#AAB4C3` |
| Primary interactive blue | `#315FC7` | `#9AB2FF` |
| Electric-blue accent | `#4778E8` | Use on dark surfaces or as decoration |
| Violet accent | `#9474DB` | Primary secondary role is `#C0A9F2` |
| Coral accent | `#F28B68` | Primary tertiary role is `#FFB394` |
| Success / warning / info | Dark foreground-capable tones and pale containers | Light semantic tones and dark containers |
| Error | `#B3261E` | `#F2B8B5` |

The prompt's electric blue was retained as an accent, while interactive light-theme primary uses the slightly deeper `#315FC7` so white foreground text reaches approximately **5.85:1** contrast. Dark primary, secondary, and tertiary pairings are approximately **7.20:1**, **7.06:1**, and **8.18:1** respectively. The main muted text against ivory is approximately **5.36:1**. These are color-pair calculations, not a rendered-page accessibility audit. Use dark navy text on bright coral, and do not place white text directly over electric blue, violet, or semantic accent colors unless the foreground/background pair has been separately checked.

Semantic status values remain available as `AppSemanticColors` and align with the central palette. Prefer the provided `onSuccess`, `onWarning`, `onInfo`, and container pairs instead of guessing a foreground. Disabled and selected surface roles are in the `AppSurfaceColors` theme extension.

## Typography

- **Headings:** Plus Jakarta Sans variable font, bundled locally.
- **Body, controls, and labels:** Inter variable font, bundled locally.
- **Metrics:** Inter with tabular figures to reduce perceived number movement in changing values.
- **Scale:** the complete Material 3 display/headline/title/body/label hierarchy is explicitly defined in `AppTypography`.
- Fonts do not load from the network at runtime. Their bundled license notices are `assets/fonts/PlusJakartaSans-OFL.txt` and `assets/fonts/Inter-OFL.txt`.

Official source and license references checked for this implementation:

- [Google Fonts Plus Jakarta Sans source](https://github.com/google/fonts/tree/main/ofl/plusjakartasans) and [OFL license](https://github.com/google/fonts/blob/main/ofl/plusjakartasans/OFL.txt).
- [Google Fonts Inter source](https://github.com/google/fonts/tree/main/ofl/inter), [metadata](https://github.com/google/fonts/blob/main/ofl/inter/METADATA.pb), and [OFL license](https://github.com/google/fonts/blob/main/ofl/inter/OFL.txt).
- [Flutter typography documentation](https://docs.flutter.dev/ui/design/text/typography) and [variable font weight behavior](https://docs.flutter.dev/release/breaking-changes/font-weight-variation).

Both families are distributed under SIL Open Font License 1.1. The Inter asset is the optical-size/weight variable font; Plus Jakarta Sans is the weight-variable font. Their upstream sources list the respective variable axes. Current `FontWeight` values use the font's variable weight axis; app code may add explicit optical-size variations if a later screen-specific need is established.

## Geometry, spacing, and elevation

`lib/core/constants/app_spacing.dart` remains the shared source for spacing, radii, tap targets, and content widths. Existing spacing steps are 4, 8, 16, 24, 32, and 48 px, with a 20 px card inset. Existing control, button, and card radii remain 14, 16, and 20 px; a 24 px hero radius is available for future approved screen work. Existing interactive controls retain the 48 px minimum target. `AppElevation` names flat (0), subtle (1), raised (3), and overlay (8) Material elevations. Existing cards remain flat unless a later screen design has a concrete elevation need.

## Surfaces and gradients

`AppSurfaceColors` defines canvas, base, raised, interactive, selected, disabled, and disabled-content roles for both themes. Material 3 surface-container roles are also set in the theme. `AppGradients` provides reusable blue/violet, coral/violet, and dark-brand accent gradients for future compositions. Gradients are decorative; text should use a foreground selected and contrast-checked separately.

## Theme and preference behavior

`AppTheme.light` and `AppTheme.dark` remain the only shared theme entry points. Theme extensions interpolate with Material theme transitions. Existing appearance selection, persistence, system-following behavior, and application startup are unchanged. This prompt changes the token/font foundation only; it does not redesign any individual screen, alter navigation, or change data/authentication behavior.

