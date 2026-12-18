# FitTrack Visual Identity and Design System

**Introduced:** 2026-12-16  
**Scope:** Shared visual foundation for the approved UI redesign series. This document does not define screen-specific redesigns.

## Identity

FitTrack uses a calm, high-contrast Midnight Navy (`#101A2C`) and cool slate (`#F3F6FA`) foundation, paired with crisp white and Electric Lime (`#A3FF12`) brand accents from the FitTrack launcher icon, blue as its primary interactive color, and violet/coral as expressive accents. Light and dark Material 3 themes share the same semantic roles. Bright accent colors are not automatically treated as text colors: the theme supplies foreground pairings for primary, secondary, tertiary, and semantic surfaces. Electric Lime is reserved strictly for approved brand marks and must not be placed on light surfaces for text or thin icons.

## Color roles

Canonical definitions live in `lib/core/theme/app_colors.dart`; `AppTheme` and `AppSurfaceColors` map them into Material 3 `ColorScheme` roles without conflicting surface values. Do not define feature-local brand colors.

| Role | Light value | Dark value / use |
| --- | --- | --- |
| Canvas | `#F3F6FA` | `#101A2C` |
| Base surface / cards | `#FFFFFF` | `#162238` |
| Raised surface | `#EAEFF6` | `#1E2E4A` |
| Interactive surface | `#E8EEF7` | `#243554` |
| Primary container | `#E4ECFA` (`onPrimaryContainer`: `#1A2D50`) | `#1D2F52` (`onPrimaryContainer`: `#E6EEFF`) |
| Main text | `#101A2C` | `#F3F6FA` |
| Muted text | `#4D5B70` | `#9BA9BF` |
| Outline / variant | `#68758A` / `#CFD8E6` | `#7E8CA4` / `#2C3C59` |
| Primary interactive blue | `#315FC7` | `#9AB2FF` |
| Electric-blue accent | `#4778E8` | Use on dark surfaces or as decoration |
| Electric-lime brand token | `AppColors.electricLime` (`#A3FF12`) | Brand emblem accent only (not on light text/icons) |
| Violet accent | `#9474DB` | Primary secondary role is `#C0A9F2` |
| Coral accent | `#F28B68` | Primary tertiary role is `#FFB394` |
| Success / warning / info | Dark foreground-capable tones and pale containers | Light semantic tones and dark containers |
| Error | `#B3261E` | `#F2B8B5` |

The prompt's electric blue was retained as an accent, while interactive light-theme primary uses `#315FC7` so white foreground text reaches **5.85:1** contrast. Primary text reaches **16.06:1** on Light canvas (`#101A2C` on `#F3F6FA`) and **16.06:1** on Dark canvas (`#F3F6FA` on `#101A2C`), while muted text reaches **6.36:1** on Light canvas and **7.31:1** on Dark canvas. Dark primary, secondary, and tertiary pairings reach **7.20:1**, **7.06:1**, and **8.18:1** respectively. These are color-pair calculations, not a rendered-page accessibility audit. Use `#101A2C` dark navy text on bright coral, and do not place white text directly over electric blue, violet, electric lime, or semantic accent colors unless the foreground/background pair has been separately checked.

Semantic status values remain available as `AppSemanticColors` and align with the central palette. Prefer the provided `onSuccess`, `onWarning`, `onInfo`, and container pairs instead of guessing a foreground. Disabled and selected surface roles are in the `AppSurfaceColors` theme extension.

## Typography

- **Headings:** Plus Jakarta Sans variable font, bundled locally; display, headline, and large page titles use weight 700.
- **Body, controls, and labels:** Inter variable font, bundled locally; body text uses 400, title and label roles use 600, and bold emphasis is reserved for metrics/headings.
- **Metrics:** Inter with tabular figures to reduce perceived number movement in changing values.
- **Scale:** display 48/40/32 px, headlines 28/24/22 px, titles 20/16/14 px, body 16/14/12 px, and labels 14/12/11 px. These are theme roles, not fixed-height layout constraints.
- **Variable axes:** Plus Jakarta Sans supports `wght` 200–800. Inter supports `wght` 100–900 and `opsz` 14–32; the Inter text roles set optical size from their type size (clamped to that supported range), while selected weights use `FontWeight`. The Flutter SDK version used by this project applies `FontWeight` to the variable weight axis. No static face copies or font package are added.
- Fonts do not load from the network at runtime. Their bundled license notices are `assets/fonts/PlusJakartaSans-OFL.txt` and `assets/fonts/Inter-OFL.txt`.
- Missing glyphs use Flutter and the platform/browser's normal font fallback; a second full fallback font is not bundled. This has not been visually checked on every native platform or for scripts absent from the two families.

