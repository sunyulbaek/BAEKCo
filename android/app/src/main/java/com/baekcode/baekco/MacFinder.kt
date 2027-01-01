// 같은 Wi-Fi 에서 맥 찾기. 맥이 알리는 신호(Bonjour)를 듣고, 신호가 막힌 공유기에서는 주소를 한 번 훑는다.
package com.baekcode.baekco

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.os.Build
import android.os.Handler
import android.os.Looper
import org.json.JSONObject
import java.net.Inet4Address
import java.net.InetSocketAddress
import java.net.Socket
import java.nio.channels.SelectionKey
import java.nio.channels.Selector
import java.nio.channels.SocketChannel
import kotlin.concurrent.thread

/** tag: 짝이 된 폰만 알아보는 표식 */
data class Found(val name: String, val host: String, val tag: String)

class MacFinder(c: Context, private val onFound: (Found) -> Unit, private val onGone: (String) -> Unit, private val onNetwork: () -> Unit) {
    private val nsd = c.getSystemService(Context.NSD_SERVICE) as NsdManager
    private val net = c.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
    private val main = Handler(Looper.getMainLooper())
    @Volatile private var wifi: Network? = null
    private var ear: NsdManager.DiscoveryListener? = null; private var watch: ConnectivityManager.NetworkCallback? = null
    private val line = ArrayDeque<NsdServiceInfo>(); private var busy = false

    fun start() {
        if (watch == null) {
            val w = object : ConnectivityManager.NetworkCallback() {
                private var first = true
                override fun onAvailable(n: Network) { wifi = n; if (!first) main.post { if (watch === this) { listen(); onNetwork() } }; first = false }
                override fun onLost(n: Network) { if (wifi == n) { wifi = null; first = false; main.post { if (watch === this) onNetwork() } } }
            }
            // 인터넷이 없는 Wi-Fi(핫스팟)도 받는다
            runCatching { net.registerNetworkCallback(NetworkRequest.Builder().addTransportType(NetworkCapabilities.TRANSPORT_WIFI).removeCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET).build(), w); watch = w }
        }
        listen()
    }
    fun stop() { hush(); watch?.let { runCatching { net.unregisterNetworkCallback(it) } }; watch = null; wifi = null }
    fun hush() { ear?.let { runCatching { nsd.stopServiceDiscovery(it) } }; ear = null; line.clear(); busy = false }
    fun listen() {
        hush()
        val e = object : NsdManager.DiscoveryListener {
            override fun onServiceFound(s: NsdServiceInfo) { main.post { if (ear === this) { line.addLast(s); next() } } }
            override fun onServiceLost(s: NsdServiceInfo) { main.post { if (ear === this) onGone(s.serviceName) } }
            override fun onDiscoveryStarted(t: String) {}
            override fun onDiscoveryStopped(t: String) {}
            override fun onStartDiscoveryFailed(t: String, e: Int) { main.post { if (ear === this) ear = null } }
            override fun onStopDiscoveryFailed(t: String, e: Int) {}
        }
        ear = e; runCatching { nsd.discoverServices("_baekco._tcp", NsdManager.PROTOCOL_DNS_SD, e) }.onFailure { ear = null }
    }
    @Suppress("DEPRECATION")
    private fun next() {
        if (busy) return; val s = line.removeFirstOrNull() ?: return; busy = true; val mine = ear
        fun done() = main.post { if (ear === mine) { busy = false; next() } }
        runCatching {
            nsd.resolveService(s, object : NsdManager.ResolveListener {
                override fun onResolveFailed(s: NsdServiceInfo, e: Int) { done() }
                override fun onServiceResolved(r: NsdServiceInfo) {
                    val a = (if (Build.VERSION.SDK_INT >= 34) r.hostAddresses else listOfNotNull(r.host)).firstOrNull { it is Inet4Address }
                    val tag = r.attributes["id"]?.let { String(it) } ?: ""
                    if (a != null) main.post { onFound(Found(r.serviceName, a.hostAddress + ":" + r.port, tag)) }
                    done()
                }
            })
        }.onFailure { done() }
    }
    /** 인터넷이 없는 Wi-Fi 에서는 안드로이드가 LTE 로 내보내므로, 집 안 주소는 Wi-Fi 로 못 박는다 */
    fun route(s: Socket, host: String) { if (local(host)) wifi?.let { n -> runCatching { n.bindSocket(s) } } }
    private fun local(h: String): Boolean { val p = h.split(".").mapNotNull { it.toIntOrNull() }; return p.size == 4 && (p[0] == 10 || p[0] == 192 && p[1] == 168 || p[0] == 172 && p[1] in 16..31) }

    /** [다시 찾기]: 같은 Wi-Fi 의 주소를 한꺼번에 두드린다 */
    fun scan(done: () -> Unit) {
        listen()
        thread {
            runCatching {
                val me = java.net.NetworkInterface.getNetworkInterfaces().toList().filter { it.isUp && (it.name.startsWith("wlan") || it.name.startsWith("swlan") || it.name.startsWith("ap")) }
                    .flatMap { it.inetAddresses.toList() }.filterIsInstance<Inet4Address>().map { it.hostAddress!! }.filter { local(it) }
                val sel = Selector.open(); val open = mutableListOf<String>()
                for (m in me) { val b = m.substringBeforeLast("."); for (i in 1..254) { val h = "$b.$i"; if (h == m) continue
                    runCatching { val ch = SocketChannel.open(); ch.configureBlocking(false); route(ch.socket(), h); if (!ch.connect(InetSocketAddress(h, 8790))) ch.register(sel, SelectionKey.OP_CONNECT, h) else { open += h; ch.close() } } } }
                val end = System.nanoTime() + 900_000_000L
                while (sel.keys().isNotEmpty()) {
                    val left = (end - System.nanoTime()) / 1_000_000; if (left <= 0) break; sel.select(left)
                    val it = sel.selectedKeys().iterator()
                    while (it.hasNext()) { val k = it.next(); it.remove(); val ch = k.channel() as SocketChannel; if (runCatching { ch.finishConnect() }.getOrDefault(false)) open += k.attachment() as String; k.cancel(); runCatching { ch.close() } }
                    sel.selectNow()
                }
                sel.keys().toList().forEach { runCatching { it.channel().close() } }; sel.close()
                for (h in open) get("$h:8790", "/hi", 1500)?.let { j -> val f = Found(j.optString("name", "Mac"), "$h:8790", j.optString("id")); main.post { onFound(f) } }
            }
            main.post(done)
        }
    }
    /** 짧은 질문 하나. 200 이 아니면 null */
    fun get(host: String, path: String, wait: Int): JSONObject? = runCatching {
        Socket().use { s ->
            val h = host.substringBeforeLast(":"); route(s, h)
            s.connect(InetSocketAddress(h, host.substringAfterLast(":").toInt()), 1500); s.soTimeout = wait
            s.getOutputStream().write("GET $path HTTP/1.1\r\nHost: baekco\r\n\r\n".toByteArray())
            val t = String(s.getInputStream().readBytes()); if (t.startsWith("HTTP/1.1 200")) JSONObject(t.substringAfter("\r\n\r\n")) else null
        }
    }.getOrNull()
}
