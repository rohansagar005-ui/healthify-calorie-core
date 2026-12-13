package com.healthifycore.healthify_calorie_app

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val METHOD_CHANNEL = "com.healthifycore.healthify_calorie_app/step_counter"
        private const val EVENT_CHANNEL = "com.healthifycore.healthify_calorie_app/step_counter_stream"
        private const val REQ_ACTIVITY_RECOGNITION = 4102
        private const val READ_TIMEOUT_MS = 2000L
    }

    private var pendingPermissionResult: MethodChannel.Result? = null
    private var streamListener: SensorEventListener? = null
    private var oneShotListener: SensorEventListener? = null
    private var lastKnownSensorSteps: Int? = null
    private val mainHandler = Handler(Looper.getMainLooper())

    private fun getSensorManager(): SensorManager? {
        return getSystemService(Context.SENSOR_SERVICE) as? SensorManager
    }

    private fun getStepSensor(): Sensor? {
        return getSensorManager()?.getDefaultSensor(Sensor.TYPE_STEP_COUNTER)
    }

    private fun hasStepPermission(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            return true
        }
        return ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.ACTIVITY_RECOGNITION
        ) == PackageManager.PERMISSION_GRANTED
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, METHOD_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getStatus" -> {
                        val supported = getStepSensor() != null
                        val hasPerm = hasStepPermission()
                        result.success(
                            mapOf(
                                "supported" to supported,
                                "hasPermission" to hasPerm,
                                "sdkInt" to Build.VERSION.SDK_INT
                            )
                        )
                    }

                    "requestPermission" -> {
                        if (hasStepPermission()) {
                            result.success("granted")
                            return@setMethodCallHandler
                        }
                        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
                            result.success("granted")
                            return@setMethodCallHandler
                        }
                        pendingPermissionResult?.error(
                            "CANCELLED",
                            "Superseded by another permission request",
                            null
                        )
                        pendingPermissionResult = result
                        ActivityCompat.requestPermissions(
                            this,
                            arrayOf(Manifest.permission.ACTIVITY_RECOGNITION),
                            REQ_ACTIVITY_RECOGNITION
                        )
                    }

                    "openAppSettings" -> {
                        val intent = Intent(
                            Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                            Uri.fromParts("package", packageName, null)
                        )
                        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        startActivity(intent)
                        result.success(true)
                    }

                    "getCurrentSteps" -> {
                        readCurrentSensorSteps(result)
                    }

                    else -> result.notImplemented()
                }
            }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, EVENT_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    stopStreamListener()
                    val manager = getSensorManager()
                    val sensor = manager?.getDefaultSensor(Sensor.TYPE_STEP_COUNTER)
                    if (manager == null || sensor == null) {
                        events?.error("UNAVAILABLE", "Hardware step counter sensor not available", null)
                        return
                    }
                    if (!hasStepPermission()) {
                        events?.error("PERMISSION_DENIED", "Activity recognition permission not granted", null)
                        return
                    }

                    val listener = object : SensorEventListener {
                        override fun onSensorChanged(event: SensorEvent?) {
                            val raw = event?.values?.firstOrNull() ?: return
                            val steps = raw.toInt().coerceAtLeast(0)
                            lastKnownSensorSteps = steps
                            mainHandler.post { events?.success(steps) }
                        }

                        override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}
                    }

                    val registered = manager.registerListener(
                        listener,
                        sensor,
                        SensorManager.SENSOR_DELAY_UI
                    )
                    if (registered) {
                        streamListener = listener
                    } else {
                        events?.error("SENSOR_ERROR", "Failed to register step counter listener", null)
                    }
                }

                override fun onCancel(arguments: Any?) {
                    stopStreamListener()
                }
            })
    }

    private fun readCurrentSensorSteps(result: MethodChannel.Result) {
        val manager = getSensorManager()
        val sensor = manager?.getDefaultSensor(Sensor.TYPE_STEP_COUNTER)
        if (manager == null || sensor == null) {
            result.error("UNAVAILABLE", "Hardware step counter sensor not available", null)
            return
        }
        if (!hasStepPermission()) {
            result.error("PERMISSION_DENIED", "Activity recognition permission not granted", null)
            return
        }

        stopOneShotListener()

        var completed = false
        lateinit var timeoutRunnable: Runnable

        val listener = object : SensorEventListener {
            override fun onSensorChanged(event: SensorEvent?) {
                val raw = event?.values?.firstOrNull() ?: return
                if (completed) return
                completed = true
                mainHandler.removeCallbacks(timeoutRunnable)
                manager.unregisterListener(this)
                if (oneShotListener === this) {
                    oneShotListener = null
                }
                val steps = raw.toInt().coerceAtLeast(0)
                lastKnownSensorSteps = steps
                result.success(steps)
            }

            override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}
        }

        timeoutRunnable = Runnable {
            if (completed) return@Runnable
            completed = true
            manager.unregisterListener(listener)
            if (oneShotListener === listener) {
                oneShotListener = null
            }
            // If no steps have occurred since boot, SensorManager may not emit immediately.
            // Return lastKnownSensorSteps (null if never seen yet) so Dart doesn't initialize a false 0 baseline.
            result.success(lastKnownSensorSteps)
        }

        val registered = manager.registerListener(
            listener,
            sensor,
            SensorManager.SENSOR_DELAY_NORMAL
        )
        if (!registered) {
            result.error("SENSOR_ERROR", "Failed to register step counter listener", null)
            return
        }
        oneShotListener = listener
        mainHandler.postDelayed(timeoutRunnable, READ_TIMEOUT_MS)
    }

    private fun stopStreamListener() {
        streamListener?.let {
            getSensorManager()?.unregisterListener(it)
            streamListener = null
        }
    }

    private fun stopOneShotListener() {
        oneShotListener?.let {
            getSensorManager()?.unregisterListener(it)
            oneShotListener = null
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_ACTIVITY_RECOGNITION) {
            val res = pendingPermissionResult
            pendingPermissionResult = null
            if (res != null) {
                val granted = grantResults.isNotEmpty() &&
                    grantResults[0] == PackageManager.PERMISSION_GRANTED
                if (granted) {
                    res.success("granted")
                } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q &&
                    !ActivityCompat.shouldShowRequestPermissionRationale(
                        this,
                        Manifest.permission.ACTIVITY_RECOGNITION
                    )
                ) {
                    res.success("permanentlyDenied")
                } else {
                    res.success("denied")
                }
            }
        }
    }

    override fun onDestroy() {
        mainHandler.removeCallbacksAndMessages(null)
        stopStreamListener()
        stopOneShotListener()
        super.onDestroy()
    }
}
