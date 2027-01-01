// 게임 중 방해금지. 권한은 사용자가 폰 설정에서 한 번 켜 준다.
// 언제까지: play = 조이스틱을 쓰는 동안, time = 정한 시각까지, alarm = 다음 알람까지, hand = 직접 끌 때까지
package com.baekcode.baekco

import android.app.AlarmManager
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

class Quiet(private val c: Context) {
    companion object { @Volatile var playing = false }
    private val prefs = c.getSharedPreferences("app", Context.MODE_PRIVATE)
    private val nm = c.getSystemService(NotificationManager::class.java)
    private val am = c.getSystemService(AlarmManager::class.java)
    val can get() = nm.isNotificationPolicyAccessGranted
    val want get() = prefs.getBoolean("quiet", true)
    val kind get() = prefs.getString("quietKind", "play")!!
    val until get() = prefs.getLong("quietUntil", 0)
    val hours get() = prefs.getInt("quietHours", 1)
    val nextAlarm get() = am.nextAlarmClock?.triggerTime?.takeIf { it > System.currentTimeMillis() }
    private var mine get() = prefs.getBoolean("quietOn", false); set(v) { prefs.edit().putBoolean("quietOn", v).commit() }
    /** 조이스틱을 나가도 계속 켜 두나 */
    val stays get() = want && mine && (kind == "hand" || kind != "play" && System.currentTimeMillis() < until)

    fun choose(k: String, h: Int = hours) {
        val t = when (k) { "time" -> System.currentTimeMillis() + h * 3_600_000L; "alarm" -> nextAlarm ?: 0L; else -> 0L }
        prefs.edit().putBoolean("quiet", true).putString("quietKind", k).putInt("quietHours", h).putLong("quietUntil", t).commit()
        ring(); apply()
    }
    fun off() { prefs.edit().putBoolean("quiet", false).putString("quietKind", "play").putLong("quietUntil", 0).commit(); ring(); apply() }
    fun on() = choose("play")

    /** 지금 켜져 있어야 하는지 보고 맞춘다. 사용자가 켜 둔 방해금지는 건드리지 않는다 */
    fun apply() {
        if (!can) return
        runCatching {
            if ((kind == "time" || kind == "alarm") && System.currentTimeMillis() >= until) prefs.edit().putString("quietKind", "play").putLong("quietUntil", 0).commit()
            // 폰의 빠른 설정에서 직접 껐으면 그 뜻을 따른다
            if (mine && nm.currentInterruptionFilter == NotificationManager.INTERRUPTION_FILTER_ALL) { restore(); prefs.edit().putString("quietKind", "play").putLong("quietUntil", 0).commit() }
            val need = want && (playing || stays)
            if (need && !mine) {
                if (nm.currentInterruptionFilter != NotificationManager.INTERRUPTION_FILTER_ALL) return
                val o = nm.notificationPolicy; val hide = NotificationManager.Policy.SUPPRESSED_EFFECT_PEEK or NotificationManager.Policy.SUPPRESSED_EFFECT_FULL_SCREEN_INTENT
                prefs.edit().putString("quietWas", listOf(o.priorityCategories, o.priorityCallSenders, o.priorityMessageSenders, o.suppressedVisualEffects).joinToString(",")).commit(); mine = true
                nm.notificationPolicy = NotificationManager.Policy(o.priorityCategories, o.priorityCallSenders, o.priorityMessageSenders, o.suppressedVisualEffects or hide)
                nm.setInterruptionFilter(NotificationManager.INTERRUPTION_FILTER_PRIORITY)
            } else if (!need && mine) { nm.setInterruptionFilter(NotificationManager.INTERRUPTION_FILTER_ALL); restore() }
        }
    }
    private fun restore() {
        prefs.getString("quietWas", "")!!.split(",").mapNotNull { it.toIntOrNull() }.takeIf { it.size == 4 }?.let { nm.notificationPolicy = NotificationManager.Policy(it[0], it[1], it[2], it[3]) }
        mine = false
    }
    /** 정한 시각에 앱이 꺼져 있어도 풀리게 */
    fun ring() {
        val p = PendingIntent.getBroadcast(c, 1, Intent(c, QuietEnd::class.java), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        am.cancel(p); if (until > System.currentTimeMillis()) am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, until, p)
    }
}
class QuietEnd : BroadcastReceiver() {
    override fun onReceive(c: Context, i: Intent) { Quiet(c).run { apply(); ring() } }
}
