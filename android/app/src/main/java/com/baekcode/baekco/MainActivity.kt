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
/** 한글 자판에서 친 단축키: ㅊ → c */
private fun latin(c: Char) = "ㅂㅈㄷㄱㅅㅛㅕㅑㅐㅔㅁㄴㅇㄹㅎㅗㅓㅏㅣㅋㅌㅊㅍㅠㅜㅡ".indexOf(c).let { if (it < 0) c.lowercaseChar() else "qwertyuiopasdfghjklzxcvbnm"[it] }
/** 맥 자판의 키 번호 (단축키용) */
private val MAC_KEYS = "asdfhgzxcv".withIndex().associate { it.value to it.index } + mapOf('b' to 11, 'q' to 12, 'w' to 13, 'e' to 14, 'r' to 15, 'y' to 16, 't' to 17, '1' to 18, '2' to 19, '3' to 20, '4' to 21, '6' to 22, '5' to 23, '=' to 24, '9' to 25, '7' to 26, '-' to 27, '8' to 28, '0' to 29, ']' to 30, 'o' to 31, 'u' to 32, '[' to 33, 'i' to 34, 'p' to 35, 'l' to 37, 'j' to 38, 'k' to 40, ';' to 41, ',' to 43, '/' to 44, 'n' to 45, 'm' to 46, '.' to 47, ' ' to 49)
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
    private var insets = intArrayOf(0, 0, 0, 0); private var ime = 0

    // ---- 모양 ----
    private val light get() = (mode == "script" || flat) && prefs.getBoolean("light", false)
    private val flat get() = mode == "home" || mode == "net" || mode == "servers"      // 세로 목록 화면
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
    // 버튼 규칙: 파란 버튼 = 앞으로 나아가는 일 하나, 테두리 버튼 = 취소나 곁가지, 빨간 버튼 = 지우기. 고른 것은 회색 칸, 켜고 끄기는 스위치
    private val go get() = 0xFF2F6FED.toInt(); private val red get() = 0xFFD93A34.toInt(); private val chosen get() = if (light) 0xFFFFFFFF.toInt() else 0xFF3A3A43.toInt()
    private fun button(s: String, sp: Float, back: Int, ink: Int, tap: () -> Unit) = text(s, sp, ink, true).apply {
        gravity = Gravity.CENTER; isClickable = true; maxLines = 1; val main = back == fg; val warn = back == red
        background = if (main) press(go, 14, Color.WHITE) else if (warn) press(red, 14, Color.WHITE) else RippleDrawable(ColorStateList.valueOf(fg and 0xFFFFFF or 0x33000000), GradientDrawable().apply { setColor(0); cornerRadius = 14.dp().toFloat(); setStroke((1.5f * resources.displayMetrics.density).toInt(), if (light) 0xFFC9C9CF.toInt() else 0xFF47474F.toInt()) }, shape(Color.WHITE, 14))
        setTextColor(if (main || warn) Color.WHITE else fg); setPadding(12.dp(), 0, 12.dp(), 0)
        setOnClickListener { it.performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY); tap() }
    }
    private fun yes(s: String, tap: () -> Unit) = button(s, 16f, fg, bg, tap)
    private fun no(s: String, tap: () -> Unit) = button(s, 16f, card, fg, tap)
    private fun warn(s: String, tap: () -> Unit) = button(s, 16f, red, Color.WHITE, tap)
    private fun switch(now: Boolean, label: String, flip: () -> Unit) = Toggle(this, 0xFF34A853.toInt(), if (light) 0xFFD5D5DA.toInt() else 0xFF45454E.toInt(), Color.WHITE).apply {
        on = now; isClickable = true; contentDescription = label + ", " + if (now) L("켜짐", "On") else L("꺼짐", "Off"); setOnClickListener { it.performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY); on = !on; flip() } }
    /** 여러 개 중 하나 고르기 */
    private fun segment(items: List<Pair<String, Boolean>>, h: Int = 42, sp: Float = 14f, pick: (Int) -> Unit) = LinearLayout(this).apply {
        background = shape(card, 14); setPadding(3.dp(), 3.dp(), 3.dp(), 3.dp())
        items.forEachIndexed { i, (s, on) -> addView(text(s, sp, if (on) fg else dim, true).apply { gravity = Gravity.CENTER; maxLines = 1; background = press(if (on) chosen else 0, 11); isSelected = on; contentDescription = s + if (on) L(", 고름", ", selected") else ""; setOnClickListener { it.performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY); pick(i) } }, lp(0, h - 6, 1f)) }
    }
    // ---- 아래에서 올라오는 창: 왼쪽은 늘 [취소], 오른쪽은 하려는 일 ----
    private var dialog: View? = null
    private fun closeDialog() { dialog?.let { root.removeView(it); (getSystemService(INPUT_METHOD_SERVICE) as android.view.inputmethod.InputMethodManager).hideSoftInputFromWindow(it.windowToken, 0) }; dialog = null }
    private fun ask(title: String, sub: String, act: String, danger: Boolean = false, field: String? = null, hintText: String = "", done: (String) -> Unit) {
        closeDialog(); val edit = field?.let { EditText(this).apply { setText(it); setSelection(it.length); hint = hintText; textSize = 17f; setTextColor(fg); setHintTextColor(dim); isSingleLine = true; background = shape(if (light) 0xFFF1F1F3.toInt() else 0xFF0B0B0D.toInt(), 12); setPadding(14.dp(), 0, 14.dp(), 0); imeOptions = android.view.inputmethod.EditorInfo.IME_ACTION_DONE } }
        fun end() { val v = edit?.text?.toString()?.trim() ?: ""; closeDialog(); done(v) }
        edit?.setOnEditorActionListener { _, _, _ -> end(); true }
        val box = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; background = shape(if (light) Color.WHITE else 0xFF232329.toInt(), 24); setPadding(22.dp(), 24.dp(), 22.dp(), 20.dp()); isClickable = true
            addView(text(title, 20f, fg, true).apply { setLineSpacing(0f, 1.15f) }, lp(MATCH, WRAP)); if (sub.isNotEmpty()) addView(text(sub, 15f, dim).apply { setLineSpacing(0f, 1.3f) }, lp(MATCH, WRAP, t = 8)); if (edit != null) addView(edit, lp(MATCH, 52, t = 16))
            addView(row(no(L("취소", "Cancel")) { closeDialog() } to lp(0, 52, 1f), (if (danger) warn(act) { end() } else yes(act) { end() }) to lp(0, 52, 1f, l = 10)), lp(MATCH, WRAP, t = 20)) }
        val w = minOf(resources.displayMetrics.widthPixels - 24.dp(), 460.dp())
        dialog = FrameLayout(this).apply { setBackgroundColor(0x99000000.toInt()); setOnClickListener { closeDialog() }; addView(box, FrameLayout.LayoutParams(w, WRAP, (if (edit != null) Gravity.TOP else Gravity.BOTTOM) or Gravity.CENTER_HORIZONTAL).apply { topMargin = insets[1] + 90.dp(); bottomMargin = insets[3] + 14.dp() }) }
        root.addView(dialog, FrameLayout.LayoutParams(MATCH, MATCH)); edit?.requestFocus(); edit?.postDelayed({ (getSystemService(INPUT_METHOD_SERVICE) as android.view.inputmethod.InputMethodManager).showSoftInput(edit, 0) }, 120)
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
        mode = if (link.paired && !link.off && System.currentTimeMillis() - prefs.getLong("modeAt", 0) < 1_800_000) prefs.getString("mode", "home")!!.let { if (it == "track") "screen" else if (it == "server") "servers" else it } else "home"; language()
        root = FrameLayout(this); setContentView(root)
        root.setOnApplyWindowInsetsListener { _, w ->
            val n = if (Build.VERSION.SDK_INT >= 30) w.getInsets(WindowInsets.Type.systemBars() or WindowInsets.Type.displayCutout()).let { intArrayOf(it.left, it.top, it.right, it.bottom) }
            else @Suppress("DEPRECATION") intArrayOf(w.systemWindowInsetLeft, w.systemWindowInsetTop, w.systemWindowInsetRight, w.systemWindowInsetBottom)
            ime = if (Build.VERSION.SDK_INT >= 30) w.getInsets(WindowInsets.Type.ime()).bottom else 0
            if (!n.contentEquals(insets)) { insets = n; if (mode != "server") build() }; padServer(); padKeys()
            w
        }
        intent?.data?.let { if (cloud.back(it)) { mode = "servers"; intent = Intent() } }
        take(intent); orient(); build(); root.post(clock)
    }
    override fun onNewIntent(i: Intent) { super.onNewIntent(i); i.data?.let { if (cloud.back(it)) { go("servers"); return } }; if (take(i)) { orient(); build(); quiet(mode == "pad") } }
    /** 맥이 보낸 연결 정보 */
    private fun take(i: Intent?): Boolean {
        val k = i?.getStringExtra("k") ?: return false
        i.getStringExtra("mode")?.let { mode = if (it == "track") "screen" else if (it == "screen" || it == "pad" || it == "home" || it == "servers" || it == "net") it else "script"; link.browsing = mode == "home"; prefs.edit().putString("mode", mode).apply() }
        link.pair(k, i.getStringExtra("hosts") ?: ""); i.removeExtra("k"); return true
    }
    override fun onStart() { super.onStart(); registerReceiver(netWatch, android.content.IntentFilter(Hotspot.CHANGED)); getSystemService(android.net.ConnectivityManager::class.java).registerDefaultNetworkCallback(lines); lostAt = SystemClock.elapsedRealtime(); link.browsing = mode == "home"; link.start(); quiet(mode == "pad"); if (padMenu != null) showPadMenu(true) }
    override fun onStop() { super.onStop(); runCatching { unregisterReceiver(netWatch) }; runCatching { getSystemService(android.net.ConnectivityManager::class.java).unregisterNetworkCallback(lines) }; prefs.edit().putLong("modeAt", System.currentTimeMillis()).apply(); pad?.release(); leavePad(); quiet(false); link.postStop() }
    override fun onPause() { super.onPause(); pad?.release(); track?.cancel() }
    override fun onDestroy() { super.onDestroy(); closeServer(); ssh.dropAll(); screen?.destroy(); root.removeCallbacks(clock) }
    override fun onConfigurationChanged(c: Configuration) { super.onConfigurationChanged(c); if (mode != "server") build() }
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
    private fun go(m: String) { if (mode == "pad" && m != "pad") leavePad(); if (m != "screen") { link.wantScreen(0); if (lit) { lit = false; link.cmd("display:off") } }; closeDialog(); mode = m; link.browsing = m == "home"; quiet(m == "pad"); prefs.edit().putString("mode", m).apply(); orient(); build() }
    private val isWideWanted get() = mode == "pad" || !flat && prefs.getBoolean("wide_$mode", false)
    private fun orient() { requestedOrientation = if (mode == "server") ActivityInfo.SCREEN_ORIENTATION_FULL_USER else if (isWideWanted) ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE else ActivityInfo.SCREEN_ORIENTATION_PORTRAIT }
    private fun rotate() { prefs.edit().putBoolean("wide_$mode", !wide).apply(); orient() }

    // ---- 맥에서 온 소식 ----
    override fun onState(s: MacLink.State) {
        if (state == MacLink.State.ON && s != state) lostAt = SystemClock.elapsedRealtime()
        state = s; if (s != MacLink.State.ON) ping = -1
        if (s == MacLink.State.ON) { asking = null; refused = false; hint?.visibility = View.GONE; joinPad() }
        cover(); signal(); padLine(); home(); trackLine(); net(); if (s == MacLink.State.ON && (mode == "servers" || boxes().isNotEmpty())) link.servers("list", PhoneKey.line, phoneName); serversPage()
    }
    override fun onSlide(j: JSONObject) { slide = j; slideAt = SystemClock.elapsedRealtime(); fill(); cover(); home() }
    override fun onInfo(j: JSONObject) {
        info = j; if (j.has("lang") && j.optString("lang") != prefs.getString("lang", "")) { prefs.edit().putString("lang", j.optString("lang")).apply(); language(); build() }
        macName?.text = link.active?.name ?: ""; cover(); home(); pickScreen(); net()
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
            "screen" -> { if (mode == "screen") { trackId = j.optInt("id"); remember(); link.wantScreen(trackId); pills() }; return }
            "servers" -> { tookServers(j); return }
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
            switch(on, title, flip) to lp(52, 31, l = 14)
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
            gravity = Gravity.CENTER_VERTICAL; val on = k == pick; background = press(if (on) chosen else card, 16); setPadding(16.dp(), 0, 8.dp(), 0); isSelected = on; contentDescription = title
            addView(row(text(title, 15f, fg, true) to lp(WRAP, WRAP), text(sub, 12.5f, if (on) 0xFFC4C4CA.toInt() else dim) to lp(WRAP, WRAP, t = 5), vertical = true), lp(0, WRAP, 1f))
            more.forEach { addView(it, lp(44, 48)) }; setOnClickListener { showQuiet(k, h) }
        }
        fun step(s: String, say: String, d: Int) = text(s, 24f, fg, true).apply { gravity = Gravity.CENTER; contentDescription = say; setOnClickListener { showQuiet("time", (h + d).coerceIn(1, 12)) } }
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
    private var coverBox: LinearLayout? = null; private var screen: ScreenView? = null; private var tools: List<View>? = null; private var handle: View? = null
    private var hint: TextView? = null; private var macName: TextView? = null

    private fun build() {
        hero = null; macName = null; notes = null; head = null; num = null; time = null; next = null; bar = null; scroll = null; dot = null; tools = null; handle = null; hint = null; pad?.release(); pad = null; padMenu = null; track = null; pillBox = null; netBox = null; link.cursor = null
        serverList = null; dialog = null; typeBar = null; (web?.parent as? ViewGroup)?.removeView(web)
        root.removeAllViews(); screen?.destroy(); screen = null
        root.setBackgroundColor(if (mode == "script" || flat) bg else if (mode == "screen" || mode == "server") 0xFF0B0B0D.toInt() else Color.BLACK)
        when (mode) { "server" -> { buildServer(); coverBox = null; return }; "servers" -> { buildServers(); coverBox = null; return }; "screen" -> buildTrack(); "pad" -> buildPad(); "home" -> { buildHome(); coverBox = null; showLock(); home(); return }; "net" -> { buildNet(); coverBox = null; showLock(); net(); return }; else -> buildScript() }
        coverBox = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; gravity = Gravity.CENTER; setPadding(32.dp(), 80.dp(), 32.dp(), 32.dp()); setBackgroundColor(if (mode == "screen") 0xFF0B0B0D.toInt() else bg); isClickable = true }
        root.addView(coverBox, root.childCount, FrameLayout.LayoutParams(MATCH, MATCH).apply { if (mode == "script") topMargin = insets[1] + 60.dp() })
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

    // ---- 트랙패드 ----
    private var track: TrackView? = null; private var trackId = 0; private var pillBox: LinearLayout? = null; private var trackMenu: View? = null; private var wantPhone = false; private var lit = false      // lit: 트랙패드에서 이 폰 모니터를 켰으니 나갈 때 끈다
    private class Mon(val id: Int, val name: String, val kind: String, val aspect: Float) { val key get() = if (kind == "ext") "ext:$name" else kind }
    private fun mons(): List<Mon> {
        val a = info.optJSONArray("screens") ?: return emptyList()
        return (0 until a.length()).map { a.getJSONObject(it) }.map { j -> Mon(j.optInt("id"), j.optString("name"), j.optString("kind"), j.optInt("w", 16).toFloat() / maxOf(1, j.optInt("h", 10))) }
    }
    private fun monLabel(m: Mon) = when (m.kind) { "mac" -> L("맥 화면", "Mac"); "phone" -> L("이 폰", "This phone"); else -> m.name.ifEmpty { L("모니터", "Monitor") } }
    private fun remember() { mons().firstOrNull { it.id == trackId }?.let { prefs.edit().putString("trackKey", it.key).apply() } }
    /** 모니터가 꽂히거나 빠지면 쓰던 것을 다시 찾고, 없으면 맥 화면으로 */
    private fun pickScreen() {
        if (mode != "screen") return
        val l = mons(); val key = if (wantPhone) "phone" else prefs.getString("trackKey", "mac")
        val m = l.firstOrNull { it.id != 0 && it.key == key } ?: if (wantPhone) null else l.firstOrNull { it.id != 0 }
        if (m != null) { if (wantPhone) { wantPhone = false; prefs.edit().putString("trackKey", "phone").apply() }; track?.aspect = m.aspect; if (m.id != trackId) { trackId = m.id; shown = false }; link.wantScreen(trackId) }
        track?.let { if (m != null && it.direct != isDirect()) { build(); return } }      // 모니터가 바뀌어 입력 방식도 달라짐
        pills(); trackLine()
    }
    private fun choose(m: Mon) {
        if (m.id == 0) { val was = isDirect(); wantPhone = true; lit = true; link.cmd("display:on"); if (was != isDirect()) build() else { pills(); trackLine() }; return }
        val was = isDirect(); wantPhone = false; prefs.edit().putString("trackKey", m.key).apply(); if (m.id == trackId) { pills(); trackLine(); return }
        trackId = m.id; shown = false; if (was != isDirect()) { build(); return }; screen?.reset(); track?.aspect = m.aspect; trackLine(); link.wantScreen(m.id); pills()
    }
    private fun trackLine() {
        val v = track ?: return
        v.wait = when {
            state != MacLink.State.ON -> L("맥과 다시 연결하는 중", "Reconnecting to your Mac")
            info.has("capture") && !info.optBoolean("capture") || info.optBoolean("needsPermission") -> L("맥 설정에서 BAEKCo의 화면 기록을 켜면\n화면이 나와요. 커서는 지금도 움직여요", "Allow Screen Recording for BAEKCo\nto see the screen. The cursor works already")
            wantPhone -> L("이 폰을 모니터로 켜는 중", "Turning this phone into a display")
            !shown -> L("맥 화면을 불러오는 중", "Loading the screen")
            else -> ""
        }
        dimPicture()
    }
    private fun dimPicture() { val v = track ?: return; screen?.let { it.alpha = if (v.wait.isEmpty()) v.clear else 0f } }
    private fun pills() {
        val b = pillBox ?: return; b.removeAllViews(); val now = if (wantPhone) null else trackId
        mons().forEachIndexed { i, m ->
            val on = if (now == null) m.kind == "phone" else m.id == now && m.id != 0
            val t = text(monLabel(m), if (wide) 12f else 14f, if (on) fg else dim, true).apply { maxLines = if (wide) 2 else 1; ellipsize = TextUtils.TruncateAt.END; gravity = Gravity.CENTER; maxWidth = 170.dp(); background = press(if (on) chosen else card, 14)
                if (!wide) setPadding(16.dp(), 0, 16.dp(), 0) else setPadding(4.dp(), 0, 4.dp(), 0); isSelected = on; contentDescription = monLabel(m) + if (on) L(", 고름", ", selected") else ""
                setOnClickListener { it.performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY); choose(m) } }
            b.addView(t, if (wide) lp(MATCH, 46, t = if (i == 0) 0 else 6) else lp(WRAP, 44, l = if (i == 0) 0 else 8))
        }
    }
    private fun buildTrack() {
        trackMenu = null; shown = false
        val see = prefs.getBoolean("trackSee", true)
        val v = TrackView(this) { link.move(it) }.apply {
            speed = prefs.getFloat("trackSpeed", 1f); haptic = prefs.getBoolean("haptic", true); left2 = L("왼쪽", "Left"); right2 = L("오른쪽", "Right"); contentDescription = L("트랙패드", "Trackpad")
            tip = L("밀어서 커서 움직이기, 톡 치면 클릭\n두 손가락은 스크롤", "Slide to move, tap to click\nTwo fingers to scroll")
        }
        val stage = FrameLayout(this); track = v
        fun picture(on: Boolean) {
            if (on && screen == null) { val g = ScreenView(this, link, track = true).apply { alpha = 0f; clipToOutline = true
                outlineProvider = object : ViewOutlineProvider() { override fun getOutline(a: View, o: Outline) = o.setRoundRect(0, 0, a.width, a.height, 12.dp().toFloat()) }
                onSize = { track?.aspect = it; shown = true; trackLine() } }
                shown = false; screen = g; stage.addView(g, 0, FrameLayout.LayoutParams(1, 1)); v.screen = g }
        }
        v.onPicture = { dimPicture(); screen?.let { g -> val r = v.picture; root.post { if (screen === g && !r.isEmpty) g.layoutParams = FrameLayout.LayoutParams(r.width().toInt(), r.height().toInt()).apply { leftMargin = r.left.toInt(); topMargin = r.top.toInt() } }
            if (!v.see && v.clear == 0f) root.post { if (screen === g && track === v && !v.see) { v.screen = null; screen = null; stage.removeView(g); g.destroy() } } } }
        picture(see); stage.addView(v, FrameLayout.LayoutParams(MATCH, MATCH)); v.show(see, false)
        val direct = isDirect(); v.direct = direct; screen?.direct = direct; screen?.penOnly = prefs.getBoolean("penOnly", false); screen?.onTouchBlocked = { toast(L("지금은 S펜으로만 쓸 수 있어요", "Only the S Pen works right now")) }
        fun flatIcon(res: Int, label: String, on: Boolean = false, tap: () -> Unit) = icon(res, label, if (on) fg else 0xFFD0D0D4.toInt()) { tap() }.apply { background = press(if (on) chosen else card, 12); isSelected = on }
        val eye = if (direct) flatIcon(R.drawable.ic_undo, L("되돌리기", "Undo")) { link.cmd("undo") } else flatIcon(R.drawable.ic_eye, if (see) L("화면 끄기", "Hide screen") else L("화면 보기", "Show screen"), see) { }
        if (!direct) eye.setOnClickListener { it.performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY); val on = !v.see; prefs.edit().putBoolean("trackSee", on).apply(); picture(on); v.show(on, true); trackLine(); eye.background = press(if (on) chosen else card, 12); eye.contentDescription = if (on) L("화면 끄기", "Hide screen") else L("화면 보기", "Show screen") }
        val more = flatIcon(R.drawable.ic_more, L("더 보기", "More")) { showTrackMenu(true) }; val keys = flatIcon(R.drawable.ic_keyboard, L("키보드", "Keyboard")) { showKeys(typeBar == null) }
        val box = LinearLayout(this).apply { orientation = if (wide) LinearLayout.VERTICAL else LinearLayout.HORIZONTAL }; pillBox = box
        link.cursor = { x, y -> track?.cursor(x, y) }
        val page = if (wide) {
            val rail = row(homeIcon() to lp(MATCH, 42), ScrollView(this).apply { isVerticalScrollBarEnabled = false; isFillViewport = true; addView(FrameLayout(context).apply { addView(box, FrameLayout.LayoutParams(MATCH, WRAP, Gravity.CENTER)) }) } to lp(MATCH, 0, 1f, t = 8, b = 8),
segment(listOf(L("패드", "Pad") to !direct, L("터치", "Touch") to direct), 42, 12f) { setDirect(it == 1) } to lp(MATCH, 40),
                row(eye to lp(0, 42, 1f), more to lp(0, 42, 1f, l = 6)) to lp(MATCH, WRAP, t = 6), row(keys to lp(0, 42, 1f), rotateIcon() to lp(0, 42, 1f, l = 6)) to lp(MATCH, WRAP, t = 6), vertical = true)
            tools = listOf(rail)
            row(rail to lp(88, MATCH, r = 12), stage to lp(0, MATCH, 1f)).apply { setPadding(maxOf(insets[0], 12.dp()), 10.dp(), maxOf(insets[2], 12.dp()), 10.dp()) }
        } else {
            val a = row(homeIcon() to lp(44, 44), text(L("화면", "Screen"), 18f, fg, true) to lp(0, WRAP, 1f, l = 12), eye to lp(44, 44), keys to lp(44, 44, l = 8), rotateIcon() to lp(44, 44, l = 8), more to lp(44, 44, l = 8))
            val b = android.widget.HorizontalScrollView(this).apply { isHorizontalScrollBarEnabled = false; addView(box) }; val c = segment(listOf(L("트랙패드", "Trackpad") to !direct, L("직접 터치", "Direct touch") to direct)) { setDirect(it == 1) }
            tools = listOf(a, b, c)
            row(a to lp(MATCH, WRAP, b = 12), b to lp(MATCH, WRAP, b = 10), c to lp(MATCH, WRAP, b = 12), stage to lp(MATCH, 0, 1f), vertical = true).apply { setPadding(12.dp(), insets[1] + 8.dp(), 12.dp(), maxOf(insets[3], 12.dp()) + 6.dp()) }
        }
        root.addView(page, FrameLayout.LayoutParams(MATCH, MATCH)); addHandle(); pickScreen()
        if (direct && prefs.getInt("tips", 0) < 3) { prefs.edit().putInt("tips", prefs.getInt("tips", 0) + 1).apply(); toast(L("화면을 직접 만지세요. 두 손가락으로 확대하고, S펜도 쓸 수 있어요", "Touch the screen directly. Pinch to zoom, or use the S Pen")) }
        if (!direct && !prefs.getBoolean("trackSeen", false)) { prefs.edit().putBoolean("trackSeen", true).apply(); showTrackMenu(true) }
    }
    /** 이 폰 모니터는 직접 터치, 맥과 외장 모니터는 트랙패드가 처음 값. 모니터 종류마다 고른 것을 기억한다 */
    private fun kind() = if (wantPhone) "phone" else mons().firstOrNull { it.id == trackId && it.id != 0 }?.kind ?: prefs.getString("trackKey", "mac")!!.substringBefore(":")
    private fun isDirect() = prefs.getBoolean("direct_${kind()}", kind() == "phone")
    private fun setDirect(on: Boolean) { prefs.edit().putBoolean("direct_${kind()}", on).apply(); build() }
    // ---- 폰 키보드로 맥에 입력: 치는 대로 바로 들어간다 ----
    private var typeBar: View? = null; private var typeMods = 0
    private fun padKeys() { typeBar?.let { b -> (b.layoutParams as FrameLayout.LayoutParams).apply { bottomMargin = maxOf(ime, insets[3]); leftMargin = insets[0]; rightMargin = insets[2]; b.layoutParams = this } } }
    private fun showKeys(on: Boolean) {
        val im = getSystemService(INPUT_METHOD_SERVICE) as android.view.inputmethod.InputMethodManager
        typeBar?.let { im.hideSoftInputFromWindow(it.windowToken, 0); root.removeView(it) }; typeBar = null; typeMods = 0; if (!on) return
        @Suppress("DEPRECATION") window.setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE)
        var was = ""; var quietly = false; val marks = HashMap<Int, TextView>()
        fun paint() = marks.forEach { (m, v) -> val lit = typeMods and m != 0; v.background = press(if (lit) go else card, 10); v.setTextColor(if (lit) Color.WHITE else fg); v.isSelected = lit }
        fun key(k: Int) { link.type(JSONObject().put("key", k).put("mods", typeMods)); typeMods = 0; paint() }
        val edit = object : EditText(this) {
            override fun onKeyPreIme(k: Int, e: KeyEvent): Boolean { if (k == KeyEvent.KEYCODE_BACK && e.action == KeyEvent.ACTION_UP) { showKeys(false); return true }; return super.onKeyPreIme(k, e) }
        }.apply {
            hint = L("여기에 치면 맥에 바로 들어가요", "Type here, it goes straight to your Mac"); textSize = 16f; setTextColor(fg); setHintTextColor(dim); isSingleLine = true; setPadding(14.dp(), 0, 14.dp(), 0); background = shape(0xFF0B0B0D.toInt(), 12)
            inputType = android.text.InputType.TYPE_CLASS_TEXT or android.text.InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS; imeOptions = android.view.inputmethod.EditorInfo.IME_ACTION_NONE or android.view.inputmethod.EditorInfo.IME_FLAG_NO_EXTRACT_UI or android.view.inputmethod.EditorInfo.IME_FLAG_NO_FULLSCREEN
        }
        fun fresh() { quietly = true; edit.setText(""); quietly = false; was = "" }
        edit.addTextChangedListener(object : android.text.TextWatcher {
            override fun beforeTextChanged(s: CharSequence?, a: Int, b: Int, c: Int) {}
            override fun onTextChanged(s: CharSequence?, a: Int, b: Int, c: Int) {}
            override fun afterTextChanged(s: android.text.Editable) {
                if (quietly) return; val v = s.toString()
                // ⌘ 같은 키를 켜 두었으면 글자 대신 단축키로
                if (typeMods != 0 && v.length == was.length + 1 && v.startsWith(was)) { val k = MAC_KEYS[latin(v.last())]; if (k != null) { quietly = true; s.replace(was.length, v.length, ""); quietly = false; key(k); return } }
                var i = 0; while (i < was.length && i < v.length && was[i] == v[i]) i++; if (i > 0 && i < maxOf(was.length, v.length) && Character.isHighSurrogate((if (i <= v.length) v else was)[i - 1])) i--
                val del = was.codePointCount(i, was.length); val add = v.substring(i); was = v
                if (del > 0 || add.isNotEmpty()) link.type(JSONObject().put("del", del).put("text", add))
            }
        })
        edit.setOnEditorActionListener { _, _, e -> if (e == null || e.action == KeyEvent.ACTION_DOWN) { fresh(); key(36) }; true }
        edit.setOnKeyListener { _, k, e -> if (k == KeyEvent.KEYCODE_DEL && e.action == KeyEvent.ACTION_DOWN && edit.text.isEmpty()) { key(51); true } else false }
        val strip = LinearLayout(this)
        fun cap(s: String, say: String, tap: () -> Unit) = text(s, 14f, fg, true).apply { gravity = Gravity.CENTER; minWidth = 46.dp(); setPadding(12.dp(), 0, 12.dp(), 0); background = press(card, 10); contentDescription = say; setOnClickListener { it.performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY); tap() } }.also { strip.addView(it, lp(WRAP, 40, l = if (strip.childCount == 0) 0 else 6)) }
        for ((s, say, m) in listOf(Triple("⌘", "Command", 1), Triple("⌃", "Control", 2), Triple("⌥", "Option", 4), Triple("⇧", "Shift", 8))) marks[m] = cap(s, say) { typeMods = typeMods xor m; paint() }
        for ((s, say, k) in listOf(Triple("esc", "Escape", 53), Triple("tab", "Tab", 48), Triple("←", L("왼쪽", "Left"), 123), Triple("↑", L("위", "Up"), 126), Triple("↓", L("아래", "Down"), 125), Triple("→", L("오른쪽", "Right"), 124), Triple("⌫", L("지우기", "Delete"), 51))) cap(s, say) { if (k == 51 && edit.text.isNotEmpty()) edit.text.delete(edit.text.length - 1, edit.text.length) else { fresh(); key(k) } }
        for ((s, say, k) in listOf(Triple(L("복사", "Copy"), L("복사", "Copy"), 8), Triple(L("붙여넣기", "Paste"), L("붙여넣기", "Paste"), 9), Triple(L("실행 취소", "Undo"), L("실행 취소", "Undo"), 6), Triple(L("한/영", "Input"), L("한영 전환", "Switch input language"), 49))) cap(s, say) { fresh(); typeMods = if (k == 49) 2 else 1; key(k) }
        val bar = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setBackgroundColor(0xFF15151A.toInt()); isClickable = true; setPadding(10.dp(), 8.dp(), 10.dp(), 8.dp())
            addView(android.widget.HorizontalScrollView(context).apply { isHorizontalScrollBarEnabled = false; addView(strip) }, lp(MATCH, WRAP))
            addView(row(edit to lp(0, 46, 1f), yes(L("엔터", "Enter")) { fresh(); key(36) } to lp(WRAP, 46, l = 8), no(L("닫기", "Close")) { showKeys(false) } to lp(WRAP, 46, l = 8)), lp(MATCH, WRAP, t = 8)) }
        typeBar = bar; root.addView(bar, FrameLayout.LayoutParams(MATCH, WRAP, Gravity.BOTTOM)); padKeys(); edit.requestFocus(); edit.postDelayed({ im.showSoftInput(edit, 0) }, 120)
    }
    private fun showTrackMenu(on: Boolean) {
        trackMenu?.let { root.removeView(it) }; trackMenu = null; track?.cancel(); if (!on) return
        val sp = prefs.getFloat("trackSpeed", 1f); val w = if (wide) 600 else 350; val direct = isDirect()
        fun tip(a: String, b: String) = row(text(a, 14f, fg, true) to lp(118, WRAP), text(b, 14f, dim).apply { setLineSpacing(0f, 1.2f) } to lp(0, WRAP, 1f))
        val tips = if (direct) listOf(tip(L("톡 / 끌기", "Tap / drag"), L("누르기, 끌기", "Click, drag")), tip(L("길게 누르기", "Press and hold"), L("오른쪽 클릭", "Right-click")), tip(L("두 손가락 밀기", "Two-finger slide"), L("스크롤", "Scroll")), tip(L("두 손가락 벌리기", "Pinch out"), L("크게 보기", "Zoom in")), tip(L("두 손가락 톡", "Two-finger tap"), L("되돌리기", "Undo")), tip("S Pen", L("필압까지 그대로 그리기", "Draw with pressure")))
            else listOf(tip(L("톡", "Tap"), L("클릭, 두 번 치면 더블클릭", "Click, twice for double-click")), tip(L("두 손가락 톡", "Two-finger tap"), L("오른쪽 클릭", "Right-click")), tip(L("톡 치고 바로 끌기", "Tap, then drag"), L("창이나 파일 끌기", "Drag windows and files")),
            tip(L("두 손가락 밀기", "Two-finger slide"), L("스크롤", "Scroll")), tip(L("두 손가락 벌리기", "Pinch out"), L("화면 크게 보기", "Zoom the picture")), tip(L("세 손가락 밀기", "Three-finger slide"), L("위로 모든 창, 옆으로 데스크탑", "Up for all windows, sideways for desktops")))
        val guide = if (wide) row(row(*tips.take(3).map { it to lp(MATCH, WRAP, t = 9) }.toTypedArray(), vertical = true) to lp(0, WRAP, 1f), row(*tips.drop(3).map { it to lp(MATCH, WRAP, t = 9) }.toTypedArray(), vertical = true) to lp(0, WRAP, 1f, l = 16))
            else row(*tips.map { it to lp(MATCH, WRAP, t = 11) }.toTypedArray(), vertical = true)
        fun option(name: String, key: String, def: Boolean, then: (Boolean) -> Unit) = row(text(name, 15f, fg, true) to lp(0, WRAP, 1f), switch(prefs.getBoolean(key, def), name) { val v = !prefs.getBoolean(key, def); prefs.edit().putBoolean(key, v).apply(); then(v) } to lp(52, 31))
        val body = row(text(if (direct) L("직접 터치", "Direct touch") else L("트랙패드", "Trackpad"), 20f, fg, true) to lp(WRAP, WRAP), guide to lp(MATCH, WRAP, t = 6), vertical = true)
        if (!direct) { body.addView(text(L("커서 속도", "Cursor speed"), 14f, dim, true), lp(WRAP, WRAP, t = 20)); val v = listOf(.65f, 1f, 1.5f); body.addView(segment(listOf(L("느리게", "Slow") to (sp == v[0]), L("보통", "Normal") to (sp == v[1]), L("빠르게", "Fast") to (sp == v[2])), 46) { i -> prefs.edit().putFloat("trackSpeed", v[i]).apply(); track?.speed = v[i]; showTrackMenu(true) }, lp(MATCH, WRAP, t = 8)); body.addView(option(L("누를 때 진동", "Vibrate on click"), "haptic", true) { track?.haptic = it }, lp(MATCH, 48, t = 10)) }
        else body.addView(option(L("S펜만 쓰기", "S Pen only"), "penOnly", false) { screen?.penOnly = it }, lp(MATCH, 48, t = 12))
        val a = no(L("넓게 보기", "Full view")) { showTrackMenu(false); showTools(false) }; val b = no(L("화면 잠그기", "Lock screen")) { showTrackMenu(false); lock() }; val c = yes(L("확인", "OK")) { showTrackMenu(false) }
        if (wide) body.addView(row(a to lp(0, 50, 1f), b to lp(0, 50, 1f, l = 10), c to lp(0, 50, 1f, l = 10)), lp(MATCH, WRAP, t = 16)) else { body.addView(row(a to lp(0, 50, 1f), b to lp(0, 50, 1f, l = 10)), lp(MATCH, WRAP, t = 16)); body.addView(c, lp(MATCH, 52, t = 10)) }
        val box = ScrollView(this).apply { setBackgroundColor(0xF50B0B0D.toInt()); isClickable = true; isFillViewport = true; addView(FrameLayout(context).apply { setPadding(0, 16.dp(), 0, 16.dp()); addView(body, FrameLayout.LayoutParams(w.dp(), WRAP, Gravity.CENTER)) }) }
        trackMenu = box; root.addView(box, FrameLayout.LayoutParams(MATCH, MATCH))
    }

    // ---- 서버: 목록 ----
    private val ssh by lazy { Ssh(applicationContext).apply { gate = { link.gate?.let { g -> link.active?.let { Triple(g.first, g.second, it.key) } } } } }
    private var serverList: LinearLayout? = null; private var joining = false; private var joinNote = ""; private var boxCache: List<Box>? = null; private var openBox: String? = null
    private val cloud by lazy { Cloud(applicationContext) { if (cloud0) { syncAll(); serversPage(); home() } }.also { cloud0 = true } }; private var cloud0 = false
    /** 계정의 목록이 먼저, 그다음 맥에서 받은 것과 이 폰에서 더한 것. 같은 서버는 하나로 */
    private fun boxes(): List<Box> = boxCache ?: run {
        val a = if (cloud.on) Box.list(prefs.getString("boxesCloud", "[]")) else emptyList(); val rest = Box.list(prefs.getString("boxes", "[]")) + Box.list(prefs.getString("boxesOwn", "[]")); val gone = prefs.getStringSet("boxesGone", emptySet())!!
        (a.map { x -> val r = rest.firstOrNull { it.key == x.key }; Box(x.id, x.name, x.host, x.user, x.port, (x.keys + (r?.keys ?: emptyList())).distinct(), x.gui || r?.gui == true) } + rest.filter { r -> a.none { it.key == r.key } && !(cloud.on && r.key in gone) }).distinctBy { it.key }.also { boxCache = it }
    }
    private fun fresh(): List<Box> { val old = boxes().associateBy { it.key }; boxCache = null; return boxes().onEach { b -> old[b.key]?.let { b.info = it.info; b.down = it.down; if (b.info?.optBoolean("gui") == true) b.gui = true } } }
    private val deviceId by lazy { PhoneKey.line.let { java.security.MessageDigest.getInstance("SHA-256").digest(it.toByteArray()).take(12).joinToString("") { b -> "%02x".format(b) } } }
    private fun asRow(b: Box, name: String = title(b), gone: Boolean = false) = JSONObject().put("id", b.key).put("name", name.take(80)).put("host", b.host).put("username", b.user).put("port", b.port).put("host_keys", org.json.JSONArray(b.keys)).put("gui", b.gui).put("deleted", gone).put("at", System.currentTimeMillis())
    /** up: 이 폰에서 바꾼 것. 처음이면 이 폰에만 있던 서버도 올린다 */
    private fun syncAll(up: List<JSONObject> = emptyList()) {
        if (!cloud.on) return
        val own = if (prefs.getString("boxesSent", "") == cloud.mail) emptyList() else Box.list(prefs.getString("boxesOwn", "[]")).map { asRow(it) }
        cloud.sync(phoneName, PhoneKey.line, deviceId, own + up) { a ->
            prefs.edit().putString("boxesSent", cloud.mail).apply(); val rows = (0 until a.length()).map { a.getJSONObject(it) }; val live = rows.filter { !it.optBoolean("deleted") }
            val t = org.json.JSONArray(live.map { JSONObject().put("id", "acc:" + it.getString("id")).put("name", it.optString("name")).put("host", it.getString("host")).put("user", it.getString("username")).put("port", it.optInt("port", 22)).put("keys", it.optJSONArray("host_keys") ?: org.json.JSONArray()).put("gui", it.optBoolean("gui")) }).toString()
            val gone = rows.filter { it.optBoolean("deleted") }.map { it.getString("id") }.toSet()
            if (t != prefs.getString("boxesCloud", "") || gone != prefs.getStringSet("boxesGone", emptySet())) { prefs.edit().putString("boxesCloud", t).putStringSet("boxesGone", gone).apply(); fresh(); probeAll() }
            serversPage(); home()
        }
    }
    /** 이름 바꾸기: 로그인했으면 모든 기기에서 바뀐다 */
    private fun rename(b: Box, n: String) { val v = n.trim().take(40).ifEmpty { b.name }
        if (cloud.on) { prefs.edit().remove("nick_${b.key}").apply(); val a = org.json.JSONArray(prefs.getString("boxesCloud", "[]")); for (i in 0 until a.length()) if (a.getJSONObject(i).let { "${it.getString("user")}@${it.getString("host")}:${it.optInt("port", 22)}" } == b.key) a.getJSONObject(i).put("name", v); prefs.edit().putString("boxesCloud", a.toString()).apply(); fresh(); syncAll(listOf(asRow(b, v))) }
        else prefs.edit().putString("nick_${b.key}", if (v == b.name) "" else v).apply(); serversPage(); home() }
    private fun removeBox(b: Box) { ssh.drop(b); prefs.edit().putString("boxesOwn", kept { it.key != b.key }).apply()
        if (cloud.on) { prefs.edit().putStringSet("boxesGone", prefs.getStringSet("boxesGone", emptySet())!! + b.key).putString("boxesCloud", org.json.JSONArray(org.json.JSONArray(prefs.getString("boxesCloud", "[]")).let { a -> (0 until a.length()).map { a.getJSONObject(it) }.filter { it.getString("id") != b.id } }).toString()).apply(); syncAll(listOf(asRow(b, gone = true))) }
        fresh(); serversPage(); home() }
    private fun kept(f: (Box) -> Boolean) = org.json.JSONArray(Box.list(prefs.getString("boxesOwn", "[]")).filter(f).map { it.json() }).toString()
    private fun title(b: Box) = (if (cloud.on && b.id.startsWith("acc:")) "" else prefs.getString("nick_${b.key}", "")!!).ifEmpty { b.name }
    private fun tookServers(j: JSONObject) {
        if (j.optBoolean("refused")) { joining = false; joinNote = if (j.optBoolean("late")) L("맥에서 [허용]을 기다리다 시간이 지났어요. 다시 눌러 주세요", "Timed out waiting for Allow on your Mac. Please try again") else L("맥에서 [취소]를 눌렀어요", "Cancelled on your Mac"); serversPage(); return }
        val known = j.optBoolean("known"); val list = j.optJSONArray("list")?.toString() ?: "[]"
        if (known) { joining = false; joinNote = ""; if (list != prefs.getString("boxes", "")) { prefs.edit().putString("boxes", list).putString("boxesFrom", link.active?.key).apply(); fresh(); probeAll() } }
        else if (!joining && prefs.getString("boxesFrom", "") == link.active?.key) { prefs.edit().remove("boxes").apply(); boxCache = null }
        serversPage(); home()
    }
    private fun probeAll() { if (mode != "servers") return; boxes().forEach { b -> if (!b.busy) { b.busy = true; ssh.probe(b) { i, e -> root.post { b.busy = false; if (i != null) { b.info = i; b.down = null; if (i.optBoolean("gui")) b.gui = true } else b.down = e; serversPage() } } } } }
    private val again = object : Runnable { override fun run() { root.removeCallbacks(this); if (mode == "servers") { syncAll(); probeAll(); root.postDelayed(this, 20_000) } } }
    private fun trouble(e: String) = when (e) { "auth" -> if (cloud.on) L("맥의 BAEKCo → [서버]에서 이 폰을 허용해 주세요. 숫자 ${PhoneKey.code}", "Allow this phone in BAEKCo → Servers on your Mac. Number ${PhoneKey.code}") else L("이 폰이 아직 등록되지 않았어요", "This phone is not registered here"); "host" -> L("서버의 신원이 달라졌어요. 맥에서 먼저 확인해 주세요", "The server's identity changed. Check it on your Mac first"); "desk" -> L("바탕화면을 열지 못했어요", "Could not open the desktop"); else -> L("지금 닿지 않아요. 폰의 Tailscale을 켜거나 맥의 BAEKCo를 켜 주세요", "Not reachable. Turn on Tailscale on this phone, or BAEKCo on your Mac") }
    private fun buildServers() {
        serverList = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        val w = minOf(resources.displayMetrics.widthPixels - insets[0] - insets[2] - 40.dp(), 480.dp())
        root.addView(ScrollView(this).apply { isVerticalScrollBarEnabled = false; clipToPadding = false; setPadding(insets[0], insets[1] + 14.dp(), insets[2], insets[3] + 20.dp())
            addView(FrameLayout(context).apply { addView(serverList, FrameLayout.LayoutParams(w, WRAP, Gravity.CENTER_HORIZONTAL)) }) }, FrameLayout.LayoutParams(MATCH, MATCH))
        serversPage(); again.run(); if (state == MacLink.State.ON) link.servers("list", PhoneKey.line, phoneName)
    }
    private fun serversPage() {
        val b = serverList ?: return; b.removeAllViews(); val on = state == MacLink.State.ON; val l = boxes()
        b.addView(row(homeIcon() to lp(44, 44), text(L("서버", "Servers"), 20f, fg, true) to lp(0, WRAP, 1f, l = 12),
            icon(R.drawable.ic_rotate, L("새로고침", "Refresh"), if (l.any { it.busy }) dim else fg) { syncAll(); probeAll(); serversPage() } to lp(44, 44)), lp(MATCH, WRAP, b = 4))
        b.addView(if (cloud.on) row(text(cloud.name.take(1).uppercase(), 15f, Color.WHITE, true).apply { gravity = Gravity.CENTER; background = shape(go, 17) } to lp(34, 34, r = 12), row(text(cloud.name, 15f, fg, true).apply { maxLines = 1 } to lp(WRAP, WRAP), text(if (cloud.fine == false) L("지금은 동기화하지 못했어요", "Could not sync right now") else L("모든 기기와 동기화돼요", "Synced across your devices"), 13f, dim) to lp(WRAP, WRAP, t = 3), vertical = true) to lp(0, WRAP, 1f),
                text(L("로그아웃", "Sign out"), 14f, dim, true).apply { gravity = Gravity.CENTER; setOnClickListener { ask(L("로그아웃할까요?", "Sign out?"), L("이 폰에서 계정의 서버 목록이 사라져요. 다시 로그인하면 돌아와요", "Your account's servers leave this phone. Sign in again to bring them back"), L("로그아웃", "Sign out")) { cloud.signOut(); fresh(); serversPage(); home() } } } to lp(WRAP, 44, l = 8)).apply { setPadding(6.dp(), 8.dp(), 4.dp(), 4.dp()) }
            else LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; background = shape(card, 20); setPadding(18.dp(), 18.dp(), 18.dp(), 18.dp())
                addView(text(L("구글 계정으로 한 번에", "All your servers, one account"), 18f, fg, true), lp(MATCH, WRAP)); addView(text(when (cloud.note) { "fail" -> L("로그인을 마치지 못했어요. 다시 해 주세요", "Sign-in did not finish. Please try again"); "expired" -> L("로그인이 만료됐어요. 다시 로그인해 주세요", "Your sign-in has expired. Please sign in again"); else -> L("맥에 넣어 둔 서버와 별명이 그대로 나와요", "The servers and nicknames on your Mac appear here") }, 14f, dim).apply { setLineSpacing(0f, 1.3f) }, lp(MATCH, WRAP, t = 6))
                addView(yes(if (cloud.busy) L("확인하는 중", "Checking") else L("Google로 로그인", "Sign in with Google")) { if (!cloud.busy) runCatching { startActivity(cloud.signIn()) } }, lp(MATCH, 50, t = 14)) }, lp(MATCH, WRAP, t = 8, b = 2))
        l.forEach { x ->
            val i = x.info; val gpus = i?.optJSONArray("gpus"); val n = gpus?.length() ?: 0
            fun free(g: JSONObject): Boolean { val lim = maxOf(1500, g.optInt("total") / 20); return lim > g.optInt("mem") && 10 > g.optInt("use") }
            val known = n > 0 && gpus!!.getJSONObject(0).has("use"); val spare = if (known) (0 until n).count { k -> free(gpus!!.getJSONObject(k)) } else 0
            val line = when { x.down != null -> trouble(x.down!!); i == null -> L("확인하는 중", "Checking"); known && n == 1 -> gpus!!.getJSONObject(0).optString("name") + if (spare == 1) L(" · 비어 있음", " · Free") else L(" · 사용 중", " · In use"); known -> L("GPU ${n}장 중 ${spare}장 비어 있음", "$spare of $n GPUs free"); n > 0 -> gpus!!.getJSONObject(0).optString("name") + if (i.optString("note") == "reboot") L(" · 서버를 재부팅하면 사용량이 보여요", " · Usage appears after the server restarts") else ""; else -> L("접속할 수 있어요", "Online") }
            b.addView(LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; background = shape(card, 20); setPadding(18.dp(), 16.dp(), 14.dp(), 16.dp())
                addView(row(View(context).apply { background = shape(if (x.down == null && i != null) 0xFF34A853.toInt() else if (light) 0xFFC4C4CA.toInt() else 0xFF55555E.toInt(), 5) } to lp(9, 9, r = 11), text(title(x), 18f, fg, true).apply { maxLines = 1; ellipsize = TextUtils.TruncateAt.END } to lp(0, WRAP, 1f),
                    ImageView(context).apply { setImageResource(R.drawable.ic_more); setColorFilter(dim); scaleType = ImageView.ScaleType.CENTER; contentDescription = L("${title(x)} 더 보기", "More for ${title(x)}"); setOnClickListener { openBox = if (openBox == x.id) null else x.id; serversPage() } } to lp(44, 40)), lp(MATCH, WRAP))
                addView(text(line, 14f, if (x.down != null) (if (light) 0xFFB25B00.toInt() else 0xFFE8A24A.toInt()) else dim).apply { setLineSpacing(0f, 1.25f) }, lp(MATCH, WRAP, t = 2, r = 8))
                if (known) for (k in 0 until n) { val g = gpus!!.getJSONObject(k); val use = g.optInt("use"); val idle = free(g); val who = g.optJSONArray("who")?.let { a -> (0 until a.length()).joinToString(", ") { a.getString(it) } } ?: ""
                    addView(row((if (n > 1) text("${g.optInt("i", k)}", 13f, dim, true) else View(context)) to lp(if (n > 1) 16 else 0, WRAP), LinearLayout(context).apply { background = shape(if (light) 0xFFDCDCE1.toInt() else 0xFF34343C.toInt(), 3); addView(View(context).apply { background = shape(if (use > 90) 0xFFE0A030.toInt() else go, 3) }, LinearLayout.LayoutParams(0, MATCH, use / 100f)); addView(View(context), LinearLayout.LayoutParams(0, MATCH, 1 - use / 100f)) } to lp(0, 6, 1f),
                        text(if (idle) L("비어 있음", "Free") else "$use%  ${g.optInt("mem") / 1024}/${g.optInt("total") / 1024} GB", 12.5f, if (idle) dim else fg, !idle).apply { gravity = Gravity.END; fontFeatureSettings = "tnum"; maxLines = 1 } to lp(118, WRAP)).apply { contentDescription = "GPU ${g.optInt("i", k)}, " + if (idle) L("비어 있음", "Free") else "$use%" }, lp(MATCH, WRAP, t = 9, r = 4))
                    if (!idle && who.isNotEmpty()) addView(text(who, 12f, dim), lp(WRAP, WRAP, l = if (n > 1) 16 else 0, t = 3)) }
                if (i != null && x.down == null && i.optInt("cpus") > 0) addView(text("CPU ${minOf(100, (i.optDouble("load") / i.optInt("cpus") * 100).toInt())}%" + (if (i.optInt("ram") > 0) L("  ·  메모리 ", "  ·  Memory ") + "${i.optInt("ramUsed") / 1024}/${i.optInt("ram") / 1024} GB" else "") + if (ssh.viaMac(x)) L("  ·  맥을 거쳐 접속", "  ·  Through your Mac") else "", 12.5f, dim).apply { fontFeatureSettings = "tnum"; setLineSpacing(0f, 1.25f) }, lp(MATCH, WRAP, t = 10))
                addView(LinearLayout(context).apply { addView(button(L("터미널", "Terminal"), 16f, fg, bg) { openServer(x, "term") }, lp(0, 50, 1f)); if (x.gui) addView(button(L("바탕화면", "Desktop"), 16f, card, fg) { openServer(x, "desk") }, lp(0, 50, 1f, l = 10)) }, lp(MATCH, WRAP, t = 14, r = 4))
            }, lp(MATCH, WRAP, t = 10))
            if (openBox == x.id) b.addView(row(button(L("이름 바꾸기", "Rename"), 15f, card, fg) { openBox = null; serversPage(); ask(L("이 서버를 뭐라고 부를까요?", "What should we call this server?"), "${x.user}@${x.host}" + if (cloud.on) L("\n로그인한 모든 기기에서 바뀌어요", "\nChanges on every device you are signed in to") else "", L("저장", "Save"), field = title(x), hintText = x.name) { rename(x, it) } } to lp(0, 48, 1f),
                button(L("지우기", "Remove"), 15f, card, fg) { openBox = null; serversPage(); ask(L("‘${title(x)}’을(를) 지울까요?", "Remove “${title(x)}”?"), if (cloud.on) L("로그인한 모든 기기의 목록에서 지워져요. 서버는 그대로예요", "It is removed from the list on all your devices. The server is untouched") else L("이 폰의 목록에서만 지워져요", "It is removed from this phone's list only"), L("지우기", "Remove"), danger = true) { removeBox(x) } }.apply { setTextColor(if (light) red else 0xFFFF6B63.toInt()) } to lp(0, 48, 1f, l = 10)), lp(MATCH, WRAP, t = 8))
        }
        if (l.isEmpty() && !cloud.on || joining) {
            b.addView(LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; background = shape(card, 24); setPadding(22.dp(), 24.dp(), 22.dp(), 22.dp())
                if (joining) { addView(text(L("맥에서 [허용]을 눌러 주세요", "Press Allow on your Mac"), 21f, fg, true), lp(MATCH, WRAP)); addView(text(L("맥에 보이는 숫자와 같은지 확인하세요", "Check that your Mac shows the same number"), 15f, dim), lp(MATCH, WRAP, t = 8)); addView(text(PhoneKey.code.chunked(3).joinToString(" "), 40f, fg, true).apply { gravity = Gravity.CENTER; fontFeatureSettings = "tnum"; letterSpacing = .04f }, lp(MATCH, WRAP, t = 22, b = 22)); addView(no(L("취소", "Cancel")) { joining = false; serversPage() }, lp(MATCH, 52)) }
                else { addView(text(L("랩 서버에 바로 접속하기", "Get into your lab servers"), 21f, fg, true), lp(MATCH, WRAP)); addView(text(L("맥이 아는 서버를 그대로 가져와요. 한 번 등록하면 맥이 꺼져 있어도 이 폰에서 바로 들어갈 수 있어요.", "Brings over the servers your Mac knows. After registering once, this phone connects directly, even when the Mac is off."), 15f, dim).apply { setLineSpacing(0f, 1.3f) }, lp(MATCH, WRAP, t = 10))
                    addView(yes(L("이 폰 등록", "Register this phone")) { if (state == MacLink.State.ON) { joining = true; joinNote = ""; link.servers("join", PhoneKey.line, phoneName); serversPage() } }.apply { isEnabled = on; alpha = if (on) 1f else .4f }, lp(MATCH, 54, t = 22)) }
            }, lp(MATCH, WRAP, t = 10))
            val s = if (!on) L("등록하려면 맥의 BAEKCo와 연결돼 있어야 해요", "Connect to BAEKCo on your Mac to register") else if (!info.has("screens")) L("맥의 BAEKCo를 새 버전으로 바꿔 주세요", "Update BAEKCo on your Mac") else joinNote
            if (s.isNotEmpty()) b.addView(text(s, 14f, dim).apply { gravity = Gravity.CENTER; setLineSpacing(0f, 1.3f) }, lp(MATCH, WRAP, t = 14))
        } else if (on && !cloud.on) b.addView(button(L("맥에서 서버 더 가져오기", "Bring more from your Mac"), 15f, card, fg) { joining = true; link.servers("join", PhoneKey.line, phoneName); serversPage() }, lp(MATCH, 50, t = 16))
        if (!joining) b.addView(button(L("다른 서버 직접 추가", "Add another server"), 15f, card, fg) { addBox() }, lp(MATCH, 50, t = 10))
    }
    private fun saveOwn(b: Box) { prefs.edit().putString("boxesOwn", org.json.JSONArray(Box.list(prefs.getString("boxesOwn", "[]")).filter { it.key != b.key }.plus(b).map { it.json() }).toString()).putStringSet("boxesGone", prefs.getStringSet("boxesGone", emptySet())!! - b.key).apply(); fresh(); syncAll(listOf(asRow(b))) }
    /** 주소와 암호로 추가. 암호는 이 폰의 열쇠를 등록할 때 한 번만 쓰고 남기지 않는다 */
    private fun addBox() {
        closeDialog(); val note = text("", 14f, 0xFFE8A24A.toInt()).apply { setLineSpacing(0f, 1.3f); visibility = View.GONE }
        fun field(h: String, type: Int) = EditText(this).apply { hint = h; textSize = 16f; setTextColor(fg); setHintTextColor(dim); isSingleLine = true; inputType = type; background = shape(if (light) 0xFFF1F1F3.toInt() else 0xFF0B0B0D.toInt(), 12); setPadding(14.dp(), 0, 14.dp(), 0) }
        val plain = android.text.InputType.TYPE_CLASS_TEXT or android.text.InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS
        val name = field(L("이름 (예: 랩실 리눅스 1번)", "Name, e.g. Lab Linux 1"), android.text.InputType.TYPE_CLASS_TEXT); val host = field(L("주소", "Address"), plain or android.text.InputType.TYPE_TEXT_VARIATION_URI); val user = field(L("사용자", "User"), plain); val port = field(L("포트 22", "Port 22"), android.text.InputType.TYPE_CLASS_NUMBER); val pass = field(L("암호", "Password"), plain or android.text.InputType.TYPE_TEXT_VARIATION_PASSWORD)
        lateinit var go: TextView; fun say(s: String) { note.text = s; note.visibility = if (s.isEmpty()) View.GONE else View.VISIBLE; go.isEnabled = true; go.alpha = 1f }
        go = yes(L("추가", "Add")) {
            val h = host.text.toString().trim().substringAfter('@'); val u = user.text.toString().trim().ifEmpty { host.text.toString().trim().substringBefore('@', "") }; val p = port.text.toString().ifEmpty { "22" }.toIntOrNull() ?: 0
            if (h.isEmpty() || u.isEmpty() || p !in 1..65535 || pass.text.isEmpty()) { say(L("주소, 사용자, 암호를 모두 적어 주세요", "Enter the address, user and password")); return@yes }
            say(L("서버를 확인하는 중", "Checking the server")); go.isEnabled = false; go.alpha = .5f; val secret = pass.text.toString()
            fun enroll(k: String) = ssh.enroll(Box("own:$u@$h:$p", name.text.toString().trim().ifEmpty { h }, h, u, p, listOf(k), false), secret) { b, e -> root.post {
                if (b == null) say(if (e == "auth") L("사용자나 암호가 맞지 않아요", "Wrong user or password") else trouble(e ?: "net")) else { pass.setText(""); closeDialog(); saveOwn(b); serversPage(); probeAll() } } }
            ssh.fingerprint(h, u, p) { k, print -> root.post {
                if (k == null) say(trouble("net")) else { say(L("처음 접속하는 서버예요. 관리자가 알려 준 지문과 같은지 확인해 주세요.\n$print", "First time here. Check this fingerprint with the server's admin.\n$print")); go.text = L("맞아요, 추가", "It matches, add"); go.setOnClickListener { go.isEnabled = false; go.alpha = .5f; enroll(k) } } } }
        }
        val box = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; background = shape(if (light) Color.WHITE else 0xFF232329.toInt(), 24); setPadding(22.dp(), 24.dp(), 22.dp(), 20.dp()); isClickable = true
            addView(text(L("서버 추가", "Add a server"), 20f, fg, true), lp(MATCH, WRAP)); addView(text(L("암호는 처음 한 번만 쓰고 저장하지 않아요", "The password is used once and never saved"), 14f, dim), lp(MATCH, WRAP, t = 6))
            addView(name, lp(MATCH, 50, t = 16)); addView(row(host to lp(0, 50, 1f), port to lp(96, 50, l = 8)), lp(MATCH, WRAP, t = 8)); addView(row(user to lp(0, 50, 1f), pass to lp(0, 50, 1f, l = 8)), lp(MATCH, WRAP, t = 8)); addView(note, lp(MATCH, WRAP, t = 12))
            addView(row(no(L("취소", "Cancel")) { closeDialog() } to lp(0, 52, 1f), go to lp(0, 52, 1.3f, l = 10)), lp(MATCH, WRAP, t = 18)) }
        dialog = ScrollView(this).apply { setBackgroundColor(0x99000000.toInt()); isFillViewport = true; addView(FrameLayout(context).apply { setOnClickListener { closeDialog() }; addView(box, FrameLayout.LayoutParams(minOf(resources.displayMetrics.widthPixels - 24.dp(), 460.dp()), WRAP, Gravity.TOP or Gravity.CENTER_HORIZONTAL).apply { topMargin = insets[1] + 40.dp(); bottomMargin = 340.dp() }) }) }
        root.addView(dialog, FrameLayout.LayoutParams(MATCH, MATCH)); host.requestFocus()
    }

    // ---- 서버: 터미널과 바탕화면 (shared/server.html) ----
    private var web: android.webkit.WebView? = null; private var webBox: Box? = null; private var webView = "term"; private val wires = HashMap<String, Ssh.Line>()
    private fun openServer(b: Box, v: String) { if (webBox?.id != b.id) closeServer(); webBox = b; webView = v; go("server"); web?.evaluateJavascript("go('$v')", null) }
    private fun closeServer() { wires.values.forEach { it.close() }; wires.clear(); web?.let { (it.parent as? ViewGroup)?.removeView(it); it.destroy() }; web = null; webBox = null }
    private fun padServer() { if (mode == "server") web?.let { (it.layoutParams as? FrameLayout.LayoutParams)?.apply { setMargins(insets[0], insets[1], insets[2], maxOf(insets[3], ime)); it.layoutParams = this } } }
    private fun js(s: String) { web?.evaluateJavascript(s, null) }
    @SuppressLint("SetJavaScriptEnabled")
    private fun buildServer() {
        val b = webBox ?: run { mode = "servers"; orient(); build(); return }
        @Suppress("DEPRECATION") window.setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE)
        val w = web ?: android.webkit.WebView(this).apply {
            setBackgroundColor(0xFF0B0B0D.toInt()); settings.javaScriptEnabled = true; settings.textZoom = 100; isVerticalScrollBarEnabled = false; overScrollMode = View.OVER_SCROLL_NEVER
            webViewClient = object : android.webkit.WebViewClient() { override fun shouldOverrideUrlLoading(v: android.webkit.WebView, r: android.webkit.WebResourceRequest) = true }      // 우리 화면만
            addJavascriptInterface(object { @android.webkit.JavascriptInterface fun post(s: String) { root.post { fromWeb(JSONObject(s)) } } }, "Bridge")
            loadUrl("file:///android_asset/server.html")
        }.also { web = it }
        root.addView(w, FrameLayout.LayoutParams(MATCH, MATCH)); padServer(); bars(); w.requestFocus()
    }
    private fun fromWeb(o: JSONObject) {
        val b = webBox ?: return; val k = o.optString("k")
        when (o.optString("t")) {
            "ready" -> js("B.init(${JSONObject().put("name", title(b)).put("gui", b.gui).put("view", webView).put("phone", true).put("ko", !english).put("font", prefs.getInt("termFont", 14))})")
            "open" -> {
                wires.remove(k)?.close(); lateinit var me: Ssh.Line
                me = ssh.Line(b, k, { d -> val s = android.util.Base64.encodeToString(d, android.util.Base64.NO_WRAP); root.post { if (wires[k] === me) js("B.$k('$s')") } }) { st, why -> root.post { if (wires[k] === me) js("B.state('$k','$st',${JSONObject.quote(if (why.isEmpty()) "" else trouble(why))})") } }
                wires[k] = me; if (k == "term") me.open(o.optInt("c", 60), o.optInt("r", 24)) else me.open(1280, 800)
            }
            "in" -> wires["term"]?.write(android.util.Base64.decode(o.optString("d"), android.util.Base64.DEFAULT))
            "size" -> wires["term"]?.size(o.optInt("c"), o.optInt("r"))
            "desk" -> wires["desk"]?.write((o.optString("d") + "\n").toByteArray())
            "close" -> wires.remove(k)?.close()
            "paste" -> (getSystemService(CLIPBOARD_SERVICE) as android.content.ClipboardManager).primaryClip?.takeIf { it.itemCount > 0 }?.getItemAt(0)?.coerceToText(this)?.toString()?.let { js("B.paste(${JSONObject.quote(it)})") }
            "keep" -> if (k == "font") prefs.edit().putInt("termFont", o.optInt("v", 12)).apply() else webView = o.optString("v")
            "back" -> go("servers")
        }
    }

    // ---- 인터넷 나눠쓰기: 폰이 Wi-Fi 를 받으면서 새 Wi-Fi(핫스팟)를 만든다 ----
    private var netBox: LinearLayout? = null; private var netKey = ""
    private val netWatch = object : android.content.BroadcastReceiver() { override fun onReceive(c: android.content.Context, i: Intent) { net(); home() } }
    private val lines = object : android.net.ConnectivityManager.NetworkCallback() {
        override fun onCapabilitiesChanged(n: android.net.Network, c: android.net.NetworkCapabilities) { root.post { net() } }
        override fun onLost(n: android.net.Network) { root.post { net() } }
    }
    private fun buildNet() {
        netKey = ""; netBox = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        val w = minOf(resources.displayMetrics.widthPixels - insets[0] - insets[2] - 40.dp(), 480.dp())
        root.addView(ScrollView(this).apply {
            isVerticalScrollBarEnabled = false; clipToPadding = false; setPadding(insets[0], insets[1] + 14.dp(), insets[2], insets[3] + 20.dp())
            addView(FrameLayout(context).apply { addView(netBox, FrameLayout.LayoutParams(w, WRAP, Gravity.CENTER_HORIZONTAL)) })
        }, FrameLayout.LayoutParams(MATCH, MATCH))
    }
    private fun openHotspot() {
        for (a in listOf(Intent("com.android.settings.WIFI_TETHER_SETTINGS"), Intent("android.settings.TETHER_SETTINGS"), Intent(android.provider.Settings.ACTION_WIRELESS_SETTINGS))) if (runCatching { startActivity(a) }.isSuccess) return
    }
    private fun net() {
        val b = netBox ?: return
        val from = Hotspot.source(this); val on = Hotspot.on(this); val share = Hotspot.canShareWifi(this); val mac = info.optJSONObject("net"); val joined = state == MacLink.State.ON
        val key = "$from $on $share $mac $joined $light $english"; if (key == netKey) return; netKey = key; b.removeAllViews()
        val green = 0xFF34A853.toInt()
        b.addView(row(homeIcon() to lp(44, 44), text(L("인터넷 나눠쓰기", "Share internet"), 20f, fg, true) to lp(0, WRAP, 1f, l = 12)), lp(MATCH, WRAP))
        val live = on && from != "none"; val ink = if (live) bg else fg; val soft = if (live) (if (light) 0xFFB4B4BA.toInt() else 0xFF5A5A62.toInt()) else dim
        fun node(res: Int, s: String, lit: Boolean) = row(ImageView(this).apply { setImageResource(res); setColorFilter(if (lit) ink else soft) } to lp(28, 28), text(s, 13f, if (lit) ink else soft, true).apply { gravity = Gravity.CENTER; maxLines = 1 } to lp(WRAP, WRAP, t = 8), vertical = true).apply { gravity = Gravity.CENTER_HORIZONTAL }
        fun wire(lit: Boolean) = View(this).apply { background = shape(if (lit) green else (soft and 0xFFFFFF or 0x55000000), 2) }
        b.addView(row(
            text(if (live) L("나누는 중", "Sharing now") else if (from == "none") L("인터넷이 없어요", "No internet") else L("나눌 준비가 됐어요", "Ready to share"), 25f, ink, true) to lp(WRAP, WRAP),
            text(when { from == "none" -> L("먼저 Wi-Fi나 모바일 데이터를 켜 주세요", "Turn on Wi-Fi or mobile data first"); live && from == "wifi" -> L("Wi-Fi로 받은 인터넷을 다른 기기에 보내고 있어요", "Passing your Wi-Fi internet to other devices"); live -> L("모바일 데이터를 다른 기기와 쓰고 있어요", "Other devices are using your mobile data")
                from == "wifi" -> L("지금 Wi-Fi로 인터넷을 받고 있어요", "This phone is online over Wi-Fi"); from == "mobile" -> L("지금은 모바일 데이터예요. 나누면 데이터가 쓰여요", "You are on mobile data. Sharing will use it"); else -> L("지금 인터넷이 돼요", "This phone is online") }, 14f, soft).apply { setLineSpacing(0f, 1.25f) } to lp(MATCH, WRAP, t = 8),
            row(node(if (from == "mobile") R.drawable.ic_signal else R.drawable.ic_share, if (from == "mobile") L("모바일", "Mobile") else if (from == "wifi") "Wi-Fi" else L("인터넷", "Internet"), from != "none") to lp(64, WRAP), wire(from != "none") to lp(0, 3, 1f, b = 12),
                node(R.drawable.ic_phone, L("이 폰", "This phone"), true) to lp(84, WRAP), wire(live) to lp(0, 3, 1f, b = 12), node(R.drawable.ic_display, L("다른 기기", "Devices"), live) to lp(72, WRAP)) to lp(MATCH, WRAP, t = 26), vertical = true
        ).apply { background = shape(if (live) fg else card, 24); setPadding(22.dp(), 24.dp(), 22.dp(), 22.dp()) }, lp(MATCH, WRAP, t = 18))
        b.addView(button(if (on) L("핫스팟 설정 보기", "Hotspot settings") else L("핫스팟 켜러 가기", "Turn on hotspot"), 17f, if (on) card else fg, if (on) fg else bg) { openHotspot() }, lp(MATCH, 56, t = 12))
        fun step(n: Int, a: String, s: String) = b.addView(row(text("$n", 14f, bg, true).apply { gravity = Gravity.CENTER; background = shape(fg, 13) } to lp(26, 26), row(text(a, 16f, fg, true).apply { setLineSpacing(0f, 1.2f) } to lp(MATCH, WRAP), text(s, 14f, dim).apply { setLineSpacing(0f, 1.3f) } to lp(MATCH, WRAP, t = 4), vertical = true) to lp(0, WRAP, 1f, l = 14)).apply { gravity = Gravity.TOP }, lp(MATCH, WRAP, t = 20))
        if (!on) step(1, L("모바일 핫스팟 켜기", "Turn on Mobile Hotspot"), L("위 버튼을 누르면 설정이 열려요", "The button above opens the setting"))
        if (from == "wifi" && share != true) step(if (on) 1 else 2, L("Wi-Fi 공유 확인하기", "Check Wi-Fi sharing"), L("핫스팟 설정에서 Wi-Fi 공유가 꺼져 있으면 켜 주세요. 켜야 Wi-Fi가 끊기지 않아요", "Turn on Wi-Fi sharing in hotspot settings so this phone keeps its Wi-Fi"))
        step((if (on) 1 else 2) + if (from == "wifi" && share != true) 1 else 0, L("다른 기기에서 들어오기", "Join from another device"), L("다른 폰은 핫스팟 설정의 QR을 찍고, 맥은 Wi-Fi 목록에서 이 폰의 핫스팟 이름을 고르세요", "Scan the QR in hotspot settings, or pick this phone's hotspot in the Wi-Fi list on a Mac"))
        if (joined && mac != null) {
            val k = mac.optString("kind")
            b.addView(row(text(L("맥의 인터넷을 나누려면", "To share your Mac's internet"), 16f, fg, true) to lp(WRAP, WRAP), text(when {
                mac.optBoolean("sharing") -> L("맥이 지금 인터넷을 나누고 있어요", "Your Mac is sharing its internet now")
                k == "wifi" -> L("맥은 Wi-Fi로 받은 인터넷을 새 Wi-Fi로 만들 수 없어요. 이 폰으로 나누세요", "A Mac can't turn its own Wi-Fi into a new Wi-Fi. Share from this phone instead")
                k == "none" -> L("맥에 인터넷이 없어요", "Your Mac has no internet")
                else -> L("맥의 BAEKCo → [인터넷]에서 Wi-Fi를 만들 수 있어요", "Create a Wi-Fi in BAEKCo → Internet on your Mac") }, 14f, dim).apply { setLineSpacing(0f, 1.3f) } to lp(MATCH, WRAP, t = 6), vertical = true).apply { background = shape(card, 18); setPadding(18.dp(), 16.dp(), 18.dp(), 16.dp()) }, lp(MATCH, WRAP, t = 26))
        }
    }

    // ---- 도구 숨기기: 숨기면 작은 백호 버튼만 남는다(끌어서 옮길 수 있다) ----
    private var toolsOpen = true
    private fun showTools(on: Boolean) {
        toolsOpen = on; tools?.forEach { it.visibility = if (on) View.VISIBLE else View.GONE }; handle?.visibility = if (on || locked) View.GONE else View.VISIBLE; signal()
    }
    @SuppressLint("ClickableViewAccessibility")
    private fun addHandle() {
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
        hint = text("", 15f, Color.WHITE, true).apply { background = shape(0xF0303038.toInt(), 14); setPadding(16.dp(), 11.dp(), 16.dp(), 11.dp()); visibility = View.GONE; gravity = Gravity.CENTER }
        root.addView(hint, FrameLayout.LayoutParams(WRAP, WRAP, Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL).apply { bottomMargin = 28.dp() + insets[3]; marginStart = 20.dp(); marginEnd = 20.dp() })
        showTools(toolsOpen)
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
    @Deprecated("Deprecated in Java") override fun onBackPressed() { if (dialog != null) closeDialog() else if (typeBar != null) showKeys(false) else if (mode == "server") web?.evaluateJavascript("B.back()") { if (it != "true") go("servers") } ?: go("servers") else if (mode == "pad") showPadMenu(padMenu == null) else if (trackMenu != null) showTrackMenu(false) else if (!locked) { if (mode == "home") moveTaskToBack(true) else go("home") } }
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
            mode == "screen" -> if (info.has("input") && !info.optBoolean("input")) "noinput" else if (!info.has("screens")) (if (info.length() > 0) "old" else "") else ""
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
            "noinput" -> L("맥에서 허용이 필요해요", "Permission needed on your Mac") to L("시스템 설정 → 개인정보 보호 및 보안 → 손쉬운 사용 → BAEKCo를 켜 주세요", "System Settings → Privacy & Security → Accessibility → turn on BAEKCo")
            "old" -> L("맥의 BAEKCo를 새 버전으로 바꿔 주세요", "Update BAEKCo on your Mac") to L("이 기능은 2.4부터 쓸 수 있어요", "This needs version 2.4 or later")
            "perm" -> L("맥에서 허용이 필요해요", "Permission needed on your Mac") to L("맥의 BAEKCo → [발표] → [보조 모니터] 안내를 따라 주세요", "Follow the steps in BAEKCo → Present → Second display")
            "none" -> L("발표 파일을 기다리고 있어요", "Waiting for a presentation") to L("맥에서 발표 파일을 열거나 대본을 넣어 주세요", "Open a presentation or type a script on your Mac")
            "denied" -> L("맥에서 허용이 필요해요", "Permission needed on your Mac") to L("시스템 설정 → 개인정보 보호 및 보안 → 자동화 → BAEKCo", "System Settings → Privacy & Security → Automation → BAEKCo")
            "off_" -> "" to ""
            else -> L("PowerPoint를 열어 주세요", "Open PowerPoint") to L("맥에서 발표 파일을 열면 대본이 바로 나와요", "The script appears when you open a presentation on your Mac")
        }
        if (!(wide && mode != "script")) box.addView(TigerView(this).apply { mood = if (key == "lost") TigerView.Mood.SEARCHING else TigerView.Mood.AWAKE }, lp(112, 112, b = 18))
        box.addView(text(a, 22f, fg, true).apply { gravity = Gravity.CENTER }, lp(WRAP, WRAP))
        box.addView(text(b, 16f, dim).apply { gravity = Gravity.CENTER; setLineSpacing(0f, 1.3f); maxWidth = 420.dp() }, lp(WRAP, WRAP, t = 10))
        if (key == "idle") box.addView(button(L("발표 대본 켜기", "Turn on"), 17f, fg, bg) { link.cmd("script:on") }, lp(220, 54, t = 22))
        if (key == "noinput" || key == "old") box.addView(button(L("홈으로", "Home"), 16f, card, fg) { go("home") }, lp(200, 50, t = 22))
        if (key == "lost" && mode != "pad") box.addView(button(L("홈에서 맥 고르기", "Choose a Mac"), 16f, card, fg) { go("home") }, lp(200, 50, t = 22))
    }

    // ---- 홈: 어느 맥과 이어져 있는지 한눈에 ----
    private var hero: FrameLayout? = null; private var tiger: TigerView? = null; private var toggle: Toggle? = null
    private var stat: TextView? = null; private var big: TextView? = null; private var road: TextView? = null
    private var tiles: LinearLayout? = null; private var list: LinearLayout? = null
    private var heroBack: GradientDrawable? = null; private var heroAt = 0; private var heroGlide: Glide? = null
    private var asking: String? = null; private var askFor: Found? = null; private var refused = false; private var scanning = false; private var away = false; private var opened: Mac? = null
    private val isAway get() = state == MacLink.State.SEARCHING && SystemClock.elapsedRealtime() - lostAt > 7000
    private fun macLabel(m: Mac?) = m?.let { prefs.getString("nick_${it.tag}", "")!!.ifEmpty { it.name } }?.ifEmpty { null } ?: L("내 맥", "My Mac")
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
        tiles = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }; list = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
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
            removeAllViews(); val n = slide.optInt("count"); val yes = L("켜짐", "On"); val no = L("꺼짐", "Off"); val boxes = boxes()
            fun tile(r: LinearLayout, big: Boolean, res: Int, name: String, sub: String, to: String, ok: Boolean) = r.addView(LinearLayout(context).apply {
                orientation = LinearLayout.VERTICAL; background = press(card, 20); setPadding(16.dp(), 16.dp(), 10.dp(), 14.dp()); contentDescription = "$name, $sub"; isEnabled = ok; alpha = if (ok) 1f else .4f
                addView(ImageView(context).apply { setImageResource(res); setColorFilter(fg) }, lp(26, 26)); addView(View(context), lp(1, 0, 1f))
                addView(text(name, if (big) 18f else 16f, fg, true).apply { maxLines = 1 }, lp(WRAP, WRAP)); addView(text(sub, 12.5f, dim).apply { maxLines = 1; ellipsize = TextUtils.TruncateAt.END }, lp(WRAP, WRAP, t = 5))
                if (ok) setOnClickListener { it.performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY); go(to) }
            }, lp(0, if (big) 122 else 108, 1f, l = if (r.childCount == 0) 0 else 8))
            val a = LinearLayout(context); val b = LinearLayout(context); addView(a, lp(MATCH, WRAP)); addView(b, lp(MATCH, WRAP, t = 8))
            tile(a, true, R.drawable.ic_track, L("화면", "Screen"), L("트랙패드와 보조 모니터", "Trackpad, second display"), "screen", on)
            tile(a, true, R.drawable.ic_server, L("서버", "Servers"), if (boxes.isEmpty()) L("터미널과 바탕화면", "Terminal, desktop") else boxes.joinToString(", ") { title(it) }, "servers", true)
            tile(b, false, R.drawable.ic_script, L("대본", "Script"), if (!on) "–" else if (!info.optBoolean("script")) no else if (n > 0) "${slide.optInt("index")} / $n" else yes, "script", on)
            tile(b, false, R.drawable.ic_yoke, L("요크", "Yoke"), if (!on) "–" else L("조이스틱", "Controller"), "pad", on)
            tile(b, false, R.drawable.ic_share, L("인터넷", "Internet"), if (Hotspot.on(context)) L("나누는 중", "Sharing") else L("나눠쓰기", "Share it"), "net", true)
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
                if (opened === x) addView(row(button(L("이름 바꾸기", "Rename"), 15f, card, fg) { opened = null; home(); ask(L("이 맥을 뭐라고 부를까요?", "What should we call this Mac?"), L("이 폰에서만 이렇게 보여요", "Only changes on this phone"), L("저장", "Save"), field = macLabel(x), hintText = x.name) { prefs.edit().putString("nick_${x.tag}", if (it == x.name) "" else it.take(40)).apply(); home() } } to lp(0, 48, 1f),
                    button(L("지우기", "Remove"), 15f, card, fg) { opened = null; home(); ask(L("‘${macLabel(x)}’을(를) 지울까요?", "Remove “${macLabel(x)}”?"), L("다시 쓰려면 처음처럼 연결해야 해요", "You will need to pair again to use it"), L("지우기", "Remove"), danger = true) { if (x === m) change { link.forget(x) } else link.forget(x); home() } }.apply { setTextColor(if (light) red else 0xFFFF6B63.toInt()) } to lp(0, 48, 1f, l = 10)), lp(MATCH, WRAP, t = 8, b = 4))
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
