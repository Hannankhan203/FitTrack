package com.example.fittrack.steps

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.SystemClock
import com.example.fittrack.MainActivity
import com.example.fittrack.R
import java.text.NumberFormat
import java.util.Locale

/**
 * Outcome returned by [StepNotificationManager.showOrUpdate].
 */
data class StepNotificationUpdateResult(
    val posted: Boolean,
    val deduplicated: Boolean,
    val notificationsEnabled: Boolean,
    val scheduled: Boolean = false,
)

/**
 * Explicit specification of the dismissal broadcast [PendingIntent] attached via
 * `Notification.Builder.setDeleteIntent(...)`.
 */
data class StepNotificationDeleteIntentSpec(
    val packageName: String,
    val receiverClassName: String,
    val action: String,
    val requestCode: Int,
    val flags: Int,
)

/**
 * Pure-Kotlin specification of the private notification presentation and its
 * privacy-safe lockscreen public version.
 */
data class StepNotificationPresentationSpec(
    val title: String,
    val contentText: String,
    val bigText: String,
    val usesBigTextStyle: Boolean,
    val ongoing: Boolean,
    val onlyAlertOnce: Boolean,
    val autoCancel: Boolean,
    val category: String,
    val visibility: Int,
    val publicTitle: String,
    val publicBody: String,
    val publicVisibility: Int,
)

/**
 * Thread-safe snapshot of whether a notification is currently expected to be
 * displayed alongside the monotonic cancellation epoch.
 */
data class StepNotificationRenderState(
    val hasActiveNotification: Boolean,
    val cancelEpoch: Long,
)

/**
 * Snapshot of the most recently posted or queued notification content alongside
 * its monotonic render sequence.
 */
data class StepNotificationVersionedContent(
    val content: StepNotificationContent?,
    val renderSequence: Long,
)

/**
 * Pure-Kotlin leading + trailing notification update coalescer.
 *
 * Locking contract: [lock] protects only internal coalescing/render state.
 * Permission/eligibility checks and [onPosted]/[onCancelled] callbacks are
 * invoked outside [lock] to prevent lock-order inversions with runtime locks.
 */
