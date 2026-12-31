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
import android.text.format.DateFormat
import android.view.View
import android.widget.RemoteViews
import com.example.fittrack.MainActivity
import com.example.fittrack.R
import java.util.Locale
import java.util.TimeZone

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
    val groupKey: String = HydrationNotificationManager.NOTIFICATION_GROUP_KEY,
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

enum class HydrationChannelState {
    ENABLED,
    DISABLED,
    MISSING,
    ERROR,
}

enum class HydrationNotificationAccessIssue(val errorCategory: String) {
    APP_NOTIFICATIONS_DISABLED(HydrationDiagnosticErrorCategory.APP_NOTIFICATIONS_DISABLED),
    CHANNEL_DISABLED(HydrationDiagnosticErrorCategory.CHANNEL_DISABLED),
    CHANNEL_MISSING(HydrationDiagnosticErrorCategory.CHANNEL_MISSING),
    CHANNEL_CHECK_FAILED(HydrationDiagnosticErrorCategory.CHANNEL_CHECK_FAILED),
    POST_NOTIFICATIONS_DENIED(HydrationDiagnosticErrorCategory.POST_NOTIFICATIONS_DENIED);

    val isChannelIssue: Boolean
        get() = this == CHANNEL_DISABLED || this == CHANNEL_MISSING || this == CHANNEL_CHECK_FAILED
}

data class HydrationNotificationPostResult(
    val posted: Boolean,
    val permissionDenied: Boolean,
    val usedBigTextFallback: Boolean = false,
    val errorMessage: String? = null,
    val errorCategory: String? = null,
    val postedAtEpochMs: Long? = null,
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
    val errorCategory: String? = null,
    val postedAtEpochMs: Long? = null,
)

/**
 * Coordinates the decorated-custom-view attempt and BigTextStyle fallback
 * while capturing a fresh delivery timestamp immediately before each attempt
 * and returning `postedAtEpochMs` strictly when posting succeeds.
 */
internal fun executeHydrationPostAttempt(
    supportsDecoratedCustomView: Boolean,
    presentation: HydrationNotificationPresentationSpec,
    clockMs: () -> Long,
    timeZoneProvider: () -> TimeZone,
    localeProvider: () -> Locale,
    is24HourFormatProvider: () -> Boolean,
    attemptCustomPost: (HydrationNotificationPresentationSpec) -> Unit,
    attemptFallbackPost: (HydrationNotificationPresentationSpec) -> Unit,
): HydrationBackendPostOutcome {
    if (supportsDecoratedCustomView) {
        val customAttemptEpochMs = clockMs().takeIf { it > 0L }
        val customPresentation = if (customAttemptEpochMs != null) {
            presentation.withDeliveryTimestamp(
                deliveredAtEpochMs = customAttemptEpochMs,
                timeZone = timeZoneProvider(),
                locale = localeProvider(),
                is24HourFormat = is24HourFormatProvider(),
            )
        } else {
            presentation
        }
        try {
            attemptCustomPost(customPresentation)
            return HydrationBackendPostOutcome(
                posted = true,
                mode = HydrationBackendPostMode.DECORATED_CUSTOM_VIEW,
                postedAtEpochMs = customAttemptEpochMs,
            )
        } catch (_: SecurityException) {
            return HydrationBackendPostOutcome(
                posted = false,
                mode = HydrationBackendPostMode.FAILED,
                permissionDenied = true,
                errorMessage = "Notification permission denied.",
                errorCategory = HydrationDiagnosticErrorCategory.SECURITY_EXCEPTION,
                postedAtEpochMs = null,
            )
        } catch (_: RuntimeException) {
            // Fall through cleanly to BigTextStyle fallback with a fresh timestamp.
        }
    }

    val fallbackAttemptEpochMs = clockMs().takeIf { it > 0L }
    val fallbackPresentation = if (fallbackAttemptEpochMs != null) {
        presentation.withDeliveryTimestamp(
            deliveredAtEpochMs = fallbackAttemptEpochMs,
            timeZone = timeZoneProvider(),
            locale = localeProvider(),
            is24HourFormat = is24HourFormatProvider(),
        )
    } else {
        presentation
    }
    return try {
        attemptFallbackPost(fallbackPresentation)
        HydrationBackendPostOutcome(
            posted = true,
            mode = HydrationBackendPostMode.BIG_TEXT_FALLBACK,
            postedAtEpochMs = fallbackAttemptEpochMs,
        )
    } catch (_: SecurityException) {
        HydrationBackendPostOutcome(
            posted = false,
            mode = HydrationBackendPostMode.FAILED,
            permissionDenied = true,
            errorMessage = "Notification permission denied.",
            errorCategory = HydrationDiagnosticErrorCategory.SECURITY_EXCEPTION,
            postedAtEpochMs = null,
        )
    } catch (_: RuntimeException) {
        HydrationBackendPostOutcome(
            posted = false,
            mode = HydrationBackendPostMode.FAILED,
            errorMessage = "Notification posting failed.",
            errorCategory = HydrationDiagnosticErrorCategory.RUNTIME_EXCEPTION,
            postedAtEpochMs = null,
        )
    }
}

