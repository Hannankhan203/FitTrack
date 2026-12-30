package com.example.fittrack.hydration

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
import android.view.View
import android.widget.RemoteViews
import com.example.fittrack.MainActivity
import com.example.fittrack.R

data class HydrationNotificationChannelSpec(
    val id: String,
    val name: String,
    val description: String,
    val importance: Int,
    val lockscreenVisibility: Int,
)

data class HydrationNotificationBehaviorSpec(
    val channelId: String,
    val notificationId: Int,
    val ongoing: Boolean,
    val autoCancel: Boolean,
    val onlyAlertOnce: Boolean,
    val category: String,
    val visibility: Int,
    val publicVisibility: Int,
    val usesDecoratedCustomViewStyle: Boolean,
    val usesBigTextFallback: Boolean,
)

data class HydrationContentIntentSpec(
    val packageName: String,
    val activityClassName: String,
    val action: String,
    val destinationKey: String,
    val destinationValue: String,
    val requestCode: Int,
    val flags: Int,
)

data class HydrationSnoozeActionIntentSpec(
    val duration: HydrationSnoozeDuration,
    val label: String,
    val packageName: String,
    val receiverClassName: String,
    val action: String,
    val requestCode: Int,
    val flags: Int,
    val snoozeMinutes: Int,
    val ownerUserId: String,
    val scheduleRevision: Long,
)

data class HydrationNotificationPostResult(
    val posted: Boolean,
    val permissionDenied: Boolean,
    val usedBigTextFallback: Boolean = false,
    val errorMessage: String? = null,
)

internal enum class HydrationBackendPostMode {
    DECORATED_CUSTOM_VIEW,
    BIG_TEXT_FALLBACK,
    FAILED,
}

internal data class HydrationBackendPostOutcome(
    val posted: Boolean,
    val mode: HydrationBackendPostMode,
    val permissionDenied: Boolean = false,
    val errorMessage: String? = null,
)

internal interface HydrationNotificationBackend {
    fun ensureChannel()
    fun areNotificationsEnabled(): Boolean
    fun isChannelEnabled(): Boolean
    fun isPermissionAllowed(): Boolean
    fun postHydrationNotification(
        notificationId: Int,
        ownerUserId: String,
        scheduleRevision: Long,
        presentation: HydrationNotificationPresentationSpec,
    ): HydrationBackendPostOutcome

    fun cancelHydrationNotification(notificationId: Int): Boolean
}

