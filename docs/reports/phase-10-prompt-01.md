# Phase 10 Prompt 01 — Transformation Gallery Architecture, Domain Models, Database & Storage Foundation

**Date:** 2026-12-09  
**Status:** Implemented. Prompt 02 and later prompts were not started.

## Implementation summary

Created the architecture and persistence foundation for private progress photos. The feature separates metadata persistence from private object storage, derives identity from the existing authenticated Supabase session, and coordinates upload/delete operations with explicit compensation behavior. Capture dates reuse FitTrack's local-calendar date-only utility; storage paths, not URLs, are persisted. Dependency injection uses the existing Supabase client and leaves the five-tab shell unchanged. No gallery UI, camera, image picker, comparison screen, or new package was added.

## Files created

- `lib/features/progress_photos/domain/progress_photo_values.dart` — UUID, date, MIME/extension/signature, file-size, dimension, and note validation helpers.
- `lib/features/progress_photos/domain/progress_photo.dart` — immutable photo metadata, owner-free create draft, editable metadata update, chronological filter, and immutable page.
- `lib/features/progress_photos/domain/progress_photo_repository.dart` — separate metadata and object-storage contracts, typed results/failures, lifecycle coordinator, and injected repository bundle.
- `lib/features/progress_photos/data/progress_photo_gateway.dart` — metadata/object gateway interfaces and Supabase adapters for table and private Storage operations.
- `lib/features/progress_photos/data/supabase_progress_photo_repositories.dart` — owner-derived metadata repository and private object-storage repository.
- `lib/features/progress_photos/presentation/progress_photo_repository_scope.dart` — repository scope for future presentation code.
- `supabase/migrations/202612090013_progress_photos.sql` — source-only metadata table, RLS, bucket provisioning, and storage-object policies.
- `test/features/progress_photos/progress_photo_foundation_test.dart` — focused domain, repository, lifecycle, storage, and migration-contract tests.

## Files modified

- `lib/app/auth_startup.dart` — creates the photo repositories from the already initialized Supabase client.
- `lib/app/fit_track_app.dart` — exposes the repository bundle through the app's inherited scope.
- `lib/main.dart` — wires the bundle into app composition.
- `test/app/auth_startup_test.dart` — verifies configured and unavailable startup selection.
- `test/features/hydration/support/fake_hydration_repository.dart` — made its update clock monotonic relative to the edited row. The full suite on the current date exposed a preexisting fixed-noon fake timestamp that could fall before a test row's real `created_at`, causing validation failure unrelated to gallery behavior.
- `PROJECT_SPEC.md`, `ARCHITECTURE.md`, `IMPLEMENTATION_STATUS.md`, and `DEVELOPMENT_LOG.md` — documented the new foundation and scope.

## Domain models and validation

`ProgressPhoto` carries a stable UUID, authenticated owner, canonical private object path, capture date, creation/update UTC timestamps, MIME type, byte size, optional dimensions, and optional note. Dates use existing calendar-component-preserving `stepsCalendarDate` / `formatStepsDate` utilities and future dates are rejected in model/draft validation. The model rejects path/owner/ID mismatch and mismatched file extension/MIME.

`ProgressPhotoDraft` intentionally has no user ID, object path, signed URL, or caller-selected stable ID; the repository creates a UUID v4 and canonical `{owner}/{photo-id}.{extension}` path. `ProgressPhotoUpdate` changes only capture date and note. Filters cap page size at 100 and use an exclusive chronological `(capture_date, id)` cursor. Returned page contents are immutable.

Accepted content types are JPEG (`.jpg` or `.jpeg`), PNG (`.png`), and WebP (`.webp`). At upload, the initial file signature must agree with its declared MIME type. Empty content and files over 10 MiB are rejected. Dimensions are optional but must be supplied as a pair in the range 1–100,000. Notes are nullable and limited to 1,000 characters. No image resizing, decoding, or metadata inference is introduced.

## Repository, ownership, and lifecycle design

