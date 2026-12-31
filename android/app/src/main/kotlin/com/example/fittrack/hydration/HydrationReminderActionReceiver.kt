package com.example.fittrack.hydration

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import java.util.TimeZone

data class HydrationSnoozeActionPayload(
    val action: String?,
    val snoozeMinutes: Int?,
    val ownerUserId: String?,
    val scheduleRevision: Long?,
) {
    companion object {
        fun fromIntent(intent: Intent?): HydrationSnoozeActionPayload {
            if (intent == null) {
                return HydrationSnoozeActionPayload(
                    action = null,
                    snoozeMinutes = null,
                    ownerUserId = null,
                    scheduleRevision = null,
                )
            }
            val rawMinutes = intent.getIntExtra(
                HydrationNotificationManager.EXTRA_ACTION_SNOOZE_MINUTES,
                -1,
            )
            val rawRevision = intent.getLongExtra(
                HydrationNotificationManager.EXTRA_SCHEDULE_REVISION,
                -1L,
            )
            return HydrationSnoozeActionPayload(
                action = intent.action,
                snoozeMinutes = rawMinutes.takeIf { it > 0 },
                ownerUserId = intent.getStringExtra(HydrationNotificationManager.EXTRA_OWNER_USER_ID),
                scheduleRevision = rawRevision.takeIf {
                    it >= HydrationReminderSettings.INITIAL_SCHEDULE_REVISION
                },
            )
        }
    }
}

enum class HydrationSnoozeActionOutcome(val id: String) {
    ACCEPTED("accepted"),
    REJECTED_MALFORMED("rejected_malformed"),
    REJECTED_NO_ACTIVE_OWNER("rejected_no_active_owner"),
    REJECTED_OWNER_MISMATCH("rejected_owner_mismatch"),
    REJECTED_DISABLED("rejected_disabled"),
    REJECTED_STALE_REVISION("rejected_stale_revision"),
    REJECTED_GOAL_REACHED("rejected_goal_reached"),
    REJECTED_OUTSIDE_ACTIVE_WINDOW("rejected_outside_active_window"),
}

data class HydrationSnoozeActionResult(
    val handled: Boolean,
    val outcome: HydrationSnoozeActionOutcome,
    val snoozeUntilEpochMs: Long? = null,
    val scheduleSyncStatus: HydrationScheduleSyncStatus? = null,
)

