package com.example.fittrack.steps

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class StepNotificationUpdateCoalescingTest {

    private class FakeCoalesceScheduler : StepNotificationRestoreScheduler {
        data class ScheduledTask(
            val id: Long,
            val fireAtMs: Long,
            val action: () -> Unit,
            var cancelled: Boolean = false,
            var executed: Boolean = false,
        )

        var nowMs: Long = 10_000L
            private set

        private var nextId: Long = 1L
        private val tasks = mutableListOf<ScheduledTask>()

        val activeTaskCount: Int
            get() = tasks.count { !it.cancelled && !it.executed }

        val totalScheduledCount: Int
            get() = tasks.size

        override fun schedule(delayMs: Long, action: () -> Unit): Any {
            val task = ScheduledTask(
                id = nextId++,
                fireAtMs = nowMs + delayMs,
                action = action,
            )
            tasks.add(task)
            return task
        }

        override fun cancel(handle: Any) {
            if (handle is ScheduledTask) {
                handle.cancelled = true
            }
        }

        fun advanceBy(deltaMs: Long) {
            val targetMs = nowMs + deltaMs
            while (true) {
                val next = tasks
                    .filter { !it.cancelled && !it.executed && it.fireAtMs <= targetMs }
                    .minWithOrNull(compareBy<ScheduledTask> { it.fireAtMs }.thenBy { it.id })
                    ?: break
                nowMs = next.fireAtMs
                next.executed = true
                next.action()
            }
            nowMs = targetMs
        }
    }

    private class CoalescingHarness(
        val scheduler: FakeCoalesceScheduler = FakeCoalesceScheduler(),
    ) {
        var notificationsEnabled: Boolean = true
        var notificationPermissionAllowed: Boolean = true
        var trackingEligible: Boolean = true
        var activityPermissionGranted: Boolean = true
        var notificationCurrentlyPosted: Boolean = true

        var isBackgroundSessionActive: Boolean = true
        var isForegroundSessionActive: Boolean = false
        var activeOwnerUserId: String? = OWNER_A
        var sessionEpoch: Long = 1L

        val postedNotifications = mutableListOf<StepNotificationContent>()
        var osCancelCalls: Int = 0
            private set

        lateinit var restoreCoordinator: StepNotificationRestoreCoordinator
            private set

        val updateCoordinator: StepNotificationUpdateCoordinator = StepNotificationUpdateCoordinator(
            coalesceWindowMs = StepNotificationManager.UPDATE_COALESCE_WINDOW_MS,
            elapsedRealtimeMs = { scheduler.nowMs },
            scheduler = scheduler,
            areNotificationsEnabled = { notificationsEnabled },
            isNotificationAllowed = { notificationsEnabled && notificationPermissionAllowed },
            isTrackingEligible = { trackingEligible },
            isNotificationCurrentlyPosted = { notificationCurrentlyPosted },
            postContent = { content ->
                notificationCurrentlyPosted = true
                postedNotifications.add(content)
            },
            cancelOsNotification = {
                osCancelCalls++
                notificationCurrentlyPosted = false
                true
            },
        )

        init {
            restoreCoordinator = StepNotificationRestoreCoordinator(
                scheduler = scheduler,
                delayMs = StepNotificationRestoreCoordinator.RESTORE_DELAY_MS,
                eligibilityProvider = {
                    val state = updateCoordinator.currentRenderState()
                    StepNotificationRestoreEligibility(
                        isBackgroundSessionActive = isBackgroundSessionActive,
                        isForegroundSessionActive = isForegroundSessionActive &&
                            state.hasActiveNotification,
                        activeOwnerUserId = if (isBackgroundSessionActive) {
                            activeOwnerUserId
                        } else {
                            null
                        },
                        sessionEpoch = sessionEpoch,
                        cancelEpoch = state.cancelEpoch,
                        activityPermissionGranted = activityPermissionGranted,
                        notificationPermissionAllowed =
                            notificationsEnabled && notificationPermissionAllowed,
                    )
                },
                contentResolver = {
                    updateCoordinator.currentRenderedContent()
                        ?: StepTrackingRuntime.defaultNotificationContent()
                },
                notificationReposter = { content, expectedCancelEpoch ->
                    updateCoordinator.repostAfterDismissal(
                        title = content.title,
                        body = content.body,
                        displaySnapshot = content.displaySnapshot,
                        expectedCancelEpoch = expectedCancelEpoch,
                    )
                },
            )
            updateCoordinator.setLifecycleListeners(
                onPosted = { restoreCoordinator.invalidatePendingRestore() },
                onCancelled = { restoreCoordinator.invalidatePendingRestore() },
            )
        }

        fun showStepCount(
            steps: Int,
            restoreIfDismissed: Boolean = false,
        ): StepNotificationUpdateResult = updateCoordinator.showOrUpdate(
            title = StepNotificationManager.DEFAULT_TITLE,
            body = "$steps steps today",
            restoreIfDismissed = restoreIfDismissed,
        )

        fun simulateManualDismissal(): Boolean {
            notificationCurrentlyPosted = false
            val scheduled = restoreCoordinator.onNotificationDismissed()
            if (scheduled) {
                updateCoordinator.onNotificationDismissed()
            } else {
                updateCoordinator.clearPendingUpdates()
            }
            return scheduled
        }
    }

    @Test
    fun firstEligibleUpdatePostsImmediatelyOnLeadingEdge() {
        val harness = CoalescingHarness()

        val result = harness.showStepCount(100)

        assertTrue(result.posted)
        assertFalse(result.scheduled)
        assertFalse(result.deduplicated)
        assertTrue(result.notificationsEnabled)
        assertEquals(0, harness.scheduler.activeTaskCount)
        assertEquals(1, harness.postedNotifications.size)
        assertEquals("100 steps today", harness.postedNotifications.single().body)
    }

    @Test
    fun rapidUpdatesWithin500MsCoalesceIntoSingleScheduledTaskAndPostNewestContentAtTrailingEdge() {
        val harness = CoalescingHarness()

        val first = harness.showStepCount(100)
        assertTrue(first.posted)
        assertEquals(1, harness.postedNotifications.size)

        harness.scheduler.advanceBy(100L)
        val second = harness.showStepCount(101)
        assertFalse(second.posted)
        assertTrue(second.scheduled)
        assertFalse(second.deduplicated)
        assertEquals(1, harness.scheduler.activeTaskCount)
        assertEquals(1, harness.scheduler.totalScheduledCount)

        harness.scheduler.advanceBy(150L)
        val third = harness.showStepCount(102)
        val fourth = harness.showStepCount(105)
        assertFalse(third.posted)
        assertTrue(third.scheduled)
        assertFalse(fourth.posted)
        assertTrue(fourth.scheduled)
        // Reuses single pending timer instead of accumulating scheduled tasks.
        assertEquals(1, harness.scheduler.activeTaskCount)
        assertEquals(1, harness.scheduler.totalScheduledCount)
        assertEquals(1, harness.postedNotifications.size)

        // Advance right before the 500 ms mark from the leading post (100 + 150 + 249 = 499 ms).
        harness.scheduler.advanceBy(249L)
        assertEquals(1, harness.postedNotifications.size)

        // Crossing 500 ms flushes only the newest pending content ("105 steps today").
        harness.scheduler.advanceBy(1L)
        assertEquals(0, harness.scheduler.activeTaskCount)
        assertEquals(2, harness.postedNotifications.size)
        assertEquals("105 steps today", harness.postedNotifications.last().body)

        // Next update after the 500 ms window posts immediately again on the next leading edge.
        harness.scheduler.advanceBy(500L)
        val fifth = harness.showStepCount(110)
        assertTrue(fifth.posted)
        assertFalse(fifth.scheduled)
        assertEquals(3, harness.postedNotifications.size)
        assertEquals("110 steps today", harness.postedNotifications.last().body)
    }

    @Test
    fun unchangedAndRevertedUpdatesDeduplicateWithoutDuplicateNotification() {
        val harness = CoalescingHarness()

        assertTrue(harness.showStepCount(200).posted)
        val dupImmediate = harness.showStepCount(200)
        assertFalse(dupImmediate.posted)
        assertFalse(dupImmediate.scheduled)
        assertTrue(dupImmediate.deduplicated)
        assertEquals(1, harness.postedNotifications.size)

        // Queue a different update inside the 500 ms window, then revert back to "200 steps today".
        harness.scheduler.advanceBy(100L)
        assertTrue(harness.showStepCount(201).scheduled)
        assertEquals(1, harness.scheduler.activeTaskCount)

        val reverted = harness.showStepCount(200)
        assertFalse(reverted.posted)
        assertFalse(reverted.scheduled)
        assertTrue(reverted.deduplicated)
        assertEquals(0, harness.scheduler.activeTaskCount)

        harness.scheduler.advanceBy(500L)
        assertEquals(1, harness.postedNotifications.size)
        assertEquals("200 steps today", harness.postedNotifications.single().body)
    }

    @Test
    fun cancelAndClearPendingUpdatesPreventQueuedTrailingUpdateFromPosting() {
        val cancelHarness = CoalescingHarness()
        assertTrue(cancelHarness.showStepCount(50).posted)
        cancelHarness.scheduler.advanceBy(100L)
        assertTrue(cancelHarness.showStepCount(55).scheduled)
        assertEquals(1, cancelHarness.scheduler.activeTaskCount)

        assertTrue(cancelHarness.updateCoordinator.cancel())
        assertEquals(0, cancelHarness.scheduler.activeTaskCount)
        cancelHarness.scheduler.advanceBy(1_000L)
        assertEquals(1, cancelHarness.postedNotifications.size)

        val clearHarness = CoalescingHarness()
        assertTrue(clearHarness.showStepCount(70).posted)
        clearHarness.scheduler.advanceBy(100L)
        assertTrue(clearHarness.showStepCount(75).scheduled)
        assertEquals(1, clearHarness.scheduler.activeTaskCount)

        clearHarness.updateCoordinator.clearPendingUpdates()
        assertEquals(0, clearHarness.scheduler.activeTaskCount)
        clearHarness.scheduler.advanceBy(1_000L)
        assertEquals(1, clearHarness.postedNotifications.size)
        assertEquals("70 steps today", clearHarness.postedNotifications.single().body)
    }

    @Test
    fun permissionRevocationDuringCoalesceWindowPreventsTrailingPost() {
        val harness = CoalescingHarness()

        assertTrue(harness.showStepCount(300).posted)
        harness.scheduler.advanceBy(100L)
        assertTrue(harness.showStepCount(310).scheduled)
        assertEquals(1, harness.scheduler.activeTaskCount)

        harness.notificationPermissionAllowed = false
        harness.scheduler.advanceBy(500L)

        assertEquals(1, harness.postedNotifications.size)
        assertNull(harness.updateCoordinator.currentRenderedContent())
    }

    @Test
    fun dismissalInvalidatesPendingCoalescedUpdateSoItCannotResurrectDismissedNotification() {
        val harness = CoalescingHarness()

        assertTrue(harness.showStepCount(400).posted)
        harness.scheduler.advanceBy(100L)
        assertTrue(harness.showStepCount(405).scheduled)
        assertEquals(1, harness.scheduler.activeTaskCount)

        assertTrue(harness.simulateManualDismissal())
        // Trailing coalesced update is cancelled; only the 5-second restoration timer remains.
        assertEquals(1, harness.scheduler.activeTaskCount)

        // Past the 500 ms mark, pre-dismissal coalesced update must NOT have resurrected the shade notification.
        harness.scheduler.advanceBy(1_000L)
        assertEquals(1, harness.postedNotifications.size)
        assertFalse(harness.notificationCurrentlyPosted)

        // Remaining 4,000 ms completes Point 1 restoration after dismissal.
        harness.scheduler.advanceBy(4_000L)
        assertEquals(2, harness.postedNotifications.size)
        assertTrue(harness.notificationCurrentlyPosted)
        assertEquals("400 steps today", harness.postedNotifications.last().body)
    }

    @Test
    fun point1RestorationFiresAfter5000MsWithoutCoalescingDelayAndPreservesDeduplicationRule() {
        val harness = CoalescingHarness()

        assertTrue(harness.showStepCount(500).posted)
        assertTrue(harness.simulateManualDismissal())
        assertTrue(harness.restoreCoordinator.hasPendingRestore)

        // A deduplicated update mid-restoration window does NOT cancel the 5,000 ms timer.
        harness.scheduler.advanceBy(2_500L)
        val dedup = harness.showStepCount(500)
        assertTrue(dedup.deduplicated)
        assertTrue(harness.restoreCoordinator.hasPendingRestore)

        harness.scheduler.advanceBy(2_499L)
        assertEquals(1, harness.postedNotifications.size)
        assertTrue(harness.restoreCoordinator.hasPendingRestore)

        // Fires at exact 5,000 ms mark, even though update window checks won't delay repostAfterDismissal.
        harness.scheduler.advanceBy(1L)
        assertFalse(harness.restoreCoordinator.hasPendingRestore)
        assertEquals(2, harness.postedNotifications.size)
        assertEquals("500 steps today", harness.postedNotifications.last().body)

        // Rapid post immediately after restoration still enters normal coalescing without error.
        harness.scheduler.advanceBy(100L)
        val next = harness.showStepCount(505)
        assertTrue(next.scheduled)
        harness.scheduler.advanceBy(400L)
        assertEquals(3, harness.postedNotifications.size)
        assertEquals("505 steps today", harness.postedNotifications.last().body)
    }

    @Test
    fun runtimeConfirmedTrackerUpdatesOnlyOnAcceptedEnabledUpdatesAndRespectsOwnerSession() {
        val tracker = StepConfirmedNotificationTracker()
        val epoch1 = tracker.bumpSessionEpoch()
        val content42 = StepNotificationContent(StepNotificationManager.DEFAULT_TITLE, "42 steps today")
        val content99 = StepNotificationContent(StepNotificationManager.DEFAULT_TITLE, "99 steps today")

        assertTrue(
            tracker.recordBackgroundUpdateOutcome(
                capturedSessionEpoch = epoch1,
                expectedOwnerUserId = OWNER_A,
                activeOwnerUserId = OWNER_A,
                isTrackingEnabled = true,
                content = content42,
                accepted = true,
                deduplicated = false,
                notificationsEnabled = true,
            ),
        )
        assertEquals(content42, tracker.lastConfirmedContent)

        // Failed / disabled notifications must NOT overwrite confirmed content.
        assertFalse(
            tracker.recordBackgroundUpdateOutcome(
                capturedSessionEpoch = epoch1,
                expectedOwnerUserId = OWNER_A,
                activeOwnerUserId = OWNER_A,
                isTrackingEnabled = true,
                content = content99,
                accepted = false,
                deduplicated = false,
                notificationsEnabled = true,
            ),
        )
        assertFalse(
            tracker.recordBackgroundUpdateOutcome(
                capturedSessionEpoch = epoch1,
                expectedOwnerUserId = OWNER_A,
                activeOwnerUserId = OWNER_A,
                isTrackingEnabled = true,
                content = content99,
                accepted = true,
                deduplicated = false,
                notificationsEnabled = false,
            ),
        )
        // Wrong owner or superseded session epoch cannot mutate confirmed content.
        assertFalse(
            tracker.recordBackgroundUpdateOutcome(
                capturedSessionEpoch = epoch1,
                expectedOwnerUserId = OWNER_B,
                activeOwnerUserId = OWNER_A,
                isTrackingEnabled = true,
                content = content99,
                accepted = true,
                deduplicated = false,
                notificationsEnabled = true,
            ),
        )
        val epoch2 = tracker.bumpSessionEpoch()
        assertFalse(
            tracker.recordBackgroundUpdateOutcome(
                capturedSessionEpoch = epoch1,
                expectedOwnerUserId = OWNER_A,
                activeOwnerUserId = OWNER_A,
                isTrackingEnabled = true,
                content = content99,
                accepted = true,
                deduplicated = false,
                notificationsEnabled = true,
            ),
        )
        assertEquals(content42, tracker.lastConfirmedContent)

        // Deduplicated update with notificationsEnabled confirms current content on valid epoch.
        assertTrue(
            tracker.recordBackgroundUpdateOutcome(
                capturedSessionEpoch = epoch2,
                expectedOwnerUserId = OWNER_A,
                activeOwnerUserId = OWNER_A,
                isTrackingEnabled = true,
                content = content99,
                accepted = false,
                deduplicated = true,
                notificationsEnabled = true,
            ),
        )
        assertEquals(content99, tracker.lastConfirmedContent)
    }

    @Test
    fun startupPromotionCannotOverwriteNewerConfirmedOrChannelContentWithStaleIntentContent() {
        val tracker = StepConfirmedNotificationTracker()
        val staleRequested = StepNotificationContent(StepNotificationManager.DEFAULT_TITLE, "45 steps today")
        val newerStepCount = StepNotificationContent(StepNotificationManager.DEFAULT_TITLE, "67 steps today")
        val channelNewerCount = StepNotificationContent(StepNotificationManager.DEFAULT_TITLE, "72 steps today")

        // 1. Dispatch captured renderSequence=2 when step count was 45.
        tracker.onDispatchStarted(renderSequence = 2L, clearContent = false)

        // While service promotion is pending, channel handler pushes 67 and then 72.
        assertEquals(
            newerStepCount,
            tracker.syncFromChannel(
                activeOwnerUserId = OWNER_A,
                isTrackingEnabled = true,
                servicePhase = BackgroundServiceStartPhase.STARTING,
                serviceOwnerUserId = OWNER_A,
                restoredFromBoot = false,
                title = newerStepCount.title,
                body = newerStepCount.body,
            ),
        )
        val resolvedFromManager = tracker.resolveForPromotion(
            requestedOwnerUserId = OWNER_A,
            activeOwnerUserId = OWNER_A,
            requestedContent = staleRequested,
            latestFromManager = StepNotificationVersionedContent(
                content = channelNewerCount,
                renderSequence = 4L,
            ),
            isNotificationChannelAttached = true,
            isBootRestore = false,
        )
        assertEquals(channelNewerCount, resolvedFromManager)
        assertEquals(channelNewerCount, tracker.lastConfirmedContent)

        // 2. Even if channel manager detached before promotion completes, confirmed content wins over stale extra.
        val resolvedFromConfirmed = tracker.resolveForPromotion(
            requestedOwnerUserId = OWNER_A,
            activeOwnerUserId = OWNER_A,
            requestedContent = staleRequested,
            latestFromManager = StepNotificationVersionedContent(
                content = staleRequested,
                renderSequence = 1L,
            ),
            isNotificationChannelAttached = false,
            isBootRestore = false,
        )
        assertEquals(channelNewerCount, resolvedFromConfirmed)

        // 3. Boot restoration must still resolve neutral fallback content and never leak prior count.
        val resolvedBoot = tracker.resolveForPromotion(
            requestedOwnerUserId = OWNER_A,
            activeOwnerUserId = OWNER_A,
            requestedContent = staleRequested,
            latestFromManager = StepNotificationVersionedContent(
                content = channelNewerCount,
                renderSequence = 5L,
            ),
            isNotificationChannelAttached = true,
            isBootRestore = true,
        )
        assertEquals(StepTrackingRuntime.defaultNotificationContent(), resolvedBoot)
    }

    @Test
    fun multiMetricNotificationBodiesCoalescePromptlyWithoutAlteration() {
        val harness = CoalescingHarness()
        val initialBody = "5,420 steps · Est. 3.90 km · ~140 kcal"
        val intermediateBody = "5,425 steps · Est. 3.91 km · ~140 kcal"
        val latestBody = "5,430 steps · Est. 3.91 km · ~140 kcal"

        val leading = harness.updateCoordinator.showOrUpdate(
            title = StepNotificationManager.DEFAULT_TITLE,
            body = initialBody,
        )
        assertTrue(leading.posted)
        assertEquals(initialBody, harness.postedNotifications.last().body)

        harness.scheduler.advanceBy(150L)
        assertTrue(
            harness.updateCoordinator.showOrUpdate(
                title = StepNotificationManager.DEFAULT_TITLE,
                body = intermediateBody,
            ).scheduled,
        )
        harness.scheduler.advanceBy(100L)
        assertTrue(
            harness.updateCoordinator.showOrUpdate(
                title = StepNotificationManager.DEFAULT_TITLE,
                body = latestBody,
            ).scheduled,
        )

        harness.scheduler.advanceBy(250L)
        assertEquals(2, harness.postedNotifications.size)
        assertEquals(latestBody, harness.postedNotifications.last().body)
    }

    @Test
    fun goalOnlyOrUnitOnlySnapshotChangeIsNotDeduplicatedWhenTitleAndBodyMatch() {
        val harness = CoalescingHarness()
        val body = "5,000 steps · Est. 3.60 km · ~126 kcal"
        val goal8k = StepNotificationDisplaySnapshot.create(
            stepCount = 5_000,
            distanceText = "3.60 km",
            caloriesText = "126 kcal",
            measurementUnit = StepMeasurementUnit.METRIC,
            dailyGoal = 8_000,
        )
        val goal10k = StepNotificationDisplaySnapshot.create(
            stepCount = 5_000,
            distanceText = "3.60 km",
            caloriesText = "126 kcal",
            measurementUnit = StepMeasurementUnit.METRIC,
            dailyGoal = 10_000,
        )

        val first = harness.updateCoordinator.showOrUpdate(
            title = StepNotificationManager.DEFAULT_TITLE,
            body = body,
            displaySnapshot = goal8k,
        )
        assertTrue(first.posted)
        assertFalse(first.deduplicated)

        val exactDup = harness.updateCoordinator.showOrUpdate(
            title = StepNotificationManager.DEFAULT_TITLE,
            body = body,
            displaySnapshot = goal8k,
        )
        assertFalse(exactDup.posted)
        assertTrue(exactDup.deduplicated)

        // Same title and body, but dailyGoal changed 8,000 -> 10,000: must NOT deduplicate.
        harness.scheduler.advanceBy(StepNotificationManager.UPDATE_COALESCE_WINDOW_MS)
        val goalChanged = harness.updateCoordinator.showOrUpdate(
            title = StepNotificationManager.DEFAULT_TITLE,
            body = body,
            displaySnapshot = goal10k,
        )
        assertTrue(goalChanged.posted)
        assertFalse(goalChanged.deduplicated)
        assertEquals(2, harness.postedNotifications.size)
        assertEquals(goal8k, harness.postedNotifications[0].displaySnapshot)
        assertEquals(goal10k, harness.postedNotifications[1].displaySnapshot)
    }

    @Test
    fun unitChangeAndDismissalRestorePreserveStructuredSnapshot() {
        val harness = CoalescingHarness()
        val metricSnap = StepNotificationDisplaySnapshot.create(
            stepCount = 10_000,
            distanceText = "7.25 km",
            caloriesText = "254 kcal",
            measurementUnit = StepMeasurementUnit.METRIC,
            dailyGoal = 10_000,
        )
        val imperialSnap = StepNotificationDisplaySnapshot.create(
            stepCount = 10_000,
            distanceText = "4.50 mi",
            caloriesText = "254 kcal",
            measurementUnit = StepMeasurementUnit.IMPERIAL,
            dailyGoal = 10_000,
        )

        assertTrue(
            harness.updateCoordinator.showOrUpdate(
                title = StepNotificationManager.DEFAULT_TITLE,
                body = "10,000 steps · Est. 7.25 km · ~254 kcal",
                displaySnapshot = metricSnap,
            ).posted,
        )
        harness.scheduler.advanceBy(StepNotificationManager.UPDATE_COALESCE_WINDOW_MS)
        assertTrue(
            harness.updateCoordinator.showOrUpdate(
                title = StepNotificationManager.DEFAULT_TITLE,
                body = "10,000 steps · Est. 4.50 mi · ~254 kcal",
                displaySnapshot = imperialSnap,
            ).posted,
        )
        assertEquals(imperialSnap, harness.postedNotifications.last().displaySnapshot)

        assertTrue(harness.simulateManualDismissal())
        harness.postedNotifications.clear()
        harness.scheduler.advanceBy(StepNotificationRestoreCoordinator.RESTORE_DELAY_MS)
        assertEquals(1, harness.postedNotifications.size)
        assertEquals(imperialSnap, harness.postedNotifications.single().displaySnapshot)
    }

    companion object {
        private const val OWNER_A = "11111111-1111-4111-8111-111111111111"
        private const val OWNER_B = "22222222-2222-4222-8222-222222222222"
    }
}
