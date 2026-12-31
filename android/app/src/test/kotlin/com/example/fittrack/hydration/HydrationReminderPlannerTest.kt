package com.example.fittrack.hydration

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Calendar
import java.util.GregorianCalendar
import java.util.Locale
import java.util.TimeZone

class HydrationReminderPlannerTest {

    private val ownerId = "11111111-2222-3333-4444-555555555555"
    private val otherOwnerId = "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"
    private val utcZone = TimeZone.getTimeZone("UTC")
    private val newYorkZone = TimeZone.getTimeZone("America/New_York")
    private val tokyoZone = TimeZone.getTimeZone("Asia/Tokyo")

    private fun epochMs(
        year: Int,
        month: Int,
        day: Int,
        hour: Int,
        minute: Int,
        second: Int = 0,
        millisecond: Int = 0,
        zone: TimeZone = utcZone,
    ): Long {
        val cal = GregorianCalendar(zone, Locale.ROOT).apply {
            clear()
            set(year, month - 1, day, hour, minute, second)
            set(Calendar.MILLISECOND, millisecond)
        }
        return cal.timeInMillis
    }

    private fun normalSettings(
        enabled: Boolean = true,
        startHour: Int = 8,
        startMinute: Int = 0,
        endHour: Int = 21,
        endMinute: Int = 0,
        intervalMinutes: Int = 60,
        pauseWhenGoalReached: Boolean = true,
        revision: Long = 1L,
    ) = HydrationReminderSettings(
        enabled = enabled,
        startMinuteOfDay = startHour * 60 + startMinute,
        endMinuteOfDay = endHour * 60 + endMinute,
        intervalMinutes = intervalMinutes,
        pauseWhenDailyGoalReached = pauseWhenGoalReached,
        scheduleRevision = revision,
    )

    @Test
    fun plan_suppressesWhenOwnerMissingOrRemindersDisabled() {
        val now = epochMs(2026, 3, 10, 10, 0, zone = newYorkZone)

        val noOwnerDecision = HydrationReminderPlanner.plan(
            HydrationReminderPlanInput(
                activeOwnerUserId = null,
                settings = normalSettings(enabled = true),
                nowEpochMs = now,
                timeZone = newYorkZone,
                snoozeUntilEpochMs = now + 15 * 60_000L,
            ),
        )
        assertEquals(HydrationPlanStatus.SUPPRESSED, noOwnerDecision.status)
        assertEquals(HydrationPlanReason.NO_ACTIVE_OWNER, noOwnerDecision.reason)
        assertFalse(noOwnerDecision.shouldScheduleAlarm)
        assertNull(noOwnerDecision.nextTriggerEpochMs)
        assertTrue(noOwnerDecision.shouldClearSnooze)

        val disabledDecision = HydrationReminderPlanner.plan(
            HydrationReminderPlanInput(
                activeOwnerUserId = ownerId,
                settings = normalSettings(enabled = false),
                nowEpochMs = now,
                timeZone = newYorkZone,
                snoozeUntilEpochMs = now + 15 * 60_000L,
            ),
        )
        assertEquals(HydrationPlanStatus.SUPPRESSED, disabledDecision.status)
        assertEquals(HydrationPlanReason.REMINDERS_DISABLED, disabledDecision.reason)
        assertFalse(disabledDecision.shouldScheduleAlarm)
        assertNull(disabledDecision.nextTriggerEpochMs)
        assertTrue(disabledDecision.shouldClearSnooze)
    }

    @Test
    fun plan_normalWindowRespectsStartAndEndBoundaries() {
        val settings = normalSettings()

        // Just before 08:00 start -> outside window, plans today's 08:00.
        val beforeStart = HydrationReminderPlanner.plan(
            HydrationReminderPlanInput(
                activeOwnerUserId = ownerId,
                settings = settings,
                nowEpochMs = epochMs(2026, 3, 10, 7, 59, 59, zone = newYorkZone),
                timeZone = newYorkZone,
            ),
        )
        assertFalse(beforeStart.isInsideActiveWindow)
        assertEquals(HydrationPlanReason.NEXT_WINDOW_START, beforeStart.reason)
        assertEquals(
            epochMs(2026, 3, 10, 8, 0, zone = newYorkZone),
            beforeStart.nextTriggerEpochMs,
        )

        // Exact 08:00 start -> inside window, delivers 08:00 trigger and plans 09:00 next.
        val atStartTrigger = HydrationReminderPlanner.evaluateTrigger(
            HydrationTriggerEvaluationInput(
                activeOwnerUserId = ownerId,
                settings = settings,
                nowEpochMs = epochMs(2026, 3, 10, 8, 0, zone = newYorkZone),
                timeZone = newYorkZone,
            ),
        )
        assertTrue(atStartTrigger.shouldDeliverNotification)
        assertEquals(
            epochMs(2026, 3, 10, 8, 0, zone = newYorkZone),
            atStartTrigger.firedSlotEpochMs,
        )
        assertEquals(
            epochMs(2026, 3, 10, 9, 0, zone = newYorkZone),
            atStartTrigger.nextPlan.nextTriggerEpochMs,
        )

        // Exact 21:00 end -> still inside inclusive boundary, delivers 21:00 and plans tomorrow 08:00.
        val atEndTrigger = HydrationReminderPlanner.evaluateTrigger(
            HydrationTriggerEvaluationInput(
                activeOwnerUserId = ownerId,
                settings = settings,
                nowEpochMs = epochMs(2026, 3, 10, 21, 0, zone = newYorkZone),
                timeZone = newYorkZone,
            ),
        )
        assertTrue(atEndTrigger.shouldDeliverNotification)
        assertEquals(
            epochMs(2026, 3, 10, 21, 0, zone = newYorkZone),
            atEndTrigger.firedSlotEpochMs,
        )
        assertEquals(
            epochMs(2026, 3, 11, 8, 0, zone = newYorkZone),
            atEndTrigger.nextPlan.nextTriggerEpochMs,
        )

        // 21:00:01 -> outside window, suppresses and plans tomorrow 08:00.
        val afterEndTrigger = HydrationReminderPlanner.evaluateTrigger(
            HydrationTriggerEvaluationInput(
                activeOwnerUserId = ownerId,
                settings = settings,
                nowEpochMs = epochMs(2026, 3, 10, 21, 0, 1, zone = newYorkZone),
                timeZone = newYorkZone,
            ),
        )
        assertFalse(afterEndTrigger.shouldDeliverNotification)
        assertEquals(HydrationTriggerOutcome.SUPPRESS_OUTSIDE_ACTIVE_WINDOW, afterEndTrigger.outcome)
        assertEquals(
            epochMs(2026, 3, 11, 8, 0, zone = newYorkZone),
            afterEndTrigger.nextPlan.nextTriggerEpochMs,
        )
    }

    @Test
    fun plan_midnightCrossingWindowHandlesBeforeStartLateNightPostMidnightAndAfterEnd() {
        val nightSettings = normalSettings(
            startHour = 22,
            endHour = 6,
            intervalMinutes = 60,
        )

        // 21:30 -> before today's 22:00 window start
        val beforeNightWindow = HydrationReminderPlanner.plan(
            HydrationReminderPlanInput(
                activeOwnerUserId = ownerId,
                settings = nightSettings,
                nowEpochMs = epochMs(2026, 3, 10, 21, 30, zone = newYorkZone),
                timeZone = newYorkZone,
            ),
        )
        assertFalse(beforeNightWindow.isInsideActiveWindow)
        assertEquals(
            epochMs(2026, 3, 10, 22, 0, zone = newYorkZone),
            beforeNightWindow.nextTriggerEpochMs,
        )

        // 23:30 on Mar 10 -> inside Mar 10 22:00..Mar 11 06:00 window, next slot is Mar 11 00:00
        val lateNight = HydrationReminderPlanner.plan(
            HydrationReminderPlanInput(
                activeOwnerUserId = ownerId,
                settings = nightSettings,
                nowEpochMs = epochMs(2026, 3, 10, 23, 30, zone = newYorkZone),
                timeZone = newYorkZone,
            ),
        )
        assertTrue(lateNight.isInsideActiveWindow)
        assertEquals(
            epochMs(2026, 3, 10, 22, 0, zone = newYorkZone),
            lateNight.activeWindowStartEpochMs,
        )
        assertEquals(
            epochMs(2026, 3, 11, 6, 0, zone = newYorkZone),
            lateNight.activeWindowEndEpochMs,
        )
        assertEquals(
            epochMs(2026, 3, 11, 0, 0, zone = newYorkZone),
            lateNight.nextTriggerEpochMs,
        )

        // 01:30 on Mar 11 -> inside Mar 10-anchored window, next slot is Mar 11 02:00
        val postMidnight = HydrationReminderPlanner.plan(
            HydrationReminderPlanInput(
                activeOwnerUserId = ownerId,
                settings = nightSettings,
                nowEpochMs = epochMs(2026, 3, 11, 1, 30, zone = newYorkZone),
                timeZone = newYorkZone,
            ),
        )
        assertTrue(postMidnight.isInsideActiveWindow)
        assertEquals(
            epochMs(2026, 3, 10, 22, 0, zone = newYorkZone),
            postMidnight.activeWindowStartEpochMs,
        )
        assertEquals(
            epochMs(2026, 3, 11, 2, 0, zone = newYorkZone),
            postMidnight.nextTriggerEpochMs,
        )

        // 06:00 on Mar 11 -> inclusive end boundary inside window, next trigger is tonight 22:00
        val atNightEnd = HydrationReminderPlanner.evaluateTrigger(
            HydrationTriggerEvaluationInput(
                activeOwnerUserId = ownerId,
                settings = nightSettings,
                nowEpochMs = epochMs(2026, 3, 11, 6, 0, zone = newYorkZone),
                timeZone = newYorkZone,
            ),
        )
        assertTrue(atNightEnd.shouldDeliverNotification)
        assertEquals(
            epochMs(2026, 3, 11, 22, 0, zone = newYorkZone),
            atNightEnd.nextPlan.nextTriggerEpochMs,
        )

        // 06:01 on Mar 11 -> outside window, next trigger is tonight 22:00
        val afterNightEnd = HydrationReminderPlanner.plan(
            HydrationReminderPlanInput(
                activeOwnerUserId = ownerId,
                settings = nightSettings,
                nowEpochMs = epochMs(2026, 3, 11, 6, 1, zone = newYorkZone),
                timeZone = newYorkZone,
            ),
        )
        assertFalse(afterNightEnd.isInsideActiveWindow)
        assertEquals(
            epochMs(2026, 3, 11, 22, 0, zone = newYorkZone),
            afterNightEnd.nextTriggerEpochMs,
        )
    }

