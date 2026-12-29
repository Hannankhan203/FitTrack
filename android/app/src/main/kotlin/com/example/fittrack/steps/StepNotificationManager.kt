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
 * Thread-safe snapshot of whether a notification is currently expected to be
 * displayed alongside the monotonic cancellation epoch.
 */
data class StepNotificationRenderState(
    val hasActiveNotification: Boolean,
    val cancelEpoch: Long,
)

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

    private val lock = Any()
    private var lastRendered: RenderedContent? = null
    private var cancelEpoch: Long = 0L

    @Volatile
    private var onNotificationPostedListener: (() -> Unit)? = null

    @Volatile
    private var onNotificationCancelledListener: (() -> Unit)? = null

    fun setLifecycleListeners(
        onPosted: (() -> Unit)?,
        onCancelled: (() -> Unit)?,
    ) {
        onNotificationPostedListener = onPosted
        onNotificationCancelledListener = onCancelled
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

    fun currentRenderState(): StepNotificationRenderState = synchronized(lock) {
        StepNotificationRenderState(
            hasActiveNotification = lastRendered != null,
            cancelEpoch = cancelEpoch,
        )
    }

    fun currentRenderedContent(): StepNotificationContent? = synchronized(lock) {
        lastRendered?.let { rendered ->
            StepNotificationContent(
                title = rendered.title,
                body = rendered.body,
            )
        }
    }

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
            .setContentTitle(title)
            .setContentText(body)
            .setCategory(Notification.CATEGORY_STATUS)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setAutoCancel(false)
            .setShowWhen(false)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setPublicVersion(buildPublicVersion())
            .setContentIntent(createContentIntent())
            .setDeleteIntent(createDeleteIntent())
            .build()
    }

    /**
     * Displays or updates the single ongoing step-tracking notification.
     *
     * Skips calling [NotificationManager.notify] when [title] and [body] match
     * the last successfully posted content. Clears cached content if notifications
     * are disabled so re-enabling later triggers a fresh post.
     */
    fun showOrUpdate(
        title: String = DEFAULT_TITLE,
        body: String = FALLBACK_BODY,
        restoreIfDismissed: Boolean = false,
    ): StepNotificationUpdateResult {
        var didPost = false
        val result = synchronized(lock) {
            val manager = notificationManager
            if (manager == null || !areNotificationsEnabled()) {
                lastRendered = null
                return@synchronized StepNotificationUpdateResult(
                    posted = false,
                    deduplicated = false,
                    notificationsEnabled = false,
                )
            }

            ensureChannel()
            val nextContent = RenderedContent(title = title, body = body)
            if (lastRendered == nextContent) {
                val missing = restoreIfDismissed && !isNotificationCurrentlyPostedLocked(manager)
                if (!missing) {
                    return@synchronized StepNotificationUpdateResult(
                        posted = false,
                        deduplicated = true,
                        notificationsEnabled = true,
                    )
                }
            }

            val notification = buildNotification(title = title, body = body)
            manager.notify(NOTIFICATION_ID, notification)
            lastRendered = nextContent
            didPost = true
            StepNotificationUpdateResult(
                posted = true,
                deduplicated = false,
                notificationsEnabled = true,
            )
        }
        if (didPost) {
            onNotificationPostedListener?.invoke()
        }
        return result
    }

    /**
     * Explicitly reposts the notification following a verified manual dismissal,
     * bypassing [lastRendered] deduplication and without relying on
     * `activeNotifications` inspection.
     *
     * Aborts safely if [cancel] ran since dismissal ([cancelEpoch] mismatch or
     * cleared [lastRendered]), or if notification permissions were revoked.
     */
    fun repostAfterDismissal(
        title: String = DEFAULT_TITLE,
        body: String = FALLBACK_BODY,
        expectedCancelEpoch: Long,
    ): Boolean {
        return try {
            synchronized(lock) {
                if (cancelEpoch != expectedCancelEpoch || lastRendered == null) {
                    return@synchronized false
                }
                val manager = notificationManager
                if (manager == null || !isNotificationPermissionAllowed()) {
                    lastRendered = null
                    return@synchronized false
                }
                ensureChannel()
                val notification = buildNotification(title = title, body = body)
                manager.notify(NOTIFICATION_ID, notification)
                lastRendered = RenderedContent(title = title, body = body)
                true
            }
        } catch (_: SecurityException) {
            false
        } catch (_: RuntimeException) {
            false
        }
    }

    /**
     * Cancels the ongoing step-tracking notification, clears deduplication state,
     * and notifies restoration listeners outside [lock].
     */
    fun cancel(): Boolean {
        val cancelled = synchronized(lock) {
            lastRendered = null
            cancelEpoch++
            val manager = notificationManager ?: return@synchronized false
            manager.cancel(NOTIFICATION_ID)
            true
        }
        onNotificationCancelledListener?.invoke()
        return cancelled
    }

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
        synchronized(lock) {
            lastRendered = RenderedContent(title = title, body = body)
        }
        onNotificationPostedListener?.invoke()
    }

    private fun isNotificationCurrentlyPostedLocked(manager: NotificationManager): Boolean {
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

    private fun buildPublicVersion(): Notification {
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
            .setContentTitle(DEFAULT_TITLE)
            .setContentText(PUBLIC_BODY)
            .setCategory(Notification.CATEGORY_STATUS)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setAutoCancel(false)
            .setShowWhen(false)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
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

    private data class RenderedContent(
        val title: String,
        val body: String,
    )

    companion object {
        const val CHANNEL_ID = "fittrack_step_tracking"
        const val NOTIFICATION_ID = 41001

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
