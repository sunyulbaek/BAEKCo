// 맥과의 연결. 아는 주소를 한꺼번에 시도해 먼저 열리는 길로 붙고, 끊기면 스스로 다시 붙는다.
package com.baekcode.baekco

import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.Semaphore
import java.security.MessageDigest
import android.content.SharedPreferences
import android.os.Handler
import android.os.Looper
import org.json.JSONObject
import java.io.DataInputStream
import java.net.InetSocketAddress
import java.net.Socket
import java.nio.ByteBuffer
import java.util.concurrent.CountDownLatch
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicReference
import kotlin.concurrent.thread

/** 이 폰이 기억하는 맥 */
class Mac(val key: String, @Volatile var hosts: List<String>, @Volatile var name: String) {
    val tag by lazy { MessageDigest.getInstance("SHA-256").digest("baekco-find:$key".toByteArray()).take(8).joinToString("") { "%02x".format(it) } }
}

class MacLink(private val prefs: SharedPreferences, c: android.content.Context) {
    interface Listener {
        fun onState(s: State)
        fun onSlide(j: JSONObject)
        fun onInfo(j: JSONObject)
        fun onPing(ms: Int)
        fun onPad(j: JSONObject)
        /** 근처의 맥 목록이 바뀜 */
        fun onNear()
    }
    enum class State { NEW, OFF, SEARCHING, ON }

    var listener: Listener? = null
    @Volatile var video: ((config: Boolean, data: ByteArray) -> Unit)? = null
    @Volatile private var alive: Thread? = null
    @Volatile private var out: LinkedBlockingQueue<ByteArray>? = null
    @Volatile private var sock: Socket? = null
    @Volatile private var want = false
    @Volatile private var game = false
    @Volatile private var screen = 0; @Volatile private var seeing = false
    private val main = Handler(Looper.getMainLooper())
    var state = State.NEW; private set

    // ---- 기억하는 맥 ----
    val macs = java.util.concurrent.CopyOnWriteArrayList<Mac>()
    @Volatile var active: Mac? = null; private set
    val paired get() = active != null
    /** 지금 이어진 주소 */
    @Volatile var via = ""; private set
    /** 지금 이어진 맥의 주소:포트 */
    val gate get() = sock?.takeIf { state == State.ON }?.let { s -> s.inetAddress?.hostAddress?.let { it to s.port } }
    /** 사용자가 연결을 꺼 두었나 */
    var off get() = prefs.getBoolean("off", false)
        set(v) { prefs.edit().putBoolean("off", v).apply(); if (v) { stop(); finder.stop(); near.clear(); set(State.OFF) } else start() }
    private fun clean(h: List<String>) = h.filter { it.contains(":") }.distinct().take(8)
    @Synchronized private fun save() {
        val a = org.json.JSONArray(); macs.forEach { a.put(JSONObject().put("k", it.key).put("hosts", it.hosts.joinToString(",")).put("name", it.name)) }
        prefs.edit().putString("macs", a.toString()).putString("k", active?.key ?: "").remove("hosts").apply()
    }
    private fun load() {
        runCatching { val a = org.json.JSONArray(prefs.getString("macs", "[]")); for (i in 0 until a.length()) a.getJSONObject(i).let { macs += Mac(it.getString("k"), clean(it.optString("hosts").split(",")), it.optString("name")) } }
        val k = prefs.getString("k", "")!!
        if (k.isNotEmpty() && macs.none { it.key == k }) macs += Mac(k, clean(prefs.getString("hosts", "")!!.split(",")), "")      // 예전 판에서 쓰던 맥
        active = macs.firstOrNull { it.key == k } ?: macs.firstOrNull()
    }
    fun pair(key: String, hosts: String, name: String = "") {
        val h = clean(hosts.split(",")); val m = macs.firstOrNull { it.key == key }
        if (m != null) { m.hosts = clean(h + m.hosts); if (name.isNotEmpty()) m.name = name; use(m) }
        else { if (name.isNotEmpty()) macs.removeAll { it.name == name && it.hosts.any { o -> !o.startsWith("127.") && o in h } }; Mac(key, h, name).let { macs += it; use(it) } }
    }
    fun use(m: Mac, byUser: Boolean = true) {
        if (byUser) settled = true
        stop(); active = m; save(); prefs.edit().putBoolean("off", false).apply(); via = ""; go()
    }
    fun forget(m: Mac) { macs.remove(m); if (m === active) { stop(); active = null; save(); set(State.NEW); listener?.onNear(); finder.listen() } else { save(); listener?.onNear() } }
    // ---- 찾기 ----
    val near = LinkedHashMap<String, Found>()
    private val finder: MacFinder = MacFinder(c, ::found, { n -> if (near.values.removeAll { it.name == n }) listener?.onNear() }) { kick.release(); sock?.let { s -> thread { runCatching { s.close() } } } }
    init { load() }
    /** 홈 화면을 보는 동안은 이어져 있어도 다른 맥을 계속 찾는다 */
    var browsing = false; set(v) { if (field == v) return; field = v; if (state == State.ON) { if (v) finder.listen() else finder.hush() } }
    /** 이어졌거나 사용자가 골랐으면, 다른 맥으로 저절로 옮겨 가지 않는다 */
    private var settled = false
    private val kick = Semaphore(0)
    @Volatile private var race: Race? = null
    fun known(f: Found) = macs.firstOrNull { it.tag == f.tag }
    private fun found(f: Found) {
        near[f.tag.ifEmpty { f.host }] = f; listener?.onNear()
        val m = known(f) ?: return; val a = active
        if (m !== a) {
            m.hosts = clean(listOf(f.host) + m.hosts); save()
            // 앱을 열었는데 쓰던 맥은 없고 기억하는 다른 맥이 곁에 있으면 그 맥과 잇는다
            if (state != State.ON && !settled) main.postDelayed({ if (state == State.SEARCHING && !settled && alive != null && active === a) use(m, false) }, 3000)
            return
        }
        if (state == State.ON) return
        m.hosts = clean(listOf(f.host) + m.hosts); save(); val r = race; if (r != null) r.run(f.host, 0) else kick.release()
    }
    fun search(done: () -> Unit) { kick.release(); finder.scan(done) }
    /** 처음 연결: 맥에서 [허용]을 누르면 열쇠를 받는다 */
    fun ask(f: Found, name: String, code: String, still: () -> Boolean, done: (Boolean) -> Unit) = thread {
        val j = finder.get(f.host, "/pair?code=$code&name=" + java.net.URLEncoder.encode(name, "UTF-8").replace("+", "%20"), 40_000); val k = j?.optString("k") ?: ""
        main.post { if (k.isNotEmpty() && still()) pair(k, (listOf(f.host) + j!!.optString("hosts").split(",")).joinToString(","), f.name); done(k.isNotEmpty()) }
    }
    /** 앱을 열 때 */
    fun start() { settled = false; if (off) { set(State.OFF); return }; go() }
    private fun go() {
        finder.start()
        if (alive != null) return
        if (!paired) { set(State.NEW); return }
        val t = Thread({ loop() }, "mac"); alive = t; t.start()
    }
    /** 마지막 인사(조이스틱 나감)가 전해질 틈을 주고 끊는다 */
    fun postStop() { finder.stop(); val t = alive; val s = sock; val o = out; alive = null; out = null; if (o == null) { runCatching { s?.close() }; return }; thread { Thread.sleep(120); runCatching { s?.close() } }; if (t == null) runCatching { s?.close() } }
    fun stop() { alive = null; runCatching { sock?.close() }; out = null }

