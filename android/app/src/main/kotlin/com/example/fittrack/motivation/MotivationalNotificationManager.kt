package com.example.fittrack.motivation

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.view.View
import android.widget.RemoteViews
import com.example.fittrack.MainActivity
import com.example.fittrack.R

data class MotivationalNotificationChannelSpec(
    val id: String,
    val name: String,
    val description: String,
    val importance: Int,
    val lockscreenVisibility: Int,
)

data class MotivationalNotificationBehaviorSpec(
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
    val usesChronometer: Boolean,
    val usesDecoratedCustomView: Boolean,
)

data class MotivationalContentIntentSpec(
    val packageName: String,
    val activityClassName: String,
    val action: String,
    val destinationKey: String,
    val destinationValue: String,
    val requestCode: Int,
    val flags: Int,
)

/**
 * Presentation content for a FitTrack Personalized Motivational Notification.
 *
 * Strictly separates [deliveredAtEpochMs] (passed to `Notification.Builder.setWhen`
 * with `setShowWhen(true)` and `setUsesChronometer(false)`) from [scheduledEpochMs]
 * so Android displays the actual delivery time rather than the planned alarm slot.
 */
data class MotivationalNotificationContent(
    val messageId: String,
    val categoryLabel: String,
    val title: String,
    val body: String,
    val habitTip: String? = null,
    val publicTitle: String = MotivationalNotificationManager.PUBLIC_TITLE,
    val publicBody: String = MotivationalNotificationManager.PUBLIC_BODY,
    val contentDescription: String = MotivationalNotificationManager.DEFAULT_CONTENT_DESCRIPTION,
    val scheduledEpochMs: Long? = null,
    val deliveredAtEpochMs: Long? = null,
    val onlyAlertOnce: Boolean = false,
) {
    fun normalizedHabitTip(): String? = habitTip?.trim()?.takeIf { it.isNotEmpty() }

    fun toBigText(): String = buildString {
        append(body.trim())
        val tip = normalizedHabitTip()
        if (tip != null) {
            append("\n\n")
            append(MotivationalNotificationManager.HABIT_TIP_PREFIX)
            append(tip)
        }
    }

    companion object {
        fun fromMessage(
            message: MotivationalMessage,
            scheduledEpochMs: Long? = null,
            deliveredAtEpochMs: Long? = null,
            onlyAlertOnce: Boolean = false,
        ): MotivationalNotificationContent = MotivationalNotificationContent(
            messageId = message.id,
            categoryLabel = message.category.label,
            title = message.title,
            body = message.body,
            habitTip = message.habitTip,
            scheduledEpochMs = scheduledEpochMs?.takeIf { it > 0L },
            deliveredAtEpochMs = deliveredAtEpochMs?.takeIf { it > 0L },
            onlyAlertOnce = onlyAlertOnce,
        )
    }
}

enum class MotivationalChannelState {
    ENABLED,
    DISABLED,
    MISSING,
    ERROR,
}

enum class MotivationalNotificationAccessIssue(val id: String) {
    APP_NOTIFICATIONS_DISABLED("app_notifications_disabled"),
    CHANNEL_DISABLED("channel_disabled"),
    CHANNEL_MISSING("channel_missing"),
    CHANNEL_CHECK_FAILED("channel_check_failed"),
    POST_NOTIFICATIONS_DENIED("post_notifications_denied"),
}

enum class MotivationalBackendPostMode {
    CUSTOM_DECORATED,
    BIG_TEXT_FALLBACK,
    FAILED,
}

data class MotivationalBackendPostOutcome(
    val posted: Boolean,
    val mode: MotivationalBackendPostMode,
    val permissionDenied: Boolean = false,
    val errorCategory: String? = null,
    val postedAtEpochMs: Long? = null,
)

data class MotivationalNotificationPostResult(
    val posted: Boolean,
    val permissionDenied: Boolean,
    val usedBigTextFallback: Boolean = false,
    val errorCategory: String? = null,
    val postedAtEpochMs: Long? = null,
)

