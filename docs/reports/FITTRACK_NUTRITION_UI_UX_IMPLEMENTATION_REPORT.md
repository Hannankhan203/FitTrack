# FitTrack Nutrition Implementation Report

**Date:** 2026-12-15  
**Scope:** Fruit-only bundled catalog, Food Library source views, custom-food retrieval, meal-entry selection/editing, selected-date propagation, and Nutrition UI refinement.

## Executive summary

The bundled food catalog now contains only the three already-existing fruit records: Banana, Apple with skin, and Mango. The Food Library separates source selection from food category filtering and exposes All Foods, Fruits, and Custom Foods. Custom-food access remains scoped to the authenticated owner. Food browsing is paginated in the UI, custom reads use deterministic database pages and a short-lived per-owner cache, and stale search responses are discarded.

Meal forms can browse past the former 100-food boundary. Meal edits preserve the recorded food ID, name, and nutrition snapshot unless the user deliberately selects a replacement. Catalog lookup failures are distinguishable from missing foods, and the date selected in Nutrition follows the user through Food Details into logging. The custom-food form and daily overview received focused clarity and narrow-layout improvements.

## Files changed

### Application code

- `lib/features/nutrition/data/combined_food_repository.dart` — combines built-in and owner-scoped custom results according to the selected source; surfaces sanitized lookup failures separately from absent records.
- `lib/features/nutrition/data/custom_food_gateway.dart` — changes custom-food reads to bounded owner-scoped pages with stable name/ID ordering.
- `lib/features/nutrition/data/pakistani_food_catalog.dart` — retains only the three existing fruit entries and corrects the generic fruit description while preserving nutrient values, servings, aliases, IDs, and provenance.
- `lib/features/nutrition/data/supabase_custom_food_repository.dart` — adds paged reads, deterministic sorting, bounded per-owner caching, and cache invalidation after writes.
- `lib/features/nutrition/domain/food_item.dart` — adds the shared deterministic name/ID comparator.
- `lib/features/nutrition/domain/food_repository.dart` — adds source-view selection to the browse contract and a sanitized lookup exception/category.
- `lib/features/nutrition/domain/food_source_view.dart` — new source-view enum, separate from `FoodCategory`.
- `lib/features/nutrition/domain/meal_entry.dart` — adds construction of an edit draft from the persisted food/name/nutrient snapshot, scaling only when quantity changes.
- `lib/features/nutrition/presentation/custom_food_form_page.dart` — groups food details, per-100-g nutrition, and optional servings; clarifies units and validation; makes category labels fit narrow/enlarged-text layouts and announces errors.
- `lib/features/nutrition/presentation/daily_nutrition_dashboard_page.dart` — presents selected-date navigation and goal access together, highlights calorie progress, groups macro progress in a single responsive section, and groups meal-type totals while preserving the explicit empty-meal route to logging.
- `lib/features/nutrition/presentation/daily_meals_page.dart` — groups entries in meal cards with per-group entry/calorie totals, a daily total summary, prominent edit/delete actions, and responsive headers.
- `lib/features/nutrition/presentation/food_detail_page.dart` — carries the selected Nutrition date and injected meal repository to meal logging; distinguishes load failure from missing food.
- `lib/features/nutrition/presentation/meal_entry_form_page.dart` — adds source/category-aware incremental browsing, retry/loading/empty states, debounced search and stale-response guards; preserves existing meal snapshots and avoids unrelated fallback selection.
- `lib/features/nutrition/presentation/nutrition_page.dart` — uses wrapping Overview/Foods/Meals navigation, adds source views and independent category filtering, preserves library state, and passes the selected date to Food Details.

### Tests

- `test/features/nutrition/custom_meal_repositories_test.dart`
- `test/features/nutrition/custom_meal_ui_test.dart`
- `test/features/nutrition/food_catalog_test.dart`
- `test/features/nutrition/food_library_test.dart`
- `test/features/nutrition/nutrition_dashboard_ui_test.dart`

Coverage includes exact catalog membership and preserved fruit values; source/category separation; English/local-name/alias search; owner-scoped custom records; custom pagination beyond 100; failure versus not-found lookup; historical snapshot retention after custom-food deletion; meal edit behavior for available and unavailable foods; quantity scaling; selected-date navigation; search race protection; library return-state retention; narrow layouts; and explicit empty-day presentation.

### Permanent documentation

- `ARCHITECTURE.md` — records source views, retrieval/cache limits, and snapshot/date behavior.
- `IMPLEMENTATION_STATUS.md` — records the completed work and verification.
- `PROJECT_SPEC.md` — updates the Nutrition catalog/library description.
- `DEVELOPMENT_LOG.md` — adds the dated implementation entry.
- `docs/reports/FITTRACK_NUTRITION_UI_UX_IMPLEMENTATION_REPORT.md` — this report.

## Catalog and preservation

