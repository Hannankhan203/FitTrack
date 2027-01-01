package com.example.fittrack.workout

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

data class WorkoutNotificationChannelSpec(
    val id: String,
    val name: String,
    val description: String,
    val importance: Int,
    val lockscreenVisibility: Int,
)

data class WorkoutNotificationBehaviorSpec(
    val channelId: String,
    val notificationId: Int,
    val groupKey: String,
    val ongoing: Boolean,
    val autoCancel: Boolean,
    val onlyAlertOnce: Boolean,
    val category: String,
    val visibility: Int,
    val publicVisibility: Int,
    val showWhen: Boolean,
)

data class WorkoutContentIntentSpec(
    val packageName: String,
    val activityClassName: String,
    val action: String,
    val destinationKey: String,
    val destinationValue: String,
    val requestCode: Int,
    val flags: Int,
)

/**
 * Presentation content for a FitTrack Workout and Cardio reminder notification.
 *
 * Mirrors Hydration's elapsed-time mechanism: [deliveredAtEpochMs] is passed
 * directly to `Notification.Builder.setWhen(...)` with `setShowWhen(true)` on
 * both primary and lockscreen-public notifications so Android SystemUI displays
 * and increments relative age (`Now`, `1m`, `2m`, ...) natively without
 * repeating alarms or background timers.
 */
data class WorkoutNotificationContent(
    val title: String = WorkoutNotificationManager.DEFAULT_TITLE,
    val body: String = WorkoutNotificationManager.DEFAULT_BODY,
    val publicTitle: String = WorkoutNotificationManager.PUBLIC_TITLE,
    val publicBody: String = WorkoutNotificationManager.PUBLIC_BODY,
    val contentDescription: String = WorkoutNotificationManager.DEFAULT_CONTENT_DESCRIPTION,
    val scheduledEpochMs: Long? = null,
    val deliveredAtEpochMs: Long? = null,
    val onlyAlertOnce: Boolean = false,
) {
    companion object {
        fun default(
            scheduledEpochMs: Long? = null,
            deliveredAtEpochMs: Long? = null,
            onlyAlertOnce: Boolean = false,
        ): WorkoutNotificationContent = WorkoutNotificationContent(
            scheduledEpochMs = scheduledEpochMs?.takeIf { it > 0L },
            deliveredAtEpochMs = deliveredAtEpochMs?.takeIf { it > 0L },
            onlyAlertOnce = onlyAlertOnce,
        )
    }
}

enum class WorkoutChannelState {
    ENABLED,
    DISABLED,
    MISSING,
    ERROR,
}

enum class WorkoutNotificationAccessIssue(val id: String) {
    APP_NOTIFICATIONS_DISABLED("app_notifications_disabled"),
    CHANNEL_DISABLED("channel_disabled"),
    CHANNEL_MISSING("channel_missing"),
    CHANNEL_CHECK_FAILED("channel_check_failed"),
    POST_NOTIFICATIONS_DENIED("post_notifications_denied"),
}

data class WorkoutNotificationPostResult(
    val posted: Boolean,
    val permissionDenied: Boolean,
    val deduplicated: Boolean = false,
    val errorCategory: String? = null,
    val postedAtEpochMs: Long? = null,
)

internal interface WorkoutNotificationBackend {
    fun ensureChannel()
    fun areNotificationsEnabled(): Boolean
    fun checkChannelState(): WorkoutChannelState
    fun isChannelEnabled(): Boolean = checkChannelState() == WorkoutChannelState.ENABLED
    fun checkAccessIssue(): WorkoutNotificationAccessIssue?
    fun isPermissionAllowed(): Boolean = checkAccessIssue() == null
    fun postWorkoutNotification(
        notificationId: Int,
        content: WorkoutNotificationContent,
    ): WorkoutNotificationPostResult
    fun cancelNotification(notificationId: Int): Boolean
}

