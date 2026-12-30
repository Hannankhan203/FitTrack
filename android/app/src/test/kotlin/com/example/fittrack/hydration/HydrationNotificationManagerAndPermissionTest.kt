package com.example.fittrack.hydration

import android.app.Activity
import android.app.Notification
import android.app.NotificationManager
import android.os.Build
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class HydrationNotificationManagerAndPermissionTest {

    private class FakeNotificationBackend : HydrationNotificationBackend {
        var channelEnsureCount = 0
        var notificationsEnabled = true
        var channelEnabled = true
        var channelStateOverride: HydrationChannelState? = null
        var runtimeGranted = true
        var simulateCustomViewFailure = false
        var simulateSecurityException = false
        var nextPostSucceeds = true
        val postedNotificationIds = mutableListOf<Int>()
        val cancelledNotificationIds = mutableListOf<Int>()
        var lastPresentation: HydrationNotificationPresentationSpec? = null

        override fun ensureChannel() {
            channelEnsureCount++
        }

        override fun areNotificationsEnabled(): Boolean = notificationsEnabled

        override fun isChannelEnabled(): Boolean =
            checkChannelState() == HydrationChannelState.ENABLED

        override fun checkChannelState(): HydrationChannelState =
            channelStateOverride ?: if (channelEnabled) HydrationChannelState.ENABLED else HydrationChannelState.DISABLED

        override fun isPermissionAllowed(): Boolean =
            notificationsEnabled && isChannelEnabled() && runtimeGranted

        override fun postHydrationNotification(
            notificationId: Int,
            ownerUserId: String,
            scheduleRevision: Long,
            presentation: HydrationNotificationPresentationSpec,
        ): HydrationBackendPostOutcome {
            if (simulateSecurityException) {
                return HydrationBackendPostOutcome(
                    posted = false,
                    mode = HydrationBackendPostMode.FAILED,
                    permissionDenied = true,
                    errorMessage = "POST_NOTIFICATIONS denied",
                    errorCategory = HydrationDiagnosticErrorCategory.SECURITY_EXCEPTION,
                )
            }
            if (!nextPostSucceeds) {
                return HydrationBackendPostOutcome(
                    posted = false,
                    mode = HydrationBackendPostMode.FAILED,
                    errorMessage = "OS error",
                    errorCategory = HydrationDiagnosticErrorCategory.RUNTIME_EXCEPTION,
                )
            }
            ensureChannel()
            postedNotificationIds.add(notificationId)
            lastPresentation = presentation
            return if (simulateCustomViewFailure) {
                HydrationBackendPostOutcome(
                    posted = true,
                    mode = HydrationBackendPostMode.BIG_TEXT_FALLBACK,
                )
            } else {
                HydrationBackendPostOutcome(
                    posted = true,
                    mode = HydrationBackendPostMode.DECORATED_CUSTOM_VIEW,
                )
            }
        }

        override fun cancelHydrationNotification(notificationId: Int): Boolean {
            cancelledNotificationIds.add(notificationId)
            return true
        }
    }

    private class FakePermissionGateway(
        var apiLevel: Int = Build.VERSION_CODES.TIRAMISU,
        var osNotificationsEnabled: Boolean = true,
        var osChannelEnabled: Boolean = true,
        var granted: Boolean = false,
        var requestedBefore: Boolean = false,
        var showRationale: Boolean = false,
        var openSettingsResult: Boolean = true,
    ) : HydrationPermissionPlatformGateway {
        var openSettingsCalledCount = 0

        override fun sdkInt(): Int = apiLevel

        override fun areNotificationsEnabled(): Boolean = osNotificationsEnabled

        override fun isChannelEnabled(channelId: String): Boolean = osChannelEnabled

        override fun isPostNotificationsGranted(): Boolean = granted

        override fun hasRequestedPermissionBefore(): Boolean = requestedBefore

        override fun markPermissionRequested() {
            requestedBefore = true
        }

        override fun shouldShowRequestPermissionRationale(activity: Activity): Boolean = showRationale

        override fun requestPostNotifications(activity: Activity, requestCode: Int) = Unit

        override fun openAppNotificationSettings(activity: Activity?): Boolean {
            openSettingsCalledCount++
            return openSettingsResult
        }
    }

    @Test
    fun channelAndNotificationSpecs_useDedicatedIdsAndDefaultImportance() {
        val channel = HydrationNotificationManager.buildChannelSpec()
        assertEquals("fittrack_hydration_reminders", channel.id)
        assertEquals(NotificationManager.IMPORTANCE_DEFAULT, channel.importance)
        assertEquals(Notification.VISIBILITY_PRIVATE, channel.lockscreenVisibility)

        val behaviorApi26 = HydrationNotificationManager.buildBehaviorSpec(
            sdkInt = Build.VERSION_CODES.O,
            customViewsAvailable = true,
        )
        assertEquals("fittrack_hydration_reminders", behaviorApi26.channelId)
        assertEquals(42001, behaviorApi26.notificationId)
        assertFalse(behaviorApi26.ongoing)
        assertTrue(behaviorApi26.autoCancel)
        assertFalse(behaviorApi26.onlyAlertOnce)
        assertEquals(Notification.CATEGORY_REMINDER, behaviorApi26.category)
        assertEquals(Notification.VISIBILITY_PRIVATE, behaviorApi26.visibility)
        assertEquals(Notification.VISIBILITY_PUBLIC, behaviorApi26.publicVisibility)
        assertTrue(behaviorApi26.usesDecoratedCustomViewStyle)
        assertFalse(behaviorApi26.usesBigTextFallback)

        val behaviorLegacy = HydrationNotificationManager.buildBehaviorSpec(
            sdkInt = Build.VERSION_CODES.M,
            customViewsAvailable = true,
        )
        assertFalse(behaviorLegacy.usesDecoratedCustomViewStyle)
        assertTrue(behaviorLegacy.usesBigTextFallback)
    }

    @Test
    fun pendingIntentRequestCodes_areUniqueAndStrictlySeparatedFromStepIds() {
        val owner = "11111111-2222-3333-4444-555555555555"
        val contentSpec = HydrationNotificationManager.buildContentIntentSpec(
            packageName = "com.example.fittrack",
            sdkInt = Build.VERSION_CODES.TIRAMISU,
        )
        val alarmSpec = HydrationReminderScheduler.buildAlarmIntentSpec(
            packageName = "com.example.fittrack",
            ownerUserId = owner,
            scheduleRevision = 3L,
            triggerKind = HydrationTriggerKind.REGULAR,
            plannedTriggerEpochMs = 100_000L,
            sdkInt = Build.VERSION_CODES.TIRAMISU,
        )
        val snoozeSpecs = HydrationNotificationManager.buildSnoozeActionSpecs(
            packageName = "com.example.fittrack",
            ownerUserId = owner,
            scheduleRevision = 3L,
            sdkInt = Build.VERSION_CODES.TIRAMISU,
        )

        val allCodes = listOf(
            HydrationNotificationManager.NOTIFICATION_ID,
            contentSpec.requestCode,
            alarmSpec.requestCode,
        ) + snoozeSpecs.map { it.requestCode }

        assertEquals(6, allCodes.distinct().size)
        assertEquals(42001, HydrationNotificationManager.NOTIFICATION_ID)
        assertEquals(42002, contentSpec.requestCode)
        assertEquals(42003, alarmSpec.requestCode)
        assertEquals(listOf(42004, 42005, 42006), snoozeSpecs.map { it.requestCode })

        // Never overlaps with step notification ID (41001) or step request codes (41002..41004).
        val stepIds = setOf(41001, 41002, 41003, 41004)
        for (code in allCodes) {
            assertFalse(code in stepIds)
        }

        // Separate destination key from StepNotificationManager.EXTRA_NOTIFICATION_DESTINATION.
        assertNotEquals("extra_notification_destination", contentSpec.destinationKey)
        assertEquals(HydrationNotificationManager.DESTINATION_HYDRATION, contentSpec.destinationValue)
    }

    @Test
    fun showReminder_respectsPermissionAndFallsBackSafelyToBigTextStyle() {
        val backend = FakeNotificationBackend()
        val manager = HydrationNotificationManager(backend)
        val presentation = HydrationNotificationPresentationSpec.fromSnapshot(
            todayDateKey = "2026-03-10",
            snapshot = HydrationDailySnapshot(dateKey = "2026-03-10", consumedMl = 1250, targetMl = 2500),
        )

        // Lockscreen public strings remain privacy-safe.
        assertFalse(presentation.publicTitle.contains("1,250"))
        assertFalse(presentation.publicBody.contains("2,500"))

        // Permission denied blocks posting cleanly.
        backend.runtimeGranted = false
        val deniedResult = manager.showReminder(
            ownerUserId = "11111111-2222-3333-4444-555555555555",
            scheduleRevision = 1L,
            presentation = presentation,
        )
        assertFalse(deniedResult.posted)
        assertTrue(deniedResult.permissionDenied)
        assertTrue(backend.postedNotificationIds.isEmpty())

        // Custom view rendering failure still posts via BigTextStyle fallback.
        backend.runtimeGranted = true
        backend.simulateCustomViewFailure = true
        val fallbackResult = manager.showReminder(
            ownerUserId = "11111111-2222-3333-4444-555555555555",
            scheduleRevision = 1L,
            presentation = presentation,
        )
        assertTrue(fallbackResult.posted)
        assertTrue(fallbackResult.usedBigTextFallback)
        assertEquals(listOf(42001), backend.postedNotificationIds)

        // Cancel cancels only hydration notification 42001.
        assertTrue(manager.cancel())
        assertEquals(listOf(42001), backend.cancelledNotificationIds)
    }

    @Test
    fun permissionHelper_classifiesStatesChannelBlockAndOpenSettingsCleanly() {
        val gateway = FakePermissionGateway(
            apiLevel = Build.VERSION_CODES.TIRAMISU,
            osNotificationsEnabled = true,
            osChannelEnabled = true,
            granted = false,
            requestedBefore = false,
        )
        val helper = HydrationNotificationPermissionHelper(gateway)

        val unrequested = helper.checkPermission(activity = null)
        assertEquals(HydrationNotificationPermissionHelper.STATUS_DENIED, unrequested.status)
        assertFalse(unrequested.canShowNotification)
        assertFalse(unrequested.hasRequestedPermission)

        gateway.markPermissionRequested()
        val deniedAfterRequest = helper.checkPermission(activity = null)
        assertEquals(HydrationNotificationPermissionHelper.STATUS_DENIED, deniedAfterRequest.status)
        assertTrue(deniedAfterRequest.hasRequestedPermission)

        // Granted at runtime, but user disabled channel -> cannot show notification.
        gateway.granted = true
        gateway.osChannelEnabled = false
        val channelBlocked = helper.checkPermission(activity = null)
        assertEquals(HydrationNotificationPermissionHelper.STATUS_DENIED, channelBlocked.status)
        assertFalse(channelBlocked.channelEnabled)
        assertFalse(channelBlocked.canShowNotification)

        // Pre-Android 13 requires no runtime permission when OS & channel enabled.
        gateway.apiLevel = Build.VERSION_CODES.S
        gateway.osChannelEnabled = true
        val preTiramisu = helper.checkPermission(activity = null)
        assertEquals(HydrationNotificationPermissionHelper.STATUS_NOT_REQUIRED, preTiramisu.status)
        assertTrue(preTiramisu.canShowNotification)

        assertTrue(helper.openNotificationSettings(activity = null))
        assertEquals(1, gateway.openSettingsCalledCount)
    }

    @Test
    fun showReminder_distinguishesAccessIssuesAndSanitizesPostErrors() {
        val backend = FakeNotificationBackend()
        val manager = HydrationNotificationManager(backend)
        val presentation = HydrationNotificationPresentationSpec.fromSnapshot(
            todayDateKey = "2026-03-10",
            snapshot = HydrationDailySnapshot(dateKey = "2026-03-10", consumedMl = 500, targetMl = 2500),
        )
        val owner = "11111111-2222-3333-4444-555555555555"

        // CHANNEL_MISSING triggers ensureChannel() once and reports CHANNEL_MISSING if still absent.
        backend.channelStateOverride = HydrationChannelState.MISSING
        val missing = manager.showReminder(owner, 1L, presentation)
        assertFalse(missing.posted)
        assertTrue(missing.permissionDenied)
        assertEquals(1, backend.channelEnsureCount)
        assertEquals(HydrationDiagnosticErrorCategory.CHANNEL_MISSING, missing.errorCategory)

        // CHANNEL_DISABLED does not recreate channel and reports CHANNEL_DISABLED.
        backend.channelStateOverride = HydrationChannelState.DISABLED
        val disabled = manager.showReminder(owner, 1L, presentation)
        assertEquals(1, backend.channelEnsureCount)
        assertEquals(HydrationDiagnosticErrorCategory.CHANNEL_DISABLED, disabled.errorCategory)

        // CHANNEL_CHECK_FAILED fails closed.
        backend.channelStateOverride = HydrationChannelState.ERROR
        val checkFailed = manager.showReminder(owner, 1L, presentation)
        assertEquals(HydrationDiagnosticErrorCategory.CHANNEL_CHECK_FAILED, checkFailed.errorCategory)

        // APP_NOTIFICATIONS_DISABLED.
        backend.channelStateOverride = HydrationChannelState.ENABLED
        backend.notificationsEnabled = false
        val appDisabled = manager.showReminder(owner, 1L, presentation)
        assertEquals(HydrationDiagnosticErrorCategory.APP_NOTIFICATIONS_DISABLED, appDisabled.errorCategory)

        // POST_NOTIFICATIONS_DENIED.
        backend.notificationsEnabled = true
        backend.runtimeGranted = false
        val runtimeDenied = manager.showReminder(owner, 1L, presentation)
        assertEquals(HydrationDiagnosticErrorCategory.POST_NOTIFICATIONS_DENIED, runtimeDenied.errorCategory)

        // SecurityException during notify() reports sanitized SECURITY_EXCEPTION category.
        backend.runtimeGranted = true
        backend.simulateSecurityException = true
        val securityFailure = manager.showReminder(owner, 1L, presentation)
        assertFalse(securityFailure.posted)
        assertTrue(securityFailure.permissionDenied)
        assertEquals(HydrationDiagnosticErrorCategory.SECURITY_EXCEPTION, securityFailure.errorCategory)
    }

    @Test
    fun permissionHelper_failsClosedWhenChannelCheckErrorsOrIsMissing() {
        val gateway = FakePermissionGateway(
            apiLevel = Build.VERSION_CODES.TIRAMISU,
            osNotificationsEnabled = true,
            osChannelEnabled = false,
            granted = true,
            requestedBefore = true,
        )
        val helper = HydrationNotificationPermissionHelper(gateway)

        assertEquals(HydrationChannelState.DISABLED, gateway.checkChannelState(HydrationNotificationManager.CHANNEL_ID))
        val snapshot = helper.checkPermission(activity = null)
        assertFalse(snapshot.channelEnabled)
        assertFalse(snapshot.canShowNotification)
    }
}
