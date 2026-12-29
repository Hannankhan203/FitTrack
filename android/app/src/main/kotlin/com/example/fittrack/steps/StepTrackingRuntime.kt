package com.example.fittrack.steps

import android.content.Context

/**
 * Confirmed notification content rendered for FitTrack's single ongoing
 * step-tracking notification ([StepNotificationManager.NOTIFICATION_ID]).
 */
data class StepNotificationContent(
    val title: String,
    val body: String,
)

/**
 * Owner-scoped sensor reading queued while Dart is detached.
 *
 * Carries a monotonic [sequence] assigned by [StepTrackingRuntime] so Prompt 3's
 * Dart/native bridge can drain and acknowledge readings without duplication or
 * cross-account leakage.
 */
data class BufferedStepReading(
    val sequence: Long,
    val ownerUserId: String,
    val reading: NativeStepReading,
)

/**
 * Immutable thread-safe snapshot of [StepTrackingRuntime] state.
 */
data class StepTrackingRuntimeSnapshot(
    val isServiceRunning: Boolean,
    val isTrackingEnabled: Boolean,
    val activeOwnerUserId: String?,
    val lastConfirmedNotification: StepNotificationContent?,
    val bufferedReadingCount: Int,
    val lastBufferedSequence: Long,
    val lastAcknowledgedSequence: Long,
    val sensorListening: Boolean,
    val activeSensorType: String,
)

/**
 * Outcome of an owner-scoped stop or clear request on [StepTrackingRuntime].
 */
enum class StopOwnerResult {
    STOPPED,
    OWNER_MISMATCH,
    NOT_ACTIVE,
}

/**
 * Process-wide native runtime holder for FitTrack background step tracking.
 *
 * Uses `applicationContext` to expose a single shared instance of:
 * - [HardwareStepSensorEngine] (no competing engine or algorithm),
 * - [StepNotificationManager] (no duplicate cache, channel, or notification ID),
 * - [StepPermissionManager] (ACTIVITY_RECOGNITION checks),
 * - authenticated owner/session state and last confirmed notification content,
 * - a bounded, owner-scoped reading buffer foundation for Prompt 3.
 *
 * Intentionally does NOT:
 * - register a sensor listener on its own in Prompt 2,
 * - compute daily step totals natively,
 * - maintain a second step accumulator or Supabase writer,
 * - persist a conflicting copy of Flutter SharedPreferences owner state.
 *
 * Prompt 3 will migrate [StepSensorChannelHandler] and
 * [StepNotificationChannelHandler] onto this shared runtime and wire live
 * event handoff, sequence acknowledgement, and buffer draining.
 */
