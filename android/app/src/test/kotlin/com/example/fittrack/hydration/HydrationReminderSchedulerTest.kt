package com.example.fittrack.hydration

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

class HydrationReminderSchedulerTest {

    private class TestStorage : HydrationPreferenceStorage {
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

    private class FakeAlarmBackend : HydrationAlarmBackend {
        val scheduledSpecs = mutableListOf<HydrationAlarmIntentSpec>()
        var cancelCallCount = 0
        var retireAfterScheduleCount = 0
        var scheduleCallCount = 0
        var activeAlarm: HydrationAlarmIntentSpec? = null
        var failSchedule = false
        var forceMissingPendingAlarm = false
        var customScheduleResult: HydrationAlarmScheduleResult? = null
        var exceptionToThrow: RuntimeException? = null

        override fun scheduleSingleAlarm(spec: HydrationAlarmIntentSpec): Boolean =
            scheduleSingleAlarmDetailed(spec).scheduled

        override fun scheduleSingleAlarmDetailed(spec: HydrationAlarmIntentSpec): HydrationAlarmScheduleResult {
            scheduleCallCount++
            exceptionToThrow?.let { throw it }
            customScheduleResult?.let { return it }
            if (failSchedule) {
                return HydrationAlarmScheduleResult(
                    scheduled = false,
                    errorCategory = HydrationDiagnosticErrorCategory.ALARM_SCHEDULE_FAILED,
                )
            }
            if (activeAlarm != null) {
                retireAfterScheduleCount++
            }
            activeAlarm = spec
            scheduledSpecs.add(spec)
            forceMissingPendingAlarm = false
            return HydrationAlarmScheduleResult(scheduled = true)
        }

        override fun hasPendingAlarm(packageName: String): Boolean =
            !forceMissingPendingAlarm && activeAlarm != null

        override fun cancelPendingAlarm(packageName: String): Boolean {
            cancelCallCount++
            activeAlarm = null
            return true
        }
    }

    private class FakePlatformAlarmToken(
        val packageName: String,
        val requestCode: Int,
        val spec: HydrationAlarmIntentSpec,
    ) : HydrationAlarmToken {
        var cancelled = false
        override fun cancel() {
            cancelled = true
        }
    }

    private class FakePlatformAlarmGateway : HydrationPlatformAlarmGateway {
        var alarmManagerAvailable = true
        var nextCreateException: RuntimeException? = null
        var nextSetException: RuntimeException? = null
        var nextCancelException: RuntimeException? = null

        val tokensBySlot = linkedMapOf<Int, FakePlatformAlarmToken>()
        val activeAlarmsBySlot = linkedMapOf<Int, Pair<Long, FakePlatformAlarmToken>>()
        val createdTokens = mutableListOf<FakePlatformAlarmToken>()
        val eventLog = mutableListOf<String>()

        override fun hasAlarmManager(): Boolean = alarmManagerAvailable

        override fun findBroadcastToken(
            packageName: String,
            requestCode: Int,
            flags: Int,
        ): HydrationAlarmToken? = tokensBySlot[requestCode]?.takeIf { it.packageName == packageName && !it.cancelled }

        override fun createBroadcastToken(
            spec: HydrationAlarmIntentSpec,
            requestCode: Int,
        ): HydrationAlarmToken {
            eventLog.add("create:$requestCode")
            nextCreateException?.let {
                nextCreateException = null
                throw it
            }
            val token = FakePlatformAlarmToken(spec.packageName, requestCode, spec)
            tokensBySlot[requestCode] = token
            createdTokens.add(token)
            return token
        }

        override fun setAndAllowWhileIdleOrSet(
            triggerAtMillis: Long,
            token: HydrationAlarmToken,
        ) {
            val fake = token as FakePlatformAlarmToken
            eventLog.add("set:${fake.requestCode}")
            nextSetException?.let {
                nextSetException = null
                throw it
            }
            activeAlarmsBySlot[fake.requestCode] = triggerAtMillis to fake
        }

        override fun cancelAlarmAndToken(token: HydrationAlarmToken) {
            val fake = token as FakePlatformAlarmToken
            eventLog.add("cancel:${fake.requestCode}")
            nextCancelException?.let {
                nextCancelException = null
                throw it
            }
            activeAlarmsBySlot.remove(fake.requestCode)
            if (tokensBySlot[fake.requestCode] === fake) {
                tokensBySlot.remove(fake.requestCode)
            }
            fake.cancel()
        }
    }

    private val ownerId = "11111111-2222-3333-4444-555555555555"
    private val secondOwnerId = "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"
    private val nyZone = TimeZone.getTimeZone("America/New_York")

    private fun epochMs(year: Int, month: Int, day: Int, hour: Int, minute: Int): Long =
        GregorianCalendar(nyZone, Locale.ROOT).apply {
            clear()
            set(year, month - 1, day, hour, minute, 0)
            set(Calendar.MILLISECOND, 0)
        }.timeInMillis

    private fun createScheduler(
        store: HydrationReminderStore,
        backend: HydrationAlarmBackend,
        clockMs: () -> Long,
    ): HydrationReminderScheduler = HydrationReminderScheduler(
        packageName = "com.example.fittrack",
        store = store,
        alarmBackend = backend,
        clockMs = clockMs,
        timeZoneProvider = { nyZone },
        sdkInt = Build.VERSION_CODES.TIRAMISU,
    )

    @Test
    fun syncSchedule_successfulInitialRegistrationAndReplacementWithoutDoubleCancellation() {
        val store = HydrationReminderStore(TestStorage())
        val backend = FakeAlarmBackend()
        val nowMs = epochMs(2026, 3, 10, 9, 15)
        val scheduler = createScheduler(store, backend) { nowMs }

        store.activateOwner(ownerId)
        store.saveOwnerSettings(ownerId, true, 8 * 60, 21 * 60, 60, true)

        // 1. Successful initial alarm registration -> 0 pre-cancels.
        val first = scheduler.syncSchedule()
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, first.status)
        assertEquals(0, backend.cancelCallCount)
        assertEquals(0, backend.retireAfterScheduleCount)
        assertEquals(1, backend.scheduledSpecs.size)
        assertTrue(scheduler.hasPendingAlarm())
        assertEquals(epochMs(2026, 3, 10, 10, 0), backend.activeAlarm?.plannedTriggerEpochMs)
        assertEquals(2L, backend.activeAlarm?.scheduleRevision)
        val initialState = store.readActiveState()
        assertEquals(epochMs(2026, 3, 10, 10, 0), initialState.nextPlannedTriggerEpochMs)
        assertEquals(2L, initialState.lastScheduledRevision)
        assertEquals(HydrationTriggerKind.REGULAR.id, initialState.lastScheduledTriggerKind)
        assertEquals(HydrationDeliveryOutcome.ALARM_SCHEDULED.id, initialState.lastScheduleOutcome)
        assertNull(initialState.lastScheduleErrorCategory)
        assertEquals(nowMs, initialState.lastScheduleUpdatedEpochMs)
        assertNull(initialState.lastDeliveryOutcome)

