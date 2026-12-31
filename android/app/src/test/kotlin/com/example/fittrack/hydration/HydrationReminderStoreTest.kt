package com.example.fittrack.hydration

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

class HydrationReminderStoreTest {

    private class FakeHydrationPreferenceStorage : HydrationPreferenceStorage {
        private val data = linkedMapOf<String, Any>()
        var failWrites: Boolean = false
        var throwOnWrite: Boolean = false
        var editCount: Int = 0

        fun putRaw(key: String, value: Any) {
            data[key] = value
        }

        fun getRawInt(key: String): Int? = data[key] as? Int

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
            editCount += 1
            if (throwOnWrite) {
                throw RuntimeException("Simulated persistence failure during migration")
            }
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

    @Test
    fun deliveryDiagnostics_sanitizeCategoriesClearOnSignOutAndSwitchAndStoreNoPersonalData() {
        val storage = FakeHydrationPreferenceStorage()
        val store = HydrationReminderStore(storage, clockMs = { 9_000_000L })

        store.activateOwner(ownerA)
        store.updateScheduleRuntimeState(
            ownerUserId = ownerA,
            lastAttemptedSlotEpochMs = 8_900_000L,
            lastScheduledRevision = 2L,
            lastScheduledTriggerKind = HydrationTriggerKind.REGULAR.id,
        )
        store.updateDeliveryDiagnostics(
            ownerUserId = ownerA,
            outcome = HydrationDeliveryOutcome.NOTIFICATION_POSTED,
            lastAlarmReceivedEpochMs = 8_950_000L,
            lastAlarmPlannedEpochMs = 8_900_000L,
            lastNotificationPostedEpochMs = 8_950_100L,
            errorCategory = "SecurityException: user@example.com token=secret123",
        )

        val stateA = store.readActiveState()
        assertEquals(HydrationDeliveryOutcome.NOTIFICATION_POSTED.id, stateA.lastDeliveryOutcome)
        assertEquals(8_950_000L, stateA.lastAlarmReceivedEpochMs)
        assertEquals(8_900_000L, stateA.lastAlarmPlannedEpochMs)
        assertEquals(8_950_100L, stateA.lastNotificationPostedEpochMs)
        // Raw exception strings with personal data must be rejected by the allowlist.
        assertNull(stateA.lastErrorCategory)
        assertFalse(
            storage.snapshotRawKeys().any { key ->
                key.startsWith("last_") && storage.getString(key)?.contains("user@example.com") == true
            },
        )

        // Switching owners clears all diagnostic, scheduled metadata, and event history fields.
        val switchedB = store.activateOwner(ownerB)
        assertTrue(switchedB.succeeded)
        assertNull(switchedB.value.lastAttemptedSlotEpochMs)
        assertNull(switchedB.value.lastScheduledRevision)
        assertNull(switchedB.value.lastScheduledTriggerKind)
        assertNull(switchedB.value.lastDeliveryOutcome)
        assertNull(switchedB.value.lastAlarmReceivedEpochMs)
        assertNull(switchedB.value.lastAlarmPlannedEpochMs)
        assertNull(switchedB.value.lastNotificationPostedEpochMs)
        assertNull(switchedB.value.lastErrorCategory)
        assertNull(switchedB.value.lastDeliveryAttemptEpochMs)
        assertNull(switchedB.value.lastScheduleOutcome)
        assertNull(switchedB.value.lastScheduleErrorCategory)
        assertNull(switchedB.value.lastScheduleUpdatedEpochMs)
        assertTrue(switchedB.value.deliveryEventHistory.isEmpty())

        // Signing out also clears all diagnostic, schedule, and event history fields.
        store.updateScheduleRuntimeState(
            ownerUserId = ownerB,
            lastScheduleOutcome = HydrationDeliveryOutcome.NEXT_ALARM_SCHEDULE_FAILED,
            scheduleErrorCategory = HydrationDiagnosticErrorCategory.SECURITY_EXCEPTION,
            lastScheduleUpdatedEpochMs = 9_050_000L,
            scheduleEvent = HydrationDeliveryEvent(
                eventEpochMs = 9_050_000L,
                plannedSlotEpochMs = 9_100_000L,
                outcome = HydrationDeliveryOutcome.NEXT_ALARM_SCHEDULE_FAILED,
                errorCategory = HydrationDiagnosticErrorCategory.SECURITY_EXCEPTION,
            ),
        )
        assertEquals(
            HydrationDiagnosticErrorCategory.SECURITY_EXCEPTION,
            store.readActiveState().lastScheduleErrorCategory,
        )
        assertEquals(1, store.readActiveState().deliveryEventHistory.size)
        val signedOut = store.signOut()
        assertTrue(signedOut.succeeded)
        assertNull(signedOut.value.lastDeliveryOutcome)
        assertNull(signedOut.value.lastErrorCategory)
        assertNull(signedOut.value.lastScheduleOutcome)
        assertNull(signedOut.value.lastScheduleErrorCategory)
        assertTrue(signedOut.value.deliveryEventHistory.isEmpty())
    }