    @Test
    fun intervalScheduling_doesNotDriftAndDoesNotBurstAfterMissedReminders() {
        val settings = normalSettings(
            startHour = 8,
            endHour = 21,
            intervalMinutes = 30,
        )

        // Enabling or resuming at 08:15 must align to original 08:00 grid -> 08:30 (not 08:45).
        val midSlotPlan = HydrationReminderPlanner.plan(
            HydrationReminderPlanInput(
                activeOwnerUserId = ownerId,
                settings = settings,
                nowEpochMs = epochMs(2026, 3, 10, 8, 15, zone = newYorkZone),
                timeZone = newYorkZone,
            ),
        )
        assertEquals(
            epochMs(2026, 3, 10, 8, 30, zone = newYorkZone),
            midSlotPlan.nextTriggerEpochMs,
        )

        // Trigger arriving 11 minutes late (at 08:41) still schedules next on grid (09:00, not 09:11).
        val delayedTrigger = HydrationReminderPlanner.evaluateTrigger(
            HydrationTriggerEvaluationInput(
                activeOwnerUserId = ownerId,
                settings = settings,
                nowEpochMs = epochMs(2026, 3, 10, 8, 41, zone = newYorkZone),
                timeZone = newYorkZone,
                lastFiredSlotEpochMs = epochMs(2026, 3, 10, 8, 0, zone = newYorkZone),
            ),
        )
        assertTrue(delayedTrigger.shouldDeliverNotification)
        assertEquals(
            epochMs(2026, 3, 10, 8, 30, zone = newYorkZone),
            delayedTrigger.firedSlotEpochMs,
        )
        assertEquals(
            epochMs(2026, 3, 10, 9, 0, zone = newYorkZone),
            delayedTrigger.nextPlan.nextTriggerEpochMs,
        )

        // After 5 missed hours (device off 08:00..13:10), planner emits one single next slot (13:30).
        val afterLongDowntime = HydrationReminderPlanner.plan(
            HydrationReminderPlanInput(
                activeOwnerUserId = ownerId,
                settings = normalSettings(intervalMinutes = 30),
                nowEpochMs = epochMs(2026, 3, 10, 13, 10, zone = newYorkZone),
                timeZone = newYorkZone,
            ),
        )
        assertEquals(
            epochMs(2026, 3, 10, 13, 30, zone = newYorkZone),
            afterLongDowntime.nextTriggerEpochMs,
        )
        assertTrue(afterLongDowntime.nextTriggerEpochMs!! > epochMs(2026, 3, 10, 13, 10, zone = newYorkZone))
    }

    @Test
    fun settingsChangeMidday_recalculatesNextFutureSlotAndRejectsStaleRevisionTriggers() {
        val oldSettings = normalSettings(
            startHour = 8,
            endHour = 21,
            intervalMinutes = 60,
            revision = 1L,
        )
        val newSettings = HydrationReminderSettings(
            enabled = true,
            startMinuteOfDay = 9 * 60,
            endMinuteOfDay = 20 * 60,
            intervalMinutes = 30,
            pauseWhenDailyGoalReached = true,
            scheduleRevision = oldSettings.scheduleRevision + 1L,
        )

        val now = epochMs(2026, 3, 10, 13, 20, zone = newYorkZone)
        val updatedPlan = HydrationReminderPlanner.plan(
            HydrationReminderPlanInput(
                activeOwnerUserId = ownerId,
                settings = newSettings,
                nowEpochMs = now,
                timeZone = newYorkZone,
            ),
        )
        assertEquals(2L, updatedPlan.scheduleRevision)
        assertEquals(epochMs(2026, 3, 10, 13, 30, zone = newYorkZone), updatedPlan.nextTriggerEpochMs)

        // Old scheduled alarm carrying revision 1 must be suppressed when evaluated under revision 2.
        val staleTrigger = HydrationReminderPlanner.evaluateTrigger(
            HydrationTriggerEvaluationInput(
                activeOwnerUserId = ownerId,
                expectedOwnerUserId = ownerId,
                settings = newSettings,
                expectedScheduleRevision = oldSettings.scheduleRevision,
                nowEpochMs = epochMs(2026, 3, 10, 14, 0, zone = newYorkZone),
                timeZone = newYorkZone,
            ),
        )
        assertFalse(staleTrigger.shouldDeliverNotification)
        assertEquals(HydrationTriggerOutcome.SUPPRESS_STALE_REVISION, staleTrigger.outcome)
        assertEquals(2L, staleTrigger.nextPlan.scheduleRevision)
    }

    @Test
    fun dstSpringForward_handlesSkippedWallClockHourMonotonicallyWithoutDuplicates() {
        // America/New_York springs forward on 2026-03-08 from 01:59:59 EST (-05:00) to 03:00:00 EDT (-04:00).
        val nightSettings = normalSettings(
            startHour = 23,
            endHour = 5,
            intervalMinutes = 30,
        )
        val slots = HydrationReminderPlanner.computeWindowSlotsEpochMs(
            anchorDateKey = "2026-03-07",
            settings = nightSettings,
            timeZone = newYorkZone,
        )

        assertTrue(slots.isNotEmpty())
        for (i in 1 until slots.size) {
            assertTrue(
                "Slots must strictly increase across DST spring-forward at index $i",
                slots[i] > slots[i - 1],
            )
        }

        // At 01:30 EST on 2026-03-08, next trigger advances directly into post-gap 03:00 EDT.
        val at0130Est = epochMs(2026, 3, 8, 1, 30, zone = newYorkZone)
        val planBeforeGap = HydrationReminderPlanner.plan(
            HydrationReminderPlanInput(
                activeOwnerUserId = ownerId,
                settings = nightSettings,
                nowEpochMs = at0130Est,
                timeZone = newYorkZone,
            ),
        )
        assertEquals(
            epochMs(2026, 3, 8, 3, 0, zone = newYorkZone),
            planBeforeGap.nextTriggerEpochMs,
        )
        // Elapsed real UTC time between 01:30 EST and 03:00 EDT is 30 real minutes (1_800_000 ms).
        assertEquals(30 * 60_000L, planBeforeGap.nextTriggerEpochMs!! - at0130Est)
    }

    @Test
    fun dstFallBack_handlesRepeatedWallClockHourWithoutDuplicateTrigger() {
        // America/New_York falls back on 2026-11-01 from 01:59:59 EDT (-04:00) to 01:00:00 EST (-05:00).
        val nightSettings = normalSettings(
            startHour = 23,
            endHour = 4,
            intervalMinutes = 60,
        )
        val slots = HydrationReminderPlanner.computeWindowSlotsEpochMs(
            anchorDateKey = "2026-10-31",
            settings = nightSettings,
            timeZone = newYorkZone,
        )

        val slot0100FirstOccurrenceUtc = epochMs(2026, 11, 1, 5, 0, zone = utcZone) // 01:00 EDT
        val slot0100SecondOccurrenceUtc = epochMs(2026, 11, 1, 6, 0, zone = utcZone) // 01:00 EST
        val slot0200EstUtc = epochMs(2026, 11, 1, 7, 0, zone = utcZone) // 02:00 EST

        assertTrue(slots.contains(slot0100FirstOccurrenceUtc))
        assertFalse(slots.contains(slot0100SecondOccurrenceUtc))
        assertTrue(slots.contains(slot0200EstUtc))

        // At 00:30 EDT (04:30 UTC), next trigger is first 01:00 EDT (05:00 UTC).
        val beforeFallback = HydrationReminderPlanner.plan(
            HydrationReminderPlanInput(
                activeOwnerUserId = ownerId,
                settings = nightSettings,
                nowEpochMs = epochMs(2026, 11, 1, 4, 30, zone = utcZone),
                timeZone = newYorkZone,
            ),
        )
        assertEquals(slot0100FirstOccurrenceUtc, beforeFallback.nextTriggerEpochMs)

        // During the second 01:15 EST pass (06:15 UTC), next trigger advances to 02:00 EST (07:00 UTC).
        val duringSecondPass = HydrationReminderPlanner.plan(
            HydrationReminderPlanInput(
                activeOwnerUserId = ownerId,
                settings = nightSettings,
                nowEpochMs = epochMs(2026, 11, 1, 6, 15, zone = utcZone),
                timeZone = newYorkZone,
            ),
        )
        assertEquals(slot0200EstUtc, duringSecondPass.nextTriggerEpochMs)
    }

