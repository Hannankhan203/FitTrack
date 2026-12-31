package com.example.fittrack.nutrition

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

data class NutritionNotificationChannelSpec(
    val id: String,
    val name: String,
    val description: String,
    val importance: Int,
    val lockscreenVisibility: Int,
)

data class NutritionContentIntentSpec(
    val packageName: String,
    val activityClassName: String,
    val action: String,
    val destinationKey: String,
    val destinationValue: String,
    val mealKey: String,
    val mealValue: String,
    val requestCode: Int,
    val flags: Int,
)

data class NutritionMealNotificationContent(
    val meal: NutritionMealType,
    val title: String,
    val body: String,
    val publicTitle: String = NutritionNotificationManager.PUBLIC_TITLE,
    val publicBody: String = NutritionNotificationManager.PUBLIC_BODY,
    val deliveredAtEpochMs: Long? = null,
) {
    companion object {
        /**
         * Simple baseline wording until final notification copy is approved.
         */
        fun defaultFor(
            meal: NutritionMealType,
            deliveredAtEpochMs: Long? = null,
        ): NutritionMealNotificationContent = NutritionMealNotificationContent(
            meal = meal,
            title = "${meal.label} reminder",
            body = "Time for ${meal.label.lowercase()}.",
            deliveredAtEpochMs = deliveredAtEpochMs,
        )
    }
}

enum class NutritionChannelState {
    ENABLED,
    DISABLED,
    MISSING,
    ERROR,
}

enum class NutritionNotificationAccessIssue(val id: String) {
    APP_NOTIFICATIONS_DISABLED("app_notifications_disabled"),
    CHANNEL_DISABLED("channel_disabled"),
    CHANNEL_MISSING("channel_missing"),
    CHANNEL_CHECK_FAILED("channel_check_failed"),
    POST_NOTIFICATIONS_DENIED("post_notifications_denied"),
}

data class NutritionNotificationPostResult(
    val posted: Boolean,
    val permissionDenied: Boolean,
    val errorCategory: String? = null,
    val postedAtEpochMs: Long? = null,
)

internal interface NutritionNotificationBackend {
    fun ensureChannel()
    fun areNotificationsEnabled(): Boolean
    fun checkChannelState(): NutritionChannelState
    fun isChannelEnabled(): Boolean = checkChannelState() == NutritionChannelState.ENABLED
    fun checkAccessIssue(): NutritionNotificationAccessIssue?
    fun isPermissionAllowed(): Boolean = checkAccessIssue() == null
    fun postMealNotification(
        notificationId: Int,
        content: NutritionMealNotificationContent,
    ): NutritionNotificationPostResult
    fun cancelNotification(notificationId: Int): Boolean
}

