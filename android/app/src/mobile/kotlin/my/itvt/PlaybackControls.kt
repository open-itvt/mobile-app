package my.itvt

import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.PictureInPictureParams
import android.app.RemoteAction
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.graphics.drawable.Icon
import android.media.MediaMetadata
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Build
import android.util.Rational
import androidx.core.content.ContextCompat

/**
 * The system media controls (notification, lock screen, headphone buttons) and the
 * picture-in-picture window of whatever the app is playing. Dart says what plays; the buttons
 * go back as "play", "pause", "prev" and "next". Nothing is offered while the app is off screen,
 * because nothing plays then.
 */
class PlaybackControls(private val activity: Activity, private val send: (String) -> Unit) {
    private var active = false
    private var playing = false
    private var live = false
    private var step = false
    private var autoPip = true
    private var title = ""
    private var visible = true

    private val notifications = activity.getSystemService(NotificationManager::class.java)

    private val session = MediaSession(activity, "iTVT").apply {
        setCallback(object : MediaSession.Callback() {
            override fun onPlay() = send("play")
            override fun onPause() = send("pause")
            override fun onStop() = send("pause")
            override fun onSkipToPrevious() = send("prev")
            override fun onSkipToNext() = send("next")
            override fun onRewind() = send("prev")
            override fun onFastForward() = send("next")
            override fun onCustomAction(action: String, extras: android.os.Bundle?) = send(action)
        })
    }

    private val buttons = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            intent.getStringExtra(EXTRA)?.let(send)
        }
    }

    init {
        ContextCompat.registerReceiver(
            activity, buttons, IntentFilter(ACTION), ContextCompat.RECEIVER_NOT_EXPORTED
        )
        notifications.cancel(ID) // left over from a process that was killed
        notifications.createNotificationChannel(
            NotificationChannel(CHANNEL, "iTVT", NotificationManager.IMPORTANCE_LOW).apply {
                setShowBadge(false)
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            }
        )
    }

    fun update(state: Map<*, *>) {
        active = state["active"] == true
        playing = state["playing"] == true
        live = state["live"] == true
        step = state["step"] == true
        autoPip = state["autoPip"] == true
        title = state["title"] as? String ?: ""
        render()
    }

    fun setVisible(value: Boolean) {
        visible = value
        render()
    }

    private fun render() {
        setPipParams()
        if (!active || !visible) {
            session.isActive = false
            notifications.cancel(ID)
            return
        }
        session.setMetadata(
            MediaMetadata.Builder()
                .putString(MediaMetadata.METADATA_KEY_TITLE, title)
                .putString(MediaMetadata.METADATA_KEY_ARTIST, "iTVT")
                .build()
        )
        var actions = PlaybackState.ACTION_PLAY or PlaybackState.ACTION_PAUSE or PlaybackState.ACTION_PLAY_PAUSE
        val state = PlaybackState.Builder()
        if (step) {
            if (live) {
                actions = actions or PlaybackState.ACTION_SKIP_TO_PREVIOUS or PlaybackState.ACTION_SKIP_TO_NEXT
            } else {
                actions = actions or PlaybackState.ACTION_REWIND or PlaybackState.ACTION_FAST_FORWARD
                // Android 13+ draws only skip and custom buttons
                state.addCustomAction("prev", "-10 s", android.R.drawable.ic_media_rew)
                state.addCustomAction("next", "+10 s", android.R.drawable.ic_media_ff)
            }
        }
        session.setPlaybackState(
            state.setActions(actions)
                .setState(
                    if (playing) PlaybackState.STATE_PLAYING else PlaybackState.STATE_PAUSED,
                    PlaybackState.PLAYBACK_POSITION_UNKNOWN, 1f
                )
                .build()
        )
        session.isActive = true
        notifications.notify(ID, notification())
    }

    private fun press(action: String) = PendingIntent.getBroadcast(
        activity, action.hashCode(),
        Intent(ACTION).setPackage(activity.packageName).putExtra(EXTRA, action),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
    )

    /** Previous / play-pause / next, for the notification (up to Android 12) and the PiP window. */
    private fun controls(): List<Triple<Int, String, String>> {
        val toggle = if (playing) Triple(android.R.drawable.ic_media_pause, "Pause", "pause")
        else Triple(android.R.drawable.ic_media_play, "Play", "play")
        if (!step) return listOf(toggle)
        val back = if (live) Triple(android.R.drawable.ic_media_previous, "Previous channel", "prev")
        else Triple(android.R.drawable.ic_media_rew, "-10 s", "prev")
        val forward = if (live) Triple(android.R.drawable.ic_media_next, "Next channel", "next")
        else Triple(android.R.drawable.ic_media_ff, "+10 s", "next")
        return listOf(back, toggle, forward)
    }

    private fun notification(): Notification {
        val open = PendingIntent.getActivity(
            activity, 0,
            Intent(activity, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE
        )
        val buttons = controls()
        val builder = Notification.Builder(activity, CHANNEL)
            .setSmallIcon(android.R.drawable.ic_media_play)
            .setContentTitle(title)
            .setContentText("iTVT")
            .setContentIntent(open)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setOnlyAlertOnce(true)
            .setOngoing(playing)
            .setStyle(
                Notification.MediaStyle()
                    .setMediaSession(session.sessionToken)
                    .setShowActionsInCompactView(*IntArray(buttons.size) { it })
            )
        for ((icon, label, action) in buttons) {
            builder.addAction(
                Notification.Action.Builder(Icon.createWithResource(activity, icon), label, press(action)).build()
            )
        }
        return builder.build()
    }

    private fun pipParams(): PictureInPictureParams {
        val actions = if (!active) emptyList() else controls().map { (icon, label, action) ->
            RemoteAction(Icon.createWithResource(activity, icon), label, label, press(action))
        }
        val builder = PictureInPictureParams.Builder().setAspectRatio(Rational(16, 9)).setActions(actions)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            // only while something plays on the player screen; every other screen just closes
            builder.setAutoEnterEnabled(active && playing && autoPip)
        }
        return builder.build()
    }

    private fun setPipParams() {
        runCatching { activity.setPictureInPictureParams(pipParams()) }
    }

    /** The PiP button of the player. */
    fun enterPip() {
        runCatching { activity.enterPictureInPictureMode(pipParams()) }
    }

    /** Home button before Android 12, which has no auto-enter. */
    fun onUserLeave() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S && active && playing && autoPip) enterPip()
    }

    fun release() {
        active = false
        notifications.cancel(ID)
        runCatching { activity.unregisterReceiver(buttons) }
        session.release()
    }

    private companion object {
        const val ACTION = "my.itvt.PLAYBACK"
        const val EXTRA = "action"
        const val CHANNEL = "itvt_playback"
        const val ID = 7100
    }
}