The bundled catalog contains exactly:

| ID | Name | Category |
| --- | --- | --- |
| `banana` | Banana | Fruits |
| `apple` | Apple with skin | Fruits |
| `mango` | Mango | Fruits |

These are the three existing fruit entries. Their stable IDs, nutrition values per 100 g, fiber/sugar values, serving weights, aliases/local names, source name/reference, quality, and provenance notes are preserved. The generic description no longer calls fruit a prepared Pakistani dish. The 44 non-fruit bundled rows, including `tomato-raw`, are absent from the current catalog. No user custom-food row or historical meal row is deleted, migrated, rewritten, or invalidated; meal history continues to use its saved food-name and nutrient snapshot, with no new catalog foreign key.

## Source views, filtering, and ownership

`FoodSourceView` represents the origin of displayed data, while `FoodCategory` continues to represent food type.

- **All Foods:** built-in fruits plus current authenticated owner's custom foods.
- **Fruits:** bundled fruit entries only; custom items with category Fruits are excluded.
- **Custom Foods:** only the current owner's custom items, across every existing category.

Category filters remain independent and are available outside the Fruits-only view. Name, local-name, and alias substring search is retained. Combined rows use case-insensitive name ordering with the stable food ID as a tie-breaker. The `IndexedStack` keeps search, source, and category state mounted while navigating to details and back. Request generations prevent an older asynchronous search result from replacing the current query.

The Supabase gateway checks the session owner before reading and applies `owner_user_id` plus `is_built_in = false` filters. It requests deterministic 100-row pages. The repository caches the authenticated owner's custom rows for 30 seconds, up to 10,000 records, and invalidates that cache after create/update/delete. The unauthenticated path does not return custom rows. No schema, RLS policy, or migration was changed.

### Retrieval limitation

Exact existing substring matching across English names, local names, and aliases, plus alphabetical ordering across built-in and custom records, could not be pushed fully to the database without expanding the established query contract/schema. A cold custom-cache load therefore reads bounded gateway pages and assembles them before local filtering and combined pagination. Later searches/page reads use that cache instead of re-fetching every page. The 10,000-row cap fails closed and is reported as custom data unavailable. This is bounded and paginated at the gateway, but it is not server-side search; a large catalog or cold-cache startup can still require several page requests. A future schema/API revision could add indexed server-side search and keyset pagination.

## Meal selection and historical snapshots

The meal form requests the combined repository in 30-row increments and supports Retry for initial and later-page failures. Selection uses the same source views, category filters, search, and owner restrictions as the Food Library. A regression test loads 115 rows and selects record 104.

When editing, the form resolves the existing food ID when available. It keeps the saved food ID, name, and nutrient snapshot for an unchanged selection. If the catalog row is absent, it presents an explicit unavailable state and allows the user to save the retained snapshot or intentionally choose a replacement. If lookup fails transiently, it reports that the item could not be checked and offers retry instead of claiming it was deleted. Choosing another food switches the draft to the newly selected item's nutrient values. Changing quantity while retaining the original food scales the saved snapshot proportionally; changing meal/date/type does not replace the food snapshot. Regression coverage confirms the historical meal row remains readable after custom-food deletion.

## Selected-date propagation

The selected date is normalized through the existing local-calendar-date helper and passed along the route chain:

`NutritionPage → FoodDetailPage → MealEntryFormPage`

Without date context, Food Details still defaults to the current date. Widget coverage verifies both Food Details-to-form behavior and the full selected historical date path from Nutrition. Existing meal records are unchanged.

## Lookup error classification

`CombinedFoodRepository.getById` returns `null` only when a built-in/custom lookup succeeds and the item is genuinely absent. Custom repository failure categories map to a sanitized `FoodLookupException`; the Food Details FutureBuilder shows a retry state for service errors and a distinct “Food not found” state for confirmed absence. No raw database exception is presented.

## UI/UX changes and preserved integrations

- Overview/Foods/Meals navigation uses wrapping labeled chips rather than a cramped horizontal segmented control; each section remains mounted.
- Daily overview cards continue to distinguish consumed values, configured goals, remaining values, and unset goals; a no-meals date now has a clear empty state and route to logging.
- The Food Library labels built-in fruits and custom items, offers source and category filtering, clear empty/failure/retry states, per-100-g nutrition summaries, and an explicit load-more action.
- Food Details identifies category/source, explains the per-100-g basis, scales values by selected portion, and carries the date into logging.
- The custom-food form groups details, per-100-g nutrients, and optional servings; labels include units, validation is shown during interaction, and long category labels no longer overflow narrow enlarged-text screens.
- The meal form keeps a responsive searchable selector and distinguishes unavailable nutrition from lookup failure.
- Both light and dark themes continue to use the centralized Material 3 theme. The form's 320 px/1.5x text regression test passes.

