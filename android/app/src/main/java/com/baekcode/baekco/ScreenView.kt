// 맥의 보조 모니터를 보여주고, S펜·손가락을 맥으로 보낸다.
//  S펜: 필압까지 그대로. 펜 버튼을 누르고 쓰면 오른쪽 클릭.
//  손가락 하나: 누르기·끌기 (S펜 전용일 때는 확대한 화면 옮기기)
//  손가락 둘: 벌려서 확대, 밀어서 스크롤(확대 중에는 이동), 톡 치면 되돌리기
package com.baekcode.baekco

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Matrix
import android.graphics.SurfaceTexture
import android.media.MediaCodec
import android.media.MediaFormat
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.view.HapticFeedbackConstants
import android.view.InputDevice
import android.view.MotionEvent
import android.view.Surface
import android.view.TextureView
import java.nio.ByteBuffer
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.sin

@SuppressLint("ViewConstructor")
class ScreenView(c: Context, private val link: MacLink, private val game: Boolean = false, private val track: Boolean = false) : TextureView(c), TextureView.SurfaceTextureListener {
    var penOnly = false
    /** 손가락·펜으로 화면을 직접 만지기 */
    var direct = false
    /** 게임: 영상 크기를 처음 알았을 때와 바뀌었을 때 */
    var onSize: ((Float) -> Unit)? = null
    private fun ask(on: Boolean) = if (track) link.seeScreen(on) else if (game) link.wantGame(on) else link.wantVideo(on)
    var onZoom: ((Float) -> Unit)? = null
    var onTouchBlocked: (() -> Unit)? = null
    private var vw = 1560f; private var vh = 720f
    private var zoom = 1f; private var left = 0f; private var top = 0f
    private val dp = resources.displayMetrics.density

    // ---- 영상 풀기 ----
    private val worker = HandlerThread("video").apply { start() }
    private val h = Handler(worker.looper)
    private var codec: MediaCodec? = null
    private var config: ByteArray? = null
    private var surface: Surface? = null
    private val slots = ArrayDeque<Int>(); private val frames = ArrayDeque<ByteArray>()

    init { surfaceTextureListener = this; isOpaque = true; link.video = { cfg, d -> h.post { if (cfg) configure(d) else frame(d) } } }
    private fun configure(d: ByteArray) {
        val same = codec != null && config?.contentEquals(d) == true
        if (same) { waitKey = false; post { onSize?.invoke(vw / vh) }; return }
        config = d
        val w = ByteBuffer.wrap(d).short.toInt() and 0xffff; val hh = ByteBuffer.wrap(d, 2, 2).short.toInt() and 0xffff
        post { vw = w.toFloat(); vh = hh.toFloat(); layoutVideo(); onSize?.invoke(vw / vh) }
        open(); waitKey = false
    }
    private var waitKey = true               // 새 디코더는 완전한 장면부터 받아야 한다
    private fun close() { runCatching { codec?.stop() }; runCatching { codec?.release() }; codec = null; slots.clear(); frames.clear() }
    private fun open() {
        close(); waitKey = true
        val d = config ?: return; val s = surface ?: return
        val w = ByteBuffer.wrap(d).short.toInt() and 0xffff; val hh = ByteBuffer.wrap(d, 2, 2).short.toInt() and 0xffff
        val f = MediaFormat.createVideoFormat("video/avc", w, hh)
        f.setByteBuffer("csd-0", ByteBuffer.wrap(d.copyOfRange(4, d.size)))   // 잘라낸 버퍼는 시작 위치가 무시된다
        f.setInteger(MediaFormat.KEY_PRIORITY, 0); f.setInteger(MediaFormat.KEY_OPERATING_RATE, 120)
        if (Build.VERSION.SDK_INT >= 30) f.setInteger(MediaFormat.KEY_LOW_LATENCY, 1)
        try {
            val k = MediaCodec.createDecoderByType("video/avc")
            k.setCallback(object : MediaCodec.Callback() {
                override fun onInputBufferAvailable(m: MediaCodec, i: Int) { if (m === codec) { slots.addLast(i); feed() } }
                override fun onOutputBufferAvailable(m: MediaCodec, i: Int, b: MediaCodec.BufferInfo) { runCatching { m.releaseOutputBuffer(i, true) } }
                override fun onError(m: MediaCodec, e: MediaCodec.CodecException) { if (m === codec) { close(); ask(true) } }
                override fun onOutputFormatChanged(m: MediaCodec, f: MediaFormat) {}
            }, h)
            codec = k; k.configure(f, s, null, 0); k.start()
        } catch (e: Exception) { android.util.Log.e("BAEKCo", "decoder", e); close() }
    }
    private fun frame(d: ByteArray) { if (codec == null || waitKey) return; frames.addLast(d); feed() }
    private fun feed() {
        val k = codec ?: return
        while (slots.isNotEmpty() && frames.isNotEmpty()) {
            val i = slots.removeFirst(); val d = frames.removeFirst()
            try {
                val b = k.getInputBuffer(i)!!; b.clear(); b.put(d, 4, d.size - 4)
                k.queueInputBuffer(i, 0, d.size - 4, System.nanoTime() / 1000, 0)
            } catch (e: Exception) { close(); ask(true); return }
        }
    }
    override fun onSurfaceTextureAvailable(t: SurfaceTexture, w: Int, hh: Int) { val s = Surface(t); h.post { surface = s; open(); ask(true) }; layoutVideo() }
    override fun onSurfaceTextureSizeChanged(t: SurfaceTexture, w: Int, hh: Int) = layoutVideo()
    override fun onSurfaceTextureDestroyed(t: SurfaceTexture): Boolean { ask(false); h.post { close(); surface?.release(); surface = null; t.release() }; return false }
    override fun onSurfaceTextureUpdated(t: SurfaceTexture) {}
    fun destroy() { link.video = null; h.post { close(); worker.quitSafely() } }

