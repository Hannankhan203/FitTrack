package com.example.fittrack.workout

import java.util.Calendar
import java.util.GregorianCalendar
import java.util.Locale
import java.util.TimeZone
import kotlin.random.Random

enum class WorkoutPlanStatus(val id: String) {
    SCHEDULED("scheduled"),
    SUPPRESSED("suppressed"),
}

enum class WorkoutPlanReason(val id: String) {
    SLOT_TODAY("slot_today"),
    NEXT_SELECTED_DAY("next_selected_day"),
    NO_ACTIVE_OWNER("no_active_owner"),
    INVALID_SETTINGS("invalid_settings"),
    REMINDERS_DISABLED("reminders_disabled"),
    NO_SELECTED_WEEKDAYS("no_selected_weekdays"),
    COMPLETED_TODAY("completed_today"),
    NO_VALID_SLOTS_IN_WINDOW("no_valid_slots_in_window"),
}

enum class WorkoutTriggerOutcome(val id: String) {
    DELIVER("deliver"),
    SUPPRESS_NO_ACTIVE_OWNER("suppress_no_active_owner"),
    SUPPRESS_OWNER_MISMATCH("suppress_owner_mismatch"),
    SUPPRESS_INVALID_SETTINGS("suppress_invalid_settings"),
    SUPPRESS_DISABLED("suppress_disabled"),
    SUPPRESS_STALE_REVISION("suppress_stale_revision"),
    SUPPRESS_NOT_SCHEDULED_DAY("suppress_not_scheduled_day"),
    SUPPRESS_COMPLETED_TODAY("suppress_completed_today"),
    SUPPRESS_DUPLICATE_SLOT("suppress_duplicate_slot"),
    SUPPRESS_OUTSIDE_WINDOW("suppress_outside_window"),
    SUPPRESS_EXPIRED_SLOT("suppress_expired_slot"),
}

data class WorkoutReminderPlanInput(
    val activeOwnerUserId: String?,
    val settings: WorkoutReminderSettings,
    val nowEpochMs: Long,
    val timeZone: TimeZone = TimeZone.getDefault(),
    val persistedDailySlots: WorkoutPersistedDailySlots? = null,
    val completionSnapshot: WorkoutDailyCompletionSnapshot? = null,
    val lastFiredSlotEpochMs: Long? = null,
    val lastFiredDateKey: String? = null,
    val random: Random = Random.Default,
)

data class WorkoutReminderPlanDecision(
    val status: WorkoutPlanStatus,
    val reason: WorkoutPlanReason,
    val nextTriggerEpochMs: Long?,
    val nextTriggerDateKey: String?,
    val currentLocalDateKey: String,
    val timeZoneId: String,
    val scheduleRevision: Long,
    val isTodayScheduled: Boolean,
    val isCompletedToday: Boolean,
    val isPastTodayWindow: Boolean,
    val todaySlotsEpochMs: List<Long>,
    val dailySlotsToPersist: WorkoutPersistedDailySlots?,
    val didRegenerateDailySlots: Boolean,
) {
    val shouldScheduleAlarm: Boolean
        get() = status == WorkoutPlanStatus.SCHEDULED && nextTriggerEpochMs != null
}

data class WorkoutTriggerEvaluationInput(
    val activeOwnerUserId: String?,
    val expectedOwnerUserId: String?,
    val expectedRevision: Long,
    val scheduledSlotEpochMs: Long,
    val scheduledDateKey: String,
    val nowEpochMs: Long,
    val settings: WorkoutReminderSettings,
    val timeZone: TimeZone = TimeZone.getDefault(),
    val persistedDailySlots: WorkoutPersistedDailySlots? = null,
    val completionSnapshot: WorkoutDailyCompletionSnapshot? = null,
    val lastFiredSlotEpochMs: Long? = null,
    val lastFiredDateKey: String? = null,
    val lateGraceWindowMs: Long = WorkoutReminderPlanner.DEFAULT_LATE_GRACE_WINDOW_MS,
    val earlyToleranceMs: Long = WorkoutReminderPlanner.DEFAULT_EARLY_TOLERANCE_MS,
    val random: Random = Random.Default,
)

