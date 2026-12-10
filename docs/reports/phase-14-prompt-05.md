# Phase 14 Prompt 05 — Privacy Controls & Data Protection

**Date:** 2026-12-11  
**Status:** Implemented and source/test verified; no live service or device verification.

## Executive summary

The existing Settings architecture now includes a Privacy Information page that explains current data handling and links to existing profile, export, and account-deletion screens. Audit findings led to three focused protections: supported new progress-photo uploads have embedded metadata removed, Supabase session and PKCE values are persisted in platform secure storage rather than ordinary preferences, and temporary export archives use a focused cleanup lifecycle. A user-facing nutrition validation error was also changed to avoid showing raw exception text.

The five primary navigation destinations, existing Settings routes, owner-scoped access patterns, private photo bucket, and installation-local preferences remain in place. No privacy toggle, analytics service, tracking integration, permission, migration, or live Supabase operation was added.

## Preliminary audit findings

- Authentication already used the identity-aware session controller, Supabase Auth, PKCE recovery, sanitized setup/auth results, and post-await owner checks. A source scan found startup diagnostics limited to debug mode and based on the safe setup-error representation. One nutrition validation path returned an `ArgumentError.message` to UI; it now displays a fixed sanitized validation message.
- Profile, fitness, workout, cardio, steps, nutrition, hydration, weight, and photo repositories use authenticated ownership boundaries. These client checks complement RLS and are not a replacement for server authorization.
- Account export already uses the active session and owner-scoped reads, includes available private photo bytes, excludes raw photo paths/public URLs, and distinguishes unavailable data from empty data. Account deletion is implemented as migration/function source and requires deployment by the project owner.
- Progress photos already use the private `progress-photos` bucket and owner-folder policies in migration source. Signed URLs are short-lived and held in memory; identity changes and disposal clear viewer state. Comparison validates same-owner photos. Upload/delete lifecycle compensation and partial-recovery states were already present.
- Appearance and reminder preferences are stored locally via SharedPreferences, persist across sign-out/account switches, and are not synchronized. Other account-owned screen state is refreshed or cleared on identity replacement/sign-out. Export archives exist temporarily for OS sharing and are cleaned after the share result or page disposal.
- The Supabase Flutter defaults stored session data in SharedPreferences; PKCE verifier state also used the SDK's regular preference-backed implementation. This was the principal new at-rest privacy gap. Session and PKCE data now use platform secure storage, with one-time migration from the legacy keys.
- Android base manifest has no media, storage, location, or background-collection permission. iOS retains its photo-library usage description for the system picker. No new permission or platform identifier was introduced. Android app backup is disabled to avoid restoring encrypted secure-storage values without the corresponding device keystore key.
- All 14 migration sources and the private photo Storage policies were reviewed. Owner-scoped policies and the account-deletion write-freeze source remain intact. Migration 014's deletion progress is service-only; its security-definer helper is restricted and has a fixed search path. No SQL change was needed.

## Current data and storage inventory

| Data | Storage and access |
| --- | --- |
| Account identity, email, and auth session | Supabase Auth; session/refresh material is stored by the SDK through the new platform secure-storage adapter. Passwords are entered for Auth operations and are not persisted by app code. |
| Profile and fitness details, targets, and history | Supabase tables accessed through authenticated owner-scoped repositories and intended to be protected by RLS. Actual deployed policies were not queried. |
| Progress-photo metadata and bytes | Owner metadata in Supabase; bytes in private Storage owner folders. Viewing uses short-lived signed URLs in memory. |
| Appearance and reminder choices | Installation-local SharedPreferences, independent of the signed-in account. Reminder choices are saved preferences only; no OS permission, schedule, or delivery exists. |
| Export archive | Temporary app cache file created for the OS share sheet; cleanup runs on completion/failure and page disposal. Provider/share-sheet copies remain outside app control. |
| Bundled exercise and food catalogs | App-bundled data, not per-user records. Analytics/chart summaries are derived from saved activity, not a separate analytics service. |

The app source contains no analytics, advertising, location, or background-activity collection integration. This describes current source behavior and does not make a legal or certification claim.

## User-facing privacy information and controls

Added [PrivacyInformationPage](../../lib/features/settings/presentation/privacy_information_page.dart) and a Settings entry. The page covers:

- Account/profile, fitness/workout, nutrition, hydration, weight, and activity categories.
- Remote Supabase records versus installation-local preferences.
- Private progress-photo storage and signed viewing URLs.
- Auth/session use, export, sign-out versus permanent account deletion, and provider-controlled backup retention.
- Not-currently-implemented analytics, advertising, location, background collection, and reminder delivery.

Its controls route to the existing Profile editor and Personal Data page. That page already provides export and account-deletion entry points, so no duplicate forms or misleading global privacy toggle were added. Copy explicitly states that the screen is an app behavior description, not a legal or compliance certification.

## Progress-photo privacy

Added `sanitizeProgressPhotoMetadata` and invoked it before the existing upload lifecycle. The sanitizer is fail-closed for invalid/unsupported/corrupt inputs and enforces the current maximum byte size after transformation.

