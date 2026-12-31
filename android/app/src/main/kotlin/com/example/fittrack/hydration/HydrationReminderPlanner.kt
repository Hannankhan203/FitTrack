package com.example.fittrack.hydration

import java.util.Calendar
import java.util.GregorianCalendar
import java.util.Locale
import java.util.TimeZone

enum class HydrationTriggerKind(val id: String) {
    REGULAR("regular"),
    SNOOZE("snooze");

    companion object {
        fun fromId(raw: String?): HydrationTriggerKind? {
            val normalized = raw?.trim()?.lowercase(Locale.ROOT) ?: return null
            return entries.firstOrNull { it.id == normalized }
        }
    }
}

enum class HydrationPlanStatus(val id: String) {
    SCHEDULED_REGULAR("scheduled_regular"),
    SCHEDULED_SNOOZE("scheduled_snooze"),
    SUPPRESSED("suppressed"),
}

enum class HydrationPlanReason(val id: String) {
    REGULAR_SLOT_IN_WINDOW("regular_slot_in_window"),
    NEXT_WINDOW_START("next_window_start"),
    SNOOZE_ACTIVE("snooze_active"),
    NEXT_DAY_AFTER_GOAL_REACHED("next_day_after_goal_reached"),
    NO_ACTIVE_OWNER("no_active_owner"),
    REMINDERS_DISABLED("reminders_disabled"),
}

enum class HydrationTriggerOutcome(val id: String) {
    DELIVER("deliver"),
    SUPPRESS_NO_ACTIVE_OWNER("suppress_no_active_owner"),
    SUPPRESS_OWNER_MISMATCH("suppress_owner_mismatch"),
    SUPPRESS_DISABLED("suppress_disabled"),
    SUPPRESS_STALE_REVISION("suppress_stale_revision"),
    SUPPRESS_GOAL_REACHED("suppress_goal_reached"),
    SUPPRESS_OUTSIDE_ACTIVE_WINDOW("suppress_outside_active_window"),
    SUPPRESS_SNOOZE_ACTIVE("suppress_snooze_active"),
    SUPPRESS_DUPLICATE_SLOT("suppress_duplicate_slot"),
}

enum class HydrationSnoozeRejectionReason(val id: String) {
    NO_ACTIVE_OWNER("no_active_owner"),
    REMINDERS_DISABLED("reminders_disabled"),
    DAILY_GOAL_REACHED("daily_goal_reached"),
    OUTSIDE_ACTIVE_WINDOW("outside_active_window"),
}

data class HydrationReminderPlanInput(
    val activeOwnerUserId: String?,
    val settings: HydrationReminderSettings,
    val nowEpochMs: Long,
    val timeZone: TimeZone,
    val hydrationSnapshot: HydrationDailySnapshot? = null,
    val snoozeUntilEpochMs: Long? = null,
)

data class HydrationReminderPlanDecision(
    val status: HydrationPlanStatus,
    val reason: HydrationPlanReason,
    val shouldScheduleAlarm: Boolean,
    val nextTriggerEpochMs: Long?,
    val nextTriggerKind: HydrationTriggerKind?,
    val scheduleRevision: Long,
    val currentLocalDateKey: String,
    val isInsideActiveWindow: Boolean,
    val isDailyGoalPaused: Boolean,
    val shouldClearSnooze: Boolean,
    val nextRegularSlotEpochMs: Long?,
    val activeWindowStartEpochMs: Long?,
    val activeWindowEndEpochMs: Long?,
)

data class HydrationTriggerEvaluationInput(
    val activeOwnerUserId: String?,
    val expectedOwnerUserId: String? = null,
    val settings: HydrationReminderSettings,
    val expectedScheduleRevision: Long = settings.scheduleRevision,
    val triggerKind: HydrationTriggerKind = HydrationTriggerKind.REGULAR,
    val nowEpochMs: Long,
    val timeZone: TimeZone,
    val hydrationSnapshot: HydrationDailySnapshot? = null,
    val snoozeUntilEpochMs: Long? = null,
    val lastFiredSlotEpochMs: Long? = null,
)

data class HydrationTriggerDecision(
    val outcome: HydrationTriggerOutcome,
    val shouldDeliverNotification: Boolean,
    val firedSlotEpochMs: Long?,
    val consumedSnooze: Boolean,
    val nextPlan: HydrationReminderPlanDecision,
)

