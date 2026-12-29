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
 * - Returns [Service.START_NOT_STICKY] and rejects null-intent restarts (no
 *   persisted native owner store / Point 7 reboot restoration).
 * - Explicit stopping is coordinated through [StepTrackingRuntime.stopBackgroundTracking]
 *   using the registered [runtimeStopper] callback and `Context.stopService()`,
 *   so stopping never requires an illegal background `startService()` call.
 * - Does not claim survival across Android Force Stop or reboots.
 */
class StepTrackingForegroundService : Service() {
    private val mainHandler = Handler(Looper.getMainLooper())
    private lateinit var runtime: StepTrackingRuntime
    private var isForegroundActive: Boolean = false

    private val runtimeStopper: () -> Unit = {
        val stopAction = Runnable {
            stopForegroundAndRelease(removeNotification = true)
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
        runtime.notificationManager.ensureChannel()
        runtime.registerServiceStopper(runtimeStopper)
    }

    override fun onStartCommand(
        intent: Intent?,
        flags: Int,
        startId: Int,
    ): Int {
        if (intent == null) {
            Log.w(TAG, "Received null intent; stopping without starting tracking.")
            stopForegroundAndRelease(removeNotification = true)
            stopSelfSafely(startId)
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
        if (::runtime.isInitialized) {
            runtime.unregisterServiceStopper(runtimeStopper)
        }
        if (isForegroundActive) {
            isForegroundActive = false
            try {
                stopForegroundCompat(removeNotification = false)
            } catch (error: RuntimeException) {
                Log.w(TAG, "Unable to detach foreground state during onDestroy.", error)
            }
        }
        if (::runtime.isInitialized) {
            runtime.markServiceRunning(false)
        }
        super.onDestroy()
    }

    private fun handleStartCommand(intent: Intent, startId: Int) {
        val ownerUserId = StepTrackingRuntime.normalizeOwnerId(
            intent.getStringExtra(EXTRA_OWNER_USER_ID),
        )
        if (ownerUserId == null) {
            Log.w(TAG, "Rejected start request: missing or blank ownerUserId.")
            if (!isForegroundActive) {
                stopSelfSafely(startId)
            }
            return
        }

        val trackingEnabled = intent.getBooleanExtra(EXTRA_TRACKING_ENABLED, false)
        if (!trackingEnabled) {
            Log.w(TAG, "Rejected start request: tracking is not enabled.")
            if (isForegroundActive && runtime.isOwnerActive(ownerUserId)) {
                runtime.stopBackgroundTracking(ownerUserId = ownerUserId)
                stopForegroundAndRelease(removeNotification = true)
            }
            if (!isForegroundActive) {
                stopSelfSafely(startId)
            }
            return
        }

        if (!runtime.hasSupportedStepSensor()) {
            Log.w(TAG, "Rejected start request: device has no supported step sensor.")
            if (runtime.isOwnerActive(ownerUserId)) {
                runtime.stopBackgroundTracking(ownerUserId = ownerUserId)
            }
            stopForegroundAndRelease(removeNotification = true)
            stopSelfSafely(startId)
            return
        }

        if (!runtime.isPermissionAllowed()) {
            Log.w(TAG, "Rejected start request: ACTIVITY_RECOGNITION is not granted.")
            if (runtime.isOwnerActive(ownerUserId)) {
                runtime.stopBackgroundTracking(ownerUserId = ownerUserId)
            }
            stopForegroundAndRelease(removeNotification = true)
            stopSelfSafely(startId)
            return
        }

        val requestedContent = StepTrackingRuntime.sanitizeNotificationContent(
            title = intent.getStringExtra(EXTRA_NOTIFICATION_TITLE),
            body = intent.getStringExtra(EXTRA_NOTIFICATION_BODY),
        )

        // Duplicate start for the already-active owner: keep foreground service
        // running, ensure shared sensor ownership, and refresh notification text.
        if (isForegroundActive && runtime.isOwnerActive(ownerUserId)) {
            val sensorResult = runtime.acquireBackgroundSensorOwnership(ownerUserId)
            if (!sensorResult.started) {
                handleStartFailure(
                    ownerUserId = ownerUserId,
                    startId = startId,
                    message = "Unable to maintain sensor ownership (${sensorResult.status.id}).",
                    error = IllegalStateException(sensorResult.status.id),
                )
                return
            }
            if (requestedContent != null) {
                val updated = runtime.updateConfirmedNotification(
                    ownerUserId = ownerUserId,
                    title = requestedContent.title,
                    body = requestedContent.body,
                )
                if (updated != null) {
                    updateSharedNotificationSafely(updated)
                }
            }
            return
        }

        val activated = runtime.activateBackgroundSession(
            ownerUserId = ownerUserId,
            trackingEnabled = true,
            initialNotification = requestedContent,
        )
        if (!activated) {
            Log.w(TAG, "Rejected start request: unable to activate runtime session.")
            if (!isForegroundActive) {
                stopSelfSafely(startId)
            }
            return
        }

        val content = runtime.resolveNotificationContent(
            overrideTitle = requestedContent?.title,
            overrideBody = requestedContent?.body,
        )
        runtime.updateConfirmedNotification(
            ownerUserId = ownerUserId,
            title = content.title,
            body = content.body,
        )

        try {
            // Promote to foreground BEFORE returning or stopping so Android O+
            // never raises ForegroundServiceDidNotStartInTimeException.
            // Android permits startForeground() even when POST_NOTIFICATIONS is denied.
            val notification = runtime.notificationManager.buildNotification(
                title = content.title,
                body = content.body,
            )
            promoteToForeground(notification)
            runtime.notificationManager.markRendered(
                title = content.title,
                body = content.body,
            )
            isForegroundActive = true
            runtime.markServiceRunning(true)

            val sensorResult = runtime.acquireBackgroundSensorOwnership(ownerUserId)
            if (!sensorResult.started) {
                handleStartFailure(
                    ownerUserId = ownerUserId,
                    startId = startId,
                    message = "Failed to acquire shared sensor engine (${sensorResult.status.id}).",
                    error = IllegalStateException(sensorResult.status.id),
                )
            }
        } catch (error: SecurityException) {
            handleStartFailure(ownerUserId, startId, "SecurityException starting foreground service.", error)
        } catch (error: IllegalStateException) {
            val label = if (isForegroundServiceStartNotAllowed(error)) {
                "ForegroundServiceStartNotAllowedException starting health foreground service."
            } else {
                "IllegalStateException starting foreground service."
            }
            handleStartFailure(ownerUserId, startId, label, error)
        } catch (error: RuntimeException) {
            handleStartFailure(ownerUserId, startId, "Unexpected failure starting foreground service.", error)
        }
    }

    private fun handleUpdateNotificationCommand(intent: Intent, startId: Int) {
        if (!isForegroundActive || !runtime.hasActiveOwnerSession()) {
            Log.d(TAG, "Ignoring notification update because foreground service is inactive.")
            stopSelfSafely(startId)
            return
        }

        val ownerUserId = StepTrackingRuntime.normalizeOwnerId(
            intent.getStringExtra(EXTRA_OWNER_USER_ID),
        )
        val result = runtime.updateBackgroundNotification(
            ownerUserId = ownerUserId,
            title = intent.getStringExtra(EXTRA_NOTIFICATION_TITLE),
            body = intent.getStringExtra(EXTRA_NOTIFICATION_BODY),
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
                stopForegroundAndRelease(removeNotification = true)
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

    private fun updateSharedNotificationSafely(content: StepNotificationContent) {
        try {
            runtime.notificationManager.showOrUpdate(
                title = content.title,
                body = content.body,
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
        message: String,
        error: Throwable,
    ) {
        Log.e(TAG, message, error)
        runtime.stopBackgroundTracking(ownerUserId = ownerUserId)
        stopForegroundAndRelease(removeNotification = true)
        stopSelfSafely(startId)
    }

    private fun stopForegroundAndRelease(removeNotification: Boolean) {
        if (isForegroundActive) {
            isForegroundActive = false
            try {
                stopForegroundCompat(removeNotification = removeNotification)
            } catch (error: RuntimeException) {
                Log.w(TAG, "Unable to stop foreground state.", error)
            }
        }
        if (removeNotification && ::runtime.isInitialized) {
            try {
                runtime.notificationManager.cancel()
            } catch (error: RuntimeException) {
                Log.w(TAG, "Unable to cancel ongoing step notification.", error)
            }
        }
        if (::runtime.isInitialized) {
            runtime.markServiceRunning(false)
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

        fun createStartIntent(
            context: Context,
            ownerUserId: String,
            trackingEnabled: Boolean,
            title: String? = null,
            body: String? = null,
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
        ): Intent = Intent(context.applicationContext, StepTrackingForegroundService::class.java).apply {
            action = ACTION_UPDATE_NOTIFICATION
            if (!ownerUserId.isNullOrBlank()) {
                putExtra(EXTRA_OWNER_USER_ID, ownerUserId)
            }
            putExtra(EXTRA_NOTIFICATION_TITLE, title)
            putExtra(EXTRA_NOTIFICATION_BODY, body)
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