    @Test
    fun saveOwnerSettings_doesNotBumpRevisionWhenUnchangedAndClearsStaleSlotsWhenChanged() {
        val storage = FakeHydrationPreferenceStorage()
        val store = HydrationReminderStore(storage, clockMs = { 1_000_000L })

        store.activateOwner(ownerA)
        val initial = store.saveOwnerSettings(ownerA, true, 1, 0, 30, true)
        assertEquals(2L, initial.value?.scheduleRevision)

        store.updateScheduleRuntimeState(
            ownerUserId = ownerA,
            lastFiredSlotEpochMs = 900_000L,
            lastAttemptedSlotEpochMs = 950_000L,
            nextPlannedTriggerEpochMs = 1_500_000L,
            lastScheduledRevision = 2L,
            lastScheduledTriggerKind = HydrationTriggerKind.REGULAR.id,
        )

        // Saving identical settings preserves revision and slot timestamps.
        val unchanged = store.saveOwnerSettings(ownerA, true, 1, 0, 30, true)
        assertEquals(2L, unchanged.value?.scheduleRevision)
        assertEquals(900_000L, store.readActiveState().lastFiredSlotEpochMs)
        assertEquals(950_000L, store.readActiveState().lastAttemptedSlotEpochMs)

        // Changing interval bumps revision and clears stale fired/attempted slots.
        val changed = store.saveOwnerSettings(ownerA, true, 1, 0, 60, true)
        assertEquals(3L, changed.value?.scheduleRevision)
        assertNull(store.readActiveState().lastFiredSlotEpochMs)
        assertNull(store.readActiveState().lastAttemptedSlotEpochMs)

        // Disabling clears snooze, next trigger, and scheduled metadata.
        store.updateScheduleRuntimeState(
            ownerUserId = ownerA,
            snoozeUntilEpochMs = 1_200_000L,
            nextPlannedTriggerEpochMs = 1_600_000L,
            lastScheduledRevision = 3L,
            lastScheduledTriggerKind = HydrationTriggerKind.REGULAR.id,
        )
        val disabled = store.saveOwnerSettings(ownerA, false, 1, 0, 60, true)
        assertEquals(4L, disabled.value?.scheduleRevision)
        assertNull(store.readActiveState().snoozeUntilEpochMs)
        assertNull(store.readActiveState().nextPlannedTriggerEpochMs)
        assertNull(store.readActiveState().lastScheduledRevision)
        assertNull(store.readActiveState().lastScheduledTriggerKind)
    }

