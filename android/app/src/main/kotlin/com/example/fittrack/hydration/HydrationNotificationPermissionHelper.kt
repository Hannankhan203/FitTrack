package com.example.fittrack.hydration

import android.Manifest
import android.app.Activity
import android.app.NotificationManager
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings

/**
 * Snapshot of Android app-level notifications, channel availability, and API 33+
 * `POST_NOTIFICATIONS` runtime permission state for FitTrack hydration reminders.
 */
data class HydrationNotificationPermissionSnapshot(
    val status: String,
    val notificationsEnabled: Boolean,
    val channelEnabled: Boolean,
    val runtimePermissionGranted: Boolean,
    val canShowNotification: Boolean,
    val hasRequestedPermission: Boolean = true,
) {
    fun toChannelMap(): Map<String, Any> = mapOf(
        "status" to status,
        "notificationsEnabled" to notificationsEnabled,
        "channelEnabled" to channelEnabled,
        "runtimePermissionGranted" to runtimePermissionGranted,
        "canShowNotification" to canShowNotification,
        "hasRequestedPermission" to hasRequestedPermission,
    )
}

interface HydrationPermissionPlatformGateway {
    fun sdkInt(): Int
    fun areNotificationsEnabled(): Boolean
    fun isChannelEnabled(channelId: String): Boolean
    fun checkChannelState(channelId: String): HydrationChannelState =
        if (isChannelEnabled(channelId)) HydrationChannelState.ENABLED else HydrationChannelState.DISABLED
    fun isPostNotificationsGranted(): Boolean
    fun hasRequestedPermissionBefore(): Boolean
    fun markPermissionRequested()
    fun shouldShowRequestPermissionRationale(activity: Activity): Boolean
    fun requestPostNotifications(activity: Activity, requestCode: Int)
    fun openAppNotificationSettings(activity: Activity?): Boolean
}

class AndroidHydrationPermissionPlatformGateway(
    context: Context,
) : HydrationPermissionPlatformGateway {
    private val appContext: Context = context.applicationContext
    private val notificationManager: NotificationManager? =
        appContext.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
    private val preferences = appContext.getSharedPreferences(
        PREFERENCES_NAME,
        Context.MODE_PRIVATE,
    )

    override fun sdkInt(): Int = Build.VERSION.SDK_INT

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

    override fun isChannelEnabled(channelId: String): Boolean =
        checkChannelState(channelId) == HydrationChannelState.ENABLED

    override fun checkChannelState(channelId: String): HydrationChannelState {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            return HydrationChannelState.ENABLED
        }
        val manager = notificationManager ?: return HydrationChannelState.ERROR
        return try {
            val channel = manager.getNotificationChannel(channelId)
                ?: return HydrationChannelState.MISSING
            if (channel.importance == NotificationManager.IMPORTANCE_NONE) {
                HydrationChannelState.DISABLED
            } else {
                HydrationChannelState.ENABLED
            }
        } catch (_: RuntimeException) {
            HydrationChannelState.ERROR
        }
    }

    override fun isPostNotificationsGranted(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            return true
        }
        return try {
            appContext.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
                PackageManager.PERMISSION_GRANTED
        } catch (_: RuntimeException) {
            false
        }
    }

    override fun hasRequestedPermissionBefore(): Boolean =
        preferences.getBoolean(KEY_HAS_REQUESTED, false)

    override fun markPermissionRequested() {
        preferences.edit().putBoolean(KEY_HAS_REQUESTED, true).apply()
    }

    override fun shouldShowRequestPermissionRationale(activity: Activity): Boolean =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            activity.shouldShowRequestPermissionRationale(Manifest.permission.POST_NOTIFICATIONS)
        } else {
            false
        }

    override fun requestPostNotifications(activity: Activity, requestCode: Int) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            activity.requestPermissions(
                arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                requestCode,
            )
        }
    }

    override fun openAppNotificationSettings(activity: Activity?): Boolean {
        val targetContext: Context = activity ?: appContext
        val notificationIntent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                putExtra(Settings.EXTRA_APP_PACKAGE, targetContext.packageName)
                if (activity == null) {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
            }
        } else {
            null
        }

        if (notificationIntent != null && tryStartActivity(targetContext, notificationIntent)) {
            return true
        }

        val appDetailsIntent = Intent(
            Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
            Uri.fromParts("package", targetContext.packageName, null),
        ).apply {
            addCategory(Intent.CATEGORY_DEFAULT)
            if (activity == null) {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
        }
        return tryStartActivity(targetContext, appDetailsIntent)
    }

    private fun tryStartActivity(context: Context, intent: Intent): Boolean = try {
        context.startActivity(intent)
        true
    } catch (_: ActivityNotFoundException) {
        false
    } catch (_: SecurityException) {
        false
    } catch (_: RuntimeException) {
        false
    }

    companion object {
        private const val PREFERENCES_NAME = "fittrack_hydration_notification_permissions"
        private const val KEY_HAS_REQUESTED = "post_notifications_requested"
    }
}

/**
 * Manages `POST_NOTIFICATIONS` permission checks, explicit user-initiated
 * requests, and Android notification settings navigation for hydration
 * reminders independently of FitTrack's step-tracking permission classes.
 */