    @Test
    fun timezoneAndClockChange_recalculatesInNewZoneWithoutPastOrDuplicateSlots() {
        val settings = normalSettings(startHour = 8, endHour = 21, intervalMinutes = 60)

        // Instant: 2026-03-10 03:30 UTC = 2026-03-09 23:30 EDT (outside NY window) = 2026-03-10 12:30 JST (inside Tokyo window).
        val instantMs = epochMs(2026, 3, 10, 3, 30, zone = utcZone)

        val nyPlan = HydrationReminderPlanner.plan(
            HydrationReminderPlanInput(
                activeOwnerUserId = ownerId,
                settings = settings,
                nowEpochMs = instantMs,
                timeZone = newYorkZone,
            ),
        )
        assertEquals("2026-03-09", nyPlan.currentLocalDateKey)
        assertFalse(nyPlan.isInsideActiveWindow)
        assertEquals(epochMs(2026, 3, 10, 8, 0, zone = newYorkZone), nyPlan.nextTriggerEpochMs)

        val tokyoPlan = HydrationReminderPlanner.plan(
            HydrationReminderPlanInput(
                activeOwnerUserId = ownerId,
                settings = settings,
                nowEpochMs = instantMs,
                timeZone = tokyoZone,
            ),
        )
        assertEquals("2026-03-10", tokyoPlan.currentLocalDateKey)
        assertTrue(tokyoPlan.isInsideActiveWindow)
        assertEquals(epochMs(2026, 3, 10, 13, 0, zone = tokyoZone), tokyoPlan.nextTriggerEpochMs)

        // Manual backward clock jump from 15:15 back to 11:15 plans 12:00 deterministically.
        val backwardJumpPlan = HydrationReminderPlanner.plan(
            HydrationReminderPlanInput(
                activeOwnerUserId = ownerId,
                settings = settings,
                nowEpochMs = epochMs(2026, 3, 10, 11, 15, zone = tokyoZone),
                timeZone = tokyoZone,
            ),
        )
        assertEquals(epochMs(2026, 3, 10, 12, 0, zone = tokyoZone), backwardJumpPlan.nextTriggerEpochMs)
    }

    @Test
    fun goalCompletionAutoPause_pausesTodayResumesNextDayAndRespectsToggleAndMissingGoal() {
        val settings = normalSettings(pauseWhenGoalReached = true)
        val now = epochMs(2026, 3, 10, 14, 15, zone = newYorkZone)

        val reachedSnapshot = HydrationDailySnapshot(
            dateKey = "2026-03-10",
            consumedMl = 2500,
            targetMl = 2500,
            capturedAtEpochMs = now,
        )
        val pausedPlan = HydrationReminderPlanner.plan(
            HydrationReminderPlanInput(
                activeOwnerUserId = ownerId,
                settings = settings,
                nowEpochMs = now,
                timeZone = newYorkZone,
                hydrationSnapshot = reachedSnapshot,
                snoozeUntilEpochMs = now + 15 * 60_000L,
            ),
        )
        assertEquals(HydrationPlanStatus.SCHEDULED_REGULAR, pausedPlan.status)
        assertEquals(HydrationPlanReason.NEXT_DAY_AFTER_GOAL_REACHED, pausedPlan.reason)
        assertTrue(pausedPlan.isDailyGoalPaused)
        assertTrue(pausedPlan.shouldClearSnooze)
        assertEquals(
            epochMs(2026, 3, 11, 8, 0, zone = newYorkZone),
            pausedPlan.nextTriggerEpochMs,
        )

        // Trigger arriving while goal is reached suppresses notification.
        val suppressedTrigger = HydrationReminderPlanner.evaluateTrigger(
            HydrationTriggerEvaluationInput(
                activeOwnerUserId = ownerId,
                settings = settings,
                nowEpochMs = epochMs(2026, 3, 10, 15, 0, zone = newYorkZone),
                timeZone = newYorkZone,
                hydrationSnapshot = reachedSnapshot,
            ),
        )
        assertFalse(suppressedTrigger.shouldDeliverNotification)
        assertEquals(HydrationTriggerOutcome.SUPPRESS_GOAL_REACHED, suppressedTrigger.outcome)

        // Same reached snapshot on 2026-03-11 is stale -> automatically resumes reminders for the new day.
        val nextDayResumePlan = HydrationReminderPlanner.plan(
            HydrationReminderPlanInput(
                activeOwnerUserId = ownerId,
                settings = settings,
                nowEpochMs = epochMs(2026, 3, 11, 8, 0, zone = newYorkZone),
                timeZone = newYorkZone,
                hydrationSnapshot = reachedSnapshot,
            ),
        )
        assertFalse(nextDayResumePlan.isDailyGoalPaused)
        assertEquals(HydrationPlanReason.REGULAR_SLOT_IN_WINDOW, nextDayResumePlan.reason)
        assertEquals(
            epochMs(2026, 3, 11, 9, 0, zone = newYorkZone),
            nextDayResumePlan.nextTriggerEpochMs,
        )

        // Deleting/reducing intake or increasing goal on the same day resumes immediately.
        val intakeLoweredPlan = HydrationReminderPlanner.plan(
            HydrationReminderPlanInput(
                activeOwnerUserId = ownerId,
                settings = settings,
                nowEpochMs = now,
                timeZone = newYorkZone,
                hydrationSnapshot = reachedSnapshot.copy(consumedMl = 2000),
            ),
        )
        assertFalse(intakeLoweredPlan.isDailyGoalPaused)
        assertEquals(epochMs(2026, 3, 10, 15, 0, zone = newYorkZone), intakeLoweredPlan.nextTriggerEpochMs)

        val goalRaisedPlan = HydrationReminderPlanner.plan(
            HydrationReminderPlanInput(
                activeOwnerUserId = ownerId,
                settings = settings,
                nowEpochMs = now,
                timeZone = newYorkZone,
                hydrationSnapshot = reachedSnapshot.copy(targetMl = 3000),
            ),
        )
        assertFalse(goalRaisedPlan.isDailyGoalPaused)
        assertEquals(epochMs(2026, 3, 10, 15, 0, zone = newYorkZone), goalRaisedPlan.nextTriggerEpochMs)

        // Auto-pause disabled keeps reminders active even when goal is reached.
        val pauseDisabledPlan = HydrationReminderPlanner.plan(
            HydrationReminderPlanInput(
                activeOwnerUserId = ownerId,
                settings = normalSettings(pauseWhenGoalReached = false),
                nowEpochMs = now,
                timeZone = newYorkZone,
                hydrationSnapshot = reachedSnapshot,
            ),
        )
        assertFalse(pauseDisabledPlan.isDailyGoalPaused)
        assertEquals(epochMs(2026, 3, 10, 15, 0, zone = newYorkZone), pauseDisabledPlan.nextTriggerEpochMs)

        // Missing goal or missing consumedMl never pauses.
        val missingGoalPlan = HydrationReminderPlanner.plan(
            HydrationReminderPlanInput(
                activeOwnerUserId = ownerId,
                settings = settings,
                nowEpochMs = now,
                timeZone = newYorkZone,
                hydrationSnapshot = HydrationDailySnapshot(dateKey = "2026-03-10", consumedMl = 4000, targetMl = null),
            ),
        )
        assertFalse(missingGoalPlan.isDailyGoalPaused)
        assertEquals(epochMs(2026, 3, 10, 15, 0, zone = newYorkZone), missingGoalPlan.nextTriggerEpochMs)
    }

    @Test
    fun goalPause_resumesAtPostMidnightWithinMidnightCrossingWindow() {
        val nightSettings = normalSettings(startHour = 22, endHour = 6, intervalMinutes = 60)
        val pausedAt2230 = HydrationReminderPlanner.plan(
            HydrationReminderPlanInput(
                activeOwnerUserId = ownerId,
                settings = nightSettings,
                nowEpochMs = epochMs(2026, 3, 10, 22, 30, zone = newYorkZone),
                timeZone = newYorkZone,
                hydrationSnapshot = HydrationDailySnapshot(
                    dateKey = "2026-03-10",
                    consumedMl = 2500,
                    targetMl = 2500,
                ),
            ),
        )
        assertTrue(pausedAt2230.isDailyGoalPaused)
        assertEquals(HydrationPlanReason.NEXT_DAY_AFTER_GOAL_REACHED, pausedAt2230.reason)
        // Skips 23:00 on 2026-03-10 and schedules 00:00 on 2026-03-11 inside the same night window.
        assertEquals(
            epochMs(2026, 3, 11, 0, 0, zone = newYorkZone),
            pausedAt2230.nextTriggerEpochMs,
        )
    }

