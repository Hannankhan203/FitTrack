# Phase 10 Prompt 02 — Progress Photo Upload & Management

**Date:** 2026-12-09  
**Status:** Implemented; verification results are listed below.

## Summary

Added gallery-only progress photo selection, local preview, validated capture date and optional note, upload state handling, and bounded recent-photo management in the existing Progress destination. The implementation reuses the Prompt 01 photo models, owner-scoped repositories, private Storage adapter, and lifecycle service. It does not add a navigation tab, full photo history, camera capture, or comparisons.

## Files created and modified

- Created `lib/features/progress_photos/presentation/progress_photo_picker.dart` for an injectable gallery picker boundary and safe cancel/denied/unavailable outcomes.
- Created `lib/features/progress_photos/presentation/progress_photo_upload_page.dart` for the image preview, date/note form, validation, lifecycle upload, busy/success/failure/partial-recovery states, and retry guard.
- Created `lib/features/progress_photos/presentation/progress_photo_section.dart` for adding a photo and managing at most three recent records (date/note edit and confirmed single-record deletion).
- Modified `lib/features/progress/presentation/progress_page.dart` to mount the section from the existing authenticated photo repository scope and refresh it when Progress is reselected.
- Modified `lib/features/progress_photos/domain/progress_photo_repository.dart`: deletion treats an already-absent private object as an idempotent cleanup result; metadata failure after object removal is reported as a partial failure so safe reconciliation is possible.
- Added `image_picker: ^1.2.4` to `pubspec.yaml` and resolved it in `pubspec.lock`. The official Flutter package provides gallery access and `XFile` without an image-processing dependency. Its current release supports Flutter 3.41+ and Dart 3.11+; this project targets Flutter 3.47.6/Dart 3.13.5. See [image_picker on pub.dev](https://pub.dev/packages/image_picker).
- Added `NSPhotoLibraryUsageDescription` to `ios/Runner/Info.plist`.
- Updated generated plugin registrants for Linux, macOS, and Windows as produced by `flutter pub get`.
- Modified `test/features/progress_photos/progress_photo_foundation_test.dart`; created `test/features/progress_photos/progress_photo_upload_page_test.dart`.
- Updated `PROJECT_SPEC.md`, `ARCHITECTURE.md`, `IMPLEMENTATION_STATUS.md`, and `DEVELOPMENT_LOG.md`.

## Selection and validation workflow

The picker opens the device gallery only. Cancellation leaves the form unchanged and silent. Access-denied and picker-unavailable outcomes show generic guidance without exposing platform exception text. Selected filenames are limited to JPEG/JPG, PNG, and WebP suffixes, but extensions do not establish validity: upload reads the original bytes and checks the file signature against the MIME type. File length is checked before reading and is constrained to 1 byte through the existing 10 MiB limit; empty and oversized files are rejected. Optional dimensions remain unset because this prompt adds no image-decoding dependency.

Capture date defaults to today using the device's local calendar fields in a date-only carrier. The date picker allows past dates and prevents selecting a future day; the Prompt 01 domain validator is still authoritative at save time. Notes remain optional and use the existing 1,000-character limit. Selected bytes are read only for submission and their mutable buffer is zeroed in `finally`; the page drops the temporary file reference when disposed.

## Upload and failure behavior

The presentation layer creates only a `ProgressPhotoDraft`; it supplies no owner ID, record ID, or Storage path. `ProgressPhotoLifecycleService` asks the existing authenticated metadata repository to create the owner-derived record, uploads through the existing private Storage adapter, and compensates metadata/object state on failure. Upload progress is indeterminate because the adapter does not report byte progress. Duplicate submissions are disabled while pending, after success, and while partial recovery is required.

Compensated upload failures can be retried. A partial failure explains that the user should return to Progress and refresh before considering another upload; the page disables blind retry. The Progress list refreshes when returning from upload. Async results are checked against the repository's current user ID so a session change discards stale results.

## Editing, deletion, and privacy

Only capture date and note are editable; updates use the persisted `updatedAt` optimistic version and show a conflict-specific message. Deletion requires explicit confirmation and uses the existing storage-first lifecycle. Storage failure retains the metadata row in the visible list. If object deletion succeeded but metadata deletion failed, the result is marked partial; retry treats an already-missing object as success and retries the owner-scoped metadata delete. The visible management list is limited to three newest records and is not a history browser.

Photos continue to use the private `progress-photos` bucket and owner-folder policies from migration 013. Signed view URLs exist only in widget memory for rendering; they are not saved. No public URL, third-party host, local persistent image cache, service credential, or live bucket setting was added. Existing five-tab navigation is unchanged.

## Tests and verification

- `flutter pub get` — completed; dependencies resolved.
- `flutter test test/features/progress_photos test/features/progress/presentation/progress_page_test.dart` — **35 passed**.
- `flutter test --concurrency=1` — **477 passed, 1 skipped**. The existing compile-time Supabase environment test skips when no local compile-time configuration is supplied.
- `flutter analyze` — **No issues found**.
- `dart format --output=none --set-exit-if-changed lib test` — **226 files checked, 0 changed**.
- `git diff --check` — **passed**. Git emitted line-ending conversion notices for existing CRLF-normalized working-tree files; there were no whitespace errors.

Focused photo tests cover picker cancellation and access denial, unsupported type, successful lifecycle upload, blocked blind retry after partial failure, signature/size/date model validation, metadata update conflict, storage deletion failure, and safe deletion reconciliation. Existing Progress tests continue to cover the Progress section's surrounding analytics, themes, narrow layout, and five-tab regressions.

## Known limitations

- No physical device was used. Native picker presentation, OS permission prompts, and selected-file survival across process recreation were not device-verified. A file that becomes unavailable before upload produces a retryable message.
- `image_picker` exposes platform permission errors but not a reliable cross-platform “permanently denied” status. Access-denied results therefore direct users to device settings without attempting to infer the OS permission state.
- Migration 013 remains source-only. No live Supabase query, Storage operation, migration, bucket change, account creation, email, or real image upload occurred.
- Full photo history and before/after comparison remain future prompts.

## Corrective verification — lifecycle and UI regressions

The follow-up review added only missing cases to the existing photo tests. Controlled `Completer` fakes now hold upload, edit, and object-delete operations while the test changes the authenticated owner; no Supabase client or device picker is used. The upload tests explicitly verify single execution for repeated submission, an indeterminate loading state with controls disabled, no success before storage completion, distinct compensated and partial errors, and that partial recovery blocks retry until returning to Progress causes a fresh list read.

Lifecycle coverage now asserts the successful object-plus-row deletion path and row disappearance in the visible management list. The metadata-delete-failure case asserts a partial result after the object removal, confirms the row remains for recovery, and then retries with the object fake returning `notFound`; metadata cleanup succeeds safely without requiring the object to exist. Management UI tests also switch accounts during async editing and deletion and confirm that only the new account's photo appears after refresh.

The regressions exposed a small UI privacy issue: a stale upload completion retained the prior selection, while edit/delete account-mismatch branches could leave the prior owner's rows visible. The upload page now clears the selected image/note and suppresses success when the owner changes. The management section discards the old completion and reloads from the current owner before showing rows. The section accepts an optional picker interface for deterministic UI tests; production defaults remain the same gallery picker.

Final corrective verification:

- `flutter test test/features/progress_photos test/features/progress/presentation/progress_page_test.dart` — **43 passed**.
- `flutter test --concurrency=1` — **485 passed, 1 skipped**. The existing compile-time Supabase environment test is skipped when local defines are absent.
- `flutter analyze` — **No issues found**.
- `dart format --output=none --set-exit-if-changed lib test` — **226 files checked, 0 changed**.
- `git diff --check` — **passed**; only Git line-ending conversion notices were printed.

No live Supabase operation, migration, Storage change, account creation, email, or real image upload occurred during corrective verification.
