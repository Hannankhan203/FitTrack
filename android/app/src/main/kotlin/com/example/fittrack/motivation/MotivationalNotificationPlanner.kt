package com.example.fittrack.motivation

import java.util.Calendar
import java.util.GregorianCalendar
import java.util.Locale
import java.util.TimeZone
import kotlin.random.Random

enum class MotivationalPlanStatus(val id: String) {
    SCHEDULED("scheduled"),
    SUPPRESSED("suppressed"),
}

enum class MotivationalPlanReason(val id: String) {
    SLOT_TODAY("slot_today"),
    NEXT_DAY("next_day"),
    NO_ACTIVE_OWNER("no_active_owner"),
    INVALID_SETTINGS("invalid_settings"),
    NOTIFICATIONS_DISABLED("notifications_disabled"),
    NO_VALID_SLOTS_IN_WINDOW("no_valid_slots_in_window"),
}

enum class MotivationalTriggerOutcome(val id: String) {
    DELIVER("deliver"),
    SUPPRESS_NO_ACTIVE_OWNER("suppress_no_active_owner"),
    SUPPRESS_OWNER_MISMATCH("suppress_owner_mismatch"),
    SUPPRESS_INVALID_SETTINGS("suppress_invalid_settings"),
    SUPPRESS_DISABLED("suppress_disabled"),
    SUPPRESS_STALE_REVISION("suppress_stale_revision"),
    SUPPRESS_DUPLICATE_SLOT("suppress_duplicate_slot"),
    SUPPRESS_OUTSIDE_WINDOW("suppress_outside_window"),
    SUPPRESS_EXPIRED_SLOT("suppress_expired_slot"),
}

data class MotivationalNotificationPlanInput(
    val activeOwnerUserId: String?,
    val settings: MotivationalNotificationSettings,
    val nowEpochMs: Long,
    val timeZone: TimeZone = TimeZone.getDefault(),
    val persistedDailySlots: MotivationalPersistedDailySlots? = null,
    val lastFiredSlotEpochMs: Long? = null,
    val lastFiredDateKey: String? = null,
    val random: Random = Random.Default,
)

data class MotivationalNotificationPlanDecision(
    val status: MotivationalPlanStatus,
    val reason: MotivationalPlanReason,
    val nextTriggerEpochMs: Long?,
    val nextTriggerDateKey: String?,
    val currentLocalDateKey: String,
    val timeZoneId: String,
    val scheduleRevision: Long,
    val isPastTodayWindow: Boolean,
    val todaySlotsEpochMs: List<Long>,
    val dailySlotsToPersist: MotivationalPersistedDailySlots?,
    val didRegenerateDailySlots: Boolean,
) {
    val shouldScheduleAlarm: Boolean
        get() = status == MotivationalPlanStatus.SCHEDULED && nextTriggerEpochMs != null
}

data class MotivationalTriggerEvaluationInput(
    val activeOwnerUserId: String?,
    val expectedOwnerUserId: String?,
    val expectedRevision: Long,
    val scheduledSlotEpochMs: Long,
    val scheduledDateKey: String,
    val nowEpochMs: Long,
    val settings: MotivationalNotificationSettings,
    val timeZone: TimeZone = TimeZone.getDefault(),
    val persistedDailySlots: MotivationalPersistedDailySlots? = null,
    val lastFiredSlotEpochMs: Long? = null,
    val lastFiredDateKey: String? = null,
    val lateGraceWindowMs: Long = MotivationalNotificationPlanner.DEFAULT_LATE_GRACE_WINDOW_MS,
    val earlyToleranceMs: Long = MotivationalNotificationPlanner.DEFAULT_EARLY_TOLERANCE_MS,
    val random: Random = Random.Default,
)

data class MotivationalTriggerDecision(
    val outcome: MotivationalTriggerOutcome,
    val shouldDeliver: Boolean,
    val nextPlan: MotivationalNotificationPlanDecision,
)