    @Test
    fun snooze_staysWithinActiveWindowAndPreservesRegularIntervalGridAfterwards() {
        val settings = normalSettings(startHour = 8, endHour = 21, intervalMinutes = 60)
        val now1420 = epochMs(2026, 3, 10, 14, 20, zone = newYorkZone)

        val accepted = HydrationReminderPlanner.computeSnooze(
            HydrationSnoozeRequest(
                activeOwnerUserId = ownerId,
                settings = settings,
                nowEpochMs = now1420,
                duration = HydrationSnoozeDuration.MINUTES_30,
                timeZone = newYorkZone,
            ),
        )
        assertTrue(accepted is HydrationSnoozeDecision.Accepted)
        val acceptedDecision = accepted as HydrationSnoozeDecision.Accepted
        val expectedSnoozeAt = epochMs(2026, 3, 10, 14, 50, zone = newYorkZone)
        assertEquals(expectedSnoozeAt, acceptedDecision.snoozeUntilEpochMs)
        assertEquals(HydrationPlanStatus.SCHEDULED_SNOOZE, acceptedDecision.nextPlan.status)
        assertEquals(HydrationTriggerKind.SNOOZE, acceptedDecision.nextPlan.nextTriggerKind)
        assertEquals(expectedSnoozeAt, acceptedDecision.nextPlan.nextTriggerEpochMs)
        assertEquals(epochMs(2026, 3, 10, 15, 0, zone = newYorkZone), acceptedDecision.nextPlan.nextRegularSlotEpochMs)

        // If snoozed across 15:00 (e.g. at 14:40 + 30m -> 15:10), a stray regular 15:00 trigger is suppressed.
        val snoozeOverSlot = epochMs(2026, 3, 10, 15, 10, zone = newYorkZone)
        val suppressedRegular = HydrationReminderPlanner.evaluateTrigger(
            HydrationTriggerEvaluationInput(
                activeOwnerUserId = ownerId,
                settings = settings,
                triggerKind = HydrationTriggerKind.REGULAR,
                nowEpochMs = epochMs(2026, 3, 10, 15, 0, zone = newYorkZone),
                timeZone = newYorkZone,
                snoozeUntilEpochMs = snoozeOverSlot,
            ),
        )
        assertFalse(suppressedRegular.shouldDeliverNotification)
        assertEquals(HydrationTriggerOutcome.SUPPRESS_SNOOZE_ACTIVE, suppressedRegular.outcome)

        // When snooze fires at 15:10, notification is delivered, snooze is consumed, and next trigger is 16:00 (original grid).
        val snoozeFires = HydrationReminderPlanner.evaluateTrigger(
            HydrationTriggerEvaluationInput(
                activeOwnerUserId = ownerId,
                settings = settings,
                triggerKind = HydrationTriggerKind.SNOOZE,
                nowEpochMs = snoozeOverSlot,
                timeZone = newYorkZone,
                snoozeUntilEpochMs = snoozeOverSlot,
            ),
        )
        assertTrue(snoozeFires.shouldDeliverNotification)
        assertTrue(snoozeFires.consumedSnooze)
        assertEquals(HydrationTriggerKind.REGULAR, snoozeFires.nextPlan.nextTriggerKind)
        assertEquals(epochMs(2026, 3, 10, 16, 0, zone = newYorkZone), snoozeFires.nextPlan.nextTriggerEpochMs)

        // Snooze extending past end of active window (20:45 + 30m -> 21:15) is rejected and preserves remaining inclusive 21:00 slot.
        val rejectedEnd = HydrationReminderPlanner.computeSnooze(
            HydrationSnoozeRequest(
                activeOwnerUserId = ownerId,
                settings = settings,
                nowEpochMs = epochMs(2026, 3, 10, 20, 45, zone = newYorkZone),
                duration = HydrationSnoozeDuration.MINUTES_30,
                timeZone = newYorkZone,
            ),
        )
        assertTrue(rejectedEnd is HydrationSnoozeDecision.Rejected)
        val rejectedDecision = rejectedEnd as HydrationSnoozeDecision.Rejected
        assertEquals(HydrationSnoozeRejectionReason.OUTSIDE_ACTIVE_WINDOW, rejectedDecision.reason)
        assertEquals(
            epochMs(2026, 3, 10, 21, 0, zone = newYorkZone),
            rejectedDecision.nextPlan.nextTriggerEpochMs,
        )

        // Snooze at exactly 21:00 extends past the inclusive boundary -> rejected, schedules tomorrow 08:00.
        val rejectedAtWindowEnd = HydrationReminderPlanner.computeSnooze(
            HydrationSnoozeRequest(
                activeOwnerUserId = ownerId,
                settings = settings,
                nowEpochMs = epochMs(2026, 3, 10, 21, 0, zone = newYorkZone),
                duration = HydrationSnoozeDuration.MINUTES_15,
                timeZone = newYorkZone,
            ),
        )
        assertTrue(rejectedAtWindowEnd is HydrationSnoozeDecision.Rejected)
        val rejectedAtEndDecision = rejectedAtWindowEnd as HydrationSnoozeDecision.Rejected
        assertEquals(HydrationSnoozeRejectionReason.OUTSIDE_ACTIVE_WINDOW, rejectedAtEndDecision.reason)
        assertEquals(
            epochMs(2026, 3, 11, 8, 0, zone = newYorkZone),
            rejectedAtEndDecision.nextPlan.nextTriggerEpochMs,
        )

        // Snooze when daily goal reached is rejected.
        val rejectedGoal = HydrationReminderPlanner.computeSnooze(
            HydrationSnoozeRequest(
                activeOwnerUserId = ownerId,
                settings = settings,
                nowEpochMs = now1420,
                duration = HydrationSnoozeDuration.MINUTES_15,
                timeZone = newYorkZone,
                hydrationSnapshot = HydrationDailySnapshot("2026-03-10", 2500, 2500),
            ),
        )
        assertEquals(
            HydrationSnoozeRejectionReason.DAILY_GOAL_REACHED,
            (rejectedGoal as HydrationSnoozeDecision.Rejected).reason,
        )
    }

    @Test
    fun evaluateTrigger_enforcesOwnerIsolationAndDuplicateSlotDeduplication() {
        val settings = normalSettings()
        val slot1000 = epochMs(2026, 3, 10, 10, 0, zone = newYorkZone)

        val ownerMismatch = HydrationReminderPlanner.evaluateTrigger(
            HydrationTriggerEvaluationInput(
                activeOwnerUserId = ownerId,
                expectedOwnerUserId = otherOwnerId,
                settings = settings,
                nowEpochMs = slot1000,
                timeZone = newYorkZone,
            ),
        )
        assertFalse(ownerMismatch.shouldDeliverNotification)
        assertEquals(HydrationTriggerOutcome.SUPPRESS_OWNER_MISMATCH, ownerMismatch.outcome)

        val duplicateSlot = HydrationReminderPlanner.evaluateTrigger(
            HydrationTriggerEvaluationInput(
                activeOwnerUserId = ownerId,
                settings = settings,
                nowEpochMs = epochMs(2026, 3, 10, 10, 2, zone = newYorkZone),
                timeZone = newYorkZone,
                lastFiredSlotEpochMs = slot1000,
            ),
        )
        assertFalse(duplicateSlot.shouldDeliverNotification)
        assertEquals(HydrationTriggerOutcome.SUPPRESS_DUPLICATE_SLOT, duplicateSlot.outcome)
        assertNotNull(duplicateSlot.nextPlan.nextTriggerEpochMs)
    }

    @Test
    fun almostFullDayWindow_1201To1200Interval30_generates48SlotsIncluding0101And0131AndHandlesLate0114Delivery() {
        val settings = HydrationReminderSettings(
            enabled = true,
            startMinuteOfDay = 1,
            endMinuteOfDay = 0,
            intervalMinutes = 30,
            pauseWhenDailyGoalReached = true,
            scheduleRevision = 2L,
        )
        val slots = HydrationReminderPlanner.computeWindowSlotsEpochMs(
            anchorDateKey = "2026-03-10",
            settings = settings,
            timeZone = newYorkZone,
        )
        val slot0001 = epochMs(2026, 3, 10, 0, 1, zone = newYorkZone)
        val slot0031 = epochMs(2026, 3, 10, 0, 31, zone = newYorkZone)
        val slot0101 = epochMs(2026, 3, 10, 1, 1, zone = newYorkZone)
        val slot0131 = epochMs(2026, 3, 10, 1, 31, zone = newYorkZone)
        val slot2331 = epochMs(2026, 3, 10, 23, 31, zone = newYorkZone)
        val midnightEnd = epochMs(2026, 3, 11, 0, 0, zone = newYorkZone)

        assertEquals(48, slots.size)
        assertEquals(slot0001, slots.first())
        assertEquals(slot2331, slots.last())
        assertTrue(slot0101 in slots)
        assertTrue(slot0131 in slots)
        assertFalse(midnightEnd in slots)

        // At 00:00 (end of window), next trigger is 00:01 (1-minute midnight gap).
        val planAtMidnight = HydrationReminderPlanner.plan(
            HydrationReminderPlanInput(
                activeOwnerUserId = ownerId,
                settings = settings,
                nowEpochMs = midnightEnd,
                timeZone = newYorkZone,
            ),
        )
        assertTrue(planAtMidnight.shouldScheduleAlarm)
        assertEquals(
            epochMs(2026, 3, 11, 0, 1, zone = newYorkZone),
            planAtMidnight.nextTriggerEpochMs,
        )

        // Late 01:01 alarm received at 01:14 after 00:31 fired still delivers and schedules 01:31.
        val lateTrigger = HydrationReminderPlanner.evaluateTrigger(
            HydrationTriggerEvaluationInput(
                activeOwnerUserId = ownerId,
                expectedOwnerUserId = ownerId,
                settings = settings,
                expectedScheduleRevision = 2L,
                triggerKind = HydrationTriggerKind.REGULAR,
                nowEpochMs = epochMs(2026, 3, 10, 1, 14, zone = newYorkZone),
                timeZone = newYorkZone,
                lastFiredSlotEpochMs = slot0031,
            ),
        )
        assertTrue(lateTrigger.shouldDeliverNotification)
        assertEquals(HydrationTriggerOutcome.DELIVER, lateTrigger.outcome)
        assertEquals(slot0101, lateTrigger.firedSlotEpochMs)
        assertEquals(slot0131, lateTrigger.nextPlan.nextTriggerEpochMs)
    }

