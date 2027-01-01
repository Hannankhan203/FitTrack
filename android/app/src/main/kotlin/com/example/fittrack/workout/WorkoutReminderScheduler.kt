package com.example.fittrack.workout

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import java.util.TimeZone
import kotlin.random.Random

data class WorkoutAlarmIntentSpec(
    val packageName: String,
    val receiverClassName: String,
    val action: String,
    val requestCode: Int,
    val flags: Int,
    val ownerUserId: String,
    val scheduleRevision: Long,
    val scheduledDateKey: String,
    val plannedTriggerEpochMs: Long,
)

enum class WorkoutScheduleSyncStatus(val id: String) {
    SCHEDULED("scheduled"),
    CANCELLED("cancelled"),
    SCHEDULE_FAILED("schedule_failed"),
}

data class WorkoutScheduleSyncResult(
    val status: WorkoutScheduleSyncStatus,
    val plan: WorkoutReminderPlanDecision? = null,
    val errorCategory: String? = null,
)

data class WorkoutAlarmScheduleResult(
    val scheduled: Boolean,
    val errorCategory: String? = null,
    val assignedRequestCode: Int? = null,
)

interface WorkoutAlarmBackend {
    fun scheduleSingleAlarm(spec: WorkoutAlarmIntentSpec): WorkoutAlarmScheduleResult
    fun hasPendingAlarm(packageName: String): Boolean
    fun cancelPendingAlarm(packageName: String): Boolean
}

internal interface WorkoutAlarmToken {
    fun cancel()
}

internal interface WorkoutPlatformAlarmGateway {
    fun hasAlarmManager(): Boolean
    fun findBroadcastToken(packageName: String, requestCode: Int, flags: Int): WorkoutAlarmToken?
    fun createBroadcastToken(spec: WorkoutAlarmIntentSpec, requestCode: Int): WorkoutAlarmToken
    fun setAndAllowWhileIdleOrSet(triggerAtMillis: Long, token: WorkoutAlarmToken)
    fun cancelAlarmAndToken(token: WorkoutAlarmToken)
}

private class AndroidWorkoutAlarmToken(
    val pendingIntent: PendingIntent,
) : WorkoutAlarmToken {
    override fun cancel() {
        pendingIntent.cancel()
    }
}

private class AndroidWorkoutPlatformAlarmGateway(
    private val appContext: Context,
) : WorkoutPlatformAlarmGateway {
    private val alarmManager: AlarmManager? =
        appContext.getSystemService(Context.ALARM_SERVICE) as? AlarmManager

    override fun hasAlarmManager(): Boolean = alarmManager != null

    override fun findBroadcastToken(
        packageName: String,
        requestCode: Int,
        flags: Int,
    ): WorkoutAlarmToken? {
        val intent = Intent(WorkoutReminderScheduler.ACTION_WORKOUT_ALARM).apply {
            component = ComponentName(
                packageName,
                WorkoutReminderScheduler.ALARM_RECEIVER_CLASS_NAME,
            )
            `package` = packageName
        }
        val existing = PendingIntent.getBroadcast(appContext, requestCode, intent, flags) ?: return null
        return AndroidWorkoutAlarmToken(existing)
    }

    override fun createBroadcastToken(
        spec: WorkoutAlarmIntentSpec,
        requestCode: Int,
    ): WorkoutAlarmToken {
        val intent = Intent(spec.action).apply {
            component = ComponentName(spec.packageName, spec.receiverClassName)
            `package` = spec.packageName
            putExtra(WorkoutReminderScheduler.EXTRA_OWNER_USER_ID, spec.ownerUserId)
            putExtra(WorkoutReminderScheduler.EXTRA_SCHEDULE_REVISION, spec.scheduleRevision)
            putExtra(WorkoutReminderScheduler.EXTRA_SCHEDULED_DATE_KEY, spec.scheduledDateKey)
            putExtra(
                WorkoutReminderScheduler.EXTRA_PLANNED_TRIGGER_EPOCH_MS,
                spec.plannedTriggerEpochMs,
            )
        }
        val pendingIntent = PendingIntent.getBroadcast(
            appContext,
            requestCode,
            intent,
            spec.flags,
        ) ?: throw IllegalStateException("PendingIntent.getBroadcast returned null.")
        return AndroidWorkoutAlarmToken(pendingIntent)
    }

    override fun setAndAllowWhileIdleOrSet(
        triggerAtMillis: Long,
        token: WorkoutAlarmToken,
    ) {
        val manager = alarmManager ?: throw IllegalStateException("AlarmManager unavailable.")
        val pendingIntent = (token as AndroidWorkoutAlarmToken).pendingIntent
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            manager.setAndAllowWhileIdle(
                AlarmManager.RTC_WAKEUP,
                triggerAtMillis,
                pendingIntent,
            )
        } else {
            manager.set(
                AlarmManager.RTC_WAKEUP,
                triggerAtMillis,
                pendingIntent,
            )
        }
    }

    override fun cancelAlarmAndToken(token: WorkoutAlarmToken) {
        val pendingIntent = (token as AndroidWorkoutAlarmToken).pendingIntent
        try {
            alarmManager?.cancel(pendingIntent)
        } finally {
            pendingIntent.cancel()
        }
    }
}

