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
    val assignedRequestCode: Int? = null,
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

    fun scheduleAlarmPreservingOverdue(
        spec: HydrationAlarmIntentSpec,
        @Suppress("UNUSED_PARAMETER")
        preservedOverdueRequestCode: Int?,
    ): HydrationAlarmScheduleResult = scheduleSingleAlarmDetailed(spec)

    fun hasPendingAlarm(packageName: String): Boolean
    fun hasPendingAlarm(
        packageName: String,
        @Suppress("UNUSED_PARAMETER")
        requestCode: Int,
    ): Boolean = hasPendingAlarm(packageName)

    fun resolvePendingRequestCode(
        packageName: String,
        preferredRequestCode: Int?,
    ): Int? = preferredRequestCode?.takeIf { hasPendingAlarm(packageName, it) }

    fun cancelPendingAlarm(packageName: String): Boolean
    fun cancelAlarmSlot(
        packageName: String,
        @Suppress("UNUSED_PARAMETER")
        requestCode: Int,
    ): Boolean = cancelPendingAlarm(packageName)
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

    override fun scheduleSingleAlarmDetailed(spec: HydrationAlarmIntentSpec): HydrationAlarmScheduleResult =
        scheduleAlarmPreservingOverdue(spec = spec, preservedOverdueRequestCode = null)

    override fun scheduleAlarmPreservingOverdue(
        spec: HydrationAlarmIntentSpec,
        preservedOverdueRequestCode: Int?,
    ): HydrationAlarmScheduleResult {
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

        // Keep the caller-verified preserved overdue PendingIntent intact in its slot
        // while registering the replacement / next-future alarm in the alternate slot.
        if (preservedOverdueRequestCode != null && preservedOverdueRequestCode in slots) {
            existingBySlot.remove(preservedOverdueRequestCode)
        }

        val candidateSlots = if (preservedOverdueRequestCode != null && slots.size > 1) {
            slots.filter { it != preservedOverdueRequestCode }
        } else {
            slots
        }
        // Prefer an unused registration slot so the currently active PendingIntent
        // token and extras stay intact until replacement registration succeeds.
        val targetRequestCode = candidateSlots.firstOrNull { it !in existingBySlot }
            ?: candidateSlots.first()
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
        return HydrationAlarmScheduleResult(
            scheduled = true,
            assignedRequestCode = targetRequestCode,
        )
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

    override fun hasPendingAlarm(packageName: String, requestCode: Int): Boolean {
        val noCreateFlags = noCreatePendingIntentFlags()
        return try {
            gateway.findBroadcastToken(packageName, requestCode, noCreateFlags) != null
        } catch (_: RuntimeException) {
            false
        }
    }

    override fun resolvePendingRequestCode(packageName: String, preferredRequestCode: Int?): Int? {
        if (preferredRequestCode != null) {
            return preferredRequestCode.takeIf { hasPendingAlarm(packageName, it) }
        }
        val noCreateFlags = noCreatePendingIntentFlags()
        val activeSlots = ALL_ALARM_SLOT_REQUEST_CODES.filter { requestCode ->
            try {
                gateway.findBroadcastToken(packageName, requestCode, noCreateFlags) != null
            } catch (_: RuntimeException) {
                false
            }
        }
        return activeSlots.singleOrNull() ?: activeSlots.firstOrNull()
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

    override fun cancelAlarmSlot(packageName: String, requestCode: Int): Boolean {
        if (!gateway.hasAlarmManager()) {
            return false
        }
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
 * - Preserves any valid future alarm or eligible overdue pending alarm for the
 *   active owner until delivered, superseded, or invalidated while keeping
 *   pending registrations strictly bounded across the two request-code slots.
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

    private data class TrackedAlarmCandidate(
        val triggerEpochMs: Long,
        val revision: Long?,
        val triggerKind: HydrationTriggerKind?,
        val requestCode: Int?,
        val fromPreservedOverdueState: Boolean,
    )

    fun hasPendingAlarm(): Boolean = HydrationReminderStore.withExecutionLock {
        alarmBackend.hasPendingAlarm(packageName)
    }

    fun syncSchedule(
        nowEpochMs: Long = clockMs(),
        timeZone: TimeZone = timeZoneProvider(),
        forceReschedule: Boolean = false,
        recordScheduledOutcome: Boolean = true,
        clearFailedAttempt: Boolean = false,
    ): HydrationScheduleSyncResult = HydrationReminderStore.withExecutionLock {
        var activeState = store.readActiveState()
        val ownerId = activeState.activeOwnerUserId
        val settings = activeState.settings
        if (!activeState.isSchemaSupported || ownerId == null || settings == null) {
            alarmBackend.cancelPendingAlarm(packageName)
            return@withExecutionLock HydrationScheduleSyncResult(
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
        applyPlanLocked(
            ownerUserId = ownerId,
            plan = plan,
            nowEpochMs = nowEpochMs,
            forceReschedule = forceReschedule,
            recordScheduledOutcome = recordScheduledOutcome,
            timeZone = timeZone,
        )
    }

    fun applyPlan(
        ownerUserId: String,
        plan: HydrationReminderPlanDecision,
        nowEpochMs: Long = clockMs(),
        forceReschedule: Boolean = false,
        recordScheduledOutcome: Boolean = true,
        @Suppress("UNUSED_PARAMETER")
        activeStateSnapshot: HydrationReminderActiveState? = null,
        timeZone: TimeZone = timeZoneProvider(),
    ): HydrationScheduleSyncResult = HydrationReminderStore.withExecutionLock {
        applyPlanLocked(
            ownerUserId = ownerUserId,
            plan = plan,
            nowEpochMs = nowEpochMs,
            forceReschedule = forceReschedule,
            recordScheduledOutcome = recordScheduledOutcome,
            timeZone = timeZone,
        )
    }

    private fun applyPlanLocked(
        ownerUserId: String,
        plan: HydrationReminderPlanDecision,
        nowEpochMs: Long,
        forceReschedule: Boolean,
        @Suppress("UNUSED_PARAMETER")
        recordScheduledOutcome: Boolean,
        timeZone: TimeZone,
    ): HydrationScheduleSyncResult {
        // Always re-read authoritative state under EXECUTION_LOCK so an obsolete
        // caller snapshot can never overwrite newer delivery or overdue metadata.
        val currentState = store.readActiveState()
        val ownerMatches = currentState.isSchemaSupported &&
            currentState.hasActiveOwner &&
            currentState.activeOwnerUserId == ownerUserId
        if (!ownerMatches) {
            return HydrationScheduleSyncResult(
                status = HydrationScheduleSyncStatus.CANCELLED,
                plan = null,
            )
        }
        val effectiveSettings = currentState.settings
        val effectivePlan = if (effectiveSettings != null &&
            effectiveSettings.scheduleRevision != plan.scheduleRevision
        ) {
            HydrationReminderPlanner.plan(
                HydrationReminderPlanInput(
                    activeOwnerUserId = ownerUserId,
                    settings = effectiveSettings,
                    nowEpochMs = nowEpochMs,
                    timeZone = timeZone,
                    hydrationSnapshot = currentState.hydrationSnapshot,
                    snoozeUntilEpochMs = currentState.snoozeUntilEpochMs,
                ),
            )
        } else {
            plan
        }
        val triggerMs = effectivePlan.nextTriggerEpochMs
        val triggerKind = effectivePlan.nextTriggerKind

        val primaryCandidate = if (ownerMatches && currentState.nextPlannedTriggerEpochMs != null) {
            val resolvedCode = alarmBackend.resolvePendingRequestCode(
                packageName = packageName,
                preferredRequestCode = currentState.nextPlannedRequestCode,
            )
            val isPending = if (resolvedCode != null) {
                alarmBackend.hasPendingAlarm(packageName, resolvedCode)
            } else {
                currentState.nextPlannedRequestCode == null && alarmBackend.hasPendingAlarm(packageName)
            }
            if (isPending) {
                TrackedAlarmCandidate(
                    triggerEpochMs = currentState.nextPlannedTriggerEpochMs,
                    revision = currentState.lastScheduledRevision,
                    triggerKind = HydrationTriggerKind.fromId(currentState.lastScheduledTriggerKind),
                    requestCode = resolvedCode,
                    fromPreservedOverdueState = false,
                )
            } else {
                null
            }
        } else {
            null
        }

        val storedOverdueCandidate = if (ownerMatches && currentState.preservedOverdueTriggerEpochMs != null) {
            val rawCode = currentState.preservedOverdueRequestCode
            val resolvedCode = if (rawCode != null) {
                rawCode.takeIf { alarmBackend.hasPendingAlarm(packageName, it) }
            } else if (primaryCandidate == null) {
                alarmBackend.resolvePendingRequestCode(packageName, null)
            } else {
                null
            }
            val isPending = if (resolvedCode != null) {
                alarmBackend.hasPendingAlarm(packageName, resolvedCode)
            } else {
                rawCode == null && primaryCandidate == null && alarmBackend.hasPendingAlarm(packageName)
            }
            val duplicatesPrimarySlot = primaryCandidate != null &&
                resolvedCode != null &&
                resolvedCode == primaryCandidate.requestCode
            if (isPending && !duplicatesPrimarySlot) {
                TrackedAlarmCandidate(
                    triggerEpochMs = currentState.preservedOverdueTriggerEpochMs,
                    revision = currentState.preservedOverdueRevision,
                    triggerKind = HydrationTriggerKind.fromId(currentState.preservedOverdueTriggerKind),
                    requestCode = resolvedCode,
                    fromPreservedOverdueState = true,
                )
            } else {
                null
            }
        } else {
            null
        }

        val settings = currentState.settings
        fun evaluateOverdueDecision(candidate: TrackedAlarmCandidate): HydrationOverdueAlarmDecision {
            if (settings == null) {
                return HydrationOverdueAlarmDecision(
                    disposition = HydrationOverdueAlarmDisposition.INVALID_DISABLED,
                    shouldPreserve = false,
                )
            }
            return HydrationReminderPlanner.evaluateOverduePendingAlarm(
                HydrationOverdueAlarmEvaluationInput(
                    activeOwnerUserId = ownerUserId,
                    pendingOwnerUserId = ownerUserId,
                    settings = settings,
                    pendingScheduleRevision = candidate.revision,
                    pendingTriggerKind = candidate.triggerKind,
                    pendingTriggerEpochMs = candidate.triggerEpochMs,
                    nowEpochMs = nowEpochMs,
                    timeZone = timeZone,
                    hydrationSnapshot = currentState.hydrationSnapshot,
                    snoozeUntilEpochMs = currentState.snoozeUntilEpochMs,
                    lastFiredSlotEpochMs = currentState.lastFiredSlotEpochMs,
                    lastAttemptedSlotEpochMs = currentState.lastAttemptedSlotEpochMs,
                ),
            )
        }

        if (!effectivePlan.shouldScheduleAlarm || triggerMs == null || triggerKind == null) {
            val supersededOverdueEvents = if (ownerMatches && nowEpochMs > 0L) {
                buildList {
                    storedOverdueCandidate?.let { candidate ->
                        add(
                            HydrationDeliveryEvent(
                                eventEpochMs = nowEpochMs,
                                plannedSlotEpochMs = candidate.triggerEpochMs,
                                outcome = HydrationDeliveryOutcome.OVERDUE_ALARM_SUPERSEDED,
                            ),
                        )
                    }
                    if (primaryCandidate != null &&
                        primaryCandidate.triggerEpochMs <= nowEpochMs &&
                        evaluateOverdueDecision(primaryCandidate).disposition !=
                        HydrationOverdueAlarmDisposition.INVALID_ALREADY_HANDLED
                    ) {
                        add(
                            HydrationDeliveryEvent(
                                eventEpochMs = nowEpochMs,
                                plannedSlotEpochMs = primaryCandidate.triggerEpochMs,
                                outcome = HydrationDeliveryOutcome.OVERDUE_ALARM_SUPERSEDED,
                            ),
                        )
                    }
                }.distinctBy { it.plannedSlotEpochMs }
            } else {
                emptyList()
            }

            alarmBackend.cancelPendingAlarm(packageName)
            store.updateScheduleRuntimeState(
                ownerUserId = ownerUserId,
                clearSnooze = effectivePlan.shouldClearSnooze,
                clearNextPlannedTrigger = true,
                clearLastScheduledMetadata = true,
                clearScheduleErrorCategory = true,
                clearPreservedOverdue = true,
                additionalScheduleEvents = supersededOverdueEvents,
            )
            return HydrationScheduleSyncResult(
                status = HydrationScheduleSyncStatus.CANCELLED,
                plan = effectivePlan,
            )
        }

        var futurePrimary: TrackedAlarmCandidate? = null
        val validOverdueCandidates = ArrayList<TrackedAlarmCandidate>(2)
        val invalidOverdueCandidates = ArrayList<TrackedAlarmCandidate>(2)
        val reportableInvalidCandidates = ArrayList<TrackedAlarmCandidate>(2)

        if (primaryCandidate != null) {
            if (primaryCandidate.triggerEpochMs > nowEpochMs) {
                futurePrimary = primaryCandidate
            } else {
                val overdueDecision = evaluateOverdueDecision(primaryCandidate)
                if (overdueDecision.shouldPreserve) {
                    validOverdueCandidates.add(primaryCandidate)
                } else {
                    invalidOverdueCandidates.add(primaryCandidate)
                    if (overdueDecision.disposition != HydrationOverdueAlarmDisposition.INVALID_ALREADY_HANDLED) {
                        reportableInvalidCandidates.add(primaryCandidate)
                    }
                }
            }
        }

        if (storedOverdueCandidate != null) {
            if (storedOverdueCandidate.triggerEpochMs > nowEpochMs) {
                if (futurePrimary == null &&
                    storedOverdueCandidate.triggerEpochMs == triggerMs &&
                    storedOverdueCandidate.revision == effectivePlan.scheduleRevision &&
                    storedOverdueCandidate.triggerKind == triggerKind
                ) {
                    futurePrimary = storedOverdueCandidate
                } else {
                    invalidOverdueCandidates.add(storedOverdueCandidate)
                    reportableInvalidCandidates.add(storedOverdueCandidate)
                }
            } else if (evaluateOverdueDecision(storedOverdueCandidate).shouldPreserve) {
                validOverdueCandidates.add(storedOverdueCandidate)
            } else {
                invalidOverdueCandidates.add(storedOverdueCandidate)
                reportableInvalidCandidates.add(storedOverdueCandidate)
            }
        }

        val chosenOverdue = validOverdueCandidates.maxByOrNull { it.triggerEpochMs }
        val supersededByNewerOverdue = if (chosenOverdue != null) {
            validOverdueCandidates.filter { it !== chosenOverdue }
        } else {
            emptyList()
        }
        val retiredOverdueCandidates = invalidOverdueCandidates + supersededByNewerOverdue
        val reportableSupersededCandidates = reportableInvalidCandidates + supersededByNewerOverdue
        val supersededOverdueEvents = if (nowEpochMs > 0L) {
            reportableSupersededCandidates
                .map { candidate ->
                    HydrationDeliveryEvent(
                        eventEpochMs = nowEpochMs,
                        plannedSlotEpochMs = candidate.triggerEpochMs,
                        outcome = HydrationDeliveryOutcome.OVERDUE_ALARM_SUPERSEDED,
                    )
                }
                .distinctBy { it.plannedSlotEpochMs }
        } else {
            emptyList()
        }
        val newlyPreservedOverdue = chosenOverdue != null && !chosenOverdue.fromPreservedOverdueState

        val canPreserveExactFuture =
            !forceReschedule &&
                futurePrimary != null &&
                futurePrimary.triggerEpochMs == triggerMs &&
                futurePrimary.revision == effectivePlan.scheduleRevision &&
                futurePrimary.triggerKind == triggerKind

        val shouldClearSnoozeNow =
            effectivePlan.shouldClearSnooze && chosenOverdue?.triggerKind != HydrationTriggerKind.SNOOZE

        if (canPreserveExactFuture) {
            val activeFuture = futurePrimary!!
            for (obsoleteOverdue in retiredOverdueCandidates) {
                val obsoleteCode = obsoleteOverdue.requestCode
                if (obsoleteCode != null &&
                    obsoleteCode != activeFuture.requestCode &&
                    obsoleteCode != chosenOverdue?.requestCode
                ) {
                    alarmBackend.cancelAlarmSlot(packageName, obsoleteCode)
                }
            }

            val overdueMetadataChanged = if (chosenOverdue != null) {
                currentState.preservedOverdueTriggerEpochMs != chosenOverdue.triggerEpochMs ||
                    currentState.preservedOverdueRevision != chosenOverdue.revision ||
                    currentState.preservedOverdueTriggerKind != chosenOverdue.triggerKind?.id ||
                    currentState.preservedOverdueRequestCode != chosenOverdue.requestCode
            } else {
                currentState.preservedOverdueTriggerEpochMs != null ||
                    currentState.preservedOverdueRevision != null ||
                    currentState.preservedOverdueTriggerKind != null ||
                    currentState.preservedOverdueRequestCode != null
            }
            val futureMetadataNeedsSync =
                currentState.nextPlannedTriggerEpochMs != activeFuture.triggerEpochMs ||
                    currentState.lastScheduledRevision != activeFuture.revision ||
                    currentState.lastScheduledTriggerKind != activeFuture.triggerKind?.id ||
                    (activeFuture.requestCode != null &&
                        currentState.nextPlannedRequestCode != activeFuture.requestCode)
            val needsOutcomeHeal =
                currentState.lastScheduleOutcome == null || currentState.lastScheduleErrorCategory != null
            val preservedEvent = if (newlyPreservedOverdue && nowEpochMs > 0L) {
                listOf(
                    HydrationDeliveryEvent(
                        eventEpochMs = nowEpochMs,
                        plannedSlotEpochMs = chosenOverdue!!.triggerEpochMs,
                        outcome = HydrationDeliveryOutcome.OVERDUE_ALARM_PRESERVED,
                    ),
                )
            } else {
                emptyList()
            }
            val eventsToAppend = supersededOverdueEvents + preservedEvent

            if (shouldClearSnoozeNow ||
                overdueMetadataChanged ||
                futureMetadataNeedsSync ||
                needsOutcomeHeal ||
                eventsToAppend.isNotEmpty()
            ) {
                store.updateScheduleRuntimeState(
                    ownerUserId = ownerUserId,
                    clearSnooze = shouldClearSnoozeNow,
                    nextPlannedTriggerEpochMs = activeFuture.triggerEpochMs.takeIf { futureMetadataNeedsSync },
                    lastScheduledRevision = activeFuture.revision.takeIf { futureMetadataNeedsSync },
                    lastScheduledTriggerKind = activeFuture.triggerKind?.id.takeIf { futureMetadataNeedsSync },
                    nextPlannedRequestCode = activeFuture.requestCode.takeIf { futureMetadataNeedsSync },
                    lastScheduleOutcome = if (needsOutcomeHeal) HydrationDeliveryOutcome.ALARM_SCHEDULED else null,
                    clearScheduleErrorCategory = needsOutcomeHeal,
                    lastScheduleUpdatedEpochMs = nowEpochMs.takeIf { needsOutcomeHeal && it > 0L },
                    preservedOverdueTriggerEpochMs = chosenOverdue?.triggerEpochMs,
                    preservedOverdueRevision = chosenOverdue?.revision,
                    preservedOverdueTriggerKind = chosenOverdue?.triggerKind?.id,
                    preservedOverdueRequestCode = chosenOverdue?.requestCode,
                    clearPreservedOverdue = chosenOverdue == null,
                    additionalScheduleEvents = eventsToAppend,
                )
            }
            return HydrationScheduleSyncResult(
                status = HydrationScheduleSyncStatus.SCHEDULED,
                plan = effectivePlan,
            )
        }

        if (shouldClearSnoozeNow) {
            store.updateScheduleRuntimeState(
                ownerUserId = ownerUserId,
                clearSnooze = true,
            )
        }

        // If an invalid/superseded overdue token sits in a known slot alongside
        // a preserved overdue token or a valid future primary, explicitly cancel
        // only that invalidated slot before registering the next alarm.
        if (chosenOverdue != null || futurePrimary != null) {
            for (obsoleteOverdue in retiredOverdueCandidates) {
                val obsoleteCode = obsoleteOverdue.requestCode
                if (obsoleteCode != null &&
                    obsoleteCode != chosenOverdue?.requestCode &&
                    obsoleteCode != futurePrimary?.requestCode
                ) {
                    alarmBackend.cancelAlarmSlot(packageName, obsoleteCode)
                }
            }
        }

        val intentSpec = buildAlarmIntentSpec(
            packageName = packageName,
            ownerUserId = ownerUserId,
            scheduleRevision = effectivePlan.scheduleRevision,
            triggerKind = triggerKind,
            plannedTriggerEpochMs = triggerMs,
            sdkInt = sdkInt,
        )
        val scheduleResult = executeSchedule(
            intentSpec = intentSpec,
            preservedOverdueRequestCode = chosenOverdue?.requestCode,
        )
        return finalizeReplacementResult(
            ownerUserId = ownerUserId,
            plan = effectivePlan,
            triggerMs = triggerMs,
            triggerKind = triggerKind,
            nowEpochMs = nowEpochMs,
            scheduleResult = scheduleResult,
            futurePrimary = futurePrimary,
            chosenOverdue = chosenOverdue,
            newlyPreservedOverdue = newlyPreservedOverdue,
            supersededOverdueEvents = supersededOverdueEvents,
        )
    }

    private fun executeSchedule(
        intentSpec: HydrationAlarmIntentSpec,
        preservedOverdueRequestCode: Int?,
    ): HydrationAlarmScheduleResult = try {
        alarmBackend.scheduleAlarmPreservingOverdue(
            spec = intentSpec,
            preservedOverdueRequestCode = preservedOverdueRequestCode,
        )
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

    private fun finalizeReplacementResult(
        ownerUserId: String,
        plan: HydrationReminderPlanDecision,
        triggerMs: Long,
        triggerKind: HydrationTriggerKind,
        nowEpochMs: Long,
        scheduleResult: HydrationAlarmScheduleResult,
        futurePrimary: TrackedAlarmCandidate?,
        chosenOverdue: TrackedAlarmCandidate?,
        newlyPreservedOverdue: Boolean,
        supersededOverdueEvents: List<HydrationDeliveryEvent>,
    ): HydrationScheduleSyncResult {
        val preservedEvent = if (newlyPreservedOverdue && chosenOverdue != null && nowEpochMs > 0L) {
            listOf(
                HydrationDeliveryEvent(
                    eventEpochMs = nowEpochMs,
                    plannedSlotEpochMs = chosenOverdue.triggerEpochMs,
                    outcome = HydrationDeliveryOutcome.OVERDUE_ALARM_PRESERVED,
                ),
            )
        } else {
            emptyList()
        }

        if (!scheduleResult.scheduled) {
            val errorCategory = HydrationDiagnosticErrorCategory.sanitize(scheduleResult.errorCategory)
                ?: HydrationDiagnosticErrorCategory.ALARM_SCHEDULE_FAILED
            val hasPreservableAlarm = chosenOverdue != null || futurePrimary != null
            if (!hasPreservableAlarm && alarmBackend.hasPendingAlarm(packageName)) {
                alarmBackend.cancelPendingAlarm(packageName)
            }
            val failedEvent = nowEpochMs.takeIf { it > 0L }?.let { ts ->
                HydrationDeliveryEvent(
                    eventEpochMs = ts,
                    plannedSlotEpochMs = triggerMs,
                    outcome = HydrationDeliveryOutcome.NEXT_ALARM_SCHEDULE_FAILED,
                    errorCategory = errorCategory,
                )
            }
            val clearFutureMetadata = futurePrimary == null
            store.updateScheduleRuntimeState(
                ownerUserId = ownerUserId,
                nextPlannedTriggerEpochMs = futurePrimary?.triggerEpochMs,
                lastScheduledRevision = futurePrimary?.revision,
                lastScheduledTriggerKind = futurePrimary?.triggerKind?.id,
                nextPlannedRequestCode = futurePrimary?.requestCode,
                clearNextPlannedTrigger = clearFutureMetadata,
                clearLastScheduledMetadata = clearFutureMetadata,
                lastScheduleOutcome = HydrationDeliveryOutcome.NEXT_ALARM_SCHEDULE_FAILED,
                scheduleErrorCategory = errorCategory,
                lastScheduleUpdatedEpochMs = nowEpochMs.takeIf { it > 0L },
                preservedOverdueTriggerEpochMs = chosenOverdue?.triggerEpochMs,
                preservedOverdueRevision = chosenOverdue?.revision,
                preservedOverdueTriggerKind = chosenOverdue?.triggerKind?.id,
                preservedOverdueRequestCode = chosenOverdue?.requestCode,
                clearPreservedOverdue = chosenOverdue == null,
                additionalScheduleEvents = supersededOverdueEvents + preservedEvent + listOfNotNull(failedEvent),
            )
            return HydrationScheduleSyncResult(
                status = HydrationScheduleSyncStatus.SCHEDULE_FAILED,
                plan = plan,
                message = "Android AlarmManager could not schedule the hydration reminder alarm.",
                errorCategory = errorCategory,
            )
        }

        // Only keep preservedOverdue when the registered slot did not overwrite it.
        val overdueIntact = chosenOverdue != null &&
            (scheduleResult.assignedRequestCode == null ||
                scheduleResult.assignedRequestCode != chosenOverdue.requestCode)
        val effectiveOverdue = chosenOverdue.takeIf { overdueIntact }
        val effectivePreservedEvent = if (effectiveOverdue != null) preservedEvent else emptyList()
        val scheduledEvent = nowEpochMs.takeIf { it > 0L }?.let { ts ->
            HydrationDeliveryEvent(
                eventEpochMs = ts,
                plannedSlotEpochMs = triggerMs,
                outcome = HydrationDeliveryOutcome.ALARM_SCHEDULED,
                errorCategory = null,
            )
        }
        store.updateScheduleRuntimeState(
            ownerUserId = ownerUserId,
            nextPlannedTriggerEpochMs = triggerMs,
            lastScheduledRevision = plan.scheduleRevision,
            lastScheduledTriggerKind = triggerKind.id,
            nextPlannedRequestCode = scheduleResult.assignedRequestCode,
            clearNextPlannedRequestCode = scheduleResult.assignedRequestCode == null,
            lastScheduleOutcome = HydrationDeliveryOutcome.ALARM_SCHEDULED,
            clearScheduleErrorCategory = true,
            lastScheduleUpdatedEpochMs = nowEpochMs.takeIf { it > 0L },
            preservedOverdueTriggerEpochMs = effectiveOverdue?.triggerEpochMs,
            preservedOverdueRevision = effectiveOverdue?.revision,
            preservedOverdueTriggerKind = effectiveOverdue?.triggerKind?.id,
            preservedOverdueRequestCode = effectiveOverdue?.requestCode,
            clearPreservedOverdue = effectiveOverdue == null,
            additionalScheduleEvents = supersededOverdueEvents + effectivePreservedEvent + listOfNotNull(scheduledEvent),
        )
        return HydrationScheduleSyncResult(
            status = HydrationScheduleSyncStatus.SCHEDULED,
            plan = plan,
        )
    }

    fun cancelAlarmSlotOnly(requestCode: Int): Boolean = HydrationReminderStore.withExecutionLock {
        alarmBackend.cancelAlarmSlot(packageName, requestCode)
    }

    fun cancelPendingAlarmOnly(): Boolean = HydrationReminderStore.withExecutionLock {
        alarmBackend.cancelPendingAlarm(packageName)
    }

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
