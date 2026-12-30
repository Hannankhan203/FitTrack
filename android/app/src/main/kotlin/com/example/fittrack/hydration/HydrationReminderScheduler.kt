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

internal interface HydrationAlarmToken {
    fun cancel()
}

internal interface HydrationPlatformAlarmGateway {
    fun hasAlarmManager(): Boolean
    fun findBroadcastToken(packageName: String, requestCode: Int, flags: Int): HydrationAlarmToken?
    fun createBroadcastToken(spec: HydrationAlarmIntentSpec, requestCode: Int): HydrationAlarmToken
    fun setAndAllowWhileIdleOrSet(triggerAtMillis: Long, token: HydrationAlarmToken)
    fun cancelAlarmAndToken(token: HydrationAlarmToken)
}

private class AndroidAlarmToken(
    val pendingIntent: PendingIntent,
) : HydrationAlarmToken {
    override fun cancel() {
        pendingIntent.cancel()
    }
}

private class AndroidPlatformAlarmGateway(
    private val appContext: Context,
) : HydrationPlatformAlarmGateway {
    private val alarmManager: AlarmManager? =
        appContext.getSystemService(Context.ALARM_SERVICE) as? AlarmManager

    override fun hasAlarmManager(): Boolean = alarmManager != null

    override fun findBroadcastToken(
        packageName: String,
        requestCode: Int,
        flags: Int,
    ): HydrationAlarmToken? {
        val intent = Intent(appContext, HydrationReminderAlarmReceiver::class.java).apply {
            action = HydrationReminderScheduler.ACTION_HYDRATION_ALARM
            `package` = packageName
        }
        val existing = PendingIntent.getBroadcast(appContext, requestCode, intent, flags) ?: return null
        return AndroidAlarmToken(existing)
    }

    override fun createBroadcastToken(
        spec: HydrationAlarmIntentSpec,
        requestCode: Int,
    ): HydrationAlarmToken {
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
        val pendingIntent = PendingIntent.getBroadcast(
            appContext,
            requestCode,
            intent,
            spec.flags,
        ) ?: throw IllegalStateException("PendingIntent.getBroadcast returned null.")
        return AndroidAlarmToken(pendingIntent)
    }

    override fun setAndAllowWhileIdleOrSet(
        triggerAtMillis: Long,
        token: HydrationAlarmToken,
    ) {
        val manager = alarmManager ?: throw IllegalStateException("AlarmManager unavailable.")
        val pendingIntent = (token as AndroidAlarmToken).pendingIntent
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

    override fun cancelAlarmAndToken(token: HydrationAlarmToken) {
        val pendingIntent = (token as AndroidAlarmToken).pendingIntent
        try {
            alarmManager?.cancel(pendingIntent)
        } finally {
            pendingIntent.cancel()
        }
    }
}

class AndroidHydrationAlarmBackend internal constructor(
    private val gateway: HydrationPlatformAlarmGateway,
    private val sdkInt: Int = Build.VERSION.SDK_INT,
) : HydrationAlarmBackend {

    constructor(context: Context) : this(
        gateway = AndroidPlatformAlarmGateway(context.applicationContext),
        sdkInt = Build.VERSION.SDK_INT,
    )

    override fun scheduleSingleAlarm(spec: HydrationAlarmIntentSpec): Boolean =
        scheduleSingleAlarmDetailed(spec).scheduled

    override fun scheduleSingleAlarmDetailed(spec: HydrationAlarmIntentSpec): HydrationAlarmScheduleResult {
        if (!gateway.hasAlarmManager()) {
            return HydrationAlarmScheduleResult(
                scheduled = false,
                errorCategory = HydrationDiagnosticErrorCategory.ALARM_MANAGER_UNAVAILABLE,
            )
        }

        val slots = slotRequestCodesFor(spec.requestCode)
        val noCreateFlags = noCreatePendingIntentFlags()
        val existingBySlot = linkedMapOf<Int, HydrationAlarmToken>()
        for (requestCode in slots) {
            val token = try {
                gateway.findBroadcastToken(spec.packageName, requestCode, noCreateFlags)
            } catch (_: RuntimeException) {
                null
            }
            if (token != null) {
                existingBySlot[requestCode] = token
            }
        }

        // Prefer an unused registration slot so the currently active PendingIntent
        // token and extras stay intact until replacement registration succeeds.
        val targetRequestCode = slots.firstOrNull { it !in existingBySlot } ?: slots.first()
        val tokenInTargetSlot = existingBySlot.remove(targetRequestCode)
        if (tokenInTargetSlot != null) {
            try {
                gateway.cancelAlarmAndToken(tokenInTargetSlot)
            } catch (_: RuntimeException) {
                return HydrationAlarmScheduleResult(
                    scheduled = false,
                    errorCategory = HydrationDiagnosticErrorCategory.ALARM_CANCEL_FAILED,
                )
            }
        }

        val newToken = try {
            gateway.createBroadcastToken(spec, targetRequestCode)
        } catch (_: SecurityException) {
            return HydrationAlarmScheduleResult(
                scheduled = false,
                errorCategory = HydrationDiagnosticErrorCategory.SECURITY_EXCEPTION,
            )
        } catch (_: RuntimeException) {
            return HydrationAlarmScheduleResult(
                scheduled = false,
                errorCategory = HydrationDiagnosticErrorCategory.PENDING_INTENT_FAILED,
            )
        }

        try {
            gateway.setAndAllowWhileIdleOrSet(spec.plannedTriggerEpochMs, newToken)
        } catch (_: SecurityException) {
            cancelTokenSafely(newToken)
            return HydrationAlarmScheduleResult(
                scheduled = false,
                errorCategory = HydrationDiagnosticErrorCategory.SECURITY_EXCEPTION,
            )
        } catch (_: RuntimeException) {
            cancelTokenSafely(newToken)
            return HydrationAlarmScheduleResult(
                scheduled = false,
                errorCategory = HydrationDiagnosticErrorCategory.ALARM_SCHEDULE_FAILED,
            )
        }

        // Retire obsolete registrations only after the replacement alarm succeeds.
        for (obsoleteToken in existingBySlot.values) {
            cancelTokenSafely(obsoleteToken)
        }
        return HydrationAlarmScheduleResult(scheduled = true)
    }

    /**
     * Checks whether any hydration alarm [PendingIntent] token currently exists
     * via `FLAG_NO_CREATE`.
     *
     * Because failed registrations immediately cancel their newly created
     * [PendingIntent] tokens, a `false` result reliably indicates no pending
     * registration exists. However, Android provides no public API to query
     * [AlarmManager]'s internal queue directly, so `FLAG_NO_CREATE` only proves
     * token existence rather than OS queue survival after force-stop or OEM kills.
     */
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

    private fun cancelTokenSafely(token: HydrationAlarmToken) {
        try {
            gateway.cancelAlarmAndToken(token)
        } catch (_: RuntimeException) {
            // Best-effort token cleanup must not mask scheduling status.
        }
    }

    private fun slotRequestCodesFor(baseRequestCode: Int): List<Int> =
        if (baseRequestCode == HydrationReminderScheduler.ALARM_INTENT_REQUEST_CODE) {
            ALL_ALARM_SLOT_REQUEST_CODES
        } else {
            listOf(
                baseRequestCode,
                HydrationReminderScheduler.ALT_ALARM_INTENT_REQUEST_CODE,
            ).distinct()
        }

    private fun noCreatePendingIntentFlags(): Int =
        if (sdkInt >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_NO_CREATE
        } else {
            PendingIntent.FLAG_NO_CREATE
        }

    companion object {
        private val ALL_ALARM_SLOT_REQUEST_CODES = listOf(
            HydrationReminderScheduler.ALARM_INTENT_REQUEST_CODE,
            HydrationReminderScheduler.ALT_ALARM_INTENT_REQUEST_CODE,
        )
    }
}

/**
 * Single-next-alarm Android [AlarmManager] scheduler backed by
 * [HydrationReminderPlanner] and [HydrationReminderStore].
 *
 * Guarantees:
 * - Never schedules repeating alarms.
 * - Never requests `SCHEDULE_EXACT_ALARM` or `USE_EXACT_ALARM`.
 * - Preserves any valid future alarm for the active owner until its replacement
 *   registration succeeds, retiring obsolete registrations afterward.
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
        clearFailedAttempt: Boolean = false,
    ): HydrationScheduleSyncResult {
        var activeState = store.readActiveState()
        val ownerId = activeState.activeOwnerUserId
        val settings = activeState.settings
        if (!activeState.isSchemaSupported || ownerId == null || settings == null) {
            alarmBackend.cancelPendingAlarm(packageName)
            return HydrationScheduleSyncResult(
                status = HydrationScheduleSyncStatus.CANCELLED,
                plan = null,
            )
        }

        if (clearFailedAttempt && activeState.lastAttemptedSlotEpochMs != null) {
            val cleared = store.clearFailedAttempt(ownerId)
            if (cleared.succeeded) {
                activeState = cleared.value
            }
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
        @Suppress("UNUSED_PARAMETER")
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
                clearScheduleErrorCategory = true,
            )
            return HydrationScheduleSyncResult(
                status = HydrationScheduleSyncStatus.CANCELLED,
                plan = plan,
            )
        }

        val existingTriggerMs = currentState.nextPlannedTriggerEpochMs
        val hasPreservableExistingAlarm =
            currentState.activeOwnerUserId == ownerUserId &&
                existingTriggerMs != null &&
                existingTriggerMs > nowEpochMs &&
                currentState.lastScheduledRevision != null &&
                currentState.lastScheduledTriggerKind != null &&
                alarmBackend.hasPendingAlarm(packageName)

        val canPreserveExistingAlarm =
            !forceReschedule &&
                hasPreservableExistingAlarm &&
                existingTriggerMs == triggerMs &&
                currentState.lastScheduledRevision == plan.scheduleRevision &&
                currentState.lastScheduledTriggerKind == triggerKind.id

        if (canPreserveExistingAlarm) {
            if (currentState.lastScheduleOutcome == null || currentState.lastScheduleErrorCategory != null) {
                store.updateScheduleRuntimeState(
                    ownerUserId = ownerUserId,
                    lastScheduleOutcome = HydrationDeliveryOutcome.ALARM_SCHEDULED,
                    clearScheduleErrorCategory = true,
                    lastScheduleUpdatedEpochMs = nowEpochMs.takeIf { it > 0L },
                )
            }
            return HydrationScheduleSyncResult(
                status = HydrationScheduleSyncStatus.SCHEDULED,
                plan = plan,
            )
        }

        // If an alarm token exists when no active owner match or prior trigger metadata
        // is present (e.g., owner switch or orphaned token), retire it before scheduling.
        if ((currentState.activeOwnerUserId != ownerUserId || existingTriggerMs == null) &&
            alarmBackend.hasPendingAlarm(packageName)
        ) {
            alarmBackend.cancelPendingAlarm(packageName)
        }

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

        if (!scheduleResult.scheduled) {
            val errorCategory = HydrationDiagnosticErrorCategory.sanitize(scheduleResult.errorCategory)
                ?: HydrationDiagnosticErrorCategory.ALARM_SCHEDULE_FAILED
            if (!hasPreservableExistingAlarm && alarmBackend.hasPendingAlarm(packageName)) {
                alarmBackend.cancelPendingAlarm(packageName)
            }
            store.updateScheduleRuntimeState(
                ownerUserId = ownerUserId,
                clearNextPlannedTrigger = !hasPreservableExistingAlarm,
                clearLastScheduledMetadata = !hasPreservableExistingAlarm,
                lastScheduleOutcome = HydrationDeliveryOutcome.NEXT_ALARM_SCHEDULE_FAILED,
                scheduleErrorCategory = errorCategory,
                lastScheduleUpdatedEpochMs = nowEpochMs.takeIf { it > 0L },
                scheduleEvent = nowEpochMs.takeIf { it > 0L }?.let { ts ->
                    HydrationDeliveryEvent(
                        eventEpochMs = ts,
                        plannedSlotEpochMs = triggerMs,
                        outcome = HydrationDeliveryOutcome.NEXT_ALARM_SCHEDULE_FAILED,
                        errorCategory = errorCategory,
                    )
                },
            )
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
            lastScheduleOutcome = HydrationDeliveryOutcome.ALARM_SCHEDULED,
            clearScheduleErrorCategory = true,
            lastScheduleUpdatedEpochMs = nowEpochMs.takeIf { it > 0L },
            scheduleEvent = nowEpochMs.takeIf { it > 0L }?.let { ts ->
                HydrationDeliveryEvent(
                    eventEpochMs = ts,
                    plannedSlotEpochMs = triggerMs,
                    outcome = HydrationDeliveryOutcome.ALARM_SCHEDULED,
                    errorCategory = null,
                )
            },
        )
        return HydrationScheduleSyncResult(
            status = HydrationScheduleSyncStatus.SCHEDULED,
            plan = plan,
        )
    }

    fun cancelPendingAlarmOnly(): Boolean = alarmBackend.cancelPendingAlarm(packageName)

    companion object {
        const val ALARM_INTENT_REQUEST_CODE = HydrationNotificationManager.ALARM_INTENT_REQUEST_CODE
        const val ALT_ALARM_INTENT_REQUEST_CODE = 42007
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
