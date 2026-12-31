package com.example.fittrack.nutrition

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

data class NutritionAlarmPayload(
    val action: String?,
    val ownerUserId: String?,
    val meal: NutritionMealType?,
    val scheduleRevision: Long?,
    val plannedTriggerEpochMs: Long?,
) {
    companion object {
        fun fromIntent(intent: Intent?): NutritionAlarmPayload {
            if (intent == null) {
                return NutritionAlarmPayload(
                    action = null,
                    ownerUserId = null,
                    meal = null,
                    scheduleRevision = null,
                    plannedTriggerEpochMs = null,
                )
            }
            val rawRevision = intent.getLongExtra(
                NutritionReminderScheduler.EXTRA_SCHEDULE_REVISION,
                -1L,
            )
            val rawPlannedMs = intent.getLongExtra(
                NutritionReminderScheduler.EXTRA_PLANNED_TRIGGER_EPOCH_MS,
                -1L,
            )
            return NutritionAlarmPayload(
                action = intent.action,
                ownerUserId = intent.getStringExtra(NutritionReminderScheduler.EXTRA_OWNER_USER_ID),
                meal = NutritionIdentifiers.normalizeMealType(
                    intent.getStringExtra(NutritionReminderScheduler.EXTRA_MEAL_TYPE),
                ),
                scheduleRevision = rawRevision.takeIf {
                    it >= NutritionReminderSettings.INITIAL_SCHEDULE_REVISION
                },
                plannedTriggerEpochMs = rawPlannedMs.takeIf { it > 0L },
            )
        }
    }
}

data class NutritionAlarmHandlingResult(
    val handled: Boolean,
    val deliveredNotification: Boolean,
    val permissionDenied: Boolean = false,
    val meal: NutritionMealType? = null,
    val outcome: NutritionTriggerOutcome? = null,
    val scheduleSyncStatus: NutritionScheduleSyncStatus? = null,
)

internal fun interface NutritionPendingResult {
    fun finish()
}

internal fun dispatchNutritionAlarmAsync(
    pendingResult: NutritionPendingResult,
    executor: Executor,
    work: () -> Unit,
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
                // Receiver failures must never crash the process or hang PendingResult.
            } finally {
                finishOnce()
            }
        }
    } catch (_: RuntimeException) {
        finishOnce()
    }
}

