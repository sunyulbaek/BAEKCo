// 리눅스 서버에 직접 접속한다(맥을 거치지 않는다). 열쇠는 안드로이드 키스토어에서 만들어져 폰 밖으로 나가지 않는다.
package com.baekcode.baekco

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import com.jcraft.jsch.ChannelExec
import com.jcraft.jsch.HostKey
import com.jcraft.jsch.HostKeyRepository
import com.jcraft.jsch.Identity
import com.jcraft.jsch.JSch
import com.jcraft.jsch.Session
import com.jcraft.jsch.UserInfo
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.DataInputStream
import java.io.DataOutputStream
import java.io.OutputStream
import java.math.BigInteger
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.security.MessageDigest
import java.security.PrivateKey
import java.security.Signature
import java.security.interfaces.ECPublicKey
import java.security.spec.ECGenParameterSpec
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.zip.Deflater
import kotlin.concurrent.thread

/** 서버 한 곳. name 은 맥에서 온 이름, nick 은 이 폰에서 바꾼 이름 */
class Box(val id: String, val name: String, val host: String, val user: String, val port: Int, val keys: List<String>, var gui: Boolean) {
    /** 맥과 폰이 같은 서버를 알아보는 열쇠 */
    val key get() = "$user@$host:$port"
    var info: JSONObject? = null; var down: String? = null; var busy = false
    fun json() = JSONObject().put("id", id).put("name", name).put("host", host).put("user", user).put("port", port).put("gui", gui).put("keys", JSONArray(keys))
    companion object {
        fun list(s: String?): List<Box> = runCatching { val a = JSONArray(s ?: "[]"); (0 until a.length()).map { a.getJSONObject(it) }.map { j ->
            val k = j.optJSONArray("keys"); Box(j.getString("id"), j.optString("name"), j.getString("host"), j.getString("user"), j.optInt("port", 22), (0 until (k?.length() ?: 0)).map { k!!.getString(it) }, j.optBoolean("gui")) } }.getOrDefault(emptyList())
    }
}

object PhoneKey {
    private const val NAME = "baekco-ssh"; private const val ALG = "ecdsa-sha2-nistp256"
    private val store by lazy { KeyStore.getInstance("AndroidKeyStore").apply { load(null) } }
    @Synchronized private fun entry(): Pair<PrivateKey, ECPublicKey> {
        if (!store.containsAlias(NAME)) KeyPairGenerator.getInstance(KeyProperties.KEY_ALGORITHM_EC, "AndroidKeyStore").apply {
            initialize(KeyGenParameterSpec.Builder(NAME, KeyProperties.PURPOSE_SIGN).setAlgorithmParameterSpec(ECGenParameterSpec("secp256r1")).setDigests(KeyProperties.DIGEST_SHA256).build()) }.generateKeyPair()
        return store.getKey(NAME, null) as PrivateKey to store.getCertificate(NAME).publicKey as ECPublicKey
    }
    private fun pack(f: DataOutputStream.() -> Unit) = ByteArrayOutputStream().also { DataOutputStream(it).f() }.toByteArray()
    private fun DataOutputStream.str(b: ByteArray) { writeInt(b.size); write(b) }
    private fun fixed(n: BigInteger): ByteArray { val b = n.toByteArray(); return if (b.size >= 32) b.copyOfRange(b.size - 32, b.size) else ByteArray(32 - b.size) + b }
    private val blob by lazy { val w = entry().second.w; pack { str(ALG.toByteArray()); str("nistp256".toByteArray()); str(byteArrayOf(4) + fixed(w.affineX) + fixed(w.affineY)) } }
    /** 서버에 등록할 공개 열쇠 */
    val line by lazy { "$ALG " + Base64.encodeToString(blob, Base64.NO_WRAP) }
    /** 맥의 허용 창과 견주어 볼 숫자 */
    val code by lazy { val h = MessageDigest.getInstance("SHA-256").digest(line.toByteArray()); "%06d".format((h.take(4).fold(0L) { a, b -> a shl 8 or (b.toLong() and 0xff) }) % 1_000_000) }
    val identity = object : Identity {
        override fun setPassphrase(p: ByteArray?) = true
        override fun getPublicKeyBlob() = blob
        override fun getSignature(d: ByteArray): ByteArray {
            val der = Signature.getInstance("SHA256withECDSA").run { initSign(entry().first); update(d); sign() }
            // DER(30 len 02 len r 02 len s) → SSH(mpint r, mpint s)
            var i = if (der[1].toInt() and 0x80 != 0) 3 else 2
            fun part(): ByteArray { val n = der[i + 1].toInt(); return der.copyOfRange(i + 2, i + 2 + n).also { i += 2 + n } }
            val r = part(); val s = part(); return pack { str(ALG.toByteArray()); str(pack { str(r); str(s) }) }
        }
        override fun getSignature(d: ByteArray, a: String) = getSignature(d)
        override fun getAlgName() = ALG
        override fun getName() = "BAEKCo"
        override fun isEncrypted() = false
        override fun clear() {}
        @Deprecated("") override fun decrypt() = true
    }
}

