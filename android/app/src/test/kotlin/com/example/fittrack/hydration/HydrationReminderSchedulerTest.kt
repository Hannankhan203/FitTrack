package com.example.fittrack.hydration

import android.os.Build
import org.junit.Assert.assertEquals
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
        var activeAlarm: HydrationAlarmIntentSpec? = null
        var failSchedule = false

        override fun scheduleSingleAlarm(spec: HydrationAlarmIntentSpec): Boolean {
            if (failSchedule) {
                return false
            }
            activeAlarm = spec
            scheduledSpecs.add(spec)
            return true
        }

        override fun cancelPendingAlarm(packageName: String): Boolean {
            cancelCallCount++
            activeAlarm = null
            return true
        }
    }

    private val ownerId = "11111111-2222-3333-4444-555555555555"
    private val nyZone = TimeZone.getTimeZone("America/New_York")

    private fun epochMs(year: Int, month: Int, day: Int, hour: Int, minute: Int): Long =
        GregorianCalendar(nyZone, Locale.ROOT).apply {
            clear()
            set(year, month - 1, day, hour, minute, 0)
            set(Calendar.MILLISECOND, 0)
        }.timeInMillis

    @Test
    fun syncSchedule_cancelsPriorAlarmBeforeSchedulingSingleNextTrigger() {
        val store = HydrationReminderStore(TestStorage())
        val backend = FakeAlarmBackend()
        var nowMs = epochMs(2026, 3, 10, 9, 15)
        val scheduler = HydrationReminderScheduler(
            packageName = "com.example.fittrack",
            store = store,
            alarmBackend = backend,
            clockMs = { nowMs },
            timeZoneProvider = { nyZone },
            sdkInt = Build.VERSION_CODES.TIRAMISU,
        )

        store.activateOwner(ownerId)
        store.saveOwnerSettings(ownerId, true, 8 * 60, 21 * 60, 60, true)

        val first = scheduler.syncSchedule()
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, first.status)
        assertEquals(1, backend.cancelCallCount)
        assertEquals(1, backend.scheduledSpecs.size)
        assertEquals(epochMs(2026, 3, 10, 10, 0), backend.activeAlarm?.plannedTriggerEpochMs)
        assertEquals(2L, backend.activeAlarm?.scheduleRevision)
        assertEquals(
            epochMs(2026, 3, 10, 10, 0),
            store.readActiveState().nextPlannedTriggerEpochMs,
        )

        // Updating interval cancels old alarm and schedules exactly one new replacement alarm.
        store.saveOwnerSettings(ownerId, true, 8 * 60, 21 * 60, 30, true)
        val second = scheduler.syncSchedule()
        assertEquals(HydrationScheduleSyncStatus.SCHEDULED, second.status)
        assertEquals(2, backend.cancelCallCount)
        assertEquals(2, backend.scheduledSpecs.size)
        assertEquals(epochMs(2026, 3, 10, 9, 30), backend.activeAlarm?.plannedTriggerEpochMs)
        assertEquals(3L, backend.activeAlarm?.scheduleRevision)
    }

    @Test
    fun syncSchedule_cancelsWhenSignedOutOrDisabledAndPreservesSettingsOnAlarmFailure() {
        val store = HydrationReminderStore(TestStorage())
        val backend = FakeAlarmBackend()
        val nowMs = epochMs(2026, 3, 10, 9, 15)
        val scheduler = HydrationReminderScheduler(
            packageName = "com.example.fittrack",
            store = store,
            alarmBackend = backend,
            clockMs = { nowMs },
            timeZoneProvider = { nyZone },
            sdkInt = Build.VERSION_CODES.TIRAMISU,
        )

        // Signed out -> cancels without scheduling.
        val signedOut = scheduler.syncSchedule()
        assertEquals(HydrationScheduleSyncStatus.CANCELLED, signedOut.status)
        assertNull(backend.activeAlarm)

        // Disabled -> cancels without scheduling.
        store.activateOwner(ownerId)
        store.saveOwnerSettings(ownerId, false, 8 * 60, 21 * 60, 60, true)
        val disabled = scheduler.syncSchedule()
        assertEquals(HydrationScheduleSyncStatus.CANCELLED, disabled.status)
        assertNull(backend.activeAlarm)

        // Alarm failure -> returns SCHEDULE_FAILED without wiping persisted settings.
        store.saveOwnerSettings(ownerId, true, 8 * 60, 21 * 60, 30, true)
        backend.failSchedule = true
        val failed = scheduler.syncSchedule()
        assertEquals(HydrationScheduleSyncStatus.SCHEDULE_FAILED, failed.status)
        assertNull(store.readActiveState().nextPlannedTriggerEpochMs)
        assertTrue(store.readActiveState().settings!!.enabled)
        assertEquals(30, store.readActiveState().settings!!.intervalMinutes)
    }
}