data class HydrationSnoozeRequest(
    val activeOwnerUserId: String?,
    val settings: HydrationReminderSettings,
    val nowEpochMs: Long,
    val duration: HydrationSnoozeDuration,
    val timeZone: TimeZone,
    val hydrationSnapshot: HydrationDailySnapshot? = null,
)

sealed class HydrationSnoozeDecision {
    abstract val nextPlan: HydrationReminderPlanDecision

    data class Accepted(
        val snoozeUntilEpochMs: Long,
        override val nextPlan: HydrationReminderPlanDecision,
    ) : HydrationSnoozeDecision()

    data class Rejected(
        val reason: HydrationSnoozeRejectionReason,
        override val nextPlan: HydrationReminderPlanDecision,
    ) : HydrationSnoozeDecision()
}

enum class HydrationOverdueAlarmDisposition(val id: String) {
    PRESERVE("preserve"),
    NOT_OVERDUE("not_overdue"),
    INVALID_NO_ACTIVE_OWNER("invalid_no_active_owner"),
    INVALID_OWNER_MISMATCH("invalid_owner_mismatch"),
    INVALID_DISABLED("invalid_disabled"),
    INVALID_STALE_REVISION("invalid_stale_revision"),
    INVALID_GOAL_REACHED("invalid_goal_reached"),
    INVALID_OUTSIDE_ACTIVE_WINDOW("invalid_outside_active_window"),
    INVALID_SNOOZE_ACTIVE("invalid_snooze_active"),
    INVALID_ALREADY_HANDLED("invalid_already_handled"),
}

data class HydrationOverdueAlarmEvaluationInput(
    val activeOwnerUserId: String?,
    val pendingOwnerUserId: String?,
    val settings: HydrationReminderSettings,
    val pendingScheduleRevision: Long?,
    val pendingTriggerKind: HydrationTriggerKind?,
    val pendingTriggerEpochMs: Long?,
    val nowEpochMs: Long,
    val timeZone: TimeZone,
    val hydrationSnapshot: HydrationDailySnapshot? = null,
    val snoozeUntilEpochMs: Long? = null,
    val lastFiredSlotEpochMs: Long? = null,
    val lastAttemptedSlotEpochMs: Long? = null,
)

data class HydrationOverdueAlarmDecision(
    val disposition: HydrationOverdueAlarmDisposition,
    val shouldPreserve: Boolean,
)

/**
 * Pure-Kotlin, deterministic scheduling and evaluation engine for FitTrack's
 * smart hydration reminders.
 *
 * Overnight / Full-day window interpretation:
 * - Bounded schedules (`windowDurationMinutes < MINUTES_PER_DAY - 1`, such as
 *   `08:00 -> 21:00` or `22:00 -> 06:00`) enforce explicit quiet hours and treat
 *   the active window as `[startEpochMs, endEpochMs]` inclusively.
 * - Continuous full-day schedules (`windowDurationMinutes == MINUTES_PER_DAY - 1`,
 *   such as `12:01 AM -> 12:00 AM` where equal start/end times are rejected by
 *   validation) leave only a nominal 1-minute wraparound seam. Active-window
 *   membership therefore spans the half-open cycle
 *   `[dayStartEpochMs, nextDayStartEpochMs)` so late alarms around midnight are
 *   not suppressed and snoozes can cross midnight, while regular reminder slots
 *   remain anchored to `dayStart + k * interval` up to the nominal window end
 *   (e.g. `00:01, 00:31, ..., 23:31`, then next day `00:01`) without generating
 *   duplicate midnight slots.
 *
 * Uses injectable `nowEpochMs` and [TimeZone] so all active-window, interval,
 * DST spring-forward/fall-back, timezone-change, goal-pause, and snooze
 * calculations remain completely independent of Android framework APIs and
 * machine defaults.
 */
object HydrationReminderPlanner {

    fun isContinuousFullDayWindow(settings: HydrationReminderSettings): Boolean =
        settings.windowDurationMinutes == HydrationReminderSettings.MINUTES_PER_DAY - 1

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