/**
 * Single-pending-alarm backend rotating safely across request codes `44003` and
 * `44004` so an existing registration stays intact until its replacement alarm
 * succeeds, and retiring the obsolete slot immediately afterward to prevent
 * duplicate PendingIntents.
 */
class AndroidWorkoutAlarmBackend internal constructor(
    private val gateway: WorkoutPlatformAlarmGateway,
    private val sdkInt: Int = Build.VERSION.SDK_INT,
) : WorkoutAlarmBackend {

    constructor(context: Context) : this(
        gateway = AndroidWorkoutPlatformAlarmGateway(context.applicationContext),
        sdkInt = Build.VERSION.SDK_INT,
    )

    override fun scheduleSingleAlarm(spec: WorkoutAlarmIntentSpec): WorkoutAlarmScheduleResult {
        if (!gateway.hasAlarmManager()) {
            return WorkoutAlarmScheduleResult(
                scheduled = false,
                errorCategory = ERROR_ALARM_MANAGER_UNAVAILABLE,
            )
        }

        val noCreateFlags = noCreatePendingIntentFlags()
        val existingBySlot = linkedMapOf<Int, WorkoutAlarmToken>()
        for (requestCode in ALL_ALARM_SLOT_REQUEST_CODES) {
            val token = try {
                gateway.findBroadcastToken(spec.packageName, requestCode, noCreateFlags)
            } catch (_: RuntimeException) {
                null
            }
            if (token != null) {
                existingBySlot[requestCode] = token
            }
        }

        // Prefer an unused slot so the existing alarm stays intact if scheduling fails.
        val targetRequestCode = ALL_ALARM_SLOT_REQUEST_CODES.firstOrNull { it !in existingBySlot }
            ?: ALL_ALARM_SLOT_REQUEST_CODES.first()
        val tokenInTargetSlot = existingBySlot.remove(targetRequestCode)
        if (tokenInTargetSlot != null) {
            try {
                gateway.cancelAlarmAndToken(tokenInTargetSlot)
            } catch (_: RuntimeException) {
                return WorkoutAlarmScheduleResult(
                    scheduled = false,
                    errorCategory = ERROR_ALARM_CANCEL_FAILED,
                )
            }
        }

        val newToken = try {
            gateway.createBroadcastToken(spec, targetRequestCode)
        } catch (_: SecurityException) {
            return WorkoutAlarmScheduleResult(
                scheduled = false,
                errorCategory = ERROR_SECURITY_EXCEPTION,
            )
        } catch (_: RuntimeException) {
            return WorkoutAlarmScheduleResult(
                scheduled = false,
                errorCategory = ERROR_PENDING_INTENT_FAILED,
            )
        }

        try {
            gateway.setAndAllowWhileIdleOrSet(spec.plannedTriggerEpochMs, newToken)
        } catch (_: SecurityException) {
            cancelTokenSafely(newToken)
            return WorkoutAlarmScheduleResult(
                scheduled = false,
                errorCategory = ERROR_SECURITY_EXCEPTION,
            )
        } catch (_: RuntimeException) {
            cancelTokenSafely(newToken)
            return WorkoutAlarmScheduleResult(
                scheduled = false,
                errorCategory = ERROR_ALARM_SCHEDULE_FAILED,
            )
        }

        // Retire any obsolete registration strictly after replacement succeeds.
        for (obsoleteToken in existingBySlot.values) {
            cancelTokenSafely(obsoleteToken)
        }
        return WorkoutAlarmScheduleResult(
            scheduled = true,
            assignedRequestCode = targetRequestCode,
        )
    }

    override fun hasPendingAlarm(packageName: String): Boolean {
        val noCreateFlags = noCreatePendingIntentFlags()
        return ALL_ALARM_SLOT_REQUEST_CODES.any { requestCode ->
            try {
                gateway.findBroadcastToken(packageName, requestCode, noCreateFlags) != null
            } catch (_: RuntimeException) {
                false
            }
        }
    }

    override fun cancelPendingAlarm(packageName: String): Boolean {
        if (!gateway.hasAlarmManager()) {
            return false
        }
        val noCreateFlags = noCreatePendingIntentFlags()
        var allSucceeded = true
        for (requestCode in ALL_ALARM_SLOT_REQUEST_CODES) {
            try {
                val existing = gateway.findBroadcastToken(packageName, requestCode, noCreateFlags)
                if (existing != null) {
                    gateway.cancelAlarmAndToken(existing)
                }
            } catch (_: RuntimeException) {
                allSucceeded = false
            }
        }
        return allSucceeded
    }

    private fun cancelTokenSafely(token: WorkoutAlarmToken) {
        try {
            gateway.cancelAlarmAndToken(token)
        } catch (_: RuntimeException) {
            // Best-effort cleanup must not mask scheduling outcome.
        }
    }

    private fun noCreatePendingIntentFlags(): Int =
        if (sdkInt >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_NO_CREATE
        } else {
            PendingIntent.FLAG_NO_CREATE
        }

    companion object {
        const val ERROR_ALARM_MANAGER_UNAVAILABLE = "alarm_manager_unavailable"
        const val ERROR_ALARM_CANCEL_FAILED = "alarm_cancel_failed"
        const val ERROR_PENDING_INTENT_FAILED = "pending_intent_failed"
        const val ERROR_SECURITY_EXCEPTION = "security_exception"
        const val ERROR_ALARM_SCHEDULE_FAILED = "alarm_schedule_failed"

        internal val ALL_ALARM_SLOT_REQUEST_CODES: List<Int> = listOf(
            WorkoutReminderScheduler.ALARM_INTENT_REQUEST_CODE,
            WorkoutReminderScheduler.ALT_ALARM_INTENT_REQUEST_CODE,
        )
    }
}

