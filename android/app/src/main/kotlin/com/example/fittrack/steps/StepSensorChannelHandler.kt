package com.example.fittrack.steps

import android.app.Activity
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Flutter MethodChannel and EventChannel bridge over [HardwareStepSensorEngine]
 * and [StepPermissionManager].
 */
class StepSensorChannelHandler(
    private val activity: Activity,
    private val engine: HardwareStepSensorEngine = HardwareStepSensorEngine(activity),
    private val permissionManager: StepPermissionManager = StepPermissionManager(activity),
) : MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    private val mainHandler = Handler(Looper.getMainLooper())
    private var methodChannel: MethodChannel? = null
    private var eventChannel: EventChannel? = null

    @Volatile
    private var eventSink: EventChannel.EventSink? = null

    @Volatile
    private var isAttached: Boolean = false

    fun attach(messenger: BinaryMessenger) {
        detach()
        isAttached = true
        methodChannel = MethodChannel(messenger, METHOD_CHANNEL_NAME).also {
            it.setMethodCallHandler(this)
        }
        eventChannel = EventChannel(messenger, EVENT_CHANNEL_NAME).also {
            it.setStreamHandler(this)
        }
    }

    fun detach() {
        isAttached = false
        engine.stop()
        permissionManager.cancelPendingRequest()
        eventSink = null
        methodChannel?.setMethodCallHandler(null)
        methodChannel = null
        eventChannel?.setStreamHandler(null)
        eventChannel = null
    }

    /**
     * Re-verifies permission state when the hosting activity resumes (e.g., after
     * returning from Android App Settings) and stops active listening if access
     * was revoked while backgrounded.
     */
    fun onActivityResumed() {
        if (engine.isListening() && !permissionManager.isPermissionAllowed()) {
            engine.stop()
        }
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
                engine.stop()
                result.success(true)
            }
            else -> result.notImplemented()
        }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
        engine.stop()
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

        val startResult = engine.start { reading ->
            val payload = reading.toChannelMap()
            mainHandler.post {
                eventSink?.success(payload)
            }
        }
        result.success(
            mapOf(
                "started" to startResult.started,
                "status" to startResult.status.id,
                "sensorType" to startResult.activeSensorType,
                "permissionStatus" to permissionStatus,
            ),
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
    }
}
