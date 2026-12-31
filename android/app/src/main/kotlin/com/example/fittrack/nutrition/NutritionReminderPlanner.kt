package com.example.fittrack.nutrition

import java.util.Calendar
import java.util.GregorianCalendar
import java.util.Locale
import java.util.TimeZone

enum class NutritionPlanReason(val id: String) {
    SCHEDULED_TODAY("scheduled_today"),
    SCHEDULED_TOMORROW("scheduled_tomorrow"),
    NO_ACTIVE_OWNER("no_active_owner"),
    MASTER_DISABLED("master_disabled"),
    MEAL_DISABLED("meal_disabled"),
}

enum class NutritionTriggerOutcome(val id: String) {
    DELIVER("deliver"),
    SUPPRESS_NO_ACTIVE_OWNER("suppress_no_active_owner"),
    SUPPRESS_OWNER_MISMATCH("suppress_owner_mismatch"),
    SUPPRESS_MASTER_DISABLED("suppress_master_disabled"),
    SUPPRESS_MEAL_DISABLED("suppress_meal_disabled"),
    SUPPRESS_STALE_REVISION("suppress_stale_revision"),
    SUPPRESS_DUPLICATE_DAY("suppress_duplicate_day"),
}

data class NutritionMealPlanInput(
    val activeOwnerUserId: String?,
    val masterEnabled: Boolean,
    val config: NutritionMealReminderConfig,
    val scheduleRevision: Long,
    val nowEpochMs: Long,
    val timeZone: TimeZone,
    val lastFiredDateKey: String? = null,
)

data class NutritionMealPlanDecision(
    val meal: NutritionMealType,
    val shouldScheduleAlarm: Boolean,
    val reason: NutritionPlanReason,
    val nextTriggerEpochMs: Long?,
    val nextTriggerDateKey: String?,
    val currentLocalDateKey: String,
    val scheduleRevision: Long,
)

data class NutritionSchedulePlan(
    val currentLocalDateKey: String,
    val decisions: Map<NutritionMealType, NutritionMealPlanDecision>,
) {
    fun decisionFor(meal: NutritionMealType): NutritionMealPlanDecision =
        decisions.getValue(meal)

    val scheduledMeals: List<NutritionMealPlanDecision>
        get() = decisions.values.filter { it.shouldScheduleAlarm }
}

data class NutritionTriggerEvaluationInput(
    val activeOwnerUserId: String?,
    val expectedOwnerUserId: String?,
    val settings: NutritionReminderSettings,
    val meal: NutritionMealType,
    val expectedScheduleRevision: Long,
    val nowEpochMs: Long,
    val timeZone: TimeZone,
    val lastFiredDateKey: String? = null,
)

data class NutritionTriggerDecision(
    val meal: NutritionMealType,
    val outcome: NutritionTriggerOutcome,
    val shouldDeliverNotification: Boolean,
    val firedDateKey: String?,
    val nextPlan: NutritionMealPlanDecision,
)

/**
 * Pure-Kotlin, deterministic daily occurrence planner for FitTrack's Nutrition
 * Meal Reminders.
 *
 * Guarantees:
 * - Independent calculation for each meal (`breakfast`, `lunch`, `dinner`, `snacks`).
 * - Strictly future one-shot wall-clock occurrences (never schedules a past time
 *   or repeats today if already fired on the current local calendar date).
 * - DST-safe wall-clock resolution aligned with `HydrationReminderPlanner`:
 *   - Spring-forward gap (non-existent wall time) resolves to the exact post-gap
 *     transition boundary.
 *   - Fall-back overlap (repeated wall time) resolves to the earlier (first)
 *     occurrence so reminders never fire twice on a fall-back day.
 * - Zero Android framework dependencies; testable with injectable time & [TimeZone].
 */
object NutritionReminderPlanner {

    private data class LocalDate(
        val year: Int,
        val month: Int,
        val day: Int,
    ) {
        fun formatIso(): String = String.format(
            Locale.ROOT,
            "%04d-%02d-%02d",
            year,
            month,
            day,
        )
    }