    private data class ResolvedWindow(
        val anchorDate: LocalDate,
        val startEpochMs: Long,
        val endEpochMs: Long,
        val membershipEndExclusiveEpochMs: Long?,
        val slotsEpochMs: List<Long>,
    ) {
        val effectiveWindowEndEpochMs: Long
            get() = membershipEndExclusiveEpochMs ?: endEpochMs

        fun contains(epochMs: Long): Boolean =
            if (membershipEndExclusiveEpochMs != null) {
                epochMs >= startEpochMs && epochMs < membershipEndExclusiveEpochMs
            } else {
                epochMs in startEpochMs..endEpochMs
            }
    }

    fun plan(input: HydrationReminderPlanInput): HydrationReminderPlanDecision {
        val currentLocalDate = localDateAt(input.nowEpochMs, input.timeZone)
        val currentDateKey = currentLocalDate.formatIso()
        val normalizedOwner = HydrationIdentifiers.normalizeOwnerUuid(input.activeOwnerUserId)

        if (normalizedOwner == null) {
            return HydrationReminderPlanDecision(
                status = HydrationPlanStatus.SUPPRESSED,
                reason = HydrationPlanReason.NO_ACTIVE_OWNER,
                shouldScheduleAlarm = false,
                nextTriggerEpochMs = null,
                nextTriggerKind = null,
                scheduleRevision = input.settings.scheduleRevision,
                currentLocalDateKey = currentDateKey,
                isInsideActiveWindow = false,
                isDailyGoalPaused = false,
                shouldClearSnooze = input.snoozeUntilEpochMs != null,
                nextRegularSlotEpochMs = null,
                activeWindowStartEpochMs = null,
                activeWindowEndEpochMs = null,
            )
        }

        if (!input.settings.enabled) {
            return HydrationReminderPlanDecision(
                status = HydrationPlanStatus.SUPPRESSED,
                reason = HydrationPlanReason.REMINDERS_DISABLED,
                shouldScheduleAlarm = false,
                nextTriggerEpochMs = null,
                nextTriggerKind = null,
                scheduleRevision = input.settings.scheduleRevision,
                currentLocalDateKey = currentDateKey,
                isInsideActiveWindow = false,
                isDailyGoalPaused = false,
                shouldClearSnooze = input.snoozeUntilEpochMs != null,
                nextRegularSlotEpochMs = null,
                activeWindowStartEpochMs = null,
                activeWindowEndEpochMs = null,
            )
        }

        val windows = candidateWindows(
            referenceDate = currentLocalDate,
            settings = input.settings,
            timeZone = input.timeZone,
        )
        val activeWindow = windows.firstOrNull { it.contains(input.nowEpochMs) }
        val isGoalPaused = input.settings.pauseWhenDailyGoalReached &&
            (input.hydrationSnapshot?.isGoalReachedForDate(currentDateKey) == true)

        val nextRegularSlot = findNextRegularSlot(
            windows = windows,
            nowEpochMs = input.nowEpochMs,
            timeZone = input.timeZone,
            excludedDateKey = if (isGoalPaused) currentDateKey else null,
            minAllowedEpochMs = input.nowEpochMs + 1L,
        )

        val isContinuousFullDay = isContinuousFullDayWindow(input.settings)
        val rawSnooze = input.snoozeUntilEpochMs
        if (rawSnooze != null) {
            val snoozeInFuture = rawSnooze > input.nowEpochMs
            val snoozeWindow = if (snoozeInFuture) {
                windows.firstOrNull { it.contains(rawSnooze) }
            } else {
                null
            }
            val snoozeDateKey = localDateAt(rawSnooze, input.timeZone).formatIso()
            val snoozeBlockedByGoal = isGoalPaused && snoozeDateKey == currentDateKey
            val snoozeSameOrCurrentWindow = snoozeWindow != null &&
                (activeWindow == null ||
                    isContinuousFullDay ||
                    snoozeWindow.startEpochMs == activeWindow.startEpochMs)

            if (snoozeInFuture &&
                snoozeWindow != null &&
                !snoozeBlockedByGoal &&
                snoozeSameOrCurrentWindow
            ) {
                val nextRegularAfterSnooze = findNextRegularSlot(
                    windows = windows,
                    nowEpochMs = rawSnooze,
                    timeZone = input.timeZone,
                    excludedDateKey = if (isGoalPaused) currentDateKey else null,
                    minAllowedEpochMs = rawSnooze + 1L,
                )
                return HydrationReminderPlanDecision(
                    status = HydrationPlanStatus.SCHEDULED_SNOOZE,
                    reason = HydrationPlanReason.SNOOZE_ACTIVE,
                    shouldScheduleAlarm = true,
                    nextTriggerEpochMs = rawSnooze,
                    nextTriggerKind = HydrationTriggerKind.SNOOZE,
                    scheduleRevision = input.settings.scheduleRevision,
                    currentLocalDateKey = currentDateKey,
                    isInsideActiveWindow = activeWindow != null,
                    isDailyGoalPaused = isGoalPaused,
                    shouldClearSnooze = false,
                    nextRegularSlotEpochMs = nextRegularAfterSnooze,
                    activeWindowStartEpochMs = activeWindow?.startEpochMs,
                    activeWindowEndEpochMs = activeWindow?.effectiveWindowEndEpochMs,
                )
            }
        }

        val reason = when {
            isGoalPaused -> HydrationPlanReason.NEXT_DAY_AFTER_GOAL_REACHED
            activeWindow != null && nextRegularSlot != null &&
                (isContinuousFullDay || activeWindow.contains(nextRegularSlot)) ->
                HydrationPlanReason.REGULAR_SLOT_IN_WINDOW
            else -> HydrationPlanReason.NEXT_WINDOW_START
        }

        return HydrationReminderPlanDecision(
            status = HydrationPlanStatus.SCHEDULED_REGULAR,
            reason = reason,
            shouldScheduleAlarm = nextRegularSlot != null,
            nextTriggerEpochMs = nextRegularSlot,
            nextTriggerKind = if (nextRegularSlot != null) HydrationTriggerKind.REGULAR else null,
            scheduleRevision = input.settings.scheduleRevision,
            currentLocalDateKey = currentDateKey,
            isInsideActiveWindow = activeWindow != null,
            isDailyGoalPaused = isGoalPaused,
            shouldClearSnooze = rawSnooze != null,
            nextRegularSlotEpochMs = nextRegularSlot,
            activeWindowStartEpochMs = activeWindow?.startEpochMs,
            activeWindowEndEpochMs = activeWindow?.effectiveWindowEndEpochMs,
        )
    }

