package com.example.fittrack.steps

import java.util.Calendar
import java.util.GregorianCalendar
import java.util.Locale
import java.util.TimeZone
import kotlin.math.abs
import kotlin.math.roundToLong

/**
 * Hardware sensor mode tracked by [StepDisplayProjectionTracker].
 */
internal enum class StepProjectionSensorMode(val id: String) {
    STEP_COUNTER(HardwareStepSensorEngine.SENSOR_TYPE_COUNTER),
    STEP_DETECTOR(HardwareStepSensorEngine.SENSOR_TYPE_DETECTOR);

    companion object {
        fun fromSensorType(raw: String?): StepProjectionSensorMode? = when (raw) {
            HardwareStepSensorEngine.SENSOR_TYPE_COUNTER -> STEP_COUNTER
            HardwareStepSensorEngine.SENSOR_TYPE_DETECTOR -> STEP_DETECTOR
            else -> null
        }
    }
}

/**
 * Confirmed baseline input supplied to seed the temporary, in-memory,
 * non-authoritative native notification display projection.
 */
internal data class StepDisplayProjectionSeed(
    val ownerUserId: String?,
    val sessionEpoch: Long,
    val activeLocalDate: String?,
    val baseAccumulatedSteps: Int,
    val baseCounterValue: Double? = null,
    val baseElapsedRealtimeMs: Long? = null,
    val sensorMode: StepProjectionSensorMode,
    val heightCm: Double? = null,
    val weightKg: Double? = null,
    val measurementUnit: StepMeasurementUnit = StepMeasurementUnit.METRIC,
)

/**
 * Explicit outcome of attempting to seed [StepDisplayProjectionTracker].
 */
internal enum class StepProjectionSeedStatus {
    ACCEPTED,
    INVALID_OWNER,
    OWNER_MISMATCH,
    STALE_SESSION,
    INVALID_STEP_BASELINE,
    INVALID_DATE,
    INVALID_MEASUREMENT,
    INVALID_COUNTER_BASELINE,
}

/**
 * Read-only snapshot of the current in-memory display projection state.
 */
internal data class StepDisplayProjectionSnapshot(
    val ownerUserId: String,
    val sessionEpoch: Long,
    val projectionGeneration: Long,
    val activeLocalDate: String,
    val baseAccumulatedSteps: Int,
    val baseCounterValue: Double?,
    val baseElapsedRealtimeMs: Long?,
    val anchorCounterValue: Double?,
    val anchorElapsedRealtimeMs: Long?,
    val detachedDetectorOffset: Int,
    val sensorMode: StepProjectionSensorMode,
    val heightCm: Double?,
    val weightKg: Double?,
    val measurementUnit: StepMeasurementUnit,
    val lastProjectedSteps: Int,
    val isFrozen: Boolean,
)

/**
 * Outcome status for evaluating a raw sensor reading against the temporary
 * display projection.
 */
internal enum class StepProjectionOutcomeStatus {
    NO_PROJECTION,
    OWNER_MISMATCH,
    STALE_SESSION,
    SENSOR_MODE_MISMATCH,
    INVALID_READING,
    ANCHOR_CAPTURED,
    UNCHANGED,
    PROJECTED,
    FROZEN,
    FROZEN_COUNTER_RESET,
    FROZEN_ELAPSED_REGRESSION,
    FROZEN_DELTA_OUT_OF_RANGE,
    FROZEN_MAX_STEPS_EXCEEDED,
    FROZEN_DATE_MISMATCH,
    IGNORED_PAST_DATE,
}

/**
 * Immutable notification update request captured while holding the runtime lock
 * and dispatched strictly after releasing it.
 */
internal data class ProjectedNotificationUpdate(
    val ownerUserId: String,
    val sessionEpoch: Long,
    val projectionGeneration: Long,
    val projectedSteps: Int?,
    val content: StepNotificationContent,
    val isMidnightFallback: Boolean = false,
)

