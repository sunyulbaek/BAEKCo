// 트랙패드. 고른 모니터의 화면(아래에 깔린 ScreenView) 위에 커서를 직접 그리고, 손가락 움직임을 맥으로 보낸다.
//  한 손가락: 커서. 톡: 클릭. 톡 치고 바로 끌기: 끌기.   두 손가락: 스크롤, 톡: 오른쪽 클릭, 벌리기: 화면 확대.   세 손가락 밀기: 모든 창·데스크탑
package com.baekcode.baekco

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Typeface
import android.os.SystemClock
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.View
import java.nio.ByteBuffer
import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.hypot
import kotlin.math.pow

@SuppressLint("ViewConstructor")
class TrackView(c: Context, private val send: (ByteArray) -> Unit) : View(c) {
    /** 화면 그림이 놓일 자리 */
    val picture = RectF()
    var onPicture: (() -> Unit)? = null
    var screen: ScreenView? = null
    var aspect = 1.6f; set(v) { if (v > .3f && v != field) { field = v; arrange(false) } }
    var see = true; private set
    /** 직접 터치: 손가락과 펜을 화면 그림(ScreenView)에 그대로 넘긴다 */
    var direct = false; set(v) { if (field != v) { field = v; cancel(); screen?.reset(); place() } }
    private var stylus = false
    var speed = 1f; var haptic = true
    var tip = ""; set(v) { field = v; invalidate() }
    /** 화면 대신 보여 줄 안내 */
    var wait = ""; set(v) { if (field != v) { field = v; invalidate() } }
    var left2 = ""; var right2 = ""
    private val dp = resources.displayMetrics.density
    private val tall get() = height > width
    private var r = 1f                                   // 화면이 나와 있는 정도
    private var glide: Glide? = null

    // ---- 배치 ----
    private val pad = RectF(); private val bl = RectF(); private val br = RectF()
    fun show(on: Boolean, smooth: Boolean) { see = on; if (!on) screen?.reset(); arrange(smooth) }
    private fun arrange(smooth: Boolean) {
        glide?.cancel(); val a = r; val b = if (see) 1f else 0f
        if (!smooth || a == b || width == 0) { r = b; place() } else glide = Glide(this, 280, { r = a + (b - a) * it; place() })
    }
    private fun place() {
        if (width == 0) return
        val w = width.toFloat(); val h = height.toFloat()
        if (direct) { picture.set(0f, 0f, w, h); pad.setEmpty(); bl.setEmpty(); br.setEmpty() }
        else if (tall) {
            val pw = minOf(w, h * .5f * aspect); val ph = pw / aspect
            picture.set((w - pw) / 2, 0f, (w + pw) / 2, ph)
            val key = 62 * dp; val gap = 10 * dp
            pad.set(0f, (ph + 12 * dp) * r, w, h - key - gap)
            bl.set(0f, h - key, w / 2 - gap / 2, h); br.set(w / 2 + gap / 2, h - key, w, h)
        } else {
            val pw = minOf(w, h * aspect); val ph = pw / aspect
            picture.set((w - pw) / 2, (h - ph) / 2, (w + pw) / 2, (h + ph) / 2); pad.set(0f, 0f, w, h); bl.setEmpty(); br.setEmpty()
        }
        onPicture?.invoke(); invalidate()
    }
    override fun onSizeChanged(w: Int, h: Int, ow: Int, oh: Int) { glide?.cancel(); r = if (see) 1f else 0f; place() }
    /** 화면이 비치는 정도 */
    val clear get() = r