/**
 * Pure, deterministic-when-seeded scheduling planner for Personalized Motivational
 * Notifications.
 *
 * Key guarantees:
 * - Generates sorted, randomized notification instants strictly inside the resolved
 *   same-day local window with `>= minSpacingMinutes` real elapsed-time spacing.
 * - Reuses persisted daily slots whenever `(dateKey, scheduleRevision, timeZoneId,
 *   configSignature)` matches so restarts, syncs, and process recreation never
 *   re-roll the day's remaining schedule.
 * - Skips expired slots cleanly without producing catch-up bursts.
 * - Handles DST spring-forward gaps and fall-back overlaps across all supported
 *   Android API levels using only JDK [GregorianCalendar] and [TimeZone] APIs.
 */
object MotivationalNotificationPlanner {
    private const val ONE_MINUTE_MS = 60_000L
    private const val ONE_HOUR_MS = 3_600_000L
    private const val ONE_DAY_MS = 86_400_000L
    private const val MAX_LOOKAHEAD_DAYS = 14
    const val DEFAULT_LATE_GRACE_WINDOW_MS = 15 * ONE_MINUTE_MS
    const val DEFAULT_EARLY_TOLERANCE_MS = ONE_MINUTE_MS

    private val UTC_TIME_ZONE: TimeZone = TimeZone.getTimeZone("UTC")

    private data class LocalDate(
        val year: Int,
        val month: Int,
        val day: Int,
    ) {
        fun toDateKey(): String = MotivationIdentifiers.formatLocalDate(year, month, day)
    }

    private data class ResolvedDayWindow(
        val startEpochMs: Long,
        val endEpochMs: Long,
        val isEntirelySkippedByDst: Boolean,
    )

    private data class DaySlotBundle(
        val slots: MotivationalPersistedDailySlots,
        val didRegenerate: Boolean,
    )