        // 2. Successful replacement -> does NOT pre-cancel prior alarm before scheduling replacement.
        store.saveOwnerSettings(ownerId, true, 8 * 60, 21 * 60, 30, true)
        val second = scheduler.syncSchedule()
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, second.status)
        assertEquals(0, backend.cancelCallCount)
        assertEquals(1, backend.retireAfterScheduleCount)
        assertEquals(2, backend.scheduledSpecs.size)
        assertEquals(epochMs(2026, 3, 10, 9, 30), backend.activeAlarm?.plannedTriggerEpochMs)
        assertEquals(3L, backend.activeAlarm?.scheduleRevision)
        val replacedState = store.readActiveState()
        assertEquals(epochMs(2026, 3, 10, 9, 30), replacedState.nextPlannedTriggerEpochMs)
        assertEquals(3L, replacedState.lastScheduledRevision)
        assertEquals(HydrationTriggerKind.REGULAR.id, replacedState.lastScheduledTriggerKind)
        assertEquals(HydrationDeliveryOutcome.ALARM_SCHEDULED.id, replacedState.lastScheduleOutcome)
        assertNull(replacedState.lastScheduleErrorCategory)
        assertEquals(2, replacedState.deliveryEventHistory.size)
    }

    @Test
    fun syncSchedule_preservesExistingValidAlarmWithoutCancelRecreateAndReschedulesWhenMissing() {
        val store = HydrationReminderStore(TestStorage())
        val backend = FakeAlarmBackend()
        val nowMs = epochMs(2026, 3, 10, 9, 15)
        val scheduler = createScheduler(store, backend) { nowMs }

        store.activateOwner(ownerId)
        store.saveOwnerSettings(ownerId, true, 8 * 60, 21 * 60, 60, true)

        val first = scheduler.syncSchedule()
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, first.status)
        assertEquals(0, backend.cancelCallCount)
        assertEquals(1, backend.scheduledSpecs.size)

        // Routine sync when the exact same alarm is already present must not reschedule or cancel.
        val second = scheduler.syncSchedule()
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, second.status)
        assertEquals(0, backend.cancelCallCount)
        assertEquals(1, backend.scheduledSpecs.size)

        // If the OS dropped the PendingIntent, sync detects it and re-registers without redundant cancel.
        backend.forceMissingPendingAlarm = true
        val third = scheduler.syncSchedule()
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, third.status)
        assertEquals(0, backend.cancelCallCount)
        assertEquals(2, backend.scheduledSpecs.size)
    }

    @Test
    fun syncSchedule_initialFailureHandlesSecurityAndRuntimeExceptionsWithNullMetadata() {
        val store = HydrationReminderStore(TestStorage())
        val backend = FakeAlarmBackend().apply {
            exceptionToThrow = SecurityException("Exact or alarm limit denied")
        }
        val nowMs = epochMs(2026, 3, 10, 9, 15)
        val scheduler = createScheduler(store, backend) { nowMs }

        store.activateOwner(ownerId)
        store.saveOwnerSettings(ownerId, true, 8 * 60, 21 * 60, 30, true)

        // SecurityException thrown directly by backend maps cleanly to SECURITY_EXCEPTION.
        val secResult = scheduler.syncSchedule()
        assertEquals(HydrationScheduleSyncStatus.SCHEDULE_FAILED, secResult.status)
        assertEquals(HydrationDiagnosticErrorCategory.SECURITY_EXCEPTION, secResult.errorCategory)
        assertFalse(scheduler.hasPendingAlarm())
        assertNull(backend.activeAlarm)
        val secState = store.readActiveState()
        assertNull(secState.nextPlannedTriggerEpochMs)
        assertNull(secState.lastScheduledRevision)
        assertNull(secState.lastScheduledTriggerKind)
        assertEquals(HydrationDeliveryOutcome.NEXT_ALARM_SCHEDULE_FAILED.id, secState.lastScheduleOutcome)
        assertEquals(HydrationDiagnosticErrorCategory.SECURITY_EXCEPTION, secState.lastScheduleErrorCategory)
        assertTrue(secState.settings!!.enabled)

        // RuntimeException thrown directly by backend maps cleanly to ALARM_SCHEDULE_FAILED.
        backend.exceptionToThrow = IllegalStateException("Too many alarms")
        val runtimeResult = scheduler.syncSchedule()
        assertEquals(HydrationScheduleSyncStatus.SCHEDULE_FAILED, runtimeResult.status)
        assertEquals(HydrationDiagnosticErrorCategory.ALARM_SCHEDULE_FAILED, runtimeResult.errorCategory)
        assertFalse(scheduler.hasPendingAlarm())
        val rtState = store.readActiveState()
        assertNull(rtState.nextPlannedTriggerEpochMs)
        assertNull(rtState.lastScheduledRevision)
        assertNull(rtState.lastScheduledTriggerKind)
        assertEquals(HydrationDeliveryOutcome.NEXT_ALARM_SCHEDULE_FAILED.id, rtState.lastScheduleOutcome)
        assertEquals(HydrationDiagnosticErrorCategory.ALARM_SCHEDULE_FAILED, rtState.lastScheduleErrorCategory)
    }

    @Test
    fun syncSchedule_preservesValidFutureAlarmAndMetadataWhenReplacementFails() {
        val store = HydrationReminderStore(TestStorage())
        val backend = FakeAlarmBackend()
        val nowMs = epochMs(2026, 3, 10, 9, 15)
        val scheduler = createScheduler(store, backend) { nowMs }

        store.activateOwner(ownerId)
        store.saveOwnerSettings(ownerId, true, 8 * 60, 21 * 60, 60, true)
        val initial = scheduler.syncSchedule()
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, initial.status)
        val originalTrigger = epochMs(2026, 3, 10, 10, 0)
        assertEquals(originalTrigger, backend.activeAlarm?.plannedTriggerEpochMs)
        assertEquals(2L, backend.activeAlarm?.scheduleRevision)

        // Change settings to 30m (rev 3, wants 09:30), but fail replacement with SecurityException.
        store.saveOwnerSettings(ownerId, true, 8 * 60, 21 * 60, 30, true)
        backend.customScheduleResult = HydrationAlarmScheduleResult(
            scheduled = false,
            errorCategory = HydrationDiagnosticErrorCategory.SECURITY_EXCEPTION,
        )

        val failedReplacement = scheduler.syncSchedule()
        assertEquals(HydrationScheduleSyncStatus.SCHEDULE_FAILED, failedReplacement.status)
        assertEquals(HydrationDiagnosticErrorCategory.SECURITY_EXCEPTION, failedReplacement.errorCategory)

        // Prior valid alarm (10:00, rev 2) is NOT cancelled and remains usable.
        assertEquals(0, backend.cancelCallCount)
        assertTrue(scheduler.hasPendingAlarm())
        assertEquals(originalTrigger, backend.activeAlarm?.plannedTriggerEpochMs)
        assertEquals(2L, backend.activeAlarm?.scheduleRevision)

        // Metadata continues to accurately describe the preserved registration while exposing failure diagnostics.
        val preservedState = store.readActiveState()
        assertEquals(originalTrigger, preservedState.nextPlannedTriggerEpochMs)
        assertEquals(2L, preservedState.lastScheduledRevision)
        assertEquals(HydrationTriggerKind.REGULAR.id, preservedState.lastScheduledTriggerKind)
        assertEquals(HydrationDeliveryOutcome.NEXT_ALARM_SCHEDULE_FAILED.id, preservedState.lastScheduleOutcome)
        assertEquals(HydrationDiagnosticErrorCategory.SECURITY_EXCEPTION, preservedState.lastScheduleErrorCategory)

        // When replacement subsequently succeeds, metadata updates and diagnostics recover cleanly.
        backend.customScheduleResult = null
        val recovered = scheduler.syncSchedule()
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, recovered.status)
        val updatedTrigger = epochMs(2026, 3, 10, 9, 30)
        assertEquals(updatedTrigger, backend.activeAlarm?.plannedTriggerEpochMs)
        assertEquals(3L, backend.activeAlarm?.scheduleRevision)
        val recoveredState = store.readActiveState()
        assertEquals(updatedTrigger, recoveredState.nextPlannedTriggerEpochMs)
        assertEquals(3L, recoveredState.lastScheduledRevision)
        assertEquals(HydrationDeliveryOutcome.ALARM_SCHEDULED.id, recoveredState.lastScheduleOutcome)
        assertNull(recoveredState.lastScheduleErrorCategory)
    }

    @Test
    fun syncSchedule_clearsMetadataWhenExpiredOutsideWindowAlarmReplacementFails() {
        val store = HydrationReminderStore(TestStorage())
        val backend = FakeAlarmBackend()
        var nowMs = epochMs(2026, 3, 10, 20, 15)
        val scheduler = createScheduler(store, backend) { nowMs }

        store.activateOwner(ownerId)
        store.saveOwnerSettings(ownerId, true, 8 * 60, 21 * 60, 60, true)
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, scheduler.syncSchedule().status)
        assertEquals(epochMs(2026, 3, 10, 21, 0), backend.activeAlarm?.plannedTriggerEpochMs)

        // Advance time past the 21:00 trigger outside the active window -> alarm is invalidated/expired.
        nowMs = epochMs(2026, 3, 10, 21, 5)
        backend.failSchedule = true
        val failed = scheduler.syncSchedule()
        assertEquals(HydrationScheduleSyncStatus.SCHEDULE_FAILED, failed.status)
        assertFalse(scheduler.hasPendingAlarm())
        assertNull(backend.activeAlarm)
        assertEquals(1, backend.cancelCallCount)
        val state = store.readActiveState()
        assertNull(state.nextPlannedTriggerEpochMs)
        assertNull(state.lastScheduledRevision)
        assertNull(state.lastScheduledTriggerKind)
        assertNull(state.preservedOverdueTriggerEpochMs)
        assertEquals(HydrationDeliveryOutcome.NEXT_ALARM_SCHEDULE_FAILED.id, state.lastScheduleOutcome)
        assertTrue(
            state.deliveryEventHistory.any { it.outcome == HydrationDeliveryOutcome.OVERDUE_ALARM_SUPERSEDED },
        )
    }

    @Test
    fun syncSchedule_preservesValidOverdueAlarmWhenReplacementFails() {
        val store = HydrationReminderStore(TestStorage())
        val backend = FakeAlarmBackend()
        var nowMs = epochMs(2026, 3, 10, 9, 15)
        val scheduler = createScheduler(store, backend) { nowMs }

        store.activateOwner(ownerId)
        store.saveOwnerSettings(ownerId, true, 8 * 60, 21 * 60, 60, true)
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, scheduler.syncSchedule().status)
        val slot1000 = epochMs(2026, 3, 10, 10, 0)
        assertEquals(slot1000, backend.activeAlarm?.plannedTriggerEpochMs)

        // Advance time to 10:05 inside the active window; replacement (11:00) fails.
        // The valid overdue 10:00 alarm MUST remain registered and never be cancelled.
        nowMs = epochMs(2026, 3, 10, 10, 5)
        backend.failSchedule = true
        val failed = scheduler.syncSchedule()
        assertEquals(HydrationScheduleSyncStatus.SCHEDULE_FAILED, failed.status)
        assertTrue(scheduler.hasPendingAlarm())
        assertEquals(slot1000, backend.activeAlarm?.plannedTriggerEpochMs)
        assertEquals(0, backend.cancelCallCount)
        val state = store.readActiveState()
        assertNull(state.nextPlannedTriggerEpochMs)
        assertNull(state.lastScheduledRevision)
        assertNull(state.lastScheduledTriggerKind)
        assertEquals(slot1000, state.preservedOverdueTriggerEpochMs)
        assertEquals(2L, state.preservedOverdueRevision)
        assertEquals(HydrationTriggerKind.REGULAR.id, state.preservedOverdueTriggerKind)
        assertEquals(HydrationDeliveryOutcome.NEXT_ALARM_SCHEDULE_FAILED.id, state.lastScheduleOutcome)
        assertTrue(
            state.deliveryEventHistory.any {
                it.outcome == HydrationDeliveryOutcome.OVERDUE_ALARM_PRESERVED &&
                    it.plannedSlotEpochMs == slot1000
            },
        )
    }

    @Test
    fun syncSchedule_cancelsWhenIntentionallyDisabledOrSignedOut() {
        val store = HydrationReminderStore(TestStorage())
        val backend = FakeAlarmBackend()
        val nowMs = epochMs(2026, 3, 10, 9, 15)
        val scheduler = createScheduler(store, backend) { nowMs }

        // Signed out -> cancels without scheduling.
        val signedOut = scheduler.syncSchedule()
        assertEquals(HydrationScheduleSyncStatus.CANCELLED, signedOut.status)
        assertFalse(scheduler.hasPendingAlarm())
        assertEquals(1, backend.cancelCallCount)

        // Schedule active alarm first.
        store.activateOwner(ownerId)
        store.saveOwnerSettings(ownerId, true, 8 * 60, 21 * 60, 60, true)
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, scheduler.syncSchedule().status)
        assertTrue(scheduler.hasPendingAlarm())

        // Intentionally disable reminders -> single cancel, metadata cleared.
        store.saveOwnerSettings(ownerId, false, 8 * 60, 21 * 60, 60, true)
        val disabled = scheduler.syncSchedule()
        assertEquals(HydrationScheduleSyncStatus.CANCELLED, disabled.status)
        assertFalse(scheduler.hasPendingAlarm())
        assertNull(backend.activeAlarm)
        assertEquals(2, backend.cancelCallCount)
        val state = store.readActiveState()
        assertNull(state.nextPlannedTriggerEpochMs)
        assertNull(state.lastScheduledRevision)
        assertNull(state.lastScheduledTriggerKind)
    }

    @Test
    fun syncSchedule_handlesOwnerChangeSafelyOnBothSuccessAndFailure() {
        val store = HydrationReminderStore(TestStorage())
        val backend = FakeAlarmBackend()
        val nowMs = epochMs(2026, 3, 10, 9, 15)
        val scheduler = createScheduler(store, backend) { nowMs }

        // Owner A schedules 10:00 alarm.
        store.activateOwner(ownerId)
        store.saveOwnerSettings(ownerId, true, 8 * 60, 21 * 60, 60, true)
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, scheduler.syncSchedule().status)
        assertEquals(ownerId, backend.activeAlarm?.ownerUserId)

        // Switch to Owner B whose scheduling fails -> Owner A's alarm MUST be cancelled and never preserved.
        store.activateOwner(secondOwnerId)
        store.saveOwnerSettings(secondOwnerId, true, 8 * 60, 21 * 60, 30, true)
        backend.failSchedule = true
        val ownerBFail = scheduler.syncSchedule()
        assertEquals(HydrationScheduleSyncStatus.SCHEDULE_FAILED, ownerBFail.status)
        assertFalse(scheduler.hasPendingAlarm())
        assertNull(backend.activeAlarm)
        assertEquals(1, backend.cancelCallCount)
        val ownerBFailState = store.readActiveState()
        assertEquals(secondOwnerId, ownerBFailState.activeOwnerUserId)
        assertNull(ownerBFailState.nextPlannedTriggerEpochMs)
        assertNull(ownerBFailState.lastScheduledRevision)

        // Owner B scheduling succeeds -> active alarm belongs solely to Owner B.
        backend.failSchedule = false
        val ownerBSuccess = scheduler.syncSchedule()
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, ownerBSuccess.status)
        assertTrue(scheduler.hasPendingAlarm())
        assertEquals(secondOwnerId, backend.activeAlarm?.ownerUserId)
        assertEquals(epochMs(2026, 3, 10, 9, 30), backend.activeAlarm?.plannedTriggerEpochMs)

        // Switch back to Owner A and disable Owner A -> cancels Owner B's alarm cleanly.
        store.activateOwner(ownerId)
        store.saveOwnerSettings(ownerId, false, 8 * 60, 21 * 60, 60, true)
        val ownerADisabled = scheduler.syncSchedule()
        assertEquals(HydrationScheduleSyncStatus.CANCELLED, ownerADisabled.status)
        assertFalse(scheduler.hasPendingAlarm())
        assertNull(backend.activeAlarm)
    }

    @Test
    fun androidBackend_preventsLeakedPendingIntentOnInitialFailure() {
        val gateway = FakePlatformAlarmGateway()
        val backend = AndroidHydrationAlarmBackend(gateway, sdkInt = Build.VERSION_CODES.TIRAMISU)
        val spec = HydrationReminderScheduler.buildAlarmIntentSpec(
            packageName = "com.example.fittrack",
            ownerUserId = ownerId,
            scheduleRevision = 2L,
            triggerKind = HydrationTriggerKind.REGULAR,
            plannedTriggerEpochMs = epochMs(2026, 3, 10, 10, 0),
        )

        // SecurityException on initial registration cleans up newly created PendingIntent token.
        gateway.nextSetException = SecurityException("Denied")
        val secResult = backend.scheduleSingleAlarmDetailed(spec)
        assertFalse(secResult.scheduled)
        assertEquals(HydrationDiagnosticErrorCategory.SECURITY_EXCEPTION, secResult.errorCategory)
        assertFalse(backend.hasPendingAlarm("com.example.fittrack"))
        assertTrue(gateway.tokensBySlot.isEmpty())
        assertTrue(gateway.activeAlarmsBySlot.isEmpty())
        assertTrue(gateway.createdTokens.single().cancelled)
        assertEquals(listOf("create:42003", "set:42003", "cancel:42003"), gateway.eventLog)

        // RuntimeException on initial registration also leaves zero leaked tokens.
        gateway.eventLog.clear()
        gateway.nextSetException = IllegalStateException("Alarm limit reached")
        val rtResult = backend.scheduleSingleAlarmDetailed(spec)
        assertFalse(rtResult.scheduled)
        assertEquals(HydrationDiagnosticErrorCategory.ALARM_SCHEDULE_FAILED, rtResult.errorCategory)
        assertFalse(backend.hasPendingAlarm("com.example.fittrack"))
        assertTrue(gateway.tokensBySlot.isEmpty())
        assertTrue(gateway.activeAlarmsBySlot.isEmpty())
        assertTrue(gateway.createdTokens.all { it.cancelled })
    }

    @Test
    fun androidBackend_preservesPriorAlarmOnFailureAndRetiresObsoleteOnlyAfterSuccess() {
        val gateway = FakePlatformAlarmGateway()
        val backend = AndroidHydrationAlarmBackend(gateway, sdkInt = Build.VERSION_CODES.TIRAMISU)
        val initialTime = epochMs(2026, 3, 10, 10, 0)
        val replacementTime = epochMs(2026, 3, 10, 9, 30)

        val initialSpec = HydrationReminderScheduler.buildAlarmIntentSpec(
            packageName = "com.example.fittrack",
            ownerUserId = ownerId,
            scheduleRevision = 2L,
            triggerKind = HydrationTriggerKind.REGULAR,
            plannedTriggerEpochMs = initialTime,
        )
        val replacementSpec = HydrationReminderScheduler.buildAlarmIntentSpec(
            packageName = "com.example.fittrack",
            ownerUserId = ownerId,
            scheduleRevision = 3L,
            triggerKind = HydrationTriggerKind.REGULAR,
            plannedTriggerEpochMs = replacementTime,
        )

        // Initial schedule uses primary slot (42003) with zero cancellations.
        assertTrue(backend.scheduleSingleAlarmDetailed(initialSpec).scheduled)
        assertTrue(backend.hasPendingAlarm("com.example.fittrack"))
        assertEquals(listOf("create:42003", "set:42003"), gateway.eventLog)
        assertEquals(setOf(42003), gateway.activeAlarmsBySlot.keys)

        // Failed replacement uses alternate slot (42007), cleans up 42007 only, and leaves 42003 intact.
        gateway.eventLog.clear()
        gateway.nextSetException = SecurityException("Denied")
        val failedReplacement = backend.scheduleSingleAlarmDetailed(replacementSpec)
        assertFalse(failedReplacement.scheduled)
        assertEquals(HydrationDiagnosticErrorCategory.SECURITY_EXCEPTION, failedReplacement.errorCategory)
        assertTrue(backend.hasPendingAlarm("com.example.fittrack"))
        assertEquals(setOf(42003), gateway.activeAlarmsBySlot.keys)
        assertEquals(setOf(42003), gateway.tokensBySlot.keys)
        assertEquals(initialTime, gateway.activeAlarmsBySlot[42003]?.first)
        assertEquals(2L, gateway.activeAlarmsBySlot[42003]?.second?.spec?.scheduleRevision)
        assertEquals(listOf("create:42007", "set:42007", "cancel:42007"), gateway.eventLog)

        // Successful replacement registers 42007 first, then retires obsolete 42003 once (no duplicate alarms).
        gateway.eventLog.clear()
        assertTrue(backend.scheduleSingleAlarmDetailed(replacementSpec).scheduled)
        assertTrue(backend.hasPendingAlarm("com.example.fittrack"))
        assertEquals(setOf(42007), gateway.activeAlarmsBySlot.keys)
        assertEquals(setOf(42007), gateway.tokensBySlot.keys)
        assertEquals(replacementTime, gateway.activeAlarmsBySlot[42007]?.first)
        assertEquals(3L, gateway.activeAlarmsBySlot[42007]?.second?.spec?.scheduleRevision)
        assertEquals(listOf("create:42007", "set:42007", "cancel:42003"), gateway.eventLog)

        // Explicit cancel clears whichever active slot holds the alarm.
        assertTrue(backend.cancelPendingAlarm("com.example.fittrack"))
        assertFalse(backend.hasPendingAlarm("com.example.fittrack"))
        assertTrue(gateway.activeAlarmsBySlot.isEmpty())
        assertTrue(gateway.tokensBySlot.isEmpty())
    }

    @Test
    fun syncSchedule_preservesExistingDeliveryOutcomeAndClearsFailedAttemptWhenRequested() {
        val store = HydrationReminderStore(TestStorage())
        val backend = FakeAlarmBackend()
        val nowMs = epochMs(2026, 3, 10, 9, 15)
        val scheduler = createScheduler(store, backend) { nowMs }

        store.activateOwner(ownerId)
        store.saveOwnerSettings(ownerId, true, 8 * 60, 21 * 60, 60, true)
        store.recordAlarmDeliveryResult(
            ownerUserId = ownerId,
            recordAlarmReceived = true,
            alarmReceivedEpochMs = nowMs - 60_000L,
            alarmPlannedEpochMs = epochMs(2026, 3, 10, 9, 0),
            lastDeliveryAttemptEpochMs = nowMs - 60_000L,
            lastFiredSlotEpochMs = epochMs(2026, 3, 10, 9, 0),
            lastAttemptedSlotEpochMs = epochMs(2026, 3, 10, 9, 0),
            deliveryOutcome = HydrationDeliveryOutcome.NOTIFICATION_POSTED,
            lastNotificationPostedEpochMs = nowMs - 60_000L,
            clearErrorCategory = true,
        )

        // Scheduling failure must not overwrite NOTIFICATION_POSTED.
        backend.failSchedule = true
        val failedSync = scheduler.syncSchedule(clearFailedAttempt = true)
        assertEquals(HydrationScheduleSyncStatus.SCHEDULE_FAILED, failedSync.status)
        val afterFail = store.readActiveState()
        assertEquals(HydrationDeliveryOutcome.NOTIFICATION_POSTED.id, afterFail.lastDeliveryOutcome)
        assertNull(afterFail.lastErrorCategory)
        assertEquals(HydrationDeliveryOutcome.NEXT_ALARM_SCHEDULE_FAILED.id, afterFail.lastScheduleOutcome)
        assertEquals(HydrationDiagnosticErrorCategory.ALARM_SCHEDULE_FAILED, afterFail.lastScheduleErrorCategory)
        // clearFailedAttempt cleared attempted slot while preserving fired slot.
        assertNull(afterFail.lastAttemptedSlotEpochMs)
        assertEquals(epochMs(2026, 3, 10, 9, 0), afterFail.lastFiredSlotEpochMs)
    }

    @Test
    fun syncSchedule_preservesValidOverdue1201WhileScheduling1231StaysIdempotentAndBounded() {
        val store = HydrationReminderStore(TestStorage())
        val gateway = FakePlatformAlarmGateway()
        val backend = AndroidHydrationAlarmBackend(gateway, sdkInt = Build.VERSION_CODES.TIRAMISU)
        val slot1131 = epochMs(2026, 3, 10, 11, 31)
        val slot1201 = epochMs(2026, 3, 10, 12, 1)
        val slot1231 = epochMs(2026, 3, 10, 12, 31)
        val slot1301 = epochMs(2026, 3, 10, 13, 1)
        var nowMs = epochMs(2026, 3, 10, 11, 45)
        val scheduler = createScheduler(store, backend) { nowMs }

        store.activateOwner(ownerId)
        store.saveOwnerSettings(ownerId, true, 1, 0, 30, true)
        store.updateScheduleRuntimeState(ownerId, lastFiredSlotEpochMs = slot1131)

        // 1. At 11:45, schedule 12:01 in primary slot 42003.
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, scheduler.syncSchedule().status)
        assertEquals(setOf(42003), gateway.activeAlarmsBySlot.keys)
        assertEquals(slot1201, gateway.activeAlarmsBySlot[42003]?.first)

        // 2. Clock advances to 12:02:08 while 12:01 alarm is still overdue in AlarmManager.
        // Routine syncSchedule() MUST preserve 12:01 (42003) and schedule 12:31 in alternate slot 42007.
        nowMs = epochMs(2026, 3, 10, 12, 2) + 8_000L
        gateway.eventLog.clear()
        val syncAt1202 = scheduler.syncSchedule()
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, syncAt1202.status)
        assertEquals(setOf(42003, 42007), gateway.activeAlarmsBySlot.keys)
        assertEquals(slot1201, gateway.activeAlarmsBySlot[42003]?.first)
        assertEquals(slot1231, gateway.activeAlarmsBySlot[42007]?.first)
        assertFalse(gateway.eventLog.any { it.startsWith("cancel:") })

        val state1202 = store.readActiveState()
        assertEquals(slot1201, state1202.preservedOverdueTriggerEpochMs)
        assertEquals(42003, state1202.preservedOverdueRequestCode)
        assertEquals(slot1231, state1202.nextPlannedTriggerEpochMs)
        assertEquals(42007, state1202.nextPlannedRequestCode)
        assertEquals(1, state1202.deliveryEventHistory.count { it.outcome == HydrationDeliveryOutcome.OVERDUE_ALARM_PRESERVED })
        assertEquals(2, state1202.deliveryEventHistory.count { it.outcome == HydrationDeliveryOutcome.ALARM_SCHEDULED })

        // 3. Repeated routine syncSchedule() calls while 12:01 overdue & 12:31 future remain idempotent.
        nowMs = epochMs(2026, 3, 10, 12, 10)
        gateway.eventLog.clear()
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, scheduler.syncSchedule().status)
        assertEquals(emptyList<String>(), gateway.eventLog)
        assertEquals(setOf(42003, 42007), gateway.activeAlarmsBySlot.keys)
        assertEquals(1, store.readActiveState().deliveryEventHistory.count { it.outcome == HydrationDeliveryOutcome.OVERDUE_ALARM_PRESERVED })

        // 4. Advance to 12:32 before either fired: newer overdue 12:31 supersedes older 12:01,
        // cancels 42003, and schedules 13:01 in 42003 (strictly bounded to 2 active slots).
        nowMs = epochMs(2026, 3, 10, 12, 32)
        gateway.eventLog.clear()
        val syncAt1232 = scheduler.syncSchedule()
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, syncAt1232.status)
        assertEquals(setOf(42003, 42007), gateway.activeAlarmsBySlot.keys)
        assertEquals(slot1301, gateway.activeAlarmsBySlot[42003]?.first)
        assertEquals(slot1231, gateway.activeAlarmsBySlot[42007]?.first)
        val state1232 = store.readActiveState()
        assertEquals(slot1231, state1232.preservedOverdueTriggerEpochMs)
        assertEquals(42007, state1232.preservedOverdueRequestCode)
        assertEquals(slot1301, state1232.nextPlannedTriggerEpochMs)
        assertEquals(42003, state1232.nextPlannedRequestCode)
        assertTrue(
            state1232.deliveryEventHistory.any {
                it.outcome == HydrationDeliveryOutcome.OVERDUE_ALARM_SUPERSEDED &&
                    it.plannedSlotEpochMs == slot1201
            },
        )
        assertTrue(
            state1232.deliveryEventHistory.any {
                it.outcome == HydrationDeliveryOutcome.OVERDUE_ALARM_PRESERVED &&
                    it.plannedSlotEpochMs == slot1231
            },
        )
    }

    @Test
    fun syncSchedule_supersedesAndCancelsOverdueAlarmAcrossSettingsGoalPauseSnoozeOutsideWindowAndOwnerChange() {
        val store = HydrationReminderStore(TestStorage())
        val gateway = FakePlatformAlarmGateway()
        val backend = AndroidHydrationAlarmBackend(gateway, sdkInt = Build.VERSION_CODES.TIRAMISU)
        var nowMs = epochMs(2026, 3, 10, 9, 45)
        val scheduler = createScheduler(store, backend) { nowMs }

        store.activateOwner(ownerId)
        store.saveOwnerSettings(ownerId, true, 8 * 60, 21 * 60, 60, true)

        // Helper to put an overdue alarm in preserved state alongside future slot.
        fun establishOverdue1000AndFuture1100() {
            nowMs = epochMs(2026, 3, 10, 9, 45)
            store.saveOwnerSettings(ownerId, true, 8 * 60, 21 * 60, 60, true)
            store.updateHydrationSnapshot(ownerId, "2026-03-10", 500, 2500)
            store.updateScheduleRuntimeState(ownerId, clearSnooze = true)
            assertEquals(HydrationScheduleSyncStatus.SCHEDULED, scheduler.syncSchedule().status)
            nowMs = epochMs(2026, 3, 10, 10, 5)
            assertEquals(HydrationScheduleSyncStatus.SCHEDULED, scheduler.syncSchedule().status)
            assertEquals(2, gateway.activeAlarmsBySlot.size)
        }

        // 1. Settings / revision change invalidates preserved overdue -> cancels overdue token & records OVERDUE_ALARM_SUPERSEDED.
        establishOverdue1000AndFuture1100()
        val overdueCodeSettings = store.readActiveState().preservedOverdueRequestCode!!
        val originalOverdueToken = gateway.tokensBySlot[overdueCodeSettings]!!
        gateway.eventLog.clear()
        val updatedSettingsRev = store.saveOwnerSettings(ownerId, true, 8 * 60, 21 * 60, 30, true).value!!.scheduleRevision
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, scheduler.syncSchedule().status)
        assertTrue(originalOverdueToken.cancelled)
        assertTrue("cancel:$overdueCodeSettings" in gateway.eventLog)
        assertEquals(1, gateway.activeAlarmsBySlot.size)
        val remainingAfterSettingsChange = gateway.activeAlarmsBySlot.values.single()
        assertEquals(epochMs(2026, 3, 10, 10, 30), remainingAfterSettingsChange.first)
        assertEquals(updatedSettingsRev, remainingAfterSettingsChange.second.spec.scheduleRevision)
        assertNull(store.readActiveState().preservedOverdueTriggerEpochMs)
        assertTrue(
            store.readActiveState().deliveryEventHistory.any {
                it.outcome == HydrationDeliveryOutcome.OVERDUE_ALARM_SUPERSEDED &&
                    it.plannedSlotEpochMs == epochMs(2026, 3, 10, 10, 0)
            },
        )

        // 2. Goal pause invalidates preserved overdue.
        establishOverdue1000AndFuture1100()
        store.updateHydrationSnapshot(ownerId, "2026-03-10", 2500, 2500)
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, scheduler.syncSchedule().status)
        assertEquals(1, gateway.activeAlarmsBySlot.size)
        assertEquals(epochMs(2026, 3, 11, 8, 0), gateway.activeAlarmsBySlot.values.single().first)
        assertNull(store.readActiveState().preservedOverdueTriggerEpochMs)

        // 3. Snooze invalidates preserved regular overdue.
        establishOverdue1000AndFuture1100()
        val snoozeTarget = epochMs(2026, 3, 10, 10, 35)
        store.updateScheduleRuntimeState(ownerId, snoozeUntilEpochMs = snoozeTarget)
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, scheduler.syncSchedule().status)
        assertEquals(1, gateway.activeAlarmsBySlot.size)
        assertEquals(snoozeTarget, gateway.activeAlarmsBySlot.values.single().first)
        assertNull(store.readActiveState().preservedOverdueTriggerEpochMs)

        // 4. Outside active window invalidates preserved overdue.
        nowMs = epochMs(2026, 3, 10, 20, 45)
        store.updateScheduleRuntimeState(ownerId, clearSnooze = true)
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, scheduler.syncSchedule().status)
        nowMs = epochMs(2026, 3, 10, 21, 5)
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, scheduler.syncSchedule().status)
        assertEquals(1, gateway.activeAlarmsBySlot.size)
        assertEquals(epochMs(2026, 3, 11, 8, 0), gateway.activeAlarmsBySlot.values.single().first)
        assertNull(store.readActiveState().preservedOverdueTriggerEpochMs)
        assertTrue(
            store.readActiveState().deliveryEventHistory.any {
                it.outcome == HydrationDeliveryOutcome.OVERDUE_ALARM_SUPERSEDED &&
                    it.plannedSlotEpochMs == epochMs(2026, 3, 10, 21, 0)
            },
        )

        // 5. Owner switch cancels Owner A's overdue alarm and does NOT leak OVERDUE_ALARM_SUPERSEDED into Owner B.
        establishOverdue1000AndFuture1100()
        store.activateOwner(secondOwnerId)
        store.saveOwnerSettings(secondOwnerId, true, 8 * 60, 21 * 60, 60, true)
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, scheduler.syncSchedule().status)
        assertEquals(1, gateway.activeAlarmsBySlot.size)
        assertEquals(secondOwnerId, gateway.activeAlarmsBySlot.values.single().second.spec.ownerUserId)
        val ownerBState = store.readActiveState()
        assertFalse(
            ownerBState.deliveryEventHistory.any {
                it.outcome == HydrationDeliveryOutcome.OVERDUE_ALARM_SUPERSEDED
            },
        )
    }

    @Test
    fun thirtyMinuteProduction_preservesOverdueSlotAlongsideNextSlotAndRestoresSixtyMinuteIntervalCleanly() {
        var nowMs = epochMs(2026, 3, 10, 9, 58)
        val store = HydrationReminderStore(TestStorage(), clockMs = { nowMs })
        val gateway = FakePlatformAlarmGateway()
        val backend = AndroidHydrationAlarmBackend(gateway, sdkInt = Build.VERSION_CODES.TIRAMISU)
        val scheduler = createScheduler(store, backend) { nowMs }

        store.activateOwner(ownerId)
        val revThirty = store.saveOwnerSettings(
            ownerUserId = ownerId,
            enabled = true,
            startMinuteOfDay = 8 * 60,
            endMinuteOfDay = 21 * 60,
            intervalMinutes = 30,
            pauseWhenDailyGoalReached = true,
        ).value!!.scheduleRevision

        val slot1000 = epochMs(2026, 3, 10, 10, 0)
        val slot1030 = epochMs(2026, 3, 10, 10, 30)
        val slot1100 = epochMs(2026, 3, 10, 11, 0)

        // Schedules 10:00 in primary slot 42003.
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, scheduler.syncSchedule().status)
        assertEquals(setOf(42003), gateway.activeAlarmsBySlot.keys)
        assertEquals(slot1000, gateway.activeAlarmsBySlot[42003]?.first)
        assertEquals(revThirty, gateway.activeAlarmsBySlot[42003]?.second?.spec?.scheduleRevision)

        // At 10:01, routine sync preserves overdue 10:00 in 42003 and registers 10:30 in alternate slot 42007.
        nowMs = epochMs(2026, 3, 10, 10, 1)
        val originalOverdueToken = gateway.tokensBySlot[42003]!!
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, scheduler.syncSchedule().status)
        assertEquals(setOf(42003, 42007), gateway.activeAlarmsBySlot.keys)
        assertEquals(slot1000, gateway.activeAlarmsBySlot[42003]?.first)
        assertEquals(revThirty, gateway.activeAlarmsBySlot[42003]?.second?.spec?.scheduleRevision)
        assertEquals(slot1030, gateway.activeAlarmsBySlot[42007]?.first)
        assertEquals(revThirty, gateway.activeAlarmsBySlot[42007]?.second?.spec?.scheduleRevision)
        val overdueState = store.readActiveState()
        assertEquals(slot1000, overdueState.preservedOverdueTriggerEpochMs)
        assertEquals(42003, overdueState.preservedOverdueRequestCode)
        assertEquals(slot1030, overdueState.nextPlannedTriggerEpochMs)
        assertEquals(42007, overdueState.nextPlannedRequestCode)
        assertEquals(
            1,
            overdueState.deliveryEventHistory.count {
                it.outcome == HydrationDeliveryOutcome.OVERDUE_ALARM_PRESERVED &&
                    it.plannedSlotEpochMs == slot1000
            },
        )

        // User switches to 60-minute interval at 10:02 -> revision increments, overdue 10:00 is superseded,
        // and only next 60-minute slot 11:00 remains scheduled.
        nowMs = epochMs(2026, 3, 10, 10, 2)
        val revSixty = store.saveOwnerSettings(
            ownerUserId = ownerId,
            enabled = true,
            startMinuteOfDay = 8 * 60,
            endMinuteOfDay = 21 * 60,
            intervalMinutes = 60,
            pauseWhenDailyGoalReached = true,
        ).value!!.scheduleRevision
        assertTrue(revSixty > revThirty)
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, scheduler.syncSchedule(forceReschedule = true).status)
        assertTrue(originalOverdueToken.cancelled)
        assertEquals(1, gateway.activeAlarmsBySlot.size)
        val restoredAlarm = gateway.activeAlarmsBySlot.values.single()
        assertEquals(slot1100, restoredAlarm.first)
        assertEquals(revSixty, restoredAlarm.second.spec.scheduleRevision)
        val restoredState = store.readActiveState()
        assertNull(restoredState.preservedOverdueTriggerEpochMs)
        assertTrue(
            restoredState.deliveryEventHistory.any {
                it.outcome == HydrationDeliveryOutcome.OVERDUE_ALARM_SUPERSEDED &&
                    it.plannedSlotEpochMs == slot1000
            },
        )
    }

    @Test
    fun applyPlan_ignoresStaleActiveStateSnapshotAndPreservesNewerReceiverState() {
        var nowMs = epochMs(2026, 3, 10, 9, 55)
        val store = HydrationReminderStore(TestStorage(), clockMs = { nowMs })
        val gateway = FakePlatformAlarmGateway()
        val backend = AndroidHydrationAlarmBackend(gateway, sdkInt = Build.VERSION_CODES.TIRAMISU)
        val scheduler = createScheduler(store, backend) { nowMs }

        store.activateOwner(ownerId)
        val settings = store.saveOwnerSettings(
            ownerUserId = ownerId,
            enabled = true,
            startMinuteOfDay = 8 * 60,
            endMinuteOfDay = 21 * 60,
            intervalMinutes = 60,
            pauseWhenDailyGoalReached = true,
        ).value!!

        val slot1000 = epochMs(2026, 3, 10, 10, 0)
        val slot1100 = epochMs(2026, 3, 10, 11, 0)

        // Schedule 10:00 and capture an obsolete snapshot that still shows slot1000 pending.
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, scheduler.syncSchedule().status)
        val staleSnapshot = store.readActiveState()

        // Simulate receiver delivering 10:00 and scheduling 11:00.
        nowMs = slot1000
        store.recordAlarmDeliveryResult(
            ownerUserId = ownerId,
            recordAlarmReceived = true,
            alarmReceivedEpochMs = slot1000,
            alarmPlannedEpochMs = slot1000,
            lastDeliveryAttemptEpochMs = slot1000,
            lastFiredSlotEpochMs = slot1000,
            clearLastAttemptedSlot = true,
            deliveryOutcome = HydrationDeliveryOutcome.NOTIFICATION_POSTED,
            lastNotificationPostedEpochMs = slot1000,
            clearErrorCategory = true,
            clearPreservedOverdue = true,
        )
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, scheduler.syncSchedule().status)
        val newerState = store.readActiveState()
        assertEquals(slot1000, newerState.lastFiredSlotEpochMs)
        assertEquals(slot1100, newerState.nextPlannedTriggerEpochMs)
        assertNull(newerState.preservedOverdueTriggerEpochMs)

        // Calling applyPlan with the obsolete snapshot at 10:01 must NOT resurrect
        // slot1000 as preserved overdue or clobber newer receiver delivery metadata.
        nowMs = epochMs(2026, 3, 10, 10, 1)
        val freshPlan = HydrationReminderPlanner.plan(
            HydrationReminderPlanInput(
                activeOwnerUserId = ownerId,
                settings = settings,
                nowEpochMs = nowMs,
                timeZone = nyZone,
            ),
        )
        assertEquals(
            HydrationScheduleSyncStatus.SCHEDULED,
            scheduler.applyPlan(
                ownerUserId = ownerId,
                plan = freshPlan,
                nowEpochMs = nowMs,
                activeStateSnapshot = staleSnapshot,
                timeZone = nyZone,
            ).status,
        )

        val finalState = store.readActiveState()
        assertEquals(slot1000, finalState.lastFiredSlotEpochMs)
        assertEquals(slot1100, finalState.nextPlannedTriggerEpochMs)
        assertEquals(newerState.nextPlannedRequestCode, finalState.nextPlannedRequestCode)
        assertNull(finalState.preservedOverdueTriggerEpochMs)
        assertEquals(1, gateway.activeAlarmsBySlot.size)
        assertEquals(slot1100, gateway.activeAlarmsBySlot.values.single().first)
    }
}