    // ---- 그리기 ----
    private val p = Paint(Paint.ANTI_ALIAS_FLAG); private val t = Paint(Paint.ANTI_ALIAS_FLAG).apply { textAlign = Paint.Align.CENTER; typeface = Typeface.create("sans-serif", Typeface.BOLD) }
    private var cx = -1f; private var cy = -1f
    /** 커서 자리(0~1). 음수면 다른 모니터에 있음 */
    fun cursor(x: Float, y: Float) { cx = x; cy = y; if (see && x >= 0) screen?.follow(x, y); invalidate() }
    private val arrow = Path().apply { moveTo(0f, 0f); lineTo(0f, 17f); lineTo(4.1f, 13.3f); lineTo(6.9f, 19.6f); lineTo(9.6f, 18.4f); lineTo(6.9f, 12.3f); lineTo(12.3f, 12.1f); close() }
    private var used = false
    private val spots = HashMap<Int, FloatArray>()           // 손가락 자국: x, y, 진하기
    override fun onDraw(k: Canvas) {
        val solid = if (direct) 0f else if (tall) 1f else 1 - r
        if (solid > 0) {
            p.style = Paint.Style.FILL; p.color = 0xFF17171B.toInt(); p.alpha = (255 * solid).toInt(); k.drawRoundRect(pad, 22 * dp, 22 * dp, p)
            p.style = Paint.Style.STROKE; p.strokeWidth = dp; p.color = 0xFF2A2A31.toInt(); p.alpha = (255 * solid).toInt(); k.drawRoundRect(pad, 22 * dp, 22 * dp, p)
            if (!used) lines(k, tip, pad.centerX(), pad.centerY(), 0xFF97979E.toInt(), 14f, solid)
        }
        if (tall && !direct) { key(k, bl, left2, holdL >= 0); key(k, br, right2, holdR >= 0) }
        if (wait.isNotEmpty() && see) lines(k, wait, picture.centerX(), picture.centerY(), 0xFFF6F6F4.toInt(), 16f, r)
        p.style = Paint.Style.FILL
        var more = false; val it2 = spots.entries.iterator()
        while (it2.hasNext()) { val e = it2.next().value
            p.color = 0xFFFFFFFF.toInt(); p.alpha = (34 * e[2]).toInt(); k.drawCircle(e[0], e[1], 30 * dp, p); p.alpha = (40 * e[2]).toInt(); k.drawCircle(e[0], e[1], 17 * dp, p)
            if (e[3] == 0f) { e[2] -= .09f; more = true; if (e[2] <= 0) it2.remove() }
        }
        val s = screen
        if (s != null && cx >= 0 && r > .6f && wait.isEmpty()) {
            val a = s.spot(cx, cy); k.save(); k.clipRect(picture); k.translate(picture.left + a.x, picture.top + a.y); val z = dp * 1.12f; k.scale(z, z)
            p.style = Paint.Style.FILL_AND_STROKE; p.strokeJoin = Paint.Join.ROUND; p.strokeWidth = 2.6f; p.color = 0xFFFFFFFF.toInt(); p.alpha = (255 * r).toInt(); k.drawPath(arrow, p)
            p.style = Paint.Style.FILL; p.color = 0xFF0B0B0D.toInt(); p.alpha = (255 * r).toInt(); k.drawPath(arrow, p); k.restore()
        }
        if (more) postInvalidateOnAnimation()
    }
    private fun key(k: Canvas, b: RectF, s: String, on: Boolean) {
        p.style = Paint.Style.FILL; p.color = if (on) 0xFFF6F6F4.toInt() else 0xFF1F1F25.toInt(); k.drawRoundRect(b, 18 * dp, 18 * dp, p)
        t.textSize = 15 * resources.displayMetrics.scaledDensity; t.color = if (on) 0xFF0B0B0D.toInt() else 0xFFF6F6F4.toInt(); t.alpha = 255; k.drawText(s, b.centerX(), b.centerY() - (t.ascent() + t.descent()) / 2, t)
    }
    private fun lines(k: Canvas, s: String, x: Float, y: Float, c: Int, size: Float, a: Float) {
        val l = s.split("\n"); t.textSize = size * resources.displayMetrics.scaledDensity; t.color = c; t.alpha = (255 * a).toInt(); val h = t.textSize * 1.55f
        l.forEachIndexed { i, v -> k.drawText(v, x, y + (i - (l.size - 1) / 2f) * h - (t.ascent() + t.descent()) / 2, t) }
    }