data class WorkoutTriggerDecision(
    val outcome: WorkoutTriggerOutcome,
    val shouldDeliver: Boolean,
    val nextPlan: WorkoutReminderPlanDecision,
)

/**
 * Pure, deterministic-when-seeded scheduling planner for Gym and Cardio Reminders.
 *
 * Key guarantees:
 * - Resolves selected ISO weekdays (Monday = 1 .. Sunday = 7) using effective-dated
 *   schedule history aligned with `TrackingSchedule.resolveForDate`.
 * - Generates randomized reminder slots strictly inside the resolved local-time
 *   window with guaranteed `>= minSpacingMinutes` real-time spacing, clamping the
 *   count safely on narrow windows without dropping into invalid schedules.
 * - Reuses persisted daily slots whenever `(dateKey, scheduleRevision, timeZoneId,
 *   configSignature)` matches so repeated planning, syncs, restarts, or reboots
 *   never re-roll the day's schedule.
 * - Suppresses remaining reminders for a date only on an authoritative completion
 *   snapshot matching both the active owner and that local date with `completed = true`.
 * - Skips past reminder slots without bursting missed alerts.
 * - Handles DST spring-forward gaps and fall-back overlaps using JDK
 *   [GregorianCalendar] and [TimeZone] APIs compatible with all Android API levels.
 */
object WorkoutReminderPlanner {
    private const val ONE_MINUTE_MS = 60_000L
    private const val ONE_HOUR_MS = 3_600_000L
    private const val ONE_DAY_MS = 86_400_000L
    private const val MAX_LOOKAHEAD_DAYS = 370
    const val DEFAULT_LATE_GRACE_WINDOW_MS = 15 * ONE_MINUTE_MS
    const val DEFAULT_EARLY_TOLERANCE_MS = ONE_MINUTE_MS

    private val UTC_TIME_ZONE: TimeZone = TimeZone.getTimeZone("UTC")

    private data class LocalDate(
        val year: Int,
        val month: Int,
        val day: Int,
    ) {
        fun toDateKey(): String = WorkoutIdentifiers.formatLocalDate(year, month, day)

        fun isoWeekday(): Int {
            val cal = GregorianCalendar(UTC_TIME_ZONE, Locale.ROOT).apply {
                isLenient = false
                clear()
                set(year, month - 1, day, 12, 0, 0)
                set(Calendar.MILLISECOND, 0)
            }
            return WorkoutIdentifiers.toIsoWeekday(cal.get(Calendar.DAY_OF_WEEK))
        }
    }

    private data class ResolvedDayWindow(
        val startEpochMs: Long,
        val endEpochMs: Long,
        val isEntirelySkippedByDst: Boolean,
    )

    private data class DaySlotBundle(
        val slots: WorkoutPersistedDailySlots,
        val didRegenerate: Boolean,
    )

