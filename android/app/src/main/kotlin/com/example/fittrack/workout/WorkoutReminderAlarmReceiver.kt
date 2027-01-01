package com.example.fittrack.workout

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import java.util.Calendar
import java.util.GregorianCalendar
import java.util.Locale
import java.util.TimeZone
import java.util.concurrent.Executor
import java.util.concurrent.ExecutorService
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.random.Random

data class WorkoutAlarmPayload(
    val action: String?,
    val ownerUserId: String?,
    val scheduleRevision: Long?,
    val scheduledDateKey: String?,
    val plannedTriggerEpochMs: Long?,
) {
    companion object {
        fun fromIntent(intent: Intent?): WorkoutAlarmPayload {
            if (intent == null) {
                return WorkoutAlarmPayload(
                    action = null,
                    ownerUserId = null,
                    scheduleRevision = null,
                    scheduledDateKey = null,
                    plannedTriggerEpochMs = null,
                )
            }
            val rawRevision = intent.getLongExtra(
                WorkoutReminderScheduler.EXTRA_SCHEDULE_REVISION,
                -1L,
            )
            val rawPlannedMs = intent.getLongExtra(
                WorkoutReminderScheduler.EXTRA_PLANNED_TRIGGER_EPOCH_MS,
                -1L,
            )
            return WorkoutAlarmPayload(
                action = intent.action,
                ownerUserId = intent.getStringExtra(WorkoutReminderScheduler.EXTRA_OWNER_USER_ID),
                scheduleRevision = rawRevision.takeIf {
                    it >= WorkoutReminderSettings.INITIAL_SCHEDULE_REVISION
                },
                scheduledDateKey = WorkoutIdentifiers.normalizeIsoDate(
                    intent.getStringExtra(WorkoutReminderScheduler.EXTRA_SCHEDULED_DATE_KEY),
                ),
                plannedTriggerEpochMs = rawPlannedMs.takeIf { it > 0L },
            )
        }
    }
}

data class WorkoutAlarmHandlingResult(
    val handled: Boolean,
    val deliveredNotification: Boolean,
    val permissionDenied: Boolean = false,
    val outcome: WorkoutTriggerOutcome? = null,
    val scheduleSyncStatus: WorkoutScheduleSyncStatus? = null,
)

internal fun interface WorkoutPendingResult {
    fun finish()
}