class StepTrackingRuntime private constructor(
    context: Context,
) {
    private val appContext: Context = context.applicationContext

    val sensorEngine: HardwareStepSensorEngine = HardwareStepSensorEngine(appContext)
    val notificationManager: StepNotificationManager = StepNotificationManager(appContext)
    val permissionManager: StepPermissionManager = StepPermissionManager(appContext)

    private val lock = Any()
    private var isServiceRunning: Boolean = false
    private var isTrackingEnabled: Boolean = false
    private var activeOwnerUserId: String? = null
    private var lastConfirmedNotification: StepNotificationContent? = null

    private val readingBuffer: ArrayDeque<BufferedStepReading> = ArrayDeque()
    private var nextSequence: Long = 1L
    private var lastBufferedSequence: Long = 0L
    private var lastAcknowledgedSequence: Long = 0L

    fun snapshot(): StepTrackingRuntimeSnapshot = synchronized(lock) {
        StepTrackingRuntimeSnapshot(
            isServiceRunning = isServiceRunning,
            isTrackingEnabled = isTrackingEnabled,
            activeOwnerUserId = activeOwnerUserId,
            lastConfirmedNotification = lastConfirmedNotification,
            bufferedReadingCount = readingBuffer.size,
            lastBufferedSequence = lastBufferedSequence,
            lastAcknowledgedSequence = lastAcknowledgedSequence,
            sensorListening = sensorEngine.isListening(),
            activeSensorType = sensorEngine.currentSensorType(),
        )
    }

    fun isServiceRunning(): Boolean = synchronized(lock) { isServiceRunning }

    fun hasActiveOwnerSession(): Boolean = synchronized(lock) {
        activeOwnerUserId != null && isTrackingEnabled
    }

    fun isOwnerActive(ownerUserId: String?): Boolean {
        val normalized = normalizeOwnerId(ownerUserId) ?: return false
        return synchronized(lock) {
            activeOwnerUserId == normalized
        }
    }

    fun isPermissionAllowed(): Boolean = permissionManager.isPermissionAllowed()

    fun hasSupportedStepSensor(): Boolean = sensorEngine.getCapabilities().isSupported

    /**
     * Activates or refreshes the active owner's background tracking session.
     *
     * Returns `false` if [ownerUserId] is blank or [trackingEnabled] is `false`.
     * Switching to a different owner immediately clears the previous owner's
     * buffered readings, sequence counters, and cached notification text.
     */
    fun activateBackgroundSession(
        ownerUserId: String?,
        trackingEnabled: Boolean,
        initialNotification: StepNotificationContent? = null,
    ): Boolean {
        val normalizedOwner = normalizeOwnerId(ownerUserId) ?: return false
        if (!trackingEnabled) {
            return false
        }
        synchronized(lock) {
            if (activeOwnerUserId != null && activeOwnerUserId != normalizedOwner) {
                resetOwnerDataLocked()
            }
            activeOwnerUserId = normalizedOwner
            isTrackingEnabled = true
            if (initialNotification != null) {
                sanitizeNotificationContent(
                    title = initialNotification.title,
                    body = initialNotification.body,
                )?.let { sanitized ->
                    lastConfirmedNotification = sanitized
                }
            }
            return true
        }
    }

    fun markServiceRunning(running: Boolean) {
        synchronized(lock) {
            isServiceRunning = running
        }
    }

    /**
     * Records the latest confirmed notification content for the active owner.
     *
     * When [ownerUserId] is supplied, mismatches against [activeOwnerUserId]
     * are rejected so a stale owner cannot overwrite active display text.
     */
    fun updateConfirmedNotification(
        ownerUserId: String?,
        title: String?,
        body: String?,
    ): StepNotificationContent? {
        val sanitized = sanitizeNotificationContent(title = title, body = body) ?: return null
        val requestedOwner = normalizeOwnerId(ownerUserId)
        return synchronized(lock) {
            if (requestedOwner != null && activeOwnerUserId != requestedOwner) {
                return@synchronized null
            }
            lastConfirmedNotification = sanitized
            sanitized
        }
    }

    /**
     * Resolves notification content using explicit non-blank overrides, then
     * the last confirmed runtime content, then [StepNotificationManager] defaults.
     */
    fun resolveNotificationContent(
        overrideTitle: String? = null,
        overrideBody: String? = null,
    ): StepNotificationContent {
        sanitizeNotificationContent(title = overrideTitle, body = overrideBody)?.let {
            return it
        }
        return synchronized(lock) {
            lastConfirmedNotification ?: defaultNotificationContent()
        }
    }

    /**
     * Clears runtime owner state when [ownerUserId] matches the active owner or
     * when [forceGlobal] is explicitly authorized (e.g., global shutdown/sign-out).
     */
    fun clearOwnerState(
        ownerUserId: String? = null,
        forceGlobal: Boolean = false,
    ): StopOwnerResult {
        val requestedOwner = normalizeOwnerId(ownerUserId)
        return synchronized(lock) {
            val currentOwner = activeOwnerUserId
            if (currentOwner == null && !isTrackingEnabled && !isServiceRunning) {
                resetOwnerDataLocked()
                return@synchronized StopOwnerResult.NOT_ACTIVE
            }

            val authorized = forceGlobal ||
                (requestedOwner != null && currentOwner == requestedOwner)
            if (!authorized) {
                return@synchronized StopOwnerResult.OWNER_MISMATCH
            }

            resetOwnerDataLocked()
            StopOwnerResult.STOPPED
        }
    }

    /**
     * Appends a raw reading to the bounded, owner-scoped native buffer.
     *
     * Foundation for Prompt 3's detached-UI handoff; not wired to any live
     * sensor callback in Prompt 2. Rejects readings for blank or non-matching
     * owners and performs no daily step accumulation.
     */
    fun bufferReading(
        ownerUserId: String?,
        reading: NativeStepReading,
    ): BufferedStepReading? {
        val normalizedOwner = normalizeOwnerId(ownerUserId) ?: return null
        return synchronized(lock) {
            if (!isTrackingEnabled || activeOwnerUserId != normalizedOwner) {
                return@synchronized null
            }
            if (readingBuffer.size >= MAX_BUFFERED_READINGS) {
                evictOneLocked()
            }
            val entry = BufferedStepReading(
                sequence = nextSequence++,
                ownerUserId = normalizedOwner,
                reading = reading,
            )
            readingBuffer.addLast(entry)
            lastBufferedSequence = entry.sequence
            entry
        }
    }

    /**
     * Returns an immutable copy of buffered readings for [ownerUserId] without
     * removing them. Returns an empty list on owner mismatch.
     */
    fun peekBufferedReadings(ownerUserId: String?): List<BufferedStepReading> {
        val normalizedOwner = normalizeOwnerId(ownerUserId) ?: return emptyList()
        return synchronized(lock) {
            if (activeOwnerUserId != normalizedOwner) {
                return@synchronized emptyList()
            }
            readingBuffer.toList()
        }
    }

    /**
     * Removes buffered readings with `sequence <= upToSequence` for the active
     * owner. Returns the number of acknowledged entries removed.
     */
    fun acknowledgeBufferedReadings(
        ownerUserId: String?,
        upToSequence: Long,
    ): Int {
        val normalizedOwner = normalizeOwnerId(ownerUserId) ?: return 0
        if (upToSequence <= 0L) {
            return 0
        }
        return synchronized(lock) {
            if (activeOwnerUserId != normalizedOwner) {
                return@synchronized 0
            }
            var removed = 0
            while (readingBuffer.isNotEmpty() && readingBuffer.first().sequence <= upToSequence) {
                readingBuffer.removeFirst()
                removed++
            }
            if (upToSequence > lastAcknowledgedSequence) {
                lastAcknowledgedSequence = minOf(upToSequence, lastBufferedSequence)
            }
            removed
        }
    }

    /**
     * Drops one entry when the buffer hits [MAX_BUFFERED_READINGS].
     *
     * Prefers dropping an intermediate cumulative counter reading so boundary
     * readings stay intact; falls back to removing the oldest entry.
     */
    private fun evictOneLocked() {
        if (readingBuffer.isEmpty()) {
            return
        }
        if (readingBuffer.size >= 3) {
            val iterator = readingBuffer.iterator()
            var index = 0
            val lastIndex = readingBuffer.size - 1
            while (iterator.hasNext()) {
                val item = iterator.next()
                val isIntermediate = index in 1 until lastIndex
                if (isIntermediate &&
                    item.reading.sensorType == HardwareStepSensorEngine.SENSOR_TYPE_COUNTER
                ) {
                    iterator.remove()
                    return
                }
                index++
            }
        }
        readingBuffer.removeFirst()
    }

    private fun resetOwnerDataLocked() {
        activeOwnerUserId = null
        isTrackingEnabled = false
        lastConfirmedNotification = null
        readingBuffer.clear()
        nextSequence = 1L
        lastBufferedSequence = 0L
        lastAcknowledgedSequence = 0L
    }

    companion object {
        const val MAX_BUFFERED_READINGS = 1024

        @Volatile
        private var instance: StepTrackingRuntime? = null

        fun getInstance(context: Context): StepTrackingRuntime {
            val existing = instance
            if (existing != null) {
                return existing
            }
            return synchronized(this) {
                val again = instance
                if (again != null) {
                    again
                } else {
                    StepTrackingRuntime(context.applicationContext).also { created ->
                        instance = created
                    }
                }
            }
        }

        fun normalizeOwnerId(rawOwnerId: String?): String? =
            rawOwnerId?.trim()?.takeIf { it.isNotEmpty() }

        fun sanitizeNotificationContent(
            title: String?,
            body: String?,
        ): StepNotificationContent? {
            val cleanTitle = title?.trim()?.takeIf { it.isNotEmpty() } ?: return null
            val cleanBody = body?.trim()?.takeIf { it.isNotEmpty() } ?: return null
            return StepNotificationContent(title = cleanTitle, body = cleanBody)
        }

        fun defaultNotificationContent(): StepNotificationContent = StepNotificationContent(
            title = StepNotificationManager.DEFAULT_TITLE,
            body = StepNotificationManager.FALLBACK_BODY,
        )
    }
}
