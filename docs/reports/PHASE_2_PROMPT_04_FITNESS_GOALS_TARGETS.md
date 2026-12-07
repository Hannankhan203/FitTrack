# Phase 2 Prompt 4 — Fitness Goals, Weight Targets & Daily Nutrition Targets

**Date:** 2026-12-08  
**Status:** Implemented and verified. Prompt 5 was not started.

## Screen behavior

Profile now includes a **Fitness goals & targets** shortcut to a dedicated screen, leaving the five-tab shell unchanged. The screen has readable Fitness goal, Weight targets, and Daily nutrition targets sections. It provides view and edit modes, optional values display as “Not set,” and new values are entered only by the user. There are no charts, recommendations, automatic calories/macros, or progress calculations.

The editor supports cancel with discard confirmation, load retry, save feedback, and failure retry without discarding entered values. It uses themed Material controls and a scrollable constrained layout that supports narrow screens and the keyboard. Existing confirmation-gated sign-out and auth/session behavior are untouched.

## Model and repository integration

- Reused `FitnessProfile`, `FitnessTargets`, `FitnessProfileRepository`, `FitnessTargetsRepository`, `ProfileDataResult`, and the existing `profile_unit_conversion.dart` helpers. No duplicate domain models or persistence layer was added.
- Goal category and weight preference are stored in `FitnessProfile`. Updating them creates a new model while preserving existing activity level, experience level, and current weight.
- Target weight, daily calories, and daily macro values are stored in `FitnessTargets`. The current weight is represented by both existing models. The screen prefers `FitnessProfile.currentWeightKg` when present and falls back to `FitnessTargets.currentWeightKg`; an edited current weight is saved to both records to keep them aligned.
- The current authenticated owner UUID is obtained from injected repositories. The screen verifies repository IDs match and rejects loaded model owners that differ from the current user. Supabase repositories continue to enforce ownership and database RLS.
- Changed profile and targets records are saved only when needed. When both records need changes, the fitness profile is saved first, then targets. Missing target records are only created when the user supplies target/nutrition values or edits current weight; changing only the goal does not create an empty target row.

## Validation and units

- Current and target weight may remain blank. Supplied values must be finite and positive using the shared profile number validation. Values are saved canonically in kilograms.
- Preferred weight unit (`kg` or `lb`) comes from `FitnessProfile`. Display conversion uses the existing helpers. A preference-only unit change reformats the displayed weight but does not alter canonical kg values.
- Daily calorie target may remain blank; when supplied it must be a positive integer.
- Protein, carbohydrate, and fat grams may remain blank; when supplied each must be a nonnegative integer. Decimal, negative, and nonnumeric entries are rejected before any write.
- Fitness goal may remain unset and uses the existing enum categories. Activity and experience values are preserved; no unrelated profile defaults are assigned.
- Empty fields serialize as `null`. No target values are recommended or calculated from user measurements or activity.

## Persistence and failure recovery

Loading uses `FitnessProfileRepository.loadCurrentFitnessProfile()` and `FitnessTargetsRepository.loadCurrentFitnessTargets()`. Successful null results are treated as missing records and shown as “Not set.” Typed permission, ownership, unauthenticated, unavailable, invalid-data, and unexpected failures map to safe UI messages. Load failures offer retry.

On save, profile and target updates use their existing owner-scoped upsert contracts. If the profile write succeeds but target writing fails, the screen explains the partial save and keeps the edit state intact. Retry repeats safe upserts and only exits edit mode after the required writes succeed. If only one record changed, only that record is written. Successful writes are reloaded before returning to view mode.

## Files created

- `lib/features/profile/presentation/fitness_goals_page.dart` — goal, weight target, and manual nutrition target screen.
- `test/features/profile/presentation/fitness_goals_page_test.dart` — target loading, missing values, create/update/clear, goal preservation, conversions, validation, partial failure/retry, cancel, ownership, and load-retry coverage.
- `docs/reports/PHASE_2_PROMPT_04_FITNESS_GOALS_TARGETS.md` — this report.

## Files modified

- `lib/features/profile/presentation/profile_page.dart` — adds the Goals and targets card/route from Profile.
- `test/fakes/fake_profile_repositories.dart` — targets fake now stores records, counts operations, and supports injected load/save outcomes.
- `test/features/profile/presentation/profile_page_test.dart` — verifies navigation from Profile to the dedicated screen.
- `ARCHITECTURE.md`, `PROJECT_SPEC.md`, `IMPLEMENTATION_STATUS.md`, `DEVELOPMENT_LOG.md` — permanent project documentation updated.

## Verification

- `dart format lib test` — completed; **64 files, 0 changed** on the final run.
- `flutter analyze` — **No issues found**.
- Focused goals/targets and Profile tests — **21 passed**.
- `flutter test --concurrency=1 --reporter=compact` — **105 passed, 1 skipped**. The existing compile-time Supabase configuration test requires local define values and was skipped. Automated tests use fakes; no live Supabase connection was required.
- `git diff --check` — passed. Git emitted line-ending normalization notices for tracked text files.
- No database migration was run, no dependency was added, and no commit was created.

## Unresolved issue

Current weight is duplicated in the existing `FitnessProfile` and `FitnessTargets` schemas. This screen mirrors edited current weight to both and resolves existing differences using the profile value first, but another client that updates only one table could make them diverge again. A later schema/API decision could designate one canonical record or remove the duplicate field. The migration was not altered or deployed in this prompt.

The project is ready for **Phase 2 Prompt 5/5**. This implementation stops before starting it.
