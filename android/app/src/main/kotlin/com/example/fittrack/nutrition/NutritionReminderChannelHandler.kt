package com.example.fittrack.nutrition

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
 * Flutter MethodChannel bridge (`com.example.fittrack/nutrition_reminder`) for
 * FitTrack Nutrition Meal Reminders.
 *
 * Connects Flutter to [NutritionReminderStore], [NutritionReminderPlanner],
 * [NutritionReminderScheduler], [NutritionNotificationManager], and
 * [NutritionNotificationPermissionHelper] without touching Hydration or
 * Step Tracking channels, alarms, or foreground services.
 */
class NutritionReminderChannelHandler internal constructor(
    activity: Activity?,
    private val store: NutritionReminderStore,
    private val notificationManager: NutritionNotificationManager,
    private val permissionHelper: NutritionNotificationPermissionHelper,
    private val scheduler: NutritionReminderScheduler,
    private val clockMs: () -> Long = { System.currentTimeMillis() },
    private val timeZoneProvider: () -> TimeZone = { TimeZone.getDefault() },
    private val mainThreadDispatcher: ((Runnable) -> Unit)? = null,
    internalPermissionHost: NutritionPermissionHost? = null,
) : MethodChannel.MethodCallHandler {

    constructor(activity: Activity) : this(
        activity = activity,
        store = NutritionReminderStore(activity.applicationContext),
        notificationManager = NutritionNotificationManager(activity.applicationContext),
        permissionHelper = NutritionNotificationPermissionHelper(activity.applicationContext),
        scheduler = NutritionReminderScheduler(activity.applicationContext),
    )

    private data class PendingNavigationTarget(
        val destination: String,
        val mealType: String?,
    ) {
        fun toChannelMap(): Map<String, Any?> = mapOf(
            "destination" to destination,
            "mealType" to mealType,
        )
    }

    private var attachedActivity: Activity? = activity
    private var permissionHostOverride: NutritionPermissionHost? = internalPermissionHost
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
        // Complete pending MethodChannel permission results before disconnecting
        // so Flutter futures never hang across Activity teardown.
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
     * Records a nutrition notification destination on cold start and strips the
     * consumed extras/action from [intent] to avoid duplicate delivery on
     * Activity recreation.
     */
    fun handleLaunchIntent(intent: Intent?): Boolean {
        val target = consumeSupportedDestinationFromIntent(intent) ?: return false
        synchronized(destinationLock) {
            pendingDestination = target
        }
        return true
    }

    /**
     * Handles warm-start nutrition notification taps arriving via
     * `MainActivity.onNewIntent`, forwarding immediately when attached and
     * retaining [pendingDestination] until Flutter acknowledges or consumes it.
     */
    fun handleNewIntent(intent: Intent?): Boolean {
        val target = consumeSupportedDestinationFromIntent(intent) ?: return false
        return dispatchNewDestination(target.destination, target.mealType)
    }

    internal fun dispatchNewDestination(destination: String, mealType: String?): Boolean {
        val target = PendingNavigationTarget(
            destination = destination,
            mealType = mealType,
        )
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
            METHOD_ACTIVATE_OWNER -> handleActivateOwner(call, result)
            METHOD_GET_SETTINGS -> handleGetSettings(call, result)
            METHOD_SAVE_SETTINGS -> handleSaveSettings(call, result)
            METHOD_SET_MASTER_ENABLED -> handleSetMasterEnabled(call, result)
            METHOD_UPDATE_MEAL_CONFIG -> handleUpdateMealConfig(call, result)
            METHOD_SIGN_OUT -> handleSignOut(result)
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
        val ownerUserId = NutritionIdentifiers.normalizeOwnerUuid(args?.get(ARG_OWNER_USER_ID) as? String)
        if (ownerUserId == null) {
            replyError(result, ERROR_INVALID_OWNER, "ownerUserId must be a valid UUID.")
            return
        }

        NutritionReminderStore.withExecutionLock {
            val previousState = store.readActiveState()
            if (!previousState.isSchemaSupported) {
                replyError(result, ERROR_STORAGE_ERROR, "Unsupported nutrition reminder store schema.")
                return@withExecutionLock
            }

            val ownerChanged = previousState.activeOwnerUserId != ownerUserId
            if (ownerChanged) {
                scheduler.cancelAllPendingAlarms()
                notificationManager.cancelAll()
                synchronized(destinationLock) {
                    pendingDestination = null
                }
            }

            val activateResult = store.activateOwner(ownerUserId)
            if (!activateResult.succeeded) {
                replyError(
                    result = result,
                    code = ERROR_STORAGE_ERROR,
                    message = "Unable to activate nutrition reminder owner (${activateResult.status.id}).",
                    details = mapOf("storeStatus" to activateResult.status.id),
                )
                return@withExecutionLock
            }

            val settings = activateResult.value.settings
            if (settings == null || !settings.masterEnabled) {
                scheduler.cancelAllPendingAlarms()
                notificationManager.cancelAll()
                result.success(buildStateMap(scheduleStatusOverride = NutritionScheduleSyncStatus.CANCELLED.id))
                return@withExecutionLock
            }

            notificationManager.ensureChannel()
            val syncResult = scheduler.syncAllMeals(
                nowEpochMs = clockMs(),
                timeZone = timeZoneProvider(),
                forceReschedule = ownerChanged,
            )
            if (syncResult.hasFailure) {
                replyError(
                    result = result,
                    code = ERROR_SCHEDULING_FAILED,
                    message = "Unable to schedule one or more nutrition meal reminders.",
                    details = buildStateMap(
                        scheduleStatusOverride = NutritionScheduleSyncStatus.SCHEDULE_FAILED.id,
                        syncResult = syncResult,
                    ),
                )
                return@withExecutionLock
            }
            result.success(buildStateMap(syncResult = syncResult))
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
                requestedOwner = NutritionIdentifiers.normalizeOwnerUuid(map[ARG_OWNER_USER_ID] as? String)
                if (requestedOwner == null) {
                    replyError(result, ERROR_INVALID_OWNER, "ownerUserId must be a valid UUID.")
                    return
                }
            }
        }

        NutritionReminderStore.withExecutionLock {
            val activeState = store.readActiveState()
            if (!activeState.isSchemaSupported) {
                replyError(result, ERROR_STORAGE_ERROR, "Unsupported nutrition reminder store schema.")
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
            replyError(result, ERROR_INVALID_ARGUMENTS, "Expected a map containing nutrition reminder settings.")
            return
        }

        val ownerUserId = NutritionIdentifiers.normalizeOwnerUuid(args[ARG_OWNER_USER_ID] as? String)
        if (ownerUserId == null) {
            replyError(result, ERROR_INVALID_OWNER, "ownerUserId must be a valid UUID.")
            return
        }

        val masterEnabled = args[ARG_MASTER_ENABLED] as? Boolean
        if (masterEnabled == null) {
            replyError(result, ERROR_INVALID_ARGUMENTS, "masterEnabled must be a Boolean.")
            return
        }

        val mealsMap = args[ARG_MEALS] as? Map<*, *>
        if (mealsMap == null) {
            replyError(result, ERROR_INVALID_ARGUMENTS, "meals must be a map of all four meal configurations.")
            return
        }

        // Reject unknown meal identifiers explicitly.
        for (rawKey in mealsMap.keys) {
            val key = rawKey as? String
            if (key == null || NutritionIdentifiers.normalizeMealType(key) == null) {
                replyError(
                    result = result,
                    code = ERROR_INVALID_MEAL_TYPE,
                    message = "Unknown meal type: $rawKey.",
                    details = mapOf("mealType" to rawKey?.toString()),
                )
                return
            }
        }

        // Normalize keys and verify all four required meals are present.
        val parsedConfigs = linkedMapOf<NutritionMealType, Pair<Boolean, Int>>()
        for (entry in mealsMap.entries) {
            val meal = NutritionIdentifiers.normalizeMealType(entry.key as? String) ?: continue
            if (parsedConfigs.containsKey(meal)) {
                replyError(
                    result = result,
                    code = ERROR_INVALID_ARGUMENTS,
                    message = "Duplicate meal configuration for ${meal.id}.",
                    details = mapOf("mealType" to meal.id),
                )
                return
            }
            val configMap = entry.value as? Map<*, *>
            val enabled = configMap?.get(ARG_ENABLED) as? Boolean
            val minuteOfDay = asInt(configMap?.get(ARG_MINUTE_OF_DAY))
            if (enabled == null || minuteOfDay == null) {
                replyError(
                    result = result,
                    code = ERROR_INVALID_ARGUMENTS,
                    message = "Meal ${meal.id} requires boolean 'enabled' and integer 'minuteOfDay'.",
                    details = mapOf("mealType" to meal.id),
                )
                return
            }
            parsedConfigs[meal] = enabled to minuteOfDay
        }

        val missingMeal = NutritionMealType.entries.firstOrNull { !parsedConfigs.containsKey(it) }
        if (missingMeal != null) {
            replyError(
                result = result,
                code = ERROR_INVALID_ARGUMENTS,
                message = "Missing configuration for meal: ${missingMeal.id}.",
                details = mapOf("mealType" to missingMeal.id),
            )
            return
        }

        val breakfast = parsedConfigs.getValue(NutritionMealType.BREAKFAST)
        val lunch = parsedConfigs.getValue(NutritionMealType.LUNCH)
        val dinner = parsedConfigs.getValue(NutritionMealType.DINNER)
        val snacks = parsedConfigs.getValue(NutritionMealType.SNACKS)

        val validation = NutritionReminderSettings.validate(
            masterEnabled = masterEnabled,
            breakfastEnabled = breakfast.first,
            breakfastMinuteOfDay = breakfast.second,
            lunchEnabled = lunch.first,
            lunchMinuteOfDay = lunch.second,
            dinnerEnabled = dinner.first,
            dinnerMinuteOfDay = dinner.second,
            snacksEnabled = snacks.first,
            snacksMinuteOfDay = snacks.second,
        )
        if (validation is NutritionSettingsValidationResult.Invalid) {
            replyError(
                result = result,
                code = ERROR_INVALID_SETTINGS,
                message = validation.message,
                details = mapOf(
                    "validationError" to validation.error.id,
                    "mealType" to validation.meal?.id,
                ),
            )
            return
        }
        val validatedSettings = (validation as NutritionSettingsValidationResult.Valid).settings

        NutritionReminderStore.withExecutionLock {
            val activeState = store.readActiveState()
            if (!activeState.isSchemaSupported) {
                replyError(result, ERROR_STORAGE_ERROR, "Unsupported nutrition reminder store schema.")
                return@withExecutionLock
            }
            if (activeState.activeOwnerUserId != null && activeState.activeOwnerUserId != ownerUserId) {
                replyError(
                    result = result,
                    code = ERROR_OWNER_MISMATCH,
                    message = "Cannot overwrite nutrition reminder settings for an inactive owner.",
                )
                return@withExecutionLock
            }

            val nowMs = clockMs()
            val timeZone = timeZoneProvider()
            val currentDateKey = NutritionReminderPlanner.formatLocalDateKey(nowMs, timeZone)
            val existingSettings = if (activeState.activeOwnerUserId == ownerUserId && activeState.settings != null) {
                activeState.settings
            } else {
                store.readOwnerSettings(ownerUserId).value ?: NutritionReminderSettings.defaults()
            }

            // Detect per-meal same-day time edits to a future time today so only
            // the edited meal clears its duplicate-delivery guard atomically.
            val mealsToClearFiredTracking = NutritionMealType.entries.filterTo(linkedSetOf()) { meal ->
                val oldConfig = existingSettings.configFor(meal)
                val newConfig = validatedSettings.configFor(meal)
                val runtime = if (activeState.activeOwnerUserId == ownerUserId) {
                    activeState.runtimeStateFor(meal)
                } else {
                    store.readMealRuntimeState(ownerUserId, meal)
                }
                oldConfig.minuteOfDay != newConfig.minuteOfDay &&
                    runtime.lastFiredDateKey == currentDateKey &&
                    isNewMealTimeInFutureToday(meal, newConfig.minuteOfDay, nowMs, timeZone)
            }

            val saveResult = store.saveOwnerSettings(
                ownerUserId = ownerUserId,
                settings = validatedSettings,
                clearFiredTrackingFor = mealsToClearFiredTracking,
            )
            if (!saveResult.succeeded) {
                replyError(
                    result = result,
                    code = mapStoreErrorCode(saveResult.status),
                    message = "Unable to persist nutrition reminder settings (${saveResult.status.id}).",
                    details = mapOf("storeStatus" to saveResult.status.id),
                )
                return@withExecutionLock
            }

            if (!masterEnabled) {
                scheduler.cancelAllPendingAlarms()
                notificationManager.cancelAll()
                result.success(buildStateMap(scheduleStatusOverride = NutritionScheduleSyncStatus.CANCELLED.id))
                return@withExecutionLock
            }

            notificationManager.ensureChannel()
            for (config in validatedSettings.allMealConfigs()) {
                if (!config.enabled) {
                    notificationManager.cancelMeal(config.meal)
                }
            }
            val syncResult = scheduler.syncAllMeals(
                nowEpochMs = nowMs,
                timeZone = timeZone,
                forceReschedule = true,
            )
            if (syncResult.hasFailure) {
                replyError(
                    result = result,
                    code = ERROR_SCHEDULING_FAILED,
                    message = "Unable to schedule one or more nutrition meal reminders.",
                    details = buildStateMap(
                        scheduleStatusOverride = NutritionScheduleSyncStatus.SCHEDULE_FAILED.id,
                        syncResult = syncResult,
                    ),
                )
                return@withExecutionLock
            }
            result.success(buildStateMap(syncResult = syncResult))
        }
    }

    private fun handleSetMasterEnabled(call: MethodCall, result: MethodChannel.Result) {
        val args = call.arguments as? Map<*, *>
        if (args == null) {
            replyError(result, ERROR_INVALID_ARGUMENTS, "Expected a map containing 'ownerUserId' and 'masterEnabled'.")
            return
        }

        val ownerUserId = NutritionIdentifiers.normalizeOwnerUuid(args[ARG_OWNER_USER_ID] as? String)
        if (ownerUserId == null) {
            replyError(result, ERROR_INVALID_OWNER, "ownerUserId must be a valid UUID.")
            return
        }

        val masterEnabled = args[ARG_MASTER_ENABLED] as? Boolean
        if (masterEnabled == null) {
            replyError(result, ERROR_INVALID_ARGUMENTS, "masterEnabled must be a Boolean.")
            return
        }

        NutritionReminderStore.withExecutionLock {
            val activeState = store.readActiveState()
            if (!activeState.isSchemaSupported) {
                replyError(result, ERROR_STORAGE_ERROR, "Unsupported nutrition reminder store schema.")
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
                    message = "Unable to update nutrition reminder master switch (${updateResult.status.id}).",
                    details = mapOf("storeStatus" to updateResult.status.id),
                )
                return@withExecutionLock
            }

            if (!masterEnabled) {
                scheduler.cancelAllPendingAlarms()
                notificationManager.cancelAll()
                result.success(buildStateMap(scheduleStatusOverride = NutritionScheduleSyncStatus.CANCELLED.id))
                return@withExecutionLock
            }

            notificationManager.ensureChannel()
            val syncResult = scheduler.syncAllMeals(
                nowEpochMs = clockMs(),
                timeZone = timeZoneProvider(),
                forceReschedule = true,
            )
            if (syncResult.hasFailure) {
                replyError(
                    result = result,
                    code = ERROR_SCHEDULING_FAILED,
                    message = "Unable to schedule one or more nutrition meal reminders.",
                    details = buildStateMap(
                        scheduleStatusOverride = NutritionScheduleSyncStatus.SCHEDULE_FAILED.id,
                        syncResult = syncResult,
                    ),
                )
                return@withExecutionLock
            }
            result.success(buildStateMap(syncResult = syncResult))
        }
    }

    private fun handleUpdateMealConfig(call: MethodCall, result: MethodChannel.Result) {
        val args = call.arguments as? Map<*, *>
        if (args == null) {
            replyError(result, ERROR_INVALID_ARGUMENTS, "Expected a map containing meal reminder configuration.")
            return
        }

        val ownerUserId = NutritionIdentifiers.normalizeOwnerUuid(args[ARG_OWNER_USER_ID] as? String)
        if (ownerUserId == null) {
            replyError(result, ERROR_INVALID_OWNER, "ownerUserId must be a valid UUID.")
            return
        }

        val rawMealType = args[ARG_MEAL_TYPE] as? String
        val meal = NutritionIdentifiers.normalizeMealType(rawMealType)
        if (meal == null) {
            replyError(
                result = result,
                code = ERROR_INVALID_MEAL_TYPE,
                message = "Unknown meal type: $rawMealType.",
                details = mapOf("mealType" to rawMealType),
            )
            return
        }

        val enabled = args[ARG_ENABLED] as? Boolean
        val minuteOfDay = asInt(args[ARG_MINUTE_OF_DAY])
        if (enabled == null || minuteOfDay == null) {
            replyError(
                result = result,
                code = ERROR_INVALID_ARGUMENTS,
                message = "Missing or malformed 'enabled' or 'minuteOfDay' fields.",
                details = mapOf("mealType" to meal.id),
            )
            return
        }

        val mealValidation = NutritionReminderSettings.validateMealConfig(
            meal = meal,
            enabled = enabled,
            minuteOfDay = minuteOfDay,
        )
        if (mealValidation is NutritionMealConfigValidationResult.Invalid) {
            replyError(
                result = result,
                code = ERROR_INVALID_SETTINGS,
                message = mealValidation.message,
                details = mapOf(
                    "validationError" to mealValidation.error.id,
                    "mealType" to meal.id,
                ),
            )
            return
        }

        NutritionReminderStore.withExecutionLock {
            val activeState = store.readActiveState()
            if (!activeState.isSchemaSupported) {
                replyError(result, ERROR_STORAGE_ERROR, "Unsupported nutrition reminder store schema.")
                return@withExecutionLock
            }
            if (activeState.activeOwnerUserId != null && activeState.activeOwnerUserId != ownerUserId) {
                replyError(
                    result = result,
                    code = ERROR_OWNER_MISMATCH,
                    message = "Cannot update meal reminder for an inactive owner.",
                )
                return@withExecutionLock
            }

            val nowMs = clockMs()
            val timeZone = timeZoneProvider()
            val currentDateKey = NutritionReminderPlanner.formatLocalDateKey(nowMs, timeZone)
            val existingSettings = if (activeState.activeOwnerUserId == ownerUserId && activeState.settings != null) {
                activeState.settings
            } else {
                store.readOwnerSettings(ownerUserId).value ?: NutritionReminderSettings.defaults()
            }
            val existingMealConfig = existingSettings.configFor(meal)
            val runtimeState = activeState.runtimeStateFor(meal)

            // If this meal already fired today and the user moves its reminder time
            // to a new time still in the future today, clear duplicate-delivery
            // tracking for this meal only. Otherwise preserve it (schedules tomorrow).
            val clearFiredTracking = existingMealConfig.minuteOfDay != minuteOfDay &&
                runtimeState.lastFiredDateKey == currentDateKey &&
                isNewMealTimeInFutureToday(meal, minuteOfDay, nowMs, timeZone)

            val updateResult = store.updateMealConfig(
                ownerUserId = ownerUserId,
                meal = meal,
                enabled = enabled,
                minuteOfDay = minuteOfDay,
                clearFiredTracking = clearFiredTracking,
            )
            if (!updateResult.succeeded || updateResult.value == null) {
                replyError(
                    result = result,
                    code = mapStoreErrorCode(updateResult.status),
                    message = "Unable to update ${meal.id} reminder configuration (${updateResult.status.id}).",
                    details = mapOf("storeStatus" to updateResult.status.id, "mealType" to meal.id),
                )
                return@withExecutionLock
            }

            val updatedSettings = updateResult.value
            if (!updatedSettings.masterEnabled || !enabled) {
                notificationManager.cancelMeal(meal)
            } else {
                notificationManager.ensureChannel()
            }

            val mealSync = scheduler.syncMeal(
                meal = meal,
                nowEpochMs = nowMs,
                timeZone = timeZone,
                forceReschedule = true,
            )
            if (mealSync.status == NutritionScheduleSyncStatus.SCHEDULE_FAILED) {
                replyError(
                    result = result,
                    code = ERROR_SCHEDULING_FAILED,
                    message = "Unable to reschedule ${meal.id} reminder alarm.",
                    details = buildStateMap(
                        scheduleStatusOverride = NutritionScheduleSyncStatus.SCHEDULE_FAILED.id,
                        mealSyncOverride = mapOf(meal to mealSync),
                    ),
                )
                return@withExecutionLock
            }

            result.success(buildStateMap(mealSyncOverride = mapOf(meal to mealSync)))
        }
    }

    private fun handleSignOut(result: MethodChannel.Result) {
        NutritionReminderStore.withExecutionLock {
            scheduler.cancelAllPendingAlarms()
            notificationManager.cancelAll()
            synchronized(destinationLock) {
                pendingDestination = null
            }
            val signOutResult = store.signOut()
            if (!signOutResult.succeeded) {
                replyError(
                    result = result,
                    code = ERROR_STORAGE_ERROR,
                    message = "Unable to clear active nutrition reminder owner (${signOutResult.status.id}).",
                    details = mapOf("storeStatus" to signOutResult.status.id),
                )
                return@withExecutionLock
            }
            result.success(buildStateMap(scheduleStatusOverride = NutritionScheduleSyncStatus.CANCELLED.id))
        }
    }

    private fun isNewMealTimeInFutureToday(
        meal: NutritionMealType,
        newMinuteOfDay: Int,
        nowMs: Long,
        timeZone: TimeZone,
    ): Boolean {
        val probe = NutritionReminderPlanner.planMeal(
            NutritionMealPlanInput(
                activeOwnerUserId = SENTINEL_OWNER_UUID,
                masterEnabled = true,
                config = NutritionMealReminderConfig(
                    meal = meal,
                    enabled = true,
                    minuteOfDay = newMinuteOfDay,
                ),
                scheduleRevision = NutritionReminderSettings.INITIAL_SCHEDULE_REVISION,
                nowEpochMs = nowMs,
                timeZone = timeZone,
                lastFiredDateKey = null,
            ),
        )
        return probe.shouldScheduleAlarm && probe.reason == NutritionPlanReason.SCHEDULED_TODAY
    }

    private fun buildStateMap(
        scheduleStatusOverride: String? = null,
        syncResult: NutritionAllMealsSyncResult? = null,
        mealSyncOverride: Map<NutritionMealType, NutritionMealSyncResult> = emptyMap(),
    ): Map<String, Any?> {
        val permission = currentPermissionSnapshot().toChannelMap()
        val nowMs = clockMs()
        val timeZone = timeZoneProvider()

        val (activeState, pendingByMeal) = NutritionReminderStore.withExecutionLock {
            val state = store.readActiveState()
            val pending = NutritionMealType.entries.associateWith { meal ->
                state.hasActiveOwner && scheduler.hasPendingAlarm(meal)
            }
            state to pending
        }

        val ownerId = activeState.activeOwnerUserId
        val settings = activeState.settings
        val plan = if (activeState.isSchemaSupported && ownerId != null && settings != null) {
            NutritionReminderPlanner.planAll(
                activeOwnerUserId = ownerId,
                settings = settings,
                mealRuntimeStates = activeState.mealRuntimeStates,
                nowEpochMs = nowMs,
                timeZone = timeZone,
            )
        } else {
            null
        }

        val mealDetailsMap = linkedMapOf<String, Map<String, Any?>>()
        var anyFailed = false
        var anyScheduled = false

        for (meal in NutritionMealType.entries) {
            val config = settings?.configFor(meal)
            val runtime = activeState.runtimeStateFor(meal)
            val mealPlan = plan?.decisionFor(meal)
            val hasPending = pendingByMeal[meal] == true
            val sync = mealSyncOverride[meal] ?: syncResult?.resultFor(meal)
            val mealScheduleStatus = sync?.status?.id ?: when {
                mealPlan == null || !mealPlan.shouldScheduleAlarm ->
                    NutritionScheduleSyncStatus.CANCELLED.id
                hasPending && runtime.nextPlannedTriggerEpochMs != null ->
                    NutritionScheduleSyncStatus.SCHEDULED.id
                else -> NutritionScheduleSyncStatus.SCHEDULE_FAILED.id
            }
            if (mealScheduleStatus == NutritionScheduleSyncStatus.SCHEDULE_FAILED.id) {
                anyFailed = true
            }
            if (mealScheduleStatus == NutritionScheduleSyncStatus.SCHEDULED.id) {
                anyScheduled = true
            }
            mealDetailsMap[meal.id] = mapOf(
                "mealType" to meal.id,
                "label" to meal.label,
                "enabled" to config?.enabled,
                "minuteOfDay" to config?.minuteOfDay,
                "minMinuteOfDay" to meal.minMinuteOfDay,
                "maxMinuteOfDay" to meal.maxMinuteOfDay,
                "defaultMinuteOfDay" to meal.defaultMinuteOfDay,
                "stepMinutes" to meal.stepMinutes,
                "isActive" to (settings?.isMealActive(meal) == true),
                "shouldScheduleAlarm" to (mealPlan?.shouldScheduleAlarm == true),
                "planReason" to mealPlan?.reason?.id,
                "scheduleStatus" to mealScheduleStatus,
                "nextTriggerEpochMs" to mealPlan?.nextTriggerEpochMs,
                "nextTriggerDateKey" to mealPlan?.nextTriggerDateKey,
                "lastFiredDateKey" to runtime.lastFiredDateKey,
                "lastFiredSlotEpochMs" to runtime.lastFiredSlotEpochMs,
                "nextPlannedTriggerEpochMs" to runtime.nextPlannedTriggerEpochMs,
                "lastScheduledRevision" to runtime.lastScheduledRevision,
                "hasPendingAlarm" to hasPending,
                "errorCategory" to sync?.errorCategory,
            )
        }

        val overallScheduleStatus = scheduleStatusOverride ?: when {
            anyFailed -> NutritionScheduleSyncStatus.SCHEDULE_FAILED.id
            anyScheduled -> NutritionScheduleSyncStatus.SCHEDULED.id
            else -> NutritionScheduleSyncStatus.CANCELLED.id
        }

        val settingsMap = settings?.let { current ->
            mapOf(
                "masterEnabled" to current.masterEnabled,
                "scheduleRevision" to current.scheduleRevision,
                "meals" to NutritionMealType.entries.associate { meal ->
                    val cfg = current.configFor(meal)
                    meal.id to mapOf(
                        "enabled" to cfg.enabled,
                        "minuteOfDay" to cfg.minuteOfDay,
                    )
                },
            )
        }

        return mapOf(
            "ok" to true,
            "isSchemaSupported" to activeState.isSchemaSupported,
            "hasActiveOwner" to activeState.hasActiveOwner,
            "activeOwnerUserId" to ownerId,
            "scheduleStatus" to overallScheduleStatus,
            "hasAnyPendingAlarm" to pendingByMeal.values.any { it },
            "settings" to settingsMap,
            "meals" to mealDetailsMap,
            "permission" to permission,
        )
    }

    private fun consumeSupportedDestinationFromIntent(intent: Intent?): PendingNavigationTarget? {
        if (intent == null) {
            return null
        }
        val matchesAction = intent.action == NutritionNotificationManager.ACTION_OPEN_NUTRITION
        val rawDestination = intent.getStringExtra(
            NutritionNotificationManager.EXTRA_NUTRITION_DESTINATION,
        )?.trim()
        if (!matchesAction && rawDestination == null) {
            return null
        }
        val normalizedMeal = NutritionIdentifiers.normalizeMealType(
            intent.getStringExtra(NutritionNotificationManager.EXTRA_MEAL_TYPE),
        )?.id
        intent.removeExtra(NutritionNotificationManager.EXTRA_NUTRITION_DESTINATION)
        intent.removeExtra(NutritionNotificationManager.EXTRA_MEAL_TYPE)
        if (matchesAction) {
            intent.action = null
        }
        val validDestination = rawDestination?.takeIf {
            it == NutritionNotificationManager.DESTINATION_NUTRITION
        } ?: return null
        return PendingNavigationTarget(
            destination = validDestination,
            mealType = normalizedMeal,
        )
    }

    private fun currentPermissionSnapshot(): NutritionNotificationPermissionSnapshot {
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

        val onPermissionSnapshot: (NutritionNotificationPermissionSnapshot) -> Unit = { snapshot ->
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

    private fun mapStoreErrorCode(status: NutritionStoreStatus): String = when (status) {
        NutritionStoreStatus.INVALID_OWNER -> ERROR_INVALID_OWNER
        NutritionStoreStatus.OWNER_MISMATCH -> ERROR_OWNER_MISMATCH
        NutritionStoreStatus.INVALID_SETTINGS -> ERROR_INVALID_SETTINGS
        NutritionStoreStatus.UNSUPPORTED_SCHEMA,
        NutritionStoreStatus.WRITE_FAILED,
        -> ERROR_STORAGE_ERROR
        NutritionStoreStatus.OK -> ERROR_STORAGE_ERROR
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

        fun completeOnce(snapshot: NutritionNotificationPermissionSnapshot): Boolean {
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
        const val METHOD_CHANNEL_NAME = "com.example.fittrack/nutrition_reminder"

        const val METHOD_ACTIVATE_OWNER = "activateOwner"
        const val METHOD_GET_SETTINGS = "getSettings"
        const val METHOD_SAVE_SETTINGS = "saveSettings"
        const val METHOD_SET_MASTER_ENABLED = "setMasterEnabled"
        const val METHOD_UPDATE_MEAL_CONFIG = "updateMealConfig"
        const val METHOD_SIGN_OUT = "signOut"
        const val METHOD_GET_NOTIFICATION_PERMISSION_STATUS = "getNotificationPermissionStatus"
        const val METHOD_REQUEST_NOTIFICATION_PERMISSION = "requestNotificationPermission"
        const val METHOD_OPEN_NOTIFICATION_SETTINGS = "openNotificationSettings"
        const val METHOD_CONSUME_PENDING_DESTINATION = "consumePendingDestination"
        const val METHOD_ON_OPEN_DESTINATION = "onOpenDestination"

        const val ARG_OWNER_USER_ID = "ownerUserId"
        const val ARG_MASTER_ENABLED = "masterEnabled"
        const val ARG_MEALS = "meals"
        const val ARG_MEAL_TYPE = "mealType"
        const val ARG_ENABLED = "enabled"
        const val ARG_MINUTE_OF_DAY = "minuteOfDay"

        const val ERROR_INVALID_ARGUMENTS = "invalid_arguments"
        const val ERROR_INVALID_OWNER = "invalid_owner"
        const val ERROR_OWNER_MISMATCH = "owner_mismatch"
        const val ERROR_INVALID_MEAL_TYPE = "invalid_meal_type"
        const val ERROR_INVALID_SETTINGS = "invalid_settings"
        const val ERROR_SCHEDULING_FAILED = "scheduling_failed"
        const val ERROR_STORAGE_ERROR = "storage_error"

        private const val SENTINEL_OWNER_UUID = "00000000-0000-0000-0000-000000000000"
    }
}