internal interface MotivationalNotificationBackend {
    fun ensureChannel()
    fun areNotificationsEnabled(): Boolean
    fun checkChannelState(): MotivationalChannelState
    fun isChannelEnabled(): Boolean = checkChannelState() == MotivationalChannelState.ENABLED
    fun checkAccessIssue(): MotivationalNotificationAccessIssue?
    fun isPermissionAllowed(): Boolean = checkAccessIssue() == null
    fun postMotivationalNotification(
        notificationId: Int,
        content: MotivationalNotificationContent,
    ): MotivationalBackendPostOutcome
    fun cancelNotification(notificationId: Int): Boolean
}

internal fun executeMotivationPostAttempt(
    supportsDecoratedCustomView: Boolean,
    content: MotivationalNotificationContent,
    clockMs: () -> Long,
    attemptCustomPost: (MotivationalNotificationContent) -> Unit,
    attemptFallbackPost: (MotivationalNotificationContent) -> Unit,
): MotivationalBackendPostOutcome {
    val deliveredEpochMs = content.deliveredAtEpochMs?.takeIf { it > 0L }
        ?: clockMs().takeIf { it > 0L }
    val resolvedContent = content.copy(deliveredAtEpochMs = deliveredEpochMs)

    if (supportsDecoratedCustomView) {
        try {
            attemptCustomPost(resolvedContent)
            return MotivationalBackendPostOutcome(
                posted = true,
                mode = MotivationalBackendPostMode.CUSTOM_DECORATED,
                postedAtEpochMs = deliveredEpochMs,
            )
        } catch (_: SecurityException) {
            return MotivationalBackendPostOutcome(
                posted = false,
                mode = MotivationalBackendPostMode.FAILED,
                permissionDenied = true,
                errorCategory = "security_exception",
            )
        } catch (_: RuntimeException) {
            // Fall through to BigTextStyle when custom RemoteViews fail to inflate or post.
        }
    }

    return try {
        attemptFallbackPost(resolvedContent)
        MotivationalBackendPostOutcome(
            posted = true,
            mode = MotivationalBackendPostMode.BIG_TEXT_FALLBACK,
            postedAtEpochMs = deliveredEpochMs,
        )
    } catch (_: SecurityException) {
        MotivationalBackendPostOutcome(
            posted = false,
            mode = MotivationalBackendPostMode.FAILED,
            permissionDenied = true,
            errorCategory = "security_exception",
        )
    } catch (_: RuntimeException) {
        MotivationalBackendPostOutcome(
            posted = false,
            mode = MotivationalBackendPostMode.FAILED,
            permissionDenied = false,
            errorCategory = "runtime_exception",
        )
    }
}

