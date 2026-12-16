# FitTrack Prompt 01/20 — Existing UI Inventory & Redesign Specification

**Inspection date:** 2026-12-16
**Task type:** Read-only source and documentation inspection
**Status:** Inventory and specification complete. No redesign implementation performed.

## 1. Executive summary

FitTrack is a Flutter application organized by feature and divided into presentation, domain, and data responsibilities. Its startup composes repositories and authentication once, then presents an authenticated completion gate and a persistent five-destination `IndexedStack` shell. The current interface uses Material 3, a centrally defined emerald/teal and neutral palette, light/dark themes, spacing and geometry tokens, and a small set of shared widgets. Screen-specific layouts remain deliberately feature-owned. Most charts are custom `CustomPainter` implementations; the UI uses Material icons and does not currently bundle a custom font or illustration set.

The actual source and prior implementation reports show that substantial responsive, accessibility, error-state, and theme work is already in place. This is a strong functional baseline, but it is not the final visual direction for the separately approved redesign. The largest source-supported opportunity is differentiation of hierarchy and presentation: many data-heavy destinations use vertical card/section patterns, while Workouts, Nutrition, and Progress contain dense but valuable workflows. The candidate navy/ivory/blue/violet/coral direction requires explicit token, typography, and asset decisions before implementation. No screenshot or live FitTrack browser/device render was available; therefore visual impressions below are distinguished from source facts.

**Recommendation:** use Prompt 02 to decide and implement the new visual identity and design-system foundation only. Do not begin individual screen redesign until tokens, fonts, icon approach, semantic status rules, responsive navigation policy, and migration compatibility have been reviewed.

## 2. Repository and architecture inventory

### Technology and dependencies

- `pubspec.yaml` constrains Dart with `sdk: ^3.13.5`; `PROJECT_SPEC.md` documents Flutter 3.47.6 and Dart 3.13.5. This is project documentation/constraint evidence; this read-only task did not independently establish the active SDK executable version.
- Flutter Material 3 is enabled and `AppTheme` sets `useMaterial3: true`.
- Direct application dependencies are `supabase_flutter`, `image_picker`, `shared_preferences`, `archive`, `share_plus`, `image`, and `flutter_secure_storage`. Tests use `flutter_test`; static rules use `flutter_lints`.
- `pubspec.yaml` bundles Material Icons and the root `.env` asset. No application `fonts/` or illustration/SVG asset tree was found in the repository inventory. The `.env` contents are private and were not read or included in this report.
- No dedicated chart library was found in `pubspec.yaml`. Nutrition, weight, progress, and workout summary charts use custom Flutter painting/widgets (for example, `nutrition_progress_section.dart`, `weight_progress_chart.dart`, `progress_page.dart`, and `workout_logging_page.dart`).
- Icons are from Flutter Material `Icons`; the exercise category icon mapping is centralized in `exercise_category_icons.dart`. No separate icon package is declared.

### Directory and layer structure

- `lib/main.dart`: Flutter binding, error hooks, environment loading and startup composition.
- `lib/app/`: app configuration, auth startup composition, root `FitTrackApp`, and `presentation/app_shell.dart`.
- `lib/core/`: validated Supabase configuration, initialization/error handling, safe integer constants, centralized palette/theme/semantic colors, and spacing/size/radius tokens.
- `lib/shared/widgets/`: reusable `AppCard`, `SectionHeader`, `DestinationPage`, and `DestinationEmptyState`.
- `lib/features/<feature>/data/`: repository adapters, gateways, bundled catalogs, and persistence details.
- `lib/features/<feature>/domain/`: data contracts, validated models, calculations, and repository interfaces.
- `lib/features/<feature>/presentation/`: screens, feature-local visual components, scopes, forms, dialogs, chart painters, and interaction state.
- `test/`: unit, widget, schema-contract, startup, and feature regression tests. Feature coverage is distributed by feature rather than generated from the UI.
- `supabase/`: ordered SQL migration sources and Edge Function sources. These were not executed or changed as part of this inspection.

### Startup, providers, and navigation

`main()` calls `startFitTrack()`. It ensures Flutter initialization, installs app-level error hooks, awaits the root `.env` loader, then initializes Supabase and builds the configured repositories. If initialization is unavailable, startup composes safe unavailable repository implementations and reports a sanitized setup category in debug mode. `FitTrackApp` installs auth/profile/feature scopes and restores appearance and notification preferences before or alongside the auth gate as implemented. This work did not change startup.

`AppShell` owns the five required destinations—Home, Workouts, Nutrition, Progress, and Profile—in a bottom Material 3 `NavigationBar` and retains their state in one `IndexedStack`. Tab reactivation and app-resume refresh signals are delivered to feature pages. Feature details and forms generally use `Navigator` with `MaterialPageRoute`; they do not create additional shell destinations. Workouts uses three in-page sections (Library, Log Workout, Templates), Nutrition uses Overview/Foods/Meals in an `IndexedStack`, and Progress offers an in-page Sections menu/anchors. Profile links to dedicated goals, settings, and weight routes.

This architecture protects current navigation/state behavior. A future desktop rail or changed shell composition would be an explicit design decision requiring responsive-navigation tests; it is not a prerequisite or an assumption.

## 3. Complete screen and route inventory

