# Phase 7 Prompt 01 — Food Database and Pakistani Catalog

**Date:** 2026-12-09  
**Status:** Implemented; source-only database migration; no live Supabase operations.

## Executive summary

Implemented the first nutrition feature foundation: validated food domain models, a bundled offline catalog of 47 commonly recognized foods, a deterministic searchable repository, category filters, food details, and nutrient scaling for selected portions. The existing five-tab shell and all authentication, workout, cardio, profile, progress, and Daily Steps behaviors are preserved. No custom-food creation or meal logging was added.

## Catalog and provenance

The 47 stable-ID entries span breads, rice and grains, daal/lentils, chicken, beef/mutton, seafood, eggs, vegetables, legumes, fruits, dairy, snacks, breakfast, and cooking ingredients. They include roti/chapati, naan, paratha, boiled rice, chicken biryani, chicken karahi, tikka, daal chawal, daal mash, chana masala, nihari, haleem, kebabs, samosa, pakora, bun kebab, aloo paratha, egg, omelette, yogurt, milk, lassi, banana, and apple, plus additional staples and dishes. Search aliases include common Roman spellings; Urdu/local names are stored for selected entries.

Thirty-five entries currently include a per-100 g nutrition record; the other twelve remain searchable with nutrient data explicitly unavailable. No macro or calorie recommendation is generated. Unreported fiber, sugar, and saturated fat remain null and render as “Not reported.” Values are marked as reference data with recipe-variation notes; they are not claimed to represent every household or restaurant preparation. Cooked dish values vary with ingredients, edible yield, oil and method. Catalog servings (where provided) are explicit catalog weights, generally useful portions, not a universal serving-size rule. The UI also offers explicitly labeled 100 g and 150 g comparison portions.

Selected sources:

