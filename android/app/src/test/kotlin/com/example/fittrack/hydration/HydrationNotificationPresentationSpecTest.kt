package com.example.fittrack.hydration

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Calendar
import java.util.GregorianCalendar
import java.util.Locale
import java.util.TimeZone

class HydrationNotificationPresentationSpecTest {

    private fun epochMs(
        year: Int,
        month: Int,
        day: Int,
        hour: Int,
        minute: Int,
        zone: TimeZone,
    ): Long = GregorianCalendar(zone, Locale.US).apply {
        clear()
        set(year, month - 1, day, hour, minute, 0)
        set(Calendar.MILLISECOND, 0)
    }.timeInMillis

    @Test
    fun freshSameDayIntakeWithGoal_formatsProgressAndRemainingCorrectly() {
        val spec = HydrationNotificationPresentationSpec.fromSnapshot(
            todayDateKey = "2026-03-10",
            snapshot = HydrationDailySnapshot(
                dateKey = "2026-03-10",
                consumedMl = 1250,
                targetMl = 2500,
                capturedAtEpochMs = 1_000L,
            ),
        )

        assertTrue(spec.hasFreshIntake)
        assertTrue(spec.hasGoal)
        assertFalse(spec.goalReached)
        assertEquals(1250, spec.consumedMl)
        assertEquals(2500, spec.targetMl)
        assertEquals(1250, spec.remainingMl)
        assertEquals(0, spec.exceededMl)
        assertEquals(50, spec.achievedPercent)
        assertEquals(50, spec.visualProgressPercent)
        assertEquals("Time to hydrate", spec.title)
        assertEquals("1,250 / 2,500 ml · 1,250 ml left", spec.contentText)
        assertEquals("50%", spec.compactSpec.percentText)
        assertTrue(spec.compactSpec.showProgressBar)
        assertEquals(50, spec.compactSpec.progressPercent)
        assertEquals("1,250 ml", spec.expandedSpec.headlineText)
        assertEquals("Goal 2,500 ml", spec.expandedSpec.goalTargetText)
        assertEquals("Remaining", spec.expandedSpec.secondaryMetricLabel)
        assertEquals("1,250 ml", spec.expandedSpec.secondaryMetricValue)
        assertEquals(
            listOf(
                HydrationSnoozeDuration.MINUTES_15,
                HydrationSnoozeDuration.MINUTES_30,
                HydrationSnoozeDuration.MINUTES_60,
            ),
            spec.snoozeOptions,
        )
    }

    @Test
    fun goalReachedAndExceeded_clampsProgressBarAt100WhilePreservingActualPercentChip() {
        val exact = HydrationNotificationPresentationSpec.fromSnapshot(
            todayDateKey = "2026-03-10",
            snapshot = HydrationDailySnapshot(
                dateKey = "2026-03-10",
                consumedMl = 2500,
                targetMl = 2500,
            ),
        )
        assertTrue(exact.goalReached)
        assertEquals(100, exact.achievedPercent)
        assertEquals(100, exact.visualProgressPercent)
        assertEquals("2,500 / 2,500 ml · Goal reached", exact.contentText)
        assertEquals("Done", exact.expandedSpec.secondaryMetricValue)

        val exceeded = HydrationNotificationPresentationSpec.fromSnapshot(
            todayDateKey = "2026-03-10",
            snapshot = HydrationDailySnapshot(
                dateKey = "2026-03-10",
                consumedMl = 2850,
                targetMl = 2500,
            ),
        )
        assertTrue(exceeded.goalReached)
        assertEquals(0, exceeded.remainingMl)
        assertEquals(350, exceeded.exceededMl)
        assertEquals(114, exceeded.achievedPercent)
        assertEquals(100, exceeded.visualProgressPercent)
        assertEquals("2,850 / 2,500 ml · 350 ml over goal", exceeded.contentText)
        assertEquals("114%", exceeded.compactSpec.percentText)
        assertEquals(100, exceeded.compactSpec.progressPercent)
        assertEquals("Over goal", exceeded.expandedSpec.secondaryMetricLabel)
        assertEquals("+350 ml", exceeded.expandedSpec.secondaryMetricValue)
    }

