# Phase 16 Prompt 07/08 — Android Build, Installation & Release Verification

**Date:** 2026-12-11  
**Scope:** Android project/source audit and local build attempts. No Supabase connection/configuration inspection, backend operation, signing credential creation, publication, or distribution occurred.

## Executive summary

The Android project metadata and callback route are internally consistent for the current development identity. The local Flutter SDK metadata reports Flutter 3.47.6 / Dart 3.13.5; Java 17.0.21.1, Android SDK packages, NDK, and Gradle distribution are present. The configured Android toolchain versions are within the documented compatibility ranges for this Flutter/Kotlin generation, but a real Android build could not be established: Flutter CLI build/version invocations stalled without output, direct Gradle startup failed loading `native-platform.dll`, and Android SDK platform API 36 (the configured compile SDK) is not installed.

Source inspection found the main/release manifest did not declare `INTERNET`; only debug/profile manifests did. None of the resolved Android plugin manifests declares that permission. Because the production app uses Supabase HTTP APIs, `INTERNET` was added to the main manifest. No identifiers, signing configuration, dependency versions, or other platform settings were changed.

The release build is **not production-ready**: the release build type explicitly uses the debug signing configuration, the standard debug keystore does not exist locally, and no production identity/signing decision was supplied. To avoid creating a signing keystore or inventing credentials, no release build was attempted. No device was available: ADB could not start its daemon. No APK was generated or installed.

## Environment and toolchain

| Component | Observed version/state | Evidence |
| --- | --- | --- |
| Flutter | 3.47.6 stable | Local `C:\flutter\bin\cache\flutter.version.json`; the `flutter --version` command itself stalled. |
| Dart | 3.13.5 stable, Windows x64 | Direct SDK `dart.exe --version`. |
| Java | OpenJDK Temurin 17.0.21.1 | `java -version`. |
| Android Gradle Plugin | 9.1.0 | `android/settings.gradle.kts`. |
| Kotlin Gradle Plugin | 2.4.0 | `android/settings.gradle.kts`. |
| Gradle wrapper | 9.3.1-all | `android/gradle/wrapper/gradle-wrapper.properties`; distribution is cached locally. Executing Gradle failed before version reporting. |
| Android SDK | Local SDK path is configured. Platforms installed: `android-37.0`, `android-37.2`; build-tools `36.0.0`, `37.0.0`; NDK `28.2.13676358`. Platform API 36 is absent. | `android/local.properties` path plus local SDK directory inventory. |
| ADB | 1.0.41 / 37.0.1-15733141 | `adb version` succeeded; daemon startup and device listing failed. |
| Device/emulator | None verified | `adb devices -l` reported it could not read the server handshake and could not connect to the daemon. |

The project uses Flutter defaults from its installed 3.47.6 Gradle plugin: compile SDK 36, minimum SDK 24, target SDK 36, and NDK 28.2.13676358. Android platform 36 must be installed before Gradle can resolve the configured compile SDK. This report does not install SDK packages.

