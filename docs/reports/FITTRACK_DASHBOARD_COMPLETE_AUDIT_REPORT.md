# FitTrack Dashboard UI, UX, Functionality and Scroll Behaviour Audit

**Date:** 2026-12-15
**Scope:** Read-only review of the Home Dashboard presentation, its aggregation/date behavior, shell navigation and directly relevant tests.

## Executive summary

The Home Dashboard is composed from the existing owner-scoped feature repositories and presents daily activity, configured daily goals, a week-to-date overview, and separate workout, nutrition, hydration, steps, and weight summaries. The five-destination shell is preserved. Loading, partial-data, unavailable, empty, and recorded-zero states are represented distinctly, and the dashboard protects against stale asynchronous results after account changes.

One actionable scroll concern is supported by the implementation: while the dashboard is loading with no previous summary, a compact loading card is replaced by the complete, much taller dashboard when asynchronous requests finish. The same page also replaces its weekly loading indicator with weekly metrics and charts. These changes alter the scrollable content extent. On platforms with an interactive scrollbar, changing the thumb-to-content mapping during a drag can make the thumb or apparent scroll position jump. The source confirms the layout shift; the user's exact drag sequence was not reproduced in a running app.

No other confirmed critical or high-severity functional defect was found in the reviewed source. Actual live data rendering, browser/device interaction, contrast measurements, and runtime performance were not tested. The source and existing tests provide good coverage for narrow layouts, dark appearance, semantics, account switching, empty/zero distinctions, and partial failures.

## Files inspected

- `lib/features/home/presentation/home_page.dart`
- `lib/features/home/presentation/home_dashboard_content.dart`
- `lib/features/home/presentation/home_dashboard_weekly_section.dart`
- `lib/features/home/presentation/home_dashboard_repository_scope.dart`
- `lib/features/home/domain/home_dashboard.dart`
- `lib/features/home/domain/home_dashboard_repository.dart`
- `lib/app/presentation/app_shell.dart`
- `test/features/home/home_dashboard_test.dart`
- `test/features/home/home_dashboard_repository_test.dart`
- `test/features/home/home_dashboard_content_test.dart`
- `ARCHITECTURE.md` (Home Dashboard architecture description)

No credentials, local environment files, or remote Supabase resources were inspected.

## Findings by severity

### Medium — Loading-to-content layout shift can move the scrollbar thumb

**Evidence:** In `home_page.dart:157-202`, `_loadDashboard` sets `_loading` before awaiting the daily aggregation and later installs the complete summary. In `home_page.dart:204-228`, weekly loading is updated independently. At `home_page.dart:285-375`, a single `ListView` displays `_DashboardLoadingState` when no summary exists, then swaps that child for `HomeDashboardContent`; when a summary exists, weekly content can also change as the week request finishes. The loaded dashboard includes multiple cards, metrics, and charts (`home_dashboard_content.dart:46-141`; `home_dashboard_weekly_section.dart:27-258`). No scroll controller, fixed-height placeholder, or scroll-position stabilization is present in the Home page.

**Impact:** The loaded content can be substantially taller than the loading card, changing `maxScrollExtent` after the user has started scrolling or dragging a desktop/web scrollbar. A scrollbar thumb position maps to a fraction of the current extent; if the extent changes during interaction, the mapped content offset changes and may look like a jump toward the end. Refreshes that temporarily retain a summary show a progress indicator and keep content in place (`home_page.dart:325-331`), so the highest risk is first load, account change, or a state that clears the summary.

**Assessment:** The underlying extent change is confirmed in source. The precise reported jump and platform-specific thumb behavior remain **UNVERIFIED** because this audit did not launch the app or reproduce pointer dragging.

**Recommendation:** In a separately approved implementation task, keep the loading layout's scroll extent stable (for example, use a lightweight placeholder matching the final section structure) or otherwise prevent asynchronous extent changes during active scrollbar interaction. Add a deterministic widget regression test that scrolls/drags during delayed daily and weekly completions and verifies the viewport does not jump unexpectedly. Avoid a blanket scroll-to-top on load completion because it would discard the user's position.

