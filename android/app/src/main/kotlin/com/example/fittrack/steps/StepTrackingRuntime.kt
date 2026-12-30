package com.example.fittrack.steps

import android.content.Context
import android.content.Intent
import java.io.File
import java.util.Locale

/**
 * Explicit ownership state for the single shared [HardwareStepSensorEngine].
 */
enum class SensorOwnership(val id: String) {
    STOPPED("stopped"),
    FOREGROUND_ACTIVITY("foreground_activity"),
    BACKGROUND_SERVICE("background_service"),
}

/**
 * Immutable, privacy-safe structured display snapshot shared verbatim between
 * FitTrack's compact and expanded step-tracking notifications.
 *
 * Intentionally contains NO account identifiers, emails, or personal IDs so
 * rendered notifications and lockscreen projections never leak identity data.
 */
data class StepNotificationDisplaySnapshot(
    val stepCount: Int?,
    val distanceText: String?,
    val caloriesText: String?,
    val measurementUnit: String = StepMeasurementUnit.METRIC.id,
    val dailyGoal: Int? = null,
    val progressPercent: Int? = null,
    val remainingSteps: Int? = null,
    val goalReached: Boolean = false,
    val noGoalState: Boolean = dailyGoal == null,
) {
    companion object {
        const val MIN_DAILY_GOAL = 1
        const val MAX_DAILY_GOAL = 100_000
        const val MAX_STEP_COUNT = Int.MAX_VALUE

        /**
         * Derives a validated, clamped snapshot from raw display values so goal
         * percentage is strictly within `0..100`, remaining steps never go
         * negative, and unconfigured goals remain explicitly `null`.
         */
        internal fun create(
            stepCount: Int?,
            distanceText: String?,
            caloriesText: String?,
            measurementUnit: StepMeasurementUnit = StepMeasurementUnit.METRIC,
            dailyGoal: Int? = null,
        ): StepNotificationDisplaySnapshot {
            val validSteps = stepCount?.takeIf { it in 0..MAX_STEP_COUNT }
            val validGoal = dailyGoal?.takeIf { it in MIN_DAILY_GOAL..MAX_DAILY_GOAL }
            val cleanDistance = distanceText?.trim()?.takeIf { it.isNotEmpty() }
            val cleanCalories = caloriesText?.trim()?.takeIf { it.isNotEmpty() }

            val progressPercent: Int?
            val remainingSteps: Int?
            val goalReached: Boolean
            if (validGoal != null && validSteps != null) {
                val rawPercent = (validSteps.toLong() * 100L) / validGoal.toLong()
                progressPercent = rawPercent.coerceIn(0L, 100L).toInt()
                remainingSteps = (validGoal.toLong() - validSteps.toLong()).coerceAtLeast(0L).toInt()
                goalReached = validSteps >= validGoal
            } else {
                progressPercent = null
                remainingSteps = null
                goalReached = false
            }

            return StepNotificationDisplaySnapshot(
                stepCount = validSteps,
                distanceText = cleanDistance,
                caloriesText = cleanCalories,
                measurementUnit = measurementUnit.id,
                dailyGoal = validGoal,
                progressPercent = progressPercent,
                remainingSteps = remainingSteps,
                goalReached = goalReached,
                noGoalState = validGoal == null,
            )
        }

        /**
         * Strictly decodes a `displaySnapshot` MethodChannel map. Returns `null`
         * when the input is absent or malformed so callers safely fall back to
         * legacy `{title, body}` rendering without crashing.
         */
        fun fromChannelMap(raw: Any?): StepNotificationDisplaySnapshot? {
            if (raw !is Map<*, *>) {
                return null
            }
            val rawSteps = raw["stepCount"]
            val stepCount = when (rawSteps) {
                null -> null
                is Int -> rawSteps.takeIf { it >= 0 }
                is Long -> rawSteps.takeIf { it in 0L..MAX_STEP_COUNT.toLong() }?.toInt()
                else -> return null
            }

            val rawDistance = raw["distanceText"]
            val distanceText = when (rawDistance) {
                null -> null
                is String -> rawDistance.trim().takeIf { it.isNotEmpty() }
                else -> return null
            }

            val rawCalories = raw["caloriesText"]
            val caloriesText = when (rawCalories) {
                null -> null
                is String -> rawCalories.trim().takeIf { it.isNotEmpty() }
                else -> return null
            }

            val rawUnit = raw["measurementUnit"]
            val unit = when (rawUnit) {
                null -> StepMeasurementUnit.METRIC
                is String -> StepMeasurementUnit.fromId(rawUnit) ?: StepMeasurementUnit.METRIC
                else -> return null
            }

            val rawGoal = raw["dailyGoal"]
            val dailyGoal = when (rawGoal) {
                null -> null
                is Int -> rawGoal.takeIf { it in MIN_DAILY_GOAL..MAX_DAILY_GOAL }
                is Long -> rawGoal.takeIf { it in MIN_DAILY_GOAL.toLong()..MAX_DAILY_GOAL.toLong() }?.toInt()
                else -> return null
            }

            return create(
                stepCount = stepCount,
                distanceText = distanceText,
                caloriesText = caloriesText,
                measurementUnit = unit,
                dailyGoal = dailyGoal,
            )
        }
    }
}

/**
 * Confirmed notification content rendered for FitTrack's single ongoing
 * step-tracking notification ([StepNotificationManager.NOTIFICATION_ID]).
 */
data class StepNotificationContent(
    val title: String,
    val body: String,
    val displaySnapshot: StepNotificationDisplaySnapshot? = null,
) {
    companion object {
        fun normalize(
            title: String?,
            body: String?,
            displaySnapshot: StepNotificationDisplaySnapshot? = null,
        ): StepNotificationContent = StepNotificationContent(
            title = title?.trim()?.takeIf { it.isNotEmpty() }
                ?: StepNotificationManager.DEFAULT_TITLE,
            body = body?.trim()?.takeIf { it.isNotEmpty() }
                ?: StepNotificationManager.FALLBACK_BODY,
            displaySnapshot = displaySnapshot,
        )
    }
}

/**
 * Owner-scoped durable sensor reading persisted while Dart's [EventSink] is
 * detached or offline.
 *
 * Carries a durable monotonic [sequence] and stable [readingId] assigned by
 * [NativeStepReadingSpool] so the Dart/native bridge can drain and acknowledge
 * readings without duplication or cross-account leakage across process death
 * and reboots.
 */
data class BufferedStepReading(
    val sequence: Long,
    val ownerUserId: String,
    val reading: NativeStepReading,
    val readingId: String = "$ownerUserId:$sequence",
    val eventCount: Int = 1,
    val calendarDate: String? = null,
    val bootEpochMs: Long? = null,
    val isCounterReset: Boolean = false,
    val firstTimestampMs: Long? = null,
) {
    fun toChannelMap(): Map<String, Any?> {
        val map = LinkedHashMap<String, Any?>(14)
        map["sequence"] = sequence
        map["readingId"] = readingId
        map["ownerUserId"] = ownerUserId
        map["sensorType"] = reading.sensorType
        map["rawValue"] = reading.rawValue
        map["eventCount"] = eventCount
        map["isCounterReset"] = isCounterReset
        if (firstTimestampMs != null) {
            map["firstTimestampMs"] = firstTimestampMs
        }
        map["timestampMs"] = reading.timestampMs
        map["receivedAtMs"] = reading.receivedAtMs
        map["elapsedRealtimeMs"] = reading.elapsedRealtimeMs
        map["sensorEventTimestampNs"] = reading.sensorEventTimestampNs
        if (calendarDate != null) {
            map["calendarDate"] = calendarDate
        }
        if (bootEpochMs != null) {
            map["bootEpochMs"] = bootEpochMs
        }
        return map
    }

    companion object {
        fun fromSpoolEntry(entry: SpoolStepReadingEntry): BufferedStepReading =
            BufferedStepReading(
                sequence = entry.sequence,
                ownerUserId = entry.ownerUserId,
                reading = entry.toNativeStepReading(),
                readingId = entry.readingId,
                eventCount = entry.eventCount,
                calendarDate = entry.calendarDate,
                bootEpochMs = entry.bootEpochMs,
                isCounterReset = entry.isCounterReset,
                firstTimestampMs = entry.firstTimestampMs,
            )
    }
}

/**
 * Explicit startup/readiness lifecycle phase for [StepTrackingForegroundService].
 */
enum class BackgroundServiceStartPhase(val id: String) {
    IDLE("idle"),
    DISPATCHED("dispatched"),
    STARTING("starting"),
    READY("ready"),
    FAILED("failed"),
    STOPPED("stopped"),
}

/**
 * Immutable thread-safe snapshot of [StepTrackingRuntime] state.
 */
data class StepTrackingRuntimeSnapshot(
    val isServiceRunning: Boolean,
    val isTrackingEnabled: Boolean,
    val activeOwnerUserId: String?,
    val sensorOwnership: SensorOwnership,
    val lastConfirmedNotification: StepNotificationContent?,
    val bufferedReadingCount: Int,
    val lastBufferedSequence: Long,
    val lastAcknowledgedSequence: Long,
    val sensorListening: Boolean,
    val activeSensorType: String,
    val servicePhase: BackgroundServiceStartPhase = BackgroundServiceStartPhase.IDLE,
    val isReady: Boolean = false,
    val lastStartFailureStatus: String? = null,
    val lastStartFailureMessage: String? = null,
    val restoredFromBoot: Boolean = false,
    val bootRestorePending: Boolean = false,
    val lastBootRestoreStatus: String? = null,
    val lastBootRestoreMessage: String? = null,
    val lastSpoolFailureStatus: String? = null,
    val lastSpoolFailureMessage: String? = null,
    val sessionEpoch: Long = 0L,
) {
    fun toChannelMap(): Map<String, Any?> = mapOf(
        "isServiceRunning" to isServiceRunning,
        "isTrackingEnabled" to isTrackingEnabled,
        "isListening" to sensorListening,
        "isReady" to isReady,
        "servicePhase" to servicePhase.id,
        "lastStartFailureStatus" to lastStartFailureStatus,
        "lastStartFailureMessage" to lastStartFailureMessage,
        "activeOwnerUserId" to activeOwnerUserId,
        "sensorOwnership" to sensorOwnership.id,
        "activeSensorType" to activeSensorType,
        "hasBufferedReadings" to (bufferedReadingCount > 0),
        "bufferedReadingCount" to bufferedReadingCount,
        "lastBufferedSequence" to lastBufferedSequence,
        "lastAcknowledgedSequence" to lastAcknowledgedSequence,
        "restoredFromBoot" to restoredFromBoot,
        "bootRestorePending" to bootRestorePending,
        "lastBootRestoreStatus" to lastBootRestoreStatus,
        "lastBootRestoreMessage" to lastBootRestoreMessage,
        "lastSpoolFailureStatus" to lastSpoolFailureStatus,
        "lastSpoolFailureMessage" to lastSpoolFailureMessage,
        "sessionEpoch" to sessionEpoch,
    )
}

/**
 * Outcome of preparing [StepTrackingRuntime] for a provisional boot-restored
 * session without dispatching the foreground service or registering sensors.
 */
