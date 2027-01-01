package com.example.fittrack.motivation

import android.app.Activity
import android.app.Notification
import android.app.NotificationManager
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import com.example.fittrack.hydration.HydrationNotificationManager
import com.example.fittrack.hydration.HydrationNotificationPermissionHelper
import com.example.fittrack.hydration.HydrationReminderChannelHandler
import com.example.fittrack.hydration.HydrationReminderScheduler
import com.example.fittrack.hydration.HydrationReminderStore
import com.example.fittrack.nutrition.NutritionNotificationManager
import com.example.fittrack.nutrition.NutritionNotificationPermissionHelper
import com.example.fittrack.nutrition.NutritionReminderChannelHandler
import com.example.fittrack.nutrition.NutritionReminderScheduler
import com.example.fittrack.nutrition.NutritionReminderStore
import com.example.fittrack.steps.StepNotificationChannelHandler
import com.example.fittrack.steps.StepNotificationManager
import com.example.fittrack.steps.StepNotificationPermissionManager
import com.example.fittrack.steps.StepPermissionManager
import com.example.fittrack.steps.StepSensorChannelHandler
import com.example.fittrack.workout.WorkoutNotificationManager
import com.example.fittrack.workout.WorkoutNotificationPermissionHelper
import com.example.fittrack.workout.WorkoutReminderChannelHandler
import com.example.fittrack.workout.WorkoutReminderScheduler
import com.example.fittrack.workout.WorkoutReminderStore
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.Calendar
import java.util.GregorianCalendar
import java.util.Locale
import java.util.TimeZone
import java.util.concurrent.Executor
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.atomic.AtomicInteger
import kotlin.random.Random
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class MotivationalNotificationDeliveryTest {
    private val pkg = "com.example.fittrack"
    private val ownerA = "11111111-1111-1111-1111-111111111111"
    private val ownerB = "22222222-2222-2222-2222-222222222222"
    private val utc: TimeZone = TimeZone.getTimeZone("UTC")
    private val newYork: TimeZone = TimeZone.getTimeZone("America/New_York")

    private fun epochMs(
        year: Int,
        month: Int,
        day: Int,
        hour: Int,
        minute: Int,
        timeZone: TimeZone = utc,
    ): Long = GregorianCalendar(timeZone, Locale.ROOT).apply {
        clear()
        set(year, month - 1, day, hour, minute, 0)
        set(Calendar.MILLISECOND, 0)
    }.timeInMillis

    private class InMemoryMotivationalStorage : MotivationalPreferenceStorage {
        private val values = LinkedHashMap<String, Any>()

        override fun getAllKeys(): Set<String> = values.keys.toSet()
        override fun contains(key: String): Boolean = values.containsKey(key)
        override fun getInt(key: String): Int? = values[key] as? Int
        override fun getLong(key: String): Long? = when (val raw = values[key]) {
            is Long -> raw
            is Int -> raw.toLong()
            else -> null
        }
        override fun getBoolean(key: String): Boolean? = values[key] as? Boolean
        override fun getString(key: String): String? = values[key] as? String
        override fun edit(block: (MotivationalPreferenceEditor) -> Unit): Boolean {
            val staged = LinkedHashMap(values)
            block(
                object : MotivationalPreferenceEditor {
                    override fun putInt(key: String, value: Int) {
                        staged[key] = value
                    }

                    override fun putLong(key: String, value: Long) {
                        staged[key] = value
                    }

                    override fun putBoolean(key: String, value: Boolean) {
                        staged[key] = value
                    }

                    override fun putString(key: String, value: String) {
                        staged[key] = value
                    }

                    override fun remove(key: String) {
                        staged.remove(key)
                    }

                    override fun clear() {
                        staged.clear()
                    }
                },
            )
            values.clear()
            values.putAll(staged)
            return true
        }
    }

    private class FakeAlarmToken(
        val requestCode: Int,
        val spec: MotivationalAlarmIntentSpec,
        private val owner: FakeAlarmGateway,
    ) : MotivationalAlarmToken {
        var cancelled: Boolean = false
        override fun cancel() {
            cancelled = true
            owner.tokens.remove(requestCode, this)
            owner.scheduled.remove(requestCode)
        }
    }

    private class FakeAlarmGateway(
        var alarmManagerAvailable: Boolean = true,
        var failSchedule: Boolean = false,
        var failCreateToken: Boolean = false,
    ) : MotivationalPlatformAlarmGateway {
        val tokens = LinkedHashMap<Int, FakeAlarmToken>()
        val scheduled = LinkedHashMap<Int, Pair<Long, FakeAlarmToken>>()
        val assignedRequestCodes = ArrayList<Int>()
        var cancelledCount: Int = 0

        override fun hasAlarmManager(): Boolean = alarmManagerAvailable

        override fun findBroadcastToken(
            packageName: String,
            requestCode: Int,
            flags: Int,
        ): MotivationalAlarmToken? = tokens[requestCode]

        override fun createBroadcastToken(
            spec: MotivationalAlarmIntentSpec,
            requestCode: Int,
        ): MotivationalAlarmToken {
            if (failCreateToken) {
                throw IllegalStateException("Token creation failed")
            }
            val token = FakeAlarmToken(requestCode, spec, this)
            tokens[requestCode] = token
            return token
        }

        override fun setAndAllowWhileIdleOrSet(
            triggerAtMillis: Long,
            token: MotivationalAlarmToken,
        ) {
            if (failSchedule) {
                throw IllegalStateException("AlarmManager scheduling failed")
            }
            val fake = token as FakeAlarmToken
            scheduled[fake.requestCode] = triggerAtMillis to fake
            assignedRequestCodes.add(fake.requestCode)
        }

        override fun cancelAlarmAndToken(token: MotivationalAlarmToken) {
            cancelledCount += 1
            token.cancel()
        }
    }

    private class FakeAlarmBackend(
        var failSchedule: Boolean = false,
    ) : MotivationalAlarmBackend {
        val specs = ArrayList<MotivationalAlarmIntentSpec>()
        var activeSpec: MotivationalAlarmIntentSpec? = null
        var cancelCalls: Int = 0

        override fun scheduleSingleAlarm(
            spec: MotivationalAlarmIntentSpec,
        ): MotivationalAlarmScheduleResult {
            if (failSchedule) {
                return MotivationalAlarmScheduleResult(
                    scheduled = false,
                    errorCategory = AndroidMotivationalAlarmBackend.ERROR_ALARM_SCHEDULE_FAILED,
                )
            }
            specs.add(spec)
            activeSpec = spec
            return MotivationalAlarmScheduleResult(
                scheduled = true,
                assignedRequestCode = MotivationalNotificationScheduler.ALARM_INTENT_REQUEST_CODE,
            )
        }

        override fun hasPendingAlarm(packageName: String): Boolean = activeSpec != null

        override fun cancelPendingAlarm(packageName: String): Boolean {
            cancelCalls += 1
            activeSpec = null
            return true
        }
    }

    private class FakeNotificationBackend(
        var notificationsEnabled: Boolean = true,
        var channelState: MotivationalChannelState = MotivationalChannelState.ENABLED,
        var postOutcome: MotivationalBackendPostOutcome = MotivationalBackendPostOutcome(
            posted = true,
            mode = MotivationalBackendPostMode.CUSTOM_DECORATED,
        ),
        var ensureChannelCreatesMissing: Boolean = true,
    ) : MotivationalNotificationBackend {
        val postedContents = ArrayList<MotivationalNotificationContent>()
        val postedIds = ArrayList<Int>()
        val cancelledIds = ArrayList<Int>()
        var ensureChannelCalls: Int = 0

        override fun ensureChannel() {
            ensureChannelCalls += 1
            if (ensureChannelCreatesMissing && channelState == MotivationalChannelState.MISSING) {
                channelState = MotivationalChannelState.ENABLED
            }
        }

        override fun areNotificationsEnabled(): Boolean = notificationsEnabled

        override fun checkChannelState(): MotivationalChannelState = channelState

        override fun checkAccessIssue(): MotivationalNotificationAccessIssue? {
            if (!notificationsEnabled) {
                return MotivationalNotificationAccessIssue.APP_NOTIFICATIONS_DISABLED
            }
            return when (channelState) {
                MotivationalChannelState.DISABLED ->
                    MotivationalNotificationAccessIssue.CHANNEL_DISABLED
                MotivationalChannelState.MISSING ->
                    MotivationalNotificationAccessIssue.CHANNEL_MISSING
                MotivationalChannelState.ERROR ->
                    MotivationalNotificationAccessIssue.CHANNEL_CHECK_FAILED
                MotivationalChannelState.ENABLED -> null
            }
        }

        override fun postMotivationalNotification(
            notificationId: Int,
            content: MotivationalNotificationContent,
        ): MotivationalBackendPostOutcome {
            postedIds.add(notificationId)
            postedContents.add(content)
            return if (postOutcome.posted && postOutcome.postedAtEpochMs == null) {
                postOutcome.copy(postedAtEpochMs = content.deliveredAtEpochMs)
            } else {
                postOutcome
            }
        }

        override fun cancelNotification(notificationId: Int): Boolean {
            cancelledIds.add(notificationId)
            return true
        }
    }

    private class FakePermissionGateway(
        var sdkIntValue: Int = Build.VERSION_CODES.TIRAMISU,
        var managerAvailable: Boolean = true,
        var notificationsEnabled: Boolean = true,
        var channelState: MotivationalChannelState = MotivationalChannelState.ENABLED,
        var postNotificationsGranted: Boolean = false,
        var requestedBefore: Boolean = false,
    ) : MotivationalPermissionPlatformGateway {
        var openSettingsCalls: Int = 0
        var lastRequestedChannelId: String? = null

        override fun sdkInt(): Int = sdkIntValue
        override fun hasNotificationManager(): Boolean = managerAvailable
        override fun areNotificationsEnabled(): Boolean = notificationsEnabled
        override fun isChannelEnabled(channelId: String): Boolean {
            lastRequestedChannelId = channelId
            return channelState == MotivationalChannelState.ENABLED
        }
        override fun checkChannelState(channelId: String): MotivationalChannelState {
            lastRequestedChannelId = channelId
            return channelState
        }
        override fun isPostNotificationsGranted(): Boolean = postNotificationsGranted
        override fun hasRequestedPermissionBefore(): Boolean = requestedBefore
        override fun markPermissionRequested() {
            requestedBefore = true
        }
        override fun shouldShowRequestPermissionRationale(activity: Activity): Boolean = false
        override fun requestPostNotifications(activity: Activity, requestCode: Int) = Unit
        override fun openAppNotificationSettings(activity: Activity?): Boolean {
            openSettingsCalls += 1
            return true
        }
    }

    private class RecordingMethodResult : MethodChannel.Result {
        var successValue: Any? = null
        var successCalled: Boolean = false
        var errorCode: String? = null
        var errorMessage: String? = null
        var errorDetails: Any? = null
        var notImplementedCalled: Boolean = false

        override fun success(result: Any?) {
            successCalled = true
            successValue = result
        }

        override fun error(errorCode: String, errorMessage: String?, errorDetails: Any?) {
            this.errorCode = errorCode
            this.errorMessage = errorMessage
            this.errorDetails = errorDetails
        }

        override fun notImplemented() {
            notImplementedCalled = true
        }
    }

    // ---- 1. Channel specification & full cross-feature isolation ----

    @Test
    fun channelSpecAndIdentifiersAreCompletelyIsolated() {
        val channelSpec = MotivationalNotificationManager.buildChannelSpec()
        assertEquals("fittrack_motivational_notifications", channelSpec.id)
        assertEquals(NotificationManager.IMPORTANCE_DEFAULT, channelSpec.importance)
        assertEquals(Notification.VISIBILITY_PRIVATE, channelSpec.lockscreenVisibility)
        assertTrue(channelSpec.name.isNotBlank())
        assertTrue(channelSpec.description.isNotBlank())

        val behaviorSpec = MotivationalNotificationManager.buildBehaviorSpec(
            sdkInt = Build.VERSION_CODES.N,
            customViewsAvailable = true,
        )
        assertEquals(45001, behaviorSpec.notificationId)
        assertEquals("fittrack_motivation", behaviorSpec.groupKey)
        assertEquals(Notification.VISIBILITY_PRIVATE, behaviorSpec.visibility)
        assertEquals(Notification.VISIBILITY_PUBLIC, behaviorSpec.publicVisibility)
        assertFalse(behaviorSpec.ongoing)
        assertTrue(behaviorSpec.autoCancel)
        assertTrue(behaviorSpec.showWhen)
        assertFalse(behaviorSpec.usesChronometer)
        assertTrue(behaviorSpec.usesDecoratedCustomView)

        val contentSpec = MotivationalNotificationManager.buildContentIntentSpec(
            packageName = pkg,
            sdkInt = Build.VERSION_CODES.M,
        )
        assertEquals(45002, contentSpec.requestCode)
        assertEquals("motivation", contentSpec.destinationValue)

        val notificationIds = setOf(
            StepNotificationManager.NOTIFICATION_ID,
            HydrationNotificationManager.NOTIFICATION_ID,
            NutritionNotificationManager.BREAKFAST_NOTIFICATION_ID,
            NutritionNotificationManager.LUNCH_NOTIFICATION_ID,
            NutritionNotificationManager.DINNER_NOTIFICATION_ID,
            NutritionNotificationManager.SNACKS_NOTIFICATION_ID,
            WorkoutNotificationManager.NOTIFICATION_ID,
            MotivationalNotificationManager.NOTIFICATION_ID,
        )
        assertEquals(8, notificationIds.size)

        val channelIds = setOf(
            StepNotificationManager.CHANNEL_ID,
            HydrationNotificationManager.CHANNEL_ID,
            NutritionNotificationManager.CHANNEL_ID,
            WorkoutNotificationManager.CHANNEL_ID,
            MotivationalNotificationManager.CHANNEL_ID,
        )
        assertEquals(5, channelIds.size)

        val groupKeys = setOf(
            HydrationNotificationManager.NOTIFICATION_GROUP_KEY,
            NutritionNotificationManager.NOTIFICATION_GROUP_KEY,
            WorkoutNotificationManager.NOTIFICATION_GROUP_KEY,
            MotivationalNotificationManager.NOTIFICATION_GROUP_KEY,
        )
        assertEquals(4, groupKeys.size)

        val requestCodes = setOf(
            MotivationalNotificationManager.CONTENT_INTENT_REQUEST_CODE,
            MotivationalNotificationScheduler.ALARM_INTENT_REQUEST_CODE,
            MotivationalNotificationScheduler.ALT_ALARM_INTENT_REQUEST_CODE,
            HydrationNotificationManager.CONTENT_INTENT_REQUEST_CODE,
            HydrationNotificationManager.ALARM_INTENT_REQUEST_CODE,
            NutritionNotificationManager.BREAKFAST_CONTENT_REQUEST_CODE,
            NutritionNotificationManager.LUNCH_CONTENT_REQUEST_CODE,
            NutritionNotificationManager.DINNER_CONTENT_REQUEST_CODE,
            NutritionNotificationManager.SNACKS_CONTENT_REQUEST_CODE,
            NutritionReminderScheduler.BREAKFAST_ALARM_REQUEST_CODE,
            NutritionReminderScheduler.LUNCH_ALARM_REQUEST_CODE,
            NutritionReminderScheduler.DINNER_ALARM_REQUEST_CODE,
            NutritionReminderScheduler.SNACKS_ALARM_REQUEST_CODE,
            WorkoutNotificationManager.CONTENT_INTENT_REQUEST_CODE,
            WorkoutReminderScheduler.ALARM_INTENT_REQUEST_CODE,
            WorkoutReminderScheduler.ALT_ALARM_INTENT_REQUEST_CODE,
        )
        assertEquals(16, requestCodes.size)

        val permissionRequestCodes = setOf(
            StepPermissionManager.REQUEST_CODE_ACTIVITY_RECOGNITION,
            StepNotificationPermissionManager.REQUEST_CODE_POST_NOTIFICATIONS,
            HydrationNotificationPermissionHelper.REQUEST_CODE_POST_NOTIFICATIONS,
            NutritionNotificationPermissionHelper.REQUEST_CODE_POST_NOTIFICATIONS,
            WorkoutNotificationPermissionHelper.REQUEST_CODE_POST_NOTIFICATIONS,
            MotivationalNotificationPermissionHelper.REQUEST_CODE_POST_NOTIFICATIONS,
        )
        assertEquals(6, permissionRequestCodes.size)
        assertEquals(35043, MotivationalNotificationPermissionHelper.REQUEST_CODE_POST_NOTIFICATIONS)

        val methodChannels = setOf(
            StepSensorChannelHandler.METHOD_CHANNEL_NAME,
            StepNotificationChannelHandler.METHOD_CHANNEL_NAME,
            HydrationReminderChannelHandler.METHOD_CHANNEL_NAME,
            NutritionReminderChannelHandler.METHOD_CHANNEL_NAME,
            WorkoutReminderChannelHandler.METHOD_CHANNEL_NAME,
            MotivationalNotificationChannelHandler.METHOD_CHANNEL_NAME,
        )
        assertEquals(6, methodChannels.size)

        val prefNames = setOf(
            HydrationReminderStore.PREFERENCES_NAME,
            NutritionReminderStore.PREFERENCES_NAME,
            WorkoutReminderStore.PREFERENCES_NAME,
            MotivationalNotificationStore.PREFERENCES_NAME,
            MotivationalNotificationPermissionHelper.PREFERENCES_NAME,
            WorkoutNotificationPermissionHelper.PREFERENCES_NAME,
            "fittrack_hydration_notification_permissions",
            "fittrack_nutrition_notification_permissions",
            "fittrack_step_notification_permissions",
            "fittrack_step_permissions",
        )
        assertEquals(10, prefNames.size)
    }

    // ---- 2. Privacy-safe publicVersion & delivery timestamp ----

    @Test
    fun publicVersionIsPrivacySafeAndWhenUsesActualDeliveryTimestamp() {
        val message = MotivationalMessageCatalog.messages.first()
        val plannedSlotMs = epochMs(2026, 6, 15, 10, 0)
        val deliveredAtMs = epochMs(2026, 6, 15, 10, 4)

        val content = MotivationalNotificationContent.fromMessage(
            message = message,
            scheduledEpochMs = plannedSlotMs,
            deliveredAtEpochMs = deliveredAtMs,
        )

        assertEquals(deliveredAtMs, MotivationalNotificationManager.resolveDeliveryWhenEpochMs(content))
        assertNotEquals(
            plannedSlotMs,
            MotivationalNotificationManager.resolveDeliveryWhenEpochMs(content),
        )
        assertFalse(content.publicTitle.contains(message.title))
        assertFalse(content.publicBody.contains(message.body))
        assertFalse(content.publicBody.contains(message.category.label))
        message.habitTip?.let { tip ->
            assertFalse(content.publicBody.contains(tip))
        }

        // If deliveredAtEpochMs is absent, never substitute scheduledEpochMs.
        val missingDelivered = content.copy(deliveredAtEpochMs = null)
        assertNull(MotivationalNotificationManager.resolveDeliveryWhenEpochMs(missingDelivered))
    }

    // ---- 3. DecoratedCustomViewStyle + BigTextStyle fallback ----

    @Test
    fun postAttemptUsesCustomDecoratedOnApi24PlusAndFallsBackToBigText() {
        val message = MotivationalMessageCatalog.messages.first()
        val content = MotivationalNotificationContent.fromMessage(
            message = message,
            scheduledEpochMs = epochMs(2026, 6, 15, 9, 0),
        )
        val clockMs = epochMs(2026, 6, 15, 9, 2)

        // API 24+ normal success path
        var customCalls = 0
        var fallbackCalls = 0
        val customOutcome = executeMotivationPostAttempt(
            supportsDecoratedCustomView = true,
            content = content,
            clockMs = { clockMs },
            attemptCustomPost = { resolved ->
                customCalls += 1
                assertEquals(clockMs, resolved.deliveredAtEpochMs)
            },
            attemptFallbackPost = { fallbackCalls += 1 },
        )
        assertTrue(customOutcome.posted)
        assertEquals(MotivationalBackendPostMode.CUSTOM_DECORATED, customOutcome.mode)
        assertEquals(clockMs, customOutcome.postedAtEpochMs)
        assertEquals(1, customCalls)
        assertEquals(0, fallbackCalls)

        // API 24+ RemoteViews failure -> automatic BigTextStyle fallback
        fallbackCalls = 0
        val fallbackOnError = executeMotivationPostAttempt(
            supportsDecoratedCustomView = true,
            content = content,
            clockMs = { clockMs },
            attemptCustomPost = { throw IllegalStateException("RemoteViews inflation error") },
            attemptFallbackPost = { resolved ->
                fallbackCalls += 1
                assertEquals(clockMs, resolved.deliveredAtEpochMs)
            },
        )
        assertTrue(fallbackOnError.posted)
        assertEquals(MotivationalBackendPostMode.BIG_TEXT_FALLBACK, fallbackOnError.mode)
        assertEquals(1, fallbackCalls)

        // API < 24 -> BigTextStyle directly
        customCalls = 0
        fallbackCalls = 0
        val preNougat = executeMotivationPostAttempt(
            supportsDecoratedCustomView = false,
            content = content,
            clockMs = { clockMs },
            attemptCustomPost = { customCalls += 1 },
            attemptFallbackPost = { fallbackCalls += 1 },
        )
        assertTrue(preNougat.posted)
        assertEquals(MotivationalBackendPostMode.BIG_TEXT_FALLBACK, preNougat.mode)
        assertEquals(0, customCalls)
        assertEquals(1, fallbackCalls)

        // SecurityException on custom post -> permissionDenied without fallback retry
        fallbackCalls = 0
        val securityFailure = executeMotivationPostAttempt(
            supportsDecoratedCustomView = true,
            content = content,
            clockMs = { clockMs },
            attemptCustomPost = { throw SecurityException("POST_NOTIFICATIONS denied") },
            attemptFallbackPost = { fallbackCalls += 1 },
        )
        assertFalse(securityFailure.posted)
        assertTrue(securityFailure.permissionDenied)
        assertEquals(MotivationalBackendPostMode.FAILED, securityFailure.mode)
        assertEquals(0, fallbackCalls)
    }

    @Test
    fun notificationManagerPostsCancelOnly45001AndRecoversMissingChannel() {
        val backend = FakeNotificationBackend(
            channelState = MotivationalChannelState.MISSING,
            ensureChannelCreatesMissing = true,
        )
        val deliveredAt = epochMs(2026, 6, 15, 11, 3)
        val manager = MotivationalNotificationManager(
            backend = backend,
            clockMs = { deliveredAt },
        )
        val message = MotivationalMessageCatalog.messages.first()
        val result = manager.showMessage(
            message = message,
            scheduledEpochMs = epochMs(2026, 6, 15, 11, 0),
        )

        assertTrue(result.posted)
        assertFalse(result.permissionDenied)
        assertEquals(1, backend.ensureChannelCalls)
        assertEquals(listOf(45001), backend.postedIds)
        assertEquals(deliveredAt, backend.postedContents.single().deliveredAtEpochMs)
        assertTrue(manager.cancel())
        assertEquals(listOf(45001), backend.cancelledIds)
    }

    // ---- 4. Permission helper isolation ----

    @Test
    fun permissionHelperUses35043AndIgnoresOtherRequestCodes() {
        val gateway = FakePermissionGateway(
            sdkIntValue = Build.VERSION_CODES.TIRAMISU,
            postNotificationsGranted = false,
        )
        val helper = MotivationalNotificationPermissionHelper(gateway)

        var requestedCode = -1
        val host = object : MotivationalPermissionHost {
            override fun shouldShowRequestPermissionRationale(): Boolean = false
            override fun requestPostNotifications(requestCode: Int) {
                requestedCode = requestCode
            }
        }

        var received: MotivationalNotificationPermissionSnapshot? = null
        helper.requestPermissionWithHost(host) { snapshot ->
            received = snapshot
        }
        assertEquals(35043, requestedCode)
        assertTrue(helper.hasPendingRequest())

        // Wrong request code (e.g., Workout 34043) must be ignored.
        assertFalse(
            helper.onRequestPermissionsResultWithHost(
                host = host,
                requestCode = WorkoutNotificationPermissionHelper.REQUEST_CODE_POST_NOTIFICATIONS,
                permissions = emptyArray(),
                grantResults = intArrayOf(PackageManager.PERMISSION_GRANTED),
            ),
        )
        assertNull(received)
        assertTrue(helper.hasPendingRequest())

        // Matching request code with denial transitions to permanently_denied when rationale=false.
        assertTrue(
            helper.onRequestPermissionsResultWithHost(
                host = host,
                requestCode = 35043,
                permissions = emptyArray(),
                grantResults = intArrayOf(PackageManager.PERMISSION_DENIED),
            ),
        )
        assertNotNull(received)
        assertEquals(
            MotivationalNotificationPermissionHelper.STATUS_PERMANENTLY_DENIED,
            received?.status,
        )
        assertFalse(received?.canShowNotification ?: true)
        assertEquals(MotivationIdentifiers.CHANNEL_ID, gateway.lastRequestedChannelId)
    }

    // ---- 5. Alarm replacement preserves existing valid alarm ----

    @Test
    fun alarmBackendRotatesSlotsAndPreservesExistingValidAlarmOnFailure() {
        val gateway = FakeAlarmGateway()
        val backend = AndroidMotivationalAlarmBackend(gateway, sdkInt = Build.VERSION_CODES.M)

        val spec1 = MotivationalNotificationScheduler.buildAlarmIntentSpec(
            packageName = pkg,
            ownerUserId = ownerA,
            scheduleRevision = 1L,
            scheduledDateKey = "2026-06-15",
            plannedTriggerEpochMs = epochMs(2026, 6, 15, 10, 0),
        )
        val first = backend.scheduleSingleAlarm(spec1)
        assertTrue(first.scheduled)
        assertEquals(45003, first.assignedRequestCode)
        assertEquals(setOf(45003), gateway.scheduled.keys)

        // Replacement succeeds -> rotates to 45004 and retires 45003.
        val spec2 = spec1.copy(
            scheduleRevision = 2L,
            plannedTriggerEpochMs = epochMs(2026, 6, 15, 13, 0),
        )
        val second = backend.scheduleSingleAlarm(spec2)
        assertTrue(second.scheduled)
        assertEquals(45004, second.assignedRequestCode)
        assertEquals(setOf(45004), gateway.scheduled.keys)

        // Replacement fails -> existing valid alarm on 45004 remains intact.
        gateway.failSchedule = true
        val spec3 = spec1.copy(
            scheduleRevision = 3L,
            plannedTriggerEpochMs = epochMs(2026, 6, 15, 16, 0),
        )
        val third = backend.scheduleSingleAlarm(spec3)
        assertFalse(third.scheduled)
        assertEquals(setOf(45004), gateway.scheduled.keys)
        assertEquals(spec2.plannedTriggerEpochMs, gateway.scheduled[45004]?.first)
    }

    // ---- 6. Alarm delivery, history recording, and suppression ----

    @Test
    fun alarmDeliveryRecordsHistoryOnlyAfterSuccessfulPostAndAdvancesOnFailure() {
        val storage = InMemoryMotivationalStorage()
        val store = MotivationalNotificationStore(storage)
        store.activateOwner(ownerA)
        val settings = MotivationalNotificationSettings(
            enabled = true,
            startMinuteOfDay = 9 * 60,
            endMinuteOfDay = 18 * 60,
            notificationsPerDay = 2,
            minSpacingMinutes = 90,
            scheduleRevision = 1L,
        )
        store.saveOwnerSettings(ownerA, settings)

        val alarmBackend = FakeAlarmBackend()
        val startMs = epochMs(2026, 6, 15, 8, 0)
        val scheduler = MotivationalNotificationScheduler(
            packageName = pkg,
            store = store,
            alarmBackend = alarmBackend,
            clockMs = { startMs },
            timeZoneProvider = { utc },
            randomProvider = { Random(42) },
        )
        val syncResult = scheduler.syncSchedule(nowEpochMs = startMs, timeZone = utc, random = Random(42))
        assertEquals(MotivationalScheduleSyncStatus.SCHEDULED, syncResult.status)
        val slots = store.readActiveState().runtimeState.dailySlots?.slotEpochMsList.orEmpty()
        assertEquals(2, slots.size)
        val slot1 = slots[0]
        val slot2 = slots[1]

        // Failure on slot 1: history MUST NOT be recorded, but scheduler advances to slot 2.
        val failingNotifBackend = FakeNotificationBackend(
            postOutcome = MotivationalBackendPostOutcome(
                posted = false,
                mode = MotivationalBackendPostMode.FAILED,
                permissionDenied = true,
                errorCategory = "security_exception",
            ),
        )
        val failNow = slot1 + 60_000L
        val failingCoordinator = MotivationalAlarmDeliveryCoordinator(
            store = store,
            scheduler = MotivationalNotificationScheduler(
                packageName = pkg,
                store = store,
                alarmBackend = alarmBackend,
                clockMs = { failNow },
                timeZoneProvider = { utc },
                randomProvider = { Random(42) },
            ),
            notificationManager = MotivationalNotificationManager(failingNotifBackend, clockMs = { failNow }),
            clockMs = { failNow },
            timeZoneProvider = { utc },
            randomProvider = { Random(42) },
        )
        val failedResult = failingCoordinator.handleAlarm(
            MotivationalAlarmPayload(
                action = MotivationalNotificationScheduler.ACTION_MOTIVATION_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = 1L,
                scheduledDateKey = "2026-06-15",
                plannedTriggerEpochMs = slot1,
            ),
        )
        assertTrue(failedResult.handled)
        assertFalse(failedResult.deliveredNotification)
        assertTrue(failedResult.permissionDenied)
        assertNull(failedResult.deliveredMessageId)
        val stateAfterFail = store.readActiveState().runtimeState
        assertTrue(stateAfterFail.recentMessageIds.isEmpty())
        assertNull(stateAfterFail.lastDeliveredCategory)
        assertNull(stateAfterFail.lastFiredSlotEpochMs)
        assertEquals(slot2, alarmBackend.activeSpec?.plannedTriggerEpochMs)

        // Success on slot 2: history MUST be recorded atomically with message ID and category.
        val okNotifBackend = FakeNotificationBackend()
        val okNow = slot2 + 120_000L
        val okCoordinator = MotivationalAlarmDeliveryCoordinator(
            store = store,
            scheduler = MotivationalNotificationScheduler(
                packageName = pkg,
                store = store,
                alarmBackend = alarmBackend,
                clockMs = { okNow },
                timeZoneProvider = { utc },
                randomProvider = { Random(42) },
            ),
            notificationManager = MotivationalNotificationManager(okNotifBackend, clockMs = { okNow }),
            clockMs = { okNow },
            timeZoneProvider = { utc },
            randomProvider = { Random(42) },
        )
        val okResult = okCoordinator.handleAlarm(
            MotivationalAlarmPayload(
                action = MotivationalNotificationScheduler.ACTION_MOTIVATION_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = 1L,
                scheduledDateKey = "2026-06-15",
                plannedTriggerEpochMs = slot2,
            ),
        )
        assertTrue(okResult.handled)
        assertTrue(okResult.deliveredNotification)
        assertNotNull(okResult.deliveredMessageId)
        val stateAfterSuccess = store.readActiveState().runtimeState
        assertEquals(listOf(okResult.deliveredMessageId), stateAfterSuccess.recentMessageIds)
        assertEquals("2026-06-15", stateAfterSuccess.lastDeliveredDateKey)
        assertEquals(slot2, stateAfterSuccess.lastFiredSlotEpochMs)
        assertEquals(
            MotivationalMessageCatalog.byId(okResult.deliveredMessageId)?.category,
            stateAfterSuccess.lastDeliveredCategory,
        )
        assertEquals(okNow, okNotifBackend.postedContents.single().deliveredAtEpochMs)
        assertEquals(slot2, okNotifBackend.postedContents.single().scheduledEpochMs)
    }

    @Test
    fun alarmSuppressesOwnerMismatchRevisionMismatchDuplicateAndExpiredSlots() {
        val storage = InMemoryMotivationalStorage()
        val store = MotivationalNotificationStore(storage)
        store.activateOwner(ownerA)
        store.saveOwnerSettings(
            ownerA,
            MotivationalNotificationSettings(
                enabled = true,
                startMinuteOfDay = 9 * 60,
                endMinuteOfDay = 18 * 60,
                notificationsPerDay = 2,
                minSpacingMinutes = 90,
                scheduleRevision = 2L,
            ),
        )
        val alarmBackend = FakeAlarmBackend()
        val morningMs = epochMs(2026, 6, 15, 8, 0)
        val scheduler = MotivationalNotificationScheduler(
            packageName = pkg,
            store = store,
            alarmBackend = alarmBackend,
            clockMs = { morningMs },
            timeZoneProvider = { utc },
            randomProvider = { Random(7) },
        )
        scheduler.syncSchedule(nowEpochMs = morningMs, timeZone = utc, random = Random(7))
        val slot = checkNotNull(store.readActiveState().runtimeState.dailySlots?.slotEpochMsList?.firstOrNull())

        val notifBackend = FakeNotificationBackend()
        var nowMs = slot + 1000L
        val coordinator = MotivationalAlarmDeliveryCoordinator(
            store = store,
            scheduler = MotivationalNotificationScheduler(
                packageName = pkg,
                store = store,
                alarmBackend = alarmBackend,
                clockMs = { nowMs },
                timeZoneProvider = { utc },
                randomProvider = { Random(7) },
            ),
            notificationManager = MotivationalNotificationManager(notifBackend, clockMs = { nowMs }),
            clockMs = { nowMs },
            timeZoneProvider = { utc },
            randomProvider = { Random(7) },
        )

        // Wrong action -> unhandled
        val wrongAction = coordinator.handleAlarm(
            MotivationalAlarmPayload("other.action", ownerA, 2L, "2026-06-15", slot),
        )
        assertFalse(wrongAction.handled)
        assertTrue(notifBackend.postedContents.isEmpty())

        // Owner mismatch -> suppressed without disturbing active owner's alarm
        val ownerMismatch = coordinator.handleAlarm(
            MotivationalAlarmPayload(
                MotivationalNotificationScheduler.ACTION_MOTIVATION_ALARM,
                ownerB,
                2L,
                "2026-06-15",
                slot,
            ),
        )
        assertTrue(ownerMismatch.handled)
        assertEquals(MotivationalTriggerOutcome.SUPPRESS_OWNER_MISMATCH, ownerMismatch.outcome)
        assertNotNull(alarmBackend.activeSpec)

        // Revision mismatch -> suppressed
        val revisionMismatch = coordinator.handleAlarm(
            MotivationalAlarmPayload(
                MotivationalNotificationScheduler.ACTION_MOTIVATION_ALARM,
                ownerA,
                1L,
                "2026-06-15",
                slot,
            ),
        )
        assertEquals(MotivationalTriggerOutcome.SUPPRESS_STALE_REVISION, revisionMismatch.outcome)

        // Expired slot (> 15m late) -> suppressed
        nowMs = slot + MotivationalNotificationPlanner.DEFAULT_LATE_GRACE_WINDOW_MS + 1000L
        val expired = coordinator.handleAlarm(
            MotivationalAlarmPayload(
                MotivationalNotificationScheduler.ACTION_MOTIVATION_ALARM,
                ownerA,
                2L,
                "2026-06-15",
                slot,
            ),
        )
        assertEquals(MotivationalTriggerOutcome.SUPPRESS_EXPIRED_SLOT, expired.outcome)

        // Duplicate slot -> suppressed
        store.recordSlotDelivered(
            ownerUserId = ownerA,
            firedDateKey = "2026-06-15",
            firedSlotEpochMs = slot,
            deliveredMessageId = MotivationalMessageCatalog.messages.first().id,
            deliveredCategory = MotivationalMessageCatalog.messages.first().category,
            nextPlannedTriggerEpochMs = slot,
            lastScheduledRevision = 2L,
        )
        nowMs = slot + 1000L
        val duplicate = coordinator.handleAlarm(
            MotivationalAlarmPayload(
                MotivationalNotificationScheduler.ACTION_MOTIVATION_ALARM,
                ownerA,
                2L,
                "2026-06-15",
                slot,
            ),
        )
        assertEquals(MotivationalTriggerOutcome.SUPPRESS_DUPLICATE_SLOT, duplicate.outcome)
        assertTrue(notifBackend.postedContents.isEmpty())
    }

    // ---- 7. Receiver async dispatch safety ----

    @Test
    fun asyncDispatchFinishesPendingResultOnceEvenOnErrorsOrRejection() {
        val finishCount = AtomicInteger(0)
        val throwingExecutor = Executor { runnable -> runnable.run() }
        dispatchMotivationalAlarmAsync(
            pendingResult = MotivationalPendingResult { finishCount.incrementAndGet() },
            executor = throwingExecutor,
            work = { throw IllegalStateException("boom") },
        )
        assertEquals(1, finishCount.get())

        val rejectedFinishCount = AtomicInteger(0)
        val rejectingExecutor = Executor { throw RejectedExecutionException("full") }
        dispatchMotivationalAlarmAsync(
            pendingResult = MotivationalPendingResult { rejectedFinishCount.incrementAndGet() },
            executor = rejectingExecutor,
            work = {},
        )
        assertEquals(1, rejectedFinishCount.get())
    }

    // ---- 8. System broadcast recovery ----

    @Test
    fun systemReceiverHandlesSupportedBroadcastsAndReusesPersistedDailySlots() {
        val storage = InMemoryMotivationalStorage()
        val store = MotivationalNotificationStore(storage)
        store.activateOwner(ownerA)
        store.saveOwnerSettings(
            ownerA,
            MotivationalNotificationSettings(
                enabled = true,
                startMinuteOfDay = 9 * 60,
                endMinuteOfDay = 18 * 60,
                notificationsPerDay = 3,
                minSpacingMinutes = 90,
                scheduleRevision = 1L,
            ),
        )
        val alarmBackend = FakeAlarmBackend()
        val startMs = epochMs(2026, 6, 15, 8, 0)
        val scheduler = MotivationalNotificationScheduler(
            packageName = pkg,
            store = store,
            alarmBackend = alarmBackend,
            clockMs = { startMs },
            timeZoneProvider = { utc },
            randomProvider = { Random(99) },
        )
        scheduler.syncSchedule(nowEpochMs = startMs, timeZone = utc, random = Random(99))
        val originalSlots = store.readActiveState().runtimeState.dailySlots?.slotEpochMsList.orEmpty()
        assertEquals(3, originalSlots.size)

        // Simulate backward clock jump where a future lastFiredSlotEpochMs exists.
        store.recordSlotDelivered(
            ownerUserId = ownerA,
            firedDateKey = "2026-06-15",
            firedSlotEpochMs = originalSlots[2],
            deliveredMessageId = MotivationalMessageCatalog.messages.first().id,
            deliveredCategory = MotivationalMessageCatalog.messages.first().category,
            nextPlannedTriggerEpochMs = null,
            lastScheduledRevision = 1L,
        )

        val coordinator = MotivationalSystemEventCoordinator(
            store = store,
            scheduler = scheduler,
            clockMs = { startMs },
            timeZoneProvider = { utc },
            randomProvider = { Random(123) },
        )

        // Unsupported action ignored.
        assertFalse(coordinator.handleAction("unknown.ACTION").handled)

        // BOOT_COMPLETED reuses exact persisted daily slots.
        val bootResult = coordinator.handleAction(Intent.ACTION_BOOT_COMPLETED)
        assertTrue(bootResult.handled)
        assertEquals(
            originalSlots,
            store.readActiveState().runtimeState.dailySlots?.slotEpochMsList,
        )

        // TIME_SET clears future lastFiredSlotEpochMs and restores first valid future slot.
        val timeSetResult = coordinator.handleAction(Intent.ACTION_TIME_CHANGED)
        assertTrue(timeSetResult.handled)
        assertNull(store.readActiveState().runtimeState.lastFiredSlotEpochMs)
        assertEquals(originalSlots[0], alarmBackend.activeSpec?.plannedTriggerEpochMs)

        // TIMEZONE_CHANGED recalculates slots cleanly for new timezone.
        val tzCoordinator = MotivationalSystemEventCoordinator(
            store = store,
            scheduler = MotivationalNotificationScheduler(
                packageName = pkg,
                store = store,
                alarmBackend = alarmBackend,
                clockMs = { startMs },
                timeZoneProvider = { newYork },
                randomProvider = { Random(123) },
            ),
            clockMs = { startMs },
            timeZoneProvider = { newYork },
            randomProvider = { Random(123) },
        )
        val tzResult = tzCoordinator.handleAction(Intent.ACTION_TIMEZONE_CHANGED)
        assertTrue(tzResult.handled)
        assertEquals(newYork.id, store.readActiveState().runtimeState.dailySlots?.timeZoneId)
    }

    // ---- 9. MethodChannel bridge ----

    @Test
    fun channelHandlerSupportsLifecycleSettingsValidationAndDestinationRouting() {
        val storage = InMemoryMotivationalStorage()
        val store = MotivationalNotificationStore(storage)
        val alarmBackend = FakeAlarmBackend()
        val notifBackend = FakeNotificationBackend()
        val permGateway = FakePermissionGateway(postNotificationsGranted = true)
        val nowMs = epochMs(2026, 6, 15, 8, 0)

        val handler = MotivationalNotificationChannelHandler(
            activity = null,
            store = store,
            notificationManager = MotivationalNotificationManager(notifBackend, clockMs = { nowMs }),
            permissionHelper = MotivationalNotificationPermissionHelper(permGateway),
            scheduler = MotivationalNotificationScheduler(
                packageName = pkg,
                store = store,
                alarmBackend = alarmBackend,
                clockMs = { nowMs },
                timeZoneProvider = { utc },
                randomProvider = { Random(11) },
            ),
            clockMs = { nowMs },
            timeZoneProvider = { utc },
            randomProvider = { Random(11) },
            mainThreadDispatcher = { it.run() },
        )

        // activateOwner
        val activateRes = RecordingMethodResult()
        handler.onMethodCall(
            MethodCall("activateOwner", mapOf("ownerUserId" to ownerA)),
            activateRes,
        )
        assertTrue(activateRes.successCalled)
        assertEquals(ownerA, store.readActiveState().activeOwnerUserId)

        // saveSettings invalid count for narrow window -> rejected
        val invalidRes = RecordingMethodResult()
        handler.onMethodCall(
            MethodCall(
                "saveSettings",
                mapOf(
                    "ownerUserId" to ownerA,
                    "enabled" to true,
                    "startMinuteOfDay" to 9 * 60,
                    "endMinuteOfDay" to 10 * 60, // 60 min -> max 1 with 90 min spacing
                    "notificationsPerDay" to 3,
                ),
            ),
            invalidRes,
        )
        assertEquals(MotivationalNotificationChannelHandler.ERROR_INVALID_SETTINGS, invalidRes.errorCode)

        // saveSettings valid -> enables and schedules alarm
        val saveRes = RecordingMethodResult()
        handler.onMethodCall(
            MethodCall(
                "saveSettings",
                mapOf(
                    "ownerUserId" to ownerA,
                    "enabled" to true,
                    "startMinuteOfDay" to 9 * 60,
                    "endMinuteOfDay" to 18 * 60,
                    "notificationsPerDay" to 3,
                    "minSpacingMinutes" to 90,
                ),
            ),
            saveRes,
        )
        assertTrue(saveRes.successCalled)
        assertNotNull(alarmBackend.activeSpec)
        val saveMap = saveRes.successValue as Map<*, *>
        assertEquals("scheduled", saveMap["scheduleStatus"])

        // getState for wrong owner -> error
        val mismatchRes = RecordingMethodResult()
        handler.onMethodCall(
            MethodCall("getState", mapOf("ownerUserId" to ownerB)),
            mismatchRes,
        )
        assertEquals(MotivationalNotificationChannelHandler.ERROR_OWNER_MISMATCH, mismatchRes.errorCode)

        // openNotificationSettings delegates to gateway
        val openRes = RecordingMethodResult()
        handler.onMethodCall(MethodCall("openNotificationSettings", null), openRes)
        assertEquals(true, openRes.successValue)
        assertEquals(1, permGateway.openSettingsCalls)

        // Destination consumption
        assertTrue(handler.dispatchNewDestination("motivation"))
        val destRes = RecordingMethodResult()
        handler.onMethodCall(MethodCall("consumePendingDestination", null), destRes)
        assertEquals(mapOf("destination" to "motivation"), destRes.successValue)

        // Second consume returns null
        val destRes2 = RecordingMethodResult()
        handler.onMethodCall(MethodCall("consumePendingDestination", null), destRes2)
        assertNull(destRes2.successValue)

        // signOut cancels alarm and clears active owner without deleting dormant settings
        val signOutRes = RecordingMethodResult()
        handler.onMethodCall(MethodCall("signOut", null), signOutRes)
        assertTrue(signOutRes.successCalled)
        assertNull(store.readActiveState().activeOwnerUserId)
        assertNull(alarmBackend.activeSpec)
        assertTrue(store.readOwnerSettings(ownerA).value?.enabled == true)
    }

    // ---- 10. Failed replacement runtime markers & scheduling_failed payload ----

    @Test
    fun schedulerPreservesRuntimeMarkersWhenExistingAlarmRemainsAndClearsOtherwise() {
        val storage = InMemoryMotivationalStorage()
        val store = MotivationalNotificationStore(storage)
        store.activateOwner(ownerA)
        val initialSettings = MotivationalNotificationSettings(
            enabled = true,
            startMinuteOfDay = 9 * 60,
            endMinuteOfDay = 18 * 60,
            notificationsPerDay = 3,
            minSpacingMinutes = 90,
            scheduleRevision = 1L,
        )
        store.saveOwnerSettings(ownerA, initialSettings)

        val alarmBackend = FakeAlarmBackend()
        val nowMs = epochMs(2026, 6, 15, 8, 0)
        val scheduler = MotivationalNotificationScheduler(
            packageName = pkg,
            store = store,
            alarmBackend = alarmBackend,
            clockMs = { nowMs },
            timeZoneProvider = { utc },
            randomProvider = { Random(17) },
        )

        val firstSync = scheduler.syncSchedule(nowEpochMs = nowMs, timeZone = utc, random = Random(17))
        assertEquals(MotivationalScheduleSyncStatus.SCHEDULED, firstSync.status)
        val originalTrigger = checkNotNull(store.readActiveState().runtimeState.nextPlannedTriggerEpochMs)
        assertEquals(1L, store.readActiveState().runtimeState.lastScheduledRevision)

        // Update revision and fail replacement while the previous valid alarm remains registered.
        store.saveOwnerSettings(ownerA, initialSettings.copy(scheduleRevision = 2L))
        alarmBackend.failSchedule = true
        val failedWhileAlarmExists = scheduler.syncSchedule(
            nowEpochMs = nowMs,
            timeZone = utc,
            forceReschedule = true,
            random = Random(19),
        )
        assertEquals(MotivationalScheduleSyncStatus.SCHEDULE_FAILED, failedWhileAlarmExists.status)
        val stateAfterRetainedAlarm = store.readActiveState().runtimeState
        assertEquals(originalTrigger, stateAfterRetainedAlarm.nextPlannedTriggerEpochMs)
        assertEquals(1L, stateAfterRetainedAlarm.lastScheduledRevision)

        // When no pending alarm remains, failed replacement clears stale runtime markers.
        alarmBackend.activeSpec = null
        val failedWithoutAlarm = scheduler.syncSchedule(
            nowEpochMs = nowMs,
            timeZone = utc,
            forceReschedule = true,
            random = Random(19),
        )
        assertEquals(MotivationalScheduleSyncStatus.SCHEDULE_FAILED, failedWithoutAlarm.status)
        val stateAfterClearedAlarm = store.readActiveState().runtimeState
        assertNull(stateAfterClearedAlarm.nextPlannedTriggerEpochMs)
        assertNull(stateAfterClearedAlarm.lastScheduledRevision)
    }

    @Test
    fun channelHandlerReturnsSchedulingFailedWithEmbeddedPersistedState() {
        val storage = InMemoryMotivationalStorage()
        val store = MotivationalNotificationStore(storage)
        val alarmBackend = FakeAlarmBackend(failSchedule = true)
        val notifBackend = FakeNotificationBackend()
        val permGateway = FakePermissionGateway(postNotificationsGranted = true)
        val nowMs = epochMs(2026, 6, 15, 8, 0)

        val handler = MotivationalNotificationChannelHandler(
            activity = null,
            store = store,
            notificationManager = MotivationalNotificationManager(notifBackend, clockMs = { nowMs }),
            permissionHelper = MotivationalNotificationPermissionHelper(permGateway),
            scheduler = MotivationalNotificationScheduler(
                packageName = pkg,
                store = store,
                alarmBackend = alarmBackend,
                clockMs = { nowMs },
                timeZoneProvider = { utc },
                randomProvider = { Random(23) },
            ),
            clockMs = { nowMs },
            timeZoneProvider = { utc },
            randomProvider = { Random(23) },
            mainThreadDispatcher = { it.run() },
        )

        val activateRes = RecordingMethodResult()
        handler.onMethodCall(
            MethodCall("activateOwner", mapOf("ownerUserId" to ownerA)),
            activateRes,
        )
        assertTrue(activateRes.successCalled)

        val saveRes = RecordingMethodResult()
        handler.onMethodCall(
            MethodCall(
                "saveSettings",
                mapOf(
                    "ownerUserId" to ownerA,
                    "enabled" to true,
                    "startMinuteOfDay" to 9 * 60,
                    "endMinuteOfDay" to 18 * 60,
                    "notificationsPerDay" to 4,
                    "minSpacingMinutes" to 90,
                ),
            ),
            saveRes,
        )
        assertEquals(MotivationalNotificationChannelHandler.ERROR_SCHEDULING_FAILED, saveRes.errorCode)
        val details = saveRes.errorDetails as Map<*, *>
        assertEquals(false, details["ok"])
        assertEquals(true, details["isSchemaSupported"])
        assertEquals(true, details["hasActiveOwner"])
        assertEquals(ownerA, details["activeOwnerUserId"])
        assertEquals("schedule_failed", details["scheduleStatus"])
        val embeddedSettings = details["settings"] as Map<*, *>
        assertEquals(true, embeddedSettings["enabled"])
        assertEquals(4, embeddedSettings["notificationsPerDay"])
    }
}