    @Test
    fun continuousOvernightWindow_1201To1200_maintainsContinuousActiveMembershipWithoutSuppressingBoundedWindows() {
        val fullDaySettings = HydrationReminderSettings(
            enabled = true,
            startMinuteOfDay = 1, // 00:01
            endMinuteOfDay = 0, // 00:00
            intervalMinutes = 30,
            pauseWhenDailyGoalReached = true,
            scheduleRevision = 3L,
        )
        assertTrue(HydrationReminderPlanner.isContinuousFullDayWindow(fullDaySettings))

        // Bounded schedules (including 08:00 -> 21:00, 22:00 -> 06:00, and 08:00 -> 00:00) remain strict.
        assertFalse(HydrationReminderPlanner.isContinuousFullDayWindow(normalSettings(startHour = 8, endHour = 21)))
        assertFalse(HydrationReminderPlanner.isContinuousFullDayWindow(normalSettings(startHour = 22, endHour = 6)))
        assertFalse(HydrationReminderPlanner.isContinuousFullDayWindow(normalSettings(startHour = 8, endHour = 0)))

        val bounded0800To0000 = normalSettings(startHour = 8, endHour = 0, intervalMinutes = 60)
        val afterBoundedMidnight = HydrationReminderPlanner.plan(
            HydrationReminderPlanInput(
                activeOwnerUserId = ownerId,
                settings = bounded0800To0000,
                nowEpochMs = epochMs(2026, 3, 11, 0, 0, 30, zone = newYorkZone),
                timeZone = newYorkZone,
            ),
        )
        assertFalse(afterBoundedMidnight.isInsideActiveWindow)
        assertEquals(epochMs(2026, 3, 11, 8, 0, zone = newYorkZone), afterBoundedMidnight.nextTriggerEpochMs)

        // Full-day 12:01 AM -> 12:00 AM remains inside active window seamlessly through 23:59:59 -> 00:01:00.
        val probeTimes = listOf(
            epochMs(2026, 3, 10, 23, 59, 59, 999, zone = newYorkZone),
            epochMs(2026, 3, 11, 0, 0, 0, 0, zone = newYorkZone),
            epochMs(2026, 3, 11, 0, 0, 30, 0, zone = newYorkZone),
            epochMs(2026, 3, 11, 0, 0, 59, 999, zone = newYorkZone),
            epochMs(2026, 3, 11, 0, 1, 0, 0, zone = newYorkZone),
        )
        val next0001 = epochMs(2026, 3, 11, 0, 1, zone = newYorkZone)
        val next0031 = epochMs(2026, 3, 11, 0, 31, zone = newYorkZone)
        for (i in probeTimes.indices) {
            val probePlan = HydrationReminderPlanner.plan(
                HydrationReminderPlanInput(
                    activeOwnerUserId = ownerId,
                    settings = fullDaySettings,
                    nowEpochMs = probeTimes[i],
                    timeZone = newYorkZone,
                ),
            )
            assertTrue("Expected continuous active window at probe index $i", probePlan.isInsideActiveWindow)
            assertEquals(HydrationPlanReason.REGULAR_SLOT_IN_WINDOW, probePlan.reason)
            val expectedNext = if (i < probeTimes.lastIndex) next0001 else next0031
            assertEquals(expectedNext, probePlan.nextTriggerEpochMs)
        }

        // Cross-midnight snooze (23:45 + 30m -> 00:15) is accepted in continuous full-day mode.
        val snoozeDecision = HydrationReminderPlanner.computeSnooze(
            HydrationSnoozeRequest(
                activeOwnerUserId = ownerId,
                settings = fullDaySettings,
                nowEpochMs = epochMs(2026, 3, 10, 23, 45, zone = newYorkZone),
                duration = HydrationSnoozeDuration.MINUTES_30,
                timeZone = newYorkZone,
            ),
        )
        assertTrue(snoozeDecision is HydrationSnoozeDecision.Accepted)
        val accepted = snoozeDecision as HydrationSnoozeDecision.Accepted
        val snoozeTarget0015 = epochMs(2026, 3, 11, 0, 15, zone = newYorkZone)
        assertEquals(snoozeTarget0015, accepted.snoozeUntilEpochMs)
        assertEquals(snoozeTarget0015, accepted.nextPlan.nextTriggerEpochMs)
        assertEquals(next0031, accepted.nextPlan.nextRegularSlotEpochMs)

        // Regular 00:01 trigger is suppressed while cross-midnight 00:15 snooze is active.
        val suppressedAt0001 = HydrationReminderPlanner.evaluateTrigger(
            HydrationTriggerEvaluationInput(
                activeOwnerUserId = ownerId,
                settings = fullDaySettings,
                triggerKind = HydrationTriggerKind.REGULAR,
                nowEpochMs = next0001,
                timeZone = newYorkZone,
                snoozeUntilEpochMs = snoozeTarget0015,
            ),
        )
        assertFalse(suppressedAt0001.shouldDeliverNotification)
        assertEquals(HydrationTriggerOutcome.SUPPRESS_SNOOZE_ACTIVE, suppressedAt0001.outcome)
        assertEquals(snoozeTarget0015, suppressedAt0001.nextPlan.nextTriggerEpochMs)
    }

    @Test
    fun lateAlarmAroundMidnight_deliversWithoutSuppressionAndSchedules0001() {
        val fullDaySettings = HydrationReminderSettings(
            enabled = true,
            startMinuteOfDay = 1,
            endMinuteOfDay = 0,
            intervalMinutes = 30,
            pauseWhenDailyGoalReached = true,
            scheduleRevision = 1L,
        )
        val slot2301 = epochMs(2026, 3, 10, 23, 1, zone = newYorkZone)
        val slot2331 = epochMs(2026, 3, 10, 23, 31, zone = newYorkZone)
        val slot0001 = epochMs(2026, 3, 11, 0, 1, zone = newYorkZone)
        val slot0031 = epochMs(2026, 3, 11, 0, 31, zone = newYorkZone)

        // 23:31 alarm arrives late at 00:00:30 (inside the historical 12:00 AM seam) -> must deliver 23:31 and schedule 00:01.
        val lateAtMidnightSeam = HydrationReminderPlanner.evaluateTrigger(
            HydrationTriggerEvaluationInput(
                activeOwnerUserId = ownerId,
                expectedOwnerUserId = ownerId,
                settings = fullDaySettings,
                expectedScheduleRevision = 1L,
                triggerKind = HydrationTriggerKind.REGULAR,
                nowEpochMs = epochMs(2026, 3, 11, 0, 0, 30, zone = newYorkZone),
                timeZone = newYorkZone,
                lastFiredSlotEpochMs = slot2301,
            ),
        )
        assertTrue(lateAtMidnightSeam.shouldDeliverNotification)
        assertEquals(HydrationTriggerOutcome.DELIVER, lateAtMidnightSeam.outcome)
        assertEquals(slot2331, lateAtMidnightSeam.firedSlotEpochMs)
        assertEquals(slot0001, lateAtMidnightSeam.nextPlan.nextTriggerEpochMs)

        // Duplicate 23:31 trigger arriving at 00:00:45 after 23:31 already fired suppresses cleanly and keeps 00:01 next.
        val duplicateAtMidnightSeam = HydrationReminderPlanner.evaluateTrigger(
            HydrationTriggerEvaluationInput(
                activeOwnerUserId = ownerId,
                expectedOwnerUserId = ownerId,
                settings = fullDaySettings,
                expectedScheduleRevision = 1L,
                triggerKind = HydrationTriggerKind.REGULAR,
                nowEpochMs = epochMs(2026, 3, 11, 0, 0, 45, zone = newYorkZone),
                timeZone = newYorkZone,
                lastFiredSlotEpochMs = slot2331,
            ),
        )
        assertFalse(duplicateAtMidnightSeam.shouldDeliverNotification)
        assertEquals(HydrationTriggerOutcome.SUPPRESS_DUPLICATE_SLOT, duplicateAtMidnightSeam.outcome)
        assertEquals(slot0001, duplicateAtMidnightSeam.nextPlan.nextTriggerEpochMs)

        // Late 00:01 alarm arriving at 00:03 delivers 00:01 and schedules 00:31.
        val lateAt0003 = HydrationReminderPlanner.evaluateTrigger(
            HydrationTriggerEvaluationInput(
                activeOwnerUserId = ownerId,
                expectedOwnerUserId = ownerId,
                settings = fullDaySettings,
                expectedScheduleRevision = 1L,
                triggerKind = HydrationTriggerKind.REGULAR,
                nowEpochMs = epochMs(2026, 3, 11, 0, 3, zone = newYorkZone),
                timeZone = newYorkZone,
                lastFiredSlotEpochMs = slot2331,
            ),
        )
        assertTrue(lateAt0003.shouldDeliverNotification)
        assertEquals(HydrationTriggerOutcome.DELIVER, lateAt0003.outcome)
        assertEquals(slot0001, lateAt0003.firedSlotEpochMs)
        assertEquals(slot0031, lateAt0003.nextPlan.nextTriggerEpochMs)
    }

