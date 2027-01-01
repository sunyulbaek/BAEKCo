// 폰을 가로 조이스틱으로. 배치와 터치 규칙은 웹 조이스틱(pad.html)과 같다.
//  · 손가락마다 처음 누른 영역에 묶여, 밖으로 조금 벗어나도 놓치지 않는다
//  · 방향은 밀면서 8방향으로 바꾸고, 경계에서 떨리지 않게 여유각을 둔다
package com.baekcode.baekco

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RadialGradient
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.view.MotionEvent
import android.view.View
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

@SuppressLint("ViewConstructor")
class PadView(c: Context, private val say: (Int) -> Unit, private val menu: () -> Unit) : View(c) {
    companion object {
        const val A = 1; const val X = 2; const val SEL = 4; const val ST = 8; const val UP = 16; const val DN = 32; const val LF = 64; const val RT = 128
        const val B = 256; const val Y = 512; const val L1 = 1024; const val R1 = 2048; const val L2 = 4096; const val R2 = 8192
        private val DIRS = intArrayOf(RT, RT or DN, DN, DN or LF, LF, LF or UP, UP, UP or RT)
    }
    var haptic = true
    /** 게임 화면을 함께 보기. 화면은 이 뷰 위의 picture 자리에 얹는다. 켜고 끄면 버튼들이 미끄러지듯 옮겨 간다 */
    var view = false; private set
    private var reveal = 0f                 // 0 = 조이스틱만, 1 = 게임 화면과 함께
    private var anim: Glide? = null
    fun show(on: Boolean, smooth: Boolean) { if (view != on) { view = on; if (!smooth) reveal = if (on) 1f else 0f; place(smooth) } }
    var aspect = 16f / 9; set(v) { if (abs(field - v) > .01f) { field = v; if (view) place(true) } }
    /** 화면을 켜고 끄는 가운데 작은 버튼 */
    var flip = ""; var onFlip: (() -> Unit)? = null; private val chip = RectF()
    /** 화면 대신 보여 줄 말. 비어 있으면 화면이 나오는 중 */
    var wait = ""; set(v) { if (field != v) { field = v; invalidate() } }
    val picture = RectF(); var onPicture: (() -> Unit)? = null
    var safe = intArrayOf(0, 0, 0, 0); set(v) { field = v; place() }
    /** 자리: 0 = 다 참, null = 아직 */
    var seat: Int? = null; var color = Color.WHITE; var line = ""; var keys: Map<Int, String> = emptyMap()
    var bits = 0; private set

    private class Key(val bit: Int, val n: String, val i: Int, val r: RectF)
    private class Hold(val kind: Char, var bit: Int, var x: Float, var y: Float)
    private val dp = resources.displayMetrics.density
    private var list = listOf<Key>()
    private var rad = 0f; private var dx = 0f; private var fx = 0f; private var cy = 0f; private var br = 0f; private var bo = 0f; private var mid = 0f; private var cw = 0f; private var my = 0f; private var mr = 0f; private var gap = 0f
    private val face = listOf(Triple(A, 0f, 1f), Triple(B, 1f, 0f), Triple(X, -1f, 0f), Triple(Y, 0f, -1f))
    private val hold = HashMap<Int, Hold>()
    private val p = Paint(Paint.ANTI_ALIAS_FLAG); private val t = Paint(Paint.ANTI_ALIAS_FLAG).apply { textAlign = Paint.Align.CENTER }
    private val bold = Typeface.create("sans-serif", Typeface.BOLD); private val semi = Typeface.create("sans-serif-medium", Typeface.NORMAL)
    private val tiger by lazy { BitmapFactory.decodeResource(resources, R.drawable.tiger) }; private val box = RectF()
    private val path = Path(); private var glow: Shader? = null; private var glowOf = 0

