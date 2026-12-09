# Phase 8 Prompt 02 — Water Logging and Daily Goals

## Executive summary

Added a polished daily Hydration experience linked from the existing Home dashboard. Users can browse today and past local dates, log preset or custom millilitre amounts, view saved entries and daily totals, edit/delete entries, and set/update an explicit daily target. All writes continue through Prompt 01's owner-scoped repositories. The five-tab shell is unchanged, and history analytics/Progress integration remain deferred.

## Files created

- `lib/features/hydration/presentation/hydration_page.dart` — date-selected daily intake, entry editor/list, and goal management.
- `test/features/hydration/presentation/hydration_page_test.dart` — logging, list, errors, date selection, mutations, goals, Home route, theme, and narrow-layout coverage.
- `test/features/hydration/support/fake_hydration_repository.dart` — shared fake state behind separate entry and goal repository contracts.

## Files modified

- `lib/features/home/presentation/home_page.dart` — added a Hydration dashboard card and route while retaining Daily Steps and existing Home content.
- `PROJECT_SPEC.md` — records the implemented daily hydration experience and migration status.
- `ARCHITECTURE.md` — documents Hydration presentation, route, and repository usage.
- `IMPLEMENTATION_STATUS.md` — records Prompt 02 implementation and remaining phase scope.
- `DEVELOPMENT_LOG.md` — dated Prompt 02 change and verification entry.

Prompt 01 models, repositories, migration 011, and database sources were reused without schema changes. No package dependency was added.

## Hydration logging experience

The page provides 150, 250, 350, 500, and 750 ml shortcut chips plus a custom whole-number field. Input must be an integer from 1 through 5,000 ml. The amount is passed as integer millilitres to `HydrationEntryDraft`; no litres or floating-point conversion is used. Empty, fractional, zero, negative, and over-limit values receive inline validation. A saving guard prevents repeated create requests. On a failed write, the amount stays in the field with a sanitized retry message; after a successful persisted create, the page clears the input, reloads saved rows, and confirms the write.

## Daily display, editing, and deletion

Users can navigate to previous dates or open a date picker whose last selectable date is today. The page does not permit future dates. Daily entries are fetched from `HydrationEntryRepository.getForDate`; the displayed total and entry count are calculated only from those persisted results. Empty days display an explicit empty state, while a read failure shows an error and retry action instead of an empty list. Entry timestamps are converted to local time for display.

Editing changes only `amountMl`: `HydrationEntryDraft.editing` retains the original entry date and timestamp, the original ID is sent to the repository, and the row's loaded `updatedAt` is passed as the expected version. A stale conflict leaves the stored row unchanged, presents a message, and retains the attempted amount for reopening/retry. Delete requires confirmation and uses the loaded `updatedAt`; success refreshes totals/list, and failure leaves the entry visible with retry guidance. No bulk-delete action exists.

## Daily goal management

The goal card distinguishes `Not set` from a failed goal read. The user can create or edit an explicitly supplied whole-number target from 1 through 15,000 ml. Blank/missing targets are not populated automatically; there is no clear/delete behavior because the existing repository contract has none. Saves use the current authenticated owner through the existing repository and optimistic `updatedAt` for edits. Failed values are retained in page state so reopening the dialog allows retry. Duplicate saves are blocked while the goal request is pending.

## Navigation, validation, and accessibility

Hydration is opened from a Home card; no sixth bottom-navigation destination is added. The page uses Material 3 theme colors, scrollable content, semantic button/input labels, tooltips for entry actions, confirmation for destructive deletion, and numeric keyboards for ml inputs. Tests cover light/dark and a narrow 320 px viewport. All date selection reuses Prompt 01's local date-only representation; timestamps remain distinct instants.

## Verification

- `flutter pub get` — completed; no dependency changes. Five packages have newer versions outside the current dependency constraints.
- Focused `flutter test --concurrency=1 test/features/hydration` — **29 tests passed**.
- Full `flutter test --concurrency=1` — **379 passed, 1 skipped, 0 failed**. The skipped compile-time configuration test requires local Supabase defines.
- `flutter analyze` — **No issues found**.
- `dart format lib/features/hydration lib/features/home/presentation/home_page.dart test/features/hydration` — **14 files checked, 0 changed** on the final pass.
- `git diff --check` — **passed**. Git emitted only LF-to-CRLF working-copy notices for text files.

No live Supabase service, SQL engine, migration, account, or user data was accessed. No network or physical-device verification is claimed.

## Known limitations and remaining work

- Prompt 03 remains for hydration history and related analytics/integration requirements; Prompt 04 remains for final QA/integration.
- Daily history is not browsed in this prompt. The date picker currently supports dates from 2000 through today.
- Migration `202612090011_hydration_tracking.sql` remains source-only. RLS, database query behavior, and optimistic concurrency have fake/source coverage only.
- Reminders, notifications, wearable connections, and automatic sensor recording are not implemented.