    @Test
    fun consecutiveDaysAndDstTransitions_1201To1200_produceNoDuplicateOrMissingSlots() {
        val fullDay1201To1200 = HydrationReminderSettings(
            enabled = true,
            startMinuteOfDay = 1,
            endMinuteOfDay = 0,
            intervalMinutes = 30,
            pauseWhenDailyGoalReached = true,
            scheduleRevision = 1L,
        )

        // Consecutive standard days: 48 unique slots/day, strict ordering, zero duplicates across days.
        val day1 = HydrationReminderPlanner.computeWindowSlotsEpochMs("2026-03-10", fullDay1201To1200, newYorkZone)
        val day2 = HydrationReminderPlanner.computeWindowSlotsEpochMs("2026-03-11", fullDay1201To1200, newYorkZone)
        val day3 = HydrationReminderPlanner.computeWindowSlotsEpochMs("2026-03-12", fullDay1201To1200, newYorkZone)
        val combinedStandard = day1 + day2 + day3
        assertEquals(48 * 3, combinedStandard.size)
        assertEquals(combinedStandard.size, combinedStandard.distinct().size)
        for (i in 1 until combinedStandard.size) {
            assertTrue(combinedStandard[i] > combinedStandard[i - 1])
            assertEquals(30 * 60_000L, combinedStandard[i] - combinedStandard[i - 1])
        }

        // DST spring-forward day (2026-03-08) in America/New_York: contiguous without duplicate midnight slots.
        val springBefore = HydrationReminderPlanner.computeWindowSlotsEpochMs("2026-03-07", fullDay1201To1200, newYorkZone)
        val springDay = HydrationReminderPlanner.computeWindowSlotsEpochMs("2026-03-08", fullDay1201To1200, newYorkZone)
        val springAfter = HydrationReminderPlanner.computeWindowSlotsEpochMs("2026-03-09", fullDay1201To1200, newYorkZone)
        val springCombined = springBefore + springDay + springAfter
        assertEquals(springCombined.size, springCombined.distinct().size)
        for (i in 1 until springCombined.size) {
            assertTrue(springCombined[i] > springCombined[i - 1])
        }
        assertEquals(46, springDay.size) // 02:01 and 02:31 skipped by DST; all existing 30m wall-clock slots preserved.
        val spring0131Est = epochMs(2026, 3, 8, 1, 31, zone = newYorkZone)
        val spring0300Edt = epochMs(2026, 3, 8, 3, 0, zone = newYorkZone)
        val spring0301Edt = epochMs(2026, 3, 8, 3, 1, zone = newYorkZone)
        assertTrue(spring0131Est in springDay)
        assertFalse(spring0300Edt in springDay)
        assertTrue(spring0301Edt in springDay)
        assertEquals(30 * 60_000L, spring0301Edt - spring0131Est)

        // DST fall-back day (2026-11-01) in America/New_York: first 01:01/01:31 EDT chosen once, no duplicates across days.
        val fallBefore = HydrationReminderPlanner.computeWindowSlotsEpochMs("2026-10-31", fullDay1201To1200, newYorkZone)
        val fallDay = HydrationReminderPlanner.computeWindowSlotsEpochMs("2026-11-01", fullDay1201To1200, newYorkZone)
        val fallAfter = HydrationReminderPlanner.computeWindowSlotsEpochMs("2026-11-02", fullDay1201To1200, newYorkZone)
        val fallCombined = fallBefore + fallDay + fallAfter
        assertEquals(48 * 3, fallCombined.size)
        assertEquals(fallCombined.size, fallCombined.distinct().size)
        for (i in 1 until fallCombined.size) {
            assertTrue(fallCombined[i] > fallCombined[i - 1])
        }

        // Alternative continuous full-day window 00:00 -> 23:59 also stays gapless without duplicate midnight slots.
        val midnight0000To2359 = HydrationReminderSettings(
            enabled = true,
            startMinuteOfDay = 0,
            endMinuteOfDay = 1439,
            intervalMinutes = 30,
            pauseWhenDailyGoalReached = true,
            scheduleRevision = 1L,
        )
        assertTrue(HydrationReminderPlanner.isContinuousFullDayWindow(midnight0000To2359))
        val mDay1 = HydrationReminderPlanner.computeWindowSlotsEpochMs("2026-03-10", midnight0000To2359, newYorkZone)
        val mDay2 = HydrationReminderPlanner.computeWindowSlotsEpochMs("2026-03-11", midnight0000To2359, newYorkZone)
        assertEquals(48, mDay1.size)
        assertEquals(48, mDay2.size)
        assertEquals(epochMs(2026, 3, 10, 23, 30, zone = newYorkZone), mDay1.last())
        assertEquals(epochMs(2026, 3, 11, 0, 0, zone = newYorkZone), mDay2.first())
        val mPlanBeforeMidnight = HydrationReminderPlanner.plan(
            HydrationReminderPlanInput(
                activeOwnerUserId = ownerId,
                settings = midnight0000To2359,
                nowEpochMs = epochMs(2026, 3, 10, 23, 59, 30, zone = newYorkZone),
                timeZone = newYorkZone,
            ),
        )
        assertTrue(mPlanBeforeMidnight.isInsideActiveWindow)
        assertEquals(epochMs(2026, 3, 11, 0, 0, zone = newYorkZone), mPlanBeforeMidnight.nextTriggerEpochMs)
    }

    @Test
    fun consecutiveDayTriggerChain_progressesCleanlyAcrossMidnightAndGoalPauseResumesAt0001() {
        val fullDaySettings = HydrationReminderSettings(
            enabled = true,
            startMinuteOfDay = 1,
            endMinuteOfDay = 0,
            intervalMinutes = 30,
            pauseWhenDailyGoalReached = true,
            scheduleRevision = 4L,
        )

        // Start firing at 2026-03-10 23:01 and verify exact 30-minute chain through 2026-03-11 01:31.
        val expectedSlots = listOf(
            epochMs(2026, 3, 10, 23, 1, zone = newYorkZone),
            epochMs(2026, 3, 10, 23, 31, zone = newYorkZone),
            epochMs(2026, 3, 11, 0, 1, zone = newYorkZone),
            epochMs(2026, 3, 11, 0, 31, zone = newYorkZone),
            epochMs(2026, 3, 11, 1, 1, zone = newYorkZone),
            epochMs(2026, 3, 11, 1, 31, zone = newYorkZone),
        )

        var lastFired: Long? = null
        var scheduledTrigger = expectedSlots.first()
        for (i in 0 until expectedSlots.lastIndex) {
            assertEquals(expectedSlots[i], scheduledTrigger)
            val decision = HydrationReminderPlanner.evaluateTrigger(
                HydrationTriggerEvaluationInput(
                    activeOwnerUserId = ownerId,
                    expectedOwnerUserId = ownerId,
                    settings = fullDaySettings,
                    expectedScheduleRevision = 4L,
                    triggerKind = HydrationTriggerKind.REGULAR,
                    nowEpochMs = scheduledTrigger,
                    timeZone = newYorkZone,
                    lastFiredSlotEpochMs = lastFired,
                ),
            )
            assertTrue(decision.shouldDeliverNotification)
            assertEquals(HydrationTriggerOutcome.DELIVER, decision.outcome)
            assertEquals(expectedSlots[i], decision.firedSlotEpochMs)
            assertEquals(expectedSlots[i + 1], decision.nextPlan.nextTriggerEpochMs)
            lastFired = decision.firedSlotEpochMs
            scheduledTrigger = decision.nextPlan.nextTriggerEpochMs!!
        }

        // Daily goal reached on 2026-03-11 pauses remaining 2026-03-11 slots and schedules 2026-03-12 00:01.
        val goalReachedSnapshot = HydrationDailySnapshot(
            dateKey = "2026-03-11",
            consumedMl = 3000,
            targetMl = 3000,
        )
        val pausedOnDay2 = HydrationReminderPlanner.plan(
            HydrationReminderPlanInput(
                activeOwnerUserId = ownerId,
                settings = fullDaySettings,
                nowEpochMs = epochMs(2026, 3, 11, 14, 0, zone = newYorkZone),
                timeZone = newYorkZone,
                hydrationSnapshot = goalReachedSnapshot,
            ),
        )
        assertTrue(pausedOnDay2.isDailyGoalPaused)
        assertEquals(HydrationPlanReason.NEXT_DAY_AFTER_GOAL_REACHED, pausedOnDay2.reason)
        assertEquals(
            epochMs(2026, 3, 12, 0, 1, zone = newYorkZone),
            pausedOnDay2.nextTriggerEpochMs,
        )

        // When 2026-03-12 00:01 fires with stale 2026-03-11 snapshot, reminders resume automatically.
        val resumedDay3 = HydrationReminderPlanner.evaluateTrigger(
            HydrationTriggerEvaluationInput(
                activeOwnerUserId = ownerId,
                expectedOwnerUserId = ownerId,
                settings = fullDaySettings,
                expectedScheduleRevision = 4L,
                triggerKind = HydrationTriggerKind.REGULAR,
                nowEpochMs = pausedOnDay2.nextTriggerEpochMs!!,
                timeZone = newYorkZone,
                hydrationSnapshot = goalReachedSnapshot,
                lastFiredSlotEpochMs = expectedSlots.last(),
            ),
        )
        assertTrue(resumedDay3.shouldDeliverNotification)
        assertEquals(HydrationTriggerOutcome.DELIVER, resumedDay3.outcome)
        assertEquals(
            epochMs(2026, 3, 12, 0, 31, zone = newYorkZone),
            resumedDay3.nextPlan.nextTriggerEpochMs,
        )
    }

