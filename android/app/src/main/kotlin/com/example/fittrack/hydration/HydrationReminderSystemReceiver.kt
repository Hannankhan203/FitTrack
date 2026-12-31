package com.example.fittrack.hydration

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import java.util.TimeZone

data class HydrationSystemEventResult(
    val handled: Boolean,
    val action: String?,
    val scheduleSyncStatus: HydrationScheduleSyncStatus? = null,
)

internal class HydrationSystemEventCoordinator(
    private val store: HydrationReminderStore,
    private val scheduler: HydrationReminderScheduler,
    private val clockMs: () -> Long = { System.currentTimeMillis() },
    private val timeZoneProvider: () -> TimeZone = { TimeZone.getDefault() },
) {
    fun handleAction(action: String?): HydrationSystemEventResult {
        if (action == null || action !in SUPPORTED_ACTIONS) {
            return HydrationSystemEventResult(
                handled = false,
                action = action,
            )
        }

        return HydrationReminderStore.withExecutionLock {
            val activeState = store.readActiveState()
            val activeOwner = activeState.activeOwnerUserId
            if (!activeState.isSchemaSupported || !activeState.hasActiveOwner || activeOwner == null) {
                scheduler.cancelPendingAlarmOnly()
                return@withExecutionLock HydrationSystemEventResult(
                    handled = true,
                    action = action,
                    scheduleSyncStatus = HydrationScheduleSyncStatus.CANCELLED,
                )
            }

            val nowMs = clockMs()
            val timeZone = timeZoneProvider()

            if (action == Intent.ACTION_BOOT_COMPLETED &&
                (activeState.preservedOverdueTriggerEpochMs != null ||
                    activeState.preservedOverdueRevision != null ||
                    activeState.preservedOverdueTriggerKind != null ||
                    activeState.preservedOverdueRequestCode != null)
            ) {
                store.updateScheduleRuntimeState(
                    ownerUserId = activeOwner,
                    clearPreservedOverdue = true,
                )
            }

            // If the user adjusted the device clock backward or changed timezone,
            // clear future lastFiredSlot and stale snooze timestamps so upcoming
            // regular slots are not suppressed across hours.
            if (action == Intent.ACTION_TIME_CHANGED || action == Intent.ACTION_TIMEZONE_CHANGED) {
                val clearLastFired = activeState.lastFiredSlotEpochMs != null &&
                    activeState.lastFiredSlotEpochMs > nowMs
                val clearLastAttempted = activeState.lastAttemptedSlotEpochMs != null &&
                    activeState.lastAttemptedSlotEpochMs > nowMs
                val snoozeUntil = activeState.snoozeUntilEpochMs
                val clearSnooze = snoozeUntil != null && (
                    action == Intent.ACTION_TIMEZONE_CHANGED ||
                        snoozeUntil > nowMs + HydrationSnoozeDuration.MINUTES_60.durationMs
                    )
                if (clearLastFired || clearLastAttempted || clearSnooze) {
                    store.updateScheduleRuntimeState(
                        ownerUserId = activeOwner,
                        clearSnooze = clearSnooze,
                        clearLastFiredSlot = clearLastFired,
                        clearLastAttemptedSlot = clearLastAttempted,
                    )
                }
            }

            val sync = scheduler.syncSchedule(
                nowEpochMs = nowMs,
                timeZone = timeZone,
                forceReschedule = true,
            )
            HydrationSystemEventResult(
                handled = true,
                action = action,
                scheduleSyncStatus = sync.status,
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
 * Restores single-next-alarm hydration reminder scheduling across device boot,
 * app updates, manual clock adjustments, and timezone changes without bursting
 * missed reminders or interfering with FitTrack's step foreground service.
 */
class HydrationReminderSystemReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context?, intent: Intent?) {
        if (context == null || intent == null) {
            return
        }
        val action = intent.action ?: return
        if (action !in HydrationSystemEventCoordinator.SUPPORTED_ACTIONS) {
            return
        }

        val appContext = context.applicationContext
        var store: HydrationReminderStore? = null
        try {
            store = HydrationReminderStore(appContext)
            val scheduler = HydrationReminderScheduler(appContext, store)
            val coordinator = HydrationSystemEventCoordinator(
                store = store,
                scheduler = scheduler,
            )
            coordinator.handleAction(action)
        } catch (_: RuntimeException) {
            store?.recordActiveOwnerErrorBestEffort(
                outcome = HydrationDeliveryOutcome.NEXT_ALARM_SCHEDULE_FAILED,
                errorCategory = HydrationDiagnosticErrorCategory.SYSTEM_RECOVERY_ERROR,
            )
        }
    }
}