The following inventory was cross-checked against the current `lib/features/*/presentation/` file listing, route/navigation references, and the previous six UI implementation reports. Scope/view files are listed with their screens so secondary routes are not mistaken for new bottom-navigation destinations.

| Area / screen or route | Current source files | Current responsibility and important behavior |
|---|---|---|
| Authentication: Login | `features/auth/presentation/login_page.dart`, `auth_brand_header.dart` | Email/password sign-in, validation, password visibility, forgot-password/sign-up navigation, loading and sanitized status notices. |
| Authentication: Create Account | `features/auth/presentation/sign_up_page.dart`, `auth_brand_header.dart` | Name/email/password/confirmation validation, duplicate-submit protection, confirmation-email success, configured signup callback, return-to-login navigation. |
| Authentication: recovery, password update/change | `features/auth/presentation/forgot_password_page.dart`, `password_update_page.dart`, `change_password_page.dart` | Recovery request, callback/recovery state, password update and signed-in password change flows, validation and safe unavailable/error states. |
| Authentication composition | `features/auth/presentation/auth_repository_scope.dart`, `app/auth_startup.dart`, `app/fit_track_app.dart` | Injects the current Auth repository/session state and selects login, recovery, onboarding, or app shell. |
| Home: daily dashboard | `features/home/presentation/home_page.dart`, `home_dashboard_content.dart`, `home_dashboard_repository_scope.dart` | Greeting/date, daily overview and goal state, feature summaries/shortcuts, loading/error/retry and pull-to-refresh; source tests cover account-switch and scroll retention. |
| Home: weekly activity | `features/home/presentation/home_dashboard_weekly_section.dart` | Training/cardio, Nutrition, Hydration, Steps, Weight metrics and data-driven weekly charts; incomplete/unavailable data remains distinct. |
| Workouts: Library | `features/workouts/presentation/workouts_page.dart`, `exercise_library_filter.dart`, `exercise_category_icons.dart`, `exercise_repository_scope.dart` | Offline built-in catalog, custom exercises, search/category filters, add-exercise route, exercise-card details callback. |
| Workouts: Exercise details and custom exercise form | `features/workouts/presentation/exercise_details_page.dart`, `exercise_form_page.dart` | Repository-backed instructions/muscles/equipment details, owner-scoped custom edit/delete, validated custom exercise form. |
| Workouts: Log Workout / Today’s Activity | `features/workouts/presentation/workout_logging_page.dart` | Manual strength and cardio logging, explicit set entries, activity summary and daily/weekly visualizations; it is a manual logging flow, not an active timer workout. |
| Workouts: Templates | `features/workouts/presentation/workout_templates_page.dart`, `workout_session_navigation.dart` | Template list/editor, ordering/duplicate/delete confirmation, and “Log from Template” manual entry route. |
| Workouts: active/history/detail routes | `features/workouts/presentation/active_workout_page.dart`, `workout_history_page.dart` | Existing session/history detail and session-management routes; availability and logging semantics remain governed by current repositories. No new live start/resume behavior is specified by this redesign. |
| Nutrition: section shell | `features/nutrition/presentation/nutrition_page.dart`, `food_repository_scope.dart` | In-page Overview/Foods/Meals selection using retained section state; shares selected date among relevant screens. |
| Nutrition: Overview and Meals | `features/nutrition/presentation/daily_nutrition_dashboard_page.dart`, `daily_meals_page.dart`, `meal_entry_form_page.dart`, `nutrition_goals_page.dart` | Daily calories/macros versus configured goals, meal-type summaries, localized date navigation, meal snapshots, edit/delete confirmation, daily nutrition goal management. |
| Nutrition: Food Library/detail/custom food | `features/nutrition/presentation/nutrition_page.dart`, `food_detail_page.dart`, `custom_food_form_page.dart` | Built-in/custom food source views, search/paging, food details and portion logging, custom food CRUD. |
| Nutrition: history/trends | `features/nutrition/presentation/nutrition_progress_section.dart` | Nutrition trend chart and goal/meal summaries where embedded from Progress. Uses existing stored meal snapshot history. |
| Progress: overview and section navigation | `features/progress/presentation/progress_page.dart`, `weekly_progress_section.dart` | Long-form analytics page with date/range selection, section navigation, summary, charts, history, and refresh/loading/empty/error states. |
| Progress: goal completion and activity history | `features/progress/presentation/progress_goal_completion_section.dart`, `progress_activity_history_section.dart` | Configured-goal completion and unified activity timeline with category/date filtering and detail navigation. |
| Progress: daily activity and domain analytics | `features/progress/presentation/progress_page.dart`, `nutrition_progress_section.dart`, `weekly_progress_section.dart` | Workout/cardio, daily steps, hydration, nutrition, weight/BMI, and related historical analytics; data gaps and partial history are surfaced rather than fabricated. |
| Progress photos: section, upload, gallery, details, comparison | `features/progress_photos/presentation/progress_photo_section.dart`, `progress_photo_upload_page.dart`, `progress_photo_history_page.dart`, `progress_photo_detail_page.dart`, `progress_photo_comparison_page.dart`, `progress_photo_picker.dart`, `progress_photo_url_cache.dart`, `progress_photo_repository_scope.dart` | Private photo upload, history/gallery, metadata edit/delete, same-owner chronological comparison, image cache, and privacy/recovery states. |
| Profile and onboarding | `features/profile/presentation/profile_page.dart`, `profile_completion_gate.dart`, `profile_onboarding_page.dart`, `profile_repository_scope.dart` | Signed-in user identity, personal/fitness fields, edit/save behavior, first-time onboarding gate, account/session actions. |
| Fitness Goals and Targets | `features/profile/presentation/fitness_goals_page.dart` | Fitness goal category, weight and manual calorie/macronutrient targets; separate from Daily Nutrition Goals. |
| Settings and privacy information | `features/settings/presentation/settings_page.dart`, `appearance_preference_panel.dart`, `notification_preferences_panel.dart`, `privacy_information_page.dart`, associated controller/scopes | System/light/dark appearance preference, reminder preferences, privacy/storage disclosures, navigation to existing profile controls. |
| Account data/export/deletion | `features/account_data/presentation/personal_data_page.dart`, `personal_data_archive_sharer.dart`, `personal_data_repository_scope.dart` | Personal data export and separately gated account-deletion workflow, with confirmation and backend availability boundaries. |
| Cardio activity/history | `features/cardio/presentation/cardio_section_page.dart`, `cardio_activity_form_page.dart`, `cardio_activity_details_page.dart`, `cardio_repository_scope.dart` | Cardio history, filters/paging, form, details/edit/delete confirmation, unavailable/retry states. Linked from Workouts/Progress without changing shell destinations. |
| Hydration and history | `features/hydration/presentation/hydration_page.dart`, `hydration_history_page.dart`, `hydration_repository_scope.dart` | Daily water entry/goal/date management, history browsing, empty/loading/error/retry, entry actions. |
| Daily Steps and history | `features/steps/presentation/daily_steps_page.dart`, `daily_steps_history_page.dart`, `daily_steps_record_form_page.dart`, `step_record_details_page.dart`, `step_goal_form_page.dart`, `step_formatters.dart`, `daily_steps_repository_scope.dart` | Manual daily step records, goals, historical filters, detail/edit/delete confirmation, explicit source labels and zero-vs-missing semantics. |
| Weight Management and history | `features/weight/presentation/weight_management_page.dart`, `weight_history_page.dart`, `weight_record_form_page.dart`, `weight_goal_form_page.dart`, `weight_progress_chart.dart`, `weight_progress_summary_card.dart`, `bmi_range_indicator.dart`, `weight_repository_scope.dart` | Weight records/goals, history, charts, BMI display/interpretation and forms, including explicit missing or ineligible states. |

