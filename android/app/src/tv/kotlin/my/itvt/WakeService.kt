package my.itvt

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.provider.Settings
import android.util.Log
import org.json.JSONObject
import java.io.BufferedInputStream
import java.io.InputStream
import java.net.InetSocketAddress
import java.net.ServerSocket
import java.net.Socket
import kotlin.concurrent.thread

/**
 * "Wake on cast", as YouTube does it. While the app is closed, this service answers on the
 * port the paired phone talks to. A cast (open_url with the pairing token) starts the app
 * and hands it the video. While the app is open, its own server has the port.
 */
class WakeService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        showNotification()
        running = true
        context = applicationContext
        if (activities == 0) openPort(0)
        return START_STICKY
    }

    override fun onDestroy() {
        running = false
        closePort()
        super.onDestroy()
    }

    private fun showNotification() {
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            getSystemService(NotificationManager::class.java).createNotificationChannel(
                NotificationChannel(CHANNEL, getString(R.string.wake_channel), NotificationManager.IMPORTANCE_MIN)
            )
            Notification.Builder(this, CHANNEL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this).setPriority(Notification.PRIORITY_MIN)
        }
        val notification = builder
            .setSmallIcon(android.R.drawable.ic_media_play)
            .setContentTitle("iTVT")
            .setContentText(getString(R.string.wake_ready))
            .setOngoing(true)
            .build()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(1, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE)
        } else {
            startForeground(1, notification)
        }
    }

    companion object {
        private const val TAG = "iTVTWake"
        private const val CHANNEL = "itvt_wake"
        private const val PORT = 8895

        private var context: Context? = null
        private var running = false
        private var server: ServerSocket? = null
        private val main = Handler(Looper.getMainLooper())

        /** Activities of the app that exist right now (their Dart server owns the port). */
        private var activities = 0

        /** The cast that woke the app, until Dart collects it. */
        @Volatile private var pending: String? = null

        fun start(ctx: Context) {
            val intent = Intent(ctx, WakeService::class.java)
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) ctx.startForegroundService(intent)
                else ctx.startService(intent)
            } catch (e: Exception) {
                Log.w(TAG, "service not started", e)
            }
        }

        /** Call before the Flutter engine starts: it needs the port. */
        fun activityCreated() {
            activities++
            closePort()
        }

        fun activityDestroyed() {
            activities--
            // the engine closes its server together with the activity, shortly after this
            if (activities == 0 && running) openPort(1000)
        }

        fun takePending(): String? = pending.also { pending = null }

        /** Tells a running app that something waits in [takePending]. */
        var onPending: (() -> Unit)? = null

        /** Opens the app (if need be) and has it play `value`, the value of an open_url command. */
        fun play(ctx: Context, value: String) {
            pending = value
            if (canOpenFromBackground(ctx)) openApp(ctx)
            else Log.w(TAG, "cannot open from the background: no permission")
            onPending?.invoke()
        }

        /** From Android 10 an app in the background may open itself only with this permission. */
        fun canOpenFromBackground(ctx: Context) =
            Build.VERSION.SDK_INT < Build.VERSION_CODES.Q || Settings.canDrawOverlays(ctx)

        /** Turns the screen on and brings the app to the front. */
        fun openApp(ctx: Context) {
            @Suppress("DEPRECATION")
            (ctx.getSystemService(Context.POWER_SERVICE) as PowerManager)
                .newWakeLock(PowerManager.SCREEN_BRIGHT_WAKE_LOCK or PowerManager.ACQUIRE_CAUSES_WAKEUP, "itvt:wake")
                .acquire(10_000)
            val launch = ctx.packageManager.getLeanbackLaunchIntentForPackage(ctx.packageName)
                ?: ctx.packageManager.getLaunchIntentForPackage(ctx.packageName)
                ?: return
            launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            ctx.startActivity(launch)
        }

        private fun openPort(delayMillis: Long, attempt: Int = 0) {
            main.postDelayed({
                if (activities > 0 || !running || server != null) return@postDelayed
                try {
                    val socket = ServerSocket()
                    socket.reuseAddress = true
                    socket.bind(InetSocketAddress(PORT))
                    server = socket
                    Log.i(TAG, "waiting for a cast on port $PORT")
                    thread(name = "itvt-wake") { accept(socket) }
                } catch (e: Exception) {
                    if (attempt < 10) openPort(1000, attempt + 1) else Log.w(TAG, "port $PORT is taken", e)
                }
            }, delayMillis)
        }

        private fun closePort() {
            try {
                server?.close()
            } catch (_: Exception) {
            }
            server = null
        }

        private fun accept(socket: ServerSocket) {
            while (!socket.isClosed) {
                try {
                    val client = socket.accept()
                    thread { client.use { serve(it) } }
                } catch (_: Exception) {
                }
            }
        }

        private fun readLine(input: InputStream): String {
            val line = StringBuilder()
            while (line.length < 4096) {
                val c = input.read()
                if (c < 0 || c == '\n'.code) break
                if (c != '\r'.code) line.append(c.toChar())
            }
            return line.toString()
        }

        /** The few requests the phone makes (same paths and answers as the Dart server). */
        private fun serve(client: Socket) {
            try {
                client.soTimeout = 3000
                val input = BufferedInputStream(client.getInputStream())
                val request = readLine(input).split(" ")
                if (request.size < 2) return
                var length = 0
                var authorization = ""
                for (i in 0 until 50) {
                    val header = readLine(input)
                    if (header.isEmpty()) break
                    val value = header.substringAfter(':').trim()
                    when (header.substringBefore(':').lowercase()) {
                        "content-length" -> length = value.toIntOrNull() ?: 0
                        "authorization" -> authorization = value
                    }
                }
                if (length < 0 || length > 16 * 1024) return
                val body = ByteArray(length)
                var read = 0
                while (read < length) {
                    val n = input.read(body, read, length - read)
                    if (n < 0) return
                    read += n
                }
                when (request[0] + " " + request[1].substringBefore('?')) {
                    "GET /info" -> reply(client, 200, """{"name":"iTVT TV","id":"localhost"}""")
                    // "active" while the app starts, so the phone does not give up on the cast
                    "GET /status" -> reply(client, 200, """{"playerActive":${pending != null},"playing":true,"position":null}""")
                    "POST /control" -> control(client, authorization, String(body, Charsets.UTF_8))
                    else -> reply(client, 404, """{"error":"not_found"}""")
                }
            } catch (e: Exception) {
                Log.w(TAG, "request failed", e)
            }
        }

        private fun control(client: Socket, authorization: String, body: String) {
            val ctx = context ?: return
            val token = ctx.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                .getString("flutter.paired_session_token", null)
            if (token == null || authorization != "Bearer $token") {
                reply(client, 403, """{"error":"unauthorized"}""")
                return
            }
            val command = JSONObject(body)
            val value = command.optJSONObject("value")
            // only a cast wakes the TV; remote buttons do nothing while the app is closed
            if (command.optString("action") != "open_url" || value == null) {
                reply(client, 503, """{"error":"app_closed"}""")
                return
            }
            if (!canOpenFromBackground(ctx)) {
                Log.w(TAG, "cast ignored: no permission to open from the background")
                reply(client, 503, """{"error":"no_permission"}""")
                return
            }
            pending = value.toString()
            reply(client, 200, """{"status":"success"}""")
            main.post { openApp(ctx) }
        }

        private fun reply(client: Socket, code: Int, json: String) {
            val body = json.toByteArray(Charsets.UTF_8)
            val head = "HTTP/1.1 $code ${if (code == 200) "OK" else "Error"}\r\n" +
                "content-type: application/json\r\ncontent-length: ${body.size}\r\nconnection: close\r\n\r\n"
            client.getOutputStream().apply {
                write(head.toByteArray(Charsets.US_ASCII))
                write(body)
                flush()
            }
        }
    }
}

/** After the TV restarts (or the app is updated), wait for casts again. */
class WakeBootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == Intent.ACTION_BOOT_COMPLETED || intent.action == Intent.ACTION_MY_PACKAGE_REPLACED) {
            WakeService.start(context)
        }
    }
}