internal class HydrationSnoozeActionCoordinator(
    private val store: HydrationReminderStore,
    private val scheduler: HydrationReminderScheduler,
    private val notificationManager: HydrationNotificationManager,
    private val clockMs: () -> Long = { System.currentTimeMillis() },
    private val timeZoneProvider: () -> TimeZone = { TimeZone.getDefault() },
) {
    fun handleAction(payload: HydrationSnoozeActionPayload): HydrationSnoozeActionResult {
        if (payload.action != HydrationNotificationManager.ACTION_SNOOZE_HYDRATION) {
            return HydrationSnoozeActionResult(
                handled = false,
                outcome = HydrationSnoozeActionOutcome.REJECTED_MALFORMED,
            )
        }

        val duration = HydrationSnoozeDuration.fromMinutes(payload.snoozeMinutes)
            ?: return HydrationSnoozeActionResult(
                handled = false,
                outcome = HydrationSnoozeActionOutcome.REJECTED_MALFORMED,
            )

        return HydrationReminderStore.withExecutionLock {
            val activeState = store.readActiveState()
            val activeOwner = activeState.activeOwnerUserId
            val settings = activeState.settings
            if (!activeState.isSchemaSupported || !activeState.hasActiveOwner || activeOwner == null || settings == null) {
                // Dismiss only the hydration notification (42001); never open MainActivity.
                notificationManager.cancel()
                scheduler.cancelPendingAlarmOnly()
                return@withExecutionLock HydrationSnoozeActionResult(
                    handled = true,
                    outcome = HydrationSnoozeActionOutcome.REJECTED_NO_ACTIVE_OWNER,
                    scheduleSyncStatus = HydrationScheduleSyncStatus.CANCELLED,
                )
            }

            val nowMs = clockMs()
            val timeZone = timeZoneProvider()

            val normalizedExpectedOwner = HydrationIdentifiers.normalizeOwnerUuid(payload.ownerUserId)
            if (normalizedExpectedOwner == null || normalizedExpectedOwner != activeOwner) {
                val sync = scheduler.syncSchedule(nowEpochMs = nowMs, timeZone = timeZone)
                return@withExecutionLock HydrationSnoozeActionResult(
                    handled = true,
                    outcome = HydrationSnoozeActionOutcome.REJECTED_OWNER_MISMATCH,
                    scheduleSyncStatus = sync.status,
                )
            }

            // Dismiss only the hydration notification (42001); never open MainActivity.
            notificationManager.cancel()

            if (!settings.enabled) {
                scheduler.cancelPendingAlarmOnly()
                return@withExecutionLock HydrationSnoozeActionResult(
                    handled = true,
                    outcome = HydrationSnoozeActionOutcome.REJECTED_DISABLED,
                    scheduleSyncStatus = HydrationScheduleSyncStatus.CANCELLED,
                )
            }

            if (payload.scheduleRevision == null || payload.scheduleRevision != settings.scheduleRevision) {
                val sync = scheduler.syncSchedule(nowEpochMs = nowMs, timeZone = timeZone)
                return@withExecutionLock HydrationSnoozeActionResult(
                    handled = true,
                    outcome = HydrationSnoozeActionOutcome.REJECTED_STALE_REVISION,
                    scheduleSyncStatus = sync.status,
                )
            }

            val decision = HydrationReminderPlanner.computeSnooze(
                HydrationSnoozeRequest(
                    activeOwnerUserId = activeOwner,
                    settings = settings,
                    nowEpochMs = nowMs,
                    duration = duration,
                    timeZone = timeZone,
                    hydrationSnapshot = activeState.hydrationSnapshot,
                ),
            )

            when (decision) {
                is HydrationSnoozeDecision.Accepted -> {
                    store.updateScheduleRuntimeState(
                        ownerUserId = activeOwner,
                        snoozeUntilEpochMs = decision.snoozeUntilEpochMs,
                    )
                    val sync = scheduler.applyPlan(
                        ownerUserId = activeOwner,
                        plan = decision.nextPlan,
                    )
                    HydrationSnoozeActionResult(
                        handled = true,
                        outcome = HydrationSnoozeActionOutcome.ACCEPTED,
                        snoozeUntilEpochMs = decision.snoozeUntilEpochMs,
                        scheduleSyncStatus = sync.status,
                    )
                }
                is HydrationSnoozeDecision.Rejected -> {
                    store.updateScheduleRuntimeState(
                        ownerUserId = activeOwner,
                        clearSnooze = true,
                    )
                    val sync = scheduler.applyPlan(
                        ownerUserId = activeOwner,
                        plan = decision.nextPlan,
                    )
                    val outcome = when (decision.reason) {
                        HydrationSnoozeRejectionReason.NO_ACTIVE_OWNER ->
                            HydrationSnoozeActionOutcome.REJECTED_NO_ACTIVE_OWNER
                        HydrationSnoozeRejectionReason.REMINDERS_DISABLED ->
                            HydrationSnoozeActionOutcome.REJECTED_DISABLED
                        HydrationSnoozeRejectionReason.DAILY_GOAL_REACHED ->
                            HydrationSnoozeActionOutcome.REJECTED_GOAL_REACHED
                        HydrationSnoozeRejectionReason.OUTSIDE_ACTIVE_WINDOW ->
                            HydrationSnoozeActionOutcome.REJECTED_OUTSIDE_ACTIVE_WINDOW
                    }
                    HydrationSnoozeActionResult(
                        handled = true,
                        outcome = outcome,
                        scheduleSyncStatus = sync.status,
                    )
                }
            }
        }
    }
}

/**
 * Handles background quick-snooze notification actions (`15m`, `30m`, `1h`)
 * without opening [com.example.fittrack.MainActivity].
 */
class HydrationReminderActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context?, intent: Intent?) {
        if (context == null || intent == null) {
            return
        }
        val payload = HydrationSnoozeActionPayload.fromIntent(intent)
        if (payload.action != HydrationNotificationManager.ACTION_SNOOZE_HYDRATION) {
            return
        }

        val appContext = context.applicationContext
        var store: HydrationReminderStore? = null
        try {
            store = HydrationReminderStore(appContext)
            val scheduler = HydrationReminderScheduler(appContext, store)
            val notificationManager = HydrationNotificationManager(appContext)
            val coordinator = HydrationSnoozeActionCoordinator(
                store = store,
                scheduler = scheduler,
                notificationManager = notificationManager,
            )
            coordinator.handleAction(payload)
        } catch (_: RuntimeException) {
            store?.recordActiveOwnerErrorBestEffort(
                outcome = HydrationDeliveryOutcome.NEXT_ALARM_SCHEDULE_FAILED,
                errorCategory = HydrationDiagnosticErrorCategory.SNOOZE_RUNTIME_ERROR,
            )
        }
    }
}