    fun plan(input: WorkoutReminderPlanInput): WorkoutReminderPlanDecision {
        val timeZone = input.timeZone
        val timeZoneId = timeZone.id
        val today = localDateAt(input.nowEpochMs, timeZone)
        val todayDateKey = today.toDateKey()
        val settings = input.settings

        val normalizedOwner = WorkoutIdentifiers.normalizeOwnerUuid(input.activeOwnerUserId)
        if (normalizedOwner == null) {
            return WorkoutReminderPlanDecision(
                status = WorkoutPlanStatus.SUPPRESSED,
                reason = WorkoutPlanReason.NO_ACTIVE_OWNER,
                nextTriggerEpochMs = null,
                nextTriggerDateKey = null,
                currentLocalDateKey = todayDateKey,
                timeZoneId = timeZoneId,
                scheduleRevision = settings.scheduleRevision,
                isTodayScheduled = false,
                isCompletedToday = false,
                isPastTodayWindow = false,
                todaySlotsEpochMs = emptyList(),
                dailySlotsToPersist = null,
                didRegenerateDailySlots = false,
            )
        }

        if (!settings.validate().isValid) {
            return WorkoutReminderPlanDecision(
                status = WorkoutPlanStatus.SUPPRESSED,
                reason = WorkoutPlanReason.INVALID_SETTINGS,
                nextTriggerEpochMs = null,
                nextTriggerDateKey = null,
                currentLocalDateKey = todayDateKey,
                timeZoneId = timeZoneId,
                scheduleRevision = settings.scheduleRevision,
                isTodayScheduled = false,
                isCompletedToday = false,
                isPastTodayWindow = false,
                todaySlotsEpochMs = emptyList(),
                dailySlotsToPersist = null,
                didRegenerateDailySlots = false,
            )
        }

        val isTodayScheduled = settings.isDateScheduled(todayDateKey, today.isoWeekday())
        val isCompletedToday =
            input.completionSnapshot?.isAuthoritativeFor(normalizedOwner, todayDateKey) == true
        val todayWindow = resolveDayWindow(today, settings, timeZone)
        val isPastTodayWindow = input.nowEpochMs >= todayWindow.endEpochMs

        if (!settings.masterEnabled) {
            return WorkoutReminderPlanDecision(
                status = WorkoutPlanStatus.SUPPRESSED,
                reason = WorkoutPlanReason.REMINDERS_DISABLED,
                nextTriggerEpochMs = null,
                nextTriggerDateKey = null,
                currentLocalDateKey = todayDateKey,
                timeZoneId = timeZoneId,
                scheduleRevision = settings.scheduleRevision,
                isTodayScheduled = isTodayScheduled,
                isCompletedToday = isCompletedToday,
                isPastTodayWindow = isPastTodayWindow,
                todaySlotsEpochMs = emptyList(),
                dailySlotsToPersist = null,
                didRegenerateDailySlots = false,
            )
        }

        var todaySlots: List<Long> = emptyList()
        if (isTodayScheduled && !isCompletedToday) {
            val todayBundle = obtainOrGenerateDailySlots(
                date = today,
                dateKey = todayDateKey,
                settings = settings,
                timeZone = timeZone,
                window = todayWindow,
                persistedDailySlots = input.persistedDailySlots,
                random = input.random,
            )
            todaySlots = todayBundle.slots.slotEpochMsList
            val nextTodaySlot = todaySlots.firstOrNull { slotEpochMs ->
                slotEpochMs > input.nowEpochMs &&
                    (input.lastFiredSlotEpochMs == null || slotEpochMs > input.lastFiredSlotEpochMs)
            }
            if (nextTodaySlot != null) {
                return WorkoutReminderPlanDecision(
                    status = WorkoutPlanStatus.SCHEDULED,
                    reason = WorkoutPlanReason.SLOT_TODAY,
                    nextTriggerEpochMs = nextTodaySlot,
                    nextTriggerDateKey = todayDateKey,
                    currentLocalDateKey = todayDateKey,
                    timeZoneId = timeZoneId,
                    scheduleRevision = settings.scheduleRevision,
                    isTodayScheduled = true,
                    isCompletedToday = false,
                    isPastTodayWindow = isPastTodayWindow,
                    todaySlotsEpochMs = todaySlots,
                    dailySlotsToPersist = todayBundle.slots,
                    didRegenerateDailySlots = todayBundle.didRegenerate,
                )
            }
        }

        // Advance to the next scheduled weekday with at least one valid future slot.
        var sawAnyScheduledFutureDay = false
        for (dayOffset in 1..MAX_LOOKAHEAD_DAYS) {
            val candidateDate = addCalendarDays(today, dayOffset)
            val candidateDateKey = candidateDate.toDateKey()
            if (!settings.isDateScheduled(candidateDateKey, candidateDate.isoWeekday())) {
                continue
            }
            val isCandidateCompleted =
                input.completionSnapshot?.isAuthoritativeFor(normalizedOwner, candidateDateKey) == true
            if (isCandidateCompleted) {
                continue
            }
            sawAnyScheduledFutureDay = true
            val candidateWindow = resolveDayWindow(candidateDate, settings, timeZone)
            val candidateBundle = obtainOrGenerateDailySlots(
                date = candidateDate,
                dateKey = candidateDateKey,
                settings = settings,
                timeZone = timeZone,
                window = candidateWindow,
                persistedDailySlots = input.persistedDailySlots,
                random = input.random,
            )
            val firstSlot = candidateBundle.slots.slotEpochMsList.firstOrNull { slotEpochMs ->
                slotEpochMs > input.nowEpochMs &&
                    (input.lastFiredSlotEpochMs == null || slotEpochMs > input.lastFiredSlotEpochMs)
            }
            if (firstSlot != null) {
                return WorkoutReminderPlanDecision(
                    status = WorkoutPlanStatus.SCHEDULED,
                    reason = WorkoutPlanReason.NEXT_SELECTED_DAY,
                    nextTriggerEpochMs = firstSlot,
                    nextTriggerDateKey = candidateDateKey,
                    currentLocalDateKey = todayDateKey,
                    timeZoneId = timeZoneId,
                    scheduleRevision = settings.scheduleRevision,
                    isTodayScheduled = isTodayScheduled,
                    isCompletedToday = isCompletedToday,
                    isPastTodayWindow = isPastTodayWindow,
                    todaySlotsEpochMs = todaySlots,
                    dailySlotsToPersist = candidateBundle.slots,
                    didRegenerateDailySlots = candidateBundle.didRegenerate,
                )
            }
        }

        val fallbackReason = when {
            isCompletedToday -> WorkoutPlanReason.COMPLETED_TODAY
            !isTodayScheduled && !sawAnyScheduledFutureDay -> WorkoutPlanReason.NO_SELECTED_WEEKDAYS
            else -> WorkoutPlanReason.NO_VALID_SLOTS_IN_WINDOW
        }
        return WorkoutReminderPlanDecision(
            status = WorkoutPlanStatus.SUPPRESSED,
            reason = fallbackReason,
            nextTriggerEpochMs = null,
            nextTriggerDateKey = null,
            currentLocalDateKey = todayDateKey,
            timeZoneId = timeZoneId,
            scheduleRevision = settings.scheduleRevision,
            isTodayScheduled = isTodayScheduled,
            isCompletedToday = isCompletedToday,
            isPastTodayWindow = isPastTodayWindow,
            todaySlotsEpochMs = todaySlots,
            dailySlotsToPersist = null,
            didRegenerateDailySlots = false,
        )
    }

