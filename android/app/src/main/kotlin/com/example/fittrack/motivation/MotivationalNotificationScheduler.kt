package com.example.fittrack.motivation

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import java.util.TimeZone
import kotlin.random.Random

data class MotivationalAlarmIntentSpec(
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

enum class MotivationalScheduleSyncStatus(val id: String) {
    SCHEDULED("scheduled"),
    CANCELLED("cancelled"),
    SCHEDULE_FAILED("schedule_failed"),
}

data class MotivationalScheduleSyncResult(
    val status: MotivationalScheduleSyncStatus,
    val plan: MotivationalNotificationPlanDecision? = null,
    val errorCategory: String? = null,
)

data class MotivationalAlarmScheduleResult(
    val scheduled: Boolean,
    val errorCategory: String? = null,
    val assignedRequestCode: Int? = null,
)

interface MotivationalAlarmBackend {
    fun scheduleSingleAlarm(spec: MotivationalAlarmIntentSpec): MotivationalAlarmScheduleResult
    fun hasPendingAlarm(packageName: String): Boolean
    fun cancelPendingAlarm(packageName: String): Boolean
}

internal interface MotivationalAlarmToken {
    fun cancel()
}

internal interface MotivationalPlatformAlarmGateway {
    fun hasAlarmManager(): Boolean
    fun findBroadcastToken(
        packageName: String,
        requestCode: Int,
        flags: Int,
    ): MotivationalAlarmToken?
    fun createBroadcastToken(
        spec: MotivationalAlarmIntentSpec,
        requestCode: Int,
    ): MotivationalAlarmToken
    fun setAndAllowWhileIdleOrSet(triggerAtMillis: Long, token: MotivationalAlarmToken)
    fun cancelAlarmAndToken(token: MotivationalAlarmToken)
}

private class AndroidMotivationalAlarmToken(
    val pendingIntent: PendingIntent,
) : MotivationalAlarmToken {
    override fun cancel() {
        pendingIntent.cancel()
    }
}

private class AndroidMotivationalPlatformAlarmGateway(
    private val appContext: Context,
) : MotivationalPlatformAlarmGateway {
    private val alarmManager: AlarmManager? =
        appContext.getSystemService(Context.ALARM_SERVICE) as? AlarmManager

    override fun hasAlarmManager(): Boolean = alarmManager != null

    override fun findBroadcastToken(
        packageName: String,
        requestCode: Int,
        flags: Int,
    ): MotivationalAlarmToken? {
        val intent = Intent(MotivationalNotificationScheduler.ACTION_MOTIVATION_ALARM).apply {
            component = ComponentName(
                packageName,
                MotivationalNotificationScheduler.ALARM_RECEIVER_CLASS_NAME,
            )
            `package` = packageName
        }
        val existing = PendingIntent.getBroadcast(appContext, requestCode, intent, flags)
            ?: return null
        return AndroidMotivationalAlarmToken(existing)
    }

    override fun createBroadcastToken(
        spec: MotivationalAlarmIntentSpec,
        requestCode: Int,
    ): MotivationalAlarmToken {
        val intent = Intent(spec.action).apply {
            component = ComponentName(spec.packageName, spec.receiverClassName)
            `package` = spec.packageName
            putExtra(MotivationalNotificationScheduler.EXTRA_OWNER_USER_ID, spec.ownerUserId)
            putExtra(
                MotivationalNotificationScheduler.EXTRA_SCHEDULE_REVISION,
                spec.scheduleRevision,
            )
            putExtra(
                MotivationalNotificationScheduler.EXTRA_SCHEDULED_DATE_KEY,
                spec.scheduledDateKey,
            )
            putExtra(
                MotivationalNotificationScheduler.EXTRA_PLANNED_TRIGGER_EPOCH_MS,
                spec.plannedTriggerEpochMs,
            )
        }
        val pendingIntent = PendingIntent.getBroadcast(
            appContext,
            requestCode,
            intent,
            spec.flags,
        ) ?: throw IllegalStateException("PendingIntent.getBroadcast returned null.")
        return AndroidMotivationalAlarmToken(pendingIntent)
    }

    override fun setAndAllowWhileIdleOrSet(
        triggerAtMillis: Long,
        token: MotivationalAlarmToken,
    ) {
        val manager = alarmManager ?: throw IllegalStateException("AlarmManager unavailable.")
        val pendingIntent = (token as AndroidMotivationalAlarmToken).pendingIntent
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

    override fun cancelAlarmAndToken(token: MotivationalAlarmToken) {
        val pendingIntent = (token as AndroidMotivationalAlarmToken).pendingIntent
        try {
            alarmManager?.cancel(pendingIntent)
        } finally {
            pendingIntent.cancel()
        }
    }
}

/**
 * Single-pending-alarm backend rotating safely across request codes `45003` and
 * `45004` so an existing valid registration stays intact if replacement fails,
 * and retiring the obsolete slot strictly after replacement succeeds.
 */
class AndroidMotivationalAlarmBackend internal constructor(
    private val gateway: MotivationalPlatformAlarmGateway,
    private val sdkInt: Int = Build.VERSION.SDK_INT,
) : MotivationalAlarmBackend {

    constructor(context: Context) : this(
        gateway = AndroidMotivationalPlatformAlarmGateway(context.applicationContext),
        sdkInt = Build.VERSION.SDK_INT,
    )

    override fun scheduleSingleAlarm(
        spec: MotivationalAlarmIntentSpec,
    ): MotivationalAlarmScheduleResult {
        if (!gateway.hasAlarmManager()) {
            return MotivationalAlarmScheduleResult(
                scheduled = false,
                errorCategory = ERROR_ALARM_MANAGER_UNAVAILABLE,
            )
        }

        val noCreateFlags = noCreatePendingIntentFlags()
        val existingBySlot = linkedMapOf<Int, MotivationalAlarmToken>()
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

        // Prefer an unused slot so the existing valid alarm stays intact if replacement fails.
        val targetRequestCode = ALL_ALARM_SLOT_REQUEST_CODES.firstOrNull { it !in existingBySlot }
            ?: ALL_ALARM_SLOT_REQUEST_CODES.first()
        val tokenInTargetSlot = existingBySlot.remove(targetRequestCode)
        if (tokenInTargetSlot != null) {
            try {
                gateway.cancelAlarmAndToken(tokenInTargetSlot)
            } catch (_: RuntimeException) {
                return MotivationalAlarmScheduleResult(
                    scheduled = false,
                    errorCategory = ERROR_ALARM_CANCEL_FAILED,
                )
            }
        }

        val newToken = try {
            gateway.createBroadcastToken(spec, targetRequestCode)
        } catch (_: SecurityException) {
            return MotivationalAlarmScheduleResult(
                scheduled = false,
                errorCategory = ERROR_SECURITY_EXCEPTION,
            )
        } catch (_: RuntimeException) {
            return MotivationalAlarmScheduleResult(
                scheduled = false,
                errorCategory = ERROR_PENDING_INTENT_FAILED,
            )
        }

        try {
            gateway.setAndAllowWhileIdleOrSet(spec.plannedTriggerEpochMs, newToken)
        } catch (_: SecurityException) {
            cancelTokenSafely(newToken)
            return MotivationalAlarmScheduleResult(
                scheduled = false,
                errorCategory = ERROR_SECURITY_EXCEPTION,
            )
        } catch (_: RuntimeException) {
            cancelTokenSafely(newToken)
            return MotivationalAlarmScheduleResult(
                scheduled = false,
                errorCategory = ERROR_ALARM_SCHEDULE_FAILED,
            )
        }

        // Retire any obsolete registration strictly after replacement succeeds.
        for (obsoleteToken in existingBySlot.values) {
            cancelTokenSafely(obsoleteToken)
        }
        return MotivationalAlarmScheduleResult(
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

    private fun cancelTokenSafely(token: MotivationalAlarmToken) {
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
            MotivationalNotificationScheduler.ALARM_INTENT_REQUEST_CODE,
            MotivationalNotificationScheduler.ALT_ALARM_INTENT_REQUEST_CODE,
        )
    }
}

/**
 * Single-next-alarm Android [AlarmManager] scheduler backed by
 * [MotivationalNotificationPlanner] and [MotivationalNotificationStore].
 *
 * Guarantees:
 * - Never schedules repeating alarms.
 * - Never requests `SCHEDULE_EXACT_ALARM` or `USE_EXACT_ALARM`.
 * - Uses `setAndAllowWhileIdle(RTC_WAKEUP, ...)` on API 23+ with `set(...)` fallback.
 * - Preserves an existing valid alarm if replacement scheduling fails.
 * - Schedules only the next valid future slot with no catch-up bursts.
 * - Cancels only motivational alarm request codes (`45003`, `45004`).
 */
class MotivationalNotificationScheduler internal constructor(
    private val packageName: String,
    private val store: MotivationalNotificationStore,
    private val alarmBackend: MotivationalAlarmBackend,
    private val clockMs: () -> Long = { System.currentTimeMillis() },
    private val timeZoneProvider: () -> TimeZone = { TimeZone.getDefault() },
    private val sdkInt: Int = Build.VERSION.SDK_INT,
    private val randomProvider: () -> Random = { Random.Default },
) {
    constructor(
        context: Context,
        store: MotivationalNotificationStore = MotivationalNotificationStore(
            SharedPreferencesMotivationalStorage(context.applicationContext),
        ),
    ) : this(
        packageName = context.applicationContext.packageName,
        store = store,
        alarmBackend = AndroidMotivationalAlarmBackend(context.applicationContext),
    )

    fun hasPendingAlarm(): Boolean = MotivationalNotificationStore.withExecutionLock {
        alarmBackend.hasPendingAlarm(packageName)
    }

    fun cancelPendingAlarm(): Boolean = MotivationalNotificationStore.withExecutionLock {
        alarmBackend.cancelPendingAlarm(packageName)
    }

    fun syncSchedule(
        nowEpochMs: Long = clockMs(),
        timeZone: TimeZone = timeZoneProvider(),
        forceReschedule: Boolean = false,
        random: Random = randomProvider(),
    ): MotivationalScheduleSyncResult = MotivationalNotificationStore.withExecutionLock {
        val activeState = store.readActiveState()
        val ownerId = activeState.activeOwnerUserId
        val settings = activeState.settings
        if (!activeState.isSchemaSupported || ownerId == null || settings == null) {
            alarmBackend.cancelPendingAlarm(packageName)
            return@withExecutionLock MotivationalScheduleSyncResult(
                status = MotivationalScheduleSyncStatus.CANCELLED,
                plan = null,
            )
        }

        val clearedFutureLastFired = store.clearFutureLastFired(
            ownerUserId = ownerId,
            thresholdEpochMs = nowEpochMs + MotivationalNotificationPlanner.DEFAULT_EARLY_TOLERANCE_MS,
        )
        val runtime = if (clearedFutureLastFired.succeeded && clearedFutureLastFired.value) {
            store.readActiveState().runtimeState
        } else {
            activeState.runtimeState
        }
        val plan = MotivationalNotificationPlanner.plan(
            MotivationalNotificationPlanInput(
                activeOwnerUserId = ownerId,
                settings = settings,
                nowEpochMs = nowEpochMs,
                timeZone = timeZone,
                persistedDailySlots = runtime.dailySlots,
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
        plan: MotivationalNotificationPlanDecision,
        nowEpochMs: Long = clockMs(),
        forceReschedule: Boolean = false,
        timeZone: TimeZone = timeZoneProvider(),
        random: Random = randomProvider(),
    ): MotivationalScheduleSyncResult = MotivationalNotificationStore.withExecutionLock {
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
        plan: MotivationalNotificationPlanDecision,
        nowEpochMs: Long,
        forceReschedule: Boolean,
        timeZone: TimeZone,
        random: Random,
    ): MotivationalScheduleSyncResult {
        val currentState = store.readActiveState()
        if (!currentState.isSchemaSupported || currentState.activeOwnerUserId != ownerUserId) {
            return MotivationalScheduleSyncResult(
                status = MotivationalScheduleSyncStatus.CANCELLED,
                plan = null,
            )
        }

        val settings = currentState.settings
        val runtime = currentState.runtimeState
        val effectivePlan = if (
            settings != null && settings.scheduleRevision != plan.scheduleRevision
        ) {
            MotivationalNotificationPlanner.plan(
                MotivationalNotificationPlanInput(
                    activeOwnerUserId = ownerUserId,
                    settings = settings,
                    nowEpochMs = nowEpochMs,
                    timeZone = timeZone,
                    persistedDailySlots = runtime.dailySlots,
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
                ownerUserId = ownerIdOrFallback(currentState.activeOwnerUserId, ownerUserId),
                nextPlannedTriggerEpochMs = null,
                lastScheduledRevision = null,
            )
            return MotivationalScheduleSyncResult(
                status = MotivationalScheduleSyncStatus.CANCELLED,
                plan = effectivePlan,
            )
        }

        val alreadyMatchesFutureAlarm = !forceReschedule &&
            runtime.nextPlannedTriggerEpochMs == triggerMs &&
            runtime.lastScheduledRevision == effectivePlan.scheduleRevision &&
            triggerMs > nowEpochMs &&
            alarmBackend.hasPendingAlarm(packageName)

        if (alreadyMatchesFutureAlarm) {
            return MotivationalScheduleSyncResult(
                status = MotivationalScheduleSyncStatus.SCHEDULED,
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
            MotivationalAlarmScheduleResult(
                scheduled = false,
                errorCategory = AndroidMotivationalAlarmBackend.ERROR_SECURITY_EXCEPTION,
            )
        } catch (_: RuntimeException) {
            MotivationalAlarmScheduleResult(
                scheduled = false,
                errorCategory = AndroidMotivationalAlarmBackend.ERROR_ALARM_SCHEDULE_FAILED,
            )
        }

        if (!scheduleResult.scheduled) {
            // Preserve runtime markers if an existing valid alarm remains registered.
            if (!alarmBackend.hasPendingAlarm(packageName)) {
                store.updateRuntimeState(
                    ownerUserId = ownerUserId,
                    nextPlannedTriggerEpochMs = null,
                    lastScheduledRevision = null,
                )
            }
            return MotivationalScheduleSyncResult(
                status = MotivationalScheduleSyncStatus.SCHEDULE_FAILED,
                plan = effectivePlan,
                errorCategory = scheduleResult.errorCategory
                    ?: AndroidMotivationalAlarmBackend.ERROR_ALARM_SCHEDULE_FAILED,
            )
        }

        store.updateRuntimeState(
            ownerUserId = ownerUserId,
            nextPlannedTriggerEpochMs = triggerMs,
            lastScheduledRevision = effectivePlan.scheduleRevision,
        )
        return MotivationalScheduleSyncResult(
            status = MotivationalScheduleSyncStatus.SCHEDULED,
            plan = effectivePlan,
        )
    }

    private fun ownerIdOrFallback(active: String?, expected: String): String =
        active ?: expected

    companion object {
        const val ALARM_INTENT_REQUEST_CODE = MotivationIdentifiers.ALARM_INTENT_REQUEST_CODE
        const val ALT_ALARM_INTENT_REQUEST_CODE =
            MotivationIdentifiers.ALT_ALARM_INTENT_REQUEST_CODE

        const val ALARM_RECEIVER_CLASS_NAME =
            "com.example.fittrack.motivation.MotivationalNotificationAlarmReceiver"
        const val ACTION_MOTIVATION_ALARM =
            "com.example.fittrack.motivation.action.ALARM_TRIGGER"

        const val EXTRA_OWNER_USER_ID = "extra_motivation_owner_user_id"
        const val EXTRA_SCHEDULE_REVISION = "extra_motivation_schedule_revision"
        const val EXTRA_SCHEDULED_DATE_KEY = "extra_motivation_scheduled_date_key"
        const val EXTRA_PLANNED_TRIGGER_EPOCH_MS = "extra_motivation_planned_trigger_epoch_ms"

        fun buildAlarmIntentSpec(
            packageName: String,
            ownerUserId: String,
            scheduleRevision: Long,
            scheduledDateKey: String,
            plannedTriggerEpochMs: Long,
            sdkInt: Int = Build.VERSION.SDK_INT,
        ): MotivationalAlarmIntentSpec = MotivationalAlarmIntentSpec(
            packageName = packageName,
            receiverClassName = ALARM_RECEIVER_CLASS_NAME,
            action = ACTION_MOTIVATION_ALARM,
            requestCode = ALARM_INTENT_REQUEST_CODE,
            flags = MotivationalNotificationManager.pendingIntentFlags(sdkInt),
            ownerUserId = ownerUserId,
            scheduleRevision = scheduleRevision,
            scheduledDateKey = scheduledDateKey,
            plannedTriggerEpochMs = plannedTriggerEpochMs,
        )
    }
}
