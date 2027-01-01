package com.example.fittrack.workout

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import java.util.TimeZone
import java.util.concurrent.ExecutorService
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit
import kotlin.random.Random

data class WorkoutSystemEventResult(
    val handled: Boolean,
    val action: String?,
    val syncResult: WorkoutScheduleSyncResult? = null,
)

internal class WorkoutSystemEventCoordinator(
    private val store: WorkoutReminderStore,
    private val scheduler: WorkoutReminderScheduler,
    private val clockMs: () -> Long = { System.currentTimeMillis() },
    private val timeZoneProvider: () -> TimeZone = { TimeZone.getDefault() },
    private val randomProvider: () -> Random = { Random.Default },
) {
    fun handleAction(action: String?): WorkoutSystemEventResult {
        if (action == null || action !in SUPPORTED_ACTIONS) {
            return WorkoutSystemEventResult(
                handled = false,
                action = action,
            )
        }

        return WorkoutReminderStore.withExecutionLock {
            val activeState = store.readActiveState()
            if (
                !activeState.isSchemaSupported ||
                !activeState.hasActiveOwner ||
                activeState.activeOwnerUserId == null ||
                activeState.settings == null
            ) {
                scheduler.cancelPendingAlarm()
                return@withExecutionLock WorkoutSystemEventResult(
                    handled = true,
                    action = action,
                    syncResult = WorkoutScheduleSyncResult(
                        status = WorkoutScheduleSyncStatus.CANCELLED,
                        plan = null,
                    ),
                )
            }

            val nowMs = clockMs()
            val timeZone = timeZoneProvider()

            // Recover from backward device clock jumps or timezone changes so
            // future last-fired markers do not suppress upcoming valid slots.
            if (action == Intent.ACTION_TIME_CHANGED || action == Intent.ACTION_TIMEZONE_CHANGED) {
                store.clearFutureLastFired(
                    ownerUserId = activeState.activeOwnerUserId,
                    thresholdEpochMs = nowMs,
                )
            }

            // Reuses persisted daily slots when (dateKey, revision, timeZoneId,
            // configSignature) still match, skips past slots without bursting,
            // and recalculates cleanly on local-date or timezone changes.
            val syncResult = scheduler.syncSchedule(
                nowEpochMs = nowMs,
                timeZone = timeZone,
                forceReschedule = true,
                random = randomProvider(),
            )
            WorkoutSystemEventResult(
                handled = true,
                action = action,
                syncResult = syncResult,
            )
        }
    }

    companion object {
        val SUPPORTED_ACTIONS: Set<String> = setOf(
            Intent.ACTION_BOOT_COMPLETED,
            Intent.ACTION_MY_PACKAGE_REPLACED,
            Intent.ACTION_TIME_CHANGED,
            Intent.ACTION_TIMEZONE_CHANGED,
        )
    }
}

/**
 * Restores Gym and Cardio Reminder one-shot alarm scheduling across device
 * reboot, app updates, clock adjustments, and timezone changes without
 * regenerating persisted daily slots unnecessarily or posting missed bursts.
 */
class WorkoutReminderSystemReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context?, intent: Intent?) {
        if (context == null || intent == null) {
            return
        }
        val action = intent.action ?: return
        if (action !in WorkoutSystemEventCoordinator.SUPPORTED_ACTIONS) {
            return
        }

        val appContext = context.applicationContext
        val pendingResult = goAsync() ?: return

        dispatchWorkoutAlarmAsync(
            pendingResult = WorkoutPendingResult { pendingResult.finish() },
            executor = ASYNC_EXECUTOR,
            work = {
                val store = WorkoutReminderStore(SharedPreferencesWorkoutStorage(appContext))
                val scheduler = WorkoutReminderScheduler(appContext, store)
                val coordinator = WorkoutSystemEventCoordinator(
                    store = store,
                    scheduler = scheduler,
                )
                coordinator.handleAction(action)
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
            Thread(runnable, "FitTrackWorkoutSystem").apply {
                isDaemon = true
            }
        }
    }
}
