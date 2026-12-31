package com.example.fittrack.hydration

import android.content.Intent
import android.os.Build
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Calendar
import java.util.GregorianCalendar
import java.util.Locale
import java.util.TimeZone
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executor
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicReference

class HydrationReceiversTest {

    private class TestStorage : HydrationPreferenceStorage {
        private val map = linkedMapOf<String, Any>()
        fun putRaw(key: String, value: Any) { map[key] = value }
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
        val slots = linkedMapOf<Int, HydrationAlarmIntentSpec>()
        var activeAlarm: HydrationAlarmIntentSpec? = null
        val scheduledHistory = mutableListOf<HydrationAlarmIntentSpec>()
        var failNextSchedule: HydrationAlarmScheduleResult? = null
        var forceMissingPendingAlarm = false

        override fun scheduleSingleAlarm(spec: HydrationAlarmIntentSpec): Boolean =
            scheduleSingleAlarmDetailed(spec).scheduled

        override fun scheduleSingleAlarmDetailed(spec: HydrationAlarmIntentSpec): HydrationAlarmScheduleResult =
            scheduleAlarmPreservingOverdue(spec, preservedOverdueRequestCode = null)

        override fun scheduleAlarmPreservingOverdue(
            spec: HydrationAlarmIntentSpec,
            preservedOverdueRequestCode: Int?,
        ): HydrationAlarmScheduleResult {
            val failure = failNextSchedule
            if (failure != null) {
                failNextSchedule = null
                return failure
            }
            val candidateSlots = listOf(
                HydrationReminderScheduler.ALARM_INTENT_REQUEST_CODE,
                HydrationReminderScheduler.ALT_ALARM_INTENT_REQUEST_CODE,
            )
            val targetCode = candidateSlots
                .filter { it != preservedOverdueRequestCode }
                .firstOrNull { it !in slots }
                ?: candidateSlots.firstOrNull { it != preservedOverdueRequestCode }
                ?: HydrationReminderScheduler.ALARM_INTENT_REQUEST_CODE

            val iterator = slots.entries.iterator()
            while (iterator.hasNext()) {
                val entry = iterator.next()
                if (entry.key != preservedOverdueRequestCode) {
                    iterator.remove()
                }
            }
            slots[targetCode] = spec.copy(requestCode = targetCode)
            activeAlarm = slots[targetCode]
            forceMissingPendingAlarm = false
            scheduledHistory.add(slots[targetCode]!!)
            return HydrationAlarmScheduleResult(
                scheduled = true,
                assignedRequestCode = targetCode,
            )
        }

        override fun hasPendingAlarm(packageName: String): Boolean =
            !forceMissingPendingAlarm && slots.isNotEmpty()

        override fun hasPendingAlarm(packageName: String, requestCode: Int): Boolean =
            !forceMissingPendingAlarm && slots.containsKey(requestCode)

        override fun resolvePendingRequestCode(packageName: String, preferredRequestCode: Int?): Int? {
            if (forceMissingPendingAlarm) return null
            if (preferredRequestCode != null && slots.containsKey(preferredRequestCode)) {
                return preferredRequestCode
            }
            return slots.keys.firstOrNull()
        }

        override fun cancelPendingAlarm(packageName: String): Boolean {
            slots.clear()
            activeAlarm = null
            return true
        }

        override fun cancelAlarmSlot(packageName: String, requestCode: Int): Boolean {
            val removed = slots.remove(requestCode)
            if (activeAlarm?.requestCode == requestCode || slots.isEmpty()) {
                activeAlarm = slots.values.lastOrNull()
            }
            return removed != null
        }
    }

    private class FakeNotificationBackend : HydrationNotificationBackend {
        var permissionAllowed = true
        var channelStateOverride: HydrationChannelState? = null
        var accessIssueOverride: HydrationNotificationAccessIssue? = null
        var failNextPostErrorCategory: String? = null
        var failNextPostPermissionDenied = false
        var nextPostedAtEpochMs: Long? = null
        var throwOnPost: RuntimeException? = null
        var postCount = 0
        var cancelCount = 0
        var lastPresentation: HydrationNotificationPresentationSpec? = null
        override fun ensureChannel() = Unit
        override fun areNotificationsEnabled(): Boolean = permissionAllowed
        override fun isChannelEnabled(): Boolean =
            (channelStateOverride ?: if (permissionAllowed) HydrationChannelState.ENABLED else HydrationChannelState.DISABLED) ==
                HydrationChannelState.ENABLED
        override fun checkChannelState(): HydrationChannelState =
            channelStateOverride ?: if (permissionAllowed) HydrationChannelState.ENABLED else HydrationChannelState.DISABLED
        override fun isPermissionAllowed(): Boolean = permissionAllowed && accessIssueOverride == null
        override fun checkAccessIssue(): HydrationNotificationAccessIssue? =
            accessIssueOverride ?: super.checkAccessIssue()
        override fun postHydrationNotification(
            notificationId: Int,
            ownerUserId: String,
            scheduleRevision: Long,
            presentation: HydrationNotificationPresentationSpec,
        ): HydrationBackendPostOutcome {
            throwOnPost?.let { err ->
                throwOnPost = null
                throw err
            }
            val errorCategory = failNextPostErrorCategory
            if (errorCategory != null) {
                val permDenied = failNextPostPermissionDenied
                failNextPostErrorCategory = null
                failNextPostPermissionDenied = false
                return HydrationBackendPostOutcome(
                    posted = false,
                    mode = HydrationBackendPostMode.FAILED,
                    permissionDenied = permDenied,
                    errorCategory = errorCategory,
                    postedAtEpochMs = null,
                )
            }
            postCount++
            lastPresentation = presentation
            return HydrationBackendPostOutcome(
                posted = true,
                mode = HydrationBackendPostMode.DECORATED_CUSTOM_VIEW,
                postedAtEpochMs = nextPostedAtEpochMs,
            )
        }

        override fun cancelHydrationNotification(notificationId: Int): Boolean {
            cancelCount++
            return true
        }
    }

    private val ownerA = "11111111-2222-3333-4444-555555555555"
    private val ownerB = "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"
    private val nyZone = TimeZone.getTimeZone("America/New_York")
    private val tokyoZone = TimeZone.getTimeZone("Asia/Tokyo")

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

    private fun fixture(
        initialNowMs: Long,
        initialZone: TimeZone = nyZone,
    ): Fixture {
        var nowMs = initialNowMs
        var zone = initialZone
        val storage = TestStorage()
        val store = HydrationReminderStore(storage, clockMs = { nowMs })
        val alarmBackend = FakeAlarmBackend()
        val notificationBackend = FakeNotificationBackend()
        val scheduler = HydrationReminderScheduler(
            packageName = "com.example.fittrack",
            store = store,
            alarmBackend = alarmBackend,
            clockMs = { nowMs },
            timeZoneProvider = { zone },
            sdkInt = Build.VERSION_CODES.TIRAMISU,
        )
        val notificationManager = HydrationNotificationManager(
            backend = notificationBackend,
            clockMs = { nowMs },
        )
        val alarmCoordinator = HydrationAlarmDeliveryCoordinator(
            store = store,
            scheduler = scheduler,
            notificationManager = notificationManager,
            clockMs = { nowMs },
            timeZoneProvider = { zone },
        )
        val actionCoordinator = HydrationSnoozeActionCoordinator(
            store = store,
            scheduler = scheduler,
            notificationManager = notificationManager,
            clockMs = { nowMs },
            timeZoneProvider = { zone },
        )
        val systemCoordinator = HydrationSystemEventCoordinator(
            store = store,
            scheduler = scheduler,
            clockMs = { nowMs },
            timeZoneProvider = { zone },
        )
        return Fixture(
            storage = storage,
            store = store,
            alarmBackend = alarmBackend,
            notificationBackend = notificationBackend,
            scheduler = scheduler,
            alarmCoordinator = alarmCoordinator,
            actionCoordinator = actionCoordinator,
            systemCoordinator = systemCoordinator,
            setNow = { nowMs = it },
            setZone = { zone = it },
        )
    }

    private data class Fixture(
        val storage: TestStorage,
        val store: HydrationReminderStore,
        val alarmBackend: FakeAlarmBackend,
        val notificationBackend: FakeNotificationBackend,
        val scheduler: HydrationReminderScheduler,
        val alarmCoordinator: HydrationAlarmDeliveryCoordinator,
        val actionCoordinator: HydrationSnoozeActionCoordinator,
        val systemCoordinator: HydrationSystemEventCoordinator,
        val setNow: (Long) -> Unit,
        val setZone: (TimeZone) -> Unit,
    )

    @Test
    fun alarmCoordinator_deliversAndChainsSingleNextAlarmAndRejectsStaleRevision() {
        val fx = fixture(epochMs(2026, 3, 10, 10, 0))
        fx.store.activateOwner(ownerA)
        val saved = fx.store.saveOwnerSettings(ownerA, true, 8 * 60, 21 * 60, 60, true)
        val revision = saved.value!!.scheduleRevision

        // Stale revision 1 is rejected while current revision is 2.
        val stale = fx.alarmCoordinator.handleAlarm(
            HydrationAlarmPayload(
                action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = 1L,
                triggerKind = HydrationTriggerKind.REGULAR,
                plannedTriggerEpochMs = epochMs(2026, 3, 10, 10, 0),
            ),
        )
        assertFalse(stale.deliveredNotification)
        assertEquals(HydrationTriggerOutcome.SUPPRESS_STALE_REVISION, stale.outcome)
        assertEquals(0, fx.notificationBackend.postCount)

        // Matching revision delivers once and schedules 11:00 next.
        val valid = fx.alarmCoordinator.handleAlarm(
            HydrationAlarmPayload(
                action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = revision,
                triggerKind = HydrationTriggerKind.REGULAR,
                plannedTriggerEpochMs = epochMs(2026, 3, 10, 10, 0),
            ),
        )
        assertTrue(valid.deliveredNotification)
        assertEquals(HydrationTriggerOutcome.DELIVER, valid.outcome)
        assertEquals(1, fx.notificationBackend.postCount)
        assertEquals(epochMs(2026, 3, 10, 11, 0), fx.alarmBackend.activeAlarm?.plannedTriggerEpochMs)
    }

    @Test
    fun alarmCoordinator_suppressesWhenGoalCompletedOrPermissionDeniedOrSignedOut() {
        val fx = fixture(epochMs(2026, 3, 10, 12, 0))
        fx.store.activateOwner(ownerA)
        val rev = fx.store.saveOwnerSettings(ownerA, true, 8 * 60, 21 * 60, 60, true).value!!.scheduleRevision
        fx.store.updateHydrationSnapshot(ownerA, "2026-03-10", 2500, 2500)

        // Goal completed -> suppressed until tomorrow 08:00.
        val goalSuppressed = fx.alarmCoordinator.handleAlarm(
            HydrationAlarmPayload(
                action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = rev,
                triggerKind = HydrationTriggerKind.REGULAR,
                plannedTriggerEpochMs = epochMs(2026, 3, 10, 12, 0),
            ),
        )
        assertFalse(goalSuppressed.deliveredNotification)
        assertEquals(HydrationTriggerOutcome.SUPPRESS_GOAL_REACHED, goalSuppressed.outcome)
        assertEquals(epochMs(2026, 3, 11, 8, 0), fx.alarmBackend.activeAlarm?.plannedTriggerEpochMs)

        // Lower intake, but deny Android notification permission -> does not post, chains next 13:00 slot.
        fx.store.updateHydrationSnapshot(ownerA, "2026-03-10", 1500, 2500)
        fx.notificationBackend.permissionAllowed = false
        val permDenied = fx.alarmCoordinator.handleAlarm(
            HydrationAlarmPayload(
                action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = rev,
                triggerKind = HydrationTriggerKind.REGULAR,
                plannedTriggerEpochMs = epochMs(2026, 3, 10, 12, 0),
            ),
        )
        assertFalse(permDenied.deliveredNotification)
        assertTrue(permDenied.permissionDenied)
        assertEquals(0, fx.notificationBackend.postCount)
        assertEquals(epochMs(2026, 3, 10, 13, 0), fx.alarmBackend.activeAlarm?.plannedTriggerEpochMs)

        // Signed out -> cancels alarm and does not post.
        fx.notificationBackend.permissionAllowed = true
        fx.store.signOut()
        val signedOut = fx.alarmCoordinator.handleAlarm(
            HydrationAlarmPayload(
                action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = rev,
                triggerKind = HydrationTriggerKind.REGULAR,
                plannedTriggerEpochMs = epochMs(2026, 3, 10, 13, 0),
            ),
        )
        assertFalse(signedOut.deliveredNotification)
        assertEquals(HydrationTriggerOutcome.SUPPRESS_NO_ACTIVE_OWNER, signedOut.outcome)
        assertNull(fx.alarmBackend.activeAlarm)
    }

    @Test
    fun alarmCoordinator_neverDisplaysYesterdayIntakeWhenSnapshotIsStale() {
        val fx = fixture(epochMs(2026, 3, 10, 9, 0))
        fx.store.activateOwner(ownerA)
        val rev = fx.store.saveOwnerSettings(ownerA, true, 8 * 60, 21 * 60, 60, true).value!!.scheduleRevision
        fx.store.updateHydrationSnapshot(ownerA, "2026-03-09", 2400, 2500)

        val result = fx.alarmCoordinator.handleAlarm(
            HydrationAlarmPayload(
                action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = rev,
                triggerKind = HydrationTriggerKind.REGULAR,
                plannedTriggerEpochMs = epochMs(2026, 3, 10, 9, 0),
            ),
        )
        assertTrue(result.deliveredNotification)
        val shown = fx.notificationBackend.lastPresentation!!
        assertFalse(shown.hasFreshIntake)
        assertNull(shown.consumedMl)
        assertFalse(shown.contentText.contains("2,400"))
        assertFalse(
            Regex("""(?<![\d,])0\s*(?:ml|/)""").containsMatchIn(shown.contentText),
        )
        assertEquals("Daily goal: 2,500 ml · Tap to log water", shown.contentText)
    }