internal class AndroidHydrationNotificationBackend(
    context: Context,
) : HydrationNotificationBackend {
    private val appContext: Context = context.applicationContext
    private val notificationManager: NotificationManager? =
        appContext.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager

    override fun ensureChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            return
        }
        val manager = notificationManager ?: return
        val existing = try {
            manager.getNotificationChannel(HydrationNotificationManager.CHANNEL_ID)
        } catch (_: RuntimeException) {
            return
        }
        if (existing != null) {
            // Respect OS-level user customization of the channel once created.
            return
        }
        val spec = HydrationNotificationManager.buildChannelSpec()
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

    override fun isChannelEnabled(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            return true
        }
        val manager = notificationManager ?: return false
        return try {
            val existing = manager.getNotificationChannel(HydrationNotificationManager.CHANNEL_ID)
                ?: return true
            existing.importance != NotificationManager.IMPORTANCE_NONE
        } catch (_: RuntimeException) {
            true
        }
    }

    override fun isPermissionAllowed(): Boolean {
        if (!areNotificationsEnabled() || !isChannelEnabled()) {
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

    override fun postHydrationNotification(
        notificationId: Int,
        ownerUserId: String,
        scheduleRevision: Long,
        presentation: HydrationNotificationPresentationSpec,
    ): HydrationBackendPostOutcome {
        val manager = notificationManager ?: return HydrationBackendPostOutcome(
            posted = false,
            mode = HydrationBackendPostMode.FAILED,
            errorMessage = "NotificationManager is unavailable.",
        )

        ensureChannel()

        val supportsDecoratedCustomView = Build.VERSION.SDK_INT >= Build.VERSION_CODES.N
        if (supportsDecoratedCustomView) {
            try {
                val customNotification = buildNotification(
                    ownerUserId = ownerUserId,
                    scheduleRevision = scheduleRevision,
                    presentation = presentation,
                    useCustomViews = true,
                )
                manager.notify(notificationId, customNotification)
                return HydrationBackendPostOutcome(
                    posted = true,
                    mode = HydrationBackendPostMode.DECORATED_CUSTOM_VIEW,
                )
            } catch (error: SecurityException) {
                return HydrationBackendPostOutcome(
                    posted = false,
                    mode = HydrationBackendPostMode.FAILED,
                    permissionDenied = true,
                    errorMessage = error.message,
                )
            } catch (_: RuntimeException) {
                // Fall through cleanly to BigTextStyle fallback if custom views fail.
            }
        }

        return try {
            val fallbackNotification = buildNotification(
                ownerUserId = ownerUserId,
                scheduleRevision = scheduleRevision,
                presentation = presentation,
                useCustomViews = false,
            )
            manager.notify(notificationId, fallbackNotification)
            HydrationBackendPostOutcome(
                posted = true,
                mode = HydrationBackendPostMode.BIG_TEXT_FALLBACK,
            )
        } catch (error: SecurityException) {
            HydrationBackendPostOutcome(
                posted = false,
                mode = HydrationBackendPostMode.FAILED,
                permissionDenied = true,
                errorMessage = error.message,
            )
        } catch (error: RuntimeException) {
            HydrationBackendPostOutcome(
                posted = false,
                mode = HydrationBackendPostMode.FAILED,
                errorMessage = error.message,
            )
        }
    }

    override fun cancelHydrationNotification(notificationId: Int): Boolean {
        val manager = notificationManager ?: return false
        return try {
            manager.cancel(notificationId)
            true
        } catch (_: RuntimeException) {
            false
        }
    }

    private fun buildNotification(
        ownerUserId: String,
        scheduleRevision: Long,
        presentation: HydrationNotificationPresentationSpec,
        useCustomViews: Boolean,
    ): Notification {
        val behavior = HydrationNotificationManager.buildBehaviorSpec(
            sdkInt = Build.VERSION.SDK_INT,
            customViewsAvailable = useCustomViews,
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
            .setContentTitle(presentation.title)
            .setContentText(presentation.contentText)
            .setCategory(behavior.category)
            .setOngoing(behavior.ongoing)
            .setAutoCancel(behavior.autoCancel)
            .setOnlyAlertOnce(behavior.onlyAlertOnce)
            .setShowWhen(true)
            .setVisibility(behavior.visibility)
            .setPublicVersion(buildPublicVersion(presentation))
            .setContentIntent(createContentIntent())
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
            builder.setColor(resolveColor(R.color.notification_data_blue))
        }

        attachSnoozeActions(
            builder = builder,
            ownerUserId = ownerUserId,
            scheduleRevision = scheduleRevision,
            presentation = presentation,
        )

        var appliedCustomView = false
        if (useCustomViews && Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            try {
                val compactViews = buildCompactRemoteViews(presentation.compactSpec)
                val expandedViews = buildExpandedRemoteViews(presentation.expandedSpec)
                builder
                    .setStyle(Notification.DecoratedCustomViewStyle())
                    .setCustomContentView(compactViews)
                    .setCustomBigContentView(expandedViews)
                appliedCustomView = true
            } catch (_: Exception) {
                appliedCustomView = false
            }
        }

        if (!appliedCustomView) {
            builder.setStyle(Notification.BigTextStyle().bigText(presentation.bigText))
        }

        return builder.build()
    }

    private fun buildPublicVersion(
        presentation: HydrationNotificationPresentationSpec,
    ): Notification {
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(appContext, HydrationNotificationManager.CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(appContext)
                .setPriority(Notification.PRIORITY_DEFAULT)
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
            builder.setColor(resolveColor(R.color.notification_data_blue))
        }
        return builder
            .setSmallIcon(R.drawable.ic_stat_fittrack)
            .setContentTitle(presentation.publicTitle)
            .setContentText(presentation.publicBody)
            .setCategory(Notification.CATEGORY_REMINDER)
            .setOngoing(false)
            .setAutoCancel(true)
            .setOnlyAlertOnce(false)
            .setShowWhen(true)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .build()
    }

    private fun createContentIntent(): PendingIntent {
        val spec = HydrationNotificationManager.buildContentIntentSpec(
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

    private fun attachSnoozeActions(
        builder: Notification.Builder,
        ownerUserId: String,
        scheduleRevision: Long,
        presentation: HydrationNotificationPresentationSpec,
    ) {
        val specs = HydrationNotificationManager.buildSnoozeActionSpecs(
            packageName = appContext.packageName,
            ownerUserId = ownerUserId,
            scheduleRevision = scheduleRevision,
            sdkInt = Build.VERSION.SDK_INT,
            durations = presentation.snoozeOptions,
        )
        for (spec in specs) {
            val intent = Intent(appContext, HydrationReminderActionReceiver::class.java).apply {
                action = spec.action
                `package` = spec.packageName
                putExtra(HydrationNotificationManager.EXTRA_ACTION_SNOOZE_MINUTES, spec.snoozeMinutes)
                putExtra(HydrationNotificationManager.EXTRA_OWNER_USER_ID, spec.ownerUserId)
                putExtra(HydrationNotificationManager.EXTRA_SCHEDULE_REVISION, spec.scheduleRevision)
            }
            val pendingIntent = PendingIntent.getBroadcast(
                appContext,
                spec.requestCode,
                intent,
                spec.flags,
            )
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                val action = Notification.Action.Builder(
                    Icon.createWithResource(appContext, R.drawable.ic_stat_fittrack),
                    spec.label,
                    pendingIntent,
                ).build()
                builder.addAction(action)
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.KITKAT_WATCH) {
                @Suppress("DEPRECATION")
                val action = Notification.Action.Builder(
                    R.drawable.ic_stat_fittrack,
                    spec.label,
                    pendingIntent,
                ).build()
                builder.addAction(action)
            } else {
                @Suppress("DEPRECATION")
                builder.addAction(
                    R.drawable.ic_stat_fittrack,
                    spec.label,
                    pendingIntent,
                )
            }
        }
    }

    private fun buildCompactRemoteViews(
        spec: HydrationCompactNotificationSpec,
    ): RemoteViews = RemoteViews(appContext.packageName, R.layout.notification_hydration_compact).apply {
        if (spec.hasFreshIntake) {
            setViewVisibility(R.id.notif_hydration_compact_row, View.VISIBLE)
            setViewVisibility(R.id.notif_hydration_compact_fallback, View.GONE)
            setTextViewText(R.id.notif_hydration_compact_primary, spec.primaryText)

            if (spec.secondaryText.isNotEmpty()) {
                setViewVisibility(R.id.notif_hydration_compact_secondary, View.VISIBLE)
                setTextViewText(R.id.notif_hydration_compact_secondary, spec.secondaryText)
            } else {
                setViewVisibility(R.id.notif_hydration_compact_secondary, View.GONE)
            }

            if (spec.showPercent && spec.percentText.isNotEmpty()) {
                setViewVisibility(R.id.notif_hydration_compact_percent, View.VISIBLE)
                setTextViewText(R.id.notif_hydration_compact_percent, spec.percentText)
            } else {
                setViewVisibility(R.id.notif_hydration_compact_percent, View.GONE)
            }

            if (spec.showProgressBar) {
                setViewVisibility(R.id.notif_hydration_compact_progress, View.VISIBLE)
                setProgressBar(R.id.notif_hydration_compact_progress, 100, spec.progressPercent, false)
            } else {
                setViewVisibility(R.id.notif_hydration_compact_progress, View.GONE)
            }
        } else {
            setViewVisibility(R.id.notif_hydration_compact_row, View.GONE)
            setViewVisibility(R.id.notif_hydration_compact_progress, View.GONE)
            setViewVisibility(R.id.notif_hydration_compact_fallback, View.VISIBLE)
            setTextViewText(R.id.notif_hydration_compact_fallback, spec.fallbackText)
        }
    }

    private fun buildExpandedRemoteViews(
        spec: HydrationExpandedNotificationSpec,
    ): RemoteViews = RemoteViews(appContext.packageName, R.layout.notification_hydration_expanded).apply {
        setTextViewText(R.id.notif_hydration_expanded_headline, spec.headlineText)
        setTextViewText(R.id.notif_hydration_expanded_subtitle, spec.subtitle)

        if (spec.showPercentChip && spec.percentChipText.isNotEmpty()) {
            setViewVisibility(R.id.notif_hydration_expanded_percent, View.VISIBLE)
            setTextViewText(R.id.notif_hydration_expanded_percent, spec.percentChipText)
        } else {
            setViewVisibility(R.id.notif_hydration_expanded_percent, View.GONE)
        }

        if (spec.showProgressBar) {
            setViewVisibility(R.id.notif_hydration_expanded_progress, View.VISIBLE)
            setProgressBar(R.id.notif_hydration_expanded_progress, 100, spec.progressPercent, false)
        } else {
            setViewVisibility(R.id.notif_hydration_expanded_progress, View.GONE)
        }

        setTextViewText(R.id.notif_hydration_expanded_goal_status, spec.goalStatusText)
        setTextColor(
            R.id.notif_hydration_expanded_goal_status,
            resolveColor(
                if (spec.goalReached) {
                    R.color.notification_success
                } else {
                    R.color.notification_text_secondary
                },
            ),
        )

        if (spec.showGoalTarget && spec.goalTargetText.isNotEmpty()) {
            setViewVisibility(R.id.notif_hydration_expanded_goal_target, View.VISIBLE)
            setTextViewText(R.id.notif_hydration_expanded_goal_target, spec.goalTargetText)
        } else {
            setViewVisibility(R.id.notif_hydration_expanded_goal_target, View.GONE)
        }

        setViewVisibility(R.id.notif_hydration_expanded_metrics_row, View.VISIBLE)
        setTextViewText(R.id.notif_hydration_expanded_logged_label, spec.loggedLabel)
        setTextViewText(R.id.notif_hydration_expanded_logged_value, spec.loggedValue)
        setTextViewText(R.id.notif_hydration_expanded_secondary_label, spec.secondaryMetricLabel)
        setTextViewText(R.id.notif_hydration_expanded_secondary_value, spec.secondaryMetricValue)
        setTextColor(
            R.id.notif_hydration_expanded_secondary_label,
            resolveColor(
                if (spec.goalReached) {
                    R.color.notification_success
                } else {
                    R.color.notification_data_blue
                },
            ),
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
 * Dedicated Android notification manager for FitTrack Smart Hydration Reminders.
 *
 * Completely independent from `StepNotificationManager`, using channel ID
 * `fittrack_hydration_reminders`, notification ID `42001`, and PendingIntent
 * request codes `42002..42006`.
 */
class HydrationNotificationManager internal constructor(
    private val backend: HydrationNotificationBackend,
) {
    constructor(context: Context) : this(
        backend = AndroidHydrationNotificationBackend(context),
    )

    fun ensureChannel() {
        backend.ensureChannel()
    }

    fun areNotificationsEnabled(): Boolean = backend.areNotificationsEnabled()

    fun isChannelEnabled(): Boolean = backend.isChannelEnabled()

    fun isPermissionAllowed(): Boolean = backend.isPermissionAllowed()

    fun showReminder(
        ownerUserId: String,
        scheduleRevision: Long,
        presentation: HydrationNotificationPresentationSpec,
    ): HydrationNotificationPostResult {
        if (!backend.isPermissionAllowed()) {
            return HydrationNotificationPostResult(
                posted = false,
                permissionDenied = true,
                errorMessage = "Hydration notifications are not permitted by Android.",
            )
        }

        val outcome = backend.postHydrationNotification(
            notificationId = NOTIFICATION_ID,
            ownerUserId = ownerUserId,
            scheduleRevision = scheduleRevision,
            presentation = presentation,
        )
        return HydrationNotificationPostResult(
            posted = outcome.posted,
            permissionDenied = outcome.permissionDenied,
            usedBigTextFallback = outcome.mode == HydrationBackendPostMode.BIG_TEXT_FALLBACK,
            errorMessage = outcome.errorMessage,
        )
    }

    fun cancel(): Boolean = backend.cancelHydrationNotification(NOTIFICATION_ID)

    companion object {
        const val CHANNEL_ID = "fittrack_hydration_reminders"
        const val CHANNEL_NAME = "Hydration reminders"
        const val CHANNEL_DESCRIPTION =
            "Periodic water intake reminders tailored to your schedule and daily goal."
        const val NOTIFICATION_ID = 42001

        const val CONTENT_INTENT_REQUEST_CODE = 42002
        const val ALARM_INTENT_REQUEST_CODE = 42003
        const val SNOOZE_15_REQUEST_CODE = 42004
        const val SNOOZE_30_REQUEST_CODE = 42005
        const val SNOOZE_60_REQUEST_CODE = 42006

        const val ACTION_OPEN_HYDRATION =
            "com.example.fittrack.hydration.action.OPEN_HYDRATION"
        const val EXTRA_HYDRATION_DESTINATION =
            "extra_hydration_notification_destination"
        const val DESTINATION_HYDRATION = "hydration"

        const val ACTION_SNOOZE_HYDRATION =
            "com.example.fittrack.hydration.action.SNOOZE"
        const val EXTRA_ACTION_SNOOZE_MINUTES = "extra_hydration_snooze_minutes"
        const val EXTRA_OWNER_USER_ID = "extra_hydration_owner_user_id"
        const val EXTRA_SCHEDULE_REVISION = "extra_hydration_schedule_revision"

        fun pendingIntentFlags(sdkInt: Int): Int =
            if (sdkInt >= Build.VERSION_CODES.M) {
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
            } else {
                PendingIntent.FLAG_UPDATE_CURRENT
            }

        fun snoozeRequestCode(duration: HydrationSnoozeDuration): Int = when (duration) {
            HydrationSnoozeDuration.MINUTES_15 -> SNOOZE_15_REQUEST_CODE
            HydrationSnoozeDuration.MINUTES_30 -> SNOOZE_30_REQUEST_CODE
            HydrationSnoozeDuration.MINUTES_60 -> SNOOZE_60_REQUEST_CODE
        }

        fun buildChannelSpec(): HydrationNotificationChannelSpec = HydrationNotificationChannelSpec(
            id = CHANNEL_ID,
            name = CHANNEL_NAME,
            description = CHANNEL_DESCRIPTION,
            importance = NotificationManager.IMPORTANCE_DEFAULT,
            lockscreenVisibility = Notification.VISIBILITY_PRIVATE,
        )

        fun buildBehaviorSpec(
            sdkInt: Int = Build.VERSION.SDK_INT,
            customViewsAvailable: Boolean = true,
        ): HydrationNotificationBehaviorSpec {
            val decorated = sdkInt >= Build.VERSION_CODES.N && customViewsAvailable
            return HydrationNotificationBehaviorSpec(
                channelId = CHANNEL_ID,
                notificationId = NOTIFICATION_ID,
                ongoing = false,
                autoCancel = true,
                onlyAlertOnce = false,
                category = Notification.CATEGORY_REMINDER,
                visibility = Notification.VISIBILITY_PRIVATE,
                publicVisibility = Notification.VISIBILITY_PUBLIC,
                usesDecoratedCustomViewStyle = decorated,
                usesBigTextFallback = !decorated,
            )
        }

        fun buildContentIntentSpec(
            packageName: String,
            sdkInt: Int = Build.VERSION.SDK_INT,
        ): HydrationContentIntentSpec = HydrationContentIntentSpec(
            packageName = packageName,
            activityClassName = MainActivity::class.java.name,
            action = ACTION_OPEN_HYDRATION,
            destinationKey = EXTRA_HYDRATION_DESTINATION,
            destinationValue = DESTINATION_HYDRATION,
            requestCode = CONTENT_INTENT_REQUEST_CODE,
            flags = pendingIntentFlags(sdkInt),
        )

        fun buildSnoozeActionSpecs(
            packageName: String,
            ownerUserId: String,
            scheduleRevision: Long,
            sdkInt: Int = Build.VERSION.SDK_INT,
            durations: List<HydrationSnoozeDuration> = HydrationSnoozeDuration.entries,
        ): List<HydrationSnoozeActionIntentSpec> {
            val flags = pendingIntentFlags(sdkInt)
            return durations.map { duration ->
                HydrationSnoozeActionIntentSpec(
                    duration = duration,
                    label = duration.actionLabel,
                    packageName = packageName,
                    receiverClassName = HydrationReminderActionReceiver::class.java.name,
                    action = ACTION_SNOOZE_HYDRATION,
                    requestCode = snoozeRequestCode(duration),
                    flags = flags,
                    snoozeMinutes = duration.minutes,
                    ownerUserId = ownerUserId,
                    scheduleRevision = scheduleRevision,
                )
            }
        }
    }
}
