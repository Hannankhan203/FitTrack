package com.example.fittrack.hydration

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import java.util.TimeZone
import java.util.concurrent.Executor
import java.util.concurrent.ExecutorService
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

data class HydrationAlarmPayload(
    val action: String?,
    val ownerUserId: String?,
    val scheduleRevision: Long?,
    val triggerKind: HydrationTriggerKind?,
    val plannedTriggerEpochMs: Long?,
) {
    companion object {
        fun fromIntent(intent: Intent?): HydrationAlarmPayload {
            if (intent == null) {
                return HydrationAlarmPayload(
                    action = null,
                    ownerUserId = null,
                    scheduleRevision = null,
                    triggerKind = null,
                    plannedTriggerEpochMs = null,
                )
            }
            val rawRevision = intent.getLongExtra(
                HydrationReminderScheduler.EXTRA_SCHEDULE_REVISION,
                -1L,
            )
            val rawPlannedMs = intent.getLongExtra(
                HydrationReminderScheduler.EXTRA_PLANNED_TRIGGER_EPOCH_MS,
                -1L,
            )
            return HydrationAlarmPayload(
                action = intent.action,
                ownerUserId = intent.getStringExtra(HydrationReminderScheduler.EXTRA_OWNER_USER_ID),
                scheduleRevision = rawRevision.takeIf {
                    it >= HydrationReminderSettings.INITIAL_SCHEDULE_REVISION
                },
                triggerKind = HydrationTriggerKind.fromId(
                    intent.getStringExtra(HydrationReminderScheduler.EXTRA_TRIGGER_KIND),
                ),
                plannedTriggerEpochMs = rawPlannedMs.takeIf { it > 0L },
            )
        }
    }
}

data class HydrationAlarmHandlingResult(
    val handled: Boolean,
    val deliveredNotification: Boolean,
    val permissionDenied: Boolean = false,
    val outcome: HydrationTriggerOutcome? = null,
    val scheduleSyncStatus: HydrationScheduleSyncStatus? = null,
)

internal fun interface HydrationPendingResult {
    fun finish()
}

internal fun dispatchAlarmAsync(
    pendingResult: HydrationPendingResult,
    executor: Executor,
    work: () -> Unit,
    onRuntimeError: () -> Unit = {},
) {
    val finished = AtomicBoolean(false)
    val finishOnce = {
        if (finished.compareAndSet(false, true)) {
            try {
                pendingResult.finish()
            } catch (_: RuntimeException) {
                // Ignore duplicate or expired PendingResult finishes at framework boundaries.
            }
        }
    }
    try {
        executor.execute {
            try {
                work()
            } catch (_: RuntimeException) {
                try {
                    onRuntimeError()
                } catch (_: RuntimeException) {
                    // Best-effort diagnostics must never prevent PendingResult.finish().
                }
            } finally {
                finishOnce()
            }
        }
    } catch (_: RuntimeException) {
        finishOnce()
    }
}