    // ---- 확대·이동 ----
    private val fit get() = minOf(width / vw, height / vh)
    fun layoutVideo() {
        if (width == 0 || height == 0) return
        val w = vw * fit * zoom; val hh = vh * fit * zoom
        left = if (w <= width) (width - w) / 2 else left.coerceIn(width - w, 0f)
        top = if (hh <= height) (height - hh) / 2 else top.coerceIn(height - hh, 0f)
        setTransform(Matrix().apply { setScale(w / width, hh / height); postTranslate(left, top) }); invalidate()
    }
    fun zoomBy(f: Float, cx: Float = width / 2f, cy: Float = height / 2f) {
        val z = (zoom * f).coerceIn(1f, 8f); val r = z / zoom
        left = cx - (cx - left) * r; top = cy - (cy - top) * r; zoom = z; layoutVideo(); onZoom?.invoke(zoom)
    }
    val scale get() = zoom
    /** 맥 화면의 자리(0~1)가 이 뷰의 어디인지 */
    fun spot(x: Float, y: Float) = android.graphics.PointF(left + x * vw * fit * zoom, top + y * vh * fit * zoom)
    /** 확대해 두었으면 커서가 가장자리에 닿기 전에 따라간다 */
    fun follow(x: Float, y: Float) {
        if (zoom < 1.02f) return
        val a = spot(x, y); val mx = width * .28f; val my = height * .28f; val l = left; val t = top
        if (a.x < mx) left += mx - a.x else if (a.x > width - mx) left += width - mx - a.x
        if (a.y < my) top += my - a.y else if (a.y > height - my) top += height - my - a.y
        if (l != left || t != top) layoutVideo()
    }
    fun zoomAt(f: Float, x: Float, y: Float) { val a = if (x >= 0) spot(x, y) else android.graphics.PointF(width / 2f, height / 2f); zoomBy(f, a.x, a.y) }
    fun reset() { zoom = 1f; layoutVideo(); onZoom?.invoke(zoom) }
    /** 화면을 꽉 채우는 배율 (세로로 들었을 때 유용) */
    fun fillOrFit() {
        val fill = maxOf(width / vw, height / vh) / fit
        if (zoom > 1.02f || fill < 1.05f) reset() else zoomBy(fill)
    }