internal class AndroidWorkoutNotificationBackend(
    context: Context,
    private val clockMs: () -> Long = { System.currentTimeMillis() },
) : WorkoutNotificationBackend {
    private val appContext: Context = context.applicationContext
    private val notificationManager: NotificationManager? =
        appContext.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager

    override fun ensureChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            return
        }
        val manager = notificationManager ?: return
        val existing = try {
            manager.getNotificationChannel(WorkoutNotificationManager.CHANNEL_ID)
        } catch (_: RuntimeException) {
            return
        }
        if (existing != null) {
            // Respect OS-level user customization once the channel exists.
            return
        }
        val spec = WorkoutNotificationManager.buildChannelSpec()
        val channel = NotificationChannel(
            spec.id,
            spec.name,
            spec.importance,
        ).apply {
            description = spec.description
            lockscreenVisibility = spec.lockscreenVisibility
        }
        try {
            manager.createNotificationChannel(channel)
        } catch (_: RuntimeException) {
            // Ignore transient NotificationManager failures safely.
        }
    }

    override fun areNotificationsEnabled(): Boolean {
        val manager = notificationManager ?: return false
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            try {
                manager.areNotificationsEnabled()
            } catch (_: RuntimeException) {
                false
            }
        } else {
            true
        }
    }

    override fun checkChannelState(): WorkoutChannelState {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            return WorkoutChannelState.ENABLED
        }
        val manager = notificationManager ?: return WorkoutChannelState.ERROR
        return try {
            val existing = manager.getNotificationChannel(WorkoutNotificationManager.CHANNEL_ID)
                ?: return WorkoutChannelState.MISSING
            if (existing.importance == NotificationManager.IMPORTANCE_NONE) {
                WorkoutChannelState.DISABLED
            } else {
                WorkoutChannelState.ENABLED
            }
        } catch (_: RuntimeException) {
            WorkoutChannelState.ERROR
        }
    }

    override fun checkAccessIssue(): WorkoutNotificationAccessIssue? {
        if (!areNotificationsEnabled()) {
            return WorkoutNotificationAccessIssue.APP_NOTIFICATIONS_DISABLED
        }
        when (checkChannelState()) {
            WorkoutChannelState.DISABLED -> return WorkoutNotificationAccessIssue.CHANNEL_DISABLED
            WorkoutChannelState.MISSING -> return WorkoutNotificationAccessIssue.CHANNEL_MISSING
            WorkoutChannelState.ERROR -> return WorkoutNotificationAccessIssue.CHANNEL_CHECK_FAILED
            WorkoutChannelState.ENABLED -> Unit
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val granted = try {
                appContext.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
                    PackageManager.PERMISSION_GRANTED
            } catch (_: RuntimeException) {
                false
            }
            if (!granted) {
                return WorkoutNotificationAccessIssue.POST_NOTIFICATIONS_DENIED
            }
        }
        return null
    }

    override fun postWorkoutNotification(
        notificationId: Int,
        content: WorkoutNotificationContent,
    ): WorkoutNotificationPostResult {
        val manager = notificationManager ?: return WorkoutNotificationPostResult(
            posted = false,
            permissionDenied = false,
            errorCategory = "notification_manager_unavailable",
        )
        ensureChannel()

        val deliveredEpochMs = content.deliveredAtEpochMs?.takeIf { it > 0L }
            ?: clockMs().takeIf { it > 0L }
        val resolvedContent = content.copy(deliveredAtEpochMs = deliveredEpochMs)

        return try {
            val notification = buildNotification(resolvedContent)
            manager.notify(notificationId, notification)
            WorkoutNotificationPostResult(
                posted = true,
                permissionDenied = false,
                postedAtEpochMs = deliveredEpochMs,
            )
        } catch (_: SecurityException) {
            WorkoutNotificationPostResult(
                posted = false,
                permissionDenied = true,
                errorCategory = "security_exception",
            )
        } catch (_: RuntimeException) {
            WorkoutNotificationPostResult(
                posted = false,
                permissionDenied = false,
                errorCategory = "runtime_exception",
            )
        }
    }

    override fun cancelNotification(notificationId: Int): Boolean {
        val manager = notificationManager ?: return false
        return try {
            manager.cancel(notificationId)
            true
        } catch (_: RuntimeException) {
            false
        }
    }

    private fun buildNotification(content: WorkoutNotificationContent): Notification {
        val behavior = WorkoutNotificationManager.buildBehaviorSpec(
            onlyAlertOnce = content.onlyAlertOnce,
        )
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(appContext, behavior.channelId)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(appContext)
                .setPriority(Notification.PRIORITY_DEFAULT)
                .setDefaults(Notification.DEFAULT_ALL)
        }

        builder
            .setSmallIcon(R.drawable.ic_stat_fittrack)
            .setContentTitle(content.title)
            .setContentText(content.body)
            .setTicker(content.contentDescription)
            .setStyle(Notification.BigTextStyle().bigText(content.body))
            .setCategory(behavior.category)
            .setOngoing(behavior.ongoing)
            .setAutoCancel(behavior.autoCancel)
            .setOnlyAlertOnce(behavior.onlyAlertOnce)
            .setShowWhen(behavior.showWhen)
            .setVisibility(behavior.visibility)
            .setPublicVersion(buildPublicVersion(content, behavior.groupKey))
            .setContentIntent(createContentIntent())

        applyDeliveryWhenTimestamp(builder, content)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.KITKAT_WATCH) {
            builder.setGroup(behavior.groupKey)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
            builder.setColor(resolveColor(R.color.notification_accent))
        }

        return builder.build()
    }

    private fun buildPublicVersion(
        content: WorkoutNotificationContent,
        groupKey: String,
    ): Notification {
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(appContext, WorkoutNotificationManager.CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(appContext)
                .setPriority(Notification.PRIORITY_DEFAULT)
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.KITKAT_WATCH) {
            builder.setGroup(groupKey)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
            builder.setColor(resolveColor(R.color.notification_accent))
        }
        builder
            .setSmallIcon(R.drawable.ic_stat_fittrack)
            .setContentTitle(content.publicTitle)
            .setContentText(content.publicBody)
            .setCategory(Notification.CATEGORY_REMINDER)
            .setOngoing(false)
            .setAutoCancel(true)
            .setOnlyAlertOnce(true)
            .setShowWhen(true)
            .setVisibility(Notification.VISIBILITY_PUBLIC)

        applyDeliveryWhenTimestamp(builder, content)
        return builder.build()
    }

    private fun applyDeliveryWhenTimestamp(
        builder: Notification.Builder,
        content: WorkoutNotificationContent,
    ) {
        WorkoutNotificationManager.resolveDeliveryWhenEpochMs(content)?.let { deliveredMs ->
            builder.setWhen(deliveredMs)
        }
    }

    private fun createContentIntent(): PendingIntent {
        val spec = WorkoutNotificationManager.buildContentIntentSpec(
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

    private fun resolveColor(colorResId: Int): Int =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            appContext.getColor(colorResId)
        } else {
            @Suppress("DEPRECATION")
            appContext.resources.getColor(colorResId)
        }
}