    fun planMeal(input: NutritionMealPlanInput): NutritionMealPlanDecision {
        val currentLocalDate = localDateAt(input.nowEpochMs, input.timeZone)
        val currentDateKey = currentLocalDate.formatIso()
        val normalizedOwner = NutritionIdentifiers.normalizeOwnerUuid(input.activeOwnerUserId)

        if (normalizedOwner == null) {
            return NutritionMealPlanDecision(
                meal = input.config.meal,
                shouldScheduleAlarm = false,
                reason = NutritionPlanReason.NO_ACTIVE_OWNER,
                nextTriggerEpochMs = null,
                nextTriggerDateKey = null,
                currentLocalDateKey = currentDateKey,
                scheduleRevision = input.scheduleRevision,
            )
        }

        if (!input.masterEnabled) {
            return NutritionMealPlanDecision(
                meal = input.config.meal,
                shouldScheduleAlarm = false,
                reason = NutritionPlanReason.MASTER_DISABLED,
                nextTriggerEpochMs = null,
                nextTriggerDateKey = null,
                currentLocalDateKey = currentDateKey,
                scheduleRevision = input.scheduleRevision,
            )
        }

        if (!input.config.enabled) {
            return NutritionMealPlanDecision(
                meal = input.config.meal,
                shouldScheduleAlarm = false,
                reason = NutritionPlanReason.MEAL_DISABLED,
                nextTriggerEpochMs = null,
                nextTriggerDateKey = null,
                currentLocalDateKey = currentDateKey,
                scheduleRevision = input.scheduleRevision,
            )
        }

        val normalizedLastFiredDate = NutritionIdentifiers.normalizeIsoDate(input.lastFiredDateKey)
        val alreadyFiredToday = normalizedLastFiredDate == currentDateKey

        val todayTriggerMs = resolveLocalTimeToEpochMs(
            date = currentLocalDate,
            minuteOfDay = input.config.minuteOfDay,
            timeZone = input.timeZone,
        )
        if (!alreadyFiredToday && todayTriggerMs > input.nowEpochMs) {
            return NutritionMealPlanDecision(
                meal = input.config.meal,
                shouldScheduleAlarm = true,
                reason = NutritionPlanReason.SCHEDULED_TODAY,
                nextTriggerEpochMs = todayTriggerMs,
                nextTriggerDateKey = currentDateKey,
                currentLocalDateKey = currentDateKey,
                scheduleRevision = input.scheduleRevision,
            )
        }

        val tomorrowDate = addCalendarDays(currentLocalDate, 1)
        val tomorrowDateKey = tomorrowDate.formatIso()
        val tomorrowTriggerMs = resolveLocalTimeToEpochMs(
            date = tomorrowDate,
            minuteOfDay = input.config.minuteOfDay,
            timeZone = input.timeZone,
        )
        return NutritionMealPlanDecision(
            meal = input.config.meal,
            shouldScheduleAlarm = true,
            reason = NutritionPlanReason.SCHEDULED_TOMORROW,
            nextTriggerEpochMs = tomorrowTriggerMs,
            nextTriggerDateKey = tomorrowDateKey,
            currentLocalDateKey = currentDateKey,
            scheduleRevision = input.scheduleRevision,
        )
    }

    fun planAll(
        activeOwnerUserId: String?,
        settings: NutritionReminderSettings,
        mealRuntimeStates: Map<NutritionMealType, NutritionMealRuntimeState>,
        nowEpochMs: Long,
        timeZone: TimeZone,
    ): NutritionSchedulePlan {
        val currentDateKey = formatLocalDateKey(nowEpochMs, timeZone)
        val decisions = linkedMapOf<NutritionMealType, NutritionMealPlanDecision>()
        for (meal in NutritionMealType.entries) {
            val runtime = mealRuntimeStates[meal]
            decisions[meal] = planMeal(
                NutritionMealPlanInput(
                    activeOwnerUserId = activeOwnerUserId,
                    masterEnabled = settings.masterEnabled,
                    config = settings.configFor(meal),
                    scheduleRevision = settings.scheduleRevision,
                    nowEpochMs = nowEpochMs,
                    timeZone = timeZone,
                    lastFiredDateKey = runtime?.lastFiredDateKey,
                ),
            )
        }
        return NutritionSchedulePlan(
            currentLocalDateKey = currentDateKey,
            decisions = decisions,
        )
    }