    override fun onSizeChanged(w: Int, h: Int, a: Int, b: Int) = place()
    /** 움직이는 값들. 배치가 바뀔 때 예전 자리에서 새 자리로 잇는다 */
    private fun pose() = floatArrayOf(rad, dx, fx, cy, br, bo, my, mr, cw) + (list.map { it.r } + chip).flatMap { listOf(it.left, it.top, it.right, it.bottom) }
    private fun pose(v: FloatArray) {
        rad = v[0]; dx = v[1]; fx = v[2]; cy = v[3]; br = v[4]; bo = v[5]; my = v[6]; mr = v[7]; cw = v[8]
        (list.map { it.r } + chip).forEachIndexed { i, q -> val k = 9 + i * 4; q.set(v[k], v[k + 1], v[k + 2], v[k + 3]) }
    }
    private fun place(smooth: Boolean = false) {
        anim?.cancel(); anim = null
        if (width == 0) return
        val before = if (smooth && list.isNotEmpty()) pose() else null
        arrange()
        val goal = if (view) 1f else 0f
        if (before == null) { reveal = goal; invalidate(); return }
        val after = pose(); val r0 = reveal; val now = FloatArray(after.size); pose(before)
        anim = Glide(this, 280, { q -> for (i in now.indices) now[i] = before[i] + (after[i] - before[i]) * q; pose(now); reveal = r0 + (goal - r0) * q; invalidate() })
    }
    private fun arrange() {
        val w = width.toFloat(); val h = height.toFloat(); val m = max(10 * dp, h * .035f)
        val x0 = safe[0] + m + w * .012f; val x1 = w - safe[2] - m - w * .012f; val y0 = safe[1] + m * .8f; val y1 = h - safe[3] - m
        fun box(x: Float, y: Float, a: Float, b: Float) = RectF(x, y, x + a, y + b)
        val g = m * .6f; val sh: Float; val sw: Float; gap = m * .4f; mr = min(h * .075f, 28 * dp); var tall = false
        if (!view) {
            sh = (y1 - y0) * .18f; rad = min((y1 - y0 - sh - m) / 2, (x1 - x0) * .185f); sw = min(rad * .96f, (w * .27f - x0) / 2 + m)
            my = y1 - h * .17f
        } else {
            // 화면이 가운데 위, 스틱과 버튼은 양옆 아래. 가로로 긴 화면(둘로 나눈 레이싱)은 어깨 버튼을 위아래로 쌓고 그 사이를 넓게 쓴다
            rad = min(h * .215f, w * .125f); tall = aspect > 2.3f; sh = if (tall) h * .19f else h * .13f; sw = if (tall) rad * .86f else rad - g / 2; my = y1 - mr
            val side = (if (tall) sw else 2 * rad) + m; val l = x0 + side; val r = x1 - side; val top = safe[1] + m * .5f
            val pw = min(r - l, h * (if (tall) .48f else .66f) * aspect); val c = (l + r) / 2
            picture.set(c - pw / 2, top, c + pw / 2, top + pw / aspect)
        }
        cy = y1 - rad; dx = x0 + rad; fx = x1 - rad; br = rad * .37f; bo = rad * .63f; mid = (x0 + x1) / 2; cw = (x1 - x0) - 4 * rad - 2 * m
        // 위쪽 가운데는 알림이 내려오는 자리라 누를 것을 두지 않고, 메뉴와 작은 버튼은 아래에 모은다
        mr = min(mr, cw * .14f); val pw = min((cw - 2 * mr) * .44f, 92 * dp); val ph = min(h * .1f, 38 * dp)
        val sx = if (tall) 0f else sw + g; val sy = if (tall) sh + g else 0f          // 안쪽 어깨 버튼이 놓이는 자리
        list = listOf(Key(L2, "L2", 12, box(x0, y0, sw, sh)), Key(L1, "L1", 10, box(x0 + sx, y0 + sy, sw, sh)), Key(R1, "R1", 11, box(x1 - sw - sx, y0 + sy, sw, sh)), Key(R2, "R2", 13, box(x1 - sw, y0, sw, sh)),
            Key(SEL, "SELECT", 2, box(mid - mr - m * .8f - pw, my - ph / 2, pw, ph)), Key(ST, "START", 3, box(mid + mr + m * .8f, my - ph / 2, pw, ph)))
        // 내 자리 글자 아래에 화면 켜기·끄기
        val t0 = if (view) picture.bottom + (my - mr - picture.bottom) * .5f else h * .6f; val t1 = my - mr; val ch = min(32 * dp, (t1 - t0) * .8f); val hw = min(56 * dp, cw / 2); val at = (t0 + t1) / 2
        chip.set(mid - hw, at - ch / 2, mid + hw, at + ch / 2)
        if (view) onPicture?.invoke()
        glow = null
        // 엄지가 닿는 곳에서는 뒤로 가기 제스처가 끼어들지 않게
        if (Build.VERSION.SDK_INT >= 29) systemGestureExclusionRects = listOf(Rect(0, (cy - 100 * dp).toInt(), (40 * dp).toInt(), (cy + 100 * dp).toInt()), Rect((w - 40 * dp).toInt(), (cy - 100 * dp).toInt(), w.toInt(), (cy + 100 * dp).toInt()))
        invalidate()
    }