/**
 * Single-next-alarm Android [AlarmManager] scheduler backed by
 * [WorkoutReminderPlanner] and [WorkoutReminderStore].
 *
 * Guarantees:
 * - Never schedules repeating alarms.
 * - Never requests `SCHEDULE_EXACT_ALARM` or `USE_EXACT_ALARM`.
 * - Uses `setAndAllowWhileIdle(RTC_WAKEUP, ...)` on API 23+ with `set(...)` fallback.
 * - Persists regenerated randomized daily slots only when inputs change, keeping
 *   same-day and next-day schedules stable across repeated syncs and reboots.
 * - Stops scheduling on disabled state, sign-out, unsupported schema, or when no
 *   eligible future weekday remains (including completed-today terminal state).
 */
class WorkoutReminderScheduler internal constructor(
    private val packageName: String,
    private val store: WorkoutReminderStore,
    private val alarmBackend: WorkoutAlarmBackend,
    private val clockMs: () -> Long = { System.currentTimeMillis() },
    private val timeZoneProvider: () -> TimeZone = { TimeZone.getDefault() },
    private val sdkInt: Int = Build.VERSION.SDK_INT,
    private val randomProvider: () -> Random = { Random.Default },
) {
    constructor(
        context: Context,
        store: WorkoutReminderStore = WorkoutReminderStore(
            SharedPreferencesWorkoutStorage(context.applicationContext),
        ),
    ) : this(
        packageName = context.applicationContext.packageName,
        store = store,
        alarmBackend = AndroidWorkoutAlarmBackend(context.applicationContext),
    )

    fun hasPendingAlarm(): Boolean = WorkoutReminderStore.withExecutionLock {
        alarmBackend.hasPendingAlarm(packageName)
    }

    fun cancelPendingAlarm(): Boolean = WorkoutReminderStore.withExecutionLock {
        alarmBackend.cancelPendingAlarm(packageName)
    }

    fun syncSchedule(
        nowEpochMs: Long = clockMs(),
        timeZone: TimeZone = timeZoneProvider(),
        forceReschedule: Boolean = false,
        random: Random = randomProvider(),
    ): WorkoutScheduleSyncResult = WorkoutReminderStore.withExecutionLock {
        val activeState = store.readActiveState()
        val ownerId = activeState.activeOwnerUserId
        val settings = activeState.settings
        if (!activeState.isSchemaSupported || ownerId == null || settings == null) {
            alarmBackend.cancelPendingAlarm(packageName)
            return@withExecutionLock WorkoutScheduleSyncResult(
                status = WorkoutScheduleSyncStatus.CANCELLED,
                plan = null,
            )
        }

        val clearedFutureLastFired = store.clearFutureLastFired(
            ownerUserId = ownerId,
            thresholdEpochMs = nowEpochMs + WorkoutReminderPlanner.DEFAULT_EARLY_TOLERANCE_MS,
        )
        val runtime = if (clearedFutureLastFired.succeeded && clearedFutureLastFired.value) {
            store.readActiveState().runtimeState
        } else {
            activeState.runtimeState
        }
        val plan = WorkoutReminderPlanner.plan(
            WorkoutReminderPlanInput(
                activeOwnerUserId = ownerId,
                settings = settings,
                nowEpochMs = nowEpochMs,
                timeZone = timeZone,
                persistedDailySlots = runtime.dailySlots,
                completionSnapshot = runtime.completionSnapshot,
                lastFiredSlotEpochMs = runtime.lastFiredSlotEpochMs,
                lastFiredDateKey = runtime.lastFiredDateKey,
                random = random,
            ),
        )
        applyPlanLocked(
            ownerUserId = ownerId,
            plan = plan,
            nowEpochMs = nowEpochMs,
            forceReschedule = forceReschedule,
            timeZone = timeZone,
            random = random,
        )
    }

    fun applyPlan(
        ownerUserId: String,
        plan: WorkoutReminderPlanDecision,
        nowEpochMs: Long = clockMs(),
        forceReschedule: Boolean = false,
        timeZone: TimeZone = timeZoneProvider(),
        random: Random = randomProvider(),
    ): WorkoutScheduleSyncResult = WorkoutReminderStore.withExecutionLock {
        applyPlanLocked(
            ownerUserId = ownerUserId,
            plan = plan,
            nowEpochMs = nowEpochMs,
            forceReschedule = forceReschedule,
            timeZone = timeZone,
            random = random,
        )
    }

    private fun applyPlanLocked(
        ownerUserId: String,
        plan: WorkoutReminderPlanDecision,
        nowEpochMs: Long,
        forceReschedule: Boolean,
        timeZone: TimeZone,
        random: Random,
    ): WorkoutScheduleSyncResult {
        val currentState = store.readActiveState()
        if (!currentState.isSchemaSupported || currentState.activeOwnerUserId != ownerUserId) {
            return WorkoutScheduleSyncResult(
                status = WorkoutScheduleSyncStatus.CANCELLED,
                plan = null,
            )
        }

        val settings = currentState.settings
        val runtime = currentState.runtimeState
        val effectivePlan = if (
            settings != null && settings.scheduleRevision != plan.scheduleRevision
        ) {
            WorkoutReminderPlanner.plan(
                WorkoutReminderPlanInput(
                    activeOwnerUserId = ownerUserId,
                    settings = settings,
                    nowEpochMs = nowEpochMs,
                    timeZone = timeZone,
                    persistedDailySlots = runtime.dailySlots,
                    completionSnapshot = runtime.completionSnapshot,
                    lastFiredSlotEpochMs = runtime.lastFiredSlotEpochMs,
                    lastFiredDateKey = runtime.lastFiredDateKey,
                    random = random,
                ),
            )
        } else {
            plan
        }

        if (effectivePlan.didRegenerateDailySlots && effectivePlan.dailySlotsToPersist != null) {
            store.saveDailySlots(ownerUserId, effectivePlan.dailySlotsToPersist)
        }

        val triggerMs = effectivePlan.nextTriggerEpochMs
        val triggerDateKey = effectivePlan.nextTriggerDateKey
        if (!effectivePlan.shouldScheduleAlarm || triggerMs == null || triggerDateKey == null) {
            alarmBackend.cancelPendingAlarm(packageName)
            store.updateRuntimeState(
                ownerUserId = ownerUserId,
                nextPlannedTriggerEpochMs = null,
                lastScheduledRevision = null,
            )
            return WorkoutScheduleSyncResult(
                status = WorkoutScheduleSyncStatus.CANCELLED,
                plan = effectivePlan,
            )
        }

        val alreadyMatchesFutureAlarm = !forceReschedule &&
            runtime.nextPlannedTriggerEpochMs == triggerMs &&
            runtime.lastScheduledRevision == effectivePlan.scheduleRevision &&
            triggerMs > nowEpochMs &&
            alarmBackend.hasPendingAlarm(packageName)

        if (alreadyMatchesFutureAlarm) {
            return WorkoutScheduleSyncResult(
                status = WorkoutScheduleSyncStatus.SCHEDULED,
                plan = effectivePlan,
            )
        }

        val spec = buildAlarmIntentSpec(
            packageName = packageName,
            ownerUserId = ownerUserId,
            scheduleRevision = effectivePlan.scheduleRevision,
            scheduledDateKey = triggerDateKey,
            plannedTriggerEpochMs = triggerMs,
            sdkInt = sdkInt,
        )
        val scheduleResult = try {
            alarmBackend.scheduleSingleAlarm(spec)
        } catch (_: SecurityException) {
            WorkoutAlarmScheduleResult(
                scheduled = false,
                errorCategory = AndroidWorkoutAlarmBackend.ERROR_SECURITY_EXCEPTION,
            )
        } catch (_: RuntimeException) {
            WorkoutAlarmScheduleResult(
                scheduled = false,
                errorCategory = AndroidWorkoutAlarmBackend.ERROR_ALARM_SCHEDULE_FAILED,
            )
        }

        if (!scheduleResult.scheduled) {
            store.updateRuntimeState(
                ownerUserId = ownerUserId,
                nextPlannedTriggerEpochMs = null,
                lastScheduledRevision = null,
            )
            return WorkoutScheduleSyncResult(
                status = WorkoutScheduleSyncStatus.SCHEDULE_FAILED,
                plan = effectivePlan,
                errorCategory = scheduleResult.errorCategory
                    ?: AndroidWorkoutAlarmBackend.ERROR_ALARM_SCHEDULE_FAILED,
            )
        }

        store.updateRuntimeState(
            ownerUserId = ownerUserId,
            nextPlannedTriggerEpochMs = triggerMs,
            lastScheduledRevision = effectivePlan.scheduleRevision,
        )
        return WorkoutScheduleSyncResult(
            status = WorkoutScheduleSyncStatus.SCHEDULED,
            plan = effectivePlan,
        )
    }

    companion object {
        const val ALARM_INTENT_REQUEST_CODE = 44003
        const val ALT_ALARM_INTENT_REQUEST_CODE = 44004

        const val ALARM_RECEIVER_CLASS_NAME =
            "com.example.fittrack.workout.WorkoutReminderAlarmReceiver"
        const val ACTION_WORKOUT_ALARM =
            "com.example.fittrack.workout.action.ALARM_TRIGGER"

        const val EXTRA_OWNER_USER_ID = "extra_workout_owner_user_id"
        const val EXTRA_SCHEDULE_REVISION = "extra_workout_schedule_revision"
        const val EXTRA_SCHEDULED_DATE_KEY = "extra_workout_scheduled_date_key"
        const val EXTRA_PLANNED_TRIGGER_EPOCH_MS = "extra_workout_planned_trigger_epoch_ms"

        fun buildAlarmIntentSpec(
            packageName: String,
            ownerUserId: String,
            scheduleRevision: Long,
            scheduledDateKey: String,
            plannedTriggerEpochMs: Long,
            sdkInt: Int = Build.VERSION.SDK_INT,
        ): WorkoutAlarmIntentSpec = WorkoutAlarmIntentSpec(
            packageName = packageName,
            receiverClassName = ALARM_RECEIVER_CLASS_NAME,
            action = ACTION_WORKOUT_ALARM,
            requestCode = ALARM_INTENT_REQUEST_CODE,
            flags = WorkoutNotificationManager.pendingIntentFlags(sdkInt),
            ownerUserId = ownerUserId,
            scheduleRevision = scheduleRevision,
            scheduledDateKey = scheduledDateKey,
            plannedTriggerEpochMs = plannedTriggerEpochMs,
        )
    }
}
