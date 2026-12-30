package com.example.fittrack.steps

import android.app.Activity
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Flutter MethodChannel and EventChannel bridge over the single process-wide
 * [StepTrackingRuntime] shared with [StepTrackingForegroundService].
 *
 * Channel detachment (`detach()` / `onCancel()`) disconnects the Dart `EventSink`
 * without stopping a background-service-owned sensor listener.
 */
class StepSensorChannelHandler(
    private val activity: Activity,
    private val runtime: StepTrackingRuntime =
        StepTrackingRuntime.getInstance(activity.applicationContext),
) : MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    private val engine: HardwareStepSensorEngine = runtime.sensorEngine
    private val permissionManager: StepPermissionManager = runtime.permissionManager
    private val mainHandler = Handler(Looper.getMainLooper())
    private var methodChannel: MethodChannel? = null
    private var eventChannel: EventChannel? = null

    @Volatile
    private var eventSink: EventChannel.EventSink? = null

    @Volatile
    private var isAttached: Boolean = false

    private val liveReadingDispatcher: (NativeStepReading) -> Unit = { reading ->
        mainHandler.post {
            val sink = eventSink
            if (sink != null && isAttached) {
                sink.success(reading.toChannelMap())
            } else {
                // If EventSink detached while this reading was in flight to the
                // main looper, fall back to the runtime buffer so no reading is lost.
                runtime.bufferReadingIfBackgroundActive(reading)
            }
        }
    }

    fun attach(messenger: BinaryMessenger) {
        detach()
        isAttached = true
        runtime.invalidateDisplayProjection()
        methodChannel = MethodChannel(messenger, METHOD_CHANNEL_NAME).also {
            it.setMethodCallHandler(this)
        }
        eventChannel = EventChannel(messenger, EVENT_CHANNEL_NAME).also {
            it.setStreamHandler(this)
        }
    }

    fun detach() {
        isAttached = false
        eventSink = null
        runtime.handleChannelDetachedOrCancelled()
        permissionManager.cancelPendingRequest()
        methodChannel?.setMethodCallHandler(null)
        methodChannel = null
        eventChannel?.setStreamHandler(null)
        eventChannel = null
    }

    /**
     * Re-verifies permission state when the hosting activity resumes (e.g., after
     * returning from Android App Settings) and stops active foreground OR
     * background tracking if ACTIVITY_RECOGNITION was revoked.
     */
    fun onActivityResumed() {
        runtime.stopIfPermissionRevoked()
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
            METHOD_GET_CAPABILITIES -> {
                result.success(engine.getCapabilities().toChannelMap())
            }
            METHOD_CHECK_PERMISSION -> {
                val status = permissionManager.checkPermission(activity)
                result.success(mapOf("status" to status))
            }
            METHOD_REQUEST_PERMISSION -> {
                permissionManager.requestPermission(activity) { status ->
                    mainHandler.post {
                        if (isAttached) {
                            result.success(mapOf("status" to status))
                        }
                    }
                }
            }
            METHOD_OPEN_APP_SETTINGS -> {
                result.success(permissionManager.openAppSettings(activity))
            }
            METHOD_START_LISTENING -> {
                handleStartListening(result)
            }
            METHOD_STOP_LISTENING -> {
                runtime.stopForegroundListening()
                result.success(true)
            }
            METHOD_START_BACKGROUND_TRACKING -> {
                handleStartBackgroundTracking(call, result)
            }
            METHOD_STOP_BACKGROUND_TRACKING -> {
                handleStopBackgroundTracking(call, result)
            }
            METHOD_GET_BACKGROUND_TRACKING_STATE -> {
                result.success(runtime.snapshot().toChannelMap())
            }
            METHOD_DRAIN_BUFFERED_READINGS -> {
                handleDrainBufferedReadings(call, result)
            }
            METHOD_ACKNOWLEDGE_BUFFERED_READINGS -> {
                handleAcknowledgeBufferedReadings(call, result)
            }
            METHOD_CLEAR_BACKGROUND_OWNER_STATE -> {
                handleClearBackgroundOwnerState(call, result)
            }
            METHOD_UPDATE_BACKGROUND_NOTIFICATION -> {
                handleUpdateBackgroundNotification(call, result)
            }
            METHOD_SYNC_BOOT_RESTORE_STATE -> {
                handleSyncBootRestoreState(call, result)
            }
            METHOD_CLEAR_BOOT_RESTORE_STATE -> {
                handleClearBootRestoreState(call, result)
            }
            METHOD_SEED_DISPLAY_PROJECTION -> {
                handleSeedDisplayProjection(call, result)
            }
            else -> result.notImplemented()
        }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
        if (events != null) {
            runtime.attachLiveReadingSink(liveReadingDispatcher)
        } else {
            runtime.handleChannelDetachedOrCancelled()
        }
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
        runtime.handleChannelDetachedOrCancelled()
    }

    private fun handleStartListening(result: MethodChannel.Result) {
        val capabilities = engine.getCapabilities()
        if (!capabilities.isSupported) {
            result.success(
                mapOf(
                    "started" to false,
                    "status" to "unsupported",
                    "sensorType" to HardwareStepSensorEngine.SENSOR_TYPE_NONE,
                    "permissionStatus" to permissionManager.checkPermission(activity),
                ),
            )
            return
        }

        val permissionStatus = permissionManager.checkPermission(activity)
        if (!permissionManager.isPermissionAllowed()) {
            val status = if (permissionStatus == StepPermissionManager.STATUS_PERMANENTLY_DENIED) {
                "permission_permanently_denied"
            } else {
                "permission_denied"
            }
            result.success(
                mapOf(
                    "started" to false,
                    "status" to status,
                    "sensorType" to capabilities.preferredSensorType,
                    "permissionStatus" to permissionStatus,
                ),
            )
            return
        }

        val sink = if (eventSink != null && isAttached) liveReadingDispatcher else null
        val startResult = runtime.startForegroundListening(onReading = sink)
        result.success(
            mapOf(
                "started" to startResult.started,
                "status" to startResult.status.id,
                "sensorType" to startResult.activeSensorType,
                "permissionStatus" to permissionStatus,
            ),
        )
    }

    private fun handleStartBackgroundTracking(call: MethodCall, result: MethodChannel.Result) {
        val args = call.arguments as? Map<*, *>
        if (args == null) {
            result.success(
                buildStartBackgroundMap(
                    started = false,
                    status = "invalid_owner",
                    permissionStatus = permissionManager.checkPermission(activity),
                    message = "Expected an argument map containing 'ownerUserId' and 'trackingEnabled'.",
                ),
            )
            return
        }

        val ownerUserId = StepTrackingRuntime.normalizeOwnerId(args[ARG_OWNER_USER_ID] as? String)
        if (ownerUserId == null) {
            result.success(
                buildStartBackgroundMap(
                    started = false,
                    status = "invalid_owner",
                    permissionStatus = permissionManager.checkPermission(activity),
                    message = "ownerUserId must be non-blank.",
                ),
            )
            return
        }

        val trackingEnabled = args[ARG_TRACKING_ENABLED] == true
        if (!trackingEnabled) {
            result.success(
                buildStartBackgroundMap(
                    started = false,
                    status = "tracking_disabled",
                    permissionStatus = permissionManager.checkPermission(activity),
                    message = "Background tracking requires trackingEnabled == true.",
                ),
            )
            return
        }

        val capabilities = engine.getCapabilities()
        val permissionStatus = permissionManager.checkPermission(activity)
        if (!capabilities.isSupported) {
            result.success(
                buildStartBackgroundMap(
                    started = false,
                    status = "unsupported",
                    permissionStatus = permissionStatus,
                    message = "Device has no supported step sensor.",
                ),
            )
            return
        }

        if (!permissionManager.isPermissionAllowed()) {
            val status = if (permissionStatus == StepPermissionManager.STATUS_PERMANENTLY_DENIED) {
                "permission_permanently_denied"
            } else {
                "permission_denied"
            }
            result.success(
                buildStartBackgroundMap(
                    started = false,
                    status = status,
                    permissionStatus = permissionStatus,
                    message = "ACTIVITY_RECOGNITION permission is required.",
                ),
            )
            return
        }

        val title = (args[ARG_TITLE] as? String)?.trim()?.takeIf { it.isNotEmpty() }
        val body = (args[ARG_BODY] as? String)?.trim()?.takeIf { it.isNotEmpty() }
        val displaySnapshot = StepNotificationDisplaySnapshot.fromChannelMap(args[ARG_DISPLAY_SNAPSHOT])

        // Already confirmed ready for this exact owner: keep listening without
        // redundant startForegroundService() calls; update/restore notification if provided.
        val currentSnapshot = runtime.snapshot()
        if (currentSnapshot.isReady &&
            currentSnapshot.activeOwnerUserId == ownerUserId
        ) {
            if (title != null && body != null) {
                runtime.updateBackgroundNotification(
                    ownerUserId = ownerUserId,
                    title = title,
                    body = body,
                    displaySnapshot = displaySnapshot,
                    restoreIfDismissed = true,
                )
            }
            result.success(
                buildStartBackgroundMap(
                    started = true,
                    status = "already_running",
                    permissionStatus = permissionStatus,
                ),
            )
            return
        }

        val startGeneration = runtime.markStartDispatched(ownerUserId)
        val intent = StepTrackingForegroundService.createStartIntent(
            context = activity.applicationContext,
            ownerUserId = ownerUserId,
            trackingEnabled = true,
            title = title,
            body = body,
            displaySnapshot = displaySnapshot,
            startGeneration = startGeneration,
        )
        val dispatchResult = StepTrackingForegroundService.dispatch(
            context = activity.applicationContext,
            intent = intent,
        )
        when (dispatchResult.status) {
            ServiceDispatchStatus.DISPATCHED -> {
                result.success(
                    buildStartBackgroundMap(
                        started = true,
                        status = "started",
                        permissionStatus = permissionStatus,
                    ),
                )
            }
            ServiceDispatchStatus.START_NOT_ALLOWED -> {
                runtime.markServiceStartFailed(
                    ownerUserId = ownerUserId,
                    failureStatus = "start_not_allowed",
                    failureMessage = dispatchResult.message,
                    startGeneration = startGeneration,
                )
                result.success(
                    buildStartBackgroundMap(
                        started = false,
                        status = "start_not_allowed",
                        permissionStatus = permissionStatus,
                        message = dispatchResult.message,
                    ),
                )
            }
            ServiceDispatchStatus.SECURITY_EXCEPTION -> {
                runtime.markServiceStartFailed(
                    ownerUserId = ownerUserId,
                    failureStatus = "security_exception",
                    failureMessage = dispatchResult.message,
                    startGeneration = startGeneration,
                )
                result.success(
                    buildStartBackgroundMap(
                        started = false,
                        status = "security_exception",
                        permissionStatus = permissionStatus,
                        message = dispatchResult.message,
                    ),
                )
            }
            ServiceDispatchStatus.INVALID_ARGUMENT -> {
                runtime.markServiceStartFailed(
                    ownerUserId = ownerUserId,
                    failureStatus = "invalid_owner",
                    failureMessage = dispatchResult.message,
                    startGeneration = startGeneration,
                )
                result.success(
                    buildStartBackgroundMap(
                        started = false,
                        status = "invalid_owner",
                        permissionStatus = permissionStatus,
                        message = dispatchResult.message,
                    ),
                )
            }
            ServiceDispatchStatus.FAILED -> {
                runtime.markServiceStartFailed(
                    ownerUserId = ownerUserId,
                    failureStatus = "error",
                    failureMessage = dispatchResult.message,
                    startGeneration = startGeneration,
                )
                result.success(
                    buildStartBackgroundMap(
                        started = false,
                        status = "error",
                        permissionStatus = permissionStatus,
                        message = dispatchResult.message,
                    ),
                )
            }
        }
    }

    private fun handleStopBackgroundTracking(call: MethodCall, result: MethodChannel.Result) {
        val args = call.arguments as? Map<*, *>
        val ownerUserId = args?.get(ARG_OWNER_USER_ID) as? String
        val forceStop = args?.get(ARG_FORCE_STOP) == true
        val stopResult = runtime.stopBackgroundTracking(
            ownerUserId = ownerUserId,
            forceGlobal = forceStop,
        )
        result.success(stopResult.toChannelMap())
    }

    private fun handleClearBackgroundOwnerState(call: MethodCall, result: MethodChannel.Result) {
        val args = call.arguments as? Map<*, *>
        val ownerUserId = args?.get(ARG_OWNER_USER_ID) as? String
        val forceStop = args?.get(ARG_FORCE_STOP) == true
        val stopResult = runtime.stopBackgroundTracking(
            ownerUserId = ownerUserId,
            forceGlobal = forceStop,
        )
        result.success(stopResult.toChannelMap())
    }

    private fun handleDrainBufferedReadings(call: MethodCall, result: MethodChannel.Result) {
        val args = call.arguments as? Map<*, *>
        val ownerUserId = args?.get(ARG_OWNER_USER_ID) as? String
        val drainResult = runtime.drainBufferedReadings(ownerUserId)
        result.success(drainResult.toChannelMap())
    }

    private fun handleAcknowledgeBufferedReadings(call: MethodCall, result: MethodChannel.Result) {
        val args = call.arguments as? Map<*, *>
        val ownerUserId = args?.get(ARG_OWNER_USER_ID) as? String
        val rawSequence = args?.get(ARG_UP_TO_SEQUENCE)
        val expectedLastReadingId = args?.get(ARG_EXPECTED_LAST_READING_ID) as? String
        val upToSequence = when (rawSequence) {
            is Int -> rawSequence.toLong()
            is Long -> rawSequence
            else -> null
        }
        if (upToSequence == null) {
            result.success(
                AckReadingsResult(
                    status = AckReadingsStatus.INVALID_SEQUENCE,
                    acknowledgedCount = 0,
                    lastAcknowledgedSequence = 0L,
                ).toChannelMap(),
            )
            return
        }
        val ackResult = runtime.acknowledgeBufferedReadingsWithStatus(
            ownerUserId = ownerUserId,
            upToSequence = upToSequence,
            expectedLastReadingId = expectedLastReadingId,
        )
        result.success(ackResult.toChannelMap())
    }

    private fun handleUpdateBackgroundNotification(call: MethodCall, result: MethodChannel.Result) {
        val args = call.arguments as? Map<*, *>
        if (args == null) {
            result.success(
                BackgroundNotificationUpdateResult(
                    status = BackgroundNotificationUpdateStatus.INVALID_ARGUMENTS,
                    updated = false,
                    deduplicated = false,
                    notificationsEnabled = runtime.notificationManager.areNotificationsEnabled(),
                    message = "Expected an argument map containing 'ownerUserId', 'title', and 'body'.",
                ).toChannelMap(),
            )
            return
        }
        val ownerUserId = args[ARG_OWNER_USER_ID] as? String
        val title = args[ARG_TITLE] as? String
        val body = args[ARG_BODY] as? String
        val displaySnapshot = StepNotificationDisplaySnapshot.fromChannelMap(args[ARG_DISPLAY_SNAPSHOT])
        val updateResult = runtime.updateBackgroundNotification(
            ownerUserId = ownerUserId,
            title = title,
            body = body,
            displaySnapshot = displaySnapshot,
        )
        result.success(updateResult.toChannelMap())
    }

    private fun handleSyncBootRestoreState(call: MethodCall, result: MethodChannel.Result) {
        val args = call.arguments as? Map<*, *>
        if (args == null) {
            result.success(
                mapOf(
                    "synced" to false,
                    "status" to BootRestoreStoreStatus.INVALID_OWNER.id,
                    "eligible" to false,
                ),
            )
            return
        }
        val rawEnabled = args[ARG_TRACKING_ENABLED]
        val rawBlocked = args[ARG_HAS_PENDING_PRIOR_DAY_BLOCK]
        if (rawEnabled !is Boolean || rawBlocked !is Boolean) {
            result.success(
                mapOf(
                    "synced" to false,
                    "status" to BootRestoreStatus.ERROR.id,
                    "eligible" to false,
                ),
            )
            return
        }
        val rawDate = args[ARG_LAST_KNOWN_STEP_DATE]
        if (rawDate != null && rawDate !is String) {
            result.success(
                mapOf(
                    "synced" to false,
                    "status" to BootRestoreStoreStatus.INVALID_DATE.id,
                    "eligible" to false,
                ),
            )
            return
        }
        val ownerUserId = args[ARG_OWNER_USER_ID] as? String
        val writeResult = runtime.authorizeBootRestore(
            ownerUserId = ownerUserId,
            trackingEnabled = rawEnabled,
            hasPendingPriorDayBlock = rawBlocked,
            lastKnownStepDate = rawDate as String?,
        )
        result.success(
            mapOf(
                "synced" to writeResult.succeeded,
                "status" to writeResult.status.id,
                "eligible" to writeResult.record.isEligibleForRestore,
            ),
        )
    }

    private fun handleClearBootRestoreState(call: MethodCall, result: MethodChannel.Result) {
        val args = call.arguments as? Map<*, *>
        val ownerUserId = args?.get(ARG_OWNER_USER_ID) as? String
        val clearResult = runtime.clearBootRestoreForOwner(ownerUserId)
        result.success(
            mapOf(
                "cleared" to clearResult.succeeded,
                "status" to clearResult.status.id,
                "eligible" to false,
            ),
        )
    }

    private fun handleSeedDisplayProjection(call: MethodCall, result: MethodChannel.Result) {
        val parsed = StepDisplayProjectionChannelParser.parse(call.arguments as? Map<*, *>)
        when (parsed) {
            is StepDisplayProjectionSeedParseResult.Invalid -> {
                result.success(
                    mapOf(
                        "seeded" to false,
                        "status" to parsed.statusId,
                        "sessionEpoch" to runtime.currentSessionEpoch(),
                        "message" to parsed.message,
                    ),
                )
            }
            is StepDisplayProjectionSeedParseResult.Valid -> {
                val status = runtime.seedDisplayProjection(parsed.seed)
                result.success(
                    mapOf(
                        "seeded" to (status == StepProjectionSeedStatus.ACCEPTED),
                        "status" to status.id,
                        "sessionEpoch" to runtime.currentSessionEpoch(),
                    ),
                )
            }
        }
    }

    private fun buildStartBackgroundMap(
        started: Boolean,
        status: String,
        permissionStatus: String,
        message: String? = null,
    ): Map<String, Any?> {
        val snap = runtime.snapshot()
        return mapOf(
            "started" to started,
            "status" to status,
            "servicePhase" to snap.servicePhase.id,
            "isReady" to snap.isReady,
            "sensorOwnership" to snap.sensorOwnership.id,
            "activeSensorType" to snap.activeSensorType,
            "permissionStatus" to permissionStatus,
            "sessionEpoch" to snap.sessionEpoch,
            "message" to message,
        )
    }

    companion object {
        const val METHOD_CHANNEL_NAME = "com.example.fittrack/step_sensor"
        const val EVENT_CHANNEL_NAME = "com.example.fittrack/step_sensor_events"

        const val METHOD_GET_CAPABILITIES = "getCapabilities"
        const val METHOD_CHECK_PERMISSION = "checkPermission"
        const val METHOD_REQUEST_PERMISSION = "requestPermission"
        const val METHOD_OPEN_APP_SETTINGS = "openAppSettings"
        const val METHOD_START_LISTENING = "startListening"
        const val METHOD_STOP_LISTENING = "stopListening"

        const val METHOD_START_BACKGROUND_TRACKING = "startBackgroundTracking"
        const val METHOD_STOP_BACKGROUND_TRACKING = "stopBackgroundTracking"
        const val METHOD_GET_BACKGROUND_TRACKING_STATE = "getBackgroundTrackingState"
        const val METHOD_DRAIN_BUFFERED_READINGS = "drainBufferedReadings"
        const val METHOD_ACKNOWLEDGE_BUFFERED_READINGS = "acknowledgeBufferedReadings"
        const val METHOD_CLEAR_BACKGROUND_OWNER_STATE = "clearBackgroundOwnerState"
        const val METHOD_UPDATE_BACKGROUND_NOTIFICATION = "updateBackgroundNotification"
        const val METHOD_SYNC_BOOT_RESTORE_STATE = "syncBootRestoreState"
        const val METHOD_CLEAR_BOOT_RESTORE_STATE = "clearBootRestoreState"
        const val METHOD_SEED_DISPLAY_PROJECTION = "seedDisplayProjection"

        const val ARG_OWNER_USER_ID = "ownerUserId"
        const val ARG_TRACKING_ENABLED = "trackingEnabled"
        const val ARG_FORCE_STOP = "forceStop"
        const val ARG_TITLE = "title"
        const val ARG_BODY = "body"
        const val ARG_DISPLAY_SNAPSHOT = "displaySnapshot"
        const val ARG_UP_TO_SEQUENCE = "upToSequence"
        const val ARG_EXPECTED_LAST_READING_ID = "expectedLastReadingId"
        const val ARG_HAS_PENDING_PRIOR_DAY_BLOCK = "hasPendingPriorDayBlock"
        const val ARG_LAST_KNOWN_STEP_DATE = "lastKnownStepDate"
    }
}
