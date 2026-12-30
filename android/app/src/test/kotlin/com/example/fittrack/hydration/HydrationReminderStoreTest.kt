package com.example.fittrack.hydration

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class HydrationReminderStoreTest {

    private class FakeHydrationPreferenceStorage : HydrationPreferenceStorage {
        private val data = linkedMapOf<String, Any>()
        var failWrites: Boolean = false

        fun putRaw(key: String, value: Any) {
            data[key] = value
        }

        fun snapshotRawKeys(): Set<String> = data.keys.toSet()

        override fun getAllKeys(): Set<String> = data.keys.toSet()

        override fun contains(key: String): Boolean = data.containsKey(key)

        override fun getInt(key: String): Int? = data[key] as? Int

        override fun getLong(key: String): Long? = when (val raw = data[key]) {
            is Long -> raw
            is Int -> raw.toLong()
            else -> null
        }

        override fun getBoolean(key: String): Boolean? = data[key] as? Boolean

        override fun getString(key: String): String? = data[key] as? String

        override fun edit(block: (HydrationPreferenceEditor) -> Unit): Boolean {
            if (failWrites) {
                return false
            }
            val staging = linkedMapOf<String, Any>()
            staging.putAll(data)
            val editor = object : HydrationPreferenceEditor {
                override fun putInt(key: String, value: Int) {
                    staging[key] = value
                }

                override fun putLong(key: String, value: Long) {
                    staging[key] = value
                }

                override fun putBoolean(key: String, value: Boolean) {
                    staging[key] = value
                }

                override fun putString(key: String, value: String) {
                    staging[key] = value
                }

                override fun remove(key: String) {
                    staging.remove(key)
                }

                override fun clear() {
                    staging.clear()
                }
            }
            block(editor)
            data.clear()
            data.putAll(staging)
            return true
        }
    }

    private val ownerA = "11111111-2222-3333-4444-555555555555"
    private val ownerAUpper = "11111111-2222-3333-4444-555555555555".uppercase()
    private val ownerB = "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"

    @Test
    fun freshStore_hasNoActiveOwnerAndDormantDefaultsDisabled() {
        val storage = FakeHydrationPreferenceStorage()
        val store = HydrationReminderStore(storage, clockMs = { 1_000_000L })

        val active = store.readActiveState()
        assertTrue(active.isSchemaSupported)
        assertFalse(active.hasActiveOwner)
        assertNull(active.activeOwnerUserId)
        assertNull(active.settings)
        assertNull(active.hydrationSnapshot)
        assertNull(active.snoozeUntilEpochMs)
        assertNull(active.lastFiredSlotEpochMs)
        assertNull(active.nextPlannedTriggerEpochMs)

        val dormant = store.readOwnerSettings(ownerA)
        assertTrue(dormant.succeeded)
        assertNotNull(dormant.value)
        assertFalse(dormant.value!!.enabled)
        assertTrue(dormant.value!!.pauseWhenDailyGoalReached)
    }

    @Test
    fun saveAndReadOwnerSettings_normalizesUuidAndIncrementsScheduleRevision() {
        val storage = FakeHydrationPreferenceStorage()
        val store = HydrationReminderStore(storage, clockMs = { 10_000L })

        val activated = store.activateOwner(ownerAUpper)
        assertTrue(activated.succeeded)
        assertEquals(ownerA, activated.value.activeOwnerUserId)

        val firstSave = store.saveOwnerSettings(
            ownerUserId = ownerAUpper,
            enabled = true,
            startMinuteOfDay = 22 * 60,
            endMinuteOfDay = 6 * 60,
            intervalMinutes = 30,
            pauseWhenDailyGoalReached = false,
        )
        assertTrue(firstSave.succeeded)
        assertEquals(2L, firstSave.value?.scheduleRevision)
        assertEquals(30, firstSave.value?.intervalMinutes)

        val secondSave = store.saveOwnerSettings(
            ownerUserId = ownerA,
            enabled = true,
            startMinuteOfDay = 8 * 60,
            endMinuteOfDay = 21 * 60,
            intervalMinutes = 120,
            pauseWhenDailyGoalReached = true,
        )
        assertTrue(secondSave.succeeded)
        assertEquals(3L, secondSave.value?.scheduleRevision)

        val active = store.readActiveState()
        assertEquals(3L, active.settings?.scheduleRevision)
        assertEquals(120, active.settings?.intervalMinutes)
        assertTrue(active.settings?.pauseWhenDailyGoalReached == true)
    }

    @Test
    fun ownerSwitchingAndSignOut_clearsTransientStateWhilePreservingPerOwnerSettings() {
        val storage = FakeHydrationPreferenceStorage()
        val store = HydrationReminderStore(storage, clockMs = { 5_000_000L })

        store.activateOwner(ownerA)
        store.saveOwnerSettings(
            ownerUserId = ownerA,
            enabled = true,
            startMinuteOfDay = 7 * 60,
            endMinuteOfDay = 20 * 60,
            intervalMinutes = 30,
            pauseWhenDailyGoalReached = true,
        )
        store.updateHydrationSnapshot(
            ownerUserId = ownerA,
            dateKey = "2026-03-10",
            consumedMl = 1600,
            targetMl = 2500,
        )
        store.updateScheduleRuntimeState(
            ownerUserId = ownerA,
            snoozeUntilEpochMs = 5_900_000L,
            lastFiredSlotEpochMs = 4_800_000L,
            nextPlannedTriggerEpochMs = 5_900_000L,
        )

        // Switching to ownerB must clear ownerA's snapshot, snooze, lastFired, and nextPlanned immediately.
        val switchedToB = store.activateOwner(ownerB)
        assertTrue(switchedToB.succeeded)
        assertEquals(ownerB, switchedToB.value.activeOwnerUserId)
        assertNull(switchedToB.value.hydrationSnapshot)
        assertNull(switchedToB.value.snoozeUntilEpochMs)
        assertNull(switchedToB.value.lastFiredSlotEpochMs)
        assertNull(switchedToB.value.nextPlannedTriggerEpochMs)
        assertFalse(switchedToB.value.settings!!.enabled)

        // Stale update from ownerA is rejected while ownerB is active.
        val crossOwnerSnapshotWrite = store.updateHydrationSnapshot(
            ownerUserId = ownerA,
            dateKey = "2026-03-10",
            consumedMl = 2200,
            targetMl = 2500,
        )
        assertEquals(HydrationStoreStatus.OWNER_MISMATCH, crossOwnerSnapshotWrite.status)
        assertNull(store.readActiveState().hydrationSnapshot)

        val crossOwnerRuntimeWrite = store.updateScheduleRuntimeState(
            ownerUserId = ownerA,
            snoozeUntilEpochMs = 9_999_999L,
        )
        assertEquals(HydrationStoreStatus.OWNER_MISMATCH, crossOwnerRuntimeWrite.status)

        // Signing out clears active owner and transient state, but keeps ownerA's settings intact.
        store.updateHydrationSnapshot(ownerB, "2026-03-10", 500, 2000)
        val signedOut = store.signOut()
        assertTrue(signedOut.succeeded)
        assertNull(signedOut.value.activeOwnerUserId)
        assertNull(signedOut.value.hydrationSnapshot)

        val backToA = store.activateOwner(ownerA)
        assertEquals(ownerA, backToA.value.activeOwnerUserId)
        assertTrue(backToA.value.settings!!.enabled)
        assertEquals(30, backToA.value.settings!!.intervalMinutes)
        assertNull(backToA.value.hydrationSnapshot)
    }

    @Test
    fun updateHydrationSnapshot_distinguishesUnknownFromZeroAndRejectsInvalidValues() {
        val storage = FakeHydrationPreferenceStorage()
        val store = HydrationReminderStore(storage, clockMs = { 77_000L })
        store.activateOwner(ownerA)

        // Zero consumed on explicit date is valid and fresh.
        val zeroSnapshot = store.updateHydrationSnapshot(
            ownerUserId = ownerA,
            dateKey = "2026-03-10",
            consumedMl = 0,
            targetMl = 2500,
        )
        assertTrue(zeroSnapshot.succeeded)
        assertEquals(0, zeroSnapshot.value?.consumedMl)
        assertEquals(2500, zeroSnapshot.value?.targetMl)

        // Unknown consumed (null) with goal only clears cached consumed without fabricating 0.
        val unknownConsumed = store.updateHydrationSnapshot(
            ownerUserId = ownerA,
            dateKey = null,
            consumedMl = null,
            targetMl = 2500,
        )
        assertTrue(unknownConsumed.succeeded)
        assertNull(unknownConsumed.value?.consumedMl)
        assertEquals(2500, unknownConsumed.value?.targetMl)

        // Invalid date, negative intake, or out-of-range target are rejected.
        assertEquals(
            HydrationStoreStatus.INVALID_SNAPSHOT,
            store.updateHydrationSnapshot(ownerA, "2025-02-29", 500, 2500).status,
        )
        assertEquals(
            HydrationStoreStatus.INVALID_SNAPSHOT,
            store.updateHydrationSnapshot(ownerA, "2026-03-10", -1, 2500).status,
        )
        assertEquals(
            HydrationStoreStatus.INVALID_SNAPSHOT,
            store.updateHydrationSnapshot(ownerA, "2026-03-10", 500, 0).status,
        )
        assertEquals(
            HydrationStoreStatus.INVALID_SNAPSHOT,
            store.updateHydrationSnapshot(ownerA, null, 500, 2500).status,
        )
    }

    @Test
    fun corruptAndUnsupportedSchemaHandling_degradesSafelyAndFailsClosed() {
        val storage = FakeHydrationPreferenceStorage()
        storage.putRaw(HydrationReminderStore.KEY_SCHEMA_VERSION, HydrationReminderStore.SCHEMA_VERSION)
        storage.putRaw(HydrationReminderStore.KEY_ACTIVE_OWNER_USER_ID, ownerA)
        storage.putRaw(HydrationReminderStore.KEY_CACHED_DATE_KEY, "2026-03-10")
        storage.putRaw(HydrationReminderStore.KEY_CACHED_CONSUMED_ML, "corrupt-string")
        storage.putRaw(HydrationReminderStore.KEY_CACHED_TARGET_ML, -200)
        // Corrupt interval -> settings should fall back to disabled defaults while preserving revision.
        val prefix = "owner.$ownerA."
        storage.putRaw(prefix + HydrationReminderStore.SUFFIX_ENABLED, true)
        storage.putRaw(prefix + HydrationReminderStore.SUFFIX_START_MINUTE_OF_DAY, 480)
        storage.putRaw(prefix + HydrationReminderStore.SUFFIX_END_MINUTE_OF_DAY, 1260)
        storage.putRaw(prefix + HydrationReminderStore.SUFFIX_INTERVAL_MINUTES, 999)
        storage.putRaw(prefix + HydrationReminderStore.SUFFIX_PAUSE_WHEN_GOAL_REACHED, true)
        storage.putRaw(prefix + HydrationReminderStore.SUFFIX_SCHEDULE_REVISION, 5L)

        val store = HydrationReminderStore(storage)
        val active = store.readActiveState()

        assertTrue(active.isSchemaSupported)
        assertEquals(ownerA, active.activeOwnerUserId)
        assertFalse(active.settings!!.enabled)
        assertEquals(5L, active.settings!!.scheduleRevision)
        // Corrupt intake degrades to null (unknown), not 0 ml.
        assertNull(active.hydrationSnapshot?.consumedMl)
        assertNull(active.hydrationSnapshot?.targetMl)

        // Unsupported schema version fails closed.
        storage.putRaw(HydrationReminderStore.KEY_SCHEMA_VERSION, 99)
        val unsupported = store.readActiveState()
        assertFalse(unsupported.isSchemaSupported)
        assertFalse(unsupported.hasActiveOwner)
        assertEquals(HydrationStoreStatus.UNSUPPORTED_SCHEMA, store.activateOwner(ownerA).status)
    }

    @Test
    fun clearOwnerAndWriteFailures_behavePredictablyWithoutCorruptingOtherOwner() {
        val storage = FakeHydrationPreferenceStorage()
        val store = HydrationReminderStore(storage)

        store.saveOwnerSettings(ownerA, true, 480, 1260, 60, true)
        store.saveOwnerSettings(ownerB, true, 540, 1200, 120, false)
        store.activateOwner(ownerA)
        store.updateHydrationSnapshot(ownerA, "2026-03-10", 800, 2500)

        val clearedA = store.clearOwner(ownerA)
        assertTrue(clearedA.succeeded)
        assertNull(clearedA.value.activeOwnerUserId)
        assertNull(clearedA.value.hydrationSnapshot)
        assertFalse(storage.snapshotRawKeys().any { it.startsWith("owner.$ownerA.") })
        assertTrue(storage.snapshotRawKeys().any { it.startsWith("owner.$ownerB.") })

        val readB = store.readOwnerSettings(ownerB)
        assertTrue(readB.succeeded)
        assertTrue(readB.value!!.enabled)
        assertEquals(120, readB.value!!.intervalMinutes)

        storage.failWrites = true
        val failedActivate = store.activateOwner(ownerB)
        assertEquals(HydrationStoreStatus.WRITE_FAILED, failedActivate.status)
    }
}