Dialog and interaction implementations are mostly colocated as private widgets/helpers in these feature presentation files. They include confirmation dialogs, date pickers, entry/goal dialogs, exercise/set selectors, delete/edit dialogs, and photo metadata controls. This is an existing convention; the redesign should not create a parallel dialog framework without a concrete cross-feature reuse need.

## 4. Shared component inventory

| Component / file | Current responsibility and use | Dependencies and change impact | Recommendation |
|---|---|---|---|
| `lib/core/theme/app_theme.dart` | Light/dark Material 3 `ThemeData`; app bar, card, input, button, icon button, navigation, chip, dialog, sheet, snackbar, menu, progress and divider styles. | `AppColors`, `AppSemanticColors`, spacing tokens; global impact across all controls/screens. | **Redesign foundation in Prompt 02.** Keep Material 3/ThemeData integration; replace palette/type/geometry tokens centrally, then verify widget state interpolation, enabled/disabled controls and both themes. |
| `lib/core/theme/app_colors.dart` | Emerald/teal and light/dark neutral palette. | Referenced through theme and some feature contextual use; global color change. | **Redesign in Prompt 02.** Establish candidate semantic roles and contrast pairs; do not blindly map colors from a mood board. |
| `lib/core/theme/app_semantic_colors.dart` | Theme extension for success, warning, and informational colors/containers. | Consumed by status notices and feature feedback; global meaning/accessibility impact. | **Retain and redesign.** Preserve semantic distinction and labeled meaning when colors change. |
| `lib/core/constants/app_spacing.dart` | Shared spacing scale (4/8/16/24/32/48), card inset, radii, minimum targets, button/icon heights, content width tiers. | Broad layout/component use; changing values can affect overflow, charts, forms, and touchability. | **Retain and refine centrally.** Define redesigned tokens before touching local layouts; keep explicit exceptions for plot geometry and compact controls. |
| `lib/shared/widgets/app_card.dart` | `Card` plus shared padding for information surfaces. Used in Home, Auth, Profile, Settings, weight and other screens; many pages still use `Card` directly. | Material Card theme and AppSpacing; global visual ripple, low domain coupling. | **Retain and visually redesign.** Avoid requiring all content be boxed; introduce surface variants only after a repeated need is demonstrated. |
| `lib/shared/widgets/section_header.dart` | Section title plus optional subtitle using TextTheme; used in feature screens. | Theme typography, spacing; visual hierarchy impact across pages. | **Retain and visually redesign.** Align with new page/section heading roles; avoid duplicate title levels. |
| `lib/shared/widgets/destination_page.dart` | Constrained scroll layout for an intentionally empty/unimplemented destination. Current Profile unavailable presentation uses this reusable pattern. | AppSpacing, AppSizes, SectionHeader, DestinationEmptyState; low coupling but can set empty-state conventions. | **Retain/restyle only if still needed.** Do not replace or present its generic empty state as a fully implemented feature template. |
| `lib/shared/widgets/destination_empty_state.dart` | Icon and explanation in AppCard. | Theme ColorScheme, AppSpacing, AppCard. | **Retain and visually redesign** as a state primitive; feature-specific retry/empty content should remain owned by feature screens. |
| `lib/features/auth/presentation/auth_brand_header.dart` | Shared identity/header treatment for Login and Sign Up. | Theme and app size/radius tokens; affects only auth. | **Retain and restyle** with the new brand; keep semantic identity and form widths. |
| `lib/features/workouts/presentation/exercise_category_icons.dart` | Maps icon identifiers/categories to Material icons. | Material icon family and catalog icon keys. | **Consider replacement after icon-system decision.** Preserve stable fallback and category meaning; avoid a dependency until the chosen icon set is justified. |
| Feature-local chart painters/widgets | Custom trend, bar, category, hydration, weight and nutrition charts in Progress, Workouts, Nutrition and Weight presentation files. | Depend on domain series, chart labels/semantics, local canvas math and theme colors; visually coupled but calculation-independent. | **Retain underlying data contracts; restyle painter/presentation.** Consider a chart package only after accessibility, interaction, bundle size, Flutter Web and license/dependency impact are evaluated. |
| Feature-local forms, metric tiles, empty/error/loading states | Private widgets and components colocated in feature presentation files. | Local feature state and domain values; changing them can affect validation/actions/data meaning. | **Retain ownership, selectively restyle.** Promote to shared widgets only when a stable cross-feature pattern is demonstrated. |

