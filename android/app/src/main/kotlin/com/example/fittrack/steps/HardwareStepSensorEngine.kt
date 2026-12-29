package com.example.fittrack.steps

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.SystemClock
import kotlin.math.abs

/**
 * Hardware capability summary for Android step sensors.
 */
data class StepSensorCapabilities(
    val hasStepCounter: Boolean,
    val hasStepDetector: Boolean,
    val preferredSensorType: String,
    val isSupported: Boolean,
) {
    fun toChannelMap(): Map<String, Any> = mapOf(
        "isSupported" to isSupported,
        "hasStepCounter" to hasStepCounter,
        "hasStepDetector" to hasStepDetector,
        "preferredSensorType" to preferredSensorType,
    )
}

/**
 * Validated raw sensor reading emitted by [HardwareStepSensorEngine].
 *
 * Distinct timing fields are preserved intentionally:
 * - [timestampMs]: reconciled event wall-clock epoch milliseconds.
 * - [receivedAtMs]: wall-clock epoch milliseconds when [SensorEventListener.onSensorChanged] ran.
 * - [elapsedRealtimeMs]: monotonic milliseconds since device boot ([SystemClock.elapsedRealtime]).
 * - [sensorEventTimestampNs]: raw HAL [SensorEvent.timestamp] in nanoseconds.
 */
data class NativeStepReading(
    val sensorType: String,
    val rawValue: Double,
    val timestampMs: Long,
    val receivedAtMs: Long,
    val elapsedRealtimeMs: Long,
    val sensorEventTimestampNs: Long,
) {
    fun toChannelMap(): Map<String, Any> = mapOf(
        "sensorType" to sensorType,
        "rawValue" to rawValue,
        "timestampMs" to timestampMs,
        "receivedAtMs" to receivedAtMs,
        "elapsedRealtimeMs" to elapsedRealtimeMs,
        "sensorEventTimestampNs" to sensorEventTimestampNs,
    )
}

enum class EngineStartStatus(val id: String) {
    LISTENING("listening"),
    UNSUPPORTED("unsupported"),
    REGISTRATION_FAILED("registration_failed"),
}

data class EngineStartResult(
    val started: Boolean,
    val status: EngineStartStatus,
    val activeSensorType: String,
)

/**
 * Flutter-independent Android hardware step sensor engine.
 *
 * Uses [Sensor.TYPE_STEP_COUNTER] as the primary sensor and falls back to
 * [Sensor.TYPE_STEP_DETECTOR] when the cumulative counter is unavailable.
 * Keeps at most one active [SensorEventListener] so future foreground services
 * and boot-restoration components (Points 4, 6, 7) can reuse this engine directly.
 */
