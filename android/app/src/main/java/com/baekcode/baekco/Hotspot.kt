// 폰의 인터넷과 핫스팟 상태를 읽는다. 켜고 끄는 일은 안드로이드가 앱에 허용하지 않아 설정 화면을 연다.
package com.baekcode.baekco

import android.content.Context
import android.content.IntentFilter
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.provider.Settings

object Hotspot {
    const val CHANGED = "android.net.wifi.WIFI_AP_STATE_CHANGED"
    fun on(c: Context) = c.registerReceiver(null, IntentFilter(CHANGED))?.getIntExtra("wifi_state", 11) == 13
    /** wifi, mobile, other, none */
    fun source(c: Context): String {
        val m = c.getSystemService(ConnectivityManager::class.java); val n = m.getNetworkCapabilities(m.activeNetwork) ?: return "none"
        return when {
            !n.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) -> "none"
            n.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> "wifi"
            n.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> "mobile"
            else -> "other"
        }
    }
    /** 갤럭시의 'Wi-Fi 공유'가 켜져 있나. 읽지 못하면 null */
    fun canShareWifi(c: Context): Boolean? = listOf<(String) -> String?>({ Settings.Secure.getString(c.contentResolver, it) }, { Settings.System.getString(c.contentResolver, it) }, { Settings.Global.getString(c.contentResolver, it) })
        .firstNotNullOfOrNull { f -> runCatching { f("wifi_ap_wifi_sharing") }.getOrNull() }?.let { it == "1" }
}
