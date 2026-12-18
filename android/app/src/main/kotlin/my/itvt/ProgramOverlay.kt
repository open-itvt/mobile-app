package my.itvt

import android.app.Activity
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.StateListDrawable
import android.os.Build
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import android.widget.Button
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import org.json.JSONObject

/**
 * The full-screen "a programme is about to start" card, the same on phone and TV:
 * logo, programme, time, "watch" and "skip".
 */
fun showProgramOverlay(activity: Activity, alarm: JSONObject, onWatch: () -> Unit, onSkip: () -> Unit) {
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
        activity.setShowWhenLocked(true)
        activity.setTurnScreenOn(true)
    } else {
        @Suppress("DEPRECATION")
        activity.window.addFlags(
            WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
        )
    }
    activity.window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)

    val density = activity.resources.displayMetrics.density
    fun dp(value: Int) = (value * density).toInt()

    val layout = LinearLayout(activity).apply {
        orientation = LinearLayout.VERTICAL
        gravity = Gravity.CENTER
        setBackgroundColor(Color.BLACK)
        setPadding(dp(24), dp(16), dp(24), dp(16))
    }

    fun text(value: String, size: Float, color: Int, bold: Boolean = false, top: Int = 0) =
        layout.addView(TextView(activity).apply {
            text = value
            textSize = size
            setTextColor(color)
            gravity = Gravity.CENTER
            if (bold) setTypeface(typeface, Typeface.BOLD)
            setPadding(0, dp(top), 0, 0)
        })

    // the white frame shows which button the TV remote is on
    fun background(fill: Int) = StateListDrawable().apply {
        fun shape(stroke: Boolean) = GradientDrawable().apply {
            cornerRadius = dp(28).toFloat()
            setColor(fill)
            if (stroke) setStroke(dp(3), Color.WHITE)
        }
        addState(intArrayOf(android.R.attr.state_focused), shape(true))
        addState(intArrayOf(), shape(false))
    }

    fun button(label: String, fill: Int, click: () -> Unit) = Button(activity).apply {
        text = label
        textSize = 18f
        isAllCaps = false
        setTextColor(Color.WHITE)
        background = background(fill)
        stateListAnimator = null
        id = View.generateViewId()
        setOnClickListener { click() }
    }

    layout.addView(ImageView(activity).apply { setImageResource(R.drawable.itvt_logo) }, LinearLayout.LayoutParams(dp(112), dp(112)))
    text(alarm.optString("soon"), 18f, Color.LTGRAY, top = 20)
    text(alarm.optString("program", alarm.optString("title")), 28f, Color.WHITE, bold = true, top = 6)
    text(alarm.optString("time"), 22f, Color.parseColor("#0A84FF"), top = 8)

    val buttons = LinearLayout(activity).apply {
        orientation = LinearLayout.HORIZONTAL
        gravity = Gravity.CENTER
        setPadding(0, dp(28), 0, 0)
    }
    fun place() = LinearLayout.LayoutParams(dp(148), dp(56)).apply { setMargins(dp(8), 0, dp(8), 0) }
    val watch = button(alarm.optString("open"), Color.parseColor("#0A84FF"), onWatch)
    buttons.addView(watch, place())
    buttons.addView(button(alarm.optString("dismiss"), Color.parseColor("#3A3A3C"), onSkip), place())
    layout.addView(buttons)

    activity.setContentView(layout)
    watch.requestFocus()
}
