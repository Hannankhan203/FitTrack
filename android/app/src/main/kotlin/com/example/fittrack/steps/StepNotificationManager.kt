package com.example.fittrack.steps

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.drawable.Icon
import android.os.Build
import android.os.SystemClock
import android.view.View
import android.widget.RemoteViews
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
 * Explicit specification of the action [PendingIntent] attached via
 * `Notification.Builder.addAction(...)` to open FitTrack's Daily Steps screen.
 */
data class StepNotificationActionIntentSpec(
    val packageName: String,
    val activityClassName: String,
    val action: String,
    val destinationKey: String,
    val destinationValue: String,
    val requestCode: Int,
    val flags: Int,
)

/**
 * Pure-Kotlin view specification for FitTrack's compact notification state.
 */
data class StepCompactNotificationViewSpec(
    val hasStepCount: Boolean,
    val stepCountText: String,
    val secondaryText: String,
    val fallbackText: String,
    val showProgressBar: Boolean,
    val progressPercent: Int,
    val showPercent: Boolean,
    val percentText: String,
)

/**
 * Pure-Kotlin view specification for FitTrack's expanded notification dashboard.
 */
data class StepExpandedNotificationViewSpec(
    val hasStepCount: Boolean,
    val stepCountText: String,
    val subtitle: String,
    val fallbackText: String,
    val showPercentChip: Boolean,
    val percentChipText: String,
    val showProgressBar: Boolean,
    val progressPercent: Int,
    val goalStatusText: String,
    val showGoalTarget: Boolean,
    val goalTargetText: String,
    val distanceValue: String,
    val caloriesValue: String,
    val remainingLabel: String,
    val remainingValue: String,
    val goalReached: Boolean,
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
    val usesDecoratedCustomViewStyle: Boolean,
    val ongoing: Boolean,
    val onlyAlertOnce: Boolean,
    val autoCancel: Boolean,
    val category: String,
    val visibility: Int,
    val publicTitle: String,
    val publicBody: String,
    val publicVisibility: Int,
    val compactSpec: StepCompactNotificationViewSpec,
    val expandedSpec: StepExpandedNotificationViewSpec,
    val hasOpenDailyStepsAction: Boolean,
    val openDailyStepsActionLabel: String,
    val openDailyStepsRequestCode: Int,
    val groupKey: String = StepNotificationManager.NOTIFICATION_GROUP_KEY,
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
    private val postNotification: (title: String, body: String) -> Unit = { _, _ -> },
    private val cancelOsNotification: () -> Boolean,
    onPosted: (() -> Unit)? = null,
    onCancelled: (() -> Unit)? = null,
    private val postContent: ((content: StepNotificationContent) -> Unit)? = null,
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
        displaySnapshot: StepNotificationDisplaySnapshot? = null,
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

        val nextContent = StepNotificationContent(
            title = title,
            body = body,
            displaySnapshot = displaySnapshot,
        )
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

                invokePost(nextContent)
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
        displaySnapshot: StepNotificationDisplaySnapshot? = null,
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

        val content = StepNotificationContent(
            title = title,
            body = body,
            displaySnapshot = displaySnapshot,
        )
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
                invokePost(content)
                lastRendered = content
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
    fun markRendered(
        title: String,
        body: String,
        displaySnapshot: StepNotificationDisplaySnapshot? = null,
    ) {
        val handleToCancel: Any?
        synchronized(lock) {
            lastRendered = StepNotificationContent(
                title = title,
                body = body,
                displaySnapshot = displaySnapshot,
            )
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

    private fun invokePost(content: StepNotificationContent) {
        val richPoster = postContent
        if (richPoster != null) {
            richPoster(content)
        } else {
            postNotification(content.title, content.body)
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
                invokePost(update.content)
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
 * Designed without Flutter dependencies so foreground-service promotion can
 * reuse [buildNotification], [CHANNEL_ID], and [NOTIFICATION_ID] directly via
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
        cancelOsNotification = {
            val manager = notificationManager ?: return@StepNotificationUpdateCoordinator false
            manager.cancel(NOTIFICATION_ID)
            true
        },
        postContent = { content ->
            val manager = notificationManager
                ?: throw IllegalStateException("NotificationManager is unavailable.")
            ensureChannel()
            val notification = buildNotification(
                title = content.title,
                body = content.body,
                displaySnapshot = content.displaySnapshot,
            )
            manager.notify(NOTIFICATION_ID, notification)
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
     * Uses [Notification.DecoratedCustomViewStyle] with compact and expanded
     * `RemoteViews` on Android API 24+ and falls back to [Notification.BigTextStyle]
     * on older API levels or if custom view inflation fails.
     */
    fun buildNotification(
        title: String = DEFAULT_TITLE,
        body: String = FALLBACK_BODY,
        displaySnapshot: StepNotificationDisplaySnapshot? = null,
    ): Notification {
        ensureChannel()
        val presentation = buildPresentationSpec(
            title = title,
            body = body,
            displaySnapshot = displaySnapshot,
            sdkInt = Build.VERSION.SDK_INT,
        )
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
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.KITKAT_WATCH) {
            builder.setGroup(presentation.groupKey)
        }

        attachOpenDailyStepsAction(builder, presentation)

        val customStyled = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N &&
            presentation.usesDecoratedCustomViewStyle
        ) {
            try {
                val compactViews = buildCompactRemoteViews(presentation.compactSpec)
                val expandedViews = buildExpandedRemoteViews(presentation.expandedSpec)
                builder
                    .setStyle(Notification.DecoratedCustomViewStyle())
                    .setCustomContentView(compactViews)
                    .setCustomBigContentView(expandedViews)
                true
            } catch (_: Exception) {
                false
            }
        } else {
            false
        }

        if (!customStyled) {
            builder.setStyle(Notification.BigTextStyle().bigText(presentation.bigText))
        }

        return builder.build()
    }

    /**
     * Displays or updates the single ongoing step-tracking notification using
     * leading + 500 ms trailing coalescing.
     */
    fun showOrUpdate(
        title: String = DEFAULT_TITLE,
        body: String = FALLBACK_BODY,
        displaySnapshot: StepNotificationDisplaySnapshot? = null,
        restoreIfDismissed: Boolean = false,
        shouldProceed: (() -> Boolean)? = null,
    ): StepNotificationUpdateResult = updateCoordinator.showOrUpdate(
        title = title,
        body = body,
        displaySnapshot = displaySnapshot,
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
        displaySnapshot: StepNotificationDisplaySnapshot? = null,
        expectedCancelEpoch: Long,
    ): Boolean = updateCoordinator.repostAfterDismissal(
        title = title,
        body = body,
        displaySnapshot = displaySnapshot,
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
        displaySnapshot: StepNotificationDisplaySnapshot? = null,
    ) {
        updateCoordinator.markRendered(
            title = title,
            body = body,
            displaySnapshot = displaySnapshot,
        )
    }

    fun onNotificationDismissed() {
        updateCoordinator.onNotificationDismissed()
    }

    fun clearPendingUpdates() {
        updateCoordinator.clearPendingUpdates()
    }

    private fun buildCompactRemoteViews(
        spec: StepCompactNotificationViewSpec,
    ): RemoteViews = RemoteViews(appContext.packageName, R.layout.notification_step_compact).apply {
        if (spec.hasStepCount) {
            setViewVisibility(R.id.notif_compact_steps, View.VISIBLE)
            setViewVisibility(R.id.notif_compact_steps_label, View.VISIBLE)
            setTextViewText(R.id.notif_compact_steps, spec.stepCountText)
            if (spec.secondaryText.isNotEmpty()) {
                setViewVisibility(R.id.notif_compact_secondary, View.VISIBLE)
                setTextViewText(R.id.notif_compact_secondary, spec.secondaryText)
            } else {
                setViewVisibility(R.id.notif_compact_secondary, View.GONE)
            }
            if (spec.showPercent && spec.percentText.isNotEmpty()) {
                setViewVisibility(R.id.notif_compact_percent, View.VISIBLE)
                setTextViewText(R.id.notif_compact_percent, spec.percentText)
            } else {
                setViewVisibility(R.id.notif_compact_percent, View.GONE)
            }
            setViewVisibility(R.id.notif_compact_fallback, View.GONE)
            if (spec.showProgressBar) {
                setViewVisibility(R.id.notif_compact_progress, View.VISIBLE)
                setProgressBar(R.id.notif_compact_progress, 100, spec.progressPercent, false)
            } else {
                setViewVisibility(R.id.notif_compact_progress, View.GONE)
            }
        } else {
            setViewVisibility(R.id.notif_compact_steps, View.GONE)
            setViewVisibility(R.id.notif_compact_steps_label, View.GONE)
            setViewVisibility(R.id.notif_compact_secondary, View.GONE)
            setViewVisibility(R.id.notif_compact_percent, View.GONE)
            setViewVisibility(R.id.notif_compact_progress, View.GONE)
            setViewVisibility(R.id.notif_compact_fallback, View.VISIBLE)
            setTextViewText(R.id.notif_compact_fallback, spec.fallbackText)
        }
    }

    private fun buildExpandedRemoteViews(
        spec: StepExpandedNotificationViewSpec,
    ): RemoteViews = RemoteViews(appContext.packageName, R.layout.notification_step_expanded).apply {
        if (spec.hasStepCount) {
            setViewVisibility(R.id.notif_expanded_steps, View.VISIBLE)
            setTextViewText(R.id.notif_expanded_steps, spec.stepCountText)
            setViewVisibility(R.id.notif_expanded_subtitle, View.VISIBLE)
            setTextViewText(R.id.notif_expanded_subtitle, spec.subtitle)

            if (spec.showPercentChip && spec.percentChipText.isNotEmpty()) {
                setViewVisibility(R.id.notif_expanded_percent, View.VISIBLE)
                setTextViewText(R.id.notif_expanded_percent, spec.percentChipText)
            } else {
                setViewVisibility(R.id.notif_expanded_percent, View.GONE)
            }

            if (spec.showProgressBar) {
                setViewVisibility(R.id.notif_expanded_progress, View.VISIBLE)
                setProgressBar(R.id.notif_expanded_progress, 100, spec.progressPercent, false)
            } else {
                setViewVisibility(R.id.notif_expanded_progress, View.GONE)
            }

            setViewVisibility(R.id.notif_expanded_goal_status, View.VISIBLE)
            setTextViewText(R.id.notif_expanded_goal_status, spec.goalStatusText)
            setTextColor(
                R.id.notif_expanded_goal_status,
                resolveColor(
                    if (spec.goalReached) {
                        R.color.notification_success
                    } else {
                        R.color.notification_text_secondary
                    },
                ),
            )

            if (spec.showGoalTarget && spec.goalTargetText.isNotEmpty()) {
                setViewVisibility(R.id.notif_expanded_goal_target, View.VISIBLE)
                setTextViewText(R.id.notif_expanded_goal_target, spec.goalTargetText)
            } else {
                setViewVisibility(R.id.notif_expanded_goal_target, View.GONE)
            }

            setViewVisibility(R.id.notif_expanded_metrics_row, View.VISIBLE)
            setTextViewText(R.id.notif_expanded_distance_value, spec.distanceValue)
            setTextViewText(R.id.notif_expanded_calories_value, spec.caloriesValue)
            setTextViewText(R.id.notif_expanded_remaining_label, spec.remainingLabel)
            setTextViewText(R.id.notif_expanded_remaining_value, spec.remainingValue)
            setTextColor(
                R.id.notif_expanded_remaining_label,
                resolveColor(
                    if (spec.goalReached) {
                        R.color.notification_success
                    } else {
                        R.color.notification_accent
                    },
                ),
            )
        } else {
            setViewVisibility(R.id.notif_expanded_steps, View.GONE)
            setViewVisibility(R.id.notif_expanded_subtitle, View.VISIBLE)
            setTextViewText(R.id.notif_expanded_subtitle, spec.fallbackText)
            setViewVisibility(R.id.notif_expanded_percent, View.GONE)
            setViewVisibility(R.id.notif_expanded_progress, View.GONE)
            setViewVisibility(R.id.notif_expanded_goal_status, View.GONE)
            setViewVisibility(R.id.notif_expanded_goal_target, View.GONE)
            setViewVisibility(R.id.notif_expanded_metrics_row, View.GONE)
        }
    }

    private fun resolveColor(colorResId: Int): Int =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            appContext.getColor(colorResId)
        } else {
            @Suppress("DEPRECATION")
            appContext.resources.getColor(colorResId)
        }

    private fun attachOpenDailyStepsAction(
        builder: Notification.Builder,
        presentation: StepNotificationPresentationSpec,
    ) {
        if (!presentation.hasOpenDailyStepsAction) {
            return
        }
        val actionIntent = createOpenDailyStepsIntent()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            val action = Notification.Action.Builder(
                Icon.createWithResource(appContext, R.drawable.ic_stat_fittrack),
                presentation.openDailyStepsActionLabel,
                actionIntent,
            ).build()
            builder.addAction(action)
        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.KITKAT_WATCH) {
            @Suppress("DEPRECATION")
            val action = Notification.Action.Builder(
                R.drawable.ic_stat_fittrack,
                presentation.openDailyStepsActionLabel,
                actionIntent,
            ).build()
            builder.addAction(action)
        } else {
            @Suppress("DEPRECATION")
            builder.addAction(
                R.drawable.ic_stat_fittrack,
                presentation.openDailyStepsActionLabel,
                actionIntent,
            )
        }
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

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.KITKAT_WATCH) {
            builder.setGroup(presentation.groupKey)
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

    private fun createOpenDailyStepsIntent(): PendingIntent {
        val spec = buildOpenDailyStepsActionSpec(
            packageName = appContext.packageName,
            sdkInt = Build.VERSION.SDK_INT,
        )
        val intent = Intent(appContext, MainActivity::class.java).apply {
            action = spec.action
            `package` = spec.packageName
            putExtra(spec.destinationKey, spec.destinationValue)
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        return PendingIntent.getActivity(
            appContext,
            spec.requestCode,
            intent,
            spec.flags,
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
        const val NOTIFICATION_GROUP_KEY = "fittrack_steps"
        const val UPDATE_COALESCE_WINDOW_MS = 500L

        const val DEFAULT_TITLE = "FitTrack step tracking active"
        const val FALLBACK_BODY = "Listening for steps today"
        const val PUBLIC_BODY = "Automatic step tracking is active"

        private const val CHANNEL_NAME = "Step tracking"
        private const val CHANNEL_DESCRIPTION =
            "Displays your daily step count while automatic step tracking is active."
        const val CONTENT_INTENT_REQUEST_CODE = 41002
        const val DELETE_INTENT_REQUEST_CODE = 41003
        const val OPEN_DAILY_STEPS_REQUEST_CODE = 41004

        const val ACTION_OPEN_DAILY_STEPS =
            "com.example.fittrack.steps.action.OPEN_DAILY_STEPS"
        const val EXTRA_NOTIFICATION_DESTINATION = "extra_notification_destination"
        const val DESTINATION_DAILY_STEPS = "daily_steps"
        const val ACTION_OPEN_DAILY_STEPS_LABEL = "Open Daily Steps"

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

        fun buildOpenDailyStepsActionSpec(
            packageName: String,
            sdkInt: Int,
        ): StepNotificationActionIntentSpec = StepNotificationActionIntentSpec(
            packageName = packageName,
            activityClassName = MainActivity::class.java.name,
            action = ACTION_OPEN_DAILY_STEPS,
            destinationKey = EXTRA_NOTIFICATION_DESTINATION,
            destinationValue = DESTINATION_DAILY_STEPS,
            requestCode = OPEN_DAILY_STEPS_REQUEST_CODE,
            flags = pendingIntentFlags(sdkInt),
        )

        fun buildPresentationSpec(
            title: String = DEFAULT_TITLE,
            body: String = FALLBACK_BODY,
            displaySnapshot: StepNotificationDisplaySnapshot? = null,
            sdkInt: Int = Build.VERSION.SDK_INT,
        ): StepNotificationPresentationSpec {
            val normalized = StepNotificationContent.normalize(
                title = title,
                body = body,
                displaySnapshot = displaySnapshot,
            )
            val usesDecoratedCustomView = sdkInt >= Build.VERSION_CODES.N
            val compactSpec = buildCompactSpec(
                body = normalized.body,
                snapshot = normalized.displaySnapshot,
            )
            val expandedSpec = buildExpandedSpec(
                body = normalized.body,
                snapshot = normalized.displaySnapshot,
            )
            return StepNotificationPresentationSpec(
                title = normalized.title,
                contentText = normalized.body,
                bigText = normalized.body,
                usesBigTextStyle = !usesDecoratedCustomView,
                usesDecoratedCustomViewStyle = usesDecoratedCustomView,
                ongoing = true,
                onlyAlertOnce = true,
                autoCancel = false,
                category = Notification.CATEGORY_STATUS,
                visibility = Notification.VISIBILITY_PRIVATE,
                publicTitle = DEFAULT_TITLE,
                publicBody = PUBLIC_BODY,
                publicVisibility = Notification.VISIBILITY_PUBLIC,
                compactSpec = compactSpec,
                expandedSpec = expandedSpec,
                hasOpenDailyStepsAction = true,
                openDailyStepsActionLabel = ACTION_OPEN_DAILY_STEPS_LABEL,
                openDailyStepsRequestCode = OPEN_DAILY_STEPS_REQUEST_CODE,
                groupKey = NOTIFICATION_GROUP_KEY,
            )
        }

        private fun buildCompactSpec(
            body: String,
            snapshot: StepNotificationDisplaySnapshot?,
        ): StepCompactNotificationViewSpec {
            val steps = snapshot?.stepCount
            if (snapshot == null || steps == null) {
                return StepCompactNotificationViewSpec(
                    hasStepCount = false,
                    stepCountText = "",
                    secondaryText = "",
                    fallbackText = body,
                    showProgressBar = false,
                    progressPercent = 0,
                    showPercent = false,
                    percentText = "",
                )
            }

            val stepCountText = StepNotificationDisplayFormatter.formatStepCount(steps)
            val secondaryParts = buildList {
                val dist = snapshot.distanceText
                val kcal = snapshot.caloriesText
                if (dist != null) {
                    add("Est. $dist")
                }
                if (kcal != null) {
                    add("~$kcal")
                }
            }
            val secondaryText = secondaryParts.joinToString(" · ")
            val percent = snapshot.progressPercent?.coerceIn(0, 100)
            val hasGoal = !snapshot.noGoalState && snapshot.dailyGoal != null && percent != null
            return StepCompactNotificationViewSpec(
                hasStepCount = true,
                stepCountText = stepCountText,
                secondaryText = secondaryText,
                fallbackText = body,
                showProgressBar = hasGoal,
                progressPercent = percent ?: 0,
                showPercent = hasGoal,
                percentText = if (hasGoal) "$percent%" else "",
            )
        }

        private fun buildExpandedSpec(
            body: String,
            snapshot: StepNotificationDisplaySnapshot?,
        ): StepExpandedNotificationViewSpec {
            val steps = snapshot?.stepCount
            if (snapshot == null || steps == null) {
                return StepExpandedNotificationViewSpec(
                    hasStepCount = false,
                    stepCountText = "",
                    subtitle = body,
                    fallbackText = body,
                    showPercentChip = false,
                    percentChipText = "",
                    showProgressBar = false,
                    progressPercent = 0,
                    goalStatusText = "No daily goal set",
                    showGoalTarget = false,
                    goalTargetText = "",
                    distanceValue = StepNotificationDisplayFormatter.UNAVAILABLE_LABEL,
                    caloriesValue = StepNotificationDisplayFormatter.UNAVAILABLE_LABEL,
                    remainingLabel = "Remaining",
                    remainingValue = StepNotificationDisplayFormatter.UNAVAILABLE_LABEL,
                    goalReached = false,
                )
            }

            val stepCountText = StepNotificationDisplayFormatter.formatStepCount(steps)
            val dailyGoal = snapshot.dailyGoal
            val percent = snapshot.progressPercent?.coerceIn(0, 100)
            val hasGoal = !snapshot.noGoalState && dailyGoal != null && percent != null
            val goalReached = hasGoal && snapshot.goalReached
            val goalStatusText = when {
                !hasGoal -> "No daily goal set"
                goalReached -> "Goal reached"
                else -> "$percent% of daily goal"
            }
            val goalTargetText = if (hasGoal && dailyGoal != null) {
                "Goal ${StepNotificationDisplayFormatter.formatStepCount(dailyGoal)}"
            } else {
                ""
            }
            val remainingLabel = if (goalReached) "Status" else "Remaining"
            val remainingValue = when {
                !hasGoal -> StepNotificationDisplayFormatter.UNAVAILABLE_LABEL
                goalReached -> "Done"
                else -> StepNotificationDisplayFormatter.formatStepCount(
                    (snapshot.remainingSteps ?: 0).coerceAtLeast(0),
                )
            }

            return StepExpandedNotificationViewSpec(
                hasStepCount = true,
                stepCountText = stepCountText,
                subtitle = "Steps today",
                fallbackText = body,
                showPercentChip = hasGoal,
                percentChipText = if (hasGoal) "$percent%" else "",
                showProgressBar = hasGoal,
                progressPercent = percent ?: 0,
                goalStatusText = goalStatusText,
                showGoalTarget = hasGoal,
                goalTargetText = goalTargetText,
                distanceValue = snapshot.distanceText ?: StepNotificationDisplayFormatter.UNAVAILABLE_LABEL,
                caloriesValue = snapshot.caloriesText ?: StepNotificationDisplayFormatter.UNAVAILABLE_LABEL,
                remainingLabel = remainingLabel,
                remainingValue = remainingValue,
                goalReached = goalReached,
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