class Ssh(private val c: Context) {
    /** 직접 닿지 못할 때 지나갈 맥 (주소, 포트, 열쇠) */
    @Volatile var gate: () -> Triple<String, Int, String>? = { null }
    private val detour = ConcurrentHashMap.newKeySet<String>()
    /** 맥을 거쳐 들어간 서버인가 */
    fun viaMac(b: Box) = b.id in detour && sessions[b.id]?.isConnected == true
    /** 먼저 직접 두드리고, 안 되면 맥을 통로로 쓴다. 통로로도 SSH 암호화는 폰과 서버 사이에 그대로다 */
    private inner class Road(val b: Box) : com.jcraft.jsch.SocketFactory {
        override fun createSocket(h: String, p: Int): java.net.Socket {
            val g = gate()
            try { return java.net.Socket().apply { tcpNoDelay = true; connect(java.net.InetSocketAddress(h, p), if (g == null) 8000 else if (b.id in detour) 700 else 2500) }.also { detour.remove(b.id) } } catch (e: Exception) { if (g == null) throw e }
            val s = java.net.Socket(); try {
                s.tcpNoDelay = true; s.connect(java.net.InetSocketAddress(g!!.first, g.second), 4000); s.soTimeout = 10_000
                s.getOutputStream().write("GET /tunnel?k=${g.third}&s=${java.net.URLEncoder.encode(b.key, "UTF-8")} HTTP/1.1\r\nHost: baekco\r\n\r\n".toByteArray())
                val t = StringBuilder(); val i = s.getInputStream(); while (!t.endsWith("\r\n\r\n")) { val n = i.read(); if (n < 0 || t.length > 2000) break; t.append(n.toChar()) }
                if (!t.startsWith("HTTP/1.1 101")) throw java.net.ConnectException("tunnel"); s.soTimeout = 0; detour.add(b.id); return s
            } catch (e: Exception) { runCatching { s.close() }; throw e }
        }
        override fun getInputStream(s: java.net.Socket) = s.getInputStream()
        override fun getOutputStream(s: java.net.Socket) = s.getOutputStream()
    }
    private val sessions = ConcurrentHashMap<String, Session>()
    /** 맥이 알려 준 서버의 신원과 다르면 붙지 않는다 */
    private class Known(val b: Box) : HostKeyRepository {
        override fun check(h: String, k: ByteArray): Int { val s = Base64.encodeToString(k, Base64.NO_WRAP); return if (b.keys.any { it.substringAfter(' ') == s }) HostKeyRepository.OK else HostKeyRepository.CHANGED }
        override fun add(k: HostKey?, u: UserInfo?) {}
        override fun remove(h: String?, t: String?) {}
        override fun remove(h: String?, t: String?, k: ByteArray?) {}
        override fun getKnownHostsRepositoryID() = "BAEKCo"
        override fun getHostKey(): Array<HostKey> = emptyArray()
        override fun getHostKey(h: String?, t: String?): Array<HostKey> = emptyArray()
    }
    private fun session(b: Box): Session = synchronized(b) {
        sessions[b.id]?.let { if (it.isConnected) return it }
        val j = JSch(); j.addIdentity(PhoneKey.identity, null); j.hostKeyRepository = Known(b)
        val s = j.getSession(b.user, b.host, b.port)
        s.setConfig("StrictHostKeyChecking", "yes"); s.setConfig("PreferredAuthentications", "publickey")
        // 아는 신원의 종류만 청한다
        val t = b.keys.map { it.substringBefore(' ') }; val algs = listOf("ssh-ed25519", "ecdsa-sha2-nistp256", "rsa-sha2-512", "rsa-sha2-256").filter { a -> if (a.startsWith("rsa")) "ssh-rsa" in t else a in t }
        if (algs.isNotEmpty()) s.setConfig("server_host_key", algs.joinToString(","))
        s.setSocketFactory(Road(b)); s.serverAliveInterval = 8000; s.serverAliveCountMax = 2; s.connect(8000); sessions[b.id] = s; s
    }
    /** 처음 보는 서버의 신원만 읽는다. 사용자가 확인하기 전에는 암호를 보내지 않는다 */
    fun fingerprint(host: String, user: String, port: Int, done: (String?, String) -> Unit) = thread {
        var got: String? = null
        try { val j = JSch(); j.hostKeyRepository = object : HostKeyRepository by Known(Box("", "", host, user, port, emptyList(), false)) { override fun check(h: String, k: ByteArray): Int { got = Base64.encodeToString(k, Base64.NO_WRAP); return HostKeyRepository.CHANGED } }
            j.getSession(user, host, port).apply { setConfig("StrictHostKeyChecking", "yes"); connect(8000); disconnect() } } catch (_: Throwable) {}
        val k = got; if (k == null) { done(null, ""); return@thread }; val raw = Base64.decode(k, Base64.DEFAULT); val n = (raw[2].toInt() and 255 shl 8) or (raw[3].toInt() and 255)
        done(String(raw, 4, n) + " " + k, "SHA256:" + Base64.encodeToString(MessageDigest.getInstance("SHA-256").digest(raw), Base64.NO_WRAP or Base64.NO_PADDING))
    }
    /** 암호로 한 번 들어가 이 폰의 열쇠를 내 계정에 더한다 */
    fun enroll(b: Box, secret: String, done: (Box?, String?) -> Unit) = thread {
        try {
            val j = JSch(); j.hostKeyRepository = Known(b); val s = j.getSession(b.user, b.host, b.port); s.setPassword(secret); s.setConfig("StrictHostKeyChecking", "yes"); s.setConfig("PreferredAuthentications", "password,keyboard-interactive")
            s.userInfo = object : UserInfo, com.jcraft.jsch.UIKeyboardInteractive { override fun getPassphrase() = null; override fun getPassword() = secret; override fun promptPassword(m: String?) = true; override fun promptPassphrase(m: String?) = false; override fun promptYesNo(m: String?) = false; override fun showMessage(m: String?) {}
                override fun promptKeyboardInteractive(d: String?, n: String?, i: String?, p: Array<String>?, e: BooleanArray?) = Array(p?.size ?: 0) { secret } }
            s.connect(9000); val ch = s.openChannel("exec") as ChannelExec; val k = PhoneKey.line
            ch.setCommand("umask 077; mkdir -p ~/.ssh && f=~/.ssh/authorized_keys && touch \$f && { grep -qF '$k' \$f || { [ -z \"\$(tail -c1 \$f)\" ] || echo >> \$f; echo '$k BAEKCo-phone' >> \$f; }; } && echo done")
            val i = ch.inputStream; ch.connect(8000); val t = i.readBytes().decodeToString(); s.disconnect(); if ("done" in t) done(b, null) else done(null, "net")
        } catch (e: Throwable) { done(null, why(e)) }
    }
    fun why(e: Throwable): String { val m = (e.message ?: "") + " " + (e.cause?.message ?: ""); android.util.Log.w("BAEKCo", "ssh ${e.javaClass.simpleName} $m"); return when {
        "Auth" in m -> "auth"; "HostKey" in m || "reject" in m -> "host"; else -> "net" } }
    fun drop(b: Box) { sessions.remove(b.id)?.let { thread { runCatching { it.disconnect() } } } }
    fun dropAll() { sessions.keys.toList().forEach { k -> sessions.remove(k)?.let { s -> thread { runCatching { s.disconnect() } } } } }