    @Test
    fun freshSameDayIntakeWithoutGoal_displaysLoggedMlWithoutProgressBar() {
        val spec = HydrationNotificationPresentationSpec.fromSnapshot(
            todayDateKey = "2026-03-10",
            snapshot = HydrationDailySnapshot(
                dateKey = "2026-03-10",
                consumedMl = 1250,
                targetMl = null,
            ),
        )

        assertTrue(spec.hasFreshIntake)
        assertFalse(spec.hasGoal)
        assertEquals(1250, spec.consumedMl)
        assertNull(spec.targetMl)
        assertNull(spec.achievedPercent)
        assertEquals("1,250 ml logged today · Tap to log water", spec.contentText)
        assertFalse(spec.compactSpec.showProgressBar)
        assertFalse(spec.compactSpec.showPercent)
        assertFalse(spec.expandedSpec.showGoalTarget)
        assertEquals("Not set", spec.expandedSpec.secondaryMetricValue)
    }

    @Test
    fun staleSnapshotOrMissingIntake_neverDisplaysYesterdaysIntakeOrFabricatesZeroMl() {
        val staleFromYesterday = HydrationNotificationPresentationSpec.fromSnapshot(
            todayDateKey = "2026-03-10",
            snapshot = HydrationDailySnapshot(
                dateKey = "2026-03-09",
                consumedMl = 1800,
                targetMl = 2500,
            ),
        )

        assertFalse(staleFromYesterday.hasFreshIntake)
        assertTrue(staleFromYesterday.hasGoal)
        assertNull(staleFromYesterday.consumedMl)
        assertEquals(2500, staleFromYesterday.targetMl)
        assertFalse(staleFromYesterday.contentText.contains("1,800"))
        assertFalse(
            Regex("""(?<![\d,])0\s*(?:ml|/)""").containsMatchIn(staleFromYesterday.contentText),
        )
        assertEquals("Daily goal: 2,500 ml · Tap to log water", staleFromYesterday.contentText)
        assertFalse(staleFromYesterday.compactSpec.showProgressBar)
        assertEquals("—", staleFromYesterday.expandedSpec.loggedValue)

        val completelyMissing = HydrationNotificationPresentationSpec.fromSnapshot(
            todayDateKey = "2026-03-10",
            snapshot = null,
        )
        assertFalse(completelyMissing.hasFreshIntake)
        assertFalse(completelyMissing.hasGoal)
        assertNull(completelyMissing.consumedMl)
        assertNull(completelyMissing.targetMl)
        assertEquals("Tap to log water intake", completelyMissing.contentText)
        assertEquals("—", completelyMissing.expandedSpec.loggedValue)

        // Legitimate 0 ml recorded today IS shown as 0 ml.
        val legitimateZero = HydrationNotificationPresentationSpec.fromSnapshot(
            todayDateKey = "2026-03-10",
            snapshot = HydrationDailySnapshot(
                dateKey = "2026-03-10",
                consumedMl = 0,
                targetMl = 2500,
            ),
        )
        assertTrue(legitimateZero.hasFreshIntake)
        assertEquals(0, legitimateZero.consumedMl)
        assertEquals("0 / 2,500 ml · 2,500 ml left", legitimateZero.contentText)
    }

    @Test
    fun publicLockscreenText_hidesAllPersonalIntakeAndGoalTotals() {
        val spec = HydrationNotificationPresentationSpec.fromSnapshot(
            todayDateKey = "2026-03-10",
            snapshot = HydrationDailySnapshot(
                dateKey = "2026-03-10",
                consumedMl = 1950,
                targetMl = 2500,
            ),
        )

        assertFalse(spec.publicTitle.contains("1,950"))
        assertFalse(spec.publicTitle.contains("2,500"))
        assertFalse(spec.publicBody.contains("1,950"))
        assertFalse(spec.publicBody.contains("2,500"))
        assertFalse(spec.publicBody.contains("ml"))
    }

