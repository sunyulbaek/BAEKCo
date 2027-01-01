// BAEKCo 폰 앱 — 발표 대본, 맥 보조 모니터(S펜 입력), 게임 조이스틱
// © 2027 BAEKCODE (백코드) · Developed by Sunyul Baek
package com.baekcode.baekco

import android.view.ViewOutlineProvider
import android.graphics.Outline
import android.annotation.SuppressLint
import android.app.Activity
import android.app.AlertDialog
import android.content.Intent
import android.content.pm.ActivityInfo
import android.content.res.ColorStateList
import android.content.res.Configuration
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.RippleDrawable
import android.os.Build
import android.os.Bundle
import android.os.SystemClock
import android.text.TextUtils
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.ScaleGestureDetector
import android.view.View
import android.view.ViewGroup
import android.view.WindowInsets
import android.view.WindowInsetsController
import android.view.WindowManager
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import org.json.JSONObject

private const val MATCH = ViewGroup.LayoutParams.MATCH_PARENT
private const val WRAP = ViewGroup.LayoutParams.WRAP_CONTENT
/** 두 말을 나란히. 맥 설정에서 고른 말이 있으면 그것을, 없으면 폰의 말을 따른다 */
private var english = false
private fun L(ko: String, en: String) = if (english) en else ko

class MainActivity : Activity(), MacLink.Listener {
    private val prefs by lazy { getSharedPreferences("app", MODE_PRIVATE) }
    private lateinit var link: MacLink
    private lateinit var root: FrameLayout
    private var mode = "home"
    private var slide = JSONObject(); private var info = JSONObject(); private var slideAt = 0L; private var pageKey = ""
    private var state = MacLink.State.NEW; private var lostAt = 0L; private var ping = -1
    private var locked = false
    private var insets = intArrayOf(0, 0, 0, 0)