    private val desk by lazy {
        val src = c.assets.open("desk.py").readBytes(); val d = Deflater(9, true); d.setInput(src); d.finish(); val o = ByteArrayOutputStream(); val b = ByteArray(8192); while (!d.finished()) o.write(b, 0, d.deflate(b)); d.end()
        Base64.encodeToString(o.toByteArray(), Base64.NO_WRAP)
    }
    private fun deskCmd(a: String) = "exec python3 -c 'import zlib,base64;exec(zlib.decompress(base64.b64decode(\"$desk\"),-15))' $a"
    /** 상태 읽기: GPU, 바탕화면을 쓸 수 있는지 */
    fun probe(b: Box, done: (JSONObject?, String?) -> Unit) = thread {
        try {
            val ch = session(b).openChannel("exec") as ChannelExec; ch.setCommand(deskCmd("probe")); val i = ch.inputStream; ch.connect(8000)
            val t = i.readBytes().decodeToString().trim().lines().lastOrNull { it.startsWith("{") }; ch.disconnect(); done(t?.let { JSONObject(it) } ?: JSONObject(), null)
        } catch (e: Throwable) { done(null, why(e)) }
    }

    /** 서버로 이어진 줄 하나. 터미널(pty) 또는 바탕화면 */
    inner class Line(private val b: Box, private val kind: String, private val got: (ByteArray) -> Unit, private val end: (String, String) -> Unit) {
        @Volatile private var ch: ChannelExec? = null; @Volatile private var closed = false; private var out: OutputStream? = null
        private val w = Executors.newSingleThreadExecutor()
        fun open(x: Int, y: Int) = thread {
            try {
                val k = session(b).openChannel("exec") as ChannelExec
                if (kind == "term") { k.setPty(true); k.setPtyType("xterm-256color", x, y, 0, 0); k.setCommand(SHELL) } else k.setCommand(deskCmd("$x $y"))
                val i = k.inputStream; out = k.outputStream; ch = k; k.connect(8000); if (closed) { k.disconnect(); return@thread }
                if (kind == "term") { end("on", ""); val z = ByteArray(32768); while (true) { val n = i.read(z); if (n < 0) break; got(z.copyOf(n)) } }
                else { val d = DataInputStream(i.buffered(1 shl 16)); while (true) { val n = try { d.readInt() } catch (_: java.io.EOFException) { break }; if (n !in 1..(1 shl 25)) break; val q = ByteArray(n); d.readFully(q); got(q) } }
                for (t in 0 until 20) { if (k.isClosed) break; Thread.sleep(50) }
                val live = sessions[b.id]?.isConnected == true; if (!closed) { if (!live || k.exitStatus < 0) { drop(b); end("lost", "") } else if (kind == "term") end("end", "") else end("err", "desk") }
            } catch (e: Throwable) { if (!closed) { val r = why(e); drop(b); if (r == "net" && ch?.isConnected == true) end("lost", "") else end("err", r) } }
        }
        fun write(d: ByteArray) { if (!closed) runCatching { w.execute { runCatching { out?.write(d); out?.flush() } } } }
        fun size(x: Int, y: Int) { runCatching { w.execute { runCatching { ch?.setPtySize(x, y, 0, 0) } } } }
        fun close() { closed = true; w.execute { runCatching { ch?.disconnect() } }; w.shutdown() }
    }
    private companion object { const val SHELL = "if command -v tmux >/dev/null 2>&1; then exec tmux -u new-session -A -s baekco \\; set mouse on \\; set status off; else exec \"\${SHELL:-/bin/sh}\" -l; fi" }
}