    @Test
    fun snoozeActionCoordinator_validatesSnoozeWindowBoundariesOwnerAndMalformedActions() {
        val fx = fixture(epochMs(2026, 3, 10, 14, 15))
        fx.store.activateOwner(ownerA)
        val rev = fx.store.saveOwnerSettings(ownerA, true, 8 * 60, 21 * 60, 60, true).value!!.scheduleRevision

        // Malformed action/minutes rejected without cancelling or scheduling.
        val malformed = fx.actionCoordinator.handleAction(
            HydrationSnoozeActionPayload(
                action = HydrationNotificationManager.ACTION_SNOOZE_HYDRATION,
                snoozeMinutes = 45,
                ownerUserId = ownerA,
                scheduleRevision = rev,
            ),
        )
        assertFalse(malformed.handled)
        assertEquals(HydrationSnoozeActionOutcome.REJECTED_MALFORMED, malformed.outcome)
        assertEquals(0, fx.notificationBackend.cancelCount)

        // Valid 30m snooze dismisses notification 42001 and schedules 14:45 snooze alarm.
        val accepted = fx.actionCoordinator.handleAction(
            HydrationSnoozeActionPayload(
                action = HydrationNotificationManager.ACTION_SNOOZE_HYDRATION,
                snoozeMinutes = 30,
                ownerUserId = ownerA,
                scheduleRevision = rev,
            ),
        )
        assertTrue(accepted.handled)
        assertEquals(HydrationSnoozeActionOutcome.ACCEPTED, accepted.outcome)
        assertEquals(1, fx.notificationBackend.cancelCount)
        assertEquals(epochMs(2026, 3, 10, 14, 45), accepted.snoozeUntilEpochMs)
        assertEquals(HydrationTriggerKind.SNOOZE, fx.alarmBackend.activeAlarm?.triggerKind)
        assertEquals(epochMs(2026, 3, 10, 14, 45), fx.alarmBackend.activeAlarm?.plannedTriggerEpochMs)

        // Snooze at 20:45 + 60m crosses 21:00 boundary -> rejected, preserves remaining inclusive 21:00 slot.
        fx.setNow(epochMs(2026, 3, 10, 20, 45))
        val boundaryRejected = fx.actionCoordinator.handleAction(
            HydrationSnoozeActionPayload(
                action = HydrationNotificationManager.ACTION_SNOOZE_HYDRATION,
                snoozeMinutes = 60,
                ownerUserId = ownerA,
                scheduleRevision = rev,
            ),
        )
        assertEquals(HydrationSnoozeActionOutcome.REJECTED_OUTSIDE_ACTIVE_WINDOW, boundaryRejected.outcome)
        assertEquals(HydrationTriggerKind.REGULAR, fx.alarmBackend.activeAlarm?.triggerKind)
        assertEquals(epochMs(2026, 3, 10, 21, 0), fx.alarmBackend.activeAlarm?.plannedTriggerEpochMs)

        // Snooze at exactly 21:00 extends past the inclusive boundary -> rejected, schedules tomorrow 08:00.
        fx.setNow(epochMs(2026, 3, 10, 21, 0))
        val atEndRejected = fx.actionCoordinator.handleAction(
            HydrationSnoozeActionPayload(
                action = HydrationNotificationManager.ACTION_SNOOZE_HYDRATION,
                snoozeMinutes = 15,
                ownerUserId = ownerA,
                scheduleRevision = rev,
            ),
        )
        assertEquals(HydrationSnoozeActionOutcome.REJECTED_OUTSIDE_ACTIVE_WINDOW, atEndRejected.outcome)
        assertEquals(HydrationTriggerKind.REGULAR, fx.alarmBackend.activeAlarm?.triggerKind)
        assertEquals(epochMs(2026, 3, 11, 8, 0), fx.alarmBackend.activeAlarm?.plannedTriggerEpochMs)

        // Owner mismatch rejected cleanly without dismissing active owner's notification.
        val cancelCountBeforeMismatch = fx.notificationBackend.cancelCount
        val ownerMismatch = fx.actionCoordinator.handleAction(
            HydrationSnoozeActionPayload(
                action = HydrationNotificationManager.ACTION_SNOOZE_HYDRATION,
                snoozeMinutes = 15,
                ownerUserId = ownerB,
                scheduleRevision = rev,
            ),
        )
        assertEquals(HydrationSnoozeActionOutcome.REJECTED_OWNER_MISMATCH, ownerMismatch.outcome)
        assertEquals(cancelCountBeforeMismatch, fx.notificationBackend.cancelCount)

        // Goal already completed -> snooze rejected and schedule moves to tomorrow morning.
        fx.setNow(epochMs(2026, 3, 10, 15, 0))
        fx.store.updateHydrationSnapshot(ownerA, "2026-03-10", 2500, 2500)
        val goalReached = fx.actionCoordinator.handleAction(
            HydrationSnoozeActionPayload(
                action = HydrationNotificationManager.ACTION_SNOOZE_HYDRATION,
                snoozeMinutes = 15,
                ownerUserId = ownerA,
                scheduleRevision = rev,
            ),
        )
        assertEquals(HydrationSnoozeActionOutcome.REJECTED_GOAL_REACHED, goalReached.outcome)
        assertEquals(epochMs(2026, 3, 11, 8, 0), fx.alarmBackend.activeAlarm?.plannedTriggerEpochMs)

        // Signed out -> snooze rejected, cancels pending alarm without re-scheduling.
        fx.store.signOut()
        val signedOut = fx.actionCoordinator.handleAction(
            HydrationSnoozeActionPayload(
                action = HydrationNotificationManager.ACTION_SNOOZE_HYDRATION,
                snoozeMinutes = 15,
                ownerUserId = ownerA,
                scheduleRevision = rev,
            ),
        )
        assertEquals(HydrationSnoozeActionOutcome.REJECTED_NO_ACTIVE_OWNER, signedOut.outcome)
        assertNull(fx.alarmBackend.activeAlarm)
    }

    @Test
    fun alarmCoordinator_unconfiguredGoalNeverPausesAndConfiguredGoalResumesWhenGoalRaisedOrDayRolls() {
        val fx = fixture(epochMs(2026, 3, 10, 11, 0))
        fx.store.activateOwner(ownerA)
        val rev = fx.store.saveOwnerSettings(ownerA, true, 8 * 60, 21 * 60, 60, true).value!!.scheduleRevision

        // Unconfigured goal (targetMl == null) must deliver and never pause.
        fx.store.updateHydrationSnapshot(ownerA, "2026-03-10", 4000, null)
        val noGoal = fx.alarmCoordinator.handleAlarm(
            HydrationAlarmPayload(
                action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = rev,
                triggerKind = HydrationTriggerKind.REGULAR,
                plannedTriggerEpochMs = epochMs(2026, 3, 10, 11, 0),
            ),
        )
        assertTrue(noGoal.deliveredNotification)
        assertEquals(HydrationTriggerOutcome.DELIVER, noGoal.outcome)
        assertEquals(epochMs(2026, 3, 10, 12, 0), fx.alarmBackend.activeAlarm?.plannedTriggerEpochMs)

        // Goal configured at 2500 ml with 4000 ml consumed pauses until next morning.
        fx.setNow(epochMs(2026, 3, 10, 12, 0))
        fx.store.updateHydrationSnapshot(ownerA, "2026-03-10", 4000, 2500)
        val paused = fx.alarmCoordinator.handleAlarm(
            HydrationAlarmPayload(
                action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = rev,
                triggerKind = HydrationTriggerKind.REGULAR,
                plannedTriggerEpochMs = epochMs(2026, 3, 10, 12, 0),
            ),
        )
        assertFalse(paused.deliveredNotification)
        assertEquals(HydrationTriggerOutcome.SUPPRESS_GOAL_REACHED, paused.outcome)
        assertEquals(epochMs(2026, 3, 11, 8, 0), fx.alarmBackend.activeAlarm?.plannedTriggerEpochMs)

        // Raising the goal above consumedMl resumes delivery on the next slot.
        fx.store.updateHydrationSnapshot(ownerA, "2026-03-10", 4000, 4500)
        val resumed = fx.alarmCoordinator.handleAlarm(
            HydrationAlarmPayload(
                action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = rev,
                triggerKind = HydrationTriggerKind.REGULAR,
                plannedTriggerEpochMs = epochMs(2026, 3, 10, 12, 0),
            ),
        )
        assertTrue(resumed.deliveredNotification)
        assertEquals(HydrationTriggerOutcome.DELIVER, resumed.outcome)
        assertEquals(epochMs(2026, 3, 10, 13, 0), fx.alarmBackend.activeAlarm?.plannedTriggerEpochMs)
    }

    @Test
    fun systemCoordinator_reschedulesOnBootPackageReplacedTimeAndTimezoneChangesWithoutBursts() {
        val fx = fixture(epochMs(2026, 3, 10, 13, 20))
        fx.store.activateOwner(ownerA)
        fx.store.saveOwnerSettings(ownerA, true, 8 * 60, 21 * 60, 60, true)

        // Unsupported action ignored.
        assertFalse(fx.systemCoordinator.handleAction("android.intent.action.BATTERY_LOW").handled)

        // BOOT_COMPLETED plans single next slot (14:00) without posting any burst notifications.
        val boot = fx.systemCoordinator.handleAction(Intent.ACTION_BOOT_COMPLETED)
        assertTrue(boot.handled)
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, boot.scheduleSyncStatus)
        assertEquals(epochMs(2026, 3, 10, 14, 0), fx.alarmBackend.activeAlarm?.plannedTriggerEpochMs)
        assertEquals(0, fx.notificationBackend.postCount)