The tool versions are source/configuration-compatible on paper: Flutter’s published Flutter 3.47 minimums are AGP 8.11.1, Gradle 8.14, KGP 2.2.20 when applied, and JDK 17; this project is above those minimums. Flutter 3.44+ documents transitional AGP 9 support with `android.builtInKotlin=false`, which this project sets. Kotlin 2.4.0’s published compatibility range includes Gradle 9.3.1 and AGP 9.1.0. This compatibility assessment is not a successful build result. See [Flutter’s Android build-tool minimums](https://docs.flutter.dev/release/breaking-changes/android-build-tool-minimum-versions), [Flutter’s AGP 9/Kotlin migration guidance](https://docs.flutter.dev/release/breaking-changes/migrate-to-built-in-kotlin/for-app-developers), and [Kotlin Gradle compatibility](https://kotlinlang.org/docs/whatsnew24.html).

## Android configuration audit

| Item | Finding |
| --- | --- |
| Namespace / application ID | Both `com.example.fittrack`; retained as a development placeholder pending an explicit permanent product ID. |
| Application label | `fittrack` from the main manifest; no separate `strings.xml` app-name resource is present. |
| Version | `1.0.0+1` in `pubspec.yaml`; Flutter maps this to version name `1.0.0` and version code `1`. `android/local.properties` carries the same generated values. |
| Build flavors | None defined. |
| SDK levels | Flutter defaults: compile 36 / min 24 / target 36. SDK platform 36 is missing locally; APIs 37.0 and 37.2 are installed. |
| Activity | `.MainActivity` extends `FlutterActivity`; launcher and browsable callback filters; `exported=true`; `singleTop`; `adjustResize`; standard Flutter configuration-change handling. |
| Auth callback | Dart default `com.example.fittrack://auth-callback` matches manifest scheme `com.example.fittrack` and host `auth-callback`. Both remain development identifiers and need replacement/registration decisions before release. |
| Permissions | Main manifest now declares only `INTERNET`, required by normal builds for Supabase/API HTTP access. Debug/profile manifests also declare it. Package plugin manifests were checked and none supplies it. `PROCESS_TEXT` is a package visibility query, not an extra permission. |
| Backup / cleartext | Android backup is disabled. No explicit `usesCleartextTraffic` override exists; the target API default applies. |
| Orientation / keyboard | No orientation restriction, so Android may rotate the activity. Activity sets `windowSoftInputMode=adjustResize`. |
| Icon / splash | Density-specific legacy `mipmap` icons exist at mdpi through xxxhdpi; no adaptive-icon resource is present. Launch background is the template solid-white background; day/night window themes are present. |
| System bars | No explicit app-level `SystemChrome`/system-bar configuration was found in `lib`; framework/platform defaults apply. |
| R8 / shrinking | Release block does not enable minification or resource shrinking; no project ProGuard rules file is present. No product behavior was changed. |
| Native Flutter plugins | Generated registrant includes app links, secure storage, image picker, JNI bridge, share_plus, shared preferences, and URL launcher platform plugins. NDK version requested by Flutter is present. |
| Dependencies | No dependency resolution/update was run and no dependency versions changed. |

## Signing and release identity

`android/app/build.gradle.kts` sets `release.signingConfig` to `signingConfigs.getByName("debug")`. This can produce a locally signed test artifact in a working toolchain but is not production signing. The standard user debug keystore was absent when checked. The source `.gitignore` excludes local key properties and keystore files. No keystore or credential was created. A production package ID, callback URI, and release signing process require an explicit owner decision; current values remain unchanged.

## Build and installation verification

| Command/action | Result |
| --- | --- |
| `C:\flutter\bin\flutter.bat --version` | Stalled without output; interrupted after about 10 seconds. Installed SDK metadata independently identifies Flutter 3.47.6. |
| `C:\flutter\bin\flutter.bat build apk --debug` | Stalled without output for about 40 seconds; interrupted. No success or build error was emitted. |
| Cached Gradle 9.3.1 `gradle.bat --version` | Failed (exit 1) before version reporting: `Gradle could not start your build. Could not initialize native services. Failed to load native library 'native-platform.dll' for Windows 11 amd64.` |
| `adb version` / `adb devices -l` | Version succeeded; daemon failed: `could not read ok from ADB Server`, `failed to start daemon`, and `cannot connect to daemon`. No model/Android OS could be recorded. |
| Debug APK artifact | Not generated. `build/app/outputs/flutter-apk/app-debug.apk` was absent. |
| Release APK | Not attempted: release signing points at the debug key and the debug keystore is absent. Attempting it could generate a signing keystore, which the prompt forbids. |
| APK metadata / install / launch / smoke test | Unverified; no APK and no available ADB device. |

## Correction made

Added `android.permission.INTERNET` to `android/app/src/main/AndroidManifest.xml`. Evidence: the app’s existing auth/config/repository code uses the Supabase client, `INTERNET` existed only in debug/profile source manifests, and no resolved Android plugin manifest supplied it. This ensures a normal release manifest includes the network permission instead of relying on development build overlays. The main manifest parsed successfully after the change; a local XML/source check confirmed the permission and callback scheme/host. No Android identifier or signing configuration was altered.

## Verification

- `dart format --output=none --set-exit-if-changed lib test` using the installed Dart 3.13.5 executable: **passed**, 301 files checked, 0 changed.
- `git diff --check`: **passed**, exit 0 (Git emitted only its LF-to-CRLF advisory for edited Markdown files on the final check).
- Android manifest XML parse and permission/callback consistency check: **passed**.
- Flutter tests and `flutter analyze`: not run; no Dart source changed, and Flutter CLI commands were observed to stall. No result is claimed.
- Android debug build: attempted but stalled; not verified.
- Android release build: blocked by unsafe/incomplete signing setup; not attempted.
- Device installation/runtime: blocked by ADB daemon failure; not verified.

## Files changed

- `android/app/src/main/AndroidManifest.xml` — required main-build INTERNET permission.
- `PROJECT_SPEC.md` — Android audit summary and release limitations.
- `ARCHITECTURE.md` — Android integration/signing boundary.
- `IMPLEMENTATION_STATUS.md` — Prompt 07 verification status.
- `DEVELOPMENT_LOG.md` — dated Prompt 07 entry.
- `docs/reports/phase-16-prompt-07.md` — this report.

## Release readiness and remaining decisions

FitTrack is **not yet verified as an installable Android build or production release**. The immediate local build blockers are Flutter CLI stall, Gradle native library startup failure, and missing Android SDK platform 36. Installation is unverified because ADB could not start its daemon. Production release also requires the owner to select the permanent application ID and matching callback URI, decide its Supabase allowlist/update, and provide a secure production signing process. The debug signing assignment must be replaced as part of that approved release setup. Android app name/adaptive branding may also be finalized before distribution.

No Supabase or local Supabase config was inspected; no backend operation, account, email, migration, deployment, release distribution, signing credential, or Git commit occurred. Prompt 08 was not started.