    @Test
    fun saveOwnerSettingsAndSnapshot_isAtomicOnInvalidSnapshot() {
        val storage = FakeHydrationPreferenceStorage()
        val store = HydrationReminderStore(storage, clockMs = { 2_000_000L })

        // Invalid snapshot rejects before activating owner or committing settings.
        val invalid = store.saveOwnerSettingsAndSnapshot(
            ownerUserId = ownerA,
            enabled = true,
            startMinuteOfDay = 1,
            endMinuteOfDay = 0,
            intervalMinutes = 30,
            pauseWhenDailyGoalReached = true,
            updateSnapshot = true,
            dateKey = null,
            consumedMl = 500,
            targetMl = 2500,
        )
        assertEquals(HydrationStoreStatus.INVALID_SNAPSHOT, invalid.status)
        assertNull(store.readActiveState().activeOwnerUserId)
        assertFalse(store.readOwnerSettings(ownerA).value!!.enabled)

        // Valid atomic commit activates owner, saves settings, and stores snapshot together.
        val valid = store.saveOwnerSettingsAndSnapshot(
            ownerUserId = ownerA,
            enabled = true,
            startMinuteOfDay = 1,
            endMinuteOfDay = 0,
            intervalMinutes = 30,
            pauseWhenDailyGoalReached = true,
            updateSnapshot = true,
            dateKey = "2026-03-10",
            consumedMl = 500,
            targetMl = 2500,
        )
        assertTrue(valid.succeeded)
        val state = store.readActiveState()
        assertEquals(ownerA, state.activeOwnerUserId)
        assertTrue(state.settings!!.enabled)
        assertEquals(500, state.hydrationSnapshot?.consumedMl)
        assertEquals(2500, state.hydrationSnapshot?.targetMl)
    }

    @Test
    fun deliveryEventHistory_enforces20EventBoundChronologicalOrderAndNoPersonalData() {
        val storage = FakeHydrationPreferenceStorage()
        val store = HydrationReminderStore(storage, clockMs = { 10_000_000L })
        store.activateOwner(ownerA)

        // Append 25 events out of timestamp order -> preserves latest 20 in chronological order.
        for (i in 1..25) {
            val reversedTs = (26 - i) * 1_000L
            store.recordAlarmDeliveryResult(
                ownerUserId = ownerA,
                deliveryOutcome = HydrationDeliveryOutcome.NOTIFICATION_POSTED,
                errorCategory = "RawException: user@example.com owner=$ownerA intake=2000ml",
                eventsToAppend = listOf(
                    HydrationDeliveryEvent(
                        eventEpochMs = reversedTs,
                        plannedSlotEpochMs = reversedTs - 100L,
                        outcome = HydrationDeliveryOutcome.NOTIFICATION_POSTED,
                        errorCategory = "RawException: user@example.com owner=$ownerA",
                    ),
                ),
            )
        }

        val active = store.readActiveState()
        assertEquals(HydrationReminderStore.MAX_DELIVERY_EVENT_HISTORY, active.deliveryEventHistory.size)
        assertEquals(20, active.deliveryEventHistory.size)
        assertEquals(6_000L, active.deliveryEventHistory.first().eventEpochMs)
        assertEquals(25_000L, active.deliveryEventHistory.last().eventEpochMs)
        for (index in 1 until active.deliveryEventHistory.size) {
            assertTrue(
                active.deliveryEventHistory[index - 1].eventEpochMs <=
                    active.deliveryEventHistory[index].eventEpochMs,
            )
        }
        assertTrue(active.deliveryEventHistory.all { it.errorCategory == null })

        val persistedHistory = storage.getString(HydrationReminderStore.KEY_DELIVERY_EVENT_HISTORY) ?: ""
        assertFalse(persistedHistory.contains("user@example.com"))
        assertFalse(persistedHistory.contains("RawException"))
        assertFalse(persistedHistory.contains(ownerA))
        assertFalse(persistedHistory.contains("2000ml"))
    }