internal class HydrationAlarmDeliveryCoordinator(
    private val store: HydrationReminderStore,
    private val scheduler: HydrationReminderScheduler,
    private val notificationManager: HydrationNotificationManager,
    private val clockMs: () -> Long = { System.currentTimeMillis() },
    private val timeZoneProvider: () -> TimeZone = { TimeZone.getDefault() },
) {
    fun handleAlarm(
        payload: HydrationAlarmPayload,
        onNotificationPosted: () -> Unit = {},
    ): HydrationAlarmHandlingResult {
        if (payload.action != HydrationReminderScheduler.ACTION_HYDRATION_ALARM) {
            return HydrationAlarmHandlingResult(
                handled = false,
                deliveredNotification = false,
            )
        }

        return HydrationReminderStore.withExecutionLock {
            handleAlarmLocked(payload, onNotificationPosted)
        }
    }

    private fun handleAlarmLocked(
        payload: HydrationAlarmPayload,
        onNotificationPosted: () -> Unit,
    ): HydrationAlarmHandlingResult {
        val activeState = store.readActiveState()
        val activeOwner = activeState.activeOwnerUserId
        val settings = activeState.settings
        if (!activeState.isSchemaSupported || !activeState.hasActiveOwner || activeOwner == null || settings == null) {
            scheduler.cancelPendingAlarmOnly()
            return HydrationAlarmHandlingResult(
                handled = true,
                deliveredNotification = false,
                outcome = HydrationTriggerOutcome.SUPPRESS_NO_ACTIVE_OWNER,
                scheduleSyncStatus = HydrationScheduleSyncStatus.CANCELLED,
            )
        }

        val nowMs = clockMs()
        val timeZone = timeZoneProvider()
        val normalizedPayloadOwner = HydrationIdentifiers.normalizeOwnerUuid(payload.ownerUserId)
        val ownerMatches = normalizedPayloadOwner != null && normalizedPayloadOwner == activeOwner

        if (payload.ownerUserId != null && !ownerMatches) {
            recordDiagnosticSafely {
                store.recordAlarmDeliveryResult(
                    ownerUserId = activeOwner,
                    recordAlarmReceived = false,
                    deliveryOutcome = HydrationDeliveryOutcome.SUPPRESSED_OWNER_MISMATCH,
                    clearErrorCategory = true,
                    eventsToAppend = buildEvents(
                        nowMs = nowMs,
                        includeAlarmReceived = false,
                        plannedSlotEpochMs = null,
                        outcome = HydrationDeliveryOutcome.SUPPRESSED_OWNER_MISMATCH,
                    ),
                )
            }
            val sync = scheduler.syncSchedule(
                nowEpochMs = nowMs,
                timeZone = timeZone,
                forceReschedule = true,
            )
            return HydrationAlarmHandlingResult(
                handled = true,
                deliveredNotification = false,
                outcome = HydrationTriggerOutcome.SUPPRESS_OWNER_MISMATCH,
                scheduleSyncStatus = sync.status,
            )
        }

        if (payload.ownerUserId == null || payload.scheduleRevision == null || payload.triggerKind == null) {
            recordDiagnosticSafely {
                store.recordAlarmDeliveryResult(
                    ownerUserId = activeOwner,
                    recordAlarmReceived = ownerMatches,
                    alarmReceivedEpochMs = nowMs,
                    alarmPlannedEpochMs = payload.plannedTriggerEpochMs,
                    clearAlarmPlanned = payload.plannedTriggerEpochMs == null,
                    deliveryOutcome = HydrationDeliveryOutcome.SUPPRESSED_STALE_REVISION,
                    clearErrorCategory = true,
                    eventsToAppend = buildEvents(
                        nowMs = nowMs,
                        includeAlarmReceived = ownerMatches,
                        plannedSlotEpochMs = payload.plannedTriggerEpochMs,
                        outcome = HydrationDeliveryOutcome.SUPPRESSED_STALE_REVISION,
                    ),
                )
            }
            val sync = scheduler.syncSchedule(
                nowEpochMs = nowMs,
                timeZone = timeZone,
                forceReschedule = true,
            )
            return HydrationAlarmHandlingResult(
                handled = true,
                deliveredNotification = false,
                outcome = HydrationTriggerOutcome.SUPPRESS_STALE_REVISION,
                scheduleSyncStatus = sync.status,
            )
        }

        val effectiveDedupSlot = listOfNotNull(
            activeState.lastFiredSlotEpochMs,
            activeState.lastAttemptedSlotEpochMs,
        ).maxOrNull()

        val rawDecision = HydrationReminderPlanner.evaluateTrigger(
            HydrationTriggerEvaluationInput(
                activeOwnerUserId = activeOwner,
                expectedOwnerUserId = payload.ownerUserId,
                settings = settings,
                expectedScheduleRevision = payload.scheduleRevision,
                triggerKind = payload.triggerKind,
                nowEpochMs = nowMs,
                timeZone = timeZone,
                hydrationSnapshot = activeState.hydrationSnapshot,
                snoozeUntilEpochMs = activeState.snoozeUntilEpochMs,
                lastFiredSlotEpochMs = effectiveDedupSlot,
            ),
        )
        val decision = if (
            rawDecision.shouldDeliverNotification &&
            payload.triggerKind == HydrationTriggerKind.SNOOZE &&
            (
                activeState.snoozeUntilEpochMs == null ||
                    (payload.plannedTriggerEpochMs != null &&
                        payload.plannedTriggerEpochMs != activeState.snoozeUntilEpochMs) ||
                    (payload.plannedTriggerEpochMs != null &&
                        effectiveDedupSlot != null &&
                        effectiveDedupSlot >= payload.plannedTriggerEpochMs)
                )
        ) {
            rawDecision.copy(
                outcome = HydrationTriggerOutcome.SUPPRESS_DUPLICATE_SLOT,
                shouldDeliverNotification = false,
                firedSlotEpochMs = null,
                consumedSnooze = false,
            )
        } else {
            rawDecision
        }

        val preservedOverdueMs = activeState.preservedOverdueTriggerEpochMs
        val preservedOverdueRev = activeState.preservedOverdueRevision
        val preservedOverdueReqCode = activeState.preservedOverdueRequestCode
        val matchesPreservedOverdue =
            preservedOverdueMs != null &&
                payload.plannedTriggerEpochMs != null &&
                payload.plannedTriggerEpochMs == preservedOverdueMs &&
                (preservedOverdueRev == null || payload.scheduleRevision == preservedOverdueRev)
        val incomingSlotMs = decision.firedSlotEpochMs ?: payload.plannedTriggerEpochMs ?: nowMs
        val supersedesPreservedOverdue =
            preservedOverdueMs != null &&
                !matchesPreservedOverdue &&
                (preservedOverdueRev == null || payload.scheduleRevision == preservedOverdueRev) &&
                incomingSlotMs >= preservedOverdueMs

        if (!decision.shouldDeliverNotification) {
            val suppressionOutcome = mapSuppressionOutcome(decision.outcome)
            val eventSlot = if (suppressionOutcome == HydrationDeliveryOutcome.SUPPRESSED_OWNER_MISMATCH) {
                null
            } else {
                payload.plannedTriggerEpochMs
            }
            val shouldClearPreservedOverdue =
                matchesPreservedOverdue ||
                    (supersedesPreservedOverdue && decision.outcome != HydrationTriggerOutcome.SUPPRESS_STALE_REVISION)
            val eventsToAppend = buildEvents(
                nowMs = nowMs,
                includeAlarmReceived = ownerMatches,
                plannedSlotEpochMs = eventSlot,
                outcome = suppressionOutcome,
            ).toMutableList()
            if (shouldClearPreservedOverdue && preservedOverdueMs != null && nowMs > 0L) {
                eventsToAppend.add(
                    HydrationDeliveryEvent(
                        eventEpochMs = nowMs,
                        plannedSlotEpochMs = preservedOverdueMs,
                        outcome = HydrationDeliveryOutcome.OVERDUE_ALARM_SUPERSEDED,
                        errorCategory = null,
                    ),
                )
            }
            recordDiagnosticSafely {
                store.recordAlarmDeliveryResult(
                    ownerUserId = activeOwner,
                    recordAlarmReceived = ownerMatches,
                    alarmReceivedEpochMs = nowMs,
                    alarmPlannedEpochMs = payload.plannedTriggerEpochMs,
                    clearAlarmPlanned = payload.plannedTriggerEpochMs == null,
                    deliveryOutcome = suppressionOutcome,
                    clearErrorCategory = true,
                    clearPreservedOverdue = shouldClearPreservedOverdue,
                    eventsToAppend = eventsToAppend,
                )
            }
            if (matchesPreservedOverdue &&
                preservedOverdueReqCode != null &&
                preservedOverdueReqCode != activeState.nextPlannedRequestCode
            ) {
                scheduler.cancelAlarmSlotOnly(preservedOverdueReqCode)
            }
            val futureAlreadyScheduledInSeparateSlot =
                matchesPreservedOverdue &&
                    activeState.nextPlannedRequestCode != null &&
                    activeState.nextPlannedRequestCode != preservedOverdueReqCode &&
                    decision.nextPlan.shouldScheduleAlarm &&
                    decision.nextPlan.nextTriggerEpochMs != null &&
                    decision.nextPlan.nextTriggerEpochMs == activeState.nextPlannedTriggerEpochMs &&
                    decision.nextPlan.scheduleRevision == activeState.lastScheduledRevision &&
                    decision.nextPlan.nextTriggerKind?.id == activeState.lastScheduledTriggerKind
            val syncResult = when (decision.outcome) {
                HydrationTriggerOutcome.SUPPRESS_OWNER_MISMATCH ->
                    scheduler.syncSchedule(
                        nowEpochMs = nowMs,
                        timeZone = timeZone,
                        forceReschedule = true,
                    )
                HydrationTriggerOutcome.SUPPRESS_STALE_REVISION ->
                    scheduler.applyPlan(
                        ownerUserId = activeOwner,
                        plan = decision.nextPlan,
                        nowEpochMs = nowMs,
                        timeZone = timeZone,
                        forceReschedule = false,
                    )
                else ->
                    scheduler.applyPlan(
                        ownerUserId = activeOwner,
                        plan = decision.nextPlan,
                        nowEpochMs = nowMs,
                        timeZone = timeZone,
                        forceReschedule = !futureAlreadyScheduledInSeparateSlot,
                    )
            }
            return HydrationAlarmHandlingResult(
                handled = true,
                deliveredNotification = false,
                outcome = decision.outcome,
                scheduleSyncStatus = syncResult.status,
            )
        }

        // Authoritative original scheduled slot from the alarm Intent payload.
        // Fall back to decision.firedSlotEpochMs only when the payload omits a valid timestamp.
        val scheduledSlotEpochMs = payload.plannedTriggerEpochMs?.takeIf { it > 0L }
            ?: decision.firedSlotEpochMs?.takeIf { it > 0L }
        val presentation = HydrationNotificationPresentationSpec.fromSnapshot(
            todayDateKey = decision.nextPlan.currentLocalDateKey,
            snapshot = activeState.hydrationSnapshot,
            scheduledEpochMs = scheduledSlotEpochMs,
            timeZone = timeZone,
        )
        val postResult = try {
            notificationManager.showReminder(
                ownerUserId = activeOwner,
                scheduleRevision = settings.scheduleRevision,
                presentation = presentation,
            )
        } catch (_: RuntimeException) {
            HydrationNotificationPostResult(
                posted = false,
                permissionDenied = false,
                errorCategory = HydrationDiagnosticErrorCategory.RUNTIME_EXCEPTION,
                postedAtEpochMs = null,
            )
        }

        val eventSlot = scheduledSlotEpochMs
        val shouldClearPreservedOverdue = matchesPreservedOverdue || supersedesPreservedOverdue

        if (postResult.posted) {
            onNotificationPosted()
            val postedAtEpochMs = postResult.postedAtEpochMs?.takeIf { it > 0L } ?: nowMs
            val eventsToAppend = buildEvents(
                nowMs = nowMs,
                includeAlarmReceived = ownerMatches,
                plannedSlotEpochMs = eventSlot,
                outcome = HydrationDeliveryOutcome.NOTIFICATION_POSTED,
                outcomeEventEpochMs = postedAtEpochMs,
            ).toMutableList()
            if (matchesPreservedOverdue && postedAtEpochMs > 0L) {
                eventsToAppend.add(
                    HydrationDeliveryEvent(
                        eventEpochMs = postedAtEpochMs,
                        plannedSlotEpochMs = eventSlot,
                        outcome = HydrationDeliveryOutcome.OVERDUE_ALARM_CAUGHT_UP,
                        errorCategory = null,
                    ),
                )
            } else if (supersedesPreservedOverdue && preservedOverdueMs != null && postedAtEpochMs > 0L) {
                eventsToAppend.add(
                    HydrationDeliveryEvent(
                        eventEpochMs = postedAtEpochMs,
                        plannedSlotEpochMs = preservedOverdueMs,
                        outcome = HydrationDeliveryOutcome.OVERDUE_ALARM_SUPERSEDED,
                        errorCategory = null,
                    ),
                )
            }
            var postResultRecorded = false
            try {
                val diagnosticResult = store.recordAlarmDeliveryResult(
                    ownerUserId = activeOwner,
                    recordAlarmReceived = ownerMatches,
                    alarmReceivedEpochMs = nowMs,
                    alarmPlannedEpochMs = payload.plannedTriggerEpochMs,
                    clearAlarmPlanned = payload.plannedTriggerEpochMs == null,
                    lastDeliveryAttemptEpochMs = postedAtEpochMs,
                    clearSnooze = decision.consumedSnooze,
                    lastFiredSlotEpochMs = decision.firedSlotEpochMs,
                    clearLastAttemptedSlot = true,
                    deliveryOutcome = HydrationDeliveryOutcome.NOTIFICATION_POSTED,
                    lastNotificationPostedEpochMs = postedAtEpochMs,
                    clearErrorCategory = true,
                    clearPreservedOverdue = shouldClearPreservedOverdue,
                    eventsToAppend = eventsToAppend,
                )
                postResultRecorded = diagnosticResult.succeeded
            } catch (_: RuntimeException) {
                postResultRecorded = false
            }
            if (!postResultRecorded) {
                // NotificationManager.notify() already succeeded; never allow a
                // subsequent storage/diagnostic failure to classify it as
                // NOTIFICATION_POST_FAILED or abort next-slot scheduling.
                recordDiagnosticSafely {
                    store.updateScheduleRuntimeState(
                        ownerUserId = activeOwner,
                        clearSnooze = decision.consumedSnooze,
                        lastFiredSlotEpochMs = decision.firedSlotEpochMs,
                        clearLastAttemptedSlot = true,
                        clearPreservedOverdue = shouldClearPreservedOverdue,
                    )
                }
                recordDiagnosticSafely {
                    store.updateDeliveryDiagnostics(
                        ownerUserId = activeOwner,
                        outcome = HydrationDeliveryOutcome.NOTIFICATION_POSTED,
                        lastNotificationPostedEpochMs = postedAtEpochMs,
                        lastDeliveryAttemptEpochMs = postedAtEpochMs,
                        errorCategory = HydrationDiagnosticErrorCategory.RECEIVER_RUNTIME_ERROR,
                        eventTimestampEpochMs = postedAtEpochMs,
                        plannedSlotEpochMs = eventSlot,
                        recordEvent = false,
                    )
                }
            }
        } else {
            val sanitizedError = HydrationDiagnosticErrorCategory.sanitize(postResult.errorCategory)
            val failureOutcome = when {
                sanitizedError == HydrationDiagnosticErrorCategory.CHANNEL_DISABLED ||
                    sanitizedError == HydrationDiagnosticErrorCategory.CHANNEL_MISSING ||
                    sanitizedError == HydrationDiagnosticErrorCategory.CHANNEL_CHECK_FAILED ->
                    HydrationDeliveryOutcome.SUPPRESSED_CHANNEL_DISABLED
                postResult.permissionDenied ->
                    HydrationDeliveryOutcome.SUPPRESSED_PERMISSION_DENIED
                else ->
                    HydrationDeliveryOutcome.NOTIFICATION_POST_FAILED
            }
            val effectiveError = sanitizedError ?: when (failureOutcome) {
                HydrationDeliveryOutcome.SUPPRESSED_CHANNEL_DISABLED ->
                    HydrationDiagnosticErrorCategory.CHANNEL_DISABLED
                HydrationDeliveryOutcome.SUPPRESSED_PERMISSION_DENIED ->
                    HydrationDiagnosticErrorCategory.PERMISSION_DENIED
                else ->
                    HydrationDiagnosticErrorCategory.RUNTIME_EXCEPTION
            }
            val eventsToAppend = buildEvents(
                nowMs = nowMs,
                includeAlarmReceived = ownerMatches,
                plannedSlotEpochMs = eventSlot,
                outcome = failureOutcome,
                errorCategory = effectiveError,
            ).toMutableList()
            if (supersedesPreservedOverdue && preservedOverdueMs != null && nowMs > 0L) {
                eventsToAppend.add(
                    HydrationDeliveryEvent(
                        eventEpochMs = nowMs,
                        plannedSlotEpochMs = preservedOverdueMs,
                        outcome = HydrationDeliveryOutcome.OVERDUE_ALARM_SUPERSEDED,
                        errorCategory = null,
                    ),
                )
            }
            var failureResultRecorded = false
            try {
                val diagnosticResult = store.recordAlarmDeliveryResult(
                    ownerUserId = activeOwner,
                    recordAlarmReceived = ownerMatches,
                    alarmReceivedEpochMs = nowMs,
                    alarmPlannedEpochMs = payload.plannedTriggerEpochMs,
                    clearAlarmPlanned = payload.plannedTriggerEpochMs == null,
                    lastDeliveryAttemptEpochMs = nowMs,
                    clearSnooze = decision.consumedSnooze,
                    lastAttemptedSlotEpochMs = decision.firedSlotEpochMs,
                    deliveryOutcome = failureOutcome,
                    errorCategory = effectiveError,
                    clearPreservedOverdue = shouldClearPreservedOverdue,
                    eventsToAppend = eventsToAppend,
                )
                failureResultRecorded = diagnosticResult.succeeded
            } catch (_: RuntimeException) {
                failureResultRecorded = false
            }
            if (!failureResultRecorded) {
                recordDiagnosticSafely {
                    store.updateScheduleRuntimeState(
                        ownerUserId = activeOwner,
                        clearSnooze = decision.consumedSnooze,
                        lastAttemptedSlotEpochMs = decision.firedSlotEpochMs,
                        clearPreservedOverdue = shouldClearPreservedOverdue,
                    )
                }
                recordDiagnosticSafely {
                    store.updateDeliveryDiagnostics(
                        ownerUserId = activeOwner,
                        outcome = failureOutcome,
                        errorCategory = effectiveError,
                        eventTimestampEpochMs = nowMs,
                        plannedSlotEpochMs = eventSlot,
                        recordEvent = false,
                    )
                }
            }
        }

        if (matchesPreservedOverdue &&
            preservedOverdueReqCode != null &&
            preservedOverdueReqCode != activeState.nextPlannedRequestCode
        ) {
            try {
                scheduler.cancelAlarmSlotOnly(preservedOverdueReqCode)
            } catch (_: RuntimeException) {
                recordDiagnosticSafely {
                    store.updateScheduleRuntimeState(
                        ownerUserId = activeOwner,
                        lastScheduleOutcome = HydrationDeliveryOutcome.NEXT_ALARM_SCHEDULE_FAILED,
                        scheduleErrorCategory = HydrationDiagnosticErrorCategory.RECEIVER_RUNTIME_ERROR,
                        lastScheduleUpdatedEpochMs = nowMs.takeIf { it > 0L },
                        scheduleEvent = nowMs.takeIf { it > 0L }?.let { ts ->
                            HydrationDeliveryEvent(
                                eventEpochMs = ts,
                                plannedSlotEpochMs = preservedOverdueMs,
                                outcome = HydrationDeliveryOutcome.NEXT_ALARM_SCHEDULE_FAILED,
                                errorCategory = HydrationDiagnosticErrorCategory.RECEIVER_RUNTIME_ERROR,
                            )
                        },
                    )
                }
            }
        }

        val futureAlreadyScheduledInSeparateSlot =
            matchesPreservedOverdue &&
                activeState.nextPlannedRequestCode != null &&
                activeState.nextPlannedRequestCode != preservedOverdueReqCode &&
                decision.nextPlan.shouldScheduleAlarm &&
                decision.nextPlan.nextTriggerEpochMs != null &&
                decision.nextPlan.nextTriggerEpochMs == activeState.nextPlannedTriggerEpochMs &&
                decision.nextPlan.scheduleRevision == activeState.lastScheduledRevision &&
                decision.nextPlan.nextTriggerKind?.id == activeState.lastScheduledTriggerKind

        val syncStatus = try {
            scheduler.applyPlan(
                ownerUserId = activeOwner,
                plan = decision.nextPlan,
                nowEpochMs = nowMs,
                timeZone = timeZone,
                forceReschedule = !futureAlreadyScheduledInSeparateSlot,
            ).status
        } catch (_: RuntimeException) {
            recordDiagnosticSafely {
                store.updateScheduleRuntimeState(
                    ownerUserId = activeOwner,
                    lastScheduleOutcome = HydrationDeliveryOutcome.NEXT_ALARM_SCHEDULE_FAILED,
                    scheduleErrorCategory = HydrationDiagnosticErrorCategory.ALARM_SCHEDULE_FAILED,
                    lastScheduleUpdatedEpochMs = nowMs.takeIf { it > 0L },
                    scheduleEvent = nowMs.takeIf { it > 0L }?.let { ts ->
                        HydrationDeliveryEvent(
                            eventEpochMs = ts,
                            plannedSlotEpochMs = decision.nextPlan.nextTriggerEpochMs,
                            outcome = HydrationDeliveryOutcome.NEXT_ALARM_SCHEDULE_FAILED,
                            errorCategory = HydrationDiagnosticErrorCategory.ALARM_SCHEDULE_FAILED,
                        )
                    },
                )
            }
            HydrationScheduleSyncStatus.SCHEDULE_FAILED
        }

        return HydrationAlarmHandlingResult(
            handled = true,
            deliveredNotification = postResult.posted,
            permissionDenied = postResult.permissionDenied,
            outcome = decision.outcome,
            scheduleSyncStatus = syncStatus,
        )
    }

    private fun mapSuppressionOutcome(outcome: HydrationTriggerOutcome): HydrationDeliveryOutcome =
        when (outcome) {
            HydrationTriggerOutcome.SUPPRESS_NO_ACTIVE_OWNER ->
                HydrationDeliveryOutcome.SUPPRESSED_NO_ACTIVE_OWNER
            HydrationTriggerOutcome.SUPPRESS_OWNER_MISMATCH ->
                HydrationDeliveryOutcome.SUPPRESSED_OWNER_MISMATCH
            HydrationTriggerOutcome.SUPPRESS_DISABLED ->
                HydrationDeliveryOutcome.SUPPRESSED_DISABLED
            HydrationTriggerOutcome.SUPPRESS_STALE_REVISION ->
                HydrationDeliveryOutcome.SUPPRESSED_STALE_REVISION
            HydrationTriggerOutcome.SUPPRESS_GOAL_REACHED ->
                HydrationDeliveryOutcome.SUPPRESSED_GOAL_REACHED
            HydrationTriggerOutcome.SUPPRESS_OUTSIDE_ACTIVE_WINDOW ->
                HydrationDeliveryOutcome.SUPPRESSED_OUTSIDE_ACTIVE_WINDOW
            HydrationTriggerOutcome.SUPPRESS_SNOOZE_ACTIVE ->
                HydrationDeliveryOutcome.SUPPRESSED_SNOOZE_ACTIVE
            HydrationTriggerOutcome.SUPPRESS_DUPLICATE_SLOT ->
                HydrationDeliveryOutcome.SUPPRESSED_DUPLICATE_SLOT
            HydrationTriggerOutcome.DELIVER ->
                HydrationDeliveryOutcome.NOTIFICATION_POSTED
        }

    private fun buildEvents(
        nowMs: Long,
        includeAlarmReceived: Boolean,
        plannedSlotEpochMs: Long?,
        outcome: HydrationDeliveryOutcome,
        errorCategory: String? = null,
        outcomeEventEpochMs: Long = nowMs,
    ): List<HydrationDeliveryEvent> {
        val list = ArrayList<HydrationDeliveryEvent>(2)
        if (includeAlarmReceived && nowMs > 0L) {
            list.add(
                HydrationDeliveryEvent(
                    eventEpochMs = nowMs,
                    plannedSlotEpochMs = plannedSlotEpochMs,
                    outcome = HydrationDeliveryOutcome.ALARM_RECEIVED,
                    errorCategory = null,
                ),
            )
        }
        if (outcomeEventEpochMs > 0L) {
            list.add(
                HydrationDeliveryEvent(
                    eventEpochMs = outcomeEventEpochMs,
                    plannedSlotEpochMs = plannedSlotEpochMs,
                    outcome = outcome,
                    errorCategory = errorCategory,
                ),
            )
        }
        return list
    }

    private inline fun recordDiagnosticSafely(block: () -> Unit) {
        try {
            block()
        } catch (_: RuntimeException) {
            // Diagnostics must never block alarm handling or next-slot scheduling.
        }
    }
}