internal interface HydrationNotificationBackend {
    fun ensureChannel()
    fun areNotificationsEnabled(): Boolean
    fun isChannelEnabled(): Boolean
    fun checkChannelState(): HydrationChannelState =
        if (isChannelEnabled()) HydrationChannelState.ENABLED else HydrationChannelState.DISABLED
    fun isPermissionAllowed(): Boolean
    fun checkAccessIssue(): HydrationNotificationAccessIssue? = when {
        !areNotificationsEnabled() -> HydrationNotificationAccessIssue.APP_NOTIFICATIONS_DISABLED
        checkChannelState() == HydrationChannelState.DISABLED -> HydrationNotificationAccessIssue.CHANNEL_DISABLED
        checkChannelState() == HydrationChannelState.MISSING -> HydrationNotificationAccessIssue.CHANNEL_MISSING
        checkChannelState() == HydrationChannelState.ERROR -> HydrationNotificationAccessIssue.CHANNEL_CHECK_FAILED
        !isPermissionAllowed() -> HydrationNotificationAccessIssue.POST_NOTIFICATIONS_DENIED
        else -> null
    }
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
    private val clockMs: () -> Long = { System.currentTimeMillis() },
    private val timeZoneProvider: () -> TimeZone = { TimeZone.getDefault() },
    private val localeProvider: () -> Locale = { Locale.getDefault() },
    private val is24HourFormatProvider: () -> Boolean = {
        DateFormat.is24HourFormat(context.applicationContext)
    },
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