    @Test
    fun deliveryEventHistory_recoversSafelyFromCorruptedOrIncompleteStorage() {
        val storage = FakeHydrationPreferenceStorage()
        storage.putRaw(HydrationReminderStore.KEY_SCHEMA_VERSION, HydrationReminderStore.SCHEMA_VERSION)
        storage.putRaw(HydrationReminderStore.KEY_ACTIVE_OWNER_USER_ID, ownerA)
        storage.putRaw(
            HydrationReminderStore.KEY_DELIVERY_EVENT_HISTORY,
            listOf(
                "not-a-timestamp|1000|notification_posted|",
                "3000|bad-slot|alarm_received|",
                "2000||unknown_outcome_v99|",
                "bad-format-single-column",
                "-50|1000|alarm_received|",
                "4000|3900|notification_post_failed|Raw leaked secret message",
                "1500||suppressed_goal_reached|",
            ).joinToString("\n"),
        )

        val store = HydrationReminderStore(storage)
        val active = store.readActiveState()

        assertTrue(active.isSchemaSupported)
        assertEquals(2, active.deliveryEventHistory.size)
        assertEquals(1500L, active.deliveryEventHistory[0].eventEpochMs)
        assertNull(active.deliveryEventHistory[0].plannedSlotEpochMs)
        assertEquals(HydrationDeliveryOutcome.SUPPRESSED_GOAL_REACHED, active.deliveryEventHistory[0].outcome)
        assertNull(active.deliveryEventHistory[0].errorCategory)

        assertEquals(4000L, active.deliveryEventHistory[1].eventEpochMs)
        assertEquals(3900L, active.deliveryEventHistory[1].plannedSlotEpochMs)
        assertEquals(HydrationDeliveryOutcome.NOTIFICATION_POST_FAILED, active.deliveryEventHistory[1].outcome)
        assertNull(active.deliveryEventHistory[1].errorCategory)
    }

    @Test
    fun clearFailedAttemptAndSaveAndActivate_clearAttemptedSlotWithoutClearingFiredSlot() {
        val storage = FakeHydrationPreferenceStorage()
        val store = HydrationReminderStore(storage, clockMs = { 5_000_000L })
        store.activateOwner(ownerA)
        store.saveOwnerSettingsAndSnapshot(
            ownerUserId = ownerA,
            enabled = true,
            startMinuteOfDay = 8 * 60,
            endMinuteOfDay = 21 * 60,
            intervalMinutes = 30,
            pauseWhenDailyGoalReached = true,
            updateSnapshot = false,
        )
        store.updateScheduleRuntimeState(
            ownerUserId = ownerA,
            lastFiredSlotEpochMs = 4_200_000L,
            lastAttemptedSlotEpochMs = 4_800_000L,
        )

        // Deliberate Save & Activate with unchanged fields clears failed attempt while keeping fired slot.
        val resaved = store.saveOwnerSettingsAndSnapshot(
            ownerUserId = ownerA,
            enabled = true,
            startMinuteOfDay = 8 * 60,
            endMinuteOfDay = 21 * 60,
            intervalMinutes = 30,
            pauseWhenDailyGoalReached = true,
            updateSnapshot = false,
        )
        assertTrue(resaved.succeeded)
        val afterResave = store.readActiveState()
        assertNull(afterResave.lastAttemptedSlotEpochMs)
        assertEquals(4_200_000L, afterResave.lastFiredSlotEpochMs)

        // Explicit clearFailedAttempt behaves identically for recovery operations.
        store.updateScheduleRuntimeState(ownerUserId = ownerA, lastAttemptedSlotEpochMs = 4_900_000L)
        val cleared = store.clearFailedAttempt(ownerA)
        assertTrue(cleared.succeeded)
        assertNull(cleared.value.lastAttemptedSlotEpochMs)
        assertEquals(4_200_000L, cleared.value.lastFiredSlotEpochMs)
    }

    @Test
    fun processWideStoreLock_serializesConcurrentWritesWithoutCorruptingHistory() {
        val storage = FakeHydrationPreferenceStorage()
        val store1 = HydrationReminderStore(storage, clockMs = { 50_000L })
        val store2 = HydrationReminderStore(storage, clockMs = { 50_000L })
        store1.activateOwner(ownerA)

        val threadPool = Executors.newFixedThreadPool(4)
        val startGate = CountDownLatch(1)
        val doneGate = CountDownLatch(16)
        try {
            for (i in 1..16) {
                val targetStore = if (i % 2 == 0) store1 else store2
                val ts = 10_000L + i * 1_000L
                threadPool.submit {
                    startGate.await(2, TimeUnit.SECONDS)
                    targetStore.recordAlarmDeliveryResult(
                        ownerUserId = ownerA,
                        deliveryOutcome = HydrationDeliveryOutcome.NOTIFICATION_POSTED,
                        eventsToAppend = listOf(
                            HydrationDeliveryEvent(
                                eventEpochMs = ts,
                                plannedSlotEpochMs = ts,
                                outcome = HydrationDeliveryOutcome.NOTIFICATION_POSTED,
                            ),
                        ),
                    )
                    doneGate.countDown()
                }
            }
            startGate.countDown()
            assertTrue(doneGate.await(5, TimeUnit.SECONDS))
        } finally {
            threadPool.shutdownNow()
        }

        val state = store1.readActiveState()
        assertEquals(16, state.deliveryEventHistory.size)
        assertEquals((1..16).map { 10_000L + it * 1_000L }, state.deliveryEventHistory.map { it.eventEpochMs })
    }

