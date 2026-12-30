package com.example.fittrack.hydration

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class HydrationNotificationPresentationSpecTest {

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
}