class HardwareStepSensorEngine(
    context: Context,
) {
    private val appContext: Context = context.applicationContext
    private val sensorManager: SensorManager? =
        appContext.getSystemService(Context.SENSOR_SERVICE) as? SensorManager

    private val lock = Any()
    private var activeListener: SensorEventListener? = null
    private var activeSensorType: String = SENSOR_TYPE_NONE
    private var readingCallback: ((NativeStepReading) -> Unit)? = null
    private var lastEmittedCounterValue: Double? = null
    private var lastEmittedEventTimestampNs: Long = Long.MIN_VALUE

    fun getCapabilities(): StepSensorCapabilities {
        val manager = sensorManager
        val hasCounter = manager?.getDefaultSensor(Sensor.TYPE_STEP_COUNTER) != null
        val hasDetector = manager?.getDefaultSensor(Sensor.TYPE_STEP_DETECTOR) != null
        val preferred = when {
            hasCounter -> SENSOR_TYPE_COUNTER
            hasDetector -> SENSOR_TYPE_DETECTOR
            else -> SENSOR_TYPE_NONE
        }
        return StepSensorCapabilities(
            hasStepCounter = hasCounter,
            hasStepDetector = hasDetector,
            preferredSensorType = preferred,
            isSupported = hasCounter || hasDetector,
        )
    }

    fun isListening(): Boolean = synchronized(lock) { activeListener != null }

    fun currentSensorType(): String = synchronized(lock) { activeSensorType }

    /**
     * Starts listening for hardware step sensor events.
     *
     * Idempotent: if already listening, updates [onReading] without registering
     * a duplicate listener.
     */
    fun start(onReading: (NativeStepReading) -> Unit): EngineStartResult {
        synchronized(lock) {
            if (activeListener != null) {
                readingCallback = onReading
                return EngineStartResult(
                    started = true,
                    status = EngineStartStatus.LISTENING,
                    activeSensorType = activeSensorType,
                )
            }

            val manager = sensorManager ?: return EngineStartResult(
                started = false,
                status = EngineStartStatus.UNSUPPORTED,
                activeSensorType = SENSOR_TYPE_NONE,
            )

            val counterSensor = manager.getDefaultSensor(Sensor.TYPE_STEP_COUNTER)
            val detectorSensor = if (counterSensor == null) {
                manager.getDefaultSensor(Sensor.TYPE_STEP_DETECTOR)
            } else {
                null
            }

            val selectedSensor: Sensor
            val selectedType: String
            when {
                counterSensor != null -> {
                    selectedSensor = counterSensor
                    selectedType = SENSOR_TYPE_COUNTER
                }
                detectorSensor != null -> {
                    selectedSensor = detectorSensor
                    selectedType = SENSOR_TYPE_DETECTOR
                }
                else -> {
                    return EngineStartResult(
                        started = false,
                        status = EngineStartStatus.UNSUPPORTED,
                        activeSensorType = SENSOR_TYPE_NONE,
                    )
                }
            }

            readingCallback = onReading
            lastEmittedCounterValue = null
            lastEmittedEventTimestampNs = Long.MIN_VALUE

            val listener = object : SensorEventListener {
                override fun onSensorChanged(event: SensorEvent?) {
                    handleSensorEvent(event, selectedType)
                }

                override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {
                    // Accuracy callbacks do not carry step counts.
                }
            }

            // Foreground-appropriate configuration: zero batching latency for live
            // UI updates without background polling loops.
            val registered = try {
                manager.registerListener(
                    listener,
                    selectedSensor,
                    SensorManager.SENSOR_DELAY_UI,
                    0,
                )
            } catch (_: RuntimeException) {
                false
            }
            if (!registered) {
                readingCallback = null
                return EngineStartResult(
                    started = false,
                    status = EngineStartStatus.REGISTRATION_FAILED,
                    activeSensorType = SENSOR_TYPE_NONE,
                )
            }

            activeListener = listener
            activeSensorType = selectedType
            return EngineStartResult(
                started = true,
                status = EngineStartStatus.LISTENING,
                activeSensorType = selectedType,
            )
        }
    }

    /**
     * Stops listening and unregisters any active hardware listener.
     *
     * Idempotent and safe to call repeatedly.
     */
    fun stop(): Boolean {
        synchronized(lock) {
            val listener = activeListener
            activeListener = null
            activeSensorType = SENSOR_TYPE_NONE
            readingCallback = null
            lastEmittedCounterValue = null
            lastEmittedEventTimestampNs = Long.MIN_VALUE
            if (listener != null) {
                try {
                    sensorManager?.unregisterListener(listener)
                } catch (_: RuntimeException) {
                    // Best-effort unregistration on broken OEM sensor HALs.
                }
                return true
            }
            return false
        }
    }

    private fun handleSensorEvent(event: SensorEvent?, expectedType: String) {
        if (event == null) return
        val values = event.values
        if (values == null || values.isEmpty()) return

        val rawValue = values[0].toDouble()
        if (!rawValue.isFinite() || rawValue < 0.0 || rawValue > Int.MAX_VALUE.toDouble()) {
            return
        }

        if (expectedType == SENSOR_TYPE_COUNTER) {
            if (abs(rawValue - kotlin.math.round(rawValue)) > 1e-6) {
                return
            }
        } else if (expectedType == SENSOR_TYPE_DETECTOR) {
            if (abs(rawValue - 1.0) > 1e-6) {
                return
            }
        } else {
            return
        }

        val receivedAtMs = System.currentTimeMillis()
        val elapsedRealtimeMs = SystemClock.elapsedRealtime()
        val elapsedRealtimeNs = SystemClock.elapsedRealtimeNanos()
        val sensorEventTimestampNs = event.timestamp
        val reconciledTimestampMs = reconcileEventTimestampMs(
            receivedAtMs = receivedAtMs,
            elapsedRealtimeNs = elapsedRealtimeNs,
            sensorEventTimestampNs = sensorEventTimestampNs,
        )

        val callback: ((NativeStepReading) -> Unit)?
        val reading: NativeStepReading
        synchronized(lock) {
            if (activeListener == null || activeSensorType != expectedType) {
                return
            }
            if (expectedType == SENSOR_TYPE_DETECTOR) {
                if (sensorEventTimestampNs > 0L &&
                    sensorEventTimestampNs == lastEmittedEventTimestampNs
                ) {
                    return
                }
            } else {
                if (lastEmittedCounterValue == rawValue &&
                    sensorEventTimestampNs > 0L &&
                    sensorEventTimestampNs == lastEmittedEventTimestampNs
                ) {
                    return
                }
                lastEmittedCounterValue = rawValue
            }
            lastEmittedEventTimestampNs = sensorEventTimestampNs
            callback = readingCallback
            reading = NativeStepReading(
                sensorType = expectedType,
                rawValue = rawValue,
                timestampMs = reconciledTimestampMs,
                receivedAtMs = receivedAtMs,
                elapsedRealtimeMs = elapsedRealtimeMs,
                sensorEventTimestampNs = sensorEventTimestampNs,
            )
        }

        callback?.invoke(reading)
    }

    /**
     * Converts [sensorEventTimestampNs] (typically nanoseconds since boot) into
     * wall-clock epoch milliseconds relative to callback receipt time.
     *
     * Falls back to [receivedAtMs] if a device HAL supplies a non-boot-relative
     * or implausibly skewed event timestamp.
     */
    private fun reconcileEventTimestampMs(
        receivedAtMs: Long,
        elapsedRealtimeNs: Long,
        sensorEventTimestampNs: Long,
    ): Long {
        if (sensorEventTimestampNs <= 0L) {
            return receivedAtMs
        }
        val ageNs = elapsedRealtimeNs - sensorEventTimestampNs
        if (ageNs < -MAX_FUTURE_EVENT_SKEW_NS || ageNs > MAX_PAST_EVENT_AGE_NS) {
            return receivedAtMs
        }
        val candidateMs = receivedAtMs - (ageNs / 1_000_000L)
        return if (candidateMs > 0L) candidateMs else receivedAtMs
    }

    companion object {
        const val SENSOR_TYPE_COUNTER = "step_counter"
        const val SENSOR_TYPE_DETECTOR = "step_detector"
        const val SENSOR_TYPE_NONE = "none"

        // Reject HAL timestamps more than 5 seconds ahead of receipt or older than 24 hours.
        private const val MAX_FUTURE_EVENT_SKEW_NS = 5_000_000_000L
        private const val MAX_PAST_EVENT_AGE_NS = 86_400_000_000_000L
    }
}
