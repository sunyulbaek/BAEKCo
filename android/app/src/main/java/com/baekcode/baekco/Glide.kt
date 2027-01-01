// 짧은 움직임. 절전 모드에서는 시스템이 애니메이션을 0초로 만들어 화면이 뚝 바뀌므로 시간을 직접 잰다.
// 사용자가 '애니메이션 삭제'를 켠 경우에는 따른다.
package com.baekcode.baekco

import android.content.Context
import android.os.PowerManager
import android.os.SystemClock
import android.provider.Settings
import android.view.View
import android.view.animation.PathInterpolator

class Glide(private val v: View, private val ms: Long, private val step: (Float) -> Unit, private val end: () -> Unit = {}) : Runnable {
    private val t0 = SystemClock.uptimeMillis(); private var on = true
    init {
        val c = v.context; val off = Settings.Global.getFloat(c.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f && !(c.getSystemService(Context.POWER_SERVICE) as PowerManager).isPowerSaveMode
        if (off) { on = false; step(1f); end() } else run()
    }
    override fun run() {
        if (!on) return
        val x = ((SystemClock.uptimeMillis() - t0).toFloat() / ms).coerceAtMost(1f); step(CURVE.getInterpolation(x))
        if (x < 1f) v.postOnAnimation(this) else { on = false; end() }
    }
    fun cancel() { on = false; v.removeCallbacks(this) }
    private companion object { val CURVE = PathInterpolator(.3f, 0f, .1f, 1f) }
}
