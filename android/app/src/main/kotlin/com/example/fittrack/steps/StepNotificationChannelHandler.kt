package com.example.fittrack.steps

import android.app.Activity
import android.content.Intent
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Flutter MethodChannel bridge for FitTrack's ongoing Android step-count notification.
 *
 * Uses a dedicated channel ([METHOD_CHANNEL_NAME]) kept completely separate from
 * [StepSensorChannelHandler.METHOD_CHANNEL_NAME].
 *
 * Argument & result contracts:
 * - `checkPermission`: no arguments -> returns
 *   `{ status: String, notificationsEnabled: Boolean, runtimePermissionGranted: Boolean, canShowNotification: Boolean }`.
 * - `requestPermission`: no arguments -> returns the same map after resolution.
 * - `showOrUpdate`: requires `{ title: non-blank String, body: non-blank String, displaySnapshot?: Map }` -> returns
 *   `{ shown: Boolean, deduplicated: Boolean, notificationsEnabled: Boolean, permissionStatus: String }`.
 *   Returns error `invalid_arguments` for malformed inputs, `permission_denied` on
 *   [SecurityException], or `notification_error` on unexpected notification failures.
 * - `cancel`: no arguments -> returns `Boolean` (`true` if cancellation was dispatched).
 * - `consumePendingDestination`: no arguments -> returns and clears any one-shot
 *   cold-start notification destination (`"daily_steps"` or `null`).
 */