/**
 * Result of projecting one detached hardware reading.
 */
internal data class StepProjectionResult(
    val status: StepProjectionOutcomeStatus,
    val projectedSteps: Int? = null,
    val update: ProjectedNotificationUpdate? = null,
)

/**
 * Owner-scoped, session-scoped, in-memory, non-authoritative display projection
 * used ONLY to refresh FitTrack's persistent foreground-service notification
 * while the Flutter engine is detached.
 *
 * Design invariants:
 * - Never persisted to disk, SharedPreferences, `DailyStepCheckpoint`, or Supabase.
 * - Never modifies or replaces [NativeStepReadingSpool].
 * - Never acts as an authoritative step accumulator.
 * - Callers in [StepTrackingRuntime] invoke all methods under [StepTrackingRuntime.lock].
 */
internal class StepDisplayProjectionTracker(
    private val timeZoneProvider: () -> TimeZone = { TimeZone.getDefault() },
) {
    private var projectionGeneration: Long = 0L
    private var activeProjection: ProjectionState? = null

    fun currentGeneration(): Long = projectionGeneration

    fun isGenerationCurrent(expectedGeneration: Long): Boolean =
        projectionGeneration == expectedGeneration

    fun hasActiveProjection(): Boolean = activeProjection != null

    fun snapshot(): StepDisplayProjectionSnapshot? = activeProjection?.toSnapshot(projectionGeneration)

    /**
     * Validates and stores a fresh confirmed display baseline.
     *
     * Rejects invalid seeds without mutating any existing valid projection for
     * another owner or newer session. When accepted, resets any temporary
     * detector offset or detached counter-anchor state and bumps the projection
     * generation so earlier detached updates cannot overwrite newer content.
     */
    fun seed(
        seed: StepDisplayProjectionSeed,
        activeOwnerUserId: String?,
        isTrackingEnabled: Boolean,
        currentSessionEpoch: Long,
    ): StepProjectionSeedStatus {
        val normalizedOwner = NativeStepReadingSpool.normalizeOwnerUuid(seed.ownerUserId)
            ?: return StepProjectionSeedStatus.INVALID_OWNER

        if (!isTrackingEnabled || activeOwnerUserId == null || activeOwnerUserId != normalizedOwner) {
            return StepProjectionSeedStatus.OWNER_MISMATCH
        }

        if (seed.sessionEpoch <= 0L || seed.sessionEpoch != currentSessionEpoch) {
            return StepProjectionSeedStatus.STALE_SESSION
        }

        val normalizedDate = NativeStepReadingSpool.normalizeIsoDate(seed.activeLocalDate)
            ?: return StepProjectionSeedStatus.INVALID_DATE

        if (seed.baseAccumulatedSteps < 0 || seed.baseAccumulatedSteps > MAX_PROJECTED_STEP_COUNT) {
            return StepProjectionSeedStatus.INVALID_STEP_BASELINE
        }

        if (seed.heightCm != null && !StepNotificationDisplayFormatter.isValidHeightCm(seed.heightCm)) {
            return StepProjectionSeedStatus.INVALID_MEASUREMENT
        }

        val validatedWeightKg = if (seed.weightKg != null) {
            StepNotificationDisplayFormatter.validateWeightKg(seed.weightKg)
                ?: return StepProjectionSeedStatus.INVALID_MEASUREMENT
        } else {
            null
        }

        val hasCounter = seed.baseCounterValue != null
        val hasElapsed = seed.baseElapsedRealtimeMs != null
        if (seed.sensorMode == StepProjectionSensorMode.STEP_COUNTER && hasCounter != hasElapsed) {
            return StepProjectionSeedStatus.INVALID_COUNTER_BASELINE
        }
        if (seed.baseCounterValue != null && !isValidCounterValue(seed.baseCounterValue)) {
            return StepProjectionSeedStatus.INVALID_COUNTER_BASELINE
        }
        if (seed.baseElapsedRealtimeMs != null && seed.baseElapsedRealtimeMs < 0L) {
            return StepProjectionSeedStatus.INVALID_COUNTER_BASELINE
        }

        projectionGeneration++
        activeProjection = ProjectionState(
            ownerUserId = normalizedOwner,
            sessionEpoch = seed.sessionEpoch,
            activeLocalDate = normalizedDate,
            baseAccumulatedSteps = seed.baseAccumulatedSteps,
            baseCounterValue = seed.baseCounterValue,
            baseElapsedRealtimeMs = seed.baseElapsedRealtimeMs,
            anchorCounterValue = null,
            anchorElapsedRealtimeMs = null,
            lastObservedCounterValue = seed.baseCounterValue,
            lastObservedElapsedRealtimeMs = seed.baseElapsedRealtimeMs,
            detachedDetectorOffset = 0,
            lastDetectorElapsedRealtimeMs = null,
            sensorMode = seed.sensorMode,
            heightCm = seed.heightCm,
            weightKg = validatedWeightKg,
            measurementUnit = seed.measurementUnit,
            lastProjectedSteps = seed.baseAccumulatedSteps,
            isFrozen = false,
        )
        return StepProjectionSeedStatus.ACCEPTED
    }

    /**
     * Clears any in-memory projection, anchor, and temporary detector offset,
     * advancing [projectionGeneration] so in-flight detached updates are
     * rejected as stale.
     *
     * Returns `true` if a projection was present and cleared.
     */
    fun invalidate(): Boolean {
        val hadProjection = activeProjection != null
        projectionGeneration++
        activeProjection = null
        return hadProjection
    }

    /**
     * Projects one eligible detached hardware sensor reading against the
     * current in-memory baseline.
     *
     * Must be invoked only when `liveReadingSink == null`, sensor ownership is
     * [SensorOwnership.BACKGROUND_SERVICE], tracking is enabled, and after the
     * authoritative raw reading has already been appended to [NativeStepReadingSpool].
     */
    fun projectReading(
        activeOwnerUserId: String,
        currentSessionEpoch: Long,
        reading: NativeStepReading,
    ): StepProjectionResult {
        val state = activeProjection
            ?: return StepProjectionResult(status = StepProjectionOutcomeStatus.NO_PROJECTION)

        if (state.ownerUserId != activeOwnerUserId) {
            return StepProjectionResult(status = StepProjectionOutcomeStatus.OWNER_MISMATCH)
        }

        if (state.sessionEpoch != currentSessionEpoch) {
            return StepProjectionResult(status = StepProjectionOutcomeStatus.STALE_SESSION)
        }

        if (state.isFrozen) {
            return StepProjectionResult(
                status = StepProjectionOutcomeStatus.FROZEN,
                projectedSteps = state.lastProjectedSteps,
            )
        }

        val readingDate = formatCalendarDate(reading.timestampMs)
            ?: return StepProjectionResult(status = StepProjectionOutcomeStatus.INVALID_READING)

        if (readingDate < state.activeLocalDate) {
            return StepProjectionResult(
                status = StepProjectionOutcomeStatus.IGNORED_PAST_DATE,
                projectedSteps = state.lastProjectedSteps,
            )
        }

        if (readingDate > state.activeLocalDate) {
            state.isFrozen = true
            projectionGeneration++
            return StepProjectionResult(
                status = StepProjectionOutcomeStatus.FROZEN_DATE_MISMATCH,
                projectedSteps = null,
                update = ProjectedNotificationUpdate(
                    ownerUserId = state.ownerUserId,
                    sessionEpoch = state.sessionEpoch,
                    projectionGeneration = projectionGeneration,
                    projectedSteps = null,
                    content = StepTrackingRuntime.defaultNotificationContent(),
                    isMidnightFallback = true,
                ),
            )
        }

        if (reading.sensorType != state.sensorMode.id) {
            return StepProjectionResult(
                status = StepProjectionOutcomeStatus.SENSOR_MODE_MISMATCH,
                projectedSteps = state.lastProjectedSteps,
            )
        }

        if (reading.elapsedRealtimeMs < 0L) {
            return StepProjectionResult(
                status = StepProjectionOutcomeStatus.INVALID_READING,
                projectedSteps = state.lastProjectedSteps,
            )
        }

        return when (state.sensorMode) {
            StepProjectionSensorMode.STEP_COUNTER -> projectCounterReading(state, reading)
            StepProjectionSensorMode.STEP_DETECTOR -> projectDetectorReading(state, reading)
        }
    }

    private fun projectCounterReading(
        state: ProjectionState,
        reading: NativeStepReading,
    ): StepProjectionResult {
        if (!isValidCounterValue(reading.rawValue)) {
            return StepProjectionResult(
                status = StepProjectionOutcomeStatus.INVALID_READING,
                projectedSteps = state.lastProjectedSteps,
            )
        }

        val baseCounter = state.baseCounterValue ?: state.anchorCounterValue
        val baseElapsed = state.baseElapsedRealtimeMs ?: state.anchorElapsedRealtimeMs
        if (baseCounter == null || baseElapsed == null) {
            // Confirmed counter baseline unavailable: capture the first eligible
            // detached reading as a projection anchor without counting it as steps.
            state.anchorCounterValue = reading.rawValue
            state.anchorElapsedRealtimeMs = reading.elapsedRealtimeMs
            state.lastObservedCounterValue = reading.rawValue
            state.lastObservedElapsedRealtimeMs = reading.elapsedRealtimeMs
            return StepProjectionResult(
                status = StepProjectionOutcomeStatus.ANCHOR_CAPTURED,
                projectedSteps = state.lastProjectedSteps,
            )
        }

        val lastElapsed = state.lastObservedElapsedRealtimeMs ?: baseElapsed
        if (reading.elapsedRealtimeMs < baseElapsed || reading.elapsedRealtimeMs < lastElapsed) {
            state.isFrozen = true
            return StepProjectionResult(
                status = StepProjectionOutcomeStatus.FROZEN_ELAPSED_REGRESSION,
                projectedSteps = state.lastProjectedSteps,
            )
        }

        val lastCounter = state.lastObservedCounterValue ?: baseCounter
        if (reading.rawValue < baseCounter || reading.rawValue < lastCounter) {
            state.isFrozen = true
            return StepProjectionResult(
                status = StepProjectionOutcomeStatus.FROZEN_COUNTER_RESET,
                projectedSteps = state.lastProjectedSteps,
            )
        }

        val delta = reading.rawValue.roundToLong() - baseCounter.roundToLong()
        if (delta < 0L || delta > MAX_SAFE_COUNTER_DELTA) {
            state.isFrozen = true
            return StepProjectionResult(
                status = StepProjectionOutcomeStatus.FROZEN_DELTA_OUT_OF_RANGE,
                projectedSteps = state.lastProjectedSteps,
            )
        }

        val projectedLong = state.baseAccumulatedSteps.toLong() + delta
        if (projectedLong < 0L || projectedLong > MAX_PROJECTED_STEP_COUNT.toLong()) {
            state.isFrozen = true
            return StepProjectionResult(
                status = StepProjectionOutcomeStatus.FROZEN_MAX_STEPS_EXCEEDED,
                projectedSteps = state.lastProjectedSteps,
            )
        }

        state.lastObservedCounterValue = reading.rawValue
        state.lastObservedElapsedRealtimeMs = reading.elapsedRealtimeMs

        val projectedSteps = projectedLong.toInt()
        if (projectedSteps == state.lastProjectedSteps) {
            return StepProjectionResult(
                status = StepProjectionOutcomeStatus.UNCHANGED,
                projectedSteps = projectedSteps,
            )
        }

        state.lastProjectedSteps = projectedSteps
        val content = StepNotificationDisplayFormatter.formatNotificationContent(
            steps = projectedSteps,
            heightCm = state.heightCm,
            weightKg = state.weightKg,
            unit = state.measurementUnit,
        )
        return StepProjectionResult(
            status = StepProjectionOutcomeStatus.PROJECTED,
            projectedSteps = projectedSteps,
            update = ProjectedNotificationUpdate(
                ownerUserId = state.ownerUserId,
                sessionEpoch = state.sessionEpoch,
                projectionGeneration = projectionGeneration,
                projectedSteps = projectedSteps,
                content = content,
            ),
        )
    }

    private fun projectDetectorReading(
        state: ProjectionState,
        reading: NativeStepReading,
    ): StepProjectionResult {
        if (!reading.rawValue.isFinite() || abs(reading.rawValue - 1.0) > 1e-6) {
            return StepProjectionResult(
                status = StepProjectionOutcomeStatus.INVALID_READING,
                projectedSteps = state.lastProjectedSteps,
            )
        }

        val lastElapsed = state.lastDetectorElapsedRealtimeMs
        if (lastElapsed != null && reading.elapsedRealtimeMs < lastElapsed) {
            state.isFrozen = true
            return StepProjectionResult(
                status = StepProjectionOutcomeStatus.FROZEN_ELAPSED_REGRESSION,
                projectedSteps = state.lastProjectedSteps,
            )
        }

        val nextOffset = state.detachedDetectorOffset + 1
        val projectedLong = state.baseAccumulatedSteps.toLong() + nextOffset.toLong()
        if (projectedLong < 0L || projectedLong > MAX_PROJECTED_STEP_COUNT.toLong()) {
            state.isFrozen = true
            return StepProjectionResult(
                status = StepProjectionOutcomeStatus.FROZEN_MAX_STEPS_EXCEEDED,
                projectedSteps = state.lastProjectedSteps,
            )
        }

        state.detachedDetectorOffset = nextOffset
        state.lastDetectorElapsedRealtimeMs = reading.elapsedRealtimeMs

        val projectedSteps = projectedLong.toInt()
        state.lastProjectedSteps = projectedSteps
        val content = StepNotificationDisplayFormatter.formatNotificationContent(
            steps = projectedSteps,
            heightCm = state.heightCm,
            weightKg = state.weightKg,
            unit = state.measurementUnit,
        )
        return StepProjectionResult(
            status = StepProjectionOutcomeStatus.PROJECTED,
            projectedSteps = projectedSteps,
            update = ProjectedNotificationUpdate(
                ownerUserId = state.ownerUserId,
                sessionEpoch = state.sessionEpoch,
                projectionGeneration = projectionGeneration,
                projectedSteps = projectedSteps,
                content = content,
            ),
        )
    }

    internal fun formatCalendarDate(epochMs: Long): String? {
        if (epochMs < 0L || epochMs > MAX_VALID_EPOCH_MS) {
            return null
        }
        val cal = GregorianCalendar(timeZoneProvider())
        cal.timeInMillis = epochMs
        val year = cal.get(Calendar.YEAR)
        val month = cal.get(Calendar.MONTH) + 1
        val day = cal.get(Calendar.DAY_OF_MONTH)
        if (year !in 1970..9999) {
            return null
        }
        return String.format(Locale.ROOT, "%04d-%02d-%02d", year, month, day)
    }

    private fun isValidCounterValue(value: Double): Boolean =
        value.isFinite() &&
            value >= 0.0 &&
            value <= MAX_PROJECTED_STEP_COUNT.toDouble() &&
            abs(value - value.roundToLong().toDouble()) <= 1e-6

    private data class ProjectionState(
        val ownerUserId: String,
        val sessionEpoch: Long,
        val activeLocalDate: String,
        val baseAccumulatedSteps: Int,
        val baseCounterValue: Double?,
        val baseElapsedRealtimeMs: Long?,
        var anchorCounterValue: Double?,
        var anchorElapsedRealtimeMs: Long?,
        var lastObservedCounterValue: Double?,
        var lastObservedElapsedRealtimeMs: Long?,
        var detachedDetectorOffset: Int,
        var lastDetectorElapsedRealtimeMs: Long?,
        val sensorMode: StepProjectionSensorMode,
        val heightCm: Double?,
        val weightKg: Double?,
        val measurementUnit: StepMeasurementUnit,
        var lastProjectedSteps: Int,
        var isFrozen: Boolean,
    ) {
        fun toSnapshot(projectionGeneration: Long): StepDisplayProjectionSnapshot =
            StepDisplayProjectionSnapshot(
                ownerUserId = ownerUserId,
                sessionEpoch = sessionEpoch,
                projectionGeneration = projectionGeneration,
                activeLocalDate = activeLocalDate,
                baseAccumulatedSteps = baseAccumulatedSteps,
                baseCounterValue = baseCounterValue,
                baseElapsedRealtimeMs = baseElapsedRealtimeMs,
                anchorCounterValue = anchorCounterValue,
                anchorElapsedRealtimeMs = anchorElapsedRealtimeMs,
                detachedDetectorOffset = detachedDetectorOffset,
                sensorMode = sensorMode,
                heightCm = heightCm,
                weightKg = weightKg,
                measurementUnit = measurementUnit,
                lastProjectedSteps = lastProjectedSteps,
                isFrozen = isFrozen,
            )
    }

    companion object {
        /**
         * Matches Dart's `DailyStepAccumulator.defaultMaxSingleEventDelta` (`50,000`).
         */
        const val MAX_SAFE_COUNTER_DELTA = 50_000L

        /**
         * Matches [NativeStepReadingSpool.MAX_STEP_COUNT] (`1,000,000`).
         */
        const val MAX_PROJECTED_STEP_COUNT = NativeStepReadingSpool.MAX_STEP_COUNT

        private const val MAX_VALID_EPOCH_MS = 253_402_300_799_999L
    }
}