    @Test
    fun deliveryTimestamps_format12HourAnd24HourAndPreserveOriginalScheduledSlotOnDelay() {
        val nyZone = TimeZone.getTimeZone("America/New_York")
        val scheduled = epochMs(2026, 3, 10, 14, 16, nyZone)
        val delivered = epochMs(2026, 3, 10, 14, 17, nyZone)

        val spec12h = HydrationNotificationPresentationSpec.fromSnapshot(
            todayDateKey = "2026-03-10",
            snapshot = HydrationDailySnapshot(dateKey = "2026-03-10", consumedMl = 1250, targetMl = 2500),
            scheduledEpochMs = scheduled,
            deliveredEpochMs = delivered,
            timeZone = nyZone,
            locale = Locale.US,
            is24HourFormat = false,
        )
        assertEquals(scheduled, spec12h.scheduledEpochMs)
        assertEquals(delivered, spec12h.deliveredEpochMs)
        assertEquals("Scheduled 2:16 PM · Delivered 2:17 PM", spec12h.timingLine)
        assertEquals("Scheduled 2:16 PM · Delivered 2:17 PM", spec12h.compactSpec.timingText)
        assertEquals("Scheduled 2:16 PM · Delivered 2:17 PM", spec12h.expandedSpec.timingText)
        assertEquals("1,250 / 2,500 ml · 1,250 ml left", spec12h.contentText)
        assertEquals(
            "1,250 / 2,500 ml · 1,250 ml left\nScheduled 2:16 PM · Delivered 2:17 PM",
            spec12h.bigText,
        )

        // 24-hour mode
        val spec24h = HydrationNotificationPresentationSpec.fromSnapshot(
            todayDateKey = "2026-03-10",
            snapshot = HydrationDailySnapshot(dateKey = "2026-03-10", consumedMl = 1250, targetMl = 2500),
            scheduledEpochMs = scheduled,
            deliveredEpochMs = delivered,
            timeZone = nyZone,
            locale = Locale.UK,
            is24HourFormat = true,
        )
        assertEquals("Scheduled 14:16 · Delivered 14:17", spec24h.timingLine)

        // Delayed catch-up preserves original scheduled slot; retrying withDeliveryTimestamp does not duplicate lines.
        val overdueScheduled = epochMs(2026, 3, 10, 14, 6, nyZone)
        val lateDelivered = epochMs(2026, 3, 10, 14, 12, nyZone)
        val retryDelivered = epochMs(2026, 3, 10, 14, 13, nyZone)
        val delayed = HydrationNotificationPresentationSpec.fromSnapshot(
            todayDateKey = "2026-03-10",
            snapshot = HydrationDailySnapshot(dateKey = "2026-03-10", consumedMl = 500, targetMl = 2000),
            scheduledEpochMs = overdueScheduled,
            deliveredEpochMs = lateDelivered,
            timeZone = nyZone,
            locale = Locale.US,
            is24HourFormat = false,
        )
        assertEquals("Scheduled 2:06 PM · Delivered 2:12 PM", delayed.timingLine)
        val refreshed = delayed.withDeliveryTimestamp(
            deliveredAtEpochMs = retryDelivered,
            timeZone = nyZone,
            locale = Locale.US,
            is24HourFormat = false,
        )
        assertEquals(overdueScheduled, refreshed.scheduledEpochMs)
        assertEquals(retryDelivered, refreshed.deliveredEpochMs)
        assertEquals("Scheduled 2:06 PM · Delivered 2:13 PM", refreshed.timingLine)
        assertEquals(
            "500 / 2,000 ml · 1,500 ml left\nScheduled 2:06 PM · Delivered 2:13 PM",
            refreshed.bigText,
        )
    }