class HydrationNotificationPermissionHelper internal constructor(
    private val gateway: HydrationPermissionPlatformGateway,
    private val channelId: String = HydrationNotificationManager.CHANNEL_ID,
) {
    constructor(context: Context) : this(
        gateway = AndroidHydrationPermissionPlatformGateway(context),
    )

    private var pendingCallback: ((HydrationNotificationPermissionSnapshot) -> Unit)? = null

    fun checkPermission(activity: Activity?): HydrationNotificationPermissionSnapshot {
        val notificationsEnabled = gateway.areNotificationsEnabled()
        val channelEnabled = gateway.isChannelEnabled(channelId)
        val effectiveOsEnabled = notificationsEnabled && channelEnabled

        if (gateway.sdkInt() < Build.VERSION_CODES.TIRAMISU) {
            val status = if (effectiveOsEnabled) {
                STATUS_NOT_REQUIRED
            } else {
                STATUS_DENIED
            }
            return HydrationNotificationPermissionSnapshot(
                status = status,
                notificationsEnabled = notificationsEnabled,
                channelEnabled = channelEnabled,
                runtimePermissionGranted = true,
                canShowNotification = effectiveOsEnabled,
                hasRequestedPermission = true,
            )
        }

        val runtimeGranted = gateway.isPostNotificationsGranted()
        val requestedBefore = gateway.hasRequestedPermissionBefore()
        val status = when {
            runtimeGranted && effectiveOsEnabled -> STATUS_GRANTED
            runtimeGranted -> STATUS_DENIED
            !requestedBefore -> STATUS_DENIED
            activity != null && !gateway.shouldShowRequestPermissionRationale(activity) ->
                STATUS_PERMANENTLY_DENIED
            else -> STATUS_DENIED
        }

        return HydrationNotificationPermissionSnapshot(
            status = status,
            notificationsEnabled = notificationsEnabled,
            channelEnabled = channelEnabled,
            runtimePermissionGranted = runtimeGranted,
            canShowNotification = runtimeGranted && effectiveOsEnabled,
            hasRequestedPermission = requestedBefore || runtimeGranted,
        )
    }

    fun isPermissionAllowed(): Boolean = checkPermission(activity = null).canShowNotification

    fun requestPermission(
        activity: Activity?,
        onResult: (HydrationNotificationPermissionSnapshot) -> Unit,
    ) {
        if (gateway.sdkInt() < Build.VERSION_CODES.TIRAMISU) {
            onResult(checkPermission(activity))
            return
        }
        if (gateway.isPostNotificationsGranted()) {
            onResult(checkPermission(activity))
            return
        }
        if (activity == null || pendingCallback != null) {
            onResult(checkPermission(activity))
            return
        }

        pendingCallback = onResult
        gateway.requestPostNotifications(activity, REQUEST_CODE_POST_NOTIFICATIONS)
    }

    fun onRequestPermissionsResult(
        activity: Activity,
        requestCode: Int,
        @Suppress("UNUSED_PARAMETER") permissions: Array<out String>,
        grantResults: IntArray,
    ): Boolean {
        if (requestCode != REQUEST_CODE_POST_NOTIFICATIONS) {
            return false
        }
        val callback = pendingCallback
        pendingCallback = null

        val snapshot = if (gateway.sdkInt() < Build.VERSION_CODES.TIRAMISU) {
            checkPermission(activity)
        } else {
            val notificationsEnabled = gateway.areNotificationsEnabled()
            val channelEnabled = gateway.isChannelEnabled(channelId)
            val effectiveOsEnabled = notificationsEnabled && channelEnabled
            val runtimeGranted = gateway.isPostNotificationsGranted()
            val status = when {
                runtimeGranted && effectiveOsEnabled -> {
                    gateway.markPermissionRequested()
                    STATUS_GRANTED
                }
                runtimeGranted -> {
                    gateway.markPermissionRequested()
                    STATUS_DENIED
                }
                grantResults.isEmpty() -> {
                    // Interrupted permission prompt should not look like permanent denial.
                    STATUS_DENIED
                }
                else -> {
                    gateway.markPermissionRequested()
                    if (gateway.shouldShowRequestPermissionRationale(activity)) {
                        STATUS_DENIED
                    } else {
                        STATUS_PERMANENTLY_DENIED
                    }
                }
            }
            HydrationNotificationPermissionSnapshot(
                status = status,
                notificationsEnabled = notificationsEnabled,
                channelEnabled = channelEnabled,
                runtimePermissionGranted = runtimeGranted,
                canShowNotification = runtimeGranted && effectiveOsEnabled,
                hasRequestedPermission = gateway.hasRequestedPermissionBefore() || runtimeGranted,
            )
        }

        callback?.invoke(snapshot)
        return true
    }

    fun openNotificationSettings(activity: Activity?): Boolean =
        gateway.openAppNotificationSettings(activity)

    fun cancelPendingRequest() {
        val callback = pendingCallback
        pendingCallback = null
        callback?.invoke(checkPermission(activity = null))
    }

    companion object {
        const val REQUEST_CODE_POST_NOTIFICATIONS = 32043

        const val STATUS_GRANTED = "granted"
        const val STATUS_DENIED = "denied"
        const val STATUS_PERMANENTLY_DENIED = "permanently_denied"
        const val STATUS_NOT_REQUIRED = "not_required"
    }
}
