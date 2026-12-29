package com.example.fittrack.steps

import android.os.Handler
import android.os.Looper

/**
 * Scheduling abstraction for delayed notification restoration so production uses
 * Android's main-looper [Handler] while JUnit tests can advance virtual time
 * deterministically without real sleeps.
 */
interface StepNotificationRestoreScheduler {
    fun schedule(delayMs: Long, action: () -> Unit): Any

    fun cancel(handle: Any)
}

/**
 * Production [StepNotificationRestoreScheduler] backed by `Handler(Looper.getMainLooper())`.
 */
class MainLooperNotificationRestoreScheduler : StepNotificationRestoreScheduler {
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun schedule(delayMs: Long, action: () -> Unit): Any {
        val runnable = Runnable { action() }
        mainHandler.postDelayed(runnable, delayMs)
        return runnable
    }

    override fun cancel(handle: Any) {
        if (handle is Runnable) {
            mainHandler.removeCallbacks(handle)
        }
    }
}

/**
 * Snapshot of current runtime, permission, and notification state used to validate
 * whether a dismissed step-tracking notification is eligible for restoration.
 */
data class StepNotificationRestoreEligibility(
    val isBackgroundSessionActive: Boolean,
    val isForegroundSessionActive: Boolean,
    val activeOwnerUserId: String?,
    val sessionEpoch: Long,
    val cancelEpoch: Long,
    val activityPermissionGranted: Boolean,
    val notificationPermissionAllowed: Boolean,
) {
    val isEligibleForBackground: Boolean
        get() = isBackgroundSessionActive &&
            activeOwnerUserId != null &&
            activityPermissionGranted &&
            notificationPermissionAllowed

    val isEligibleForForegroundOnly: Boolean
        get() = !isBackgroundSessionActive &&
            isForegroundSessionActive &&
            activityPermissionGranted &&
            notificationPermissionAllowed

    val isEligible: Boolean
        get() = isEligibleForBackground || isEligibleForForegroundOnly
}

/**
 * Coordinates debounced ~5-second native restoration of FitTrack's persistent
 * step-tracking notification after manual user dismissal.
 *
 * Locking contract: [lock] guards ONLY internal generation and pending-handle state.
 * External callbacks ([eligibilityProvider], [contentResolver], [notificationReposter])
 * are always invoked outside [lock] to prevent deadlocks and lock-order inversions.
 */
class StepNotificationRestoreCoordinator(
    private val scheduler: StepNotificationRestoreScheduler =
        MainLooperNotificationRestoreScheduler(),
    private val delayMs: Long = RESTORE_DELAY_MS,
    private val eligibilityProvider: () -> StepNotificationRestoreEligibility,
    private val contentResolver: () -> StepNotificationContent?,
    private val notificationReposter: (content: StepNotificationContent, expectedCancelEpoch: Long) -> Boolean,
) {
    private val lock = Any()
    private var generation: Long = 0L
    private var pendingHandle: Any? = null
    private var pendingToken: PendingRestoreToken? = null

    val hasPendingRestore: Boolean
        get() = synchronized(lock) { pendingHandle != null }

    /**
     * Handles a manual notification dismissal event.
     *
     * Validates current eligibility, cancels any prior pending timer (debouncing
     * rapid dismissals), and schedules a single restoration [delayMs] later.
     */
    fun onNotificationDismissed(): Boolean {
        val eligibility = eligibilityProvider()
        if (!eligibility.isEligible) {
            invalidatePendingRestore()
            return false
        }

        val scheduledGeneration: Long
        val previousHandle: Any?
        synchronized(lock) {
            previousHandle = pendingHandle
            pendingHandle = null
            scheduledGeneration = ++generation
            val token = PendingRestoreToken(
                generation = scheduledGeneration,
                isBackgroundSession = eligibility.isBackgroundSessionActive,
                activeOwnerUserId = eligibility.activeOwnerUserId,
                sessionEpoch = eligibility.sessionEpoch,
                cancelEpoch = eligibility.cancelEpoch,
            )
            pendingToken = token
            pendingHandle = scheduler.schedule(delayMs) {
                runScheduledRestore(scheduledGeneration)
            }
        }
        if (previousHandle != null) {
            scheduler.cancel(previousHandle)
        }
        return true
    }

    /**
     * Cancels any pending restoration and invalidates its generation token.
     *
     * Called on fresh successful notification posts, `markRendered()`, explicit
     * notification cancellations, tracking disable, permission revocation,
     * sign-out, owner switches, and session teardown.
     */
    fun invalidatePendingRestore() {
        val handleToCancel: Any?
        synchronized(lock) {
            generation++
            handleToCancel = pendingHandle
            pendingHandle = null
            pendingToken = null
        }
        if (handleToCancel != null) {
            scheduler.cancel(handleToCancel)
        }
    }

    private fun runScheduledRestore(scheduledGeneration: Long) {
        val token: PendingRestoreToken? = synchronized(lock) {
            if (scheduledGeneration != generation) {
                return@synchronized null
            }
            pendingHandle = null
            val captured = pendingToken
            pendingToken = null
            captured
        }
        if (token == null) {
            return
        }

        val currentEligibility = eligibilityProvider()
        if (!currentEligibility.isEligible || !matchesCapturedContext(token, currentEligibility)) {
            return
        }

        val latestContent = contentResolver() ?: return
        if (!isGenerationCurrent(scheduledGeneration)) {
            return
        }

        notificationReposter(latestContent, token.cancelEpoch)
    }

    private fun isGenerationCurrent(expectedGeneration: Long): Boolean = synchronized(lock) {
        expectedGeneration == generation
    }

    private fun matchesCapturedContext(
        captured: PendingRestoreToken,
        current: StepNotificationRestoreEligibility,
    ): Boolean {
        if (current.cancelEpoch != captured.cancelEpoch) {
            return false
        }
        if (current.sessionEpoch != captured.sessionEpoch) {
            return false
        }
        if (current.activeOwnerUserId != captured.activeOwnerUserId) {
            return false
        }
        if (captured.isBackgroundSession && !current.isBackgroundSessionActive) {
            return false
        }
        return true
    }

    private data class PendingRestoreToken(
        val generation: Long,
        val isBackgroundSession: Boolean,
        val activeOwnerUserId: String?,
        val sessionEpoch: Long,
        val cancelEpoch: Long,
    )

    companion object {
        const val RESTORE_DELAY_MS = 5_000L
    }
}