internal class StepNotificationUpdateCoordinator(
    private val coalesceWindowMs: Long = StepNotificationManager.UPDATE_COALESCE_WINDOW_MS,
    private val elapsedRealtimeMs: () -> Long,
    private val scheduler: StepNotificationRestoreScheduler,
    private val areNotificationsEnabled: () -> Boolean,
    private val isNotificationAllowed: () -> Boolean,
    private val isTrackingEligible: () -> Boolean = { true },
    private val isNotificationCurrentlyPosted: () -> Boolean,
    private val postNotification: (title: String, body: String) -> Unit,
    private val cancelOsNotification: () -> Boolean,
    onPosted: (() -> Unit)? = null,
    onCancelled: (() -> Unit)? = null,
) {
    private val lock = Any()
    private var lastRendered: StepNotificationContent? = null
    private var cancelEpoch: Long = 0L
    private var dismissalEpoch: Long = 0L
    private var coalesceGeneration: Long = 0L
    private var renderSequence: Long = 0L
    private var lastPostElapsedMs: Long? = null
    private var pendingUpdate: PendingUpdate? = null
    private var pendingHandle: Any? = null

    @Volatile
    private var onPostedListener: (() -> Unit)? = onPosted

    @Volatile
    private var onCancelledListener: (() -> Unit)? = onCancelled

    @Volatile
    private var eligibilityChecker: (() -> Boolean) = isTrackingEligible

    fun setLifecycleListeners(
        onPosted: (() -> Unit)?,
        onCancelled: (() -> Unit)?,
    ) {
        onPostedListener = onPosted
        onCancelledListener = onCancelled
    }

    fun setEligibilityChecker(checker: (() -> Boolean)?) {
        eligibilityChecker = checker ?: isTrackingEligible
    }

    fun currentRenderState(): StepNotificationRenderState = synchronized(lock) {
        StepNotificationRenderState(
            hasActiveNotification = lastRendered != null,
            cancelEpoch = cancelEpoch,
        )
    }

    fun currentRenderedContent(): StepNotificationContent? = synchronized(lock) {
        lastRendered
    }

    fun currentRenderSequence(): Long = synchronized(lock) {
        renderSequence
    }

    fun currentLatestContentWithSequence(): StepNotificationVersionedContent = synchronized(lock) {
        StepNotificationVersionedContent(
            content = pendingUpdate?.content ?: lastRendered,
            renderSequence = renderSequence,
        )
    }

    fun showOrUpdate(
        title: String,
        body: String,
        restoreIfDismissed: Boolean = false,
        shouldProceed: (() -> Boolean)? = null,
    ): StepNotificationUpdateResult {
        val osNotificationsEnabled = areNotificationsEnabled()
        if (!osNotificationsEnabled || !isNotificationAllowed()) {
            val handleToCancel: Any?
            synchronized(lock) {
                lastRendered = null
                lastPostElapsedMs = null
                pendingUpdate = null
                coalesceGeneration++
                handleToCancel = pendingHandle
                pendingHandle = null
            }
            if (handleToCancel != null) {
                scheduler.cancel(handleToCancel)
            }
            return StepNotificationUpdateResult(
                posted = false,
                deduplicated = false,
                notificationsEnabled = osNotificationsEnabled,
                scheduled = false,
            )
        }

        if (!eligibilityChecker()) {
            val handleToCancel: Any?
            synchronized(lock) {
                pendingUpdate = null
                coalesceGeneration++
                handleToCancel = pendingHandle
                pendingHandle = null
            }
            if (handleToCancel != null) {
                scheduler.cancel(handleToCancel)
            }
            return StepNotificationUpdateResult(
                posted = false,
                deduplicated = false,
                notificationsEnabled = osNotificationsEnabled,
                scheduled = false,
            )
        }

        if (shouldProceed != null && !shouldProceed()) {
            return StepNotificationUpdateResult(
                posted = false,
                deduplicated = false,
                notificationsEnabled = osNotificationsEnabled,
                scheduled = false,
            )
        }

        val nextContent = StepNotificationContent(title = title, body = body)
        var didPost = false
        var handleToCancel: Any? = null

        val result = synchronized(lock) {
            if (shouldProceed != null && !shouldProceed()) {
                return@synchronized StepNotificationUpdateResult(
                    posted = false,
                    deduplicated = false,
                    notificationsEnabled = true,
                    scheduled = false,
                )
            }
            val currentPending = pendingUpdate
            if (currentPending != null) {
                if (lastRendered == nextContent && !restoreIfDismissed) {
                    // Content reverted back to what is already displayed; cancel pending update.
                    pendingUpdate = null
                    coalesceGeneration++
                    handleToCancel = pendingHandle
                    pendingHandle = null
                    return@synchronized StepNotificationUpdateResult(
                        posted = false,
                        deduplicated = true,
                        notificationsEnabled = true,
                        scheduled = false,
                    )
                }
                if (currentPending.content == nextContent &&
                    (!restoreIfDismissed || currentPending.restoreIfDismissed)
                ) {
                    return@synchronized StepNotificationUpdateResult(
                        posted = false,
                        deduplicated = true,
                        notificationsEnabled = true,
                        scheduled = false,
                    )
                }
            } else if (lastRendered == nextContent) {
                val missing = restoreIfDismissed && !isNotificationCurrentlyPosted()
                if (!missing) {
                    return@synchronized StepNotificationUpdateResult(
                        posted = false,
                        deduplicated = true,
                        notificationsEnabled = true,
                        scheduled = false,
                    )
                }
            }

            if (shouldProceed != null && !shouldProceed()) {
                return@synchronized StepNotificationUpdateResult(
                    posted = false,
                    deduplicated = false,
                    notificationsEnabled = true,
                    scheduled = false,
                )
            }

            val nowMs = elapsedRealtimeMs()
            val lastPost = lastPostElapsedMs
            val elapsedSinceLastPost = if (lastPost == null) {
                Long.MAX_VALUE
            } else {
                (nowMs - lastPost).coerceAtLeast(0L)
            }

            if (lastPost == null || elapsedSinceLastPost >= coalesceWindowMs) {
                pendingUpdate = null
                coalesceGeneration++
                handleToCancel = pendingHandle
                pendingHandle = null

                postNotification(title, body)
                lastRendered = nextContent
                lastPostElapsedMs = nowMs
                renderSequence++
                didPost = true
                StepNotificationUpdateResult(
                    posted = true,
                    deduplicated = false,
                    notificationsEnabled = true,
                    scheduled = false,
                )
            } else {
                val remainingDelayMs = (coalesceWindowMs - elapsedSinceLastPost).coerceAtLeast(1L)
                val combinedRestore = (currentPending?.restoreIfDismissed == true) || restoreIfDismissed
                val targetGeneration = if (pendingHandle != null) {
                    coalesceGeneration
                } else {
                    ++coalesceGeneration
                }
                pendingUpdate = PendingUpdate(
                    content = nextContent,
                    restoreIfDismissed = combinedRestore,
                    expectedCancelEpoch = cancelEpoch,
                    expectedDismissalEpoch = dismissalEpoch,
                    coalesceGeneration = targetGeneration,
                    shouldProceed = shouldProceed,
                )
                renderSequence++
                if (pendingHandle == null) {
                    pendingHandle = scheduler.schedule(remainingDelayMs) {
                        flushPendingUpdate(targetGeneration)
                    }
                }
                StepNotificationUpdateResult(
                    posted = false,
                    deduplicated = false,
                    notificationsEnabled = true,
                    scheduled = true,
                )
            }
        }

        if (handleToCancel != null) {
            scheduler.cancel(handleToCancel)
        }
        if (didPost) {
            onPostedListener?.invoke()
        }
        return result
    }

    /**
     * Immediately reposts the notification following a verified Point 1 dismissal
     * without entering the ordinary update coalescing window.
     */
    fun repostAfterDismissal(
        title: String,
        body: String,
        expectedCancelEpoch: Long,
    ): Boolean {
        if (!isNotificationAllowed()) {
            val handleToCancel: Any?
            synchronized(lock) {
                lastRendered = null
                lastPostElapsedMs = null
                pendingUpdate = null
                coalesceGeneration++
                handleToCancel = pendingHandle
                pendingHandle = null
            }
            if (handleToCancel != null) {
                scheduler.cancel(handleToCancel)
            }
            return false
        }

        var handleToCancel: Any? = null
        val posted = try {
            synchronized(lock) {
                if (cancelEpoch != expectedCancelEpoch || lastRendered == null) {
                    return@synchronized false
                }
                pendingUpdate = null
                coalesceGeneration++
                handleToCancel = pendingHandle
                pendingHandle = null
                postNotification(title, body)
                lastRendered = StepNotificationContent(title = title, body = body)
                lastPostElapsedMs = elapsedRealtimeMs()
                renderSequence++
                true
            }
        } catch (_: SecurityException) {
            false
        } catch (_: RuntimeException) {
            false
        }
        if (handleToCancel != null) {
            scheduler.cancel(handleToCancel)
        }
        return posted
    }

    /**
     * Cancels the ongoing notification, invalidates any deferred coalesced
     * updates, and notifies restoration listeners outside [lock].
     */
    fun cancel(): Boolean {
        var handleToCancel: Any?
        val cancelled = synchronized(lock) {
            lastRendered = null
            lastPostElapsedMs = null
            cancelEpoch++
            coalesceGeneration++
            pendingUpdate = null
            handleToCancel = pendingHandle
            pendingHandle = null
            cancelOsNotification()
        }
        if (handleToCancel != null) {
            scheduler.cancel(handleToCancel)
        }
        onCancelledListener?.invoke()
        return cancelled
    }

    /**
     * Marks foreground-service promotion as rendered and clears any obsolete
     * pending trailing update.
     */
    fun markRendered(title: String, body: String) {
        val handleToCancel: Any?
        synchronized(lock) {
            lastRendered = StepNotificationContent(title = title, body = body)
            lastPostElapsedMs = elapsedRealtimeMs()
            renderSequence++
            pendingUpdate = null
            coalesceGeneration++
            handleToCancel = pendingHandle
            pendingHandle = null
        }
        if (handleToCancel != null) {
            scheduler.cancel(handleToCancel)
        }
        onPostedListener?.invoke()
    }

    /**
     * Invalidates any pre-dismissal deferred coalesced update so it cannot
     * resurrect a notification that the user manually dismissed.
     */
    fun onNotificationDismissed() {
        val handleToCancel: Any?
        synchronized(lock) {
            dismissalEpoch++
            coalesceGeneration++
            pendingUpdate = null
            handleToCancel = pendingHandle
            pendingHandle = null
        }
        if (handleToCancel != null) {
            scheduler.cancel(handleToCancel)
        }
    }

    /**
     * Clears any queued trailing update without altering [lastRendered] or [cancelEpoch].
     */
    fun clearPendingUpdates() {
        val handleToCancel: Any?
        synchronized(lock) {
            coalesceGeneration++
            pendingUpdate = null
            handleToCancel = pendingHandle
            pendingHandle = null
        }
        if (handleToCancel != null) {
            scheduler.cancel(handleToCancel)
        }
    }

    private fun flushPendingUpdate(expectedGeneration: Long) {
        val shouldCheck = synchronized(lock) {
            expectedGeneration == coalesceGeneration && pendingUpdate != null
        }
        if (!shouldCheck) {
            return
        }

        if (!isNotificationAllowed()) {
            synchronized(lock) {
                if (coalesceGeneration == expectedGeneration) {
                    lastRendered = null
                    lastPostElapsedMs = null
                    pendingUpdate = null
                    pendingHandle = null
                }
            }
            return
        }

        if (!eligibilityChecker()) {
            synchronized(lock) {
                if (coalesceGeneration == expectedGeneration) {
                    pendingUpdate = null
                    pendingHandle = null
                }
            }
            return
        }

        var didPost = false
        synchronized(lock) {
            if (coalesceGeneration != expectedGeneration) {
                return@synchronized
            }
            val update = pendingUpdate ?: return@synchronized
            pendingUpdate = null
            pendingHandle = null
            if (cancelEpoch != update.expectedCancelEpoch ||
                dismissalEpoch != update.expectedDismissalEpoch
            ) {
                return@synchronized
            }
            if (update.shouldProceed != null && !update.shouldProceed.invoke()) {
                return@synchronized
            }
            if (lastRendered == update.content) {
                val missing = update.restoreIfDismissed && !isNotificationCurrentlyPosted()
                if (!missing) {
                    return@synchronized
                }
            }
            try {
                postNotification(update.content.title, update.content.body)
                lastRendered = update.content
                lastPostElapsedMs = elapsedRealtimeMs()
                renderSequence++
                didPost = true
            } catch (_: SecurityException) {
                // Permission was revoked concurrently; fail closed without crashing.
            } catch (_: RuntimeException) {
                // Ignore transient NotificationManager failures safely.
            }
        }
        if (didPost) {
            onPostedListener?.invoke()
        }
    }

    private data class PendingUpdate(
        val content: StepNotificationContent,
        val restoreIfDismissed: Boolean,
        val expectedCancelEpoch: Long,
        val expectedDismissalEpoch: Long,
        val coalesceGeneration: Long,
        val shouldProceed: (() -> Boolean)? = null,
    )
}

