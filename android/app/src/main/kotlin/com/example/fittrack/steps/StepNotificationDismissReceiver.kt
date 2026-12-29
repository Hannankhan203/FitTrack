package com.example.fittrack.steps

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * Internal Android [BroadcastReceiver] triggered via [android.app.Notification.deleteIntent]
 * when the user manually dismisses FitTrack's persistent step-tracking notification.
 *
 * Delegates directly to the process-wide [StepTrackingRuntime] without starting
 * a foreground service or requiring an active Flutter `MethodChannel`.
 */
class StepNotificationDismissReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context?, intent: Intent?) {
        val appContext = context?.applicationContext ?: return
        if (intent?.action != ACTION_NOTIFICATION_DISMISSED) {
            return
        }
        StepTrackingRuntime.getInstance(appContext).handleNotificationDismissed()
    }

    companion object {
        const val ACTION_NOTIFICATION_DISMISSED =
            "com.example.fittrack.steps.action.STEP_NOTIFICATION_DISMISSED"
    }
}
