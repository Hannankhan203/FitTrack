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
    val dailyGoal: Int? = null,
)

/**
 * Explicit outcome of attempting to seed [StepDisplayProjectionTracker].
 */
internal enum class StepProjectionSeedStatus(val id: String) {
    ACCEPTED("accepted"),
    INVALID_OWNER("invalid_owner"),
    OWNER_MISMATCH("owner_mismatch"),
    STALE_SESSION("stale_session"),
    INVALID_STEP_BASELINE("invalid_step_baseline"),
    INVALID_DATE("invalid_date"),
    INVALID_MEASUREMENT("invalid_measurement"),
    INVALID_COUNTER_BASELINE("invalid_counter_baseline"),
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
    val dailyGoal: Int?,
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
    @Volatile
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

        if (seed.dailyGoal != null &&
            seed.dailyGoal !in StepNotificationDisplaySnapshot.MIN_DAILY_GOAL..StepNotificationDisplaySnapshot.MAX_DAILY_GOAL
        ) {
            return StepProjectionSeedStatus.INVALID_MEASUREMENT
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
            dailyGoal = seed.dailyGoal,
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
            dailyGoal = state.dailyGoal,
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
            dailyGoal = state.dailyGoal,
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
        val dailyGoal: Int?,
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
                dailyGoal = dailyGoal,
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
    private val isStillEligibleLockFree: (ProjectedNotificationUpdate) -> Boolean = { update ->
        projectionTracker.isGenerationCurrent(update.projectionGeneration)
    },
    private val showOrUpdateNotification: (
        StepNotificationContent,
        shouldProceed: () -> Boolean,
    ) -> StepNotificationUpdateResult,
    private val recordAcceptedNotificationLocked: (ProjectedNotificationUpdate, StepNotificationUpdateResult) -> Unit,
) {
    /**
     * Dispatches [update] outside [runtimeLock], re-checking ownership, session
     * epoch, projection generation, and detached state before, during
     * (lock-free inside the notification coordinator), and after invoking
     * [showOrUpdateNotification].
     */
    fun dispatch(update: ProjectedNotificationUpdate): Boolean {
        val eligibleBefore = synchronized(runtimeLock) {
            projectionTracker.isGenerationCurrent(update.projectionGeneration) &&
                isStillEligibleLocked(update)
        }
        if (!eligibleBefore) {
            return false
        }

        val stillValid: () -> Boolean = { isStillEligibleLockFree(update) }
        val result = try {
            showOrUpdateNotification(update.content, stillValid)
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

/**
 * Result of parsing and validating an incoming `seedDisplayProjection`
 * MethodChannel argument map.
 */
internal sealed class StepDisplayProjectionSeedParseResult {
    data class Valid(val seed: StepDisplayProjectionSeed) : StepDisplayProjectionSeedParseResult()
    data class Invalid(
        val statusId: String,
        val message: String,
    ) : StepDisplayProjectionSeedParseResult()
}

/**
 * Shared MethodChannel map parser for `seedDisplayProjection`, keeping channel
 * decoding strictly typed and directly testable on the JVM without Android
 * framework dependencies.
 */
internal object StepDisplayProjectionChannelParser {
    const val ARG_OWNER_USER_ID = "ownerUserId"
    const val ARG_SESSION_EPOCH = "sessionEpoch"
    const val ARG_ACTIVE_LOCAL_DATE = "activeLocalDate"
    const val ARG_BASE_ACCUMULATED_STEPS = "baseAccumulatedSteps"
    const val ARG_SENSOR_MODE = "sensorMode"
    const val ARG_BASE_COUNTER_VALUE = "baseCounterValue"
    const val ARG_BASE_ELAPSED_REALTIME_MS = "baseElapsedRealtimeMs"
    const val ARG_HEIGHT_CM = "heightCm"
    const val ARG_WEIGHT_KG = "weightKg"
    const val ARG_MEASUREMENT_UNIT = "measurementUnit"
    const val ARG_DAILY_GOAL = "dailyGoal"

    fun parse(args: Map<*, *>?): StepDisplayProjectionSeedParseResult {
        if (args == null) {
            return StepDisplayProjectionSeedParseResult.Invalid(
                statusId = "invalid_arguments",
                message = "Expected an argument map for seedDisplayProjection.",
            )
        }

        val rawOwner = args[ARG_OWNER_USER_ID]
        if (rawOwner != null && rawOwner !is String) {
            return StepDisplayProjectionSeedParseResult.Invalid(
                statusId = StepProjectionSeedStatus.INVALID_OWNER.id,
                message = "ownerUserId must be a string.",
            )
        }

        val sessionEpoch = parseStrictLong(args[ARG_SESSION_EPOCH])
        if (sessionEpoch == null || sessionEpoch <= 0L) {
            return StepDisplayProjectionSeedParseResult.Invalid(
                statusId = StepProjectionSeedStatus.STALE_SESSION.id,
                message = "sessionEpoch must be a positive integer.",
            )
        }

        val rawDate = args[ARG_ACTIVE_LOCAL_DATE]
        if (rawDate != null && rawDate !is String) {
            return StepDisplayProjectionSeedParseResult.Invalid(
                statusId = StepProjectionSeedStatus.INVALID_DATE.id,
                message = "activeLocalDate must be an ISO-8601 date string.",
            )
        }

        val baseStepsLong = parseStrictLong(args[ARG_BASE_ACCUMULATED_STEPS])
        if (baseStepsLong == null || baseStepsLong < Int.MIN_VALUE || baseStepsLong > Int.MAX_VALUE) {
            return StepDisplayProjectionSeedParseResult.Invalid(
                statusId = StepProjectionSeedStatus.INVALID_STEP_BASELINE.id,
                message = "baseAccumulatedSteps must be an integer.",
            )
        }

        val sensorMode = StepProjectionSensorMode.fromSensorType(args[ARG_SENSOR_MODE] as? String)
            ?: return StepDisplayProjectionSeedParseResult.Invalid(
                statusId = StepProjectionSeedStatus.INVALID_COUNTER_BASELINE.id,
                message = "sensorMode must be 'step_counter' or 'step_detector'.",
            )

        val rawCounter = args[ARG_BASE_COUNTER_VALUE]
        val baseCounterValue = if (rawCounter == null) {
            null
        } else {
            parseStrictDouble(rawCounter)
                ?: return StepDisplayProjectionSeedParseResult.Invalid(
                    statusId = StepProjectionSeedStatus.INVALID_COUNTER_BASELINE.id,
                    message = "baseCounterValue must be a finite number.",
                )
        }

        val rawElapsed = args[ARG_BASE_ELAPSED_REALTIME_MS]
        val baseElapsedRealtimeMs = if (rawElapsed == null) {
            null
        } else {
            parseStrictLong(rawElapsed)
                ?: return StepDisplayProjectionSeedParseResult.Invalid(
                    statusId = StepProjectionSeedStatus.INVALID_COUNTER_BASELINE.id,
                    message = "baseElapsedRealtimeMs must be an integer.",
                )
        }

        val rawHeight = args[ARG_HEIGHT_CM]
        val heightCm = if (rawHeight == null) {
            null
        } else {
            parseStrictDouble(rawHeight)
                ?: return StepDisplayProjectionSeedParseResult.Invalid(
                    statusId = StepProjectionSeedStatus.INVALID_MEASUREMENT.id,
                    message = "heightCm must be a finite number.",
                )
        }

        val rawWeight = args[ARG_WEIGHT_KG]
        val weightKg = if (rawWeight == null) {
            null
        } else {
            parseStrictDouble(rawWeight)
                ?: return StepDisplayProjectionSeedParseResult.Invalid(
                    statusId = StepProjectionSeedStatus.INVALID_MEASUREMENT.id,
                    message = "weightKg must be a finite number.",
                )
        }

        val rawUnit = args[ARG_MEASUREMENT_UNIT]
        val measurementUnit = when (rawUnit) {
            null -> StepMeasurementUnit.METRIC
            is String -> StepMeasurementUnit.fromId(rawUnit)
                ?: return StepDisplayProjectionSeedParseResult.Invalid(
                    statusId = StepProjectionSeedStatus.INVALID_MEASUREMENT.id,
                    message = "measurementUnit must be 'metric' or 'imperial'.",
                )
            else -> return StepDisplayProjectionSeedParseResult.Invalid(
                statusId = StepProjectionSeedStatus.INVALID_MEASUREMENT.id,
                message = "measurementUnit must be a string.",
            )
        }

        val rawDailyGoal = args[ARG_DAILY_GOAL]
        val dailyGoal = if (rawDailyGoal == null) {
            null
        } else {
            val parsedGoal = parseStrictLong(rawDailyGoal)
            if (parsedGoal == null ||
                parsedGoal !in StepNotificationDisplaySnapshot.MIN_DAILY_GOAL.toLong()..StepNotificationDisplaySnapshot.MAX_DAILY_GOAL.toLong()
            ) {
                return StepDisplayProjectionSeedParseResult.Invalid(
                    statusId = StepProjectionSeedStatus.INVALID_MEASUREMENT.id,
                    message = "dailyGoal must be an integer between 1 and 100000.",
                )
            }
            parsedGoal.toInt()
        }

        return StepDisplayProjectionSeedParseResult.Valid(
            StepDisplayProjectionSeed(
                ownerUserId = rawOwner as String?,
                sessionEpoch = sessionEpoch,
                activeLocalDate = rawDate as String?,
                baseAccumulatedSteps = baseStepsLong.toInt(),
                baseCounterValue = baseCounterValue,
                baseElapsedRealtimeMs = baseElapsedRealtimeMs,
                sensorMode = sensorMode,
                heightCm = heightCm,
                weightKg = weightKg,
                measurementUnit = measurementUnit,
                dailyGoal = dailyGoal,
            ),
        )
    }

    private fun parseStrictLong(raw: Any?): Long? = when (raw) {
        is Int -> raw.toLong()
        is Long -> raw
        else -> null
    }

    private fun parseStrictDouble(raw: Any?): Double? = when (raw) {
        is Double -> raw.takeIf { it.isFinite() }
        is Int -> raw.toDouble()
        is Long -> raw.toDouble()
        else -> null
    }
}