    fun evaluateTrigger(input: HydrationTriggerEvaluationInput): HydrationTriggerDecision {
        val currentLocalDate = localDateAt(input.nowEpochMs, input.timeZone)
        val currentDateKey = currentLocalDate.formatIso()
        val normalizedActiveOwner = HydrationIdentifiers.normalizeOwnerUuid(input.activeOwnerUserId)
        val normalizedExpectedOwner = if (input.expectedOwnerUserId != null) {
            HydrationIdentifiers.normalizeOwnerUuid(input.expectedOwnerUserId)
        } else {
            null
        }

        fun suppress(
            outcome: HydrationTriggerOutcome,
            snoozeForNextPlan: Long? = input.snoozeUntilEpochMs,
        ): HydrationTriggerDecision {
            val nextPlan = plan(
                HydrationReminderPlanInput(
                    activeOwnerUserId = normalizedActiveOwner,
                    settings = input.settings,
                    nowEpochMs = input.nowEpochMs,
                    timeZone = input.timeZone,
                    hydrationSnapshot = input.hydrationSnapshot,
                    snoozeUntilEpochMs = snoozeForNextPlan,
                ),
            )
            return HydrationTriggerDecision(
                outcome = outcome,
                shouldDeliverNotification = false,
                firedSlotEpochMs = null,
                consumedSnooze = false,
                nextPlan = nextPlan,
            )
        }

        if (normalizedActiveOwner == null) {
            return suppress(HydrationTriggerOutcome.SUPPRESS_NO_ACTIVE_OWNER, snoozeForNextPlan = null)
        }

        if (input.expectedOwnerUserId != null &&
            (normalizedExpectedOwner == null || normalizedExpectedOwner != normalizedActiveOwner)
        ) {
            return suppress(HydrationTriggerOutcome.SUPPRESS_OWNER_MISMATCH)
        }

        if (!input.settings.enabled) {
            return suppress(HydrationTriggerOutcome.SUPPRESS_DISABLED, snoozeForNextPlan = null)
        }

        if (input.expectedScheduleRevision != input.settings.scheduleRevision) {
            return suppress(HydrationTriggerOutcome.SUPPRESS_STALE_REVISION)
        }

        val isGoalPaused = input.settings.pauseWhenDailyGoalReached &&
            (input.hydrationSnapshot?.isGoalReachedForDate(currentDateKey) == true)
        if (isGoalPaused) {
            return suppress(HydrationTriggerOutcome.SUPPRESS_GOAL_REACHED, snoozeForNextPlan = null)
        }

        val windows = candidateWindows(
            referenceDate = currentLocalDate,
            settings = input.settings,
            timeZone = input.timeZone,
        )
        val activeWindow = windows.firstOrNull { it.contains(input.nowEpochMs) }
            ?: return suppress(
                HydrationTriggerOutcome.SUPPRESS_OUTSIDE_ACTIVE_WINDOW,
                snoozeForNextPlan = null,
            )

        val activeSnooze = input.snoozeUntilEpochMs
        val isContinuousFullDay = isContinuousFullDayWindow(input.settings)
        val snoozeBlocksRegular = activeSnooze != null &&
            activeSnooze > input.nowEpochMs &&
            (activeWindow.contains(activeSnooze) ||
                (isContinuousFullDay && windows.any { it.contains(activeSnooze) }))
        if (input.triggerKind == HydrationTriggerKind.REGULAR && snoozeBlocksRegular) {
            return suppress(HydrationTriggerOutcome.SUPPRESS_SNOOZE_ACTIVE)
        }

        val firedSlot = if (input.triggerKind == HydrationTriggerKind.REGULAR) {
            val matchedSlot = activeWindow.slotsEpochMs.lastOrNull { it <= input.nowEpochMs }
            if (matchedSlot != null &&
                input.lastFiredSlotEpochMs != null &&
                input.lastFiredSlotEpochMs >= matchedSlot
            ) {
                return suppress(
                    HydrationTriggerOutcome.SUPPRESS_DUPLICATE_SLOT,
                    snoozeForNextPlan = null,
                )
            }
            matchedSlot ?: input.nowEpochMs
        } else {
            input.nowEpochMs
        }

        val nextPlan = plan(
            HydrationReminderPlanInput(
                activeOwnerUserId = normalizedActiveOwner,
                settings = input.settings,
                nowEpochMs = input.nowEpochMs,
                timeZone = input.timeZone,
                hydrationSnapshot = input.hydrationSnapshot,
                snoozeUntilEpochMs = null,
            ),
        )

        return HydrationTriggerDecision(
            outcome = HydrationTriggerOutcome.DELIVER,
            shouldDeliverNotification = true,
            firedSlotEpochMs = firedSlot,
            consumedSnooze = input.triggerKind == HydrationTriggerKind.SNOOZE ||
                (activeSnooze != null && activeSnooze <= input.nowEpochMs),
            nextPlan = nextPlan,
        )
    }

