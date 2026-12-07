# Phase 2 Prompt 2 — Profile Creation & First-Time Onboarding

**Date:** 2026-12-08  
**Status:** Implemented and verified. Prompt 3 was not started.

## Implementation summary

Authenticated users now pass through `ProfileCompletionGate`. The gate loads the current user's personal and fitness profile through the existing repository contracts. When both records exist it opens the existing app shell. When either is absent it opens the four-step onboarding flow, passing any existing half of the profile back to the form so users can recover after an interrupted partial save. A repository/session mismatch or load failure remains outside the shell and offers retry and sign-out.

The flow collects a required full name and optional date of birth and gender, optional height and current weight with explicit unit choices, and optional activity, experience, and goal selections. Review shows omitted values as “Not provided.” Saving writes the personal profile followed by the fitness profile. The completion state appears only after both writes return success.

## Architecture and persistence decisions

- `_AuthGate` still follows the existing `AuthSessionController`; its authenticated branch now builds `ProfileCompletionGate`. Session restoration, login, logout, and recovery states retain their existing behavior.
- The gate and form receive `ProfileDataRepositories` from the existing scope. No Supabase SDK calls or hardcoded user IDs were added to presentation. Before saving, the form checks that both repositories identify the same non-null authenticated user.
- Existing models and repository interfaces from Prompt 1 are reused. Targets are not written or calculated in this prompt.
- Personal profile saves first. Fitness profile saves second. Repository implementations use owner-scoped upserts keyed by the authenticated user's UUID, so retrying both after a second-write failure is safe and idempotent. If the app is reopened after a partial save, the gate reloads the saved personal record and re-enters onboarding with its data prefilled.
- Neither profile is treated as complete until the user explicitly confirms the success screen. The app shell is not entered between save operations.
- No migration was run and no live Supabase profile reads/writes, test accounts, or emails were used.

## Validation and units

- Full name uses Prompt 1's shared `profileText` validation (trimmed, 1–100 characters). A self-described gender, when selected, is also checked by the shared text validator; predefined gender options include “Prefer not to say.”
- Date of birth is optional and uses the existing `PersonalProfile` date-only/future-date validation.
- Height is optional and stored in canonical centimeters. The user explicitly selects cm or feet/inches; feet must be a nonnegative integer, inches must be finite and in `[0, 12)`, and a supplied combined height must be above zero.
- Weight is optional and stored in canonical kilograms. The user explicitly selects kg or lb; entered values must be finite and above zero.
- Changing units reformats the display from canonical values and changes only the saved preference. It does not replace the stored physical value with the rounded display value unless the user edits that measurement. Conversions use 2.54 cm/in and 0.45359237 kg/lb.
- Activity, experience, and goal remain nullable; “Skip for now” clears all three. No default personal information or calorie/macronutrient target is invented.

## Error handling and retry

The gate handles missing repository composition or mismatched owners with a safe session message. Repository load failures use a generic, non-sensitive error and provide retry and sign-out. Save failures show safe operation-specific copy. If the personal profile succeeds and the fitness profile fails, the review screen remains visible with answers intact and explains that personal details were saved while fitness details still need retry. Retry upserts both rows again and only shows success after both return successfully. Raw exceptions are not displayed.

## Files created

- `lib/features/profile/domain/profile_unit_conversion.dart` — pure canonical-unit conversion and formatting helpers.
- `lib/features/profile/presentation/profile_completion_gate.dart` — authenticated profile lookup and shell/onboarding selection.
- `lib/features/profile/presentation/profile_onboarding_page.dart` — responsive four-step form, review, save, and retry UX.
- `test/fakes/fake_profile_repositories.dart` — injectable fake profile repositories used by onboarding and existing authenticated widget tests.
- `test/features/profile/presentation/profile_onboarding_test.dart` — conversions, gate routing, validation, optional fields, success, and partial-save retry coverage.
- `docs/reports/PHASE_2_PROMPT_02_PROFILE_ONBOARDING.md` — this report.

## Files modified

- `lib/app/fit_track_app.dart` — routes authenticated sessions through the completion gate.
- `test/widget_test.dart`, `test/features/auth/presentation/login_session_test.dart`, `test/features/auth/presentation/password_and_account_test.dart` — authenticated shell/account tests provide existing profile rows so the new first-time gate does not alter their intent.
- `ARCHITECTURE.md`, `PROJECT_SPEC.md`, `IMPLEMENTATION_STATUS.md`, `DEVELOPMENT_LOG.md` — permanent architecture and status documentation.

## Verification

- `dart format` on changed Dart files — completed; formatter reported zero remaining changes.
- `flutter analyze` — **No issues found**.
- `flutter test --concurrency=1` — **84 passed, 1 skipped**. The skipped existing environment test requires `config/supabase.local.json` compile-time defines. Tests ran without a live Supabase connection.
- The test suite includes existing auth/session regression coverage and new profile-gate/onboarding cases. In particular, existing profile records bypass onboarding, missing records enter it, optional values remain null, invalid required name is rejected, conversion helpers enforce their ranges, and a second-write failure can be retried without losing entered information.
- No dependency changes, live migrations, commits, accounts, or emails.

## Unresolved items

- The Profile tab still exposes the existing account metadata editing behavior; a full post-onboarding profile/fitness editing screen is outside Prompt 2.
- The Prompt 1 database migration still needs separate review and deployment to a development Supabase project before live profile persistence can be exercised.
- The default unit selections intentionally remain unset for a new user, requiring explicit choices before saving because the Prompt 1 models require a recorded preference. Measurements themselves remain optional.

The project is ready for **Phase 2 Prompt 3/5**. This implementation stops before beginning that prompt.
