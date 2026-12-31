package com.example.fittrack.nutrition

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import java.util.TimeZone
import java.util.concurrent.ExecutorService
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit

data class NutritionSystemEventResult(
    val handled: Boolean,
    val action: String?,
    val syncResult: NutritionAllMealsSyncResult? = null,
)

internal class NutritionSystemEventCoordinator(
    private val store: NutritionReminderStore,
    private val scheduler: NutritionReminderScheduler,
    private val clockMs: () -> Long = { System.currentTimeMillis() },
    private val timeZoneProvider: () -> TimeZone = { TimeZone.getDefault() },
) {
    fun handleAction(action: String?): NutritionSystemEventResult {
        if (action == null || action !in SUPPORTED_ACTIONS) {
            return NutritionSystemEventResult(
                handled = false,
                action = action,
            )
        }

        return NutritionReminderStore.withExecutionLock {
            val activeState = store.readActiveState()
            val activeOwner = activeState.activeOwnerUserId
            if (!activeState.isSchemaSupported ||
                !activeState.hasActiveOwner ||
                activeOwner == null ||
                activeState.settings == null
            ) {
                scheduler.cancelAllPendingAlarms()
                return@withExecutionLock NutritionSystemEventResult(
                    handled = true,
                    action = action,
                    syncResult = null,
                )
            }

            val nowMs = clockMs()
            val timeZone = timeZoneProvider()

            // If the user moved the device clock backward or shifted timezones so a
            // stored fired date/timestamp lies strictly in the future, clear only
            // that stale future marker so upcoming scheduled reminders are not
            // suppressed on the new local date. Never posts missed notifications.
            if (action == Intent.ACTION_TIME_CHANGED || action == Intent.ACTION_TIMEZONE_CHANGED) {
                val currentDateKey = NutritionReminderPlanner.formatLocalDateKey(nowMs, timeZone)
                for (meal in NutritionMealType.entries) {
                    val runtime = activeState.runtimeStateFor(meal)
                    val clearFutureDate = runtime.lastFiredDateKey != null &&
                        runtime.lastFiredDateKey > currentDateKey
                    val clearFutureSlot = runtime.lastFiredSlotEpochMs != null &&
                        runtime.lastFiredSlotEpochMs > nowMs
                    if (clearFutureDate || clearFutureSlot) {
                        store.updateMealRuntimeState(
                            ownerUserId = activeOwner,
                            meal = meal,
                            clearLastFiredDateKey = clearFutureDate,
                            clearLastFiredSlotEpochMs = clearFutureSlot,
                        )
                    }
                }
            }

            val syncResult = scheduler.syncAllMeals(
                nowEpochMs = nowMs,
                timeZone = timeZone,
                forceReschedule = true,
            )
            NutritionSystemEventResult(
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
 * Restores Nutrition Meal Reminder one-shot alarm scheduling across device
 * reboot, app updates, clock changes, and time-zone changes without posting
 * missed reminders or modifying Hydration / Step Tracking schedules.
 */
class NutritionReminderSystemReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context?, intent: Intent?) {
        if (context == null || intent == null) {
            return
        }
        val action = intent.action ?: return
        if (action !in NutritionSystemEventCoordinator.SUPPORTED_ACTIONS) {
            return
        }

        val appContext = context.applicationContext
        val pendingResult = goAsync() ?: return

        dispatchNutritionAlarmAsync(
            pendingResult = NutritionPendingResult { pendingResult.finish() },
            executor = ASYNC_EXECUTOR,
            work = {
                val store = NutritionReminderStore(appContext)
                val scheduler = NutritionReminderScheduler(appContext, store)
                val coordinator = NutritionSystemEventCoordinator(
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
            Thread(runnable, "FitTrackNutritionSystem").apply {
                isDaemon = true
            }
        }
    }
}