    fun computeSnooze(request: HydrationSnoozeRequest): HydrationSnoozeDecision {
        val normalizedOwner = HydrationIdentifiers.normalizeOwnerUuid(request.activeOwnerUserId)
        val currentLocalDate = localDateAt(request.nowEpochMs, request.timeZone)
        val currentDateKey = currentLocalDate.formatIso()

        fun reject(reason: HydrationSnoozeRejectionReason): HydrationSnoozeDecision.Rejected {
            val fallbackPlan = plan(
                HydrationReminderPlanInput(
                    activeOwnerUserId = normalizedOwner,
                    settings = request.settings,
                    nowEpochMs = request.nowEpochMs,
                    timeZone = request.timeZone,
                    hydrationSnapshot = request.hydrationSnapshot,
                    snoozeUntilEpochMs = null,
                ),
            )
            return HydrationSnoozeDecision.Rejected(
                reason = reason,
                nextPlan = fallbackPlan,
            )
        }

        if (normalizedOwner == null) {
            return reject(HydrationSnoozeRejectionReason.NO_ACTIVE_OWNER)
        }

        if (!request.settings.enabled) {
            return reject(HydrationSnoozeRejectionReason.REMINDERS_DISABLED)
        }

        val isGoalPausedNow = request.settings.pauseWhenDailyGoalReached &&
            (request.hydrationSnapshot?.isGoalReachedForDate(currentDateKey) == true)
        if (isGoalPausedNow) {
            return reject(HydrationSnoozeRejectionReason.DAILY_GOAL_REACHED)
        }

        val snoozeTargetMs = request.nowEpochMs + request.duration.durationMs
        val windows = candidateWindows(
            referenceDate = currentLocalDate,
            settings = request.settings,
            timeZone = request.timeZone,
        )
        val currentWindow = windows.firstOrNull { it.contains(request.nowEpochMs) }
            ?: return reject(HydrationSnoozeRejectionReason.OUTSIDE_ACTIVE_WINDOW)

        val snoozeInValidWindow = if (isContinuousFullDayWindow(request.settings)) {
            windows.any { it.contains(snoozeTargetMs) }
        } else {
            currentWindow.contains(snoozeTargetMs)
        }
        if (!snoozeInValidWindow) {
            return reject(HydrationSnoozeRejectionReason.OUTSIDE_ACTIVE_WINDOW)
        }

        val snoozeDateKey = localDateAt(snoozeTargetMs, request.timeZone).formatIso()
        if (request.settings.pauseWhenDailyGoalReached &&
            (request.hydrationSnapshot?.isGoalReachedForDate(snoozeDateKey) == true)
        ) {
            return reject(HydrationSnoozeRejectionReason.DAILY_GOAL_REACHED)
        }

        val acceptedPlan = plan(
            HydrationReminderPlanInput(
                activeOwnerUserId = normalizedOwner,
                settings = request.settings,
                nowEpochMs = request.nowEpochMs,
                timeZone = request.timeZone,
                hydrationSnapshot = request.hydrationSnapshot,
                snoozeUntilEpochMs = snoozeTargetMs,
            ),
        )
        return HydrationSnoozeDecision.Accepted(
            snoozeUntilEpochMs = snoozeTargetMs,
            nextPlan = acceptedPlan,
        )
    }

