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
    val errorCategory: String? = null,
)

data class HydrationAlarmScheduleResult(
    val scheduled: Boolean,
    val errorCategory: String? = null,
)

interface HydrationAlarmBackend {
    fun scheduleSingleAlarm(spec: HydrationAlarmIntentSpec): Boolean
    fun scheduleSingleAlarmDetailed(spec: HydrationAlarmIntentSpec): HydrationAlarmScheduleResult {
        val scheduled = scheduleSingleAlarm(spec)
        return HydrationAlarmScheduleResult(
            scheduled = scheduled,
            errorCategory = if (scheduled) null else HydrationDiagnosticErrorCategory.ALARM_SCHEDULE_FAILED,
        )
    }
    fun hasPendingAlarm(packageName: String): Boolean
    fun cancelPendingAlarm(packageName: String): Boolean
}

class AndroidHydrationAlarmBackend(
    context: Context,
) : HydrationAlarmBackend {
    private val appContext: Context = context.applicationContext
    private val alarmManager: AlarmManager? =
        appContext.getSystemService(Context.ALARM_SERVICE) as? AlarmManager

    override fun scheduleSingleAlarm(spec: HydrationAlarmIntentSpec): Boolean =
        scheduleSingleAlarmDetailed(spec).scheduled

    override fun scheduleSingleAlarmDetailed(spec: HydrationAlarmIntentSpec): HydrationAlarmScheduleResult {
        val manager = alarmManager ?: return HydrationAlarmScheduleResult(
            scheduled = false,
            errorCategory = HydrationDiagnosticErrorCategory.ALARM_MANAGER_UNAVAILABLE,
        )
        if (!cancelPendingAlarm(spec.packageName)) {
            return HydrationAlarmScheduleResult(
                scheduled = false,
                errorCategory = HydrationDiagnosticErrorCategory.ALARM_CANCEL_FAILED,
            )
        }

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
            return HydrationAlarmScheduleResult(
                scheduled = false,
                errorCategory = HydrationDiagnosticErrorCategory.PENDING_INTENT_FAILED,
            )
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
            HydrationAlarmScheduleResult(scheduled = true)
        } catch (_: SecurityException) {
            HydrationAlarmScheduleResult(
                scheduled = false,
                errorCategory = HydrationDiagnosticErrorCategory.SECURITY_EXCEPTION,
            )
        } catch (_: RuntimeException) {
            HydrationAlarmScheduleResult(
                scheduled = false,
                errorCategory = HydrationDiagnosticErrorCategory.ALARM_SCHEDULE_FAILED,
            )
        }
    }

    override fun hasPendingAlarm(packageName: String): Boolean {
        val noCreateFlags = noCreatePendingIntentFlags()
        return try {
            PendingIntent.getBroadcast(
                appContext,
                HydrationReminderScheduler.ALARM_INTENT_REQUEST_CODE,
                buildAlarmLookupIntent(packageName),
                noCreateFlags,
            ) != null
        } catch (_: RuntimeException) {
            false
        }
    }

    override fun cancelPendingAlarm(packageName: String): Boolean {
        val manager = alarmManager ?: return false
        val noCreateFlags = noCreatePendingIntentFlags()
        return try {
            val existing = PendingIntent.getBroadcast(
                appContext,
                HydrationReminderScheduler.ALARM_INTENT_REQUEST_CODE,
                buildAlarmLookupIntent(packageName),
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

    private fun buildAlarmLookupIntent(packageName: String): Intent =
        Intent(appContext, HydrationReminderAlarmReceiver::class.java).apply {
            action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM
            `package` = packageName
        }

    private fun noCreatePendingIntentFlags(): Int =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_NO_CREATE
        } else {
            PendingIntent.FLAG_NO_CREATE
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

    fun hasPendingAlarm(): Boolean = alarmBackend.hasPendingAlarm(packageName)

    fun syncSchedule(
        nowEpochMs: Long = clockMs(),
        timeZone: TimeZone = timeZoneProvider(),
        forceReschedule: Boolean = false,
        recordScheduledOutcome: Boolean = true,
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
        return applyPlan(
            ownerUserId = ownerId,
            plan = plan,
            nowEpochMs = nowEpochMs,
            forceReschedule = forceReschedule,
            recordScheduledOutcome = recordScheduledOutcome,
            activeStateSnapshot = activeState,
        )
    }

    fun applyPlan(
        ownerUserId: String,
        plan: HydrationReminderPlanDecision,
        nowEpochMs: Long = clockMs(),
        forceReschedule: Boolean = false,
        recordScheduledOutcome: Boolean = true,
        activeStateSnapshot: HydrationReminderActiveState? = null,
    ): HydrationScheduleSyncResult {
        val currentState = activeStateSnapshot ?: store.readActiveState()
        val triggerMs = plan.nextTriggerEpochMs
        val triggerKind = plan.nextTriggerKind

        if (plan.shouldClearSnooze) {
            store.updateScheduleRuntimeState(
                ownerUserId = ownerUserId,
                clearSnooze = true,
            )
        }

        if (!plan.shouldScheduleAlarm || triggerMs == null || triggerKind == null) {
            alarmBackend.cancelPendingAlarm(packageName)
            store.updateScheduleRuntimeState(
                ownerUserId = ownerUserId,
                clearNextPlannedTrigger = true,
                clearLastScheduledMetadata = true,
            )
            return HydrationScheduleSyncResult(
                status = HydrationScheduleSyncStatus.CANCELLED,
                plan = plan,
            )
        }

        val canPreserveExistingAlarm =
            !forceReschedule &&
                currentState.activeOwnerUserId == ownerUserId &&
                currentState.nextPlannedTriggerEpochMs == triggerMs &&
                triggerMs > nowEpochMs &&
                currentState.lastScheduledRevision == plan.scheduleRevision &&
                currentState.lastScheduledTriggerKind == triggerKind.id &&
                alarmBackend.hasPendingAlarm(packageName)

        if (canPreserveExistingAlarm) {
            return HydrationScheduleSyncResult(
                status = HydrationScheduleSyncStatus.SCHEDULED,
                plan = plan,
            )
        }

        // Cancel any previously pending alarm before scheduling a replacement.
        alarmBackend.cancelPendingAlarm(packageName)

        val intentSpec = buildAlarmIntentSpec(
            packageName = packageName,
            ownerUserId = ownerUserId,
            scheduleRevision = plan.scheduleRevision,
            triggerKind = triggerKind,
            plannedTriggerEpochMs = triggerMs,
            sdkInt = sdkInt,
        )

        val scheduleResult = try {
            alarmBackend.scheduleSingleAlarmDetailed(intentSpec)
        } catch (_: RuntimeException) {
            HydrationAlarmScheduleResult(
                scheduled = false,
                errorCategory = HydrationDiagnosticErrorCategory.ALARM_SCHEDULE_FAILED,
            )
        }

        if (!scheduleResult.scheduled) {
            val errorCategory = HydrationDiagnosticErrorCategory.sanitize(scheduleResult.errorCategory)
                ?: HydrationDiagnosticErrorCategory.ALARM_SCHEDULE_FAILED
            store.updateScheduleRuntimeState(
                ownerUserId = ownerUserId,
                clearNextPlannedTrigger = true,
                clearLastScheduledMetadata = true,
            )
            recordDiagnosticSafely {
                store.updateDeliveryDiagnostics(
                    ownerUserId = ownerUserId,
                    outcome = HydrationDeliveryOutcome.NEXT_ALARM_SCHEDULE_FAILED,
                    errorCategory = errorCategory,
                )
            }
            return HydrationScheduleSyncResult(
                status = HydrationScheduleSyncStatus.SCHEDULE_FAILED,
                plan = plan,
                message = "Android AlarmManager could not schedule the hydration reminder alarm.",
                errorCategory = errorCategory,
            )
        }

        store.updateScheduleRuntimeState(
            ownerUserId = ownerUserId,
            nextPlannedTriggerEpochMs = triggerMs,
            lastScheduledRevision = plan.scheduleRevision,
            lastScheduledTriggerKind = triggerKind.id,
        )
        if (recordScheduledOutcome) {
            recordDiagnosticSafely {
                store.updateDeliveryDiagnostics(
                    ownerUserId = ownerUserId,
                    outcome = HydrationDeliveryOutcome.ALARM_SCHEDULED,
                    clearErrorCategory = true,
                )
            }
        }
        return HydrationScheduleSyncResult(
            status = HydrationScheduleSyncStatus.SCHEDULED,
            plan = plan,
        )
    }

    fun cancelPendingAlarmOnly(): Boolean = alarmBackend.cancelPendingAlarm(packageName)

    private inline fun recordDiagnosticSafely(block: () -> Unit) {
        try {
            block()
        } catch (_: RuntimeException) {
            // Diagnostics must never block or fail alarm scheduling.
        }
    }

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