    // ---- 보내기: 종류, a, b, 0, x, y ----
    private val buf = ByteBuffer.allocate(12 * 8)
    private fun put(kind: Int, x: Float = 0f, y: Float = 0f, a: Int = 0, b: Int = 0) { if (buf.remaining() < 12) flush(); buf.put(kind.toByte()).put(a.toByte()).put(b.toByte()).put(0).putFloat(x).putFloat(y) }
    private fun flush() { if (buf.position() > 0) { send(buf.array().copyOf(buf.position())); buf.clear() } }
    private fun tick() { if (haptic) performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY) }

    // ---- 손가락 ----
    private var holdL = -1; private var holdR = -1            // 아래 버튼을 누르고 있는 손가락
    private val pts = LinkedHashMap<Int, FloatArray>()        // 패드 위의 손가락: 마지막 x, y
    private var most = 0; private var downAt = 0L; private var moved = false; private var dragging = false; private var mode = 0      // 0 결정 전 1 스크롤 2 확대 3 끝
    private var sx = 0f; private var sy = 0f; private var tapAt = 0L; private var tapX = 0f; private var tapY = 0f
    private var mx = 0f; private var my = 0f; private var span = 0f; private var span0 = 0f; private var lastT = 0L
    private var vx = 0f; private var vy = 0f; private var fling: Runnable? = null
    private fun mid() { mx = pts.values.map { it[0] }.average().toFloat(); my = pts.values.map { it[1] }.average().toFloat(); if (pts.size >= 2) { val v = pts.values.toList(); span = hypot(v[0][0] - v[1][0], v[0][1] - v[1][1]) } }

    @SuppressLint("ClickableViewAccessibility")
    override fun onTouchEvent(e: MotionEvent): Boolean {
        if (e.actionMasked == MotionEvent.ACTION_DOWN) stylus = e.getToolType(0) == MotionEvent.TOOL_TYPE_STYLUS && see && picture.contains(e.x, e.y)
        if (direct || stylus) return false                       // 아래의 화면 그림이 받는다
        val i = e.actionIndex; val id = e.getPointerId(i); val x = e.getX(i); val y = e.getY(i)
        when (e.actionMasked) {
            MotionEvent.ACTION_DOWN, MotionEvent.ACTION_POINTER_DOWN -> {
                if (e.actionMasked == MotionEvent.ACTION_DOWN) requestUnbufferedDispatch(e)
                stopFling()
                if (bl.contains(x, y) && holdL < 0) { if (holdR < 0) { holdL = id; tick(); put(2, a = 0, b = 1); flush() }; invalidate(); return true }
                if (br.contains(x, y) && holdR < 0) { if (holdL < 0) { holdR = id; tick(); put(2, a = 1, b = 1); flush() }; invalidate(); return true }
                used = true; spots[id] = floatArrayOf(x, y, 1f, 1f); pts[id] = floatArrayOf(x, y)
                if (pts.size == 1) { most = 1; moved = false; mode = 0; downAt = e.eventTime; sx = x; sy = y; lastT = e.eventTime } else { most = maxOf(most, pts.size); if (!moved || pts.size == 3) { mode = 0 } }
                mid(); sx = mx; sy = my; span0 = span; vx = 0f; vy = 0f; invalidate()
            }
            MotionEvent.ACTION_MOVE -> {
                for (n in 0 until e.pointerCount) { val q = e.getPointerId(n); spots[q]?.let { it[0] = e.getX(n); it[1] = e.getY(n) } }
                if (pts.isNotEmpty()) move(e)
                invalidate()
            }
            MotionEvent.ACTION_UP, MotionEvent.ACTION_POINTER_UP -> {
                if (id == holdL || id == holdR) { holdL = if (id == holdL) -1 else holdL; holdR = if (id == holdR) -1 else holdR; put(3); flush(); invalidate(); return true }
                spots[id]?.let { it[3] = 0f }
                if (pts.remove(id) != null) { if (pts.isEmpty()) ended(e, x, y) else { mid(); sx = mx; sy = my; span0 = span; if (most >= 2 && moved) mode = 3 } }
                invalidate()
            }
            MotionEvent.ACTION_CANCEL -> cancel()
        }
        return true
    }
    fun cancel() { if (holdL >= 0 || holdR >= 0 || dragging) { put(3); flush() }; holdL = -1; holdR = -1; dragging = false; pts.clear(); spots.values.forEach { it[3] = 0f }; stopFling(); invalidate() }
    private fun move(e: MotionEvent) {
        val ox = mx; val oy = my; val os = span
        for (n in 0 until e.pointerCount) pts[e.getPointerId(n)]?.let { it[0] = e.getX(n); it[1] = e.getY(n) }
        mid(); val dt = (e.eventTime - lastT).coerceIn(1, 60); lastT = e.eventTime
        val dx = (mx - ox) / dp; val dy = (my - oy) / dp
        if (pts.size == 1 && most == 1) {
            if (!moved) {
                if (hypot(mx - sx, my - sy) < 4 * dp) return
                moved = true
                if (e.eventTime - tapAt < 700 && downAt - tapAt < 280 && hypot(sx - tapX, sy - tapY) < 48 * dp && holdL < 0 && holdR < 0) { dragging = true; tick(); put(2, a = 0, b = 1) }
                flush(); return                                          // 여기까지의 움직임은 흔들림으로 본다
            }
            // 천천히 움직이면 세밀하게, 빠르게 움직이면 멀리
            val v = hypot(dx, dy) / dt; val q = ((v - .12f) / 1.5f).coerceIn(0f, 1f); val s = q * q * (3 - 2 * q)
            val g = speed * (.8f + 2.7f * s) / (screen?.takeIf { see }?.scale ?: 1f).pow(.7f)
            put(1, dx * g, dy * g); flush(); return
        }
        if (pts.size == 2 && most == 2) {
            if (mode == 0) {
                if (see && abs(span - span0) > 22 * dp && abs(span - span0) > hypot(mx - sx, my - sy) * 1.3f) { mode = 2; moved = true } else if (hypot(mx - sx, my - sy) > 7 * dp) { mode = 1; moved = true } else return
            }
            if (mode == 2 && os > 0) screen?.zoomAt(span / os, cx, cy)
            else if (mode == 1) { val g = 1.7f; put(4, dx * g, dy * g); flush(); vx = vx * .6f + dx * g / dt * .4f; vy = vy * .6f + dy * g / dt * .4f }
            return
        }
        if (pts.size == 3 && most == 3 && mode == 0) {
            val ax = mx - sx; val ay = my - sy
            if (maxOf(abs(ax), abs(ay)) > 42 * dp) { mode = 3; moved = true; tick(); put(5, a = if (abs(ay) > abs(ax)) { if (ay < 0) 1 else 2 } else if (ax < 0) 3 else 4); flush() }
        }
    }
    private fun ended(e: MotionEvent, x: Float, y: Float) {
        val quick = e.eventTime - downAt < 260
        if (dragging) { dragging = false; put(3); flush(); tapAt = 0 }
        else if (!moved && quick && holdL < 0 && holdR < 0) {
            if (most == 1) { val twice = downAt - tapAt < 320 && hypot(x - tapX, y - tapY) < 48 * dp; tick(); put(2, a = 0, b = if (twice) 2 else 1); put(3); flush(); tapAt = if (twice) 0 else e.eventTime; tapX = x; tapY = y }
            else if (most == 2) { tick(); put(2, a = 1, b = 1); put(3); flush(); tapAt = 0 }
        } else if (most == 2 && mode != 2 && e.eventTime - lastT < 40 && hypot(vx, vy) > .25f) glideOn()
        most = 0; mode = 0
    }
    /** 손을 떼도 스크롤이 부드럽게 미끄러진다 */
    private fun glideOn() {
        var at = SystemClock.uptimeMillis()
        val f = object : Runnable { override fun run() {
            val n = SystemClock.uptimeMillis(); val d = (n - at).coerceAtMost(50).toFloat(); at = n; if (d > 0) { put(4, vx * d, vy * d); flush(); val k = exp(-d / 340f); vx *= k; vy *= k }
            if (hypot(vx, vy) > .03f) postOnAnimation(this) else fling = null
        } }
        fling = f; postOnAnimation(f)
    }
    private fun stopFling() { fling?.let { removeCallbacks(it) }; fling = null }
    override fun onDetachedFromWindow() { super.onDetachedFromWindow(); cancel(); glide?.cancel() }
}
