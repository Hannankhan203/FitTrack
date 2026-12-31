package com.example.fittrack.hydration

import android.app.Activity
import android.os.Build
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.lang.reflect.Proxy
import java.util.Calendar
import java.util.GregorianCalendar
import java.util.Locale
import java.util.TimeZone

class HydrationReminderChannelHandlerTest {

    private class InMemoryStorage : HydrationPreferenceStorage {
        private val map = linkedMapOf<String, Any>()

        fun putRaw(key: String, value: Any) {
            map[key] = value
        }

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

    private class FakeAlarmBackend : HydrationAlarmBackend {
        var activeAlarm: HydrationAlarmIntentSpec? = null
        var cancelCount = 0
        var customScheduleResult: HydrationAlarmScheduleResult? = null
        var forceMissingPendingAlarm = false

        override fun scheduleSingleAlarm(spec: HydrationAlarmIntentSpec): Boolean =
            scheduleSingleAlarmDetailed(spec).scheduled

        override fun scheduleSingleAlarmDetailed(spec: HydrationAlarmIntentSpec): HydrationAlarmScheduleResult {
            customScheduleResult?.let { return it }
            activeAlarm = spec
            forceMissingPendingAlarm = false
            return HydrationAlarmScheduleResult(scheduled = true)
        }

        override fun hasPendingAlarm(packageName: String): Boolean =
            !forceMissingPendingAlarm && activeAlarm != null

        override fun cancelPendingAlarm(packageName: String): Boolean {
            cancelCount++
            activeAlarm = null
            return true
        }
    }

    private class FakeNotificationBackend : HydrationNotificationBackend {
        var ensureChannelCount = 0
        var cancelCount = 0
        var channelState = HydrationChannelState.ENABLED

        override fun ensureChannel() {
            ensureChannelCount++
        }

        override fun areNotificationsEnabled(): Boolean = true
        override fun isChannelEnabled(): Boolean = channelState == HydrationChannelState.ENABLED
        override fun checkChannelState(): HydrationChannelState = channelState
        override fun isPermissionAllowed(): Boolean = true
        override fun postHydrationNotification(
            notificationId: Int,
            ownerUserId: String,
            scheduleRevision: Long,
            presentation: HydrationNotificationPresentationSpec,
        ): HydrationBackendPostOutcome = HydrationBackendPostOutcome(
            posted = true,
            mode = HydrationBackendPostMode.DECORATED_CUSTOM_VIEW,
        )

        override fun cancelHydrationNotification(notificationId: Int): Boolean {
            cancelCount++
            return true
        }
    }

    private class FakePermissionGateway(
        var apiLevel: Int = Build.VERSION_CODES.TIRAMISU,
        var notificationManagerAvailable: Boolean = true,
        var osNotificationsEnabled: Boolean = true,
        var channelStateOverride: HydrationChannelState = HydrationChannelState.ENABLED,
        var throwOnChannelCheck: Boolean = false,
        var granted: Boolean = true,
        var requestedBefore: Boolean = true,
        var showRationale: Boolean = false,
        var openSettingsResult: Boolean = true,
    ) : HydrationPermissionPlatformGateway {
        var openSettingsCallCount = 0

        override fun sdkInt(): Int = apiLevel
        override fun hasNotificationManager(): Boolean = notificationManagerAvailable
        override fun areNotificationsEnabled(): Boolean = osNotificationsEnabled
        override fun isChannelEnabled(channelId: String): Boolean =
            checkChannelState(channelId) == HydrationChannelState.ENABLED

        override fun checkChannelState(channelId: String): HydrationChannelState {
            if (!notificationManagerAvailable) return HydrationChannelState.ERROR
            if (throwOnChannelCheck) throw RuntimeException("Simulated binder failure")
            return channelStateOverride
        }

        override fun isPostNotificationsGranted(): Boolean = granted
        override fun hasRequestedPermissionBefore(): Boolean = requestedBefore
        override fun markPermissionRequested() {
            requestedBefore = true
        }

        override fun shouldShowRequestPermissionRationale(activity: Activity): Boolean = showRationale
        override fun requestPostNotifications(activity: Activity, requestCode: Int) = Unit
        override fun openAppNotificationSettings(activity: Activity?): Boolean {
            openSettingsCallCount++
            return openSettingsResult
        }
    }