    fun evaluateTrigger(input: NutritionTriggerEvaluationInput): NutritionTriggerDecision {
        val normalizedActiveOwner = NutritionIdentifiers.normalizeOwnerUuid(input.activeOwnerUserId)
        val normalizedExpectedOwner = NutritionIdentifiers.normalizeOwnerUuid(input.expectedOwnerUserId)
        val currentDateKey = formatLocalDateKey(input.nowEpochMs, input.timeZone)
        val config = input.settings.configFor(input.meal)

        fun suppress(
            outcome: NutritionTriggerOutcome,
            lastFiredDateForNextPlan: String? = input.lastFiredDateKey,
        ): NutritionTriggerDecision = NutritionTriggerDecision(
            meal = input.meal,
            outcome = outcome,
            shouldDeliverNotification = false,
            firedDateKey = null,
            nextPlan = planMeal(
                NutritionMealPlanInput(
                    activeOwnerUserId = normalizedActiveOwner,
                    masterEnabled = input.settings.masterEnabled,
                    config = config,
                    scheduleRevision = input.settings.scheduleRevision,
                    nowEpochMs = input.nowEpochMs,
                    timeZone = input.timeZone,
                    lastFiredDateKey = lastFiredDateForNextPlan,
                ),
            ),
        )

        if (normalizedActiveOwner == null) {
            return suppress(NutritionTriggerOutcome.SUPPRESS_NO_ACTIVE_OWNER)
        }
        if (normalizedExpectedOwner == null || normalizedExpectedOwner != normalizedActiveOwner) {
            return suppress(NutritionTriggerOutcome.SUPPRESS_OWNER_MISMATCH)
        }
        if (!input.settings.masterEnabled) {
            return suppress(NutritionTriggerOutcome.SUPPRESS_MASTER_DISABLED)
        }
        if (!config.enabled) {
            return suppress(NutritionTriggerOutcome.SUPPRESS_MEAL_DISABLED)
        }
        if (input.expectedScheduleRevision != input.settings.scheduleRevision) {
            return suppress(NutritionTriggerOutcome.SUPPRESS_STALE_REVISION)
        }

        val normalizedLastFiredDate = NutritionIdentifiers.normalizeIsoDate(input.lastFiredDateKey)
        if (normalizedLastFiredDate == currentDateKey) {
            return suppress(
                outcome = NutritionTriggerOutcome.SUPPRESS_DUPLICATE_DAY,
                lastFiredDateForNextPlan = currentDateKey,
            )
        }

        val nextPlan = planMeal(
            NutritionMealPlanInput(
                activeOwnerUserId = normalizedActiveOwner,
                masterEnabled = input.settings.masterEnabled,
                config = config,
                scheduleRevision = input.settings.scheduleRevision,
                nowEpochMs = input.nowEpochMs,
                timeZone = input.timeZone,
                lastFiredDateKey = currentDateKey,
            ),
        )
        return NutritionTriggerDecision(
            meal = input.meal,
            outcome = NutritionTriggerOutcome.DELIVER,
            shouldDeliverNotification = true,
            firedDateKey = currentDateKey,
            nextPlan = nextPlan,
        )
    }

    fun formatLocalDateKey(epochMs: Long, timeZone: TimeZone): String =
        localDateAt(epochMs, timeZone).formatIso()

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
     * Resolves a local wall-clock `(date, minuteOfDay)` in [timeZone] to UTC
     * epoch milliseconds:
     * - Normal local time -> exact instant.
     * - DST spring-forward gap -> exact post-gap transition boundary instant.
     * - DST fall-back overlap -> earlier (first) occurrence so alarms never duplicate.
     */
    private fun resolveLocalTimeToEpochMs(
        date: LocalDate,
        minuteOfDay: Int,
        timeZone: TimeZone,
    ): Long {
        resolveWallClockTimeToEpochMsOrNull(
            date = date,
            minuteOfDay = minuteOfDay,
            timeZone = timeZone,
        )?.let { return it }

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

        if (!matchesWallClock) {
            return null
        }

        val dstProbeShiftMs = timeZone.dstSavings.takeIf { it > 0 }?.toLong() ?: ONE_HOUR_MS
        val earlierCandidateMs = candidateMs - dstProbeShiftMs
        if (matchesWallTime(earlierCandidateMs, date, hour, minute, timeZone)) {
            return earlierCandidateMs
        }

        val oneHourEarlierMs = candidateMs - ONE_HOUR_MS
        if (dstProbeShiftMs != ONE_HOUR_MS &&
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

    private const val ONE_HOUR_MS = 3_600_000L
    private const val ONE_DAY_MS = 86_400_000L
    private val UTC_TIME_ZONE: TimeZone = TimeZone.getTimeZone("UTC")
}
