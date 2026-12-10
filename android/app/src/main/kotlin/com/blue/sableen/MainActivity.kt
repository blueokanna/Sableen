package com.blue.sableen

import io.flutter.embedding.android.FlutterActivity
import android.app.PictureInPictureParams
import android.content.pm.PackageManager
import android.content.pm.ActivityInfo
import android.content.res.Configuration
import android.os.Build
import android.provider.Settings
import android.util.Rational
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlin.math.abs
import kotlin.math.round

class MainActivity : FlutterActivity() {
    private var requested = 0.0
    private var resumed = false
    private var display: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        display = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "sableen/display")
        display?.setMethodCallHandler { call, result ->
            if (call.method == "cadence") {
                requested = (call.arguments as? Number)?.toDouble() ?: 0.0
                if (resumed) applyCadence(requested)
                result.success(null)
            } else when (call.method) {
                "supportsPip" -> result.success(supportsPip())
                "setPlaybackOrientation" -> {
                    if (Build.VERSION.SDK_INT >= 24 && isInMultiWindowMode) {
                        result.success(null)
                        return@setMethodCallHandler
                    }
                    if (call.arguments == "landscape") {
                        if (Settings.System.getInt(contentResolver,
                                Settings.System.ACCELEROMETER_ROTATION, 0) != 0) {
                            requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
                        }
                    } else if (call.arguments == "portrait") {
                        requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
                    } else {
                        requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
                    }
                    result.success(null)
                }
                "isPip" -> result.success(Build.VERSION.SDK_INT >= 24 && isInPictureInPictureMode)
                "enterPip" -> {
                    val aspect = (call.arguments as? Number)?.toDouble() ?: 1.0
                    val ratio = Rational((aspect.coerceIn(0.42, 2.38) * 1000).toInt(), 1000)
                    val entered = if (Build.VERSION.SDK_INT >= 26 && supportsPip() && resumed) {
                        try { enterPictureInPictureMode(PictureInPictureParams.Builder().setAspectRatio(ratio).build()) }
                        catch (_: IllegalStateException) { false }
                    } else false
                    result.success(entered)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun supportsPip() = Build.VERSION.SDK_INT >= 26 &&
        packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)

    override fun onPictureInPictureModeChanged(inPip: Boolean, newConfig: Configuration) {
        super.onPictureInPictureModeChanged(inPip, newConfig)
        display?.invokeMethod("pipChanged", inPip)
    }

    @Suppress("DEPRECATION")
    private fun applyCadence(fps: Double) {
        if (Build.VERSION.SDK_INT < 31) return
        val screen = windowManager.defaultDisplay
        val active = screen.mode
        val params = window.attributes
        fun matches(rate: Float): Boolean {
            val multiple = round(rate / fps)
            return rate >= 59.5f && multiple >= 1 && abs(rate - multiple * fps) <= 0.5
        }
        // The Flutter window also presents controls. Keep the current refresh
        // rate when it matches, and only request a seamless alternative.
        val target = when {
            !fps.isFinite() || fps !in 1.0..240.0 -> 0
            matches(active.refreshRate) -> params.preferredDisplayModeId.takeIf { it == active.modeId } ?: 0
            else -> screen.supportedModes.asSequence()
                .filter { it.physicalWidth == active.physicalWidth && it.physicalHeight == active.physicalHeight }
                .filter { mode ->
                    matches(mode.refreshRate) && active.alternativeRefreshRates.any {
                        abs(it - mode.refreshRate) <= 0.1f
                    }
                }
                .minByOrNull { abs(it.refreshRate - active.refreshRate) }?.modeId ?: 0
        }
        if (params.preferredDisplayModeId != target) {
            params.preferredDisplayModeId = target
            window.attributes = params
        }
    }

    override fun onPause() {
        resumed = false
        applyCadence(0.0)
        super.onPause()
    }

    override fun onResume() {
        super.onResume()
        resumed = true
        applyCadence(requested)
    }
}