## 5. Existing UI assessment

These findings distinguish source-supported structure from rendered visual evidence.

### Layout and composition

- **Source-confirmed:** the five destinations use a shared app bar, bottom NavigationBar, and retained IndexedStack. This is clear on phones and keeps state, but consumes vertical room and is not a differentiated desktop navigation design. A rail is an option for a later responsive-navigation decision, not a confirmed usability failure.
- **Source-confirmed:** Home has overview metrics, weekly grouped metrics/charts and feature shortcuts in a long vertical flow. Weekly metrics are separated into conceptual groups; the final Prompt 06 correction moved calories into Nutrition. Actual density/scroll length varies with device width and data availability.
- **Source-confirmed:** Workouts includes three sections and substantial forms, library metadata and template controls. Prompt 03 made the template and summary surfaces responsive and single-scroll. No regression is inferred from card count alone.
- **Source-confirmed:** Nutrition offers Overview/Foods/Meals and shares selected date. Existing refinements use compact add actions for empty meal categories and chart labels that adapt to text scale.
- **Source-confirmed:** Progress is an integrated long analytics page with section menu, weekly/long-term summaries, multiple domain analytics, unified history, goals and photo features. The section menu reduces wayfinding cost; its total page length still makes navigation/findability a design constraint.
- **Source-confirmed:** Profile combines identity/personal/fitness/account information and links to settings, targets and weight management; settings reuses existing destinations. Repeated entry points are intentional today but should have clear grouping.
- **Rendered status:** no running FitTrack web tab, screenshot, or device render was inspected. Actual visual density, pixel alignment, contrast at every state, and tablet/desktop behavior remain unverified.

### Typography

- **Source-confirmed:** `AppTheme` derives a platform Material `TextTheme` and applies centralized foreground colors; it preserves default Material type metrics. `pubspec.yaml` has no custom fonts section and no font files were found. Current branding therefore has no dedicated display/body typeface bundled by this project.
- **Source-confirmed:** screen-specific styles commonly use TextTheme roles; some feature/chart labels use local `TextStyle`/paint sizes. Previous reports added responsive chart-label sizing and 320 px/large-text tests in key flows. This does not prove every chart or every screen has been visually checked at 200% text.
- **Recommendation:** a future Plus Jakarta Sans heading + Inter body system is a candidate only. Decide source/licensing, weight subsets, asset loading, web/native fallback and tabular numerals before adding binaries or references. Use numeric tabular figures where supported while preserving user text scaling and Material semantics.

### Cards and components

- **Source-confirmed:** top-level `AppCard` uses themed Material Card with consistent padding, zero elevation, outline, and 20 px radius. The shared component is used broadly, while some screens retain direct Card or purpose-built nested surfaces.
- **Source-confirmed:** Material 3 theming standardizes buttons, form fields, dialogs, sheets, navigation, chips, feedback, and component geometry. Multiple visual patterns already exist for charts, forms, lists, timelines, date selection and feature summaries.
- **Assessment:** the design system should reduce arbitrary top-level surface variation, not flatten every chart, field, timeline, or compact tile into one card. Most appropriate near-term opportunity is a small number of purposeful surface classes and editorial layouts after tokens are finalized.

### Colors and themes

- **Source-confirmed:** the current identity is emerald/teal with light/dark neutral backgrounds. Success/warning/info use a separate `AppSemanticColors` ThemeExtension. Material `ColorScheme` is used throughout, with a limited set of deliberate feature colors.
- **Assessment:** the existing system is coherent but makes green/teal the most prominent brand accent. The intended candidate identity (midnight navy, warm ivory, white, electric blue, violet, coral; green favorable, red unfavorable, amber warning) represents a substantial identity change, not a cosmetic tint. Define light and dark semantic pairs and evaluate contrast before using these candidates.
- **Rendered status:** source colors alone do not prove rendered contrast. Contrast auditing must include text, disabled states, charts, images, status surfaces and selected/unselected navigation in both themes.

