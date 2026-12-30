package com.example.fittrack.steps

import android.app.ForegroundServiceStartNotAllowedException
import android.app.Notification
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.util.Log

/**
 * Outcome returned when dispatching a command intent to [StepTrackingForegroundService].
 */
enum class ServiceDispatchStatus {
    DISPATCHED,
    INVALID_ARGUMENT,
    START_NOT_ALLOWED,
    SECURITY_EXCEPTION,
    FAILED,
}

data class ServiceDispatchResult(
    val status: ServiceDispatchStatus,
    val message: String? = null,
)

/**
 * Native Android `health` foreground service for FitTrack background step tracking.
 *
 * Shares [StepTrackingRuntime]'s single [HardwareStepSensorEngine],
 * [StepNotificationManager] (`CHANNEL_ID = "fittrack_step_tracking"`,
 * `NOTIFICATION_ID = 41001`), and [StepPermissionManager] with the foreground
 * Activity channel handlers so only one sensor listener and one notification
 * cache ever exist per process.
 *
 * Important boundaries:
 * - Returns [Service.START_NOT_STICKY] and rejects null-intent restarts.
 *   Post-reboot restoration is initiated explicitly by [StepTrackingBootReceiver]
 *   after checking [StepBootRestoreStore].
 * - Explicit stopping is coordinated through [StepTrackingRuntime.stopBackgroundTracking]
 *   using the registered [runtimeStopper] callback and `Context.stopService()`,
 *   so stopping never requires an illegal background `startService()` call.
 * - Does not claim survival across Android Force Stop or unapproved OEM kills.
 */
class StepTrackingForegroundService : Service() {
    private val mainHandler = Handler(Looper.getMainLooper())
    private val instanceToken = Any()
    private lateinit var runtime: StepTrackingRuntime
    private var isForegroundActive: Boolean = false

    private val runtimeStopper: () -> Unit = {
        val stopAction = Runnable {
            val shouldRemove = !::runtime.isInitialized ||
                runtime.isServiceInstanceActive(instanceToken) ||
                !runtime.isServiceRunning()
            stopForegroundAndRelease(removeNotification = shouldRemove)
            stopSelfSafely(lastStartId = null)
        }
        if (Looper.myLooper() == Looper.getMainLooper()) {
            stopAction.run()
        } else {
            mainHandler.post(stopAction)
        }
    }

    override fun onCreate() {
        super.onCreate()
        runtime = StepTrackingRuntime.getInstance(applicationContext)
        try {
            runtime.notificationManager.ensureChannel()
        } catch (error: RuntimeException) {
            Log.w(TAG, "Unable to ensure step notification channel during onCreate.", error)
        }
        runtime.registerServiceInstance(instanceToken, runtimeStopper)
    }