    @Test
    fun evaluateOverduePendingAlarm_preservesEligibleOverdueAndRejectsInvalidatedOrHandledAlarms() {
        val fullDaySettings = HydrationReminderSettings(
            enabled = true,
            startMinuteOfDay = 1,
            endMinuteOfDay = 0,
            intervalMinutes = 30,
            pauseWhenDailyGoalReached = true,
            scheduleRevision = 4L,
        )
        val daytimeSettings = HydrationReminderSettings(
            enabled = true,
            startMinuteOfDay = 8 * 60,
            endMinuteOfDay = 21 * 60,
            intervalMinutes = 60,
            pauseWhenDailyGoalReached = true,
            scheduleRevision = 2L,
        )

        val slot1201 = epochMs(2026, 3, 10, 12, 1, zone = newYorkZone)
        val now1202 = epochMs(2026, 3, 10, 12, 2, 8, zone = newYorkZone)

        // 1. Valid overdue REGULAR alarm inside active continuous 24h window -> PRESERVE.
        val validRegular = HydrationReminderPlanner.evaluateOverduePendingAlarm(
            HydrationOverdueAlarmEvaluationInput(
                activeOwnerUserId = ownerId,
                pendingOwnerUserId = ownerId,
                settings = fullDaySettings,
                pendingScheduleRevision = 4L,
                pendingTriggerKind = HydrationTriggerKind.REGULAR,
                pendingTriggerEpochMs = slot1201,
                nowEpochMs = now1202,
                timeZone = newYorkZone,
                lastFiredSlotEpochMs = epochMs(2026, 3, 10, 11, 31, zone = newYorkZone),
            ),
        )
        assertTrue(validRegular.shouldPreserve)
        assertEquals(HydrationOverdueAlarmDisposition.PRESERVE, validRegular.disposition)

        // 2. Valid overdue SNOOZE alarm matching active snoozeUntil -> PRESERVE.
        val snooze1015 = epochMs(2026, 3, 10, 10, 15, zone = newYorkZone)
        val validSnooze = HydrationReminderPlanner.evaluateOverduePendingAlarm(
            HydrationOverdueAlarmEvaluationInput(
                activeOwnerUserId = ownerId,
                pendingOwnerUserId = ownerId,
                settings = daytimeSettings,
                pendingScheduleRevision = 2L,
                pendingTriggerKind = HydrationTriggerKind.SNOOZE,
                pendingTriggerEpochMs = snooze1015,
                nowEpochMs = epochMs(2026, 3, 10, 10, 17, zone = newYorkZone),
                timeZone = newYorkZone,
                snoozeUntilEpochMs = snooze1015,
            ),
        )
        assertTrue(validSnooze.shouldPreserve)
        assertEquals(HydrationOverdueAlarmDisposition.PRESERVE, validSnooze.disposition)

        // 3. Continuous 24h rollover boundary: 2026-03-10 23:31 stays valid at 2026-03-11 00:00:30.
        val rollover = HydrationReminderPlanner.evaluateOverduePendingAlarm(
            HydrationOverdueAlarmEvaluationInput(
                activeOwnerUserId = ownerId,
                pendingOwnerUserId = ownerId,
                settings = fullDaySettings,
                pendingScheduleRevision = 4L,
                pendingTriggerKind = HydrationTriggerKind.REGULAR,
                pendingTriggerEpochMs = epochMs(2026, 3, 10, 23, 31, zone = newYorkZone),
                nowEpochMs = epochMs(2026, 3, 11, 0, 0, 30, zone = newYorkZone),
                timeZone = newYorkZone,
            ),
        )
        assertTrue(rollover.shouldPreserve)
        assertEquals(HydrationOverdueAlarmDisposition.PRESERVE, rollover.disposition)

        // 4. Future alarm is NOT_OVERDUE.
        assertEquals(
            HydrationOverdueAlarmDisposition.NOT_OVERDUE,
            HydrationReminderPlanner.evaluateOverduePendingAlarm(
                HydrationOverdueAlarmEvaluationInput(
                    activeOwnerUserId = ownerId,
                    pendingOwnerUserId = ownerId,
                    settings = fullDaySettings,
                    pendingScheduleRevision = 4L,
                    pendingTriggerKind = HydrationTriggerKind.REGULAR,
                    pendingTriggerEpochMs = now1202 + 60_000L,
                    nowEpochMs = now1202,
                    timeZone = newYorkZone,
                ),
            ).disposition,
        )

        // 5. No active owner / owner mismatch / disabled / stale revision.
        assertEquals(
            HydrationOverdueAlarmDisposition.INVALID_NO_ACTIVE_OWNER,
            HydrationReminderPlanner.evaluateOverduePendingAlarm(
                HydrationOverdueAlarmEvaluationInput(
                    activeOwnerUserId = null,
                    pendingOwnerUserId = ownerId,
                    settings = fullDaySettings,
                    pendingScheduleRevision = 4L,
                    pendingTriggerKind = HydrationTriggerKind.REGULAR,
                    pendingTriggerEpochMs = slot1201,
                    nowEpochMs = now1202,
                    timeZone = newYorkZone,
                ),
            ).disposition,
        )
        assertEquals(
            HydrationOverdueAlarmDisposition.INVALID_OWNER_MISMATCH,
            HydrationReminderPlanner.evaluateOverduePendingAlarm(
                HydrationOverdueAlarmEvaluationInput(
                    activeOwnerUserId = ownerId,
                    pendingOwnerUserId = "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee",
                    settings = fullDaySettings,
                    pendingScheduleRevision = 4L,
                    pendingTriggerKind = HydrationTriggerKind.REGULAR,
                    pendingTriggerEpochMs = slot1201,
                    nowEpochMs = now1202,
                    timeZone = newYorkZone,
                ),
            ).disposition,
        )
        assertEquals(
            HydrationOverdueAlarmDisposition.INVALID_DISABLED,
            HydrationReminderPlanner.evaluateOverduePendingAlarm(
                HydrationOverdueAlarmEvaluationInput(
                    activeOwnerUserId = ownerId,
                    pendingOwnerUserId = ownerId,
                    settings = fullDaySettings.copy(enabled = false),
                    pendingScheduleRevision = 4L,
                    pendingTriggerKind = HydrationTriggerKind.REGULAR,
                    pendingTriggerEpochMs = slot1201,
                    nowEpochMs = now1202,
                    timeZone = newYorkZone,
                ),
            ).disposition,
        )
        assertEquals(
            HydrationOverdueAlarmDisposition.INVALID_STALE_REVISION,
            HydrationReminderPlanner.evaluateOverduePendingAlarm(
                HydrationOverdueAlarmEvaluationInput(
                    activeOwnerUserId = ownerId,
                    pendingOwnerUserId = ownerId,
                    settings = fullDaySettings,
                    pendingScheduleRevision = 3L,
                    pendingTriggerKind = HydrationTriggerKind.REGULAR,
                    pendingTriggerEpochMs = slot1201,
                    nowEpochMs = now1202,
                    timeZone = newYorkZone,
                ),
            ).disposition,
        )

        // 6. Goal reached, outside window, snooze blocking/mismatch, and already fired/attempted.
        assertEquals(
            HydrationOverdueAlarmDisposition.INVALID_GOAL_REACHED,
            HydrationReminderPlanner.evaluateOverduePendingAlarm(
                HydrationOverdueAlarmEvaluationInput(
                    activeOwnerUserId = ownerId,
                    pendingOwnerUserId = ownerId,
                    settings = fullDaySettings,
                    pendingScheduleRevision = 4L,
                    pendingTriggerKind = HydrationTriggerKind.REGULAR,
                    pendingTriggerEpochMs = slot1201,
                    nowEpochMs = now1202,
                    timeZone = newYorkZone,
                    hydrationSnapshot = HydrationDailySnapshot("2026-03-10", 2500, 2500),
                ),
            ).disposition,
        )
        assertEquals(
            HydrationOverdueAlarmDisposition.INVALID_OUTSIDE_ACTIVE_WINDOW,
            HydrationReminderPlanner.evaluateOverduePendingAlarm(
                HydrationOverdueAlarmEvaluationInput(
                    activeOwnerUserId = ownerId,
                    pendingOwnerUserId = ownerId,
                    settings = daytimeSettings,
                    pendingScheduleRevision = 2L,
                    pendingTriggerKind = HydrationTriggerKind.REGULAR,
                    pendingTriggerEpochMs = epochMs(2026, 3, 10, 21, 0, zone = newYorkZone),
                    nowEpochMs = epochMs(2026, 3, 10, 21, 5, zone = newYorkZone),
                    timeZone = newYorkZone,
                ),
            ).disposition,
        )
        assertEquals(
            HydrationOverdueAlarmDisposition.INVALID_SNOOZE_ACTIVE,
            HydrationReminderPlanner.evaluateOverduePendingAlarm(
                HydrationOverdueAlarmEvaluationInput(
                    activeOwnerUserId = ownerId,
                    pendingOwnerUserId = ownerId,
                    settings = fullDaySettings,
                    pendingScheduleRevision = 4L,
                    pendingTriggerKind = HydrationTriggerKind.REGULAR,
                    pendingTriggerEpochMs = slot1201,
                    nowEpochMs = now1202,
                    timeZone = newYorkZone,
                    snoozeUntilEpochMs = epochMs(2026, 3, 10, 12, 20, zone = newYorkZone),
                ),
            ).disposition,
        )
        assertEquals(
            HydrationOverdueAlarmDisposition.INVALID_ALREADY_HANDLED,
            HydrationReminderPlanner.evaluateOverduePendingAlarm(
                HydrationOverdueAlarmEvaluationInput(
                    activeOwnerUserId = ownerId,
                    pendingOwnerUserId = ownerId,
                    settings = fullDaySettings,
                    pendingScheduleRevision = 4L,
                    pendingTriggerKind = HydrationTriggerKind.REGULAR,
                    pendingTriggerEpochMs = slot1201,
                    nowEpochMs = now1202,
                    timeZone = newYorkZone,
                    lastFiredSlotEpochMs = slot1201,
                ),
            ).disposition,
        )
        assertEquals(
            HydrationOverdueAlarmDisposition.INVALID_ALREADY_HANDLED,
            HydrationReminderPlanner.evaluateOverduePendingAlarm(
                HydrationOverdueAlarmEvaluationInput(
                    activeOwnerUserId = ownerId,
                    pendingOwnerUserId = ownerId,
                    settings = fullDaySettings,
                    pendingScheduleRevision = 4L,
                    pendingTriggerKind = HydrationTriggerKind.REGULAR,
                    pendingTriggerEpochMs = slot1201,
                    nowEpochMs = now1202,
                    timeZone = newYorkZone,
                    lastAttemptedSlotEpochMs = slot1201,
                ),
            ).disposition,
        )
    }