### Icons and illustrations

- **Source-confirmed:** Material Icons are the application icon language; buttons often use outlined/rounded variants. No external icon package or vector illustration assets were found. Some features have category-specific mapping and semantic labels.
- **Assessment:** consistent Material icons are a safe baseline. A new system may tune weight/filled/outlined family and context colors. Custom SVG illustrations should be limited to meaningful empty/onboarding states where they improve comprehension; they add asset sourcing, dark/light variants, semantics, scaling and maintenance requirements.

### Charts and data visualization

- **Source-confirmed:** charts use custom painters/widgets rather than a chart package. Existing examples include line/trend charts, weekly/daily bars, category distributions, and date series. Semantics/tooltips/labels and missing-vs-zero distinctions are implemented in the respective features and tests.
- **Constraint:** chart UI is coupled to existing domain series and calculation semantics. Replacing painters or changing colors cannot change unit conversion, date windows, missing-day gaps, partial coverage, recorded zeroes, or goal calculations.
- **Recommendation:** the new identity can create more distinct series colors and clearer axes/legends, but the palette must remain interpretable without color alone and preserve labels, tooltips/semantics, dynamic date coverage, and honest gaps. Do not add chart dependencies before evaluating existing painter coverage and cross-platform behavior.

### Interaction and accessibility

- **Source-confirmed:** shared minimum targets and button sizing use centralized tokens; themes cover light and dark; the repository has targeted tests for 320 px, enlarged text, navigation, live-region auth errors, keyboard insets/focus, chart semantics, retry and scroll behavior. Five-tab navigation and feature actions are test-covered.
- **Source-confirmed limitations:** those tests are not a substitute for a full assistive-technology audit, physical-device hit testing, rendered contrast measurement, browser zoom checks, or drag interaction testing. Some custom-painted charts require explicit semantics because painter output itself is not readable UI text.
- **Recommendation:** design system and screen prompts must retain meaningful labels, focus order, keyboard reachability, text scaling, state announcements, sufficient hit areas, and explicit loading/empty/partial/unavailable/error/success states. Color must not be the only status signal.

## 6. Previous redesign work review

The previous six-prompt UI enhancement phase and audit reports were read and cross-checked with the current source.

| Prior work | Verified baseline contribution | Reconsideration for new visual identity |
|---|---|---|
| Prompt 01 design foundation | Emerald/teal light/dark themes, semantic colors, spacing/radius/size tokens, shared cards/headers and destination layout; responsive widget foundation. | The token architecture and ThemeExtension approach are reusable. Palette, typography, surface hierarchy and component shape are not final for this redesign. |
| Prompt 02 Auth/Home | Shared Auth brand header, clearer form feedback, Home greeting/overview/weekly group hierarchy, width constraints, chart text scaling, responsive actions. | Preserve behavioral improvements; recompose visual surfaces and decide if identity header, metric tiles, and weekly layout fit the new design language. |
| Prompt 03 Workouts | Library metadata hierarchy, Today’s Activity grouping/chart semantics, responsive Templates header/editor and single scroll. | Preserve all three internal sections and manual logging behavior; consider less card repetition and more editorial summary/chart layouts without flattening entry workflows. |
| Prompt 04 Nutrition | Retained goals/snapshot semantics; localized dates; category-specific meal add actions; scalable chart labels; food-card wrapping. | Preserve meaningful empty/category actions and date/navigation affordances; redesign cards, nutrient hierarchy and chart palette. |
| Prompt 05 Progress/Profile | Progress Sections menu and clearer Daily Activity grouping; Profile categories and separate Settings, Fitness Targets, Nutrition Goals, Weight destinations. | Preserve routes/data distinction; rethink long-page wayfinding, Profile summary/shortcuts and analytics surfaces visually. |
| Prompt 06 application consistency | Weekly Home calories grouped under Nutrition; FilledButton minimum tap target aligned with 48 px token. | Retain grouping and tap target. The attempted font-weight override was removed after it caused `TextStyle.lerp` in disabled button transitions; do not reintroduce without state-transition coverage. |
| Complete UI audit | Source-supported prioritization and broad screen review; explicitly noted lack of running app visual capture. | Treat the source audit as prioritization evidence, not definitive final look. Validate through rendered screens during redesign prompts. |

Reports reviewed by exact path:

- `docs/reports/FITTRACK_COMPLETE_UI_UX_CONSISTENCY_AUDIT_REPORT.md`
- `docs/reports/FITTRACK_PROMPT_01_DESIGN_SYSTEM_IMPLEMENTATION_REPORT.md`
- `docs/reports/FITTRACK_PROMPT_02_AUTH_HOME_UI_IMPLEMENTATION_REPORT.md`
- `docs/reports/FITTRACK_PROMPT_03_WORKOUTS_UI_IMPLEMENTATION_REPORT.md`
- `docs/reports/FITTRACK_PROMPT_04_NUTRITION_UI_IMPLEMENTATION_REPORT.md`
- `docs/reports/FITTRACK_PROMPT_05_PROGRESS_PROFILE_UI_IMPLEMENTATION_REPORT.md`
- `docs/reports/FITTRACK_PROMPT_06_FINAL_UI_CONSISTENCY_IMPLEMENTATION_REPORT.md`

