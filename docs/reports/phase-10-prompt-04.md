# Phase 10 Prompt 04 — Before-and-After Comparisons

## Summary

Added a private, chronological progress-photo comparison experience using existing saved photos. Users choose an earlier and a later photo from a bounded history timeline. The screen shows both original images side by side where there is room and vertically stacked on narrow screens, together with each capture date and the elapsed calendar days. The feature is reachable from the Progress photo section and the photo-history page without changing the five-tab navigation.

## Selection, ordering, and timeline

`ProgressPhotoComparison` validates that the two records are distinct, have the same owner, and have different dates in strict earlier-to-later order. It exposes elapsed time based on UTC-normalized year/month/day values, not capture timestamps. `chronologicalProgressPhotos` sorts oldest first with a stable ID tie-breaker. The UI also re-reads each selected ID through the existing owner-scoped metadata repository before accepting the selection.

The timeline is bounded to pages of 30 and uses the existing cursor filter. When launched from history, its loaded page, cursor, and date filters are supplied to the comparison route so the gallery context remains available when returning. An explicit timeline load-more action requests subsequent pages. The initial empty state explains that two photos with different capture dates are needed. If a selected photo no longer exists or no longer belongs to the active owner, its selection is cleared and a replacement is required.

## Comparison presentation and privacy

The comparison uses consistent 4:3 display panels and `BoxFit.contain`, preserving each source image's aspect ratio without cropping, stretching, or altering pixels. Panels are side by side when the available width permits and stacked on narrow screens. Earlier/later headings, capture dates, semantic image labels, and elapsed calendar days distinguish the pair. Light/dark themes use the Material 3 theme. No reveal slider was added; the two-image layout keeps full originals visible without alignment cropping.

Signed URLs are obtained through the existing in-memory `ProgressPhotoUrlCache`; neither public URLs nor persisted signed URLs are introduced. The history route passes its cache to comparison. Account changes clear selected records and visible rows, rebind/clear cached image state, and invalidate asynchronous metadata and URL responses. The Progress entry point and history action reuse existing repositories and routes; no upload flow, tab, storage adapter, or Supabase client was added.

## Files created and modified

- Created `lib/features/progress_photos/domain/progress_photo_comparison.dart` for pair validation, elapsed calendar days, and chronological ordering.
- Created `lib/features/progress_photos/presentation/progress_photo_comparison_page.dart` for bounded timeline selection, responsive comparison, loading/error/missing states, and session isolation.
- Modified `lib/features/progress_photos/presentation/progress_photo_history_page.dart` to open comparison with current history context and shared URL cache.
- Modified `lib/features/progress_photos/presentation/progress_photo_section.dart` to add the Progress entry point without changing navigation destinations.
- Modified `test/features/progress_photos/progress_photo_history_test.dart` with domain, navigation, layout, cache, missing-photo, image-error, theme, and account-switch regressions.
- Updated `PROJECT_SPEC.md`, `ARCHITECTURE.md`, `IMPLEMENTATION_STATUS.md`, and `DEVELOPMENT_LOG.md`.

## Tests and verification

- `flutter pub get` — completed successfully; no dependency changes were needed.
- Focused photo-history tests — **18 passed**.
- Focused Progress plus all progress-photo tests — **62 passed**.
- Full `flutter test --concurrency=1` — **504 passed, 1 skipped**. The skipped compile-time configuration test requires `config/supabase.local.json` defines; no real configuration or live service was used.
- `flutter analyze` — **No issues found**.
- `dart format --output=none --set-exit-if-changed lib test` — **232 files checked, no formatting changes required**.
- `git diff --check` — **passed**.

## Limitations and deferred work

- Migration 013 remains source-only; it was not deployed or executed. No live Supabase/Storage calls, account creation, real photo uploads, or physical-device verification occurred.
- The optional reveal slider was omitted. Side-by-side and stacked modes retain the original images and do not require cropping to align different source dimensions.
- Comparison is limited to saved progress-photo dates and makes no claims about causes, measurements, body composition, or health outcomes.

Prompt 04 is complete. Prompt 05 has not been started.