    private class FakePermissionHost(
        var showRationale: Boolean = false,
    ) : HydrationPermissionHost {
        var requestCount = 0
        override fun shouldShowRequestPermissionRationale(): Boolean = showRationale
        override fun requestPostNotifications(requestCode: Int) {
            requestCount++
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

        @Suppress("UNCHECKED_CAST")
        fun singleSuccessMap(): Map<String, Any?> = successes.single() as Map<String, Any?>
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

    private val ownerA = "11111111-2222-3333-4444-555555555555"
    private val ownerAMixed = " 11111111-2222-3333-4444-555555555555 ".uppercase(Locale.ROOT)
    private val ownerB = "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"
    private val nyZone = TimeZone.getTimeZone("America/New_York")

    private fun epochMs(year: Int, month: Int, day: Int, hour: Int, minute: Int): Long =
        GregorianCalendar(nyZone, Locale.ROOT).apply {
            clear()
            set(year, month - 1, day, hour, minute, 0)
            set(Calendar.MILLISECOND, 0)
        }.timeInMillis

    private data class HandlerFixture(
        val storage: InMemoryStorage,
        val store: HydrationReminderStore,
        val alarmBackend: FakeAlarmBackend,
        val notificationBackend: FakeNotificationBackend,
        val permissionGateway: FakePermissionGateway,
        val permissionHelper: HydrationNotificationPermissionHelper,
        val permissionHost: FakePermissionHost,
        val scheduler: HydrationReminderScheduler,
        val handler: HydrationReminderChannelHandler,
        val deferredMainQueue: MutableList<Runnable>,
        val setNow: (Long) -> Unit,
    )

    private fun createFixture(initialNowMs: Long): HandlerFixture {
        var nowMs = initialNowMs
        val storage = InMemoryStorage()
        val store = HydrationReminderStore(storage, clockMs = { nowMs })
        val alarmBackend = FakeAlarmBackend()
        val notificationBackend = FakeNotificationBackend()
        val permissionGateway = FakePermissionGateway()
        val permissionHelper = HydrationNotificationPermissionHelper(permissionGateway)
        val permissionHost = FakePermissionHost()
        val scheduler = HydrationReminderScheduler(
            packageName = "com.example.fittrack",
            store = store,
            alarmBackend = alarmBackend,
            clockMs = { nowMs },
            timeZoneProvider = { nyZone },
            sdkInt = Build.VERSION_CODES.TIRAMISU,
        )
        val notificationManager = HydrationNotificationManager(notificationBackend)
        val deferredMainQueue = mutableListOf<Runnable>()
        val handler = HydrationReminderChannelHandler(
            activity = null,
            store = store,
            notificationManager = notificationManager,
            permissionHelper = permissionHelper,
            scheduler = scheduler,
            clockMs = { nowMs },
            timeZoneProvider = { nyZone },
            mainThreadDispatcher = { runnable -> deferredMainQueue.add(runnable) },
            internalPermissionHost = permissionHost,
        ).apply {
            attach(fakeBinaryMessenger())
        }
        return HandlerFixture(
            storage = storage,
            store = store,
            alarmBackend = alarmBackend,
            notificationBackend = notificationBackend,
            permissionGateway = permissionGateway,
            permissionHelper = permissionHelper,
            permissionHost = permissionHost,
            scheduler = scheduler,
            handler = handler,
            deferredMainQueue = deferredMainQueue,
            setNow = { nowMs = it },
        )
    }

    @Test
    fun getSchedulingState_serializesCompleteContractIncludingFiveNewFieldsAndPreservesNullableDefaults() {
        val tSave = epochMs(2026, 3, 10, 9, 15)
        val tDelivery = epochMs(2026, 3, 10, 10, 0)
        val tScheduleFail = epochMs(2026, 3, 10, 10, 1)
        val fx = createFixture(tSave)

        // 1. Signed-out state: nullable fields remain null and history is empty list (never fabricated).
        val signedOutRes = RecordingMethodResult()
        fx.handler.onMethodCall(
            MethodCall(HydrationReminderChannelHandler.METHOD_GET_SCHEDULING_STATE, null),
            signedOutRes,
        )
        val signedOutMap = signedOutRes.singleSuccessMap()
        assertEquals(true, signedOutMap["isSchemaSupported"])
        assertEquals(false, signedOutMap["hasActiveOwner"])
        assertNull(signedOutMap["activeOwnerUserId"])
        assertNull(signedOutMap["lastDeliveryAttemptEpochMs"])
        assertNull(signedOutMap["lastScheduleOutcome"])
        assertNull(signedOutMap["lastScheduleErrorCategory"])
        assertNull(signedOutMap["lastScheduleUpdatedEpochMs"])
        assertEquals(emptyList<Map<String, Any?>>(), signedOutMap["deliveryEventHistory"])
        assertEquals(false, signedOutMap["hasPendingAlarm"])
        assertEquals("cancelled", signedOutMap["scheduleStatus"])
        assertEquals("suppressed", signedOutMap["planStatus"])
        assertEquals("no_active_owner", signedOutMap["planReason"])

        // 2. Save & activate settings for Owner A -> schedule metadata serialized, delivery metadata still null.
        val saveRes = RecordingMethodResult()
        fx.handler.onMethodCall(
            MethodCall(
                HydrationReminderChannelHandler.METHOD_SAVE_AND_ACTIVATE_SETTINGS,
                mapOf(
                    "ownerUserId" to ownerAMixed,
                    "enabled" to true,
                    "startMinuteOfDay" to 480,
                    "endMinuteOfDay" to 1260,
                    "intervalMinutes" to 60,
                    "pauseWhenDailyGoalReached" to true,
                    "dateKey" to "2026-03-10",
                    "consumedMl" to 1200,
                    "targetMl" to 2500,
                ),
            ),
            saveRes,
        )
        val savedMap = saveRes.singleSuccessMap()
        assertEquals(ownerA, savedMap["activeOwnerUserId"])
        assertEquals(true, savedMap["hasPendingAlarm"])
        assertEquals("scheduled", savedMap["scheduleStatus"])
        assertEquals("alarm_scheduled", savedMap["lastScheduleOutcome"])
        assertNull(savedMap["lastScheduleErrorCategory"])
        assertEquals(tSave, savedMap["lastScheduleUpdatedEpochMs"])
        assertNull(savedMap["lastDeliveryAttemptEpochMs"])
        assertNull(savedMap["lastDeliveryOutcome"])
        assertNull(savedMap["lastErrorCategory"])
        @Suppress("UNCHECKED_CAST")
        val initialHistory = savedMap["deliveryEventHistory"] as List<Map<String, Any?>>
        assertEquals(1, initialHistory.size)
        assertEquals(tSave, initialHistory.single()["eventEpochMs"])
        assertEquals(tDelivery, initialHistory.single()["plannedSlotEpochMs"])
        assertEquals("alarm_scheduled", initialHistory.single()["outcome"])
        assertNull(initialHistory.single()["errorCategory"])

        // 3. Record delivery attempt + separated subsequent schedule failure -> verify all 5 new fields serialize cleanly.
        fx.setNow(tDelivery)
        fx.store.recordAlarmDeliveryResult(
            ownerUserId = ownerA,
            recordAlarmReceived = true,
            alarmReceivedEpochMs = tDelivery + 150L,
            alarmPlannedEpochMs = tDelivery,
            lastDeliveryAttemptEpochMs = tDelivery + 200L,
            lastFiredSlotEpochMs = tDelivery,
            clearLastAttemptedSlot = true,
            deliveryOutcome = HydrationDeliveryOutcome.NOTIFICATION_POSTED,
            lastNotificationPostedEpochMs = tDelivery + 300L,
            clearErrorCategory = true,
            eventsToAppend = listOf(
                HydrationDeliveryEvent(
                    eventEpochMs = tDelivery + 300L,
                    plannedSlotEpochMs = tDelivery,
                    outcome = HydrationDeliveryOutcome.NOTIFICATION_POSTED,
                ),
            ),
        )
        fx.setNow(tScheduleFail)
        fx.alarmBackend.customScheduleResult = HydrationAlarmScheduleResult(
            scheduled = false,
            errorCategory = HydrationDiagnosticErrorCategory.SECURITY_EXCEPTION,
        )
        fx.scheduler.syncSchedule(nowEpochMs = tScheduleFail, timeZone = nyZone, forceReschedule = true)

        val diagRes = RecordingMethodResult()
        fx.handler.onMethodCall(
            MethodCall(HydrationReminderChannelHandler.METHOD_GET_SCHEDULING_STATE, null),
            diagRes,
        )
        val diagMap = diagRes.singleSuccessMap()
        assertEquals(tDelivery + 200L, diagMap["lastDeliveryAttemptEpochMs"])
        assertEquals("notification_posted", diagMap["lastDeliveryOutcome"])
        assertNull(diagMap["lastErrorCategory"])
        assertEquals(tDelivery + 150L, diagMap["lastAlarmReceivedEpochMs"])
        assertEquals(tDelivery, diagMap["lastAlarmPlannedEpochMs"])
        assertEquals(tDelivery + 300L, diagMap["lastNotificationPostedEpochMs"])
        assertEquals("next_alarm_schedule_failed", diagMap["lastScheduleOutcome"])
        assertEquals("security_exception", diagMap["lastScheduleErrorCategory"])
        assertEquals(tScheduleFail, diagMap["lastScheduleUpdatedEpochMs"])

        @Suppress("UNCHECKED_CAST")
        val history = diagMap["deliveryEventHistory"] as List<Map<String, Any?>>
        assertEquals(3, history.size)
        assertEquals(
            listOf("alarm_scheduled", "notification_posted", "next_alarm_schedule_failed"),
            history.map { it["outcome"] },
        )
        assertEquals("security_exception", history.last()["errorCategory"])
    }

    @Test
    fun getSchedulingState_boundsChronologicalHistoryTo20AndOmitsPersonalOrRawExceptionData() {
        val fx = createFixture(epochMs(2026, 3, 10, 12, 0))
        fx.store.activateOwner(ownerA)
        fx.store.saveOwnerSettingsAndSnapshot(
            ownerUserId = ownerA,
            enabled = true,
            startMinuteOfDay = 480,
            endMinuteOfDay = 1260,
            intervalMinutes = 60,
            pauseWhenDailyGoalReached = true,
            updateSnapshot = true,
            dateKey = "2026-03-10",
            consumedMl = 1850,
            targetMl = 2750,
        )

        // Persist 25 out-of-order events including raw/unsanitized error text and missing slots.
        for (i in 1..25) {
            val ts = (26 - i) * 60_000L
            fx.store.recordAlarmDeliveryResult(
                ownerUserId = ownerA,
                deliveryOutcome = if (i == 1) {
                    HydrationDeliveryOutcome.NOTIFICATION_POST_FAILED
                } else {
                    HydrationDeliveryOutcome.NOTIFICATION_POSTED
                },
                errorCategory = if (i == 1) {
                    HydrationDiagnosticErrorCategory.RUNTIME_EXCEPTION
                } else {
                    "RawException: user@example.com owner=$ownerA intake=1850/2750"
                },
                eventsToAppend = listOf(
                    HydrationDeliveryEvent(
                        eventEpochMs = ts,
                        plannedSlotEpochMs = if (i % 2 == 0) ts - 500L else null,
                        outcome = if (i == 1) {
                            HydrationDeliveryOutcome.NOTIFICATION_POST_FAILED
                        } else {
                            HydrationDeliveryOutcome.NOTIFICATION_POSTED
                        },
                        errorCategory = if (i == 1) {
                            HydrationDiagnosticErrorCategory.RUNTIME_EXCEPTION
                        } else {
                            "RawException: user@example.com owner=$ownerA intake=1850/2750"
                        },
                    ),
                ),
            )
        }

        val res = RecordingMethodResult()
        fx.handler.onMethodCall(
            MethodCall(HydrationReminderChannelHandler.METHOD_GET_SCHEDULING_STATE, null),
            res,
        )
        val map = res.singleSuccessMap()

        @Suppress("UNCHECKED_CAST")
        val history = map["deliveryEventHistory"] as List<Map<String, Any?>>
        assertEquals(HydrationReminderStore.MAX_DELIVERY_EVENT_HISTORY, history.size)
        assertEquals(6 * 60_000L, history.first()["eventEpochMs"])
        assertEquals(25 * 60_000L, history.last()["eventEpochMs"])

        for (index in 1 until history.size) {
            val prev = history[index - 1]["eventEpochMs"] as Long
            val curr = history[index]["eventEpochMs"] as Long
            assertTrue(prev <= curr)
        }

        val expectedKeys = setOf("eventEpochMs", "plannedSlotEpochMs", "outcome", "errorCategory")
        for (entry in history) {
            assertEquals(expectedKeys, entry.keys)
        }
        assertEquals("runtime_exception", history.last()["errorCategory"])
        assertNull(history.first()["errorCategory"])
        assertTrue(history.any { it["plannedSlotEpochMs"] == null })

        val serializedHistory = history.toString()
        assertFalse(serializedHistory.contains(ownerA))
        assertFalse(serializedHistory.contains("user@example.com"))
        assertFalse(serializedHistory.contains("1850"))
        assertFalse(serializedHistory.contains("2750"))
        assertFalse(serializedHistory.contains("RawException"))
    }

    @Test
    fun permissionMethods_serializeAllChannelStatesManagerAvailabilityAndSettingsAction() {
        val fx = createFixture(epochMs(2026, 3, 10, 10, 0))

        // 1. ENABLED
        val enabledRes = RecordingMethodResult()
        fx.handler.onMethodCall(MethodCall(HydrationReminderChannelHandler.METHOD_CHECK_PERMISSION, null), enabledRes)
        val enabledMap = enabledRes.singleSuccessMap()
        assertEquals("granted", enabledMap["status"])
        assertEquals(true, enabledMap["channelEnabled"])
        assertEquals("enabled", enabledMap["channelState"])
        assertEquals(true, enabledMap["notificationManagerAvailable"])
        assertNull(enabledMap["errorCategory"])

        // 2. MISSING
        fx.permissionGateway.channelStateOverride = HydrationChannelState.MISSING
        val missingRes = RecordingMethodResult()
        fx.handler.onMethodCall(MethodCall(HydrationReminderChannelHandler.METHOD_CHECK_PERMISSION, null), missingRes)
        val missingMap = missingRes.singleSuccessMap()
        assertEquals("denied", missingMap["status"])
        assertEquals(false, missingMap["channelEnabled"])
        assertEquals("missing", missingMap["channelState"])
        assertEquals("channel_missing", missingMap["errorCategory"])

        // 3. DISABLED
        fx.permissionGateway.channelStateOverride = HydrationChannelState.DISABLED
        val disabledRes = RecordingMethodResult()
        fx.handler.onMethodCall(MethodCall(HydrationReminderChannelHandler.METHOD_CHECK_PERMISSION, null), disabledRes)
        val disabledMap = disabledRes.singleSuccessMap()
        assertEquals("disabled", disabledMap["channelState"])
        assertEquals("channel_disabled", disabledMap["errorCategory"])

        // 4. ERROR via NotificationManager check exception
        fx.permissionGateway.throwOnChannelCheck = true
        val errorRes = RecordingMethodResult()
        fx.handler.onMethodCall(MethodCall(HydrationReminderChannelHandler.METHOD_CHECK_PERMISSION, null), errorRes)
        val errorMap = errorRes.singleSuccessMap()
        assertEquals("error", errorMap["channelState"])
        assertEquals(true, errorMap["notificationManagerAvailable"])
        assertEquals("channel_check_failed", errorMap["errorCategory"])

        // 5. ERROR via NotificationManager unavailable
        fx.permissionGateway.throwOnChannelCheck = false
        fx.permissionGateway.notificationManagerAvailable = false
        val unavailableRes = RecordingMethodResult()
        fx.handler.onMethodCall(MethodCall(HydrationReminderChannelHandler.METHOD_CHECK_PERMISSION, null), unavailableRes)
        val unavailableMap = unavailableRes.singleSuccessMap()
        assertEquals("error", unavailableMap["channelState"])
        assertEquals(false, unavailableMap["notificationManagerAvailable"])
        assertEquals("notification_manager_unavailable", unavailableMap["errorCategory"])

        // 6. openNotificationSettings forwards gateway result accurately.
        val openTrueRes = RecordingMethodResult()
        fx.handler.onMethodCall(MethodCall(HydrationReminderChannelHandler.METHOD_OPEN_NOTIFICATION_SETTINGS, null), openTrueRes)
        assertEquals(listOf<Any?>(true), openTrueRes.successes)

        fx.permissionGateway.openSettingsResult = false
        val openFalseRes = RecordingMethodResult()
        fx.handler.onMethodCall(MethodCall(HydrationReminderChannelHandler.METHOD_OPEN_NOTIFICATION_SETTINGS, null), openFalseRes)
        assertEquals(listOf<Any?>(false), openFalseRes.successes)
        assertEquals(2, fx.permissionGateway.openSettingsCallCount)

        // 7. requestPermission while detached completes immediately without hanging.
        fx.handler.detach()
        val detachedReqRes = RecordingMethodResult()
        fx.handler.onMethodCall(MethodCall(HydrationReminderChannelHandler.METHOD_REQUEST_PERMISSION, null), detachedReqRes)
        assertEquals(1, detachedReqRes.successes.size)
        assertEquals(0, fx.permissionHost.requestCount)
    }

    @Test
    fun methodCalls_rejectMalformedPayloadsMismatchesScheduleFailedDetailsAndUnsupportedSchema() {
        val tNow = epochMs(2026, 3, 10, 9, 15)
        val fx = createFixture(tNow)

        // 1. Unknown method -> notImplemented
        val unknownRes = RecordingMethodResult()
        fx.handler.onMethodCall(MethodCall("unknownMethod", null), unknownRes)
        assertEquals(1, unknownRes.notImplementedCount)

        // 2. Non-map save args -> invalid_arguments
        val nullSave = RecordingMethodResult()
        fx.handler.onMethodCall(MethodCall(HydrationReminderChannelHandler.METHOD_SAVE_AND_ACTIVATE_SETTINGS, "bad"), nullSave)
        assertEquals(HydrationReminderChannelHandler.ERROR_INVALID_ARGUMENTS, nullSave.errors.single().first)

        // 3. Invalid owner -> invalid_owner
        val badOwnerSave = RecordingMethodResult()
        fx.handler.onMethodCall(
            MethodCall(
                HydrationReminderChannelHandler.METHOD_SAVE_AND_ACTIVATE_SETTINGS,
                mapOf("ownerUserId" to "not-a-uuid"),
            ),
            badOwnerSave,
        )
        assertEquals(HydrationReminderChannelHandler.ERROR_INVALID_OWNER, badOwnerSave.errors.single().first)

        // 4. Missing required settings fields -> invalid_arguments
        val missingFields = RecordingMethodResult()
        fx.handler.onMethodCall(
            MethodCall(
                HydrationReminderChannelHandler.METHOD_SAVE_AND_ACTIVATE_SETTINGS,
                mapOf("ownerUserId" to ownerA, "enabled" to true),
            ),
            missingFields,
        )
        assertEquals(HydrationReminderChannelHandler.ERROR_INVALID_ARGUMENTS, missingFields.errors.single().first)

        // 5. Invalid interval -> invalid_settings with validationError detail
        val badInterval = RecordingMethodResult()
        fx.handler.onMethodCall(
            MethodCall(
                HydrationReminderChannelHandler.METHOD_SAVE_AND_ACTIVATE_SETTINGS,
                mapOf(
                    "ownerUserId" to ownerA,
                    "enabled" to true,
                    "startMinuteOfDay" to 480,
                    "endMinuteOfDay" to 1260,
                    "intervalMinutes" to 45,
                    "pauseWhenDailyGoalReached" to true,
                ),
            ),
            badInterval,
        )
        assertEquals(HydrationReminderChannelHandler.ERROR_INVALID_SETTINGS, badInterval.errors.single().first)
        @Suppress("UNCHECKED_CAST")
        val validationDetails = badInterval.errors.single().third as Map<String, Any?>
        assertEquals("unsupported_interval", validationDetails["validationError"])

        // 6. Snapshot consumedMl without dateKey, or targetMl=0 -> invalid_arguments
        val badSnapshot = RecordingMethodResult()
        fx.handler.onMethodCall(
            MethodCall(
                HydrationReminderChannelHandler.METHOD_SAVE_AND_ACTIVATE_SETTINGS,
                mapOf(
                    "ownerUserId" to ownerA,
                    "enabled" to true,
                    "startMinuteOfDay" to 480,
                    "endMinuteOfDay" to 1260,
                    "intervalMinutes" to 60,
                    "pauseWhenDailyGoalReached" to true,
                    "consumedMl" to 500,
                ),
            ),
            badSnapshot,
        )
        assertEquals(HydrationReminderChannelHandler.ERROR_INVALID_ARGUMENTS, badSnapshot.errors.single().first)

        // 7. saveAndActivateSettings scheduling failure attaches complete scheduling state including the 5 new fields.
        fx.alarmBackend.customScheduleResult = HydrationAlarmScheduleResult(
            scheduled = false,
            errorCategory = HydrationDiagnosticErrorCategory.ALARM_MANAGER_UNAVAILABLE,
        )
        val schedFail = RecordingMethodResult()
        fx.handler.onMethodCall(
            MethodCall(
                HydrationReminderChannelHandler.METHOD_SAVE_AND_ACTIVATE_SETTINGS,
                mapOf(
                    "ownerUserId" to ownerA,
                    "enabled" to true,
                    "startMinuteOfDay" to 480,
                    "endMinuteOfDay" to 1260,
                    "intervalMinutes" to 60,
                    "pauseWhenDailyGoalReached" to true,
                ),
            ),
            schedFail,
        )
        assertEquals(HydrationReminderChannelHandler.ERROR_SCHEDULING_FAILED, schedFail.errors.single().first)
        @Suppress("UNCHECKED_CAST")
        val failDetails = schedFail.errors.single().third as Map<String, Any?>
        assertEquals("schedule_failed", failDetails["scheduleStatus"])
        assertEquals("next_alarm_schedule_failed", failDetails["lastScheduleOutcome"])
        assertEquals("alarm_manager_unavailable", failDetails["lastScheduleErrorCategory"])
        assertEquals(tNow, failDetails["lastScheduleUpdatedEpochMs"])
        @Suppress("UNCHECKED_CAST")
        val failHistory = failDetails["deliveryEventHistory"] as List<Map<String, Any?>>
        assertEquals(1, failHistory.size)
        assertEquals("next_alarm_schedule_failed", failHistory.single()["outcome"])

        // 8. Owner mismatch on disableAndCancel and syncHydrationSnapshot -> owner_mismatch
        val disableMismatch = RecordingMethodResult()
        fx.handler.onMethodCall(
            MethodCall(HydrationReminderChannelHandler.METHOD_DISABLE_AND_CANCEL, mapOf("ownerUserId" to ownerB)),
            disableMismatch,
        )
        assertEquals(HydrationReminderChannelHandler.ERROR_OWNER_MISMATCH, disableMismatch.errors.single().first)

        val syncMismatch = RecordingMethodResult()
        fx.handler.onMethodCall(
            MethodCall(
                HydrationReminderChannelHandler.METHOD_SYNC_HYDRATION_SNAPSHOT,
                mapOf("ownerUserId" to ownerB, "dateKey" to "2026-03-10", "consumedMl" to 100, "targetMl" to 2000),
            ),
            syncMismatch,
        )
        assertEquals(HydrationReminderChannelHandler.ERROR_OWNER_MISMATCH, syncMismatch.errors.single().first)

        // 9. Bad snapshot types / targetMl=0 on syncHydrationSnapshot -> invalid_arguments
        val syncZeroGoal = RecordingMethodResult()
        fx.handler.onMethodCall(
            MethodCall(
                HydrationReminderChannelHandler.METHOD_SYNC_HYDRATION_SNAPSHOT,
                mapOf("ownerUserId" to ownerA, "dateKey" to "2026-03-10", "consumedMl" to 100, "targetMl" to 0),
            ),
            syncZeroGoal,
        )
        assertEquals(HydrationReminderChannelHandler.ERROR_INVALID_ARGUMENTS, syncZeroGoal.errors.single().first)

        // 10. Unsupported storage schema -> storage_error
        val badSchemaFx = createFixture(tNow)
        badSchemaFx.storage.putRaw(HydrationReminderStore.KEY_SCHEMA_VERSION, 999)
        val activateUnsupported = RecordingMethodResult()
        badSchemaFx.handler.onMethodCall(
            MethodCall(HydrationReminderChannelHandler.METHOD_ACTIVATE_OWNER, mapOf("ownerUserId" to ownerA)),
            activateUnsupported,
        )
        assertEquals(HydrationReminderChannelHandler.ERROR_STORAGE_ERROR, activateUnsupported.errors.single().first)
    }

    @Test
    fun ownerSwitchingDisableAndClearActiveOwner_isolateDiagnosticsAndHistoryAndCancelPendingAlarms() {
        val t1 = epochMs(2026, 3, 10, 9, 15)
        val t2 = epochMs(2026, 3, 10, 10, 5)
        val fx = createFixture(t1)

        // Owner A saves enabled settings & records delivery history.
        val saveARes = RecordingMethodResult()
        fx.handler.onMethodCall(
            MethodCall(
                HydrationReminderChannelHandler.METHOD_SAVE_AND_ACTIVATE_SETTINGS,
                mapOf(
                    "ownerUserId" to ownerA,
                    "enabled" to true,
                    "startMinuteOfDay" to 480,
                    "endMinuteOfDay" to 1260,
                    "intervalMinutes" to 60,
                    "pauseWhenDailyGoalReached" to true,
                    "dateKey" to "2026-03-10",
                    "consumedMl" to 900,
                    "targetMl" to 2400,
                ),
            ),
            saveARes,
        )
        assertEquals(1, saveARes.successes.size)
        fx.store.recordAlarmDeliveryResult(
            ownerUserId = ownerA,
            recordAlarmReceived = true,
            alarmReceivedEpochMs = t1 + 1_000L,
            alarmPlannedEpochMs = epochMs(2026, 3, 10, 10, 0),
            lastDeliveryAttemptEpochMs = t1 + 1_100L,
            lastFiredSlotEpochMs = epochMs(2026, 3, 10, 10, 0),
            deliveryOutcome = HydrationDeliveryOutcome.NOTIFICATION_POSTED,
            lastNotificationPostedEpochMs = t1 + 1_200L,
            eventsToAppend = listOf(
                HydrationDeliveryEvent(
                    eventEpochMs = t1 + 1_200L,
                    plannedSlotEpochMs = epochMs(2026, 3, 10, 10, 0),
                    outcome = HydrationDeliveryOutcome.NOTIFICATION_POSTED,
                ),
            ),
        )

        // Switching to Owner B cancels Owner A alarm/notification and clears Owner A diagnostics & history.
        fx.setNow(t2)
        val switchBRes = RecordingMethodResult()
        fx.handler.onMethodCall(
            MethodCall(HydrationReminderChannelHandler.METHOD_ACTIVATE_OWNER, mapOf("ownerUserId" to ownerB)),
            switchBRes,
        )
        val switchBMap = switchBRes.singleSuccessMap()
        assertEquals(ownerB, switchBMap["activeOwnerUserId"])
        assertEquals(false, switchBMap["hasPendingAlarm"])
        assertEquals("cancelled", switchBMap["scheduleStatus"])
        assertNull(switchBMap["hydrationSnapshot"])
        assertNull(switchBMap["lastDeliveryOutcome"])
        assertNull(switchBMap["lastDeliveryAttemptEpochMs"])
        assertNull(switchBMap["lastScheduleOutcome"])
        assertNull(switchBMap["lastScheduleErrorCategory"])
        assertNull(switchBMap["lastScheduleUpdatedEpochMs"])
        assertEquals(emptyList<Map<String, Any?>>(), switchBMap["deliveryEventHistory"])
        assertTrue(fx.alarmBackend.cancelCount >= 1)
        assertTrue(fx.notificationBackend.cancelCount >= 1)

        // clearActiveOwner clears active state and returns signed-out empty state.
        val clearRes = RecordingMethodResult()
        fx.handler.onMethodCall(MethodCall(HydrationReminderChannelHandler.METHOD_CLEAR_ACTIVE_OWNER, null), clearRes)
        val clearMap = clearRes.singleSuccessMap()
        assertEquals(false, clearMap["hasActiveOwner"])
        assertNull(clearMap["activeOwnerUserId"])
        assertEquals("cancelled", clearMap["scheduleStatus"])
        assertEquals("suppressed", clearMap["planStatus"])
        assertEquals("no_active_owner", clearMap["planReason"])
        assertEquals(emptyList<Map<String, Any?>>(), clearMap["deliveryEventHistory"])

        // Re-activating Owner A restores Owner A's preserved enabled schedule cleanly.
        val reactivateARes = RecordingMethodResult()
        fx.handler.onMethodCall(
            MethodCall(HydrationReminderChannelHandler.METHOD_ACTIVATE_OWNER, mapOf("ownerUserId" to ownerA)),
            reactivateARes,
        )
        val reactivateAMap = reactivateARes.singleSuccessMap()
        assertEquals(ownerA, reactivateAMap["activeOwnerUserId"])
        assertEquals(true, reactivateAMap["hasPendingAlarm"])
        assertEquals("scheduled", reactivateAMap["scheduleStatus"])
        assertEquals("alarm_scheduled", reactivateAMap["lastScheduleOutcome"])
        assertEquals(t2, reactivateAMap["lastScheduleUpdatedEpochMs"])

        // disableAndCancel cancels alarm & notification and marks disabled.
        val disableRes = RecordingMethodResult()
        fx.handler.onMethodCall(
            MethodCall(HydrationReminderChannelHandler.METHOD_DISABLE_AND_CANCEL, mapOf("ownerUserId" to ownerA)),
            disableRes,
        )
        val disableMap = disableRes.singleSuccessMap()
        assertEquals("cancelled", disableMap["scheduleStatus"])
        assertEquals(false, disableMap["hasPendingAlarm"])
        @Suppress("UNCHECKED_CAST")
        val disabledSettings = disableMap["settings"] as Map<String, Any?>
        assertEquals(false, disabledSettings["enabled"])

        // Null launch/new intents and unset pending destination remain safe no-ops.
        assertFalse(fx.handler.handleLaunchIntent(null))
        assertFalse(fx.handler.handleNewIntent(null))
        val destRes = RecordingMethodResult()
        fx.handler.onMethodCall(MethodCall(HydrationReminderChannelHandler.METHOD_CONSUME_PENDING_DESTINATION, null), destRes)
        assertEquals(listOf<Any?>(null), destRes.successes)
    }

    @Test
    fun saveAndActivateSettings_rejectsFiveMinuteIntervalAndSupportsProductionIntervals() {
        val tNow = epochMs(2026, 3, 10, 9, 2)
        val tSlot0930 = epochMs(2026, 3, 10, 9, 30)
        val tSlot1000 = epochMs(2026, 3, 10, 10, 0)
        val fx = createFixture(tNow)

        // 1. Reject invalid intervals including removed 5-minute diagnostic interval.
        for (invalidMinutes in listOf(4, 5)) {
            val invalidRes = RecordingMethodResult()
            fx.handler.onMethodCall(
                MethodCall(
                    HydrationReminderChannelHandler.METHOD_SAVE_AND_ACTIVATE_SETTINGS,
                    mapOf(
                        "ownerUserId" to ownerA,
                        "enabled" to true,
                        "startMinuteOfDay" to 480,
                        "endMinuteOfDay" to 1260,
                        "intervalMinutes" to invalidMinutes,
                        "pauseWhenDailyGoalReached" to true,
                    ),
                ),
                invalidRes,
            )
            assertEquals(
                HydrationReminderChannelHandler.ERROR_INVALID_SETTINGS,
                invalidRes.errors.single().first,
            )
        }

        // 2. Save & activate 30-minute production interval -> schedules 09:30 next slot.
        val thirtySave = RecordingMethodResult()
        fx.handler.onMethodCall(
            MethodCall(
                HydrationReminderChannelHandler.METHOD_SAVE_AND_ACTIVATE_SETTINGS,
                mapOf(
                    "ownerUserId" to ownerA,
                    "enabled" to true,
                    "startMinuteOfDay" to 480,
                    "endMinuteOfDay" to 1260,
                    "intervalMinutes" to 30,
                    "pauseWhenDailyGoalReached" to true,
                ),
            ),
            thirtySave,
        )
        val thirtyMap = thirtySave.singleSuccessMap()
        assertEquals("scheduled", thirtyMap["scheduleStatus"])
        assertEquals(true, thirtyMap["hasPendingAlarm"])
        assertEquals(tSlot0930, thirtyMap["nextTriggerEpochMs"])
        @Suppress("UNCHECKED_CAST")
        val thirtySettings = thirtyMap["settings"] as Map<String, Any?>
        assertEquals(30, thirtySettings["intervalMinutes"])

        // 3. Switch to 60-minute production interval -> bumps revision and schedules 10:00 next slot.
        val sixtySave = RecordingMethodResult()
        fx.handler.onMethodCall(
            MethodCall(
                HydrationReminderChannelHandler.METHOD_SAVE_AND_ACTIVATE_SETTINGS,
                mapOf(
                    "ownerUserId" to ownerA,
                    "enabled" to true,
                    "startMinuteOfDay" to 480,
                    "endMinuteOfDay" to 1260,
                    "intervalMinutes" to 60,
                    "pauseWhenDailyGoalReached" to true,
                ),
            ),
            sixtySave,
        )
        val sixtyMap = sixtySave.singleSuccessMap()
        assertEquals("scheduled", sixtyMap["scheduleStatus"])
        assertEquals(true, sixtyMap["hasPendingAlarm"])
        assertEquals(tSlot1000, sixtyMap["nextTriggerEpochMs"])
        @Suppress("UNCHECKED_CAST")
        val sixtySettings = sixtyMap["settings"] as Map<String, Any?>
        assertEquals(60, sixtySettings["intervalMinutes"])
        assertTrue((sixtySettings["scheduleRevision"] as Long) > (thirtySettings["scheduleRevision"] as Long))
    }
}