internal class NutritionAlarmDeliveryCoordinator(
    private val store: NutritionReminderStore,
    private val scheduler: NutritionReminderScheduler,
    private val notificationManager: NutritionNotificationManager,
    private val clockMs: () -> Long = { System.currentTimeMillis() },
    private val timeZoneProvider: () -> TimeZone = { TimeZone.getDefault() },
) {
    fun handleAlarm(payload: NutritionAlarmPayload): NutritionAlarmHandlingResult {
        if (payload.action != NutritionReminderScheduler.ACTION_NUTRITION_ALARM) {
            return NutritionAlarmHandlingResult(
                handled = false,
                deliveredNotification = false,
            )
        }

        return NutritionReminderStore.withExecutionLock {
            handleAlarmLocked(payload)
        }
    }

    private fun handleAlarmLocked(payload: NutritionAlarmPayload): NutritionAlarmHandlingResult {
        val activeState = store.readActiveState()
        val activeOwner = activeState.activeOwnerUserId
        val settings = activeState.settings

        if (!activeState.isSchemaSupported ||
            !activeState.hasActiveOwner ||
            activeOwner == null ||
            settings == null
        ) {
            scheduler.cancelAllPendingAlarms()
            return NutritionAlarmHandlingResult(
                handled = true,
                deliveredNotification = false,
                meal = payload.meal,
                outcome = NutritionTriggerOutcome.SUPPRESS_NO_ACTIVE_OWNER,
                scheduleSyncStatus = NutritionScheduleSyncStatus.CANCELLED,
            )
        }

        val nowMs = clockMs()
        val timeZone = timeZoneProvider()
        val normalizedPayloadOwner = NutritionIdentifiers.normalizeOwnerUuid(payload.ownerUserId)
        val meal = payload.meal

        if (normalizedPayloadOwner == null || meal == null ||
            payload.scheduleRevision == null || payload.plannedTriggerEpochMs == null
        ) {
            return NutritionAlarmHandlingResult(
                handled = true,
                deliveredNotification = false,
                meal = meal,
                outcome = if (normalizedPayloadOwner == null) {
                    NutritionTriggerOutcome.SUPPRESS_OWNER_MISMATCH
                } else {
                    NutritionTriggerOutcome.SUPPRESS_STALE_REVISION
                },
            )
        }

        if (normalizedPayloadOwner != activeOwner) {
            // Do not cancel or disturb the currently active owner's valid schedule.
            return NutritionAlarmHandlingResult(
                handled = true,
                deliveredNotification = false,
                meal = meal,
                outcome = NutritionTriggerOutcome.SUPPRESS_OWNER_MISMATCH,
            )
        }

        val runtimeState = activeState.runtimeStateFor(meal)
        val rawDecision = NutritionReminderPlanner.evaluateTrigger(
            NutritionTriggerEvaluationInput(
                activeOwnerUserId = activeOwner,
                expectedOwnerUserId = normalizedPayloadOwner,
                settings = settings,
                meal = meal,
                expectedScheduleRevision = payload.scheduleRevision,
                nowEpochMs = nowMs,
                timeZone = timeZone,
                lastFiredDateKey = runtimeState.lastFiredDateKey,
            ),
        )

        val plannedTriggerMismatch = runtimeState.nextPlannedTriggerEpochMs != null &&
            runtimeState.nextPlannedTriggerEpochMs != payload.plannedTriggerEpochMs
        val decision = if (rawDecision.shouldDeliverNotification && plannedTriggerMismatch) {
            rawDecision.copy(
                outcome = NutritionTriggerOutcome.SUPPRESS_STALE_REVISION,
                shouldDeliverNotification = false,
                firedDateKey = null,
            )
        } else {
            rawDecision
        }

        if (!decision.shouldDeliverNotification) {
            val syncStatus = reconcileAfterSuppressionLocked(
                activeOwner = activeOwner,
                decision = decision,
                nowMs = nowMs,
            )
            return NutritionAlarmHandlingResult(
                handled = true,
                deliveredNotification = false,
                meal = meal,
                outcome = decision.outcome,
                scheduleSyncStatus = syncStatus,
            )
        }

        val postResult = try {
            notificationManager.showMealReminder(
                meal = meal,
                content = NutritionMealNotificationContent.defaultFor(
                    meal = meal,
                    deliveredAtEpochMs = nowMs,
                ),
            )
        } catch (_: RuntimeException) {
            NutritionNotificationPostResult(
                posted = false,
                permissionDenied = false,
                errorCategory = "runtime_exception",
            )
        }

        if (postResult.posted) {
            val firedDateKey = decision.firedDateKey
                ?: NutritionReminderPlanner.formatLocalDateKey(nowMs, timeZone)
            val firedSlotEpochMs = payload.plannedTriggerEpochMs
            try {
                store.recordMealFired(
                    ownerUserId = activeOwner,
                    meal = meal,
                    firedDateKey = firedDateKey,
                    firedSlotEpochMs = firedSlotEpochMs,
                )
            } catch (_: RuntimeException) {
                // NotificationManager.notify() already succeeded; never abort next-day chaining.
            }
        }

        // Always chain the next daily occurrence (tomorrow) for an active meal,
        // including when permission is denied so the alarm does not loop today.
        val nextSyncStatus = try {
            scheduler.applyMealPlan(
                ownerUserId = activeOwner,
                plan = decision.nextPlan,
                nowEpochMs = nowMs,
                forceReschedule = true,
            ).status
        } catch (_: RuntimeException) {
            NutritionScheduleSyncStatus.SCHEDULE_FAILED
        }

        return NutritionAlarmHandlingResult(
            handled = true,
            deliveredNotification = postResult.posted,
            permissionDenied = postResult.permissionDenied,
            meal = meal,
            outcome = decision.outcome,
            scheduleSyncStatus = nextSyncStatus,
        )
    }

    private fun reconcileAfterSuppressionLocked(
        activeOwner: String,
        decision: NutritionTriggerDecision,
        nowMs: Long,
    ): NutritionScheduleSyncStatus? = try {
        when (decision.outcome) {
            NutritionTriggerOutcome.SUPPRESS_NO_ACTIVE_OWNER -> {
                scheduler.cancelAllPendingAlarms()
                NutritionScheduleSyncStatus.CANCELLED
            }
            NutritionTriggerOutcome.SUPPRESS_OWNER_MISMATCH -> null
            NutritionTriggerOutcome.SUPPRESS_STALE_REVISION ->
                scheduler.applyMealPlan(
                    ownerUserId = activeOwner,
                    plan = decision.nextPlan,
                    nowEpochMs = nowMs,
                    forceReschedule = false,
                ).status
            NutritionTriggerOutcome.SUPPRESS_MASTER_DISABLED,
            NutritionTriggerOutcome.SUPPRESS_MEAL_DISABLED,
            NutritionTriggerOutcome.SUPPRESS_DUPLICATE_DAY,
            ->
                scheduler.applyMealPlan(
                    ownerUserId = activeOwner,
                    plan = decision.nextPlan,
                    nowEpochMs = nowMs,
                    forceReschedule = false,
                ).status
            NutritionTriggerOutcome.DELIVER -> null
        }
    } catch (_: RuntimeException) {
        NutritionScheduleSyncStatus.SCHEDULE_FAILED
    }
}

/**
 * Receives one-shot daily meal reminder broadcasts from Android [AlarmManager],
 * dispatches handling off the main thread via [goAsync] onto a bounded,
 * serialized, non-persistent worker executor, validates owner/switch/revision/
 * planned-trigger/duplicate-delivery rules, posts the meal notification when
 * authorized, records successful delivery, and chains the next daily alarm.
 *
 * Strict boundaries:
 * - Never performs network requests, touches Supabase/auth tokens, or starts a
 *   foreground service or Flutter engine.
 */
class NutritionReminderAlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context?, intent: Intent?) {
        if (context == null || intent == null) {
            return
        }
        val payload = NutritionAlarmPayload.fromIntent(intent)
        if (payload.action != NutritionReminderScheduler.ACTION_NUTRITION_ALARM) {
            return
        }

        val pendingResult = goAsync() ?: return
        val appContext = context.applicationContext

        dispatchNutritionAlarmAsync(
            pendingResult = NutritionPendingResult { pendingResult.finish() },
            executor = ASYNC_EXECUTOR,
            work = {
                val store = NutritionReminderStore(appContext)
                val scheduler = NutritionReminderScheduler(appContext, store)
                val notificationManager = NutritionNotificationManager(appContext)
                val coordinator = NutritionAlarmDeliveryCoordinator(
                    store = store,
                    scheduler = scheduler,
                    notificationManager = notificationManager,
                )
                coordinator.handleAlarm(payload)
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
            Thread(runnable, "FitTrackNutritionAlarm").apply {
                isDaemon = true
            }
        }
    }
}