Home Dashboard and Progress continue consuming their existing meal snapshots and Nutrition repositories. Fitness Targets remain owned by the Profile/Fitness Goals flow; Daily Nutrition Goals remain owned by `NutritionGoalsRepository`. No goal repositories, calculations, persistence, ownership boundaries, authentication behavior, five-tab navigation, or cross-feature data contracts were merged or changed.

## Verification

Commands and actual results:

- `flutter pub get` — **exit 0**, dependencies resolved; no dependency upgrade was requested and no dependency constraint was changed. A first sandboxed attempt produced no output and was interrupted; retrying with the existing SDK permission completed successfully.
- `flutter test --concurrency=1 test/features/nutrition/custom_meal_repositories_test.dart test/features/nutrition/food_library_test.dart` — **exit 0**, 19 passed.
- `flutter test --concurrency=1 test/features/nutrition test/features/home test/features/profile test/features/progress` — **exit 0**, 221 passed.
- `flutter analyze` — **exit 0**, no issues found.
- `dart format --output=none --set-exit-if-changed` over the 18 changed Dart source/test files — **exit 0**, 0 files changed.
- `git diff --check` — **exit 0**.

The Flutter CLI had no visible output during initial unapproved sandbox invocations; the local command was stopped and then rerun through the approved SDK execution. Final command results above completed successfully. No full repository-wide test suite, live Supabase request, migration, browser runtime session, or physical-device visual verification was performed. The verification covers relevant Nutrition, Home, Profile, and Progress tests only.

## Remaining limitations

- Custom search currently requires a cold bounded page scan (maximum 10,000 rows) before local exact-contract filtering. Server-side indexed search/keyset paging would require a separately designed gateway/schema change.
- The Flutter tests verify a 320 px viewport and 1.5x text scaling, but do not replace manual Android/Chrome visual review.
- No live Supabase behavior or remote schema was accessed or validated.

No application credentials, migration SQL, Supabase settings, remote resources, or production data were accessed or modified. No commit or push was created.

## Follow-up: Daily Nutrition Overview and Meals refinement

**Date:** 2026-12-15

The Overview now gives the selected date and Daily Nutrition Goals one clear header area. Calorie intake is emphasized against its configured target, with remaining/over-target and completion information. Protein, carbohydrates, and fat share a grouped section with per-nutrient progress, consumed and target amounts, remaining amounts, and explicit unset-goal labels. Meal-type breakdown is grouped in one surface and retains the exact totals from `DailyNutritionSummary`; all calculations, repository contracts, and meal snapshots are unchanged.

The Meals view now presents the selected date as a journal header, shows a daily entry/calorie summary, and groups meals in separate cards with their own entry count and calorie total. Saved food name and consumed quantity remain prominent; macro amounts are secondary supporting details. Edit and Delete are directly visible actions. Delete still requires the existing confirmation dialog and uses the same repository call with `expectedUpdatedAt`. Loading, unavailable/retry, empty-day, and empty-meal-group states remain available.

Files changed for this follow-up:

- `lib/features/nutrition/presentation/daily_nutrition_dashboard_page.dart`
- `lib/features/nutrition/presentation/daily_meals_page.dart`
- `test/features/nutrition/nutrition_dashboard_ui_test.dart`
- `test/features/nutrition/custom_meal_ui_test.dart`
- `DEVELOPMENT_LOG.md`
- `IMPLEMENTATION_STATUS.md`
- `PROJECT_SPEC.md`
- `docs/reports/FITTRACK_NUTRITION_UI_UX_IMPLEMENTATION_REPORT.md`

Regression coverage verifies configured and unset goals, unchanged calorie/macro values, meal-group totals, 320 px/1.5× text rendering in light and dark themes, and discoverable meal actions with deletion cancellation preserving the record. Existing edit/snapshot, repository, empty/error, and integration tests remain in the Nutrition suite.

Final checks for this follow-up:

- `C:\flutter\bin\flutter.bat --suppress-analytics test --concurrency=1 test/features/nutrition` — **exit 0; 63 passed, 0 failed, 0 skipped**.
- `C:\flutter\bin\flutter.bat --suppress-analytics analyze` — **exit 0; no issues found**.
- `C:\flutter\bin\cache\dart-sdk\bin\dart.exe --suppress-analytics format --output=none --set-exit-if-changed lib/features/nutrition/presentation/daily_nutrition_dashboard_page.dart lib/features/nutrition/presentation/daily_meals_page.dart test/features/nutrition/nutrition_dashboard_ui_test.dart test/features/nutrition/custom_meal_ui_test.dart` — **exit 0; 4 files checked, 0 changed**.
- `git diff --check` — **exit 0**; no whitespace errors. Git emitted only LF-to-CRLF conversion notices for modified working-copy files.

The 320 px/1.5× rendering is widget-tested in both themes; no browser or physical-device visual verification was performed. No Supabase operation, migration, dependency change, commit, or push occurred.
