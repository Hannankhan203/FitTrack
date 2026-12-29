package com.example.fittrack.steps

import android.Manifest
import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings

/**
 * Manages Android ACTIVITY_RECOGNITION runtime permission checks, requests,
 * permanent-denial classification, and app-settings navigation.
 *
 * Persists only a single boolean recording whether FitTrack has ever requested
 * ACTIVITY_RECOGNITION so a first-time check never misclassifies an unrequested
 * permission as permanently denied.
 */
class StepPermissionManager(
    context: Context,
) {
    private val appContext: Context = context.applicationContext
    private val preferences = appContext.getSharedPreferences(
        PREFERENCES_NAME,
        Context.MODE_PRIVATE,
    )

    private var pendingCallback: ((String) -> Unit)? = null

    fun checkPermission(activity: Activity?): String {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            return STATUS_NOT_REQUIRED
        }
        if (isGranted()) {
            return STATUS_GRANTED
        }
        val hasRequestedBefore = preferences.getBoolean(KEY_HAS_REQUESTED, false)
        if (!hasRequestedBefore) {
            return STATUS_DENIED
        }
        if (activity != null &&
            !activity.shouldShowRequestPermissionRationale(
                Manifest.permission.ACTIVITY_RECOGNITION,
            )
        ) {
            return STATUS_PERMANENTLY_DENIED
        }
        return STATUS_DENIED
    }

    enum class PermissionCheckOutcome {
        ALLOWED,
        DENIED,
        ERROR,
    }

    fun checkPermissionAllowedResult(): PermissionCheckOutcome {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            return PermissionCheckOutcome.ALLOWED
        }
        return try {
            if (isGranted()) {
                PermissionCheckOutcome.ALLOWED
            } else {
                PermissionCheckOutcome.DENIED
            }
        } catch (_: RuntimeException) {
            PermissionCheckOutcome.ERROR
        }
    }

    fun isPermissionAllowed(): Boolean =
        checkPermissionAllowedResult() == PermissionCheckOutcome.ALLOWED

    fun requestPermission(
        activity: Activity?,
        onResult: (String) -> Unit,
    ) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            onResult(STATUS_NOT_REQUIRED)
            return
        }
        if (isGranted()) {
            onResult(STATUS_GRANTED)
            return
        }
        if (activity == null) {
            onResult(STATUS_DENIED)
            return
        }
        if (pendingCallback != null) {
            onResult(checkPermission(activity))
            return
        }

        pendingCallback = onResult
        activity.requestPermissions(
            arrayOf(Manifest.permission.ACTIVITY_RECOGNITION),
            REQUEST_CODE_ACTIVITY_RECOGNITION,
        )
    }

    fun onRequestPermissionsResult(
        activity: Activity,
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ): Boolean {
        if (requestCode != REQUEST_CODE_ACTIVITY_RECOGNITION) {
            return false
        }
        val callback = pendingCallback
        pendingCallback = null

        val status = if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            STATUS_NOT_REQUIRED
        } else if (isGranted()) {
            preferences.edit().putBoolean(KEY_HAS_REQUESTED, true).apply()
            STATUS_GRANTED
        } else if (grantResults.isEmpty()) {
            // Interrupted/cancelled permission dialog should not be treated as permanent denial.
            STATUS_DENIED
        } else {
            preferences.edit().putBoolean(KEY_HAS_REQUESTED, true).apply()
            if (activity.shouldShowRequestPermissionRationale(
                    Manifest.permission.ACTIVITY_RECOGNITION,
                )
            ) {
                STATUS_DENIED
            } else {
                STATUS_PERMANENTLY_DENIED
            }
        }

        callback?.invoke(status)
        return true
    }

    fun openAppSettings(activity: Activity?): Boolean {
        val targetContext: Context = activity ?: appContext
        val intent = Intent(
            Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
            Uri.fromParts("package", targetContext.packageName, null),
        ).apply {
            addCategory(Intent.CATEGORY_DEFAULT)
            if (activity == null) {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
        }
        return try {
            targetContext.startActivity(intent)
            true
        } catch (_: ActivityNotFoundException) {
            false
        } catch (_: SecurityException) {
            false
        }
    }

    fun cancelPendingRequest() {
        val callback = pendingCallback
        pendingCallback = null
        callback?.invoke(
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
                STATUS_NOT_REQUIRED
            } else if (isGranted()) {
                STATUS_GRANTED
            } else {
                STATUS_DENIED
            },
        )
    }

    private fun isGranted(): Boolean =
        appContext.checkSelfPermission(Manifest.permission.ACTIVITY_RECOGNITION) ==
            PackageManager.PERMISSION_GRANTED

    companion object {
        const val REQUEST_CODE_ACTIVITY_RECOGNITION = 31042

        const val STATUS_GRANTED = "granted"
        const val STATUS_DENIED = "denied"
        const val STATUS_PERMANENTLY_DENIED = "permanently_denied"
        const val STATUS_NOT_REQUIRED = "not_required"

        private const val PREFERENCES_NAME = "fittrack_step_permissions"
        private const val KEY_HAS_REQUESTED = "activity_recognition_requested"
    }
}