Related project documents inspected: `PROJECT_SPEC.md`, `ARCHITECTURE.md`, `IMPLEMENTATION_STATUS.md`, and `DEVELOPMENT_LOG.md`. No required report was missing.

## 7. Redesign specification

This is a proposed design specification, not a finalized token table or implementation authorization.

### Visual identity and color roles

- Explore a sophisticated neutral foundation using midnight navy, warm ivory and white; electric blue as a primary interactive accent; violet and coral for appropriate secondary/data accents.
- Reserve green for favorable progress, red for unfavorable/negative states, and amber for warnings/approaching limits. Interpret each metric contextually: a lower number is not automatically good or bad, and status must be labeled in text.
- Define role-based light/dark tokens (`primary`, `onPrimary`, `surface`, `onSurface`, `surfaceContainer`, `outline`, `success`, `warning`, `error`, chart series) rather than distributing literal colors through screens.
- Verify WCAG-style contrast targets for text and interactive state in rendered light/dark screens; do not rely on hue alone for graph distinctions.
- Keep data sources, status semantics and domain calculations independent of the new palette.

### Typography

- Consider Plus Jakarta Sans for selected page/display headings and Inter for body/UI and numbers. This requires source/license review and bundled font weights before approval.
- Define a small role table based on Material `TextTheme`: display/page, section, card/metric, body, label, compact chart labels. Use consistent weights and line heights; avoid fixed canvas text sizes that ignore MediaQuery scaling.
- Use tabular numerals for aligned values where font support allows; preserve localization and text scaling.
- Avoid changing field/input typography in a way that breaks caret/selection, error/help text, or keyboard layouts.

### Surfaces, geometry and layout

- Reduce repetitive “everything is a rounded card” presentation with a small, intentional system: editorial page header, primary feature surface, compact metric visualization, inset supporting group, list/timeline row, and state surface. Use a card only where a distinct surface improves grouping.
- Establish a few width tiers: compact forms, reading/detail content, wide dashboards/chart areas. Existing 560/720/840 px tokens are a basis for review, not fixed mandates.
- Define spacing and shape tokens centrally. Keep 48 px interactive minimum target; use tighter nested shapes only for controls/chips/chart components. Avoid blanket mechanical radius replacements.
- Specify responsive breakpoints for metric grids, action rows, chart legends, and navigation. At narrow width, stack controls and avoid clipped chart labels; on large screens, use constrained content and deliberate columns.

### Iconography and illustration

- Keep one coherent icon family/weight policy with state variants and meaningful labels. Material Icons can remain if visually harmonized; evaluate a replacement only after catalog mapping, semantics, licensing, and package cost are known.
- Use custom vector illustrations sparingly for feature onboarding/empty states; ensure offline asset availability, contrast, scale, reduced visual clutter, and a text equivalent.

### Charts and navigation

- Re-skin existing custom chart painters first. Establish accessible series colors, grid/axis contrast, units/date labels, tooltips/semantics, and no-data/partial coverage treatment. Maintain true gaps for absent records and render stored zero separately.
- Keep the five primary destinations and all internal flows. Explore bottom NavigationBar on phone and an adaptive rail only if visual/interaction testing demonstrates a clear benefit at desktop widths. Avoid moving routes or inventing new destination categories in Prompt 02.

### Motion and feedback

- Use restrained transitions for selection and surface changes. Respect platform/reduced-motion settings. Feedback uses semantic status color plus icon/label/message; preserve loading, retry, success and failure states.

## 8. Screen-by-screen redesign requirements

| Screen | Visual requirements for later prompts | Functional invariants |
|---|---|---|
| Authentication | Strong but compact brand, clear single heading, constrained form, explicit field/status hierarchy, responsive keyboard-safe composition. | Login/signup/recovery/password semantics, Supabase callbacks, validation, duplicate-submit prevention, safe errors, and session gate. |
| Home | Prioritize today’s most useful summary, then goal state and shortcuts; distinguish key metrics from feature detail; make weekly groups/charts easy to scan. | Keep owner-scoped real values, missing/zero/unavailable/partial distinctions, calculations, refresh, account-switch protection, local-midnight behavior, and single scroll surface. |
| Workouts | Give Library, Log Workout, and Templates distinct visual modes; emphasize manual logging values; reduce metadata competition in exercise rows and improve chart/summary hierarchy. | Built-in offline catalog/details, custom owner-scoped CRUD, manual post-workout set entry, recorded/unknown duration rules, template batch behavior, no active workout timer/start/resume. |
| Nutrition | Separate calorie goal/remaining and macro balance from meal actions; present meals as readable groups; give Foods search/browse controls a stable hierarchy; use clear trend axes/legend. | Preserve foods, category/source views, portion scaling, saved meal snapshots, four meal categories, selected-date propagation, exact calculations, goals and delete/edit safeguards. |
| Progress | Improve long-page scan path with strong domains and section navigation; distinguish summary, trend, history and goals; make chart scales/units clear. | Preserve range bounds, historical data, goal semantics, partial source availability, real gaps, photos/privacy, and five-tab shell. |
| Profile | Put identity and persisted personal/fitness details in a clear summary; separate personal info, fitness preferences, account actions and management shortcuts. | Preserve authenticated data, editable fields, nullable values, onboarding completion, settings, separate fitness targets versus daily nutrition goals, and sign-out/account security. |
| Settings | Group appearance, reminder and privacy/account controls by user task; ensure preference state and descriptions stay explicit. | Keep installation-local preferences, current persistence, theme mode, reminder defaults, privacy statements, routes and no false claim of scheduled notifications if platform scheduling is absent. |
| Secondary detail/forms | Apply typography, input, dialogs, list and state tokens to cardio, hydration, steps, weight, photos, export/deletion, forms and histories. | Keep validations, units, dates, confirmation, optimistic concurrency, privacy, repository APIs and all feature flows unchanged. |