    // ---- 모양 ----
    private val light get() = (mode == "script" || mode == "home") && prefs.getBoolean("light", false)
    private val bg get() = if (light) Color.WHITE else 0xFF0B0B0D.toInt()
    private val fg get() = if (light) 0xFF0B0B0D.toInt() else 0xFFF6F6F4.toInt()
    private val dim get() = if (light) 0xFF66666C.toInt() else 0xFF97979E.toInt()
    private val card get() = if (light) 0xFFF1F1F3.toInt() else 0xFF1B1B20.toInt()
    private val blue get() = if (light) 0xFF1F6FE0.toInt() else 0xFF4A9BFF.toInt()
    private fun Int.dp() = (this * resources.displayMetrics.density).toInt()
    private val wide get() = resources.configuration.orientation == Configuration.ORIENTATION_LANDSCAPE
    private fun shape(c: Int, r: Int = 14) = GradientDrawable().apply { setColor(c); cornerRadius = r.dp().toFloat() }
    private fun press(c: Int, r: Int = 14, ink: Int = fg) = RippleDrawable(ColorStateList.valueOf(ink and 0xFFFFFF or 0x33000000), shape(c, r), shape(Color.WHITE, r))
    private fun text(s: String, sp: Float, c: Int, bold: Boolean = false) = TextView(this).apply {
        text = s; textSize = sp; setTextColor(c); includeFontPadding = false; if (bold) typeface = Typeface.create("sans-serif", Typeface.BOLD)
    }
    private fun button(s: String, sp: Float, back: Int, ink: Int, tap: () -> Unit) = text(s, sp, ink, true).apply {
        gravity = Gravity.CENTER; background = press(back, 16, ink); isClickable = true
        setOnClickListener { it.performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY); tap() }
    }
    private fun icon(res: Int, label: String, tint: Int = fg, tap: (View) -> Unit) = ImageView(this).apply {
        setImageResource(res); setColorFilter(tint); scaleType = ImageView.ScaleType.CENTER; contentDescription = label
        background = press(card, 12); setOnClickListener { it.performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY); tap(it) }
    }
    private fun row(vararg v: Pair<View, LinearLayout.LayoutParams>, vertical: Boolean = false) = LinearLayout(this).apply {
        orientation = if (vertical) LinearLayout.VERTICAL else LinearLayout.HORIZONTAL; gravity = if (vertical) Gravity.NO_GRAVITY else Gravity.CENTER_VERTICAL
        v.forEach { addView(it.first, it.second) }
    }
    private fun lp(w: Int, h: Int, weight: Float = 0f, l: Int = 0, t: Int = 0, r: Int = 0, b: Int = 0) =
        LinearLayout.LayoutParams(if (w > 0) w.dp() else w, if (h > 0) h.dp() else h, weight).apply { setMargins(l.dp(), t.dp(), r.dp(), b.dp()) }

    // ---- 시작 ----
    override fun onCreate(b: Bundle?) {
        super.onCreate(b)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        link = MacLink(getSharedPreferences("mac", MODE_PRIVATE), applicationContext); link.listener = this
        // 쓰던 화면은 30분 안에 다시 열 때만 이어 준다. 그 밖에는 홈부터
        mode = if (link.paired && !link.off && System.currentTimeMillis() - prefs.getLong("modeAt", 0) < 1_800_000) prefs.getString("mode", "home")!! else "home"; language()
        root = FrameLayout(this); setContentView(root)
        root.setOnApplyWindowInsetsListener { _, w ->
            val n = if (Build.VERSION.SDK_INT >= 30) w.getInsets(WindowInsets.Type.systemBars() or WindowInsets.Type.displayCutout()).let { intArrayOf(it.left, it.top, it.right, it.bottom) }
            else @Suppress("DEPRECATION") intArrayOf(w.systemWindowInsetLeft, w.systemWindowInsetTop, w.systemWindowInsetRight, w.systemWindowInsetBottom)
            if (!n.contentEquals(insets)) { insets = n; build() }
            w
        }
        take(intent); orient(); build(); root.post(clock)
    }
    override fun onNewIntent(i: Intent) { super.onNewIntent(i); if (take(i)) { orient(); build(); quiet(mode == "pad") } }
    /** 맥이 보낸 연결 정보 */
    private fun take(i: Intent?): Boolean {
        val k = i?.getStringExtra("k") ?: return false
        i.getStringExtra("mode")?.let { mode = if (it == "screen" || it == "pad" || it == "home") it else "script"; link.browsing = mode == "home"; prefs.edit().putString("mode", mode).apply() }
        link.pair(k, i.getStringExtra("hosts") ?: ""); i.removeExtra("k"); return true
    }
    override fun onStart() { super.onStart(); lostAt = SystemClock.elapsedRealtime(); link.browsing = mode == "home"; link.start(); quiet(mode == "pad"); if (padMenu != null) showPadMenu(true) }
    override fun onStop() { super.onStop(); prefs.edit().putLong("modeAt", System.currentTimeMillis()).apply(); pad?.release(); leavePad(); quiet(false); link.postStop() }
    override fun onPause() { super.onPause(); pad?.release() }
    override fun onDestroy() { super.onDestroy(); screen?.destroy(); root.removeCallbacks(clock) }
    override fun onConfigurationChanged(c: Configuration) { super.onConfigurationChanged(c); build() }
    override fun onWindowFocusChanged(f: Boolean) { super.onWindowFocusChanged(f); if (f) bars() }
    @Suppress("DEPRECATION")
    private fun bars() {
        val hide = mode == "screen" || mode == "pad" || locked
        if (Build.VERSION.SDK_INT >= 30) window.insetsController?.let {
            it.systemBarsBehavior = WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            if (hide) it.hide(WindowInsets.Type.systemBars()) else it.show(WindowInsets.Type.systemBars())
            val l = WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS or WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS
            it.setSystemBarsAppearance(if (light) l else 0, l)
        } else window.decorView.systemUiVisibility = if (hide) 0x1706 else 0
    }
    private fun go(m: String) { if (mode == "pad" && m != "pad") leavePad(); mode = m; link.browsing = m == "home"; quiet(m == "pad"); prefs.edit().putString("mode", m).apply(); orient(); build() }
    private val isWideWanted get() = mode == "pad" || mode != "home" && prefs.getBoolean("wide_$mode", mode == "screen")
    private fun orient() { requestedOrientation = if (isWideWanted) ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE else ActivityInfo.SCREEN_ORIENTATION_PORTRAIT }
    private fun rotate() { prefs.edit().putBoolean("wide_$mode", !wide).apply(); orient() }

    // ---- 맥에서 온 소식 ----
    override fun onState(s: MacLink.State) {
        if (state == MacLink.State.ON && s != state) lostAt = SystemClock.elapsedRealtime()
        state = s; if (s != MacLink.State.ON) ping = -1
        if (s == MacLink.State.ON) { asking = null; refused = false; hint?.visibility = View.GONE; joinPad() }
        cover(); signal(); padLine(); home()
    }
    override fun onSlide(j: JSONObject) { slide = j; slideAt = SystemClock.elapsedRealtime(); fill(); cover(); home() }
    override fun onInfo(j: JSONObject) {
        info = j; if (j.has("lang") && j.optString("lang") != prefs.getString("lang", "")) { prefs.edit().putString("lang", j.optString("lang")).apply(); language(); build() }
        macName?.text = link.active?.name ?: ""; cover(); home()
    }
    private fun language() { val l = prefs.getString("lang", "")!!; english = if (l.isEmpty()) java.util.Locale.getDefault().language != "ko" else l == "en" }

    // ---- 조이스틱 ----
    private var pad: PadView? = null; private var padMenu: View? = null
    private var seat: Int? = null; private var nick = ""; private var seatColor = Color.WHITE; private var gameOn = false; private var game = ""; private var keys = mapOf<Int, String>()
    private val padId by lazy { prefs.getString("padId", null) ?: java.util.UUID.randomUUID().toString().also { prefs.edit().putString("padId", it).apply() } }
    private val phoneName get() = android.provider.Settings.Global.getString(contentResolver, "device_name")?.takeIf { it.isNotBlank() } ?: Build.MODEL
    private fun joinPad() { if (mode == "pad" && state == MacLink.State.ON) { link.padJoin(padId, phoneName); link.pad(pad?.bits ?: 0) } }
    private fun leavePad() { link.padLeave(); seat = null }

    // ---- 게임 중 알림 막기 ----
    private val calm by lazy { Quiet(this) }
    private fun quiet(on: Boolean) { Quiet.playing = on; calm.apply() }
    private fun clock(t: Long, day: Boolean = false): String {
        val full = android.text.format.DateFormat.is24HourFormat(this)
        val f = (if (day) "E " else "") + if (full) "HH:mm" else if (english) "h:mm a" else "a h:mm"
        return java.text.SimpleDateFormat(f, if (english) java.util.Locale.ENGLISH else java.util.Locale.KOREAN).format(java.util.Date(t))
    }
    private fun quietLine() = when {
        !calm.can -> L("눌러서 폰 설정에서 BAEKCo를 켜 주세요", "Tap, then turn on BAEKCo in phone settings")
        !calm.want -> L("알림이 요크 화면 위에 뜰 수 있어요", "Notifications may cover the controller")
        calm.kind == "hand" -> L("직접 끌 때까지", "Until I turn it off")
        calm.kind != "play" -> L("${clock(calm.until)}까지", "Until ${clock(calm.until)}")
        else -> L("조이스틱을 쓰는 동안", "While using the controller")
    }
    private fun askQuiet() {
        prefs.edit().putBoolean("quietAsked", true).putBoolean("quiet", true).apply()
        val a = Intent("android.settings.NOTIFICATION_POLICY_ACCESS_DETAIL_SETTINGS", android.net.Uri.parse("package:$packageName"))
        runCatching { startActivity(a) }.onFailure { runCatching { startActivity(Intent(android.provider.Settings.ACTION_NOTIFICATION_POLICY_ACCESS_SETTINGS)) } }
    }
    /** 누르고 있는 동안에는 계속 알려 준다. 끊기면 맥이 바로 뗀다 */
    private val beat = object : Runnable { override fun run() { val v = pad ?: return; if (v.bits != 0) link.pad(v.bits); root.postDelayed(this, 250) } }
    override fun onPad(j: JSONObject) {
        when (j.optString("t")) {
            "seat" -> { val n = j.optInt("seat"); if (n != seat && n > 0) pad?.rumble(60, .6f); seat = n; nick = j.optString("name"); seatColor = runCatching { Color.parseColor(j.optString("color")) }.getOrDefault(Color.WHITE) }
            "game" -> { game = j.optString("title"); val k = j.optJSONObject("keys"); keys = k?.keys()?.asSequence()?.mapNotNull { i -> i.toIntOrNull()?.let { n -> n to k.optString(i) } }?.toMap() ?: emptyMap() }
            "link" -> { gameOn = j.optBoolean("game"); if (!gameOn) { seat = null; game = ""; keys = emptyMap() } }
            "view" -> { viewState = j.optString("state"); if (viewState != "on") shown = false; viewLine(); return }
            "rumble" -> { pad?.rumble(j.optLong("ms"), j.optDouble("power", .5).toFloat()); return }
        }
        padLine()
    }
    // ---- 조이스틱에서 게임 화면 보기 ----
    private var shown = false; private var viewState = ""
    private var fading: Glide? = null; private var fadeTo = -1f; private var fadeOf: View? = null
    private fun fade(g: View, to: Float, end: () -> Unit = {}) {
        if (fadeOf === g && fadeTo == to) return                  // 이미 그리로 가는 중
        fading?.cancel(); fadeOf = g; fadeTo = to; val a = g.alpha; fading = Glide(g, 170, { g.alpha = a + (to - a) * it }, end)
    }
    private fun placePicture() {
        val g = screen ?: return; val r = pad?.picture ?: return
        // 첫 배치 도중에 바꾼 크기는 무시되므로 배치가 끝난 뒤에 옮긴다
        root.post { if (screen === g && !r.isEmpty) g.layoutParams = FrameLayout.LayoutParams(r.width().toInt(), r.height().toInt()).apply { leftMargin = r.left.toInt(); topMargin = r.top.toInt() } }
    }
    /** 조이스틱은 그대로 두고 화면만 얹거나 걷는다. 끄면 맥도 바로 보내기를 멈춘다 */
    private fun gameView(on: Boolean, smooth: Boolean = true) {
        val v = pad ?: return
        prefs.edit().putBoolean("gameView", on).apply()
        if (on && screen == null) {
            shown = false
            val g = ScreenView(this, link, game = true).apply {
                alpha = 0f; clipToOutline = true
                outlineProvider = object : ViewOutlineProvider() { override fun getOutline(a: View, o: Outline) = o.setRoundRect(0, 0, a.width, a.height, 12.dp().toFloat()) }
                onSize = { pad?.aspect = it; shown = true; viewLine() }
            }
            screen = g; root.addView(g, root.indexOfChild(v) + 1, FrameLayout.LayoutParams(1, 1))
        }
        v.show(on, smooth); if (on) placePicture()
        if (!on) screen?.let { g ->
            fade(g, 0f) { if (screen === g && pad?.view != true) { screen = null; shown = false; root.removeView(g); g.destroy() } }
        }
        padLine()
    }
    private fun viewLine() {
        val v = pad ?: return; if (!v.view) return
        val w = when {
            state != MacLink.State.ON -> L("맥과 다시 연결하는 중", "Reconnecting to your Mac")
            viewState == "none" -> L("맥에서 시작하면 화면이 나와요", "Start on your Mac to see it here")
            viewState == "permission" -> L("맥 설정에서 BAEKCo의 화면 기록을 켜 주세요", "Allow Screen Recording for BAEKCo on your Mac")
            !shown -> L("맥 화면을 불러오는 중", "Loading the screen")
            else -> ""
        }
        v.wait = w; screen?.let { fade(it, if (w.isEmpty()) 1f else 0f) }
    }
    private fun padLine() {
        viewLine()
        val v = pad ?: return
        v.flip = if (v.view) L("화면 끄기", "Hide screen") else L("화면 함께 보기", "Show screen")
        v.seat = if (state == MacLink.State.ON) seat else null; v.color = seatColor; v.keys = keys
        v.line = when {
            state != MacLink.State.ON -> L("맥과 다시 연결하는 중", "Reconnecting to your Mac")
            !gameOn -> L("BAEKGAME을 기다리는 중", "Waiting for BAEKGAME")
            seat == 0 -> L("자리가 다 찼어요", "All seats are taken")
            seat == null -> L("자리를 받는 중", "Getting a seat")
            else -> (if (nick.isEmpty()) "" else "$nick  ·  ") + game.ifEmpty { L("맥에서 고르는 중", "Choosing on your Mac") }
        }
        v.invalidate()
    }
    private fun buildPad() {
        val v = PadView(this, { link.pad(it) }) { showPadMenu(true) }.apply { haptic = prefs.getBoolean("haptic", true); contentDescription = L("요크", "Yoke") }
        pad = v; shown = false; v.onFlip = { gameView(!v.view) }
        v.onPicture = { placePicture() }
        root.addView(v, FrameLayout.LayoutParams(MATCH, MATCH)); v.safe = insets; if (prefs.getBoolean("gameView", false)) gameView(true, smooth = false) else padLine(); joinPad(); root.removeCallbacks(beat); root.post(beat)
        if (!calm.can && !prefs.getBoolean("quietAsked", false)) showPadMenu(true)
    }
    private fun showPadMenu(on: Boolean) {
        padMenu?.let { root.removeView(it) }; padMenu = null; pad?.release(); if (!on) return
        val hap = prefs.getBoolean("haptic", true); val still = calm.can && calm.want
        fun line(title: String, sub: String, on: Boolean, flip: () -> Unit, tap: () -> Unit = flip): View = row(
            row(text(title, 16f, fg, true) to lp(WRAP, WRAP), text(sub, 13f, dim) to lp(WRAP, WRAP, t = 5), vertical = true) to lp(0, WRAP, 1f),
            text(if (on) L("켜짐", "On") else L("꺼짐", "Off"), 14f, if (on) bg else dim, true).apply { gravity = Gravity.CENTER; background = press(if (on) fg else bg, 12); setOnClickListener { flip() }; contentDescription = title + " " + text } to lp(64, 40, l = 14)
        ).apply { gravity = Gravity.CENTER_VERTICAL; background = press(card, 16); setPadding(18.dp(), 0, 14.dp(), 0); setOnClickListener { tap() }; contentDescription = title }
        val box = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL; gravity = Gravity.CENTER; setBackgroundColor(0xF00B0B0D.toInt()); isClickable = true
            addView(text(L("조이스틱 설정", "Controller settings"), 19f, fg, true), lp(WRAP, WRAP))
            addView(line(L("방해금지", "Do Not Disturb"), quietLine(), still,
                { if (!calm.can) askQuiet() else { if (still) calm.off() else calm.on(); showPadMenu(true) } }) { if (!calm.can) askQuiet() else showQuiet() }, lp(380, 62, t = 12))
            addView(line(L("진동", "Vibration"), L("버튼을 누를 때와 화면 효과", "Button presses and effects"), hap, {
                prefs.edit().putBoolean("haptic", !hap).apply(); pad?.haptic = !hap; if (!hap) pad?.tick(); showPadMenu(true) }), lp(380, 62, t = 7))
            val see = prefs.getBoolean("gameView", false)
            addView(line(L("화면 함께 보기", "Show screen"), L("조이스틱 위에 내 화면을 함께 보여요", "Shows your part of the screen above the controls"), see, {
                gameView(!see); showPadMenu(true) }), lp(380, 62, t = 7))
            addView(row(button(L("홈으로", "Home"), 16f, card, fg) { prefs.edit().putBoolean("quietAsked", true).apply(); go("home") } to lp(0, 52, 1f),
                button(L("계속하기", "Continue"), 16f, fg, bg) { prefs.edit().putBoolean("quietAsked", true).apply(); showPadMenu(false) } to lp(0, 52, 1f, l = 8)), lp(380, WRAP, t = 14))
        }
        padMenu = box; root.addView(box, FrameLayout.LayoutParams(MATCH, MATCH))
    }
    /** 언제까지 켜 둘지: 폰의 방해금지 창과 같은 선택지에 "조이스틱을 쓰는 동안"을 더했다 */
    private fun showQuiet(pick: String = if (calm.want) calm.kind else "play", h: Int = calm.hours) {
        padMenu?.let { root.removeView(it) }
        val next = calm.nextAlarm
        fun card(k: String, title: String, sub: String, vararg more: View): View = LinearLayout(this).apply {
            gravity = Gravity.CENTER_VERTICAL; val on = k == pick; background = press(if (on) fg else card, 16, if (on) bg else fg); setPadding(16.dp(), 0, 8.dp(), 0); isSelected = on; contentDescription = title
            addView(row(text(title, 15f, if (on) bg else fg, true) to lp(WRAP, WRAP), text(sub, 12.5f, if (on) 0xFF5A5A62.toInt() else dim) to lp(WRAP, WRAP, t = 5), vertical = true), lp(0, WRAP, 1f))
            more.forEach { addView(it, lp(44, 48)) }; setOnClickListener { showQuiet(k, h) }
        }
        fun step(s: String, say: String, d: Int) = text(s, 24f, if (pick == "time") bg else fg, true).apply { gravity = Gravity.CENTER; contentDescription = say; setOnClickListener { showQuiet("time", (h + d).coerceIn(1, 12)) } }
        val box = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL; gravity = Gravity.CENTER; setBackgroundColor(0xF00B0B0D.toInt()); isClickable = true
            addView(text(L("방해금지를 언제까지 켤까요?", "Turn on Do Not Disturb for how long?"), 19f, fg, true), lp(WRAP, WRAP))
            addView(text(L("전화와 알림이 조용해져요. 폰 설정에서 예외로 둔 것은 울려요.", "Calls and notifications are muted, except those allowed in phone settings."), 13f, dim), lp(WRAP, WRAP, t = 7))
            val a = card("play", L("조이스틱을 쓰는 동안", "While using the controller"), L("나가면 바로 꺼져요", "Turns off when you exit"))
            val b = card("time", L("${h}시간", if (h == 1) "1 hour" else "$h hours"), L("${clock(System.currentTimeMillis() + h * 3_600_000L)}까지", "Until ${clock(System.currentTimeMillis() + h * 3_600_000L)}"), step("−", L("한 시간 줄이기", "One hour less"), -1), step("+", L("한 시간 늘리기", "One hour more"), 1))
            val c = card("hand", L("직접 끌 때까지", "Until I turn it off"), L("나가도 계속 켜져 있어요", "Stays on after you exit"))
            val d = if (next != null) card("alarm", L("다음 알람까지", "Until next alarm"), clock(next, true)) else View(context)
            addView(row(a to lp(0, 64, 1f), b to lp(0, 64, 1f, l = 8)), lp(500, WRAP, t = 14)); addView(row(c to lp(0, 64, 1f), d to lp(0, 64, 1f, l = 8)), lp(500, WRAP, t = 8))
            addView(row(button(L("취소", "Cancel"), 16f, card, fg) { showPadMenu(true) } to lp(0, 50, 1f), button(L("켜기", "Turn on"), 16f, fg, bg) { calm.choose(pick, h); showPadMenu(true) } to lp(0, 50, 1f, l = 8)), lp(500, WRAP, t = 14))
        }
        padMenu = box; root.addView(box, FrameLayout.LayoutParams(MATCH, MATCH))
    }
    override fun onPing(ms: Int) { ping = ms; signal(); if (hero != null && state == MacLink.State.ON && asking == null) homePing() }

    // ---- 화면 만들기 ----
    private var notes: TextView? = null; private var head: TextView? = null; private var num: TextView? = null; private var time: TextView? = null
    private var next: TextView? = null; private var bar: View? = null; private var scroll: ScrollView? = null; private var dot: TextView? = null
    private var coverBox: LinearLayout? = null; private var screen: ScreenView? = null; private var tools: View? = null; private var handle: View? = null
    private var hint: TextView? = null; private var macName: TextView? = null

    private fun build() {
        hero = null; macName = null; notes = null; head = null; num = null; time = null; next = null; bar = null; scroll = null; dot = null; tools = null; handle = null; hint = null; pad?.release(); pad = null; padMenu = null
        val keep = screen.takeIf { mode == "screen" }
        root.removeAllViews(); if (mode != "screen") { screen?.destroy(); screen = null }
        root.setBackgroundColor(if (mode == "script" || mode == "home") bg else Color.BLACK)
        when (mode) { "screen" -> buildScreen(keep); "pad" -> buildPad(); "home" -> { buildHome(); coverBox = null; showLock(); home(); return }; else -> buildScript() }
        coverBox = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; gravity = Gravity.CENTER; setPadding(32.dp(), 80.dp(), 32.dp(), 32.dp()); setBackgroundColor(if (mode == "screen") Color.BLACK else bg); isClickable = true }
        root.addView(coverBox, if (mode == "screen") 1 else root.childCount, FrameLayout.LayoutParams(MATCH, MATCH).apply { if (mode == "script") topMargin = insets[1] + 60.dp() })
        coverKey = ""; showLock(); fill(); cover(); signal()
    }
    private fun homeIcon() = icon(R.drawable.ic_home, L("홈", "Home")) { go("home") }
    private fun rotateIcon() = icon(R.drawable.ic_rotate, if (wide) L("세로로 돌리기", "Rotate to portrait") else L("가로로 돌리기", "Rotate to landscape")) { rotate() }

    private fun fs() = prefs.getFloat("fs", 28f)
    private fun size(v: Float) { val s = v.coerceIn(15f, 80f); prefs.edit().putFloat("fs", s).apply(); notes?.textSize = s }

    @SuppressLint("ClickableViewAccessibility")
    private fun buildScript() {
        num = text("", 17f, fg, true); dot = text("", 13f, dim)
        time = text("00:00", if (wide) 24f else 34f, fg, true).apply {
            fontFeatureSettings = "tnum"; contentDescription = L("발표 시간. 길게 누르면 처음부터", "Timer. Press and hold to restart")
            setOnLongClickListener { it.performHapticFeedback(HapticFeedbackConstants.LONG_PRESS); link.cmd("reset"); toast(L("시간을 처음부터 다시 재요", "Timer restarted")); true }
            setOnClickListener { toast(L("길게 누르면 시간이 0부터 시작돼요", "Press and hold to restart the timer")) }
        }
        val small = button(L("가−", "A−"), 15f, card, fg) { size(fs() - 3) }.apply { contentDescription = L("글자 작게", "Smaller text") }
        val big = button(L("가+", "A+"), 17f, card, fg) { size(fs() + 3) }.apply { contentDescription = L("글자 크게", "Larger text") }
        val theme = icon(R.drawable.ic_sun, L("밝게 어둡게", "Light or dark")) { prefs.edit().putBoolean("light", !light).apply(); build() }
        val lock = icon(R.drawable.ic_lock, L("화면 잠그기", "Lock screen")) { lock() }
        val gap = View(this); macName = text(link.active?.name ?: "", 14f, dim, true).apply { maxLines = 1; ellipsize = TextUtils.TruncateAt.END }
        val top = if (wide) row(homeIcon() to lp(44, 44), time!! to lp(WRAP, WRAP, l = 20), num!! to lp(WRAP, WRAP, l = 16), dot!! to lp(WRAP, WRAP, l = 12), gap to lp(0, 1, 1f),
            small to lp(44, 44, l = 8), big to lp(44, 44, l = 8), theme to lp(44, 44, l = 8), rotateIcon() to lp(44, 44, l = 8), lock to lp(44, 44, l = 8))
        else row(homeIcon() to lp(44, 44), macName!! to lp(0, WRAP, 1f, l = 12), theme to lp(44, 44, l = 8), rotateIcon() to lp(44, 44, l = 8), lock to lp(44, 44, l = 8))
        top.setPadding(16.dp(), 8.dp(), 16.dp(), 8.dp())
        val track = FrameLayout(this).apply { setBackgroundColor(card); bar = View(context).apply { setBackgroundColor(blue); pivotX = 0f; scaleX = 0f }; addView(bar, FrameLayout.LayoutParams(MATCH, MATCH)) }
        head = text("", 16f, dim, true).apply { maxLines = 2; ellipsize = TextUtils.TruncateAt.END }
        notes = text("", fs(), fg).apply { setLineSpacing(0f, 1.32f); typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL); if (Build.VERSION.SDK_INT >= 33) lineBreakWordStyle = android.graphics.text.LineBreakConfig.LINE_BREAK_WORD_STYLE_PHRASE }
        val pinch = ScaleGestureDetector(this, object : ScaleGestureDetector.SimpleOnScaleGestureListener() { override fun onScale(d: ScaleGestureDetector): Boolean { size(fs() * d.scaleFactor); return true } })
        scroll = object : ScrollView(this) {
            override fun dispatchTouchEvent(e: MotionEvent): Boolean { pinch.onTouchEvent(e); return if (pinch.isInProgress) true else super.dispatchTouchEvent(e) }
        }.apply { isFillViewport = true; isVerticalFadingEdgeEnabled = true; setFadingEdgeLength(28.dp())
            addView(row(head!! to lp(MATCH, WRAP, b = 12), notes!! to lp(MATCH, WRAP), vertical = true).apply { setPadding(20.dp(), 18.dp(), 20.dp(), 40.dp()) }) }
        next = text("", 15f, dim).apply { maxLines = if (wide) 1 else 2; ellipsize = TextUtils.TruncateAt.END; setLineSpacing(0f, 1.25f); background = shape(card, 14); setPadding(14.dp(), 11.dp(), 14.dp(), 11.dp()) }
        val back = button(L("이전", "Back"), 18f, card, fg) { link.cmd("prev") }; val go = button(L("다음", "Next"), 20f, fg, bg) { link.cmd("next") }
        val body = if (wide) row(
            row(scroll!! to lp(MATCH, 0, 1f), next!! to lp(MATCH, WRAP, l = 16, r = 8, b = 12), vertical = true) to lp(0, MATCH, 1f),
            row(go to lp(MATCH, 0, 2f), back to lp(MATCH, 0, 1f, t = 10), vertical = true).apply { setPadding(4.dp(), 12.dp(), 16.dp(), 12.dp()) } to lp(168, MATCH))
        else row(
            row(time!! to lp(WRAP, WRAP), num!! to lp(WRAP, WRAP, l = 14), dot!! to lp(WRAP, WRAP, l = 10), View(this) to lp(0, 1, 1f), small to lp(48, 44), big to lp(48, 44, l = 8)).apply { setPadding(20.dp(), 10.dp(), 16.dp(), 4.dp()) } to lp(MATCH, WRAP),
            scroll!! to lp(MATCH, 0, 1f), next!! to lp(MATCH, WRAP, l = 16, r = 16),
            row(back to lp(0, 68, 1f), go to lp(0, 68, 2.2f, l = 10)).apply { setPadding(16.dp(), 10.dp(), 16.dp(), 12.dp()) } to lp(MATCH, WRAP), vertical = true)
        root.addView(row(top to lp(MATCH, WRAP), track to lp(MATCH, 3), body to lp(MATCH, 0, 1f), vertical = true).apply { setPadding(insets[0], insets[1], insets[2], insets[3]) }, FrameLayout.LayoutParams(MATCH, MATCH))
    }

    // ---- 보조 모니터 ----
    @SuppressLint("ClickableViewAccessibility")
    private fun buildScreen(keep: ScreenView?) {
        val v = keep ?: ScreenView(this, link); screen = v
        (v.parent as? ViewGroup)?.removeView(v)
        v.penOnly = prefs.getBoolean("penOnly", false)
        root.addView(v, FrameLayout.LayoutParams(MATCH, MATCH))
        v.post { v.layoutVideo() }
        fun item(res: Int, label: String, on: Boolean = false, tap: () -> Unit) = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL; gravity = Gravity.CENTER; background = press(if (on) fg else 0, 12, if (on) Color.BLACK else fg); contentDescription = label
            addView(ImageView(context).apply { setImageResource(res); setColorFilter(if (on) Color.BLACK else fg) }, lp(22, 22))
            addView(text(label, 11f, if (on) Color.BLACK else 0xFFD0D0D4.toInt()).apply { maxLines = 1; setAutoSizeTextTypeUniformWithConfiguration(8, 11, 1, android.util.TypedValue.COMPLEX_UNIT_SP); gravity = Gravity.CENTER }, lp(MATCH, 15, t = 3)); isSelected = on
            setOnClickListener { it.performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY); tap() }
        }
        val pct = text("100%", 13f, fg, true).apply { gravity = Gravity.CENTER; background = press(0, 12); contentDescription = L("화면 맞추기", "Fit screen"); setOnClickListener { v.fillOrFit() } }
        v.onZoom = { z -> pct.text = "${(z * 100).toInt()}%" }
        val first = listOf(
            item(R.drawable.ic_home, L("홈", "Home")) { go("home") },
            item(R.drawable.ic_rotate, if (wide) L("세로", "Portrait") else L("가로", "Landscape")) { rotate() },
            item(R.drawable.ic_lock, L("잠금", "Lock")) { lock() },
            item(R.drawable.ic_pen, L("S펜만", "Pen only"), v.penOnly) { prefs.edit().putBoolean("penOnly", !v.penOnly).apply(); toast(if (!v.penOnly) L("S펜만 입력돼요. 손가락은 화면 이동과 확대에 써요", "Only the S Pen draws. Use fingers to move and zoom") else L("손가락으로도 입력할 수 있어요", "Fingers can draw too")); build() },
            item(R.drawable.ic_undo, L("되돌리기", "Undo")) { link.cmd("undo") })
        val second = listOf(item(R.drawable.ic_zoomout, L("작게", "Smaller")) { v.zoomBy(1 / 1.4f) }, pct, item(R.drawable.ic_zoomin, L("크게", "Larger")) { v.zoomBy(1.4f) }, item(R.drawable.ic_hide, L("숨기기", "Hide")) { showTools(false) })
        // 폭을 똑같이 나눠서 어떤 폰에서도 잘리지 않는다
        fun line(l: List<View>) = LinearLayout(this).apply { l.forEach { addView(it, lp(0, 52, 1f)) } }
        val box = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL; gravity = Gravity.CENTER; background = shape(0xF0141418.toInt(), 20); setPadding(6.dp(), 5.dp(), 6.dp(), 5.dp()); isClickable = true; elevation = 8f
            if (wide) addView(line(first + second), lp(MATCH, WRAP)) else { addView(line(first), lp(MATCH, WRAP)); addView(line(second), lp(MATCH, WRAP)) }
        }
        tools = box
        val room = resources.displayMetrics.widthPixels - insets[0] - insets[2] - 20.dp()
        root.addView(box, FrameLayout.LayoutParams(minOf(room, if (wide) 620.dp() else 420.dp()), WRAP, if (wide) Gravity.TOP or Gravity.CENTER_HORIZONTAL else Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL).apply { topMargin = 10.dp(); bottomMargin = 28.dp() + insets[3] })
        // 숨겼을 때 남는 작은 백호 버튼. 끌어서 옮길 수 있다.
        val h = ImageView(this).apply { setImageResource(R.drawable.tiger); background = shape(0xB0141418.toInt(), 23); setPadding(7.dp(), 7.dp(), 7.dp(), 7.dp()); contentDescription = L("도구 보기", "Show tools"); alpha = 0.75f }
        var dx = 0f; var dy = 0f; var moved = false
        h.setOnTouchListener { w, e ->
            when (e.actionMasked) {
                MotionEvent.ACTION_DOWN -> { dx = e.rawX - w.x; dy = e.rawY - w.y; moved = false }
                MotionEvent.ACTION_MOVE -> { val nx = e.rawX - dx; val ny = e.rawY - dy; if (moved || Math.hypot((nx - w.x).toDouble(), (ny - w.y).toDouble()) > 8.dp()) { moved = true; w.x = nx.coerceIn(0f, (root.width - w.width).toFloat()); w.y = ny.coerceIn(0f, (root.height - w.height).toFloat()) } }
                MotionEvent.ACTION_UP -> if (!moved) { w.performClick(); showTools(true) }
            }; true
        }
        handle = h; root.addView(h, FrameLayout.LayoutParams(46.dp(), 46.dp(), Gravity.TOP or Gravity.END).apply { topMargin = 12.dp() + if (wide) 0 else insets[1]; marginEnd = 14.dp() })
        dot = text("", 12f, 0xFFD0D0D4.toInt()).apply { background = shape(0x99141418.toInt(), 9); setPadding(8.dp(), 5.dp(), 8.dp(), 5.dp()) }
        root.addView(dot, FrameLayout.LayoutParams(WRAP, WRAP, Gravity.TOP or Gravity.START).apply { topMargin = 14.dp() + if (wide) 0 else insets[1]; marginStart = 14.dp() + insets[0] })
        hint = text("", 15f, Color.WHITE, true).apply { background = shape(0xE0202026.toInt(), 14); setPadding(16.dp(), 11.dp(), 16.dp(), 11.dp()); visibility = View.GONE; gravity = Gravity.CENTER }
        root.addView(hint, FrameLayout.LayoutParams(WRAP, WRAP, Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL).apply { bottomMargin = if (wide) 24.dp() else 170.dp(); marginStart = 20.dp(); marginEnd = 20.dp() })
        v.onTouchBlocked = { toast(L("S펜만 입력 중이에요", "Pen only is on")) }
        v.setOnTouchListener { _, e -> if (e.actionMasked == MotionEvent.ACTION_DOWN) { if (wide) showTools(false); if (info.has("input") && !info.optBoolean("input")) toast(L("그리려면 맥의 BAEKCo → 발표 → 보조 모니터에서 [허용하기]를 눌러 주세요", "To draw, press Allow in BAEKCo → Present → Second display on your Mac")) }; false }
        showTools(toolsOpen)
        val seen = prefs.getInt("tips", 0)
        if (keep == null && seen < 3 && info.optBoolean("display")) { prefs.edit().putInt("tips", seen + 1).apply(); toast(L("S펜으로 그리고, 두 손가락으로 확대하세요. 두 손가락으로 톡 치면 되돌려요", "Draw with the S Pen, pinch to zoom, tap with two fingers to undo")) }
    }
    private var toolsOpen = true
    private fun showTools(on: Boolean) {
        toolsOpen = on; tools?.visibility = if (on) View.VISIBLE else View.GONE; handle?.visibility = if (on || locked) View.GONE else View.VISIBLE; signal()
    }
    private val hideHint = Runnable { hint?.visibility = View.GONE }
    private fun toast(s: String) {
        val h = hint
        if (h == null) { android.widget.Toast.makeText(this, s, android.widget.Toast.LENGTH_SHORT).show(); return }
        h.text = s; h.visibility = View.VISIBLE; h.removeCallbacks(hideHint); root.removeCallbacks(hideHint); root.postDelayed(hideHint, 3500)
    }

    // ---- 잠금: 자물쇠를 길게 눌러야 풀린다 ----
    private var lockBox: View? = null
    private fun lock() { locked = true; showTools(false); showLock() }
    private fun showLock() {
        lockBox?.let { root.removeView(it) }; lockBox = null
        if (locked) { handle?.visibility = View.GONE; lockBox = lockView().also { root.addView(it, FrameLayout.LayoutParams(MATCH, MATCH)) } }
        bars()
    }
    @SuppressLint("ClickableViewAccessibility")
    private fun lockView() = FrameLayout(this).apply {
        val pill = LinearLayout(context).apply { gravity = Gravity.CENTER; background = shape(0xE6202026.toInt(), 24); setPadding(16.dp(), 0, 18.dp(), 0) }
        val label = text(L("길게 눌러 잠금 풀기", "Hold to unlock"), 15f, Color.WHITE, true)
        pill.addView(ImageView(context).apply { setImageResource(R.drawable.ic_lock) }, lp(22, 22, r = 8)); pill.addView(label)
        val fade = Runnable { pill.animate().alpha(0.3f).setDuration(300).start(); label.visibility = View.GONE }
        fun wake() { pill.animate().cancel(); pill.alpha = 1f; label.visibility = View.VISIBLE; removeCallbacks(fade); postDelayed(fade, 2500) }
        val open = Runnable { pill.performHapticFeedback(HapticFeedbackConstants.LONG_PRESS); locked = false; showLock(); showTools(true) }
        pill.contentDescription = L("길게 눌러 잠금 풀기", "Hold to unlock")
        pill.setOnTouchListener { _, e ->
            when (e.actionMasked) {
                MotionEvent.ACTION_DOWN -> { wake(); pill.animate().scaleX(1.12f).scaleY(1.12f).setDuration(650).start(); postDelayed(open, 700) }
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> { removeCallbacks(open); pill.scaleX = 1f; pill.scaleY = 1f }
            }; true
        }
        setOnTouchListener { _, e -> if (e.actionMasked == MotionEvent.ACTION_DOWN) wake(); true }
        setOnHoverListener { _, _ -> true }; isClickable = true
        addView(pill, FrameLayout.LayoutParams(WRAP, 48.dp(), Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL).apply { bottomMargin = 24.dp() + insets[3] }); wake()
    }
    // 조이스틱일 때 볼륨 키는 그대로 볼륨을 바꾼다
    @Deprecated("Deprecated in Java") override fun onBackPressed() { if (mode == "pad") showPadMenu(padMenu == null) else if (!locked) { if (mode == "home") moveTaskToBack(true) else go("home") } }
    override fun onKeyDown(k: Int, e: KeyEvent): Boolean {
        val c = when (k) { KeyEvent.KEYCODE_VOLUME_DOWN, KeyEvent.KEYCODE_PAGE_DOWN, KeyEvent.KEYCODE_DPAD_RIGHT -> "next"; KeyEvent.KEYCODE_VOLUME_UP, KeyEvent.KEYCODE_PAGE_UP, KeyEvent.KEYCODE_DPAD_LEFT -> "prev"; else -> null }
        if (c == null || mode != "script" || state != MacLink.State.ON) return super.onKeyDown(k, e)
        if (e.repeatCount == 0) link.cmd(c); return true
    }

    // ---- 내용 채우기 ----
    private fun fill() {
        val n = notes ?: return
        val i = slide.optInt("index"); val c = slide.optInt("count"); val t = slide.optString("notes")
        num?.text = if (c > 0) "$i / $c" else ""; head?.text = slide.optString("heading"); head?.visibility = if (slide.optString("heading").isEmpty()) View.GONE else View.VISIBLE
        n.text = t.ifEmpty { L("이 슬라이드에는 대본이 없어요", "No notes on this slide") }; n.setTextColor(if (t.isEmpty()) dim else fg)
        bar?.scaleX = if (c > 0) i.toFloat() / c else 0f
        val rest = listOf(slide.optString("nextHeading"), slide.optString("nextNotes")).filter { it.isNotEmpty() }.joinToString(" · ").replace('\n', ' ')
        next?.text = if (i < c) L("다음  $rest", "Next  $rest") else L("마지막 슬라이드예요", "Last slide"); next?.visibility = if (c > 0) View.VISIBLE else View.GONE
        val k = slide.optString("title") + i; if (k != pageKey) { pageKey = k; scroll?.scrollTo(0, 0) }
    }
    private val clock = object : Runnable {
        override fun run() {
            val s = (if (slide.optBoolean("live")) slide.optDouble("elapsed", 0.0) + (SystemClock.elapsedRealtime() - slideAt) / 1000.0 else 0.0).toLong()
            time?.text = if (s >= 3600) "%d:%02d:%02d".format(s / 3600, s / 60 % 60, s % 60) else "%02d:%02d".format(s / 60, s % 60)
            if (state != MacLink.State.ON) { cover(); if (hero != null && away != isAway) home() }
            root.postDelayed(this, 250)
        }
    }
    private fun signal() {
        val d = dot ?: return
        d.text = if (ping < 0) "" else "●  ${ping}ms"; d.setTextColor(if (ping < 80) 0xFF43B86A.toInt() else if (ping < 200) 0xFFE0A030.toInt() else 0xFFE5604D.toInt())
        d.visibility = if (ping < 0 || (mode == "screen" && !toolsOpen && ping < 200)) View.GONE else View.VISIBLE
    }

    // ---- 안내 화면 ----
    private var coverKey = ""
    private fun cover() {
        val box = coverBox ?: return
        val shown = SystemClock.elapsedRealtime() - lostAt > 1500
        val st = slide.optString("status")
        val key = when {
            state == MacLink.State.NEW || state == MacLink.State.OFF -> "lost"
            state == MacLink.State.SEARCHING -> if (shown) "lost" else coverKey
            mode == "pad" -> ""
            mode == "screen" -> if (info.optBoolean("display")) "" else if (info.optBoolean("needsPermission")) "perm" else "off"
            st == "ok" || st.isEmpty() -> ""
            st == "off" -> "idle"
            else -> st
        }
        if (key == coverKey && (box.childCount > 0 || key.isEmpty())) { box.visibility = if (key.isEmpty()) View.GONE else View.VISIBLE; return }
        coverKey = key; box.removeAllViews(); box.visibility = if (key.isEmpty()) View.GONE else View.VISIBLE
        val (a, b) = when (key) {
            "" -> return
            "lost" -> L("${macLabel(link.active)} 찾는 중", "Looking for ${macLabel(link.active)}") to L("맥이 켜지면 저절로 이어져요", "It connects by itself when your Mac is on")
            "idle" -> L("발표 대본이 꺼져 있어요", "The script is off") to L("켜면 맥의 발표 대본이 여기에 나와요", "Turn it on to see your presentation script here")
            "off" -> L("보조 모니터가 꺼져 있어요", "The second display is off") to L("켜면 이 화면이 맥의 두 번째 모니터가 돼요", "Turn it on to use this phone as a second screen")
            "perm" -> L("맥에서 허용이 필요해요", "Permission needed on your Mac") to L("맥의 BAEKCo → [발표] → [보조 모니터] 안내를 따라 주세요", "Follow the steps in BAEKCo → Present → Second display")
            "none" -> L("발표 파일을 기다리고 있어요", "Waiting for a presentation") to L("맥에서 발표 파일을 열거나 대본을 넣어 주세요", "Open a presentation or type a script on your Mac")
            "denied" -> L("맥에서 허용이 필요해요", "Permission needed on your Mac") to L("시스템 설정 → 개인정보 보호 및 보안 → 자동화 → BAEKCo", "System Settings → Privacy & Security → Automation → BAEKCo")
            "off_" -> "" to ""
            else -> L("PowerPoint를 열어 주세요", "Open PowerPoint") to L("맥에서 발표 파일을 열면 대본이 바로 나와요", "The script appears when you open a presentation on your Mac")
        }
        if (!(wide && mode != "script")) box.addView(TigerView(this).apply { mood = if (key == "lost") TigerView.Mood.SEARCHING else TigerView.Mood.AWAKE }, lp(112, 112, b = 18))
        box.addView(text(a, 22f, fg, true).apply { gravity = Gravity.CENTER }, lp(WRAP, WRAP))
        box.addView(text(b, 16f, dim).apply { gravity = Gravity.CENTER; setLineSpacing(0f, 1.3f); maxWidth = 420.dp() }, lp(WRAP, WRAP, t = 10))
        if (key == "off") box.addView(button(L("보조 모니터 켜기", "Turn on"), 17f, fg, bg) { link.cmd("display:on") }, lp(220, 54, t = 22))
        if (key == "idle") box.addView(button(L("발표 대본 켜기", "Turn on"), 17f, fg, bg) { link.cmd("script:on") }, lp(220, 54, t = 22))
        if (key == "lost" && mode != "pad") box.addView(button(L("홈에서 맥 고르기", "Choose a Mac"), 16f, card, fg) { go("home") }, lp(200, 50, t = 22))
    }

    // ---- 홈: 어느 맥과 이어져 있는지 한눈에 ----
    private var hero: FrameLayout? = null; private var tiger: TigerView? = null; private var toggle: Toggle? = null
    private var stat: TextView? = null; private var big: TextView? = null; private var road: TextView? = null
    private var tiles: LinearLayout? = null; private var list: LinearLayout? = null
    private var heroBack: GradientDrawable? = null; private var heroAt = 0; private var heroGlide: Glide? = null
    private var asking: String? = null; private var askFor: Found? = null; private var refused = false; private var scanning = false; private var away = false; private var opened: Mac? = null
    private val isAway get() = state == MacLink.State.SEARCHING && SystemClock.elapsedRealtime() - lostAt > 7000
    private fun macLabel(m: Mac?) = m?.name?.ifEmpty { null } ?: L("내 맥", "My Mac")
    private fun roadName(): String {
        val h = link.via; val p = h.split(".").mapNotNull { it.toIntOrNull() }
        return when {
            h.startsWith("127.") -> if (registerReceiver(null, android.content.IntentFilter(Intent.ACTION_BATTERY_CHANGED))?.getIntExtra("plugged", 0) == 2) "USB" else "Wi-Fi"
            p.size == 4 && p[0] == 100 && p[1] in 64..127 -> "Tailscale"
            else -> "Wi-Fi"
        }
    }
    private fun buildHome() {
        val w = minOf(resources.displayMetrics.widthPixels - insets[0] - insets[2] - 40.dp(), 480.dp())
        toggle = Toggle(this, 0xFF34A853.toInt(), if (light) 0xFFD5D5DA.toInt() else 0xFF3A3A42.toInt(), Color.WHITE).apply {
            on = !link.off; isClickable = true
            setOnClickListener { it.performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY); asking = null; refused = false; lostAt = SystemClock.elapsedRealtime(); link.off = !link.off; home() }
        }
        val top = row(text("BAEKCo", 26f, fg, true) to lp(WRAP, WRAP), View(this) to lp(0, 1, 1f),
            icon(R.drawable.ic_sun, L("밝게 어둡게", "Light or dark")) { prefs.edit().putBoolean("light", !light).apply(); build() } to lp(44, 44, r = 12), toggle!! to lp(54, 32))
        heroAt = card; heroBack = shape(card, 24)
        tiger = TigerView(this).apply { setOnClickListener { it.performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY); blink() } }
        stat = text("", 14f, dim, true); big = text("", 27f, fg, true).apply { maxLines = 3; ellipsize = TextUtils.TruncateAt.END; setLineSpacing(0f, 1.08f); letterSpacing = -.02f }; road = text("", 14f, dim).apply { setLineSpacing(0f, 1.25f); fontFeatureSettings = "tnum" }
        hero = FrameLayout(this).apply {
            background = heroBack
            addView(tiger, FrameLayout.LayoutParams(126.dp(), 126.dp(), Gravity.END or Gravity.BOTTOM).apply { marginEnd = 12.dp(); bottomMargin = 10.dp() })
            addView(row(stat!! to lp(WRAP, WRAP), big!! to lp(MATCH, WRAP, t = 12), View(context) to lp(1, 0, 1f), road!! to lp(MATCH, WRAP), vertical = true).apply { setPadding(22.dp(), 22.dp(), 0, 20.dp()) }, FrameLayout.LayoutParams(w - 142.dp(), MATCH))
        }
        tiles = LinearLayout(this); list = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        val page = row(top to lp(MATCH, WRAP), hero!! to LinearLayout.LayoutParams(w, maxOf((w / 1.586f).toInt(), 200.dp())).apply { topMargin = 18.dp() },
            tiles!! to lp(MATCH, WRAP, t = 12), list!! to lp(MATCH, WRAP, t = 30), vertical = true)
        root.addView(ScrollView(this).apply {
            isVerticalScrollBarEnabled = false; isFillViewport = true; clipToPadding = false; setPadding(insets[0], insets[1] + 14.dp(), insets[2], insets[3] + 20.dp())
            addView(FrameLayout(context).apply { addView(page, FrameLayout.LayoutParams(w, WRAP, Gravity.CENTER_HORIZONTAL)) })
        }, FrameLayout.LayoutParams(MATCH, MATCH))
    }
    /** 카드 색이 스르르 바뀐다 */
    private fun heroColor(to: Int) {
        if (to == heroAt) return; val a = heroAt; heroAt = to; heroGlide?.cancel(); val b = heroBack ?: return
        heroGlide = Glide(hero!!, 320, { q -> b.setColor(android.animation.ArgbEvaluator().evaluate(q, a, to) as Int) })
    }
    private fun home() {
        if (hero == null) return
        val on = state == MacLink.State.ON; val m = link.active; away = isAway
        val ink = if (on) bg else fg; val soft = if (on) (if (light) 0xFFB4B4BA.toInt() else 0xFF5A5A62.toInt()) else dim
        heroColor(if (on) fg else card)
        toggle?.apply { this.on = !link.off; contentDescription = L("맥과 연결", "Connection") + ", " + if (!link.off) L("켜짐", "On") else L("꺼짐", "Off") }
        tiger?.apply { outline = on && !light; mood = if (on) TigerView.Mood.AWAKE else if (asking != null || state == MacLink.State.SEARCHING) TigerView.Mood.SEARCHING else TigerView.Mood.ASLEEP }
        val (a, b, c) = when {
            asking != null -> Triple(L("맥에서 [허용]을 누르세요", "Tap Allow on your Mac"), asking!!, L("맥에 같은 숫자가 보여야 해요", "Your Mac should show this number"))
            refused -> Triple(L("연결하지 못했어요", "Not connected"), L("맥에서 허용하지 않았어요", "Your Mac did not allow it"), L("1분 뒤에 다시 눌러 주세요", "Try again in a minute"))
            on -> Triple(L("연결됨", "Connected"), macLabel(m), "")
            link.off -> Triple(L("꺼짐", "Off"), L("쉬는 중", "Resting"), L("위의 스위치를 켜면 이어져요", "Turn on the switch to connect"))
            m != null -> Triple(L("찾는 중", "Searching"), macLabel(m), if (away) L("맥에서 BAEKCo를 열어 주세요. 밖이라면 Tailscale을 켜 주세요", "Open BAEKCo on your Mac. Away from home, turn on Tailscale") else L("맥이 켜지면 저절로 이어져요", "It connects by itself when your Mac is on"))
            link.near.isEmpty() -> Triple(L("연결 안 됨", "Not connected"), L("맥에서 BAEKCo를 열어 주세요", "Open BAEKCo on your Mac"), L("같은 Wi-Fi면 아래에 나와요", "It appears below on the same Wi-Fi"))
            else -> Triple(L("연결 안 됨", "Not connected"), L("아래에서 맥을 고르세요", "Choose your Mac below"), "")
        }
        val s = android.text.SpannableString(if (on && asking == null) "●  $a" else a); if (on && asking == null) s.setSpan(android.text.style.ForegroundColorSpan(0xFF34A853.toInt()), 0, 1, 0)
        stat?.text = s; stat?.setTextColor(if (on) ink else dim)
        big?.text = b; big?.setTextColor(ink); big?.textSize = if (asking != null) 46f else if (b.length > 22) 22f else 27f
        road?.setTextColor(soft); road?.text = c; if (on && asking == null) homePing()
        // 할 수 있는 일
        tiles?.apply {
            removeAllViews(); val n = slide.optInt("count")
            fun tile(res: Int, name: String, sub: String, to: String, first: Boolean = false) = addView(LinearLayout(context).apply {
                orientation = LinearLayout.VERTICAL; background = press(card, 20); setPadding(16.dp(), 16.dp(), 8.dp(), 14.dp()); contentDescription = "$name, $sub"
                addView(ImageView(context).apply { setImageResource(res); setColorFilter(fg) }, lp(26, 26)); addView(View(context), lp(1, 0, 1f))
                addView(text(name, 17f, fg, true), lp(WRAP, WRAP)); addView(text(sub, 12.5f, dim).apply { maxLines = 1; ellipsize = TextUtils.TruncateAt.END }, lp(WRAP, WRAP, t = 5))
                isEnabled = on; alpha = if (on) 1f else .4f; if (on) setOnClickListener { it.performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY); go(to) }
            }, lp(0, 116, 1f, l = if (first) 0 else 8))
            val yes = L("켜짐", "On"); val no = L("꺼짐", "Off")
            tile(R.drawable.ic_script, L("대본", "Script"), if (!on) "–" else if (!info.optBoolean("script")) no else if (n > 0) "${slide.optInt("index")} / $n" else yes, "script", true)
            tile(R.drawable.ic_display, L("화면", "Display"), if (!on) "–" else if (info.optBoolean("display")) yes else no, "screen")
            tile(R.drawable.ic_yoke, L("요크", "Yoke"), if (!on) "–" else L("조이스틱", "Controller"), "pad")
        }
        // 맥 목록
        list?.apply {
            removeAllViews(); if (link.off) return@apply
            addView(row(text(L("맥", "Macs"), 19f, fg, true) to lp(0, WRAP, 1f), text(if (scanning) L("찾는 중", "Searching") else L("다시 찾기", "Search again"), 14f, if (scanning) dim else blue, true).apply {
                gravity = Gravity.CENTER; setPadding(12.dp(), 0, 4.dp(), 0); setOnClickListener { if (!scanning) { scanning = true; refused = false; home(); link.search { scanning = false; home() } } } } to lp(WRAP, 44)), lp(MATCH, WRAP, b = 4))
            fun line(name: String, sub: String, dot: Int, act: String, more: (() -> Unit)?, tap: (() -> Unit)?) = addView(LinearLayout(context).apply {
                gravity = Gravity.CENTER_VERTICAL; background = press(card, 18); setPadding(18.dp(), 0, 6.dp(), 0); contentDescription = "$name, $sub"
                addView(View(context).apply { background = shape(dot, 5) }, lp(9, 9, r = 14))
                addView(row(text(name, 16f, fg, true).apply { maxLines = 1; ellipsize = TextUtils.TruncateAt.END } to lp(WRAP, WRAP), text(sub, 13f, dim).apply { maxLines = 1; ellipsize = TextUtils.TruncateAt.END } to lp(WRAP, WRAP, t = 5), vertical = true), lp(0, WRAP, 1f))
                if (act.isNotEmpty()) addView(text(act, 14f, blue, true), lp(WRAP, WRAP, l = 8, r = if (more == null) 12 else 2))
                if (more != null) addView(ImageView(context).apply { setImageResource(R.drawable.ic_more); setColorFilter(dim); scaleType = ImageView.ScaleType.CENTER; contentDescription = L("$name 더 보기", "More for $name"); setOnClickListener { more() } }, lp(44, 48))
                if (tap != null) setOnClickListener { it.performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY); tap() }
            }, lp(MATCH, 70, t = 8))
            val green = 0xFF34A853.toInt(); val gray = if (light) 0xFFC4C4CA.toInt() else 0xFF4A4A52.toInt()
            link.macs.sortedByDescending { it === m }.forEach { x ->
                val here = x === m && on; val seen = link.near.values.any { it.tag == x.tag }
                line(macLabel(x), if (here) L("연결됨", "Connected") else if (x === m) L("찾는 중", "Searching") else if (seen) L("가까이에 있어요", "Nearby") else L("지금은 안 보여요", "Not in sight"), if (here || seen) green else gray,
                    if (x === m) "" else L("연결", "Connect"), { opened = if (opened === x) null else x; home() }, if (x === m) null else ({ change { link.use(x) } }))
                if (opened === x) addView(row(text(L("이 폰에서 이 맥을 지울까요?", "Remove this Mac from the phone?"), 14f, dim) to lp(0, WRAP, 1f, l = 6),
                    button(L("취소", "Cancel"), 14f, card, fg) { opened = null; home() } to lp(68, 44), button(L("지우기", "Remove"), 14f, 0xFFE5484D.toInt(), Color.WHITE) { opened = null; if (x === m) change { link.forget(x) } else link.forget(x); home() } to lp(76, 44, l = 8)), lp(MATCH, WRAP, t = 8, b = 4))
            }
            link.near.values.filter { link.known(it) == null }.forEach { f -> line(f.name, L("처음 보는 맥", "New Mac"), green, if (asking != null && askFor?.tag == f.tag) L("취소", "Cancel") else L("연결", "Connect"), null) { if (asking != null) { val again = askFor?.tag != f.tag; asking = null; if (again) ask(f) else home() } else ask(f) } }
            if (childCount == 1) addView(text(L("맥에서 BAEKCo를 열면 여기에 나와요", "Open BAEKCo on your Mac and it appears here"), 15f, dim), lp(MATCH, WRAP, t = 8))
        }
    }
    private fun homePing() { road?.text = roadName() + if (ping >= 0) "  ·  $ping ms" else "" }
    /** 다른 맥으로 바꾸기: 앞 맥의 내용은 비운다 */
    private fun change(f: () -> Unit) { slide = JSONObject(); info = JSONObject(); ping = -1; refused = false; asking = null; lostAt = SystemClock.elapsedRealtime(); f(); home() }
    override fun onNear() = home()
    private fun ask(f: Found) {
        val code = "%04d".format(java.security.SecureRandom().nextInt(10000)); asking = code; askFor = f; refused = false; home()
        link.ask(f, phoneName, code, { asking == code }) { ok -> if (asking == code) { asking = null; refused = !ok; home() } }
    }
}
