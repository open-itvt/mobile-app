package my.itvt

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var updater: AppUpdater? = null
    companion object {
        private const val PERMISSION_REQUEST_CODE = 1001
    }

    private val PIP_CHANNEL = "itvt/pip"
    private val DEEP_LINK_CHANNEL = "itvt/deep_link"
    private val PERMISSIONS_CHANNEL = "itvt/permissions"

    private var playback: PlaybackControls? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        ProgramAlarms.register(flutterEngine.dartExecutor.binaryMessenger, this)
        updater = AppUpdater(this, flutterEngine.dartExecutor.binaryMessenger)
        UprightRelease.register(flutterEngine.dartExecutor.binaryMessenger, this)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "itvt/build").setMethodCallHandler { call, result ->
            if (call.method == "info") {
                result.success(mapOf("version" to BuildConfig.APP_VERSION, "time" to BuildConfig.BUILD_TIME))
            } else {
                result.notImplemented()
            }
        }

        val pip = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, PIP_CHANNEL)
        val controls = PlaybackControls(this) { action -> pip.invokeMethod("onMediaAction", action) }
        playback?.release()
        playback = controls
        pip.setMethodCallHandler { call, result ->
            when (call.method) {
                "session" -> {
                    controls.update(call.arguments as Map<*, *>)
                    result.success(null)
                }
                "enterPip" -> {
                    controls.enterPip()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, DEEP_LINK_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "getInitialLink" -> {
                    result.success(intent?.data?.toString())
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, PERMISSIONS_CHANNEL).setMethodCallHandler { call, result ->
            if (call.method == "requestLocation") {
                val permissions = mutableListOf<String>()
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    if (ContextCompat.checkSelfPermission(this, Manifest.permission.NEARBY_WIFI_DEVICES) != PackageManager.PERMISSION_GRANTED) {
                        permissions.add(Manifest.permission.NEARBY_WIFI_DEVICES)
                    }
                } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    if (ContextCompat.checkSelfPermission(this, Manifest.permission.ACCESS_FINE_LOCATION) != PackageManager.PERMISSION_GRANTED) {
                        permissions.add(Manifest.permission.ACCESS_FINE_LOCATION)
                    }
                }
                if (permissions.isNotEmpty()) {
                    ActivityCompat.requestPermissions(this, permissions.toTypedArray(), PERMISSION_REQUEST_CODE)
                }
                result.success(true)
            } else {
                result.notImplemented()
            }
        }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        updater?.onPermissionResult(requestCode)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        val uri = intent.data?.toString()
        if (uri != null) {
            flutterEngine?.dartExecutor?.binaryMessenger?.let { messenger ->
                MethodChannel(messenger, DEEP_LINK_CHANNEL).invokeMethod("onLink", uri)
            }
        }
    }

    override fun onStart() {
        super.onStart()
        playback?.setVisible(true)
    }

    // also when the screen goes off, or the PiP window is closed
    override fun onStop() {
        playback?.setVisible(false)
        super.onStop()
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        playback?.onUserLeave()
    }

    override fun onDestroy() {
        UprightRelease.cancel()
        playback?.release()
        playback = null
        super.onDestroy()
    }

    override fun onPictureInPictureModeChanged(isInPictureInPictureMode: Boolean) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode)
        flutterEngine?.dartExecutor?.binaryMessenger?.let { messenger ->
            MethodChannel(messenger, PIP_CHANNEL).invokeMethod("onPipModeChanged", isInPictureInPictureMode)
        }
    }
}