- JPEG files are decoded, EXIF orientation is applied to pixels, EXIF/ICC/text metadata is cleared, and the image is encoded again at quality 95. Inputs above 50 megapixels are rejected to bound processing.
- PNG chunks carrying EXIF, text, and timestamp metadata (`eXIf`, `tEXt`, `iTXt`, `zTXt`, `tIME`) are removed while image chunks are preserved.
- WebP `EXIF` and `XMP ` chunks are removed; `VP8X` feature flags and RIFF size are corrected.
- Newly uploaded metadata records the sanitized byte length. The page clears source and sanitized byte buffers after the lifecycle finishes.
- Existing remote photos are not downloaded, rewritten, or destroyed. Historical images may still contain metadata; no claim is made that all stored photos are sanitized.

Private bucket and owner-folder rules were preserved. No public URL generation was added. Existing memory-only signed URL expiration, identity invalidation, and same-owner comparison protections remain. Exported private photo bytes remain inside the short-lived export archive lifecycle.

## Sensitive data, local state, and permissions

`SecureSupabaseAuthStorage` implements Supabase local session storage and GoTrue async PKCE storage using `flutter_secure_storage`. On initialization, it migrates only the configured project session key from SharedPreferences; PKCE values migrate lazily when read. Values are removed from legacy preferences only after secure persistence. Sign-out deletes the auth session key, not unrelated preference values. Tests cover these migration, deletion, and preference-preservation behaviors. The Android manifest sets `allowBackup=false` for compatibility with encrypted values bound to Android Keystore material.

No credentials, tokens, private paths, archive contents, or fitness records are added to logs. Authentication initialization errors are represented by sanitized categories. Nutrition validation errors no longer expose raw model exception text. Startup diagnostic output remains debug-only and does not print URL/key values.

No Android media/storage/location permission was introduced. iOS photo selection continues to use the system picker and its existing usage description. Physical platform behavior and backup/restore behavior were not tested on devices.

## Database and policy source review

Reviewed migration sources 001–014, including owner RLS, private progress-photo Storage policies, account deletion's restrictive write-freeze, and RPC/table grants. Existing source tests cover the private photo bucket/owner path and migration 014's service-only operation table, fixed-search-path security-definer helper, restrictive policy behavior, and role grants. No policy/source changes were needed for this prompt. Built-in catalogs remain separate from owner-owned custom data. No migration was run, deployed, or modified and no live project was accessed; source inspection is not proof of deployed RLS or Storage configuration.

## Files changed

- **New:** `lib/features/settings/presentation/privacy_information_page.dart`, `lib/features/progress_photos/domain/progress_photo_privacy.dart`, `lib/features/account_data/presentation/personal_data_archive_sharer.dart`, and focused tests for those behaviors plus secure auth storage.
- **Updated:** Settings privacy navigation, photo upload sanitization, personal-data temporary archive sharing, Supabase initializer secure storage injection, sanitized nutrition validation messaging, `pubspec.yaml`/`pubspec.lock`, generated Flutter plugin registrants for the secure-storage plugin, and Android `allowBackup=false`.
- **Documentation:** `PROJECT_SPEC.md`, `ARCHITECTURE.md`, `IMPLEMENTATION_STATUS.md`, `DEVELOPMENT_LOG.md`, and this report.
- No SQL migration, Edge Function, authentication behavior, five-tab navigation, or unrelated platform identifier was changed.

## Verification

- `flutter pub get` — **passed** (`Got dependencies!`; 25 newer incompatible package versions were reported as informational).
- Focused command covering secure-auth storage, photo sanitization/upload, personal-data export/sharing/deletion, Settings, authentication, and nutrition error regression — **73 passed, 0 failed**. Final Settings/privacy disclosure suite — **13 passed, 0 failed**.
- `flutter test --concurrency=1 --reporter compact` — **670 passed, 1 skipped, 0 failed**. The skipped test requires compile-time Supabase configuration.
- `flutter analyze` — **No issues found**.
- `dart format --output=none --set-exit-if-changed lib test` — **Formatted 300 files (0 changed)**.
- `git diff --check` — **passed**. Git printed CRLF conversion advisory messages only.
- `flutter pub get` and Flutter checks required the SDK cache to create its lockfile outside the workspace; approved execution completed successfully.

## Remaining limitations

- Supabase database, Storage, RPC grants, migration 014, and deletion function were not queried or deployed. Live ownership enforcement is unverified.
- No real account, credentials, email, photo upload, export share, or deletion was used. No physical-device, platform build, secure-storage restore, or picker/share-sheet verification is claimed.
- Provider backups/log retention and OS share targets are provider-controlled and cannot be purged by this client.
- Only new supported JPEG/PNG/WebP uploads are sanitized; historical photos remain unchanged. Unsupported/corrupt formats fail validation.
- No legal, GDPR, HIPAA, or other compliance claim is made. Prompt 06 has not started; no commit was created.