    override fun checkChannelState(): HydrationChannelState {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            return HydrationChannelState.ENABLED
        }
        val manager = notificationManager ?: return HydrationChannelState.ERROR
        return try {
            val existing = manager.getNotificationChannel(HydrationNotificationManager.CHANNEL_ID)
                ?: return HydrationChannelState.MISSING
            if (existing.importance == NotificationManager.IMPORTANCE_NONE) {
                HydrationChannelState.DISABLED
            } else {
                HydrationChannelState.ENABLED
            }
        } catch (_: RuntimeException) {
            HydrationChannelState.ERROR
        }
    }

    override fun isChannelEnabled(): Boolean = checkChannelState() == HydrationChannelState.ENABLED

    override fun checkAccessIssue(): HydrationNotificationAccessIssue? {
        if (!areNotificationsEnabled()) {
            return HydrationNotificationAccessIssue.APP_NOTIFICATIONS_DISABLED
        }
        when (checkChannelState()) {
            HydrationChannelState.DISABLED -> return HydrationNotificationAccessIssue.CHANNEL_DISABLED
            HydrationChannelState.MISSING -> return HydrationNotificationAccessIssue.CHANNEL_MISSING
            HydrationChannelState.ERROR -> return HydrationNotificationAccessIssue.CHANNEL_CHECK_FAILED
            HydrationChannelState.ENABLED -> Unit
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val granted = try {
                appContext.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
                    PackageManager.PERMISSION_GRANTED
            } catch (_: RuntimeException) {
                false
            }
            if (!granted) {
                return HydrationNotificationAccessIssue.POST_NOTIFICATIONS_DENIED
            }
        }
        return null
    }

    override fun isPermissionAllowed(): Boolean = checkAccessIssue() == null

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
            errorCategory = HydrationDiagnosticErrorCategory.NOTIFICATION_MANAGER_UNAVAILABLE,
        )

        ensureChannel()

        val supportsDecoratedCustomView = Build.VERSION.SDK_INT >= Build.VERSION_CODES.N
        return executeHydrationPostAttempt(
            supportsDecoratedCustomView = supportsDecoratedCustomView,
            presentation = presentation,
            clockMs = clockMs,
            timeZoneProvider = timeZoneProvider,
            localeProvider = localeProvider,
            is24HourFormatProvider = is24HourFormatProvider,
            attemptCustomPost = { datedPresentation ->
                val customNotification = buildNotification(
                    ownerUserId = ownerUserId,
                    scheduleRevision = scheduleRevision,
                    presentation = datedPresentation,
                    useCustomViews = true,
                )
                manager.notify(notificationId, customNotification)
            },
            attemptFallbackPost = { datedPresentation ->
                val fallbackNotification = buildNotification(
                    ownerUserId = ownerUserId,
                    scheduleRevision = scheduleRevision,
                    presentation = datedPresentation,
                    useCustomViews = false,
                )
                manager.notify(notificationId, fallbackNotification)
            },
        )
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
            .setPublicVersion(buildPublicVersion(presentation, behavior.groupKey))
            .setContentIntent(createContentIntent())
        applyDeliveryWhenTimestamp(builder, presentation)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.KITKAT_WATCH) {
            builder.setGroup(behavior.groupKey)
        }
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
        groupKey: String = HydrationNotificationManager.NOTIFICATION_GROUP_KEY,
    ): Notification {
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(appContext, HydrationNotificationManager.CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(appContext)
                .setPriority(Notification.PRIORITY_DEFAULT)
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.KITKAT_WATCH) {
            builder.setGroup(groupKey)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
            builder.setColor(resolveColor(R.color.notification_data_blue))
        }
        builder
            .setSmallIcon(R.drawable.ic_stat_fittrack)
            .setContentTitle(presentation.publicTitle)
            .setContentText(presentation.publicBody)
            .setCategory(Notification.CATEGORY_REMINDER)
            .setOngoing(false)
            .setAutoCancel(true)
            .setOnlyAlertOnce(false)
            .setShowWhen(true)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
        applyDeliveryWhenTimestamp(builder, presentation)
        return builder.build()
    }

    private fun applyDeliveryWhenTimestamp(
        builder: Notification.Builder,
        presentation: HydrationNotificationPresentationSpec,
    ) {
        HydrationNotificationManager.resolveDeliveryWhenEpochMs(presentation)?.let { deliveredMs ->
            builder.setWhen(deliveredMs)
        }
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
    private val clockMs: () -> Long = { System.currentTimeMillis() },
) {
    constructor(context: Context) : this(
        backend = AndroidHydrationNotificationBackend(context),
    )

    fun ensureChannel() {
        backend.ensureChannel()
    }

    fun areNotificationsEnabled(): Boolean = backend.areNotificationsEnabled()

    fun checkChannelState(): HydrationChannelState = backend.checkChannelState()

    fun isChannelEnabled(): Boolean = backend.isChannelEnabled()

    fun checkAccessIssue(): HydrationNotificationAccessIssue? = backend.checkAccessIssue()

    fun isPermissionAllowed(): Boolean = backend.isPermissionAllowed()

    fun showReminder(
        ownerUserId: String,
        scheduleRevision: Long,
        presentation: HydrationNotificationPresentationSpec,
    ): HydrationNotificationPostResult {
        val initialIssue = backend.checkAccessIssue()
        if (initialIssue == HydrationNotificationAccessIssue.CHANNEL_MISSING) {
            backend.ensureChannel()
        }
        val issue = if (initialIssue == HydrationNotificationAccessIssue.CHANNEL_MISSING) {
            backend.checkAccessIssue()
        } else {
            initialIssue
        }
        if (issue != null) {
            return HydrationNotificationPostResult(
                posted = false,
                permissionDenied = true,
                errorMessage = "Hydration notifications are not permitted by Android.",
                errorCategory = issue.errorCategory,
                postedAtEpochMs = null,
            )
        }

        val outcome = backend.postHydrationNotification(
            notificationId = NOTIFICATION_ID,
            ownerUserId = ownerUserId,
            scheduleRevision = scheduleRevision,
            presentation = presentation,
        )
        val postedAtEpochMs = if (outcome.posted) {
            outcome.postedAtEpochMs?.takeIf { it > 0L } ?: clockMs().takeIf { it > 0L }
        } else {
            null
        }
        return HydrationNotificationPostResult(
            posted = outcome.posted,
            permissionDenied = outcome.permissionDenied,
            usedBigTextFallback = outcome.mode == HydrationBackendPostMode.BIG_TEXT_FALLBACK,
            errorMessage = outcome.errorMessage,
            errorCategory = outcome.errorCategory,
            postedAtEpochMs = postedAtEpochMs,
        )
    }

    fun cancel(): Boolean = backend.cancelHydrationNotification(NOTIFICATION_ID)

    companion object {
        const val CHANNEL_ID = "fittrack_hydration_reminders"
        const val CHANNEL_NAME = "Hydration reminders"
        const val CHANNEL_DESCRIPTION =
            "Periodic water intake reminders tailored to your schedule and daily goal."
        const val NOTIFICATION_ID = 42001
        const val NOTIFICATION_GROUP_KEY = "fittrack_hydration"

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
                groupKey = NOTIFICATION_GROUP_KEY,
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

        /**
         * Returns the authoritative epoch-millisecond delivery timestamp to pass to
         * `Notification.Builder.setWhen(...)` for both primary and public hydration
         * notifications. Strictly uses [HydrationNotificationPresentationSpec.deliveredEpochMs]
         * and never substitutes [HydrationNotificationPresentationSpec.scheduledEpochMs].
         */
        internal fun resolveDeliveryWhenEpochMs(
            presentation: HydrationNotificationPresentationSpec,
        ): Long? = presentation.deliveredEpochMs?.takeIf { it > 0L }
    }
}
