package com.example.fittrack.hydration

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import java.util.TimeZone

data class HydrationAlarmIntentSpec(
    val packageName: String,
    val receiverClassName: String,
    val action: String,
    val requestCode: Int,
    val flags: Int,
    val ownerUserId: String,
    val scheduleRevision: Long,
    val triggerKind: HydrationTriggerKind,
    val plannedTriggerEpochMs: Long,
)

enum class HydrationScheduleSyncStatus(val id: String) {
    SCHEDULED("scheduled"),
    CANCELLED("cancelled"),
    SCHEDULE_FAILED("schedule_failed"),
}

data class HydrationScheduleSyncResult(
    val status: HydrationScheduleSyncStatus,
    val plan: HydrationReminderPlanDecision? = null,
    val message: String? = null,
)

interface HydrationAlarmBackend {
    fun scheduleSingleAlarm(spec: HydrationAlarmIntentSpec): Boolean
    fun cancelPendingAlarm(packageName: String): Boolean
}

class AndroidHydrationAlarmBackend(
    context: Context,
) : HydrationAlarmBackend {
    private val appContext: Context = context.applicationContext
    private val alarmManager: AlarmManager? =
        appContext.getSystemService(Context.ALARM_SERVICE) as? AlarmManager

    override fun scheduleSingleAlarm(spec: HydrationAlarmIntentSpec): Boolean {
        val manager = alarmManager ?: return false
        cancelPendingAlarm(spec.packageName)

        val intent = Intent(appContext, HydrationReminderAlarmReceiver::class.java).apply {
            action = spec.action
            `package` = spec.packageName
            putExtra(HydrationReminderScheduler.EXTRA_OWNER_USER_ID, spec.ownerUserId)
            putExtra(HydrationReminderScheduler.EXTRA_SCHEDULE_REVISION, spec.scheduleRevision)
            putExtra(HydrationReminderScheduler.EXTRA_TRIGGER_KIND, spec.triggerKind.id)
            putExtra(
                HydrationReminderScheduler.EXTRA_PLANNED_TRIGGER_EPOCH_MS,
                spec.plannedTriggerEpochMs,
            )
        }
        val pendingIntent = try {
            PendingIntent.getBroadcast(
                appContext,
                spec.requestCode,
                intent,
                spec.flags,
            )
        } catch (_: RuntimeException) {
            return false
        }

        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                manager.setAndAllowWhileIdle(
                    AlarmManager.RTC_WAKEUP,
                    spec.plannedTriggerEpochMs,
                    pendingIntent,
                )
            } else {
                manager.set(
                    AlarmManager.RTC_WAKEUP,
                    spec.plannedTriggerEpochMs,
                    pendingIntent,
                )
            }
            true
        } catch (_: SecurityException) {
            false
        } catch (_: RuntimeException) {
            false
        }
    }

    override fun cancelPendingAlarm(packageName: String): Boolean {
        val manager = alarmManager ?: return false
        val intent = Intent(appContext, HydrationReminderAlarmReceiver::class.java).apply {
            action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM
            `package` = packageName
        }
        val noCreateFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_NO_CREATE
        } else {
            PendingIntent.FLAG_NO_CREATE
        }
        return try {
            val existing = PendingIntent.getBroadcast(
                appContext,
                HydrationReminderScheduler.ALARM_INTENT_REQUEST_CODE,
                intent,
                noCreateFlags,
            )
            if (existing != null) {
                manager.cancel(existing)
                existing.cancel()
            }
            true
        } catch (_: RuntimeException) {
            false
        }
    }
}

/**
 * Single-next-alarm Android [AlarmManager] scheduler backed by
 * [HydrationReminderPlanner] and [HydrationReminderStore].
 *
 * Guarantees:
 * - Never schedules repeating alarms.
 * - Never requests `SCHEDULE_EXACT_ALARM` or `USE_EXACT_ALARM`.
 * - Cancels any prior pending hydration alarm before scheduling a replacement.
 * - Preserves persisted reminder settings even if Android refuses or fails an alarm write.
 */
