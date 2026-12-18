package my.itvt

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject

/**
 * Programmes the user scheduled. Each is an alarm-clock alarm for `ProgramAlarmReceiver`,
 * which every flavor defines itself: the phone rings, the TV opens the channel.
 */
object ProgramAlarms {
    private const val STORE = "itvt_alarms"

    fun register(messenger: BinaryMessenger, context: Context) {
        val ctx = context.applicationContext
        restore(ctx) // "force stop" removes alarms from the system, our list survives it
        MethodChannel(messenger, "itvt/alarm").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "set" -> {
                        set(ctx, JSONObject(call.arguments as Map<*, *>))
                        result.success(null)
                    }
                    "cancel" -> {
                        cancel(ctx, (call.arguments as Number).toInt())
                        result.success(null)
                    }
                    "overlayAllowed" -> result.success(Settings.canDrawOverlays(ctx))
                    "openOverlaySettings" -> {
                        ctx.startActivity(
                            Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:${ctx.packageName}"))
                                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        )
                        result.success(null)
                    }
                    "list" -> result.success(all(ctx).map { mapOf("id" to it.getInt("id"), "payload" to it.getString("payload")) })
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("alarm", e.message, null)
            }
        }
    }

    private fun store(ctx: Context) = ctx.getSharedPreferences(STORE, Context.MODE_PRIVATE)

    private fun all(ctx: Context) = store(ctx).all.values.mapNotNull { runCatching { JSONObject(it as String) }.getOrNull() }

    fun get(ctx: Context, id: Int): JSONObject? = store(ctx).getString("$id", null)?.let { JSONObject(it) }

    /** `alarm` needs: id, at (epoch millis), payload; the rest is for the receiver. */
    fun set(ctx: Context, alarm: JSONObject) {
        val id = alarm.getInt("id")
        schedule(ctx, id, alarm.getLong("at"))
        store(ctx).edit().putString("$id", alarm.toString()).apply()
    }

    fun cancel(ctx: Context, id: Int) {
        manager(ctx).cancel(intent(ctx, id))
        forget(ctx, id)
    }

    fun forget(ctx: Context, id: Int) = store(ctx).edit().remove("$id").apply()

    /** After a restart, an update or a force stop. Alarms whose time has passed are dropped. */
    fun restore(ctx: Context) {
        val now = System.currentTimeMillis()
        for (alarm in all(ctx)) {
            val id = alarm.getInt("id")
            if (alarm.getLong("at") > now) runCatching { schedule(ctx, id, alarm.getLong("at")) } else forget(ctx, id)
        }
    }

    private fun manager(ctx: Context) = ctx.getSystemService(Context.ALARM_SERVICE) as AlarmManager

    private fun intent(ctx: Context, id: Int): PendingIntent {
        val intent = Intent("my.itvt.PROGRAM_ALARM", Uri.parse("itvt-alarm://$id"))
            .setClassName(ctx, "my.itvt.ProgramAlarmReceiver")
            .putExtra("id", id)
        return PendingIntent.getBroadcast(ctx, id, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    }

    private fun schedule(ctx: Context, id: Int, at: Long) {
        val manager = manager(ctx)
        val operation = intent(ctx, id)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && !manager.canScheduleExactAlarms()) {
            manager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, operation)
            return
        }
        val show = ctx.packageManager.getLaunchIntentForPackage(ctx.packageName)
            ?: ctx.packageManager.getLeanbackLaunchIntentForPackage(ctx.packageName)
        val showIntent = show?.let { PendingIntent.getActivity(ctx, 0, it, PendingIntent.FLAG_IMMUTABLE) }
        manager.setAlarmClock(AlarmManager.AlarmClockInfo(at, showIntent), operation)
    }
}
