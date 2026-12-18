package my.itvt

import android.app.Activity
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.util.Log
import org.json.JSONObject

/**
 * A scheduled programme on the TV. The alarm comes a minute early: the TV wakes up and
 * shows the card. "Watch" (or no answer until the start) opens the channel.
 */
class ProgramAlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != "my.itvt.PROGRAM_ALARM") {
            ProgramAlarms.restore(context) // boot or app update
            return
        }
        val id = intent.getIntExtra("id", 0)
        val alarm = ProgramAlarms.get(context, id) ?: return
        ProgramAlarms.forget(context, id)
        Log.i("iTVTAlarm", "scheduled programme $id")
        if (!WakeService.canOpenFromBackground(context)) {
            // no card without the permission; this still works while the app is in front
            WakeService.play(context.applicationContext, channelOf(alarm))
            return
        }
        @Suppress("DEPRECATION")
        (context.getSystemService(Context.POWER_SERVICE) as PowerManager)
            .newWakeLock(PowerManager.SCREEN_BRIGHT_WAKE_LOCK or PowerManager.ACQUIRE_CAUSES_WAKEUP, "itvt:alarm")
            .acquire(10_000)
        context.startActivity(
            Intent(context, ProgramOverlayActivity::class.java)
                .putExtra("alarm", alarm.toString())
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK)
        )
    }
}

private fun channelOf(alarm: JSONObject) = JSONObject()
    .put("url", alarm.optString("url"))
    .put("name", alarm.optString("name"))
    // the app says why it switched on, once the channel plays
    .put("scheduled", JSONObject().put("program", alarm.optString("program")).put("time", alarm.optString("time")))
    .toString()

class ProgramOverlayActivity : Activity() {
    private val handler = Handler(Looper.getMainLooper())

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val alarm = JSONObject(intent.getStringExtra("alarm") ?: "{}")
        val watch = {
            handler.removeCallbacksAndMessages(null)
            WakeService.play(applicationContext, channelOf(alarm))
            finish()
        }
        showProgramOverlay(this, alarm, onWatch = watch, onSkip = { finish() })
        val untilStart = alarm.optLong("start") - System.currentTimeMillis()
        handler.postDelayed({ watch() }, untilStart.coerceAtLeast(10_000))
    }

    override fun onDestroy() {
        handler.removeCallbacksAndMessages(null)
        super.onDestroy()
    }
}