## 9. Functionality preservation matrix

| Area | Must not change during visual redesign | Reason / evidence |
|---|---|---|
| Authentication and session | Existing Supabase client, login/signup/confirmation/recovery/update/logout/session restore, account identity safeguards and safe error behavior. | Current startup/repository scopes and dedicated Auth tests define correctness; visual prompt only. |
| Navigation | Home, Workouts, Nutrition, Progress, Profile remain the five destinations. Workouts’ 3 internal sections and Nutrition’s 3 internal views remain discoverable. | `app_shell.dart`, `workouts_page.dart`, `nutrition_page.dart`, tests. |
| Data ownership/backend | Repository/gateway contracts, owner-scoped reads/writes, RLS assumptions, SQL migrations, Storage and Supabase settings. | Screen design cannot change authorization or deployed schema. No backend operations are in this plan. |
| Dashboard/progress | No fabricated stats, targets, dates, history or chart points; retain unavailable, partial, empty, zero and not-set distinctions. | Home and analytics domain contracts explicitly model these states. |
| Workouts | Manual post-workout log, actual reps/weights, optional explicit duration, ordered templates and batch-save behavior. No live Start/Resume/timer. | Existing workout design and Prompt 03/previous logging reports. |
| Nutrition | Food values/portion math, user-entered goal semantics, date-only selection and immutable historical meal snapshots. | Existing Nutrition domain/repository contracts and Prompt 04 report. |
| Fitness vs nutrition goals | Fitness Goals & Targets stays distinct from Daily Nutrition Goals. | Separate Profile and Nutrition models/repositories/pages. |
| User settings/data | Appearance and reminders retain persistence scope; data export/deletion and private progress photos retain their security/confirmation paths. | Settings/account-data/photo repository flows. |
| Accessibility/responsiveness | Text scaling, contrast, semantic labels, focus/keyboard navigation, touch target minimums, narrow layouts, and light/dark modes remain supported. | Shared token/theme design plus feature tests. |

## 10. Component redesign matrix

| Classification | Components / scope | Decision rationale |
|---|---|---|
| **Retain** | Feature repositories, domain models/calculators, feature presentation state, date/goal/activity contracts, route result types. | These encode behavior and ownership, not appearance. Keep them out of redesign churn. |
| **Retain and visually restyle** | `AppCard`, `SectionHeader`, `DestinationPage`, `DestinationEmptyState`, auth brand header, Material controls, existing dialogs/sheets, feature-local metric/state elements. | Useful composition/patterns exist; adapt to the identity and reduce surfaces where appropriate. |
| **Redesign** | `AppTheme`, `AppColors`, `AppSemanticColors` tokens, typography roles, surface hierarchy, chart visual tokens and the screen composition in approved screen prompts. | This is the explicit visual foundation for the new direction. Centralize before per-screen edits. |
| **Consider replacement after dependency analysis** | Material icon mapping / use of icon library; custom-painted charts if concrete accessibility/interaction requirements exceed current painters. | No replacement is needed merely for novelty; assess license, bundle, Web behavior, semantics, and maintenance first. |
| **Requires further investigation** | Desktop navigation rail vs bottom bar; custom fonts source/licensing and loading; illustration set; contrast measurement; browser/device screenshot comparison; chart painter keyboard/tooltip semantics; all secondary routes at 320 px/200% text. | Current source and tests do not settle these decisions or prove rendered behavior. |

## 11. Dependencies and implementation sequencing

1. **Prompt 02 — New Visual Identity & Design System:** finalize role-based light/dark palette; typography assets/fallbacks and licensing; component geometry and semantic state rules; chart tokens; content width and responsive breakpoint policy; iconography; motion principles. Implement only core/theme/shared components and tests. Do not alter feature data or routing.
2. **Foundation integration:** validate theme state transitions (enabled/disabled), all Material components, text scaling, contrast, fonts on Web/native, font fallback, and 320 px/desktop layouts before rolling tokens out.
3. **Screen prompts:** update feature compositions in dependency order, preserving feature contracts. A practical sequence is Auth/Home, Workouts, Nutrition, Progress/Profile/Settings, then secondary forms/history; follow the approved 20-prompt plan if it specifies a different order.
4. **Per-screen tests:** use existing test files; cover normal, loading, empty, partial, unavailable, error/retry/success, light/dark, responsive widths, enlarged text, semantics and critical navigation. Only add tests needed to protect changed behavior.
5. **Rendered review:** inspect Chrome and available Android/iOS form factors at phone, tablet and desktop widths, including browser zoom and large system text; record actual observed outcomes separately from widget tests.
6. **Final audit:** run analyzer/format/full suite and verify no changes to repositories, models, migrations, credentials, Supabase project state, or manual workout behavior.

