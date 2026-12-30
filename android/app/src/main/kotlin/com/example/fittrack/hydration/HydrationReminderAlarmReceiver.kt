package com.example.fittrack.hydration

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import java.util.TimeZone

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

internal class HydrationAlarmDeliveryCoordinator(
    private val store: HydrationReminderStore,
    private val scheduler: HydrationReminderScheduler,
    private val notificationManager: HydrationNotificationManager,
    private val clockMs: () -> Long = { System.currentTimeMillis() },
    private val timeZoneProvider: () -> TimeZone = { TimeZone.getDefault() },
) {
    fun handleAlarm(payload: HydrationAlarmPayload): HydrationAlarmHandlingResult {
        if (payload.action != HydrationReminderScheduler.ACTION_HYDRATION_ALARM) {
            return HydrationAlarmHandlingResult(
                handled = false,
                deliveredNotification = false,
            )
        }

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
        if (normalizedPayloadOwner != null && normalizedPayloadOwner == activeOwner) {
            recordDiagnosticSafely {
                store.updateDeliveryDiagnostics(
                    ownerUserId = activeOwner,
                    outcome = HydrationDeliveryOutcome.ALARM_RECEIVED,
                    lastAlarmReceivedEpochMs = nowMs,
                    lastAlarmPlannedEpochMs = payload.plannedTriggerEpochMs,
                    clearLastAlarmPlanned = payload.plannedTriggerEpochMs == null,
                )
            }
        }

        if (payload.ownerUserId == null || payload.scheduleRevision == null || payload.triggerKind == null) {
            val sync = scheduler.syncSchedule(
                nowEpochMs = nowMs,
                timeZone = timeZone,
                forceReschedule = true,
                recordScheduledOutcome = false,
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

        val decision = HydrationReminderPlanner.evaluateTrigger(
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

        if (!decision.shouldDeliverNotification) {
            if (decision.outcome == HydrationTriggerOutcome.SUPPRESS_GOAL_REACHED) {
                recordDiagnosticSafely {
                    store.updateDeliveryDiagnostics(
                        ownerUserId = activeOwner,
                        outcome = HydrationDeliveryOutcome.SUPPRESSED_GOAL_REACHED,
                        clearErrorCategory = true,
                    )
                }
            }
            val syncResult = when (decision.outcome) {
                HydrationTriggerOutcome.SUPPRESS_OWNER_MISMATCH ->
                    scheduler.syncSchedule(
                        nowEpochMs = nowMs,
                        timeZone = timeZone,
                        forceReschedule = true,
                        recordScheduledOutcome = false,
                    )
                else ->
                    scheduler.applyPlan(
                        ownerUserId = activeOwner,
                        plan = decision.nextPlan,
                        nowEpochMs = nowMs,
                        forceReschedule = true,
                        recordScheduledOutcome = false,
                    )
            }
            return HydrationAlarmHandlingResult(
                handled = true,
                deliveredNotification = false,
                outcome = decision.outcome,
                scheduleSyncStatus = syncResult.status,
            )
        }

        val presentation = HydrationNotificationPresentationSpec.fromSnapshot(
            todayDateKey = decision.nextPlan.currentLocalDateKey,
            snapshot = activeState.hydrationSnapshot,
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
            )
        }

        if (postResult.posted) {
            store.updateScheduleRuntimeState(
                ownerUserId = activeOwner,
                clearSnooze = decision.consumedSnooze,
                lastFiredSlotEpochMs = decision.firedSlotEpochMs,
                clearLastAttemptedSlot = true,
            )
            recordDiagnosticSafely {
                store.updateDeliveryDiagnostics(
                    ownerUserId = activeOwner,
                    outcome = HydrationDeliveryOutcome.NOTIFICATION_POSTED,
                    lastNotificationPostedEpochMs = nowMs,
                    clearErrorCategory = true,
                )
            }
        } else {
            store.updateScheduleRuntimeState(
                ownerUserId = activeOwner,
                clearSnooze = decision.consumedSnooze,
                lastAttemptedSlotEpochMs = decision.firedSlotEpochMs,
            )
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
            recordDiagnosticSafely {
                store.updateDeliveryDiagnostics(
                    ownerUserId = activeOwner,
                    outcome = failureOutcome,
                    errorCategory = effectiveError,
                )
            }
        }

        val syncResult = scheduler.applyPlan(
            ownerUserId = activeOwner,
            plan = decision.nextPlan,
            nowEpochMs = nowMs,
            forceReschedule = true,
            recordScheduledOutcome = false,
        )

        return HydrationAlarmHandlingResult(
            handled = true,
            deliveredNotification = postResult.posted,
            permissionDenied = postResult.permissionDenied,
            outcome = decision.outcome,
            scheduleSyncStatus = syncResult.status,
        )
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
 * Receives single-next-alarm broadcasts from Android [AlarmManager], re-evaluates
 * owner/revision/window/goal/snooze rules through [HydrationReminderPlanner], posts
 * at most one reminder notification when permitted, and chains the next valid slot.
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

        val appContext = context.applicationContext
        var store: HydrationReminderStore? = null
        try {
            store = HydrationReminderStore(appContext)
            val scheduler = HydrationReminderScheduler(appContext, store)
            val notificationManager = HydrationNotificationManager(appContext)
            val coordinator = HydrationAlarmDeliveryCoordinator(
                store = store,
                scheduler = scheduler,
                notificationManager = notificationManager,
            )
            coordinator.handleAlarm(payload)
        } catch (_: RuntimeException) {
            store?.recordActiveOwnerErrorBestEffort(
                outcome = HydrationDeliveryOutcome.NOTIFICATION_POST_FAILED,
                errorCategory = HydrationDiagnosticErrorCategory.RECEIVER_RUNTIME_ERROR,
            )
        }
    }
}