enum class BootRestorePrepareStatus(val id: String) {
    PREPARED("prepared"),
    IN_PROGRESS("in_progress"),
    ALREADY_RUNNING("already_running"),
    INVALID_OWNER("invalid_owner"),
    OWNER_MISMATCH("owner_mismatch"),
    SKIPPED_NO_OWNER("skipped_no_owner"),
    SKIPPED_DISABLED("skipped_disabled"),
    SKIPPED_ROLLOVER_BLOCKED("skipped_rollover_blocked"),
    PERMISSION_DENIED("permission_denied"),
    PERMISSION_CHECK_ERROR("permission_check_error"),
    SENSOR_UNAVAILABLE("sensor_unavailable"),
}

data class BootRestorePrepareResult(
    val status: BootRestorePrepareStatus,
    val ownerUserId: String? = null,
    val lastKnownStepDate: String? = null,
    val dispatchGeneration: Long = 0L,
) {
    val canDispatch: Boolean
        get() = status == BootRestorePrepareStatus.PREPARED
}

/**
 * Outcome of an owner-scoped stop or clear request on [StepTrackingRuntime].
 */
enum class StopOwnerResult(val id: String) {
    STOPPED("stopped"),
    OWNER_MISMATCH("owner_mismatch"),
    NOT_ACTIVE("not_active"),
    INVALID_OWNER("invalid_owner"),
}

data class BackgroundStopResult(
    val status: StopOwnerResult,
    val sensorOwnership: SensorOwnership,
    val message: String? = null,
) {
    val stopped: Boolean
        get() = status == StopOwnerResult.STOPPED || status == StopOwnerResult.NOT_ACTIVE

    fun toChannelMap(): Map<String, Any?> = mapOf(
        "stopped" to stopped,
        "status" to status.id,
        "sensorOwnership" to sensorOwnership.id,
        "message" to message,
    )
}

enum class DrainReadingsStatus(val id: String) {
    OK("ok"),
    INVALID_OWNER("invalid_owner"),
    OWNER_MISMATCH("owner_mismatch"),
    CORRUPT_STORAGE("corrupt_storage"),
    STORAGE_UNAVAILABLE("storage_unavailable"),
}

data class DrainReadingsResult(
    val status: DrainReadingsStatus,
    val ownerUserId: String?,
    val readings: List<BufferedStepReading>,
    val lastBufferedSequence: Long,
    val lastAcknowledgedSequence: Long,
    val message: String? = null,
) {
    fun toChannelMap(): Map<String, Any?> = mapOf(
        "status" to status.id,
        "ownerUserId" to ownerUserId,
        "readings" to readings.map { it.toChannelMap() },
        "lastBufferedSequence" to lastBufferedSequence,
        "lastAcknowledgedSequence" to lastAcknowledgedSequence,
        "message" to message,
    )
}

enum class AckReadingsStatus(val id: String) {
    OK("ok"),
    INVALID_OWNER("invalid_owner"),
    OWNER_MISMATCH("owner_mismatch"),
    INVALID_SEQUENCE("invalid_sequence"),
    STALE_SEQUENCE("stale_sequence"),
    CORRUPT_STORAGE("corrupt_storage"),
    STORAGE_UNAVAILABLE("storage_unavailable"),
}

data class AckReadingsResult(
    val status: AckReadingsStatus,
    val acknowledgedCount: Int,
    val lastAcknowledgedSequence: Long,
    val message: String? = null,
) {
    val acknowledged: Boolean
        get() = status == AckReadingsStatus.OK

    fun toChannelMap(): Map<String, Any?> = mapOf(
        "acknowledged" to acknowledged,
        "status" to status.id,
        "acknowledgedCount" to acknowledgedCount,
        "lastAcknowledgedSequence" to lastAcknowledgedSequence,
        "message" to message,
    )
}

enum class BackgroundNotificationUpdateStatus(val id: String) {
    OK("ok"),
    NOT_ACTIVE("not_active"),
    INVALID_OWNER("invalid_owner"),
    OWNER_MISMATCH("owner_mismatch"),
    INVALID_ARGUMENTS("invalid_arguments"),
    PERMISSION_DENIED("permission_denied"),
    ERROR("error"),
}

data class BackgroundNotificationUpdateResult(
    val status: BackgroundNotificationUpdateStatus,
    val updated: Boolean,
    val deduplicated: Boolean,
    val notificationsEnabled: Boolean,
    val message: String? = null,
) {
    fun toChannelMap(): Map<String, Any?> = mapOf(
        "updated" to updated,
        "deduplicated" to deduplicated,
        "notificationsEnabled" to notificationsEnabled,
        "status" to status.id,
        "message" to message,
    )
}

/**
 * Pure-Kotlin state tracker for confirmed notification content, session epoch
 * isolation, and foreground-service startup-promotion freshness resolution.
 *
 * Callers in [StepTrackingRuntime] invoke all methods under [StepTrackingRuntime.lock].
 */
internal class StepConfirmedNotificationTracker {
    var lastConfirmedContent: StepNotificationContent? = null
        private set
    @Volatile
    var sessionEpoch: Long = 0L
        private set
    var dispatchRenderSequence: Long = 0L
        private set

    fun bumpSessionEpoch(): Long {
        sessionEpoch++
        return sessionEpoch
    }

    fun onDispatchStarted(
        renderSequence: Long,
        clearContent: Boolean,
    ) {
        dispatchRenderSequence = renderSequence
        if (clearContent) {
            lastConfirmedContent = null
        }
    }

    fun resetOnOwnerClear() {
        sessionEpoch++
        lastConfirmedContent = null
    }

    fun seedOnActivation(initialNotification: StepNotificationContent?) {
        val sanitized = initialNotification?.let {
            StepTrackingRuntime.sanitizeNotificationContent(
                title = it.title,
                body = it.body,
                displaySnapshot = it.displaySnapshot,
            )
        } ?: return
        val existing = lastConfirmedContent
        val defaultContent = StepTrackingRuntime.defaultNotificationContent()
        if (existing == null || (existing == defaultContent && sanitized != defaultContent)) {
            lastConfirmedContent = sanitized
        }
    }

    fun updateDirect(
        activeOwnerUserId: String?,
        requestedOwnerUserId: String?,
        title: String?,
        body: String?,
        displaySnapshot: StepNotificationDisplaySnapshot? = null,
    ): StepNotificationContent? {
        val sanitized = StepTrackingRuntime.sanitizeNotificationContent(
            title = title,
            body = body,
            displaySnapshot = displaySnapshot,
        ) ?: return null
        val requestedOwner = StepTrackingRuntime.normalizeOwnerId(requestedOwnerUserId)
        if (requestedOwner != null && activeOwnerUserId != requestedOwner) {
            return null
        }
        lastConfirmedContent = sanitized
        return sanitized
    }

    fun syncFromChannel(
        activeOwnerUserId: String?,
        isTrackingEnabled: Boolean,
        servicePhase: BackgroundServiceStartPhase,
        serviceOwnerUserId: String?,
        restoredFromBoot: Boolean,
        title: String?,
        body: String?,
        displaySnapshot: StepNotificationDisplaySnapshot? = null,
    ): StepNotificationContent? {
        val sanitized = StepTrackingRuntime.sanitizeNotificationContent(
            title = title,
            body = body,
            displaySnapshot = displaySnapshot,
        ) ?: return null
        if (activeOwnerUserId != null && isTrackingEnabled) {
            lastConfirmedContent = sanitized
            return sanitized
        }
        if ((servicePhase == BackgroundServiceStartPhase.DISPATCHED ||
                servicePhase == BackgroundServiceStartPhase.STARTING) &&
            serviceOwnerUserId != null &&
            !restoredFromBoot
        ) {
            lastConfirmedContent = sanitized
            return sanitized
        }
        return null
    }

    fun recordBackgroundUpdateOutcome(
        capturedSessionEpoch: Long,
        expectedOwnerUserId: String,
        activeOwnerUserId: String?,
        isTrackingEnabled: Boolean,
        content: StepNotificationContent,
        accepted: Boolean,
        deduplicated: Boolean,
        notificationsEnabled: Boolean,
    ): Boolean {
        if ((!accepted && !deduplicated) || !notificationsEnabled) {
            return false
        }
        if (sessionEpoch != capturedSessionEpoch ||
            activeOwnerUserId != expectedOwnerUserId ||
            !isTrackingEnabled
        ) {
            return false
        }
        lastConfirmedContent = content
        return true
    }

    fun resolveForPromotion(
        requestedOwnerUserId: String?,
        activeOwnerUserId: String?,
        requestedContent: StepNotificationContent?,
        latestFromManager: StepNotificationVersionedContent,
        isNotificationChannelAttached: Boolean,
        isBootRestore: Boolean,
    ): StepNotificationContent {
        val defaultContent = StepTrackingRuntime.defaultNotificationContent()
        if (isBootRestore) {
            updateDirect(
                activeOwnerUserId = activeOwnerUserId,
                requestedOwnerUserId = requestedOwnerUserId,
                title = defaultContent.title,
                body = defaultContent.body,
            )
            return defaultContent
        }
        val normalizedOwner = StepTrackingRuntime.normalizeOwnerId(requestedOwnerUserId)
        if (normalizedOwner != null &&
            activeOwnerUserId != null &&
            activeOwnerUserId != normalizedOwner
        ) {
            return defaultContent
        }
        val confirmed = lastConfirmedContent
        val managerContent = latestFromManager.content
        val hasNewerManagerPostSinceDispatch =
            managerContent != null &&
                latestFromManager.renderSequence > dispatchRenderSequence &&
                isNotificationChannelAttached

        val resolved = when {
            hasNewerManagerPostSinceDispatch &&
                confirmed != null &&
                confirmed != defaultContent &&
                managerContent == defaultContent -> confirmed
            hasNewerManagerPostSinceDispatch -> managerContent!!
            confirmed != null &&
                !(confirmed == defaultContent &&
                    requestedContent != null &&
                    requestedContent != defaultContent) -> confirmed
            requestedContent != null -> requestedContent
            else -> defaultContent
        }
        lastConfirmedContent = resolved
        return resolved
    }
}

/**
 * Process-wide native runtime holder for FitTrack step tracking.
 *
 * Owns exactly one [HardwareStepSensorEngine], one [StepNotificationManager],
 * and one [StepPermissionManager] per process, shared between the foreground
 * Activity bridge ([StepSensorChannelHandler], [StepNotificationChannelHandler])
 * and [StepTrackingForegroundService].
 *
 * Atomic event routing under [lock] guarantees every reading goes to exactly
 * one destination:
 * - delivered live to [liveReadingSink] when a foreground Dart `EventSink` is
 *   attached, OR
 * - durably persisted to the owner-scoped [readingSpool]
 *   ([NativeStepReadingSpool]) when detached and [sensorOwnership] is
 *   [SensorOwnership.BACKGROUND_SERVICE].
 *
 * Intentionally does NOT:
 * - compute daily step totals natively,
 * - maintain a second step accumulator or Supabase writer,
 * - persist a conflicting copy of Flutter SharedPreferences owner state,
 * - perform background cloud synchronization or WorkManager jobs.
 */
