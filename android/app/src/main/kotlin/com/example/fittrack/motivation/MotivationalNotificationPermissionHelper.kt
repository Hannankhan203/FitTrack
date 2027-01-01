package com.example.fittrack.motivation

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
 * Snapshot of Android app-level notifications, motivational channel state, and
 * API 33+ `POST_NOTIFICATIONS` runtime permission state.
 */
data class MotivationalNotificationPermissionSnapshot(
    val status: String,
    val notificationsEnabled: Boolean,
    val channelEnabled: Boolean,
    val runtimePermissionGranted: Boolean,
    val canShowNotification: Boolean,
    val hasRequestedPermission: Boolean = true,
    val channelState: MotivationalChannelState =
        if (channelEnabled) MotivationalChannelState.ENABLED else MotivationalChannelState.DISABLED,
    val notificationManagerAvailable: Boolean = true,
    val errorCategory: String? = null,
) {
    fun toChannelMap(): Map<String, Any?> = mapOf(
        "status" to status,
        "notificationsEnabled" to notificationsEnabled,
        "channelEnabled" to channelEnabled,
        "channelState" to MotivationalNotificationPermissionHelper.channelStateId(channelState),
        "runtimePermissionGranted" to runtimePermissionGranted,
        "canShowNotification" to canShowNotification,
        "hasRequestedPermission" to hasRequestedPermission,
        "notificationManagerAvailable" to notificationManagerAvailable,
        "errorCategory" to errorCategory,
    )
}

internal data class MotivationalChannelInspectionResult(
    val state: MotivationalChannelState,
    val notificationManagerAvailable: Boolean,
    val errorCategory: String? = null,
)

internal interface MotivationalPermissionHost {
    fun shouldShowRequestPermissionRationale(): Boolean
    fun requestPostNotifications(requestCode: Int)
}

interface MotivationalPermissionPlatformGateway {
    fun sdkInt(): Int
    fun hasNotificationManager(): Boolean = true
    fun areNotificationsEnabled(): Boolean
    fun isChannelEnabled(channelId: String): Boolean
    fun checkChannelState(channelId: String): MotivationalChannelState =
        if (!hasNotificationManager()) {
            MotivationalChannelState.ERROR
        } else if (isChannelEnabled(channelId)) {
            MotivationalChannelState.ENABLED
        } else {
            MotivationalChannelState.DISABLED
        }
    fun isPostNotificationsGranted(): Boolean
    fun hasRequestedPermissionBefore(): Boolean
    fun markPermissionRequested()
    fun shouldShowRequestPermissionRationale(activity: Activity): Boolean
    fun requestPostNotifications(activity: Activity, requestCode: Int)
    fun openAppNotificationSettings(activity: Activity?): Boolean
}

class AndroidMotivationalPermissionPlatformGateway(
    context: Context,
) : MotivationalPermissionPlatformGateway {
    private val appContext: Context = context.applicationContext
    private val notificationManager: NotificationManager? =
        appContext.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
    private val preferences = appContext.getSharedPreferences(
        PREFERENCES_NAME,
        Context.MODE_PRIVATE,
    )

    override fun sdkInt(): Int = Build.VERSION.SDK_INT

    override fun hasNotificationManager(): Boolean = notificationManager != null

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
        checkChannelState(channelId) == MotivationalChannelState.ENABLED

    override fun checkChannelState(channelId: String): MotivationalChannelState =
        inspectChannel(channelId).state

    internal fun inspectChannel(channelId: String): MotivationalChannelInspectionResult =
        MotivationalNotificationPermissionHelper.inspectChannelState(
            sdkInt = sdkInt(),
            hasNotificationManager = notificationManager != null,
            readChannelImportance = {
                val manager = notificationManager
                    ?: error("NotificationManager is unavailable.")
                manager.getNotificationChannel(channelId)?.importance
            },
        )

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
            try {
                activity.shouldShowRequestPermissionRationale(Manifest.permission.POST_NOTIFICATIONS)
            } catch (_: RuntimeException) {
                false
            }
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
        const val PREFERENCES_NAME = "fittrack_motivational_notification_permissions"
        private const val KEY_HAS_REQUESTED = "post_notifications_requested"
    }
}

/**
 * Manages `POST_NOTIFICATIONS` permission checks, explicit user-initiated
 * requests (request code `35043`), motivational channel inspection, and Android
 * notification settings navigation independently of Steps, Hydration, Nutrition,
 * and Workouts. Never triggers permission prompts automatically on app startup.
 */