    // ---- 손가락 ----
    private fun dir(x: Float, y: Float, was: Int): Int {
        val ax = x - dx; val ay = y - cy
        if (hypot(ax, ay) < rad * (if (was != 0) .16f else .22f)) return 0
        val a = atan2(ay, ax) * 180 / PI
        val i = DIRS.indexOf(was)
        if (i >= 0) { var e = abs(a - i * 45) % 360; if (e > 180) e = 360 - e; if (e < 27) return was }
        return DIRS[((a / 45).roundToInt() % 8 + 8) % 8]
    }
    private fun far(f: Triple<Int, Float, Float>, x: Float, y: Float) = hypot(x - fx - f.second * bo, y - cy - f.third * bo)
    private fun faces(x: Float, y: Float, was: Int): Int { var o = 0; face.forEach { if (far(it, x, y) < rad * .5f) o = o or it.first }; return if (o != 0) o else was }
    private fun down(id: Int, x: Float, y: Float) {
        if (hypot(x - mid, y - my) < mr * 1.1f) { menu(); return }
        if (flip.isNotEmpty() && chip.contains(x, y)) { onFlip?.invoke(); return }
        list.firstOrNull { x > it.r.left - gap && x < it.r.right + gap && y > it.r.top - gap * 3 && y < it.r.bottom + gap }?.let { hold[id] = Hold('b', it.bit, x, y); return }
        val d = hypot(x - dx, y - cy); val f = hypot(x - fx, y - cy)
        if (d <= f && d < rad * 1.4f) hold[id] = Hold('d', dir(x, y, 0), x, y)
        else if (f < rad * 1.4f) hold[id] = Hold('f', faces(x, y, 0).let { b -> if (b != 0) b else face.minByOrNull { far(it, x, y) }!!.first }, x, y)
    }
    @SuppressLint("ClickableViewAccessibility")
    override fun onTouchEvent(e: MotionEvent): Boolean {
        when (e.actionMasked) {
            MotionEvent.ACTION_DOWN, MotionEvent.ACTION_POINTER_DOWN -> { if (e.actionMasked == MotionEvent.ACTION_DOWN) { hold.clear(); requestUnbufferedDispatch(e) }; val i = e.actionIndex; down(e.getPointerId(i), e.getX(i), e.getY(i)) }
            MotionEvent.ACTION_MOVE -> for (i in 0 until e.pointerCount) hold[e.getPointerId(i)]?.let { h ->
                val x = e.getX(i); val y = e.getY(i)
                if (h.kind == 'd') h.bit = dir(x, y, h.bit) else if (h.kind == 'f') h.bit = faces(x, y, h.bit)
                h.x = x; h.y = y
            }
            MotionEvent.ACTION_POINTER_UP -> hold.remove(e.getPointerId(e.actionIndex))
            MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> hold.clear()
        }
        sum(); return true
    }
    fun release() { hold.clear(); sum() }
    private fun sum() {
        var n = 0; hold.values.forEach { n = n or it.bit }
        if (n != bits) { val fresh = n and bits.inv(); bits = n; say(n); if (fresh != 0) tick(fresh and (UP or DN or LF or RT) == fresh) }
        invalidate()
    }