    /**
     * Validates a fired trigger against active owner, schedule revision, weekday
     * selection, completion snapshot, window bounds, duplicate marker, and expiry
     * grace window. Always returns the refreshed next plan so callers can advance
     * without bursting missed alerts.
     */
    fun evaluateTrigger(input: WorkoutTriggerEvaluationInput): WorkoutTriggerDecision {
        val activeOwner = WorkoutIdentifiers.normalizeOwnerUuid(input.activeOwnerUserId)
        val expectedOwner = WorkoutIdentifiers.normalizeOwnerUuid(input.expectedOwnerUserId)
        val normalizedScheduledDate = WorkoutIdentifiers.normalizeIsoDate(input.scheduledDateKey)

        val outcome = when {
            activeOwner == null -> WorkoutTriggerOutcome.SUPPRESS_NO_ACTIVE_OWNER
            expectedOwner == null || expectedOwner != activeOwner ->
                WorkoutTriggerOutcome.SUPPRESS_OWNER_MISMATCH
            !input.settings.validate().isValid -> WorkoutTriggerOutcome.SUPPRESS_INVALID_SETTINGS
            !input.settings.masterEnabled -> WorkoutTriggerOutcome.SUPPRESS_DISABLED
            input.expectedRevision != input.settings.scheduleRevision ->
                WorkoutTriggerOutcome.SUPPRESS_STALE_REVISION
            normalizedScheduledDate == null -> WorkoutTriggerOutcome.SUPPRESS_OUTSIDE_WINDOW
            else -> evaluateScheduledSlotOutcome(
                activeOwner = activeOwner,
                scheduledDateKey = normalizedScheduledDate,
                input = input,
            )
        }

        val shouldDeliver = outcome == WorkoutTriggerOutcome.DELIVER
        val effectiveLastFired = if (shouldDeliver) {
            maxOf(input.lastFiredSlotEpochMs ?: 0L, input.scheduledSlotEpochMs)
        } else {
            input.lastFiredSlotEpochMs
        }
        val effectiveLastFiredDate = if (shouldDeliver) {
            normalizedScheduledDate
        } else {
            input.lastFiredDateKey
        }
        val nextPlan = plan(
            WorkoutReminderPlanInput(
                activeOwnerUserId = input.activeOwnerUserId,
                settings = input.settings,
                nowEpochMs = input.nowEpochMs,
                timeZone = input.timeZone,
                persistedDailySlots = input.persistedDailySlots,
                completionSnapshot = input.completionSnapshot,
                lastFiredSlotEpochMs = effectiveLastFired,
                lastFiredDateKey = effectiveLastFiredDate,
                random = input.random,
            ),
        )
        return WorkoutTriggerDecision(
            outcome = outcome,
            shouldDeliver = shouldDeliver,
            nextPlan = nextPlan,
        )
    }