/**
 * Receives single-next-alarm broadcasts from Android [AlarmManager], dispatches
 * handling off the main thread via [goAsync] onto a bounded, serialized,
 * non-persistent worker executor, re-evaluates owner/revision/window/goal/snooze
 * rules through [HydrationReminderPlanner], posts at most one reminder notification
 * when permitted, and chains the next valid slot before finishing [PendingResult].
 *
 * Strict boundaries:
 * - Never performs network requests, touches Supabase/auth tokens, or starts a
 *   foreground service or Flutter engine.
 */
class HydrationReminderAlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context?, intent: Intent?) {
        if (context == null || intent == null) {
            return
        }
        val payload = HydrationAlarmPayload.fromIntent(intent)
        if (payload.action != HydrationReminderScheduler.ACTION_HYDRATION_ALARM) {
            return
        }

        val pendingResult = goAsync() ?: return
        val appContext = context.applicationContext
        var store: HydrationReminderStore? = null
        val notificationPosted = AtomicBoolean(false)

        dispatchAlarmAsync(
            pendingResult = HydrationPendingResult { pendingResult.finish() },
            executor = ASYNC_EXECUTOR,
            work = {
                val resolvedStore = HydrationReminderStore(appContext)
                store = resolvedStore
                val scheduler = HydrationReminderScheduler(appContext, resolvedStore)
                val notificationManager = HydrationNotificationManager(appContext)
                val coordinator = HydrationAlarmDeliveryCoordinator(
                    store = resolvedStore,
                    scheduler = scheduler,
                    notificationManager = notificationManager,
                )
                coordinator.handleAlarm(
                    payload = payload,
                    onNotificationPosted = { notificationPosted.set(true) },
                )
            },
            onRuntimeError = {
                val resolvedStore = store ?: HydrationReminderStore(appContext)
                val outcome = if (notificationPosted.get()) {
                    HydrationDeliveryOutcome.NEXT_ALARM_SCHEDULE_FAILED
                } else {
                    HydrationDeliveryOutcome.NOTIFICATION_POST_FAILED
                }
                resolvedStore.recordActiveOwnerErrorBestEffort(
                    outcome = outcome,
                    errorCategory = HydrationDiagnosticErrorCategory.RECEIVER_RUNTIME_ERROR,
                )
            },
        )
    }

    companion object {
        // Bounded single-worker serialized executor with corePoolSize = 0 so idle
        // threads terminate after 5 seconds (zero persistent background threads).
        private val ASYNC_EXECUTOR: ExecutorService = ThreadPoolExecutor(
            0,
            1,
            5L,
            TimeUnit.SECONDS,
            LinkedBlockingQueue(),
        ) { runnable ->
            Thread(runnable, "FitTrackHydrationAlarm").apply {
                isDaemon = true
            }
        }
    }
}