    @Test
    fun preservedOverdueMetadataAndOutcomes_persistSafelyAndClearOnDisableOwnerSwitchAndSignOut() {
        val storage = FakeHydrationPreferenceStorage()
        val store = HydrationReminderStore(storage, clockMs = { 5_000_000L })

        store.activateOwner(ownerA)
        store.saveOwnerSettings(ownerA, true, 1, 0, 30, true)

        assertFalse(HydrationDeliveryOutcome.OVERDUE_ALARM_PRESERVED.isSchedulingOutcome)
        assertFalse(HydrationDeliveryOutcome.OVERDUE_ALARM_CAUGHT_UP.isSchedulingOutcome)
        assertFalse(HydrationDeliveryOutcome.OVERDUE_ALARM_SUPERSEDED.isSchedulingOutcome)

        store.updateScheduleRuntimeState(
            ownerUserId = ownerA,
            nextPlannedTriggerEpochMs = 5_100_000L,
            nextPlannedRequestCode = 42007,
            lastScheduledRevision = 2L,
            lastScheduledTriggerKind = HydrationTriggerKind.REGULAR.id,
            lastScheduleOutcome = HydrationDeliveryOutcome.ALARM_SCHEDULED,
            lastScheduleUpdatedEpochMs = 5_000_000L,
            preservedOverdueTriggerEpochMs = 4_900_000L,
            preservedOverdueRevision = 2L,
            preservedOverdueTriggerKind = HydrationTriggerKind.REGULAR.id,
            preservedOverdueRequestCode = 42003,
            additionalScheduleEvents = listOf(
                HydrationDeliveryEvent(4_990_000L, 4_900_000L, HydrationDeliveryOutcome.OVERDUE_ALARM_PRESERVED),
                HydrationDeliveryEvent(5_000_000L, 5_100_000L, HydrationDeliveryOutcome.ALARM_SCHEDULED),
            ),
        )

        val loaded = store.readActiveState()
        assertEquals(42007, loaded.nextPlannedRequestCode)
        assertEquals(4_900_000L, loaded.preservedOverdueTriggerEpochMs)
        assertEquals(2L, loaded.preservedOverdueRevision)
        assertEquals(HydrationTriggerKind.REGULAR.id, loaded.preservedOverdueTriggerKind)
        assertEquals(42003, loaded.preservedOverdueRequestCode)
        assertEquals(
            listOf(
                HydrationDeliveryOutcome.OVERDUE_ALARM_PRESERVED,
                HydrationDeliveryOutcome.ALARM_SCHEDULED,
            ),
            loaded.deliveryEventHistory.map { it.outcome },
        )

        // Enabling with changed interval bumps revision while retaining preservedOverdue metadata so syncSchedule can supersede/cancel it.
        store.saveOwnerSettings(ownerA, true, 1, 0, 60, true)
        assertEquals(4_900_000L, store.readActiveState().preservedOverdueTriggerEpochMs)

        // Explicitly disabling reminders clears preserved overdue and request-code metadata.
        store.saveOwnerSettings(ownerA, false, 1, 0, 60, true)
        val afterDisable = store.readActiveState()
        assertNull(afterDisable.nextPlannedRequestCode)
        assertNull(afterDisable.preservedOverdueTriggerEpochMs)
        assertNull(afterDisable.preservedOverdueRevision)
        assertNull(afterDisable.preservedOverdueTriggerKind)
        assertNull(afterDisable.preservedOverdueRequestCode)

        // Switching owner or signing out also clears preserved overdue metadata.
        store.updateScheduleRuntimeState(
            ownerUserId = ownerA,
            nextPlannedTriggerEpochMs = 5_200_000L,
            nextPlannedRequestCode = 42007,
            preservedOverdueTriggerEpochMs = 4_950_000L,
            preservedOverdueRevision = 3L,
            preservedOverdueTriggerKind = HydrationTriggerKind.SNOOZE.id,
            preservedOverdueRequestCode = 42003,
        )
        val switchedB = store.activateOwner(ownerB)
        assertNull(switchedB.value.nextPlannedRequestCode)
        assertNull(switchedB.value.preservedOverdueTriggerEpochMs)
        assertNull(switchedB.value.preservedOverdueRequestCode)

        store.updateScheduleRuntimeState(
            ownerUserId = ownerB,
            preservedOverdueTriggerEpochMs = 5_000_000L,
            preservedOverdueRevision = 1L,
            preservedOverdueTriggerKind = HydrationTriggerKind.REGULAR.id,
            preservedOverdueRequestCode = 42003,
        )
        val signedOut = store.signOut()
        assertNull(signedOut.value.preservedOverdueTriggerEpochMs)
        assertNull(signedOut.value.preservedOverdueRequestCode)
    }