    /**
     * Generates sorted, randomized reminder instants within [window] for [settings]
     * using uniform slack allocation across the feasible simplex:
     *
     * `effectiveCount = min(remindersPerDay, (elapsedSpanMinutes / minSpacing) + 1)`
     * `slack = elapsedSpanMinutes - (effectiveCount - 1) * minSpacing`
     * `slot[i] = windowStart + (sortedOffset[i] + i * minSpacing) * 60_000`
     *
     * This runs in O(N log N) without rejection loops, guarantees strict
     * `>= minSpacingMinutes` real-time spacing, never leaves `[window.startEpochMs,
     * window.endEpochMs]`, and safely clamps narrow windows to a valid slot count.
     */
    internal fun generateRandomizedSlots(
        settings: WorkoutReminderSettings,
        window: ResolvedDayWindow,
        random: Random,
    ): List<Long> {
        if (window.isEntirelySkippedByDst || window.endEpochMs < window.startEpochMs) {
            return emptyList()
        }
        val elapsedSpanMinutes =
            ((window.endEpochMs - window.startEpochMs) / ONE_MINUTE_MS).toInt().coerceAtLeast(0)
        val maxPossible = WorkoutReminderSettings.maxSlotsForWindow(
            windowDurationMinutes = elapsedSpanMinutes,
            minSpacingMinutes = settings.minSpacingMinutes,
        )
        val count = minOf(settings.remindersPerDay, maxPossible)
        if (count <= 0) return emptyList()

        val requiredSpacingMinutes = (count - 1) * settings.minSpacingMinutes
        val slackMinutes = (elapsedSpanMinutes - requiredSpacingMinutes).coerceAtLeast(0)
        val offsets = IntArray(count) {
            if (slackMinutes == 0) 0 else random.nextInt(slackMinutes + 1)
        }
        offsets.sort()

        val minSpacingMs = settings.minSpacingMinutes * ONE_MINUTE_MS
        val slots = ArrayList<Long>(count)
        for (i in 0 until count) {
            val offsetMinutes = offsets[i] + i * settings.minSpacingMinutes
            val slotEpochMs = (window.startEpochMs + offsetMinutes * ONE_MINUTE_MS)
                .coerceIn(window.startEpochMs, window.endEpochMs)
            if (slots.isEmpty() || slotEpochMs - slots.last() >= minSpacingMs) {
                slots.add(slotEpochMs)
            }
        }
        return slots
    }

    private fun evaluateScheduledSlotOutcome(
        activeOwner: String,
        scheduledDateKey: String,
        input: WorkoutTriggerEvaluationInput,
    ): WorkoutTriggerOutcome {
        val scheduledDate = parseLocalDate(scheduledDateKey)
            ?: return WorkoutTriggerOutcome.SUPPRESS_OUTSIDE_WINDOW
        if (!input.settings.isDateScheduled(scheduledDateKey, scheduledDate.isoWeekday())) {
            return WorkoutTriggerOutcome.SUPPRESS_NOT_SCHEDULED_DAY
        }
        if (input.completionSnapshot?.isAuthoritativeFor(activeOwner, scheduledDateKey) == true) {
            return WorkoutTriggerOutcome.SUPPRESS_COMPLETED_TODAY
        }
        if (
            input.lastFiredSlotEpochMs != null &&
            input.scheduledSlotEpochMs <= input.lastFiredSlotEpochMs
        ) {
            return WorkoutTriggerOutcome.SUPPRESS_DUPLICATE_SLOT
        }
        val window = resolveDayWindow(scheduledDate, input.settings, input.timeZone)
        if (
            window.isEntirelySkippedByDst ||
            input.scheduledSlotEpochMs < window.startEpochMs ||
            input.scheduledSlotEpochMs > window.endEpochMs
        ) {
            return WorkoutTriggerOutcome.SUPPRESS_OUTSIDE_WINDOW
        }
        if (input.nowEpochMs < input.scheduledSlotEpochMs - input.earlyToleranceMs) {
            return WorkoutTriggerOutcome.SUPPRESS_OUTSIDE_WINDOW
        }
        if (input.nowEpochMs > input.scheduledSlotEpochMs + input.lateGraceWindowMs) {
            return WorkoutTriggerOutcome.SUPPRESS_EXPIRED_SLOT
        }
        return WorkoutTriggerOutcome.DELIVER
    }