    @Test
    fun deliveryTimestamps_midnightRolloverIncludesCompactDateAndTimezonePreservesEpoch() {
        val nyZone = TimeZone.getTimeZone("America/New_York")
        val utcZone = TimeZone.getTimeZone("UTC")
        val scheduled = epochMs(2026, 12, 30, 23, 55, nyZone)
        val delivered = epochMs(2026, 12, 31, 0, 8, nyZone)

        val rollover12h = HydrationNotificationPresentationSpec.fromSnapshot(
            todayDateKey = "2026-12-31",
            snapshot = null,
            scheduledEpochMs = scheduled,
            deliveredEpochMs = delivered,
            timeZone = nyZone,
            locale = Locale.US,
            is24HourFormat = false,
        )
        assertEquals("Scheduled Dec 30, 11:55 PM · Delivered Dec 31, 12:08 AM", rollover12h.timingLine)

        val rollover24h = rollover12h.withDeliveryTimestamp(
            deliveredAtEpochMs = delivered,
            timeZone = nyZone,
            locale = Locale.US,
            is24HourFormat = true,
        )
        assertEquals("Scheduled Dec 30, 23:55 · Delivered Dec 31, 00:08", rollover24h.timingLine)

        // Formatting in UTC (after timezone change) preserves exact original epoch timestamps.
        val utcFormatted = rollover12h.withDeliveryTimestamp(
            deliveredAtEpochMs = delivered,
            timeZone = utcZone,
            locale = Locale.US,
            is24HourFormat = true,
        )
        assertEquals(scheduled, utcFormatted.scheduledEpochMs)
        assertEquals(delivered, utcFormatted.deliveredEpochMs)
        assertEquals("Scheduled 04:55 · Delivered 05:08", utcFormatted.timingLine)
    }

    @Test
    fun deliveryTimestamps_missingScheduledOrDeliveredHandledSafelyAndPublicVersionStaysClean() {
        val utcZone = TimeZone.getTimeZone("UTC")
        val delivered = epochMs(2026, 3, 10, 14, 17, utcZone)

        // Missing scheduled timestamp displays only Delivered.
        val deliveredOnly = HydrationNotificationPresentationSpec.fromSnapshot(
            todayDateKey = "2026-03-10",
            snapshot = HydrationDailySnapshot(dateKey = "2026-03-10", consumedMl = 1500, targetMl = 2500),
            scheduledEpochMs = null,
            deliveredEpochMs = delivered,
            timeZone = utcZone,
            locale = Locale.US,
            is24HourFormat = false,
        )
        assertNull(deliveredOnly.scheduledEpochMs)
        assertEquals(delivered, deliveredOnly.deliveredEpochMs)
        assertEquals("Delivered 2:17 PM", deliveredOnly.timingLine)
        assertEquals("Delivered 2:17 PM", deliveredOnly.compactSpec.timingText)
        assertEquals("Delivered 2:17 PM", deliveredOnly.expandedSpec.timingText)

        // Public version must never leak intake, goals, or delivery timestamps.
        assertEquals(HydrationNotificationPresentationSpec.PUBLIC_TITLE, deliveredOnly.publicTitle)
        assertEquals(HydrationNotificationPresentationSpec.PUBLIC_BODY, deliveredOnly.publicBody)
        assertFalse(deliveredOnly.publicTitle.contains("2:17"))
        assertFalse(deliveredOnly.publicBody.contains("2:17"))
        assertFalse(deliveredOnly.publicBody.contains("1,500"))
        assertFalse(deliveredOnly.publicBody.contains("2,500"))

        // Missing delivered timestamp leaves timingLine null (never fabricates a delivery time).
        val scheduledOnly = HydrationNotificationPresentationSpec.fromSnapshot(
            todayDateKey = "2026-03-10",
            snapshot = null,
            scheduledEpochMs = delivered - 60_000L,
            deliveredEpochMs = null,
            timeZone = utcZone,
            locale = Locale.US,
            is24HourFormat = false,
        )
        assertNull(scheduledOnly.deliveredEpochMs)
        assertNull(scheduledOnly.timingLine)
        assertNull(scheduledOnly.compactSpec.timingText)
        assertNull(scheduledOnly.expandedSpec.timingText)
        assertEquals(scheduledOnly.contentText, scheduledOnly.bigText)
    }
}
