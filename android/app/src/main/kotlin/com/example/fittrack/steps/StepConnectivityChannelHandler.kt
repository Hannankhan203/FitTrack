package com.example.fittrack.steps

import android.app.Activity
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Lifecycle-safe Flutter channel bridge exposing Android usable-network
 * restoration events to FitTrack's Dart step-sync controller.
 *
 * - Keeps dedicated channels separate from sensor and notification channels.
 * - Registers [StepConnectivityMonitor] only while Dart actively listens on
 *   [EVENT_CHANNEL_NAME] and unregisters immediately on `onCancel` or `detach`.
 * - Drops any in-flight main-thread callback if the Flutter engine or sink has
 *   already detached.
 */
class StepConnectivityChannelHandler(
    private val activity: Activity,
    private val monitor: StepConnectivityMonitor =
        StepConnectivityMonitor(activity.applicationContext),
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
        eventSink = null
        mainHandler.removeCallbacksAndMessages(null)
        monitor.stop()
        methodChannel?.setMethodCallHandler(null)
        methodChannel = null
        eventChannel?.setStreamHandler(null)
        eventChannel = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            METHOD_IS_NETWORK_AVAILABLE -> {
                result.success(monitor.isUsableNetworkAvailable())
            }
            else -> result.notImplemented()
        }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        if (!isAttached || events == null) {
            eventSink = null
            monitor.stop()
            return
        }
        eventSink = events
        monitor.start { timestampEpochMs ->
            mainHandler.post {
                val sink = eventSink
                if (isAttached && sink != null) {
                    sink.success(
                        mapOf(
                            "event" to EVENT_RESTORED,
                            "timestampMs" to timestampEpochMs,
                        ),
                    )
                }
            }
        }
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
        mainHandler.removeCallbacksAndMessages(null)
        monitor.stop()
    }

    companion object {
        const val METHOD_CHANNEL_NAME = "com.example.fittrack/step_connectivity"
        const val EVENT_CHANNEL_NAME = "com.example.fittrack/step_connectivity_events"

        const val METHOD_IS_NETWORK_AVAILABLE = "isNetworkAvailable"
        const val EVENT_RESTORED = "restored"
    }
}
