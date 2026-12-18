package my.itvt

import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.provider.Settings
import android.os.Vibrator
import android.util.Log
import org.json.JSONObject

private const val TAG = "iTVTAlarm"

class ProgramAlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != "my.itvt.PROGRAM_ALARM") {
            ProgramAlarms.restore(context) // boot or app update
            return
        }
        val id = intent.getIntExtra("id", 0)
        val alarm = ProgramAlarms.get(context, id) ?: return
        ProgramAlarms.forget(context, id)
        Log.i(TAG, "ringing $id")
        val ring = Intent(context, AlarmRingService::class.java).putExtra("alarm", alarm.toString())
        context.startForegroundService(ring)
    }
}

/**
 * Plays the alarm itself. A notification's own sound is at the mercy of the phone
 * (some stay silent), this behaves like the clock app.
 */
class AlarmRingService : Service() {
    private var player: MediaPlayer? = null
    private var wakeLock: PowerManager.WakeLock? = null
    private val handler = Handler(Looper.getMainLooper())
    private var alarm = JSONObject()

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == STOP) {
            stopSelf()
            return START_NOT_STICKY
        }
        alarm = JSONObject(intent?.getStringExtra("alarm") ?: "{}")
        val notification = notification(ringing = true)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(NOTIFICATION, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK)
        } else {
            startForeground(NOTIFICATION, notification)
        }
        silence()
        ring()
        // while the phone is in use Android shows only a banner; with this permission the card covers the screen
        if (Settings.canDrawOverlays(this)) startActivity(screen())
        handler.removeCallbacksAndMessages(null)
        handler.postDelayed({ timeOut() }, 3 * 60_000L)
        return START_NOT_STICKY
    }

    private fun ring() {
        wakeLock = (getSystemService(POWER_SERVICE) as PowerManager)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "itvt:alarm").apply { acquire(4 * 60_000L) }
        val attributes = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_ALARM)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        // a phone may have no alarm sound chosen
        for (type in listOf(RingtoneManager.TYPE_ALARM, RingtoneManager.TYPE_RINGTONE, RingtoneManager.TYPE_NOTIFICATION)) {
            val next = MediaPlayer()
            try {
                next.setAudioAttributes(attributes)
                next.setDataSource(this, RingtoneManager.getDefaultUri(type))
                next.isLooping = true
                next.prepare()
                next.start()
                player = next
                break
            } catch (e: Exception) {
                Log.w(TAG, "sound $type failed", e)
                next.release()
            }
        }
        @Suppress("DEPRECATION")
        (getSystemService(VIBRATOR_SERVICE) as Vibrator).vibrate(longArrayOf(0, 800, 600), 0, attributes)
    }

    private fun silence() {
        player?.release()
        player = null
        (getSystemService(VIBRATOR_SERVICE) as Vibrator).cancel()
        wakeLock?.let { if (it.isHeld) it.release() }
        wakeLock = null
    }

    /** Nobody answered: stop ringing, leave a notification behind. */
    private fun timeOut() {
        silence()
        stopForeground(STOP_FOREGROUND_REMOVE)
        getSystemService(NotificationManager::class.java).notify(alarm.optInt("id"), notification(ringing = false))
        stopSelf()
    }

    private fun screen() = Intent(this, AlarmActivity::class.java)
        .putExtra("alarm", alarm.toString())
        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)

    private fun notification(ringing: Boolean): Notification {
        val channel = NotificationChannel(CHANNEL, alarm.optString("channelName", "iTVT"), NotificationManager.IMPORTANCE_HIGH)
        channel.setSound(null, null) // the service makes the noise
        channel.lockscreenVisibility = Notification.VISIBILITY_PUBLIC
        getSystemService(NotificationManager::class.java).createNotificationChannel(channel)

        val open = PendingIntent.getActivity(this, 1, screen(), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val builder = Notification.Builder(this, CHANNEL)
            .setSmallIcon(android.R.drawable.ic_lock_idle_alarm)
            .setContentTitle(alarm.optString("title"))
            .setContentText(alarm.optString("text"))
            .setCategory(Notification.CATEGORY_ALARM)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setContentIntent(open)
        if (ringing) {
            val stop = PendingIntent.getService(
                this, 2, Intent(this, AlarmRingService::class.java).setAction(STOP), PendingIntent.FLAG_IMMUTABLE
            )
            builder.setOngoing(true)
                .setFullScreenIntent(open, true)
                .addAction(Notification.Action.Builder(null, alarm.optString("dismiss"), stop).build())
        } else {
            builder.setAutoCancel(true)
        }
        return builder.build()
    }

    override fun onDestroy() {
        handler.removeCallbacksAndMessages(null)
        silence()
        sendBroadcast(Intent(STOPPED).setPackage(packageName))
        super.onDestroy()
    }

    companion object {
        const val STOP = "my.itvt.ALARM_STOP"
        const val STOPPED = "my.itvt.ALARM_STOPPED"
        private const val CHANNEL = "itvt_alarm_ring"
        private const val NOTIFICATION = 7001
    }
}

/** The alarm screen, over the lock screen too: "watch" or "skip". */
class AlarmActivity : Activity() {
    private val stopped = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) = finish()
    }

    private val alarm by lazy { JSONObject(intent.getStringExtra("alarm") ?: "{}") }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        showProgramOverlay(this, alarm, onWatch = { watch() }, onSkip = { dismiss() })
        val filter = android.content.IntentFilter(AlarmRingService.STOPPED)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(stopped, filter, RECEIVER_NOT_EXPORTED)
        } else {
            registerReceiver(stopped, filter)
        }
    }

    private fun watch() {
        val link = alarm.optString("link")
        val open = if (link.isEmpty()) {
            packageManager.getLaunchIntentForPackage(packageName)
        } else {
            Intent(Intent.ACTION_VIEW, Uri.parse(link), this, MainActivity::class.java)
        }
        open?.let { startActivity(it.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
        dismiss()
    }

    private fun dismiss() {
        stopService(Intent(this, AlarmRingService::class.java))
        getSystemService(NotificationManager::class.java).cancel(alarm.optInt("id"))
        finish()
    }

    override fun onDestroy() {
        unregisterReceiver(stopped)
        super.onDestroy()
    }
}