### Low — Dashboard date label does not schedule a midnight refresh

**Evidence:** `home_page.dart:281-312` computes `DateTime.now()` during `build` for the visible date. Data loads also select `DateTime.now()` when explicitly triggered (`home_page.dart:179, 210`). No midnight timer or date-boundary observer is present in the Home page.

**Impact:** If the app stays in the foreground across local midnight without a rebuild, the displayed date and existing daily summary can remain on the previous day until a refresh, navigation-triggered refresh, account change, or another rebuild/load occurs.

**Assessment:** This is a source-based edge case, not reproduced in a running app. It is low severity because the shell refreshes the selected destination after app resume and provides pull-to-refresh and an explicit refresh action (`app_shell.dart:38-46`; `home_page.dart:285-289,317-321`).

**Recommendation:** Consider refreshing once when the local calendar date changes while Home remains foregrounded. Test with an injected clock/date boundary rather than waiting for real midnight.

### Informational — Concurrent daily and weekly loads create a startup read burst

**Evidence:** `home_page.dart:58-77` starts `_loadDashboard` and `_loadWeekly` independently. Daily aggregation runs six source reads concurrently (`home_dashboard_repository.dart:189-196`); weekly aggregation runs bounded reads for six data sources plus two goal reads concurrently (`home_dashboard_repository.dart:249-342`).

**Impact:** The dashboard can initiate up to fourteen repository operations across its two aggregates at startup, although some goal reads are coalesced and each source uses bounded reads. This may increase startup load or perceived latency on slow networks.

**Assessment:** No performance defect is established. No runtime timings, query traces, or backend usage measurements were available, so optimization is not recommended without profiling.

## Dashboard content and behavior

- **Header:** Uses the authenticated profile name when available and a neutral “Welcome back” fallback; shows the localized full date and an explicit refresh action (`home_page.dart:292-323`). No invented user name is displayed.
- **Daily overview:** Summarizes workouts, calories, water, steps, and latest weight (`home_dashboard_content.dart:49-96`). It wraps into two columns below 520 logical pixels and three columns at or above that width.
- **Daily goals:** Shows only configured targets with available actuals; goal progress is sourced from the existing domain contracts. Missing targets and unavailable source data are distinguished from zeroes.
- **Weekly activity:** Shows week-to-date strength/cardio, active days, duration, calorie/macronutrient, water, steps, and weight summaries, with daily bars. Missing, zero, partial, and unavailable data have distinct labels (`home_dashboard_weekly_section.dart:27-258`).
- **Feature summaries:** Workout, Nutrition, Hydration, Daily Steps, and Weight cards use repository-backed values and provide actions into their existing features (`home_dashboard_content.dart:422-719`). Weight is represented as latest saved measurement and long-term target, not as daily activity.
- **Navigation:** Home remains the first of five destinations in an `IndexedStack`; changing tabs does not replace the Home page widget (`app_shell.dart:61-110`). Hydration, steps, and weight actions use existing routes. Workouts and Nutrition actions select their existing tabs. No new navigation destination is added.
- **Sleep:** No sleep section or sleep data source was found in the reviewed Home dashboard implementation. This is recorded as scope inventory only, not a defect, because no sleep feature contract was identified in the reviewed dashboard source.

## Date boundaries and aggregation

- The visible dashboard selects the current local date and daily data is requested for that date (`home_page.dart:179, 283`).
- The repository converts the selected date to the project's date-only calendar representation, rejects future dates, and constructs local start, next-day start, and inclusive end bounds for timestamp-based workout records (`home_dashboard_repository.dart:159-196`). Date-only records use their date contracts.
- Weekly bounds start on Monday and end at the earlier of Sunday or today (`home_dashboard_repository.dart:962-979`). The weekly repository uses bounded/cursor-based reads and marks results partial when source reads are incomplete or hit the configured page cap.
- Existing tests cover leap-day normalization, rejection of future daily selections, current-week bounds, saved zero versus missing records, and partial source availability (`home_dashboard_repository_test.dart`).
- Based on the inspected code, a record from the previous local calendar day should not be included in today's daily summary. Time-zone/DST behavior was reviewed statically only; no database rows or live timezone behavior were tested.

