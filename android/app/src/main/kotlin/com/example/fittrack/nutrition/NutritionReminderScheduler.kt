package com.example.fittrack.nutrition

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import java.util.TimeZone

data class NutritionAlarmIntentSpec(
    val packageName: String,
    val receiverClassName: String,
    val action: String,
    val requestCode: Int,
    val flags: Int,
    val ownerUserId: String,
    val meal: NutritionMealType,
    val scheduleRevision: Long,
    val plannedTriggerEpochMs: Long,
)

enum class NutritionScheduleSyncStatus(val id: String) {
    SCHEDULED("scheduled"),
    CANCELLED("cancelled"),
    SCHEDULE_FAILED("schedule_failed"),
}

data class NutritionMealSyncResult(
    val meal: NutritionMealType,
    val status: NutritionScheduleSyncStatus,
    val plan: NutritionMealPlanDecision? = null,
    val errorCategory: String? = null,
)

data class NutritionAllMealsSyncResult(
    val mealResults: Map<NutritionMealType, NutritionMealSyncResult>,
) {
    fun resultFor(meal: NutritionMealType): NutritionMealSyncResult =
        mealResults.getValue(meal)

    val hasFailure: Boolean
        get() = mealResults.values.any { it.status == NutritionScheduleSyncStatus.SCHEDULE_FAILED }

    val scheduledCount: Int
        get() = mealResults.values.count { it.status == NutritionScheduleSyncStatus.SCHEDULED }
}

data class NutritionAlarmScheduleResult(
    val scheduled: Boolean,
    val errorCategory: String? = null,
)

interface NutritionAlarmBackend {
    fun scheduleMealAlarm(spec: NutritionAlarmIntentSpec): NutritionAlarmScheduleResult
    fun hasPendingMealAlarm(packageName: String, meal: NutritionMealType): Boolean
    fun cancelMealAlarm(packageName: String, meal: NutritionMealType): Boolean
    fun cancelAllMealAlarms(packageName: String): Boolean {
        var allSucceeded = true
        for (meal in NutritionMealType.entries) {
            if (!cancelMealAlarm(packageName, meal)) {
                allSucceeded = false
            }
        }
        return allSucceeded
    }
}

internal interface NutritionAlarmToken {
    fun cancel()
}

internal interface NutritionPlatformAlarmGateway {
    fun hasAlarmManager(): Boolean
    fun findBroadcastToken(packageName: String, requestCode: Int, flags: Int): NutritionAlarmToken?
    fun createBroadcastToken(spec: NutritionAlarmIntentSpec): NutritionAlarmToken
    fun setAndAllowWhileIdleOrSet(triggerAtMillis: Long, token: NutritionAlarmToken)
    fun cancelAlarmAndToken(token: NutritionAlarmToken)
}

private class AndroidNutritionAlarmToken(
    val pendingIntent: PendingIntent,
) : NutritionAlarmToken {
    override fun cancel() {
        pendingIntent.cancel()
    }
}

/**
 * Explicit package-scoped [AlarmManager] gateway targeting the Prompt 3
 * receiver (`com.example.fittrack.nutrition.NutritionReminderAlarmReceiver`) by
 * [ComponentName] string so Prompt 2 compiles cleanly before the receiver class
 * is introduced.
 */
