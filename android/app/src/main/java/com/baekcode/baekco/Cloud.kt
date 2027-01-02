// BAEKCODE 계정(HotBoard 와 같은 구글 로그인)과 서버 목록 동기화.
// 로그인은 폰의 브라우저에서 하고(PKCE), 로그인 정보는 키스토어 열쇠로 잠가 이 폰에만 둔다. 암호와 비밀 열쇠는 올리지 않는다.
package com.baekcode.baekco

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.security.KeyStore
import java.security.MessageDigest
import java.security.SecureRandom
import java.util.concurrent.Executors
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

class Cloud(private val c: Context, private val changed: () -> Unit) {
    private companion object { const val BASE = "https://wkmbimmrkmeavmzpbmrx.supabase.co"; const val KEY = "sb_publishable_vUQajB2j_IuE8qsZ4h8x5Q_Axbzc_uK"; const val BACK = "com.baekcode.baekco://auth" }
    private val p = c.getSharedPreferences("account", Context.MODE_PRIVATE); private val io = Executors.newSingleThreadExecutor(); private val main = android.os.Handler(android.os.Looper.getMainLooper())
    private class Refused(val code: Int) : Exception("http $code")
    @Volatile private var s: JSONObject? = open(p.getString("s", null))
    val on get() = s != null
    val mail: String get() = s?.optJSONObject("user")?.optString("email") ?: ""
    val name: String get() = s?.optJSONObject("user")?.optJSONObject("user_metadata")?.let { it.optString("full_name").ifEmpty { it.optString("name") } }?.ifEmpty { null } ?: mail.substringBefore('@')
    /** 마지막 동기화가 됐나. null 은 아직 */
    @Volatile var fine: Boolean? = null; private set
    @Volatile var busy = false; private set
    var note = ""

    // ---- 잠가 두기 ----
    private fun secret(): SecretKey { val k = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }; (k.getKey("baekco-account", null) as? SecretKey)?.let { return it }
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").apply { init(KeyGenParameterSpec.Builder("baekco-account", KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT).setBlockModes(KeyProperties.BLOCK_MODE_GCM).setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build()) }.generateKey() }
    private fun keep(j: JSONObject?) { s = j; if (j == null) { p.edit().clear().apply(); return }
        val k = Cipher.getInstance("AES/GCM/NoPadding").apply { init(Cipher.ENCRYPT_MODE, secret()) }; p.edit().putString("s", Base64.encodeToString(k.iv + k.doFinal(j.toString().toByteArray()), Base64.NO_WRAP)).apply() }
    private fun open(t: String?): JSONObject? = t?.let { runCatching { val b = Base64.decode(it, Base64.NO_WRAP); JSONObject(String(Cipher.getInstance("AES/GCM/NoPadding").run { init(Cipher.DECRYPT_MODE, secret(), GCMParameterSpec(128, b, 0, 12)); doFinal(b, 12, b.size - 12) })) }.getOrNull() }

    // ---- 로그인 ----
    private fun url64(b: ByteArray) = Base64.encodeToString(b, Base64.URL_SAFE or Base64.NO_WRAP or Base64.NO_PADDING)
    fun signIn(): Intent {
        val v = url64(ByteArray(48).also { SecureRandom().nextBytes(it) }); p.edit().putString("v", v).apply(); note = ""
        return Intent(Intent.ACTION_VIEW, Uri.parse("$BASE/auth/v1/authorize").buildUpon().appendQueryParameter("provider", "google").appendQueryParameter("redirect_to", BACK)
            .appendQueryParameter("code_challenge", url64(MessageDigest.getInstance("SHA-256").digest(v.toByteArray()))).appendQueryParameter("code_challenge_method", "s256").appendQueryParameter("prompt", "select_account").build())
    }
    /** 브라우저가 돌려보낸 주소. 우리가 시작한 로그인만 받는다 */
    fun back(u: Uri): Boolean {
        if (u.scheme != "com.baekcode.baekco" || u.host != "auth") return false
        val v = p.getString("v", null) ?: return true; p.edit().remove("v").apply(); val code = u.getQueryParameter("code")
        if (code == null) { note = "fail"; main.post(changed); return true }
        busy = true; main.post(changed)
        io.execute { try { took(JSONObject(call("POST", "auth/v1/token?grant_type=pkce", null, JSONObject().put("auth_code", code).put("code_verifier", v).toString()))) } catch (_: Exception) { note = "fail" }; busy = false; main.post(changed) }
        return true
    }
    private fun took(j: JSONObject) { if (!j.has("expires_at")) j.put("expires_at", System.currentTimeMillis() / 1000 + j.optLong("expires_in", 3600)); keep(JSONObject().put("access_token", j.getString("access_token")).put("refresh_token", j.getString("refresh_token")).put("expires_at", j.getLong("expires_at")).put("user", j.getJSONObject("user"))) }
    fun signOut() { val t = s?.optString("access_token"); keep(null); fine = null; note = ""; if (t != null) io.execute { runCatching { call("POST", "auth/v1/logout?scope=local", t, null) } }; changed() }
    private fun token(): String {
        val j = s ?: throw Refused(401)
        if (j.optLong("expires_at") - System.currentTimeMillis() / 1000 < 90) try { took(JSONObject(call("POST", "auth/v1/token?grant_type=refresh_token", null, JSONObject().put("refresh_token", j.getString("refresh_token")).toString()))) }
            catch (e: Refused) { if (e.code in listOf(400, 401, 403) && s?.optString("refresh_token") == j.optString("refresh_token")) { keep(null); note = "expired" }; throw e }
        return s?.getString("access_token") ?: throw Refused(401)
    }
    private fun call(m: String, path: String, bearer: String?, body: String?): String {
        val h = URL("$BASE/$path").openConnection() as HttpURLConnection
        try { h.requestMethod = m; h.connectTimeout = 10_000; h.readTimeout = 15_000; h.setRequestProperty("apikey", KEY); if (bearer != null) h.setRequestProperty("Authorization", "Bearer $bearer")
            if (body != null) { h.doOutput = true; h.setRequestProperty("Content-Type", "application/json"); if (path.startsWith("rest/")) h.setRequestProperty("Prefer", "resolution=merge-duplicates,return=minimal"); h.outputStream.use { it.write(body.toByteArray()) } }
            val k = h.responseCode; if (k !in 200..299) throw Refused(k); return h.inputStream.readBytes().decodeToString()
        } finally { h.disconnect() }
    }

    // ---- 서버 목록 ----
    /** 계정의 목록을 받고, 이 폰을 기기로 알린다 */
    fun sync(device: String, key: String, id: String, up: List<JSONObject>, got: (JSONArray) -> Unit) { if (on) io.execute {
        try {
            val t = token()
            if (up.isNotEmpty()) call("POST", "rest/v1/baekco_servers?on_conflict=user_id,id", t, JSONArray(up).toString())
            if (p.getString("device", "") != "$id $device $mail") { call("POST", "rest/v1/baekco_devices?on_conflict=user_id,id", t, JSONArray(listOf(JSONObject().put("id", id).put("name", device.take(80)).put("pubkey", key).put("at", System.currentTimeMillis()))).toString()); p.edit().putString("device", "$id $device $mail").apply() }
            val a = JSONArray(call("GET", "rest/v1/baekco_servers?select=id,name,host,username,port,host_keys,gui,deleted,at&order=name", t, null)); fine = true; main.post { got(a) }
        } catch (e: Exception) { android.util.Log.w("BAEKCo", "sync ${e.message}"); fine = false; main.post(changed) }
    } }
}