    @Test
    fun legacyFiveMinuteInterval_migratesToThirtyMinutesPreservingAllSettingsAndOwnerIsolation() {
        val storage = FakeHydrationPreferenceStorage()
        val store = HydrationReminderStore(storage, clockMs = { 6_000_000L })

        val prefixA = "owner.$ownerA."
        val prefixB = "owner.$ownerB."
        storage.putRaw(HydrationReminderStore.KEY_SCHEMA_VERSION, HydrationReminderStore.SCHEMA_VERSION)
        storage.putRaw(HydrationReminderStore.KEY_ACTIVE_OWNER_USER_ID, ownerA)
        storage.putRaw(prefixA + HydrationReminderStore.SUFFIX_ENABLED, true)
        storage.putRaw(prefixA + HydrationReminderStore.SUFFIX_START_MINUTE_OF_DAY, 22 * 60)
        storage.putRaw(prefixA + HydrationReminderStore.SUFFIX_END_MINUTE_OF_DAY, 6 * 60 + 30)
        storage.putRaw(prefixA + HydrationReminderStore.SUFFIX_INTERVAL_MINUTES, 5)
        storage.putRaw(prefixA + HydrationReminderStore.SUFFIX_PAUSE_WHEN_GOAL_REACHED, false)
        storage.putRaw(prefixA + HydrationReminderStore.SUFFIX_SCHEDULE_REVISION, 7L)

        storage.putRaw(prefixB + HydrationReminderStore.SUFFIX_ENABLED, false)
        storage.putRaw(prefixB + HydrationReminderStore.SUFFIX_START_MINUTE_OF_DAY, 9 * 60)
        storage.putRaw(prefixB + HydrationReminderStore.SUFFIX_END_MINUTE_OF_DAY, 20 * 60)
        storage.putRaw(prefixB + HydrationReminderStore.SUFFIX_INTERVAL_MINUTES, 120)
        storage.putRaw(prefixB + HydrationReminderStore.SUFFIX_PAUSE_WHEN_GOAL_REACHED, true)
        storage.putRaw(prefixB + HydrationReminderStore.SUFFIX_SCHEDULE_REVISION, 3L)

        // First read migrates ownerA's interval 5 -> 30 while preserving all other preferences and ownerB.
        val firstState = store.readActiveState()
        assertEquals(ownerA, firstState.activeOwnerUserId)
        val migrated = firstState.settings
        assertNotNull(migrated)
        assertTrue(migrated!!.enabled)
        assertEquals(22 * 60, migrated.startMinuteOfDay)
        assertEquals(6 * 60 + 30, migrated.endMinuteOfDay)
        assertEquals(30, migrated.intervalMinutes)
        assertFalse(migrated.pauseWhenDailyGoalReached)
        assertEquals(7L, migrated.scheduleRevision)
        assertEquals(30, storage.getRawInt(prefixA + HydrationReminderStore.SUFFIX_INTERVAL_MINUTES))
        assertEquals(1, storage.editCount)

        // OwnerB remains completely untouched.
        assertEquals(120, storage.getRawInt(prefixB + HydrationReminderStore.SUFFIX_INTERVAL_MINUTES))
        val ownerBRead = store.readOwnerSettings(ownerB)
        assertTrue(ownerBRead.succeeded)
        assertEquals(120, ownerBRead.value?.intervalMinutes)
        assertEquals(9 * 60, ownerBRead.value?.startMinuteOfDay)
        assertEquals(20 * 60, ownerBRead.value?.endMinuteOfDay)
        assertTrue(ownerBRead.value?.pauseWhenDailyGoalReached == true)
        assertEquals(3L, ownerBRead.value?.scheduleRevision)
        assertEquals(1, storage.editCount)

        // Second read returns migrated 30-minute settings without rewriting storage.
        val secondRead = store.readOwnerSettings(ownerA)
        assertTrue(secondRead.succeeded)
        assertEquals(migrated, secondRead.value)
        assertEquals(1, storage.editCount)

        // Attempting to save 5 minutes directly is now rejected.
        val rejectedSave = store.saveOwnerSettings(
            ownerUserId = ownerA,
            enabled = true,
            startMinuteOfDay = 8 * 60,
            endMinuteOfDay = 21 * 60,
            intervalMinutes = 5,
            pauseWhenDailyGoalReached = true,
        )
        assertEquals(HydrationStoreStatus.INVALID_SETTINGS, rejectedSave.status)
    }