/**
 * Dedicated Android notification manager for FitTrack Gym and Cardio Reminders.
 *
 * Completely isolated from Steps (`41xxx`), Hydration (`42xxx`), and Nutrition
 * (`43xxx`), using channel ID `fittrack_workout_reminders`, group key
 * `fittrack_workout`, notification ID `44001`, and content intent request code
 * `44002`.
 */
class WorkoutNotificationManager internal constructor(
    private val backend: WorkoutNotificationBackend,
    private val clockMs: () -> Long = { System.currentTimeMillis() },
) {
    constructor(context: Context) : this(
        backend = AndroidWorkoutNotificationBackend(context),
    )

    private val stateLock = Any()
    private var activeSlotEpochMs: Long? = null
    private var activeDeliveredEpochMs: Long? = null

    fun ensureChannel() {
        backend.ensureChannel()
    }

    fun areNotificationsEnabled(): Boolean = backend.areNotificationsEnabled()

    fun checkChannelState(): WorkoutChannelState = backend.checkChannelState()

    fun isChannelEnabled(): Boolean = backend.isChannelEnabled()

    fun checkAccessIssue(): WorkoutNotificationAccessIssue? = backend.checkAccessIssue()

    fun isPermissionAllowed(): Boolean = backend.isPermissionAllowed()

    fun showReminder(
        content: WorkoutNotificationContent = WorkoutNotificationContent.default(),
        plannedSlotEpochMs: Long? = content.scheduledEpochMs,
        forceUpdate: Boolean = false,
    ): WorkoutNotificationPostResult {
        val validPlannedSlot = plannedSlotEpochMs?.takeIf { it > 0L }
        synchronized(stateLock) {
            if (!forceUpdate && validPlannedSlot != null && activeSlotEpochMs == validPlannedSlot) {
                return WorkoutNotificationPostResult(
                    posted = false,
                    permissionDenied = false,
                    deduplicated = true,
                    postedAtEpochMs = activeDeliveredEpochMs,
                )
            }
        }

        val initialIssue = backend.checkAccessIssue()
        if (initialIssue == WorkoutNotificationAccessIssue.CHANNEL_MISSING) {
            backend.ensureChannel()
        }
        val issue = if (initialIssue == WorkoutNotificationAccessIssue.CHANNEL_MISSING) {
            backend.checkAccessIssue()
        } else {
            initialIssue
        }
        if (issue != null) {
            return WorkoutNotificationPostResult(
                posted = false,
                permissionDenied = true,
                errorCategory = issue.id,
            )
        }

        val deliveredMs = content.deliveredAtEpochMs?.takeIf { it > 0L }
            ?: clockMs().takeIf { it > 0L }
        val result = backend.postWorkoutNotification(
            notificationId = NOTIFICATION_ID,
            content = content.copy(
                scheduledEpochMs = validPlannedSlot,
                deliveredAtEpochMs = deliveredMs,
            ),
        )
        if (result.posted) {
            val recordedDeliveredMs = result.postedAtEpochMs?.takeIf { it > 0L } ?: deliveredMs
            synchronized(stateLock) {
                activeSlotEpochMs = validPlannedSlot
                activeDeliveredEpochMs = recordedDeliveredMs
            }
            return result.copy(postedAtEpochMs = recordedDeliveredMs)
        }
        return result
    }

    /**
     * Silently refreshes the active notification's `when` delivery timestamp so
     * Android SystemUI keeps the elapsed-time label (`Now`, `1m`, `2m`, ...)
     * aligned with the original delivery moment without re-alerting or creating
     * duplicate notifications.
     */
    fun updateElapsedTime(
        deliveredAtEpochMs: Long? = null,
        content: WorkoutNotificationContent = WorkoutNotificationContent.default(),
    ): WorkoutNotificationPostResult {
        val originalDeliveredMs = deliveredAtEpochMs?.takeIf { it > 0L }
            ?: synchronized(stateLock) { activeDeliveredEpochMs }
            ?: return WorkoutNotificationPostResult(
                posted = false,
                permissionDenied = false,
                errorCategory = "no_active_notification",
            )
        return showReminder(
            content = content.copy(
                deliveredAtEpochMs = originalDeliveredMs,
                onlyAlertOnce = true,
            ),
            plannedSlotEpochMs = synchronized(stateLock) { activeSlotEpochMs } ?: content.scheduledEpochMs,
            forceUpdate = true,
        )
    }

    fun cancel(): Boolean {
        val cancelled = backend.cancelNotification(NOTIFICATION_ID)
        if (cancelled) {
            synchronized(stateLock) {
                activeSlotEpochMs = null
                activeDeliveredEpochMs = null
            }
        }
        return cancelled
    }

    companion object {
        const val CHANNEL_ID = "fittrack_workout_reminders"
        const val CHANNEL_NAME = "Workout reminders"
        const val CHANNEL_DESCRIPTION =
            "Reminders on your selected workout days to log your gym or cardio activity."
        const val NOTIFICATION_ID = 44001
        const val NOTIFICATION_GROUP_KEY = "fittrack_workout"

        const val CONTENT_INTENT_REQUEST_CODE = 44002

        const val ACTION_OPEN_WORKOUTS =
            "com.example.fittrack.workout.action.OPEN_WORKOUTS"
        const val EXTRA_WORKOUT_DESTINATION =
            "extra_workout_notification_destination"
        const val DESTINATION_WORKOUTS = "workouts"

        const val DEFAULT_TITLE = "Workout day reminder"
        const val DEFAULT_BODY =
            "Today is a scheduled workout day. Log your gym or cardio session in FitTrack."
        const val PUBLIC_TITLE = "FitTrack workout reminder"
        const val PUBLIC_BODY = "Time to check in on today's workout."
        const val DEFAULT_CONTENT_DESCRIPTION =
            "Scheduled workout day reminder. Tap to open Workouts in FitTrack."

        fun pendingIntentFlags(sdkInt: Int): Int =
            if (sdkInt >= Build.VERSION_CODES.M) {
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
            } else {
                PendingIntent.FLAG_UPDATE_CURRENT
            }

        fun buildChannelSpec(): WorkoutNotificationChannelSpec = WorkoutNotificationChannelSpec(
            id = CHANNEL_ID,
            name = CHANNEL_NAME,
            description = CHANNEL_DESCRIPTION,
            importance = NotificationManager.IMPORTANCE_DEFAULT,
            lockscreenVisibility = Notification.VISIBILITY_PRIVATE,
        )

        fun buildBehaviorSpec(
            onlyAlertOnce: Boolean = false,
        ): WorkoutNotificationBehaviorSpec = WorkoutNotificationBehaviorSpec(
            channelId = CHANNEL_ID,
            notificationId = NOTIFICATION_ID,
            groupKey = NOTIFICATION_GROUP_KEY,
            ongoing = false,
            autoCancel = true,
            onlyAlertOnce = onlyAlertOnce,
            category = Notification.CATEGORY_REMINDER,
            visibility = Notification.VISIBILITY_PRIVATE,
            publicVisibility = Notification.VISIBILITY_PUBLIC,
            showWhen = true,
        )

        fun buildContentIntentSpec(
            packageName: String,
            sdkInt: Int = Build.VERSION.SDK_INT,
        ): WorkoutContentIntentSpec = WorkoutContentIntentSpec(
            packageName = packageName,
            activityClassName = MainActivity::class.java.name,
            action = ACTION_OPEN_WORKOUTS,
            destinationKey = EXTRA_WORKOUT_DESTINATION,
            destinationValue = DESTINATION_WORKOUTS,
            requestCode = CONTENT_INTENT_REQUEST_CODE,
            flags = pendingIntentFlags(sdkInt),
        )

        /**
         * Returns the authoritative epoch-millisecond delivery timestamp for
         * `Notification.Builder.setWhen(...)` on both primary and public versions.
         * Strictly uses [WorkoutNotificationContent.deliveredAtEpochMs] and never
         * substitutes [WorkoutNotificationContent.scheduledEpochMs].
         */
        internal fun resolveDeliveryWhenEpochMs(
            content: WorkoutNotificationContent,
        ): Long? = content.deliveredAtEpochMs?.takeIf { it > 0L }
    }
}
