// 마스코트 '백호'. 맥 앱과 같은 그림(100x100 좌표). 이어지면 눈을 뜨고, 끊기면 감는다.
package com.baekcode.baekco

import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.view.View

class TigerView(c: Context) : View(c) {
    enum class Mood { AWAKE, ASLEEP, SEARCHING }
    /** 흰 카드 위에서는 테두리를 그린다 */
    var outline = false; set(v) { if (field != v) { field = v; invalidate() } }
    var mood = Mood.ASLEEP; set(v) { if (field == v) return; field = v; lids(if (v == Mood.AWAKE) 1f else 0f, 320); tick() }
    private var open = 0f; private var signal = 0; private var move: Glide? = null
    private val p = Paint(Paint.ANTI_ALIAS_FLAG); private val path = Path(); private val r = RectF(); private val head = Path()
    init {
        head.addRoundRect(9f, 19f, 91f, 90f, 37f, 35f, Path.Direction.CW)
        for (x in floatArrayOf(23f, 77f)) head.op(Path().apply { addCircle(x, 25f, 14.5f, Path.Direction.CW) }, Path.Op.UNION)
        importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO
    }
    private fun lids(to: Float, ms: Long, end: () -> Unit = {}) { move?.cancel(); val a = open; move = Glide(this, ms, { open = a + (to - a) * it; invalidate() }, end) }
    fun blink() { if (mood == Mood.AWAKE) lids(0f, 90) { if (mood == Mood.AWAKE) lids(1f, 140) } }
    private val beat = Runnable { if (mood == Mood.SEARCHING) signal = (signal + 1) % 4 else blink(); invalidate(); tick(false) }
    private fun tick(fresh: Boolean = true) {
        removeCallbacks(beat); if (fresh) { signal = if (mood == Mood.AWAKE) 3 else 0; invalidate() }
        if (isAttachedToWindow && windowVisibility == VISIBLE) when (mood) { Mood.SEARCHING -> postDelayed(beat, 350); Mood.AWAKE -> postDelayed(beat, 3800); else -> {} }
    }
    override fun onAttachedToWindow() { super.onAttachedToWindow(); tick() }
    override fun onDetachedFromWindow() { removeCallbacks(beat); move?.cancel(); super.onDetachedFromWindow() }
    override fun onWindowVisibilityChanged(v: Int) { super.onWindowVisibilityChanged(v); if (v == VISIBLE) tick() else removeCallbacks(beat) }

    private fun fill(c: Int) { p.style = Paint.Style.FILL; p.color = c }
    private fun line(c: Int, w: Float) { p.style = Paint.Style.STROKE; p.color = c; p.strokeWidth = w; p.strokeCap = Paint.Cap.ROUND; p.strokeJoin = Paint.Join.ROUND }
    private fun Canvas.oval(x: Float, y: Float, rx: Float, ry: Float) { r.set(x - rx, y - ry, x + rx, y + ry); drawOval(r, p) }
    override fun onDraw(c: Canvas) {
        val k = minOf(width, height) / 100f; c.translate((width - 100 * k) / 2, (height - 100 * k) / 2); c.scale(k, k)
        fill(-1); c.drawPath(head, p); if (outline) { line(INK, 3f); c.drawPath(head, p) }
        fill(0xD9FF9EA8.toInt()); c.oval(22.5f, 24.5f, 7f, 7f); c.oval(77.5f, 24.5f, 7f, 7f)
        for (i in 0..2) { val q = 7.5f + i * 7.2f; line(if (i < signal) INK else 0x29121217, 4.4f); r.set(50 - q, 49 - q, 50 + q, 49 + q); c.drawArc(r, -128f, 76f, false, p) }
        for (s in intArrayOf(1, -1)) {
            line(INK, 4.2f); c.drawLine(50 + s * 38.5f, 50f, 50 + s * 28.5f, 52.5f, p); c.drawLine(50 + s * 38.5f, 60f, 50 + s * 30f, 60.5f, p)
            fill(0xBFFF9EA8.toInt()); c.oval(50 + s * 27f, 70f, 5.4f, 3.4f)
            val x = 50 + s * 17f
            if (open < .12f) { line(INK, 3.4f); path.rewind(); path.moveTo(50 + s * 11.5f, 59f); path.quadTo(x, 64.5f, 50 + s * 22.5f, 59f); c.drawPath(path, p) }
            else {
                c.save(); c.scale(1f, open, x, 60.5f)
                fill(INK); c.oval(x, 59f, 6.2f, 7.2f); fill(0xFF338FFF.toInt()); c.oval(x, 60.6f, 4.3f, 4.9f); fill(INK); c.oval(x, 60f, 2.7f, 3.4f); fill(-1); c.oval(x + 2, 56.2f, 2.2f, 2.2f); c.restore()
            }
        }
        path.rewind(); path.moveTo(45.6f, 67.5f); path.lineTo(54.4f, 67.5f); path.lineTo(50f, 71.8f); path.close(); fill(PINK); c.drawPath(path, p); line(PINK, 2.6f); c.drawPath(path, p)
        path.rewind(); path.moveTo(50f, 73f); path.quadTo(48.5f, 79.5f, 42.5f, 76f); path.moveTo(50f, 73f); path.quadTo(51.5f, 79.5f, 57.5f, 76f); line(INK, 2.8f); c.drawPath(path, p)
    }
    private companion object { const val INK = 0xFF121217.toInt(); const val PINK = 0xFFFF9EA8.toInt() }
}

/** 연결 켜고 끄는 스위치 */
class Toggle(c: Context, private val onTrack: Int, private val offTrack: Int, private val onKnob: Int) : View(c) {
    private val p = Paint(Paint.ANTI_ALIAS_FLAG); private var at = 0f; private var move: Glide? = null; private var first = true
    var on = false; set(v) { if (field == v && !first) return; field = v; val a = at; val b = if (v) 1f else 0f; move?.cancel(); if (first) { first = false; at = b; invalidate() } else move = Glide(this, 200, { at = a + (b - a) * it; invalidate() }) }
    override fun onDraw(c: Canvas) {
        val h = height.toFloat(); val w = width.toFloat(); val g = h * .11f
        p.color = offTrack; c.drawRoundRect(0f, 0f, w, h, h / 2, h / 2, p); p.color = onTrack; p.alpha = (255 * at).toInt(); c.drawRoundRect(0f, 0f, w, h, h / 2, h / 2, p)
        p.color = if (at > .5f) onKnob else -1; c.drawCircle(h / 2 + (w - h) * at, h / 2, h / 2 - g, p)
    }
}