private class AndroidNutritionPlatformAlarmGateway(
    private val appContext: Context,
) : NutritionPlatformAlarmGateway {
    private val alarmManager: AlarmManager? =
        appContext.getSystemService(Context.ALARM_SERVICE) as? AlarmManager

    override fun hasAlarmManager(): Boolean = alarmManager != null

    override fun findBroadcastToken(
        packageName: String,
        requestCode: Int,
        flags: Int,
    ): NutritionAlarmToken? {
        val intent = Intent(NutritionReminderScheduler.ACTION_NUTRITION_ALARM).apply {
            component = ComponentName(
                packageName,
                NutritionReminderScheduler.ALARM_RECEIVER_CLASS_NAME,
            )
            `package` = packageName
        }
        val existing = PendingIntent.getBroadcast(appContext, requestCode, intent, flags) ?: return null
        return AndroidNutritionAlarmToken(existing)
    }

    override fun createBroadcastToken(spec: NutritionAlarmIntentSpec): NutritionAlarmToken {
        val intent = Intent(spec.action).apply {
            component = ComponentName(spec.packageName, spec.receiverClassName)
            `package` = spec.packageName
            putExtra(NutritionReminderScheduler.EXTRA_OWNER_USER_ID, spec.ownerUserId)
            putExtra(NutritionReminderScheduler.EXTRA_MEAL_TYPE, spec.meal.id)
            putExtra(NutritionReminderScheduler.EXTRA_SCHEDULE_REVISION, spec.scheduleRevision)
            putExtra(
                NutritionReminderScheduler.EXTRA_PLANNED_TRIGGER_EPOCH_MS,
                spec.plannedTriggerEpochMs,
            )
        }
        val pendingIntent = PendingIntent.getBroadcast(
            appContext,
            spec.requestCode,
            intent,
            spec.flags,
        ) ?: throw IllegalStateException("PendingIntent.getBroadcast returned null.")
        return AndroidNutritionAlarmToken(pendingIntent)
    }

    override fun setAndAllowWhileIdleOrSet(
        triggerAtMillis: Long,
        token: NutritionAlarmToken,
    ) {
        val manager = alarmManager ?: throw IllegalStateException("AlarmManager unavailable.")
        val pendingIntent = (token as AndroidNutritionAlarmToken).pendingIntent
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

    override fun cancelAlarmAndToken(token: NutritionAlarmToken) {
        val pendingIntent = (token as AndroidNutritionAlarmToken).pendingIntent
        try {
            alarmManager?.cancel(pendingIntent)
        } finally {
            pendingIntent.cancel()
        }
    }
}

class AndroidNutritionAlarmBackend internal constructor(
    private val gateway: NutritionPlatformAlarmGateway,
    private val sdkInt: Int = Build.VERSION.SDK_INT,
) : NutritionAlarmBackend {

    constructor(context: Context) : this(
        gateway = AndroidNutritionPlatformAlarmGateway(context.applicationContext),
        sdkInt = Build.VERSION.SDK_INT,
    )

    override fun scheduleMealAlarm(spec: NutritionAlarmIntentSpec): NutritionAlarmScheduleResult {
        if (!gateway.hasAlarmManager()) {
            return NutritionAlarmScheduleResult(
                scheduled = false,
                errorCategory = ERROR_ALARM_MANAGER_UNAVAILABLE,
            )
        }

        // Cancel any prior registration for this meal slot to guarantee no duplicate alarm.
        val noCreateFlags = noCreatePendingIntentFlags()
        val existing = try {
            gateway.findBroadcastToken(spec.packageName, spec.requestCode, noCreateFlags)
        } catch (_: RuntimeException) {
            null
        }
        if (existing != null) {
            try {
                gateway.cancelAlarmAndToken(existing)
            } catch (_: RuntimeException) {
                return NutritionAlarmScheduleResult(
                    scheduled = false,
                    errorCategory = ERROR_ALARM_CANCEL_FAILED,
                )
            }
        }

        val newToken = try {
            gateway.createBroadcastToken(spec)
        } catch (_: SecurityException) {
            return NutritionAlarmScheduleResult(
                scheduled = false,
                errorCategory = ERROR_SECURITY_EXCEPTION,
            )
        } catch (_: RuntimeException) {
            return NutritionAlarmScheduleResult(
                scheduled = false,
                errorCategory = ERROR_PENDING_INTENT_FAILED,
            )
        }

        return try {
            gateway.setAndAllowWhileIdleOrSet(spec.plannedTriggerEpochMs, newToken)
            NutritionAlarmScheduleResult(scheduled = true)
        } catch (_: SecurityException) {
            cancelTokenSafely(newToken)
            NutritionAlarmScheduleResult(
                scheduled = false,
                errorCategory = ERROR_SECURITY_EXCEPTION,
            )
        } catch (_: RuntimeException) {
            cancelTokenSafely(newToken)
            NutritionAlarmScheduleResult(
                scheduled = false,
                errorCategory = ERROR_ALARM_SCHEDULE_FAILED,
            )
        }
    }

    override fun hasPendingMealAlarm(packageName: String, meal: NutritionMealType): Boolean {
        val requestCode = NutritionReminderScheduler.alarmRequestCode(meal)
        val noCreateFlags = noCreatePendingIntentFlags()
        return try {
            gateway.findBroadcastToken(packageName, requestCode, noCreateFlags) != null
        } catch (_: RuntimeException) {
            false
        }
    }

    override fun cancelMealAlarm(packageName: String, meal: NutritionMealType): Boolean {
        if (!gateway.hasAlarmManager()) {
            return false
        }
        val requestCode = NutritionReminderScheduler.alarmRequestCode(meal)
        val noCreateFlags = noCreatePendingIntentFlags()
        return try {
            val existing = gateway.findBroadcastToken(packageName, requestCode, noCreateFlags)
            if (existing != null) {
                gateway.cancelAlarmAndToken(existing)
            }
            true
        } catch (_: RuntimeException) {
            false
        }
    }

    private fun cancelTokenSafely(token: NutritionAlarmToken) {
        try {
            gateway.cancelAlarmAndToken(token)
        } catch (_: RuntimeException) {
            // Best-effort cleanup must not obscure the scheduling failure category.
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
        const val ERROR_ALARM_SCHEDULE_FAILED = "alarm_schedule_failed"
        const val ERROR_SECURITY_EXCEPTION = "security_exception"
    }
}

/**
 * Independent four-slot Android [AlarmManager] scheduler for FitTrack Nutrition
 * Meal Reminders backed by [NutritionReminderPlanner] and [NutritionReminderStore].
 *
 * Guarantees:
 * - Four isolated one-shot alarm slots (request codes `43021..43024`), one per meal.
 * - Never schedules repeating alarms, never requests exact-alarm permissions,
 *   and never uses WorkManager or a foreground service.
 * - Cancels all four slots when no owner is active or the master switch is OFF.
 * - Schedules only individually enabled meals when the master switch is ON.
 * - Replaces or cancels only the affected meal's slot when updating a single meal.
 *
 * Prompt 3 integration contract:
 * - Receiver class: `com.example.fittrack.nutrition.NutritionReminderAlarmReceiver`
 * - Broadcast action: `com.example.fittrack.nutrition.action.ALARM_TRIGGER`
 * - Extras: [EXTRA_OWNER_USER_ID], [EXTRA_MEAL_TYPE], [EXTRA_SCHEDULE_REVISION],
 *   and [EXTRA_PLANNED_TRIGGER_EPOCH_MS].
 */
class NutritionReminderScheduler internal constructor(
    private val packageName: String,
    private val store: NutritionReminderStore,
    private val alarmBackend: NutritionAlarmBackend,
    private val clockMs: () -> Long = { System.currentTimeMillis() },
    private val timeZoneProvider: () -> TimeZone = { TimeZone.getDefault() },
    private val sdkInt: Int = Build.VERSION.SDK_INT,
) {
    constructor(
        context: Context,
        store: NutritionReminderStore = NutritionReminderStore(context),
    ) : this(
        packageName = context.applicationContext.packageName,
        store = store,
        alarmBackend = AndroidNutritionAlarmBackend(context),
    )

    fun hasPendingAlarm(meal: NutritionMealType): Boolean =
        NutritionReminderStore.withExecutionLock {
            alarmBackend.hasPendingMealAlarm(packageName, meal)
        }

    fun hasAnyPendingAlarm(): Boolean =
        NutritionReminderStore.withExecutionLock {
            NutritionMealType.entries.any { alarmBackend.hasPendingMealAlarm(packageName, it) }
        }

    /**
     * Reconciles all four meal alarm slots against the persisted active owner
     * state. Cancels all four slots if there is no supported active owner or if
     * the master switch is OFF.
     */
    fun syncAllMeals(
        nowEpochMs: Long = clockMs(),
        timeZone: TimeZone = timeZoneProvider(),
        forceReschedule: Boolean = false,
    ): NutritionAllMealsSyncResult = NutritionReminderStore.withExecutionLock {
        val activeState = store.readActiveState()
        val ownerId = activeState.activeOwnerUserId
        val settings = activeState.settings

        if (!activeState.isSchemaSupported || ownerId == null || settings == null) {
            alarmBackend.cancelAllMealAlarms(packageName)
            val cancelled = NutritionMealType.entries.associateWith { meal ->
                NutritionMealSyncResult(
                    meal = meal,
                    status = NutritionScheduleSyncStatus.CANCELLED,
                    plan = null,
                )
            }
            return@withExecutionLock NutritionAllMealsSyncResult(cancelled)
        }

        val plan = NutritionReminderPlanner.planAll(
            activeOwnerUserId = ownerId,
            settings = settings,
            mealRuntimeStates = activeState.mealRuntimeStates,
            nowEpochMs = nowEpochMs,
            timeZone = timeZone,
        )
        val results = linkedMapOf<NutritionMealType, NutritionMealSyncResult>()
        for (meal in NutritionMealType.entries) {
            results[meal] = applyMealPlanLocked(
                ownerUserId = ownerId,
                runtimeState = activeState.runtimeStateFor(meal),
                plan = plan.decisionFor(meal),
                nowEpochMs = nowEpochMs,
                forceReschedule = forceReschedule,
            )
        }
        NutritionAllMealsSyncResult(results)
    }

    /**
     * Reconciles only [meal]'s alarm slot without altering or cancelling the
     * other three meals.
     */
    fun syncMeal(
        meal: NutritionMealType,
        nowEpochMs: Long = clockMs(),
        timeZone: TimeZone = timeZoneProvider(),
        forceReschedule: Boolean = false,
    ): NutritionMealSyncResult = NutritionReminderStore.withExecutionLock {
        val activeState = store.readActiveState()
        val ownerId = activeState.activeOwnerUserId
        val settings = activeState.settings
        if (!activeState.isSchemaSupported || ownerId == null || settings == null) {
            alarmBackend.cancelMealAlarm(packageName, meal)
            return@withExecutionLock NutritionMealSyncResult(
                meal = meal,
                status = NutritionScheduleSyncStatus.CANCELLED,
                plan = null,
            )
        }

        val runtime = activeState.runtimeStateFor(meal)
        val plan = NutritionReminderPlanner.planMeal(
            NutritionMealPlanInput(
                activeOwnerUserId = ownerId,
                masterEnabled = settings.masterEnabled,
                config = settings.configFor(meal),
                scheduleRevision = settings.scheduleRevision,
                nowEpochMs = nowEpochMs,
                timeZone = timeZone,
                lastFiredDateKey = runtime.lastFiredDateKey,
            ),
        )
        applyMealPlanLocked(
            ownerUserId = ownerId,
            runtimeState = runtime,
            plan = plan,
            nowEpochMs = nowEpochMs,
            forceReschedule = forceReschedule,
        )
    }

    fun applyMealPlan(
        ownerUserId: String,
        plan: NutritionMealPlanDecision,
        nowEpochMs: Long = clockMs(),
        forceReschedule: Boolean = false,
    ): NutritionMealSyncResult = NutritionReminderStore.withExecutionLock {
        val activeState = store.readActiveState()
        if (!activeState.isSchemaSupported || activeState.activeOwnerUserId != ownerUserId) {
            return@withExecutionLock NutritionMealSyncResult(
                meal = plan.meal,
                status = NutritionScheduleSyncStatus.CANCELLED,
                plan = null,
            )
        }
        applyMealPlanLocked(
            ownerUserId = ownerUserId,
            runtimeState = activeState.runtimeStateFor(plan.meal),
            plan = plan,
            nowEpochMs = nowEpochMs,
            forceReschedule = forceReschedule,
        )
    }

    fun cancelMealAlarm(meal: NutritionMealType): Boolean =
        NutritionReminderStore.withExecutionLock {
            alarmBackend.cancelMealAlarm(packageName, meal)
        }

    fun cancelAllPendingAlarms(): Boolean =
        NutritionReminderStore.withExecutionLock {
            alarmBackend.cancelAllMealAlarms(packageName)
        }

    private fun applyMealPlanLocked(
        ownerUserId: String,
        runtimeState: NutritionMealRuntimeState,
        plan: NutritionMealPlanDecision,
        nowEpochMs: Long,
        forceReschedule: Boolean,
    ): NutritionMealSyncResult {
        val meal = plan.meal
        val triggerMs = plan.nextTriggerEpochMs

        if (!plan.shouldScheduleAlarm || triggerMs == null) {
            alarmBackend.cancelMealAlarm(packageName, meal)
            store.updateMealRuntimeState(
                ownerUserId = ownerUserId,
                meal = meal,
                clearNextPlannedTrigger = true,
                clearLastScheduledRevision = true,
            )
            return NutritionMealSyncResult(
                meal = meal,
                status = NutritionScheduleSyncStatus.CANCELLED,
                plan = plan,
            )
        }

        val matchesExistingFuture = !forceReschedule &&
            runtimeState.nextPlannedTriggerEpochMs == triggerMs &&
            runtimeState.lastScheduledRevision == plan.scheduleRevision &&
            triggerMs > nowEpochMs &&
            alarmBackend.hasPendingMealAlarm(packageName, meal)

        if (matchesExistingFuture) {
            return NutritionMealSyncResult(
                meal = meal,
                status = NutritionScheduleSyncStatus.SCHEDULED,
                plan = plan,
            )
        }

        val spec = buildAlarmIntentSpec(
            packageName = packageName,
            ownerUserId = ownerUserId,
            meal = meal,
            scheduleRevision = plan.scheduleRevision,
            plannedTriggerEpochMs = triggerMs,
            sdkInt = sdkInt,
        )
        val result = try {
            alarmBackend.scheduleMealAlarm(spec)
        } catch (_: SecurityException) {
            NutritionAlarmScheduleResult(
                scheduled = false,
                errorCategory = AndroidNutritionAlarmBackend.ERROR_SECURITY_EXCEPTION,
            )
        } catch (_: RuntimeException) {
            NutritionAlarmScheduleResult(
                scheduled = false,
                errorCategory = AndroidNutritionAlarmBackend.ERROR_ALARM_SCHEDULE_FAILED,
            )
        }

        if (!result.scheduled) {
            store.updateMealRuntimeState(
                ownerUserId = ownerUserId,
                meal = meal,
                clearNextPlannedTrigger = true,
                clearLastScheduledRevision = true,
            )
            return NutritionMealSyncResult(
                meal = meal,
                status = NutritionScheduleSyncStatus.SCHEDULE_FAILED,
                plan = plan,
                errorCategory = result.errorCategory ?: AndroidNutritionAlarmBackend.ERROR_ALARM_SCHEDULE_FAILED,
            )
        }

        store.updateMealRuntimeState(
            ownerUserId = ownerUserId,
            meal = meal,
            nextPlannedTriggerEpochMs = triggerMs,
            lastScheduledRevision = plan.scheduleRevision,
        )
        return NutritionMealSyncResult(
            meal = meal,
            status = NutritionScheduleSyncStatus.SCHEDULED,
            plan = plan,
        )
    }

    companion object {
        const val BREAKFAST_ALARM_REQUEST_CODE = 43021
        const val LUNCH_ALARM_REQUEST_CODE = 43022
        const val DINNER_ALARM_REQUEST_CODE = 43023
        const val SNACKS_ALARM_REQUEST_CODE = 43024

        /**
         * Target broadcast receiver class to be implemented in Prompt 3.
         * Referenced as a string constant here so Prompt 2 stays compile-safe.
         */
        const val ALARM_RECEIVER_CLASS_NAME =
            "com.example.fittrack.nutrition.NutritionReminderAlarmReceiver"
        const val ACTION_NUTRITION_ALARM =
            "com.example.fittrack.nutrition.action.ALARM_TRIGGER"

        const val EXTRA_OWNER_USER_ID = "extra_nutrition_owner_user_id"
        const val EXTRA_MEAL_TYPE = "extra_nutrition_meal_type"
        const val EXTRA_SCHEDULE_REVISION = "extra_nutrition_schedule_revision"
        const val EXTRA_PLANNED_TRIGGER_EPOCH_MS = "extra_nutrition_planned_trigger_epoch_ms"

        fun alarmRequestCode(meal: NutritionMealType): Int = when (meal) {
            NutritionMealType.BREAKFAST -> BREAKFAST_ALARM_REQUEST_CODE
            NutritionMealType.LUNCH -> LUNCH_ALARM_REQUEST_CODE
            NutritionMealType.DINNER -> DINNER_ALARM_REQUEST_CODE
            NutritionMealType.SNACKS -> SNACKS_ALARM_REQUEST_CODE
        }

        fun pendingIntentFlags(sdkInt: Int): Int =
            if (sdkInt >= Build.VERSION_CODES.M) {
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
            } else {
                PendingIntent.FLAG_UPDATE_CURRENT
            }

        fun buildAlarmIntentSpec(
            packageName: String,
            ownerUserId: String,
            meal: NutritionMealType,
            scheduleRevision: Long,
            plannedTriggerEpochMs: Long,
            sdkInt: Int = Build.VERSION.SDK_INT,
        ): NutritionAlarmIntentSpec = NutritionAlarmIntentSpec(
            packageName = packageName,
            receiverClassName = ALARM_RECEIVER_CLASS_NAME,
            action = ACTION_NUTRITION_ALARM,
            requestCode = alarmRequestCode(meal),
            flags = pendingIntentFlags(sdkInt),
            ownerUserId = ownerUserId,
            meal = meal,
            scheduleRevision = scheduleRevision,
            plannedTriggerEpochMs = plannedTriggerEpochMs,
        )
    }
}
