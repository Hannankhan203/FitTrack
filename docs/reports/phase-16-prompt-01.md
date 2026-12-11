# Phase 16 Prompt 01 — Release QA Baseline & Test Strategy Audit

- **Date:** 2026-12-11
- **Scope:** Source, test-suite, documentation, and Android/iOS project-file audit. No production code, tests, dependencies, credentials, or backend state were changed.

## Executive summary

The current Flutter application has broad deterministic test coverage across authentication, account-owned fitness features, settings, dashboards, and integration contracts. The fresh serialized full-suite run passed **692 tests with 1 expected skip**. The skipped test requires `config/supabase.local.json` compile-time configuration; that local file was not opened or inspected. `git diff --check` passed before this report was added.

Two release decisions remain visible in source: Android release builds are configured to use the debug signing configuration, and Android/iOS identifiers and the auth callback scheme still use `com.example.fittrack`. Backend behavior is source- and fake-tested only; no deployed schema, RLS, Auth redirect, Storage, or Edge Function behavior is certified. Analyzer and format verification were started but had not returned output or exit status at report time; they remain unverified. No Android/iOS build, emulator, or physical-device verification was performed.

## Repository and test architecture

`lib/main.dart` initializes Flutter error handling, validates compile-time Supabase configuration, invokes the typed initializer, constructs repository implementations, and injects them into the app. Authentication state is represented by the session controller and auth gate; account identity changes remount account-scoped navigation. Repository scopes keep UI code independent of concrete Supabase gateways. The app uses a persistent five-destination Material 3 shell (Home, Workouts, Nutrition, Progress, Profile), light/dark themes, and app-resume/tab-reactivation refresh signals.

Tests are organized by app, core, contracts, and feature domain/data/presentation. The current tree contains 88 Dart test files. Tests predominantly use deterministic fakes and injected gateways; schema contract tests compare application assumptions with migration source and do not assert the deployed database. Bundled exercise and food catalogs work offline; account-owned records use online-first repositories. Device preferences are installation-local.

## Feature coverage matrix

| Feature area | Source/test coverage observed | External or device verification still needed |
|---|---|---|
| Authentication and session | Startup/config validation, sanitized initialization failures, registration/login/logout/recovery, secure storage, identity changes and navigation reset | Real Auth provider, email confirmation/recovery delivery, redirect allowlist, warm/cold native deep links |
| Profile and fitness goals | Models, validation, onboarding, edits, nullable targets, unit conversion, owner-scoped repositories and UI | Live migration/RLS and real account persistence |
| Exercise library | Offline built-in catalog, search/filter state, custom exercise ownership and detail rendering | Native back behavior and device accessibility review |
| Workout templates and sessions | Atomic template RPC contract, ownership, ordering, active logging, history, analytics and UI states | RPC/migration behavior against staging PostgreSQL and representative data volume |
| Cardio and daily steps | Logging, validation, filters/history, pagination, goal states, stale-account protection | Staging RLS and device date/time behavior |
| Food, meals and nutrition | Local catalog, custom food/meal persistence, nullable/manual targets, dashboard and trends | Staging persistence and realistic catalog/search performance |
| Hydration and weight | Logging, goals, history, unit conversion, BMI eligibility and charts | Staging RLS, representative history performance, device layout review |
| Progress photos | Upload/delete compensation, private gallery, account switching, optimistic edits, comparison | Private Storage policies, signed URLs, native picker/camera and memory on device |
| Home and Progress | Aggregated summaries, explicit empty/unavailable/partial states, activity, goal and weekly analytics | Performance profiling against realistic data and staging failures |
| Settings and privacy | Local preferences, privacy disclosure, export/deletion source contracts and sanitized errors | OS share sheet, deployed deletion function, backup/provider behavior and live RLS |

The matrix summarizes the source and tests inspected; it does not certify deployed backend behavior.

## Test strategy and baseline

| Scenario | Existing automated strategy observed | Release QA follow-up |
|---|---|---|
| Valid, invalid, boundary, zero, and nullable inputs | Domain/model/repository tests across feature directories | Keep boundary tests with each new behavior |
| Empty, missing, loading, unavailable, and retry | Feature fake repositories and widget tests | Exercise representative offline/timeout conditions on staging |
| Create, edit, delete, duplicate submission | Repository and UI flow tests; confirmations and retry retention | Include repeated taps and process interruption in device smoke tests where material |
| Ordering, pagination, partial results, stale writes | Cursor, optimistic version, and partial-history tests | Load-test with realistic history sizes and deployed indexes |
| Account switch and auth transitions | Identity-generation and stale-result tests in account-sensitive screens | Verify sign-in/out and account switch with two staging identities |
| Theme, narrow layouts, navigation | Light/dark and narrow viewport widget tests; five-tab regression tests | Verify system bars, keyboard, native back, font scaling, screen readers on devices |
| Schema, RLS, Storage, RPC source | Migration contract tests and owner-scope repository fakes | Run migration and role-based authorization checks only on an isolated staging project |

**Executed:** `flutter test --concurrency=1` — **692 passed, 1 skipped, exit code 0**. The skip message was: “Run with config/supabase.local.json compile-time defines.” No configuration values were accessed. Final `git diff --check` after documentation edits — passed (exit code 0). Git emitted only line-ending notices for the four edited Markdown files (LF will become CRLF on a future Git write); there were no whitespace errors.

**Not verified:** `flutter analyze`, `dart format --output=none --set-exit-if-changed lib test`, and a standalone `dart --version` command each remained without output or a natural exit status across repeated polls. They were stopped with Ctrl+C; each then returned exit code 1. Results must not be inferred from the prior Phase 15 report. Rerun these checks in a responsive session before treating the QA baseline as complete.