class StepTrackingRuntime private constructor(
    context: Context,
) {
    private val appContext: Context = context.applicationContext

    val sensorEngine: HardwareStepSensorEngine = HardwareStepSensorEngine(appContext)
    val notificationManager: StepNotificationManager = StepNotificationManager(appContext)
    val permissionManager: StepPermissionManager = StepPermissionManager(appContext)
    val bootRestoreStore: StepBootRestoreStore = StepBootRestoreStore(appContext)
    val readingSpool: NativeStepReadingSpool = NativeStepReadingSpool(
        spoolDirectory = File(appContext.filesDir, NativeStepReadingSpool.DEFAULT_SPOOL_DIR_NAME),
    )

    private val lock = Any()
    @Volatile
    private var isServiceRunning: Boolean = false
    @Volatile
    private var isTrackingEnabled: Boolean = false
    @Volatile
    private var activeOwnerUserId: String? = null
    private var serviceOwnerUserId: String? = null
    private var sensorOwnership: SensorOwnership = SensorOwnership.STOPPED
    @Volatile
    private var serviceStartPhase: BackgroundServiceStartPhase = BackgroundServiceStartPhase.IDLE
    private var lastStartFailureStatus: String? = null
    private var lastStartFailureMessage: String? = null
    private var restoredFromBoot: Boolean = false
    private val confirmedNotificationTracker = StepConfirmedNotificationTracker()
    private val displayProjectionTracker = StepDisplayProjectionTracker()
    private val detachedProjectionDispatcher = StepDetachedProjectionDispatcher(
        runtimeLock = lock,
        projectionTracker = displayProjectionTracker,
        isStillEligibleLocked = ::isProjectedUpdateStillEligibleLocked,
        isStillEligibleLockFree = ::isProjectedUpdateStillValidLockFree,
        showOrUpdateNotification = { content, shouldProceed ->
            notificationManager.showOrUpdate(
                title = content.title,
                body = content.body,
                displaySnapshot = content.displaySnapshot,
                shouldProceed = shouldProceed,
            )
        },
        recordAcceptedNotificationLocked = { update, result ->
            val accepted = result.posted || result.scheduled
            confirmedNotificationTracker.recordBackgroundUpdateOutcome(
                capturedSessionEpoch = update.sessionEpoch,
                expectedOwnerUserId = update.ownerUserId,
                activeOwnerUserId = activeOwnerUserId,
                isTrackingEnabled = isTrackingEnabled,
                content = update.content,
                accepted = accepted,
                deduplicated = result.deduplicated,
                notificationsEnabled = result.notificationsEnabled,
            )
        },
    )

    @Volatile
    private var liveReadingSink: ((NativeStepReading) -> Unit)? = null
    private var activeServiceInstanceToken: Any? = null
    private var activeServiceStopper: (() -> Unit)? = null
    private var startDispatchGeneration: Long = 0L
    private var activeServiceInstanceGeneration: Long = 0L

    private var lastSpoolFailureStatus: String? = null
    private var lastSpoolFailureMessage: String? = null
    private var isNotificationChannelAttached: Boolean = false

    internal val notificationRestoreCoordinator: StepNotificationRestoreCoordinator =
        StepNotificationRestoreCoordinator(
            eligibilityProvider = ::currentNotificationRestoreEligibility,
            contentResolver = ::resolveNotificationContentForRestore,
            notificationReposter = { content, expectedCancelEpoch ->
                notificationManager.repostAfterDismissal(
                    title = content.title,
                    body = content.body,
                    displaySnapshot = content.displaySnapshot,
                    expectedCancelEpoch = expectedCancelEpoch,
                )
            },
        )

    init {
        notificationManager.setLifecycleListeners(
            onPosted = { notificationRestoreCoordinator.invalidatePendingRestore() },
            onCancelled = { notificationRestoreCoordinator.invalidatePendingRestore() },
        )
        notificationManager.setUpdateEligibilityChecker(::isNotificationUpdateEligible)
    }

    fun setNotificationChannelAttached(attached: Boolean) {
        val shouldInvalidate = synchronized(lock) {
            isNotificationChannelAttached = attached
            !attached && !isBackgroundSessionEligibleLocked()
        }
        if (shouldInvalidate) {
            notificationRestoreCoordinator.invalidatePendingRestore()
            notificationManager.clearPendingUpdates()
        }
    }

    fun handleNotificationDismissed(): Boolean {
        val scheduled = notificationRestoreCoordinator.onNotificationDismissed()
        if (scheduled) {
            notificationManager.onNotificationDismissed()
        } else {
            notificationManager.clearPendingUpdates()
        }
        return scheduled
    }

    fun snapshot(): StepTrackingRuntimeSnapshot {
        // Read persisted boot metadata before acquiring [lock] to avoid lock-ordering inversion.
        val bootRecord = bootRestoreStore.read()
        return synchronized(lock) {
            val activeOwner = activeOwnerUserId
            val spoolMeta = activeOwner?.let { readingSpool.inspect(it) }
            val effectiveSpoolFailureStatus = when {
                spoolMeta != null && !spoolMeta.isHealthy -> spoolMeta.status.id
                else -> lastSpoolFailureStatus
            }
            val effectiveSpoolFailureMessage = when {
                spoolMeta != null && !spoolMeta.isHealthy -> spoolMeta.message
                else -> lastSpoolFailureMessage
            }
            StepTrackingRuntimeSnapshot(
                isServiceRunning = isServiceRunning,
                isTrackingEnabled = isTrackingEnabled,
                activeOwnerUserId = activeOwner,
                sensorOwnership = sensorOwnership,
                lastConfirmedNotification = confirmedNotificationTracker.lastConfirmedContent,
                bufferedReadingCount = if (spoolMeta != null && spoolMeta.isHealthy) {
                    spoolMeta.entryCount
                } else {
                    0
                },
                lastBufferedSequence = if (spoolMeta != null && spoolMeta.isHealthy) {
                    spoolMeta.lastSequence
                } else {
                    0L
                },
                lastAcknowledgedSequence = if (spoolMeta != null && spoolMeta.isHealthy) {
                    spoolMeta.lastAcknowledgedSequence
                } else {
                    0L
                },
                sensorListening = sensorEngine.isListening(),
                activeSensorType = sensorEngine.currentSensorType(),
                servicePhase = serviceStartPhase,
                isReady = isServiceReadyLocked(),
                lastStartFailureStatus = lastStartFailureStatus,
                lastStartFailureMessage = lastStartFailureMessage,
                restoredFromBoot = restoredFromBoot,
                bootRestorePending = bootRecord.pendingRestore,
                lastBootRestoreStatus = bootRecord.lastRestoreStatus,
                lastBootRestoreMessage = bootRecord.lastRestoreMessage,
                lastSpoolFailureStatus = effectiveSpoolFailureStatus,
                lastSpoolFailureMessage = effectiveSpoolFailureMessage,
                sessionEpoch = confirmedNotificationTracker.sessionEpoch,
            )
        }
    }

    fun isServiceRunning(): Boolean = synchronized(lock) { isServiceRunning }

    fun isServiceReady(): Boolean = synchronized(lock) { isServiceReadyLocked() }

    fun currentOwnership(): SensorOwnership = synchronized(lock) { sensorOwnership }

    fun hasActiveOwnerSession(): Boolean = synchronized(lock) {
        activeOwnerUserId != null && isTrackingEnabled
    }

    fun isOwnerActive(ownerUserId: String?): Boolean {
        val normalized = normalizeOwnerId(ownerUserId) ?: return false
        return synchronized(lock) {
            activeOwnerUserId == normalized
        }
    }

    fun isServiceInstanceActive(instanceToken: Any): Boolean = synchronized(lock) {
        activeServiceInstanceToken === instanceToken
    }

    fun checkPermissionAllowedResult(): StepPermissionManager.PermissionCheckOutcome =
        permissionManager.checkPermissionAllowedResult()

    fun isPermissionAllowed(): Boolean = permissionManager.isPermissionAllowed()

    fun hasSupportedStepSensor(): Boolean = sensorEngine.getCapabilities().isSupported

    /**
     * Returns the persisted non-secret boot-restoration metadata record.
     *
     * A persisted record is authorization metadata only — never proof that a
     * service is running or that a Supabase session is currently valid.
     */
    fun getBootRestoreRecord(): StepBootRestoreRecord = bootRestoreStore.read()

    /**
     * Persists or updates owner-scoped boot-restoration eligibility without
     * starting a service, registering a sensor, or marking the service READY.
     */
    fun authorizeBootRestore(
        ownerUserId: String?,
        trackingEnabled: Boolean,
        hasPendingPriorDayBlock: Boolean,
        lastKnownStepDate: String?,
    ): BootRestoreWriteResult = bootRestoreStore.authorizeOrUpdate(
        ownerUserId = ownerUserId,
        trackingEnabled = trackingEnabled,
        hasPendingPriorDayBlock = hasPendingPriorDayBlock,
        lastKnownStepDate = lastKnownStepDate,
    )

    /**
     * Clears persisted boot-restoration eligibility only if the stored owner
     * matches [ownerUserId]. Safe against stale cross-account cleanup.
     */
    fun clearBootRestoreForOwner(ownerUserId: String?): BootRestoreWriteResult =
        bootRestoreStore.clearForOwner(ownerUserId)

    /**
     * Revokes persisted boot-restoration eligibility for [ownerUserId] on
     * confirmed OS permission revocation while recording [BootRestoreStatus.PERMISSION_DENIED].
     */
    fun revokeBootRestoreOnPermissionDenied(
        ownerUserId: String?,
        message: String? = null,
    ): BootRestoreWriteResult = bootRestoreStore.revokeEligibilityOnPermissionDenied(
        ownerUserId = ownerUserId,
        message = message,
    )

    /**
     * Records a bounded boot-restoration attempt outcome without clearing
     * owner authorization on failure.
     */
    fun recordBootRestoreOutcome(
        status: BootRestoreStatus,
        pendingRestore: Boolean,
        message: String? = null,
        expectedOwnerUserId: String? = null,
    ): BootRestoreWriteResult = bootRestoreStore.recordRestoreOutcome(
        status = status,
        pendingRestore = pendingRestore,
        message = message,
        expectedOwnerUserId = expectedOwnerUserId,
    )

    /**
     * Validates persisted eligibility, sensor availability, permission state,
     * and active runtime ownership for a provisional boot-restored session.
     *
     * Idempotent and strictly non-dispatching: does NOT start a service,
     * register a hardware sensor, activate an owner session, or mark the
     * service READY.
     */
    fun prepareBootRestoreSession(
        expectedOwnerUserId: String? = null,
    ): BootRestorePrepareResult {
        val record = bootRestoreStore.read()
        if (!record.isSchemaSupported || record.authorizedOwnerUserId == null) {
            return BootRestorePrepareResult(status = BootRestorePrepareStatus.SKIPPED_NO_OWNER)
        }
        val targetOwner = record.authorizedOwnerUserId
        if (expectedOwnerUserId != null) {
            val normalizedExpected = StepBootRestoreStore.normalizeOwnerUuid(expectedOwnerUserId)
                ?: return BootRestorePrepareResult(status = BootRestorePrepareStatus.INVALID_OWNER)
            if (normalizedExpected != targetOwner) {
                return BootRestorePrepareResult(status = BootRestorePrepareStatus.OWNER_MISMATCH)
            }
        }
        if (!record.trackingEnabled) {
            return BootRestorePrepareResult(
                status = BootRestorePrepareStatus.SKIPPED_DISABLED,
                ownerUserId = targetOwner,
                lastKnownStepDate = record.lastKnownStepDate,
            )
        }
        if (record.hasPendingPriorDayBlock) {
            return BootRestorePrepareResult(
                status = BootRestorePrepareStatus.SKIPPED_ROLLOVER_BLOCKED,
                ownerUserId = targetOwner,
                lastKnownStepDate = record.lastKnownStepDate,
            )
        }
        if (!hasSupportedStepSensor()) {
            return BootRestorePrepareResult(
                status = BootRestorePrepareStatus.SENSOR_UNAVAILABLE,
                ownerUserId = targetOwner,
                lastKnownStepDate = record.lastKnownStepDate,
            )
        }
        when (checkPermissionAllowedResult()) {
            StepPermissionManager.PermissionCheckOutcome.ALLOWED -> Unit
            StepPermissionManager.PermissionCheckOutcome.DENIED -> {
                return BootRestorePrepareResult(
                    status = BootRestorePrepareStatus.PERMISSION_DENIED,
                    ownerUserId = targetOwner,
                    lastKnownStepDate = record.lastKnownStepDate,
                )
            }
            StepPermissionManager.PermissionCheckOutcome.ERROR -> {
                return BootRestorePrepareResult(
                    status = BootRestorePrepareStatus.PERMISSION_CHECK_ERROR,
                    ownerUserId = targetOwner,
                    lastKnownStepDate = record.lastKnownStepDate,
                )
            }
        }

        var hadProjection = false
        val result = synchronized(lock) {
            if (activeOwnerUserId != null && activeOwnerUserId != targetOwner) {
                return@synchronized BootRestorePrepareResult(
                    status = BootRestorePrepareStatus.OWNER_MISMATCH,
                )
            }
            if (isServiceReadyLocked() && activeOwnerUserId == targetOwner) {
                return@synchronized BootRestorePrepareResult(
                    status = BootRestorePrepareStatus.ALREADY_RUNNING,
                    ownerUserId = targetOwner,
                    lastKnownStepDate = record.lastKnownStepDate,
                )
            }
            val alreadyInFlightSameOwner = serviceOwnerUserId == targetOwner &&
                (serviceStartPhase == BackgroundServiceStartPhase.DISPATCHED ||
                    serviceStartPhase == BackgroundServiceStartPhase.STARTING)
            if (alreadyInFlightSameOwner) {
                return@synchronized BootRestorePrepareResult(
                    status = BootRestorePrepareStatus.IN_PROGRESS,
                    ownerUserId = targetOwner,
                    lastKnownStepDate = record.lastKnownStepDate,
                )
            }
            val dispatchGeneration = ++startDispatchGeneration
            hadProjection = displayProjectionTracker.invalidate()
            serviceOwnerUserId = targetOwner
            serviceStartPhase = BackgroundServiceStartPhase.DISPATCHED
            lastStartFailureStatus = null
            lastStartFailureMessage = null
            restoredFromBoot = true
            BootRestorePrepareResult(
                status = BootRestorePrepareStatus.PREPARED,
                ownerUserId = targetOwner,
                lastKnownStepDate = record.lastKnownStepDate,
                dispatchGeneration = dispatchGeneration,
            )
        }
        if (hadProjection) {
            notificationManager.clearPendingUpdates()
        }
        return result
    }

    /**
     * Releases a provisional `DISPATCHED` boot-restore reservation if dispatch
     * or startup fails before a service instance becomes active.
     *
     * Never touches an already-running session, a `STARTING` instance owned by
     * a live service, or a reservation belonging to a different owner.
     */
    fun releaseBootRestoreReservation(
        ownerUserId: String?,
        failureStatus: String,
        failureMessage: String? = null,
    ): Boolean {
        val normalized = StepBootRestoreStore.normalizeOwnerUuid(ownerUserId) ?: return false
        return synchronized(lock) {
            if (serviceOwnerUserId != normalized ||
                serviceStartPhase != BackgroundServiceStartPhase.DISPATCHED ||
                activeOwnerUserId != null ||
                isServiceRunning
            ) {
                return@synchronized false
            }
            startDispatchGeneration++
            serviceStartPhase = BackgroundServiceStartPhase.FAILED
            lastStartFailureStatus = failureStatus
            lastStartFailureMessage = failureMessage
            restoredFromBoot = false
            true
        }
    }

    fun registerServiceInstance(instanceToken: Any, stopper: () -> Unit) {
        synchronized(lock) {
            activeServiceInstanceToken = instanceToken
            activeServiceStopper = stopper
            activeServiceInstanceGeneration = startDispatchGeneration
        }
    }

    fun registerServiceStopper(stopper: () -> Unit) {
        synchronized(lock) {
            activeServiceStopper = stopper
        }
    }

    fun unregisterServiceStopper(stopper: () -> Unit) {
        synchronized(lock) {
            if (activeServiceStopper === stopper) {
                activeServiceStopper = null
            }
        }
    }

    /**
     * Records that `startForegroundService()` has been dispatched for [ownerUserId]
     * without prematurely marking the service as ready, returning the monotonic
     * dispatch generation token for this start request.
     *
     * Does not downgrade an already-`READY` or `STARTING` session for the same owner.
     */
    fun markStartDispatched(ownerUserId: String?): Long {
        val normalized = normalizeOwnerId(ownerUserId) ?: return 0L
        val currentRenderSeq = notificationManager.currentRenderSequence()
        var hadProjection = false
        val generation = synchronized(lock) {
            val sameOwner = serviceOwnerUserId == normalized &&
                (activeOwnerUserId == null || activeOwnerUserId == normalized)
            if (sameOwner &&
                (serviceStartPhase == BackgroundServiceStartPhase.STARTING ||
                    isServiceReadyLocked())
            ) {
                return@synchronized startDispatchGeneration
            }
            val ownerSwitched = serviceOwnerUserId != null && serviceOwnerUserId != normalized
            val nextGeneration = ++startDispatchGeneration
            hadProjection = displayProjectionTracker.invalidate()
            confirmedNotificationTracker.onDispatchStarted(
                renderSequence = currentRenderSeq,
                clearContent = ownerSwitched,
            )
            serviceOwnerUserId = normalized
            serviceStartPhase = BackgroundServiceStartPhase.DISPATCHED
            lastStartFailureStatus = null
            lastStartFailureMessage = null
            restoredFromBoot = false
            nextGeneration
        }
        if (hadProjection) {
            notificationManager.clearPendingUpdates()
        }
        return generation
    }

    /**
     * Returns true when an older queued `ACTION_START` intent for [ownerUserId]
     * has been superseded by an explicit disable/stop or by a newer dispatch.
     */
    fun shouldIgnoreStaleStart(
        ownerUserId: String?,
        startGeneration: Long? = null,
    ): Boolean {
        val normalized = normalizeOwnerId(ownerUserId) ?: return true
        return synchronized(lock) {
            if (startGeneration != null && startGeneration > 0L) {
                if (startGeneration != startDispatchGeneration) {
                    return@synchronized true
                }
                if (serviceOwnerUserId != normalized) {
                    return@synchronized true
                }
                return@synchronized serviceStartPhase == BackgroundServiceStartPhase.STOPPED ||
                    serviceStartPhase == BackgroundServiceStartPhase.IDLE ||
                    serviceStartPhase == BackgroundServiceStartPhase.FAILED
            }
            (serviceStartPhase == BackgroundServiceStartPhase.DISPATCHED ||
                serviceStartPhase == BackgroundServiceStartPhase.STARTING) &&
                serviceOwnerUserId != null &&
                serviceOwnerUserId != normalized
        }
    }

    /**
     * Marks [instanceToken] as actively promoting to foreground for [ownerUserId].
     * Returns false if a newer service instance, explicit stop/disable, or owner
     * dispatch superseded it.
     */
    fun markServiceStarting(
        instanceToken: Any,
        ownerUserId: String?,
        startGeneration: Long? = null,
    ): Boolean {
        val normalized = normalizeOwnerId(ownerUserId) ?: return false
        var hadMismatchedProjection = false
        val started = synchronized(lock) {
            val currentToken = activeServiceInstanceToken
            if (currentToken != null && currentToken !== instanceToken) {
                return@synchronized false
            }
            if (activeOwnerUserId != null && activeOwnerUserId != normalized) {
                return@synchronized false
            }
            if (startGeneration != null && startGeneration > 0L) {
                if (startGeneration != startDispatchGeneration ||
                    serviceOwnerUserId != normalized ||
                    serviceStartPhase == BackgroundServiceStartPhase.STOPPED ||
                    serviceStartPhase == BackgroundServiceStartPhase.IDLE ||
                    serviceStartPhase == BackgroundServiceStartPhase.FAILED
                ) {
                    return@synchronized false
                }
            } else if ((serviceStartPhase == BackgroundServiceStartPhase.DISPATCHED ||
                    serviceStartPhase == BackgroundServiceStartPhase.STARTING) &&
                serviceOwnerUserId != null &&
                serviceOwnerUserId != normalized
            ) {
                return@synchronized false
            }
            val currentProjectionOwner = displayProjectionTracker.snapshot()?.ownerUserId
            if (currentProjectionOwner != null && currentProjectionOwner != normalized) {
                hadMismatchedProjection = displayProjectionTracker.invalidate()
            }
            activeServiceInstanceToken = instanceToken
            activeServiceInstanceGeneration = startDispatchGeneration
            serviceOwnerUserId = normalized
            serviceStartPhase = BackgroundServiceStartPhase.STARTING
            lastStartFailureStatus = null
            lastStartFailureMessage = null
            true
        }
        if (hadMismatchedProjection) {
            notificationManager.clearPendingUpdates()
        }
        return started
    }

    /**
     * Transitions the service to authoritative `READY` state ONLY when
     * [instanceToken] is current, [ownerUserId] matches the active enabled owner,
     * ownership is [SensorOwnership.BACKGROUND_SERVICE], and the single shared
     * sensor engine is actively listening.
     */
    fun markServiceReady(instanceToken: Any, ownerUserId: String?): Boolean {
        val normalized = normalizeOwnerId(ownerUserId) ?: return false
        return synchronized(lock) {
            if (activeServiceInstanceToken !== instanceToken ||
                !isTrackingEnabled ||
                activeOwnerUserId != normalized ||
                sensorOwnership != SensorOwnership.BACKGROUND_SERVICE ||
                !sensorEngine.isListening()
            ) {
                return@synchronized false
            }
            isServiceRunning = true
            serviceOwnerUserId = normalized
            serviceStartPhase = BackgroundServiceStartPhase.READY
            lastStartFailureStatus = null
            lastStartFailureMessage = null
            true
        }
    }

    /**
     * Records an authoritative startup failure so Dart stops polling immediately
     * instead of waiting for a timeout.
     *
     * Guarded so a stale service instance, cancelled dispatch, or superseded
     * owner can never overwrite a newer session's status.
     */
    fun markServiceStartFailed(
        ownerUserId: String?,
        failureStatus: String,
        failureMessage: String? = null,
        instanceToken: Any? = null,
        startGeneration: Long? = null,
    ) {
        val normalized = normalizeOwnerId(ownerUserId)
        var shouldInvalidateRestore = false
        var hadProjection = false
        synchronized(lock) {
            val currentToken = activeServiceInstanceToken
            if (instanceToken != null && currentToken != null && currentToken !== instanceToken) {
                return
            }
            if (startGeneration != null &&
                startGeneration > 0L &&
                startGeneration != startDispatchGeneration
            ) {
                return
            }
            if (normalized == null &&
                (activeOwnerUserId != null ||
                    (serviceOwnerUserId != null &&
                        serviceStartPhase != BackgroundServiceStartPhase.IDLE &&
                        serviceStartPhase != BackgroundServiceStartPhase.STOPPED))
            ) {
                return
            }
            if (normalized != null &&
                serviceOwnerUserId != null &&
                serviceOwnerUserId != normalized &&
                activeOwnerUserId != normalized
            ) {
                return
            }
            if (instanceToken == null || currentToken === instanceToken || currentToken == null) {
                hadProjection = displayProjectionTracker.invalidate()
                if (isServiceRunning || activeOwnerUserId != null) {
                    confirmedNotificationTracker.bumpSessionEpoch()
                    shouldInvalidateRestore = true
                }
                isServiceRunning = false
                restoredFromBoot = false
            }
            if (normalized != null && (activeOwnerUserId == null || activeOwnerUserId == normalized)) {
                serviceOwnerUserId = normalized
            }
            serviceStartPhase = BackgroundServiceStartPhase.FAILED
            lastStartFailureStatus = failureStatus
            lastStartFailureMessage = failureMessage
        }
        if (shouldInvalidateRestore) {
            notificationRestoreCoordinator.invalidatePendingRestore()
        }
        if (shouldInvalidateRestore || hadProjection) {
            notificationManager.clearPendingUpdates()
        }
    }

    /**
     * Handles `Service.onDestroy()` for [instanceToken].
     *
     * Ignores stale destroyed instances so an old service teardown can never
     * wipe a newer instance's running state, owner, or sensor listener.
     * If the destroyed instance was active:
     * - when `DISPATCHED` matches this instance's dispatch generation (OS
     *   interrupted between `onCreate()` and `onStartCommand()`), releases the
     *   reservation to `FAILED("interrupted")` and marks boot restoration
     *   pending for recovery on the next eligible boot or foreground launch;
     * - when `DISPATCHED` belongs to a newer dispatch generation, preserves
     *   that newer reservation untouched;
     * - preserves [BackgroundServiceStartPhase.FAILED] so Dart can observe the
     *   failure cause; otherwise moves to [BackgroundServiceStartPhase.STOPPED];
     * - demotes sensor ownership to [SensorOwnership.FOREGROUND_ACTIVITY] if a
     *   live foreground sink is attached, or stops the orphaned sensor engine.
     */
    fun handleServiceDestroyed(instanceToken: Any) {
        val interruptedBootOwner: String?
        val shouldInvalidateRestore: Boolean
        val hadProjection: Boolean
        synchronized(lock) {
            if (activeServiceInstanceToken !== instanceToken) {
                return
            }
            val wasServiceActive = isServiceRunning || activeOwnerUserId != null
            val previousPhase = serviceStartPhase
            val wasRestoredFromBoot = restoredFromBoot
            val previousServiceOwner = serviceOwnerUserId
            val matchesCurrentDispatch = activeServiceInstanceGeneration == startDispatchGeneration

            activeServiceInstanceToken = null
            activeServiceStopper = null
            activeServiceInstanceGeneration = 0L
            isServiceRunning = false
            hadProjection = displayProjectionTracker.invalidate()
            confirmedNotificationTracker.bumpSessionEpoch()
            shouldInvalidateRestore = wasServiceActive && !isNotificationChannelAttached

            if (previousPhase == BackgroundServiceStartPhase.DISPATCHED) {
                if (matchesCurrentDispatch) {
                    serviceStartPhase = BackgroundServiceStartPhase.FAILED
                    lastStartFailureStatus = "interrupted"
                    lastStartFailureMessage =
                        "Foreground service was interrupted before startup completed."
                    restoredFromBoot = false
                    interruptedBootOwner = if (wasRestoredFromBoot) previousServiceOwner else null
                } else {
                    // Preserve newer DISPATCHED reservation and its restoredFromBoot flag.
                    interruptedBootOwner = null
                }
            } else {
                restoredFromBoot = false
                if (previousPhase != BackgroundServiceStartPhase.FAILED) {
                    serviceStartPhase = BackgroundServiceStartPhase.STOPPED
                }
                interruptedBootOwner =
                    if (wasRestoredFromBoot && previousPhase == BackgroundServiceStartPhase.STARTING) {
                        previousServiceOwner
                    } else {
                        null
                    }
            }
            if (sensorOwnership == SensorOwnership.BACKGROUND_SERVICE) {
                if (liveReadingSink != null && sensorEngine.isListening()) {
                    sensorOwnership = SensorOwnership.FOREGROUND_ACTIVITY
                } else {
                    sensorEngine.stop()
                    sensorOwnership = SensorOwnership.STOPPED
                }
            }
        }
        if (shouldInvalidateRestore) {
            notificationRestoreCoordinator.invalidatePendingRestore()
        }
        if (shouldInvalidateRestore || hadProjection) {
            notificationManager.clearPendingUpdates()
        }
        if (interruptedBootOwner != null) {
            bootRestoreStore.recordRestoreOutcome(
                status = BootRestoreStatus.ERROR,
                pendingRestore = true,
                message = "Foreground service startup was interrupted before completion.",
                expectedOwnerUserId = interruptedBootOwner,
            )
        }
    }

    fun attachLiveReadingSink(sink: (NativeStepReading) -> Unit) {
        val hadDetachedProjection: Boolean
        synchronized(lock) {
            liveReadingSink = sink
            hadDetachedProjection = displayProjectionTracker.invalidate()
        }
        if (hadDetachedProjection) {
            notificationManager.clearPendingUpdates()
        }
    }

    /**
     * Detaches the foreground Dart reading sink and stops the sensor engine
     * ONLY when it is owned by [SensorOwnership.FOREGROUND_ACTIVITY].
     *
     * When [SensorOwnership.BACKGROUND_SERVICE] owns the engine, the sensor
     * registration continues uninterrupted and readings route to the bounded
     * buffer atomically.
     */
    fun handleChannelDetachedOrCancelled() {
        synchronized(lock) {
            liveReadingSink = null
            if (sensorOwnership == SensorOwnership.FOREGROUND_ACTIVITY) {
                sensorEngine.stop()
                sensorOwnership = SensorOwnership.STOPPED
            }
        }
    }

    /**
     * Starts or reattaches foreground listening on the single shared engine.
     *
     * If [SensorOwnership.BACKGROUND_SERVICE] already owns a listening engine,
     * ownership stays with the background service and the hardware listener is
     * NOT restarted or reset.
     */
    fun startForegroundListening(
        onReading: ((NativeStepReading) -> Unit)? = null,
    ): EngineStartResult {
        synchronized(lock) {
            if (onReading != null) {
                liveReadingSink = onReading
            }
            if (sensorOwnership == SensorOwnership.BACKGROUND_SERVICE &&
                sensorEngine.isListening()
            ) {
                return EngineStartResult(
                    started = true,
                    status = EngineStartStatus.LISTENING,
                    activeSensorType = sensorEngine.currentSensorType(),
                )
            }

            val result = sensorEngine.start(::handleEngineReading)
            if (result.started) {
                if (sensorOwnership != SensorOwnership.BACKGROUND_SERVICE) {
                    sensorOwnership = SensorOwnership.FOREGROUND_ACTIVITY
                }
            } else if (sensorOwnership == SensorOwnership.FOREGROUND_ACTIVITY) {
                sensorOwnership = SensorOwnership.STOPPED
            }
            return result
        }
    }

    /**
     * Stops foreground-owned listening without shutting down an active
     * background-service session.
     */
    fun stopForegroundListening(): Boolean {
        var hadProjection = false
        val stopped = synchronized(lock) {
            if (sensorOwnership == SensorOwnership.BACKGROUND_SERVICE) {
                liveReadingSink = null
                return@synchronized false
            }
            liveReadingSink = null
            hadProjection = displayProjectionTracker.invalidate()
            val didStop = sensorEngine.stop()
            sensorOwnership = SensorOwnership.STOPPED
            didStop
        }
        if (hadProjection) {
            notificationManager.clearPendingUpdates()
        }
        return stopped
    }

    /**
     * Stops sensor tracking and removes any active background service session
     * if Android `ACTIVITY_RECOGNITION` permission was revoked.
     */
    fun stopIfPermissionRevoked(): Boolean {
        when (permissionManager.checkPermissionAllowedResult()) {
            StepPermissionManager.PermissionCheckOutcome.ALLOWED -> return false
            StepPermissionManager.PermissionCheckOutcome.ERROR -> {
                // Temporary permission-check errors must not erase valid boot eligibility.
                return false
            }
            StepPermissionManager.PermissionCheckOutcome.DENIED -> Unit
        }
        val shouldStopBackground: Boolean
        val stopper: (() -> Unit)?
        synchronized(lock) {
            val hasInFlight = serviceStartPhase == BackgroundServiceStartPhase.DISPATCHED ||
                serviceStartPhase == BackgroundServiceStartPhase.STARTING
            shouldStopBackground =
                sensorOwnership == SensorOwnership.BACKGROUND_SERVICE ||
                    isServiceRunning ||
                    hasActiveOwnerSession() ||
                    hasInFlight
            if (shouldStopBackground) {
                startDispatchGeneration++
                resetOwnerDataLocked()
                sensorEngine.stop()
                sensorOwnership = SensorOwnership.STOPPED
                isServiceRunning = false
                restoredFromBoot = false
                serviceOwnerUserId = null
                serviceStartPhase = BackgroundServiceStartPhase.FAILED
                lastStartFailureStatus = "permission_denied"
                lastStartFailureMessage = "ACTIVITY_RECOGNITION permission was revoked."
                stopper = activeServiceStopper
            } else {
                displayProjectionTracker.invalidate()
                confirmedNotificationTracker.bumpSessionEpoch()
                sensorEngine.stop()
                sensorOwnership = SensorOwnership.STOPPED
                stopper = null
            }
        }
        val bootOwner = bootRestoreStore.read().authorizedOwnerUserId
        if (bootOwner != null) {
            // Confirmed OS permission revocation must not leave an eligible boot-restore record.
            bootRestoreStore.revokeEligibilityOnPermissionDenied(
                ownerUserId = bootOwner,
                message = "ACTIVITY_RECOGNITION permission was revoked.",
            )
        }
        if (shouldStopBackground) {
            cancelNotificationSafely()
            invokeServiceStopperSafely(stopper)
        }
        notificationRestoreCoordinator.invalidatePendingRestore()
        notificationManager.clearPendingUpdates()
        return true
    }

    /**
     * Activates or refreshes the active owner's background tracking session and
     * promotes shared sensor ownership to [SensorOwnership.BACKGROUND_SERVICE].
     *
     * Switching to a different owner immediately clears the previous owner's
     * buffered readings, sequence counters, and cached notification text.
     */
    fun activateBackgroundSession(
        ownerUserId: String?,
        trackingEnabled: Boolean,
        initialNotification: StepNotificationContent? = null,
        instanceToken: Any? = null,
        startGeneration: Long? = null,
    ): Boolean {
        val normalizedOwner = normalizeOwnerId(ownerUserId) ?: return false
        if (!trackingEnabled) {
            return false
        }
        var ownerSwitched = false
        val activated = synchronized(lock) {
            if (instanceToken != null) {
                if (activeServiceInstanceToken !== instanceToken ||
                    serviceStartPhase != BackgroundServiceStartPhase.STARTING ||
                    serviceOwnerUserId != normalizedOwner
                ) {
                    return@synchronized false
                }
                if (startGeneration != null &&
                    startGeneration > 0L &&
                    startGeneration != startDispatchGeneration
                ) {
                    return@synchronized false
                }
            }
            if (activeOwnerUserId != null && activeOwnerUserId != normalizedOwner) {
                ownerSwitched = true
                resetOwnerDataLocked()
            } else if (activeOwnerUserId == null) {
                displayProjectionTracker.invalidate()
                confirmedNotificationTracker.bumpSessionEpoch()
            }
            activeOwnerUserId = normalizedOwner
            isTrackingEnabled = true
            confirmedNotificationTracker.seedOnActivation(initialNotification)
            true
        }
        if (ownerSwitched) {
            notificationRestoreCoordinator.invalidatePendingRestore()
            notificationManager.clearPendingUpdates()
        }
        return activated
    }

    /**
     * Ensures the single shared [sensorEngine] is listening under
     * [SensorOwnership.BACKGROUND_SERVICE].
     *
     * If [SensorOwnership.FOREGROUND_ACTIVITY] already registered the hardware
     * listener, ownership is promoted in place without restarting the sensor or
     * resetting the cumulative hardware counter baseline.
     */
    fun acquireBackgroundSensorOwnership(ownerUserId: String?): EngineStartResult {
        val normalizedOwner = normalizeOwnerId(ownerUserId)
            ?: return EngineStartResult(
                started = false,
                status = EngineStartStatus.REGISTRATION_FAILED,
                activeSensorType = HardwareStepSensorEngine.SENSOR_TYPE_NONE,
            )
        synchronized(lock) {
            if (!isTrackingEnabled || activeOwnerUserId != normalizedOwner) {
                return EngineStartResult(
                    started = false,
                    status = EngineStartStatus.REGISTRATION_FAILED,
                    activeSensorType = HardwareStepSensorEngine.SENSOR_TYPE_NONE,
                )
            }
            if (sensorEngine.isListening()) {
                sensorOwnership = SensorOwnership.BACKGROUND_SERVICE
                return EngineStartResult(
                    started = true,
                    status = EngineStartStatus.LISTENING,
                    activeSensorType = sensorEngine.currentSensorType(),
                )
            }
            val result = sensorEngine.start(::handleEngineReading)
            if (result.started) {
                sensorOwnership = SensorOwnership.BACKGROUND_SERVICE
            }
            return result
        }
    }

    fun markServiceRunning(
        running: Boolean,
        instanceToken: Any? = null,
    ) {
        var hadProjection = false
        synchronized(lock) {
            if (instanceToken != null &&
                activeServiceInstanceToken != null &&
                activeServiceInstanceToken !== instanceToken
            ) {
                return
            }
            isServiceRunning = running
            if (!running && serviceStartPhase == BackgroundServiceStartPhase.READY) {
                hadProjection = displayProjectionTracker.invalidate()
                serviceStartPhase = BackgroundServiceStartPhase.STOPPED
            }
        }
        if (hadProjection) {
            notificationManager.clearPendingUpdates()
        }
    }

    internal fun currentSessionEpoch(): Long = synchronized(lock) {
        confirmedNotificationTracker.sessionEpoch
    }

    internal fun currentDisplayProjectionSnapshot(): StepDisplayProjectionSnapshot? =
        synchronized(lock) {
            displayProjectionTracker.snapshot()
        }

    /**
     * Seeds the in-memory, owner-scoped, non-authoritative display projection
     * from a confirmed Dart baseline.
     *
     * Accepts valid seeds only for the active enabled owner and current session
     * epoch; rejects invalid seeds without altering existing state. Does not
     * persist anything or touch [readingSpool].
     */
    internal fun seedDisplayProjection(
        seed: StepDisplayProjectionSeed,
    ): StepProjectionSeedStatus {
        var hadPriorProjection = false
        val status = synchronized(lock) {
            val normalizedOwner = NativeStepReadingSpool.normalizeOwnerUuid(seed.ownerUserId)
            if (normalizedOwner != null &&
                activeOwnerUserId == normalizedOwner &&
                !isBackgroundSessionEligibleLocked()
            ) {
                return@synchronized StepProjectionSeedStatus.STALE_SESSION
            }
            hadPriorProjection = displayProjectionTracker.hasActiveProjection()
            displayProjectionTracker.seed(
                seed = seed,
                activeOwnerUserId = activeOwnerUserId,
                isTrackingEnabled = isTrackingEnabled,
                currentSessionEpoch = confirmedNotificationTracker.sessionEpoch,
            )
        }
        if (status == StepProjectionSeedStatus.ACCEPTED && hadPriorProjection) {
            notificationManager.clearPendingUpdates()
        }
        return status
    }

    /**
     * Clears any temporary detached display projection and cancels pending
     * coalesced updates that could have come from it.
     */
    internal fun invalidateDisplayProjection() {
        val hadProjection = synchronized(lock) {
            displayProjectionTracker.invalidate()
        }
        if (hadProjection) {
            notificationManager.clearPendingUpdates()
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
        displaySnapshot: StepNotificationDisplaySnapshot? = null,
    ): StepNotificationContent? = synchronized(lock) {
        val updated = confirmedNotificationTracker.updateDirect(
            activeOwnerUserId = activeOwnerUserId,
            requestedOwnerUserId = ownerUserId,
            title = title,
            body = body,
            displaySnapshot = displaySnapshot,
        )
        if (updated != null) {
            displayProjectionTracker.invalidate()
        }
        updated
    }

    /**
     * Synchronizes [StepConfirmedNotificationTracker.lastConfirmedContent] after
     * [StepNotificationChannelHandler] successfully posts or queues an update
     * for an active or starting session.
     *
     * Preserves owner/session isolation and ignores boot-restored sessions until
     * validated by Dart.
     */
    fun syncConfirmedNotificationFromChannel(
        title: String?,
        body: String?,
        displaySnapshot: StepNotificationDisplaySnapshot? = null,
        invalidateProjection: Boolean = true,
    ): StepNotificationContent? = synchronized(lock) {
        val previousContent = confirmedNotificationTracker.lastConfirmedContent
        val synced = confirmedNotificationTracker.syncFromChannel(
            activeOwnerUserId = activeOwnerUserId,
            isTrackingEnabled = isTrackingEnabled,
            servicePhase = serviceStartPhase,
            serviceOwnerUserId = serviceOwnerUserId,
            restoredFromBoot = restoredFromBoot,
            title = title,
            body = body,
            displaySnapshot = displaySnapshot,
        )
        if (synced != null && invalidateProjection && synced != previousContent) {
            displayProjectionTracker.invalidate()
        }
        synced
    }

    /**
     * Resolves the freshest notification content for [StepTrackingForegroundService]
     * promotion so stale intent extras captured before startup polling cannot
     * overwrite a newer confirmed or rendered count backwards.
     */
    fun resolvePromotionNotificationContent(
        ownerUserId: String?,
        requestedContent: StepNotificationContent?,
        isBootRestore: Boolean,
    ): StepNotificationContent {
        val latestFromManager = if (isBootRestore) {
            StepNotificationVersionedContent(content = null, renderSequence = 0L)
        } else {
            notificationManager.currentLatestContentWithSequence()
        }
        var hadBootProjection = false
        val resolved = synchronized(lock) {
            if (isBootRestore) {
                hadBootProjection = displayProjectionTracker.invalidate()
            }
            confirmedNotificationTracker.resolveForPromotion(
                requestedOwnerUserId = ownerUserId,
                activeOwnerUserId = activeOwnerUserId,
                requestedContent = requestedContent,
                latestFromManager = latestFromManager,
                isNotificationChannelAttached = isNotificationChannelAttached,
                isBootRestore = isBootRestore,
            )
        }
        if (hadBootProjection) {
            notificationManager.clearPendingUpdates()
        }
        return resolved
    }

    /**
     * Updates the shared ongoing notification ([StepNotificationManager.NOTIFICATION_ID])
     * in place with strict owner validation.
     *
     * Works safely without calling `startService()`, so background updates
     * cannot trigger Android background-start restrictions.
     */
    fun updateBackgroundNotification(
        ownerUserId: String?,
        title: String?,
        body: String?,
        displaySnapshot: StepNotificationDisplaySnapshot? = null,
        restoreIfDismissed: Boolean = false,
    ): BackgroundNotificationUpdateResult {
        val normalizedOwner = normalizeOwnerId(ownerUserId)
            ?: return BackgroundNotificationUpdateResult(
                status = BackgroundNotificationUpdateStatus.INVALID_OWNER,
                updated = false,
                deduplicated = false,
                notificationsEnabled = notificationManager.areNotificationsEnabled(),
                message = "Owner user ID must be non-blank.",
            )
        val sanitized = sanitizeNotificationContent(
            title = title,
            body = body,
            displaySnapshot = displaySnapshot,
        )
            ?: return BackgroundNotificationUpdateResult(
                status = BackgroundNotificationUpdateStatus.INVALID_ARGUMENTS,
                updated = false,
                deduplicated = false,
                notificationsEnabled = notificationManager.areNotificationsEnabled(),
                message = "Notification title and body must be non-blank.",
            )

        val ownerValid: Boolean
        val active: Boolean
        val capturedSessionEpoch: Long
        synchronized(lock) {
            active = isServiceRunning &&
                isTrackingEnabled &&
                activeOwnerUserId != null &&
                (serviceStartPhase == BackgroundServiceStartPhase.READY ||
                    serviceStartPhase == BackgroundServiceStartPhase.STARTING)
            ownerValid = activeOwnerUserId == normalizedOwner
            capturedSessionEpoch = confirmedNotificationTracker.sessionEpoch
            if (active && ownerValid) {
                displayProjectionTracker.invalidate()
            }
        }
        if (!active) {
            return BackgroundNotificationUpdateResult(
                status = BackgroundNotificationUpdateStatus.NOT_ACTIVE,
                updated = false,
                deduplicated = false,
                notificationsEnabled = notificationManager.areNotificationsEnabled(),
            )
        }
        if (!ownerValid) {
            return BackgroundNotificationUpdateResult(
                status = BackgroundNotificationUpdateStatus.OWNER_MISMATCH,
                updated = false,
                deduplicated = false,
                notificationsEnabled = notificationManager.areNotificationsEnabled(),
            )
        }

        return try {
            val result = notificationManager.showOrUpdate(
                title = sanitized.title,
                body = sanitized.body,
                displaySnapshot = sanitized.displaySnapshot,
                restoreIfDismissed = restoreIfDismissed,
            )
            val accepted = result.posted || result.scheduled
            synchronized(lock) {
                confirmedNotificationTracker.recordBackgroundUpdateOutcome(
                    capturedSessionEpoch = capturedSessionEpoch,
                    expectedOwnerUserId = normalizedOwner,
                    activeOwnerUserId = activeOwnerUserId,
                    isTrackingEnabled = isTrackingEnabled,
                    content = sanitized,
                    accepted = accepted,
                    deduplicated = result.deduplicated,
                    notificationsEnabled = result.notificationsEnabled,
                )
            }
            BackgroundNotificationUpdateResult(
                status = BackgroundNotificationUpdateStatus.OK,
                updated = accepted,
                deduplicated = result.deduplicated,
                notificationsEnabled = result.notificationsEnabled,
            )
        } catch (error: SecurityException) {
            BackgroundNotificationUpdateResult(
                status = BackgroundNotificationUpdateStatus.PERMISSION_DENIED,
                updated = false,
                deduplicated = false,
                notificationsEnabled = notificationManager.areNotificationsEnabled(),
                message = error.message,
            )
        } catch (error: RuntimeException) {
            BackgroundNotificationUpdateResult(
                status = BackgroundNotificationUpdateStatus.ERROR,
                updated = false,
                deduplicated = false,
                notificationsEnabled = notificationManager.areNotificationsEnabled(),
                message = error.message,
            )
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
            confirmedNotificationTracker.lastConfirmedContent ?: defaultNotificationContent()
        }
    }

    /**
     * Clears runtime owner state when [ownerUserId] matches the active owner or
     * when [forceGlobal] is explicitly authorized. Does not stop the service;
     * prefer [stopBackgroundTracking] for explicit full shutdown.
     */
    fun clearOwnerState(
        ownerUserId: String? = null,
        forceGlobal: Boolean = false,
    ): StopOwnerResult {
        val requestedOwner = normalizeOwnerId(ownerUserId)
        val result = if (!forceGlobal && requestedOwner == null) {
            synchronized(lock) {
                if (activeOwnerUserId == null && !isTrackingEnabled && !isServiceRunning) {
                    resetOwnerDataLocked()
                    StopOwnerResult.NOT_ACTIVE
                } else {
                    StopOwnerResult.INVALID_OWNER
                }
            }
        } else {
            synchronized(lock) {
                val currentOwner = activeOwnerUserId
                if (currentOwner == null && !isTrackingEnabled && !isServiceRunning) {
                    resetOwnerDataLocked()
                    return@synchronized StopOwnerResult.NOT_ACTIVE
                }

                val authorized = forceGlobal || currentOwner == requestedOwner
                if (!authorized) {
                    return@synchronized StopOwnerResult.OWNER_MISMATCH
                }

                resetOwnerDataLocked()
                StopOwnerResult.STOPPED
            }
        }
        if (result == StopOwnerResult.STOPPED || result == StopOwnerResult.NOT_ACTIVE) {
            notificationRestoreCoordinator.invalidatePendingRestore()
            notificationManager.clearPendingUpdates()
        }
        return result
    }

    /**
     * Safely stops background tracking without relying on `startService()`,
     * preventing Android 12+ background-start rejections during explicit
     * shutdown, sign-out, or account switching.
     */
    fun stopBackgroundTracking(
        ownerUserId: String? = null,
        forceGlobal: Boolean = false,
        preserveFailureState: Boolean = false,
    ): BackgroundStopResult {
        val requestedOwner = normalizeOwnerId(ownerUserId)
        val status: StopOwnerResult
        val ownershipAfter: SensorOwnership
        val stopper: (() -> Unit)?
        val shouldStopService: Boolean

        synchronized(lock) {
            val currentOwner = activeOwnerUserId
            val hasActive = currentOwner != null ||
                isTrackingEnabled ||
                isServiceRunning ||
                sensorOwnership == SensorOwnership.BACKGROUND_SERVICE

            if (!hasActive) {
                val hasInFlightReservation = serviceOwnerUserId != null &&
                    (serviceStartPhase == BackgroundServiceStartPhase.DISPATCHED ||
                        serviceStartPhase == BackgroundServiceStartPhase.STARTING)
                if (hasInFlightReservation && !forceGlobal && requestedOwner == null) {
                    status = StopOwnerResult.INVALID_OWNER
                    ownershipAfter = sensorOwnership
                    stopper = null
                    shouldStopService = false
                } else if (hasInFlightReservation &&
                    !forceGlobal &&
                    serviceOwnerUserId != requestedOwner
                ) {
                    status = StopOwnerResult.OWNER_MISMATCH
                    ownershipAfter = sensorOwnership
                    stopper = null
                    shouldStopService = false
                } else {
                    resetOwnerDataLocked()
                    if (!preserveFailureState &&
                        (serviceOwnerUserId == null || forceGlobal || serviceOwnerUserId == requestedOwner)
                    ) {
                        startDispatchGeneration++
                        serviceOwnerUserId = null
                        serviceStartPhase = BackgroundServiceStartPhase.STOPPED
                        lastStartFailureStatus = null
                        lastStartFailureMessage = null
                        restoredFromBoot = false
                    }
                    if (sensorOwnership == SensorOwnership.BACKGROUND_SERVICE) {
                        sensorEngine.stop()
                        sensorOwnership = SensorOwnership.STOPPED
                    }
                    status = StopOwnerResult.NOT_ACTIVE
                    ownershipAfter = sensorOwnership
                    stopper = if (hasInFlightReservation) activeServiceStopper else null
                    shouldStopService = hasInFlightReservation && stopper != null
                }
            } else if (!forceGlobal && requestedOwner == null) {
                status = StopOwnerResult.INVALID_OWNER
                ownershipAfter = sensorOwnership
                stopper = null
                shouldStopService = false
            } else if (!forceGlobal && currentOwner != requestedOwner) {
                status = StopOwnerResult.OWNER_MISMATCH
                ownershipAfter = sensorOwnership
                stopper = null
                shouldStopService = false
            } else {
                resetOwnerDataLocked()
                sensorEngine.stop()
                sensorOwnership = SensorOwnership.STOPPED
                isServiceRunning = false
                if (!preserveFailureState) {
                    startDispatchGeneration++
                    serviceOwnerUserId = null
                    serviceStartPhase = BackgroundServiceStartPhase.STOPPED
                    lastStartFailureStatus = null
                    lastStartFailureMessage = null
                    restoredFromBoot = false
                }
                status = StopOwnerResult.STOPPED
                ownershipAfter = sensorOwnership
                stopper = activeServiceStopper
                shouldStopService = true
            }
        }

        if (shouldStopService) {
            cancelNotificationSafely()
            invokeServiceStopperSafely(stopper)
        }
        if (status == StopOwnerResult.STOPPED || status == StopOwnerResult.NOT_ACTIVE) {
            notificationRestoreCoordinator.invalidatePendingRestore()
            notificationManager.clearPendingUpdates()
        }

        return BackgroundStopResult(
            status = status,
            sensorOwnership = ownershipAfter,
        )
    }

    /**
     * Returns durable spooled readings for [ownerUserId] in strictly increasing
     * sequence order without acknowledging or removing them.
     *
     * Operates strictly on [ownerUserId]'s isolated durable spool file, so
     * pending readings remain recoverable across process death, crashes,
     * reboots, service stops, and account switches without ever exposing
     * another owner's readings.
     */
    fun drainBufferedReadings(ownerUserId: String?): DrainReadingsResult {
        val normalizedOwner = NativeStepReadingSpool.normalizeOwnerUuid(ownerUserId)
            ?: return DrainReadingsResult(
                status = DrainReadingsStatus.INVALID_OWNER,
                ownerUserId = null,
                readings = emptyList(),
                lastBufferedSequence = 0L,
                lastAcknowledgedSequence = 0L,
                message = "Owner user ID must be a valid UUID.",
            )
        val spoolResult = readingSpool.drain(normalizedOwner)
        val mappedStatus = when (spoolResult.status) {
            SpoolOperationStatus.OK -> DrainReadingsStatus.OK
            SpoolOperationStatus.INVALID_OWNER -> DrainReadingsStatus.INVALID_OWNER
            SpoolOperationStatus.CORRUPT_STORAGE,
            SpoolOperationStatus.UNSUPPORTED_SCHEMA,
            -> DrainReadingsStatus.CORRUPT_STORAGE
            SpoolOperationStatus.STORAGE_UNAVAILABLE,
            SpoolOperationStatus.STORAGE_EXHAUSTED,
            SpoolOperationStatus.INVALID_READING,
            SpoolOperationStatus.INVALID_SEQUENCE,
            SpoolOperationStatus.STALE_SEQUENCE,
            -> DrainReadingsStatus.STORAGE_UNAVAILABLE
        }
        synchronized(lock) {
            if (activeOwnerUserId == normalizedOwner) {
                if (spoolResult.succeeded) {
                    lastSpoolFailureStatus = null
                    lastSpoolFailureMessage = null
                } else {
                    lastSpoolFailureStatus = spoolResult.status.id
                    lastSpoolFailureMessage = spoolResult.message
                }
            }
        }
        return DrainReadingsResult(
            status = mappedStatus,
            ownerUserId = normalizedOwner,
            readings = spoolResult.entries.map { BufferedStepReading.fromSpoolEntry(it) },
            lastBufferedSequence = spoolResult.lastSequence,
            lastAcknowledgedSequence = spoolResult.lastAcknowledgedSequence,
            message = spoolResult.message,
        )
    }

    /**
     * Appends a raw reading to the durable owner-scoped spool when background
     * service ownership is active.
     *
     * Used as a main-thread fallback if a foreground `EventSink` detaches
     * while an in-flight reading is being posted to the main looper.
     */
    fun bufferReadingIfBackgroundActive(reading: NativeStepReading): BufferedStepReading? {
        var appended: BufferedStepReading? = null
        var projectedUpdate: ProjectedNotificationUpdate? = null
        synchronized(lock) {
            val owner = activeOwnerUserId
            if (sensorOwnership == SensorOwnership.BACKGROUND_SERVICE &&
                isTrackingEnabled &&
                owner != null
            ) {
                appended = appendBufferedReadingLocked(owner, reading)
                if (appended != null &&
                    liveReadingSink == null &&
                    isBackgroundSessionEligibleLocked()
                ) {
                    projectedUpdate = displayProjectionTracker.projectReading(
                        activeOwnerUserId = owner,
                        currentSessionEpoch = confirmedNotificationTracker.sessionEpoch,
                        reading = reading,
                    ).update
                }
            }
        }
        val updateToDispatch = projectedUpdate
        if (updateToDispatch != null) {
            detachedProjectionDispatcher.dispatch(updateToDispatch)
        }
        return appended
    }

    /**
     * Appends a raw reading to the durable owner-scoped native spool for
     * [ownerUserId] only when it matches the active owner.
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
            appendBufferedReadingLocked(normalizedOwner, reading)
        }
    }

    /**
     * Returns an immutable copy of spooled readings for [ownerUserId] without
     * removing them.
     */
    fun peekBufferedReadings(ownerUserId: String?): List<BufferedStepReading> =
        drainBufferedReadings(ownerUserId).readings

    /**
     * Atomically removes durably spooled readings with `sequence <= upToSequence`
     * for [ownerUserId]. Rejects invalid, future, strictly stale, mismatched,
     * or corrupt acknowledgements without touching any other owner's spool.
     */
    fun acknowledgeBufferedReadingsWithStatus(
        ownerUserId: String?,
        upToSequence: Long,
        expectedLastReadingId: String? = null,
    ): AckReadingsResult {
        val normalizedOwner = NativeStepReadingSpool.normalizeOwnerUuid(ownerUserId)
            ?: return AckReadingsResult(
                status = AckReadingsStatus.INVALID_OWNER,
                acknowledgedCount = 0,
                lastAcknowledgedSequence = 0L,
                message = "Owner user ID must be a valid UUID.",
            )
        val spoolResult = readingSpool.acknowledge(
            ownerUserId = normalizedOwner,
            upToSequence = upToSequence,
            expectedLastReadingId = expectedLastReadingId,
        )
        val mappedStatus = when (spoolResult.status) {
            SpoolOperationStatus.OK -> AckReadingsStatus.OK
            SpoolOperationStatus.INVALID_OWNER -> AckReadingsStatus.INVALID_OWNER
            SpoolOperationStatus.INVALID_SEQUENCE -> AckReadingsStatus.INVALID_SEQUENCE
            SpoolOperationStatus.STALE_SEQUENCE -> AckReadingsStatus.STALE_SEQUENCE
            SpoolOperationStatus.CORRUPT_STORAGE,
            SpoolOperationStatus.UNSUPPORTED_SCHEMA,
            -> AckReadingsStatus.CORRUPT_STORAGE
            SpoolOperationStatus.STORAGE_UNAVAILABLE,
            SpoolOperationStatus.STORAGE_EXHAUSTED,
            SpoolOperationStatus.INVALID_READING,
            -> AckReadingsStatus.STORAGE_UNAVAILABLE
        }
        synchronized(lock) {
            if (activeOwnerUserId == normalizedOwner) {
                if (spoolResult.succeeded) {
                    lastSpoolFailureStatus = null
                    lastSpoolFailureMessage = null
                } else if (mappedStatus == AckReadingsStatus.CORRUPT_STORAGE ||
                    mappedStatus == AckReadingsStatus.STORAGE_UNAVAILABLE
                ) {
                    lastSpoolFailureStatus = spoolResult.status.id
                    lastSpoolFailureMessage = spoolResult.message
                }
            }
        }
        return AckReadingsResult(
            status = mappedStatus,
            acknowledgedCount = spoolResult.acknowledgedCount,
            lastAcknowledgedSequence = spoolResult.lastAcknowledgedSequence,
            message = spoolResult.message,
        )
    }

    fun acknowledgeBufferedReadings(
        ownerUserId: String?,
        upToSequence: Long,
    ): Int = acknowledgeBufferedReadingsWithStatus(ownerUserId, upToSequence).acknowledgedCount

    /**
     * Atomically routes every sensor event to either the attached live
     * foreground sink OR the durable owner-scoped native spool — never both.
     */
    private fun handleEngineReading(reading: NativeStepReading) {
        val sink: ((NativeStepReading) -> Unit)?
        val projectedUpdate: ProjectedNotificationUpdate?
        synchronized(lock) {
            val activeSink = liveReadingSink
            if (activeSink != null) {
                sink = activeSink
                projectedUpdate = null
            } else {
                sink = null
                val owner = activeOwnerUserId
                if (sensorOwnership == SensorOwnership.BACKGROUND_SERVICE &&
                    isTrackingEnabled &&
                    owner != null
                ) {
                    val appended = appendBufferedReadingLocked(owner, reading)
                    projectedUpdate = if (appended != null && isBackgroundSessionEligibleLocked()) {
                        displayProjectionTracker.projectReading(
                            activeOwnerUserId = owner,
                            currentSessionEpoch = confirmedNotificationTracker.sessionEpoch,
                            reading = reading,
                        ).update
                    } else {
                        null
                    }
                } else {
                    projectedUpdate = null
                }
            }
        }
        if (sink != null) {
            sink.invoke(reading)
        } else if (projectedUpdate != null) {
            detachedProjectionDispatcher.dispatch(projectedUpdate)
        }
    }

    private fun appendBufferedReadingLocked(
        ownerUserId: String,
        reading: NativeStepReading,
    ): BufferedStepReading? {
        val result = readingSpool.append(ownerUserId, reading)
        if (!result.succeeded || result.entry == null) {
            lastSpoolFailureStatus = result.status.id
            lastSpoolFailureMessage = result.message
            return null
        }
        lastSpoolFailureStatus = null
        lastSpoolFailureMessage = null
        return BufferedStepReading.fromSpoolEntry(result.entry)
    }

    private fun isServiceReadyLocked(): Boolean =
        isServiceRunning &&
            serviceStartPhase == BackgroundServiceStartPhase.READY &&
            isTrackingEnabled &&
            activeOwnerUserId != null &&
            sensorOwnership == SensorOwnership.BACKGROUND_SERVICE &&
            sensorEngine.isListening()

    private fun isBackgroundSessionEligibleLocked(): Boolean =
        isServiceRunning &&
            isTrackingEnabled &&
            activeOwnerUserId != null &&
            (serviceStartPhase == BackgroundServiceStartPhase.READY ||
                serviceStartPhase == BackgroundServiceStartPhase.STARTING)

    private fun isProjectedUpdateStillEligibleLocked(
        update: ProjectedNotificationUpdate,
    ): Boolean =
        liveReadingSink == null &&
            isBackgroundSessionEligibleLocked() &&
            activeOwnerUserId == update.ownerUserId &&
            confirmedNotificationTracker.sessionEpoch == update.sessionEpoch &&
            displayProjectionTracker.isGenerationCurrent(update.projectionGeneration)

    private fun isProjectedUpdateStillValidLockFree(
        update: ProjectedNotificationUpdate,
    ): Boolean =
        liveReadingSink == null &&
            isServiceRunning &&
            isTrackingEnabled &&
            activeOwnerUserId == update.ownerUserId &&
            (serviceStartPhase == BackgroundServiceStartPhase.READY ||
                serviceStartPhase == BackgroundServiceStartPhase.STARTING) &&
            confirmedNotificationTracker.sessionEpoch == update.sessionEpoch &&
            displayProjectionTracker.isGenerationCurrent(update.projectionGeneration)

    private fun currentNotificationRestoreEligibility(): StepNotificationRestoreEligibility {
        val activityPermissionGranted =
            checkPermissionAllowedResult() == StepPermissionManager.PermissionCheckOutcome.ALLOWED
        val notificationPermissionAllowed = notificationManager.isNotificationPermissionAllowed()
        val renderState = notificationManager.currentRenderState()

        return synchronized(lock) {
            val bgActive = isBackgroundSessionEligibleLocked()
            val fgActive = !bgActive &&
                isNotificationChannelAttached &&
                renderState.hasActiveNotification
            StepNotificationRestoreEligibility(
                isBackgroundSessionActive = bgActive,
                isForegroundSessionActive = fgActive,
                activeOwnerUserId = if (bgActive) activeOwnerUserId else null,
                sessionEpoch = confirmedNotificationTracker.sessionEpoch,
                cancelEpoch = renderState.cancelEpoch,
                activityPermissionGranted = activityPermissionGranted,
                notificationPermissionAllowed = notificationPermissionAllowed,
            )
        }
    }

    private fun isNotificationUpdateEligible(): Boolean = synchronized(lock) {
        isBackgroundSessionEligibleLocked() || isNotificationChannelAttached
    }

    private fun resolveNotificationContentForRestore(): StepNotificationContent? {
        val renderedFallback = notificationManager.currentRenderedContent()
        val (bgActive, confirmed, fgAttached) = synchronized(lock) {
            Triple(
                isBackgroundSessionEligibleLocked(),
                confirmedNotificationTracker.lastConfirmedContent,
                isNotificationChannelAttached,
            )
        }
        if (bgActive) {
            return confirmed ?: defaultNotificationContent()
        }
        if (fgAttached) {
            return renderedFallback
        }
        return null
    }

    /**
     * Clears in-memory background session ownership ONLY.
     *
     * Intentionally preserves every owner's durable on-disk [readingSpool] so
     * stopping the foreground service, revoking permission, signing out, or
     * switching accounts never discards unacknowledged offline readings.
     */
    private fun resetOwnerDataLocked() {
        displayProjectionTracker.invalidate()
        confirmedNotificationTracker.resetOnOwnerClear()
        activeOwnerUserId = null
        isTrackingEnabled = false
        lastSpoolFailureStatus = null
        lastSpoolFailureMessage = null
    }

    private fun cancelNotificationSafely() {
        try {
            notificationManager.cancel()
        } catch (_: RuntimeException) {
            // Best-effort cancellation during shutdown.
        }
    }

    private fun invokeServiceStopperSafely(stopper: (() -> Unit)?) {
        if (stopper != null) {
            try {
                stopper.invoke()
                return
            } catch (_: RuntimeException) {
                // Fall through to appContext.stopService().
            }
        }
        try {
            appContext.stopService(
                Intent(appContext, StepTrackingForegroundService::class.java),
            )
        } catch (_: RuntimeException) {
            // stopService() is best-effort and permitted from background.
        }
    }

    companion object {
        const val MAX_BUFFERED_READINGS = NativeStepReadingSpool.DEFAULT_MAX_ENTRIES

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
            rawOwnerId?.trim()?.lowercase(Locale.ROOT)?.takeIf { it.isNotEmpty() }

        fun sanitizeNotificationContent(
            title: String?,
            body: String?,
            displaySnapshot: StepNotificationDisplaySnapshot? = null,
        ): StepNotificationContent? {
            val cleanTitle = title?.trim()?.takeIf { it.isNotEmpty() } ?: return null
            val cleanBody = body?.trim()?.takeIf { it.isNotEmpty() } ?: return null
            return StepNotificationContent(
                title = cleanTitle,
                body = cleanBody,
                displaySnapshot = displaySnapshot,
            )
        }

        fun defaultNotificationContent(): StepNotificationContent = StepNotificationContent(
            title = StepNotificationManager.DEFAULT_TITLE,
            body = StepNotificationManager.FALLBACK_BODY,
        )
    }
}