    /**
     * Determines whether an overdue (`pendingTriggerEpochMs <= nowEpochMs`) pending
     * alarm registration is still eligible for delayed Android delivery and must
     * be preserved rather than cancelled during routine synchronization.
     */
    fun evaluateOverduePendingAlarm(
        input: HydrationOverdueAlarmEvaluationInput,
    ): HydrationOverdueAlarmDecision {
        fun reject(disposition: HydrationOverdueAlarmDisposition): HydrationOverdueAlarmDecision =
            HydrationOverdueAlarmDecision(
                disposition = disposition,
                shouldPreserve = false,
            )

        val normalizedActiveOwner = HydrationIdentifiers.normalizeOwnerUuid(input.activeOwnerUserId)
            ?: return reject(HydrationOverdueAlarmDisposition.INVALID_NO_ACTIVE_OWNER)

        val normalizedPendingOwner = HydrationIdentifiers.normalizeOwnerUuid(input.pendingOwnerUserId)
        if (normalizedPendingOwner == null || normalizedPendingOwner != normalizedActiveOwner) {
            return reject(HydrationOverdueAlarmDisposition.INVALID_OWNER_MISMATCH)
        }

        if (!input.settings.enabled) {
            return reject(HydrationOverdueAlarmDisposition.INVALID_DISABLED)
        }

        val pendingTriggerMs = input.pendingTriggerEpochMs
        if (pendingTriggerMs == null || pendingTriggerMs <= 0L || pendingTriggerMs > input.nowEpochMs) {
            return reject(HydrationOverdueAlarmDisposition.NOT_OVERDUE)
        }

        val pendingKind = input.pendingTriggerKind
        if (input.pendingScheduleRevision == null ||
            input.pendingScheduleRevision != input.settings.scheduleRevision ||
            pendingKind == null
        ) {
            return reject(HydrationOverdueAlarmDisposition.INVALID_STALE_REVISION)
        }

        val currentLocalDate = localDateAt(input.nowEpochMs, input.timeZone)
        val currentDateKey = currentLocalDate.formatIso()
        val isGoalPaused = input.settings.pauseWhenDailyGoalReached &&
            (input.hydrationSnapshot?.isGoalReachedForDate(currentDateKey) == true)
        if (isGoalPaused) {
            return reject(HydrationOverdueAlarmDisposition.INVALID_GOAL_REACHED)
        }

        val windows = candidateWindows(
            referenceDate = currentLocalDate,
            settings = input.settings,
            timeZone = input.timeZone,
        )
        val activeWindowIndex = windows.indexOfFirst { it.contains(input.nowEpochMs) }
        if (activeWindowIndex < 0) {
            return reject(HydrationOverdueAlarmDisposition.INVALID_OUTSIDE_ACTIVE_WINDOW)
        }
        val activeWindow = windows[activeWindowIndex]
        val isContinuousFullDay = isContinuousFullDayWindow(input.settings)

        val belongsToCurrentWindow = when {
            activeWindow.contains(pendingTriggerMs) -> true
            isContinuousFullDay && activeWindowIndex > 0 -> {
                val previousWindow = windows[activeWindowIndex - 1]
                previousWindow.contains(pendingTriggerMs) &&
                    pendingTriggerMs == previousWindow.slotsEpochMs.lastOrNull()
            }
            else -> false
        }
        if (!belongsToCurrentWindow) {
            return reject(HydrationOverdueAlarmDisposition.INVALID_OUTSIDE_ACTIVE_WINDOW)
        }

        val activeSnooze = input.snoozeUntilEpochMs
        val snoozeBlocksRegular = activeSnooze != null &&
            activeSnooze > input.nowEpochMs &&
            (activeWindow.contains(activeSnooze) ||
                (isContinuousFullDay && windows.any { it.contains(activeSnooze) }))
        if (pendingKind == HydrationTriggerKind.REGULAR && snoozeBlocksRegular) {
            return reject(HydrationOverdueAlarmDisposition.INVALID_SNOOZE_ACTIVE)
        }
        if (pendingKind == HydrationTriggerKind.SNOOZE &&
            (activeSnooze == null || activeSnooze != pendingTriggerMs)
        ) {
            return reject(HydrationOverdueAlarmDisposition.INVALID_SNOOZE_ACTIVE)
        }

        val effectiveHandledEpochMs = listOfNotNull(
            input.lastFiredSlotEpochMs,
            input.lastAttemptedSlotEpochMs,
        ).maxOrNull()
        if (effectiveHandledEpochMs != null) {
            if (effectiveHandledEpochMs >= pendingTriggerMs) {
                return reject(HydrationOverdueAlarmDisposition.INVALID_ALREADY_HANDLED)
            }
            if (pendingKind == HydrationTriggerKind.REGULAR) {
                val matchedSlotForNow = activeWindow.slotsEpochMs.lastOrNull { it <= input.nowEpochMs }
                if (matchedSlotForNow != null && effectiveHandledEpochMs >= matchedSlotForNow) {
                    return reject(HydrationOverdueAlarmDisposition.INVALID_ALREADY_HANDLED)
                }
            }
        }

        return HydrationOverdueAlarmDecision(
            disposition = HydrationOverdueAlarmDisposition.PRESERVE,
            shouldPreserve = true,
        )
    }