    // ---- 입력 ----
    private val buf = ByteBuffer.allocate(24 * 256)
    private fun add(kind: Int, x: Float, y: Float, p: Float = 0f, pen: Boolean = false, right: Boolean = false, a: Float = 0f, b: Float = 0f) {
        if (buf.remaining() < 24) flush()
        val w = vw * fit * zoom; val hh = vh * fit * zoom
        buf.put(kind.toByte()).put(if (right) 1 else 0).put(if (pen) 1 else 0).put(0)
        buf.putFloat((x - left) / w).putFloat((y - top) / hh).putFloat(p).putFloat(a).putFloat(b)
    }
    private fun flush() { if (buf.position() > 0) { link.input(buf.array().copyOf(buf.position())); buf.clear() } }

    /** 영상 바깥의 검은 부분은 맥으로 보내지 않는다(메뉴 막대가 눌리는 것 방지) */
    private fun inside(x: Float, y: Float) = x >= left && y >= top && x <= left + vw * fit * zoom && y <= top + vh * fit * zoom
    private var penAt = 0L; private var penDown = false; private var penRight = false
    private fun penIndex(e: MotionEvent) = (0 until e.pointerCount).firstOrNull { e.getToolType(it) == MotionEvent.TOOL_TYPE_STYLUS || e.getToolType(it) == MotionEvent.TOOL_TYPE_ERASER } ?: -1
    private fun pen(e: MotionEvent, i: Int) {
        penAt = e.eventTime; cancelFinger()
        val t = e.getAxisValue(MotionEvent.AXIS_TILT, i); val o = e.getOrientation(i)
        val tx = sin(o) * sin(t); val ty = -cos(o) * sin(t)
        when (e.actionMasked) {
            MotionEvent.ACTION_DOWN, MotionEvent.ACTION_POINTER_DOWN -> if (!penDown && inside(e.getX(i), e.getY(i))) {
                requestUnbufferedDispatch(e)
                penDown = true; penRight = e.buttonState and MotionEvent.BUTTON_STYLUS_PRIMARY != 0
                add(1, e.getX(i), e.getY(i), e.getPressure(i), true, penRight, tx, ty)
            }
            MotionEvent.ACTION_MOVE -> if (penDown) {
                for (k in 0 until e.historySize) add(2, e.getHistoricalX(i, k), e.getHistoricalY(i, k), e.getHistoricalPressure(i, k), true, penRight, tx, ty)
                add(2, e.getX(i), e.getY(i), e.getPressure(i), true, penRight, tx, ty)
            }
            MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> penUp(e.getX(i), e.getY(i))
            MotionEvent.ACTION_POINTER_UP -> if (e.actionIndex == i) penUp(e.getX(i), e.getY(i))
        }
        flush()
    }
    private fun penUp(x: Float, y: Float) { if (penDown) { penDown = false; add(3, x, y, 0f, true, penRight) } }
    override fun onHoverEvent(e: MotionEvent): Boolean {
        if (e.isFromSource(InputDevice.SOURCE_STYLUS)) {
            penAt = e.eventTime
            if (e.actionMasked == MotionEvent.ACTION_HOVER_EXIT) { if (e.buttonState == 0) add(7, e.x, e.y, 0f, true) } else if (inside(e.x, e.y)) add(4, e.x, e.y, 0f, true)
            flush()
        }
        return true
    }

    // 손가락 상태: 0 없음, 1 눌렀지만 아직 결정 전, 2 끌기, 3 화면 옮기기, 4 두 손가락 결정 전, 5 확대, 6 스크롤, 7 무시, 8 길게 누름, 9 영상 바깥
    private var st = 0; private var sx = 0f; private var sy = 0f; private var lx = 0f; private var ly = 0f
    private var span = 0f; private var span0 = 0f; private var fx = 0f; private var fy = 0f; private var fx0 = 0f; private var fy0 = 0f; private var downAt = 0L
    private val hold = Runnable {
        if (st == 1 && !penOnly) { st = 8; performHapticFeedback(HapticFeedbackConstants.LONG_PRESS); add(1, sx, sy, 1f, right = true); add(3, sx, sy, right = true); flush() }
    }
    private fun cancelFinger() { removeCallbacks(hold); if (st == 2) add(3, lx, ly); if (st != 0) st = 7 }