class MotivationalNotificationPermissionHelper internal constructor(
    private val gateway: MotivationalPermissionPlatformGateway,
    private val channelId: String = MotivationIdentifiers.CHANNEL_ID,
) {
    constructor(context: Context) : this(
        gateway = AndroidMotivationalPermissionPlatformGateway(context),
    )

    private val callbackLock = Any()
    private var pendingCallback: ((MotivationalNotificationPermissionSnapshot) -> Unit)? = null

    fun checkPermission(activity: Activity?): MotivationalNotificationPermissionSnapshot =
        checkPermissionWithHost(hostFor(activity))

    internal fun checkPermissionWithHost(
        host: MotivationalPermissionHost?,
    ): MotivationalNotificationPermissionSnapshot {
        val osEvaluation = evaluateOsAndPermissionState()

        if (!osEvaluation.notificationManagerAvailable) {
            return MotivationalNotificationPermissionSnapshot(
                status = STATUS_UNAVAILABLE,
                notificationsEnabled = false,
                channelEnabled = false,
                runtimePermissionGranted = false,
                canShowNotification = false,
                hasRequestedPermission = gateway.hasRequestedPermissionBefore(),
                channelState = osEvaluation.channelState,
                notificationManagerAvailable = false,
                errorCategory = osEvaluation.errorCategory,
            )
        }

        if (gateway.sdkInt() < Build.VERSION_CODES.TIRAMISU) {
            val status = if (osEvaluation.effectiveOsEnabled) {
                STATUS_NOT_REQUIRED
            } else {
                STATUS_DENIED
            }
            return MotivationalNotificationPermissionSnapshot(
                status = status,
                notificationsEnabled = osEvaluation.notificationsEnabled,
                channelEnabled = osEvaluation.channelEnabled,
                runtimePermissionGranted = true,
                canShowNotification = osEvaluation.effectiveOsEnabled,
                hasRequestedPermission = true,
                channelState = osEvaluation.channelState,
                notificationManagerAvailable = true,
                errorCategory = osEvaluation.errorCategory,
            )
        }

        val runtimeGranted = osEvaluation.runtimeGranted
        val requestedBefore = gateway.hasRequestedPermissionBefore()
        val status = when {
            runtimeGranted && osEvaluation.effectiveOsEnabled -> STATUS_GRANTED
            runtimeGranted -> STATUS_DENIED
            !requestedBefore -> STATUS_DENIED
            host != null && !safeShouldShowRationale(host) -> STATUS_PERMANENTLY_DENIED
            else -> STATUS_DENIED
        }

        return MotivationalNotificationPermissionSnapshot(
            status = status,
            notificationsEnabled = osEvaluation.notificationsEnabled,
            channelEnabled = osEvaluation.channelEnabled,
            runtimePermissionGranted = runtimeGranted,
            canShowNotification = runtimeGranted && osEvaluation.effectiveOsEnabled,
            hasRequestedPermission = requestedBefore || runtimeGranted,
            channelState = osEvaluation.channelState,
            notificationManagerAvailable = true,
            errorCategory = osEvaluation.errorCategory,
        )
    }

    fun isPermissionAllowed(): Boolean = checkPermission(activity = null).canShowNotification

    /**
     * Triggers the OS `POST_NOTIFICATIONS` prompt strictly for explicit
     * user-initiated actions. Never called automatically.
     */
    fun requestPermission(
        activity: Activity?,
        onResult: (MotivationalNotificationPermissionSnapshot) -> Unit,
    ) {
        requestPermissionWithHost(hostFor(activity), onResult)
    }

    internal fun requestPermissionWithHost(
        host: MotivationalPermissionHost?,
        onResult: (MotivationalNotificationPermissionSnapshot) -> Unit,
    ) {
        if (!gateway.hasNotificationManager()) {
            onResult(checkPermissionWithHost(host))
            return
        }
        if (gateway.sdkInt() < Build.VERSION_CODES.TIRAMISU) {
            onResult(checkPermissionWithHost(host))
            return
        }
        if (gateway.isPostNotificationsGranted()) {
            onResult(checkPermissionWithHost(host))
            return
        }
        if (host == null) {
            onResult(checkPermissionWithHost(null))
            return
        }

        var busy = false
        synchronized(callbackLock) {
            if (pendingCallback != null) {
                busy = true
            } else {
                pendingCallback = onResult
            }
        }
        if (busy) {
            onResult(checkPermissionWithHost(host))
            return
        }

        try {
            host.requestPostNotifications(REQUEST_CODE_POST_NOTIFICATIONS)
        } catch (_: RuntimeException) {
            val callback = takePendingCallback()
            callback?.invoke(checkPermissionWithHost(null))
        }
    }

    fun onRequestPermissionsResult(
        activity: Activity?,
        requestCode: Int,
        @Suppress("UNUSED_PARAMETER") permissions: Array<out String>,
        grantResults: IntArray,
    ): Boolean = onRequestPermissionsResultWithHost(
        host = hostFor(activity),
        requestCode = requestCode,
        permissions = permissions,
        grantResults = grantResults,
    )

    internal fun onRequestPermissionsResultWithHost(
        host: MotivationalPermissionHost?,
        requestCode: Int,
        @Suppress("UNUSED_PARAMETER") permissions: Array<out String>,
        grantResults: IntArray,
    ): Boolean {
        if (requestCode != REQUEST_CODE_POST_NOTIFICATIONS) {
            return false
        }
        val callback = takePendingCallback()
        val snapshot = evaluateRequestResultSnapshot(host, grantResults)
        callback?.invoke(snapshot)
        return true
    }

    fun openNotificationSettings(activity: Activity?): Boolean =
        gateway.openAppNotificationSettings(activity)

    fun cancelPendingRequest() {
        val callback = takePendingCallback() ?: return
        callback.invoke(checkPermissionWithHost(host = null))
    }

    internal fun hasPendingRequest(): Boolean = synchronized(callbackLock) {
        pendingCallback != null
    }

    private fun evaluateRequestResultSnapshot(
        host: MotivationalPermissionHost?,
        grantResults: IntArray,
    ): MotivationalNotificationPermissionSnapshot {
        val osEvaluation = evaluateOsAndPermissionState()
        if (!osEvaluation.notificationManagerAvailable) {
            return MotivationalNotificationPermissionSnapshot(
                status = STATUS_UNAVAILABLE,
                notificationsEnabled = false,
                channelEnabled = false,
                runtimePermissionGranted = false,
                canShowNotification = false,
                hasRequestedPermission = gateway.hasRequestedPermissionBefore(),
                channelState = osEvaluation.channelState,
                notificationManagerAvailable = false,
                errorCategory = osEvaluation.errorCategory,
            )
        }
        if (gateway.sdkInt() < Build.VERSION_CODES.TIRAMISU) {
            return checkPermissionWithHost(host)
        }
        val runtimeGranted = osEvaluation.runtimeGranted
        val status = when {
            runtimeGranted && osEvaluation.effectiveOsEnabled -> {
                gateway.markPermissionRequested()
                STATUS_GRANTED
            }
            runtimeGranted -> {
                gateway.markPermissionRequested()
                STATUS_DENIED
            }
            grantResults.isEmpty() -> STATUS_DENIED
            else -> {
                gateway.markPermissionRequested()
                if (host == null || safeShouldShowRationale(host)) {
                    STATUS_DENIED
                } else {
                    STATUS_PERMANENTLY_DENIED
                }
            }
        }
        return MotivationalNotificationPermissionSnapshot(
            status = status,
            notificationsEnabled = osEvaluation.notificationsEnabled,
            channelEnabled = osEvaluation.channelEnabled,
            runtimePermissionGranted = runtimeGranted,
            canShowNotification = runtimeGranted && osEvaluation.effectiveOsEnabled,
            hasRequestedPermission = gateway.hasRequestedPermissionBefore() || runtimeGranted,
            channelState = osEvaluation.channelState,
            notificationManagerAvailable = true,
            errorCategory = osEvaluation.errorCategory,
        )
    }

    private data class OsAndPermissionEvaluation(
        val notificationManagerAvailable: Boolean,
        val notificationsEnabled: Boolean,
        val channelState: MotivationalChannelState,
        val channelEnabled: Boolean,
        val effectiveOsEnabled: Boolean,
        val runtimeGranted: Boolean,
        val errorCategory: String?,
    )

    private fun evaluateOsAndPermissionState(): OsAndPermissionEvaluation {
        val managerAvailable = gateway.hasNotificationManager()
        val notificationsEnabled = if (managerAvailable) {
            try {
                gateway.areNotificationsEnabled()
            } catch (_: RuntimeException) {
                false
            }
        } else {
            false
        }
        val channelState = if (!managerAvailable) {
            MotivationalChannelState.ERROR
        } else {
            try {
                gateway.checkChannelState(channelId)
            } catch (_: RuntimeException) {
                MotivationalChannelState.ERROR
            }
        }
        val channelEnabled = channelState == MotivationalChannelState.ENABLED
        val effectiveOsEnabled = managerAvailable && notificationsEnabled && channelEnabled
        val runtimeGranted = try {
            gateway.isPostNotificationsGranted()
        } catch (_: RuntimeException) {
            false
        }
        val errorCategory = resolveErrorCategory(
            notificationManagerAvailable = managerAvailable,
            notificationsEnabled = notificationsEnabled,
            channelState = channelState,
            runtimeGranted = runtimeGranted,
        )
        return OsAndPermissionEvaluation(
            notificationManagerAvailable = managerAvailable,
            notificationsEnabled = notificationsEnabled,
            channelState = channelState,
            channelEnabled = channelEnabled,
            effectiveOsEnabled = effectiveOsEnabled,
            runtimeGranted = runtimeGranted,
            errorCategory = errorCategory,
        )
    }

    private fun takePendingCallback(): ((MotivationalNotificationPermissionSnapshot) -> Unit)? =
        synchronized(callbackLock) {
            val current = pendingCallback
            pendingCallback = null
            current
        }

    private fun hostFor(activity: Activity?): MotivationalPermissionHost? =
        activity?.let { nonNullActivity ->
            object : MotivationalPermissionHost {
                override fun shouldShowRequestPermissionRationale(): Boolean =
                    gateway.shouldShowRequestPermissionRationale(nonNullActivity)

                override fun requestPostNotifications(requestCode: Int) {
                    gateway.requestPostNotifications(nonNullActivity, requestCode)
                }
            }
        }

    private fun safeShouldShowRationale(host: MotivationalPermissionHost): Boolean = try {
        host.shouldShowRequestPermissionRationale()
    } catch (_: RuntimeException) {
        false
    }

    companion object {
        const val REQUEST_CODE_POST_NOTIFICATIONS =
            MotivationIdentifiers.REQUEST_CODE_POST_NOTIFICATIONS
        const val PREFERENCES_NAME = AndroidMotivationalPermissionPlatformGateway.PREFERENCES_NAME

        const val STATUS_GRANTED = "granted"
        const val STATUS_DENIED = "denied"
        const val STATUS_PERMANENTLY_DENIED = "permanently_denied"
        const val STATUS_NOT_REQUIRED = "not_required"
        const val STATUS_UNAVAILABLE = "unavailable"

        const val CHANNEL_STATE_ENABLED = "enabled"
        const val CHANNEL_STATE_MISSING = "missing"
        const val CHANNEL_STATE_DISABLED = "disabled"
        const val CHANNEL_STATE_ERROR = "error"

        fun channelStateId(state: MotivationalChannelState): String = when (state) {
            MotivationalChannelState.ENABLED -> CHANNEL_STATE_ENABLED
            MotivationalChannelState.MISSING -> CHANNEL_STATE_MISSING
            MotivationalChannelState.DISABLED -> CHANNEL_STATE_DISABLED
            MotivationalChannelState.ERROR -> CHANNEL_STATE_ERROR
        }

        internal fun inspectChannelState(
            sdkInt: Int,
            hasNotificationManager: Boolean,
            readChannelImportance: () -> Int?,
        ): MotivationalChannelInspectionResult {
            if (!hasNotificationManager) {
                return MotivationalChannelInspectionResult(
                    state = MotivationalChannelState.ERROR,
                    notificationManagerAvailable = false,
                    errorCategory = "notification_manager_unavailable",
                )
            }
            if (sdkInt < Build.VERSION_CODES.O) {
                return MotivationalChannelInspectionResult(
                    state = MotivationalChannelState.ENABLED,
                    notificationManagerAvailable = true,
                    errorCategory = null,
                )
            }
            return try {
                val importance = readChannelImportance()
                when {
                    importance == null -> MotivationalChannelInspectionResult(
                        state = MotivationalChannelState.MISSING,
                        notificationManagerAvailable = true,
                        errorCategory = "channel_missing",
                    )
                    importance == NotificationManager.IMPORTANCE_NONE ->
                        MotivationalChannelInspectionResult(
                            state = MotivationalChannelState.DISABLED,
                            notificationManagerAvailable = true,
                            errorCategory = "channel_disabled",
                        )
                    else -> MotivationalChannelInspectionResult(
                        state = MotivationalChannelState.ENABLED,
                        notificationManagerAvailable = true,
                        errorCategory = null,
                    )
                }
            } catch (_: RuntimeException) {
                MotivationalChannelInspectionResult(
                    state = MotivationalChannelState.ERROR,
                    notificationManagerAvailable = true,
                    errorCategory = "channel_check_failed",
                )
            }
        }

        internal fun resolveErrorCategory(
            notificationManagerAvailable: Boolean,
            notificationsEnabled: Boolean,
            channelState: MotivationalChannelState,
            runtimeGranted: Boolean,
        ): String? = when {
            !notificationManagerAvailable -> "notification_manager_unavailable"
            !notificationsEnabled -> "app_notifications_disabled"
            channelState == MotivationalChannelState.DISABLED -> "channel_disabled"
            channelState == MotivationalChannelState.MISSING -> "channel_missing"
            channelState == MotivationalChannelState.ERROR -> "channel_check_failed"
            !runtimeGranted -> "post_notifications_denied"
            else -> null
        }
    }
}