        // MY_PACKAGE_REPLACED recalculates cleanly.
        val replaced = fx.systemCoordinator.handleAction(Intent.ACTION_MY_PACKAGE_REPLACED)
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, replaced.scheduleSyncStatus)

        // Simulate fired slot at 14:00 and snooze at 14:30, then backward clock adjustment to 11:10 ->
        // clears both future lastFiredSlot and oversized snoozeUntilEpochMs, planning 12:00.
        fx.store.updateScheduleRuntimeState(
            ownerUserId = ownerA,
            snoozeUntilEpochMs = epochMs(2026, 3, 10, 14, 30),
            lastFiredSlotEpochMs = epochMs(2026, 3, 10, 14, 0),
        )
        fx.setNow(epochMs(2026, 3, 10, 11, 10))
        val timeSet = fx.systemCoordinator.handleAction(Intent.ACTION_TIME_CHANGED)
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, timeSet.scheduleSyncStatus)
        assertNull(fx.store.readActiveState().lastFiredSlotEpochMs)
        assertNull(fx.store.readActiveState().snoozeUntilEpochMs)
        assertEquals(epochMs(2026, 3, 10, 12, 0), fx.alarmBackend.activeAlarm?.plannedTriggerEpochMs)

        // Timezone switch to Asia/Tokyo clears active snooze and recalculates using new zone.
        fx.store.updateScheduleRuntimeState(
            ownerUserId = ownerA,
            snoozeUntilEpochMs = epochMs(2026, 3, 10, 15, 50, zone = tokyoZone),
        )
        fx.setZone(tokyoZone)
        fx.setNow(epochMs(2026, 3, 10, 15, 25, zone = tokyoZone))
        val tzChanged = fx.systemCoordinator.handleAction(Intent.ACTION_TIMEZONE_CHANGED)
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, tzChanged.scheduleSyncStatus)
        assertNull(fx.store.readActiveState().snoozeUntilEpochMs)
        assertEquals(
            epochMs(2026, 3, 10, 16, 0, zone = tokyoZone),
            fx.alarmBackend.activeAlarm?.plannedTriggerEpochMs,
        )
    }

    @Test
    fun alarmCoordinator_updatesLastFiredOnlyOnSuccessAndDeduplicatesFailedAttemptWithoutBlockingNextSlot() {
        val slot0101 = epochMs(2026, 3, 10, 1, 1)
        val slot0131 = epochMs(2026, 3, 10, 1, 31)
        val fx = fixture(slot0101)
        fx.store.activateOwner(ownerA)
        val rev = fx.store.saveOwnerSettings(ownerA, true, 1, 0, 30, true).value!!.scheduleRevision

        // Post fails at 01:01 -> must NOT mark lastFiredSlotEpochMs, must record lastAttemptedSlotEpochMs
        // and preserve NOTIFICATION_POST_FAILED outcome even after chaining 01:31.
        fx.notificationBackend.failNextPostErrorCategory = HydrationDiagnosticErrorCategory.RUNTIME_EXCEPTION
        val failed = fx.alarmCoordinator.handleAlarm(
            HydrationAlarmPayload(
                action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = rev,
                triggerKind = HydrationTriggerKind.REGULAR,
                plannedTriggerEpochMs = slot0101,
            ),
        )
        assertFalse(failed.deliveredNotification)
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, failed.scheduleSyncStatus)
        val afterFail = fx.store.readActiveState()
        assertNull(afterFail.lastFiredSlotEpochMs)
        assertEquals(slot0101, afterFail.lastAttemptedSlotEpochMs)
        assertEquals(slot0101, afterFail.lastAlarmReceivedEpochMs)
        assertEquals(slot0101, afterFail.lastAlarmPlannedEpochMs)
        assertEquals(slot0101, afterFail.lastDeliveryAttemptEpochMs)
        assertNull(afterFail.lastNotificationPostedEpochMs)
        assertEquals(HydrationDeliveryOutcome.NOTIFICATION_POST_FAILED.id, afterFail.lastDeliveryOutcome)
        assertEquals(HydrationDiagnosticErrorCategory.RUNTIME_EXCEPTION, afterFail.lastErrorCategory)
        assertEquals(HydrationDeliveryOutcome.ALARM_SCHEDULED.id, afterFail.lastScheduleOutcome)
        assertNull(afterFail.lastScheduleErrorCategory)
        assertEquals(slot0131, fx.alarmBackend.activeAlarm?.plannedTriggerEpochMs)

        // Duplicate delivery for 01:01 at 01:05 is suppressed via lastAttemptedSlotEpochMs.
        fx.setNow(epochMs(2026, 3, 10, 1, 5))
        val dup = fx.alarmCoordinator.handleAlarm(
            HydrationAlarmPayload(
                action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = rev,
                triggerKind = HydrationTriggerKind.REGULAR,
                plannedTriggerEpochMs = slot0101,
            ),
        )
        assertFalse(dup.deliveredNotification)
        assertEquals(HydrationTriggerOutcome.SUPPRESS_DUPLICATE_SLOT, dup.outcome)
        assertEquals(0, fx.notificationBackend.postCount)
        assertEquals(
            HydrationDeliveryOutcome.SUPPRESSED_DUPLICATE_SLOT.id,
            fx.store.readActiveState().lastDeliveryOutcome,
        )

        // Next regular slot 01:31 succeeds, sets lastFiredSlotEpochMs, clears lastAttemptedSlotEpochMs and error.
        fx.setNow(slot0131)
        val posted = fx.alarmCoordinator.handleAlarm(
            HydrationAlarmPayload(
                action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = rev,
                triggerKind = HydrationTriggerKind.REGULAR,
                plannedTriggerEpochMs = slot0131,
            ),
        )
        assertTrue(posted.deliveredNotification)
        val afterPost = fx.store.readActiveState()
        assertEquals(slot0131, afterPost.lastFiredSlotEpochMs)
        assertNull(afterPost.lastAttemptedSlotEpochMs)
        assertEquals(slot0131, afterPost.lastNotificationPostedEpochMs)
        assertEquals(HydrationDeliveryOutcome.NOTIFICATION_POSTED.id, afterPost.lastDeliveryOutcome)
        assertNull(afterPost.lastErrorCategory)
        assertEquals(HydrationDeliveryOutcome.ALARM_SCHEDULED.id, afterPost.lastScheduleOutcome)
        assertEquals(
            listOf(
                HydrationDeliveryOutcome.ALARM_RECEIVED,
                HydrationDeliveryOutcome.NOTIFICATION_POST_FAILED,
                HydrationDeliveryOutcome.ALARM_SCHEDULED,
                HydrationDeliveryOutcome.ALARM_RECEIVED,
                HydrationDeliveryOutcome.SUPPRESSED_DUPLICATE_SLOT,
                HydrationDeliveryOutcome.ALARM_SCHEDULED,
                HydrationDeliveryOutcome.ALARM_RECEIVED,
                HydrationDeliveryOutcome.NOTIFICATION_POSTED,
                HydrationDeliveryOutcome.ALARM_SCHEDULED,
            ),
            afterPost.deliveryEventHistory.map { it.outcome },
        )
    }

    @Test
    fun alarmCoordinator_recordsChannelDisabledLateDeliveryAndNextAlarmFailure() {
        val slot0101 = epochMs(2026, 3, 10, 1, 1)
        val late0114 = epochMs(2026, 3, 10, 1, 14)
        val fx = fixture(late0114)
        fx.store.activateOwner(ownerA)
        val rev = fx.store.saveOwnerSettings(ownerA, true, 1, 0, 30, true).value!!.scheduleRevision

        // Channel disabled -> SUPPRESSED_CHANNEL_DISABLED outcome recorded with sanitized category.
        fx.notificationBackend.channelStateOverride = HydrationChannelState.DISABLED
        val channelDisabled = fx.alarmCoordinator.handleAlarm(
            HydrationAlarmPayload(
                action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = rev,
                triggerKind = HydrationTriggerKind.REGULAR,
                plannedTriggerEpochMs = slot0101,
            ),
        )
        assertFalse(channelDisabled.deliveredNotification)
        assertTrue(channelDisabled.permissionDenied)
        assertEquals(
            HydrationDeliveryOutcome.SUPPRESSED_CHANNEL_DISABLED.id,
            fx.store.readActiveState().lastDeliveryOutcome,
        )
        assertEquals(
            HydrationDiagnosticErrorCategory.CHANNEL_DISABLED,
            fx.store.readActiveState().lastErrorCategory,
        )

        // Restore channel and simulate late 01:01 received at 01:14 on fresh slot, with next alarm registration failing.
        fx.scheduler.cancelPendingAlarmOnly()
        fx.store.saveOwnerSettings(ownerA, true, 1, 0, 30, true)
        fx.store.updateScheduleRuntimeState(
            ownerA,
            clearLastAttemptedSlot = true,
            clearNextPlannedTrigger = true,
            clearLastScheduledMetadata = true,
        )
        fx.notificationBackend.channelStateOverride = null
        fx.alarmBackend.failNextSchedule = HydrationAlarmScheduleResult(
            scheduled = false,
            errorCategory = HydrationDiagnosticErrorCategory.SECURITY_EXCEPTION,
        )
        val nextAlarmFail = fx.alarmCoordinator.handleAlarm(
            HydrationAlarmPayload(
                action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = rev,
                triggerKind = HydrationTriggerKind.REGULAR,
                plannedTriggerEpochMs = slot0101,
            ),
        )
        assertTrue(nextAlarmFail.deliveredNotification)
        assertEquals(HydrationScheduleSyncStatus.SCHEDULE_FAILED, nextAlarmFail.scheduleSyncStatus)
        assertNull(fx.alarmBackend.activeAlarm)
        val afterFailure = fx.store.readActiveState()
        assertEquals(slot0101, afterFailure.lastFiredSlotEpochMs)
        assertEquals(late0114, afterFailure.lastNotificationPostedEpochMs)
        // Delivery outcome and error stay intact as NOTIFICATION_POSTED; next-alarm failure stays in separated fields.
        assertEquals(HydrationDeliveryOutcome.NOTIFICATION_POSTED.id, afterFailure.lastDeliveryOutcome)
        assertNull(afterFailure.lastErrorCategory)
        assertEquals(HydrationDeliveryOutcome.NEXT_ALARM_SCHEDULE_FAILED.id, afterFailure.lastScheduleOutcome)
        assertEquals(HydrationDiagnosticErrorCategory.SECURITY_EXCEPTION, afterFailure.lastScheduleErrorCategory)
        assertEquals(
            listOf(
                HydrationDeliveryOutcome.ALARM_RECEIVED,
                HydrationDeliveryOutcome.NOTIFICATION_POSTED,
                HydrationDeliveryOutcome.NEXT_ALARM_SCHEDULE_FAILED,
            ),
            afterFailure.deliveryEventHistory.takeLast(3).map { it.outcome },
        )
        val postedEvent = afterFailure.deliveryEventHistory.last {
            it.outcome == HydrationDeliveryOutcome.NOTIFICATION_POSTED
        }
        assertEquals(late0114, postedEvent.eventEpochMs)
        assertEquals(slot0101, postedEvent.plannedSlotEpochMs)
        assertNull(postedEvent.errorCategory)
    }

    @Test
    fun systemCoordinator_clearsFutureLastAttemptedSlotOnClockAdjustment() {
        val fx = fixture(epochMs(2026, 3, 10, 14, 0))
        fx.store.activateOwner(ownerA)
        fx.store.saveOwnerSettings(ownerA, true, 8 * 60, 21 * 60, 60, true)
        fx.store.updateScheduleRuntimeState(
            ownerUserId = ownerA,
            lastAttemptedSlotEpochMs = epochMs(2026, 3, 10, 14, 0),
        )

        fx.setNow(epochMs(2026, 3, 10, 11, 10))
        val res = fx.systemCoordinator.handleAction(Intent.ACTION_TIME_CHANGED)
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, res.scheduleSyncStatus)
        assertNull(fx.store.readActiveState().lastAttemptedSlotEpochMs)
        assertEquals(epochMs(2026, 3, 10, 12, 0), fx.alarmBackend.activeAlarm?.plannedTriggerEpochMs)
    }

    @Test
    fun alarmCoordinator_recordsEverySuppressionReasonExplicitlyInDiagnosticsAndHistory() {
        val slot0900 = epochMs(2026, 3, 10, 9, 0)
        val fx = fixture(slot0900)
        fx.store.activateOwner(ownerA)
        val rev = fx.store.saveOwnerSettings(ownerA, true, 8 * 60, 21 * 60, 60, true).value!!.scheduleRevision

        // 1. Stale revision (missing extras) -> SUPPRESSED_STALE_REVISION.
        fx.alarmCoordinator.handleAlarm(
            HydrationAlarmPayload(
                action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = null,
                triggerKind = HydrationTriggerKind.REGULAR,
                plannedTriggerEpochMs = slot0900,
            ),
        )
        assertEquals(
            HydrationDeliveryOutcome.SUPPRESSED_STALE_REVISION.id,
            fx.store.readActiveState().lastDeliveryOutcome,
        )

        // 2. Stale revision (outdated revision) -> SUPPRESSED_STALE_REVISION.
        fx.alarmCoordinator.handleAlarm(
            HydrationAlarmPayload(
                action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = 1L,
                triggerKind = HydrationTriggerKind.REGULAR,
                plannedTriggerEpochMs = slot0900,
            ),
        )
        assertEquals(
            HydrationDeliveryOutcome.SUPPRESSED_STALE_REVISION.id,
            fx.store.readActiveState().lastDeliveryOutcome,
        )

        // 3. Owner mismatch -> SUPPRESSED_OWNER_MISMATCH without polluting ownerA's planned slot.
        fx.alarmCoordinator.handleAlarm(
            HydrationAlarmPayload(
                action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                ownerUserId = ownerB,
                scheduleRevision = rev,
                triggerKind = HydrationTriggerKind.REGULAR,
                plannedTriggerEpochMs = epochMs(2026, 3, 10, 23, 59),
            ),
        )
        val afterMismatch = fx.store.readActiveState()
        assertEquals(HydrationDeliveryOutcome.SUPPRESSED_OWNER_MISMATCH.id, afterMismatch.lastDeliveryOutcome)
        assertEquals(slot0900, afterMismatch.lastAlarmPlannedEpochMs)

        // 4. Snooze active -> SUPPRESSED_SNOOZE_ACTIVE.
        fx.store.updateScheduleRuntimeState(
            ownerUserId = ownerA,
            snoozeUntilEpochMs = epochMs(2026, 3, 10, 9, 45),
        )
        fx.alarmCoordinator.handleAlarm(
            HydrationAlarmPayload(
                action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = rev,
                triggerKind = HydrationTriggerKind.REGULAR,
                plannedTriggerEpochMs = slot0900,
            ),
        )
        assertEquals(
            HydrationDeliveryOutcome.SUPPRESSED_SNOOZE_ACTIVE.id,
            fx.store.readActiveState().lastDeliveryOutcome,
        )
        fx.store.updateScheduleRuntimeState(ownerUserId = ownerA, clearSnooze = true)

        // 5. Duplicate slot -> SUPPRESSED_DUPLICATE_SLOT.
        fx.store.updateScheduleRuntimeState(ownerUserId = ownerA, lastFiredSlotEpochMs = slot0900)
        fx.alarmCoordinator.handleAlarm(
            HydrationAlarmPayload(
                action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = rev,
                triggerKind = HydrationTriggerKind.REGULAR,
                plannedTriggerEpochMs = slot0900,
            ),
        )
        assertEquals(
            HydrationDeliveryOutcome.SUPPRESSED_DUPLICATE_SLOT.id,
            fx.store.readActiveState().lastDeliveryOutcome,
        )

        // 6. Outside active window -> SUPPRESSED_OUTSIDE_ACTIVE_WINDOW.
        fx.setNow(epochMs(2026, 3, 10, 22, 0))
        fx.alarmCoordinator.handleAlarm(
            HydrationAlarmPayload(
                action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = rev,
                triggerKind = HydrationTriggerKind.REGULAR,
                plannedTriggerEpochMs = epochMs(2026, 3, 10, 22, 0),
            ),
        )
        assertEquals(
            HydrationDeliveryOutcome.SUPPRESSED_OUTSIDE_ACTIVE_WINDOW.id,
            fx.store.readActiveState().lastDeliveryOutcome,
        )

        // 7. Goal reached -> SUPPRESSED_GOAL_REACHED.
        fx.setNow(epochMs(2026, 3, 10, 10, 0))
        fx.store.updateHydrationSnapshot(ownerA, "2026-03-10", 3000, 2500)
        fx.alarmCoordinator.handleAlarm(
            HydrationAlarmPayload(
                action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = rev,
                triggerKind = HydrationTriggerKind.REGULAR,
                plannedTriggerEpochMs = epochMs(2026, 3, 10, 10, 0),
            ),
        )
        assertEquals(
            HydrationDeliveryOutcome.SUPPRESSED_GOAL_REACHED.id,
            fx.store.readActiveState().lastDeliveryOutcome,
        )

        // 8. Reminders disabled -> SUPPRESSED_DISABLED.
        val disabledRev = fx.store.saveOwnerSettings(ownerA, false, 8 * 60, 21 * 60, 60, true).value!!.scheduleRevision
        fx.alarmCoordinator.handleAlarm(
            HydrationAlarmPayload(
                action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = disabledRev,
                triggerKind = HydrationTriggerKind.REGULAR,
                plannedTriggerEpochMs = epochMs(2026, 3, 10, 10, 0),
            ),
        )
        assertEquals(
            HydrationDeliveryOutcome.SUPPRESSED_DISABLED.id,
            fx.store.readActiveState().lastDeliveryOutcome,
        )

        val historyOutcomes = fx.store.readActiveState().deliveryEventHistory.map { it.outcome }.toSet()
        assertTrue(HydrationDeliveryOutcome.SUPPRESSED_STALE_REVISION in historyOutcomes)
        assertTrue(HydrationDeliveryOutcome.SUPPRESSED_OWNER_MISMATCH in historyOutcomes)
        assertTrue(HydrationDeliveryOutcome.SUPPRESSED_SNOOZE_ACTIVE in historyOutcomes)
        assertTrue(HydrationDeliveryOutcome.SUPPRESSED_DUPLICATE_SLOT in historyOutcomes)
        assertTrue(HydrationDeliveryOutcome.SUPPRESSED_OUTSIDE_ACTIVE_WINDOW in historyOutcomes)
        assertTrue(HydrationDeliveryOutcome.SUPPRESSED_GOAL_REACHED in historyOutcomes)
        assertTrue(HydrationDeliveryOutcome.SUPPRESSED_DISABLED in historyOutcomes)
    }

    @Test
    fun alarmCoordinator_deliberateRetryAfterFailureDeliversWithoutReFiringPreviousSlot() {
        val slot0900 = epochMs(2026, 3, 10, 9, 0)
        val slot0930 = epochMs(2026, 3, 10, 9, 30)
        val slot1000 = epochMs(2026, 3, 10, 10, 0)
        val fx = fixture(slot0900)
        fx.store.activateOwner(ownerA)
        val rev = fx.store.saveOwnerSettingsAndSnapshot(
            ownerUserId = ownerA,
            enabled = true,
            startMinuteOfDay = 8 * 60,
            endMinuteOfDay = 21 * 60,
            intervalMinutes = 30,
            pauseWhenDailyGoalReached = true,
            updateSnapshot = false,
        ).value!!.scheduleRevision

        // Consecutive slot 1: 09:00 delivers.
        val first = fx.alarmCoordinator.handleAlarm(
            HydrationAlarmPayload(
                action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = rev,
                triggerKind = HydrationTriggerKind.REGULAR,
                plannedTriggerEpochMs = slot0900,
            ),
        )
        assertTrue(first.deliveredNotification)
        assertEquals(slot0900, fx.store.readActiveState().lastFiredSlotEpochMs)

        // Slot 2: 09:30 fails permission check -> recorded as attempted, never as fired.
        fx.setNow(slot0930)
        fx.notificationBackend.permissionAllowed = false
        val failedAttempt = fx.alarmCoordinator.handleAlarm(
            HydrationAlarmPayload(
                action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = rev,
                triggerKind = HydrationTriggerKind.REGULAR,
                plannedTriggerEpochMs = slot0930,
            ),
        )
        assertFalse(failedAttempt.deliveredNotification)
        assertEquals(slot0900, fx.store.readActiveState().lastFiredSlotEpochMs)
        assertEquals(slot0930, fx.store.readActiveState().lastAttemptedSlotEpochMs)

        // User restores permissions & runs deliberate Save & Activate -> clears failed attempt ONLY.
        fx.setNow(epochMs(2026, 3, 10, 9, 35))
        fx.notificationBackend.permissionAllowed = true
        fx.store.saveOwnerSettingsAndSnapshot(
            ownerUserId = ownerA,
            enabled = true,
            startMinuteOfDay = 8 * 60,
            endMinuteOfDay = 21 * 60,
            intervalMinutes = 30,
            pauseWhenDailyGoalReached = true,
            updateSnapshot = false,
        )
        assertNull(fx.store.readActiveState().lastAttemptedSlotEpochMs)
        assertEquals(slot0900, fx.store.readActiveState().lastFiredSlotEpochMs)

        // Deliberate retry of 09:30 delivers, while earlier 09:00 remains protected against duplicates.
        val retried = fx.alarmCoordinator.handleAlarm(
            HydrationAlarmPayload(
                action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = rev,
                triggerKind = HydrationTriggerKind.REGULAR,
                plannedTriggerEpochMs = slot0930,
            ),
        )
        assertTrue(retried.deliveredNotification)
        assertEquals(slot0930, fx.store.readActiveState().lastFiredSlotEpochMs)
        assertEquals(slot1000, fx.alarmBackend.activeAlarm?.plannedTriggerEpochMs)
    }

    @Test
    fun asyncDispatch_callsPendingResultFinishOnSuccessExceptionAndRejectedExecutor() {
        val fx = fixture(epochMs(2026, 3, 10, 10, 0))
        fx.store.activateOwner(ownerA)
        val rev = fx.store.saveOwnerSettings(ownerA, true, 8 * 60, 21 * 60, 60, true).value!!.scheduleRevision

        // 1. Success path finishes PendingResult once after delivery & scheduling complete.
        val directExecutor = Executor { runnable -> runnable.run() }
        val finishSuccess = AtomicInteger(0)
        dispatchAlarmAsync(
            pendingResult = HydrationPendingResult { finishSuccess.incrementAndGet() },
            executor = directExecutor,
            work = {
                fx.alarmCoordinator.handleAlarm(
                    HydrationAlarmPayload(
                        action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                        ownerUserId = ownerA,
                        scheduleRevision = rev,
                        triggerKind = HydrationTriggerKind.REGULAR,
                        plannedTriggerEpochMs = epochMs(2026, 3, 10, 10, 0),
                    ),
                )
            },
        )
        assertEquals(1, finishSuccess.get())
        assertEquals(1, fx.notificationBackend.postCount)
        assertEquals(epochMs(2026, 3, 10, 11, 0), fx.alarmBackend.activeAlarm?.plannedTriggerEpochMs)

        // 2. RuntimeException inside receiver work records sanitized error AND calls PendingResult.finish() once.
        val finishFailure = AtomicInteger(0)
        dispatchAlarmAsync(
            pendingResult = HydrationPendingResult { finishFailure.incrementAndGet() },
            executor = directExecutor,
            work = { throw IllegalStateException("Unexpected OS binder failure for user@example.com") },
            onRuntimeError = {
                fx.store.recordActiveOwnerErrorBestEffort(
                    outcome = HydrationDeliveryOutcome.NOTIFICATION_POST_FAILED,
                    errorCategory = HydrationDiagnosticErrorCategory.RECEIVER_RUNTIME_ERROR,
                )
            },
        )
        assertEquals(1, finishFailure.get())
        val afterCrash = fx.store.readActiveState()
        assertEquals(HydrationDeliveryOutcome.NOTIFICATION_POST_FAILED.id, afterCrash.lastDeliveryOutcome)
        assertEquals(HydrationDiagnosticErrorCategory.RECEIVER_RUNTIME_ERROR, afterCrash.lastErrorCategory)
        assertEquals(
            HydrationDeliveryOutcome.NOTIFICATION_POST_FAILED,
            afterCrash.deliveryEventHistory.last().outcome,
        )

        // 3. Rejected execution still guarantees PendingResult.finish() runs once.
        val finishRejected = AtomicInteger(0)
        dispatchAlarmAsync(
            pendingResult = HydrationPendingResult { finishRejected.incrementAndGet() },
            executor = Executor { _ -> throw RejectedExecutionException("Queue full") },
            work = {},
        )
        assertEquals(1, finishRejected.get())
    }

    @Test
    fun alarmCoordinator_serializesConcurrentAlarmHandlingWithoutDuplicatesOrHistoryCorruption() {
        val slot1000 = epochMs(2026, 3, 10, 10, 0)
        val fx = fixture(slot1000)
        fx.store.activateOwner(ownerA)
        val rev = fx.store.saveOwnerSettings(ownerA, true, 8 * 60, 21 * 60, 60, true).value!!.scheduleRevision

        val pool = Executors.newFixedThreadPool(4)
        val startGate = CountDownLatch(1)
        val doneGate = CountDownLatch(4)
        val deliveredCount = AtomicInteger(0)
        val duplicateSuppressedCount = AtomicInteger(0)
        val finishCount = AtomicInteger(0)

        try {
            repeat(4) {
                pool.submit {
                    startGate.await(2, TimeUnit.SECONDS)
                    dispatchAlarmAsync(
                        pendingResult = HydrationPendingResult { finishCount.incrementAndGet() },
                        executor = Executor { r -> r.run() },
                        work = {
                            val result = fx.alarmCoordinator.handleAlarm(
                                HydrationAlarmPayload(
                                    action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                                    ownerUserId = ownerA,
                                    scheduleRevision = rev,
                                    triggerKind = HydrationTriggerKind.REGULAR,
                                    plannedTriggerEpochMs = slot1000,
                                ),
                            )
                            if (result.deliveredNotification) {
                                deliveredCount.incrementAndGet()
                            } else if (result.outcome == HydrationTriggerOutcome.SUPPRESS_DUPLICATE_SLOT) {
                                duplicateSuppressedCount.incrementAndGet()
                            }
                        },
                    )
                    doneGate.countDown()
                }
            }
            startGate.countDown()
            assertTrue(doneGate.await(5, TimeUnit.SECONDS))
        } finally {
            pool.shutdownNow()
        }

        assertEquals(4, finishCount.get())
        assertEquals(1, deliveredCount.get())
        assertEquals(3, duplicateSuppressedCount.get())
        assertEquals(1, fx.notificationBackend.postCount)
        val state = fx.store.readActiveState()
        assertEquals(slot1000, state.lastFiredSlotEpochMs)
        assertEquals(1, state.deliveryEventHistory.count { it.outcome == HydrationDeliveryOutcome.NOTIFICATION_POSTED })
        assertEquals(3, state.deliveryEventHistory.count { it.outcome == HydrationDeliveryOutcome.SUPPRESSED_DUPLICATE_SLOT })
    }

    @Test
    fun payloadParsers_handleNullIntentsSafelyAndCoordinatorsRejectMalformedInputs() {
        val nullAlarmPayload = HydrationAlarmPayload.fromIntent(null)
        assertNull(nullAlarmPayload.action)
        assertNull(nullAlarmPayload.ownerUserId)
        assertNull(nullAlarmPayload.scheduleRevision)
        assertNull(nullAlarmPayload.triggerKind)
        assertNull(nullAlarmPayload.plannedTriggerEpochMs)

        val nullSnoozePayload = HydrationSnoozeActionPayload.fromIntent(null)
        assertNull(nullSnoozePayload.action)
        assertNull(nullSnoozePayload.snoozeMinutes)
        assertNull(nullSnoozePayload.ownerUserId)
        assertNull(nullSnoozePayload.scheduleRevision)

        val fx = fixture(epochMs(2026, 3, 10, 10, 0))
        fx.store.activateOwner(ownerA)
        val rev = fx.store.saveOwnerSettings(ownerA, true, 8 * 60, 21 * 60, 60, true).value!!.scheduleRevision
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, fx.scheduler.syncSchedule().status)
        val scheduledSlot = fx.alarmBackend.activeAlarm!!.plannedTriggerEpochMs

        // Null/wrong action alarm payloads are ignored cleanly with zero side effects.
        val nullAlarmResult = fx.alarmCoordinator.handleAlarm(nullAlarmPayload)
        assertFalse(nullAlarmResult.handled)
        assertFalse(nullAlarmResult.deliveredNotification)
        val wrongActionResult = fx.alarmCoordinator.handleAlarm(
            HydrationAlarmPayload(
                action = "com.example.fittrack.OTHER_ACTION",
                ownerUserId = ownerA,
                scheduleRevision = rev,
                triggerKind = HydrationTriggerKind.REGULAR,
                plannedTriggerEpochMs = scheduledSlot,
            ),
        )
        assertFalse(wrongActionResult.handled)
        assertEquals(0, fx.notificationBackend.postCount)

        // Missing owner or missing triggerKind is suppressed as stale revision while rescheduling active owner.
        val missingOwner = fx.alarmCoordinator.handleAlarm(
            HydrationAlarmPayload(
                action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                ownerUserId = null,
                scheduleRevision = rev,
                triggerKind = HydrationTriggerKind.REGULAR,
                plannedTriggerEpochMs = scheduledSlot,
            ),
        )
        assertTrue(missingOwner.handled)
        assertFalse(missingOwner.deliveredNotification)
        assertEquals(HydrationTriggerOutcome.SUPPRESS_STALE_REVISION, missingOwner.outcome)
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, missingOwner.scheduleSyncStatus)

        val missingKind = fx.alarmCoordinator.handleAlarm(
            HydrationAlarmPayload(
                action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = rev,
                triggerKind = null,
                plannedTriggerEpochMs = scheduledSlot,
            ),
        )
        assertEquals(HydrationTriggerOutcome.SUPPRESS_STALE_REVISION, missingKind.outcome)

        // Malformed owner UUID is suppressed as owner mismatch without altering valid owner's schedule.
        val badUuidOwner = fx.alarmCoordinator.handleAlarm(
            HydrationAlarmPayload(
                action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                ownerUserId = "not-a-valid-uuid",
                scheduleRevision = rev,
                triggerKind = HydrationTriggerKind.REGULAR,
                plannedTriggerEpochMs = scheduledSlot,
            ),
        )
        assertEquals(HydrationTriggerOutcome.SUPPRESS_OWNER_MISMATCH, badUuidOwner.outcome)
        assertEquals(scheduledSlot, fx.alarmBackend.activeAlarm?.plannedTriggerEpochMs)

        // Null/wrong action and null minutes in snooze coordinator reject without dismissing or cancelling.
        assertFalse(fx.actionCoordinator.handleAction(nullSnoozePayload).handled)
        assertEquals(
            HydrationSnoozeActionOutcome.REJECTED_MALFORMED,
            fx.actionCoordinator.handleAction(
                HydrationSnoozeActionPayload(
                    action = HydrationNotificationManager.ACTION_SNOOZE_HYDRATION,
                    snoozeMinutes = null,
                    ownerUserId = ownerA,
                    scheduleRevision = rev,
                ),
            ).outcome,
        )
        assertEquals(0, fx.notificationBackend.cancelCount)

        // Stale revision on snooze dismisses notification but keeps active schedule intact.
        val staleSnooze = fx.actionCoordinator.handleAction(
            HydrationSnoozeActionPayload(
                action = HydrationNotificationManager.ACTION_SNOOZE_HYDRATION,
                snoozeMinutes = 15,
                ownerUserId = ownerA,
                scheduleRevision = null,
            ),
        )
        assertTrue(staleSnooze.handled)
        assertEquals(HydrationSnoozeActionOutcome.REJECTED_STALE_REVISION, staleSnooze.outcome)
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, staleSnooze.scheduleSyncStatus)

        // Disabled settings reject snooze with CANCELLED status and cancel pending alarm.
        val disabledRev = fx.store.saveOwnerSettings(ownerA, false, 8 * 60, 21 * 60, 60, true).value!!.scheduleRevision
        val disabledSnooze = fx.actionCoordinator.handleAction(
            HydrationSnoozeActionPayload(
                action = HydrationNotificationManager.ACTION_SNOOZE_HYDRATION,
                snoozeMinutes = 15,
                ownerUserId = ownerA,
                scheduleRevision = disabledRev,
            ),
        )
        assertTrue(disabledSnooze.handled)
        assertEquals(HydrationSnoozeActionOutcome.REJECTED_DISABLED, disabledSnooze.outcome)
        assertEquals(HydrationScheduleSyncStatus.CANCELLED, disabledSnooze.scheduleSyncStatus)
        assertNull(fx.alarmBackend.activeAlarm)

        // System receiver ignores null action and cancels when signed out or disabled.
        assertFalse(fx.systemCoordinator.handleAction(null).handled)
        val bootWhileDisabled = fx.systemCoordinator.handleAction(Intent.ACTION_BOOT_COMPLETED)
        assertTrue(bootWhileDisabled.handled)
        assertEquals(HydrationScheduleSyncStatus.CANCELLED, bootWhileDisabled.scheduleSyncStatus)
        fx.store.signOut()
        val bootSignedOut = fx.systemCoordinator.handleAction(Intent.ACTION_BOOT_COMPLETED)
        assertTrue(bootSignedOut.handled)
        assertEquals(HydrationScheduleSyncStatus.CANCELLED, bootSignedOut.scheduleSyncStatus)
    }

    @Test
    fun alarmCoordinator_handlesNotificationThrowUnsupportedSchemaAndSnoozeTriggerDelivery() {
        val tSnoozeTrigger = epochMs(2026, 3, 10, 10, 30)
        val tThrowTrigger = epochMs(2026, 3, 10, 11, 0)
        val fx = fixture(tSnoozeTrigger)
        fx.store.activateOwner(ownerA)
        val rev = fx.store.saveOwnerSettings(ownerA, true, 8 * 60, 21 * 60, 60, true).value!!.scheduleRevision
        fx.store.updateScheduleRuntimeState(
            ownerUserId = ownerA,
            snoozeUntilEpochMs = tSnoozeTrigger,
        )

        // 1. Scheduled SNOOZE trigger fires cleanly, clears snooze, and chains next regular 11:00 slot.
        val snoozeFired = fx.alarmCoordinator.handleAlarm(
            HydrationAlarmPayload(
                action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = rev,
                triggerKind = HydrationTriggerKind.SNOOZE,
                plannedTriggerEpochMs = tSnoozeTrigger,
            ),
        )
        assertTrue(snoozeFired.deliveredNotification)
        assertEquals(HydrationTriggerOutcome.DELIVER, snoozeFired.outcome)
        assertNull(fx.store.readActiveState().snoozeUntilEpochMs)
        assertEquals(tSnoozeTrigger, fx.store.readActiveState().lastFiredSlotEpochMs)
        assertEquals(tThrowTrigger, fx.alarmBackend.activeAlarm?.plannedTriggerEpochMs)

        // 2. RuntimeException thrown directly by NotificationManager backend is caught cleanly,
        // records NOTIFICATION_POST_FAILED + RUNTIME_EXCEPTION + attempted slot, and chains 12:00.
        fx.setNow(tThrowTrigger)
        fx.notificationBackend.throwOnPost = SecurityException("Binder crash during notify")
        val throwResult = fx.alarmCoordinator.handleAlarm(
            HydrationAlarmPayload(
                action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = rev,
                triggerKind = HydrationTriggerKind.REGULAR,
                plannedTriggerEpochMs = tThrowTrigger,
            ),
        )
        assertFalse(throwResult.deliveredNotification)
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, throwResult.scheduleSyncStatus)
        val afterThrow = fx.store.readActiveState()
        assertEquals(HydrationDeliveryOutcome.NOTIFICATION_POST_FAILED.id, afterThrow.lastDeliveryOutcome)
        assertEquals(HydrationDiagnosticErrorCategory.RUNTIME_EXCEPTION, afterThrow.lastErrorCategory)
        assertEquals(tThrowTrigger, afterThrow.lastAttemptedSlotEpochMs)
        assertEquals(tSnoozeTrigger, afterThrow.lastFiredSlotEpochMs)
        assertEquals(epochMs(2026, 3, 10, 12, 0), fx.alarmBackend.activeAlarm?.plannedTriggerEpochMs)

        // 3. Unsupported storage schema cancels alarms safely across alarm, snooze, and system coordinators.
        fx.storage.putRaw(HydrationReminderStore.KEY_SCHEMA_VERSION, 999)
        val badSchemaAlarm = fx.alarmCoordinator.handleAlarm(
            HydrationAlarmPayload(
                action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = rev,
                triggerKind = HydrationTriggerKind.REGULAR,
                plannedTriggerEpochMs = epochMs(2026, 3, 10, 12, 0),
            ),
        )
        assertEquals(HydrationTriggerOutcome.SUPPRESS_NO_ACTIVE_OWNER, badSchemaAlarm.outcome)
        assertNull(fx.alarmBackend.activeAlarm)
        assertEquals(
            HydrationSnoozeActionOutcome.REJECTED_NO_ACTIVE_OWNER,
            fx.actionCoordinator.handleAction(
                HydrationSnoozeActionPayload(
                    action = HydrationNotificationManager.ACTION_SNOOZE_HYDRATION,
                    snoozeMinutes = 15,
                    ownerUserId = ownerA,
                    scheduleRevision = rev,
                ),
            ).outcome,
        )
        assertEquals(
            HydrationScheduleSyncStatus.CANCELLED,
            fx.systemCoordinator.handleAction(Intent.ACTION_MY_PACKAGE_REPLACED).scheduleSyncStatus,
        )
    }

    @Test
    fun asyncDispatch_handlesPendingResultFinishExceptionAndDoubleErrorGracefully() {
        val finishAttempts = AtomicInteger(0)
        dispatchAlarmAsync(
            pendingResult = HydrationPendingResult {
                finishAttempts.incrementAndGet()
                throw IllegalStateException("Already finished PendingResult")
            },
            executor = Executor { runnable -> runnable.run() },
            work = { throw IllegalStateException("Worker failed") },
            onRuntimeError = { throw IllegalStateException("Diagnostics storage failed") },
        )
        assertEquals(1, finishAttempts.get())
    }

    @Test
    fun alarmCoordinator_endToEndFullDay1201To1200ChainAndMissingAlarmRecoveryAcrossMidnight() {
        val slot2331 = epochMs(2026, 3, 10, 23, 31)
        val late000030 = epochMs(2026, 3, 11, 0, 0) + 30_000L
        val slot0001 = epochMs(2026, 3, 11, 0, 1)
        val slot0031 = epochMs(2026, 3, 11, 0, 31)
        val slot0101 = epochMs(2026, 3, 11, 1, 1)
        val slot0131 = epochMs(2026, 3, 11, 1, 31)
        val late0133 = epochMs(2026, 3, 11, 1, 33)
        val slot0201 = epochMs(2026, 3, 11, 2, 1)

        val fx = fixture(late000030)
        fx.store.activateOwner(ownerA)
        val rev = fx.store.saveOwnerSettings(ownerA, true, 1, 0, 30, true).value!!.scheduleRevision

        // Late 23:31 firing at 00:00:30 delivers once and chains 00:01 seamlessly across midnight.
        val late2331Res = fx.alarmCoordinator.handleAlarm(
            HydrationAlarmPayload(
                action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = rev,
                triggerKind = HydrationTriggerKind.REGULAR,
                plannedTriggerEpochMs = slot2331,
            ),
        )
        assertTrue(late2331Res.deliveredNotification)
        assertEquals(slot2331, fx.store.readActiveState().lastFiredSlotEpochMs)
        assertEquals(slot0001, fx.alarmBackend.activeAlarm?.plannedTriggerEpochMs)

        // Subsequent 00:01, 00:31, 01:01, and late 01:31 (@ 01:33) slots all fire without gaps.
        val sequence = listOf(
            slot0001 to slot0001,
            slot0031 to slot0031,
            slot0101 to slot0101,
            slot0131 to late0133,
        )
        for ((plannedSlot, fireTime) in sequence) {
            fx.setNow(fireTime)
            val res = fx.alarmCoordinator.handleAlarm(
                HydrationAlarmPayload(
                    action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                    ownerUserId = ownerA,
                    scheduleRevision = rev,
                    triggerKind = HydrationTriggerKind.REGULAR,
                    plannedTriggerEpochMs = plannedSlot,
                ),
            )
            assertTrue("Expected delivery for slot $plannedSlot", res.deliveredNotification)
            assertEquals(plannedSlot, fx.store.readActiveState().lastFiredSlotEpochMs)
        }
        assertEquals(5, fx.notificationBackend.postCount)
        assertEquals(slot0201, fx.alarmBackend.activeAlarm?.plannedTriggerEpochMs)

        // Simulate OS dropping pending alarm token -> scheduler detects missing alarm and system recovery restores 02:01.
        fx.alarmBackend.forceMissingPendingAlarm = true
        assertFalse(fx.scheduler.hasPendingAlarm())
        val recovered = fx.systemCoordinator.handleAction(Intent.ACTION_TIME_CHANGED)
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, recovered.scheduleSyncStatus)
        assertTrue(fx.scheduler.hasPendingAlarm())
        assertEquals(slot0201, fx.alarmBackend.activeAlarm?.plannedTriggerEpochMs)
    }

    @Test
    fun alarmCoordinator_catchesUpPreservedOverdue1201WithFuture1231IntactAndSuppressesDuplicateReplay() {
        val slot1131 = epochMs(2026, 3, 10, 11, 31)
        val slot1201 = epochMs(2026, 3, 10, 12, 1)
        val slot1231 = epochMs(2026, 3, 10, 12, 31)
        val slot1301 = epochMs(2026, 3, 10, 13, 1)
        val fx = fixture(epochMs(2026, 3, 10, 11, 45))
        fx.store.activateOwner(ownerA)
        val rev = fx.store.saveOwnerSettings(ownerA, true, 1, 0, 30, true).value!!.scheduleRevision
        fx.store.updateScheduleRuntimeState(ownerA, lastFiredSlotEpochMs = slot1131)

        // Schedule 12:01 initially in 42003.
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, fx.scheduler.syncSchedule().status)
        assertEquals(slot1201, fx.alarmBackend.slots[42003]?.plannedTriggerEpochMs)

        // Routine sync at 12:02:08 preserves 12:01 (42003) and schedules 12:31 (42007).
        fx.setNow(epochMs(2026, 3, 10, 12, 2) + 8_000L)
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, fx.scheduler.syncSchedule().status)
        assertEquals(setOf(42003, 42007), fx.alarmBackend.slots.keys)

        // Delayed 12:01 arrives at 12:03 -> posts 1 notification, records OVERDUE_ALARM_CAUGHT_UP,
        // cleans up 42003, and keeps 12:31 intact in 42007 without cancel/re-create churn.
        fx.setNow(epochMs(2026, 3, 10, 12, 3))
        val historyCountBeforeCatchUp = fx.alarmBackend.scheduledHistory.size
        val caughtUp = fx.alarmCoordinator.handleAlarm(
            HydrationAlarmPayload(
                action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = rev,
                triggerKind = HydrationTriggerKind.REGULAR,
                plannedTriggerEpochMs = slot1201,
            ),
        )
        assertTrue(caughtUp.deliveredNotification)
        assertEquals(HydrationTriggerOutcome.DELIVER, caughtUp.outcome)
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, caughtUp.scheduleSyncStatus)
        assertEquals(1, fx.notificationBackend.postCount)
        assertEquals(historyCountBeforeCatchUp, fx.alarmBackend.scheduledHistory.size)
        assertEquals(setOf(42007), fx.alarmBackend.slots.keys)
        assertEquals(slot1231, fx.alarmBackend.slots[42007]?.plannedTriggerEpochMs)

        val stateAfterCatchUp = fx.store.readActiveState()
        assertEquals(slot1201, stateAfterCatchUp.lastFiredSlotEpochMs)
        assertNull(stateAfterCatchUp.preservedOverdueTriggerEpochMs)
        assertEquals(HydrationDeliveryOutcome.NOTIFICATION_POSTED.id, stateAfterCatchUp.lastDeliveryOutcome)
        assertTrue(
            stateAfterCatchUp.deliveryEventHistory.any {
                it.outcome == HydrationDeliveryOutcome.OVERDUE_ALARM_CAUGHT_UP &&
                    it.plannedSlotEpochMs == slot1201
            },
        )

        // Duplicate replay of 12:01 at 12:04 is strictly suppressed (no double notification).
        fx.setNow(epochMs(2026, 3, 10, 12, 4))
        val replay = fx.alarmCoordinator.handleAlarm(
            HydrationAlarmPayload(
                action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = rev,
                triggerKind = HydrationTriggerKind.REGULAR,
                plannedTriggerEpochMs = slot1201,
            ),
        )
        assertFalse(replay.deliveredNotification)
        assertEquals(HydrationTriggerOutcome.SUPPRESS_DUPLICATE_SLOT, replay.outcome)
        assertEquals(1, fx.notificationBackend.postCount)

        // Next regular slot 12:31 fires normally and chains 13:01.
        fx.setNow(slot1231)
        val regular1231 = fx.alarmCoordinator.handleAlarm(
            HydrationAlarmPayload(
                action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = rev,
                triggerKind = HydrationTriggerKind.REGULAR,
                plannedTriggerEpochMs = slot1231,
            ),
        )
        assertTrue(regular1231.deliveredNotification)
        assertEquals(2, fx.notificationBackend.postCount)
        assertEquals(slot1301, fx.alarmBackend.activeAlarm?.plannedTriggerEpochMs)
    }

    @Test
    fun alarmCoordinator_neverRecordsCaughtUpWhenPreservedOverdueDeliveryFailsOrIsSuppressed() {
        val slot1131 = epochMs(2026, 3, 10, 11, 31)
        val slot1201 = epochMs(2026, 3, 10, 12, 1)
        val slot1231 = epochMs(2026, 3, 10, 12, 31)
        val fx = fixture(epochMs(2026, 3, 10, 11, 45))
        fx.store.activateOwner(ownerA)
        val rev = fx.store.saveOwnerSettings(ownerA, true, 1, 0, 30, true).value!!.scheduleRevision
        fx.store.updateScheduleRuntimeState(ownerA, lastFiredSlotEpochMs = slot1131)

        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, fx.scheduler.syncSchedule().status)
        fx.setNow(epochMs(2026, 3, 10, 12, 2))
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, fx.scheduler.syncSchedule().status)

        // 1. Permission denied when delayed 12:01 delivers -> clears preserved overdue, keeps 12:31, NO OVERDUE_ALARM_CAUGHT_UP.
        fx.notificationBackend.permissionAllowed = false
        val denied = fx.alarmCoordinator.handleAlarm(
            HydrationAlarmPayload(
                action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = rev,
                triggerKind = HydrationTriggerKind.REGULAR,
                plannedTriggerEpochMs = slot1201,
            ),
        )
        assertFalse(denied.deliveredNotification)
        val stateAfterDeny = fx.store.readActiveState()
        assertEquals(HydrationDeliveryOutcome.SUPPRESSED_PERMISSION_DENIED.id, stateAfterDeny.lastDeliveryOutcome)
        assertNull(stateAfterDeny.preservedOverdueTriggerEpochMs)
        assertFalse(stateAfterDeny.deliveryEventHistory.any { it.outcome == HydrationDeliveryOutcome.OVERDUE_ALARM_CAUGHT_UP })
        assertEquals(slot1231, fx.alarmBackend.slots[42007]?.plannedTriggerEpochMs)

        // 2. Re-establish preserved overdue, then goal reaches before overdue fires -> SUPPRESSED_GOAL_REACHED + OVERDUE_ALARM_SUPERSEDED (no CAUGHT_UP).
        fx.notificationBackend.permissionAllowed = true
        fx.store.updateScheduleRuntimeState(ownerA, clearLastAttemptedSlot = true)
        fx.setNow(epochMs(2026, 3, 10, 12, 4))
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, fx.scheduler.syncSchedule().status)
        fx.store.updateScheduleRuntimeState(
            ownerUserId = ownerA,
            preservedOverdueTriggerEpochMs = slot1201,
            preservedOverdueRevision = rev,
            preservedOverdueTriggerKind = HydrationTriggerKind.REGULAR.id,
            preservedOverdueRequestCode = 42003,
        )
        fx.store.updateHydrationSnapshot(ownerA, "2026-03-10", 2500, 2500)
        val goalSuppressed = fx.alarmCoordinator.handleAlarm(
            HydrationAlarmPayload(
                action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = rev,
                triggerKind = HydrationTriggerKind.REGULAR,
                plannedTriggerEpochMs = slot1201,
            ),
        )
        assertFalse(goalSuppressed.deliveredNotification)
        assertEquals(HydrationTriggerOutcome.SUPPRESS_GOAL_REACHED, goalSuppressed.outcome)
        val afterGoal = fx.store.readActiveState()
        assertFalse(afterGoal.deliveryEventHistory.any { it.outcome == HydrationDeliveryOutcome.OVERDUE_ALARM_CAUGHT_UP })
        assertTrue(
            afterGoal.deliveryEventHistory.any {
                it.outcome == HydrationDeliveryOutcome.OVERDUE_ALARM_SUPERSEDED &&
                    it.plannedSlotEpochMs == slot1201
            },
        )
        assertEquals(epochMs(2026, 3, 11, 0, 1), fx.alarmBackend.activeAlarm?.plannedTriggerEpochMs)
    }

    @Test
    fun alarmCoordinator_handlesBoth1201And1231PendingWithoutDuplicateBurstNotifications() {
        val slot1131 = epochMs(2026, 3, 10, 11, 31)
        val slot1201 = epochMs(2026, 3, 10, 12, 1)
        val slot1231 = epochMs(2026, 3, 10, 12, 31)
        val slot1301 = epochMs(2026, 3, 10, 13, 1)

        // Order A: 12:31 fires at 12:32 BEFORE delayed 12:01 arrives -> 1 notification total, 12:01 superseded.
        val fxA = fixture(epochMs(2026, 3, 10, 11, 45))
        fxA.store.activateOwner(ownerA)
        val revA = fxA.store.saveOwnerSettings(ownerA, true, 1, 0, 30, true).value!!.scheduleRevision
        fxA.store.updateScheduleRuntimeState(ownerA, lastFiredSlotEpochMs = slot1131)
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, fxA.scheduler.syncSchedule().status)
        fxA.setNow(epochMs(2026, 3, 10, 12, 2))
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, fxA.scheduler.syncSchedule().status)

        fxA.setNow(epochMs(2026, 3, 10, 12, 32))
        val first1231 = fxA.alarmCoordinator.handleAlarm(
            HydrationAlarmPayload(
                action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = revA,
                triggerKind = HydrationTriggerKind.REGULAR,
                plannedTriggerEpochMs = slot1231,
            ),
        )
        assertTrue(first1231.deliveredNotification)
        assertEquals(slot1301, fxA.alarmBackend.activeAlarm?.plannedTriggerEpochMs)
        assertTrue(
            fxA.store.readActiveState().deliveryEventHistory.any {
                it.outcome == HydrationDeliveryOutcome.OVERDUE_ALARM_SUPERSEDED &&
                    it.plannedSlotEpochMs == slot1201
            },
        )
        val late1201After1231 = fxA.alarmCoordinator.handleAlarm(
            HydrationAlarmPayload(
                action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = revA,
                triggerKind = HydrationTriggerKind.REGULAR,
                plannedTriggerEpochMs = slot1201,
            ),
        )
        assertFalse(late1201After1231.deliveredNotification)
        assertEquals(HydrationTriggerOutcome.SUPPRESS_DUPLICATE_SLOT, late1201After1231.outcome)
        assertEquals(1, fxA.notificationBackend.postCount)

        // Order B: delayed 12:01 arrives at 12:32 BEFORE 12:31 fires -> 1 notification total, OVERDUE_ALARM_CAUGHT_UP,
        // lastFiredSlot advances to 12:31, schedules 13:01, and stray 12:31 is suppressed as duplicate.
        val fxB = fixture(epochMs(2026, 3, 10, 11, 45))
        fxB.store.activateOwner(ownerA)
        val revB = fxB.store.saveOwnerSettings(ownerA, true, 1, 0, 30, true).value!!.scheduleRevision
        fxB.store.updateScheduleRuntimeState(ownerA, lastFiredSlotEpochMs = slot1131)
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, fxB.scheduler.syncSchedule().status)
        fxB.setNow(epochMs(2026, 3, 10, 12, 2))
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, fxB.scheduler.syncSchedule().status)

        fxB.setNow(epochMs(2026, 3, 10, 12, 32))
        val first1201 = fxB.alarmCoordinator.handleAlarm(
            HydrationAlarmPayload(
                action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = revB,
                triggerKind = HydrationTriggerKind.REGULAR,
                plannedTriggerEpochMs = slot1201,
            ),
        )
        assertTrue(first1201.deliveredNotification)
        assertEquals(slot1231, fxB.store.readActiveState().lastFiredSlotEpochMs)
        assertEquals(slot1301, fxB.alarmBackend.activeAlarm?.plannedTriggerEpochMs)
        assertTrue(
            fxB.store.readActiveState().deliveryEventHistory.any {
                it.outcome == HydrationDeliveryOutcome.OVERDUE_ALARM_CAUGHT_UP
            },
        )
        val late1231After1201 = fxB.alarmCoordinator.handleAlarm(
            HydrationAlarmPayload(
                action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = revB,
                triggerKind = HydrationTriggerKind.REGULAR,
                plannedTriggerEpochMs = slot1231,
            ),
        )
        assertFalse(late1231After1201.deliveredNotification)
        assertEquals(HydrationTriggerOutcome.SUPPRESS_DUPLICATE_SLOT, late1231After1201.outcome)
        assertEquals(1, fxB.notificationBackend.postCount)
    }

    @Test
    fun systemCoordinator_bootCompletedClearsStalePreservedOverdueBeforeSync() {
        val fx = fixture(epochMs(2026, 3, 10, 12, 2))
        fx.store.activateOwner(ownerA)
        val rev = fx.store.saveOwnerSettings(ownerA, true, 1, 0, 30, true).value!!.scheduleRevision
        fx.store.updateScheduleRuntimeState(
            ownerUserId = ownerA,
            preservedOverdueTriggerEpochMs = epochMs(2026, 3, 10, 12, 1),
            preservedOverdueRevision = rev,
            preservedOverdueTriggerKind = HydrationTriggerKind.REGULAR.id,
            preservedOverdueRequestCode = 42003,
        )

        val bootResult = fx.systemCoordinator.handleAction(Intent.ACTION_BOOT_COMPLETED)
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, bootResult.scheduleSyncStatus)
        val state = fx.store.readActiveState()
        assertNull(state.preservedOverdueTriggerEpochMs)
        assertEquals(epochMs(2026, 3, 10, 12, 31), state.nextPlannedTriggerEpochMs)
        assertFalse(state.deliveryEventHistory.any { it.outcome == HydrationDeliveryOutcome.OVERDUE_ALARM_SUPERSEDED })
    }

    @Test
    fun fiveMinuteDiagnostic_deliversOverdueAndConsecutiveSlotsSuppressesDuplicatesAndRejectsStaleAfterNormalRestore() {
        val slot1000 = epochMs(2026, 3, 10, 10, 0)
        val slot1005 = epochMs(2026, 3, 10, 10, 5)
        val slot1010 = epochMs(2026, 3, 10, 10, 10)
        val slot1100 = epochMs(2026, 3, 10, 11, 0)
        val fx = fixture(epochMs(2026, 3, 10, 9, 58))
        fx.store.activateOwner(ownerA)
        val revDiag = fx.store.saveOwnerSettings(ownerA, true, 8 * 60, 21 * 60, 5, true).value!!.scheduleRevision

        // Schedule 10:00 in primary slot 42003, then advance to 10:01 so 10:00 is overdue + 10:05 in 42007.
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, fx.scheduler.syncSchedule().status)
        assertEquals(slot1000, fx.alarmBackend.slots[42003]?.plannedTriggerEpochMs)
        fx.setNow(epochMs(2026, 3, 10, 10, 1))
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, fx.scheduler.syncSchedule().status)
        assertEquals(setOf(42003, 42007), fx.alarmBackend.slots.keys)

        // Delayed 10:00 fires at 10:02 -> single notification on channel/ID, OVERDUE_ALARM_CAUGHT_UP recorded, 10:05 intact.
        fx.setNow(epochMs(2026, 3, 10, 10, 2))
        val caughtUp = fx.alarmCoordinator.handleAlarm(
            HydrationAlarmPayload(
                action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = revDiag,
                triggerKind = HydrationTriggerKind.REGULAR,
                plannedTriggerEpochMs = slot1000,
            ),
        )
        assertTrue(caughtUp.deliveredNotification)
        assertEquals(1, fx.notificationBackend.postCount)
        assertEquals(slot1005, fx.alarmBackend.slots[42007]?.plannedTriggerEpochMs)
        assertTrue(
            fx.store.readActiveState().deliveryEventHistory.any {
                it.outcome == HydrationDeliveryOutcome.OVERDUE_ALARM_CAUGHT_UP &&
                    it.plannedSlotEpochMs == slot1000
            },
        )

        // Duplicate replay of 10:00 at 10:03 -> strictly suppressed.
        fx.setNow(epochMs(2026, 3, 10, 10, 3))
        val duplicate = fx.alarmCoordinator.handleAlarm(
            HydrationAlarmPayload(
                action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = revDiag,
                triggerKind = HydrationTriggerKind.REGULAR,
                plannedTriggerEpochMs = slot1000,
            ),
        )
        assertFalse(duplicate.deliveredNotification)
        assertEquals(HydrationTriggerOutcome.SUPPRESS_DUPLICATE_SLOT, duplicate.outcome)
        assertEquals(1, fx.notificationBackend.postCount)

        // Next 5-minute slot 10:05 delivers and chains 10:10.
        fx.setNow(slot1005)
        val regular1005 = fx.alarmCoordinator.handleAlarm(
            HydrationAlarmPayload(
                action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = revDiag,
                triggerKind = HydrationTriggerKind.REGULAR,
                plannedTriggerEpochMs = slot1005,
            ),
        )
        assertTrue(regular1005.deliveredNotification)
        assertEquals(2, fx.notificationBackend.postCount)
        assertEquals(slot1010, fx.alarmBackend.activeAlarm?.plannedTriggerEpochMs)

        // User restores normal 60m interval -> revision increments and stale 10:10 diagnostic alarm is rejected.
        fx.setNow(epochMs(2026, 3, 10, 10, 6))
        val revNormal = fx.store.saveOwnerSettings(ownerA, true, 8 * 60, 21 * 60, 60, true).value!!.scheduleRevision
        assertTrue(revNormal > revDiag)
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, fx.scheduler.syncSchedule(forceReschedule = true).status)
        assertEquals(slot1100, fx.alarmBackend.activeAlarm?.plannedTriggerEpochMs)

        fx.setNow(slot1010)
        val staleDiag = fx.alarmCoordinator.handleAlarm(
            HydrationAlarmPayload(
                action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = revDiag,
                triggerKind = HydrationTriggerKind.REGULAR,
                plannedTriggerEpochMs = slot1010,
            ),
        )
        assertFalse(staleDiag.deliveredNotification)
        assertEquals(HydrationTriggerOutcome.SUPPRESS_STALE_REVISION, staleDiag.outcome)
        assertEquals(2, fx.notificationBackend.postCount)
    }

    @Test
    fun alarmCoordinator_postSuccessFollowedByStorageExceptionPreservesDeliveredResultAndChainsNextAlarm() {
        val slot1000 = epochMs(2026, 3, 10, 10, 0)
        val slot1100 = epochMs(2026, 3, 10, 11, 0)
        val baseStorage = TestStorage()
        val failNextEditWithException = AtomicBoolean(false)
        val throwingStorage = object : HydrationPreferenceStorage by baseStorage {
            override fun edit(block: (HydrationPreferenceEditor) -> Unit): Boolean {
                if (failNextEditWithException.compareAndSet(true, false)) {
                    throw RuntimeException("Simulated storage exception after notify()")
                }
                return baseStorage.edit(block)
            }
        }
        var nowMs = slot1000
        val store = HydrationReminderStore(throwingStorage, clockMs = { nowMs })
        val alarmBackend = FakeAlarmBackend()
        val notificationBackend = object : HydrationNotificationBackend by FakeNotificationBackend() {
            var posts = 0
            override fun postHydrationNotification(
                notificationId: Int,
                ownerUserId: String,
                scheduleRevision: Long,
                presentation: HydrationNotificationPresentationSpec,
            ): HydrationBackendPostOutcome {
                posts++
                // Fail the very next storage edit (recordAlarmDeliveryResult).
                failNextEditWithException.set(true)
                return HydrationBackendPostOutcome(true, HydrationBackendPostMode.DECORATED_CUSTOM_VIEW)
            }
        }
        val scheduler = HydrationReminderScheduler(
            packageName = "com.example.fittrack",
            store = store,
            alarmBackend = alarmBackend,
            clockMs = { nowMs },
            timeZoneProvider = { nyZone },
            sdkInt = Build.VERSION_CODES.TIRAMISU,
        )
        val coordinator = HydrationAlarmDeliveryCoordinator(
            store = store,
            scheduler = scheduler,
            notificationManager = HydrationNotificationManager(notificationBackend, clockMs = { nowMs }),
            clockMs = { nowMs },
            timeZoneProvider = { nyZone },
        )

        store.activateOwner(ownerA)
        val rev = store.saveOwnerSettings(ownerA, true, 8 * 60, 21 * 60, 60, true).value!!.scheduleRevision

        val result = coordinator.handleAlarm(
            HydrationAlarmPayload(
                action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = rev,
                triggerKind = HydrationTriggerKind.REGULAR,
                plannedTriggerEpochMs = slot1000,
            ),
        )

        assertTrue(result.deliveredNotification)
        assertEquals(1, notificationBackend.posts)
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, result.scheduleSyncStatus)
        assertEquals(slot1100, alarmBackend.activeAlarm?.plannedTriggerEpochMs)
        val state = store.readActiveState()
        assertEquals(HydrationDeliveryOutcome.NOTIFICATION_POSTED.id, state.lastDeliveryOutcome)
        assertEquals(slot1000, state.lastNotificationPostedEpochMs)
        assertEquals(slot1000, state.lastFiredSlotEpochMs)
        assertEquals(HydrationDiagnosticErrorCategory.RECEIVER_RUNTIME_ERROR, state.lastErrorCategory)
        assertFalse(
            state.deliveryEventHistory.any {
                it.outcome == HydrationDeliveryOutcome.NOTIFICATION_POST_FAILED
            },
        )
    }

    @Test
    fun alarmCoordinator_postSuccessFollowedByWriteFailedPreservesDeliveredResultAndChainsNextAlarm() {
        val slot1000 = epochMs(2026, 3, 10, 10, 0)
        val slot1100 = epochMs(2026, 3, 10, 11, 0)
        val baseStorage = TestStorage()
        val failNextEdit = AtomicBoolean(false)
        val failingWriteStorage = object : HydrationPreferenceStorage by baseStorage {
            override fun edit(block: (HydrationPreferenceEditor) -> Unit): Boolean {
                if (failNextEdit.compareAndSet(true, false)) {
                    return false
                }
                return baseStorage.edit(block)
            }
        }
        val nowMs = slot1000
        val store = HydrationReminderStore(failingWriteStorage, clockMs = { nowMs })
        val alarmBackend = FakeAlarmBackend()
        val notificationBackend = object : HydrationNotificationBackend by FakeNotificationBackend() {
            var posts = 0
            override fun postHydrationNotification(
                notificationId: Int,
                ownerUserId: String,
                scheduleRevision: Long,
                presentation: HydrationNotificationPresentationSpec,
            ): HydrationBackendPostOutcome {
                posts++
                failNextEdit.set(true)
                return HydrationBackendPostOutcome(true, HydrationBackendPostMode.DECORATED_CUSTOM_VIEW)
            }
        }
        val scheduler = HydrationReminderScheduler(
            packageName = "com.example.fittrack",
            store = store,
            alarmBackend = alarmBackend,
            clockMs = { nowMs },
            timeZoneProvider = { nyZone },
            sdkInt = Build.VERSION_CODES.TIRAMISU,
        )
        val coordinator = HydrationAlarmDeliveryCoordinator(
            store = store,
            scheduler = scheduler,
            notificationManager = HydrationNotificationManager(notificationBackend),
            clockMs = { nowMs },
            timeZoneProvider = { nyZone },
        )

        store.activateOwner(ownerA)
        val rev = store.saveOwnerSettings(ownerA, true, 8 * 60, 21 * 60, 60, true).value!!.scheduleRevision

        val result = coordinator.handleAlarm(
            HydrationAlarmPayload(
                action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = rev,
                triggerKind = HydrationTriggerKind.REGULAR,
                plannedTriggerEpochMs = slot1000,
            ),
        )

        assertTrue(result.deliveredNotification)
        assertEquals(1, notificationBackend.posts)
        assertEquals(slot1100, alarmBackend.activeAlarm?.plannedTriggerEpochMs)
        val state = store.readActiveState()
        assertEquals(HydrationDeliveryOutcome.NOTIFICATION_POSTED.id, state.lastDeliveryOutcome)
        assertEquals(slot1000, state.lastFiredSlotEpochMs)
        assertEquals(HydrationDiagnosticErrorCategory.RECEIVER_RUNTIME_ERROR, state.lastErrorCategory)
    }

    @Test
    fun alarmCoordinator_failedPostFollowedByStorageFailureNeverRecordsNotificationPosted() {
        val slot1000 = epochMs(2026, 3, 10, 10, 0)
        val baseStorage = TestStorage()
        val failNextEdit = AtomicBoolean(false)
        val flakyStorage = object : HydrationPreferenceStorage by baseStorage {
            override fun edit(block: (HydrationPreferenceEditor) -> Unit): Boolean {
                if (failNextEdit.compareAndSet(true, false)) {
                    throw RuntimeException("Simulated storage error after failed post")
                }
                return baseStorage.edit(block)
            }
        }
        val store = HydrationReminderStore(flakyStorage, clockMs = { slot1000 })
        val alarmBackend = FakeAlarmBackend()
        val notificationBackend = object : HydrationNotificationBackend by FakeNotificationBackend() {
            override fun postHydrationNotification(
                notificationId: Int,
                ownerUserId: String,
                scheduleRevision: Long,
                presentation: HydrationNotificationPresentationSpec,
            ): HydrationBackendPostOutcome {
                failNextEdit.set(true)
                return HydrationBackendPostOutcome(
                    posted = false,
                    mode = HydrationBackendPostMode.FAILED,
                    permissionDenied = false,
                    errorCategory = HydrationDiagnosticErrorCategory.RUNTIME_EXCEPTION,
                )
            }
        }
        val scheduler = HydrationReminderScheduler(
            packageName = "com.example.fittrack",
            store = store,
            alarmBackend = alarmBackend,
            clockMs = { slot1000 },
            timeZoneProvider = { nyZone },
            sdkInt = Build.VERSION_CODES.TIRAMISU,
        )
        val coordinator = HydrationAlarmDeliveryCoordinator(
            store = store,
            scheduler = scheduler,
            notificationManager = HydrationNotificationManager(notificationBackend),
            clockMs = { slot1000 },
            timeZoneProvider = { nyZone },
        )

        store.activateOwner(ownerA)
        val rev = store.saveOwnerSettings(ownerA, true, 8 * 60, 21 * 60, 60, true).value!!.scheduleRevision

        val result = coordinator.handleAlarm(
            HydrationAlarmPayload(
                action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = rev,
                triggerKind = HydrationTriggerKind.REGULAR,
                plannedTriggerEpochMs = slot1000,
            ),
        )

        assertFalse(result.deliveredNotification)
        val state = store.readActiveState()
        assertEquals(HydrationDeliveryOutcome.NOTIFICATION_POST_FAILED.id, state.lastDeliveryOutcome)
        assertEquals(slot1000, state.lastAttemptedSlotEpochMs)
        assertNull(state.lastFiredSlotEpochMs)
        assertFalse(
            state.deliveryEventHistory.any {
                it.outcome == HydrationDeliveryOutcome.NOTIFICATION_POSTED
            },
        )
    }

    @Test
    fun alarmCoordinator_concurrentDisableWaitsForLockAndNeverPostsAfterDisableCommitted() {
        val slot1000 = epochMs(2026, 3, 10, 10, 0)
        val fx = fixture(slot1000)
        fx.store.activateOwner(ownerA)
        val rev = fx.store.saveOwnerSettings(ownerA, true, 8 * 60, 21 * 60, 60, true).value!!.scheduleRevision
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, fx.scheduler.syncSchedule().status)

        val lockHeld = CountDownLatch(1)
        val releaseDisable = CountDownLatch(1)
        val alarmResultRef = AtomicReference<HydrationAlarmHandlingResult>()
        val alarmFinished = CountDownLatch(1)

        val disableThread = Thread {
            HydrationReminderStore.withExecutionLock {
                lockHeld.countDown()
                releaseDisable.await(5, TimeUnit.SECONDS)
                fx.store.saveOwnerSettings(ownerA, false, 8 * 60, 21 * 60, 60, true)
                fx.scheduler.cancelPendingAlarmOnly()
            }
        }
        disableThread.start()
        assertTrue(lockHeld.await(5, TimeUnit.SECONDS))

        val alarmThread = Thread {
            alarmResultRef.set(
                fx.alarmCoordinator.handleAlarm(
                    HydrationAlarmPayload(
                        action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                        ownerUserId = ownerA,
                        scheduleRevision = rev,
                        triggerKind = HydrationTriggerKind.REGULAR,
                        plannedTriggerEpochMs = slot1000,
                    ),
                ),
            )
            alarmFinished.countDown()
        }
        alarmThread.start()

        // While disable holds EXECUTION_LOCK, alarm receiver must block and not post.
        assertFalse(alarmFinished.await(150, TimeUnit.MILLISECONDS))
        assertEquals(0, fx.notificationBackend.postCount)

        releaseDisable.countDown()
        disableThread.join(5000)
        assertTrue(alarmFinished.await(5, TimeUnit.SECONDS))
        alarmThread.join(5000)

        val alarmResult = alarmResultRef.get()
        assertFalse(alarmResult.deliveredNotification)
        assertEquals(HydrationTriggerOutcome.SUPPRESS_DISABLED, alarmResult.outcome)
        assertEquals(0, fx.notificationBackend.postCount)
        assertFalse(fx.store.readActiveState().settings!!.enabled)
        assertFalse(fx.scheduler.hasPendingAlarm())
    }

    @Test
    fun alarmCoordinator_concurrentSchedulerSyncAndAlarmDeliveryNeverClobberNewerState() {
        val slot1000 = epochMs(2026, 3, 10, 10, 0)
        val slot1100 = epochMs(2026, 3, 10, 11, 0)
        val storage = TestStorage()
        var nowMs = slot1000
        val store = HydrationReminderStore(storage, clockMs = { nowMs })
        val alarmBackend = FakeAlarmBackend()
        val postEntered = CountDownLatch(1)
        val allowPostFinish = CountDownLatch(1)
        val syncFinished = CountDownLatch(1)
        val notificationBackend = object : HydrationNotificationBackend by FakeNotificationBackend() {
            var posts = 0
            override fun postHydrationNotification(
                notificationId: Int,
                ownerUserId: String,
                scheduleRevision: Long,
                presentation: HydrationNotificationPresentationSpec,
            ): HydrationBackendPostOutcome {
                posts++
                postEntered.countDown()
                allowPostFinish.await(5, TimeUnit.SECONDS)
                return HydrationBackendPostOutcome(true, HydrationBackendPostMode.DECORATED_CUSTOM_VIEW)
            }
        }
        val scheduler = HydrationReminderScheduler(
            packageName = "com.example.fittrack",
            store = store,
            alarmBackend = alarmBackend,
            clockMs = { nowMs },
            timeZoneProvider = { nyZone },
            sdkInt = Build.VERSION_CODES.TIRAMISU,
        )
        val coordinator = HydrationAlarmDeliveryCoordinator(
            store = store,
            scheduler = scheduler,
            notificationManager = HydrationNotificationManager(notificationBackend),
            clockMs = { nowMs },
            timeZoneProvider = { nyZone },
        )

        store.activateOwner(ownerA)
        val rev = store.saveOwnerSettings(ownerA, true, 8 * 60, 21 * 60, 60, true).value!!.scheduleRevision
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, scheduler.syncSchedule().status)

        val alarmThread = Thread {
            coordinator.handleAlarm(
                HydrationAlarmPayload(
                    action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                    ownerUserId = ownerA,
                    scheduleRevision = rev,
                    triggerKind = HydrationTriggerKind.REGULAR,
                    plannedTriggerEpochMs = slot1000,
                ),
            )
        }
        alarmThread.start()
        assertTrue(postEntered.await(5, TimeUnit.SECONDS))

        // Concurrent scheduler sync must wait for alarm delivery to release EXECUTION_LOCK.
        val syncThread = Thread {
            scheduler.syncSchedule(nowEpochMs = slot1000, timeZone = nyZone)
            syncFinished.countDown()
        }
        syncThread.start()
        assertFalse(syncFinished.await(150, TimeUnit.MILLISECONDS))

        allowPostFinish.countDown()
        alarmThread.join(5000)
        assertTrue(syncFinished.await(5, TimeUnit.SECONDS))
        syncThread.join(5000)

        assertEquals(1, notificationBackend.posts)
        val state = store.readActiveState()
        assertEquals(slot1000, state.lastFiredSlotEpochMs)
        assertEquals(slot1100, state.nextPlannedTriggerEpochMs)
        assertNull(state.preservedOverdueTriggerEpochMs)
        assertEquals(HydrationDeliveryOutcome.NOTIFICATION_POSTED.id, state.lastDeliveryOutcome)
    }

    @Test
    fun scheduler_staleApplyPlanAfterOwnerSwitchDoesNotCancelNewOwnerAlarm() {
        val fx = fixture(epochMs(2026, 3, 10, 9, 45))
        fx.store.activateOwner(ownerA)
        val settingsA = fx.store.saveOwnerSettings(ownerA, true, 8 * 60, 21 * 60, 60, true).value!!
        val stalePlanA = HydrationReminderPlanner.plan(
            HydrationReminderPlanInput(
                activeOwnerUserId = ownerA,
                settings = settingsA,
                nowEpochMs = epochMs(2026, 3, 10, 9, 45),
                timeZone = nyZone,
            ),
        )

        // Switch to ownerB and schedule ownerB's alarm.
        fx.store.activateOwner(ownerB)
        val revB = fx.store.saveOwnerSettings(ownerB, true, 8 * 60, 21 * 60, 120, true).value!!.scheduleRevision
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, fx.scheduler.syncSchedule().status)
        val ownerBAlarm = fx.alarmBackend.activeAlarm!!
        assertEquals(ownerB, ownerBAlarm.ownerUserId)
        assertEquals(revB, ownerBAlarm.scheduleRevision)

        // Applying stalePlanA must be ignored without touching ownerB's alarm.
        val staleResult = fx.scheduler.applyPlan(ownerUserId = ownerA, plan = stalePlanA)
        assertEquals(HydrationScheduleSyncStatus.CANCELLED, staleResult.status)
        assertEquals(ownerB, fx.alarmBackend.activeAlarm?.ownerUserId)
        assertEquals(revB, fx.alarmBackend.activeAlarm?.scheduleRevision)
        assertEquals(ownerB, fx.store.readActiveState().activeOwnerUserId)
    }

    @Test
    fun alarmCoordinator_delayedAlarmPreservesOriginalScheduledSlotAndRecordsActualPostingTimestamp() {
        val scheduled0206 = epochMs(2026, 3, 10, 14, 6)
        val received0212 = epochMs(2026, 3, 10, 14, 12)
        val posted0212Plus = received0212 + 3_500L
        val fx = fixture(received0212)
        fx.store.activateOwner(ownerA)
        val rev = fx.store.saveOwnerSettings(ownerA, true, 8 * 60, 21 * 60, 30, true).value!!.scheduleRevision

        fx.notificationBackend.nextPostedAtEpochMs = posted0212Plus
        val result = fx.alarmCoordinator.handleAlarm(
            HydrationAlarmPayload(
                action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = rev,
                triggerKind = HydrationTriggerKind.REGULAR,
                plannedTriggerEpochMs = scheduled0206,
            ),
        )

        assertTrue(result.deliveredNotification)
        assertEquals(scheduled0206, fx.notificationBackend.lastPresentation?.scheduledEpochMs)
        val state = fx.store.readActiveState()
        assertEquals(posted0212Plus, state.lastNotificationPostedEpochMs)
        assertEquals(posted0212Plus, state.lastDeliveryAttemptEpochMs)
        assertEquals(received0212, state.lastAlarmReceivedEpochMs)
        assertEquals(scheduled0206, state.lastAlarmPlannedEpochMs)
        val receivedEvent = state.deliveryEventHistory.last {
            it.outcome == HydrationDeliveryOutcome.ALARM_RECEIVED
        }
        val postedEvent = state.deliveryEventHistory.last {
            it.outcome == HydrationDeliveryOutcome.NOTIFICATION_POSTED
        }
        assertEquals(received0212, receivedEvent.eventEpochMs)
        assertEquals(scheduled0206, receivedEvent.plannedSlotEpochMs)
        assertEquals(posted0212Plus, postedEvent.eventEpochMs)
        assertEquals(scheduled0206, postedEvent.plannedSlotEpochMs)
    }

    @Test
    fun alarmCoordinator_failedPostDoesNotRecordDeliveredTimestamp() {
        val scheduled0206 = epochMs(2026, 3, 10, 14, 6)
        val received0207 = epochMs(2026, 3, 10, 14, 7)
        val fx = fixture(received0207)
        fx.store.activateOwner(ownerA)
        val rev = fx.store.saveOwnerSettings(ownerA, true, 8 * 60, 21 * 60, 30, true).value!!.scheduleRevision

        fx.notificationBackend.failNextPostErrorCategory = HydrationDiagnosticErrorCategory.RUNTIME_EXCEPTION
        val result = fx.alarmCoordinator.handleAlarm(
            HydrationAlarmPayload(
                action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = rev,
                triggerKind = HydrationTriggerKind.REGULAR,
                plannedTriggerEpochMs = scheduled0206,
            ),
        )

        assertFalse(result.deliveredNotification)
        val state = fx.store.readActiveState()
        assertNull(state.lastNotificationPostedEpochMs)
        assertEquals(HydrationDeliveryOutcome.NOTIFICATION_POST_FAILED.id, state.lastDeliveryOutcome)
        assertFalse(
            state.deliveryEventHistory.any {
                it.outcome == HydrationDeliveryOutcome.NOTIFICATION_POSTED
            },
        )
    }

    @Test
    fun alarmCoordinator_overdueCatchUpPreservesOriginalScheduledSlotAndActualPostingTime() {
        val overdue1000 = epochMs(2026, 3, 10, 10, 0)
        val catchUp1002 = epochMs(2026, 3, 10, 10, 2)
        val posted1002Plus = catchUp1002 + 2_250L
        val fx = fixture(catchUp1002)
        fx.store.activateOwner(ownerA)
        val rev = fx.store.saveOwnerSettings(ownerA, true, 8 * 60, 21 * 60, 5, true).value!!.scheduleRevision

        // Seed preserved overdue alarm for 10:00 while next slot 10:05 is already tracked.
        fx.store.updateScheduleRuntimeState(
            ownerUserId = ownerA,
            preservedOverdueTriggerEpochMs = overdue1000,
            preservedOverdueRevision = rev,
            preservedOverdueTriggerKind = HydrationTriggerKind.REGULAR.id,
            preservedOverdueRequestCode = HydrationReminderScheduler.ALARM_INTENT_REQUEST_CODE,
            nextPlannedTriggerEpochMs = epochMs(2026, 3, 10, 10, 5),
            nextPlannedRequestCode = HydrationReminderScheduler.ALT_ALARM_INTENT_REQUEST_CODE,
            lastScheduledRevision = rev,
            lastScheduledTriggerKind = HydrationTriggerKind.REGULAR.id,
        )

        fx.notificationBackend.nextPostedAtEpochMs = posted1002Plus
        val result = fx.alarmCoordinator.handleAlarm(
            HydrationAlarmPayload(
                action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = rev,
                triggerKind = HydrationTriggerKind.REGULAR,
                plannedTriggerEpochMs = overdue1000,
            ),
        )

        assertTrue(result.deliveredNotification)
        assertEquals(overdue1000, fx.notificationBackend.lastPresentation?.scheduledEpochMs)
        val state = fx.store.readActiveState()
        assertEquals(posted1002Plus, state.lastNotificationPostedEpochMs)
        val postedEvent = state.deliveryEventHistory.last {
            it.outcome == HydrationDeliveryOutcome.NOTIFICATION_POSTED
        }
        val caughtUpEvent = state.deliveryEventHistory.last {
            it.outcome == HydrationDeliveryOutcome.OVERDUE_ALARM_CAUGHT_UP
        }
        assertEquals(overdue1000, postedEvent.plannedSlotEpochMs)
        assertEquals(posted1002Plus, postedEvent.eventEpochMs)
        assertEquals(overdue1000, caughtUpEvent.plannedSlotEpochMs)
        assertEquals(posted1002Plus, caughtUpEvent.eventEpochMs)
    }

    @Test
    fun alarmCoordinator_diagnosticPersistenceFailurePreservesActualPostingTimestamp() {
        val slot1000 = epochMs(2026, 3, 10, 10, 0)
        val received1001 = epochMs(2026, 3, 10, 10, 1)
        val posted1001Plus = received1001 + 4_000L
        val baseStorage = TestStorage()
        val failNextEdit = AtomicBoolean(false)
        val throwingStorage = object : HydrationPreferenceStorage by baseStorage {
            override fun edit(block: (HydrationPreferenceEditor) -> Unit): Boolean {
                if (failNextEdit.compareAndSet(true, false)) {
                    throw RuntimeException("Simulated storage error after notify()")
                }
                return baseStorage.edit(block)
            }
        }
        val store = HydrationReminderStore(throwingStorage, clockMs = { received1001 })
        val alarmBackend = FakeAlarmBackend()
        val notificationBackend = object : HydrationNotificationBackend by FakeNotificationBackend() {
            override fun postHydrationNotification(
                notificationId: Int,
                ownerUserId: String,
                scheduleRevision: Long,
                presentation: HydrationNotificationPresentationSpec,
            ): HydrationBackendPostOutcome {
                failNextEdit.set(true)
                return HydrationBackendPostOutcome(
                    posted = true,
                    mode = HydrationBackendPostMode.DECORATED_CUSTOM_VIEW,
                    postedAtEpochMs = posted1001Plus,
                )
            }
        }
        val scheduler = HydrationReminderScheduler(
            packageName = "com.example.fittrack",
            store = store,
            alarmBackend = alarmBackend,
            clockMs = { received1001 },
            timeZoneProvider = { nyZone },
            sdkInt = Build.VERSION_CODES.TIRAMISU,
        )
        val coordinator = HydrationAlarmDeliveryCoordinator(
            store = store,
            scheduler = scheduler,
            notificationManager = HydrationNotificationManager(notificationBackend, clockMs = { received1001 }),
            clockMs = { received1001 },
            timeZoneProvider = { nyZone },
        )

        store.activateOwner(ownerA)
        val rev = store.saveOwnerSettings(ownerA, true, 8 * 60, 21 * 60, 60, true).value!!.scheduleRevision

        val result = coordinator.handleAlarm(
            HydrationAlarmPayload(
                action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = rev,
                triggerKind = HydrationTriggerKind.REGULAR,
                plannedTriggerEpochMs = slot1000,
            ),
        )

        assertTrue(result.deliveredNotification)
        val state = store.readActiveState()
        assertEquals(HydrationDeliveryOutcome.NOTIFICATION_POSTED.id, state.lastDeliveryOutcome)
        assertEquals(posted1001Plus, state.lastNotificationPostedEpochMs)
        assertEquals(posted1001Plus, state.lastDeliveryAttemptEpochMs)
        assertEquals(HydrationDiagnosticErrorCategory.RECEIVER_RUNTIME_ERROR, state.lastErrorCategory)
    }

    @Test
    fun alarmCoordinator_postSuccessFollowedBySchedulerExceptionPreservesDeliveredOutcome() {
        val overdue1000 = epochMs(2026, 3, 10, 10, 0)
        val catchUp1002 = epochMs(2026, 3, 10, 10, 2)
        val posted1002Plus = catchUp1002 + 1_500L
        val slot1005 = epochMs(2026, 3, 10, 10, 5)

        val storage = TestStorage()
        var nowMs = catchUp1002
        val store = HydrationReminderStore(storage, clockMs = { nowMs })
        val baseAlarmBackend = FakeAlarmBackend()
        var throwOnCancelSlot = false
        var throwOnResolvePending = false
        val alarmBackend = object : HydrationAlarmBackend by baseAlarmBackend {
            override fun cancelAlarmSlot(packageName: String, requestCode: Int): Boolean {
                if (throwOnCancelSlot) {
                    throwOnCancelSlot = false
                    throw IllegalStateException("Simulated cancelAlarmSlot binder failure")
                }
                return baseAlarmBackend.cancelAlarmSlot(packageName, requestCode)
            }

            override fun resolvePendingRequestCode(
                packageName: String,
                preferredRequestCode: Int?,
            ): Int? {
                if (throwOnResolvePending) {
                    throwOnResolvePending = false
                    throw IllegalStateException("Simulated applyPlan binder failure")
                }
                return baseAlarmBackend.resolvePendingRequestCode(packageName, preferredRequestCode)
            }
        }
        val notificationBackend = FakeNotificationBackend()
        val scheduler = HydrationReminderScheduler(
            packageName = "com.example.fittrack",
            store = store,
            alarmBackend = alarmBackend,
            clockMs = { nowMs },
            timeZoneProvider = { nyZone },
            sdkInt = Build.VERSION_CODES.TIRAMISU,
        )
        val coordinator = HydrationAlarmDeliveryCoordinator(
            store = store,
            scheduler = scheduler,
            notificationManager = HydrationNotificationManager(notificationBackend, clockMs = { nowMs }),
            clockMs = { nowMs },
            timeZoneProvider = { nyZone },
        )

        store.activateOwner(ownerA)
        val rev = store.saveOwnerSettings(ownerA, true, 8 * 60, 21 * 60, 5, true).value!!.scheduleRevision

        // Case A: cancelAlarmSlot throws after overdue catch-up notification posted ->
        // preserves NOTIFICATION_POSTED, records NEXT_ALARM_SCHEDULE_FAILED, and still runs applyPlan.
        store.updateScheduleRuntimeState(
            ownerUserId = ownerA,
            preservedOverdueTriggerEpochMs = overdue1000,
            preservedOverdueRevision = rev,
            preservedOverdueTriggerKind = HydrationTriggerKind.REGULAR.id,
            preservedOverdueRequestCode = HydrationReminderScheduler.ALARM_INTENT_REQUEST_CODE,
            nextPlannedTriggerEpochMs = slot1005,
            nextPlannedRequestCode = HydrationReminderScheduler.ALT_ALARM_INTENT_REQUEST_CODE,
            lastScheduledRevision = rev,
            lastScheduledTriggerKind = HydrationTriggerKind.REGULAR.id,
        )
        throwOnCancelSlot = true
        notificationBackend.nextPostedAtEpochMs = posted1002Plus
        val postedCallbackA = AtomicBoolean(false)
        val resultA = coordinator.handleAlarm(
            payload = HydrationAlarmPayload(
                action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = rev,
                triggerKind = HydrationTriggerKind.REGULAR,
                plannedTriggerEpochMs = overdue1000,
            ),
            onNotificationPosted = { postedCallbackA.set(true) },
        )
        assertTrue(resultA.deliveredNotification)
        assertTrue(postedCallbackA.get())
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, resultA.scheduleSyncStatus)
        val stateA = store.readActiveState()
        assertEquals(HydrationDeliveryOutcome.NOTIFICATION_POSTED.id, stateA.lastDeliveryOutcome)
        assertEquals(posted1002Plus, stateA.lastNotificationPostedEpochMs)
        assertTrue(
            stateA.deliveryEventHistory.any {
                it.outcome == HydrationDeliveryOutcome.NEXT_ALARM_SCHEDULE_FAILED &&
                    it.errorCategory == HydrationDiagnosticErrorCategory.RECEIVER_RUNTIME_ERROR
            },
        )
        assertEquals(slot1005, stateA.nextPlannedTriggerEpochMs)

        // Case B: applyPlan throws after regular notification posted -> does not escape,
        // preserves NOTIFICATION_POSTED and postedAtEpochMs, records NEXT_ALARM_SCHEDULE_FAILED.
        nowMs = slot1005
        val posted1005Plus = slot1005 + 2_000L
        throwOnResolvePending = true
        notificationBackend.nextPostedAtEpochMs = posted1005Plus
        val postedCallbackB = AtomicBoolean(false)
        val resultB = coordinator.handleAlarm(
            payload = HydrationAlarmPayload(
                action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM,
                ownerUserId = ownerA,
                scheduleRevision = rev,
                triggerKind = HydrationTriggerKind.REGULAR,
                plannedTriggerEpochMs = slot1005,
            ),
            onNotificationPosted = { postedCallbackB.set(true) },
        )
        assertTrue(resultB.deliveredNotification)
        assertTrue(postedCallbackB.get())
        assertEquals(HydrationScheduleSyncStatus.SCHEDULE_FAILED, resultB.scheduleSyncStatus)
        val stateB = store.readActiveState()
        assertEquals(HydrationDeliveryOutcome.NOTIFICATION_POSTED.id, stateB.lastDeliveryOutcome)
        assertEquals(posted1005Plus, stateB.lastNotificationPostedEpochMs)
        assertEquals(HydrationDeliveryOutcome.NEXT_ALARM_SCHEDULE_FAILED.id, stateB.lastScheduleOutcome)
        assertEquals(HydrationDiagnosticErrorCategory.ALARM_SCHEDULE_FAILED, stateB.lastScheduleErrorCategory)
        assertFalse(
            stateB.deliveryEventHistory.any {
                it.outcome == HydrationDeliveryOutcome.NOTIFICATION_POST_FAILED
            },
        )
    }
}
