package com.example.fittrack.hydration

import android.app.Activity
import android.app.Notification
import android.app.NotificationManager
import android.os.Build
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import com.example.fittrack.steps.StepNotificationManager
import java.lang.reflect.Proxy
import java.util.Locale
import java.util.TimeZone
import java.util.concurrent.atomic.AtomicInteger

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
        var nextPostedAtEpochMs: Long? = null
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
                    postedAtEpochMs = nextPostedAtEpochMs,
                )
            } else {
                HydrationBackendPostOutcome(
                    posted = true,
                    mode = HydrationBackendPostMode.DECORATED_CUSTOM_VIEW,
                    postedAtEpochMs = nextPostedAtEpochMs,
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
        var notificationManagerAvailable: Boolean = true,
        var osNotificationsEnabled: Boolean = true,
        var osChannelEnabled: Boolean = true,
        var channelStateOverride: HydrationChannelState? = null,
        var throwOnChannelCheck: Boolean = false,
        var granted: Boolean = false,
        var requestedBefore: Boolean = false,
        var showRationale: Boolean = false,
        var openSettingsResult: Boolean = true,
    ) : HydrationPermissionPlatformGateway {
        var openSettingsCalledCount = 0
        var requestPermissionLaunchCount = 0

        override fun sdkInt(): Int = apiLevel

        override fun hasNotificationManager(): Boolean = notificationManagerAvailable

        override fun areNotificationsEnabled(): Boolean = osNotificationsEnabled

        override fun isChannelEnabled(channelId: String): Boolean =
            checkChannelState(channelId) == HydrationChannelState.ENABLED

        override fun checkChannelState(channelId: String): HydrationChannelState {
            if (!notificationManagerAvailable) {
                return HydrationChannelState.ERROR
            }
            if (throwOnChannelCheck) {
                throw RuntimeException("Simulated NotificationManager channel check failure")
            }
            return channelStateOverride ?: if (osChannelEnabled) {
                HydrationChannelState.ENABLED
            } else {
                HydrationChannelState.DISABLED
            }
        }

        override fun isPostNotificationsGranted(): Boolean = granted

        override fun hasRequestedPermissionBefore(): Boolean = requestedBefore

        override fun markPermissionRequested() {
            requestedBefore = true
        }

        override fun shouldShowRequestPermissionRationale(activity: Activity): Boolean = showRationale

        override fun requestPostNotifications(activity: Activity, requestCode: Int) {
            requestPermissionLaunchCount++
        }

        override fun openAppNotificationSettings(activity: Activity?): Boolean {
            openSettingsCalledCount++
            return openSettingsResult
        }
    }

    private class FakePermissionHost(
        var showRationale: Boolean = false,
        var throwOnRequest: Boolean = false,
    ) : HydrationPermissionHost {
        var requestCount = 0
        var lastRequestCode: Int? = null

        override fun shouldShowRequestPermissionRationale(): Boolean = showRationale

        override fun requestPostNotifications(requestCode: Int) {
            requestCount++
            lastRequestCode = requestCode
            if (throwOnRequest) {
                throw RuntimeException("Simulated permission prompt launch failure")
            }
        }
    }

    private class RecordingMethodResult : MethodChannel.Result {
        val successes = mutableListOf<Any?>()
        val errors = mutableListOf<Triple<String, String?, Any?>>()
        var notImplementedCount = 0

        override fun success(result: Any?) {
            successes.add(result)
        }

        override fun error(errorCode: String, errorMessage: String?, errorDetails: Any?) {
            errors.add(Triple(errorCode, errorMessage, errorDetails))
        }

        override fun notImplemented() {
            notImplementedCount++
        }
    }

    private class InMemoryStorage : HydrationPreferenceStorage {
        private val map = linkedMapOf<String, Any>()
        override fun getAllKeys(): Set<String> = map.keys.toSet()
        override fun contains(key: String): Boolean = map.containsKey(key)
        override fun getInt(key: String): Int? = map[key] as? Int
        override fun getLong(key: String): Long? = (map[key] as? Long) ?: (map[key] as? Int)?.toLong()
        override fun getBoolean(key: String): Boolean? = map[key] as? Boolean
        override fun getString(key: String): String? = map[key] as? String
        override fun edit(block: (HydrationPreferenceEditor) -> Unit): Boolean {
            val copy = linkedMapOf<String, Any>().apply { putAll(map) }
            block(object : HydrationPreferenceEditor {
                override fun putInt(key: String, value: Int) { copy[key] = value }
                override fun putLong(key: String, value: Long) { copy[key] = value }
                override fun putBoolean(key: String, value: Boolean) { copy[key] = value }
                override fun putString(key: String, value: String) { copy[key] = value }
                override fun remove(key: String) { copy.remove(key) }
                override fun clear() { copy.clear() }
            })
            map.clear()
            map.putAll(copy)
            return true
        }
    }

    private class DummyAlarmBackend : HydrationAlarmBackend {
        override fun scheduleSingleAlarm(spec: HydrationAlarmIntentSpec): Boolean = true
        override fun hasPendingAlarm(packageName: String): Boolean = false
        override fun cancelPendingAlarm(packageName: String): Boolean = true
    }

    private fun fakeBinaryMessenger(): BinaryMessenger =
        Proxy.newProxyInstance(
            BinaryMessenger::class.java.classLoader,
            arrayOf(BinaryMessenger::class.java),
        ) { _, method, _ ->
            when (method.returnType) {
                java.lang.Boolean.TYPE -> false
                java.lang.Integer.TYPE -> 0
                java.lang.Long.TYPE -> 0L
                else -> null
            }
        } as BinaryMessenger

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
        assertEquals(HydrationChannelState.DISABLED, snapshot.channelState)
        assertFalse(snapshot.canShowNotification)
        assertEquals(HydrationDiagnosticErrorCategory.CHANNEL_DISABLED, snapshot.errorCategory)
    }

    @Test
    fun channelInspection_distinguishesEnabledMissingDisabledErrorAndMissingNotificationManager() {
        // 1. Channel enabled (importance > IMPORTANCE_NONE).
        val enabled = HydrationNotificationPermissionHelper.inspectChannelState(
            sdkInt = Build.VERSION_CODES.TIRAMISU,
            hasNotificationManager = true,
            readChannelImportance = { NotificationManager.IMPORTANCE_DEFAULT },
        )
        assertEquals(HydrationChannelState.ENABLED, enabled.state)
        assertTrue(enabled.notificationManagerAvailable)
        assertNull(enabled.errorCategory)

        // 2. Channel missing (getNotificationChannel returns null) must not report DISABLED.
        val missing = HydrationNotificationPermissionHelper.inspectChannelState(
            sdkInt = Build.VERSION_CODES.TIRAMISU,
            hasNotificationManager = true,
            readChannelImportance = { null },
        )
        assertEquals(HydrationChannelState.MISSING, missing.state)
        assertTrue(missing.notificationManagerAvailable)
        assertEquals(HydrationDiagnosticErrorCategory.CHANNEL_MISSING, missing.errorCategory)

        // 3. Channel importance == IMPORTANCE_NONE must report DISABLED.
        val disabled = HydrationNotificationPermissionHelper.inspectChannelState(
            sdkInt = Build.VERSION_CODES.TIRAMISU,
            hasNotificationManager = true,
            readChannelImportance = { NotificationManager.IMPORTANCE_NONE },
        )
        assertEquals(HydrationChannelState.DISABLED, disabled.state)
        assertTrue(disabled.notificationManagerAvailable)
        assertEquals(HydrationDiagnosticErrorCategory.CHANNEL_DISABLED, disabled.errorCategory)

        // 4. Inspection exception must report ERROR, never DISABLED.
        val inspectionFailure = HydrationNotificationPermissionHelper.inspectChannelState(
            sdkInt = Build.VERSION_CODES.TIRAMISU,
            hasNotificationManager = true,
            readChannelImportance = { throw SecurityException("Binder read failed") },
        )
        assertEquals(HydrationChannelState.ERROR, inspectionFailure.state)
        assertTrue(inspectionFailure.notificationManagerAvailable)
        assertEquals(HydrationDiagnosticErrorCategory.CHANNEL_CHECK_FAILED, inspectionFailure.errorCategory)

        // 5. Missing NotificationManager must be handled explicitly across SDK levels.
        val missingManager = HydrationNotificationPermissionHelper.inspectChannelState(
            sdkInt = Build.VERSION_CODES.M,
            hasNotificationManager = false,
            readChannelImportance = { NotificationManager.IMPORTANCE_DEFAULT },
        )
        assertEquals(HydrationChannelState.ERROR, missingManager.state)
        assertFalse(missingManager.notificationManagerAvailable)
        assertEquals(HydrationDiagnosticErrorCategory.NOTIFICATION_MANAGER_UNAVAILABLE, missingManager.errorCategory)
    }

    @Test
    fun permissionHelper_exposesStructuredChannelStateAndPreservesPostNotificationsIndependence() {
        val gateway = FakePermissionGateway(
            apiLevel = Build.VERSION_CODES.TIRAMISU,
            notificationManagerAvailable = true,
            osNotificationsEnabled = true,
            granted = true,
            requestedBefore = true,
        )
        val helper = HydrationNotificationPermissionHelper(gateway)

        // Enabled channel + granted runtime permission.
        gateway.channelStateOverride = HydrationChannelState.ENABLED
        val enabledSnap = helper.checkPermission(activity = null)
        assertEquals(HydrationChannelState.ENABLED, enabledSnap.channelState)
        assertTrue(enabledSnap.channelEnabled)
        assertTrue(enabledSnap.runtimePermissionGranted)
        assertTrue(enabledSnap.canShowNotification)
        assertTrue(enabledSnap.notificationManagerAvailable)
        assertNull(enabledSnap.errorCategory)
        assertEquals("enabled", enabledSnap.toChannelMap()["channelState"])

        // Missing channel fails closed without misreporting channel as user-disabled.
        gateway.channelStateOverride = HydrationChannelState.MISSING
        val missingSnap = helper.checkPermission(activity = null)
        assertEquals(HydrationChannelState.MISSING, missingSnap.channelState)
        assertFalse(missingSnap.channelEnabled)
        assertFalse(missingSnap.canShowNotification)
        assertEquals(HydrationNotificationPermissionHelper.STATUS_DENIED, missingSnap.status)
        assertEquals(HydrationDiagnosticErrorCategory.CHANNEL_MISSING, missingSnap.errorCategory)
        assertEquals("missing", missingSnap.toChannelMap()["channelState"])

        // Disabled channel reports DISABLED cleanly.
        gateway.channelStateOverride = HydrationChannelState.DISABLED
        val disabledSnap = helper.checkPermission(activity = null)
        assertEquals(HydrationChannelState.DISABLED, disabledSnap.channelState)
        assertFalse(disabledSnap.channelEnabled)
        assertFalse(disabledSnap.canShowNotification)
        assertEquals(HydrationDiagnosticErrorCategory.CHANNEL_DISABLED, disabledSnap.errorCategory)
        assertEquals("disabled", disabledSnap.toChannelMap()["channelState"])

        // Channel inspection exception reports ERROR and fails closed.
        gateway.channelStateOverride = null
        gateway.throwOnChannelCheck = true
        val errorSnap = helper.checkPermission(activity = null)
        assertEquals(HydrationChannelState.ERROR, errorSnap.channelState)
        assertFalse(errorSnap.channelEnabled)
        assertFalse(errorSnap.canShowNotification)
        assertEquals(HydrationDiagnosticErrorCategory.CHANNEL_CHECK_FAILED, errorSnap.errorCategory)
        assertEquals("error", errorSnap.toChannelMap()["channelState"])
        gateway.throwOnChannelCheck = false

        // NotificationManager unavailable reports notificationManagerAvailable=false and ERROR.
        gateway.notificationManagerAvailable = false
        val noManagerSnap = helper.checkPermission(activity = null)
        assertFalse(noManagerSnap.notificationManagerAvailable)
        assertFalse(noManagerSnap.notificationsEnabled)
        assertEquals(HydrationChannelState.ERROR, noManagerSnap.channelState)
        assertFalse(noManagerSnap.canShowNotification)
        assertEquals(HydrationDiagnosticErrorCategory.NOTIFICATION_MANAGER_UNAVAILABLE, noManagerSnap.errorCategory)
        assertEquals(false, noManagerSnap.toChannelMap()["notificationManagerAvailable"])

        // POST_NOTIFICATIONS denied is tracked independently for every channel state.
        gateway.notificationManagerAvailable = true
        gateway.granted = false
        for (state in HydrationChannelState.entries) {
            gateway.channelStateOverride = state
            val deniedWithChannelState = helper.checkPermission(activity = null)
            assertFalse(deniedWithChannelState.runtimePermissionGranted)
            assertFalse(deniedWithChannelState.canShowNotification)
            assertEquals(state, deniedWithChannelState.channelState)
            assertEquals(
                state == HydrationChannelState.ENABLED,
                deniedWithChannelState.channelEnabled,
            )
            val expectedCategory = when (state) {
                HydrationChannelState.ENABLED -> HydrationDiagnosticErrorCategory.POST_NOTIFICATIONS_DENIED
                HydrationChannelState.MISSING -> HydrationDiagnosticErrorCategory.CHANNEL_MISSING
                HydrationChannelState.DISABLED -> HydrationDiagnosticErrorCategory.CHANNEL_DISABLED
                HydrationChannelState.ERROR -> HydrationDiagnosticErrorCategory.CHANNEL_CHECK_FAILED
            }
            assertEquals(expectedCategory, deniedWithChannelState.errorCategory)
        }
    }

    @Test
    fun permissionHelper_completesCallbackOnceOnGrantCancelAndLaunchFailure() {
        val gateway = FakePermissionGateway(
            apiLevel = Build.VERSION_CODES.TIRAMISU,
            granted = false,
            requestedBefore = false,
        )
        val helper = HydrationNotificationPermissionHelper(gateway)
        val host = FakePermissionHost(showRationale = true)

        // 1. User responds: callback invokes once even if OS delivers onRequestPermissionsResult twice.
        val firstCallbacks = mutableListOf<HydrationNotificationPermissionSnapshot>()
        helper.requestPermissionWithHost(host) { firstCallbacks.add(it) }
        assertTrue(helper.hasPendingRequest())
        assertEquals(1, host.requestCount)

        // Overlapping request completes immediately once without clobbering the pending request.
        val overlappingCallbacks = mutableListOf<HydrationNotificationPermissionSnapshot>()
        helper.requestPermissionWithHost(host) { overlappingCallbacks.add(it) }
        assertEquals(1, overlappingCallbacks.size)
        assertTrue(helper.hasPendingRequest())

        gateway.granted = true
        assertTrue(
            helper.onRequestPermissionsResultWithHost(
                host = host,
                requestCode = HydrationNotificationPermissionHelper.REQUEST_CODE_POST_NOTIFICATIONS,
                permissions = emptyArray(),
                grantResults = intArrayOf(0),
            ),
        )
        // Duplicate OS callback must be ignored.
        assertTrue(
            helper.onRequestPermissionsResultWithHost(
                host = host,
                requestCode = HydrationNotificationPermissionHelper.REQUEST_CODE_POST_NOTIFICATIONS,
                permissions = emptyArray(),
                grantResults = intArrayOf(0),
            ),
        )
        assertEquals(1, firstCallbacks.size)
        assertTrue(firstCallbacks.single().canShowNotification)
        assertFalse(helper.hasPendingRequest())

        // 2. Cancellation while a request is pending completes once and suppresses later result delivery.
        gateway.granted = false
        val cancelledCallbacks = mutableListOf<HydrationNotificationPermissionSnapshot>()
        helper.requestPermissionWithHost(host) { cancelledCallbacks.add(it) }
        assertTrue(helper.hasPendingRequest())

        helper.cancelPendingRequest()
        helper.cancelPendingRequest() // Second cancel is a safe no-op.
        assertFalse(helper.hasPendingRequest())
        assertEquals(1, cancelledCallbacks.size)
        assertFalse(cancelledCallbacks.single().canShowNotification)

        gateway.granted = true
        helper.onRequestPermissionsResultWithHost(
            host = host,
            requestCode = HydrationNotificationPermissionHelper.REQUEST_CODE_POST_NOTIFICATIONS,
            permissions = emptyArray(),
            grantResults = intArrayOf(0),
        )
        assertEquals(1, cancelledCallbacks.size)

        // 3. RuntimeException when launching OS permission dialog cleans up pending state and completes once.
        gateway.granted = false
        val failingHost = FakePermissionHost(throwOnRequest = true)
        val errorLaunchCallbacks = mutableListOf<HydrationNotificationPermissionSnapshot>()
        helper.requestPermissionWithHost(failingHost) { errorLaunchCallbacks.add(it) }
        assertFalse(helper.hasPendingRequest())
        assertEquals(1, errorLaunchCallbacks.size)
    }

    @Test
    fun channelHandler_completesPendingPermissionReplyOnceOnDetachAndReleasesReferences() {
        val gateway = FakePermissionGateway(
            apiLevel = Build.VERSION_CODES.TIRAMISU,
            osNotificationsEnabled = true,
            channelStateOverride = HydrationChannelState.ENABLED,
            granted = false,
            requestedBefore = false,
        )
        val helper = HydrationNotificationPermissionHelper(gateway)
        val host = FakePermissionHost(showRationale = false)
        val store = HydrationReminderStore(InMemoryStorage())
        val scheduler = HydrationReminderScheduler(
            packageName = "com.example.fittrack",
            store = store,
            alarmBackend = DummyAlarmBackend(),
        )
        val notificationManager = HydrationNotificationManager(FakeNotificationBackend())
        val deferredMainQueue = mutableListOf<Runnable>()

        val handler = HydrationReminderChannelHandler(
            activity = null,
            store = store,
            notificationManager = notificationManager,
            permissionHelper = helper,
            scheduler = scheduler,
            mainThreadDispatcher = { runnable -> deferredMainQueue.add(runnable) },
            internalPermissionHost = host,
        )
        handler.attach(fakeBinaryMessenger())
        assertTrue(handler.hasRetainedActivityReference())

        // Case 1: Request pending when engine detaches -> MethodChannel.Result completes synchronously once.
        val detachResult = RecordingMethodResult()
        handler.onMethodCall(
            MethodCall(HydrationReminderChannelHandler.METHOD_REQUEST_PERMISSION, null),
            detachResult,
        )
        assertTrue(helper.hasPendingRequest())
        assertTrue(handler.hasPendingPermissionReply())
        assertTrue(detachResult.successes.isEmpty())

        handler.detach()
        assertEquals(1, detachResult.successes.size)
        assertTrue(detachResult.errors.isEmpty())
        assertFalse(helper.hasPendingRequest())
        assertFalse(handler.hasPendingPermissionReply())
        assertFalse(handler.hasRetainedActivityReference())

        // Any deferred main-thread callback or late permission result cannot re-complete or throw.
        gateway.granted = true
        handler.onRequestPermissionsResult(
            HydrationNotificationPermissionHelper.REQUEST_CODE_POST_NOTIFICATIONS,
            emptyArray(),
            intArrayOf(0),
        )
        deferredMainQueue.forEach { it.run() }
        deferredMainQueue.clear()
        assertEquals(1, detachResult.successes.size)

        // Case 2: Request granted normally -> completes strictly once; subsequent detach does not double-complete.
        gateway.granted = false
        val normalHandler = HydrationReminderChannelHandler(
            activity = null,
            store = store,
            notificationManager = notificationManager,
            permissionHelper = helper,
            scheduler = scheduler,
            mainThreadDispatcher = { runnable -> deferredMainQueue.add(runnable) },
            internalPermissionHost = FakePermissionHost(),
        )
        normalHandler.attach(fakeBinaryMessenger())
        val grantedResult = RecordingMethodResult()
        normalHandler.onMethodCall(
            MethodCall(HydrationReminderChannelHandler.METHOD_REQUEST_PERMISSION, null),
            grantedResult,
        )

        gateway.granted = true
        normalHandler.onRequestPermissionsResult(
            HydrationNotificationPermissionHelper.REQUEST_CODE_POST_NOTIFICATIONS,
            emptyArray(),
            intArrayOf(0),
        )
        // Request granted normally -> deferred callback completes strictly once; subsequent detach does not double-complete.
        val completionCountBeforeDrain = AtomicInteger(0)
        deferredMainQueue.forEach {
            it.run()
            completionCountBeforeDrain.incrementAndGet()
        }
        deferredMainQueue.clear()
        assertEquals(1, completionCountBeforeDrain.get())
        assertEquals(1, grantedResult.successes.size)
        @Suppress("UNCHECKED_CAST")
        val payload = grantedResult.successes.single() as Map<String, Any?>
        assertEquals(HydrationNotificationPermissionHelper.STATUS_GRANTED, payload["status"])
        assertEquals("enabled", payload["channelState"])
        assertEquals(true, payload["canShowNotification"])

        normalHandler.detach()
        assertEquals(1, grantedResult.successes.size)
        assertFalse(normalHandler.hasRetainedActivityReference())

        // Case 3: OS delivers onRequestPermissionsResult, callback queues onto main thread, and detach()
        // runs BEFORE the queue drains -> detach completes synchronously once, later drain is an idempotent no-op.
        gateway.granted = false
        val raceHandler = HydrationReminderChannelHandler(
            activity = null,
            store = store,
            notificationManager = notificationManager,
            permissionHelper = helper,
            scheduler = scheduler,
            mainThreadDispatcher = { runnable -> deferredMainQueue.add(runnable) },
            internalPermissionHost = FakePermissionHost(),
        )
        raceHandler.attach(fakeBinaryMessenger())
        val raceResult = RecordingMethodResult()
        raceHandler.onMethodCall(
            MethodCall(HydrationReminderChannelHandler.METHOD_REQUEST_PERMISSION, null),
            raceResult,
        )
        gateway.granted = true
        raceHandler.onRequestPermissionsResult(
            HydrationNotificationPermissionHelper.REQUEST_CODE_POST_NOTIFICATIONS,
            emptyArray(),
            intArrayOf(0),
        )
        assertEquals(1, deferredMainQueue.size)
        assertTrue(raceResult.successes.isEmpty())

        raceHandler.detach()
        assertEquals(1, raceResult.successes.size)
        assertFalse(raceHandler.hasPendingPermissionReply())
        assertFalse(raceHandler.hasRetainedActivityReference())

        deferredMainQueue.forEach { it.run() }
        deferredMainQueue.clear()
        assertEquals(1, raceResult.successes.size)
    }

    @Test
    fun hydrationGroupKey_isDedicatedAndDistinctFromStepsAndPreservesBehavior() {
        val behavior = HydrationNotificationManager.buildBehaviorSpec(
            sdkInt = Build.VERSION_CODES.UPSIDE_DOWN_CAKE,
            customViewsAvailable = true,
        )
        assertEquals("fittrack_hydration", HydrationNotificationManager.NOTIFICATION_GROUP_KEY)
        assertEquals("fittrack_hydration", behavior.groupKey)
        assertNotEquals(StepNotificationManager.NOTIFICATION_GROUP_KEY, behavior.groupKey)
        assertEquals(42001, behavior.notificationId)
        assertEquals("fittrack_hydration_reminders", behavior.channelId)
        assertFalse(behavior.ongoing)
        assertTrue(behavior.autoCancel)
        assertFalse(behavior.onlyAlertOnce)
        assertEquals(Notification.CATEGORY_REMINDER, behavior.category)
        assertEquals(Notification.VISIBILITY_PRIVATE, behavior.visibility)
        assertEquals(Notification.VISIBILITY_PUBLIC, behavior.publicVisibility)
    }

    @Test
    fun showReminder_returnsPostedAtEpochMsOnlyOnSuccessAndPrefersBackendTimestamp() {
        val backend = FakeNotificationBackend()
        val managerClockMs = 1_700_000_000_000L
        val notifyBoundaryMs = 1_700_000_004_500L
        val manager = HydrationNotificationManager(backend, clockMs = { managerClockMs })
        val owner = "11111111-2222-3333-4444-555555555555"
        val presentation = HydrationNotificationPresentationSpec.fromSnapshot(
            todayDateKey = "2026-03-10",
            snapshot = HydrationDailySnapshot(dateKey = "2026-03-10", consumedMl = 1250, targetMl = 2500),
            scheduledEpochMs = 1_700_000_000_000L,
        )

        // Suppressed (permission denied) -> postedAtEpochMs must stay null.
        backend.runtimeGranted = false
        backend.nextPostedAtEpochMs = notifyBoundaryMs
        val suppressed = manager.showReminder(owner, 1L, presentation)
        assertFalse(suppressed.posted)
        assertTrue(suppressed.permissionDenied)
        assertNull(suppressed.postedAtEpochMs)

        // Failed post -> postedAtEpochMs must stay null.
        backend.runtimeGranted = true
        backend.nextPostSucceeds = false
        val failed = manager.showReminder(owner, 1L, presentation)
        assertFalse(failed.posted)
        assertNull(failed.postedAtEpochMs)

        // Successful post -> returns exact backend notify-boundary timestamp.
        backend.nextPostSucceeds = true
        backend.nextPostedAtEpochMs = notifyBoundaryMs
        val posted = manager.showReminder(owner, 1L, presentation)
        assertTrue(posted.posted)
        assertEquals(notifyBoundaryMs, posted.postedAtEpochMs)
        assertEquals(
            listOf(
                HydrationSnoozeDuration.MINUTES_15,
                HydrationSnoozeDuration.MINUTES_30,
                HydrationSnoozeDuration.MINUTES_60,
            ),
            backend.lastPresentation?.snoozeOptions,
        )
    }

    @Test
    fun executeHydrationPostAttempt_capturesTimestampAtNotifyBoundaryAndFreshTimestampOnFallback() {
        val zone = TimeZone.getTimeZone("UTC")
        val scheduledMs = 1_773_152_160_000L // 2026-03-10 14:16 UTC
        val customAttemptMs = scheduledMs + 60_000L // 14:17 UTC
        val fallbackAttemptMs = scheduledMs + 120_000L // 14:18 UTC
        val baseSpec = HydrationNotificationPresentationSpec.fromSnapshot(
            todayDateKey = "2026-03-10",
            snapshot = HydrationDailySnapshot(dateKey = "2026-03-10", consumedMl = 1000, targetMl = 2000),
            scheduledEpochMs = scheduledMs,
            timeZone = zone,
            locale = Locale.US,
            is24HourFormat = false,
        )

        // 1. Custom RemoteViews succeeds -> uses customAttemptMs.
        var clockTicks = 0
        val customTimes = listOf(customAttemptMs, fallbackAttemptMs)
        var capturedCustomSpec: HydrationNotificationPresentationSpec? = null
        val customOutcome = executeHydrationPostAttempt(
            supportsDecoratedCustomView = true,
            presentation = baseSpec,
            clockMs = { customTimes[clockTicks++] },
            timeZoneProvider = { zone },
            localeProvider = { Locale.US },
            is24HourFormatProvider = { false },
            attemptCustomPost = { capturedCustomSpec = it },
            attemptFallbackPost = { throw AssertionError("Fallback should not run on custom success") },
        )
        assertTrue(customOutcome.posted)
        assertEquals(HydrationBackendPostMode.DECORATED_CUSTOM_VIEW, customOutcome.mode)
        assertEquals(customAttemptMs, customOutcome.postedAtEpochMs)
        assertEquals(scheduledMs, capturedCustomSpec?.scheduledEpochMs)
        assertEquals(customAttemptMs, capturedCustomSpec?.deliveredEpochMs)
        assertEquals("1,000 / 2,000 ml · 1,000 ml left", capturedCustomSpec?.bigText)
        assertEquals(
            customAttemptMs,
            HydrationNotificationManager.resolveDeliveryWhenEpochMs(capturedCustomSpec!!),
        )

        // 2. Custom RemoteViews fails with RuntimeException -> fallback captures a fresh timestamp.
        clockTicks = 0
        var capturedFallbackSpec: HydrationNotificationPresentationSpec? = null
        val fallbackOutcome = executeHydrationPostAttempt(
            supportsDecoratedCustomView = true,
            presentation = baseSpec,
            clockMs = { customTimes[clockTicks++] },
            timeZoneProvider = { zone },
            localeProvider = { Locale.US },
            is24HourFormatProvider = { false },
            attemptCustomPost = { throw RuntimeException("Simulated RemoteViews failure") },
            attemptFallbackPost = { capturedFallbackSpec = it },
        )
        assertTrue(fallbackOutcome.posted)
        assertEquals(HydrationBackendPostMode.BIG_TEXT_FALLBACK, fallbackOutcome.mode)
        assertEquals(fallbackAttemptMs, fallbackOutcome.postedAtEpochMs)
        assertEquals(scheduledMs, capturedFallbackSpec?.scheduledEpochMs)
        assertEquals(fallbackAttemptMs, capturedFallbackSpec?.deliveredEpochMs)
        assertEquals("1,000 / 2,000 ml · 1,000 ml left", capturedFallbackSpec?.bigText)
        assertFalse(capturedFallbackSpec?.bigText?.contains("Scheduled") == true)
        assertFalse(capturedFallbackSpec?.bigText?.contains("Delivered") == true)
        assertEquals(
            fallbackAttemptMs,
            HydrationNotificationManager.resolveDeliveryWhenEpochMs(capturedFallbackSpec!!),
        )

        // 3. Both attempts fail -> postedAtEpochMs must stay null.
        val failedOutcome = executeHydrationPostAttempt(
            supportsDecoratedCustomView = true,
            presentation = baseSpec,
            clockMs = { fallbackAttemptMs },
            timeZoneProvider = { zone },
            localeProvider = { Locale.US },
            is24HourFormatProvider = { false },
            attemptCustomPost = { throw RuntimeException("Custom failed") },
            attemptFallbackPost = { throw RuntimeException("Fallback failed") },
        )
        assertFalse(failedOutcome.posted)
        assertEquals(HydrationBackendPostMode.FAILED, failedOutcome.mode)
        assertNull(failedOutcome.postedAtEpochMs)
        assertEquals(HydrationDiagnosticErrorCategory.RUNTIME_EXCEPTION, failedOutcome.errorCategory)

        // 4. SecurityException on custom post fails closed without running fallback or recording a timestamp.
        var fallbackInvokedOnSecurity = false
        val securityOutcome = executeHydrationPostAttempt(
            supportsDecoratedCustomView = true,
            presentation = baseSpec,
            clockMs = { fallbackAttemptMs },
            timeZoneProvider = { zone },
            localeProvider = { Locale.US },
            is24HourFormatProvider = { false },
            attemptCustomPost = { throw SecurityException("Permission revoked") },
            attemptFallbackPost = { fallbackInvokedOnSecurity = true },
        )
        assertFalse(securityOutcome.posted)
        assertTrue(securityOutcome.permissionDenied)
        assertFalse(fallbackInvokedOnSecurity)
        assertEquals(HydrationBackendPostMode.FAILED, securityOutcome.mode)
        assertNull(securityOutcome.postedAtEpochMs)
        assertEquals(HydrationDiagnosticErrorCategory.SECURITY_EXCEPTION, securityOutcome.errorCategory)
    }

    @Test
    fun resolveDeliveryWhenEpochMs_usesActualDeliveryTimestampAndNeverScheduledTimestamp() {
        val scheduledMs = 1_773_152_160_000L
        val deliveredMs = scheduledMs + 120_000L

        val scheduledOnly = HydrationNotificationPresentationSpec.fromSnapshot(
            todayDateKey = "2026-03-10",
            snapshot = null,
            scheduledEpochMs = scheduledMs,
            deliveredEpochMs = null,
        )
        assertNull(HydrationNotificationManager.resolveDeliveryWhenEpochMs(scheduledOnly))

        val deliveredSpec = scheduledOnly.withDeliveryTimestamp(deliveredAtEpochMs = deliveredMs)
        assertEquals(scheduledMs, deliveredSpec.scheduledEpochMs)
        assertEquals(deliveredMs, HydrationNotificationManager.resolveDeliveryWhenEpochMs(deliveredSpec))

        val invalidDelivered = deliveredSpec.copy(deliveredEpochMs = 0L)
        assertNull(HydrationNotificationManager.resolveDeliveryWhenEpochMs(invalidDelivered))
    }
}