    fun plan(input: MotivationalNotificationPlanInput): MotivationalNotificationPlanDecision {
        val timeZone = input.timeZone
        val timeZoneId = timeZone.id
        val today = localDateAt(input.nowEpochMs, timeZone)
        val todayDateKey = today.toDateKey()
        val settings = input.settings

        val normalizedOwner = MotivationIdentifiers.normalizeOwnerUuid(input.activeOwnerUserId)
        if (normalizedOwner == null) {
            return MotivationalNotificationPlanDecision(
                status = MotivationalPlanStatus.SUPPRESSED,
                reason = MotivationalPlanReason.NO_ACTIVE_OWNER,
                nextTriggerEpochMs = null,
                nextTriggerDateKey = null,
                currentLocalDateKey = todayDateKey,
                timeZoneId = timeZoneId,
                scheduleRevision = settings.scheduleRevision,
                isPastTodayWindow = false,
                todaySlotsEpochMs = emptyList(),
                dailySlotsToPersist = null,
                didRegenerateDailySlots = false,
            )
        }

        if (!settings.validate().isValid) {
            return MotivationalNotificationPlanDecision(
                status = MotivationalPlanStatus.SUPPRESSED,
                reason = MotivationalPlanReason.INVALID_SETTINGS,
                nextTriggerEpochMs = null,
                nextTriggerDateKey = null,
                currentLocalDateKey = todayDateKey,
                timeZoneId = timeZoneId,
                scheduleRevision = settings.scheduleRevision,
                isPastTodayWindow = false,
                todaySlotsEpochMs = emptyList(),
                dailySlotsToPersist = null,
                didRegenerateDailySlots = false,
            )
        }

        val todayWindow = resolveDayWindow(today, settings, timeZone)
        val isPastTodayWindow = input.nowEpochMs >= todayWindow.endEpochMs

        if (!settings.enabled) {
            return MotivationalNotificationPlanDecision(
                status = MotivationalPlanStatus.SUPPRESSED,
                reason = MotivationalPlanReason.NOTIFICATIONS_DISABLED,
                nextTriggerEpochMs = null,
                nextTriggerDateKey = null,
                currentLocalDateKey = todayDateKey,
                timeZoneId = timeZoneId,
                scheduleRevision = settings.scheduleRevision,
                isPastTodayWindow = isPastTodayWindow,
                todaySlotsEpochMs = emptyList(),
                dailySlotsToPersist = null,
                didRegenerateDailySlots = false,
            )
        }

        val todayBundle = obtainOrGenerateDailySlots(
            dateKey = todayDateKey,
            settings = settings,
            timeZone = timeZone,
            window = todayWindow,
            persistedDailySlots = input.persistedDailySlots,
            random = input.random,
        )
        val todaySlots = todayBundle.slots.slotEpochMsList
        val nextTodaySlot = todaySlots.firstOrNull { slotEpochMs ->
            slotEpochMs > input.nowEpochMs &&
                (input.lastFiredSlotEpochMs == null || slotEpochMs > input.lastFiredSlotEpochMs)
        }
        if (nextTodaySlot != null) {
            return MotivationalNotificationPlanDecision(
                status = MotivationalPlanStatus.SCHEDULED,
                reason = MotivationalPlanReason.SLOT_TODAY,
                nextTriggerEpochMs = nextTodaySlot,
                nextTriggerDateKey = todayDateKey,
                currentLocalDateKey = todayDateKey,
                timeZoneId = timeZoneId,
                scheduleRevision = settings.scheduleRevision,
                isPastTodayWindow = isPastTodayWindow,
                todaySlotsEpochMs = todaySlots,
                dailySlotsToPersist = todayBundle.slots,
                didRegenerateDailySlots = todayBundle.didRegenerate,
            )
        }

        // Today has no remaining slots; advance to the next calendar day with a valid slot.
        for (dayOffset in 1..MAX_LOOKAHEAD_DAYS) {
            val candidateDate = addCalendarDays(today, dayOffset)
            val candidateDateKey = candidateDate.toDateKey()
            val candidateWindow = resolveDayWindow(candidateDate, settings, timeZone)
            val candidateBundle = obtainOrGenerateDailySlots(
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
                return MotivationalNotificationPlanDecision(
                    status = MotivationalPlanStatus.SCHEDULED,
                    reason = MotivationalPlanReason.NEXT_DAY,
                    nextTriggerEpochMs = firstSlot,
                    nextTriggerDateKey = candidateDateKey,
                    currentLocalDateKey = todayDateKey,
                    timeZoneId = timeZoneId,
                    scheduleRevision = settings.scheduleRevision,
                    isPastTodayWindow = isPastTodayWindow,
                    todaySlotsEpochMs = todaySlots,
                    dailySlotsToPersist = candidateBundle.slots,
                    didRegenerateDailySlots = candidateBundle.didRegenerate,
                )
            }
        }

        return MotivationalNotificationPlanDecision(
            status = MotivationalPlanStatus.SUPPRESSED,
            reason = MotivationalPlanReason.NO_VALID_SLOTS_IN_WINDOW,
            nextTriggerEpochMs = null,
            nextTriggerDateKey = null,
            currentLocalDateKey = todayDateKey,
            timeZoneId = timeZoneId,
            scheduleRevision = settings.scheduleRevision,
            isPastTodayWindow = isPastTodayWindow,
            todaySlotsEpochMs = todaySlots,
            dailySlotsToPersist = null,
            didRegenerateDailySlots = false,
        )
    }

