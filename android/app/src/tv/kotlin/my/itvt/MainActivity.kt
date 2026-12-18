package my.itvt

import android.content.Intent
import android.media.MediaPlayer
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var mediaPlayer: MediaPlayer? = null
    private var updater: AppUpdater? = null
    private var inFront = false

    companion object {
        private const val DEEP_LINK_CHANNEL = "itvt/deep_link"
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        WakeService.activityCreated() // before the engine: its server needs the port
        super.onCreate(savedInstanceState)
        WakeService.start(this)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setTurnScreenOn(true)
        } else {
            @Suppress("DEPRECATION")
            window.addFlags(WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON)
        }
        // Start playing the intro sound immediately when the Activity is created
        playIntroSound()
    }

    private fun playIntroSound() {
        try {
          // R.raw.intro_apptv points to android/app/src/main/res/raw/intro_apptv.mp3
          mediaPlayer = MediaPlayer.create(this, R.raw.intro_apptv)
          mediaPlayer?.start()
          mediaPlayer?.setOnCompletionListener {
              it.release()
              mediaPlayer = null
          }
        } catch (e: Exception) {
            e.printStackTrace()
        }
    }

    override fun onDestroy() {
        mediaPlayer?.release()
        mediaPlayer = null
        WakeService.onPending = null
        super.onDestroy()
        WakeService.activityDestroyed()
    }

    override fun onResume() {
        super.onResume()
        inFront = true
    }

    override fun onPause() {
        inFront = false
        super.onPause()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        updater = AppUpdater(this, flutterEngine.dartExecutor.binaryMessenger)
        ProgramAlarms.register(flutterEngine.dartExecutor.binaryMessenger, this)

        val wake = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "itvt/wake")
        WakeService.onPending = { wake.invokeMethod("onPending", null) }
        wake.setMethodCallHandler { call, result ->
            when (call.method) {
                "takePending" -> result.success(WakeService.takePending())
                "bringToFront" -> {
                    val opens = !inFront && WakeService.canOpenFromBackground(this)
                    if (opens) WakeService.openApp(applicationContext)
                    result.success(opens) // true: the app was not on screen
                }
                "close" -> {
                    result.success(null)
                    finishAndRemoveTask() // WakeService stays and waits for the next cast
                }
                "allowed" -> result.success(WakeService.canOpenFromBackground(this))
                "openPermissionSettings" -> result.success(openOverlaySettings())
                else -> result.notImplemented()
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "itvt/build").setMethodCallHandler { call, result ->
            if (call.method == "info") {
                result.success(mapOf("version" to BuildConfig.APP_VERSION, "time" to BuildConfig.BUILD_TIME))
            } else {
                result.notImplemented()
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
    }

    private fun openOverlaySettings(): Boolean {
        for (data in listOf(Uri.parse("package:$packageName"), null)) {
            try {
                startActivity(Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, data))
                return true
            } catch (_: Exception) {
            }
        }
        return false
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
}