## UI, navigation, accessibility, and device strategy

Automated coverage already exercises the five-tab shell, selected-tab changes, nested route return behavior, scrollable narrow layouts, theme variants, and several labeled actions. Continue with targeted widget checks for keyboard-inset scrolling, focus traversal, semantics labels, large text scaling, high-contrast text, and destructive confirmation paths where coverage is absent. Use Android and iOS device/emulator smoke tests for keyboard resizing, OS back gestures, deep links in warm/cold states, photo picker/camera, share sheet, status/navigation bars, font scaling, and screen-reader traversal. No such device verification is claimed here.

## Backend and staging verification plan

Keep current tests offline and deterministic. For a future explicitly authorized staging run, use a disposable non-production Supabase project and two test identities; apply source migrations only there, verify schema and indexes, then exercise owner isolation for every account relation, custom exercise/workout RPC ownership, private Storage path rules, Auth confirmation/recovery redirects, Edge Function authorization, deletion retry, and account switching. Record project/SDK versions and sanitized outcomes. Never use a service-role credential in Flutter or print secrets. No live project, local Supabase config, migration, account, email, or object was accessed or changed for this audit.

## Android and iOS release readiness

| Item | Source observation | Status |
|---|---|---|
| Android release signing | `android/app/build.gradle.kts` release build type selects `signingConfigs.getByName("debug")` | **Release blocker:** configure a protected production signing path before publishing; do not place a signing secret in source control |
| Application identifiers | Android `applicationId`/namespace and iOS bundle ID use `com.example.fittrack`; auth callback uses the same development scheme | **Decision/blocker before first public release:** choose the permanent reverse-DNS identifier, align native callback registration and Supabase allowlist, and avoid changing identifiers after distribution |
| Version | `pubspec.yaml` is `1.0.0+1`; native versions derive from Flutter/Xcode configuration | Establish release versioning/build-number policy |
| SDK/toolchain | Android uses Flutter-provided SDK values, JVM 17, AGP 9.1.0, Kotlin 2.4.0, Gradle 9.3.1; iOS deployment target is 15.0 | Source-inspected only; compatibility and release packaging were not verified by build |
| Permissions and assets | Manifest is limited; launcher icons and launch screens exist; iOS declares photo-library usage text | Validate final permission prompts, icons, privacy disclosures, and native flows on target OS versions |
| Provisioning and store metadata | No production signing/team provisioning or store submission was performed | Unverified and outside this audit |

No Android APK/AAB, iOS archive, signing operation, store submission, emulator, or physical-device run was performed.

## Performance validation plan

No measured performance defect is established by this source audit. Profile cold/warm startup and auth restoration; tab switching and IndexedStack memory; Home/Progress aggregation; workout history/charts; food search; cursor pagination; photo decode/cache/gallery scrolling; and export/archive memory. Use Flutter DevTools timeline/memory and platform profiling on representative low/mid-range devices with realistic record counts and image sizes. Capture baseline timings and memory before optimizing. Validate bounded query sizes and index plans on staging. Avoid adding benchmark dependencies before the profiling need is demonstrated.

## Findings and priorities

1. **High — Android release signing uses the debug configuration.** Confirmed in `android/app/build.gradle.kts`. Replace with a documented, protected release signing setup before creating a distributable build; keep key material outside source control.
2. **High — Product identifiers remain development placeholders.** `com.example.fittrack` is used for Android/iOS identity and auth callback routing. Confirm the permanent application identifier before first release and align the provider redirect allowlist. This is a release decision, not proof that current development flows are defective.
3. **High — Live backend integration is uncertified.** Migrations, RLS, Auth redirects, private Storage, and Edge Function are covered by source contracts/fakes only. Phase 15 documentation additionally records that the deletion Edge Function dependency is not pinned and staging remains conditional. Pin/review the dependency, then perform the isolated staging plan before release.
4. **Medium — Platform build compatibility is unverified.** Native Gradle/AGP/Kotlin and iOS project settings were inspected, but no release build ran. Establish a reproducible CI/toolchain build matrix before release; no incompatibility is asserted from source alone.
5. **Medium — Native accessibility and device behavior need smoke testing.** Widget coverage cannot establish OS keyboard, picker, deep-link, screen-reader, or share-sheet behavior. Use the device plan above.

No additional confirmed source-level correctness defect was identified during this audit. No performance regression is claimed without measurements.

## Recommended Phase 16 roadmap

The exact official titles of Prompts 02–08 were not provided to this audit; this is a recommended work allocation, not a claim about their official wording:

1. **Prompt 02:** triage confirmed baseline issues and add narrowly scoped regression fixes.
2. **Prompt 03:** close automated UI, accessibility, keyboard, and navigation coverage gaps.
3. **Prompt 04:** establish repeatable Android/iOS toolchain and local build verification without production secrets.
4. **Prompt 05:** resolve the backend dependency lock and stage-only integration-readiness prerequisites.
5. **Prompt 06:** profile representative startup, dashboard, history, search, and photo workloads; optimize only measured bottlenecks.
6. **Prompt 07:** finalize product identifiers, protected Android signing, iOS provisioning, and device release smoke tests.
7. **Prompt 08:** run release-candidate regression, versioning, artifact validation, and store-readiness checklist.

Proceed only within each prompt's approved scope; staging, signing, and publishing require their own explicit authorization.

## Completion status

The audit and repository documentation are recorded. The full test suite and final diff check passed. Analyzer and formatting results remain unverified: their sessions produced no output/status, and Ctrl+C ended each with exit code 1. Rerun them before claiming a fully clean baseline. Prompt 02 was not started. No commit was created.
