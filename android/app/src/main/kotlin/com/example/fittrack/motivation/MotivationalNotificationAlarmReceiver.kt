package com.example.fittrack.motivation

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

data class MotivationalAlarmPayload(
    val action: String?,
    val ownerUserId: String?,
    val scheduleRevision: Long?,
    val scheduledDateKey: String?,
    val plannedTriggerEpochMs: Long?,
) {
    companion object {
        fun fromIntent(intent: Intent?): MotivationalAlarmPayload {
            if (intent == null) {
                return MotivationalAlarmPayload(
                    action = null,
                    ownerUserId = null,
                    scheduleRevision = null,
                    scheduledDateKey = null,
                    plannedTriggerEpochMs = null,
                )
            }
            val rawRevision = intent.getLongExtra(
                MotivationalNotificationScheduler.EXTRA_SCHEDULE_REVISION,
                -1L,
            )
            val rawPlannedMs = intent.getLongExtra(
                MotivationalNotificationScheduler.EXTRA_PLANNED_TRIGGER_EPOCH_MS,
                -1L,
            )
            return MotivationalAlarmPayload(
                action = intent.action,
                ownerUserId = intent.getStringExtra(
                    MotivationalNotificationScheduler.EXTRA_OWNER_USER_ID,
                ),
                scheduleRevision = rawRevision.takeIf {
                    it >= MotivationalNotificationSettings.INITIAL_SCHEDULE_REVISION
                },
                scheduledDateKey = MotivationIdentifiers.normalizeIsoDate(
                    intent.getStringExtra(
                        MotivationalNotificationScheduler.EXTRA_SCHEDULED_DATE_KEY,
                    ),
                ),
                plannedTriggerEpochMs = rawPlannedMs.takeIf { it > 0L },
            )
        }
    }
}

data class MotivationalAlarmHandlingResult(
    val handled: Boolean,
    val deliveredNotification: Boolean,
    val permissionDenied: Boolean = false,
    val usedBigTextFallback: Boolean = false,
    val deliveredMessageId: String? = null,
    val outcome: MotivationalTriggerOutcome? = null,
    val scheduleSyncStatus: MotivationalScheduleSyncStatus? = null,
)

internal fun interface MotivationalPendingResult {
    fun finish()
}