    // ---- 진동 ----
    @Suppress("DEPRECATION") private val motor = c.getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
    private var busyTill = 0L
    fun tick(soft: Boolean = false) {
        if (!haptic || android.os.SystemClock.uptimeMillis() < busyTill) return      // 게임 진동이 울리는 동안에는 겹치지 않게
        runCatching { motor.vibrate(VibrationEffect.createPredefined(if (soft) VibrationEffect.EFFECT_TICK else VibrationEffect.EFFECT_CLICK)) }
    }
    fun rumble(ms: Long, power: Float) {
        if (!haptic || ms <= 0) return
        busyTill = android.os.SystemClock.uptimeMillis() + ms
        runCatching { motor.vibrate(VibrationEffect.createOneShot(ms, (power * 255).toInt().coerceIn(1, 255))) }
    }

    // ---- 그리기 ----
    private fun text(c: Canvas, s: String, x: Float, y: Float, z: Float, col: Int, heavy: Boolean = true, room: Float = 0f) {
        t.typeface = if (heavy) bold else semi; t.textSize = z; t.color = col; t.textScaleX = 1f
        if (room > 0) { val w = t.measureText(s); if (w > room) t.textSize = z * room / w }
        c.drawText(s, x, y - (t.ascent() + t.descent()) / 2, t)
    }
    private fun hex(v: Long) = v.toInt()
    private fun alpha(col: Int, a: Int) = col and 0xFFFFFF or (a shl 24)
    /** 위에서 아래로 흐르는 색 */
    private fun fill(y0: Float, y1: Float, a: Int, b: Int = a) { p.style = Paint.Style.FILL; p.color = Color.BLACK; if (a == b) p.color = a else p.shader = LinearGradient(0f, y0, 0f, y1, a, b, Shader.TileMode.CLAMP) }
    private fun line(w: Float, y0: Float, y1: Float, a: Int, b: Int = a) { fill(y0, y1, a, b); p.style = Paint.Style.STROKE; p.strokeWidth = w }
    private fun lift(y: Float, blur: Float, col: Int = 0xB0000000.toInt()) = p.setShadowLayer(blur, 0f, y, col)
    private fun done() { p.clearShadowLayer(); p.shader = null; p.style = Paint.Style.FILL }
    private fun disc(c: Canvas, x: Float, y: Float, r: Float, a: Int, b: Int = a) { fill(y - r, y + r, a, b); c.drawCircle(x, y, r, p); done() }
    private fun ring(c: Canvas, x: Float, y: Float, r: Float, w: Float, a: Int, b: Int = a) { line(w, y - r, y + r, a, b); c.drawCircle(x, y, r, p); done() }