    @Test
    fun fiveMinuteDiagnostic_computesConsecutiveSlotsWindowBoundariesMidnightRolloverAndDstCorrectly() {
        // 1. Consecutive 5-minute slots inside daytime window 08:00 -> 21:00 and exact boundary alignment.
        val daytimeFiveMin = normalSettings(startHour = 8, endHour = 21, intervalMinutes = 5)
        val daytimeSlots = HydrationReminderPlanner.computeWindowSlotsEpochMs("2026-03-10", daytimeFiveMin, newYorkZone)
        assertEquals(157, daytimeSlots.size) // (13 * 60) / 5 + 1
        assertEquals(epochMs(2026, 3, 10, 8, 0, zone = newYorkZone), daytimeSlots.first())
        assertEquals(epochMs(2026, 3, 10, 8, 5, zone = newYorkZone), daytimeSlots[1])
        assertEquals(epochMs(2026, 3, 10, 21, 0, zone = newYorkZone), daytimeSlots.last())

        // Short boundary (< 5m) emits only start slot; non-divisible boundary (08:00 -> 08:12) emits 08:00, 08:05, 08:10.
        val shortWindow = HydrationReminderSettings(
            enabled = true,
            startMinuteOfDay = 8 * 60,
            endMinuteOfDay = 8 * 60 + 3,
            intervalMinutes = 5,
        )
        assertEquals(
            listOf(epochMs(2026, 3, 10, 8, 0, zone = newYorkZone)),
            HydrationReminderPlanner.computeWindowSlotsEpochMs("2026-03-10", shortWindow, newYorkZone),
        )
        val oddEndWindow = HydrationReminderSettings(
            enabled = true,
            startMinuteOfDay = 8 * 60,
            endMinuteOfDay = 8 * 60 + 12,
            intervalMinutes = 5,
        )
        assertEquals(
            listOf(
                epochMs(2026, 3, 10, 8, 0, zone = newYorkZone),
                epochMs(2026, 3, 10, 8, 5, zone = newYorkZone),
                epochMs(2026, 3, 10, 8, 10, zone = newYorkZone),
            ),
            HydrationReminderPlanner.computeWindowSlotsEpochMs("2026-03-10", oddEndWindow, newYorkZone),
        )
        val afterLastOddSlot = HydrationReminderPlanner.plan(
            HydrationReminderPlanInput(
                activeOwnerUserId = ownerId,
                settings = oddEndWindow,
                nowEpochMs = epochMs(2026, 3, 10, 8, 11, zone = newYorkZone),
                timeZone = newYorkZone,
            ),
        )
        assertTrue(afterLastOddSlot.isInsideActiveWindow)
        assertEquals(HydrationPlanReason.NEXT_WINDOW_START, afterLastOddSlot.reason)
        assertEquals(epochMs(2026, 3, 11, 8, 0, zone = newYorkZone), afterLastOddSlot.nextTriggerEpochMs)

        // 2. Consecutive 5-minute trigger chain + duplicate protection.
        var lastFired: Long? = null
        val chainSlots = listOf(
            epochMs(2026, 3, 10, 9, 0, zone = newYorkZone),
            epochMs(2026, 3, 10, 9, 5, zone = newYorkZone),
            epochMs(2026, 3, 10, 9, 10, zone = newYorkZone),
            epochMs(2026, 3, 10, 9, 15, zone = newYorkZone),
        )
        for (i in 0 until chainSlots.lastIndex) {
            val trigger = HydrationReminderPlanner.evaluateTrigger(
                HydrationTriggerEvaluationInput(
                    activeOwnerUserId = ownerId,
                    expectedOwnerUserId = ownerId,
                    settings = daytimeFiveMin,
                    expectedScheduleRevision = daytimeFiveMin.scheduleRevision,
                    triggerKind = HydrationTriggerKind.REGULAR,
                    nowEpochMs = chainSlots[i],
                    timeZone = newYorkZone,
                    lastFiredSlotEpochMs = lastFired,
                ),
            )
            assertTrue(trigger.shouldDeliverNotification)
            assertEquals(HydrationTriggerOutcome.DELIVER, trigger.outcome)
            assertEquals(chainSlots[i], trigger.firedSlotEpochMs)
            assertEquals(chainSlots[i + 1], trigger.nextPlan.nextTriggerEpochMs)
            lastFired = trigger.firedSlotEpochMs
        }

        // Duplicate within the same 5-minute slot is suppressed.
        val dupAttempt = HydrationReminderPlanner.evaluateTrigger(
            HydrationTriggerEvaluationInput(
                activeOwnerUserId = ownerId,
                expectedOwnerUserId = ownerId,
                settings = daytimeFiveMin,
                expectedScheduleRevision = daytimeFiveMin.scheduleRevision,
                triggerKind = HydrationTriggerKind.REGULAR,
                nowEpochMs = epochMs(2026, 3, 10, 9, 12, zone = newYorkZone),
                timeZone = newYorkZone,
                lastFiredSlotEpochMs = lastFired,
            ),
        )
        assertFalse(dupAttempt.shouldDeliverNotification)
        assertEquals(HydrationTriggerOutcome.SUPPRESS_DUPLICATE_SLOT, dupAttempt.outcome)

        // 3. Overnight 22:00 -> 06:00 and continuous 12:01 AM -> 12:00 AM midnight rollover with 5-minute slots.
        val overnightFiveMin = normalSettings(startHour = 22, endHour = 6, intervalMinutes = 5)
        val overnightSlots = HydrationReminderPlanner.computeWindowSlotsEpochMs("2026-03-10", overnightFiveMin, newYorkZone)
        assertEquals(97, overnightSlots.size) // (8 * 60) / 5 + 1
        assertEquals(epochMs(2026, 3, 10, 22, 0, zone = newYorkZone), overnightSlots.first())
        assertTrue(epochMs(2026, 3, 10, 23, 55, zone = newYorkZone) in overnightSlots)
        assertTrue(epochMs(2026, 3, 11, 0, 0, zone = newYorkZone) in overnightSlots)
        assertTrue(epochMs(2026, 3, 11, 0, 5, zone = newYorkZone) in overnightSlots)
        assertEquals(epochMs(2026, 3, 11, 6, 0, zone = newYorkZone), overnightSlots.last())

        val overnightPlan = HydrationReminderPlanner.plan(
            HydrationReminderPlanInput(
                activeOwnerUserId = ownerId,
                settings = overnightFiveMin,
                nowEpochMs = epochMs(2026, 3, 10, 23, 57, zone = newYorkZone),
                timeZone = newYorkZone,
            ),
        )
        assertTrue(overnightPlan.isInsideActiveWindow)
        assertEquals(epochMs(2026, 3, 11, 0, 0, zone = newYorkZone), overnightPlan.nextTriggerEpochMs)

        val continuousFiveMin = HydrationReminderSettings(
            enabled = true,
            startMinuteOfDay = 1,
            endMinuteOfDay = 0,
            intervalMinutes = 5,
        )
        val contDay1 = HydrationReminderPlanner.computeWindowSlotsEpochMs("2026-03-10", continuousFiveMin, newYorkZone)
        val contDay2 = HydrationReminderPlanner.computeWindowSlotsEpochMs("2026-03-11", continuousFiveMin, newYorkZone)
        assertEquals(288, contDay1.size) // 00:01 .. 23:56 every 5 min
        assertEquals(epochMs(2026, 3, 10, 23, 56, zone = newYorkZone), contDay1.last())
        assertEquals(epochMs(2026, 3, 11, 0, 1, zone = newYorkZone), contDay2.first())
        assertEquals(5 * 60_000L, contDay2.first() - contDay1.last())

        // 4. DST spring-forward (2026-03-08 skips 02:00..02:59) and fall-back (2026-11-01 repeats 01:00..01:59).
        val springSlots = HydrationReminderPlanner.computeWindowSlotsEpochMs("2026-03-08", continuousFiveMin, newYorkZone)
        assertEquals(276, springSlots.size) // 12 five-minute slots in skipped 02:xx hour omitted cleanly
        val spring0156 = epochMs(2026, 3, 8, 1, 56, zone = newYorkZone)
        val spring0301 = epochMs(2026, 3, 8, 3, 1, zone = newYorkZone)
        assertTrue(spring0156 in springSlots)
        assertTrue(spring0301 in springSlots)
        assertEquals(5 * 60_000L, spring0301 - spring0156)

        val fallSlots = HydrationReminderPlanner.computeWindowSlotsEpochMs("2026-11-01", continuousFiveMin, newYorkZone)
        assertEquals(288, fallSlots.size)
        assertEquals(fallSlots.size, fallSlots.distinct().size)
        for (i in 1 until fallSlots.size) {
            assertTrue(fallSlots[i] > fallSlots[i - 1])
        }
    }
}