    /**
     * Generates all regular reminder slots (in UTC epoch milliseconds) for the
     * active window whose local start falls on [anchorDateString] (`yyyy-MM-dd`).
     * Useful for both internal scheduling and deterministic verification.
     */
    fun computeWindowSlotsEpochMs(
        anchorDateKey: String,
        settings: HydrationReminderSettings,
        timeZone: TimeZone,
    ): List<Long> {
        val normalized = HydrationIdentifiers.normalizeIsoDate(anchorDateKey)
            ?: throw IllegalArgumentException("Invalid ISO date: $anchorDateKey")
        val parts = normalized.split("-")
        val anchorDate = LocalDate(
            year = parts[0].toInt(),
            month = parts[1].toInt(),
            day = parts[2].toInt(),
        )
        return buildWindow(anchorDate, settings, timeZone).slotsEpochMs
    }

    fun formatLocalDateKey(epochMs: Long, timeZone: TimeZone): String =
        localDateAt(epochMs, timeZone).formatIso()

    private fun findNextRegularSlot(
        windows: List<ResolvedWindow>,
        nowEpochMs: Long,
        timeZone: TimeZone,
        excludedDateKey: String?,
        minAllowedEpochMs: Long,
    ): Long? {
        for (window in windows) {
            for (slotMs in window.slotsEpochMs) {
                if (slotMs < minAllowedEpochMs || slotMs <= nowEpochMs) {
                    continue
                }
                if (excludedDateKey != null &&
                    localDateAt(slotMs, timeZone).formatIso() == excludedDateKey
                ) {
                    continue
                }
                return slotMs
            }
        }
        return null
    }