internal fun dispatchMotivationalAlarmAsync(
    pendingResult: MotivationalPendingResult,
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

internal class MotivationalAlarmDeliveryCoordinator(
    private val store: MotivationalNotificationStore,
    private val scheduler: MotivationalNotificationScheduler,
    private val notificationManager: MotivationalNotificationManager,
    private val clockMs: () -> Long = { System.currentTimeMillis() },
    private val timeZoneProvider: () -> TimeZone = { TimeZone.getDefault() },
    private val randomProvider: () -> Random = { Random.Default },
) {
    fun handleAlarm(payload: MotivationalAlarmPayload): MotivationalAlarmHandlingResult {
        if (payload.action != MotivationalNotificationScheduler.ACTION_MOTIVATION_ALARM) {
            return MotivationalAlarmHandlingResult(
                handled = false,
                deliveredNotification = false,
            )
        }

        return MotivationalNotificationStore.withExecutionLock {
            handleAlarmLocked(payload)
        }
    }

    private fun handleAlarmLocked(
        payload: MotivationalAlarmPayload,
    ): MotivationalAlarmHandlingResult {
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
            return MotivationalAlarmHandlingResult(
                handled = true,
                deliveredNotification = false,
                outcome = MotivationalTriggerOutcome.SUPPRESS_NO_ACTIVE_OWNER,
                scheduleSyncStatus = MotivationalScheduleSyncStatus.CANCELLED,
            )
        }

        val nowMs = clockMs()
        val timeZone = timeZoneProvider()
        val normalizedPayloadOwner = MotivationIdentifiers.normalizeOwnerUuid(payload.ownerUserId)
        val payloadDateKey = MotivationIdentifiers.normalizeIsoDate(payload.scheduledDateKey)
        val payloadRevision = payload.scheduleRevision
        val payloadPlannedMs = payload.plannedTriggerEpochMs

        if (
            normalizedPayloadOwner == null ||
            payloadDateKey == null ||
            payloadRevision == null ||
            payloadPlannedMs == null
        ) {
            return MotivationalAlarmHandlingResult(
                handled = true,
                deliveredNotification = false,
                outcome = if (normalizedPayloadOwner == null) {
                    MotivationalTriggerOutcome.SUPPRESS_OWNER_MISMATCH
                } else {
                    MotivationalTriggerOutcome.SUPPRESS_STALE_REVISION
                },
            )
        }

        if (normalizedPayloadOwner != activeOwner) {
            // Never disturb the active owner's valid schedule when a dormant owner's alarm fires.
            return MotivationalAlarmHandlingResult(
                handled = true,
                deliveredNotification = false,
                outcome = MotivationalTriggerOutcome.SUPPRESS_OWNER_MISMATCH,
            )
        }

        val runtime = activeState.runtimeState
        val rawDecision = MotivationalNotificationPlanner.evaluateTrigger(
            MotivationalTriggerEvaluationInput(
                activeOwnerUserId = activeOwner,
                expectedOwnerUserId = normalizedPayloadOwner,
                expectedRevision = payloadRevision,
                scheduledSlotEpochMs = payloadPlannedMs,
                scheduledDateKey = payloadDateKey,
                nowEpochMs = nowMs,
                settings = settings,
                timeZone = timeZone,
                persistedDailySlots = runtime.dailySlots,
                lastFiredSlotEpochMs = runtime.lastFiredSlotEpochMs,
                lastFiredDateKey = runtime.lastFiredDateKey,
                random = randomProvider(),
            ),
        )

        val plannedTriggerMismatch = runtime.nextPlannedTriggerEpochMs != null &&
            runtime.nextPlannedTriggerEpochMs != payloadPlannedMs
        val decision = if (rawDecision.shouldDeliver && plannedTriggerMismatch) {
            rawDecision.copy(
                outcome = MotivationalTriggerOutcome.SUPPRESS_STALE_REVISION,
                shouldDeliver = false,
            )
        } else {
            rawDecision
        }

        if (!decision.shouldDeliver) {
            val syncStatus = try {
                if (decision.outcome == MotivationalTriggerOutcome.SUPPRESS_NO_ACTIVE_OWNER) {
                    scheduler.cancelPendingAlarm()
                    MotivationalScheduleSyncStatus.CANCELLED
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
                MotivationalScheduleSyncStatus.SCHEDULE_FAILED
            }
            return MotivationalAlarmHandlingResult(
                handled = true,
                deliveredNotification = false,
                outcome = decision.outcome,
                scheduleSyncStatus = syncStatus,
            )
        }

        val currentDateKey = payloadDateKey.ifEmpty { formatLocalDateKey(nowMs, timeZone) }
        val selection = MotivationalMessageCatalog.selectMessage(
            MotivationalSelectionInput(
                recentMessageIds = runtime.recentMessageIds,
                lastDeliveredCategory = runtime.lastDeliveredCategory,
                lastDeliveredDateKey = runtime.lastDeliveredDateKey,
                currentDateKey = currentDateKey,
                random = randomProvider(),
            ),
        )
        val deliveredAtMs = clockMs().takeIf { it > 0L } ?: nowMs
        val postResult = try {
            notificationManager.showMessage(
                message = selection.message,
                scheduledEpochMs = payloadPlannedMs,
                deliveredAtEpochMs = deliveredAtMs,
            )
        } catch (_: RuntimeException) {
            MotivationalNotificationPostResult(
                posted = false,
                permissionDenied = false,
                errorCategory = "runtime_exception",
            )
        }

        // Persist delivery history and fired-slot marker ONLY after confirmed posting.
        if (postResult.posted) {
            try {
                store.recordSlotDelivered(
                    ownerUserId = activeOwner,
                    firedDateKey = currentDateKey,
                    firedSlotEpochMs = payloadPlannedMs,
                    deliveredMessageId = selection.message.id,
                    deliveredCategory = selection.message.category,
                    nextPlannedTriggerEpochMs = decision.nextPlan.nextTriggerEpochMs,
                    lastScheduledRevision = decision.nextPlan.scheduleRevision,
                )
            } catch (_: RuntimeException) {
                // NotificationManager.notify() already succeeded; never abort next-slot chaining.
            }
        }

        // Advance past this slot even when notification posting failed or permission was
        // denied so AlarmManager never loops immediately on the same slot.
        val nextPlan = if (postResult.posted) {
            decision.nextPlan
        } else {
            MotivationalNotificationPlanner.plan(
                MotivationalNotificationPlanInput(
                    activeOwnerUserId = activeOwner,
                    settings = settings,
                    nowEpochMs = maxOf(nowMs, payloadPlannedMs),
                    timeZone = timeZone,
                    persistedDailySlots = runtime.dailySlots,
                    lastFiredSlotEpochMs = maxOf(
                        runtime.lastFiredSlotEpochMs ?: 0L,
                        payloadPlannedMs,
                    ),
                    lastFiredDateKey = currentDateKey,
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
            MotivationalScheduleSyncStatus.SCHEDULE_FAILED
        }

        return MotivationalAlarmHandlingResult(
            handled = true,
            deliveredNotification = postResult.posted,
            permissionDenied = postResult.permissionDenied,
            usedBigTextFallback = postResult.usedBigTextFallback,
            deliveredMessageId = if (postResult.posted) selection.message.id else null,
            outcome = decision.outcome,
            scheduleSyncStatus = nextSyncStatus,
        )
    }

    private fun formatLocalDateKey(epochMs: Long, timeZone: TimeZone): String {
        val cal = GregorianCalendar(timeZone, Locale.ROOT).apply {
            timeInMillis = epochMs
        }
        return MotivationIdentifiers.formatLocalDate(
            cal.get(Calendar.YEAR),
            cal.get(Calendar.MONTH) + 1,
            cal.get(Calendar.DAY_OF_MONTH),
        )
    }
}

/**
 * Receives one-shot Personalized Motivational Notification broadcasts from
 * Android [AlarmManager], dispatches handling off the main thread via [goAsync]
 * onto a bounded, serialized, non-persistent executor, validates owner/date/
 * revision/planned-trigger/duplicate/stale rules, picks an offline message from
 * [MotivationalMessageCatalog], displays the notification, records delivery
 * history ONLY after confirmed posting, and chains the next valid alarm.
 */
class MotivationalNotificationAlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context?, intent: Intent?) {
        if (context == null || intent == null) {
            return
        }
        val payload = MotivationalAlarmPayload.fromIntent(intent)
        if (payload.action != MotivationalNotificationScheduler.ACTION_MOTIVATION_ALARM) {
            return
        }

        val pendingResult = goAsync() ?: return
        val appContext = context.applicationContext

        dispatchMotivationalAlarmAsync(
            pendingResult = MotivationalPendingResult { pendingResult.finish() },
            executor = ASYNC_EXECUTOR,
            work = {
                val store = MotivationalNotificationStore(
                    SharedPreferencesMotivationalStorage(appContext),
                )
                val scheduler = MotivationalNotificationScheduler(appContext, store)
                val notificationManager = MotivationalNotificationManager(appContext)
                val coordinator = MotivationalAlarmDeliveryCoordinator(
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
            Thread(runnable, "FitTrackMotivationAlarm").apply {
                isDaemon = true
            }
        }
    }
}
