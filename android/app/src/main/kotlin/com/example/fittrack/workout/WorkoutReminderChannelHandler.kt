package com.example.fittrack.workout

import android.app.Activity
import android.content.Intent
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.TimeZone
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.random.Random

/**
 * Flutter MethodChannel bridge (`com.example.fittrack/workout_reminder`) for
 * FitTrack Gym and Cardio Reminders.
 *
 * Connects Flutter (Prompt 4) to [WorkoutReminderStore], [WorkoutReminderPlanner],
 * [WorkoutReminderScheduler], [WorkoutNotificationManager], and
 * [WorkoutNotificationPermissionHelper] without touching Steps, Hydration, or
 * Nutrition channels, alarms, or foreground services.
 */
class WorkoutReminderChannelHandler internal constructor(
    activity: Activity?,
    private val store: WorkoutReminderStore,
    private val notificationManager: WorkoutNotificationManager,
    private val permissionHelper: WorkoutNotificationPermissionHelper,
    private val scheduler: WorkoutReminderScheduler,
    private val clockMs: () -> Long = { System.currentTimeMillis() },
    private val timeZoneProvider: () -> TimeZone = { TimeZone.getDefault() },
    private val randomProvider: () -> Random = { Random.Default },
    private val mainThreadDispatcher: ((Runnable) -> Unit)? = null,
    internalPermissionHost: WorkoutPermissionHost? = null,
) : MethodChannel.MethodCallHandler {

    constructor(activity: Activity) : this(
        activity = activity,
        store = WorkoutReminderStore(SharedPreferencesWorkoutStorage(activity.applicationContext)),
        notificationManager = WorkoutNotificationManager(activity.applicationContext),
        permissionHelper = WorkoutNotificationPermissionHelper(activity.applicationContext),
        scheduler = WorkoutReminderScheduler(activity.applicationContext),
    )

    private data class PendingNavigationTarget(
        val destination: String,
    ) {
        fun toChannelMap(): Map<String, Any?> = mapOf(
            "destination" to destination,
        )
    }

    private var attachedActivity: Activity? = activity
    private var permissionHostOverride: WorkoutPermissionHost? = internalPermissionHost
    private var lazyMainHandler: Handler? = null
    private val destinationLock = Any()
    private val permissionReplyLock = Any()
    private val pendingPermissionReplies = LinkedHashSet<PendingPermissionReply>()
    private var methodChannel: MethodChannel? = null
    private var pendingDestination: PendingNavigationTarget? = null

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

    private fun detachInternal(clearActivityReferences: Boolean) {
        val repliesToFinish = synchronized(permissionReplyLock) {
            val list = pendingPermissionReplies.toList()
            pendingPermissionReplies.clear()
            list
        }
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
     * Records a workout notification destination on cold start and strips the
     * consumed extras/action from [intent] to avoid duplicate delivery.
     */
    fun handleLaunchIntent(intent: Intent?): Boolean {
        val target = consumeSupportedDestinationFromIntent(intent) ?: return false
        synchronized(destinationLock) {
            pendingDestination = target
        }
        return true
    }

    /**
     * Handles warm-start workout notification taps arriving via
     * `MainActivity.onNewIntent`, forwarding immediately when attached and
     * retaining [pendingDestination] until Flutter acknowledges or consumes it.
     */
    fun handleNewIntent(intent: Intent?): Boolean {
        val target = consumeSupportedDestinationFromIntent(intent) ?: return false
        return dispatchNewDestination(target.destination)
    }

    internal fun dispatchNewDestination(destination: String): Boolean {
        val target = PendingNavigationTarget(destination = destination)
        synchronized(destinationLock) {
            pendingDestination = target
        }
        val channel = methodChannel
        if (isAttached && channel != null) {
            postToMainThread {
                val activeChannel = methodChannel
                if (!isAttached || activeChannel == null) {
                    return@postToMainThread
                }
                val stillPending = synchronized(destinationLock) {
                    pendingDestination == target
                }
                if (!stillPending) {
                    return@postToMainThread
                }
                activeChannel.invokeMethod(
                    METHOD_ON_OPEN_DESTINATION,
                    target.toChannelMap(),
                    object : MethodChannel.Result {
                        override fun success(result: Any?) {
                            synchronized(destinationLock) {
                                if (pendingDestination == target) {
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
                            // Keep pendingDestination until Dart listener attaches.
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
            METHOD_ACTIVATE_OWNER -> handleActivateOwner(call, result)
            METHOD_SIGN_OUT -> handleSignOut(result)
            METHOD_GET_SETTINGS -> handleGetSettings(call, result)
            METHOD_SAVE_SETTINGS -> handleSaveSettings(call, result)
            METHOD_SET_MASTER_ENABLED -> handleSetMasterEnabled(call, result)
            METHOD_SYNC_WEEKDAY_SCHEDULE -> handleSyncWeekdaySchedule(call, result)
            METHOD_SYNC_COMPLETION_SNAPSHOT -> handleSyncCompletionSnapshot(call, result)
            METHOD_CANCEL_PENDING_REMINDERS -> handleCancelPendingReminders(result)
            METHOD_GET_NOTIFICATION_PERMISSION_STATUS -> {
                result.success(currentPermissionSnapshot().toChannelMap())
            }
            METHOD_REQUEST_NOTIFICATION_PERMISSION -> handleRequestPermission(result)
            METHOD_OPEN_NOTIFICATION_SETTINGS -> {
                result.success(permissionHelper.openNotificationSettings(attachedActivity))
            }
            METHOD_CONSUME_PENDING_DESTINATION -> {
                val consumed = synchronized(destinationLock) {
                    val value = pendingDestination
                    pendingDestination = null
                    value
                }
                result.success(consumed?.toChannelMap())
            }
            else -> result.notImplemented()
        }
    }

    private fun handleActivateOwner(call: MethodCall, result: MethodChannel.Result) {
        val args = call.arguments as? Map<*, *>
        val ownerUserId = WorkoutIdentifiers.normalizeOwnerUuid(args?.get(ARG_OWNER_USER_ID) as? String)
        if (ownerUserId == null) {
            replyError(result, ERROR_INVALID_OWNER, "ownerUserId must be a valid UUID.")
            return
        }

        WorkoutReminderStore.withExecutionLock {
            val previousState = store.readActiveState()
            if (!previousState.isSchemaSupported) {
                replyError(result, ERROR_STORAGE_ERROR, "Unsupported workout reminder store schema.")
                return@withExecutionLock
            }

            val ownerChanged = previousState.activeOwnerUserId != ownerUserId
            if (ownerChanged) {
                scheduler.cancelPendingAlarm()
                notificationManager.cancel()
                synchronized(destinationLock) {
                    pendingDestination = null
                }
            }

            val activateResult = store.activateOwner(ownerUserId)
            if (!activateResult.succeeded) {
                replyError(
                    result = result,
                    code = mapStoreErrorCode(activateResult.status),
                    message = "Unable to activate workout reminder owner (${activateResult.status.id}).",
                    details = mapOf("storeStatus" to activateResult.status.id),
                )
                return@withExecutionLock
            }

            val settings = activateResult.value.settings
            if (settings == null || !settings.masterEnabled) {
                scheduler.cancelPendingAlarm()
                notificationManager.cancel()
                result.success(buildStateMap(scheduleStatusOverride = WorkoutScheduleSyncStatus.CANCELLED.id))
                return@withExecutionLock
            }

            notificationManager.ensureChannel()
            val syncResult = scheduler.syncSchedule(
                nowEpochMs = clockMs(),
                timeZone = timeZoneProvider(),
                forceReschedule = ownerChanged,
                random = randomProvider(),
            )
            if (syncResult.status == WorkoutScheduleSyncStatus.SCHEDULE_FAILED) {
                replyError(
                    result = result,
                    code = ERROR_SCHEDULING_FAILED,
                    message = "Unable to schedule workout reminder alarm.",
                    details = buildStateMap(syncResult = syncResult),
                )
                return@withExecutionLock
            }
            result.success(buildStateMap(syncResult = syncResult))
        }
    }

    private fun handleSignOut(result: MethodChannel.Result) {
        WorkoutReminderStore.withExecutionLock {
            scheduler.cancelPendingAlarm()
            notificationManager.cancel()
            synchronized(destinationLock) {
                pendingDestination = null
            }
            val signOutResult = store.signOut()
            if (!signOutResult.succeeded) {
                replyError(
                    result = result,
                    code = mapStoreErrorCode(signOutResult.status),
                    message = "Unable to clear active workout reminder owner (${signOutResult.status.id}).",
                    details = mapOf("storeStatus" to signOutResult.status.id),
                )
                return@withExecutionLock
            }
            result.success(buildStateMap(scheduleStatusOverride = WorkoutScheduleSyncStatus.CANCELLED.id))
        }
    }

    private fun handleGetSettings(call: MethodCall, result: MethodChannel.Result) {
        val args = call.arguments
        var requestedOwner: String? = null
        if (args != null) {
            val map = args as? Map<*, *>
            if (map == null) {
                replyError(result, ERROR_INVALID_ARGUMENTS, "Expected a map or null arguments.")
                return
            }
            if (map.containsKey(ARG_OWNER_USER_ID) && map[ARG_OWNER_USER_ID] != null) {
                requestedOwner = WorkoutIdentifiers.normalizeOwnerUuid(map[ARG_OWNER_USER_ID] as? String)
                if (requestedOwner == null) {
                    replyError(result, ERROR_INVALID_OWNER, "ownerUserId must be a valid UUID.")
                    return
                }
            }
        }

        WorkoutReminderStore.withExecutionLock {
            val activeState = store.readActiveState()
            if (!activeState.isSchemaSupported) {
                replyError(result, ERROR_STORAGE_ERROR, "Unsupported workout reminder store schema.")
                return@withExecutionLock
            }
            if (requestedOwner != null && activeState.activeOwnerUserId != requestedOwner) {
                replyError(
                    result = result,
                    code = ERROR_OWNER_MISMATCH,
                    message = "Requested owner does not match the active user.",
                )
                return@withExecutionLock
            }
            result.success(buildStateMap())
        }
    }

    private fun handleSaveSettings(call: MethodCall, result: MethodChannel.Result) {
        val args = call.arguments as? Map<*, *>
        if (args == null) {
            replyError(result, ERROR_INVALID_ARGUMENTS, "Expected a map containing workout reminder settings.")
            return
        }

        val ownerUserId = WorkoutIdentifiers.normalizeOwnerUuid(args[ARG_OWNER_USER_ID] as? String)
        if (ownerUserId == null) {
            replyError(result, ERROR_INVALID_OWNER, "ownerUserId must be a valid UUID.")
            return
        }

        val masterEnabled = args[ARG_MASTER_ENABLED] as? Boolean
        val startMinute = asInt(args[ARG_START_MINUTE_OF_DAY])
        val endMinute = asInt(args[ARG_END_MINUTE_OF_DAY])
        val remindersPerDay = asInt(args[ARG_REMINDERS_PER_DAY])
        val minSpacing = asInt(args[ARG_MIN_SPACING_MINUTES])
            ?: WorkoutReminderSettings.DEFAULT_MIN_SPACING_MINUTES
        val weekdays = parseWeekdays(args[ARG_WEEKDAYS])
        val scheduleHistory = if (args.containsKey(ARG_SCHEDULE_HISTORY) && args[ARG_SCHEDULE_HISTORY] != null) {
            parseScheduleHistory(args[ARG_SCHEDULE_HISTORY])
        } else {
            null
        }

        if (
            masterEnabled == null ||
            startMinute == null ||
            endMinute == null ||
            remindersPerDay == null ||
            weekdays == null
        ) {
            replyError(result, ERROR_INVALID_ARGUMENTS, "Missing or malformed workout reminder setting fields.")
            return
        }
        if (args.containsKey(ARG_SCHEDULE_HISTORY) && args[ARG_SCHEDULE_HISTORY] != null && scheduleHistory == null) {
            replyError(result, ERROR_INVALID_SETTINGS, "scheduleHistory contains invalid entries.")
            return
        }

        WorkoutReminderStore.withExecutionLock {
            val activeState = store.readActiveState()
            if (!activeState.isSchemaSupported) {
                replyError(result, ERROR_STORAGE_ERROR, "Unsupported workout reminder store schema.")
                return@withExecutionLock
            }
            if (activeState.activeOwnerUserId != null && activeState.activeOwnerUserId != ownerUserId) {
                replyError(
                    result = result,
                    code = ERROR_OWNER_MISMATCH,
                    message = "Cannot overwrite workout reminder settings for an inactive owner.",
                )
                return@withExecutionLock
            }

            val existing = if (activeState.activeOwnerUserId == ownerUserId && activeState.settings != null) {
                activeState.settings
            } else {
                store.readOwnerSettings(ownerUserId).value ?: WorkoutReminderSettings()
            }

            val candidate = WorkoutReminderSettings(
                masterEnabled = masterEnabled,
                startMinuteOfDay = startMinute,
                endMinuteOfDay = endMinute,
                remindersPerDay = remindersPerDay,
                minSpacingMinutes = minSpacing,
                weekdays = weekdays,
                scheduleHistory = scheduleHistory ?: existing.scheduleHistory,
                scheduleRevision = existing.scheduleRevision + 1L,
            )
            val validation = candidate.validate()
            if (!validation.isValid) {
                replyError(
                    result = result,
                    code = ERROR_INVALID_SETTINGS,
                    message = "Invalid workout reminder settings.",
                    details = mapOf("validationErrors" to validation.errors.map { it.id }),
                )
                return@withExecutionLock
            }

            val saveResult = store.saveOwnerSettings(ownerUserId, candidate)
            if (!saveResult.succeeded) {
                replyError(
                    result = result,
                    code = mapStoreErrorCode(saveResult.status),
                    message = "Unable to persist workout reminder settings (${saveResult.status.id}).",
                    details = mapOf("storeStatus" to saveResult.status.id),
                )
                return@withExecutionLock
            }

            if (!masterEnabled) {
                scheduler.cancelPendingAlarm()
                notificationManager.cancel()
                result.success(buildStateMap(scheduleStatusOverride = WorkoutScheduleSyncStatus.CANCELLED.id))
                return@withExecutionLock
            }

            notificationManager.ensureChannel()
            val syncResult = scheduler.syncSchedule(
                nowEpochMs = clockMs(),
                timeZone = timeZoneProvider(),
                forceReschedule = true,
                random = randomProvider(),
            )
            if (syncResult.status == WorkoutScheduleSyncStatus.SCHEDULE_FAILED) {
                replyError(
                    result = result,
                    code = ERROR_SCHEDULING_FAILED,
                    message = "Unable to schedule workout reminder alarm.",
                    details = buildStateMap(syncResult = syncResult),
                )
                return@withExecutionLock
            }
            result.success(buildStateMap(syncResult = syncResult))
        }
    }

    private fun handleSetMasterEnabled(call: MethodCall, result: MethodChannel.Result) {
        val args = call.arguments as? Map<*, *>
        val ownerUserId = WorkoutIdentifiers.normalizeOwnerUuid(args?.get(ARG_OWNER_USER_ID) as? String)
        val masterEnabled = args?.get(ARG_MASTER_ENABLED) as? Boolean
        if (ownerUserId == null) {
            replyError(result, ERROR_INVALID_OWNER, "ownerUserId must be a valid UUID.")
            return
        }
        if (masterEnabled == null) {
            replyError(result, ERROR_INVALID_ARGUMENTS, "masterEnabled must be a Boolean.")
            return
        }

        WorkoutReminderStore.withExecutionLock {
            val activeState = store.readActiveState()
            if (!activeState.isSchemaSupported) {
                replyError(result, ERROR_STORAGE_ERROR, "Unsupported workout reminder store schema.")
                return@withExecutionLock
            }
            if (activeState.activeOwnerUserId != null && activeState.activeOwnerUserId != ownerUserId) {
                replyError(
                    result = result,
                    code = ERROR_OWNER_MISMATCH,
                    message = "Cannot update master switch for an inactive owner.",
                )
                return@withExecutionLock
            }

            val updateResult = store.setMasterEnabled(ownerUserId, masterEnabled)
            if (!updateResult.succeeded) {
                replyError(
                    result = result,
                    code = mapStoreErrorCode(updateResult.status),
                    message = "Unable to update workout reminder master switch (${updateResult.status.id}).",
                    details = mapOf("storeStatus" to updateResult.status.id),
                )
                return@withExecutionLock
            }

            if (!masterEnabled) {
                scheduler.cancelPendingAlarm()
                notificationManager.cancel()
                result.success(buildStateMap(scheduleStatusOverride = WorkoutScheduleSyncStatus.CANCELLED.id))
                return@withExecutionLock
            }

            notificationManager.ensureChannel()
            val syncResult = scheduler.syncSchedule(
                nowEpochMs = clockMs(),
                timeZone = timeZoneProvider(),
                forceReschedule = true,
                random = randomProvider(),
            )
            if (syncResult.status == WorkoutScheduleSyncStatus.SCHEDULE_FAILED) {
                replyError(
                    result = result,
                    code = ERROR_SCHEDULING_FAILED,
                    message = "Unable to schedule workout reminder alarm.",
                    details = buildStateMap(syncResult = syncResult),
                )
                return@withExecutionLock
            }
            result.success(buildStateMap(syncResult = syncResult))
        }
    }

    private fun handleSyncWeekdaySchedule(call: MethodCall, result: MethodChannel.Result) {
        val args = call.arguments as? Map<*, *>
        if (args == null) {
            replyError(result, ERROR_INVALID_ARGUMENTS, "Expected a map containing weekday schedule data.")
            return
        }
        val ownerUserId = WorkoutIdentifiers.normalizeOwnerUuid(args[ARG_OWNER_USER_ID] as? String)
        if (ownerUserId == null) {
            replyError(result, ERROR_INVALID_OWNER, "ownerUserId must be a valid UUID.")
            return
        }

        val hasHistory = args.containsKey(ARG_SCHEDULE_HISTORY) && args[ARG_SCHEDULE_HISTORY] != null
        val parsedHistory = if (hasHistory) parseScheduleHistory(args[ARG_SCHEDULE_HISTORY]) else null
        if (hasHistory && parsedHistory == null) {
            replyError(result, ERROR_INVALID_SETTINGS, "scheduleHistory contains invalid entries.")
            return
        }

        val parsedWeekdays = if (args.containsKey(ARG_WEEKDAYS) && args[ARG_WEEKDAYS] != null) {
            parseWeekdays(args[ARG_WEEKDAYS])
        } else if (hasHistory) {
            emptySet()
        } else {
            null
        }
        if (parsedWeekdays == null) {
            replyError(result, ERROR_INVALID_SETTINGS, "weekdays must contain ISO weekday integers 1..7.")
            return
        }

        val rawEffectiveDate = args[ARG_EFFECTIVE_FROM_DATE_KEY] as? String
        val normalizedEffectiveDate = if (rawEffectiveDate == null) {
            null
        } else {
            WorkoutIdentifiers.normalizeIsoDate(rawEffectiveDate)
        }
        if (rawEffectiveDate != null && normalizedEffectiveDate == null) {
            replyError(result, ERROR_INVALID_SETTINGS, "effectiveFromDateKey must be a valid ISO yyyy-MM-dd date.")
            return
        }

        WorkoutReminderStore.withExecutionLock {
            val activeState = store.readActiveState()
            if (!activeState.isSchemaSupported) {
                replyError(result, ERROR_STORAGE_ERROR, "Unsupported workout reminder store schema.")
                return@withExecutionLock
            }
            if (activeState.activeOwnerUserId != null && activeState.activeOwnerUserId != ownerUserId) {
                replyError(
                    result = result,
                    code = ERROR_OWNER_MISMATCH,
                    message = "Cannot synchronize weekday schedule for an inactive owner.",
                )
                return@withExecutionLock
            }

            val updateResult = if (hasHistory && parsedHistory != null) {
                val existing = store.readOwnerSettings(ownerUserId).value ?: WorkoutReminderSettings()
                val updated = existing.copy(
                    weekdays = if (args.containsKey(ARG_WEEKDAYS) && args[ARG_WEEKDAYS] != null) {
                        parsedWeekdays
                    } else {
                        existing.weekdays
                    },
                    scheduleHistory = parsedHistory,
                    scheduleRevision = existing.scheduleRevision + 1L,
                )
                store.saveOwnerSettings(ownerUserId, updated)
            } else {
                store.updateWeekdays(
                    ownerUserId = ownerUserId,
                    weekdays = parsedWeekdays,
                    effectiveFromDateKey = normalizedEffectiveDate,
                )
            }

            if (!updateResult.succeeded) {
                replyError(
                    result = result,
                    code = mapStoreErrorCode(updateResult.status),
                    message = "Unable to update weekday schedule (${updateResult.status.id}).",
                    details = mapOf("storeStatus" to updateResult.status.id),
                )
                return@withExecutionLock
            }

            val syncResult = scheduler.syncSchedule(
                nowEpochMs = clockMs(),
                timeZone = timeZoneProvider(),
                forceReschedule = true,
                random = randomProvider(),
            )
            if (syncResult.status == WorkoutScheduleSyncStatus.SCHEDULE_FAILED) {
                replyError(
                    result = result,
                    code = ERROR_SCHEDULING_FAILED,
                    message = "Unable to reschedule workout reminder alarm.",
                    details = buildStateMap(syncResult = syncResult),
                )
                return@withExecutionLock
            }
            result.success(buildStateMap(syncResult = syncResult))
        }
    }

    private fun handleSyncCompletionSnapshot(call: MethodCall, result: MethodChannel.Result) {
        val args = call.arguments as? Map<*, *>
        if (args == null) {
            replyError(result, ERROR_INVALID_ARGUMENTS, "Expected a map containing completion snapshot data.")
            return
        }
        val ownerUserId = WorkoutIdentifiers.normalizeOwnerUuid(args[ARG_OWNER_USER_ID] as? String)
        if (ownerUserId == null) {
            replyError(result, ERROR_INVALID_OWNER, "ownerUserId must be a valid UUID.")
            return
        }
        val dateKey = WorkoutIdentifiers.normalizeIsoDate(args[ARG_DATE_KEY] as? String)
        val completed = args[ARG_COMPLETED] as? Boolean
        val capturedAt = asLong(args[ARG_CAPTURED_AT_EPOCH_MS]) ?: clockMs()
        if (dateKey == null || completed == null || capturedAt < 0L) {
            replyError(result, ERROR_INVALID_SNAPSHOT, "Completion snapshot requires valid dateKey, completed, and capturedAtEpochMs.")
            return
        }

        val snapshot = WorkoutDailyCompletionSnapshot(
            ownerUserId = ownerUserId,
            dateKey = dateKey,
            completed = completed,
            capturedAtEpochMs = capturedAt,
        )

        WorkoutReminderStore.withExecutionLock {
            val activeState = store.readActiveState()
            if (!activeState.isSchemaSupported) {
                replyError(result, ERROR_STORAGE_ERROR, "Unsupported workout reminder store schema.")
                return@withExecutionLock
            }
            if (activeState.activeOwnerUserId != null && activeState.activeOwnerUserId != ownerUserId) {
                replyError(
                    result = result,
                    code = ERROR_OWNER_MISMATCH,
                    message = "Cannot synchronize completion snapshot for an inactive owner.",
                )
                return@withExecutionLock
            }

            val saveResult = store.updateCompletionSnapshot(ownerUserId, snapshot)
            if (!saveResult.succeeded) {
                replyError(
                    result = result,
                    code = mapStoreErrorCode(saveResult.status),
                    message = "Unable to store completion snapshot (${saveResult.status.id}).",
                    details = mapOf("storeStatus" to saveResult.status.id),
                )
                return@withExecutionLock
            }

            if (completed) {
                notificationManager.cancel()
            }

            val syncResult = scheduler.syncSchedule(
                nowEpochMs = clockMs(),
                timeZone = timeZoneProvider(),
                forceReschedule = true,
                random = randomProvider(),
            )
            if (syncResult.status == WorkoutScheduleSyncStatus.SCHEDULE_FAILED) {
                replyError(
                    result = result,
                    code = ERROR_SCHEDULING_FAILED,
                    message = "Unable to update workout reminder schedule after completion sync.",
                    details = buildStateMap(syncResult = syncResult),
                )
                return@withExecutionLock
            }
            result.success(buildStateMap(syncResult = syncResult))
        }
    }

    private fun handleCancelPendingReminders(result: MethodChannel.Result) {
        WorkoutReminderStore.withExecutionLock {
            scheduler.cancelPendingAlarm()
            notificationManager.cancel()
            val activeOwner = store.readActiveState().activeOwnerUserId
            if (activeOwner != null) {
                store.updateRuntimeState(
                    ownerUserId = activeOwner,
                    nextPlannedTriggerEpochMs = null,
                    lastScheduledRevision = null,
                )
            }
            result.success(buildStateMap(scheduleStatusOverride = WorkoutScheduleSyncStatus.CANCELLED.id))
        }
    }

    private fun buildStateMap(
        scheduleStatusOverride: String? = null,
        syncResult: WorkoutScheduleSyncResult? = null,
    ): Map<String, Any?> {
        val permission = currentPermissionSnapshot().toChannelMap()
        val nowMs = clockMs()
        val timeZone = timeZoneProvider()

        val (activeState, hasPendingAlarm) = WorkoutReminderStore.withExecutionLock {
            val state = store.readActiveState()
            val pending = state.hasActiveOwner && scheduler.hasPendingAlarm()
            state to pending
        }

        val ownerId = activeState.activeOwnerUserId
        val settings = activeState.settings
        val runtime = activeState.runtimeState
        val plan = syncResult?.plan ?: if (
            activeState.isSchemaSupported && ownerId != null && settings != null
        ) {
            WorkoutReminderPlanner.plan(
                WorkoutReminderPlanInput(
                    activeOwnerUserId = ownerId,
                    settings = settings,
                    nowEpochMs = nowMs,
                    timeZone = timeZone,
                    persistedDailySlots = runtime.dailySlots,
                    completionSnapshot = runtime.completionSnapshot,
                    lastFiredSlotEpochMs = runtime.lastFiredSlotEpochMs,
                    lastFiredDateKey = runtime.lastFiredDateKey,
                    random = randomProvider(),
                ),
            )
        } else {
            null
        }

        val scheduleStatus = scheduleStatusOverride ?: syncResult?.status?.id ?: when {
            plan == null || !plan.shouldScheduleAlarm -> WorkoutScheduleSyncStatus.CANCELLED.id
            hasPendingAlarm && runtime.nextPlannedTriggerEpochMs != null ->
                WorkoutScheduleSyncStatus.SCHEDULED.id
            else -> WorkoutScheduleSyncStatus.CANCELLED.id
        }

        val settingsMap = settings?.let { current ->
            mapOf(
                "masterEnabled" to current.masterEnabled,
                "startMinuteOfDay" to current.startMinuteOfDay,
                "endMinuteOfDay" to current.endMinuteOfDay,
                "remindersPerDay" to current.remindersPerDay,
                "minSpacingMinutes" to current.minSpacingMinutes,
                "weekdays" to current.weekdays.sorted(),
                "scheduleHistory" to current.scheduleHistory.map { entry ->
                    mapOf(
                        "effectiveFromDateKey" to entry.effectiveFromDateKey,
                        "weekdays" to entry.weekdays.sorted(),
                    )
                },
                "scheduleRevision" to current.scheduleRevision,
            )
        }

        val completionMap = runtime.completionSnapshot?.let { snapshot ->
            mapOf(
                "ownerUserId" to snapshot.ownerUserId,
                "dateKey" to snapshot.dateKey,
                "completed" to snapshot.completed,
                "capturedAtEpochMs" to snapshot.capturedAtEpochMs,
            )
        }

        val runtimeMap = mapOf(
            "lastFiredDateKey" to runtime.lastFiredDateKey,
            "lastFiredSlotEpochMs" to runtime.lastFiredSlotEpochMs,
            "nextPlannedTriggerEpochMs" to runtime.nextPlannedTriggerEpochMs,
            "lastScheduledRevision" to runtime.lastScheduledRevision,
            "dailySlotsDateKey" to runtime.dailySlots?.dateKey,
            "dailySlotsEpochMs" to runtime.dailySlots?.slotEpochMsList,
            "completionSnapshot" to completionMap,
        )

        return mapOf(
            "ok" to true,
            "isSchemaSupported" to activeState.isSchemaSupported,
            "hasActiveOwner" to activeState.hasActiveOwner,
            "activeOwnerUserId" to ownerId,
            "scheduleStatus" to scheduleStatus,
            "hasPendingAlarm" to hasPendingAlarm,
            "planReason" to plan?.reason?.id,
            "nextTriggerEpochMs" to plan?.nextTriggerEpochMs,
            "nextTriggerDateKey" to plan?.nextTriggerDateKey,
            "isTodayScheduled" to (plan?.isTodayScheduled == true),
            "isCompletedToday" to (plan?.isCompletedToday == true),
            "settings" to settingsMap,
            "runtimeState" to runtimeMap,
            "permission" to permission,
            "errorCategory" to syncResult?.errorCategory,
        )
    }

    private fun consumeSupportedDestinationFromIntent(intent: Intent?): PendingNavigationTarget? {
        if (intent == null) {
            return null
        }
        val matchesAction = intent.action == WorkoutNotificationManager.ACTION_OPEN_WORKOUTS
        val rawDestination = intent.getStringExtra(
            WorkoutNotificationManager.EXTRA_WORKOUT_DESTINATION,
        )?.trim()
        if (!matchesAction && rawDestination == null) {
            return null
        }
        intent.removeExtra(WorkoutNotificationManager.EXTRA_WORKOUT_DESTINATION)
        if (matchesAction) {
            intent.action = null
        }
        val validDestination = rawDestination?.takeIf {
            it == WorkoutNotificationManager.DESTINATION_WORKOUTS
        } ?: return null
        return PendingNavigationTarget(destination = validDestination)
    }

    private fun currentPermissionSnapshot(): WorkoutNotificationPermissionSnapshot {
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

        val onPermissionSnapshot: (WorkoutNotificationPermissionSnapshot) -> Unit = { snapshot ->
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

    private fun parseWeekdays(raw: Any?): Set<Int>? {
        val list = raw as? List<*> ?: return null
        val result = sortedSetOf<Int>()
        for (item in list) {
            val day = asInt(item) ?: return null
            if (!WorkoutIdentifiers.isValidIsoWeekday(day)) return null
            result.add(day)
        }
        return result.toSet()
    }

    private fun parseScheduleHistory(raw: Any?): List<WorkoutWeekdayScheduleEntry>? {
        val list = raw as? List<*> ?: return null
        val parsed = ArrayList<WorkoutWeekdayScheduleEntry>(list.size)
        for (item in list) {
            val map = item as? Map<*, *> ?: return null
            val rawDate = map[ARG_EFFECTIVE_FROM_DATE_KEY]
            val dateKey = when (rawDate) {
                null -> null
                is String -> WorkoutIdentifiers.normalizeIsoDate(rawDate) ?: return null
                else -> return null
            }
            val weekdays = parseWeekdays(map[ARG_WEEKDAYS]) ?: return null
            parsed.add(
                WorkoutWeekdayScheduleEntry(
                    effectiveFromDateKey = dateKey,
                    weekdays = weekdays,
                ),
            )
        }
        return WorkoutEffectiveScheduleResolver.normalizeHistory(parsed)
    }

    private fun replyError(
        result: MethodChannel.Result,
        code: String,
        message: String,
        details: Map<String, Any?> = emptyMap(),
    ) {
        val payload = LinkedHashMap<String, Any?>(details.size + 1)
        payload.putAll(details)
        payload["ok"] = false
        result.error(code, message, payload)
    }

    private fun mapStoreErrorCode(status: WorkoutStoreStatus): String = when (status) {
        WorkoutStoreStatus.INVALID_OWNER -> ERROR_INVALID_OWNER
        WorkoutStoreStatus.OWNER_MISMATCH -> ERROR_OWNER_MISMATCH
        WorkoutStoreStatus.INVALID_SETTINGS -> ERROR_INVALID_SETTINGS
        WorkoutStoreStatus.INVALID_SNAPSHOT -> ERROR_INVALID_SNAPSHOT
        WorkoutStoreStatus.INVALID_SLOTS -> ERROR_INVALID_SETTINGS
        WorkoutStoreStatus.UNSUPPORTED_SCHEMA,
        WorkoutStoreStatus.WRITE_FAILED,
        WorkoutStoreStatus.OK,
        -> ERROR_STORAGE_ERROR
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

        fun completeOnce(snapshot: WorkoutNotificationPermissionSnapshot): Boolean {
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

    private fun asLong(raw: Any?): Long? = when (raw) {
        is Long -> raw
        is Int -> raw.toLong()
        else -> null
    }

    companion object {
        const val METHOD_CHANNEL_NAME = "com.example.fittrack/workout_reminder"

        const val METHOD_ACTIVATE_OWNER = "activateOwner"
        const val METHOD_SIGN_OUT = "signOut"
        const val METHOD_GET_SETTINGS = "getSettings"
        const val METHOD_SAVE_SETTINGS = "saveSettings"
        const val METHOD_SET_MASTER_ENABLED = "setMasterEnabled"
        const val METHOD_SYNC_WEEKDAY_SCHEDULE = "syncWeekdaySchedule"
        const val METHOD_SYNC_COMPLETION_SNAPSHOT = "syncCompletionSnapshot"
        const val METHOD_CANCEL_PENDING_REMINDERS = "cancelPendingReminders"
        const val METHOD_GET_NOTIFICATION_PERMISSION_STATUS = "getNotificationPermissionStatus"
        const val METHOD_REQUEST_NOTIFICATION_PERMISSION = "requestNotificationPermission"
        const val METHOD_OPEN_NOTIFICATION_SETTINGS = "openNotificationSettings"
        const val METHOD_CONSUME_PENDING_DESTINATION = "consumePendingDestination"
        const val METHOD_ON_OPEN_DESTINATION = "onOpenDestination"

        const val ARG_OWNER_USER_ID = "ownerUserId"
        const val ARG_MASTER_ENABLED = "masterEnabled"
        const val ARG_START_MINUTE_OF_DAY = "startMinuteOfDay"
        const val ARG_END_MINUTE_OF_DAY = "endMinuteOfDay"
        const val ARG_REMINDERS_PER_DAY = "remindersPerDay"
        const val ARG_MIN_SPACING_MINUTES = "minSpacingMinutes"
        const val ARG_WEEKDAYS = "weekdays"
        const val ARG_EFFECTIVE_FROM_DATE_KEY = "effectiveFromDateKey"
        const val ARG_SCHEDULE_HISTORY = "scheduleHistory"
        const val ARG_DATE_KEY = "dateKey"
        const val ARG_COMPLETED = "completed"
        const val ARG_CAPTURED_AT_EPOCH_MS = "capturedAtEpochMs"

        const val ERROR_INVALID_ARGUMENTS = "invalid_arguments"
        const val ERROR_INVALID_OWNER = "invalid_owner"
        const val ERROR_OWNER_MISMATCH = "owner_mismatch"
        const val ERROR_INVALID_SETTINGS = "invalid_settings"
        const val ERROR_INVALID_SNAPSHOT = "invalid_snapshot"
        const val ERROR_SCHEDULING_FAILED = "scheduling_failed"
        const val ERROR_STORAGE_ERROR = "storage_error"
    }
}
