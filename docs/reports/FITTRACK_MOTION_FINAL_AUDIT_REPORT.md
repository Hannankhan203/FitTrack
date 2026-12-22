# FitTrack Motion Enhancement Final Audit

## Assessment

Prompt 2's changes remain within Authentication, Home and Exercise Library presentation and their motion tests. The analyzer and motion tests pass. The broader regression run remains failing, with the same failures reproduced on committed baseline `8e724d3`. No production or test changes were made during this audit. Manual Chrome verification is still required.

## Diff and implementation review

- `lib/features/auth/presentation/auth_page_layout.dart` changes the existing presets. Login intensity/opacity moved from 0.55/0.16 to 0.72/0.28, registration from 0.44/0.13 to 0.54/0.21, and recovery from 0.24/0.09 to 0.36/0.16. Header intensity and brand opacity also increase, with recovery now enabling header motion. Durations and foreground form layout are unchanged. The relative intensity remains Login, registration, recovery. Actual visual perceptibility and contrast require a rendered review.
- `lib/features/home/presentation/home_dashboard_content.dart` wraps Daily goals in a backdrop using `AmbientMotionScope.maybeProgressOf`. The existing host in `home_page.dart` supplies progress; the backdrop receives it explicitly and does not create a host. Without a scope the card stays static. Quick actions use the theme primary color for feedback. The same goal content, callbacks and values remain.
- `lib/features/workouts/presentation/workouts_page.dart` adds a theme-derived InkWell overlay for pressed, focused and hovered states. The existing `SliverChildBuilderDelegate`, exercise ID keys, semantics and tap callback remain. No per-row ticker was added. Other diff hunks in this file and the motion tests are formatting changes.
- `test/features/auth/presentation/auth_motion_test.dart` updates recovery header expectations. `test/features/home/presentation/home_motion_test.dart` checks the new backdrop. `test/features/workouts/presentation/workouts_motion_test.dart` resets mounts between theme iterations, uses valid lifecycle transitions, and scrolls to lazy results before checking them. Assertions remain.

## Broader regression investigation

The current Auth, Home and Workouts groups yielded 80/87, 61/61 and 0/81 respectively. The total is 141 passed, 88 failed. The archived `HEAD` comparison used the same SDK and package configuration, with a non-secret placeholder for the ignored configuration asset. It produced the same 80 passed and 7 failed in Auth and the same 81 timeouts in Workouts. This establishes the failures existed at the committed baseline. No live service was contacted.

| Failures | Classification and evidence |
| --- | --- |
| `login_session_test.dart` — `invalid credentials are safe and registration can return to login` | Baseline test finder issue. `ensureVisible(find.text('Sign in'))` finds multiple matches after signup is pushed. Both versions throw `Bad state: Too many elements`. |
| `sign_up_page_test.dart` — `Sign in returns to the existing Login route` | Baseline ambiguous `Sign in` finder, `Too many elements` in both versions. |
| Same file — `direct signup entry safely pushes Login as a fallback`; `Back to Sign in returns to an existing LoginPage route after confirmation-required signup`; `Back to Sign in navigates to LoginPage when no reusable Login route exists`; `Continue to FitTrack returns to the existing authenticated AppShell without duplicating it`; `Continue to FitTrack enters authenticated ProfileCompletionGate when no previous route exists` | Baseline navigation assertions find `SignUpPage` still mounted. Both versions report the same failure. The fixed-duration `_pumpSettleSafe` helper does not establish route completion. Further investigation is needed to distinguish transition timing from navigation behavior. |
| `workouts_page_test.dart` — all 81 tests, from `manual logger is a Workouts section and fits a narrow viewport` through `manual logger saves plate count, resistance level, and bodyweight without fabricated kg` | Baseline harness timeout. Every test reports `pumpAndSettle timed out`. `_open` calls `pumpAndSettle` while the existing library ambient host continuously ticks. The host and timeout both exist at `HEAD`. The individual test bodies were not verified beyond that shared blocker. |

The 81 Workouts names are the complete `testWidgets` inventory in the named file. The first failed auth and Workouts cases were also run independently against the archived baseline with identical errors. No assertions were changed to conceal failures.

## Motion and accessibility

`AmbientMotionHost` configures its controller from reduced-motion preferences, `TickerMode`, route currency, visibility and app lifecycle. It disposes the controller on unmount. AppShell and Workouts use `TickerMode` for inactive sections. `FitTrackAmbientBackdrop` isolates its decoration with `IgnorePointer` and `ExcludeSemantics`; painters listen to shared progress without rebuilding the form or goal content per frame. The new gradient adds painting work, but no profiling was performed.

The exercise overlay uses the active theme primary color with alpha 0.14 pressed, 0.16 focused and 0.08 hovered. Material InkWell handles interaction states. The application theme supplies a dark primary in light mode and an accent in dark mode. Motion tests exercise both themes, narrow layouts, enlarged text, route coverage, lifecycle and reduced motion. No rendered contrast ratio, keyboard-focus appearance or real-device performance was measured.

## Verification

All Flutter commands used `C:\flutter\bin\flutter.bat --suppress-analytics test --no-pub --concurrency=1 <targets> --reporter expanded`.

| Targets | Result |
| --- | --- |
| `test/features/auth/presentation` | 80 passed, 7 failed, exit 1 |
| `test/features/home/home_dashboard_content_test.dart` | 61 passed, 0 failed, exit 0 |
| `test/features/workouts/presentation/workouts_page_test.dart` | 0 passed, 81 failed, exit 1 |
| `test/features/auth/presentation/auth_motion_test.dart test/features/home/presentation/home_motion_test.dart test/features/workouts/presentation/workouts_motion_test.dart test/shared/widgets/motion` | 23 passed, 0 failed, exit 0 |
| Archived `HEAD` Auth and Workouts targets | Same 7 and 81 failures respectively, exit 1 for each |

`C:\flutter\bin\cache\dart-sdk\bin\dart.exe --suppress-analytics format --output=none --set-exit-if-changed` on the six changed Dart files returned 0, six files unchanged. `flutter --suppress-analytics analyze --no-pub` returned 0 with no issues. `git diff --check` returned 0 with line-ending warnings.

## Changes and next steps

This audit adds this report and a dated development-log entry. The Prompt 2 changes remain intact. No application or test files were changed by this audit. The implementation is ready for manual Chrome inspection of auth readability, the Daily goals gradient, keyboard focus and pointer feedback in both themes. Broader automated regression verification remains failing at baseline. Separately repair the auth finder/route timing cases and Workouts test harness before relying on the affected test bodies for regression coverage.