    private fun obtainOrGenerateDailySlots(
        date: LocalDate,
        dateKey: String,
        settings: WorkoutReminderSettings,
        timeZone: TimeZone,
        window: ResolvedDayWindow,
        persistedDailySlots: WorkoutPersistedDailySlots?,
        random: Random,
    ): DaySlotBundle {
        val signature = settings.effectiveConfigSignature(dateKey, timeZone.id)
        if (
            persistedDailySlots != null &&
            persistedDailySlots.matches(
                dateKey = dateKey,
                scheduleRevision = settings.scheduleRevision,
                timeZoneId = timeZone.id,
                configSignature = signature,
            )
        ) {
            return DaySlotBundle(slots = persistedDailySlots, didRegenerate = false)
        }
        val generated = generateRandomizedSlots(settings = settings, window = window, random = random)
        val persisted = WorkoutPersistedDailySlots(
            dateKey = dateKey,
            scheduleRevision = settings.scheduleRevision,
            timeZoneId = timeZone.id,
            slotEpochMsList = generated,
            configSignature = signature,
        )
        return DaySlotBundle(slots = persisted, didRegenerate = true)
    }

    private fun resolveDayWindow(
        date: LocalDate,
        settings: WorkoutReminderSettings,
        timeZone: TimeZone,
    ): ResolvedDayWindow {
        val exactStart = resolveWallClockTimeToEpochMsOrNull(date, settings.startMinuteOfDay, timeZone)
        val exactEnd = resolveWallClockTimeToEpochMsOrNull(date, settings.endMinuteOfDay, timeZone)
        val startMs = exactStart ?: resolveLocalTimeToEpochMs(date, settings.startMinuteOfDay, timeZone)
        val endMs = exactEnd ?: resolveLocalTimeToEpochMs(date, settings.endMinuteOfDay, timeZone)
        val skippedEntirely = exactStart == null && exactEnd == null && startMs == endMs
        return ResolvedDayWindow(
            startEpochMs = startMs,
            endEpochMs = maxOf(startMs, endMs),
            isEntirelySkippedByDst = skippedEntirely,
        )
    }

    private fun parseLocalDate(dateKey: String): LocalDate? {
        val normalized = WorkoutIdentifiers.normalizeIsoDate(dateKey) ?: return null
        val parts = normalized.split('-')
        return LocalDate(
            year = parts[0].toInt(),
            month = parts[1].toInt(),
            day = parts[2].toInt(),
        )
    }

    private fun localDateAt(epochMs: Long, timeZone: TimeZone): LocalDate {
        val cal = GregorianCalendar(timeZone, Locale.ROOT).apply {
            timeInMillis = epochMs
        }
        return LocalDate(
            year = cal.get(Calendar.YEAR),
            month = cal.get(Calendar.MONTH) + 1,
            day = cal.get(Calendar.DAY_OF_MONTH),
        )
    }

    private fun addCalendarDays(date: LocalDate, days: Int): LocalDate {
        val utc = GregorianCalendar(UTC_TIME_ZONE, Locale.ROOT).apply {
            clear()
            set(date.year, date.month - 1, date.day, 12, 0, 0)
            set(Calendar.MILLISECOND, 0)
            add(Calendar.DAY_OF_MONTH, days)
        }
        return LocalDate(
            year = utc.get(Calendar.YEAR),
            month = utc.get(Calendar.MONTH) + 1,
            day = utc.get(Calendar.DAY_OF_MONTH),
        )
    }