/**
 * Reusable Android-native manager for FitTrack's ongoing step-count notification.
 *
 * Designed without Flutter dependencies so Point 6's foreground service can reuse
 * [buildNotification], [CHANNEL_ID], and [NOTIFICATION_ID] directly via
 * `Service.startForeground(...)`.
 */
class StepNotificationManager(
    context: Context,
) {
    private val appContext: Context = context.applicationContext
    private val notificationManager: NotificationManager? =
        appContext.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager

    private val updateCoordinator = StepNotificationUpdateCoordinator(
        coalesceWindowMs = UPDATE_COALESCE_WINDOW_MS,
        elapsedRealtimeMs = { SystemClock.elapsedRealtime() },
        scheduler = MainLooperNotificationRestoreScheduler(),
        areNotificationsEnabled = ::areNotificationsEnabled,
        isNotificationAllowed = ::isNotificationPermissionAllowed,
        isNotificationCurrentlyPosted = ::isNotificationCurrentlyPosted,
        postNotification = { title, body ->
            val manager = notificationManager
                ?: throw IllegalStateException("NotificationManager is unavailable.")
            ensureChannel()
            val notification = buildNotification(title = title, body = body)
            manager.notify(NOTIFICATION_ID, notification)
        },
        cancelOsNotification = {
            val manager = notificationManager ?: return@StepNotificationUpdateCoordinator false
            manager.cancel(NOTIFICATION_ID)
            true
        },
    )

    fun setLifecycleListeners(
        onPosted: (() -> Unit)?,
        onCancelled: (() -> Unit)?,
    ) {
        updateCoordinator.setLifecycleListeners(onPosted = onPosted, onCancelled = onCancelled)
    }

    fun setUpdateEligibilityChecker(checker: (() -> Boolean)?) {
        updateCoordinator.setEligibilityChecker(checker)
    }

    /**
     * Ensures the low-importance notification channel exists on Android API 26+.
     * Safe to invoke repeatedly.
     */
    fun ensureChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            return
        }
        val manager = notificationManager ?: return
        val existing = manager.getNotificationChannel(CHANNEL_ID)
        if (existing != null) {
            return
        }
        val channel = NotificationChannel(
            CHANNEL_ID,
            CHANNEL_NAME,
            NotificationManager.IMPORTANCE_LOW,
        ).apply {
            description = CHANNEL_DESCRIPTION
            setSound(null, null)
            enableVibration(false)
            enableLights(false)
            setShowBadge(false)
            lockscreenVisibility = Notification.VISIBILITY_PRIVATE
        }
        manager.createNotificationChannel(channel)
    }

    /**
     * Returns whether notifications are enabled for FitTrack at the OS app level.
     */
    fun areNotificationsEnabled(): Boolean {
        val manager = notificationManager ?: return false
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            manager.areNotificationsEnabled()
        } else {
            true
        }
    }

    /**
     * Returns whether both app-level notifications and API 33+ runtime
     * `POST_NOTIFICATIONS` permission currently allow delivery.
     */
    fun isNotificationPermissionAllowed(): Boolean {
        if (!areNotificationsEnabled()) {
            return false
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val granted = try {
                appContext.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
                    PackageManager.PERMISSION_GRANTED
            } catch (_: RuntimeException) {
                false
            }
            if (!granted) {
                return false
            }
        }
        return true
    }

    fun currentRenderState(): StepNotificationRenderState = updateCoordinator.currentRenderState()

    fun currentRenderedContent(): StepNotificationContent? = updateCoordinator.currentRenderedContent()

    fun currentRenderSequence(): Long = updateCoordinator.currentRenderSequence()

    fun currentLatestContentWithSequence(): StepNotificationVersionedContent =
        updateCoordinator.currentLatestContentWithSequence()

    /**
     * Builds the ongoing step-tracking notification without posting it.
     *
     * Reusable by future foreground-service components (Point 6) so notification
     * identity, privacy visibility, tap behavior, and dismissal tracking stay consistent.
     */
    fun buildNotification(
        title: String = DEFAULT_TITLE,
        body: String = FALLBACK_BODY,
    ): Notification {
        ensureChannel()
        val presentation = buildPresentationSpec(title = title, body = body)
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(appContext, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(appContext)
                .setPriority(Notification.PRIORITY_LOW)
                .setSound(null)
                .setVibrate(null)
                .setDefaults(0)
        }

        builder
            .setSmallIcon(R.drawable.ic_stat_fittrack)
            .setContentTitle(presentation.title)
            .setContentText(presentation.contentText)
            .setCategory(presentation.category)
            .setOngoing(presentation.ongoing)
            .setOnlyAlertOnce(presentation.onlyAlertOnce)
            .setAutoCancel(presentation.autoCancel)
            .setShowWhen(false)
            .setVisibility(presentation.visibility)
            .setPublicVersion(buildPublicVersion(presentation))
            .setContentIntent(createContentIntent())
            .setDeleteIntent(createDeleteIntent())

        if (presentation.usesBigTextStyle) {
            builder.setStyle(Notification.BigTextStyle().bigText(presentation.bigText))
        }

        return builder.build()
    }

    /**
     * Displays or updates the single ongoing step-tracking notification using
     * leading + 500 ms trailing coalescing.
     *
     * The first eligible update posts immediately; rapid updates within
     * [UPDATE_COALESCE_WINDOW_MS] coalesce so only the newest content posts at the
     * trailing edge without triggering Android's rate limiter.
     */
    fun showOrUpdate(
        title: String = DEFAULT_TITLE,
        body: String = FALLBACK_BODY,
        restoreIfDismissed: Boolean = false,
        shouldProceed: (() -> Boolean)? = null,
    ): StepNotificationUpdateResult = updateCoordinator.showOrUpdate(
        title = title,
        body = body,
        restoreIfDismissed = restoreIfDismissed,
        shouldProceed = shouldProceed,
    )

    /**
     * Explicitly reposts the notification following a verified manual dismissal,
     * bypassing [StepNotificationUpdateCoordinator] coalescing delays and
     * unchanged-content deduplication.
     */
    fun repostAfterDismissal(
        title: String = DEFAULT_TITLE,
        body: String = FALLBACK_BODY,
        expectedCancelEpoch: Long,
    ): Boolean = updateCoordinator.repostAfterDismissal(
        title = title,
        body = body,
        expectedCancelEpoch = expectedCancelEpoch,
    )

    /**
     * Cancels the ongoing step-tracking notification, clears coalescing and
     * deduplication state, and notifies restoration listeners.
     */
    fun cancel(): Boolean = updateCoordinator.cancel()

    /**
     * Synchronizes the deduplication cache after content is posted directly via
     * `Service.startForeground(...)` so subsequent [showOrUpdate] calls detect
     * identical content without a redundant update and any obsolete pending
     * dismissal restoration is invalidated.
     */
    fun markRendered(
        title: String,
        body: String,
    ) {
        updateCoordinator.markRendered(title = title, body = body)
    }

    fun onNotificationDismissed() {
        updateCoordinator.onNotificationDismissed()
    }

    fun clearPendingUpdates() {
        updateCoordinator.clearPendingUpdates()
    }

    private fun isNotificationCurrentlyPosted(): Boolean {
        val manager = notificationManager ?: return true
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) {
            return true
        }
        return try {
            manager.activeNotifications.any { it.id == NOTIFICATION_ID }
        } catch (_: RuntimeException) {
            // Avoid spamming notify() if an OEM build restricts activeNotifications inspection.
            true
        }
    }

    private fun buildPublicVersion(
        presentation: StepNotificationPresentationSpec = buildPresentationSpec(),
    ): Notification {
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(appContext, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(appContext)
                .setPriority(Notification.PRIORITY_LOW)
                .setSound(null)
                .setVibrate(null)
                .setDefaults(0)
        }

        return builder
            .setSmallIcon(R.drawable.ic_stat_fittrack)
            .setContentTitle(presentation.publicTitle)
            .setContentText(presentation.publicBody)
            .setCategory(presentation.category)
            .setOngoing(presentation.ongoing)
            .setOnlyAlertOnce(presentation.onlyAlertOnce)
            .setAutoCancel(presentation.autoCancel)
            .setShowWhen(false)
            .setVisibility(presentation.publicVisibility)
            .build()
    }

    private fun createContentIntent(): PendingIntent {
        val intent = Intent(appContext, MainActivity::class.java).apply {
            action = Intent.ACTION_MAIN
            addCategory(Intent.CATEGORY_LAUNCHER)
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val flags = pendingIntentFlags(Build.VERSION.SDK_INT)
        return PendingIntent.getActivity(
            appContext,
            CONTENT_INTENT_REQUEST_CODE,
            intent,
            flags,
        )
    }

    private fun createDeleteIntent(): PendingIntent {
        val spec = buildDeleteIntentSpec(
            packageName = appContext.packageName,
            sdkInt = Build.VERSION.SDK_INT,
        )
        val intent = Intent(appContext, StepNotificationDismissReceiver::class.java).apply {
            action = spec.action
            `package` = spec.packageName
        }
        return PendingIntent.getBroadcast(
            appContext,
            spec.requestCode,
            intent,
            spec.flags,
        )
    }

    companion object {
        const val CHANNEL_ID = "fittrack_step_tracking"
        const val NOTIFICATION_ID = 41001
        const val UPDATE_COALESCE_WINDOW_MS = 500L

        const val DEFAULT_TITLE = "FitTrack step tracking active"
        const val FALLBACK_BODY = "Listening for steps today"
        const val PUBLIC_BODY = "Automatic step tracking is active"

        private const val CHANNEL_NAME = "Step tracking"
        private const val CHANNEL_DESCRIPTION =
            "Displays your daily step count while automatic step tracking is active."
        const val CONTENT_INTENT_REQUEST_CODE = 41002
        const val DELETE_INTENT_REQUEST_CODE = 41003

        fun pendingIntentFlags(sdkInt: Int): Int =
            if (sdkInt >= Build.VERSION_CODES.M) {
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
            } else {
                PendingIntent.FLAG_UPDATE_CURRENT
            }

        fun buildDeleteIntentSpec(
            packageName: String,
            sdkInt: Int,
        ): StepNotificationDeleteIntentSpec = StepNotificationDeleteIntentSpec(
            packageName = packageName,
            receiverClassName = StepNotificationDismissReceiver::class.java.name,
            action = StepNotificationDismissReceiver.ACTION_NOTIFICATION_DISMISSED,
            requestCode = DELETE_INTENT_REQUEST_CODE,
            flags = pendingIntentFlags(sdkInt),
        )

        fun buildPresentationSpec(
            title: String = DEFAULT_TITLE,
            body: String = FALLBACK_BODY,
        ): StepNotificationPresentationSpec {
            val normalized = StepNotificationContent.normalize(title = title, body = body)
            return StepNotificationPresentationSpec(
                title = normalized.title,
                contentText = normalized.body,
                bigText = normalized.body,
                usesBigTextStyle = true,
                ongoing = true,
                onlyAlertOnce = true,
                autoCancel = false,
                category = Notification.CATEGORY_STATUS,
                visibility = Notification.VISIBILITY_PRIVATE,
                publicTitle = DEFAULT_TITLE,
                publicBody = PUBLIC_BODY,
                publicVisibility = Notification.VISIBILITY_PUBLIC,
            )
        }

        /**
         * Formats the notification body for [stepCount].
         *
         * Returns [FALLBACK_BODY] when [stepCount] is null or negative so no zero
         * step count is ever fabricated.
         */
        fun formatBody(stepCount: Int?): String {
            if (stepCount == null || stepCount < 0) {
                return FALLBACK_BODY
            }
            val formatted = NumberFormat.getIntegerInstance(Locale.getDefault()).format(stepCount)
            return "$formatted steps today"
        }
    }
}