internal class AndroidMotivationalNotificationBackend(
    context: Context,
    private val clockMs: () -> Long = { System.currentTimeMillis() },
) : MotivationalNotificationBackend {
    private val appContext: Context = context.applicationContext
    private val notificationManager: NotificationManager? =
        appContext.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager

    override fun ensureChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            return
        }
        val manager = notificationManager ?: return
        val existing = try {
            manager.getNotificationChannel(MotivationalNotificationManager.CHANNEL_ID)
        } catch (_: RuntimeException) {
            return
        }
        if (existing != null) {
            // Respect OS-level user customization once the channel exists.
            return
        }
        val spec = MotivationalNotificationManager.buildChannelSpec()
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

    override fun checkChannelState(): MotivationalChannelState {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            return MotivationalChannelState.ENABLED
        }
        val manager = notificationManager ?: return MotivationalChannelState.ERROR
        return try {
            val existing = manager.getNotificationChannel(MotivationalNotificationManager.CHANNEL_ID)
                ?: return MotivationalChannelState.MISSING
            if (existing.importance == NotificationManager.IMPORTANCE_NONE) {
                MotivationalChannelState.DISABLED
            } else {
                MotivationalChannelState.ENABLED
            }
        } catch (_: RuntimeException) {
            MotivationalChannelState.ERROR
        }
    }

    override fun checkAccessIssue(): MotivationalNotificationAccessIssue? {
        if (!areNotificationsEnabled()) {
            return MotivationalNotificationAccessIssue.APP_NOTIFICATIONS_DISABLED
        }
        when (checkChannelState()) {
            MotivationalChannelState.DISABLED ->
                return MotivationalNotificationAccessIssue.CHANNEL_DISABLED
            MotivationalChannelState.MISSING ->
                return MotivationalNotificationAccessIssue.CHANNEL_MISSING
            MotivationalChannelState.ERROR ->
                return MotivationalNotificationAccessIssue.CHANNEL_CHECK_FAILED
            MotivationalChannelState.ENABLED -> Unit
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val granted = try {
                appContext.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
                    PackageManager.PERMISSION_GRANTED
            } catch (_: RuntimeException) {
                false
            }
            if (!granted) {
                return MotivationalNotificationAccessIssue.POST_NOTIFICATIONS_DENIED
            }
        }
        return null
    }

    override fun postMotivationalNotification(
        notificationId: Int,
        content: MotivationalNotificationContent,
    ): MotivationalBackendPostOutcome {
        val manager = notificationManager ?: return MotivationalBackendPostOutcome(
            posted = false,
            mode = MotivationalBackendPostMode.FAILED,
            permissionDenied = false,
            errorCategory = "notification_manager_unavailable",
        )
        ensureChannel()

        val supportsDecoratedCustomView = Build.VERSION.SDK_INT >= Build.VERSION_CODES.N
        return executeMotivationPostAttempt(
            supportsDecoratedCustomView = supportsDecoratedCustomView,
            content = content,
            clockMs = clockMs,
            attemptCustomPost = { resolvedContent ->
                val customNotification = buildNotification(
                    content = resolvedContent,
                    useCustomViews = true,
                )
                manager.notify(notificationId, customNotification)
            },
            attemptFallbackPost = { resolvedContent ->
                val fallbackNotification = buildNotification(
                    content = resolvedContent,
                    useCustomViews = false,
                )
                manager.notify(notificationId, fallbackNotification)
            },
        )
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

    private fun buildNotification(
        content: MotivationalNotificationContent,
        useCustomViews: Boolean,
    ): Notification {
        val behavior = MotivationalNotificationManager.buildBehaviorSpec(
            sdkInt = Build.VERSION.SDK_INT,
            customViewsAvailable = useCustomViews,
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

        val bigText = content.toBigText()
        builder
            .setSmallIcon(R.drawable.ic_stat_fittrack)
            .setContentTitle(content.title)
            .setContentText(content.body)
            .setTicker(content.contentDescription)
            .setCategory(behavior.category)
            .setOngoing(behavior.ongoing)
            .setAutoCancel(behavior.autoCancel)
            .setOnlyAlertOnce(behavior.onlyAlertOnce)
            .setShowWhen(behavior.showWhen)
            .setUsesChronometer(behavior.usesChronometer)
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

        if (behavior.usesDecoratedCustomView && Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            val compactViews = buildCompactRemoteViews(content)
            val expandedViews = buildExpandedRemoteViews(content)
            builder
                .setStyle(Notification.DecoratedCustomViewStyle())
                .setCustomContentView(compactViews)
                .setCustomBigContentView(expandedViews)
        } else {
            builder.setStyle(Notification.BigTextStyle().bigText(bigText))
        }

        return builder.build()
    }

    private fun buildPublicVersion(
        content: MotivationalNotificationContent,
        groupKey: String,
    ): Notification {
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(appContext, MotivationalNotificationManager.CHANNEL_ID)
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
            .setUsesChronometer(false)
            .setVisibility(Notification.VISIBILITY_PUBLIC)

        applyDeliveryWhenTimestamp(builder, content)
        return builder.build()
    }

    private fun applyDeliveryWhenTimestamp(
        builder: Notification.Builder,
        content: MotivationalNotificationContent,
    ) {
        MotivationalNotificationManager.resolveDeliveryWhenEpochMs(content)?.let { deliveredMs ->
            builder.setWhen(deliveredMs)
        }
    }

    private fun createContentIntent(): PendingIntent {
        val spec = MotivationalNotificationManager.buildContentIntentSpec(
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

    private fun buildCompactRemoteViews(
        content: MotivationalNotificationContent,
    ): RemoteViews = RemoteViews(
        appContext.packageName,
        R.layout.notification_motivation_compact,
    ).apply {
        setTextViewText(R.id.notif_motivation_compact_title, content.title)
        setTextViewText(R.id.notif_motivation_compact_body, content.body)
        if (content.categoryLabel.isNotBlank()) {
            setViewVisibility(R.id.notif_motivation_compact_category, View.VISIBLE)
            setTextViewText(R.id.notif_motivation_compact_category, content.categoryLabel)
        } else {
            setViewVisibility(R.id.notif_motivation_compact_category, View.GONE)
        }
    }

    private fun buildExpandedRemoteViews(
        content: MotivationalNotificationContent,
    ): RemoteViews = RemoteViews(
        appContext.packageName,
        R.layout.notification_motivation_expanded,
    ).apply {
        setTextViewText(R.id.notif_motivation_expanded_title, content.title)
        setTextViewText(R.id.notif_motivation_expanded_body, content.body)
        if (content.categoryLabel.isNotBlank()) {
            setViewVisibility(R.id.notif_motivation_expanded_category, View.VISIBLE)
            setTextViewText(R.id.notif_motivation_expanded_category, content.categoryLabel)
        } else {
            setViewVisibility(R.id.notif_motivation_expanded_category, View.GONE)
        }
        val tip = content.normalizedHabitTip()
        if (tip != null) {
            setViewVisibility(R.id.notif_motivation_expanded_tip_card, View.VISIBLE)
            setTextViewText(R.id.notif_motivation_expanded_tip_text, tip)
        } else {
            setViewVisibility(R.id.notif_motivation_expanded_tip_card, View.GONE)
        }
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
 * Dedicated Android notification manager for FitTrack Personalized Motivational
 * Notifications.
 *
 * Completely isolated from Steps (`41xxx`), Hydration (`42xxx`), Nutrition
 * (`43xxx`), and Workouts (`44xxx`), using channel ID
 * `fittrack_motivational_notifications`, group key `fittrack_motivation`,
 * notification ID `45001`, and content intent request code `45002`.
 */
class MotivationalNotificationManager internal constructor(
    private val backend: MotivationalNotificationBackend,
    private val clockMs: () -> Long = { System.currentTimeMillis() },
) {
    constructor(context: Context) : this(
        backend = AndroidMotivationalNotificationBackend(context),
    )

    fun ensureChannel() {
        backend.ensureChannel()
    }

    fun areNotificationsEnabled(): Boolean = backend.areNotificationsEnabled()

    fun checkChannelState(): MotivationalChannelState = backend.checkChannelState()

    fun isChannelEnabled(): Boolean = backend.isChannelEnabled()

    fun checkAccessIssue(): MotivationalNotificationAccessIssue? = backend.checkAccessIssue()

    fun isPermissionAllowed(): Boolean = backend.isPermissionAllowed()

    fun showMessage(
        content: MotivationalNotificationContent,
    ): MotivationalNotificationPostResult {
        val initialIssue = backend.checkAccessIssue()
        if (initialIssue == MotivationalNotificationAccessIssue.CHANNEL_MISSING) {
            backend.ensureChannel()
        }
        val issue = if (initialIssue == MotivationalNotificationAccessIssue.CHANNEL_MISSING) {
            backend.checkAccessIssue()
        } else {
            initialIssue
        }
        if (issue != null) {
            return MotivationalNotificationPostResult(
                posted = false,
                permissionDenied = true,
                errorCategory = issue.id,
            )
        }

        val deliveredMs = content.deliveredAtEpochMs?.takeIf { it > 0L }
            ?: clockMs().takeIf { it > 0L }
        val outcome = backend.postMotivationalNotification(
            notificationId = NOTIFICATION_ID,
            content = content.copy(deliveredAtEpochMs = deliveredMs),
        )
        val postedAtEpochMs = if (outcome.posted) {
            outcome.postedAtEpochMs?.takeIf { it > 0L } ?: deliveredMs
        } else {
            null
        }
        return MotivationalNotificationPostResult(
            posted = outcome.posted,
            permissionDenied = outcome.permissionDenied,
            usedBigTextFallback = outcome.mode == MotivationalBackendPostMode.BIG_TEXT_FALLBACK,
            errorCategory = outcome.errorCategory,
            postedAtEpochMs = postedAtEpochMs,
        )
    }

    fun showMessage(
        message: MotivationalMessage,
        scheduledEpochMs: Long? = null,
        deliveredAtEpochMs: Long? = null,
        onlyAlertOnce: Boolean = false,
    ): MotivationalNotificationPostResult = showMessage(
        MotivationalNotificationContent.fromMessage(
            message = message,
            scheduledEpochMs = scheduledEpochMs,
            deliveredAtEpochMs = deliveredAtEpochMs,
            onlyAlertOnce = onlyAlertOnce,
        ),
    )

    fun cancel(): Boolean = backend.cancelNotification(NOTIFICATION_ID)

    companion object {
        const val CHANNEL_ID = MotivationIdentifiers.CHANNEL_ID
        const val CHANNEL_NAME = "Motivational notifications"
        const val CHANNEL_DESCRIPTION =
            "Gentle, offline encouragement to keep your daily health habits steady."
        const val NOTIFICATION_ID = MotivationIdentifiers.NOTIFICATION_ID
        const val NOTIFICATION_GROUP_KEY = MotivationIdentifiers.NOTIFICATION_GROUP_KEY

        const val CONTENT_INTENT_REQUEST_CODE = MotivationIdentifiers.CONTENT_INTENT_REQUEST_CODE

        const val ACTION_OPEN_MOTIVATION =
            "com.example.fittrack.motivation.action.OPEN_MOTIVATION"
        const val EXTRA_MOTIVATION_DESTINATION =
            "extra_motivation_notification_destination"
        const val DESTINATION_MOTIVATION = "motivation"

        const val PUBLIC_TITLE = "FitTrack"
        const val PUBLIC_BODY = "A short note to support your routine today."
        const val DEFAULT_CONTENT_DESCRIPTION =
            "Daily motivational note from FitTrack. Tap to open."
        const val HABIT_TIP_PREFIX = "Try this: "

        fun pendingIntentFlags(sdkInt: Int): Int =
            if (sdkInt >= Build.VERSION_CODES.M) {
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
            } else {
                PendingIntent.FLAG_UPDATE_CURRENT
            }

        fun buildChannelSpec(): MotivationalNotificationChannelSpec =
            MotivationalNotificationChannelSpec(
                id = CHANNEL_ID,
                name = CHANNEL_NAME,
                description = CHANNEL_DESCRIPTION,
                importance = NotificationManager.IMPORTANCE_DEFAULT,
                lockscreenVisibility = Notification.VISIBILITY_PRIVATE,
            )

        fun buildBehaviorSpec(
            sdkInt: Int = Build.VERSION.SDK_INT,
            customViewsAvailable: Boolean = true,
            onlyAlertOnce: Boolean = false,
        ): MotivationalNotificationBehaviorSpec = MotivationalNotificationBehaviorSpec(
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
            usesChronometer = false,
            usesDecoratedCustomView =
                customViewsAvailable && sdkInt >= Build.VERSION_CODES.N,
        )

        fun buildContentIntentSpec(
            packageName: String,
            sdkInt: Int = Build.VERSION.SDK_INT,
        ): MotivationalContentIntentSpec = MotivationalContentIntentSpec(
            packageName = packageName,
            activityClassName = MainActivity::class.java.name,
            action = ACTION_OPEN_MOTIVATION,
            destinationKey = EXTRA_MOTIVATION_DESTINATION,
            destinationValue = DESTINATION_MOTIVATION,
            requestCode = CONTENT_INTENT_REQUEST_CODE,
            flags = pendingIntentFlags(sdkInt),
        )

        /**
         * Returns the authoritative epoch-millisecond delivery timestamp for
         * `Notification.Builder.setWhen(...)` on both primary and public versions.
         * Strictly uses [MotivationalNotificationContent.deliveredAtEpochMs] and never
         * substitutes [MotivationalNotificationContent.scheduledEpochMs].
         */
        internal fun resolveDeliveryWhenEpochMs(
            content: MotivationalNotificationContent,
        ): Long? = content.deliveredAtEpochMs?.takeIf { it > 0L }
    }
}