    private fun candidateWindows(
        referenceDate: LocalDate,
        settings: HydrationReminderSettings,
        timeZone: TimeZone,
    ): List<ResolvedWindow> = listOf(
        buildWindow(addCalendarDays(referenceDate, -1), settings, timeZone),
        buildWindow(referenceDate, settings, timeZone),
        buildWindow(addCalendarDays(referenceDate, 1), settings, timeZone),
        buildWindow(addCalendarDays(referenceDate, 2), settings, timeZone),
    )

    private fun buildWindow(
        anchorDate: LocalDate,
        settings: HydrationReminderSettings,
        timeZone: TimeZone,
    ): ResolvedWindow {
        val startEpochMs = resolveLocalTimeToEpochMs(
            date = anchorDate,
            minuteOfDay = settings.startMinuteOfDay,
            timeZone = timeZone,
        )
        val endDate = if (settings.crossesMidnight) {
            addCalendarDays(anchorDate, 1)
        } else {
            anchorDate
        }
        val endEpochMs = resolveLocalTimeToEpochMs(
            date = endDate,
            minuteOfDay = settings.endMinuteOfDay,
            timeZone = timeZone,
        )
        val membershipEndExclusiveEpochMs = if (isContinuousFullDayWindow(settings)) {
            val nextStartEpochMs = resolveLocalTimeToEpochMs(
                date = addCalendarDays(anchorDate, 1),
                minuteOfDay = settings.startMinuteOfDay,
                timeZone = timeZone,
            )
            maxOf(endEpochMs, nextStartEpochMs)
        } else {
            null
        }

        val slots = ArrayList<Long>()
        val durationMin = settings.windowDurationMinutes
        var offsetMin = 0
        while (offsetMin <= durationMin) {
            val totalMinutes = settings.startMinuteOfDay + offsetMin
            val dayOffset = totalMinutes / HydrationReminderSettings.MINUTES_PER_DAY
            val minuteInDay = totalMinutes % HydrationReminderSettings.MINUTES_PER_DAY
            val slotDate = addCalendarDays(anchorDate, dayOffset)
            val slotEpochMs = resolveWallClockTimeToEpochMsOrNull(
                date = slotDate,
                minuteOfDay = minuteInDay,
                timeZone = timeZone,
            )
            if (slotEpochMs != null &&
                slotEpochMs in startEpochMs..endEpochMs &&
                (slots.isEmpty() || slotEpochMs > slots.last())
            ) {
                slots.add(slotEpochMs)
            }
            offsetMin += settings.intervalMinutes
        }

        return ResolvedWindow(
            anchorDate = anchorDate,
            startEpochMs = startEpochMs,
            endEpochMs = endEpochMs,
            membershipEndExclusiveEpochMs = membershipEndExclusiveEpochMs,
            slotsEpochMs = slots,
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
     * Resolves a local wall-clock `(date, minuteOfDay)` window boundary in
     * [timeZone] to UTC epoch milliseconds across all Android API levels:
     * - Normal local time -> exact instant.
     * - DST spring-forward gap (non-existent wall time) -> exact post-gap
     *   transition boundary instant, keeping boundary ordering monotonic.
     * - DST fall-back overlap (repeated wall time) -> earlier (first) occurrence
     *   so windows never duplicate.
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

    /**
     * Resolves an existing local wall-clock `(date, minuteOfDay)` slot in
     * [timeZone], returning `null` when that wall-clock time does not exist on
     * a DST spring-forward day (so skipped-hour grid times like 02:01/02:31
     * are omitted cleanly instead of piling onto 03:00), and preferring the
     * earlier occurrence on DST fall-back overlaps.
     */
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

        // Handle fall-back overlap: prefer the earlier occurrence if probing
        // back by the zone's DST/offset shift reproduces the exact same local wall time.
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