## UX, accessibility, and responsive behavior

**Strengths found:**

- `ListView` is the sole Home scrolling surface and uses `AlwaysScrollableScrollPhysics` inside a `RefreshIndicator` (`home_page.dart:285-290`); reviewed Home content and weekly charts contain no nested scrollable widget.
- The content uses theme colors, Material text styles, shared spacing, and `AppCard` rather than hard-coded screen backgrounds (`home_dashboard_content.dart`).
- Overview values and goal indicators expose semantic descriptions (`home_dashboard_content.dart:749-787, 800-845`); weekly metrics and chart summaries expose readable semantics (`home_dashboard_weekly_section.dart:270-305`). Refresh and loading indicators have semantic labels.
- Existing widget coverage includes a 320-pixel dark-theme layout without overflow, weekly chart missing-versus-zero semantics, and a narrow dark weekly view (`home_dashboard_content_test.dart:35-125,558-593`).
- Existing widget tests cover account changes and stale result handling, plus successful profile-name refresh (`home_dashboard_content_test.dart:595+`). Repository tests cover ownership-change supersession and independent source failures.

**Not verified:** Actual contrast ratios, screen-reader announcements on physical devices, keyboard focus order in desktop/web, large text scaling beyond the covered narrow viewport, and platform scrollbar gestures. Source inspection indicates sensible labels and theme-based color use, but these require rendered testing for confirmation.

## Authentication, privacy, and data ownership

- The dashboard receives its aggregation service through the existing repository scope and uses the authenticated identity only as a stale-result guard; individual feature repositories remain responsible for owner-scoped access (`home_dashboard_repository.dart:65-90`; architecture description in `ARCHITECTURE.md` under Home aggregation).
- Daily and weekly aggregation discard superseded results if the account identity changes (`home_dashboard_repository.dart:197-199,343-344`); the page also clears account-scoped displayed data on identity changes (`home_page.dart:111-139`). Existing tests exercise stale account-switch behavior.
- No credentials are embedded in the reviewed presentation/domain files. No remote request was made as part of this audit.

## Checks performed

- Read-only source inspection of the files listed above: completed.
- Read-only inspection of the existing Home Dashboard widget and repository tests: completed; existing assertions were inspected but not executed for this audit.
- Running app/browser/device interaction: **NOT PERFORMED**.
- Flutter test, analyzer, or build commands: **NOT RUN**; this audit was source-based and did not require broad project verification.
- Supabase or other remote backend access: **NOT PERFORMED**.
- Project source/configuration/test/migration changes: **NONE**.

## Recommended next implementation batch

1. Address the confirmed asynchronous content-height change with a stable loading presentation or equivalent scroll-position protection.
2. Add deterministic widget regression coverage for delayed daily and weekly loads completing while the user scrolls or drags the web scrollbar.
3. Add a local-midnight refresh behavior only if Home is expected to remain open across date changes; cover it with an injected clock.
4. Perform rendered verification at narrow mobile width, large text scale, light/dark themes, and a browser scrollbar before closing the reported issue.
5. Collect startup timings before changing the existing concurrent repository composition.

## Audit conclusion

**AUDIT FINDINGS — FIXES RECOMMENDED**

Severity inventory: **0 Critical, 0 High, 1 Medium, 1 Low, 1 Informational**. The source-supported medium finding is the loading/data layout extent change that can remap scrollbar position. Its exact visible manifestation remains unverified pending a controlled runtime reproduction. No project file other than this report was created or modified by the audit; pre-existing unrelated worktree changes were preserved.
