package my.itvt

import android.app.Activity
import android.content.pm.ActivityInfo
import android.provider.Settings
import android.view.OrientationEventListener
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

// After the player the app is held in portrait; this lets the system rotate it again.
object UprightRelease {
    private var listener: OrientationEventListener? = null

    fun register(messenger: BinaryMessenger, activity: Activity) {
        MethodChannel(messenger, "itvt/orientation").setMethodCallHandler { call, result ->
            when (call.method) {
                "releaseWhenUpright" -> {
                    start(activity)
                    result.success(null)
                }
                "cancel" -> {
                    cancel()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    fun cancel() {
        listener?.disable()
        listener = null
    }

    private fun start(activity: Activity) {
        cancel()
        // auto-rotate off: the system keeps the orientation the user locked, nothing to wait for
        val auto = Settings.System.getInt(activity.contentResolver, Settings.System.ACCELEROMETER_ROTATION, 0) == 1
        val watcher = object : OrientationEventListener(activity) {
            override fun onOrientationChanged(angle: Int) {
                if (angle != ORIENTATION_UNKNOWN && (angle <= 20 || angle >= 340)) release(activity)
            }
        }
        if (!auto || !watcher.canDetectOrientation()) {
            release(activity)
            return
        }
        listener = watcher
        watcher.enable()
    }

    private fun release(activity: Activity) {
        cancel()
        activity.requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_FULL_USER
    }
}
