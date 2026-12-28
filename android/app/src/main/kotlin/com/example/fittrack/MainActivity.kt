package com.example.fittrack

import com.example.fittrack.steps.StepSensorChannelHandler
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var stepSensorChannelHandler: StepSensorChannelHandler? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val handler = StepSensorChannelHandler(activity = this)
        handler.attach(flutterEngine.dartExecutor.binaryMessenger)
        stepSensorChannelHandler = handler
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        stepSensorChannelHandler?.detach()
        stepSensorChannelHandler = null
        super.cleanUpFlutterEngine(flutterEngine)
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
        val handled = stepSensorChannelHandler?.onRequestPermissionsResult(
            requestCode = requestCode,
            permissions = permissions,
            grantResults = grantResults,
        ) ?: false
        if (!handled) {
            super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        }
    }
}
