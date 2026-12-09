# Phase 9 Prompt 03 — BMI Calculation & Health Metrics

**Date:** 2026-12-09  
**Status:** Implemented and verified

## Executive summary

Weight Management now presents a BMI calculated from the authenticated user's latest saved weight and the existing Profile height. Adult screening categories are shown only when the saved date of birth confirms the user is at least 18 years old. A missing or future date of birth is treated as unknown, and users under 18 receive no adult category or adult range visualization. Recent weight rows include derived BMI estimates based on the current saved height, with that limitation stated in the UI.

The work reuses the existing raw `BmiCalculator`, profile and weight repositories, and Profile editor. BMI is not persisted, no health advice or pediatric interpretation is generated, and no navigation destination or migration was added.

## Files created and modified

### Created

- `lib/features/weight/domain/bmi_interpretation.dart` — date-based age eligibility and adult-only BMI bands/labels.
- `lib/features/weight/presentation/bmi_range_indicator.dart` — responsive, accessible, theme-aware visual range indicator.
- `test/features/weight/bmi_interpretation_test.dart` — category boundaries and date eligibility coverage.

### Modified

- `lib/features/weight/presentation/weight_management_page.dart` — owner-checked Profile loading, BMI and recent estimates, profile refresh navigation, and explicit loading/error/unavailable states.
- `test/features/weight/weight_management_page_test.dart` — BMI presentation, age safeguards, current-height estimates, error/retry, Profile refresh, semantics, dark theme and narrow layout coverage.
- `PROJECT_SPEC.md` — updated Phase 9 feature behavior.
- `ARCHITECTURE.md` — documented profile reads, interpretation rules, visualization and refresh behavior.
- `IMPLEMENTATION_STATUS.md` — recorded Prompt 03 implementation and verification.
- `DEVELOPMENT_LOG.md` — added the dated Prompt 03 entry.
- `docs/reports/phase-9-prompt-03.md` — this report.

No migration file, Supabase configuration, or dependency was changed.

## Calculation and eligibility

- The existing `BmiCalculator` receives the latest canonical weight in kilograms and `PersonalProfile.heightCm`.
- The unrounded domain result remains intact; rounding to one decimal place occurs only in the visible number. The accessible numeric label retains two decimal places.
- BMI values are not saved to Supabase.
- Age is calculated against the current calendar date and the exact stored date of birth. The eighteenth birthday qualifies as adult on that date.
- Missing or future date of birth returns unknown eligibility. Unknown users can see the raw BMI but no adult category or range marker. The Profile editor is offered so a user can review their date of birth.
- Users under 18 can see the raw calculated value, accompanied by text explaining that age-specific interpretation is needed. Adult screening categories are not shown.
- Adult screening labels use the standard boundaries: below 18.5 underweight; 18.5 to below 25 healthy weight; 25 to below 30 overweight; 30 and above obesity. Invalid or non-finite BMI values are not classified.
- The page states BMI is a general screening measure and does not independently determine a person's health.

## Data loading, navigation and presentation

`WeightManagementPage` concurrently loads its existing bounded weight history and goal with the current personal profile from `ProfileRepositoryScope`. It verifies that profile data belongs to the active authenticated user and rechecks session ownership around the asynchronous read. Profile failures are presented using sanitized typed failure categories. Missing profile height, missing weight, invalid measurements, loading, and repository/profile failures have distinct UI states.

The existing Profile editor opens as a pushed route. Returning from that route reloads Profile and weight data so an edited height updates BMI immediately. Replacing the inherited repository scopes also triggers reload. Recent estimates are computed from each displayed historical weight record with the currently saved height; the interface explicitly says that historical height is not stored and these are not estimates using a historical height.

The range indicator uses current theme `ColorScheme` roles, so it renders in light and dark themes. Its marker maps to a 15–40 display scale and clamps at the endpoints without changing the reported BMI. When clamped, both visible text and semantics explain this. Category labels and a textual legend accompany the color bands; the whole indicator exposes a concise semantic label and hides redundant decorative descendants from screen readers. The Weight Management page remains scrollable on narrow viewports.

## Tests and verification

- `flutter pub get` — completed successfully (`Got dependencies!`; five packages have newer versions that do not satisfy current dependency constraints).
- Focused command: `flutter test --concurrency=1 test/features/weight/bmi_interpretation_test.dart test/features/weight/weight_management_page_test.dart test/features/weight/weight_foundation_test.dart test/app/auth_startup_test.dart` — **39 passed, 0 failed**.
- Full command: `flutter test --concurrency=1` — **424 passed, 0 failed, 1 skipped**. The skipped test requires `config/supabase.local.json` compile-time defines; no local credentials were supplied to the suite.
- `flutter analyze` — **No issues found**.
- `dart format` on the five changed Dart source/test files — **5 files checked, 0 changed**.
- `git diff --check` — passed with no whitespace errors.

The tests cover adult category boundaries, exact eighteenth-birthday eligibility, missing/future DOB, underage nonclassification, current and historical calculations, missing/invalid input, profile read failures and retry, Profile height editing and refresh, indicator clamping semantics, both themes, and narrow scrolling. Existing raw BMI calculation, owner-scoped weight repository, and auth startup tests also pass.

## Limitations and preserved behavior

- BMI is a screening measure, not a diagnosis. No clinical advice or pediatric category interpretation is provided.
- Historical height is not stored, so all historical weight estimates use the current Profile height.
- Existing five-tab navigation, authentication, weight forms/history/goal behavior, and legacy Profile weight values remain intact. No data is copied or synchronized between the Phase 2 legacy fields and Phase 9 weight records.
- Migration `202612090012_weight_management.sql` remains source-only. No live Supabase connection, database migration, account, or email operation occurred.
- No physical-device verification was performed.

## Readiness

Phase 9 Prompt 03 is complete. The project is ready for Prompt 04 when requested; Prompt 04 work was not started.