## 12. Risks and unresolved questions

- The new candidate colors and fonts are not finalized. The owner must approve the actual token palette, font files/source and icon direction before Prompt 02 implementation.
- Bundling Inter/Plus Jakarta Sans requires licensing/source and weight selection, adds asset size, and may affect Web load/performance/native fallback. No font assets currently exist.
- A broad palette update can make status colors misleading; metric direction and chart series need feature-specific semantic decisions and contrast tests.
- Existing custom painters may have screen-reader descriptions that are less discoverable than a semantic list/table; verify each chart before changing its implementation.
- Feature pages use differing content widths and some direct Material Card/spacing/radius values. These can be intentional; avoid a blanket literal rewrite without layout evidence.
- Source/widget tests do not establish Chrome scrollbar thumb-drag behavior or physical-device hit target/contrast. The earlier Chrome thumb-skip reports are separate technical investigations; do not treat a visual redesign as a fix for them.
- Progress/profile pages contain many destinations and controls. Removing content for visual simplicity could remove functionality or obscure goal distinctions.
- Actual visual screenshot and assistive technology evidence were unavailable. Any perceived crowding/blank space/poor contrast is a candidate for rendered inspection, not a confirmed observation.
- `.env` is included as an app asset for public client configuration; it was not read. The redesign must not introduce privileged secrets or alter configuration.
- Existing prompt reports reflect the state and tests at their dates. This inventory is current-source based where noted, but no full test suite was run for this read-only task.

## 13. Prompt 02 implementation boundaries

Prompt 02 should implement only the **New Visual Identity & Design System**, based on owner-approved final choices. Recommended scope:

- Define and test semantic light/dark color roles using the chosen navy/ivory/blue/violet/coral direction, while retaining contextual success/warning/error meanings.
- Decide on Plus Jakarta Sans and Inter only after license/source confirmation; add only the required font weights and a documented fallback strategy.
- Define Material `TextTheme` mapping, tabular-number treatment, spacing/radius/size/content-width roles, surface/card variants, buttons/inputs/chips/dialogs/navigation states, and chart series tokens.
- Keep shared widgets focused; add variants only for repeated composition needs, not speculative future reuse.
- Preserve at least 48 px minimum interactive targets and every existing semantic/accessibility contract.
- Add or extend foundation tests for light/dark tokens, state interpolation (including disabled controls), contrast helper/assertion where appropriate, text scaling, and responsive shared components.
- Do not redesign feature page compositions yet. Do not change Auth, Home, Workouts, Nutrition, Progress, Profile, Settings behavior; repositories, calculations, navigation destinations; Supabase config, credentials, schema, migrations, or remote services.
- Required verification should include current test/analyzer/format checks and rendered theme review where the app is available. Do not claim visual/platform review without actually performing it.

**Exit gate:** Prompt 02 is ready to start only after the visual owner confirms candidate palette roles, font choices/licensing, icon family, and whether a responsive desktop navigation variant is in/out of scope. No such decisions are invented here.

## 14. Evidence and files inspected

### Current source inspected or inventoried

- Startup/theme/navigation: `lib/main.dart`, `lib/app/auth_startup.dart`, `lib/app/fit_track_app.dart`, `lib/app/presentation/app_shell.dart`, `lib/core/theme/app_theme.dart`, `app_colors.dart`, `app_semantic_colors.dart`, `lib/core/constants/app_spacing.dart`, and all files in `lib/shared/widgets/`.
- Feature screen inventory was obtained directly from the current `lib/features/*/presentation/` tree, then checked against screen declarations, shared component call sites, scroll/layout/chart/custom-painter/dialog/form/navigation references. The complete screen list is recorded in Section 3. Feature implementation tests/reports were cross-checked for described interactions and constraints.
- Current files enumerated across presentation packages: `account_data`, `auth`, `cardio`, `home`, `hydration`, `nutrition`, `profile`, `progress`, `progress_photos`, `settings`, `steps`, `weight`, and `workouts`.
- Package/dependency and asset setup: `pubspec.yaml`; no dedicated chart package, custom font package, application font directory, or SVG illustration files found. The application uses Material Icons and custom painters.

### Existing project documentation/reports

- `PROJECT_SPEC.md`
- `ARCHITECTURE.md`
- `IMPLEMENTATION_STATUS.md`
- `DEVELOPMENT_LOG.md`
- All seven reports listed in Section 6.

### Checks and limitations

- `git status --short` before report creation was empty; requested report path did not exist.
- No tests, formatter, analyzer, build, browser session, device inspection, environment-value read, Supabase/SQL command, or backend operation was performed; this prompt is read-only and makes no implementation changes.
- No required report/document was missing or inaccessible in the repository. The `.env` content was intentionally not inspected.
- No screenshot or FitTrack browser/device surface was available. There are no direct visual observations in this report.

## Conclusion

The current implementation has a reusable Material 3 foundation and substantial feature-specific UI/accessibility work, but its current emerald/teal look is only the completed prior baseline. The redesign should start by approving and implementing a central, semantic identity system, then restyle feature surfaces without changing their behavior. The one new file from this task is this specification report; no code, tests, configurations, dependencies, migrations, or existing documentation were modified. Prompt 02 has not started.
