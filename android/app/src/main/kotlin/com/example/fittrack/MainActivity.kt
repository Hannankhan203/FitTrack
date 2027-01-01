package com.example.fittrack

import android.content.Intent
import com.example.fittrack.hydration.HydrationReminderChannelHandler
import com.example.fittrack.motivation.MotivationalNotificationChannelHandler
import com.example.fittrack.nutrition.NutritionReminderChannelHandler
import com.example.fittrack.steps.StepConnectivityChannelHandler
import com.example.fittrack.steps.StepNotificationChannelHandler
import com.example.fittrack.steps.StepSensorChannelHandler
import com.example.fittrack.steps.StepTrackingRuntime
import com.example.fittrack.workout.WorkoutReminderChannelHandler
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var stepSensorChannelHandler: StepSensorChannelHandler? = null
    private var stepNotificationChannelHandler: StepNotificationChannelHandler? = null
    private var stepConnectivityChannelHandler: StepConnectivityChannelHandler? = null
    private var hydrationReminderChannelHandler: HydrationReminderChannelHandler? = null
    private var nutritionReminderChannelHandler: NutritionReminderChannelHandler? = null
    private var workoutReminderChannelHandler: WorkoutReminderChannelHandler? = null
    private var motivationalNotificationChannelHandler: MotivationalNotificationChannelHandler? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val runtime = StepTrackingRuntime.getInstance(applicationContext)

        val sensorHandler = StepSensorChannelHandler(
            activity = this,
            runtime = runtime,
        )
        sensorHandler.attach(flutterEngine.dartExecutor.binaryMessenger)
        stepSensorChannelHandler = sensorHandler

        val notificationHandler = StepNotificationChannelHandler(
            activity = this,
            notificationManager = runtime.notificationManager,
            runtime = runtime,
        )
        notificationHandler.attach(flutterEngine.dartExecutor.binaryMessenger)
        notificationHandler.handleLaunchIntent(intent)
        stepNotificationChannelHandler = notificationHandler

        val connectivityHandler = StepConnectivityChannelHandler(activity = this)
        connectivityHandler.attach(flutterEngine.dartExecutor.binaryMessenger)
        stepConnectivityChannelHandler = connectivityHandler

        val hydrationHandler = HydrationReminderChannelHandler(activity = this)
        hydrationHandler.attach(flutterEngine.dartExecutor.binaryMessenger)
        hydrationHandler.handleLaunchIntent(intent)
        hydrationReminderChannelHandler = hydrationHandler

        val nutritionHandler = NutritionReminderChannelHandler(activity = this)
        nutritionHandler.attach(flutterEngine.dartExecutor.binaryMessenger)
        nutritionHandler.handleLaunchIntent(intent)
        nutritionReminderChannelHandler = nutritionHandler

        val workoutHandler = WorkoutReminderChannelHandler(activity = this)
        workoutHandler.attach(flutterEngine.dartExecutor.binaryMessenger)
        workoutHandler.handleLaunchIntent(intent)
        workoutReminderChannelHandler = workoutHandler

        val motivationalHandler = MotivationalNotificationChannelHandler(activity = this)
        motivationalHandler.attach(flutterEngine.dartExecutor.binaryMessenger)
        motivationalHandler.handleLaunchIntent(intent)
        motivationalNotificationChannelHandler = motivationalHandler
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        motivationalNotificationChannelHandler?.detach()
        motivationalNotificationChannelHandler = null
        workoutReminderChannelHandler?.detach()
        workoutReminderChannelHandler = null
        nutritionReminderChannelHandler?.detach()
        nutritionReminderChannelHandler = null
        hydrationReminderChannelHandler?.detach()
        hydrationReminderChannelHandler = null
        stepConnectivityChannelHandler?.detach()
        stepConnectivityChannelHandler = null
        stepNotificationChannelHandler?.detach()
        stepNotificationChannelHandler = null
        stepSensorChannelHandler?.detach()
        stepSensorChannelHandler = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        stepNotificationChannelHandler?.handleNewIntent(intent)
        hydrationReminderChannelHandler?.handleNewIntent(intent)
        nutritionReminderChannelHandler?.handleNewIntent(intent)
        workoutReminderChannelHandler?.handleNewIntent(intent)
        motivationalNotificationChannelHandler?.handleNewIntent(intent)
    }

    override fun onResume() {
        super.onResume()
        stepSensorChannelHandler?.onActivityResumed()
    }

    @Suppress("DEPRECATION")
    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        val sensorHandled = stepSensorChannelHandler?.onRequestPermissionsResult(
            requestCode = requestCode,
            permissions = permissions,
            grantResults = grantResults,
        ) ?: false
        val notificationHandled = if (sensorHandled) {
            false
        } else {
            stepNotificationChannelHandler?.onRequestPermissionsResult(
                requestCode = requestCode,
                permissions = permissions,
                grantResults = grantResults,
            ) ?: false
        }
        val hydrationHandled = if (sensorHandled || notificationHandled) {
            false
        } else {
            hydrationReminderChannelHandler?.onRequestPermissionsResult(
                requestCode = requestCode,
                permissions = permissions,
                grantResults = grantResults,
            ) ?: false
        }
        val nutritionHandled = if (sensorHandled || notificationHandled || hydrationHandled) {
            false
        } else {
            nutritionReminderChannelHandler?.onRequestPermissionsResult(
                requestCode = requestCode,
                permissions = permissions,
                grantResults = grantResults,
            ) ?: false
        }
        val workoutHandled = if (
            sensorHandled || notificationHandled || hydrationHandled || nutritionHandled
        ) {
            false
        } else {
            workoutReminderChannelHandler?.onRequestPermissionsResult(
                requestCode = requestCode,
                permissions = permissions,
                grantResults = grantResults,
            ) ?: false
        }
        val motivationalHandled = if (
            sensorHandled ||
            notificationHandled ||
            hydrationHandled ||
            nutritionHandled ||
            workoutHandled
        ) {
            false
        } else {
            motivationalNotificationChannelHandler?.onRequestPermissionsResult(
                requestCode = requestCode,
                permissions = permissions,
                grantResults = grantResults,
            ) ?: false
        }
        if (
            !sensorHandled &&
            !notificationHandled &&
            !hydrationHandled &&
            !nutritionHandled &&
            !workoutHandled &&
            !motivationalHandled
        ) {
            super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        }
    }
}