    @Test
    fun legacyFiveMinuteInterval_handlesCorruptFieldsWriteFailureAndOtherUnsupportedIntervalsSafely() {
        // 1. Legacy 5 with corrupt equal start/end falls back to disabled defaults without writing.
        val corruptStorage = FakeHydrationPreferenceStorage()
        val corruptStore = HydrationReminderStore(corruptStorage, clockMs = { 7_000_000L })
        val prefix = "owner.$ownerA."
        corruptStorage.putRaw(HydrationReminderStore.KEY_SCHEMA_VERSION, HydrationReminderStore.SCHEMA_VERSION)
        corruptStorage.putRaw(prefix + HydrationReminderStore.SUFFIX_ENABLED, true)
        corruptStorage.putRaw(prefix + HydrationReminderStore.SUFFIX_START_MINUTE_OF_DAY, 540)
        corruptStorage.putRaw(prefix + HydrationReminderStore.SUFFIX_END_MINUTE_OF_DAY, 540)
        corruptStorage.putRaw(prefix + HydrationReminderStore.SUFFIX_INTERVAL_MINUTES, 5)
        corruptStorage.putRaw(prefix + HydrationReminderStore.SUFFIX_PAUSE_WHEN_GOAL_REACHED, false)
        corruptStorage.putRaw(prefix + HydrationReminderStore.SUFFIX_SCHEDULE_REVISION, 4L)

        val corruptRead = corruptStore.readOwnerSettings(ownerA).value!!
        assertFalse(corruptRead.enabled)
        assertEquals(HydrationReminderSettings.DEFAULT_INTERVAL_MINUTES, corruptRead.intervalMinutes)
        assertEquals(4L, corruptRead.scheduleRevision)
        assertEquals(0, corruptStorage.editCount)
        assertEquals(5, corruptStorage.getRawInt(prefix + HydrationReminderStore.SUFFIX_INTERVAL_MINUTES))

        // 2. Valid legacy 5 when write fails still returns migrated 30-minute settings.
        val readOnlyStorage = FakeHydrationPreferenceStorage().apply {
            putRaw(HydrationReminderStore.KEY_SCHEMA_VERSION, HydrationReminderStore.SCHEMA_VERSION)
            putRaw(prefix + HydrationReminderStore.SUFFIX_ENABLED, true)
            putRaw(prefix + HydrationReminderStore.SUFFIX_START_MINUTE_OF_DAY, 7 * 60)
            putRaw(prefix + HydrationReminderStore.SUFFIX_END_MINUTE_OF_DAY, 22 * 60)
            putRaw(prefix + HydrationReminderStore.SUFFIX_INTERVAL_MINUTES, 5)
            putRaw(prefix + HydrationReminderStore.SUFFIX_PAUSE_WHEN_GOAL_REACHED, false)
            putRaw(prefix + HydrationReminderStore.SUFFIX_SCHEDULE_REVISION, 9L)
            failWrites = true
        }
        val readOnlyStore = HydrationReminderStore(readOnlyStorage, clockMs = { 7_000_000L })
        val readOnlyResult = readOnlyStore.readOwnerSettings(ownerA).value!!
        assertTrue(readOnlyResult.enabled)
        assertEquals(7 * 60, readOnlyResult.startMinuteOfDay)
        assertEquals(22 * 60, readOnlyResult.endMinuteOfDay)
        assertEquals(30, readOnlyResult.intervalMinutes)
        assertFalse(readOnlyResult.pauseWhenDailyGoalReached)
        assertEquals(9L, readOnlyResult.scheduleRevision)

        // 3. Valid legacy 5 when edit() throws RuntimeException still returns migrated 30-minute settings.
        val throwingStorage = FakeHydrationPreferenceStorage().apply {
            putRaw(HydrationReminderStore.KEY_SCHEMA_VERSION, HydrationReminderStore.SCHEMA_VERSION)
            putRaw(prefix + HydrationReminderStore.SUFFIX_ENABLED, true)
            putRaw(prefix + HydrationReminderStore.SUFFIX_START_MINUTE_OF_DAY, 6 * 60 + 30)
            putRaw(prefix + HydrationReminderStore.SUFFIX_END_MINUTE_OF_DAY, 21 * 60 + 30)
            putRaw(prefix + HydrationReminderStore.SUFFIX_INTERVAL_MINUTES, 5)
            putRaw(prefix + HydrationReminderStore.SUFFIX_PAUSE_WHEN_GOAL_REACHED, true)
            putRaw(prefix + HydrationReminderStore.SUFFIX_SCHEDULE_REVISION, 11L)
            throwOnWrite = true
        }
        val throwingStore = HydrationReminderStore(throwingStorage, clockMs = { 7_000_000L })
        val throwingResult = throwingStore.readOwnerSettings(ownerA).value!!
        assertTrue(throwingResult.enabled)
        assertEquals(6 * 60 + 30, throwingResult.startMinuteOfDay)
        assertEquals(21 * 60 + 30, throwingResult.endMinuteOfDay)
        assertEquals(30, throwingResult.intervalMinutes)
        assertTrue(throwingResult.pauseWhenDailyGoalReached)
        assertEquals(11L, throwingResult.scheduleRevision)
        assertEquals(1, throwingStorage.editCount)

        // 4. Other unsupported interval (e.g. 45) retains existing fallback to disabled defaults.
        val otherInvalidStorage = FakeHydrationPreferenceStorage().apply {
            putRaw(HydrationReminderStore.KEY_SCHEMA_VERSION, HydrationReminderStore.SCHEMA_VERSION)
            putRaw(prefix + HydrationReminderStore.SUFFIX_ENABLED, true)
            putRaw(prefix + HydrationReminderStore.SUFFIX_START_MINUTE_OF_DAY, 8 * 60)
            putRaw(prefix + HydrationReminderStore.SUFFIX_END_MINUTE_OF_DAY, 21 * 60)
            putRaw(prefix + HydrationReminderStore.SUFFIX_INTERVAL_MINUTES, 45)
            putRaw(prefix + HydrationReminderStore.SUFFIX_PAUSE_WHEN_GOAL_REACHED, false)
            putRaw(prefix + HydrationReminderStore.SUFFIX_SCHEDULE_REVISION, 5L)
        }
        val otherInvalidStore = HydrationReminderStore(otherInvalidStorage, clockMs = { 7_000_000L })
        val otherInvalidResult = otherInvalidStore.readOwnerSettings(ownerA).value!!
        assertFalse(otherInvalidResult.enabled)
        assertEquals(HydrationReminderSettings.DEFAULT_INTERVAL_MINUTES, otherInvalidResult.intervalMinutes)
        assertEquals(5L, otherInvalidResult.scheduleRevision)
        assertEquals(0, otherInvalidStorage.editCount)
    }
}