- The FAO/INFOODS [Food Composition Table for Pakistan](https://www.fao.org/infoods/infoods/tables-and-databases/pakistan/en/) reports food composition on an edible-portion basis, including staples and traditional foods. The data file cites the corresponding [Pakistan table PDF](https://www.fao.org/fileadmin/templates/food_composition/documents/regional/Book_Food_Composition_Table_for_Pakistan_.pdf).
- Khan et al. prepared and analyzed standardized recipes for thirty commonly consumed Pakistani dishes in [“Developing a meal-planning exchange list for commonly consumed Pakistani dishes,” *Progress in Nutrition* (2019)](https://www.mattioli1885journals.com/index.php/progressinnutrition/article/download/6928/7720). The catalog cites this source for prepared dishes such as biryani, karahi, haleem, nihari, daal mash, and vegetable dishes. Its tested recipes are not universal recipes.
- The samosa entry cites [USDA FoodData Central](https://fdc.nal.usda.gov/) (FNDDS samosa record 2708730) as a general composition reference; this is not represented as a Pakistan-specific laboratory measurement.

Some starter staple values are transcribed from the cited Pakistan food composition table. Source-specific raw/cooked/prepared distinctions and provenance notes are kept with each entry where represented. No nutrient values are invented to fill catalog gaps. Independent nutritionist review and verification against current recipe variants have not been performed.

## Domain and serving calculations

- `FoodItem` is immutable and validates stable slug IDs for built-ins, UUID IDs and owner UUIDs for future custom entries, names, aliases, description, ownership, timestamps, and provenance/nutrition consistency. Built-in records cannot carry an owner; persisted custom records require their owner and both timestamps. Built-in records can carry database timestamps when loaded from a future seed table.
- `FoodCategory` exposes stable category identifiers and user-facing labels.
- `FoodNutrition` stores nullable, finite, non-negative nutrient values per 100 g; fiber cannot exceed reported carbohydrates and saturated fat cannot exceed reported fat. Optional nutrients remain nullable.
- `FoodServing` requires a stable serving identifier, readable label, and finite positive gram weight bounded to 20 kg.
- For a selected serving of `W` grams, every reported nutrient is scaled as `per100g × W / 100`; source values are not mutated. Missing values remain missing.
- `FoodProvenance` carries source name/reference, data quality and limitations. Unsupported foods have null nutrition and the `unavailable` quality.

Serialization uses stable snake-case keys and validates on deserialization. Validation errors identify the field only and do not echo untrusted values.

## Repository and UI behavior

`FoodRepository` exposes stable ID lookup and bounded browse calls. `BuiltInFoodRepository` is local-only, requires no network or authentication, trims/lowercases search terms, searches English name, Urdu/local name and aliases, combines category filters, sorts by normalized English name and stable ID, and rejects negative offsets or page sizes outside 1–100.

The Nutrition tab retains its place in the existing five destinations. The searchable library has a horizontal category selector, paginated “Load more” behavior, nutrient highlights per 100 g, and explicit unavailable-value labeling. Tapping a card pushes `FoodDetailPage`; popping returns to the still-mounted library with query and selected category retained. Details show descriptions, category, available provenance, nullable nutrients, selectable 100 g/150 g portions and any catalog-defined serving. Long content remains scrollable; light/dark and narrow-width widget tests cover rendering. Invalid IDs and lookup failures show safe states.

## Database foundation

Added source-only migration `supabase/migrations/202612090008_food_catalog.sql`, after migration 007. `public.food_items` stores stable text IDs, optional `auth.users(id)` owner UUID, built-in/custom discriminator, names/category/aliases, per-100 g numeric nutrients, JSON serving definitions, provenance, and timestamps. Checks validate categories, ownership/ID shape, positive text lengths, nutrient non-negativity and consistency, and serving-array type. Indexes support owner/category browsing, alias matching and English full-text search. The existing `fittrack_set_updated_at()` trigger is used. RLS permits authenticated reads of global built-ins and own custom records; insert/update/delete policies require non-built-in data with `owner_user_id = auth.uid()`. Public and anonymous table access is revoked. Built-ins are still sourced from the bundled Dart data, not seeded or fetched from Supabase.

The migration was reviewed as source only and **was not executed or deployed**. No live database, account, or user-data operations occurred.

## Files created and modified

Created:

- `lib/features/nutrition/domain/food_category.dart`
- `lib/features/nutrition/domain/food_item.dart`
- `lib/features/nutrition/domain/food_nutrition.dart`
- `lib/features/nutrition/domain/food_page.dart`
- `lib/features/nutrition/domain/food_provenance.dart`
- `lib/features/nutrition/domain/food_repository.dart`
- `lib/features/nutrition/domain/food_serving.dart`
- `lib/features/nutrition/domain/food_validation_exception.dart`
- `lib/features/nutrition/data/pakistani_food_catalog.dart`
- `lib/features/nutrition/presentation/food_repository_scope.dart`
- `lib/features/nutrition/presentation/food_detail_page.dart`
- `supabase/migrations/202612090008_food_catalog.sql`
- `test/features/nutrition/food_catalog_test.dart`
- `test/features/nutrition/food_library_test.dart`
- This report.

Modified:

- `lib/features/nutrition/presentation/nutrition_page.dart` — replaces placeholder with the food library.
- `lib/app/fit_track_app.dart` — injects the default offline food repository.
- `test/widget_test.dart` — asserts the Food Library is visible while all five tabs remain intact.
- `PROJECT_SPEC.md`, `ARCHITECTURE.md`, `IMPLEMENTATION_STATUS.md`, `DEVELOPMENT_LOG.md` — updated permanent documentation.

## Verification

Focused nutrition tests: **9 passed**. Five-tab widget tests: **5 passed**. Full suite: **320 passed, 1 skipped**; the skip is the pre-existing compile-time Supabase configuration test, which requires local dart defines. `flutter analyze`: **No issues found**. `dart format lib/features/nutrition lib/app/fit_track_app.dart test/features/nutrition test/widget_test.dart`: completed, **16 files checked, 0 changed** on the final pass. `git diff --check`: **passed** (Git emitted only its configured LF-to-CRLF working-copy notices).

No physical-device verification was performed. No dependencies were added. The migration has not been deployed.

## Remaining for Prompt 02/03

- Prompt 02 may add owner-authenticated custom food create/edit/delete flows atop the migration, with an explicit strategy for local catalog plus custom rows.
- Prompt 03 may add meal logging and meal/day nutrition aggregates, without changing the sourced catalog or portion rules.
- Current serving weights should receive nutrition-domain review; catalog values and recipe assumptions should be independently verified before production health decisions rely on them.
