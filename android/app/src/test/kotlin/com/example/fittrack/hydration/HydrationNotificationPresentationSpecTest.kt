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
    fun deliveryTimestamps_preserveInternalEpochsAndKeepBigTextClean() {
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
        assertEquals("1,250 / 2,500 ml · 1,250 ml left", spec12h.contentText)
        assertEquals(spec12h.contentText, spec12h.bigText)
        assertFalse(spec12h.bigText.contains("Scheduled"))
        assertFalse(spec12h.bigText.contains("Delivered"))
        assertFalse(spec12h.bigText.contains("\n"))

        // 24-hour locale preference still produces the same clean BigTextStyle content.
        val spec24h = HydrationNotificationPresentationSpec.fromSnapshot(
            todayDateKey = "2026-03-10",
            snapshot = HydrationDailySnapshot(dateKey = "2026-03-10", consumedMl = 1250, targetMl = 2500),
            scheduledEpochMs = scheduled,
            deliveredEpochMs = delivered,
            timeZone = nyZone,
            locale = Locale.UK,
            is24HourFormat = true,
        )
        assertEquals(scheduled, spec24h.scheduledEpochMs)
        assertEquals(delivered, spec24h.deliveredEpochMs)
        assertEquals(spec24h.contentText, spec24h.bigText)

        // Delayed catch-up preserves original scheduled slot; retrying withDeliveryTimestamp updates only deliveredEpochMs.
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
        assertEquals(overdueScheduled, delayed.scheduledEpochMs)
        assertEquals(lateDelivered, delayed.deliveredEpochMs)
        assertEquals("500 / 2,000 ml · 1,500 ml left", delayed.bigText)

        val refreshed = delayed.withDeliveryTimestamp(
            deliveredAtEpochMs = retryDelivered,
            timeZone = nyZone,
            locale = Locale.US,
            is24HourFormat = false,
        )
        assertEquals(overdueScheduled, refreshed.scheduledEpochMs)
        assertEquals(retryDelivered, refreshed.deliveredEpochMs)
        assertEquals("500 / 2,000 ml · 1,500 ml left", refreshed.bigText)
    }

    @Test
    fun deliveryTimestamps_midnightRolloverAndTimezoneChangePreserveExactEpochs() {
        val nyZone = TimeZone.getTimeZone("America/New_York")
        val utcZone = TimeZone.getTimeZone("UTC")
        val scheduled = epochMs(2026, 12, 30, 23, 55, nyZone)
        val delivered = epochMs(2026, 12, 31, 0, 8, nyZone)

        val rollover = HydrationNotificationPresentationSpec.fromSnapshot(
            todayDateKey = "2026-12-31",
            snapshot = null,
            scheduledEpochMs = scheduled,
            deliveredEpochMs = delivered,
            timeZone = nyZone,
            locale = Locale.US,
            is24HourFormat = false,
        )
        assertEquals(scheduled, rollover.scheduledEpochMs)
        assertEquals(delivered, rollover.deliveredEpochMs)
        assertEquals(rollover.contentText, rollover.bigText)
        assertFalse(rollover.bigText.contains("Scheduled"))
        assertFalse(rollover.bigText.contains("Delivered"))

        // Timezone changes preserve exact original epoch timestamps and keep bigText clean.
        val utcUpdated = rollover.withDeliveryTimestamp(
            deliveredAtEpochMs = delivered,
            timeZone = utcZone,
            locale = Locale.US,
            is24HourFormat = true,
        )
        assertEquals(scheduled, utcUpdated.scheduledEpochMs)
        assertEquals(delivered, utcUpdated.deliveredEpochMs)
        assertEquals(utcUpdated.contentText, utcUpdated.bigText)
    }

    @Test
    fun deliveryTimestamps_missingScheduledOrDeliveredHandledSafelyAndPublicVersionStaysClean() {
        val utcZone = TimeZone.getTimeZone("UTC")
        val delivered = epochMs(2026, 3, 10, 14, 17, utcZone)

        // Missing scheduled timestamp preserves deliveredEpochMs and keeps bigText clean.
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
        assertEquals(deliveredOnly.contentText, deliveredOnly.bigText)
        assertFalse(deliveredOnly.bigText.contains("Delivered"))

        // Public version must never leak intake, goals, or delivery timestamps.
        assertEquals(HydrationNotificationPresentationSpec.PUBLIC_TITLE, deliveredOnly.publicTitle)
        assertEquals(HydrationNotificationPresentationSpec.PUBLIC_BODY, deliveredOnly.publicBody)
        assertFalse(deliveredOnly.publicTitle.contains("2:17"))
        assertFalse(deliveredOnly.publicBody.contains("2:17"))
        assertFalse(deliveredOnly.publicBody.contains("1,500"))
        assertFalse(deliveredOnly.publicBody.contains("2,500"))

        // Missing delivered timestamp leaves deliveredEpochMs null (never fabricates a delivery time).
        val scheduledOnly = HydrationNotificationPresentationSpec.fromSnapshot(
            todayDateKey = "2026-03-10",
            snapshot = null,
            scheduledEpochMs = delivered - 60_000L,
            deliveredEpochMs = null,
            timeZone = utcZone,
            locale = Locale.US,
            is24HourFormat = false,
        )
        assertEquals(delivered - 60_000L, scheduledOnly.scheduledEpochMs)
        assertNull(scheduledOnly.deliveredEpochMs)
        assertEquals(scheduledOnly.contentText, scheduledOnly.bigText)
        assertFalse(scheduledOnly.bigText.contains("Scheduled"))
    }
}
