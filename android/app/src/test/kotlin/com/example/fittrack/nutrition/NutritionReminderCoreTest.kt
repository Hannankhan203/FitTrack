package com.example.fittrack.nutrition

import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.lang.reflect.Proxy
import java.nio.ByteBuffer
import java.util.Calendar
import java.util.GregorianCalendar
import java.util.Locale
import java.util.TimeZone
import java.util.concurrent.Executor
import java.util.concurrent.RejectedExecutionException

class NutritionReminderCoreTest {

    private class InMemoryStorage : NutritionPreferenceStorage {
        private val map = linkedMapOf<String, Any>()
        var failWrites = false

        fun putRaw(key: String, value: Any) {
            map[key] = value
        }

        override fun getAllKeys(): Set<String> = map.keys.toSet()
        override fun contains(key: String): Boolean = map.containsKey(key)
        override fun getInt(key: String): Int? = map[key] as? Int
        override fun getLong(key: String): Long? = (map[key] as? Long) ?: (map[key] as? Int)?.toLong()
        override fun getBoolean(key: String): Boolean? = map[key] as? Boolean
        override fun getString(key: String): String? = map[key] as? String

        override fun edit(block: (NutritionPreferenceEditor) -> Unit): Boolean {
            if (failWrites) return false
            val copy = linkedMapOf<String, Any>().apply { putAll(map) }
            block(object : NutritionPreferenceEditor {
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

    private class FakeAlarmBackend : NutritionAlarmBackend {
        val activeAlarms = linkedMapOf<NutritionMealType, NutritionAlarmIntentSpec>()
        val scheduledHistory = mutableListOf<NutritionAlarmIntentSpec>()
        val cancelledMeals = mutableListOf<NutritionMealType>()
        var cancelAllCount = 0
        var failingMeal: NutritionMealType? = null

        override fun scheduleMealAlarm(spec: NutritionAlarmIntentSpec): NutritionAlarmScheduleResult {
            if (failingMeal == spec.meal) {
                return NutritionAlarmScheduleResult(
                    scheduled = false,
                    errorCategory = AndroidNutritionAlarmBackend.ERROR_ALARM_SCHEDULE_FAILED,
                )
            }
            activeAlarms[spec.meal] = spec
            scheduledHistory.add(spec)
            return NutritionAlarmScheduleResult(scheduled = true)
        }

        override fun hasPendingMealAlarm(packageName: String, meal: NutritionMealType): Boolean =
            activeAlarms.containsKey(meal)

        override fun cancelMealAlarm(packageName: String, meal: NutritionMealType): Boolean {
            cancelledMeals.add(meal)
            activeAlarms.remove(meal)
            return true
        }

        override fun cancelAllMealAlarms(packageName: String): Boolean {
            cancelAllCount++
            activeAlarms.clear()
            return true
        }
    }

    private class FakeNotificationBackend : NutritionNotificationBackend {
        var ensureChannelCount = 0
        var accessIssue: NutritionNotificationAccessIssue? = null
        var channelState = NutritionChannelState.ENABLED
        var postedNotifications = mutableListOf<Pair<Int, NutritionMealNotificationContent>>()
        var cancelledNotificationIds = mutableListOf<Int>()

        override fun ensureChannel() {
            ensureChannelCount++
        }

        override fun areNotificationsEnabled(): Boolean =
            accessIssue != NutritionNotificationAccessIssue.APP_NOTIFICATIONS_DISABLED

        override fun checkChannelState(): NutritionChannelState = channelState

        override fun checkAccessIssue(): NutritionNotificationAccessIssue? = accessIssue

        override fun postMealNotification(
            notificationId: Int,
            content: NutritionMealNotificationContent,
        ): NutritionNotificationPostResult {
            if (accessIssue != null) {
                return NutritionNotificationPostResult(
                    posted = false,
                    permissionDenied = true,
                    errorCategory = accessIssue!!.id,
                )
            }
            postedNotifications.add(notificationId to content)
            return NutritionNotificationPostResult(
                posted = true,
                permissionDenied = false,
                postedAtEpochMs = content.deliveredAtEpochMs,
            )
        }

        override fun cancelNotification(notificationId: Int): Boolean {
            cancelledNotificationIds.add(notificationId)
            return true
        }
    }

    private class FakePermissionGateway(
        var apiLevel: Int = Build.VERSION_CODES.TIRAMISU,
        var notificationsEnabled: Boolean = true,
        var channelState: NutritionChannelState = NutritionChannelState.ENABLED,
        var granted: Boolean = true,
        var requestedBefore: Boolean = true,
        var showRationale: Boolean = false,
    ) : NutritionPermissionPlatformGateway {
        override fun sdkInt(): Int = apiLevel
        override fun areNotificationsEnabled(): Boolean = notificationsEnabled
        override fun isChannelEnabled(channelId: String): Boolean =
            channelState == NutritionChannelState.ENABLED
        override fun checkChannelState(channelId: String): NutritionChannelState = channelState
        override fun isPostNotificationsGranted(): Boolean = granted
        override fun hasRequestedPermissionBefore(): Boolean = requestedBefore
        override fun markPermissionRequested() {
            requestedBefore = true
        }
        override fun shouldShowRequestPermissionRationale(activity: Activity): Boolean = showRationale
        override fun requestPostNotifications(activity: Activity, requestCode: Int) = Unit
        override fun openAppNotificationSettings(activity: Activity?): Boolean = true
    }

    private class FakePermissionHost(
        var showRationale: Boolean = false,
    ) : NutritionPermissionHost {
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

    private class RecordingMessenger {
        val sentMessages = mutableListOf<Pair<String, ByteBuffer?>>()

        val messenger: BinaryMessenger = Proxy.newProxyInstance(
            BinaryMessenger::class.java.classLoader,
            arrayOf(BinaryMessenger::class.java),
        ) { _, method, args ->
            if (method.name == "send" && args != null && args.isNotEmpty()) {
                val channel = args[0] as? String ?: ""
                val buffer = args.getOrNull(1) as? ByteBuffer
                sentMessages.add(channel to buffer)
            }
            when (method.returnType) {
                java.lang.Boolean.TYPE -> false
                java.lang.Integer.TYPE -> 0
                java.lang.Long.TYPE -> 0L
                else -> null
            }
        } as BinaryMessenger
    }

    private val ownerA = "11111111-2222-3333-4444-555555555555"
    private val ownerB = "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"
    private val nyZone = TimeZone.getTimeZone("America/New_York")

    private fun epochMs(
        year: Int,
        month: Int,
        day: Int,
        hour: Int,
        minute: Int,
        zone: TimeZone = nyZone,
    ): Long = GregorianCalendar(zone, Locale.ROOT).apply {
        clear()
        set(year, month - 1, day, hour, minute, 0)
        set(Calendar.MILLISECOND, 0)
    }.timeInMillis

    private data class Fixture(
        val storage: InMemoryStorage,
        val store: NutritionReminderStore,
        val alarmBackend: FakeAlarmBackend,
        val notificationBackend: FakeNotificationBackend,
        val permissionGateway: FakePermissionGateway,
        val permissionHelper: NutritionNotificationPermissionHelper,
        val permissionHost: FakePermissionHost,
        val scheduler: NutritionReminderScheduler,
        val notificationManager: NutritionNotificationManager,
        val handler: NutritionReminderChannelHandler,
        val messenger: RecordingMessenger,
        val deferredMainQueue: MutableList<Runnable>,
        val setNow: (Long) -> Unit,
        val getNow: () -> Long,
        val setZone: (TimeZone) -> Unit,
    )

    private fun createFixture(initialNowMs: Long): Fixture {
        var nowMs = initialNowMs
        var zone = nyZone
        val storage = InMemoryStorage()
        val store = NutritionReminderStore(storage)
        val alarmBackend = FakeAlarmBackend()
        val notificationBackend = FakeNotificationBackend()
        val permissionGateway = FakePermissionGateway()
        val permissionHelper = NutritionNotificationPermissionHelper(permissionGateway)
        val permissionHost = FakePermissionHost()
        val scheduler = NutritionReminderScheduler(
            packageName = "com.example.fittrack",
            store = store,
            alarmBackend = alarmBackend,
            clockMs = { nowMs },
            timeZoneProvider = { zone },
            sdkInt = Build.VERSION_CODES.TIRAMISU,
        )
        val notificationManager = NutritionNotificationManager(
            backend = notificationBackend,
            clockMs = { nowMs },
        )
        val deferredMainQueue = mutableListOf<Runnable>()
        val recorder = RecordingMessenger()
        val handler = NutritionReminderChannelHandler(
            activity = null,
            store = store,
            notificationManager = notificationManager,
            permissionHelper = permissionHelper,
            scheduler = scheduler,
            clockMs = { nowMs },
            timeZoneProvider = { zone },
            mainThreadDispatcher = { runnable -> deferredMainQueue.add(runnable) },
            internalPermissionHost = permissionHost,
        ).apply {
            attach(recorder.messenger)
        }
        return Fixture(
            storage = storage,
            store = store,
            alarmBackend = alarmBackend,
            notificationBackend = notificationBackend,
            permissionGateway = permissionGateway,
            permissionHelper = permissionHelper,
            permissionHost = permissionHost,
            scheduler = scheduler,
            notificationManager = notificationManager,
            handler = handler,
            messenger = recorder,
            deferredMainQueue = deferredMainQueue,
            setNow = { nowMs = it },
            getNow = { nowMs },
            setZone = { zone = it },
        )
    }

    private fun saveSettingsArgs(
        ownerUserId: String,
        masterEnabled: Boolean,
        breakfast: Pair<Boolean, Int> = true to 480,
        lunch: Pair<Boolean, Int> = true to 750,
        dinner: Pair<Boolean, Int> = true to 1140,
        snacks: Pair<Boolean, Int> = true to 990,
    ): Map<String, Any?> = mapOf(
        NutritionReminderChannelHandler.ARG_OWNER_USER_ID to ownerUserId,
        NutritionReminderChannelHandler.ARG_MASTER_ENABLED to masterEnabled,
        NutritionReminderChannelHandler.ARG_MEALS to mapOf(
            "breakfast" to mapOf("enabled" to breakfast.first, "minuteOfDay" to breakfast.second),
            "lunch" to mapOf("enabled" to lunch.first, "minuteOfDay" to lunch.second),
            "dinner" to mapOf("enabled" to dinner.first, "minuteOfDay" to dinner.second),
            "snacks" to mapOf("enabled" to snacks.first, "minuteOfDay" to snacks.second),
        ),
    )

    // -------------------------------------------------------------------------
    // Approved configuration, validation, and collision-free constants
    // -------------------------------------------------------------------------

    @Test
    fun approvedMealWindowsDefaultsAndIdentifiers_matchFixedRequirements() {
        assertEquals(300, NutritionMealType.BREAKFAST.minMinuteOfDay)
        assertEquals(660, NutritionMealType.BREAKFAST.maxMinuteOfDay)
        assertEquals(480, NutritionMealType.BREAKFAST.defaultMinuteOfDay)

        assertEquals(660, NutritionMealType.LUNCH.minMinuteOfDay)
        assertEquals(900, NutritionMealType.LUNCH.maxMinuteOfDay)
        assertEquals(750, NutritionMealType.LUNCH.defaultMinuteOfDay)

        assertEquals(1020, NutritionMealType.DINNER.minMinuteOfDay)
        assertEquals(1380, NutritionMealType.DINNER.maxMinuteOfDay)
        assertEquals(1140, NutritionMealType.DINNER.defaultMinuteOfDay)

        assertEquals(840, NutritionMealType.SNACKS.minMinuteOfDay)
        assertEquals(1140, NutritionMealType.SNACKS.maxMinuteOfDay)
        assertEquals(990, NutritionMealType.SNACKS.defaultMinuteOfDay)

        val defaults = NutritionReminderSettings.defaults()
        assertFalse(defaults.masterEnabled)
        assertTrue(defaults.allMealConfigs().all { it.enabled })

        // Collision-free dedicated Nutrition IDs, request codes, channel & prefs
        assertEquals("fittrack_nutrition_reminders", NutritionNotificationManager.CHANNEL_ID)
        assertEquals("fittrack_nutrition_reminders", NutritionReminderStore.PREFERENCES_NAME)
        assertEquals("com.example.fittrack/nutrition_reminder", NutritionReminderChannelHandler.METHOD_CHANNEL_NAME)
        assertEquals(33043, NutritionNotificationPermissionHelper.REQUEST_CODE_POST_NOTIFICATIONS)
        assertEquals(
            listOf(43001, 43002, 43003, 43004),
            NutritionMealType.entries.map { NutritionNotificationManager.notificationId(it) },
        )
        assertEquals(
            listOf(43011, 43012, 43013, 43014),
            NutritionMealType.entries.map { NutritionNotificationManager.contentRequestCode(it) },
        )
        assertEquals(
            listOf(43021, 43022, 43023, 43024),
            NutritionMealType.entries.map { NutritionReminderScheduler.alarmRequestCode(it) },
        )
    }

    @Test
    fun validation_acceptsInclusiveBounds_andRejectsInvalidTimesAndIdentifiers() {
        assertTrue(
            NutritionReminderSettings.validateMealConfig(NutritionMealType.BREAKFAST, true, 300)
                is NutritionMealConfigValidationResult.Valid,
        )
        assertTrue(
            NutritionReminderSettings.validateMealConfig(NutritionMealType.BREAKFAST, true, 660)
                is NutritionMealConfigValidationResult.Valid,
        )
        assertTrue(
            NutritionReminderSettings.validateMealConfig(NutritionMealType.DINNER, true, 1380)
                is NutritionMealConfigValidationResult.Valid,
        )

        val outOfWindow = NutritionReminderSettings.validateMealConfig(NutritionMealType.BREAKFAST, true, 285)
        assertEquals(
            NutritionSettingsValidationError.TIME_OUTSIDE_WINDOW,
            (outOfWindow as NutritionMealConfigValidationResult.Invalid).error,
        )

        val nonIncrement = NutritionReminderSettings.validateMealConfig(NutritionMealType.LUNCH, true, 755)
        assertEquals(
            NutritionSettingsValidationError.TIME_INVALID_INCREMENT,
            (nonIncrement as NutritionMealConfigValidationResult.Invalid).error,
        )

        val negative = NutritionReminderSettings.validateMealConfig(NutritionMealType.SNACKS, true, -15)
        assertEquals(
            NutritionSettingsValidationError.INVALID_MINUTE_OF_DAY,
            (negative as NutritionMealConfigValidationResult.Invalid).error,
        )

        val overflow = NutritionReminderSettings.validateMealConfig(NutritionMealType.DINNER, true, 1440)
        assertEquals(
            NutritionSettingsValidationError.INVALID_MINUTE_OF_DAY,
            (overflow as NutritionMealConfigValidationResult.Invalid).error,
        )

        assertEquals(ownerA, NutritionIdentifiers.normalizeOwnerUuid(" ${ownerA.uppercase(Locale.ROOT)} "))
        assertNull(NutritionIdentifiers.normalizeOwnerUuid("user@example.com"))
        assertNull(NutritionIdentifiers.normalizeOwnerUuid("   "))
        assertEquals("2024-02-29", NutritionIdentifiers.normalizeIsoDate("2024-02-29"))
        assertNull(NutritionIdentifiers.normalizeIsoDate("2026-02-29"))
        assertNull(NutritionIdentifiers.normalizeIsoDate("2026-02-30"))
    }

    // -------------------------------------------------------------------------
    // Store isolation, atomic fired-tracking clear, malformed date guard
    // -------------------------------------------------------------------------

    @Test
    fun store_isolatesOwnersPreservesMealFlagsAndRejectsMalformedDateKey() {
        val storage = InMemoryStorage()
        val store = NutritionReminderStore(storage)

        assertTrue(store.activateOwner(ownerA).succeeded)
        assertTrue(store.updateMealConfig(ownerA, NutritionMealType.BREAKFAST, enabled = false, minuteOfDay = 420).succeeded)
        assertTrue(store.setMasterEnabled(ownerA, true).succeeded)

        val stateA = store.readOwnerSettings(ownerA).value!!
        assertTrue(stateA.masterEnabled)
        assertFalse(stateA.breakfast.enabled)
        assertEquals(420, stateA.breakfast.minuteOfDay)
        assertTrue(stateA.lunch.enabled)
        assertEquals(750, stateA.lunch.minuteOfDay)

        // Turning master OFF preserves individual meal flags and times
        assertTrue(store.setMasterEnabled(ownerA, false).succeeded)
        val afterMasterOff = store.readOwnerSettings(ownerA).value!!
        assertFalse(afterMasterOff.masterEnabled)
        assertFalse(afterMasterOff.breakfast.enabled)
        assertEquals(420, afterMasterOff.breakfast.minuteOfDay)

        // Reject malformed non-null lastFiredDateKey instead of silently returning OK
        val invalidDateResult = store.updateMealRuntimeState(
            ownerUserId = ownerA,
            meal = NutritionMealType.BREAKFAST,
            lastFiredDateKey = "2026-02-30",
        )
        assertEquals(NutritionStoreStatus.INVALID_SETTINGS, invalidDateResult.status)

        // Record valid fired state and clear atomically in saveOwnerSettings
        assertTrue(store.recordMealFired(ownerA, NutritionMealType.LUNCH, "2026-05-01", 1000L).succeeded)
        assertEquals("2026-05-01", store.readMealRuntimeState(ownerA, NutritionMealType.LUNCH).lastFiredDateKey)

        val saveRes = store.saveOwnerSettings(
            ownerUserId = ownerA,
            settings = afterMasterOff.copy(lunch = NutritionMealReminderConfig(NutritionMealType.LUNCH, true, 840)),
            clearFiredTrackingFor = setOf(NutritionMealType.LUNCH),
        )
        assertTrue(saveRes.succeeded)
        val lunchRuntimeAfter = store.readMealRuntimeState(ownerA, NutritionMealType.LUNCH)
        assertNull(lunchRuntimeAfter.lastFiredDateKey)
        assertNull(lunchRuntimeAfter.lastFiredSlotEpochMs)

        // Owner switch & sign-out isolate ownerB from ownerA
        assertTrue(store.activateOwner(ownerB).succeeded)
        val stateB = store.readOwnerSettings(ownerB).value!!
        assertFalse(stateB.masterEnabled)
        assertTrue(stateB.breakfast.enabled)
        assertEquals(480, stateB.breakfast.minuteOfDay)
        assertEquals(NutritionStoreStatus.OWNER_MISMATCH, store.setMasterEnabled(ownerA, true).status)

        assertTrue(store.signOut().succeeded)
        assertNull(store.readActiveState().activeOwnerUserId)
        assertEquals(420, store.readOwnerSettings(ownerA).value!!.breakfast.minuteOfDay)
    }

    @Test
    fun store_corruptFieldFallsBackToApprovedDefault_andUnsupportedSchemaFailsClosed() {
        val storage = InMemoryStorage()
        storage.putRaw(NutritionReminderStore.ownerKey(ownerA, NutritionReminderStore.SUFFIX_MASTER_ENABLED), true)
        storage.putRaw(NutritionReminderStore.mealKey(ownerA, NutritionMealType.BREAKFAST, NutritionReminderStore.SUFFIX_MINUTE_OF_DAY), 999)
        storage.putRaw(NutritionReminderStore.mealKey(ownerA, NutritionMealType.LUNCH, NutritionReminderStore.SUFFIX_MINUTE_OF_DAY), 780)
        val store = NutritionReminderStore(storage)

        val loaded = store.readOwnerSettings(ownerA).value!!
        assertEquals(NutritionMealType.BREAKFAST.defaultMinuteOfDay, loaded.breakfast.minuteOfDay)
        assertEquals(780, loaded.lunch.minuteOfDay)

        storage.putRaw(NutritionReminderStore.KEY_SCHEMA_VERSION, 99)
        assertEquals(NutritionStoreStatus.UNSUPPORTED_SCHEMA, store.activateOwner(ownerA).status)
        assertFalse(store.readActiveState().isSchemaSupported)
    }

    // -------------------------------------------------------------------------
    // Planner DST stability and suppression rules
    // -------------------------------------------------------------------------

    @Test
    fun planner_schedulesTodayOrTomorrowAndSuppressesDuplicateOrStale() {
        val nowMorning = epochMs(2026, 3, 10, 7, 30)
        val settings = NutritionReminderSettings.defaults(masterEnabled = true, scheduleRevision = 3L)

        val breakfastToday = NutritionReminderPlanner.planMeal(
            NutritionMealPlanInput(ownerA, true, settings.breakfast, 3L, nowMorning, nyZone, lastFiredDateKey = null),
        )
        assertTrue(breakfastToday.shouldScheduleAlarm)
        assertEquals(NutritionPlanReason.SCHEDULED_TODAY, breakfastToday.reason)
        assertEquals("2026-03-10", breakfastToday.nextTriggerDateKey)

        val breakfastDup = NutritionReminderPlanner.planMeal(
            NutritionMealPlanInput(ownerA, true, settings.breakfast, 3L, nowMorning, nyZone, lastFiredDateKey = "2026-03-10"),
        )
        assertEquals(NutritionPlanReason.SCHEDULED_TOMORROW, breakfastDup.reason)
        assertEquals("2026-03-11", breakfastDup.nextTriggerDateKey)

        val staleEval = NutritionReminderPlanner.evaluateTrigger(
            NutritionTriggerEvaluationInput(
                activeOwnerUserId = ownerA,
                expectedOwnerUserId = ownerA,
                settings = settings,
                meal = NutritionMealType.BREAKFAST,
                expectedScheduleRevision = 2L,
                nowEpochMs = epochMs(2026, 3, 10, 8, 0),
                timeZone = nyZone,
            ),
        )
        assertFalse(staleEval.shouldDeliverNotification)
        assertEquals(NutritionTriggerOutcome.SUPPRESS_STALE_REVISION, staleEval.outcome)

        val springForwardNow = epochMs(2026, 3, 8, 1, 0)
        val springPlan = NutritionReminderPlanner.planMeal(
            NutritionMealPlanInput(ownerA, true, settings.breakfast, 3L, springForwardNow, nyZone),
        )
        val cal = GregorianCalendar(nyZone, Locale.ROOT).apply { timeInMillis = springPlan.nextTriggerEpochMs!! }
        assertEquals(8, cal.get(Calendar.HOUR_OF_DAY))
        assertEquals(0, cal.get(Calendar.MINUTE))
    }

    // -------------------------------------------------------------------------
    // ChannelHandler repairs, race fix, replyError safety, and lifecycle
    // -------------------------------------------------------------------------

    @Test
    fun channelHandler_saveSettingsAtomicallyClearsOnlyFutureEditedMealFiredTrackingEvenWhenSignedOut() {
        val now = epochMs(2026, 5, 10, 10, 0)
        val fx = createFixture(now)
        assertTrue(fx.store.activateOwner(ownerA).succeeded)
        assertTrue(fx.store.recordMealFired(ownerA, NutritionMealType.BREAKFAST, "2026-05-10", epochMs(2026, 5, 10, 8, 0)).succeeded)
        assertTrue(fx.store.recordMealFired(ownerA, NutritionMealType.LUNCH, "2026-05-10", epochMs(2026, 5, 10, 12, 30)).succeeded)
        assertTrue(fx.store.recordMealFired(ownerA, NutritionMealType.DINNER, "2026-05-10", epochMs(2026, 5, 10, 19, 0)).succeeded)
        assertTrue(fx.store.signOut().succeeded)

        // Signed out: edit breakfast -> 09:00 (past), lunch -> 13:30 (future today), dinner unchanged
        val result = RecordingMethodResult()
        fx.handler.onMethodCall(
            MethodCall(
                NutritionReminderChannelHandler.METHOD_SAVE_SETTINGS,
                saveSettingsArgs(
                    ownerUserId = ownerA,
                    masterEnabled = true,
                    breakfast = true to 540, // 09:00 (past relative to 10:00)
                    lunch = true to 810,     // 13:30 (future today relative to 10:00)
                    dinner = true to 1140,   // 19:00 (unchanged)
                ),
            ),
            result,
        )
        assertTrue(result.errors.isEmpty())
        assertEquals("2026-05-10", fx.store.readMealRuntimeState(ownerA, NutritionMealType.BREAKFAST).lastFiredDateKey)
        assertNull(fx.store.readMealRuntimeState(ownerA, NutritionMealType.LUNCH).lastFiredDateKey)
        assertEquals("2026-05-10", fx.store.readMealRuntimeState(ownerA, NutritionMealType.DINNER).lastFiredDateKey)
    }

    @Test
    fun channelHandler_updateMealConfigAndReplyErrorContract() {
        val now = epochMs(2026, 5, 10, 10, 0)
        val fx = createFixture(now)
        val activateRes = RecordingMethodResult()
        fx.handler.onMethodCall(
            MethodCall(
                NutritionReminderChannelHandler.METHOD_ACTIVATE_OWNER,
                mapOf(NutritionReminderChannelHandler.ARG_OWNER_USER_ID to ownerA),
            ),
            activateRes,
        )
        assertTrue(activateRes.errors.isEmpty())

        // Invalid meal time triggers error with ok == false
        val badRes = RecordingMethodResult()
        fx.handler.onMethodCall(
            MethodCall(
                NutritionReminderChannelHandler.METHOD_UPDATE_MEAL_CONFIG,
                mapOf(
                    NutritionReminderChannelHandler.ARG_OWNER_USER_ID to ownerA,
                    NutritionReminderChannelHandler.ARG_MEAL_TYPE to "breakfast",
                    NutritionReminderChannelHandler.ARG_ENABLED to true,
                    NutritionReminderChannelHandler.ARG_MINUTE_OF_DAY to 900,
                ),
            ),
            badRes,
        )
        assertEquals(1, badRes.errors.size)
        @Suppress("UNCHECKED_CAST")
        val errDetails = badRes.errors.single().third as Map<String, Any?>
        assertEquals(false, errDetails["ok"])

        // Turn master ON then toggle only lunch enabled flag
        val masterOnRes = RecordingMethodResult()
        fx.handler.onMethodCall(
            MethodCall(
                NutritionReminderChannelHandler.METHOD_SET_MASTER_ENABLED,
                mapOf(
                    NutritionReminderChannelHandler.ARG_OWNER_USER_ID to ownerA,
                    NutritionReminderChannelHandler.ARG_MASTER_ENABLED to true,
                ),
            ),
            masterOnRes,
        )
        assertEquals(4, fx.alarmBackend.activeAlarms.size)

        // Simulate lunch scheduling failure -> replyError details must still force ok == false
        fx.alarmBackend.failingMeal = NutritionMealType.LUNCH
        val failSchedRes = RecordingMethodResult()
        fx.handler.onMethodCall(
            MethodCall(
                NutritionReminderChannelHandler.METHOD_UPDATE_MEAL_CONFIG,
                mapOf(
                    NutritionReminderChannelHandler.ARG_OWNER_USER_ID to ownerA,
                    NutritionReminderChannelHandler.ARG_MEAL_TYPE to "lunch",
                    NutritionReminderChannelHandler.ARG_ENABLED to true,
                    NutritionReminderChannelHandler.ARG_MINUTE_OF_DAY to 780,
                ),
            ),
            failSchedRes,
        )
        assertEquals(NutritionReminderChannelHandler.ERROR_SCHEDULING_FAILED, failSchedRes.errors.single().first)
        @Suppress("UNCHECKED_CAST")
        val failDetails = failSchedRes.errors.single().third as Map<String, Any?>
        assertEquals(false, failDetails["ok"])
        assertEquals(NutritionScheduleSyncStatus.SCHEDULE_FAILED.id, failDetails["scheduleStatus"])
    }

    @Test
    fun channelHandler_newIntentRace_skipsOnOpenDestinationAfterConsumePendingDestination() {
        val fx = createFixture(epochMs(2026, 5, 10, 10, 0))
        assertFalse(fx.handler.handleLaunchIntent(null))
        assertFalse(fx.handler.handleNewIntent(null))

        assertTrue(fx.handler.dispatchNewDestination("nutrition", "dinner"))
        assertEquals(1, fx.deferredMainQueue.size)

        // Flutter consumes pending destination before posted main-thread runnable fires
        val consumeRes = RecordingMethodResult()
        fx.handler.onMethodCall(
            MethodCall(NutritionReminderChannelHandler.METHOD_CONSUME_PENDING_DESTINATION, null),
            consumeRes,
        )
        @Suppress("UNCHECKED_CAST")
        val consumed = consumeRes.successes.single() as Map<String, Any?>
        assertEquals("nutrition", consumed["destination"])
        assertEquals("dinner", consumed["mealType"])

        // Posted runnable runs now -> must NOT invoke onOpenDestination again
        fx.deferredMainQueue.removeAt(0).run()
        assertEquals(0, fx.messenger.sentMessages.size)

        // Without competing consume, runnable sends exactly once
        assertTrue(fx.handler.dispatchNewDestination("nutrition", "lunch"))
        fx.deferredMainQueue.removeAt(0).run()
        assertEquals(1, fx.messenger.sentMessages.size)
    }

    @Test
    fun channelHandler_detachedPermissionRequestCompletesImmediately() {
        val fx = createFixture(epochMs(2026, 5, 10, 10, 0))
        fx.handler.detach()
        val res = RecordingMethodResult()
        fx.handler.onMethodCall(
            MethodCall(NutritionReminderChannelHandler.METHOD_REQUEST_NOTIFICATION_PERMISSION, null),
            res,
        )
        assertEquals(1, res.successes.size)
        assertEquals(0, fx.permissionHost.requestCount)
    }

    // -------------------------------------------------------------------------
    // Alarm delivery, system receiver rescheduling, and goAsync finish-once
    // -------------------------------------------------------------------------

    @Test
    fun alarmDeliveryCoordinator_deliversOnceSuppressesDuplicatesAndChainsOnPermissionDenied() {
        val morningNow = epochMs(2026, 5, 10, 8, 0)
        val fx = createFixture(morningNow)
        assertTrue(fx.store.activateOwner(ownerA).succeeded)
        assertTrue(fx.store.setMasterEnabled(ownerA, true).succeeded)
        val sync = fx.scheduler.syncAllMeals(nowEpochMs = epochMs(2026, 5, 10, 7, 0), timeZone = nyZone)
        val breakfastSpec = fx.alarmBackend.activeAlarms.getValue(NutritionMealType.BREAKFAST)
        val coordinator = NutritionAlarmDeliveryCoordinator(
            store = fx.store,
            scheduler = fx.scheduler,
            notificationManager = fx.notificationManager,
            clockMs = { fx.getNow() },
            timeZoneProvider = { nyZone },
        )

        // Wrong owner does not disturb active owner's alarm
        val wrongOwnerRes = coordinator.handleAlarm(
            NutritionAlarmPayload(
                action = NutritionReminderScheduler.ACTION_NUTRITION_ALARM,
                ownerUserId = ownerB,
                meal = NutritionMealType.BREAKFAST,
                scheduleRevision = breakfastSpec.scheduleRevision,
                plannedTriggerEpochMs = breakfastSpec.plannedTriggerEpochMs,
            ),
        )
        assertEquals(NutritionTriggerOutcome.SUPPRESS_OWNER_MISMATCH, wrongOwnerRes.outcome)
        assertEquals(4, fx.alarmBackend.activeAlarms.size)

        // Valid trigger delivers once and chains tomorrow
        val deliverRes = coordinator.handleAlarm(
            NutritionAlarmPayload(
                action = NutritionReminderScheduler.ACTION_NUTRITION_ALARM,
                ownerUserId = ownerA,
                meal = NutritionMealType.BREAKFAST,
                scheduleRevision = breakfastSpec.scheduleRevision,
                plannedTriggerEpochMs = breakfastSpec.plannedTriggerEpochMs,
            ),
        )
        assertTrue(deliverRes.deliveredNotification)
        assertEquals(1, fx.notificationBackend.postedNotifications.size)
        assertEquals(43001, fx.notificationBackend.postedNotifications.single().first)

        // Duplicate same-day trigger is suppressed
        val dupRes = coordinator.handleAlarm(
            NutritionAlarmPayload(
                action = NutritionReminderScheduler.ACTION_NUTRITION_ALARM,
                ownerUserId = ownerA,
                meal = NutritionMealType.BREAKFAST,
                scheduleRevision = breakfastSpec.scheduleRevision,
                plannedTriggerEpochMs = fx.alarmBackend.activeAlarms.getValue(NutritionMealType.BREAKFAST).plannedTriggerEpochMs,
            ),
        )
        assertFalse(dupRes.deliveredNotification)
        assertEquals(NutritionTriggerOutcome.SUPPRESS_DUPLICATE_DAY, dupRes.outcome)

        // Permission denied still chains tomorrow's occurrence
        fx.setNow(epochMs(2026, 5, 10, 12, 30))
        fx.notificationBackend.accessIssue = NutritionNotificationAccessIssue.POST_NOTIFICATIONS_DENIED
        val lunchSpec = fx.alarmBackend.activeAlarms.getValue(NutritionMealType.LUNCH)
        val deniedRes = coordinator.handleAlarm(
            NutritionAlarmPayload(
                action = NutritionReminderScheduler.ACTION_NUTRITION_ALARM,
                ownerUserId = ownerA,
                meal = NutritionMealType.LUNCH,
                scheduleRevision = lunchSpec.scheduleRevision,
                plannedTriggerEpochMs = lunchSpec.plannedTriggerEpochMs,
            ),
        )
        assertFalse(deniedRes.deliveredNotification)
        assertTrue(deniedRes.permissionDenied)
        assertEquals(NutritionScheduleSyncStatus.SCHEDULED, deniedRes.scheduleSyncStatus)
        assertNotNull(sync.resultFor(NutritionMealType.LUNCH).plan)
    }

    @Test
    fun systemEventCoordinator_reschedulesWithoutPostingAndClearsFutureMarkersOnTimeChange() {
        val now = epochMs(2026, 5, 10, 10, 0)
        val fx = createFixture(now)
        assertTrue(fx.store.activateOwner(ownerA).succeeded)
        assertTrue(fx.store.setMasterEnabled(ownerA, true).succeeded)
        assertTrue(fx.store.recordMealFired(ownerA, NutritionMealType.DINNER, "2026-05-12", epochMs(2026, 5, 12, 19, 0)).succeeded)

        val coordinator = NutritionSystemEventCoordinator(
            store = fx.store,
            scheduler = fx.scheduler,
            clockMs = { fx.getNow() },
            timeZoneProvider = { nyZone },
        )

        for (action in listOf(
            Intent.ACTION_BOOT_COMPLETED,
            Intent.ACTION_MY_PACKAGE_REPLACED,
            Intent.ACTION_TIME_CHANGED,
            Intent.ACTION_TIMEZONE_CHANGED,
        )) {
            val res = coordinator.handleAction(action)
            assertTrue(res.handled)
            assertEquals(4, fx.alarmBackend.activeAlarms.size)
            assertEquals(0, fx.notificationBackend.postedNotifications.size)
        }
        assertNull(fx.store.readMealRuntimeState(ownerA, NutritionMealType.DINNER).lastFiredDateKey)

        assertTrue(fx.store.signOut().succeeded)
        val signedOutRes = coordinator.handleAction(Intent.ACTION_BOOT_COMPLETED)
        assertTrue(signedOutRes.handled)
        assertEquals(0, fx.alarmBackend.activeAlarms.size)
    }

    @Test
    fun dispatchNutritionAlarmAsync_finishesOnceOnSuccessThrowAndRejection() {
        var successFinishes = 0
        dispatchNutritionAlarmAsync(
            pendingResult = NutritionPendingResult { successFinishes++ },
            executor = Executor { it.run() },
            work = {},
        )
        assertEquals(1, successFinishes)

        var errorFinishes = 0
        dispatchNutritionAlarmAsync(
            pendingResult = NutritionPendingResult { errorFinishes++ },
            executor = Executor { it.run() },
            work = { throw IllegalStateException("boom") },
        )
        assertEquals(1, errorFinishes)

        var rejectFinishes = 0
        dispatchNutritionAlarmAsync(
            pendingResult = NutritionPendingResult { rejectFinishes++ },
            executor = Executor { throw RejectedExecutionException("full") },
            work = {},
        )
        assertEquals(1, rejectFinishes)
    }

    @Test
    fun permissionHelper_handlesGrantResultWithoutCrashing() {
        val gateway = FakePermissionGateway(granted = false, requestedBefore = false, showRationale = false)
        val helper = NutritionNotificationPermissionHelper(gateway)
        val host = FakePermissionHost(showRationale = false)
        var captured: NutritionNotificationPermissionSnapshot? = null

        helper.requestPermissionWithHost(host) { captured = it }
        assertEquals(1, host.requestCount)
        assertTrue(helper.hasPendingRequest())

        gateway.granted = true
        assertTrue(
            helper.onRequestPermissionsResultWithHost(
                host = host,
                requestCode = NutritionNotificationPermissionHelper.REQUEST_CODE_POST_NOTIFICATIONS,
                permissions = arrayOf("android.permission.POST_NOTIFICATIONS"),
                grantResults = intArrayOf(PackageManager.PERMISSION_GRANTED),
            ),
        )
        assertEquals(NutritionNotificationPermissionHelper.STATUS_GRANTED, captured?.status)
        assertFalse(helper.hasPendingRequest())
    }
}