    override fun onStartCommand(
        intent: Intent?,
        flags: Int,
        startId: Int,
    ): Int {
        if (intent == null) {
            Log.w(TAG, "Received null intent; stopping without starting tracking.")
            if (isForegroundActive && runtime.isServiceInstanceActive(instanceToken)) {
                runtime.stopBackgroundTracking(forceGlobal = true)
                stopForegroundAndRelease(removeNotification = true)
            } else if (!isForegroundActive) {
                stopSelfSafely(startId)
            }
            return START_NOT_STICKY
        }

        when (intent.action) {
            ACTION_START -> handleStartCommand(intent, startId)
            ACTION_UPDATE_NOTIFICATION -> handleUpdateNotificationCommand(intent, startId)
            ACTION_STOP -> handleStopCommand(intent, startId)
            else -> {
                Log.w(TAG, "Ignoring unsupported service action: ${intent.action}")
                if (!isForegroundActive) {
                    stopSelfSafely(startId)
                }
            }
        }
        return START_NOT_STICKY
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onTaskRemoved(rootIntent: Intent?) {
        super.onTaskRemoved(rootIntent)
        // Intentionally do NOT stop the foreground service merely because the
        // user swiped FitTrack from Recent Apps. Note: Android Force Stop and
        // aggressive OEM battery killers can still terminate the process.
        Log.d(TAG, "Task removed from Recents; keeping service state unchanged.")
    }

    override fun onDestroy() {
        if (isForegroundActive) {
            isForegroundActive = false
            try {
                stopForegroundCompat(removeNotification = false)
            } catch (error: RuntimeException) {
                Log.w(TAG, "Unable to detach foreground state during onDestroy.", error)
            }
        }
        if (::runtime.isInitialized) {
            runtime.handleServiceDestroyed(instanceToken)
        }
        super.onDestroy()
    }

    private fun handleStartCommand(intent: Intent, startId: Int) {
        val isBootRestore = intent.getBooleanExtra(EXTRA_RESTORED_FROM_BOOT, false)
        val rawStartGeneration = intent.getLongExtra(EXTRA_START_GENERATION, 0L)
        val startGeneration = rawStartGeneration.takeIf { it > 0L }
        val rawOwner = StepTrackingRuntime.normalizeOwnerId(
            intent.getStringExtra(EXTRA_OWNER_USER_ID),
        )
        val ownerUserId = if (isBootRestore) {
            StepBootRestoreStore.normalizeOwnerUuid(rawOwner)
        } else {
            rawOwner
        }
        if (ownerUserId == null) {
            Log.w(TAG, "Rejected start request: missing or blank ownerUserId.")
            if (!isForegroundActive) {
                runtime.markServiceStartFailed(
                    ownerUserId = null,
                    failureStatus = "invalid_owner",
                    failureMessage = "Missing or invalid ownerUserId.",
                    instanceToken = instanceToken,
                    startGeneration = startGeneration,
                )
                stopSelfSafely(startId)
            }
            return
        }

        if (runtime.shouldIgnoreStaleStart(ownerUserId, startGeneration = startGeneration)) {
            Log.d(TAG, "Ignoring superseded or cancelled start request.")
            if (!isForegroundActive) {
                stopSelfSafely(startId)
            }
            return
        }

        // Never allow a boot-restored intent to replace an active session owned by another user.
        if (isBootRestore) {
            val activeSnapshot = runtime.snapshot()
            if (activeSnapshot.activeOwnerUserId != null &&
                activeSnapshot.activeOwnerUserId != ownerUserId
            ) {
                Log.w(TAG, "Rejected boot-restore start: another owner session is active.")
                runtime.recordBootRestoreOutcome(
                    status = BootRestoreStatus.ERROR,
                    pendingRestore = false,
                    message = "Another owner session is already active.",
                    expectedOwnerUserId = ownerUserId,
                )
                if (!isForegroundActive) {
                    stopSelfSafely(startId)
                }
                return
            }
            val bootRecord = runtime.getBootRestoreRecord()
            if (!bootRecord.isSchemaSupported ||
                bootRecord.authorizedOwnerUserId != ownerUserId
            ) {
                Log.w(TAG, "Rejected boot-restore start: owner is not authorized for restoration.")
                runtime.markServiceStartFailed(
                    ownerUserId = ownerUserId,
                    failureStatus = "invalid_owner",
                    failureMessage = "Owner is not authorized for boot restoration.",
                    instanceToken = instanceToken,
                    startGeneration = startGeneration,
                )
                if (!isForegroundActive) {
                    stopSelfSafely(startId)
                }
                return
            }
            if (!bootRecord.trackingEnabled) {
                Log.w(TAG, "Rejected boot-restore start: tracking disabled in boot store.")
                runtime.markServiceStartFailed(
                    ownerUserId = ownerUserId,
                    failureStatus = "tracking_disabled",
                    failureMessage = "Automatic step tracking is disabled.",
                    instanceToken = instanceToken,
                    startGeneration = startGeneration,
                )
                runtime.recordBootRestoreOutcome(
                    status = BootRestoreStatus.SKIPPED_DISABLED,
                    pendingRestore = false,
                    message = "Automatic step tracking is disabled.",
                    expectedOwnerUserId = ownerUserId,
                )
                if (!isForegroundActive) {
                    stopSelfSafely(startId)
                }
                return
            }
            if (bootRecord.hasPendingPriorDayBlock) {
                Log.w(TAG, "Rejected boot-restore start: prior-day synchronization pending.")
                runtime.markServiceStartFailed(
                    ownerUserId = ownerUserId,
                    failureStatus = "rollover_blocked",
                    failureMessage = "Prior-day step checkpoint synchronization is pending.",
                    instanceToken = instanceToken,
                    startGeneration = startGeneration,
                )
                runtime.recordBootRestoreOutcome(
                    status = BootRestoreStatus.SKIPPED_ROLLOVER_BLOCKED,
                    pendingRestore = false,
                    message = "Prior-day step checkpoint synchronization is pending.",
                    expectedOwnerUserId = ownerUserId,
                )
                if (!isForegroundActive) {
                    stopSelfSafely(startId)
                }
                return
            }
        }

        val trackingEnabled = intent.getBooleanExtra(EXTRA_TRACKING_ENABLED, false)
        if (!trackingEnabled) {
            Log.w(TAG, "Rejected start request: tracking is not enabled.")
            runtime.markServiceStartFailed(
                ownerUserId = ownerUserId,
                failureStatus = "tracking_disabled",
                failureMessage = "Background tracking is disabled.",
                instanceToken = instanceToken,
                startGeneration = startGeneration,
            )
            recordBootFailureIfNeeded(
                isBootRestore = isBootRestore,
                ownerUserId = ownerUserId,
                failureStatus = "tracking_disabled",
                message = "Background tracking is disabled.",
            )
            if (isForegroundActive && runtime.isOwnerActive(ownerUserId)) {
                runtime.stopBackgroundTracking(
                    ownerUserId = ownerUserId,
                    preserveFailureState = true,
                )
                stopForegroundAndRelease(removeNotification = true)
            }
            if (!isForegroundActive) {
                stopSelfSafely(startId)
            }
            return
        }

        if (!runtime.hasSupportedStepSensor()) {
            Log.w(TAG, "Rejected start request: device has no supported step sensor.")
            runtime.markServiceStartFailed(
                ownerUserId = ownerUserId,
                failureStatus = "unsupported",
                failureMessage = "Device has no supported step sensor.",
                instanceToken = instanceToken,
                startGeneration = startGeneration,
            )
            recordBootFailureIfNeeded(
                isBootRestore = isBootRestore,
                ownerUserId = ownerUserId,
                failureStatus = "unsupported",
                message = "Device has no supported step sensor.",
            )
            if (runtime.isOwnerActive(ownerUserId)) {
                runtime.stopBackgroundTracking(
                    ownerUserId = ownerUserId,
                    preserveFailureState = true,
                )
            }
            if (isForegroundActive && runtime.isServiceInstanceActive(instanceToken)) {
                stopForegroundAndRelease(removeNotification = true)
            }
            stopSelfSafely(startId)
            return
        }

        when (runtime.checkPermissionAllowedResult()) {
            StepPermissionManager.PermissionCheckOutcome.ALLOWED -> Unit
            StepPermissionManager.PermissionCheckOutcome.DENIED -> {
                Log.w(TAG, "Rejected start request: ACTIVITY_RECOGNITION is not granted.")
                runtime.markServiceStartFailed(
                    ownerUserId = ownerUserId,
                    failureStatus = "permission_denied",
                    failureMessage = "ACTIVITY_RECOGNITION permission is required.",
                    instanceToken = instanceToken,
                    startGeneration = startGeneration,
                )
                runtime.revokeBootRestoreOnPermissionDenied(
                    ownerUserId = ownerUserId,
                    message = "ACTIVITY_RECOGNITION permission is required.",
                )
                if (runtime.isOwnerActive(ownerUserId)) {
                    runtime.stopBackgroundTracking(
                        ownerUserId = ownerUserId,
                        preserveFailureState = true,
                    )
                }
                if (isForegroundActive && runtime.isServiceInstanceActive(instanceToken)) {
                    stopForegroundAndRelease(removeNotification = true)
                }
                stopSelfSafely(startId)
                return
            }
            StepPermissionManager.PermissionCheckOutcome.ERROR -> {
                Log.w(TAG, "Rejected start request: temporary permission check error.")
                runtime.markServiceStartFailed(
                    ownerUserId = ownerUserId,
                    failureStatus = "error",
                    failureMessage = "Temporary permission check failure.",
                    instanceToken = instanceToken,
                    startGeneration = startGeneration,
                )
                recordBootFailureIfNeeded(
                    isBootRestore = isBootRestore,
                    ownerUserId = ownerUserId,
                    failureStatus = "error",
                    message = "Temporary permission check failure.",
                )
                if (runtime.isOwnerActive(ownerUserId)) {
                    runtime.stopBackgroundTracking(
                        ownerUserId = ownerUserId,
                        preserveFailureState = true,
                    )
                }
                if (isForegroundActive && runtime.isServiceInstanceActive(instanceToken)) {
                    stopForegroundAndRelease(removeNotification = true)
                }
                stopSelfSafely(startId)
                return
            }
        }

        val requestedContent = if (isBootRestore) {
            null
        } else {
            StepTrackingRuntime.sanitizeNotificationContent(
                title = intent.getStringExtra(EXTRA_NOTIFICATION_TITLE),
                body = intent.getStringExtra(EXTRA_NOTIFICATION_BODY),
                displaySnapshot = readDisplaySnapshotExtra(intent),
            )
        }

        // Duplicate start for the already-active owner: keep foreground service
        // running, ensure shared sensor ownership, verify readiness, and restore
        // notification if it was dismissed on Android 14+.
        if (isForegroundActive &&
            runtime.isServiceInstanceActive(instanceToken) &&
            runtime.isOwnerActive(ownerUserId)
        ) {
            val sensorResult = runtime.acquireBackgroundSensorOwnership(ownerUserId)
            if (!sensorResult.started) {
                handleStartFailure(
                    ownerUserId = ownerUserId,
                    startId = startId,
                    failureStatus = "registration_failed",
                    message = "Unable to maintain sensor ownership (${sensorResult.status.id}).",
                    error = IllegalStateException(sensorResult.status.id),
                    isBootRestore = isBootRestore,
                )
                return
            }
            if (!runtime.markServiceReady(instanceToken, ownerUserId)) {
                handleStartFailure(
                    ownerUserId = ownerUserId,
                    startId = startId,
                    failureStatus = "registration_failed",
                    message = "Unable to confirm active background service readiness.",
                    error = IllegalStateException("readiness_rejected"),
                    isBootRestore = isBootRestore,
                )
                return
            }
            val content = runtime.resolvePromotionNotificationContent(
                ownerUserId = ownerUserId,
                requestedContent = requestedContent,
                isBootRestore = isBootRestore,
            )
            updateSharedNotificationSafely(content, restoreIfDismissed = true)
            if (isBootRestore) {
                runtime.recordBootRestoreOutcome(
                    status = BootRestoreStatus.ALREADY_RUNNING,
                    pendingRestore = false,
                    message = "Background tracking service is already ready.",
                    expectedOwnerUserId = ownerUserId,
                )
            }
            return
        }

        if (!runtime.markServiceStarting(
                instanceToken = instanceToken,
                ownerUserId = ownerUserId,
                startGeneration = startGeneration,
            )
        ) {
            Log.d(TAG, "Ignoring start request: service instance, disable, or owner superseded it.")
            if (!isForegroundActive) {
                stopSelfSafely(startId)
            }
            return
        }

        val initialContent = if (isBootRestore) {
            // Never display yesterday's step count or fabricate zero after a reboot.
            StepTrackingRuntime.defaultNotificationContent()
        } else {
            requestedContent
        }

        val activated = runtime.activateBackgroundSession(
            ownerUserId = ownerUserId,
            trackingEnabled = true,
            initialNotification = initialContent,
            instanceToken = instanceToken,
            startGeneration = startGeneration,
        )
        if (!activated) {
            Log.w(TAG, "Rejected start request: unable to activate runtime session.")
            runtime.markServiceStartFailed(
                ownerUserId = ownerUserId,
                failureStatus = "registration_failed",
                failureMessage = "Unable to activate background tracking session.",
                instanceToken = instanceToken,
                startGeneration = startGeneration,
            )
            recordBootFailureIfNeeded(
                isBootRestore = isBootRestore,
                ownerUserId = ownerUserId,
                failureStatus = "registration_failed",
                message = "Unable to activate background tracking session.",
            )
            if (!isForegroundActive) {
                stopSelfSafely(startId)
            }
            return
        }

        val content = runtime.resolvePromotionNotificationContent(
            ownerUserId = ownerUserId,
            requestedContent = requestedContent,
            isBootRestore = isBootRestore,
        )

        try {
            // Promote to foreground BEFORE returning or stopping so Android O+
            // never raises ForegroundServiceDidNotStartInTimeException.
            // Android permits startForeground() even when POST_NOTIFICATIONS is denied.
            val notification = runtime.notificationManager.buildNotification(
                title = content.title,
                body = content.body,
                displaySnapshot = content.displaySnapshot,
            )
            promoteToForeground(notification)
            runtime.notificationManager.markRendered(
                title = content.title,
                body = content.body,
                displaySnapshot = content.displaySnapshot,
            )
            isForegroundActive = true

            val sensorResult = runtime.acquireBackgroundSensorOwnership(ownerUserId)
            if (!sensorResult.started) {
                handleStartFailure(
                    ownerUserId = ownerUserId,
                    startId = startId,
                    failureStatus = "registration_failed",
                    message = "Failed to acquire shared sensor engine (${sensorResult.status.id}).",
                    error = IllegalStateException(sensorResult.status.id),
                    isBootRestore = isBootRestore,
                    startGeneration = startGeneration,
                )
                return
            }

            if (!runtime.markServiceReady(instanceToken, ownerUserId)) {
                handleStartFailure(
                    ownerUserId = ownerUserId,
                    startId = startId,
                    failureStatus = "registration_failed",
                    message = "Service could not confirm ready state for owner.",
                    error = IllegalStateException("readiness_rejected"),
                    isBootRestore = isBootRestore,
                    startGeneration = startGeneration,
                )
                return
            }

            if (isBootRestore) {
                runtime.recordBootRestoreOutcome(
                    status = BootRestoreStatus.STARTED,
                    pendingRestore = false,
                    message = "Background tracking service restored after boot.",
                    expectedOwnerUserId = ownerUserId,
                )
            }
        } catch (error: SecurityException) {
            handleStartFailure(
                ownerUserId = ownerUserId,
                startId = startId,
                failureStatus = "security_exception",
                message = "SecurityException starting foreground service.",
                error = error,
                isBootRestore = isBootRestore,
                startGeneration = startGeneration,
            )
        } catch (error: IllegalStateException) {
            val isNotAllowed = isForegroundServiceStartNotAllowed(error)
            val label = if (isNotAllowed) {
                "ForegroundServiceStartNotAllowedException starting health foreground service."
            } else {
                "IllegalStateException starting foreground service."
            }
            handleStartFailure(
                ownerUserId = ownerUserId,
                startId = startId,
                failureStatus = if (isNotAllowed) "start_not_allowed" else "error",
                message = label,
                error = error,
                isBootRestore = isBootRestore,
                startGeneration = startGeneration,
            )
        } catch (error: RuntimeException) {
            handleStartFailure(
                ownerUserId = ownerUserId,
                startId = startId,
                failureStatus = "error",
                message = "Unexpected failure starting foreground service.",
                error = error,
                isBootRestore = isBootRestore,
                startGeneration = startGeneration,
            )
        }
    }

    private fun handleUpdateNotificationCommand(intent: Intent, startId: Int) {
        if (!isForegroundActive ||
            !runtime.isServiceInstanceActive(instanceToken) ||
            !runtime.hasActiveOwnerSession()
        ) {
            Log.d(TAG, "Ignoring notification update because foreground service is inactive.")
            if (!isForegroundActive) {
                stopSelfSafely(startId)
            }
            return
        }

        val ownerUserId = StepTrackingRuntime.normalizeOwnerId(
            intent.getStringExtra(EXTRA_OWNER_USER_ID),
        )
        val result = runtime.updateBackgroundNotification(
            ownerUserId = ownerUserId,
            title = intent.getStringExtra(EXTRA_NOTIFICATION_TITLE),
            body = intent.getStringExtra(EXTRA_NOTIFICATION_BODY),
            displaySnapshot = readDisplaySnapshotExtra(intent),
        )
        if (result.status != BackgroundNotificationUpdateStatus.OK) {
            Log.w(TAG, "Rejected notification update: ${result.status.id}")
        }
    }

    private fun handleStopCommand(intent: Intent, startId: Int) {
        val ownerUserId = StepTrackingRuntime.normalizeOwnerId(
            intent.getStringExtra(EXTRA_OWNER_USER_ID),
        )
        val forceStop = intent.getBooleanExtra(EXTRA_FORCE_STOP, false)
        val result = runtime.stopBackgroundTracking(
            ownerUserId = ownerUserId,
            forceGlobal = forceStop,
        )
        when (result.status) {
            StopOwnerResult.OWNER_MISMATCH,
            StopOwnerResult.INVALID_OWNER,
            -> {
                Log.w(TAG, "Ignoring stop request: ${result.status.id}")
            }
            StopOwnerResult.STOPPED,
            StopOwnerResult.NOT_ACTIVE,
            -> {
                val shouldRemove = runtime.isServiceInstanceActive(instanceToken) ||
                    !runtime.isServiceRunning()
                stopForegroundAndRelease(removeNotification = shouldRemove)
                stopSelfSafely(startId)
            }
        }
    }

    private fun promoteToForeground(notification: Notification) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(
                StepNotificationManager.NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_HEALTH,
            )
        } else {
            startForeground(
                StepNotificationManager.NOTIFICATION_ID,
                notification,
            )
        }
    }

    private fun updateSharedNotificationSafely(
        content: StepNotificationContent,
        restoreIfDismissed: Boolean = false,
    ) {
        try {
            runtime.notificationManager.showOrUpdate(
                title = content.title,
                body = content.body,
                displaySnapshot = content.displaySnapshot,
                restoreIfDismissed = restoreIfDismissed,
            )
        } catch (error: SecurityException) {
            Log.w(TAG, "Notification permission denied while updating foreground notification.", error)
        } catch (error: RuntimeException) {
            Log.w(TAG, "Unable to update foreground notification.", error)
        }
    }

    private fun handleStartFailure(
        ownerUserId: String,
        startId: Int,
        failureStatus: String,
        message: String,
        error: Throwable,
        isBootRestore: Boolean = false,
        startGeneration: Long? = null,
    ) {
        Log.e(TAG, message, error)
        runtime.markServiceStartFailed(
            ownerUserId = ownerUserId,
            failureStatus = failureStatus,
            failureMessage = message,
            instanceToken = instanceToken,
            startGeneration = startGeneration,
        )
        recordBootFailureIfNeeded(
            isBootRestore = isBootRestore,
            ownerUserId = ownerUserId,
            failureStatus = failureStatus,
            message = message,
        )
        runtime.stopBackgroundTracking(
            ownerUserId = ownerUserId,
            preserveFailureState = true,
        )
        val shouldRemove = runtime.isServiceInstanceActive(instanceToken) ||
            !runtime.isServiceRunning()
        stopForegroundAndRelease(removeNotification = shouldRemove)
        stopSelfSafely(startId)
    }

    private fun recordBootFailureIfNeeded(
        isBootRestore: Boolean,
        ownerUserId: String,
        failureStatus: String,
        message: String,
    ) {
        if (!isBootRestore) {
            return
        }
        val (bootStatus, pendingRetry) = when (failureStatus) {
            "start_not_allowed" -> BootRestoreStatus.START_NOT_ALLOWED to true
            "permission_denied" -> BootRestoreStatus.PERMISSION_DENIED to false
            "unsupported" -> BootRestoreStatus.SENSOR_UNAVAILABLE to false
            "tracking_disabled" -> BootRestoreStatus.SKIPPED_DISABLED to false
            "rollover_blocked" -> BootRestoreStatus.SKIPPED_ROLLOVER_BLOCKED to false
            "security_exception" -> {
                if (runtime.checkPermissionAllowedResult() ==
                    StepPermissionManager.PermissionCheckOutcome.DENIED
                ) {
                    BootRestoreStatus.PERMISSION_DENIED to false
                } else {
                    BootRestoreStatus.ERROR to true
                }
            }
            else -> BootRestoreStatus.ERROR to true
        }
        if (bootStatus == BootRestoreStatus.PERMISSION_DENIED) {
            runtime.revokeBootRestoreOnPermissionDenied(
                ownerUserId = ownerUserId,
                message = message,
            )
        } else {
            runtime.recordBootRestoreOutcome(
                status = bootStatus,
                pendingRestore = pendingRetry,
                message = message,
                expectedOwnerUserId = ownerUserId,
            )
        }
    }

    private fun stopForegroundAndRelease(removeNotification: Boolean) {
        val shouldRemove = removeNotification &&
            (!::runtime.isInitialized ||
                runtime.isServiceInstanceActive(instanceToken) ||
                !runtime.isServiceRunning())
        if (isForegroundActive) {
            isForegroundActive = false
            try {
                stopForegroundCompat(removeNotification = shouldRemove)
            } catch (error: RuntimeException) {
                Log.w(TAG, "Unable to stop foreground state.", error)
            }
        }
        if (shouldRemove && ::runtime.isInitialized) {
            try {
                runtime.notificationManager.cancel()
            } catch (error: RuntimeException) {
                Log.w(TAG, "Unable to cancel ongoing step notification.", error)
            }
        }
        if (::runtime.isInitialized) {
            runtime.markServiceRunning(false, instanceToken = instanceToken)
        }
    }

    private fun stopForegroundCompat(removeNotification: Boolean) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            val mode = if (removeNotification) {
                STOP_FOREGROUND_REMOVE
            } else {
                STOP_FOREGROUND_DETACH
            }
            stopForeground(mode)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(removeNotification)
        }
    }

    private fun stopSelfSafely(lastStartId: Int?) {
        try {
            if (lastStartId != null) {
                stopSelf(lastStartId)
            } else {
                stopSelf()
            }
        } catch (error: RuntimeException) {
            Log.w(TAG, "Unable to stop service cleanly.", error)
        }
    }

    companion object {
        private const val TAG = "StepTrackingFGS"

        const val ACTION_START = "com.example.fittrack.steps.action.START_BACKGROUND_TRACKING"
        const val ACTION_STOP = "com.example.fittrack.steps.action.STOP_BACKGROUND_TRACKING"
        const val ACTION_UPDATE_NOTIFICATION =
            "com.example.fittrack.steps.action.UPDATE_BACKGROUND_NOTIFICATION"

        const val EXTRA_OWNER_USER_ID = "extra_owner_user_id"
        const val EXTRA_TRACKING_ENABLED = "extra_tracking_enabled"
        const val EXTRA_FORCE_STOP = "extra_force_stop"
        const val EXTRA_NOTIFICATION_TITLE = "extra_notification_title"
        const val EXTRA_NOTIFICATION_BODY = "extra_notification_body"
        const val EXTRA_RESTORED_FROM_BOOT = "extra_restored_from_boot"
        const val EXTRA_START_GENERATION = "extra_start_generation"
        const val EXTRA_SNAPSHOT_PRESENT = "extra_snapshot_present"
        const val EXTRA_SNAPSHOT_STEP_COUNT = "extra_snapshot_step_count"
        const val EXTRA_SNAPSHOT_DISTANCE_TEXT = "extra_snapshot_distance_text"
        const val EXTRA_SNAPSHOT_CALORIES_TEXT = "extra_snapshot_calories_text"
        const val EXTRA_SNAPSHOT_MEASUREMENT_UNIT = "extra_snapshot_measurement_unit"
        const val EXTRA_SNAPSHOT_DAILY_GOAL = "extra_snapshot_daily_goal"

        internal fun putDisplaySnapshotExtras(
            intent: Intent,
            displaySnapshot: StepNotificationDisplaySnapshot?,
        ) {
            if (displaySnapshot == null) {
                return
            }
            intent.putExtra(EXTRA_SNAPSHOT_PRESENT, true)
            displaySnapshot.stepCount?.let { intent.putExtra(EXTRA_SNAPSHOT_STEP_COUNT, it) }
            displaySnapshot.distanceText?.let { intent.putExtra(EXTRA_SNAPSHOT_DISTANCE_TEXT, it) }
            displaySnapshot.caloriesText?.let { intent.putExtra(EXTRA_SNAPSHOT_CALORIES_TEXT, it) }
            intent.putExtra(EXTRA_SNAPSHOT_MEASUREMENT_UNIT, displaySnapshot.measurementUnit)
            if (!displaySnapshot.noGoalState && displaySnapshot.dailyGoal != null) {
                intent.putExtra(EXTRA_SNAPSHOT_DAILY_GOAL, displaySnapshot.dailyGoal)
            }
        }

        internal fun readDisplaySnapshotExtra(intent: Intent?): StepNotificationDisplaySnapshot? {
            if (intent == null || !intent.getBooleanExtra(EXTRA_SNAPSHOT_PRESENT, false)) {
                return null
            }
            val stepCount = if (intent.hasExtra(EXTRA_SNAPSHOT_STEP_COUNT)) {
                intent.getIntExtra(EXTRA_SNAPSHOT_STEP_COUNT, -1).takeIf { it >= 0 }
            } else {
                null
            }
            val distanceText = intent.getStringExtra(EXTRA_SNAPSHOT_DISTANCE_TEXT)
            val caloriesText = intent.getStringExtra(EXTRA_SNAPSHOT_CALORIES_TEXT)
            val unit = StepMeasurementUnit.fromId(
                intent.getStringExtra(EXTRA_SNAPSHOT_MEASUREMENT_UNIT),
            ) ?: StepMeasurementUnit.METRIC
            val dailyGoal = if (intent.hasExtra(EXTRA_SNAPSHOT_DAILY_GOAL)) {
                intent.getIntExtra(EXTRA_SNAPSHOT_DAILY_GOAL, 0).takeIf { it > 0 }
            } else {
                null
            }
            return StepNotificationDisplaySnapshot.create(
                stepCount = stepCount,
                distanceText = distanceText,
                caloriesText = caloriesText,
                measurementUnit = unit,
                dailyGoal = dailyGoal,
            )
        }

        fun createStartIntent(
            context: Context,
            ownerUserId: String,
            trackingEnabled: Boolean,
            title: String? = null,
            body: String? = null,
            displaySnapshot: StepNotificationDisplaySnapshot? = null,
            restoredFromBoot: Boolean = false,
            startGeneration: Long = 0L,
        ): Intent = Intent(context.applicationContext, StepTrackingForegroundService::class.java).apply {
            action = ACTION_START
            putExtra(EXTRA_OWNER_USER_ID, ownerUserId)
            putExtra(EXTRA_TRACKING_ENABLED, trackingEnabled)
            if (!title.isNullOrBlank()) {
                putExtra(EXTRA_NOTIFICATION_TITLE, title)
            }
            if (!body.isNullOrBlank()) {
                putExtra(EXTRA_NOTIFICATION_BODY, body)
            }
            if (!restoredFromBoot) {
                putDisplaySnapshotExtras(this, displaySnapshot)
            }
            if (restoredFromBoot) {
                putExtra(EXTRA_RESTORED_FROM_BOOT, true)
            }
            if (startGeneration > 0L) {
                putExtra(EXTRA_START_GENERATION, startGeneration)
            }
        }

        fun createStopIntent(
            context: Context,
            ownerUserId: String? = null,
            forceStop: Boolean = false,
        ): Intent = Intent(context.applicationContext, StepTrackingForegroundService::class.java).apply {
            action = ACTION_STOP
            if (!ownerUserId.isNullOrBlank()) {
                putExtra(EXTRA_OWNER_USER_ID, ownerUserId)
            }
            putExtra(EXTRA_FORCE_STOP, forceStop)
        }

        fun createUpdateNotificationIntent(
            context: Context,
            ownerUserId: String? = null,
            title: String,
            body: String,
            displaySnapshot: StepNotificationDisplaySnapshot? = null,
        ): Intent = Intent(context.applicationContext, StepTrackingForegroundService::class.java).apply {
            action = ACTION_UPDATE_NOTIFICATION
            if (!ownerUserId.isNullOrBlank()) {
                putExtra(EXTRA_OWNER_USER_ID, ownerUserId)
            }
            putExtra(EXTRA_NOTIFICATION_TITLE, title)
            putExtra(EXTRA_NOTIFICATION_BODY, body)
            putDisplaySnapshotExtras(this, displaySnapshot)
        }

        /**
         * Dispatches [ACTION_START] via `startForegroundService()` on API 26+.
         * Explicit stops should go through [StepTrackingRuntime.stopBackgroundTracking]
         * rather than relying on `startService()`.
         */
        fun dispatch(
            context: Context,
            intent: Intent,
        ): ServiceDispatchResult {
            val appContext = context.applicationContext
            val action = intent.action
            if (action.isNullOrBlank()) {
                return ServiceDispatchResult(
                    status = ServiceDispatchStatus.INVALID_ARGUMENT,
                    message = "Service intent action must not be blank.",
                )
            }

            return try {
                if (action == ACTION_START && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    appContext.startForegroundService(intent)
                } else {
                    appContext.startService(intent)
                }
                ServiceDispatchResult(status = ServiceDispatchStatus.DISPATCHED)
            } catch (error: SecurityException) {
                Log.e(TAG, "SecurityException dispatching $action.", error)
                ServiceDispatchResult(
                    status = ServiceDispatchStatus.SECURITY_EXCEPTION,
                    message = error.message,
                )
            } catch (error: IllegalStateException) {
                if (isForegroundServiceStartNotAllowed(error)) {
                    Log.e(TAG, "Foreground service start disallowed for $action.", error)
                    ServiceDispatchResult(
                        status = ServiceDispatchStatus.START_NOT_ALLOWED,
                        message = error.message,
                    )
                } else {
                    Log.e(TAG, "IllegalStateException dispatching $action.", error)
                    ServiceDispatchResult(
                        status = ServiceDispatchStatus.FAILED,
                        message = error.message,
                    )
                }
            } catch (error: RuntimeException) {
                Log.e(TAG, "Unexpected error dispatching $action.", error)
                ServiceDispatchResult(
                    status = ServiceDispatchStatus.FAILED,
                    message = error.message,
                )
            }
        }

        private fun isForegroundServiceStartNotAllowed(error: IllegalStateException): Boolean =
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                error is ForegroundServiceStartNotAllowedException
    }
}