internal fun dispatchWorkoutAlarmAsync(
    pendingResult: WorkoutPendingResult,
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

internal class WorkoutAlarmDeliveryCoordinator(
    private val store: WorkoutReminderStore,
    private val scheduler: WorkoutReminderScheduler,
    private val notificationManager: WorkoutNotificationManager,
    private val clockMs: () -> Long = { System.currentTimeMillis() },
    private val timeZoneProvider: () -> TimeZone = { TimeZone.getDefault() },
    private val randomProvider: () -> Random = { Random.Default },
) {
    fun handleAlarm(payload: WorkoutAlarmPayload): WorkoutAlarmHandlingResult {
        if (payload.action != WorkoutReminderScheduler.ACTION_WORKOUT_ALARM) {
            return WorkoutAlarmHandlingResult(
                handled = false,
                deliveredNotification = false,
            )
        }

        return WorkoutReminderStore.withExecutionLock {
            handleAlarmLocked(payload)
        }
    }

    private fun handleAlarmLocked(payload: WorkoutAlarmPayload): WorkoutAlarmHandlingResult {
        val activeState = store.readActiveState()
        val activeOwner = activeState.activeOwnerUserId
        val settings = activeState.settings

        if (
            !activeState.isSchemaSupported ||
            !activeState.hasActiveOwner ||
            activeOwner == null ||
            settings == null
        ) {
            scheduler.cancelPendingAlarm()
            return WorkoutAlarmHandlingResult(
                handled = true,
                deliveredNotification = false,
                outcome = WorkoutTriggerOutcome.SUPPRESS_NO_ACTIVE_OWNER,
                scheduleSyncStatus = WorkoutScheduleSyncStatus.CANCELLED,
            )
        }

        val nowMs = clockMs()
        val timeZone = timeZoneProvider()
        val normalizedPayloadOwner = WorkoutIdentifiers.normalizeOwnerUuid(payload.ownerUserId)
        val payloadDateKey = WorkoutIdentifiers.normalizeIsoDate(payload.scheduledDateKey)
        val payloadRevision = payload.scheduleRevision
        val payloadPlannedMs = payload.plannedTriggerEpochMs

        if (
            normalizedPayloadOwner == null ||
            payloadDateKey == null ||
            payloadRevision == null ||
            payloadPlannedMs == null
        ) {
            return WorkoutAlarmHandlingResult(
                handled = true,
                deliveredNotification = false,
                outcome = if (normalizedPayloadOwner == null) {
                    WorkoutTriggerOutcome.SUPPRESS_OWNER_MISMATCH
                } else {
                    WorkoutTriggerOutcome.SUPPRESS_STALE_REVISION
                },
            )
        }

        if (normalizedPayloadOwner != activeOwner) {
            // Never disturb the active owner's valid schedule when a dormant owner's alarm fires.
            return WorkoutAlarmHandlingResult(
                handled = true,
                deliveredNotification = false,
                outcome = WorkoutTriggerOutcome.SUPPRESS_OWNER_MISMATCH,
            )
        }

        val runtime = activeState.runtimeState
        val rawDecision = WorkoutReminderPlanner.evaluateTrigger(
            WorkoutTriggerEvaluationInput(
                activeOwnerUserId = activeOwner,
                expectedOwnerUserId = normalizedPayloadOwner,
                expectedRevision = payloadRevision,
                scheduledSlotEpochMs = payloadPlannedMs,
                scheduledDateKey = payloadDateKey,
                nowEpochMs = nowMs,
                settings = settings,
                timeZone = timeZone,
                persistedDailySlots = runtime.dailySlots,
                completionSnapshot = runtime.completionSnapshot,
                lastFiredSlotEpochMs = runtime.lastFiredSlotEpochMs,
                lastFiredDateKey = runtime.lastFiredDateKey,
                random = randomProvider(),
            ),
        )

        val plannedTriggerMismatch = runtime.nextPlannedTriggerEpochMs != null &&
            runtime.nextPlannedTriggerEpochMs != payloadPlannedMs
        val decision = if (rawDecision.shouldDeliver && plannedTriggerMismatch) {
            rawDecision.copy(
                outcome = WorkoutTriggerOutcome.SUPPRESS_STALE_REVISION,
                shouldDeliver = false,
            )
        } else {
            rawDecision
        }

        if (!decision.shouldDeliver) {
            val syncStatus = try {
                if (decision.outcome == WorkoutTriggerOutcome.SUPPRESS_NO_ACTIVE_OWNER) {
                    scheduler.cancelPendingAlarm()
                    WorkoutScheduleSyncStatus.CANCELLED
                } else {
                    scheduler.applyPlan(
                        ownerUserId = activeOwner,
                        plan = decision.nextPlan,
                        nowEpochMs = nowMs,
                        forceReschedule = false,
                        timeZone = timeZone,
                        random = randomProvider(),
                    ).status
                }
            } catch (_: RuntimeException) {
                WorkoutScheduleSyncStatus.SCHEDULE_FAILED
            }
            return WorkoutAlarmHandlingResult(
                handled = true,
                deliveredNotification = false,
                outcome = decision.outcome,
                scheduleSyncStatus = syncStatus,
            )
        }

        val postResult = try {
            notificationManager.showReminder(
                content = WorkoutNotificationContent.default(
                    scheduledEpochMs = payloadPlannedMs,
                    deliveredAtEpochMs = nowMs,
                ),
                plannedSlotEpochMs = payloadPlannedMs,
            )
        } catch (_: RuntimeException) {
            WorkoutNotificationPostResult(
                posted = false,
                permissionDenied = false,
                errorCategory = "runtime_exception",
            )
        }

        if (postResult.posted) {
            val firedDateKey = payloadDateKey.ifEmpty { formatLocalDateKey(nowMs, timeZone) }
            try {
                store.recordSlotFired(
                    ownerUserId = activeOwner,
                    firedDateKey = firedDateKey,
                    firedSlotEpochMs = payloadPlannedMs,
                    nextPlannedTriggerEpochMs = decision.nextPlan.nextTriggerEpochMs,
                    lastScheduledRevision = decision.nextPlan.scheduleRevision,
                )
            } catch (_: RuntimeException) {
                // NotificationManager.notify() already succeeded; never abort next-slot chaining.
            }
        }

        // Advance past this slot even when notification permission was denied so
        // AlarmManager does not loop immediately on the same slot.
        val nextPlan = if (postResult.posted) {
            decision.nextPlan
        } else {
            WorkoutReminderPlanner.plan(
                WorkoutReminderPlanInput(
                    activeOwnerUserId = activeOwner,
                    settings = settings,
                    nowEpochMs = maxOf(nowMs, payloadPlannedMs),
                    timeZone = timeZone,
                    persistedDailySlots = runtime.dailySlots,
                    completionSnapshot = runtime.completionSnapshot,
                    lastFiredSlotEpochMs = maxOf(runtime.lastFiredSlotEpochMs ?: 0L, payloadPlannedMs),
                    lastFiredDateKey = payloadDateKey,
                    random = randomProvider(),
                ),
            )
        }
        val nextSyncStatus = try {
            scheduler.applyPlan(
                ownerUserId = activeOwner,
                plan = nextPlan,
                nowEpochMs = nowMs,
                forceReschedule = true,
                timeZone = timeZone,
                random = randomProvider(),
            ).status
        } catch (_: RuntimeException) {
            WorkoutScheduleSyncStatus.SCHEDULE_FAILED
        }

        return WorkoutAlarmHandlingResult(
            handled = true,
            deliveredNotification = postResult.posted,
            permissionDenied = postResult.permissionDenied,
            outcome = decision.outcome,
            scheduleSyncStatus = nextSyncStatus,
        )
    }

    private fun formatLocalDateKey(epochMs: Long, timeZone: TimeZone): String {
        val cal = GregorianCalendar(timeZone, Locale.ROOT).apply {
            timeInMillis = epochMs
        }
        return WorkoutIdentifiers.formatLocalDate(
            cal.get(Calendar.YEAR),
            cal.get(Calendar.MONTH) + 1,
            cal.get(Calendar.DAY_OF_MONTH),
        )
    }
}

/**
 * Receives one-shot Gym and Cardio Reminder broadcasts from Android
 * [AlarmManager], dispatches handling off the main thread via [goAsync] onto a
 * bounded, serialized, non-persistent executor, validates owner/date/revision/
 * planned-trigger/completion/duplicate rules, displays the notification when
 * authorized, records the fired slot marker, and chains the next valid alarm.
 */
class WorkoutReminderAlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context?, intent: Intent?) {
        if (context == null || intent == null) {
            return
        }
        val payload = WorkoutAlarmPayload.fromIntent(intent)
        if (payload.action != WorkoutReminderScheduler.ACTION_WORKOUT_ALARM) {
            return
        }

        val pendingResult = goAsync() ?: return
        val appContext = context.applicationContext

        dispatchWorkoutAlarmAsync(
            pendingResult = WorkoutPendingResult { pendingResult.finish() },
            executor = ASYNC_EXECUTOR,
            work = {
                val store = WorkoutReminderStore(SharedPreferencesWorkoutStorage(appContext))
                val scheduler = WorkoutReminderScheduler(appContext, store)
                val notificationManager = WorkoutNotificationManager(appContext)
                val coordinator = WorkoutAlarmDeliveryCoordinator(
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
            Thread(runnable, "FitTrackWorkoutAlarm").apply {
                isDaemon = true
            }
        }
    }
}