/**
 * Pure-Kotlin coordinator that executes the detached sensor-reading projection
 * and notification dispatch protocol while strictly keeping notification manager
 * calls outside the runtime lock.
 *
 * Shared directly by [StepTrackingRuntime] and JUnit tests so locking,
 * spool-preservation, reconnect invalidation, Point 1 restoration, and Point 2
 * coalescing semantics are exercised verbatim.
 */
internal class StepDetachedProjectionDispatcher(
    private val runtimeLock: Any,
    private val projectionTracker: StepDisplayProjectionTracker,
    private val isStillEligibleLocked: (ProjectedNotificationUpdate) -> Boolean,
    private val showOrUpdateNotification: (StepNotificationContent) -> StepNotificationUpdateResult,
    private val recordAcceptedNotificationLocked: (ProjectedNotificationUpdate, StepNotificationUpdateResult) -> Unit,
) {
    /**
     * Dispatches [update] outside [runtimeLock], re-checking ownership, session
     * epoch, projection generation, and detached state both before and after
     * invoking [showOrUpdateNotification].
     */
    fun dispatch(update: ProjectedNotificationUpdate): Boolean {
        val eligibleBefore = synchronized(runtimeLock) {
            projectionTracker.isGenerationCurrent(update.projectionGeneration) &&
                isStillEligibleLocked(update)
        }
        if (!eligibleBefore) {
            return false
        }

        val result = try {
            showOrUpdateNotification(update.content)
        } catch (_: SecurityException) {
            return false
        } catch (_: RuntimeException) {
            return false
        }

        return synchronized(runtimeLock) {
            if (!projectionTracker.isGenerationCurrent(update.projectionGeneration) ||
                !isStillEligibleLocked(update)
            ) {
                return@synchronized false
            }
            recordAcceptedNotificationLocked(update, result)
            result.posted || result.scheduled || result.deduplicated
        }
    }
}
