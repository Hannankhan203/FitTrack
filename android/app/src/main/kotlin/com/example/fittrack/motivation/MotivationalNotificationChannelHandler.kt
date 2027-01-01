package com.example.fittrack.motivation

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
 * Flutter MethodChannel bridge (`com.example.fittrack/motivational_notification`)
 * for FitTrack Personalized Motivational Notifications.
 *
 * Completely independent from Steps, Hydration, Nutrition, and Workout channels,
 * alarms, notifications, and permission flows.
 */
class MotivationalNotificationChannelHandler internal constructor(
    activity: Activity?,
    private val store: MotivationalNotificationStore,
    private val notificationManager: MotivationalNotificationManager,
    private val permissionHelper: MotivationalNotificationPermissionHelper,
    private val scheduler: MotivationalNotificationScheduler,
    private val clockMs: () -> Long = { System.currentTimeMillis() },
    private val timeZoneProvider: () -> TimeZone = { TimeZone.getDefault() },
    private val randomProvider: () -> Random = { Random.Default },
    private val mainThreadDispatcher: ((Runnable) -> Unit)? = null,
    internalPermissionHost: MotivationalPermissionHost? = null,
) : MethodChannel.MethodCallHandler {

    constructor(activity: Activity) : this(
        activity = activity,
        store = MotivationalNotificationStore(
            SharedPreferencesMotivationalStorage(activity.applicationContext),
        ),
        notificationManager = MotivationalNotificationManager(activity.applicationContext),
        permissionHelper = MotivationalNotificationPermissionHelper(activity.applicationContext),
        scheduler = MotivationalNotificationScheduler(activity.applicationContext),
    )

    private data class PendingNavigationTarget(
        val destination: String,
    ) {
        fun toChannelMap(): Map<String, Any?> = mapOf(
            "destination" to destination,
        )
    }

    private var attachedActivity: Activity? = activity
    private var permissionHostOverride: MotivationalPermissionHost? = internalPermissionHost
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
     * Records a motivational notification destination on cold start and strips
     * the consumed extras/action from [intent] to avoid duplicate delivery.
     */
    fun handleLaunchIntent(intent: Intent?): Boolean {
        val target = consumeSupportedDestinationFromIntent(intent) ?: return false
        synchronized(destinationLock) {
            pendingDestination = target
        }
        return true
    }

    /**
     * Handles warm-start motivational notification taps arriving via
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
            METHOD_GET_STATE -> handleGetState(call, result)
            METHOD_SAVE_SETTINGS -> handleSaveSettings(call, result)
            METHOD_REQUEST_PERMISSION -> handleRequestPermission(result)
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
        val ownerUserId = MotivationIdentifiers.normalizeOwnerUuid(
            args?.get(ARG_OWNER_USER_ID) as? String,
        )
        if (ownerUserId == null) {
            replyError(result, ERROR_INVALID_OWNER, "ownerUserId must be a valid UUID.")
            return
        }

        MotivationalNotificationStore.withExecutionLock {
            val previousState = store.readActiveState()
            if (!previousState.isSchemaSupported) {
                replyError(
                    result,
                    ERROR_STORAGE_ERROR,
                    "Unsupported motivational notification store schema.",
                )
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
                    message = "Unable to activate motivational notification owner (${activateResult.status.id}).",
                    details = mapOf("storeStatus" to activateResult.status.id),
                )
                return@withExecutionLock
            }

            val settings = activateResult.value.settings
            if (settings == null || !settings.enabled) {
                scheduler.cancelPendingAlarm()
                notificationManager.cancel()
                result.success(
                    buildStateMap(
                        scheduleStatusOverride = MotivationalScheduleSyncStatus.CANCELLED.id,
                    ),
                )
                return@withExecutionLock
            }

            notificationManager.ensureChannel()
            val syncResult = scheduler.syncSchedule(
                nowEpochMs = clockMs(),
                timeZone = timeZoneProvider(),
                forceReschedule = ownerChanged,
                random = randomProvider(),
            )
            if (syncResult.status == MotivationalScheduleSyncStatus.SCHEDULE_FAILED) {
                replyError(
                    result = result,
                    code = ERROR_SCHEDULING_FAILED,
                    message = "Unable to schedule motivational notification alarm.",
                    details = buildStateMap(syncResult = syncResult),
                )
                return@withExecutionLock
            }
            result.success(buildStateMap(syncResult = syncResult))
        }
    }

    private fun handleSignOut(result: MethodChannel.Result) {
        MotivationalNotificationStore.withExecutionLock {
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
                    message = "Unable to clear active motivational notification owner (${signOutResult.status.id}).",
                    details = mapOf("storeStatus" to signOutResult.status.id),
                )
                return@withExecutionLock
            }
            result.success(
                buildStateMap(
                    scheduleStatusOverride = MotivationalScheduleSyncStatus.CANCELLED.id,
                ),
            )
        }
    }

    private fun handleGetState(call: MethodCall, result: MethodChannel.Result) {
        val args = call.arguments
        var requestedOwner: String? = null
        if (args != null) {
            val map = args as? Map<*, *>
            if (map == null) {
                replyError(result, ERROR_INVALID_ARGUMENTS, "Expected a map or null arguments.")
                return
            }
            if (map.containsKey(ARG_OWNER_USER_ID) && map[ARG_OWNER_USER_ID] != null) {
                requestedOwner = MotivationIdentifiers.normalizeOwnerUuid(
                    map[ARG_OWNER_USER_ID] as? String,
                )
                if (requestedOwner == null) {
                    replyError(result, ERROR_INVALID_OWNER, "ownerUserId must be a valid UUID.")
                    return
                }
            }
        }

        MotivationalNotificationStore.withExecutionLock {
            val activeState = store.readActiveState()
            if (!activeState.isSchemaSupported) {
                replyError(
                    result,
                    ERROR_STORAGE_ERROR,
                    "Unsupported motivational notification store schema.",
                )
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
            replyError(
                result,
                ERROR_INVALID_ARGUMENTS,
                "Expected a map containing motivational notification settings.",
            )
            return
        }

        val ownerUserId = MotivationIdentifiers.normalizeOwnerUuid(
            args[ARG_OWNER_USER_ID] as? String,
        )
        if (ownerUserId == null) {
            replyError(result, ERROR_INVALID_OWNER, "ownerUserId must be a valid UUID.")
            return
        }

        val enabled = args[ARG_ENABLED] as? Boolean
        val startMinute = asInt(args[ARG_START_MINUTE_OF_DAY])
        val endMinute = asInt(args[ARG_END_MINUTE_OF_DAY])
        val notificationsPerDay = asInt(args[ARG_NOTIFICATIONS_PER_DAY])
        val minSpacing = asInt(args[ARG_MIN_SPACING_MINUTES])
            ?: MotivationalNotificationSettings.DEFAULT_MIN_SPACING_MINUTES

        if (
            enabled == null ||
            startMinute == null ||
            endMinute == null ||
            notificationsPerDay == null
        ) {
            replyError(
                result,
                ERROR_INVALID_ARGUMENTS,
                "Missing or malformed motivational notification setting fields.",
            )
            return
        }

        MotivationalNotificationStore.withExecutionLock {
            val activeState = store.readActiveState()
            if (!activeState.isSchemaSupported) {
                replyError(
                    result,
                    ERROR_STORAGE_ERROR,
                    "Unsupported motivational notification store schema.",
                )
                return@withExecutionLock
            }
            if (activeState.activeOwnerUserId != null && activeState.activeOwnerUserId != ownerUserId) {
                replyError(
                    result = result,
                    code = ERROR_OWNER_MISMATCH,
                    message = "Cannot overwrite motivational notification settings for an inactive owner.",
                )
                return@withExecutionLock
            }

            val existing = if (
                activeState.activeOwnerUserId == ownerUserId && activeState.settings != null
            ) {
                activeState.settings
            } else {
                store.readOwnerSettings(ownerUserId).value ?: MotivationalNotificationSettings()
            }

            val candidate = MotivationalNotificationSettings(
                enabled = enabled,
                startMinuteOfDay = startMinute,
                endMinuteOfDay = endMinute,
                notificationsPerDay = notificationsPerDay,
                minSpacingMinutes = minSpacing,
                scheduleRevision = existing.scheduleRevision + 1L,
            )
            val validation = candidate.validate()
            if (!validation.isValid) {
                replyError(
                    result = result,
                    code = ERROR_INVALID_SETTINGS,
                    message = "Invalid motivational notification settings.",
                    details = mapOf("validationErrors" to validation.errors.map { it.id }),
                )
                return@withExecutionLock
            }

            val saveResult = store.saveOwnerSettings(ownerUserId, candidate)
            if (!saveResult.succeeded) {
                replyError(
                    result = result,
                    code = mapStoreErrorCode(saveResult.status),
                    message = "Unable to persist motivational notification settings (${saveResult.status.id}).",
                    details = mapOf("storeStatus" to saveResult.status.id),
                )
                return@withExecutionLock
            }

            if (!enabled) {
                scheduler.cancelPendingAlarm()
                notificationManager.cancel()
                result.success(
                    buildStateMap(
                        scheduleStatusOverride = MotivationalScheduleSyncStatus.CANCELLED.id,
                    ),
                )
                return@withExecutionLock
            }

            notificationManager.ensureChannel()
            val syncResult = scheduler.syncSchedule(
                nowEpochMs = clockMs(),
                timeZone = timeZoneProvider(),
                forceReschedule = true,
                random = randomProvider(),
            )
            if (syncResult.status == MotivationalScheduleSyncStatus.SCHEDULE_FAILED) {
                replyError(
                    result = result,
                    code = ERROR_SCHEDULING_FAILED,
                    message = "Unable to schedule motivational notification alarm.",
                    details = buildStateMap(syncResult = syncResult),
                )
                return@withExecutionLock
            }
            result.success(buildStateMap(syncResult = syncResult))
        }
    }

    private fun buildStateMap(
        scheduleStatusOverride: String? = null,
        syncResult: MotivationalScheduleSyncResult? = null,
    ): Map<String, Any?> {
        val permission = currentPermissionSnapshot().toChannelMap()
        val nowMs = clockMs()
        val timeZone = timeZoneProvider()

        val (activeState, hasPendingAlarm) = MotivationalNotificationStore.withExecutionLock {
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
            MotivationalNotificationPlanner.plan(
                MotivationalNotificationPlanInput(
                    activeOwnerUserId = ownerId,
                    settings = settings,
                    nowEpochMs = nowMs,
                    timeZone = timeZone,
                    persistedDailySlots = runtime.dailySlots,
                    lastFiredSlotEpochMs = runtime.lastFiredSlotEpochMs,
                    lastFiredDateKey = runtime.lastFiredDateKey,
                    random = randomProvider(),
                ),
            )
        } else {
            null
        }

        val scheduleStatus = scheduleStatusOverride ?: syncResult?.status?.id ?: when {
            plan == null || !plan.shouldScheduleAlarm ->
                MotivationalScheduleSyncStatus.CANCELLED.id
            hasPendingAlarm && runtime.nextPlannedTriggerEpochMs != null ->
                MotivationalScheduleSyncStatus.SCHEDULED.id
            else -> MotivationalScheduleSyncStatus.CANCELLED.id
        }

        val settingsMap = settings?.let { current ->
            mapOf(
                "enabled" to current.enabled,
                "startMinuteOfDay" to current.startMinuteOfDay,
                "endMinuteOfDay" to current.endMinuteOfDay,
                "notificationsPerDay" to current.notificationsPerDay,
                "minSpacingMinutes" to current.minSpacingMinutes,
                "effectiveMaxNotificationsPerDay" to current.effectiveMaxNotificationsPerDay(),
                "scheduleRevision" to current.scheduleRevision,
            )
        }

        val runtimeMap = mapOf(
            "lastFiredDateKey" to runtime.lastFiredDateKey,
            "lastFiredSlotEpochMs" to runtime.lastFiredSlotEpochMs,
            "nextPlannedTriggerEpochMs" to runtime.nextPlannedTriggerEpochMs,
            "lastScheduledRevision" to runtime.lastScheduledRevision,
            "dailySlotsDateKey" to runtime.dailySlots?.dateKey,
            "dailySlotsEpochMs" to runtime.dailySlots?.slotEpochMsList,
            "recentMessageIds" to runtime.recentMessageIds,
            "lastDeliveredCategory" to runtime.lastDeliveredCategory?.id,
            "lastDeliveredDateKey" to runtime.lastDeliveredDateKey,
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
        val matchesAction = intent.action == MotivationalNotificationManager.ACTION_OPEN_MOTIVATION
        val rawDestination = intent.getStringExtra(
            MotivationalNotificationManager.EXTRA_MOTIVATION_DESTINATION,
        )?.trim()
        if (!matchesAction && rawDestination == null) {
            return null
        }
        intent.removeExtra(MotivationalNotificationManager.EXTRA_MOTIVATION_DESTINATION)
        if (matchesAction) {
            intent.action = null
        }
        val validDestination = rawDestination?.takeIf {
            it == MotivationalNotificationManager.DESTINATION_MOTIVATION
        } ?: return null
        return PendingNavigationTarget(destination = validDestination)
    }

    private fun currentPermissionSnapshot(): MotivationalNotificationPermissionSnapshot {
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

        val onPermissionSnapshot: (MotivationalNotificationPermissionSnapshot) -> Unit = { snapshot ->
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

    private fun mapStoreErrorCode(status: MotivationalStoreStatus): String = when (status) {
        MotivationalStoreStatus.INVALID_OWNER -> ERROR_INVALID_OWNER
        MotivationalStoreStatus.INVALID_SETTINGS -> ERROR_INVALID_SETTINGS
        MotivationalStoreStatus.INVALID_SLOTS,
        MotivationalStoreStatus.INVALID_DELIVERY,
        -> ERROR_INVALID_SETTINGS
        MotivationalStoreStatus.UNSUPPORTED_SCHEMA,
        MotivationalStoreStatus.WRITE_FAILED,
        MotivationalStoreStatus.OK,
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

        fun completeOnce(snapshot: MotivationalNotificationPermissionSnapshot): Boolean {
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
        const val METHOD_CHANNEL_NAME = MotivationIdentifiers.METHOD_CHANNEL_NAME

        const val METHOD_ACTIVATE_OWNER = "activateOwner"
        const val METHOD_SIGN_OUT = "signOut"
        const val METHOD_GET_STATE = "getState"
        const val METHOD_SAVE_SETTINGS = "saveSettings"
        const val METHOD_REQUEST_PERMISSION = "requestPermission"
        const val METHOD_OPEN_NOTIFICATION_SETTINGS = "openNotificationSettings"
        const val METHOD_CONSUME_PENDING_DESTINATION = "consumePendingDestination"
        const val METHOD_ON_OPEN_DESTINATION = "onOpenDestination"

        const val ARG_OWNER_USER_ID = "ownerUserId"
        const val ARG_ENABLED = "enabled"
        const val ARG_START_MINUTE_OF_DAY = "startMinuteOfDay"
        const val ARG_END_MINUTE_OF_DAY = "endMinuteOfDay"
        const val ARG_NOTIFICATIONS_PER_DAY = "notificationsPerDay"
        const val ARG_MIN_SPACING_MINUTES = "minSpacingMinutes"

        const val ERROR_INVALID_ARGUMENTS = "invalid_arguments"
        const val ERROR_INVALID_OWNER = "invalid_owner"
        const val ERROR_OWNER_MISMATCH = "owner_mismatch"
        const val ERROR_INVALID_SETTINGS = "invalid_settings"
        const val ERROR_SCHEDULING_FAILED = "scheduling_failed"
        const val ERROR_STORAGE_ERROR = "storage_error"
    }
}
