package com.example.fittrack.steps

import android.app.Notification
import android.app.PendingIntent
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class StepNotificationRestoreCoordinatorTest {

    private class FakeRestoreScheduler : StepNotificationRestoreScheduler {
        data class ScheduledTask(
            val id: Long,
            val fireAtMs: Long,
            val action: () -> Unit,
            var cancelled: Boolean = false,
            var executed: Boolean = false,
        )

        var nowMs: Long = 0L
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

    private class TestNotificationHarness(
        val scheduler: FakeRestoreScheduler = FakeRestoreScheduler(),
    ) {
        var isServiceRunning: Boolean = false
        var isTrackingEnabled: Boolean = false
        var activeOwnerUserId: String? = null
        var servicePhase: BackgroundServiceStartPhase = BackgroundServiceStartPhase.IDLE
        var isNotificationChannelAttached: Boolean = false
        var activityPermissionGranted: Boolean = true
        var notificationPermissionAllowed: Boolean = true

        var sessionEpoch: Long = 0L
        var cancelEpoch: Long = 0L
        var lastConfirmedContent: StepNotificationContent? = null
        var lastRendered: StepNotificationContent? = null

        val postedNotifications = mutableListOf<StepNotificationContent>()
        var cancelCount: Int = 0
            private set

        val coordinator: StepNotificationRestoreCoordinator = StepNotificationRestoreCoordinator(
            scheduler = scheduler,
            delayMs = StepNotificationRestoreCoordinator.RESTORE_DELAY_MS,
            eligibilityProvider = ::currentEligibility,
            contentResolver = ::resolveContent,
            notificationReposter = ::repostAfterDismissal,
        )

        fun startBackgroundSession(
            ownerUserId: String = OWNER_A,
            content: StepNotificationContent = StepNotificationContent(
                title = StepNotificationManager.DEFAULT_TITLE,
                body = "100 steps today",
            ),
        ) {
            val normalized = StepTrackingRuntime.normalizeOwnerId(ownerUserId)!!
            if (activeOwnerUserId != null && activeOwnerUserId != normalized) {
                sessionEpoch++
                coordinator.invalidatePendingRestore()
            } else if (activeOwnerUserId == null) {
                sessionEpoch++
            }
            activeOwnerUserId = normalized
            isTrackingEnabled = true
            isServiceRunning = true
            servicePhase = BackgroundServiceStartPhase.READY
            lastConfirmedContent = content
            markRendered(content.title, content.body)
        }

        fun startForegroundOnlySession(
            content: StepNotificationContent = StepNotificationContent(
                title = StepNotificationManager.DEFAULT_TITLE,
                body = "42 steps today",
            ),
        ) {
            isServiceRunning = false
            servicePhase = BackgroundServiceStartPhase.STOPPED
            isNotificationChannelAttached = true
            postNotification(content.title, content.body)
        }

        fun postNotification(
            title: String = StepNotificationManager.DEFAULT_TITLE,
            body: String = StepNotificationManager.FALLBACK_BODY,
            restoreIfDismissed: Boolean = false,
            notificationPresentInShade: Boolean = true,
        ): StepNotificationUpdateResult {
            if (!notificationPermissionAllowed) {
                lastRendered = null
                return StepNotificationUpdateResult(
                    posted = false,
                    deduplicated = false,
                    notificationsEnabled = false,
                )
            }
            val next = StepNotificationContent(title = title, body = body)
            if (lastRendered == next) {
                val missing = restoreIfDismissed && !notificationPresentInShade
                if (!missing) {
                    return StepNotificationUpdateResult(
                        posted = false,
                        deduplicated = true,
                        notificationsEnabled = true,
                    )
                }
            }
            lastRendered = next
            if (isBackgroundEligible()) {
                lastConfirmedContent = next
            }
            postedNotifications.add(next)
            coordinator.invalidatePendingRestore()
            return StepNotificationUpdateResult(
                posted = true,
                deduplicated = false,
                notificationsEnabled = true,
            )
        }

        fun markRendered(title: String, body: String) {
            lastRendered = StepNotificationContent(title = title, body = body)
            coordinator.invalidatePendingRestore()
        }

        fun cancelNotification() {
            lastRendered = null
            cancelEpoch++
            cancelCount++
            coordinator.invalidatePendingRestore()
        }

        fun updateConfirmedContentWithoutPosting(body: String) {
            lastConfirmedContent = StepNotificationContent(
                title = StepNotificationManager.DEFAULT_TITLE,
                body = body,
            )
        }

        fun disableTracking() {
            isTrackingEnabled = false
            isServiceRunning = false
            servicePhase = BackgroundServiceStartPhase.STOPPED
            sessionEpoch++
            cancelNotification()
        }

        fun signOut() {
            activeOwnerUserId = null
            isTrackingEnabled = false
            isServiceRunning = false
            servicePhase = BackgroundServiceStartPhase.STOPPED
            lastConfirmedContent = null
            sessionEpoch++
            cancelNotification()
        }

        fun switchOwner(
            nextOwner: String,
            content: StepNotificationContent = StepNotificationContent(
                title = StepNotificationManager.DEFAULT_TITLE,
                body = "0 steps today",
            ),
        ) {
            val previousCancel = cancelCount
            cancelNotification()
            assertEquals(previousCancel + 1, cancelCount)
            startBackgroundSession(ownerUserId = nextOwner, content = content)
        }

        fun detachActivity() {
            isNotificationChannelAttached = false
            if (!isBackgroundEligible()) {
                coordinator.invalidatePendingRestore()
            }
        }

        fun revokeActivityPermission() {
            activityPermissionGranted = false
            sessionEpoch++
            cancelNotification()
        }

        fun revokeNotificationPermission() {
            notificationPermissionAllowed = false
        }

        private fun isBackgroundEligible(): Boolean =
            isServiceRunning &&
                isTrackingEnabled &&
                activeOwnerUserId != null &&
                (servicePhase == BackgroundServiceStartPhase.READY ||
                    servicePhase == BackgroundServiceStartPhase.STARTING)

        private fun currentEligibility(): StepNotificationRestoreEligibility {
            val bgActive = isBackgroundEligible()
            val fgActive = !bgActive &&
                isNotificationChannelAttached &&
                lastRendered != null
            return StepNotificationRestoreEligibility(
                isBackgroundSessionActive = bgActive,
                isForegroundSessionActive = fgActive,
                activeOwnerUserId = if (bgActive) activeOwnerUserId else null,
                sessionEpoch = sessionEpoch,
                cancelEpoch = cancelEpoch,
                activityPermissionGranted = activityPermissionGranted,
                notificationPermissionAllowed = notificationPermissionAllowed,
            )
        }

        private fun resolveContent(): StepNotificationContent? {
            if (isBackgroundEligible()) {
                return lastConfirmedContent ?: StepTrackingRuntime.defaultNotificationContent()
            }
            if (isNotificationChannelAttached) {
                return lastRendered
            }
            return null
        }

        private fun repostAfterDismissal(
            content: StepNotificationContent,
            expectedCancelEpoch: Long,
        ): Boolean {
            if (cancelEpoch != expectedCancelEpoch || lastRendered == null) {
                return false
            }
            if (!notificationPermissionAllowed) {
                lastRendered = null
                return false
            }
            lastRendered = content
            postedNotifications.add(content)
            return true
        }
    }

    @Test
    fun restorationDoesNotOccurBefore5000MsAndOccursAt5000Ms() {
        val harness = TestNotificationHarness()
        harness.startBackgroundSession(
            content = StepNotificationContent(
                title = StepNotificationManager.DEFAULT_TITLE,
                body = "310 steps today",
            ),
        )
        harness.isNotificationChannelAttached = true
        harness.postedNotifications.clear()

        assertTrue(harness.coordinator.onNotificationDismissed())
        assertTrue(harness.coordinator.hasPendingRestore)

        harness.scheduler.advanceBy(4_999L)
        assertTrue(harness.postedNotifications.isEmpty())
        assertTrue(harness.coordinator.hasPendingRestore)

        harness.scheduler.advanceBy(1L)
        assertFalse(harness.coordinator.hasPendingRestore)
        assertEquals(1, harness.postedNotifications.size)
        assertEquals("310 steps today", harness.postedNotifications.single().body)
    }

    @Test
    fun restorationWorksWithFlutterActivityDetachedForBackgroundAndRejectsDetachedForegroundOnly() {
        val bgHarness = TestNotificationHarness()
        bgHarness.startBackgroundSession(
            content = StepNotificationContent(
                title = StepNotificationManager.DEFAULT_TITLE,
                body = "850 steps today",
            ),
        )
        bgHarness.detachActivity()
        bgHarness.postedNotifications.clear()

        assertTrue(bgHarness.coordinator.onNotificationDismissed())
        bgHarness.scheduler.advanceBy(StepNotificationRestoreCoordinator.RESTORE_DELAY_MS)
        assertEquals(1, bgHarness.postedNotifications.size)
        assertEquals("850 steps today", bgHarness.postedNotifications.single().body)

        // Foreground-only works while attached, and never restores after detachment.
        val fgHarness = TestNotificationHarness()
        fgHarness.startForegroundOnlySession(
            content = StepNotificationContent(
                title = StepNotificationManager.DEFAULT_TITLE,
                body = "64 steps today",
            ),
        )
        fgHarness.postedNotifications.clear()

        assertTrue(fgHarness.coordinator.onNotificationDismissed())
        fgHarness.scheduler.advanceBy(StepNotificationRestoreCoordinator.RESTORE_DELAY_MS)
        assertEquals(1, fgHarness.postedNotifications.size)
        assertEquals("64 steps today", fgHarness.postedNotifications.single().body)

        fgHarness.postedNotifications.clear()
        fgHarness.detachActivity()
        assertFalse(fgHarness.coordinator.onNotificationDismissed())
        fgHarness.scheduler.advanceBy(StepNotificationRestoreCoordinator.RESTORE_DELAY_MS)
        assertTrue(fgHarness.postedNotifications.isEmpty())
    }

    @Test
    fun restoredContentReflectsLatestStepCountAtFireTime() {
        val harness = TestNotificationHarness()
        harness.startBackgroundSession(
            content = StepNotificationContent(
                title = StepNotificationManager.DEFAULT_TITLE,
                body = "120 steps today",
            ),
        )
        harness.postedNotifications.clear()

        assertTrue(harness.coordinator.onNotificationDismissed())
        harness.scheduler.advanceBy(2_000L)
        harness.updateConfirmedContentWithoutPosting("245 steps today")

        harness.scheduler.advanceBy(3_000L)
        assertEquals(1, harness.postedNotifications.size)
        assertEquals("245 steps today", harness.postedNotifications.single().body)
    }

    @Test
    fun repeatedDismissalsDebounceIntoSingleRestoration() {
        val harness = TestNotificationHarness()
        harness.startBackgroundSession(
            content = StepNotificationContent(
                title = StepNotificationManager.DEFAULT_TITLE,
                body = "500 steps today",
            ),
        )
        harness.postedNotifications.clear()

        assertTrue(harness.coordinator.onNotificationDismissed())
        assertEquals(1, harness.scheduler.activeTaskCount)

        harness.scheduler.advanceBy(3_000L)
        assertTrue(harness.coordinator.onNotificationDismissed())
        assertEquals(1, harness.scheduler.activeTaskCount)
        assertEquals(2, harness.scheduler.totalScheduledCount)

        // Original 5,000 ms mark must not fire because the second dismissal reset the delay.
        harness.scheduler.advanceBy(2_000L)
        assertTrue(harness.postedNotifications.isEmpty())

        harness.scheduler.advanceBy(2_999L)
        assertTrue(harness.postedNotifications.isEmpty())

        harness.scheduler.advanceBy(1L)
        assertEquals(1, harness.postedNotifications.size)
        assertEquals("500 steps today", harness.postedNotifications.single().body)
    }

    @Test
    fun successfulInterveningPostAndMarkRenderedCancelPendingRestoration() {
        val harness = TestNotificationHarness()
        harness.startBackgroundSession(
            content = StepNotificationContent(
                title = StepNotificationManager.DEFAULT_TITLE,
                body = "100 steps today",
            ),
        )
        harness.postedNotifications.clear()

        assertTrue(harness.coordinator.onNotificationDismissed())
        harness.scheduler.advanceBy(2_000L)

        val updateResult = harness.postNotification(
            title = StepNotificationManager.DEFAULT_TITLE,
            body = "115 steps today",
        )
        assertTrue(updateResult.posted)
        assertFalse(harness.coordinator.hasPendingRestore)
        assertEquals(0, harness.scheduler.activeTaskCount)

        harness.scheduler.advanceBy(5_000L)
        assertEquals(1, harness.postedNotifications.size)
        assertEquals("115 steps today", harness.postedNotifications.single().body)

        // Re-promoting foreground service via markRendered also cancels a pending restore.
        harness.postedNotifications.clear()
        assertTrue(harness.coordinator.onNotificationDismissed())
        harness.scheduler.advanceBy(1_500L)
        harness.markRendered(StepNotificationManager.DEFAULT_TITLE, "115 steps today")
        assertFalse(harness.coordinator.hasPendingRestore)

        harness.scheduler.advanceBy(5_000L)
        assertTrue(harness.postedNotifications.isEmpty())
    }

    @Test
    fun deduplicatedUpdateDoesNotCancelPendingRestoration() {
        val harness = TestNotificationHarness()
        harness.startBackgroundSession(
            content = StepNotificationContent(
                title = StepNotificationManager.DEFAULT_TITLE,
                body = "400 steps today",
            ),
        )
        harness.postedNotifications.clear()

        assertTrue(harness.coordinator.onNotificationDismissed())
        harness.scheduler.advanceBy(2_500L)

        // Same content, deduplicated -> did NOT actually notify, so timer stays armed.
        val dedupResult = harness.postNotification(
            title = StepNotificationManager.DEFAULT_TITLE,
            body = "400 steps today",
            restoreIfDismissed = false,
        )
        assertFalse(dedupResult.posted)
        assertTrue(dedupResult.deduplicated)
        assertTrue(harness.coordinator.hasPendingRestore)

        // Suppressed restoreIfDismissed fallback (e.g. API < 23 / restricted activeNotifications).
        val suppressedFallbackResult = harness.postNotification(
            title = StepNotificationManager.DEFAULT_TITLE,
            body = "400 steps today",
            restoreIfDismissed = true,
            notificationPresentInShade = true,
        )
        assertFalse(suppressedFallbackResult.posted)
        assertTrue(suppressedFallbackResult.deduplicated)
        assertTrue(harness.coordinator.hasPendingRestore)

        harness.scheduler.advanceBy(2_500L)
        assertEquals(1, harness.postedNotifications.size)
        assertEquals("400 steps today", harness.postedNotifications.single().body)
    }

    @Test
    fun disableCancelSignOutOwnerSwitchAndPermissionRevocationPreventRestoration() {
        // 1. Tracking disable
        run {
            val harness = TestNotificationHarness()
            harness.startBackgroundSession()
            harness.postedNotifications.clear()
            assertTrue(harness.coordinator.onNotificationDismissed())
            harness.scheduler.advanceBy(1_000L)
            harness.disableTracking()
            harness.scheduler.advanceBy(StepNotificationRestoreCoordinator.RESTORE_DELAY_MS)
            assertTrue(harness.postedNotifications.isEmpty())
            assertFalse(harness.coordinator.onNotificationDismissed())
        }

        // 2. Explicit notification cancel
        run {
            val harness = TestNotificationHarness()
            harness.startBackgroundSession()
            harness.postedNotifications.clear()
            assertTrue(harness.coordinator.onNotificationDismissed())
            harness.scheduler.advanceBy(1_000L)
            harness.cancelNotification()
            harness.scheduler.advanceBy(StepNotificationRestoreCoordinator.RESTORE_DELAY_MS)
            assertTrue(harness.postedNotifications.isEmpty())
        }

        // 3. Sign-out
        run {
            val harness = TestNotificationHarness()
            harness.startBackgroundSession()
            harness.postedNotifications.clear()
            assertTrue(harness.coordinator.onNotificationDismissed())
            harness.scheduler.advanceBy(1_000L)
            harness.signOut()
            harness.scheduler.advanceBy(StepNotificationRestoreCoordinator.RESTORE_DELAY_MS)
            assertTrue(harness.postedNotifications.isEmpty())
        }

        // 4. Owner switch (owner-a dismissed -> switched to owner-b -> owner-a must not restore)
        run {
            val harness = TestNotificationHarness()
            harness.startBackgroundSession(
                ownerUserId = OWNER_A,
                content = StepNotificationContent(
                    title = StepNotificationManager.DEFAULT_TITLE,
                    body = "900 steps today",
                ),
            )
            harness.postedNotifications.clear()
            assertTrue(harness.coordinator.onNotificationDismissed())
            harness.scheduler.advanceBy(2_000L)
            harness.switchOwner(
                nextOwner = OWNER_B,
                content = StepNotificationContent(
                    title = StepNotificationManager.DEFAULT_TITLE,
                    body = "12 steps today",
                ),
            )
            harness.scheduler.advanceBy(StepNotificationRestoreCoordinator.RESTORE_DELAY_MS)
            assertTrue(harness.postedNotifications.isEmpty())
        }

        // 5. ACTIVITY_RECOGNITION revoked during window
        run {
            val harness = TestNotificationHarness()
            harness.startBackgroundSession()
            harness.postedNotifications.clear()
            assertTrue(harness.coordinator.onNotificationDismissed())
            harness.scheduler.advanceBy(1_500L)
            harness.revokeActivityPermission()
            harness.scheduler.advanceBy(StepNotificationRestoreCoordinator.RESTORE_DELAY_MS)
            assertTrue(harness.postedNotifications.isEmpty())
            assertFalse(harness.coordinator.onNotificationDismissed())
        }

        // 6. OS notification permission / areNotificationsEnabled revoked during window
        run {
            val harness = TestNotificationHarness()
            harness.startBackgroundSession()
            harness.postedNotifications.clear()
            assertTrue(harness.coordinator.onNotificationDismissed())
            harness.scheduler.advanceBy(1_500L)
            harness.revokeNotificationPermission()
            harness.scheduler.advanceBy(StepNotificationRestoreCoordinator.RESTORE_DELAY_MS)
            assertTrue(harness.postedNotifications.isEmpty())
            assertFalse(harness.coordinator.onNotificationDismissed())
        }
    }

    @Test
    fun staleSchedulerCallbackCannotRestoreAcrossOwnerSwitchEvenWithoutCancellation() {
        var isOwnerB = false
        val cancelEpoch = 1L
        var sessionEpoch = 1L
        var repostCount = 0

        // Custom scheduler that ignores cancel() to prove epoch/owner guards still block stale callbacks.
        val uncancelledCallbacks = mutableListOf<() -> Unit>()
        val nonCancellingScheduler = object : StepNotificationRestoreScheduler {
            override fun schedule(delayMs: Long, action: () -> Unit): Any {
                uncancelledCallbacks.add(action)
                return action
            }

            override fun cancel(handle: Any) {
                // Intentionally no-op to test defensive runtime guards.
            }
        }

        val coordinator = StepNotificationRestoreCoordinator(
            scheduler = nonCancellingScheduler,
            delayMs = StepNotificationRestoreCoordinator.RESTORE_DELAY_MS,
            eligibilityProvider = {
                StepNotificationRestoreEligibility(
                    isBackgroundSessionActive = true,
                    isForegroundSessionActive = false,
                    activeOwnerUserId = if (isOwnerB) OWNER_B else OWNER_A,
                    sessionEpoch = sessionEpoch,
                    cancelEpoch = cancelEpoch,
                    activityPermissionGranted = true,
                    notificationPermissionAllowed = true,
                )
            },
            contentResolver = {
                StepNotificationContent(
                    title = StepNotificationManager.DEFAULT_TITLE,
                    body = "777 steps today",
                )
            },
            notificationReposter = { _, _ ->
                repostCount++
                true
            },
        )

        assertTrue(coordinator.onNotificationDismissed())
        assertEquals(1, uncancelledCallbacks.size)

        // Switch owner without even changing cancelEpoch or generation explicitly first:
        isOwnerB = true
        sessionEpoch++
        uncancelledCallbacks.single().invoke()
        assertEquals(0, repostCount)
    }

    @Test
    fun deleteIntentSpecIsExplicitImmutableAndUsesDistinctRequestCode() {
        val modernSpec = StepNotificationManager.buildDeleteIntentSpec(
            packageName = "com.example.fittrack",
            sdkInt = 34,
        )
        assertEquals("com.example.fittrack", modernSpec.packageName)
        assertEquals(
            StepNotificationDismissReceiver::class.java.name,
            modernSpec.receiverClassName,
        )
        assertEquals(
            StepNotificationDismissReceiver.ACTION_NOTIFICATION_DISMISSED,
            modernSpec.action,
        )
        assertEquals(StepNotificationManager.DELETE_INTENT_REQUEST_CODE, modernSpec.requestCode)
        assertNotEquals(StepNotificationManager.CONTENT_INTENT_REQUEST_CODE, modernSpec.requestCode)
        assertNotEquals(StepNotificationManager.NOTIFICATION_ID, modernSpec.requestCode)
        assertEquals(
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            modernSpec.flags,
        )

        val legacySpec = StepNotificationManager.buildDeleteIntentSpec(
            packageName = "com.example.fittrack",
            sdkInt = 21,
        )
        assertEquals(PendingIntent.FLAG_UPDATE_CURRENT, legacySpec.flags)
    }

    @Test
    fun existingNotificationLifecycleAndFormattingRemainIntact() {
        assertEquals(
            StepNotificationManager.FALLBACK_BODY,
            StepNotificationManager.formatBody(null),
        )
        assertEquals(
            StepNotificationManager.FALLBACK_BODY,
            StepNotificationManager.formatBody(-1),
        )
        assertTrue(StepNotificationManager.formatBody(0).contains("0"))
        assertTrue(StepNotificationManager.formatBody(1234).endsWith("steps today"))

        val harness = TestNotificationHarness()
        harness.isNotificationChannelAttached = true
        harness.startBackgroundSession(
            ownerUserId = OWNER_A,
            content = StepNotificationContent(
                title = StepNotificationManager.DEFAULT_TITLE,
                body = StepNotificationManager.FALLBACK_BODY,
            ),
        )
        assertEquals(
            StepNotificationManager.FALLBACK_BODY,
            harness.lastRendered?.body,
        )

        val firstUpdate = harness.postNotification(
            title = StepNotificationManager.DEFAULT_TITLE,
            body = "250 steps today",
        )
        assertTrue(firstUpdate.posted)
        assertFalse(firstUpdate.deduplicated)

        val dupUpdate = harness.postNotification(
            title = StepNotificationManager.DEFAULT_TITLE,
            body = "250 steps today",
        )
        assertFalse(dupUpdate.posted)
        assertTrue(dupUpdate.deduplicated)

        harness.cancelNotification()
        assertEquals(1, harness.cancelCount)
        assertEquals(null, harness.lastRendered)
    }

    @Test
    fun presentationSpecUsesBigTextStylePreservesPrivacyAndPoint1RestoresMultiMetricContent() {
        val multiMetricBody = "5,420 steps · Est. 3.90 km · ~140 kcal"
        val spec = StepNotificationManager.buildPresentationSpec(
            title = StepNotificationManager.DEFAULT_TITLE,
            body = multiMetricBody,
        )

        assertEquals(StepNotificationManager.DEFAULT_TITLE, spec.title)
        assertEquals(multiMetricBody, spec.contentText)
        assertEquals(multiMetricBody, spec.bigText)
        assertTrue(spec.usesBigTextStyle)
        assertTrue(spec.ongoing)
        assertTrue(spec.onlyAlertOnce)
        assertFalse(spec.autoCancel)
        assertEquals(Notification.CATEGORY_STATUS, spec.category)
        assertEquals(Notification.VISIBILITY_PRIVATE, spec.visibility)
        assertEquals(StepNotificationManager.DEFAULT_TITLE, spec.publicTitle)
        assertEquals(StepNotificationManager.PUBLIC_BODY, spec.publicBody)
        assertEquals(Notification.VISIBILITY_PUBLIC, spec.publicVisibility)

        val harness = TestNotificationHarness()
        harness.startBackgroundSession(
            content = StepNotificationContent(
                title = StepNotificationManager.DEFAULT_TITLE,
                body = multiMetricBody,
            ),
        )
        harness.postedNotifications.clear()

        assertTrue(harness.coordinator.onNotificationDismissed())
        harness.scheduler.advanceBy(4_999L)
        assertTrue(harness.postedNotifications.isEmpty())

        harness.scheduler.advanceBy(1L)
        assertEquals(1, harness.postedNotifications.size)
        assertEquals(multiMetricBody, harness.postedNotifications.single().body)
    }

    companion object {
        private const val OWNER_A = "11111111-1111-4111-8111-111111111111"
        private const val OWNER_B = "22222222-2222-4222-8222-222222222222"
    }
}
