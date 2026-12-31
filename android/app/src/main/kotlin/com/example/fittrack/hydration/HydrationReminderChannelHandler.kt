package com.example.fittrack.hydration

import android.app.Activity
import android.content.Intent
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.TimeZone
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Flutter MethodChannel bridge (`com.example.fittrack/hydration_reminder`) for
 * FitTrack Smart Hydration Reminders.
 *
 * Uses [HydrationReminderStore], [HydrationReminderPlanner],
 * [HydrationReminderScheduler], and [HydrationNotificationManager] as the
 * native source of truth, completely independent of step-tracking channels
 * and foreground services.
 */
class HydrationReminderChannelHandler internal constructor(
    activity: Activity?,
    private val store: HydrationReminderStore,
    private val notificationManager: HydrationNotificationManager,
    private val permissionHelper: HydrationNotificationPermissionHelper,
    private val scheduler: HydrationReminderScheduler,
    private val clockMs: () -> Long = { System.currentTimeMillis() },
    private val timeZoneProvider: () -> TimeZone = { TimeZone.getDefault() },
    private val mainThreadDispatcher: ((Runnable) -> Unit)? = null,
    internalPermissionHost: HydrationPermissionHost? = null,
) : MethodChannel.MethodCallHandler {

    constructor(activity: Activity) : this(
        activity = activity,
        store = HydrationReminderStore(activity.applicationContext),
        notificationManager = HydrationNotificationManager(activity.applicationContext),
        permissionHelper = HydrationNotificationPermissionHelper(activity.applicationContext),
        scheduler = HydrationReminderScheduler(activity.applicationContext),
    )

    private var attachedActivity: Activity? = activity
    private var permissionHostOverride: HydrationPermissionHost? = internalPermissionHost
    private var lazyMainHandler: Handler? = null
    private val destinationLock = Any()
    private val permissionReplyLock = Any()
    private val pendingPermissionReplies = LinkedHashSet<PendingPermissionReply>()
    private var methodChannel: MethodChannel? = null
    private var pendingDestination: String? = null

    @Volatile
    private var isAttached: Boolean = false

    fun attach(messenger: BinaryMessenger) {
        detachInternal(clearActivityReferences = false)
        isAttached = true
        methodChannel = MethodChannel(messenger, METHOD_CHANNEL_NAME).also {
            it.setMethodCallHandler(this)
        }
    }

    fun detach() {
        detachInternal(clearActivityReferences = true)
    }

    internal fun hasRetainedActivityReference(): Boolean =
        attachedActivity != null || permissionHostOverride != null

    internal fun hasPendingPermissionReply(): Boolean = synchronized(permissionReplyLock) {
        pendingPermissionReplies.isNotEmpty()
    }

    private fun detachInternal(clearActivityReferences: Boolean) {
        val repliesToFinish = synchronized(permissionReplyLock) {
            val list = pendingPermissionReplies.toList()
            pendingPermissionReplies.clear()
            list
        }
        // Complete pending MethodChannel permission results synchronously BEFORE marking
        // detached or tearing down the MethodChannel so Flutter futures never hang.
        permissionHelper.cancelPendingRequest()
        if (repliesToFinish.isNotEmpty()) {
            val detachedSnapshot = permissionHelper.checkPermission(activity = null)
            for (reply in repliesToFinish) {
                reply.completeOnce(detachedSnapshot)
            }
        }
        isAttached = false
        methodChannel?.setMethodCallHandler(null)
        methodChannel = null
        mainHandlerOrNull()?.removeCallbacksAndMessages(null)
        if (clearActivityReferences) {
            attachedActivity = null
            permissionHostOverride = null
        }
    }

    /**
     * Records a hydration notification destination on cold start without
     * touching FitTrack's step notification extras or actions.
     */
    fun handleLaunchIntent(intent: Intent?): Boolean {
        val destination = consumeSupportedDestinationFromIntent(intent) ?: return false
        synchronized(destinationLock) {
            pendingDestination = destination
        }
        return true
    }

    /**
     * Handles warm-start hydration notification taps arriving via
     * `MainActivity.onNewIntent`, forwarding immediately when attached and
     * preserving `pendingDestination` until Flutter consumes it.
     */
    fun handleNewIntent(intent: Intent?): Boolean {
        val destination = consumeSupportedDestinationFromIntent(intent) ?: return false
        synchronized(destinationLock) {
            pendingDestination = destination
        }
        val channel = methodChannel
        if (isAttached && channel != null) {
            postToMainThread {
                val activeChannel = methodChannel
                if (!isAttached || activeChannel == null) {
                    return@postToMainThread
                }
                activeChannel.invokeMethod(
                    METHOD_ON_OPEN_DESTINATION,
                    destination,
                    object : MethodChannel.Result {
                        override fun success(result: Any?) {
                            synchronized(destinationLock) {
                                if (pendingDestination == destination) {
                                    pendingDestination = null
                                }
                            }
                        }

                        override fun error(
                            errorCode: String,
                            errorMessage: String?,
                            errorDetails: Any?,
                        ) {
                            // Keep pendingDestination for fallback consumption.
                        }

                        override fun notImplemented() {
                            // Dart listener not registered yet; keep pendingDestination.
                        }
                    },
                )
            }
        }
        return true
    }

    fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ): Boolean {
        val host = permissionHostOverride
        return if (host != null) {
            permissionHelper.onRequestPermissionsResultWithHost(
                host = host,
                requestCode = requestCode,
                permissions = permissions,
                grantResults = grantResults,
            )
        } else {
            permissionHelper.onRequestPermissionsResult(
                activity = attachedActivity,
                requestCode = requestCode,
                permissions = permissions,
                grantResults = grantResults,
            )
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            METHOD_CHECK_PERMISSION -> {
                result.success(currentPermissionSnapshot().toChannelMap())
            }
            METHOD_REQUEST_PERMISSION -> {
                handleRequestPermission(result)
            }
            METHOD_OPEN_NOTIFICATION_SETTINGS -> {
                result.success(permissionHelper.openNotificationSettings(attachedActivity))
            }
            METHOD_SAVE_AND_ACTIVATE_SETTINGS -> {
                handleSaveAndActivateSettings(call, result)
            }
            METHOD_DISABLE_AND_CANCEL -> {
                handleDisableAndCancel(call, result)
            }
            METHOD_SYNC_HYDRATION_SNAPSHOT -> {
                handleSyncHydrationSnapshot(call, result)
            }
            METHOD_CLEAR_ACTIVE_OWNER -> {
                handleClearActiveOwner(result)
            }
            METHOD_ACTIVATE_OWNER -> {
                handleActivateOwner(call, result)
            }
            METHOD_GET_SCHEDULING_STATE -> {
                result.success(buildSchedulingStateMap())
            }
            METHOD_CONSUME_PENDING_DESTINATION -> {
                val consumed = synchronized(destinationLock) {
                    val value = pendingDestination
                    pendingDestination = null
                    value
                }
                result.success(consumed)
            }
            else -> result.notImplemented()
        }
    }

    private fun handleSaveAndActivateSettings(call: MethodCall, result: MethodChannel.Result) {
        val args = call.arguments as? Map<*, *>
        if (args == null) {
            result.error(
                ERROR_INVALID_ARGUMENTS,
                "Expected a map containing hydration reminder settings.",
                null,
            )
            return
        }

        val ownerUserId = HydrationIdentifiers.normalizeOwnerUuid(args[ARG_OWNER_USER_ID] as? String)
        if (ownerUserId == null) {
            result.error(
                ERROR_INVALID_OWNER,
                "ownerUserId must be a valid UUID.",
                null,
            )
            return
        }

        val enabled = args[ARG_ENABLED] as? Boolean
        val startMinute = asInt(args[ARG_START_MINUTE_OF_DAY])
        val endMinute = asInt(args[ARG_END_MINUTE_OF_DAY])
        val intervalMinutes = asInt(args[ARG_INTERVAL_MINUTES])
        val pauseWhenGoalReached = args[ARG_PAUSE_WHEN_DAILY_GOAL_REACHED] as? Boolean

        if (enabled == null || startMinute == null || endMinute == null ||
            intervalMinutes == null || pauseWhenGoalReached == null
        ) {
            result.error(
                ERROR_INVALID_ARGUMENTS,
                "Missing or malformed reminder settings fields.",
                null,
            )
            return
        }

        val validation = HydrationReminderSettings.validate(
            enabled = enabled,
            startMinuteOfDay = startMinute,
            endMinuteOfDay = endMinute,
            intervalMinutes = intervalMinutes,
            pauseWhenDailyGoalReached = pauseWhenGoalReached,
        )
        if (validation is HydrationSettingsValidationResult.Invalid) {
            result.error(
                ERROR_INVALID_SETTINGS,
                validation.message,
                mapOf("validationError" to validation.error.id),
            )
            return
        }

        val hasSnapshotArgs = args.containsKey(ARG_DATE_KEY) ||
            args.containsKey(ARG_CONSUMED_ML) ||
            args.containsKey(ARG_TARGET_ML)
        var parsedDateKey: String? = null
        var parsedConsumedMl: Int? = null
        var parsedTargetMl: Int? = null

        if (hasSnapshotArgs) {
            val rawDateObj = args[ARG_DATE_KEY]
            val rawDate = rawDateObj as? String
            if (rawDateObj != null && rawDate == null) {
                result.error(ERROR_INVALID_ARGUMENTS, "dateKey must be a String or null.", null)
                return
            }
            if (rawDate != null) {
                parsedDateKey = HydrationIdentifiers.normalizeIsoDate(rawDate)
                if (parsedDateKey == null) {
                    result.error(ERROR_INVALID_ARGUMENTS, "dateKey must be a valid yyyy-MM-dd date.", null)
                    return
                }
            }
            val rawConsumedObj = args[ARG_CONSUMED_ML]
            if (rawConsumedObj != null) {
                val consumedValue = asInt(rawConsumedObj) ?: run {
                    result.error(ERROR_INVALID_ARGUMENTS, "consumedMl must be an Int.", null)
                    return
                }
                if (consumedValue < 0 || consumedValue > HydrationDailySnapshot.MAX_CONSUMED_ML) {
                    result.error(ERROR_INVALID_ARGUMENTS, "consumedMl is out of valid bounds.", null)
                    return
                }
                parsedConsumedMl = consumedValue
            }
            val rawTargetObj = args[ARG_TARGET_ML]
            if (rawTargetObj != null) {
                val targetValue = asInt(rawTargetObj) ?: run {
                    result.error(ERROR_INVALID_ARGUMENTS, "targetMl must be an Int.", null)
                    return
                }
                if (targetValue !in HydrationDailySnapshot.MIN_GOAL_ML..HydrationDailySnapshot.MAX_GOAL_ML) {
                    result.error(ERROR_INVALID_ARGUMENTS, "targetMl is out of valid bounds.", null)
                    return
                }
                parsedTargetMl = targetValue
            }
            if (parsedConsumedMl != null && parsedDateKey == null) {
                result.error(
                    ERROR_INVALID_ARGUMENTS,
                    "dateKey is required when consumedMl is provided.",
                    null,
                )
                return
            }
        }

        HydrationReminderStore.withExecutionLock {
            val previousState = store.readActiveState()
            if (!previousState.isSchemaSupported) {
                result.error(
                    ERROR_STORAGE_ERROR,
                    "Unsupported hydration reminder store schema.",
                    null,
                )
                return@withExecutionLock
            }

            if (previousState.activeOwnerUserId != ownerUserId) {
                scheduler.cancelPendingAlarmOnly()
                notificationManager.cancel()
                synchronized(destinationLock) {
                    pendingDestination = null
                }
            }

            val saveResult = store.saveOwnerSettingsAndSnapshot(
                ownerUserId = ownerUserId,
                enabled = enabled,
                startMinuteOfDay = startMinute,
                endMinuteOfDay = endMinute,
                intervalMinutes = intervalMinutes,
                pauseWhenDailyGoalReached = pauseWhenGoalReached,
                updateSnapshot = hasSnapshotArgs,
                dateKey = parsedDateKey,
                consumedMl = parsedConsumedMl,
                targetMl = parsedTargetMl,
                capturedAtEpochMs = clockMs(),
            )
            if (!saveResult.succeeded) {
                val errorCode = if (saveResult.status == HydrationStoreStatus.INVALID_SNAPSHOT) {
                    ERROR_INVALID_ARGUMENTS
                } else {
                    ERROR_STORAGE_ERROR
                }
                result.error(
                    errorCode,
                    "Unable to persist hydration reminder settings (${saveResult.status.id}).",
                    mapOf("storeStatus" to saveResult.status.id),
                )
                return@withExecutionLock
            }

            if (!enabled) {
                scheduler.cancelPendingAlarmOnly()
                notificationManager.cancel()
                result.success(buildSchedulingStateMap(scheduleStatusOverride = HydrationScheduleSyncStatus.CANCELLED.id))
                return@withExecutionLock
            }

            notificationManager.ensureChannel()

            val syncResult = scheduler.syncSchedule(
                nowEpochMs = clockMs(),
                timeZone = timeZoneProvider(),
                forceReschedule = true,
            )
            if (syncResult.plan?.isDailyGoalPaused == true) {
                notificationManager.cancel()
            }
            if (syncResult.status == HydrationScheduleSyncStatus.SCHEDULE_FAILED) {
                result.error(
                    ERROR_SCHEDULING_FAILED,
                    syncResult.message ?: "Unable to schedule hydration reminder alarm.",
                    buildSchedulingStateMap(scheduleStatusOverride = syncResult.status.id),
                )
                return@withExecutionLock
            }

            result.success(buildSchedulingStateMap(scheduleStatusOverride = syncResult.status.id))
        }
    }

    private fun handleDisableAndCancel(call: MethodCall, result: MethodChannel.Result) {
        val args = call.arguments as? Map<*, *>
        val requestedOwner = HydrationIdentifiers.normalizeOwnerUuid(args?.get(ARG_OWNER_USER_ID) as? String)
        if (args?.containsKey(ARG_OWNER_USER_ID) == true &&
            args[ARG_OWNER_USER_ID] != null &&
            requestedOwner == null
        ) {
            result.error(
                ERROR_INVALID_OWNER,
                "ownerUserId must be a valid UUID.",
                null,
            )
            return
        }

        HydrationReminderStore.withExecutionLock {
            val activeState = store.readActiveState()
            val targetOwner = requestedOwner ?: activeState.activeOwnerUserId

            if (targetOwner != null &&
                activeState.activeOwnerUserId != null &&
                targetOwner != activeState.activeOwnerUserId
            ) {
                result.error(
                    ERROR_OWNER_MISMATCH,
                    "Cannot disable reminders for an inactive owner.",
                    null,
                )
                return@withExecutionLock
            }

            var persistFailureStatus: HydrationStoreStatus? = null
            if (targetOwner != null && activeState.isSchemaSupported) {
                val existingResult = store.readOwnerSettings(targetOwner)
                val existing = existingResult.value ?: HydrationReminderSettings.defaults()
                val saveResult = store.saveOwnerSettings(
                    ownerUserId = targetOwner,
                    enabled = false,
                    startMinuteOfDay = existing.startMinuteOfDay,
                    endMinuteOfDay = existing.endMinuteOfDay,
                    intervalMinutes = existing.intervalMinutes,
                    pauseWhenDailyGoalReached = existing.pauseWhenDailyGoalReached,
                )
                if (!saveResult.succeeded) {
                    persistFailureStatus = saveResult.status
                }
            }

            scheduler.cancelPendingAlarmOnly()
            notificationManager.cancel()
            if (persistFailureStatus != null) {
                result.error(
                    ERROR_STORAGE_ERROR,
                    "Unable to persist disabled hydration reminder settings (${persistFailureStatus.id}).",
                    mapOf("storeStatus" to persistFailureStatus.id),
                )
                return@withExecutionLock
            }
            result.success(buildSchedulingStateMap(scheduleStatusOverride = HydrationScheduleSyncStatus.CANCELLED.id))
        }
    }

    private fun handleSyncHydrationSnapshot(call: MethodCall, result: MethodChannel.Result) {
        val args = call.arguments as? Map<*, *>
        if (args == null) {
            result.error(
                ERROR_INVALID_ARGUMENTS,
                "Expected a map containing 'ownerUserId' and hydration snapshot values.",
                null,
            )
            return
        }

        val ownerUserId = HydrationIdentifiers.normalizeOwnerUuid(args[ARG_OWNER_USER_ID] as? String)
        if (ownerUserId == null) {
            result.error(
                ERROR_INVALID_OWNER,
                "ownerUserId must be a valid UUID.",
                null,
            )
            return
        }

        val dateKey = args[ARG_DATE_KEY] as? String
        if (args[ARG_DATE_KEY] != null && dateKey == null) {
            result.error(ERROR_INVALID_ARGUMENTS, "dateKey must be a String or null.", null)
            return
        }
        val consumedMl = if (args[ARG_CONSUMED_ML] != null) {
            asInt(args[ARG_CONSUMED_ML]) ?: run {
                result.error(ERROR_INVALID_ARGUMENTS, "consumedMl must be an Int.", null)
                return
            }
        } else {
            null
        }
        val targetMl = if (args[ARG_TARGET_ML] != null) {
            asInt(args[ARG_TARGET_ML]) ?: run {
                result.error(ERROR_INVALID_ARGUMENTS, "targetMl must be an Int.", null)
                return
            }
        } else {
            null
        }

        HydrationReminderStore.withExecutionLock {
            val activeState = store.readActiveState()
            if (!activeState.isSchemaSupported) {
                result.error(
                    ERROR_STORAGE_ERROR,
                    "Unsupported hydration reminder store schema.",
                    null,
                )
                return@withExecutionLock
            }
            if (activeState.activeOwnerUserId == null) {
                val activate = store.activateOwner(ownerUserId)
                if (!activate.succeeded) {
                    result.error(
                        ERROR_STORAGE_ERROR,
                        "Unable to activate owner hydration snapshot.",
                        null,
                    )
                    return@withExecutionLock
                }
            } else if (activeState.activeOwnerUserId != ownerUserId) {
                result.error(
                    ERROR_OWNER_MISMATCH,
                    "Hydration snapshot owner does not match the active user.",
                    null,
                )
                return@withExecutionLock
            }

            val snapshotResult = store.updateHydrationSnapshot(
                ownerUserId = ownerUserId,
                dateKey = dateKey,
                consumedMl = consumedMl,
                targetMl = targetMl,
                capturedAtEpochMs = clockMs(),
            )
            if (!snapshotResult.succeeded) {
                result.error(
                    if (snapshotResult.status == HydrationStoreStatus.OWNER_MISMATCH) {
                        ERROR_OWNER_MISMATCH
                    } else {
                        ERROR_INVALID_ARGUMENTS
                    },
                    "Unable to sync hydration snapshot (${snapshotResult.status.id}).",
                    mapOf("storeStatus" to snapshotResult.status.id),
                )
                return@withExecutionLock
            }

            val syncResult = scheduler.syncSchedule(
                nowEpochMs = clockMs(),
                timeZone = timeZoneProvider(),
            )
            if (syncResult.plan?.isDailyGoalPaused == true) {
                notificationManager.cancel()
            }
            if (syncResult.status == HydrationScheduleSyncStatus.SCHEDULE_FAILED) {
                result.error(
                    ERROR_SCHEDULING_FAILED,
                    syncResult.message ?: "Unable to reschedule hydration reminder after snapshot update.",
                    buildSchedulingStateMap(scheduleStatusOverride = syncResult.status.id),
                )
                return@withExecutionLock
            }

            result.success(buildSchedulingStateMap(scheduleStatusOverride = syncResult.status.id))
        }
    }

    private fun handleActivateOwner(call: MethodCall, result: MethodChannel.Result) {
        val args = call.arguments as? Map<*, *>
        val ownerUserId = HydrationIdentifiers.normalizeOwnerUuid(args?.get(ARG_OWNER_USER_ID) as? String)
        if (ownerUserId == null) {
            result.error(
                ERROR_INVALID_OWNER,
                "ownerUserId must be a valid UUID.",
                null,
            )
            return
        }

        HydrationReminderStore.withExecutionLock {
            val previousState = store.readActiveState()
            if (!previousState.isSchemaSupported) {
                result.error(
                    ERROR_STORAGE_ERROR,
                    "Unsupported hydration reminder store schema.",
                    null,
                )
                return@withExecutionLock
            }

            if (previousState.activeOwnerUserId != ownerUserId) {
                scheduler.cancelPendingAlarmOnly()
                notificationManager.cancel()
                synchronized(destinationLock) {
                    pendingDestination = null
                }
            }

            val activateResult = store.activateOwner(ownerUserId)
            if (!activateResult.succeeded) {
                result.error(
                    ERROR_STORAGE_ERROR,
                    "Unable to activate hydration reminder owner (${activateResult.status.id}).",
                    mapOf("storeStatus" to activateResult.status.id),
                )
                return@withExecutionLock
            }

            val activeState = activateResult.value
            val enabled = activeState.settings?.enabled == true
            if (!enabled) {
                scheduler.cancelPendingAlarmOnly()
                notificationManager.cancel()
                result.success(
                    buildSchedulingStateMap(scheduleStatusOverride = HydrationScheduleSyncStatus.CANCELLED.id),
                )
                return@withExecutionLock
            }

            notificationManager.ensureChannel()

            val syncResult = scheduler.syncSchedule(
                nowEpochMs = clockMs(),
                timeZone = timeZoneProvider(),
                forceReschedule = previousState.activeOwnerUserId != ownerUserId,
            )
            if (syncResult.status == HydrationScheduleSyncStatus.SCHEDULE_FAILED) {
                result.error(
                    ERROR_SCHEDULING_FAILED,
                    syncResult.message ?: "Unable to schedule hydration reminder alarm.",
                    buildSchedulingStateMap(scheduleStatusOverride = syncResult.status.id),
                )
                return@withExecutionLock
            }

            result.success(buildSchedulingStateMap(scheduleStatusOverride = syncResult.status.id))
        }
    }

    private fun handleClearActiveOwner(result: MethodChannel.Result) {
        HydrationReminderStore.withExecutionLock {
            scheduler.cancelPendingAlarmOnly()
            notificationManager.cancel()
            synchronized(destinationLock) {
                pendingDestination = null
            }
            val signOutResult = store.signOut()
            if (!signOutResult.succeeded) {
                result.error(
                    ERROR_STORAGE_ERROR,
                    "Unable to clear active hydration reminder owner (${signOutResult.status.id}).",
                    mapOf("storeStatus" to signOutResult.status.id),
                )
                return@withExecutionLock
            }
            result.success(buildSchedulingStateMap(scheduleStatusOverride = HydrationScheduleSyncStatus.CANCELLED.id))
        }
    }

    private fun buildSchedulingStateMap(
        scheduleStatusOverride: String? = null,
    ): Map<String, Any?> {
        val permission = currentPermissionSnapshot().toChannelMap()
        val (activeState, hasPendingAlarm) = HydrationReminderStore.withExecutionLock {
            val state = store.readActiveState()
            val pending = state.hasActiveOwner && scheduler.hasPendingAlarm()
            state to pending
        }
        val settings = activeState.settings
        val ownerId = activeState.activeOwnerUserId
        val plan = when {
            !activeState.isSchemaSupported -> null
            activeState.hasActiveOwner && ownerId != null && settings != null ->
                HydrationReminderPlanner.plan(
                    HydrationReminderPlanInput(
                        activeOwnerUserId = ownerId,
                        settings = settings,
                        nowEpochMs = clockMs(),
                        timeZone = timeZoneProvider(),
                        hydrationSnapshot = activeState.hydrationSnapshot,
                        snoozeUntilEpochMs = activeState.snoozeUntilEpochMs,
                    ),
                )
            else ->
                HydrationReminderPlanner.plan(
                    HydrationReminderPlanInput(
                        activeOwnerUserId = null,
                        settings = settings ?: HydrationReminderSettings.defaults(enabled = false),
                        nowEpochMs = clockMs(),
                        timeZone = timeZoneProvider(),
                    ),
                )
        }

        val settingsMap = settings?.let {
            mapOf(
                "enabled" to it.enabled,
                "startMinuteOfDay" to it.startMinuteOfDay,
                "endMinuteOfDay" to it.endMinuteOfDay,
                "intervalMinutes" to it.intervalMinutes,
                "pauseWhenDailyGoalReached" to it.pauseWhenDailyGoalReached,
                "scheduleRevision" to it.scheduleRevision,
            )
        }
        val snapshotMap = activeState.hydrationSnapshot?.let {
            mapOf(
                "dateKey" to it.dateKey,
                "consumedMl" to it.consumedMl,
                "targetMl" to it.targetMl,
                "capturedAtEpochMs" to it.capturedAtEpochMs,
            )
        }

        val shouldScheduleAlarm = plan?.shouldScheduleAlarm == true
        val resolvedScheduleStatus = scheduleStatusOverride ?: when {
            !shouldScheduleAlarm -> HydrationScheduleSyncStatus.CANCELLED.id
            hasPendingAlarm && activeState.nextPlannedTriggerEpochMs != null ->
                HydrationScheduleSyncStatus.SCHEDULED.id
            else -> HydrationScheduleSyncStatus.SCHEDULE_FAILED.id
        }
        val resolvedErrorCategory = activeState.lastErrorCategory
        val lastScheduleOutcome = HydrationDeliveryOutcome.fromId(activeState.lastScheduleOutcome)
            ?.takeIf { it.isSchedulingOutcome }
            ?.id
        val lastScheduleErrorCategory = HydrationDiagnosticErrorCategory.sanitize(
            activeState.lastScheduleErrorCategory,
        )
        val deliveryEventHistory: List<Map<String, Any?>> = activeState.deliveryEventHistory
            .mapNotNull { it.sanitized() }
            .sortedBy { it.eventEpochMs }
            .takeLast(HydrationReminderStore.MAX_DELIVERY_EVENT_HISTORY)
            .map { event ->
                mapOf(
                    "eventEpochMs" to event.eventEpochMs,
                    "plannedSlotEpochMs" to event.plannedSlotEpochMs,
                    "outcome" to event.outcome.id,
                    "errorCategory" to HydrationDiagnosticErrorCategory.sanitize(event.errorCategory),
                )
            }

        return mapOf(
            "isSchemaSupported" to activeState.isSchemaSupported,
            "hasActiveOwner" to activeState.hasActiveOwner,
            "activeOwnerUserId" to ownerId,
            "settings" to settingsMap,
            "hydrationSnapshot" to snapshotMap,
            "snoozeUntilEpochMs" to activeState.snoozeUntilEpochMs,
            "lastFiredSlotEpochMs" to activeState.lastFiredSlotEpochMs,
            "lastAttemptedSlotEpochMs" to activeState.lastAttemptedSlotEpochMs,
            "lastDeliveryAttemptEpochMs" to activeState.lastDeliveryAttemptEpochMs?.takeIf { it > 0L },
            "nextPlannedTriggerEpochMs" to activeState.nextPlannedTriggerEpochMs,
            "hasPendingAlarm" to hasPendingAlarm,
            "lastDeliveryOutcome" to activeState.lastDeliveryOutcome,
            "lastAlarmReceivedEpochMs" to activeState.lastAlarmReceivedEpochMs,
            "lastAlarmPlannedEpochMs" to activeState.lastAlarmPlannedEpochMs,
            "lastNotificationPostedEpochMs" to activeState.lastNotificationPostedEpochMs,
            "lastErrorCategory" to resolvedErrorCategory,
            "lastScheduleOutcome" to lastScheduleOutcome,
            "lastScheduleErrorCategory" to lastScheduleErrorCategory,
            "lastScheduleUpdatedEpochMs" to activeState.lastScheduleUpdatedEpochMs?.takeIf { it > 0L },
            "deliveryEventHistory" to deliveryEventHistory,
            "permission" to permission,
            "scheduleStatus" to resolvedScheduleStatus,
            "planStatus" to plan?.status?.id,
            "planReason" to plan?.reason?.id,
            "shouldScheduleAlarm" to shouldScheduleAlarm,
            "nextTriggerEpochMs" to plan?.nextTriggerEpochMs,
            "nextTriggerKind" to plan?.nextTriggerKind?.id,
            "isInsideActiveWindow" to (plan?.isInsideActiveWindow == true),
            "isDailyGoalPaused" to (plan?.isDailyGoalPaused == true),
        )
    }

    private fun consumeSupportedDestinationFromIntent(intent: Intent?): String? {
        if (intent == null) {
            return null
        }
        val matchesAction = intent.action == HydrationNotificationManager.ACTION_OPEN_HYDRATION
        val rawDestination = intent.getStringExtra(
            HydrationNotificationManager.EXTRA_HYDRATION_DESTINATION,
        )?.trim()
        if (!matchesAction && rawDestination == null) {
            return null
        }
        intent.removeExtra(HydrationNotificationManager.EXTRA_HYDRATION_DESTINATION)
        if (matchesAction) {
            intent.action = null
        }
        return rawDestination?.takeIf {
            it == HydrationNotificationManager.DESTINATION_HYDRATION
        }
    }

    private fun currentPermissionSnapshot(): HydrationNotificationPermissionSnapshot {
        val host = permissionHostOverride
        return if (host != null) {
            permissionHelper.checkPermissionWithHost(host)
        } else {
            permissionHelper.checkPermission(attachedActivity)
        }
    }

    private fun handleRequestPermission(result: MethodChannel.Result) {
        val reply = PendingPermissionReply(result)
        if (!isAttached) {
            reply.completeOnce(permissionHelper.checkPermission(activity = null))
            return
        }
        synchronized(permissionReplyLock) {
            pendingPermissionReplies.add(reply)
        }

        val onPermissionSnapshot: (HydrationNotificationPermissionSnapshot) -> Unit = { snapshot ->
            postToMainThread {
                val stillTracked = synchronized(permissionReplyLock) {
                    pendingPermissionReplies.remove(reply)
                }
                if (stillTracked) {
                    val effectiveSnapshot = if (isAttached) {
                        snapshot
                    } else {
                        permissionHelper.checkPermission(activity = null)
                    }
                    reply.completeOnce(effectiveSnapshot)
                }
            }
        }

        val host = permissionHostOverride
        if (host != null) {
            permissionHelper.requestPermissionWithHost(host, onPermissionSnapshot)
        } else {
            permissionHelper.requestPermission(attachedActivity, onPermissionSnapshot)
        }
    }

    private fun mainHandlerOrNull(): Handler? {
        if (mainThreadDispatcher != null) {
            return null
        }
        val existing = lazyMainHandler
        if (existing != null) {
            return existing
        }
        return try {
            Handler(Looper.getMainLooper()).also { lazyMainHandler = it }
        } catch (_: RuntimeException) {
            null
        }
    }

    private fun postToMainThread(action: () -> Unit) {
        val customDispatcher = mainThreadDispatcher
        if (customDispatcher != null) {
            customDispatcher.invoke(Runnable { action() })
            return
        }
        try {
            if (Looper.myLooper() == Looper.getMainLooper()) {
                action()
                return
            }
            val handler = mainHandlerOrNull()
            if (handler != null) {
                handler.post { action() }
                return
            }
        } catch (_: RuntimeException) {
            // Fallback when Android Looper/Handler is unavailable (e.g., JVM unit tests).
        }
        action()
    }

    private class PendingPermissionReply(
        private val result: MethodChannel.Result,
    ) {
        private val completed = AtomicBoolean(false)

        fun completeOnce(snapshot: HydrationNotificationPermissionSnapshot): Boolean {
            if (!completed.compareAndSet(false, true)) {
                return false
            }
            try {
                result.success(snapshot.toChannelMap())
            } catch (_: RuntimeException) {
                // Ignore if BinaryMessenger has already disconnected during teardown.
            }
            return true
        }
    }

    private fun asInt(raw: Any?): Int? = when (raw) {
        is Int -> raw
        is Long -> raw.toInt().takeIf { it.toLong() == raw }
        else -> null
    }

    companion object {
        const val METHOD_CHANNEL_NAME = "com.example.fittrack/hydration_reminder"

        const val METHOD_CHECK_PERMISSION = "checkPermission"
        const val METHOD_REQUEST_PERMISSION = "requestPermission"
        const val METHOD_OPEN_NOTIFICATION_SETTINGS = "openNotificationSettings"
        const val METHOD_SAVE_AND_ACTIVATE_SETTINGS = "saveAndActivateSettings"
        const val METHOD_DISABLE_AND_CANCEL = "disableAndCancel"
        const val METHOD_SYNC_HYDRATION_SNAPSHOT = "syncHydrationSnapshot"
        const val METHOD_CLEAR_ACTIVE_OWNER = "clearActiveOwner"
        const val METHOD_ACTIVATE_OWNER = "activateOwner"
        const val METHOD_GET_SCHEDULING_STATE = "getSchedulingState"
        const val METHOD_CONSUME_PENDING_DESTINATION = "consumePendingDestination"
        const val METHOD_ON_OPEN_DESTINATION = "onOpenDestination"

        const val ARG_OWNER_USER_ID = "ownerUserId"
        const val ARG_ENABLED = "enabled"
        const val ARG_START_MINUTE_OF_DAY = "startMinuteOfDay"
        const val ARG_END_MINUTE_OF_DAY = "endMinuteOfDay"
        const val ARG_INTERVAL_MINUTES = "intervalMinutes"
        const val ARG_PAUSE_WHEN_DAILY_GOAL_REACHED = "pauseWhenDailyGoalReached"
        const val ARG_DATE_KEY = "dateKey"
        const val ARG_CONSUMED_ML = "consumedMl"
        const val ARG_TARGET_ML = "targetMl"

        const val ERROR_INVALID_ARGUMENTS = "invalid_arguments"
        const val ERROR_INVALID_OWNER = "invalid_owner"
        const val ERROR_OWNER_MISMATCH = "owner_mismatch"
        const val ERROR_INVALID_SETTINGS = "invalid_settings"
        const val ERROR_SCHEDULING_FAILED = "scheduling_failed"
        const val ERROR_STORAGE_ERROR = "storage_error"
    }
}
