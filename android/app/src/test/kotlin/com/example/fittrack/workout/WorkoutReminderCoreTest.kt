package com.example.fittrack.workout

import java.util.Calendar
import java.util.GregorianCalendar
import java.util.Locale
import java.util.TimeZone
import kotlin.random.Random
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class WorkoutReminderCoreTest {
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

    private fun localDateKey(epochMs: Long, timeZone: TimeZone): String {
        val cal = GregorianCalendar(timeZone, Locale.ROOT).apply {
            timeInMillis = epochMs
        }
        return WorkoutIdentifiers.formatLocalDate(
            cal.get(Calendar.YEAR),
            cal.get(Calendar.MONTH) + 1,
            cal.get(Calendar.DAY_OF_MONTH),
        )
    }

    private class InMemoryWorkoutStorage(
        var failWrites: Boolean = false,
    ) : WorkoutPreferenceStorage {
        val values = LinkedHashMap<String, Any>()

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
            if (failWrites) return false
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

    @Test
    fun allSevenIsoWeekdaysMapAndValidate() {
        // 2026-01-05 is Monday through 2026-01-11 Sunday.
        val expected = mapOf(
            "2026-01-05" to WorkoutIdentifiers.ISO_MONDAY,
            "2026-01-06" to WorkoutIdentifiers.ISO_TUESDAY,
            "2026-01-07" to WorkoutIdentifiers.ISO_WEDNESDAY,
            "2026-01-08" to WorkoutIdentifiers.ISO_THURSDAY,
            "2026-01-09" to WorkoutIdentifiers.ISO_FRIDAY,
            "2026-01-10" to WorkoutIdentifiers.ISO_SATURDAY,
            "2026-01-11" to WorkoutIdentifiers.ISO_SUNDAY,
        )
        for ((dateKey, expectedIso) in expected) {
            assertEquals(expectedIso, WorkoutIdentifiers.isoWeekdayForDateKey(dateKey))
        }
        assertTrue(WorkoutIdentifiers.decodeWeekdays("7,1,3,5") == setOf(1, 3, 5, 7))
        assertEquals("1,3,5,7", WorkoutIdentifiers.encodeWeekdays(setOf(7, 3, 1, 5)))
        assertNull(WorkoutIdentifiers.decodeWeekdays("0,1"))
        assertNull(WorkoutIdentifiers.decodeWeekdays("1,8"))
        assertNull(WorkoutIdentifiers.decodeWeekdays("1,mon"))
    }

    @Test
    fun selectedAndNonSelectedWeekdaysScheduleCorrectly() {
        // Monday 2026-01-05 with Tuesday (2) and Thursday (4) selected.
        val settings = WorkoutReminderSettings(
            masterEnabled = true,
            weekdays = setOf(WorkoutIdentifiers.ISO_TUESDAY, WorkoutIdentifiers.ISO_THURSDAY),
        )
        val decision = WorkoutReminderPlanner.plan(
            WorkoutReminderPlanInput(
                activeOwnerUserId = ownerA,
                settings = settings,
                nowEpochMs = epochMs(2026, 1, 5, 10, 0, utc),
                timeZone = utc,
                random = Random(42),
            ),
        )
        assertTrue(decision.shouldScheduleAlarm)
        assertFalse(decision.isTodayScheduled)
        assertEquals(WorkoutPlanReason.NEXT_SELECTED_DAY, decision.reason)
        assertEquals("2026-01-06", decision.nextTriggerDateKey)
        assertNotNull(decision.nextTriggerEpochMs)

        // Empty weekdays produce suppression with NO_SELECTED_WEEKDAYS.
        val emptyDecision = WorkoutReminderPlanner.plan(
            WorkoutReminderPlanInput(
                activeOwnerUserId = ownerA,
                settings = settings.copy(weekdays = emptySet()),
                nowEpochMs = epochMs(2026, 1, 5, 10, 0, utc),
                timeZone = utc,
                random = Random(42),
            ),
        )
        assertFalse(emptyDecision.shouldScheduleAlarm)
        assertEquals(WorkoutPlanReason.NO_SELECTED_WEEKDAYS, emptyDecision.reason)
    }

    @Test
    fun effectiveDatedScheduleHistoryMatchesTrackingScheduleSemantics() {
        val history = listOf(
            WorkoutWeekdayScheduleEntry(
                effectiveFromDateKey = null,
                weekdays = setOf(1, 3, 5),
            ),
            WorkoutWeekdayScheduleEntry(
                effectiveFromDateKey = "2026-01-12",
                weekdays = setOf(2, 4, 6),
            ),
            WorkoutWeekdayScheduleEntry(
                effectiveFromDateKey = "2026-01-20",
                weekdays = emptySet(),
            ),
        )
        val encoded = WorkoutEffectiveScheduleResolver.encodeHistory(history)
        assertEquals(history, WorkoutEffectiveScheduleResolver.decodeHistory(encoded))

        val settings = WorkoutReminderSettings(
            masterEnabled = true,
            weekdays = setOf(1, 3, 5),
            scheduleHistory = history,
        )
        // Before 2026-01-12 -> undated baseline (Mon/Wed/Fri)
        assertEquals(setOf(1, 3, 5), settings.resolvedWeekdaysForDate("2026-01-05"))
        assertEquals(setOf(1, 3, 5), settings.resolvedWeekdaysForDate("2026-01-11"))
        // On/after 2026-01-12 -> dated entry (Tue/Thu/Sat)
        assertEquals(setOf(2, 4, 6), settings.resolvedWeekdaysForDate("2026-01-12"))
        assertEquals(setOf(2, 4, 6), settings.resolvedWeekdaysForDate("2026-01-19"))
        // On/after 2026-01-20 -> explicit empty weekdays
        assertEquals(emptySet<Int>(), settings.resolvedWeekdaysForDate("2026-01-20"))

        // Dated-only history without undated entry returns empty before earliest date.
        val datedOnly = WorkoutReminderSettings(
            masterEnabled = true,
            weekdays = setOf(1, 2, 3),
            scheduleHistory = listOf(
                WorkoutWeekdayScheduleEntry("2026-01-15", setOf(4, 5)),
            ),
        )
        assertEquals(emptySet<Int>(), datedOnly.resolvedWeekdaysForDate("2026-01-14"))
        assertEquals(setOf(4, 5), datedOnly.resolvedWeekdaysForDate("2026-01-15"))

        // Planner jumps ahead to future effectiveFrom date when earlier days are inactive.
        val jumpDecision = WorkoutReminderPlanner.plan(
            WorkoutReminderPlanInput(
                activeOwnerUserId = ownerA,
                settings = datedOnly,
                nowEpochMs = epochMs(2026, 1, 10, 8, 0, utc),
                timeZone = utc,
                random = Random(7),
            ),
        )
        assertTrue(jumpDecision.shouldScheduleAlarm)
        assertEquals("2026-01-15", jumpDecision.nextTriggerDateKey)
    }

    @Test
    fun defaultSettingsAndValidationEnforceBounds() {
        val defaults = WorkoutReminderSettings()
        assertFalse(defaults.masterEnabled)
        assertEquals(9 * 60, defaults.startMinuteOfDay)
        assertEquals(20 * 60, defaults.endMinuteOfDay)
        assertEquals(3, defaults.remindersPerDay)
        assertEquals(90, defaults.minSpacingMinutes)
        assertTrue(defaults.validate().isValid)

        assertFalse(
            defaults.copy(startMinuteOfDay = 1200, endMinuteOfDay = 540).validate().isValid,
        )
        assertFalse(
            defaults.copy(startMinuteOfDay = 600, endMinuteOfDay = 600).validate().isValid,
        )
        assertFalse(defaults.copy(remindersPerDay = 0).validate().isValid)
        assertFalse(defaults.copy(remindersPerDay = 25).validate().isValid)
        assertFalse(defaults.copy(minSpacingMinutes = 5).validate().isValid)
        assertFalse(defaults.copy(weekdays = setOf(0, 1)).validate().isValid)
        assertFalse(defaults.copy(scheduleRevision = 0L).validate().isValid)
        assertFalse(
            defaults.copy(
                scheduleHistory = listOf(
                    WorkoutWeekdayScheduleEntry("2026-02-30", setOf(1)),
                ),
            ).validate().isValid,
        )

        // Dynamic capacity helpers & validation alignment.
        assertEquals(0, WorkoutReminderSettings.effectiveMaxRemindersForWindow(-1, 90))
        assertEquals(0, WorkoutReminderSettings.effectiveMaxRemindersForWindow(90, 0))
        assertEquals(2, WorkoutReminderSettings.effectiveMaxRemindersForWindow(90, 90))
        assertEquals(6, WorkoutReminderSettings.effectiveMaxRemindersForWindow(450, 90))
        assertEquals(8, WorkoutReminderSettings.effectiveMaxRemindersForWindow(660, 90))
        assertEquals(12, WorkoutReminderSettings.effectiveMaxRemindersForWindow(990, 90))
        assertEquals(16, WorkoutReminderSettings.maxSlotsForWindow(1439, 90))
        assertEquals(12, WorkoutReminderSettings.effectiveMaxRemindersForWindow(1439, 90))
        assertEquals(8, defaults.effectiveMaxRemindersPerDay())
        assertEquals(3, defaults.effectiveRemindersPerDay())

        val boundaryCases = listOf(
            Triple(9 * 60, 10 * 60 + 30, 2), // 90m -> 2
            Triple(9 * 60, 16 * 60 + 30, 6), // 450m -> 6
            Triple(9 * 60, 20 * 60, 8), // 660m -> 8
            Triple(6 * 60, 22 * 60 + 30, 12), // 990m -> 12
            Triple(0, 1439, 12), // 1439m -> 12 (never 16)
        )
        for ((start, end, expectedMax) in boundaryCases) {
            val minValid = defaults.copy(
                startMinuteOfDay = start,
                endMinuteOfDay = end,
                remindersPerDay = 1,
            )
            assertTrue(minValid.validate().isValid)

            val exactMax = defaults.copy(
                startMinuteOfDay = start,
                endMinuteOfDay = end,
                remindersPerDay = expectedMax,
            )
            assertTrue(exactMax.validate().isValid)
            assertEquals(expectedMax, exactMax.effectiveMaxRemindersPerDay())

            val overMax = defaults.copy(
                startMinuteOfDay = start,
                endMinuteOfDay = end,
                remindersPerDay = expectedMax + 1,
            )
            assertEquals(
                listOf(WorkoutSettingsValidationError.INVALID_REMINDERS_PER_DAY),
                overMax.validate().errors,
            )
        }

        val fullDayTooMany = defaults.copy(
            startMinuteOfDay = 0,
            endMinuteOfDay = 1439,
            remindersPerDay = 16,
        )
        assertEquals(
            listOf(WorkoutSettingsValidationError.INVALID_REMINDERS_PER_DAY),
            fullDayTooMany.validate().errors,
        )

        val oversizedForDefault = defaults.copy(remindersPerDay = 9)
        assertEquals(8, oversizedForDefault.effectiveRemindersPerDay())
        assertEquals(
            listOf(WorkoutSettingsValidationError.INVALID_REMINDERS_PER_DAY),
            oversizedForDefault.validate().errors,
        )

        // Invalid window or spacing must not add a misleading INVALID_REMINDERS_PER_DAY error.
        assertEquals(
            listOf(WorkoutSettingsValidationError.INVALID_TIME_WINDOW),
            defaults.copy(startMinuteOfDay = 1200, endMinuteOfDay = 540, remindersPerDay = 8)
                .validate().errors,
        )
        assertEquals(
            listOf(WorkoutSettingsValidationError.INVALID_MIN_SPACING),
            defaults.copy(minSpacingMinutes = 5, remindersPerDay = 8).validate().errors,
        )
    }

    @Test
    fun randomizedSlotsRespectBoundsSpacingAndNarrowWindows() {
        val mondayStart = epochMs(2026, 1, 5, 9, 0, utc)
        val mondayEnd = epochMs(2026, 1, 5, 20, 0, utc)
        val settings = WorkoutReminderSettings(
            masterEnabled = true,
            startMinuteOfDay = 9 * 60,
            endMinuteOfDay = 20 * 60,
            remindersPerDay = 3,
            minSpacingMinutes = 90,
            weekdays = setOf(WorkoutIdentifiers.ISO_MONDAY),
        )
        for (seed in 0..50) {
            val plan = WorkoutReminderPlanner.plan(
                WorkoutReminderPlanInput(
                    activeOwnerUserId = ownerA,
                    settings = settings,
                    nowEpochMs = epochMs(2026, 1, 5, 7, 0, utc),
                    timeZone = utc,
                    random = Random(seed),
                ),
            )
            assertEquals(3, plan.todaySlotsEpochMs.size)
            for (slot in plan.todaySlotsEpochMs) {
                assertTrue(slot in mondayStart..mondayEnd)
            }
            for (i in 1 until plan.todaySlotsEpochMs.size) {
                val gapMs = plan.todaySlotsEpochMs[i] - plan.todaySlotsEpochMs[i - 1]
                assertTrue("Expected gap >= 90m, got ${gapMs / 60_000}m", gapMs >= 90 * 60_000L)
            }
        }

        // Oversized count for a narrow 60-minute window fails validation instead of silently planning.
        val narrowInvalidSettings = settings.copy(
            startMinuteOfDay = 9 * 60,
            endMinuteOfDay = 10 * 60,
            remindersPerDay = 3,
            minSpacingMinutes = 90,
        )
        assertEquals(
            listOf(WorkoutSettingsValidationError.INVALID_REMINDERS_PER_DAY),
            narrowInvalidSettings.validate().errors,
        )

        // Valid 1-reminder narrow 60-minute window schedules 1 slot inside bounds.
        val narrowValidPlan = WorkoutReminderPlanner.plan(
            WorkoutReminderPlanInput(
                activeOwnerUserId = ownerA,
                settings = narrowInvalidSettings.copy(remindersPerDay = 1),
                nowEpochMs = epochMs(2026, 1, 5, 8, 0, utc),
                timeZone = utc,
                random = Random(11),
            ),
        )
        assertEquals(1, narrowValidPlan.todaySlotsEpochMs.size)
        assertTrue(
            narrowValidPlan.todaySlotsEpochMs.single() in
                epochMs(2026, 1, 5, 9, 0, utc)..epochMs(2026, 1, 5, 10, 0, utc),
        )

        // DST spring-forward shrinks elapsed time (01:00 EST -> 04:30 EDT = 150 min) below nominal 210 min;
        // runtime safeguard clamps count from 3 down to 2 with >= 90m spacing.
        val springShortenedSettings = settings.copy(
            startMinuteOfDay = 1 * 60,
            endMinuteOfDay = 4 * 60 + 30,
            remindersPerDay = 3,
            minSpacingMinutes = 90,
            weekdays = setOf(WorkoutIdentifiers.ISO_SUNDAY),
        )
        assertTrue(springShortenedSettings.validate().isValid)
        val springShortenedPlan = WorkoutReminderPlanner.plan(
            WorkoutReminderPlanInput(
                activeOwnerUserId = ownerA,
                settings = springShortenedSettings,
                nowEpochMs = epochMs(2026, 3, 8, 0, 30, newYork),
                timeZone = newYork,
                random = Random(11),
            ),
        )
        assertEquals(2, springShortenedPlan.todaySlotsEpochMs.size)
        assertTrue(
            springShortenedPlan.todaySlotsEpochMs[1] - springShortenedPlan.todaySlotsEpochMs[0] >=
                90 * 60_000L,
        )

        // Exact-fit 180-minute window produces 09:00, 10:30, 12:00.
        val exactFitSettings = settings.copy(
            startMinuteOfDay = 9 * 60,
            endMinuteOfDay = 12 * 60,
            remindersPerDay = 3,
            minSpacingMinutes = 90,
        )
        val exactPlan = WorkoutReminderPlanner.plan(
            WorkoutReminderPlanInput(
                activeOwnerUserId = ownerA,
                settings = exactFitSettings,
                nowEpochMs = epochMs(2026, 1, 5, 8, 0, utc),
                timeZone = utc,
                random = Random(99),
            ),
        )
        assertEquals(
            listOf(
                epochMs(2026, 1, 5, 9, 0, utc),
                epochMs(2026, 1, 5, 10, 30, utc),
                epochMs(2026, 1, 5, 12, 0, utc),
            ),
            exactPlan.todaySlotsEpochMs,
        )
    }

    @Test
    fun persistedDailySlotsStayStableAcrossRepeatedPlanning() {
        val settings = WorkoutReminderSettings(
            masterEnabled = true,
            weekdays = setOf(WorkoutIdentifiers.ISO_MONDAY),
            scheduleRevision = 3L,
        )
        val first = WorkoutReminderPlanner.plan(
            WorkoutReminderPlanInput(
                activeOwnerUserId = ownerA,
                settings = settings,
                nowEpochMs = epochMs(2026, 1, 5, 7, 30, utc),
                timeZone = utc,
                random = Random(1),
            ),
        )
        assertTrue(first.didRegenerateDailySlots)
        val persisted = first.dailySlotsToPersist!!

        // Re-plan with a completely different Random seed — persisted slots MUST be reused.
        val second = WorkoutReminderPlanner.plan(
            WorkoutReminderPlanInput(
                activeOwnerUserId = ownerA,
                settings = settings,
                nowEpochMs = epochMs(2026, 1, 5, 8, 0, utc),
                timeZone = utc,
                persistedDailySlots = persisted,
                random = Random(99999),
            ),
        )
        assertFalse(second.didRegenerateDailySlots)
        assertEquals(first.todaySlotsEpochMs, second.todaySlotsEpochMs)
    }

    @Test
    fun slotsRegenerateOnRevisionWindowDateOrTimeZoneChange() {
        val settings = WorkoutReminderSettings(
            masterEnabled = true,
            weekdays = WorkoutIdentifiers.ALL_ISO_WEEKDAYS,
            scheduleRevision = 1L,
        )
        val initial = WorkoutReminderPlanner.plan(
            WorkoutReminderPlanInput(
                activeOwnerUserId = ownerA,
                settings = settings,
                nowEpochMs = epochMs(2026, 1, 5, 7, 0, utc),
                timeZone = utc,
                random = Random(12),
            ),
        )
        val persisted = initial.dailySlotsToPersist!!

        val revised = WorkoutReminderPlanner.plan(
            WorkoutReminderPlanInput(
                activeOwnerUserId = ownerA,
                settings = settings.copy(scheduleRevision = 2L),
                nowEpochMs = epochMs(2026, 1, 5, 7, 0, utc),
                timeZone = utc,
                persistedDailySlots = persisted,
                random = Random(13),
            ),
        )
        assertTrue(revised.didRegenerateDailySlots)

        val windowChanged = WorkoutReminderPlanner.plan(
            WorkoutReminderPlanInput(
                activeOwnerUserId = ownerA,
                settings = settings.copy(startMinuteOfDay = 10 * 60),
                nowEpochMs = epochMs(2026, 1, 5, 7, 0, utc),
                timeZone = utc,
                persistedDailySlots = persisted,
                random = Random(14),
            ),
        )
        assertTrue(windowChanged.didRegenerateDailySlots)

        val tzChanged = WorkoutReminderPlanner.plan(
            WorkoutReminderPlanInput(
                activeOwnerUserId = ownerA,
                settings = settings,
                nowEpochMs = epochMs(2026, 1, 5, 12, 0, utc),
                timeZone = newYork,
                persistedDailySlots = persisted,
                random = Random(15),
            ),
        )
        assertTrue(tzChanged.didRegenerateDailySlots)
        assertEquals("America/New_York", tzChanged.timeZoneId)

        val nextDay = WorkoutReminderPlanner.plan(
            WorkoutReminderPlanInput(
                activeOwnerUserId = ownerA,
                settings = settings,
                nowEpochMs = epochMs(2026, 1, 6, 7, 0, utc),
                timeZone = utc,
                persistedDailySlots = persisted,
                random = Random(16),
            ),
        )
        assertTrue(nextDay.didRegenerateDailySlots)
        assertEquals("2026-01-06", nextDay.currentLocalDateKey)
    }

    @Test
    fun localDateResolutionRespectsTimeZoneBoundary() {
        // 2026-01-06 02:00 UTC is still 2026-01-05 21:00 EST (Monday in New York).
        val instant = epochMs(2026, 1, 6, 2, 0, utc)
        assertEquals("2026-01-06", localDateKey(instant, utc))
        assertEquals("2026-01-05", localDateKey(instant, newYork))

        val settings = WorkoutReminderSettings(
            masterEnabled = true,
            weekdays = setOf(WorkoutIdentifiers.ISO_MONDAY),
        )
        val nyPlan = WorkoutReminderPlanner.plan(
            WorkoutReminderPlanInput(
                activeOwnerUserId = ownerA,
                settings = settings,
                nowEpochMs = instant,
                timeZone = newYork,
                random = Random(5),
            ),
        )
        assertEquals("2026-01-05", nyPlan.currentLocalDateKey)
        assertTrue(nyPlan.isTodayScheduled)
        assertTrue(nyPlan.isPastTodayWindow)
        assertEquals("2026-01-12", nyPlan.nextTriggerDateKey)
    }

    @Test
    fun dstSpringForwardAndFallBackProduceValidSpacedSlots() {
        // US DST spring-forward: Sunday 2026-03-08 (clocks jump 02:00 -> 03:00).
        val springSettings = WorkoutReminderSettings(
            masterEnabled = true,
            startMinuteOfDay = 1 * 60, // 01:00 EST
            endMinuteOfDay = 5 * 60, // 05:00 EDT (3 hours elapsed = 180 min)
            remindersPerDay = 3,
            minSpacingMinutes = 90,
            weekdays = setOf(WorkoutIdentifiers.ISO_SUNDAY),
        )
        val springPlan = WorkoutReminderPlanner.plan(
            WorkoutReminderPlanInput(
                activeOwnerUserId = ownerA,
                settings = springSettings,
                nowEpochMs = epochMs(2026, 3, 8, 0, 30, newYork),
                timeZone = newYork,
                random = Random(21),
            ),
        )
        assertEquals(3, springPlan.todaySlotsEpochMs.size)
        for (i in 1 until springPlan.todaySlotsEpochMs.size) {
            assertTrue(
                springPlan.todaySlotsEpochMs[i] - springPlan.todaySlotsEpochMs[i - 1] >=
                    90 * 60_000L,
            )
        }

        // Window lying completely inside the skipped DST hour produces zero invalid bursts.
        val skippedOnlySettings = springSettings.copy(
            startMinuteOfDay = 2 * 60 + 10,
            endMinuteOfDay = 2 * 60 + 50,
            remindersPerDay = 1,
            minSpacingMinutes = 30,
        )
        val skippedPlan = WorkoutReminderPlanner.plan(
            WorkoutReminderPlanInput(
                activeOwnerUserId = ownerA,
                settings = skippedOnlySettings,
                nowEpochMs = epochMs(2026, 3, 8, 0, 30, newYork),
                timeZone = newYork,
                random = Random(21),
            ),
        )
        assertTrue(skippedPlan.todaySlotsEpochMs.isEmpty())

        // US DST fall-back: Sunday 2026-11-01 (01:00..02:00 occurs twice).
        val fallSettings = WorkoutReminderSettings(
            masterEnabled = true,
            startMinuteOfDay = 0 * 60 + 30,
            endMinuteOfDay = 3 * 60 + 30, // 4 hours elapsed = 240 min
            remindersPerDay = 3,
            minSpacingMinutes = 90,
            weekdays = setOf(WorkoutIdentifiers.ISO_SUNDAY),
        )
        val fallPlan = WorkoutReminderPlanner.plan(
            WorkoutReminderPlanInput(
                activeOwnerUserId = ownerA,
                settings = fallSettings,
                nowEpochMs = epochMs(2026, 11, 1, 0, 0, newYork),
                timeZone = newYork,
                random = Random(22),
            ),
        )
        assertEquals(3, fallPlan.todaySlotsEpochMs.size)
        for (i in 1 until fallPlan.todaySlotsEpochMs.size) {
            assertTrue(
                fallPlan.todaySlotsEpochMs[i] - fallPlan.todaySlotsEpochMs[i - 1] >=
                    90 * 60_000L,
            )
        }
    }

    @Test
    fun completionSnapshotSuppressesRemainingTodayAndMovesToNextSelectedDay() {
        val settings = WorkoutReminderSettings(
            masterEnabled = true,
            weekdays = setOf(WorkoutIdentifiers.ISO_MONDAY, WorkoutIdentifiers.ISO_WEDNESDAY),
        )
        val snapshot = WorkoutDailyCompletionSnapshot(
            ownerUserId = ownerA,
            dateKey = "2026-01-05",
            completed = true,
            capturedAtEpochMs = epochMs(2026, 1, 5, 11, 0, utc),
        )
        val plan = WorkoutReminderPlanner.plan(
            WorkoutReminderPlanInput(
                activeOwnerUserId = ownerA,
                settings = settings,
                nowEpochMs = epochMs(2026, 1, 5, 11, 5, utc),
                timeZone = utc,
                completionSnapshot = snapshot,
                random = Random(3),
            ),
        )
        assertTrue(plan.isCompletedToday)
        assertEquals(WorkoutPlanReason.NEXT_SELECTED_DAY, plan.reason)
        assertEquals("2026-01-07", plan.nextTriggerDateKey)

        // When no future scheduled day exists, reason is COMPLETED_TODAY.
        val singleDayPlan = WorkoutReminderPlanner.plan(
            WorkoutReminderPlanInput(
                activeOwnerUserId = ownerA,
                settings = settings.copy(
                    scheduleHistory = listOf(
                        WorkoutWeekdayScheduleEntry("2026-01-05", setOf(1)),
                        WorkoutWeekdayScheduleEntry("2026-01-06", emptySet()),
                    ),
                ),
                nowEpochMs = epochMs(2026, 1, 5, 11, 5, utc),
                timeZone = utc,
                completionSnapshot = snapshot,
                random = Random(3),
            ),
        )
        assertFalse(singleDayPlan.shouldScheduleAlarm)
        assertEquals(WorkoutPlanReason.COMPLETED_TODAY, singleDayPlan.reason)
    }

    @Test
    fun staleMismatchedOrFalseCompletionSnapshotNeverSuppresses() {
        val settings = WorkoutReminderSettings(
            masterEnabled = true,
            weekdays = setOf(WorkoutIdentifiers.ISO_MONDAY),
        )
        val staleSnapshot = WorkoutDailyCompletionSnapshot(
            ownerUserId = ownerA,
            dateKey = "2026-01-04",
            completed = true,
            capturedAtEpochMs = epochMs(2026, 1, 4, 18, 0, utc),
        )
        val wrongOwnerSnapshot = WorkoutDailyCompletionSnapshot(
            ownerUserId = ownerB,
            dateKey = "2026-01-05",
            completed = true,
            capturedAtEpochMs = epochMs(2026, 1, 5, 8, 0, utc),
        )
        val incompleteSnapshot = WorkoutDailyCompletionSnapshot(
            ownerUserId = ownerA,
            dateKey = "2026-01-05",
            completed = false,
            capturedAtEpochMs = epochMs(2026, 1, 5, 8, 0, utc),
        )
        for (snapshot in listOf(staleSnapshot, wrongOwnerSnapshot, incompleteSnapshot, null)) {
            val plan = WorkoutReminderPlanner.plan(
                WorkoutReminderPlanInput(
                    activeOwnerUserId = ownerA,
                    settings = settings,
                    nowEpochMs = epochMs(2026, 1, 5, 8, 0, utc),
                    timeZone = utc,
                    completionSnapshot = snapshot,
                    random = Random(9),
                ),
            )
            assertFalse(plan.isCompletedToday)
            assertEquals(WorkoutPlanReason.SLOT_TODAY, plan.reason)
            assertEquals("2026-01-05", plan.nextTriggerDateKey)
        }
    }

    @Test
    fun ownerIsolationPreservesDormantPreferencesAndIsolatesSignOut() {
        val storage = InMemoryWorkoutStorage()
        val store = WorkoutReminderStore(storage)

        val settingsA = WorkoutReminderSettings(
            masterEnabled = true,
            startMinuteOfDay = 8 * 60,
            endMinuteOfDay = 18 * 60,
            remindersPerDay = 2,
            minSpacingMinutes = 120,
            weekdays = setOf(1, 3, 5),
            scheduleRevision = 2L,
        )
        val settingsB = WorkoutReminderSettings(
            masterEnabled = false,
            startMinuteOfDay = 10 * 60,
            endMinuteOfDay = 21 * 60,
            remindersPerDay = 4,
            minSpacingMinutes = 90,
            weekdays = setOf(2, 4, 6),
            scheduleRevision = 5L,
        )

        assertTrue(store.activateOwner(ownerA).succeeded)
        assertTrue(store.saveOwnerSettings(ownerA, settingsA).succeeded)
        assertTrue(
            store.updateCompletionSnapshot(
                ownerA,
                WorkoutDailyCompletionSnapshot(ownerA, "2026-01-05", true, 1000L),
            ).succeeded,
        )
        // Cross-owner completion snapshot write rejected.
        assertEquals(
            WorkoutStoreStatus.OWNER_MISMATCH,
            store.updateCompletionSnapshot(
                ownerA,
                WorkoutDailyCompletionSnapshot(ownerB, "2026-01-05", true, 1000L),
            ).status,
        )

        // Switch to owner B: owner A's snapshot/settings never leak into B's active state.
        val activeB = store.activateOwner(ownerB)
        assertTrue(activeB.succeeded)
        assertEquals(ownerB, activeB.value.activeOwnerUserId)
        assertNull(activeB.value.runtimeState.completionSnapshot)
        assertFalse(activeB.value.settings!!.masterEnabled)
        assertTrue(store.saveOwnerSettings(ownerB, settingsB).succeeded)

        // Sign out clears active owner marker while keeping both dormant profiles intact.
        assertTrue(store.signOut().succeeded)
        val signedOut = store.readActiveState()
        assertTrue(signedOut.isSchemaSupported)
        assertNull(signedOut.activeOwnerUserId)
        assertNull(signedOut.settings)
        assertNull(signedOut.runtimeState.completionSnapshot)

        // Re-activate owner A: all settings and completion snapshot are intact.
        val restoredA = store.activateOwner(ownerA)
        assertTrue(restoredA.succeeded)
        assertEquals(settingsA, restoredA.value.settings)
        assertEquals(true, restoredA.value.runtimeState.completionSnapshot?.completed)
        assertEquals(settingsB, store.readOwnerSettings(ownerB).value)
    }

    @Test
    fun invalidPersistedDataAndWriteFailuresAreHandledSafely() {
        val storage = InMemoryWorkoutStorage()
        storage.values["schema_version"] = 99
        val unsupportedStore = WorkoutReminderStore(storage)
        val unsupportedState = unsupportedStore.readActiveState()
        assertFalse(unsupportedState.isSchemaSupported)
        assertEquals(
            WorkoutStoreStatus.UNSUPPORTED_SCHEMA,
            unsupportedStore.activateOwner(ownerA).status,
        )

        // Corrupt owner fields fall back safely without throwing or fabricating completion.
        val corruptStorage = InMemoryWorkoutStorage()
        corruptStorage.values["schema_version"] = WorkoutReminderStore.SCHEMA_VERSION
        corruptStorage.values["active_owner_user_id"] = ownerA
        corruptStorage.values["owner_${ownerA}_start_minute_of_day"] = 1300
        corruptStorage.values["owner_${ownerA}_end_minute_of_day"] = 400
        corruptStorage.values["owner_${ownerA}_weekdays"] = "1,9,oops"
        corruptStorage.values["owner_${ownerA}_schedule_history"] = "bad-history"
        corruptStorage.values["owner_${ownerA}_completion_owner_user_id"] = ownerA
        corruptStorage.values["owner_${ownerA}_completion_date_key"] = "2026-02-30"
        corruptStorage.values["owner_${ownerA}_completion_completed"] = true
        corruptStorage.values["owner_${ownerA}_completion_captured_at_epoch_ms"] = 1234L
        corruptStorage.values["owner_${ownerA}_slots_date_key"] = "2026-01-05"
        corruptStorage.values["owner_${ownerA}_slots_revision"] = 1L
        corruptStorage.values["owner_${ownerA}_slots_time_zone_id"] = "Not/A_Zone"
        corruptStorage.values["owner_${ownerA}_slots_config_signature"] = "sig"
        corruptStorage.values["owner_${ownerA}_slots_epoch_ms_csv"] = "200,100"

        val corruptStore = WorkoutReminderStore(corruptStorage)
        val recovered = corruptStore.readActiveState()
        assertTrue(recovered.isSchemaSupported)
        assertEquals(9 * 60, recovered.settings!!.startMinuteOfDay)
        assertEquals(20 * 60, recovered.settings!!.endMinuteOfDay)
        assertEquals(emptySet<Int>(), recovered.settings!!.weekdays)
        assertEquals(emptyList<WorkoutWeekdayScheduleEntry>(), recovered.settings!!.scheduleHistory)
        assertNull(recovered.runtimeState.completionSnapshot)
        assertNull(recovered.runtimeState.dailySlots)

        // Write failure returns WRITE_FAILED instead of throwing.
        val failingStorage = InMemoryWorkoutStorage(failWrites = true)
        val failingStore = WorkoutReminderStore(failingStorage)
        assertEquals(
            WorkoutStoreStatus.WRITE_FAILED,
            failingStore.activateOwner(ownerA).status,
        )
        assertEquals(
            WorkoutStoreStatus.WRITE_FAILED,
            failingStore.saveOwnerSettings(ownerA, WorkoutReminderSettings()).status,
        )
    }

    @Test
    fun storeNormalizesLegacyOversizedAndMissingCountsWithoutTouchingOtherOwnersOrState() {
        val storage = InMemoryWorkoutStorage()
        storage.values["schema_version"] = WorkoutReminderStore.SCHEMA_VERSION
        storage.values["active_owner_user_id"] = ownerA

        // Owner A: legacy 09:00-20:00 with count=12 must load as 8 while keeping all metadata intact.
        storage.values["owner_${ownerA}_master_enabled"] = true
        storage.values["owner_${ownerA}_start_minute_of_day"] = 9 * 60
        storage.values["owner_${ownerA}_end_minute_of_day"] = 20 * 60
        storage.values["owner_${ownerA}_reminders_per_day"] = 12
        storage.values["owner_${ownerA}_min_spacing_minutes"] = 90
        storage.values["owner_${ownerA}_weekdays"] = "1,3,5"
        storage.values["owner_${ownerA}_schedule_history"] = "2026-01-05:1,3,5"
        storage.values["owner_${ownerA}_schedule_revision"] = 7L
        storage.values["owner_${ownerA}_last_fired_date_key"] = "2026-01-05"
        storage.values["owner_${ownerA}_last_fired_slot_epoch_ms"] = 1_767_600_000_000L
        storage.values["owner_${ownerA}_completion_owner_user_id"] = ownerA
        storage.values["owner_${ownerA}_completion_date_key"] = "2026-01-05"
        storage.values["owner_${ownerA}_completion_completed"] = true
        storage.values["owner_${ownerA}_completion_captured_at_epoch_ms"] = 1_767_600_100_000L

        // Owner B: legacy narrow 09:00-10:00 with count=3 must load as 1.
        storage.values["owner_${ownerB}_master_enabled"] = false
        storage.values["owner_${ownerB}_start_minute_of_day"] = 9 * 60
        storage.values["owner_${ownerB}_end_minute_of_day"] = 10 * 60
        storage.values["owner_${ownerB}_reminders_per_day"] = 3
        storage.values["owner_${ownerB}_min_spacing_minutes"] = 90
        storage.values["owner_${ownerB}_weekdays"] = "2,4"
        storage.values["owner_${ownerB}_schedule_revision"] = 4L

        val store = WorkoutReminderStore(storage)
        val activeA = store.readActiveState()
        assertTrue(activeA.isSchemaSupported)
        assertEquals(ownerA, activeA.activeOwnerUserId)
        val loadedA = activeA.settings!!
        assertEquals(8, loadedA.remindersPerDay)
        assertTrue(loadedA.validate().isValid)
        assertTrue(loadedA.masterEnabled)
        assertEquals(setOf(1, 3, 5), loadedA.weekdays)
        assertEquals(7L, loadedA.scheduleRevision)
        assertEquals(1_767_600_000_000L, activeA.runtimeState.lastFiredSlotEpochMs)
        assertEquals(true, activeA.runtimeState.completionSnapshot?.completed)

        val loadedB = store.readOwnerSettings(ownerB).value!!
        assertEquals(1, loadedB.remindersPerDay)
        assertTrue(loadedB.validate().isValid)
        assertFalse(loadedB.masterEnabled)
        assertEquals(setOf(2, 4), loadedB.weekdays)
        assertEquals(4L, loadedB.scheduleRevision)

        // Missing or out-of-range reminders_per_day falls back to a safe default capped by capacity.
        storage.values.remove("owner_${ownerB}_reminders_per_day")
        val missingCountB = store.readOwnerSettings(ownerB).value!!
        assertEquals(1, missingCountB.remindersPerDay)
        assertTrue(missingCountB.validate().isValid)

        storage.values["owner_${ownerB}_reminders_per_day"] = 0
        val zeroCountB = store.readOwnerSettings(ownerB).value!!
        assertEquals(1, zeroCountB.remindersPerDay)
        assertTrue(zeroCountB.validate().isValid)

        storage.values["owner_${ownerA}_reminders_per_day"] = 99
        val outOfRangeA = store.readOwnerSettings(ownerA).value!!
        assertEquals(3, outOfRangeA.remindersPerDay)
        assertTrue(outOfRangeA.validate().isValid)

        // Repeated reads must return identical state without mutating persisted keys or runtime state.
        val snapshotBeforeRepeatedReads = LinkedHashMap(storage.values)
        val repeat1 = store.readActiveState()
        val repeat2 = store.readActiveState()
        val repeatB1 = store.readOwnerSettings(ownerB)
        val repeatB2 = store.readOwnerSettings(ownerB)
        assertEquals(repeat1, repeat2)
        assertEquals(repeatB1, repeatB2)
        assertEquals(snapshotBeforeRepeatedReads, storage.values)
    }

    @Test
    fun skipsPastSlotsWithoutBurstAndRejectsStaleRevisionTriggers() {
        val settings = WorkoutReminderSettings(
            masterEnabled = true,
            startMinuteOfDay = 9 * 60,
            endMinuteOfDay = 12 * 60,
            remindersPerDay = 3,
            minSpacingMinutes = 90,
            weekdays = setOf(WorkoutIdentifiers.ISO_MONDAY),
            scheduleRevision = 4L,
        )
        val slot1 = epochMs(2026, 1, 5, 9, 0, utc)
        val slot2 = epochMs(2026, 1, 5, 10, 30, utc)
        val slot3 = epochMs(2026, 1, 5, 12, 0, utc)

        // At 11:00, both 09:00 and 10:30 are skipped; only 12:00 is planned.
        val plan = WorkoutReminderPlanner.plan(
            WorkoutReminderPlanInput(
                activeOwnerUserId = ownerA,
                settings = settings,
                nowEpochMs = epochMs(2026, 1, 5, 11, 0, utc),
                timeZone = utc,
                random = Random(1),
            ),
        )
        assertEquals(listOf(slot1, slot2, slot3), plan.todaySlotsEpochMs)
        assertEquals(slot3, plan.nextTriggerEpochMs)

        // Stale revision trigger is rejected.
        val staleResult = WorkoutReminderPlanner.evaluateTrigger(
            WorkoutTriggerEvaluationInput(
                activeOwnerUserId = ownerA,
                expectedOwnerUserId = ownerA,
                expectedRevision = 3L,
                scheduledSlotEpochMs = slot3,
                scheduledDateKey = "2026-01-05",
                nowEpochMs = slot3,
                settings = settings,
                timeZone = utc,
                random = Random(1),
            ),
        )
        assertFalse(staleResult.shouldDeliver)
        assertEquals(WorkoutTriggerOutcome.SUPPRESS_STALE_REVISION, staleResult.outcome)

        // Valid trigger delivers and advances next plan past the delivered slot.
        val delivered = WorkoutReminderPlanner.evaluateTrigger(
            WorkoutTriggerEvaluationInput(
                activeOwnerUserId = ownerA,
                expectedOwnerUserId = ownerA,
                expectedRevision = 4L,
                scheduledSlotEpochMs = slot3,
                scheduledDateKey = "2026-01-05",
                nowEpochMs = slot3,
                settings = settings,
                timeZone = utc,
                random = Random(1),
            ),
        )
        assertTrue(delivered.shouldDeliver)
        assertEquals(WorkoutTriggerOutcome.DELIVER, delivered.outcome)
        assertNotEquals(slot3, delivered.nextPlan.nextTriggerEpochMs)
        assertEquals("2026-01-12", delivered.nextPlan.nextTriggerDateKey)

        // Re-delivering the same slot is suppressed as duplicate.
        val duplicate = WorkoutReminderPlanner.evaluateTrigger(
            WorkoutTriggerEvaluationInput(
                activeOwnerUserId = ownerA,
                expectedOwnerUserId = ownerA,
                expectedRevision = 4L,
                scheduledSlotEpochMs = slot3,
                scheduledDateKey = "2026-01-05",
                nowEpochMs = slot3,
                settings = settings,
                timeZone = utc,
                lastFiredSlotEpochMs = slot3,
                lastFiredDateKey = "2026-01-05",
                random = Random(1),
            ),
        )
        assertFalse(duplicate.shouldDeliver)
        assertEquals(WorkoutTriggerOutcome.SUPPRESS_DUPLICATE_SLOT, duplicate.outcome)

        // Very late alarm outside grace window is suppressed as expired.
        val expired = WorkoutReminderPlanner.evaluateTrigger(
            WorkoutTriggerEvaluationInput(
                activeOwnerUserId = ownerA,
                expectedOwnerUserId = ownerA,
                expectedRevision = 4L,
                scheduledSlotEpochMs = slot1,
                scheduledDateKey = "2026-01-05",
                nowEpochMs = slot1 + 60 * 60_000L,
                settings = settings,
                timeZone = utc,
                random = Random(1),
            ),
        )
        assertFalse(expired.shouldDeliver)
        assertEquals(WorkoutTriggerOutcome.SUPPRESS_EXPIRED_SLOT, expired.outcome)
    }

    @Test
    fun clearFutureLastFiredClearsOnlyMarkersStrictlyAfterThreshold() {
        val storage = InMemoryWorkoutStorage()
        val store = WorkoutReminderStore(storage)
        store.activateOwner(ownerA)

        val ownerAFiredMs = epochMs(2026, 1, 10, 15, 0, utc)
        val ownerBFiredMs = epochMs(2026, 1, 12, 15, 0, utc)
        assertTrue(
            store.recordSlotFired(
                ownerUserId = ownerA,
                firedDateKey = "2026-01-10",
                firedSlotEpochMs = ownerAFiredMs,
                nextPlannedTriggerEpochMs = null,
                lastScheduledRevision = 1L,
            ).succeeded,
        )
        assertTrue(
            store.recordSlotFired(
                ownerUserId = ownerB,
                firedDateKey = "2026-01-12",
                firedSlotEpochMs = ownerBFiredMs,
                nextPlannedTriggerEpochMs = null,
                lastScheduledRevision = 1L,
            ).succeeded,
        )

        // Exact threshold equality and earlier thresholds must preserve duplicate protection.
        val notCleared = store.clearFutureLastFired(ownerA, thresholdEpochMs = ownerAFiredMs)
        assertTrue(notCleared.succeeded)
        assertFalse(notCleared.value)
        assertEquals(ownerAFiredMs, store.readOwnerRuntimeState(ownerA).value!!.lastFiredSlotEpochMs)
        assertEquals("2026-01-10", store.readOwnerRuntimeState(ownerA).value!!.lastFiredDateKey)

        // Invalid owner is rejected cleanly without mutating state.
        assertEquals(
            WorkoutStoreStatus.INVALID_OWNER,
            store.clearFutureLastFired("not-a-uuid", thresholdEpochMs = 0L).status,
        )

        // Strictly smaller threshold clears only ownerA's future marker and keeps dormant ownerB intact.
        val cleared = store.clearFutureLastFired(
            ownerA,
            thresholdEpochMs = epochMs(2026, 1, 5, 8, 0, utc),
        )
        assertTrue(cleared.succeeded)
        assertTrue(cleared.value)
        assertNull(store.readOwnerRuntimeState(ownerA).value!!.lastFiredSlotEpochMs)
        assertNull(store.readOwnerRuntimeState(ownerA).value!!.lastFiredDateKey)
        assertEquals(ownerBFiredMs, store.readOwnerRuntimeState(ownerB).value!!.lastFiredSlotEpochMs)
        assertEquals("2026-01-12", store.readOwnerRuntimeState(ownerB).value!!.lastFiredDateKey)
    }
}
