package com.example.fittrack.steps

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build

/**
 * Snapshot of FitTrack's Android notification permission and OS toggle state.
 */
data class StepNotificationPermissionSnapshot(
    val status: String,
    val notificationsEnabled: Boolean,
    val runtimePermissionGranted: Boolean,
    val canShowNotification: Boolean,
) {
    fun toChannelMap(): Map<String, Any> = mapOf(
        "status" to status,
        "notificationsEnabled" to notificationsEnabled,
        "runtimePermissionGranted" to runtimePermissionGranted,
        "canShowNotification" to canShowNotification,
    )
}

/**
 * Manages Android POST_NOTIFICATIONS runtime permission checks and requests
 * independently from [StepPermissionManager].
 *
 * Persists only a single boolean recording whether FitTrack has ever requested
 * POST_NOTIFICATIONS so a first-time check never misclassifies an unrequested
 * permission as permanently denied. Never stores step counts, owner IDs, or
 * personal information.
 */
class StepNotificationPermissionManager(
    context: Context,
    private val notificationManager: StepNotificationManager = StepNotificationManager(context),
) {
    private val appContext: Context = context.applicationContext
    private val preferences = appContext.getSharedPreferences(
        PREFERENCES_NAME,
        Context.MODE_PRIVATE,
    )

    private var pendingCallback: ((StepNotificationPermissionSnapshot) -> Unit)? = null

    fun checkPermission(activity: Activity?): StepNotificationPermissionSnapshot {
        val notificationsEnabled = notificationManager.areNotificationsEnabled()
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            val status = if (notificationsEnabled) {
                STATUS_NOT_REQUIRED
            } else {
                STATUS_DENIED
            }
            return StepNotificationPermissionSnapshot(
                status = status,
                notificationsEnabled = notificationsEnabled,
                runtimePermissionGranted = true,
                canShowNotification = notificationsEnabled,
            )
        }

        val runtimeGranted = isRuntimePermissionGranted()
        val status = when {
            runtimeGranted && notificationsEnabled -> STATUS_GRANTED
            runtimeGranted -> STATUS_DENIED
            !preferences.getBoolean(KEY_HAS_REQUESTED, false) -> STATUS_DENIED
            activity != null && !activity.shouldShowRequestPermissionRationale(
                Manifest.permission.POST_NOTIFICATIONS,
            ) -> STATUS_PERMANENTLY_DENIED
            else -> STATUS_DENIED
        }

        return StepNotificationPermissionSnapshot(
            status = status,
            notificationsEnabled = notificationsEnabled,
            runtimePermissionGranted = runtimeGranted,
            canShowNotification = runtimeGranted && notificationsEnabled,
        )
    }

    fun isPermissionAllowed(): Boolean {
        val notificationsEnabled = notificationManager.areNotificationsEnabled()
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            return notificationsEnabled
        }
        return isRuntimePermissionGranted() && notificationsEnabled
    }

    fun requestPermission(
        activity: Activity?,
        onResult: (StepNotificationPermissionSnapshot) -> Unit,
    ) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            onResult(checkPermission(activity))
            return
        }
        if (isRuntimePermissionGranted()) {
            onResult(checkPermission(activity))
            return
        }
        if (activity == null || pendingCallback != null) {
            onResult(checkPermission(activity))
            return
        }

        pendingCallback = onResult
        activity.requestPermissions(
            arrayOf(Manifest.permission.POST_NOTIFICATIONS),
            REQUEST_CODE_POST_NOTIFICATIONS,
        )
    }

    fun onRequestPermissionsResult(
        activity: Activity,
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ): Boolean {
        if (requestCode != REQUEST_CODE_POST_NOTIFICATIONS) {
            return false
        }
        val callback = pendingCallback
        pendingCallback = null

        val snapshot = if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            checkPermission(activity)
        } else {
            val notificationsEnabled = notificationManager.areNotificationsEnabled()
            val runtimeGranted = isRuntimePermissionGranted()
            val status = when {
                runtimeGranted && notificationsEnabled -> {
                    preferences.edit().putBoolean(KEY_HAS_REQUESTED, true).apply()
                    STATUS_GRANTED
                }
                runtimeGranted -> {
                    preferences.edit().putBoolean(KEY_HAS_REQUESTED, true).apply()
                    STATUS_DENIED
                }
                grantResults.isEmpty() -> {
                    // Interrupted/cancelled permission dialog should not count as permanent denial.
                    STATUS_DENIED
                }
                else -> {
                    preferences.edit().putBoolean(KEY_HAS_REQUESTED, true).apply()
                    if (activity.shouldShowRequestPermissionRationale(
                            Manifest.permission.POST_NOTIFICATIONS,
                        )
                    ) {
                        STATUS_DENIED
                    } else {
                        STATUS_PERMANENTLY_DENIED
                    }
                }
            }
            StepNotificationPermissionSnapshot(
                status = status,
                notificationsEnabled = notificationsEnabled,
                runtimePermissionGranted = runtimeGranted,
                canShowNotification = runtimeGranted && notificationsEnabled,
            )
        }

        callback?.invoke(snapshot)
        return true
    }

    fun cancelPendingRequest() {
        val callback = pendingCallback
        pendingCallback = null
        callback?.invoke(checkPermission(null))
    }

    private fun isRuntimePermissionGranted(): Boolean =
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            true
        } else {
            appContext.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
                PackageManager.PERMISSION_GRANTED
        }

    companion object {
        const val REQUEST_CODE_POST_NOTIFICATIONS = 31043

        const val STATUS_GRANTED = "granted"
        const val STATUS_DENIED = "denied"
        const val STATUS_PERMANENTLY_DENIED = "permanently_denied"
        const val STATUS_NOT_REQUIRED = "not_required"

        private const val PREFERENCES_NAME = "fittrack_step_notification_permissions"
        private const val KEY_HAS_REQUESTED = "post_notifications_requested"
    }
}