    fun cmd(s: String) = send('C', s.toByteArray())
    fun wantVideo(on: Boolean) { want = on; send('W', byteArrayOf(if (on) 1 else 0)) }
    /** 게임 화면에서 내 자리만 보기 */
    fun wantGame(on: Boolean) { game = on; send('Y', byteArrayOf(if (on) 1 else 0)) }
    /** 트랙패드로 쓸 모니터. 0이면 그만. 화면을 숨겨도 움직임은 보낼 수 있다 */
    fun wantScreen(id: Int) { screen = id; track() }
    fun seeScreen(on: Boolean) { seeing = on; track() }
    private fun track() = send('T', ByteBuffer.allocate(5).putInt(screen).put(if (seeing) 1 else 0).array())
    /** 서버: 맥이 아는 서버 목록을 받거나(list), 이 폰을 등록해 달라고 한다(join) */
    fun servers(t: String, key: String, name: String) = send('R', JSONObject().put("t", t).put("key", key).put("name", name).toString().toByteArray())
    fun type(o: JSONObject) = send('B', o.toString().toByteArray())
    fun move(b: ByteArray) = send('M', b)
    @Volatile var cursor: ((Float, Float) -> Unit)? = null
    fun ack(seq: ByteArray) = send('A', seq)
    fun input(b: ByteArray) = send('E', b)
    // 조이스틱: 들어옴, 버튼, 나감
    fun padJoin(id: String, name: String) = send('N', JSONObject().put("id", id).put("name", name).toString().toByteArray())
    fun pad(bits: Int) = send('G', ByteBuffer.allocate(4).putInt(bits).array())
    fun padLeave() = send('X', ByteArray(0))
    private fun send(t: Char, d: ByteArray) {
        out?.offer(ByteBuffer.allocate(5 + d.size).putInt(d.size + 1).put(t.code.toByte()).put(d).array())
    }
    private fun set(s: State) = main.post { state = s; listener?.onState(s) }