    @SuppressLint("ClickableViewAccessibility")
    override fun onTouchEvent(e: MotionEvent): Boolean {
        val p = penIndex(e)
        if (game || track && !direct && p < 0) return false
        if (p >= 0) { pen(e, p); if (e.actionMasked == MotionEvent.ACTION_UP || e.actionMasked == MotionEvent.ACTION_CANCEL) st = 0; return true }
        // 펜을 쓰는 동안(뗀 뒤 0.7초까지) 닿은 손바닥은 무시
        if (e.actionMasked == MotionEvent.ACTION_DOWN) { st = if (penDown || e.eventTime - penAt < 700) 7 else 0 }
        if (penDown) return true
        when (e.actionMasked) {
            MotionEvent.ACTION_DOWN -> if (st != 7) {
                st = if (inside(e.x, e.y)) 1 else 9; sx = e.x; sy = e.y; lx = sx; ly = sy; downAt = e.eventTime
                requestUnbufferedDispatch(e); if (st == 1) postDelayed(hold, 550)
            }
            MotionEvent.ACTION_POINTER_DOWN -> if ((st in 1..3 || st == 9) && e.pointerCount == 2) {
                removeCallbacks(hold); if (st == 2) { add(3, lx, ly); flush() }
                st = 4; two(e); span0 = span; fx0 = fx; fy0 = fy
            } else if (e.pointerCount > 2) st = 7
            MotionEvent.ACTION_MOVE -> move(e)
            MotionEvent.ACTION_POINTER_UP -> { if (st == 4 && e.eventTime - downAt < 300) { performHapticFeedback(HapticFeedbackConstants.CONFIRM.takeIf { Build.VERSION.SDK_INT >= 30 } ?: HapticFeedbackConstants.VIRTUAL_KEY); link.cmd("undo") }; if (st in 4..6) { if (zoom < 1.06f) reset(); st = 7 } }
            MotionEvent.ACTION_UP -> {
                removeCallbacks(hold)
                if (st == 1) { if (penOnly) onTouchBlocked?.invoke() else { add(1, sx, sy, 1f); add(3, sx, sy) } } else if (st == 2) add(3, e.x, e.y)
                flush(); st = 0
            }
            MotionEvent.ACTION_CANCEL -> { cancelFinger(); flush(); st = 0 }
        }
        return true
    }
    private fun two(e: MotionEvent) { fx = (e.getX(0) + e.getX(1)) / 2; fy = (e.getY(0) + e.getY(1)) / 2; span = hypot(e.getX(0) - e.getX(1), e.getY(0) - e.getY(1)) }
    private fun move(e: MotionEvent) {
        when (st) {
            1 -> if (hypot(e.x - sx, e.y - sy) > 7 * dp) {
                removeCallbacks(hold)
                if (penOnly) st = 3 else if (e.eventTime - downAt > 45) { st = 2; add(1, sx, sy, 1f); add(2, e.x, e.y, 1f); flush() }
                lx = e.x; ly = e.y
            }
            2 -> { for (k in 0 until e.historySize) add(2, e.getHistoricalX(k), e.getHistoricalY(k), 1f); add(2, e.x, e.y, 1f); flush(); lx = e.x; ly = e.y }
            3 -> { left += e.x - lx; top += e.y - ly; lx = e.x; ly = e.y; layoutVideo() }
            4, 5, 6 -> if (e.pointerCount >= 2) {
                val ox = fx; val oy = fy; val os = span; two(e)
                if (st == 4) {
                    if (abs(span - span0) > 18 * dp) st = 5 else if (hypot(fx - fx0, fy - fy0) > 12 * dp) st = if (zoom > 1.02f) 5 else 6
                } else if (st == 5) { left += fx - ox; top += fy - oy; if (os > 0) zoomBy(span / os, fx, fy) }
                else { val k = 1560f / (vw * fit); add(6, fx, fy, a = (fx - ox) * k, b = (fy - oy) * k); flush() }
            }
        }
    }
}