    /**
     * Validates an incoming scheduled trigger against active owner, schedule revision,
     * duplicate-slot marker, window bounds, and expiry grace window, returning the
     * refreshed next plan so callers never burst missed slots.
     */
    fun evaluateTrigger(input: MotivationalTriggerEvaluationInput): MotivationalTriggerDecision {
        val activeOwner = MotivationIdentifiers.normalizeOwnerUuid(input.activeOwnerUserId)
        val expectedOwner = MotivationIdentifiers.normalizeOwnerUuid(input.expectedOwnerUserId)
        val normalizedScheduledDate = MotivationIdentifiers.normalizeIsoDate(input.scheduledDateKey)

        val outcome = when {
            activeOwner == null -> MotivationalTriggerOutcome.SUPPRESS_NO_ACTIVE_OWNER
            expectedOwner == null || expectedOwner != activeOwner ->
                MotivationalTriggerOutcome.SUPPRESS_OWNER_MISMATCH
            !input.settings.validate().isValid -> MotivationalTriggerOutcome.SUPPRESS_INVALID_SETTINGS
            !input.settings.enabled -> MotivationalTriggerOutcome.SUPPRESS_DISABLED
            input.expectedRevision != input.settings.scheduleRevision ->
                MotivationalTriggerOutcome.SUPPRESS_STALE_REVISION
            normalizedScheduledDate == null -> MotivationalTriggerOutcome.SUPPRESS_OUTSIDE_WINDOW
            else -> evaluateScheduledSlotOutcome(
                scheduledDateKey = normalizedScheduledDate,
                input = input,
            )
        }

        val shouldDeliver = outcome == MotivationalTriggerOutcome.DELIVER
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
            MotivationalNotificationPlanInput(
                activeOwnerUserId = input.activeOwnerUserId,
                settings = input.settings,
                nowEpochMs = input.nowEpochMs,
                timeZone = input.timeZone,
                persistedDailySlots = input.persistedDailySlots,
                lastFiredSlotEpochMs = effectiveLastFired,
                lastFiredDateKey = effectiveLastFiredDate,
                random = input.random,
            ),
        )
        return MotivationalTriggerDecision(
            outcome = outcome,
            shouldDeliver = shouldDeliver,
            nextPlan = nextPlan,
        )
    }

    /**
     * Generates sorted, randomized notification instants within [window] for [settings]
     * using uniform slack allocation across the feasible simplex:
     *
     * `effectiveCount = min(notificationsPerDay, (elapsedSpanMinutes / minSpacing) + 1)`
     * `slack = elapsedSpanMinutes - (effectiveCount - 1) * minSpacing`
     * `slot[i] = windowStart + (sortedOffset[i] + i * minSpacing) * 60_000`
     */
    private fun generateRandomizedSlots(
        settings: MotivationalNotificationSettings,
        window: ResolvedDayWindow,
        random: Random,
    ): List<Long> {
        if (window.isEntirelySkippedByDst || window.endEpochMs < window.startEpochMs) {
            return emptyList()
        }
        val elapsedSpanMinutes =
            ((window.endEpochMs - window.startEpochMs) / ONE_MINUTE_MS).toInt().coerceAtLeast(0)
        if (elapsedSpanMinutes <= 0) {
            return emptyList()
        }
        val maxPossible = MotivationalNotificationSettings.maxSlotsForWindow(
            windowDurationMinutes = elapsedSpanMinutes,
            minSpacingMinutes = settings.minSpacingMinutes,
        )
        val count = minOf(settings.notificationsPerDay, maxPossible)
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
        scheduledDateKey: String,
        input: MotivationalTriggerEvaluationInput,
    ): MotivationalTriggerOutcome {
        val scheduledDate = parseLocalDate(scheduledDateKey)
            ?: return MotivationalTriggerOutcome.SUPPRESS_OUTSIDE_WINDOW
        if (
            input.lastFiredSlotEpochMs != null &&
            input.scheduledSlotEpochMs <= input.lastFiredSlotEpochMs
        ) {
            return MotivationalTriggerOutcome.SUPPRESS_DUPLICATE_SLOT
        }
        val window = resolveDayWindow(scheduledDate, input.settings, input.timeZone)
        if (
            window.isEntirelySkippedByDst ||
            input.scheduledSlotEpochMs < window.startEpochMs ||
            input.scheduledSlotEpochMs > window.endEpochMs
        ) {
            return MotivationalTriggerOutcome.SUPPRESS_OUTSIDE_WINDOW
        }
        if (input.nowEpochMs < input.scheduledSlotEpochMs - input.earlyToleranceMs) {
            return MotivationalTriggerOutcome.SUPPRESS_OUTSIDE_WINDOW
        }
        if (input.nowEpochMs > input.scheduledSlotEpochMs + input.lateGraceWindowMs) {
            return MotivationalTriggerOutcome.SUPPRESS_EXPIRED_SLOT
        }
        return MotivationalTriggerOutcome.DELIVER
    }

    private fun obtainOrGenerateDailySlots(
        dateKey: String,
        settings: MotivationalNotificationSettings,
        timeZone: TimeZone,
        window: ResolvedDayWindow,
        persistedDailySlots: MotivationalPersistedDailySlots?,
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
        val persisted = MotivationalPersistedDailySlots(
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
        settings: MotivationalNotificationSettings,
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
        val normalized = MotivationIdentifiers.normalizeIsoDate(dateKey) ?: return null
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