class HydrationReminderScheduler internal constructor(
    private val packageName: String,
    private val store: HydrationReminderStore,
    private val alarmBackend: HydrationAlarmBackend,
    private val clockMs: () -> Long = { System.currentTimeMillis() },
    private val timeZoneProvider: () -> TimeZone = { TimeZone.getDefault() },
    private val sdkInt: Int = Build.VERSION.SDK_INT,
) {
    constructor(
        context: Context,
        store: HydrationReminderStore = HydrationReminderStore(context),
    ) : this(
        packageName = context.applicationContext.packageName,
        store = store,
        alarmBackend = AndroidHydrationAlarmBackend(context),
    )

    fun syncSchedule(
        nowEpochMs: Long = clockMs(),
        timeZone: TimeZone = timeZoneProvider(),
    ): HydrationScheduleSyncResult {
        val activeState = store.readActiveState()
        val ownerId = activeState.activeOwnerUserId
        val settings = activeState.settings
        if (!activeState.isSchemaSupported || ownerId == null || settings == null) {
            alarmBackend.cancelPendingAlarm(packageName)
            return HydrationScheduleSyncResult(
                status = HydrationScheduleSyncStatus.CANCELLED,
                plan = null,
            )
        }

        val plan = HydrationReminderPlanner.plan(
            HydrationReminderPlanInput(
                activeOwnerUserId = ownerId,
                settings = settings,
                nowEpochMs = nowEpochMs,
                timeZone = timeZone,
                hydrationSnapshot = activeState.hydrationSnapshot,
                snoozeUntilEpochMs = activeState.snoozeUntilEpochMs,
            ),
        )
        return applyPlan(ownerUserId = ownerId, plan = plan)
    }

    fun applyPlan(
        ownerUserId: String,
        plan: HydrationReminderPlanDecision,
    ): HydrationScheduleSyncResult {
        // Cancel any previously pending alarm before evaluating replacement.
        alarmBackend.cancelPendingAlarm(packageName)

        if (plan.shouldClearSnooze) {
            store.updateScheduleRuntimeState(
                ownerUserId = ownerUserId,
                clearSnooze = true,
            )
        }

        val triggerMs = plan.nextTriggerEpochMs
        val triggerKind = plan.nextTriggerKind
        if (!plan.shouldScheduleAlarm || triggerMs == null || triggerKind == null) {
            store.updateScheduleRuntimeState(
                ownerUserId = ownerUserId,
                clearNextPlannedTrigger = true,
            )
            return HydrationScheduleSyncResult(
                status = HydrationScheduleSyncStatus.CANCELLED,
                plan = plan,
            )
        }

        val intentSpec = buildAlarmIntentSpec(
            packageName = packageName,
            ownerUserId = ownerUserId,
            scheduleRevision = plan.scheduleRevision,
            triggerKind = triggerKind,
            plannedTriggerEpochMs = triggerMs,
            sdkInt = sdkInt,
        )

        val scheduled = try {
            alarmBackend.scheduleSingleAlarm(intentSpec)
        } catch (_: RuntimeException) {
            false
        }

        if (!scheduled) {
            store.updateScheduleRuntimeState(
                ownerUserId = ownerUserId,
                clearNextPlannedTrigger = true,
            )
            return HydrationScheduleSyncResult(
                status = HydrationScheduleSyncStatus.SCHEDULE_FAILED,
                plan = plan,
                message = "Android AlarmManager could not schedule the hydration reminder alarm.",
            )
        }

        store.updateScheduleRuntimeState(
            ownerUserId = ownerUserId,
            nextPlannedTriggerEpochMs = triggerMs,
        )
        return HydrationScheduleSyncResult(
            status = HydrationScheduleSyncStatus.SCHEDULED,
            plan = plan,
        )
    }

    fun cancelPendingAlarmOnly(): Boolean = alarmBackend.cancelPendingAlarm(packageName)

    companion object {
        const val ALARM_INTENT_REQUEST_CODE = HydrationNotificationManager.ALARM_INTENT_REQUEST_CODE
        const val ACTION_HYDRATION_ALARM =
            "com.example.fittrack.hydration.action.ALARM_TRIGGER"
        const val EXTRA_OWNER_USER_ID = HydrationNotificationManager.EXTRA_OWNER_USER_ID
        const val EXTRA_SCHEDULE_REVISION = HydrationNotificationManager.EXTRA_SCHEDULE_REVISION
        const val EXTRA_TRIGGER_KIND = "extra_hydration_trigger_kind"
        const val EXTRA_PLANNED_TRIGGER_EPOCH_MS = "extra_hydration_planned_trigger_epoch_ms"

        fun buildAlarmIntentSpec(
            packageName: String,
            ownerUserId: String,
            scheduleRevision: Long,
            triggerKind: HydrationTriggerKind,
            plannedTriggerEpochMs: Long,
            sdkInt: Int = Build.VERSION.SDK_INT,
        ): HydrationAlarmIntentSpec = HydrationAlarmIntentSpec(
            packageName = packageName,
            receiverClassName = HydrationReminderAlarmReceiver::class.java.name,
            action = ACTION_HYDRATION_ALARM,
            requestCode = ALARM_INTENT_REQUEST_CODE,
            flags = HydrationNotificationManager.pendingIntentFlags(sdkInt),
            ownerUserId = ownerUserId,
            scheduleRevision = scheduleRevision,
            triggerKind = triggerKind,
            plannedTriggerEpochMs = plannedTriggerEpochMs,
        )
    }
}
