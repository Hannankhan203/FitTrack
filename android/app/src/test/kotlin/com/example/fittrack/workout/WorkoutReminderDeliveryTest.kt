package com.example.fittrack.workout

import android.app.Activity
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
import com.example.fittrack.steps.StepBootRestoreStore
import com.example.fittrack.steps.StepConnectivityChannelHandler
import com.example.fittrack.steps.StepNotificationChannelHandler
import com.example.fittrack.steps.StepNotificationManager
import com.example.fittrack.steps.StepNotificationPermissionManager
import com.example.fittrack.steps.StepPermissionManager
import com.example.fittrack.steps.StepSensorChannelHandler
import java.util.Calendar
import java.util.GregorianCalendar
import java.util.Locale
import java.util.TimeZone
import java.util.concurrent.Executor
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.atomic.AtomicInteger
import kotlin.random.Random
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class WorkoutReminderDeliveryTest {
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

    private class InMemoryWorkoutStorage : WorkoutPreferenceStorage {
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
        override fun edit(block: (WorkoutPreferenceEditor) -> Unit): Boolean {
            val staged = LinkedHashMap(values)
            block(
                object : WorkoutPreferenceEditor {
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
        val spec: WorkoutAlarmIntentSpec,
        private val owner: FakeAlarmGateway,
    ) : WorkoutAlarmToken {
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
    ) : WorkoutPlatformAlarmGateway {
        val tokens = linkedMapOf<Int, FakeAlarmToken>()
        val scheduled = linkedMapOf<Int, Pair<Long, FakeAlarmToken>>()
        val scheduleCallOrder = mutableListOf<Int>()
        val cancelCallOrder = mutableListOf<Int>()

        override fun hasAlarmManager(): Boolean = alarmManagerAvailable

        override fun findBroadcastToken(
            packageName: String,
            requestCode: Int,
            flags: Int,
        ): WorkoutAlarmToken? = tokens[requestCode]

        override fun createBroadcastToken(
            spec: WorkoutAlarmIntentSpec,
            requestCode: Int,
        ): WorkoutAlarmToken {
            val token = FakeAlarmToken(requestCode, spec, this)
            tokens[requestCode] = token
            return token
        }

        override fun setAndAllowWhileIdleOrSet(
            triggerAtMillis: Long,
            token: WorkoutAlarmToken,
        ) {
            if (failSchedule) {
                throw RuntimeException("AlarmManager rejected alarm.")
            }
            val fake = token as FakeAlarmToken
            scheduled[fake.requestCode] = triggerAtMillis to fake
            scheduleCallOrder.add(fake.requestCode)
        }

        override fun cancelAlarmAndToken(token: WorkoutAlarmToken) {
            val fake = token as FakeAlarmToken
            cancelCallOrder.add(fake.requestCode)
            fake.cancel()
        }
    }

    private class FakeNotificationBackend(
        var notificationsEnabled: Boolean = true,
        var channelState: WorkoutChannelState = WorkoutChannelState.ENABLED,
        var permissionAllowed: Boolean = true,
        var throwOnPost: Boolean = false,
    ) : WorkoutNotificationBackend {
        val posted = mutableListOf<Pair<Int, WorkoutNotificationContent>>()
        var cancelCount: Int = 0
        var ensureChannelCount: Int = 0

        override fun ensureChannel() {
            ensureChannelCount += 1
            if (channelState == WorkoutChannelState.MISSING) {
                channelState = WorkoutChannelState.ENABLED
            }
        }

        override fun areNotificationsEnabled(): Boolean = notificationsEnabled

        override fun checkChannelState(): WorkoutChannelState = channelState

        override fun checkAccessIssue(): WorkoutNotificationAccessIssue? = when {
            !notificationsEnabled -> WorkoutNotificationAccessIssue.APP_NOTIFICATIONS_DISABLED
            channelState == WorkoutChannelState.DISABLED -> WorkoutNotificationAccessIssue.CHANNEL_DISABLED
            channelState == WorkoutChannelState.MISSING -> WorkoutNotificationAccessIssue.CHANNEL_MISSING
            channelState == WorkoutChannelState.ERROR -> WorkoutNotificationAccessIssue.CHANNEL_CHECK_FAILED
            !permissionAllowed -> WorkoutNotificationAccessIssue.POST_NOTIFICATIONS_DENIED
            else -> null
        }

        override fun postWorkoutNotification(
            notificationId: Int,
            content: WorkoutNotificationContent,
        ): WorkoutNotificationPostResult {
            if (throwOnPost) {
                throw RuntimeException("NotificationManager failure")
            }
            posted.add(notificationId to content)
            return WorkoutNotificationPostResult(
                posted = true,
                permissionDenied = false,
                postedAtEpochMs = content.deliveredAtEpochMs,
            )
        }

        override fun cancelNotification(notificationId: Int): Boolean {
            cancelCount += 1
            return true
        }
    }

    private class FakePermissionGateway(
        var sdk: Int = Build.VERSION_CODES.TIRAMISU,
        var managerAvailable: Boolean = true,
        var appNotificationsEnabled: Boolean = true,
        var channelState: WorkoutChannelState = WorkoutChannelState.ENABLED,
        var runtimeGranted: Boolean = false,
        var requestedBefore: Boolean = false,
    ) : WorkoutPermissionPlatformGateway {
        override fun sdkInt(): Int = sdk
        override fun hasNotificationManager(): Boolean = managerAvailable
        override fun areNotificationsEnabled(): Boolean = appNotificationsEnabled
        override fun isChannelEnabled(channelId: String): Boolean =
            channelState == WorkoutChannelState.ENABLED
        override fun checkChannelState(channelId: String): WorkoutChannelState = channelState
        override fun isPostNotificationsGranted(): Boolean = runtimeGranted
        override fun hasRequestedPermissionBefore(): Boolean = requestedBefore
        override fun markPermissionRequested() {
            requestedBefore = true
        }
        override fun shouldShowRequestPermissionRationale(activity: Activity): Boolean = false
        override fun requestPostNotifications(activity: Activity, requestCode: Int) = Unit
        override fun openAppNotificationSettings(activity: Activity?): Boolean = true
    }

    private class FakePermissionHost(
        var showRationale: Boolean = false,
        var onRequest: ((Int) -> Unit)? = null,
    ) : WorkoutPermissionHost {
        var lastRequestCode: Int? = null
        override fun shouldShowRequestPermissionRationale(): Boolean = showRationale
        override fun requestPostNotifications(requestCode: Int) {
            lastRequestCode = requestCode
            onRequest?.invoke(requestCode)
        }
    }

    private fun baseSettings(
        weekdays: Set<Int> = setOf(WorkoutIdentifiers.ISO_MONDAY, WorkoutIdentifiers.ISO_WEDNESDAY),
        revision: Long = 1L,
    ) = WorkoutReminderSettings(
        masterEnabled = true,
        startMinuteOfDay = 9 * 60,
        endMinuteOfDay = 12 * 60,
        remindersPerDay = 3,
        minSpacingMinutes = 90,
        weekdays = weekdays,
        scheduleRevision = revision,
    )

    @Test
    fun alarmSchedulingPreventsDuplicatesRotatesAtomicallyAndCancelsCleanly() {
        val gateway = FakeAlarmGateway()
        val backend = AndroidWorkoutAlarmBackend(gateway = gateway, sdkInt = Build.VERSION_CODES.TIRAMISU)

        val spec1 = WorkoutReminderScheduler.buildAlarmIntentSpec(
            packageName = pkg,
            ownerUserId = ownerA,
            scheduleRevision = 1L,
            scheduledDateKey = "2026-01-05",
            plannedTriggerEpochMs = epochMs(2026, 1, 5, 9, 0, utc),
            sdkInt = Build.VERSION_CODES.TIRAMISU,
        )
        val res1 = backend.scheduleSingleAlarm(spec1)
        assertTrue(res1.scheduled)
        assertEquals(WorkoutReminderScheduler.ALARM_INTENT_REQUEST_CODE, res1.assignedRequestCode)
        assertEquals(1, gateway.tokens.size)
        assertEquals(1, gateway.scheduled.size)

        // Replacement schedules into alternate slot 44004 first, then retires 44003.
        val spec2 = spec1.copy(
            scheduleRevision = 2L,
            plannedTriggerEpochMs = epochMs(2026, 1, 5, 10, 30, utc),
        )
        val res2 = backend.scheduleSingleAlarm(spec2)
        assertTrue(res2.scheduled)
        assertEquals(WorkoutReminderScheduler.ALT_ALARM_INTENT_REQUEST_CODE, res2.assignedRequestCode)
        assertEquals(1, gateway.tokens.size)
        assertEquals(1, gateway.scheduled.size)
        assertTrue(gateway.tokens.containsKey(WorkoutReminderScheduler.ALT_ALARM_INTENT_REQUEST_CODE))

        // Failed replacement preserves the existing valid alarm and leaves no orphan token.
        gateway.failSchedule = true
        val spec3 = spec2.copy(scheduleRevision = 3L)
        val res3 = backend.scheduleSingleAlarm(spec3)
        assertFalse(res3.scheduled)
        assertEquals(1, gateway.tokens.size)
        assertTrue(gateway.tokens.containsKey(WorkoutReminderScheduler.ALT_ALARM_INTENT_REQUEST_CODE))

        // Cancel clears all pending alarm slots cleanly.
        assertTrue(backend.cancelPendingAlarm(pkg))
        assertFalse(backend.hasPendingAlarm(pkg))
        assertTrue(gateway.tokens.isEmpty())
        assertTrue(gateway.scheduled.isEmpty())
    }

    @Test
    fun schedulerDoesNotRedundantlyRescheduleMatchingFutureAlarmAndPersistsSlots() {
        val storage = InMemoryWorkoutStorage()
        val store = WorkoutReminderStore(storage)
        val gateway = FakeAlarmGateway()
        val backend = AndroidWorkoutAlarmBackend(gateway = gateway, sdkInt = Build.VERSION_CODES.TIRAMISU)
        val nowMs = epochMs(2026, 1, 5, 8, 0, utc)

        store.activateOwner(ownerA)
        store.saveOwnerSettings(ownerA, baseSettings())

        val scheduler = WorkoutReminderScheduler(
            packageName = pkg,
            store = store,
            alarmBackend = backend,
            clockMs = { nowMs },
            timeZoneProvider = { utc },
            sdkInt = Build.VERSION_CODES.TIRAMISU,
            randomProvider = { Random(7) },
        )

        val first = scheduler.syncSchedule()
        assertEquals(WorkoutScheduleSyncStatus.SCHEDULED, first.status)
        assertEquals(1, gateway.scheduleCallOrder.size)
        val persistedSlots = store.readOwnerRuntimeState(ownerA).value!!.dailySlots
        assertNotNull(persistedSlots)

        // Second sync with identical state keeps existing future alarm & persisted slots untouched.
        val second = scheduler.syncSchedule(random = Random(9999))
        assertEquals(WorkoutScheduleSyncStatus.SCHEDULED, second.status)
        assertEquals(1, gateway.scheduleCallOrder.size)
        assertEquals(persistedSlots, store.readOwnerRuntimeState(ownerA).value!!.dailySlots)
    }

    @Test
    fun alarmDeliveryPostsWithDeliveryTimestampRecordsFiredAndChainsNextSlot() {
        val storage = InMemoryWorkoutStorage()
        val store = WorkoutReminderStore(storage)
        val alarmGateway = FakeAlarmGateway()
        val alarmBackend = AndroidWorkoutAlarmBackend(alarmGateway, Build.VERSION_CODES.TIRAMISU)
        val notifBackend = FakeNotificationBackend()
        val notifManager = WorkoutNotificationManager(notifBackend, clockMs = { epochMs(2026, 1, 5, 9, 1, utc) })

        val slot1 = epochMs(2026, 1, 5, 9, 0, utc)
        val slot2 = epochMs(2026, 1, 5, 10, 30, utc)
        val deliverAt = epochMs(2026, 1, 5, 9, 1, utc)

        store.activateOwner(ownerA)
        store.saveOwnerSettings(ownerA, baseSettings())

        val scheduler = WorkoutReminderScheduler(
            packageName = pkg,
            store = store,
            alarmBackend = alarmBackend,
            clockMs = { epochMs(2026, 1, 5, 8, 0, utc) },
            timeZoneProvider = { utc },
            sdkInt = Build.VERSION_CODES.TIRAMISU,
            randomProvider = { Random(1) },
        )
        assertEquals(WorkoutScheduleSyncStatus.SCHEDULED, scheduler.syncSchedule().status)

        val coordinator = WorkoutAlarmDeliveryCoordinator(
            store = store,
            scheduler = scheduler,
            notificationManager = notifManager,
            clockMs = { deliverAt },
            timeZoneProvider = { utc },
            randomProvider = { Random(1) },
        )

        val result = coordinator.handleAlarm(
            WorkoutAlarmPayload(
                action = WorkoutReminderScheduler.ACTION_WORKOUT_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = 1L,
                scheduledDateKey = "2026-01-05",
                plannedTriggerEpochMs = slot1,
            ),
        )
        assertTrue(result.handled)
        assertTrue(result.deliveredNotification)
        assertEquals(WorkoutTriggerOutcome.DELIVER, result.outcome)
        assertEquals(WorkoutScheduleSyncStatus.SCHEDULED, result.scheduleSyncStatus)

        assertEquals(1, notifBackend.posted.size)
        val (postedId, postedContent) = notifBackend.posted.single()
        assertEquals(WorkoutNotificationManager.NOTIFICATION_ID, postedId)
        assertEquals(deliverAt, WorkoutNotificationManager.resolveDeliveryWhenEpochMs(postedContent))
        assertEquals(slot1, postedContent.scheduledEpochMs)

        val runtime = store.readOwnerRuntimeState(ownerA).value!!
        assertEquals(slot1, runtime.lastFiredSlotEpochMs)
        assertEquals("2026-01-05", runtime.lastFiredDateKey)
        assertEquals(slot2, runtime.nextPlannedTriggerEpochMs)
    }

    @Test
    fun completionSuppressionStaleRevisionAndOwnerMismatchAreRejected() {
        val storage = InMemoryWorkoutStorage()
        val store = WorkoutReminderStore(storage)
        val alarmGateway = FakeAlarmGateway()
        val alarmBackend = AndroidWorkoutAlarmBackend(alarmGateway, Build.VERSION_CODES.TIRAMISU)
        val notifBackend = FakeNotificationBackend()
        val notifManager = WorkoutNotificationManager(notifBackend)

        val slot1 = epochMs(2026, 1, 5, 9, 0, utc)
        store.activateOwner(ownerA)
        store.saveOwnerSettings(ownerA, baseSettings(revision = 2L))

        val scheduler = WorkoutReminderScheduler(
            packageName = pkg,
            store = store,
            alarmBackend = alarmBackend,
            clockMs = { epochMs(2026, 1, 5, 8, 0, utc) },
            timeZoneProvider = { utc },
            sdkInt = Build.VERSION_CODES.TIRAMISU,
            randomProvider = { Random(1) },
        )
        scheduler.syncSchedule()

        val coordinator = WorkoutAlarmDeliveryCoordinator(
            store = store,
            scheduler = scheduler,
            notificationManager = notifManager,
            clockMs = { slot1 },
            timeZoneProvider = { utc },
            randomProvider = { Random(1) },
        )

        // Owner mismatch must not cancel owner A's alarm or post notification.
        val mismatch = coordinator.handleAlarm(
            WorkoutAlarmPayload(
                action = WorkoutReminderScheduler.ACTION_WORKOUT_ALARM,
                ownerUserId = ownerB,
                scheduleRevision = 2L,
                scheduledDateKey = "2026-01-05",
                plannedTriggerEpochMs = slot1,
            ),
        )
        assertFalse(mismatch.deliveredNotification)
        assertEquals(WorkoutTriggerOutcome.SUPPRESS_OWNER_MISMATCH, mismatch.outcome)
        assertTrue(scheduler.hasPendingAlarm())

        // Stale revision rejected cleanly.
        val stale = coordinator.handleAlarm(
            WorkoutAlarmPayload(
                action = WorkoutReminderScheduler.ACTION_WORKOUT_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = 1L,
                scheduledDateKey = "2026-01-05",
                plannedTriggerEpochMs = slot1,
            ),
        )
        assertFalse(stale.deliveredNotification)
        assertEquals(WorkoutTriggerOutcome.SUPPRESS_STALE_REVISION, stale.outcome)

        // Authoritative completion snapshot suppresses today and advances to Wednesday.
        store.updateCompletionSnapshot(
            ownerA,
            WorkoutDailyCompletionSnapshot(ownerA, "2026-01-05", true, slot1 - 60_000L),
        )
        val completed = coordinator.handleAlarm(
            WorkoutAlarmPayload(
                action = WorkoutReminderScheduler.ACTION_WORKOUT_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = 2L,
                scheduledDateKey = "2026-01-05",
                plannedTriggerEpochMs = slot1,
            ),
        )
        assertFalse(completed.deliveredNotification)
        assertEquals(WorkoutTriggerOutcome.SUPPRESS_COMPLETED_TODAY, completed.outcome)
        assertEquals(0, notifBackend.posted.size)
        assertEquals(
            epochMs(2026, 1, 7, 9, 0, utc),
            store.readOwnerRuntimeState(ownerA).value!!.nextPlannedTriggerEpochMs,
        )
    }

    @Test
    fun asyncReceiverDispatcherFinishesPendingResultExactlyOnceAcrossPaths() {
        val finishCount = AtomicInteger(0)
        val pending = WorkoutPendingResult { finishCount.incrementAndGet() }

        // Success path
        dispatchWorkoutAlarmAsync(pending, Executor { it.run() }) { }
        assertEquals(1, finishCount.get())

        // RuntimeException inside work path
        val finishCountErr = AtomicInteger(0)
        dispatchWorkoutAlarmAsync(
            WorkoutPendingResult { finishCountErr.incrementAndGet() },
            Executor { it.run() },
        ) {
            throw RuntimeException("simulated failure")
        }
        assertEquals(1, finishCountErr.get())

        // Executor rejection path
        val finishCountRej = AtomicInteger(0)
        dispatchWorkoutAlarmAsync(
            WorkoutPendingResult { finishCountRej.incrementAndGet() },
            Executor { throw RejectedExecutionException("queue full") },
        ) { }
        assertEquals(1, finishCountRej.get())
    }

    @Test
    fun bootRestoreAndTimezoneChangeReuseOrRecalculateSlotsWithoutBurst() {
        val storage = InMemoryWorkoutStorage()
        val store = WorkoutReminderStore(storage)
        val alarmGateway = FakeAlarmGateway()
        val alarmBackend = AndroidWorkoutAlarmBackend(alarmGateway, Build.VERSION_CODES.TIRAMISU)

        var currentNow = epochMs(2026, 1, 5, 8, 0, utc)
        var currentTz = utc

        val settings = WorkoutReminderSettings(
            masterEnabled = true,
            startMinuteOfDay = 9 * 60,
            endMinuteOfDay = 20 * 60,
            remindersPerDay = 3,
            minSpacingMinutes = 90,
            weekdays = WorkoutIdentifiers.ALL_ISO_WEEKDAYS,
            scheduleRevision = 1L,
        )
        store.activateOwner(ownerA)
        store.saveOwnerSettings(ownerA, settings)

        val scheduler = WorkoutReminderScheduler(
            packageName = pkg,
            store = store,
            alarmBackend = alarmBackend,
            clockMs = { currentNow },
            timeZoneProvider = { currentTz },
            sdkInt = Build.VERSION_CODES.TIRAMISU,
            randomProvider = { Random(123) },
        )
        val systemCoordinator = WorkoutSystemEventCoordinator(
            store = store,
            scheduler = scheduler,
            clockMs = { currentNow },
            timeZoneProvider = { currentTz },
            randomProvider = { Random(999) },
        )

        val initialSync = scheduler.syncSchedule()
        val persistedBeforeBoot = store.readOwnerRuntimeState(ownerA).value!!.dailySlots!!
        assertEquals(WorkoutScheduleSyncStatus.SCHEDULED, initialSync.status)

        // Boot at a later time on the same day keeps persisted slots unchanged and skips past slots.
        currentNow = persistedBeforeBoot.slotEpochMsList.first() + 60_000L
        val bootResult = systemCoordinator.handleAction(Intent.ACTION_BOOT_COMPLETED)
        assertTrue(bootResult.handled)
        assertEquals(persistedBeforeBoot, store.readOwnerRuntimeState(ownerA).value!!.dailySlots)
        assertEquals(
            persistedBeforeBoot.slotEpochMsList[1],
            bootResult.syncResult!!.plan!!.nextTriggerEpochMs,
        )

        // Package replaced also preserves persisted daily slots.
        val pkgResult = systemCoordinator.handleAction(Intent.ACTION_MY_PACKAGE_REPLACED)
        assertTrue(pkgResult.handled)
        assertEquals(persistedBeforeBoot, store.readOwnerRuntimeState(ownerA).value!!.dailySlots)

        // Timezone change recalculates slots for the new zone ID and skips past instants.
        currentTz = newYork
        val tzResult = systemCoordinator.handleAction(Intent.ACTION_TIMEZONE_CHANGED)
        assertTrue(tzResult.handled)
        val persistedAfterTz = store.readOwnerRuntimeState(ownerA).value!!.dailySlots!!
        assertEquals("America/New_York", persistedAfterTz.timeZoneId)
        assertTrue(tzResult.syncResult!!.plan!!.nextTriggerEpochMs!! > currentNow)

        // Time change handled cleanly.
        val timeResult = systemCoordinator.handleAction(Intent.ACTION_TIME_CHANGED)
        assertTrue(timeResult.handled)
        assertEquals(WorkoutScheduleSyncStatus.SCHEDULED, timeResult.syncResult!!.status)
    }

    @Test
    fun notificationDeduplicatesRefreshesElapsedTimeSilentlyAndCancels() {
        val backend = FakeNotificationBackend()
        val manager = WorkoutNotificationManager(backend, clockMs = { 5_000L })

        val first = manager.showReminder(
            content = WorkoutNotificationContent.default(scheduledEpochMs = 4_000L, deliveredAtEpochMs = 5_000L),
            plannedSlotEpochMs = 4_000L,
        )
        assertTrue(first.posted)
        assertFalse(first.deduplicated)
        assertEquals(5_000L, first.postedAtEpochMs)

        // Duplicate same-slot post is deduplicated.
        val duplicate = manager.showReminder(
            content = WorkoutNotificationContent.default(scheduledEpochMs = 4_000L, deliveredAtEpochMs = 6_000L),
            plannedSlotEpochMs = 4_000L,
        )
        assertFalse(duplicate.posted)
        assertTrue(duplicate.deduplicated)
        assertEquals(1, backend.posted.size)

        // Elapsed-time refresh reuses the original delivery timestamp silently (onlyAlertOnce = true).
        val refreshed = manager.updateElapsedTime()
        assertTrue(refreshed.posted)
        assertEquals(5_000L, backend.posted.last().second.deliveredAtEpochMs)
        assertTrue(backend.posted.last().second.onlyAlertOnce)

        assertTrue(manager.cancel())
        assertEquals(1, backend.cancelCount)
    }

    @Test
    fun permissionGrantDenialUnavailableAndCallbackIsolationWorkProperly() {
        val gateway = FakePermissionGateway(runtimeGranted = false)
        val helper = WorkoutNotificationPermissionHelper(gateway)
        val host = FakePermissionHost()

        // Explicit request uses dedicated request code 34043.
        var received: WorkoutNotificationPermissionSnapshot? = null
        helper.requestPermissionWithHost(host) { received = it }
        assertEquals(WorkoutNotificationPermissionHelper.REQUEST_CODE_POST_NOTIFICATIONS, host.lastRequestCode)
        assertTrue(helper.hasPendingRequest())

        // Unrelated request codes from Steps/Hydration/Nutrition must NOT be consumed.
        for (otherCode in listOf(
            StepPermissionManager.REQUEST_CODE_ACTIVITY_RECOGNITION,
            StepNotificationPermissionManager.REQUEST_CODE_POST_NOTIFICATIONS,
            HydrationNotificationPermissionHelper.REQUEST_CODE_POST_NOTIFICATIONS,
            NutritionNotificationPermissionHelper.REQUEST_CODE_POST_NOTIFICATIONS,
        )) {
            assertFalse(
                helper.onRequestPermissionsResultWithHost(
                    host = host,
                    requestCode = otherCode,
                    permissions = emptyArray(),
                    grantResults = intArrayOf(PackageManager.PERMISSION_GRANTED),
                ),
            )
        }
        assertTrue(helper.hasPendingRequest())
        assertNull(received)

        // Grant on 34043 resolves callback cleanly.
        gateway.runtimeGranted = true
        assertTrue(
            helper.onRequestPermissionsResultWithHost(
                host = host,
                requestCode = WorkoutNotificationPermissionHelper.REQUEST_CODE_POST_NOTIFICATIONS,
                permissions = emptyArray(),
                grantResults = intArrayOf(PackageManager.PERMISSION_GRANTED),
            ),
        )
        assertFalse(helper.hasPendingRequest())
        assertEquals(WorkoutNotificationPermissionHelper.STATUS_GRANTED, received!!.status)
        assertTrue(received!!.canShowNotification)

        // Denial transitions to permanently_denied when rationale is false after prior request.
        gateway.runtimeGranted = false
        gateway.requestedBefore = false
        var deniedSnapshot: WorkoutNotificationPermissionSnapshot? = null
        helper.requestPermissionWithHost(host) { deniedSnapshot = it }
        helper.onRequestPermissionsResultWithHost(
            host = host,
            requestCode = WorkoutNotificationPermissionHelper.REQUEST_CODE_POST_NOTIFICATIONS,
            permissions = emptyArray(),
            grantResults = intArrayOf(PackageManager.PERMISSION_DENIED),
        )
        assertEquals(WorkoutNotificationPermissionHelper.STATUS_PERMANENTLY_DENIED, deniedSnapshot!!.status)
        assertFalse(deniedSnapshot!!.canShowNotification)

        // Unavailable NotificationManager reports unavailable status.
        gateway.managerAvailable = false
        assertEquals(
            WorkoutNotificationPermissionHelper.STATUS_UNAVAILABLE,
            helper.checkPermissionWithHost(host).status,
        )

        // Pre-API 33 returns not_required when OS notifications & channel are enabled.
        gateway.managerAvailable = true
        gateway.sdk = Build.VERSION_CODES.S
        assertEquals(
            WorkoutNotificationPermissionHelper.STATUS_NOT_REQUIRED,
            helper.checkPermissionWithHost(host).status,
        )
    }

    @Test
    fun allWorkoutIdentifiersRemainIsolatedFromStepsHydrationAndNutrition() {
        val workoutChannelIds = setOf(WorkoutNotificationManager.CHANNEL_ID)
        val existingChannelIds = setOf(
            StepNotificationManager.CHANNEL_ID,
            HydrationNotificationManager.CHANNEL_ID,
            NutritionNotificationManager.CHANNEL_ID,
        )
        assertTrue(workoutChannelIds.intersect(existingChannelIds).isEmpty())

        val workoutNotificationAndRequestCodes = setOf(
            WorkoutNotificationManager.NOTIFICATION_ID,
            WorkoutNotificationManager.CONTENT_INTENT_REQUEST_CODE,
            WorkoutReminderScheduler.ALARM_INTENT_REQUEST_CODE,
            WorkoutReminderScheduler.ALT_ALARM_INTENT_REQUEST_CODE,
            WorkoutNotificationPermissionHelper.REQUEST_CODE_POST_NOTIFICATIONS,
        )
        val existingCodes = setOf(
            StepNotificationManager.NOTIFICATION_ID,
            StepNotificationManager.CONTENT_INTENT_REQUEST_CODE,
            StepNotificationManager.DELETE_INTENT_REQUEST_CODE,
            StepNotificationManager.OPEN_DAILY_STEPS_REQUEST_CODE,
            StepPermissionManager.REQUEST_CODE_ACTIVITY_RECOGNITION,
            StepNotificationPermissionManager.REQUEST_CODE_POST_NOTIFICATIONS,
            HydrationNotificationManager.NOTIFICATION_ID,
            HydrationNotificationManager.CONTENT_INTENT_REQUEST_CODE,
            HydrationNotificationManager.ALARM_INTENT_REQUEST_CODE,
            HydrationNotificationManager.SNOOZE_15_REQUEST_CODE,
            HydrationNotificationManager.SNOOZE_30_REQUEST_CODE,
            HydrationNotificationManager.SNOOZE_60_REQUEST_CODE,
            HydrationReminderScheduler.ALT_ALARM_INTENT_REQUEST_CODE,
            HydrationNotificationPermissionHelper.REQUEST_CODE_POST_NOTIFICATIONS,
            NutritionNotificationManager.BREAKFAST_NOTIFICATION_ID,
            NutritionNotificationManager.LUNCH_NOTIFICATION_ID,
            NutritionNotificationManager.DINNER_NOTIFICATION_ID,
            NutritionNotificationManager.SNACKS_NOTIFICATION_ID,
            NutritionNotificationManager.BREAKFAST_CONTENT_REQUEST_CODE,
            NutritionNotificationManager.LUNCH_CONTENT_REQUEST_CODE,
            NutritionNotificationManager.DINNER_CONTENT_REQUEST_CODE,
            NutritionNotificationManager.SNACKS_CONTENT_REQUEST_CODE,
            NutritionReminderScheduler.BREAKFAST_ALARM_REQUEST_CODE,
            NutritionReminderScheduler.LUNCH_ALARM_REQUEST_CODE,
            NutritionReminderScheduler.DINNER_ALARM_REQUEST_CODE,
            NutritionReminderScheduler.SNACKS_ALARM_REQUEST_CODE,
            NutritionNotificationPermissionHelper.REQUEST_CODE_POST_NOTIFICATIONS,
        )
        assertTrue(workoutNotificationAndRequestCodes.intersect(existingCodes).isEmpty())

        val workoutMethodChannels = setOf(WorkoutReminderChannelHandler.METHOD_CHANNEL_NAME)
        val existingMethodChannels = setOf(
            StepNotificationChannelHandler.METHOD_CHANNEL_NAME,
            StepSensorChannelHandler.METHOD_CHANNEL_NAME,
            StepConnectivityChannelHandler.METHOD_CHANNEL_NAME,
            HydrationReminderChannelHandler.METHOD_CHANNEL_NAME,
            NutritionReminderChannelHandler.METHOD_CHANNEL_NAME,
        )
        assertTrue(workoutMethodChannels.intersect(existingMethodChannels).isEmpty())

        val workoutPrefs = setOf(
            WorkoutReminderStore.PREFERENCES_NAME,
            WorkoutNotificationPermissionHelper.PREFERENCES_NAME,
        )
        val existingPrefs = setOf(
            StepBootRestoreStore.PREFERENCES_NAME,
            "fittrack_step_notification_permissions",
            "fittrack_step_permissions",
            HydrationReminderStore.PREFERENCES_NAME,
            "fittrack_hydration_notification_permissions",
            NutritionReminderStore.PREFERENCES_NAME,
            "fittrack_nutrition_notification_permissions",
        )
        assertTrue(workoutPrefs.intersect(existingPrefs).isEmpty())

        assertFalse(
            WorkoutNotificationManager.NOTIFICATION_GROUP_KEY ==
                HydrationNotificationManager.NOTIFICATION_GROUP_KEY,
        )
        assertFalse(
            WorkoutNotificationManager.NOTIFICATION_GROUP_KEY ==
                NutritionNotificationManager.NOTIFICATION_GROUP_KEY,
        )
    }

    @Test
    fun timeRollbackClearsFutureLastFiredWithoutBreakingEarlyTolerance() {
        val storage = InMemoryWorkoutStorage()
        val store = WorkoutReminderStore(storage)
        val alarmGateway = FakeAlarmGateway()
        val alarmBackend = AndroidWorkoutAlarmBackend(alarmGateway, Build.VERSION_CODES.TIRAMISU)
        val notifBackend = FakeNotificationBackend()
        val notificationManager = WorkoutNotificationManager(notifBackend)

        // Window [09:00..12:00] with 3 reminders and 90m spacing has zero slack -> exact slots [09:00, 10:30, 12:00].
        var currentNow = epochMs(2026, 1, 10, 8, 0, utc)
        val settings = WorkoutReminderSettings(
            masterEnabled = true,
            startMinuteOfDay = 9 * 60,
            endMinuteOfDay = 12 * 60,
            remindersPerDay = 3,
            minSpacingMinutes = 90,
            weekdays = WorkoutIdentifiers.ALL_ISO_WEEKDAYS,
            scheduleRevision = 1L,
        )
        store.activateOwner(ownerA)
        store.saveOwnerSettings(ownerA, settings)

        val scheduler = WorkoutReminderScheduler(
            packageName = pkg,
            store = store,
            alarmBackend = alarmBackend,
            clockMs = { currentNow },
            timeZoneProvider = { utc },
            sdkInt = Build.VERSION_CODES.TIRAMISU,
            randomProvider = { Random(7) },
        )
        val deliveryCoordinator = WorkoutAlarmDeliveryCoordinator(
            store = store,
            scheduler = scheduler,
            notificationManager = notificationManager,
            clockMs = { currentNow },
            timeZoneProvider = { utc },
            randomProvider = { Random(7) },
        )
        val systemCoordinator = WorkoutSystemEventCoordinator(
            store = store,
            scheduler = scheduler,
            clockMs = { currentNow },
            timeZoneProvider = { utc },
            randomProvider = { Random(7) },
        )

        // Deliver the 12:00 slot on 2026-01-10 -> records lastFiredSlotEpochMs = 2026-01-10 12:00.
        scheduler.syncSchedule()
        val jan10LastSlot = epochMs(2026, 1, 10, 12, 0, utc)
        store.updateRuntimeState(ownerA, jan10LastSlot, 1L)
        currentNow = jan10LastSlot
        val jan10Fire = deliveryCoordinator.handleAlarm(
            WorkoutAlarmPayload(
                action = WorkoutReminderScheduler.ACTION_WORKOUT_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = 1L,
                scheduledDateKey = "2026-01-10",
                plannedTriggerEpochMs = jan10LastSlot,
            ),
        )
        assertTrue(jan10Fire.deliveredNotification)
        assertEquals(jan10LastSlot, store.readOwnerRuntimeState(ownerA).value!!.lastFiredSlotEpochMs)
        assertEquals("2026-01-10", store.readOwnerRuntimeState(ownerA).value!!.lastFiredDateKey)

        // 1. Cross-day clock rollback via ACTION_TIME_CHANGED back to 2026-01-05 08:00:
        //    must clear future lastFired* and schedule 2026-01-05 09:00 instead of skipping Jan 5..10.
        currentNow = epochMs(2026, 1, 5, 8, 0, utc)
        val rollbackCrossDay = systemCoordinator.handleAction(Intent.ACTION_TIME_CHANGED)
        assertTrue(rollbackCrossDay.handled)
        assertEquals(WorkoutScheduleSyncStatus.SCHEDULED, rollbackCrossDay.syncResult!!.status)
        assertEquals("2026-01-05", rollbackCrossDay.syncResult!!.plan!!.nextTriggerDateKey)
        assertEquals(
            epochMs(2026, 1, 5, 9, 0, utc),
            rollbackCrossDay.syncResult!!.plan!!.nextTriggerEpochMs,
        )
        assertNull(store.readOwnerRuntimeState(ownerA).value!!.lastFiredSlotEpochMs)
        assertNull(store.readOwnerRuntimeState(ownerA).value!!.lastFiredDateKey)

        // 2. Same-day clock rollback via ACTION_TIME_CHANGED: after 10:30 delivers, rolling clock back
        //    to 10:00 clears lastFiredSlotEpochMs so 10:30 is scheduled cleanly again.
        val jan5SecondSlot = epochMs(2026, 1, 5, 10, 30, utc)
        store.updateRuntimeState(ownerA, jan5SecondSlot, 1L)
        currentNow = jan5SecondSlot
        val jan5SecondFire = deliveryCoordinator.handleAlarm(
            WorkoutAlarmPayload(
                action = WorkoutReminderScheduler.ACTION_WORKOUT_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = 1L,
                scheduledDateKey = "2026-01-05",
                plannedTriggerEpochMs = jan5SecondSlot,
            ),
        )
        assertTrue(jan5SecondFire.deliveredNotification)
        assertEquals(jan5SecondSlot, store.readOwnerRuntimeState(ownerA).value!!.lastFiredSlotEpochMs)

        currentNow = epochMs(2026, 1, 5, 10, 0, utc)
        val rollbackSameDay = systemCoordinator.handleAction(Intent.ACTION_TIME_CHANGED)
        assertEquals(WorkoutScheduleSyncStatus.SCHEDULED, rollbackSameDay.syncResult!!.status)
        assertEquals(jan5SecondSlot, rollbackSameDay.syncResult!!.plan!!.nextTriggerEpochMs)
        assertNull(store.readOwnerRuntimeState(ownerA).value!!.lastFiredSlotEpochMs)

        // 3. Early alarm delivery within DEFAULT_EARLY_TOLERANCE_MS (30s early) followed by syncSchedule:
        //    lastFiredSlotEpochMs MUST NOT be cleared and the slot MUST stay deduplicated.
        val jan5ThirdSlot = epochMs(2026, 1, 5, 12, 0, utc)
        store.updateRuntimeState(ownerA, jan5ThirdSlot, 1L)
        currentNow = jan5ThirdSlot - 30_000L
        val earlyFire = deliveryCoordinator.handleAlarm(
            WorkoutAlarmPayload(
                action = WorkoutReminderScheduler.ACTION_WORKOUT_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = 1L,
                scheduledDateKey = "2026-01-05",
                plannedTriggerEpochMs = jan5ThirdSlot,
            ),
        )
        assertTrue(earlyFire.deliveredNotification)
        assertEquals(jan5ThirdSlot, store.readOwnerRuntimeState(ownerA).value!!.lastFiredSlotEpochMs)

        currentNow = jan5ThirdSlot - 20_000L
        val postEarlySync = scheduler.syncSchedule(nowEpochMs = currentNow)
        assertEquals(WorkoutScheduleSyncStatus.SCHEDULED, postEarlySync.status)
        assertEquals("2026-01-06", postEarlySync.plan!!.nextTriggerDateKey)
        assertEquals(jan5ThirdSlot, store.readOwnerRuntimeState(ownerA).value!!.lastFiredSlotEpochMs)
    }

    @Test
    fun channelSaveSettingsRejectsOversizedCountAcceptsExactMaxAndNormalizesLegacyGetSettings() {
        val storage = InMemoryWorkoutStorage()
        val store = WorkoutReminderStore(storage)
        val nowMs = epochMs(2026, 1, 5, 8, 0, utc)

        // Seed legacy oversized count (12 in 09:00-20:00) for active owner A and dormant owner B.
        storage.edit { editor ->
            editor.putInt("schema_version", WorkoutReminderStore.SCHEMA_VERSION)
            editor.putString("active_owner_user_id", ownerA)
            editor.putBoolean("owner_${ownerA}_master_enabled", true)
            editor.putInt("owner_${ownerA}_start_minute_of_day", 9 * 60)
            editor.putInt("owner_${ownerA}_end_minute_of_day", 20 * 60)
            editor.putInt("owner_${ownerA}_reminders_per_day", 12)
            editor.putInt("owner_${ownerA}_min_spacing_minutes", 90)
            editor.putString("owner_${ownerA}_weekdays", "1,3,5")
            editor.putLong("owner_${ownerA}_schedule_revision", 2L)

            editor.putBoolean("owner_${ownerB}_master_enabled", false)
            editor.putInt("owner_${ownerB}_start_minute_of_day", 9 * 60)
            editor.putInt("owner_${ownerB}_end_minute_of_day", 10 * 60)
            editor.putInt("owner_${ownerB}_reminders_per_day", 3)
            editor.putInt("owner_${ownerB}_min_spacing_minutes", 90)
        }

        val alarmGateway = FakeAlarmGateway()
        val alarmBackend = AndroidWorkoutAlarmBackend(alarmGateway, Build.VERSION_CODES.TIRAMISU)
        val notifBackend = FakeNotificationBackend()
        val notifManager = WorkoutNotificationManager(notifBackend, clockMs = { nowMs })
        val permissionHelper = WorkoutNotificationPermissionHelper(
            FakePermissionGateway(runtimeGranted = true),
        )
        val scheduler = WorkoutReminderScheduler(
            packageName = pkg,
            store = store,
            alarmBackend = alarmBackend,
            clockMs = { nowMs },
            timeZoneProvider = { utc },
            sdkInt = Build.VERSION_CODES.TIRAMISU,
            randomProvider = { Random(7) },
        )
        val handler = WorkoutReminderChannelHandler(
            activity = null,
            store = store,
            notificationManager = notifManager,
            permissionHelper = permissionHelper,
            scheduler = scheduler,
            clockMs = { nowMs },
            timeZoneProvider = { utc },
            randomProvider = { Random(7) },
            mainThreadDispatcher = { it.run() },
        )

        class RecordingResult : MethodChannel.Result {
            val successes = mutableListOf<Any?>()
            val errors = mutableListOf<Triple<String, String?, Any?>>()
            override fun success(result: Any?) { successes.add(result) }
            override fun error(errorCode: String, errorMessage: String?, errorDetails: Any?) {
                errors.add(Triple(errorCode, errorMessage, errorDetails))
            }
            override fun notImplemented() = Unit
        }

        // 1. getSettings returns normalized legacy count 8 for 09:00-20:00 without touching owner B.
        val getResult = RecordingResult()
        handler.onMethodCall(
            MethodCall(
                WorkoutReminderChannelHandler.METHOD_GET_SETTINGS,
                mapOf(WorkoutReminderChannelHandler.ARG_OWNER_USER_ID to ownerA),
            ),
            getResult,
        )
        assertTrue(getResult.errors.isEmpty())
        @Suppress("UNCHECKED_CAST")
        val stateMap = getResult.successes.single() as Map<String, Any?>
        @Suppress("UNCHECKED_CAST")
        val settingsMap = stateMap["settings"] as Map<String, Any?>
        assertEquals(8, settingsMap["remindersPerDay"])
        assertEquals(1, store.readOwnerSettings(ownerB).value!!.remindersPerDay)

        // 2. saveSettings rejects oversized count (9 > 8 in 09:00-20:00) with invalid_settings.
        val invalidSaveResult = RecordingResult()
        handler.onMethodCall(
            MethodCall(
                WorkoutReminderChannelHandler.METHOD_SAVE_SETTINGS,
                mapOf(
                    WorkoutReminderChannelHandler.ARG_OWNER_USER_ID to ownerA,
                    WorkoutReminderChannelHandler.ARG_MASTER_ENABLED to true,
                    WorkoutReminderChannelHandler.ARG_START_MINUTE_OF_DAY to 9 * 60,
                    WorkoutReminderChannelHandler.ARG_END_MINUTE_OF_DAY to 20 * 60,
                    WorkoutReminderChannelHandler.ARG_REMINDERS_PER_DAY to 9,
                    WorkoutReminderChannelHandler.ARG_MIN_SPACING_MINUTES to 90,
                    WorkoutReminderChannelHandler.ARG_WEEKDAYS to listOf(1, 3, 5),
                ),
            ),
            invalidSaveResult,
        )
        assertTrue(invalidSaveResult.successes.isEmpty())
        val (errCode, _, errDetails) = invalidSaveResult.errors.single()
        assertEquals(WorkoutReminderChannelHandler.ERROR_INVALID_SETTINGS, errCode)
        @Suppress("UNCHECKED_CAST")
        val detailsMap = errDetails as Map<String, Any?>
        assertEquals(false, detailsMap["ok"])
        assertEquals(
            listOf(WorkoutSettingsValidationError.INVALID_REMINDERS_PER_DAY.id),
            detailsMap["validationErrors"],
        )
        assertEquals(8, store.readOwnerSettings(ownerA).value!!.remindersPerDay)

        // 3. saveSettings accepts exact effective capacity 12 for 06:00-22:30 (990 min).
        val validSaveResult = RecordingResult()
        handler.onMethodCall(
            MethodCall(
                WorkoutReminderChannelHandler.METHOD_SAVE_SETTINGS,
                mapOf(
                    WorkoutReminderChannelHandler.ARG_OWNER_USER_ID to ownerA,
                    WorkoutReminderChannelHandler.ARG_MASTER_ENABLED to true,
                    WorkoutReminderChannelHandler.ARG_START_MINUTE_OF_DAY to 6 * 60,
                    WorkoutReminderChannelHandler.ARG_END_MINUTE_OF_DAY to 22 * 60 + 30,
                    WorkoutReminderChannelHandler.ARG_REMINDERS_PER_DAY to 12,
                    WorkoutReminderChannelHandler.ARG_MIN_SPACING_MINUTES to 90,
                    WorkoutReminderChannelHandler.ARG_WEEKDAYS to listOf(1, 3, 5),
                ),
            ),
            validSaveResult,
        )
        assertTrue(validSaveResult.errors.isEmpty())
        @Suppress("UNCHECKED_CAST")
        val savedState = validSaveResult.successes.single() as Map<String, Any?>
        @Suppress("UNCHECKED_CAST")
        val savedSettings = savedState["settings"] as Map<String, Any?>
        assertEquals(12, savedSettings["remindersPerDay"])
        assertEquals(WorkoutScheduleSyncStatus.SCHEDULED.id, savedState["scheduleStatus"])
    }
}