    private fun loop() {
        val me = Thread.currentThread()
        set(State.SEARCHING)
        val m = active ?: return
        while (alive === me) {
            val s = connect(m)
            if (alive !== me) { runCatching { s?.close() }; return }
            if (s != null) { main.post { if (alive === me && !browsing) finder.hush() }; runCatching { talk(s, me, m) }; main.post { if (alive === me) finder.listen() } }
            runCatching { s?.close() }
            if (alive !== me) return
            if (s != null) set(State.SEARCHING)
            kick.tryAcquire(if (s != null) 60 else 350, TimeUnit.MILLISECONDS); kick.drainPermits()      // 네트워크가 바뀌거나 맥이 보이면 바로 다시
        }
    }
    /** 아는 주소를 거의 동시에 두드려 가장 먼저 답한 길을 쓴다. 도중에 찾은 주소도 끼어든다 */
    private inner class Race(private val key: String) {
        val won = AtomicReference<Socket?>(null); val first = CountDownLatch(1); val left = AtomicInteger(1); val tried = HashSet<String>()
        fun run(h: String, wait: Long) {
            synchronized(tried) { if (!tried.add(h)) return }
            left.incrementAndGet()
            thread {
                val s = Socket()
                try {
                    if (!first.await(wait, TimeUnit.MILLISECONDS)) {
                        val ip = h.substringBeforeLast(":"); finder.route(s, ip); s.tcpNoDelay = true
                        s.connect(InetSocketAddress(ip, h.substringAfterLast(":").toInt()), 2500)
                        s.soTimeout = 2500
                        s.getOutputStream().write("GET /app?k=$key HTTP/1.1\r\nHost: baekco\r\n\r\n".toByteArray())
                        val sb = StringBuilder(); val ins = s.getInputStream()
                        while (!sb.endsWith("\r\n\r\n")) { val c = ins.read(); if (c < 0) break; sb.append(c.toChar()); if (sb.length > 2000) break }
                        if (sb.startsWith("HTTP/1.1 101") && won.compareAndSet(null, s)) first.countDown() else s.close()
                    }
                } catch (_: Exception) { runCatching { s.close() } } finally { end() }
            }
        }
        fun end() { if (left.decrementAndGet() == 0) first.countDown() }
    }
    private fun connect(m: Mac): Socket? {
        val r = Race(m.key); race = r; val t0 = System.nanoTime()
        m.hosts.forEachIndexed { i, h -> r.run(h, i * 40L) }
        r.end(); r.first.await(2600, TimeUnit.MILLISECONDS); race = null
        // 늦게 붙은 길은 버린다
        val w = r.won.get() ?: if (r.won.compareAndSet(null, Socket())) null else r.won.get()
        r.first.countDown()
        if (w != null) android.util.Log.i("BAEKCo", "link up ${(System.nanoTime() - t0) / 1_000_000} ms")
        return w
    }
    private fun talk(s: Socket, me: Thread, m: Mac) {
        sock = s; via = s.inetAddress?.hostAddress ?: ""; s.soTimeout = 4000
        val q = LinkedBlockingQueue<ByteArray>(); out = q
        val writer = thread {
            try {
                val o = s.getOutputStream()
                while (true) {
                    val b = q.poll(1500, TimeUnit.MILLISECONDS)
                    if (s.isClosed) break
                    o.write(b ?: ByteBuffer.allocate(13).putInt(9).put('P'.code.toByte()).putLong(System.nanoTime()).array())
                }
            } catch (_: Exception) { runCatching { s.close() } }
        }
        send('P', ByteBuffer.allocate(8).putLong(System.nanoTime()).array())
        if (want) wantVideo(true)
        if (game) wantGame(true)
        if (screen != 0) track()
        main.post { if (alive === me) { settled = true; state = State.ON; listener?.onState(State.ON) } }
        var pinged = 0L
        try {
            val d = DataInputStream(s.getInputStream().buffered(1 shl 16))
            while (alive === me) {
                val n = d.readInt(); if (n < 1 || n > 1 shl 24) break
                val t = d.readByte().toInt().toChar(); val b = ByteArray(n - 1); d.readFully(b)
                when (t) {
                    'J' -> json(b)?.let { j -> main.post { listener?.onSlide(j) } }
                    'I' -> json(b)?.let { j ->
                        // 맥 주소가 바뀌면 새 주소를 앞에 두고, 예전 주소도 몇 개 남긴다
                        j.optJSONArray("hosts")?.let { a ->
                            val fresh = (0 until a.length()).map { a.getString(it) }
                            if (fresh.isNotEmpty()) m.hosts = clean(fresh + m.hosts)
                        }
                        j.optString("mac").let { if (it.isNotEmpty()) m.name = it }; save()
                        main.post { if (alive === me) listener?.onInfo(j) }
                    }
                    'K' -> json(b)?.let { j -> main.post { listener?.onPad(j) } }
                    'U' -> if (b.size == 8) { val q = ByteBuffer.wrap(b); val x = q.float; val y = q.float; main.post { cursor?.invoke(x, y) } }
                    'F' -> video?.invoke(true, b)
                    'V' -> { ack(b.copyOf(4)); video?.invoke(false, b) }
                    'P' -> {
                        val ms = ((System.nanoTime() - ByteBuffer.wrap(b).long) / 1_000_000).toInt()
                        main.post { listener?.onPing(ms) }
                        if (System.nanoTime() - pinged > 0) { pinged = System.nanoTime(); main.postDelayed({ if (out === q) send('P', ByteBuffer.allocate(8).putLong(System.nanoTime()).array()) }, 2000) }
                    }
                }
            }
        } finally { if (out === q) out = null; runCatching { s.close() }; writer.interrupt() }
    }
    private fun json(b: ByteArray) = if (b.isEmpty()) null else runCatching { JSONObject(String(b)) }.getOrNull()
}