    /**
     * Resolves a local wall-clock `(date, minuteOfDay)` boundary in [timeZone]
     * to UTC epoch milliseconds across all Android API levels:
     * - Normal local time -> exact instant.
     * - DST spring-forward gap -> post-gap transition instant.
     * - DST fall-back overlap -> earlier (first) occurrence.
     */
    private fun resolveLocalTimeToEpochMs(
        date: LocalDate,
        minuteOfDay: Int,
        timeZone: TimeZone,
    ): Long {
        resolveWallClockTimeToEpochMsOrNull(date, minuteOfDay, timeZone)?.let { return it }
        val hour = minuteOfDay / 60
        val minute = minuteOfDay % 60
        val cal = GregorianCalendar(timeZone, Locale.ROOT).apply {
            isLenient = true
            clear()
            set(date.year, date.month - 1, date.day, hour, minute, 0)
            set(Calendar.MILLISECOND, 0)
        }
        return findSpringForwardTransitionMs(cal.timeInMillis, timeZone)
    }

    private fun resolveWallClockTimeToEpochMsOrNull(
        date: LocalDate,
        minuteOfDay: Int,
        timeZone: TimeZone,
    ): Long? {
        val hour = minuteOfDay / 60
        val minute = minuteOfDay % 60
        val cal = GregorianCalendar(timeZone, Locale.ROOT).apply {
            isLenient = true
            clear()
            set(date.year, date.month - 1, date.day, hour, minute, 0)
            set(Calendar.MILLISECOND, 0)
        }
        val candidateMs = cal.timeInMillis
        val matchesWallClock =
            cal.get(Calendar.YEAR) == date.year &&
                (cal.get(Calendar.MONTH) + 1) == date.month &&
                cal.get(Calendar.DAY_OF_MONTH) == date.day &&
                cal.get(Calendar.HOUR_OF_DAY) == hour &&
                cal.get(Calendar.MINUTE) == minute
        if (!matchesWallClock) return null

        val dstProbeShiftMs = timeZone.dstSavings.takeIf { it > 0 }?.toLong() ?: ONE_HOUR_MS
        val earlierCandidateMs = candidateMs - dstProbeShiftMs
        if (matchesWallTime(earlierCandidateMs, date, hour, minute, timeZone)) {
            return earlierCandidateMs
        }
        val oneHourEarlierMs = candidateMs - ONE_HOUR_MS
        if (
            dstProbeShiftMs != ONE_HOUR_MS &&
            matchesWallTime(oneHourEarlierMs, date, hour, minute, timeZone)
        ) {
            return oneHourEarlierMs
        }
        return candidateMs
    }

    private fun matchesWallTime(
        epochMs: Long,
        date: LocalDate,
        hour: Int,
        minute: Int,
        timeZone: TimeZone,
    ): Boolean {
        val probe = GregorianCalendar(timeZone, Locale.ROOT).apply {
            timeInMillis = epochMs
        }
        return probe.get(Calendar.YEAR) == date.year &&
            (probe.get(Calendar.MONTH) + 1) == date.month &&
            probe.get(Calendar.DAY_OF_MONTH) == date.day &&
            probe.get(Calendar.HOUR_OF_DAY) == hour &&
            probe.get(Calendar.MINUTE) == minute
    }

    private fun findSpringForwardTransitionMs(
        candidateMs: Long,
        timeZone: TimeZone,
    ): Long {
        val highOffset = timeZone.getOffset(candidateMs)
        val lookbackMs = (timeZone.dstSavings.takeIf { it > 0 }?.toLong() ?: ONE_HOUR_MS) * 4L
        var lo = candidateMs - lookbackMs
        var hi = candidateMs
        if (timeZone.getOffset(lo) >= highOffset) {
            lo = candidateMs - ONE_DAY_MS
            if (timeZone.getOffset(lo) >= highOffset) {
                return candidateMs
            }
        }
        while (lo + 1L < hi) {
            val mid = lo + (hi - lo) / 2L
            if (timeZone.getOffset(mid) >= highOffset) {
                hi = mid
            } else {
                lo = mid
            }
        }
        return hi
    }
}
