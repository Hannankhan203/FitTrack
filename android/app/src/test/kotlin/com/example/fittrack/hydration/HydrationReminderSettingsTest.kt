package com.example.fittrack.hydration

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class HydrationReminderSettingsTest {

    @Test
    fun defaults_startDisabledWithGoalAutoPauseEnabledAndNoFixedTarget() {
        val defaults = HydrationReminderSettings.defaults()

        assertFalse(defaults.enabled)
        assertTrue(defaults.pauseWhenDailyGoalReached)
        assertEquals(8 * 60, defaults.startMinuteOfDay)
        assertEquals(21 * 60, defaults.endMinuteOfDay)
        assertEquals(60, defaults.intervalMinutes)
        assertEquals(1L, defaults.scheduleRevision)
        assertFalse(defaults.crossesMidnight)
        assertEquals(13 * 60, defaults.windowDurationMinutes)
        assertEquals(HydrationReminderIntervalPreset.EVERY_60_MINUTES, defaults.intervalPreset)
    }

    @Test
    fun validate_acceptsNormalWindowAndSupportedPresets() {
        for (preset in HydrationReminderIntervalPreset.entries) {
            val result = HydrationReminderSettings.validate(
                enabled = true,
                startMinuteOfDay = 8 * 60 + 15,
                endMinuteOfDay = 20 * 60 + 45,
                intervalMinutes = preset.minutes,
                pauseWhenDailyGoalReached = false,
                scheduleRevision = 3L,
            )

            assertTrue(result is HydrationSettingsValidationResult.Valid)
            val settings = (result as HydrationSettingsValidationResult.Valid).settings
            assertTrue(settings.enabled)
            assertFalse(settings.pauseWhenDailyGoalReached)
            assertEquals(preset.minutes, settings.intervalMinutes)
            assertEquals(preset, settings.intervalPreset)
            assertEquals(3L, settings.scheduleRevision)
            assertFalse(settings.crossesMidnight)
            assertEquals((20 * 60 + 45) - (8 * 60 + 15), settings.windowDurationMinutes)
        }
    }

    @Test
    fun validate_acceptsMidnightCrossingWindowAndExtremeBounds() {
        val result = HydrationReminderSettings.validate(
            enabled = true,
            startMinuteOfDay = 22 * 60, // 22:00
            endMinuteOfDay = 6 * 60, // 06:00
            intervalMinutes = 30,
        )

        assertTrue(result is HydrationSettingsValidationResult.Valid)
        val settings = (result as HydrationSettingsValidationResult.Valid).settings
        assertTrue(settings.crossesMidnight)
        assertEquals(8 * 60, settings.windowDurationMinutes)

        val fullBoundary = HydrationReminderSettings.validate(
            enabled = true,
            startMinuteOfDay = 0,
            endMinuteOfDay = 1439,
            intervalMinutes = 180,
        )
        assertTrue(fullBoundary is HydrationSettingsValidationResult.Valid)
        val boundarySettings = (fullBoundary as HydrationSettingsValidationResult.Valid).settings
        assertFalse(boundarySettings.crossesMidnight)
        assertEquals(1439, boundarySettings.windowDurationMinutes)
    }

    @Test
    fun validate_rejectsOutOfRangeStartAndEndTimes() {
        val negativeStart = HydrationReminderSettings.validate(
            startMinuteOfDay = -1,
            endMinuteOfDay = 1200,
            intervalMinutes = 60,
        )
        assertEquals(
            HydrationSettingsValidationError.INVALID_START_MINUTE,
            (negativeStart as HydrationSettingsValidationResult.Invalid).error,
        )

        val overMaxStart = HydrationReminderSettings.validate(
            startMinuteOfDay = 1440,
            endMinuteOfDay = 1200,
            intervalMinutes = 60,
        )
        assertEquals(
            HydrationSettingsValidationError.INVALID_START_MINUTE,
            (overMaxStart as HydrationSettingsValidationResult.Invalid).error,
        )

        val negativeEnd = HydrationReminderSettings.validate(
            startMinuteOfDay = 480,
            endMinuteOfDay = -5,
            intervalMinutes = 60,
        )
        assertEquals(
            HydrationSettingsValidationError.INVALID_END_MINUTE,
            (negativeEnd as HydrationSettingsValidationResult.Invalid).error,
        )

        val overMaxEnd = HydrationReminderSettings.validate(
            startMinuteOfDay = 480,
            endMinuteOfDay = 1440,
            intervalMinutes = 60,
        )
        assertEquals(
            HydrationSettingsValidationError.INVALID_END_MINUTE,
            (overMaxEnd as HydrationSettingsValidationResult.Invalid).error,
        )
    }

    @Test
    fun validate_rejectsIdenticalStartAndEndTimes() {
        val result = HydrationReminderSettings.validate(
            startMinuteOfDay = 9 * 60,
            endMinuteOfDay = 9 * 60,
            intervalMinutes = 60,
        )

        assertTrue(result is HydrationSettingsValidationResult.Invalid)
        assertEquals(
            HydrationSettingsValidationError.EQUAL_START_AND_END,
            (result as HydrationSettingsValidationResult.Invalid).error,
        )
    }

    @Test
    fun validate_rejectsUnsupportedIntervalsAndInvalidRevision() {
        val invalidIntervals = listOf(-60, 0, 1, 4, 5, 6, 10, 15, 45, 90, 240)
        for (interval in invalidIntervals) {
            val result = HydrationReminderSettings.validate(
                startMinuteOfDay = 480,
                endMinuteOfDay = 1260,
                intervalMinutes = interval,
            )
            assertTrue("Expected $interval to be invalid", result is HydrationSettingsValidationResult.Invalid)
            val invalid = result as HydrationSettingsValidationResult.Invalid
            assertEquals(
                HydrationSettingsValidationError.UNSUPPORTED_INTERVAL,
                invalid.error,
            )
            assertEquals(
                "Reminder interval must be one of [30, 60, 120, 180] minutes.",
                invalid.message,
            )
        }

        val badRevision = HydrationReminderSettings.validate(
            startMinuteOfDay = 480,
            endMinuteOfDay = 1260,
            intervalMinutes = 60,
            scheduleRevision = 0L,
        )
        assertEquals(
            HydrationSettingsValidationError.INVALID_SCHEDULE_REVISION,
            (badRevision as HydrationSettingsValidationResult.Invalid).error,
        )
    }

    @Test(expected = IllegalArgumentException::class)
    fun constructor_enforcesInvariantsDirectly() {
        HydrationReminderSettings(
            enabled = true,
            startMinuteOfDay = 500,
            endMinuteOfDay = 500,
            intervalMinutes = 60,
        )
    }

    @Test
    fun nextRevision_incrementsMonotonically() {
        val initial = HydrationReminderSettings.defaults(enabled = true)
        val next = initial.nextRevision()
        val after = next.nextRevision()

        assertEquals(1L, initial.scheduleRevision)
        assertEquals(2L, next.scheduleRevision)
        assertEquals(3L, after.scheduleRevision)
    }

    @Test
    fun intervalAndSnoozePresets_exposeExactSupportedDurations() {
        assertEquals(setOf(30, 60, 120, 180), HydrationReminderIntervalPreset.PRODUCTION_MINUTES)
        assertEquals(
            listOf(30, 60, 120, 180),
            HydrationReminderIntervalPreset.PRODUCTION_ENTRIES.map { it.minutes },
        )
        assertEquals(setOf(30, 60, 120, 180), HydrationReminderIntervalPreset.SUPPORTED_MINUTES)
        assertEquals(4, HydrationReminderIntervalPreset.entries.size)
        assertEquals(
            HydrationReminderIntervalPreset.EVERY_120_MINUTES,
            HydrationReminderIntervalPreset.fromMinutes(120),
        )
        assertFalse(HydrationReminderIntervalPreset.isSupported(5))
        assertNull(HydrationReminderIntervalPreset.fromMinutes(5))
        assertNull(HydrationReminderIntervalPreset.fromMinutes(45))

        assertEquals(setOf(15, 30, 60), HydrationSnoozeDuration.SUPPORTED_MINUTES)
        assertEquals(15 * 60_000L, HydrationSnoozeDuration.MINUTES_15.durationMs)
        assertEquals(30 * 60_000L, HydrationSnoozeDuration.MINUTES_30.durationMs)
        assertEquals(60 * 60_000L, HydrationSnoozeDuration.MINUTES_60.durationMs)
        assertEquals(HydrationSnoozeDuration.MINUTES_30, HydrationSnoozeDuration.fromMinutes(30))
        assertNull(HydrationSnoozeDuration.fromMinutes(10))
    }

    @Test
    fun snapshot_treatsStaleOrMissingIntakeAsNotFreshAndNotReached() {
        val stale = HydrationDailySnapshot(
            dateKey = "2026-03-09",
            consumedMl = 3000,
            targetMl = 2500,
            capturedAtEpochMs = 1_000L,
        )
        assertFalse(stale.isFreshForDate("2026-03-10"))
        assertFalse(stale.isGoalReachedForDate("2026-03-10"))
        assertEquals(2500, stale.validGoalMl())

        val unknownIntake = HydrationDailySnapshot(
            dateKey = "2026-03-10",
            consumedMl = null,
            targetMl = 2500,
            capturedAtEpochMs = 1_000L,
        )
        assertFalse(unknownIntake.isFreshForDate("2026-03-10"))
        assertFalse(unknownIntake.isGoalReachedForDate("2026-03-10"))

        val noGoal = HydrationDailySnapshot(
            dateKey = "2026-03-10",
            consumedMl = 2500,
            targetMl = null,
            capturedAtEpochMs = 1_000L,
        )
        assertTrue(noGoal.isFreshForDate("2026-03-10"))
        assertNull(noGoal.validGoalMl())
        assertFalse(noGoal.isGoalReachedForDate("2026-03-10"))

        val zeroIntakeFresh = HydrationDailySnapshot(
            dateKey = "2026-03-10",
            consumedMl = 0,
            targetMl = 2500,
            capturedAtEpochMs = 1_000L,
        )
        assertTrue(zeroIntakeFresh.isFreshForDate("2026-03-10"))
        assertFalse(zeroIntakeFresh.isGoalReachedForDate("2026-03-10"))
    }

    @Test
    fun identifiers_validateUuidsAndLeapYearIsoDates() {
        assertEquals(
            "11111111-2222-3333-4444-555555555555",
            HydrationIdentifiers.normalizeOwnerUuid("  11111111-2222-3333-4444-555555555555  "),
        )
        assertEquals(
            "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee",
            HydrationIdentifiers.normalizeOwnerUuid("AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE"),
        )
        assertNull(HydrationIdentifiers.normalizeOwnerUuid(null))
        assertNull(HydrationIdentifiers.normalizeOwnerUuid("not-a-uuid"))

        assertNotNull(HydrationIdentifiers.normalizeIsoDate("2024-02-29"))
        assertNull(HydrationIdentifiers.normalizeIsoDate("2025-02-29"))
        assertNull(HydrationIdentifiers.normalizeIsoDate("2026-04-31"))
        assertNull(HydrationIdentifiers.normalizeIsoDate("2026-13-01"))
        assertEquals("2026-03-10", HydrationIdentifiers.normalizeIsoDate(" 2026-03-10 "))
    }
}