Official source and license references checked for this implementation:

- [Google Fonts Plus Jakarta Sans source](https://github.com/google/fonts/tree/main/ofl/plusjakartasans) and [OFL license](https://github.com/google/fonts/blob/main/ofl/plusjakartasans/OFL.txt).
- [Google Fonts Inter source](https://github.com/google/fonts/tree/main/ofl/inter), [metadata](https://github.com/google/fonts/blob/main/ofl/inter/METADATA.pb), and [OFL license](https://github.com/google/fonts/blob/main/ofl/inter/OFL.txt).
- [Flutter typography documentation](https://docs.flutter.dev/ui/design/text/typography) and [variable font weight behavior](https://docs.flutter.dev/release/breaking-changes/font-weight-variation).

Both families are distributed under SIL Open Font License 1.1. Plus Jakarta Sans supports weight 200–800. Inter supports optical-size 14–32 and weight 100–900; `AppTypography` sets Inter's optical-size axis to the type size (clamped to the supported range), while the project's Flutter 3.47.6 `FontWeight` values drive the weight axis. This behavior is supported beginning with Flutter 3.41, according to the Flutter variable-weight migration note linked above.

## Geometry, spacing, and elevation

`lib/core/constants/app_spacing.dart` remains the shared source for spacing, radii, tap targets, and content widths. Existing spacing steps are 4, 8, 16, 24, 32, and 48 px, with a 20 px card inset. Existing control, button, and card radii remain 14, 16, and 20 px; a 24 px hero radius is available for future approved screen work. Existing interactive controls retain the 48 px minimum target. `AppElevation` names flat (0), subtle (1), raised (3), and overlay (8) Material elevations. Existing cards remain flat unless a later screen design has a concrete elevation need.

## Surfaces and gradients

`AppSurfaceColors` defines canvas, base, raised, interactive, selected, disabled, and disabled-content roles for both themes. Material 3 surface-container roles are also set in the theme. `AppGradients` provides reusable blue/violet, coral/violet, and dark-brand accent gradients for future compositions. Gradients are decorative; text should use a foreground selected and contrast-checked separately.

## Iconography

FitTrack retains the existing Flutter Material Icons set. Audit found 388 `Icons.*` references in `lib/`, the five-destination shell and core actions use Material glyphs, exercise categories already map their stable data names to Material icons, and the app has no icon package, icon font, or SVG collection. The existing set covers the current functional needs, so this prompt adds no dependency, icon font, asset collection, or replacement family.

`AppIconSizes` in `lib/core/theme/app_iconography.dart` centralizes glyph sizes: small 16, standard 20, navigation 24, feature 28, empty-state 40, and illustration 48 px. These are visual glyph dimensions, not hit areas; `AppSizes.iconButton` and `AppSizes.minimumTapTarget` continue to keep interactive controls at 48 px. `FitTrackIcon` supports named size/color roles and an optional semantic label. Navigation keeps its existing outlined/filled icon pairs and visible destination labels; its glyph size is explicitly 24 px. Shared destination empty-state icons use the brand role at the same existing 24 px size.

`AppIconStyle` maps application/activity/workout roles to primary blue, nutrition to deep coral in light mode and tertiary coral in dark mode, Progress to violet, and success/warning/error/information to the corresponding semantic theme roles. Muted and disabled icons use their surface/text roles. Feature colors are not applied automatically to every icon; use them only when they communicate a role. Contrast for mapped roles is checked against base surfaces (and disabled against the disabled surface) in the focused theme test. Material's directional glyphs retain ambient text direction. Icon-only actions should continue to expose their button tooltip/semantic label; decorative icon glyphs should not duplicate nearby text.

## Shared component patterns

Reusable presentation components live in `lib/shared/widgets/`; they consume `AppTheme`, `AppTypography`, `AppIconography`, `AppSurfaceColors`, `AppSemanticColors`, and `AppSpacing` rather than defining a second token set.

| Pattern | Component | Appropriate use |
| --- | --- | --- |
| Generic surface | `AppCard` | A neutral grouping that needs a conventional Material card. It remains optional. |
| Prominent feature | `FeatureSurface` | A selected/highlighted feature where restrained emphasis is useful. Use the optional accent edge or gradient selectively; do not wrap routine sections in it. |
| Numerical metric | `MetricTile` | A caller-supplied value with label, optional unit/context, compact or prominent type, and optional semantic tone. It performs no calculations and shows no inferred trend. |
| Editorial/context | `SectionHeader` | Section/page heading with optional supporting description, contextual metadata, or a trailing action. It does not require a card. |
| Chronological record | `TimelineRow` | A dated or ordered record with a title, metadata, optional leading/trailing content, and optional tap action. Rows remain compact and unboxed. |
| Progress/status | `AppProgressIndicator` | A caller-provided fraction from 0 to 1, linear or circular. A null fraction renders “Progress unavailable,” not zero. Labels remain available to assistive technology. |
| Loading | `AppLoadingIndicator` | Inline action, section, or page-region loading with optional context. It is non-blocking and does not own request state. |
| Empty content | `DestinationEmptyState` | An unavailable/empty destination with existing message, optional heading, and an optional caller-provided action. It remains distinct from errors. |
| Interactive action | `AppActionButton` | Primary, secondary, text, or destructive action with optional leading icon, full-width layout, and a caller-controlled loading state. Busy actions disable repeat activation and announce their state. |

`AppTheme` centralizes input fills/borders/focus treatment, dialogs, bottom sheets, menus, snack bars, and progress-indicator colors. `AppActionButton` composes standard Material buttons, retaining framework enabled/disabled/pressed states, the 48 px minimum target, and central theme shapes. Components respect the active light/dark `ColorScheme` and surface extensions, wrap text rather than imposing fixed widths, and rely on text theme scaling. The 48 px interactive target remains separate from icon glyph size. Semantic wrappers describe metric values, loading context, progress availability, and tappable timeline rows; decorative children are excluded where a parent already provides a complete announcement.

Choose patterns by content: a highlight may use `FeatureSurface`; a calorie or step value uses `MetricTile`; an explanatory paragraph uses a plain `SectionHeader`/text composition; history uses `TimelineRow`; a goal fraction uses `AppProgressIndicator`; and a missing destination uses `DestinationEmptyState`. Do not put every section, history item, paragraph, or control in `AppCard`. No existing feature page was migrated to these new patterns in Prompt 04; adoption is for separately approved page work.

## Home dashboard structural composition

Home keeps one `SingleChildScrollView` owned by `HomePage`, with its existing controller, pull-to-refresh, safe outer gutters, and 840 px maximum content width. The greeting is an editorial heading rather than another card: the existing authenticated name/fallback and localized full date sit together, with the refresh action aligned alongside on wider Home content and above/beside the text on narrow content below 480 px. No new profile source or date selector is introduced.

`Daily overview` is the primary current-day anchor, presenting the same five existing snapshot metric cards directly on the Home canvas without an outer `FeatureSurface` container. Daily goals remain a distinct neutral group. Five existing feature destinations are exposed in one `Quick actions` section using their established labels and callbacks. Supporting workout, nutrition, hydration, step, and weight detail cards sit under `Today’s activity`; they form two columns at 720 px of available Home content width and otherwise remain a single vertical sequence. The unchanged weekly activity section follows the daily details. Quick actions use three columns from 760 px. These thresholds are local content-layout decisions and are independent of the shell's 840 px navigation breakpoint and the overview's existing 520 px metric breakpoint.

First-load placeholders follow the same section sequence and responsive grouping, with non-interactive neutral action placeholders. Existing partial/unavailable states, metrics, goals, destinations, and weekly chart content retain their data meanings and behavior. The page remains a single scroll surface; no live browser/device appearance or scrollbar-drag verification is claimed by this structural update.

### Home metric and activity presentation

Within the Daily overview section, the existing Workouts summary is the featured value; Calories, Water, Steps, and Latest weight use a quieter supporting group in the same original order. The featured treatment identifies the current activity count without implying a target. Supporting values retain their source labels, units and empty/unavailable copy. The workout, nutrition, hydration, step and weight detail sections use distinct content patterns: prominent current values for recorded totals, compact neutral rows for secondary context, a grouped macro strip, and goal progress only for a saved step/hydration value against an explicit target. Progress fractions are clamped for display while their accessible value labels retain the existing percentage. A missing hydration entry does not render zero progress; a saved zero step record can render zero progress against a valid target. Weight remains neutrally styled and its existing above/below-target wording is not assigned a positive/negative tone. No Home metric formulas, data providers, summaries, or weekly charts are changed.

## Application shell and navigation

The shell retains five destinations in this order: Home, Workouts, Nutrition, Progress, Profile. Below **840 logical pixels**, it presents a labeled Material 3 `NavigationBar` at the bottom. A thin outline divider separates it from content, and the surface uses the active theme. The selected item uses a filled glyph, primary accent, medium rounded indicator, and stronger label weight; unselected items use outlined glyphs and muted theme color. All five labels remain visible. The Material control retains semantic selected-state announcements, focus, and touch behavior, and handles the bottom safe area.

At widths of **840 logical pixels and above**, the bottom bar is replaced by a compact, always-labeled `NavigationRail` with an 80 px minimum width and a subtle vertical divider. The selected item uses the same filled glyph and primary-container treatment. The rail remains compact instead of taking excessive desktop width. Resizing across the breakpoint preserves the selected index and destination state.

The global app bar is compact brand chrome; destination-specific titles remain in their existing page compositions rather than being duplicated. `SectionHeader` supports title, optional subtitle, contextual metadata, leading content, and a trailing action. On narrow widths the action moves below the title. `DestinationPage` centers placeholder content at the 720 px reading width while preserving mobile gutters. Feature pages retain their own appropriate chart/data widths and existing constraints.

`AppShell` keeps all five pages mounted in the existing `IndexedStack`. Selecting a destination updates its index and the existing refresh-version signal without resetting the other pages' local scroll state. Secondary routes continue through the root Navigator and system back. The shell does not add a second scrollable: each destination owns its current scrolling boundary, and navigation remains outside that scrollable. The desktop rail uses available body height; destination safe areas and scrollables retain their existing responsibilities. Widget tests cover mobile/tablet and desktop breakpoints, state preservation, and both themes. No running browser/device inspection is claimed.

## Login and registration presentation

Login and Create Account share `AuthPageLayout`, an auth-presentation composition that leaves all field state, validation, submission, and route callbacks in the existing pages. Below 960 logical pixels it presents the FitTrack brand header, prominent page heading, and a centered form column. On wider viewports it pairs the same constrained form area with a restrained primary-container identity panel using the existing FitTrack mark and tagline. The frame caps desktop width at 1040 px and remains a single scroll surface so shorter windows and keyboard insets can scroll the complete form.

The forms keep the centralized Material input decoration, color roles, type styles, spacing, 48 px actions, autofill hints, and accessible password visibility tooltips. Login and registration retain their existing form surfaces and status notices; no independent auth palette, illustration, new input requirement, or password rule is introduced. The mobile brand header and desktop panel use theme `ColorScheme` roles so light and dark appearances remain paired. Widget coverage includes narrow and enlarged-text layouts, desktop width constraints, keyboard reachability, theme rendering, live error semantics, and password value retention. No live Chrome, physical-device, or screen-reader inspection is claimed.

## Custom artwork decision

No custom SVG was added. The reviewed icon needs are functional navigation, status, feature, and action symbols that Material Icons already cover; there is no documented identity or empty-state illustration gap that justifies new artwork or an SVG dependency. Any later custom illustration should be introduced only for a specific approved screen and carry its own source/license record.

## Theme and preference behavior

`AppTheme.light` and `AppTheme.dark` remain the only shared theme entry points. Theme extensions interpolate with Material theme transitions. Existing appearance selection, persistence, system-following behavior, and application startup are unchanged. This prompt changes the token/font foundation only; it does not redesign any individual screen, alter navigation, or change data/authentication behavior.