    override fun onDraw(c: Canvas) {
        val w = width.toFloat(); val hh = height.toFloat(); val sat = (seat ?: 0) > 0; val k = if (sat) color else hex(0xFFE9E9EC); val white = hex(0xFFF1F1F4)
        fun ink(col: Int) = if ((.299 * Color.red(col) + .587 * Color.green(col) + .114 * Color.blue(col)) / 255 > .55) hex(0xFF101114) else Color.WHITE
        // 몸체
        fill(0f, hh, hex(0xFF24262D), hex(0xFF0E0F12)); c.drawRect(0f, 0f, w, hh, p); done()
        if (sat) {
            if (glow == null || glowOf != color) { glow = RadialGradient(mid, hh * .34f, w * .3f, alpha(color, 0x3A), alpha(color, 0), Shader.TileMode.CLAMP); glowOf = color }
            p.shader = glow; c.drawRect(0f, 0f, w, hh, p); done()
        }
        if (reveal > 0) {
            val a = (255 * reveal).toInt(); box.set(picture)
            p.color = alpha(0x08090B, a); c.drawRoundRect(box, 12 * dp, 12 * dp, p)
            if (wait.isNotEmpty()) text(c, wait, picture.centerX(), picture.centerY(), min(15 * dp, hh * .042f), alpha(0xB4B6BF, a), false, picture.width() * .9f)
            box.inset(-.7f * dp, -.7f * dp); line(1.4f * dp, box.top, box.bottom, alpha(if (sat) color else 0xFFFFFF, (a * if (sat) .56f else .19f).toInt())); c.drawRoundRect(box, 12 * dp, 12 * dp, p); done()
        }
        // 어깨 버튼(바깥 모서리가 둥근 트리거)과 SELECT · START
        for (a in list) {
            val on = bits and a.bit != 0; val small = a.bit == SEL || a.bit == ST; val h = a.r.height(); val q = if (small) h / 2 else h * .62f; val e = if (small) h / 2 else h * .26f
            box.set(a.r); if (on) box.offset(0f, (if (small) 1 else 2) * dp)
            path.rewind(); path.addRoundRect(box, (if (a.bit == L2) q else e).let { l -> (if (a.bit == R2) q else e).let { r -> floatArrayOf(l, l, r, r, e, e, e, e) } }, Path.Direction.CW)
            fill(box.top, box.bottom, if (on) k else hex(0xFF3F434D), if (on) k else hex(0xFF23252B)); lift((if (on) 1 else if (small) 2 else 4) * dp, (if (on) 3 else if (small) 6 else 9) * dp); c.drawPath(path, p); done()
            if (!on) { line(1.4f * dp, box.top, box.bottom, 0x38FFFFFF, 0x05FFFFFF); c.save(); c.clipPath(path); c.drawPath(path, p); c.restore(); done() }
            val l = keys[a.i] ?: ""; val z = if (small) min(12.5f * dp, box.width() * .17f) else min(19 * dp, h * .36f); val two = l.isNotEmpty() && !small
            text(c, a.n, box.centerX(), box.centerY() - if (two) z * .5f else 0f, z, if (on) ink(k) else white)
            if (two) text(c, l, box.centerX(), box.centerY() + z * .66f, z * .7f, if (on) ink(k) else hex(0xFFB4B6BF), false, box.width() - 14 * dp)
        }
        // 스틱 자리와 여덟 방향
        disc(c, dx, cy, rad, hex(0xFF07080A), hex(0xFF383B44)); disc(c, dx, cy, rad * .965f, hex(0xFF0B0C0F), hex(0xFF1A1C21))
        val dir = bits and (UP or DN or LF or RT)
        for (i in 0..7) {
            val on = DIRS[i] == dir; val z = rad * .075f
            c.save(); c.rotate(i * 45f, dx, cy); c.translate(dx + rad * .83f, cy)
            if (i % 2 == 1) { p.color = if (on) k else hex(0xFF5D606A); if (on) lift(0f, 14 * dp, k); c.drawCircle(0f, 0f, rad * (if (on) .045f else .022f), p) }
            else {
                path.rewind(); path.moveTo(-z * .45f, -z); path.lineTo(z * .5f, 0f); path.lineTo(-z * .45f, z)
                line(rad * (if (on) .05f else .034f), 0f, 1f, if (on) k else hex(0xFF8B8E99)); p.strokeCap = Paint.Cap.ROUND; p.strokeJoin = Paint.Join.ROUND; if (on) lift(0f, 14 * dp, k); c.drawPath(path, p)
            }
            done(); c.restore()
        }
        val h = hold.values.firstOrNull { it.kind == 'd' }; var tx = dx; var ty = cy
        if (h != null) { val e = max(1f, hypot(h.x - dx, h.y - cy)); val m = min(1f, rad * .3f / e); tx += (h.x - dx) * m; ty += (h.y - cy) * m }
        val kr = rad * .5f
        fill(ty - kr, ty + kr, hex(0xFF565B67), hex(0xFF1E2026)); lift(rad * .07f, rad * .16f); c.drawCircle(tx, ty, kr, p); done()
        ring(c, tx, ty, kr - 1.5f * dp, 3 * dp, if (h != null) k else if (sat) alpha(color, 0x99) else 0x2EFFFFFF)
        disc(c, tx, ty, kr * .78f, hex(0xFF17191D), hex(0xFF3B3F49)); disc(c, tx, ty, kr * .72f, hex(0xFF23262C), hex(0xFF31343C))
        // A B X Y
        for (f in face) {
            val (n, at, hue) = when (f.first) { A -> Triple("A", 0, 0xFF4FD283); X -> Triple("X", 1, 0xFF559FFF); B -> Triple("B", 8, 0xFFFF6161); else -> Triple("Y", 9, 0xFFFFC94D) }
            val u = hue.toInt(); val on = bits and f.first != 0; val q = br * (if (on) .95f else 1f); val x = fx + f.second * bo; val y0 = cy + f.third * bo; val y = y0 + (if (on) 2 * dp else 0f); val l = keys[at] ?: ""
            disc(c, x, y0, br * 1.09f, hex(0xFF08090B), hex(0xFF33363E))
            fill(y - q, y + q, if (on) u else hex(0xFF4A4E59), if (on) u else hex(0xFF1F2127)); if (on) lift(0f, 22 * dp, u) else lift(rad * .04f, rad * .09f); c.drawCircle(x, y, q, p); done()
            if (!on) ring(c, x, y, q - .9f * dp, 1.8f * dp, 0x4DFFFFFF, 0x08FFFFFF)
            text(c, n, x, y - if (l.isEmpty()) 0f else q * .2f, q * if (l.isEmpty()) .95f else .76f, if (on) hex(0xFF101114) else u)
            if (l.isNotEmpty()) text(c, l, x, y + q * .47f, q * .34f, if (on) hex(0xFF101114) else hex(0xFFD3D5DC), false, q * 1.5f)
        }
        // 백호 = 메뉴
        fill(my - mr, my + mr, hex(0xFF454954), hex(0xFF24262C)); lift(2 * dp, 8 * dp); c.drawCircle(mid, my, mr, p); done()
        ring(c, mid, my, mr - .8f * dp, 1.6f * dp, if (sat) alpha(color, 0xB0) else 0x30FFFFFF)
        p.isFilterBitmap = true; p.color = Color.WHITE; box.set(mid - mr * .68f, my - mr * .68f, mid + mr * .68f, my + mr * .68f); c.drawBitmap(tiger, null, box, p)
        // 내 자리
        if (reveal < 1) {
            val a = (255 * (1 - reveal)).toInt(); val y = hh * .38f
            if (sat) { text(c, "P$seat", mid, y, min(hh * .25f, cw * .52f), alpha(color, a)); text(c, line, mid, y + hh * .165f, min(16 * dp, hh * .044f), alpha(0xE2E3E8, a), false, cw) }
            else text(c, line, mid, y + hh * .04f, min(17 * dp, hh * .048f), alpha(0xB4B6BF, a), false, cw)
        }
        if (reveal > 0) {
            val a = (255 * reveal).toInt(); val y = (picture.bottom + chip.top) / 2; val z = min(min(17 * dp, hh * .05f), (chip.top - picture.bottom) * .7f)
            if (z > 6 * dp) text(c, if (sat) "P$seat  ·  $line" else line, mid, y, z, alpha(if (sat) color else 0xB4B6BF, a), true, cw)
        }
        if (flip.isNotEmpty() && chip.height() > 14 * dp) {
            p.color = 0x1AFFFFFF; c.drawRoundRect(chip, chip.height() / 2, chip.height() / 2, p)
            text(c, flip, mid, chip.centerY(), min(13.5f * dp, chip.height() * .46f), hex(0xFFD3D5DC), false, chip.width() - 20 * dp)
        }
    }
}