Metadata and storage have separate repository interfaces. Metadata operations include create, fetch-by-ID, bounded chronological paging, update, and delete. The Supabase implementation derives owner identity from the current client session; it never accepts a presentation owner ID. Queries include owner filters, decoded rows are owner-checked, sessions are checked again after asynchronous operations, and edits/deletes compare the expected `updated_at` timestamp. Failures are typed and raw SDK messages are not propagated.

The storage adapter always uses the private `progress-photos` bucket, checks the authenticated owner and owner-prefixed path, disables upsert, and uploads only bytes matching the validated declared MIME and byte size. Signed URLs are produced on demand, returned only in memory, and capped at one hour. URLs are not part of model serialization or database rows.

`ProgressPhotoLifecycleService` writes metadata then uploads the image. If upload fails, it tries to delete the possible partial object and then compensates by deleting the metadata row. If cleanup fails, it returns `partialFailure` and retains metadata so the caller can recover rather than claiming the operation succeeded. Deletion first verifies the current metadata row, deletes the object, and only then removes metadata. A storage failure keeps metadata and is surfaced as failure. If metadata deletion fails after object removal, the service also returns failure; a retry can safely repeat the idempotent storage removal.

## Migration and private storage policy

`202612090013_progress_photos.sql` creates `public.progress_photos` with UUID primary key, `auth.users(id)` owner foreign key, unique path, date-only capture date, allowed MIME and byte-size checks, paired dimensions, bounded notes, UTC timestamps, an owner/date/ID index, and the existing timestamp trigger function. RLS is enabled; authenticated SELECT/INSERT/UPDATE/DELETE policies require `auth.uid() = owner_user_id`, and public/anonymous table grants are revoked.

The same source provisions a non-public `progress-photos` bucket with a 10 MiB maximum and JPEG/PNG/WebP allowlist. Storage object select/insert/update/delete policies require the private bucket, a single folder matching `auth.uid()`, and a UUID filename with a supported extension. Metadata path checks require the UUID to match the record ID and folder owner, with a format-compatible extension. Date-only future validation remains in Dart/UI because no user timezone is stored for an accurate database “today” check.

The migration is source only. It was not executed, deployed, or connected to a Supabase project. No live bucket was created or modified.

## Tests and verification

- `flutter pub get` — completed; no dependency was added. Five newer transitive package versions remain outside current version constraints.
- Focused command: `flutter test --concurrency=1 test/features/progress_photos/progress_photo_foundation_test.dart test/app/auth_startup_test.dart` — **23 passed** (21 progress-photo tests and 2 startup tests).
- Additional focused regression command: `flutter test --concurrency=1 test/features/progress_photos/progress_photo_foundation_test.dart test/features/hydration/presentation/hydration_page_test.dart test/app/auth_startup_test.dart` — **42 passed** when validating the monotonic hydration test fake.
- Full command: `flutter test --concurrency=1` — **471 passed, 1 skipped; all other tests passed.** The skipped test needs compile-time Supabase values from `config/supabase.local.json`, which were not supplied. No network access or live backend operation was used.
- `flutter analyze` — **No issues found** (final run after all code/test changes).
- Formatting: `dart format --output=none --set-exit-if-changed lib test` — **222 files checked; 0 changes required.**
- `git diff --check` — **passed.** Git emitted only LF-to-CRLF working-copy notices for existing text-file line-ending settings.
- `flutter pub get` — completed with no dependency additions or `pubspec.lock` diff; five newer versions are outside the package's current constraints.

## Known limitations and deferred work

- Migration 013 is not deployed, so SQL syntax, RLS behavior, bucket provisioning, and storage policies have not been exercised against PostgreSQL/Supabase.
- No physical device, real credentials, test user, real photo, network upload, or live database was used.
- No UI, image picker/camera, image decoding/thumbnail generation, before/after comparison, or photo editing UX is part of Prompt 01.
- Metadata and object storage cannot share a transaction. Lifecycle coordination uses best-effort compensation and returns a typed partial-failure result when cleanup cannot complete.
- Photo records are private personal data. Signed viewing URLs are temporary and can be used by anyone who obtains the URL until their configured expiry; the app does not persist or log them.

## Scope confirmation

Only Phase 10 Prompt 01 foundation work was implemented. No sixth tab was added and no later prompt was started. No live Supabase operation was performed.