class StepNotificationChannelHandler(
    private val activity: Activity,
    private val notificationManager: StepNotificationManager =
        StepTrackingRuntime.getInstance(activity.applicationContext).notificationManager,
    private val permissionManager: StepNotificationPermissionManager =
        StepNotificationPermissionManager(activity, notificationManager),
    private val runtime: StepTrackingRuntime =
        StepTrackingRuntime.getInstance(activity.applicationContext),
) : MethodChannel.MethodCallHandler {

    private val mainHandler = Handler(Looper.getMainLooper())
    private val destinationLock = Any()
    private var methodChannel: MethodChannel? = null
    private var pendingDestination: String? = null

    @Volatile
    private var isAttached: Boolean = false

    fun attach(messenger: BinaryMessenger) {
        detach()
        isAttached = true
        runtime.setNotificationChannelAttached(true)
        methodChannel = MethodChannel(messenger, METHOD_CHANNEL_NAME).also {
            it.setMethodCallHandler(this)
        }
    }

    fun detach() {
        isAttached = false
        runtime.setNotificationChannelAttached(false)
        permissionManager.cancelPendingRequest()
        methodChannel?.setMethodCallHandler(null)
        methodChannel = null
    }

    /**
     * Records any one-shot `"Open Daily Steps"` destination on cold start so
     * Flutter's `AppShell` can consume it once mounted via [METHOD_CONSUME_PENDING_DESTINATION].
     */
    fun handleLaunchIntent(intent: Intent?): Boolean {
        val destination = consumeSupportedDestinationFromIntent(intent) ?: return false
        synchronized(destinationLock) {
            pendingDestination = destination
        }
        return true
    }

    /**
     * Handles warm-start notification action intents arriving via `MainActivity.onNewIntent`,
     * dispatching immediately to Flutter when attached and retaining as pending if Dart has not
     * registered its destination handler yet.
     */
    fun handleNewIntent(intent: Intent?): Boolean {
        val destination = consumeSupportedDestinationFromIntent(intent) ?: return false
        synchronized(destinationLock) {
            pendingDestination = destination
        }
        val channel = methodChannel
        if (isAttached && channel != null) {
            mainHandler.post {
                val activeChannel = methodChannel
                if (!isAttached || activeChannel == null) {
                    return@post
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
                            // Keep pendingDestination so cold-start/mount fallback can consume it.
                        }

                        override fun notImplemented() {
                            // Dart handler is not registered yet; keep pendingDestination.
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
    ): Boolean = permissionManager.onRequestPermissionsResult(
        activity = activity,
        requestCode = requestCode,
        permissions = permissions,
        grantResults = grantResults,
    )

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            METHOD_CHECK_PERMISSION -> {
                result.success(permissionManager.checkPermission(activity).toChannelMap())
            }
            METHOD_REQUEST_PERMISSION -> {
                permissionManager.requestPermission(activity) { snapshot ->
                    mainHandler.post {
                        if (isAttached) {
                            result.success(snapshot.toChannelMap())
                        }
                    }
                }
            }
            METHOD_SHOW_OR_UPDATE -> {
                handleShowOrUpdate(call, result)
            }
            METHOD_CANCEL -> {
                handleCancel(result)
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

    private fun consumeSupportedDestinationFromIntent(intent: Intent?): String? {
        if (intent == null) {
            return null
        }
        val matchesAction = intent.action == StepNotificationManager.ACTION_OPEN_DAILY_STEPS
        val rawDestination = intent.getStringExtra(
            StepNotificationManager.EXTRA_NOTIFICATION_DESTINATION,
        )?.trim()
        if (!matchesAction && rawDestination == null) {
            return null
        }
        intent.removeExtra(StepNotificationManager.EXTRA_NOTIFICATION_DESTINATION)
        if (matchesAction) {
            intent.action = null
        }
        return rawDestination?.takeIf {
            it == StepNotificationManager.DESTINATION_DAILY_STEPS
        }
    }

    private fun handleShowOrUpdate(call: MethodCall, result: MethodChannel.Result) {
        val rawArgs = call.arguments
        if (rawArgs !is Map<*, *>) {
            result.error(
                ERROR_INVALID_ARGUMENTS,
                "Expected a map containing non-blank 'title' and 'body' strings.",
                null,
            )
            return
        }

        val title = (rawArgs[ARG_TITLE] as? String)?.trim()
        val body = (rawArgs[ARG_BODY] as? String)?.trim()
        if (title.isNullOrEmpty() || body.isNullOrEmpty()) {
            result.error(
                ERROR_INVALID_ARGUMENTS,
                "Both 'title' and 'body' must be non-blank strings.",
                null,
            )
            return
        }

        val displaySnapshot = StepNotificationDisplaySnapshot.fromChannelMap(
            rawArgs[ARG_DISPLAY_SNAPSHOT],
        )

        val permissionSnapshot = permissionManager.checkPermission(activity)
        if (!permissionSnapshot.canShowNotification) {
            result.success(
                mapOf(
                    "shown" to false,
                    "deduplicated" to false,
                    "notificationsEnabled" to permissionSnapshot.notificationsEnabled,
                    "permissionStatus" to permissionSnapshot.status,
                ),
            )
            return
        }

        try {
            val updateResult = notificationManager.showOrUpdate(
                title = title,
                body = body,
                displaySnapshot = displaySnapshot,
            )
            val accepted = updateResult.posted || updateResult.scheduled
            if ((accepted || updateResult.deduplicated) && updateResult.notificationsEnabled) {
                runtime.syncConfirmedNotificationFromChannel(
                    title = title,
                    body = body,
                    displaySnapshot = displaySnapshot,
                    invalidateProjection = accepted,
                )
            }
            val refreshedStatus = permissionManager.checkPermission(activity).status
            result.success(
                mapOf(
                    "shown" to accepted,
                    "deduplicated" to updateResult.deduplicated,
                    "notificationsEnabled" to updateResult.notificationsEnabled,
                    "permissionStatus" to refreshedStatus,
                ),
            )
        } catch (error: SecurityException) {
            result.error(
                ERROR_PERMISSION_DENIED,
                error.message ?: "Notification permission was denied by Android.",
                null,
            )
        } catch (error: RuntimeException) {
            result.error(
                ERROR_NOTIFICATION_ERROR,
                error.message ?: "Unable to display the step tracking notification.",
                null,
            )
        }
    }

    private fun handleCancel(result: MethodChannel.Result) {
        try {
            result.success(notificationManager.cancel())
        } catch (error: RuntimeException) {
            result.error(
                ERROR_NOTIFICATION_ERROR,
                error.message ?: "Unable to cancel the step tracking notification.",
                null,
            )
        }
    }

    companion object {
        const val METHOD_CHANNEL_NAME = "com.example.fittrack/step_notification"

        const val METHOD_CHECK_PERMISSION = "checkPermission"
        const val METHOD_REQUEST_PERMISSION = "requestPermission"
        const val METHOD_SHOW_OR_UPDATE = "showOrUpdate"
        const val METHOD_CANCEL = "cancel"
        const val METHOD_CONSUME_PENDING_DESTINATION = "consumePendingDestination"
        const val METHOD_ON_OPEN_DESTINATION = "onOpenDestination"

        const val ARG_TITLE = "title"
        const val ARG_BODY = "body"
        const val ARG_DISPLAY_SNAPSHOT = "displaySnapshot"

        const val ERROR_INVALID_ARGUMENTS = "invalid_arguments"
        const val ERROR_PERMISSION_DENIED = "permission_denied"
        const val ERROR_NOTIFICATION_ERROR = "notification_error"
    }
}