internal class AndroidNutritionNotificationBackend(
    context: Context,
    private val clockMs: () -> Long = { System.currentTimeMillis() },
) : NutritionNotificationBackend {
    private val appContext: Context = context.applicationContext
    private val notificationManager: NotificationManager? =
        appContext.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager

    override fun ensureChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            return
        }
        val manager = notificationManager ?: return
        val existing = try {
            manager.getNotificationChannel(NutritionNotificationManager.CHANNEL_ID)
        } catch (_: RuntimeException) {
            return
        }
        if (existing != null) {
            // Respect OS-level user customization once the channel exists.
            return
        }
        val spec = NutritionNotificationManager.buildChannelSpec()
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

    override fun checkChannelState(): NutritionChannelState {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            return NutritionChannelState.ENABLED
        }
        val manager = notificationManager ?: return NutritionChannelState.ERROR
        return try {
            val existing = manager.getNotificationChannel(NutritionNotificationManager.CHANNEL_ID)
                ?: return NutritionChannelState.MISSING
            if (existing.importance == NotificationManager.IMPORTANCE_NONE) {
                NutritionChannelState.DISABLED
            } else {
                NutritionChannelState.ENABLED
            }
        } catch (_: RuntimeException) {
            NutritionChannelState.ERROR
        }
    }

    override fun checkAccessIssue(): NutritionNotificationAccessIssue? {
        if (!areNotificationsEnabled()) {
            return NutritionNotificationAccessIssue.APP_NOTIFICATIONS_DISABLED
        }
        when (checkChannelState()) {
            NutritionChannelState.DISABLED -> return NutritionNotificationAccessIssue.CHANNEL_DISABLED
            NutritionChannelState.MISSING -> return NutritionNotificationAccessIssue.CHANNEL_MISSING
            NutritionChannelState.ERROR -> return NutritionNotificationAccessIssue.CHANNEL_CHECK_FAILED
            NutritionChannelState.ENABLED -> Unit
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val granted = try {
                appContext.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
                    PackageManager.PERMISSION_GRANTED
            } catch (_: RuntimeException) {
                false
            }
            if (!granted) {
                return NutritionNotificationAccessIssue.POST_NOTIFICATIONS_DENIED
            }
        }
        return null
    }

    override fun postMealNotification(
        notificationId: Int,
        content: NutritionMealNotificationContent,
    ): NutritionNotificationPostResult {
        val manager = notificationManager ?: return NutritionNotificationPostResult(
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
            NutritionNotificationPostResult(
                posted = true,
                permissionDenied = false,
                postedAtEpochMs = deliveredEpochMs,
            )
        } catch (_: SecurityException) {
            NutritionNotificationPostResult(
                posted = false,
                permissionDenied = true,
                errorCategory = "security_exception",
            )
        } catch (_: RuntimeException) {
            NutritionNotificationPostResult(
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

    private fun buildNotification(content: NutritionMealNotificationContent): Notification {
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(appContext, NutritionNotificationManager.CHANNEL_ID)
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
            .setStyle(Notification.BigTextStyle().bigText(content.body))
            .setCategory(Notification.CATEGORY_REMINDER)
            .setOngoing(false)
            .setAutoCancel(true)
            .setOnlyAlertOnce(false)
            .setShowWhen(true)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setPublicVersion(buildPublicVersion(content))
            .setContentIntent(createContentIntent(content.meal))

        content.deliveredAtEpochMs?.takeIf { it > 0L }?.let { deliveredMs ->
            builder.setWhen(deliveredMs)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.KITKAT_WATCH) {
            builder.setGroup(NutritionNotificationManager.NOTIFICATION_GROUP_KEY)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
            builder.setColor(resolveColor(R.color.notification_accent))
        }

        return builder.build()
    }

    private fun buildPublicVersion(content: NutritionMealNotificationContent): Notification {
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(appContext, NutritionNotificationManager.CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(appContext)
                .setPriority(Notification.PRIORITY_DEFAULT)
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.KITKAT_WATCH) {
            builder.setGroup(NutritionNotificationManager.NOTIFICATION_GROUP_KEY)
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
            .setOnlyAlertOnce(false)
            .setShowWhen(true)
            .setVisibility(Notification.VISIBILITY_PUBLIC)

        content.deliveredAtEpochMs?.takeIf { it > 0L }?.let { deliveredMs ->
            builder.setWhen(deliveredMs)
        }
        return builder.build()
    }

    private fun createContentIntent(meal: NutritionMealType): PendingIntent {
        val spec = NutritionNotificationManager.buildContentIntentSpec(
            packageName = appContext.packageName,
            meal = meal,
            sdkInt = Build.VERSION.SDK_INT,
        )
        val intent = Intent(appContext, MainActivity::class.java).apply {
            action = spec.action
            `package` = spec.packageName
            putExtra(spec.destinationKey, spec.destinationValue)
            putExtra(spec.mealKey, spec.mealValue)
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
 * Dedicated Android notification manager for FitTrack Nutrition Meal Reminders.
 *
 * Completely independent from `StepNotificationManager` (`41xxx`) and
 * `HydrationNotificationManager` (`42xxx`), using channel ID
 * `fittrack_nutrition_reminders`, group key `fittrack_nutrition`, meal
 * notification IDs `43001..43004`, and content intent request codes
 * `43011..43014`.
 */
class NutritionNotificationManager internal constructor(
    private val backend: NutritionNotificationBackend,
    private val clockMs: () -> Long = { System.currentTimeMillis() },
) {
    constructor(context: Context) : this(
        backend = AndroidNutritionNotificationBackend(context),
    )

    fun ensureChannel() {
        backend.ensureChannel()
    }

    fun areNotificationsEnabled(): Boolean = backend.areNotificationsEnabled()

    fun checkChannelState(): NutritionChannelState = backend.checkChannelState()

    fun isChannelEnabled(): Boolean = backend.isChannelEnabled()

    fun checkAccessIssue(): NutritionNotificationAccessIssue? = backend.checkAccessIssue()

    fun isPermissionAllowed(): Boolean = backend.isPermissionAllowed()

    fun showMealReminder(
        meal: NutritionMealType,
        content: NutritionMealNotificationContent = NutritionMealNotificationContent.defaultFor(meal),
    ): NutritionNotificationPostResult {
        val initialIssue = backend.checkAccessIssue()
        if (initialIssue == NutritionNotificationAccessIssue.CHANNEL_MISSING) {
            backend.ensureChannel()
        }
        val issue = if (initialIssue == NutritionNotificationAccessIssue.CHANNEL_MISSING) {
            backend.checkAccessIssue()
        } else {
            initialIssue
        }
        if (issue != null) {
            return NutritionNotificationPostResult(
                posted = false,
                permissionDenied = true,
                errorCategory = issue.id,
            )
        }

        val deliveredMs = content.deliveredAtEpochMs?.takeIf { it > 0L }
            ?: clockMs().takeIf { it > 0L }
        val result = backend.postMealNotification(
            notificationId = notificationId(meal),
            content = content.copy(meal = meal, deliveredAtEpochMs = deliveredMs),
        )
        return if (result.posted) {
            result.copy(postedAtEpochMs = result.postedAtEpochMs?.takeIf { it > 0L } ?: deliveredMs)
        } else {
            result
        }
    }

    fun cancelMeal(meal: NutritionMealType): Boolean =
        backend.cancelNotification(notificationId(meal))

    fun cancelAll(): Boolean {
        var allSucceeded = true
        for (meal in NutritionMealType.entries) {
            if (!cancelMeal(meal)) {
                allSucceeded = false
            }
        }
        return allSucceeded
    }

    companion object {
        const val CHANNEL_ID = "fittrack_nutrition_reminders"
        const val CHANNEL_NAME = "Meal reminders"
        const val CHANNEL_DESCRIPTION =
            "Daily reminders for your scheduled breakfast, lunch, dinner, and snacks."
        const val NOTIFICATION_GROUP_KEY = "fittrack_nutrition"

        const val BREAKFAST_NOTIFICATION_ID = 43001
        const val LUNCH_NOTIFICATION_ID = 43002
        const val DINNER_NOTIFICATION_ID = 43003
        const val SNACKS_NOTIFICATION_ID = 43004

        const val BREAKFAST_CONTENT_REQUEST_CODE = 43011
        const val LUNCH_CONTENT_REQUEST_CODE = 43012
        const val DINNER_CONTENT_REQUEST_CODE = 43013
        const val SNACKS_CONTENT_REQUEST_CODE = 43014

        const val ACTION_OPEN_NUTRITION =
            "com.example.fittrack.nutrition.action.OPEN_NUTRITION"
        const val EXTRA_NUTRITION_DESTINATION =
            "extra_nutrition_notification_destination"
        const val EXTRA_MEAL_TYPE = NutritionReminderScheduler.EXTRA_MEAL_TYPE
        const val DESTINATION_NUTRITION = "nutrition"

        const val PUBLIC_TITLE = "Meal reminder"
        const val PUBLIC_BODY = "Time to check in with your meal."

        fun notificationId(meal: NutritionMealType): Int = when (meal) {
            NutritionMealType.BREAKFAST -> BREAKFAST_NOTIFICATION_ID
            NutritionMealType.LUNCH -> LUNCH_NOTIFICATION_ID
            NutritionMealType.DINNER -> DINNER_NOTIFICATION_ID
            NutritionMealType.SNACKS -> SNACKS_NOTIFICATION_ID
        }

        fun contentRequestCode(meal: NutritionMealType): Int = when (meal) {
            NutritionMealType.BREAKFAST -> BREAKFAST_CONTENT_REQUEST_CODE
            NutritionMealType.LUNCH -> LUNCH_CONTENT_REQUEST_CODE
            NutritionMealType.DINNER -> DINNER_CONTENT_REQUEST_CODE
            NutritionMealType.SNACKS -> SNACKS_CONTENT_REQUEST_CODE
        }

        fun buildChannelSpec(): NutritionNotificationChannelSpec = NutritionNotificationChannelSpec(
            id = CHANNEL_ID,
            name = CHANNEL_NAME,
            description = CHANNEL_DESCRIPTION,
            importance = NotificationManager.IMPORTANCE_DEFAULT,
            lockscreenVisibility = Notification.VISIBILITY_PRIVATE,
        )

        fun buildContentIntentSpec(
            packageName: String,
            meal: NutritionMealType,
            sdkInt: Int = Build.VERSION.SDK_INT,
        ): NutritionContentIntentSpec = NutritionContentIntentSpec(
            packageName = packageName,
            activityClassName = MainActivity::class.java.name,
            action = ACTION_OPEN_NUTRITION,
            destinationKey = EXTRA_NUTRITION_DESTINATION,
            destinationValue = DESTINATION_NUTRITION,
            mealKey = EXTRA_MEAL_TYPE,
            mealValue = meal.id,
            requestCode = contentRequestCode(meal),
            flags = NutritionReminderScheduler.pendingIntentFlags(sdkInt),
        )
    }
}
