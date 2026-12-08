package hu.gsub.app.core

import android.net.Uri
import android.util.Base64
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.nio.ByteBuffer
import java.nio.ByteOrder

/** A PSN-fiókazonosító lekérése a Sony bejelentkezésével (ugyanaz, amit a Chiaki is használ). */
object PsnLogin {
    private const val CLIENT_ID = "ba495a24-818c-472b-b12d-ff231c1b5745"
    private const val CLIENT_SECRET = "mvaiZkRsAsI1IBkY"
    const val REDIRECT = "https://remoteplay.dl.playstation.net/remoteplay/redirect"
    private const val TOKEN_URL = "https://auth.api.sonyentertainmentnetwork.com/2.0/oauth/token"

    val loginUrl: String = Uri.parse("https://auth.api.sonyentertainmentnetwork.com/2.0/oauth/authorize").buildUpon()
        .appendQueryParameter("service_entity", "urn:service-entity:psn")
        .appendQueryParameter("response_type", "code")
        .appendQueryParameter("client_id", CLIENT_ID)
        .appendQueryParameter("redirect_uri", REDIRECT)
        .appendQueryParameter("scope", "psn:clientapp")
        .appendQueryParameter("request_locale", "hu_HU")
        .appendQueryParameter("ui", "pr")
        .appendQueryParameter("service_logo", "ps")
        .appendQueryParameter("layout_type", "popup")
        .appendQueryParameter("smcid", "remoteplay")
        .appendQueryParameter("prompt", "always")
        .appendQueryParameter("PlatformPrivacyWs1", "minimal")
        .build().toString()

    fun code(url: String): String? = Uri.parse(url).getQueryParameter("code")

    private val basicAuth = "Basic " + Base64.encodeToString("$CLIENT_ID:$CLIENT_SECRET".toByteArray(), Base64.NO_WRAP)

    suspend fun accountId(code: String): ByteArray = withContext(Dispatchers.IO) {
        val form = "grant_type=authorization_code&code=${URLEncoder.encode(code, "UTF-8")}&redirect_uri=${URLEncoder.encode(REDIRECT, "UTF-8")}"
        val token = request(TOKEN_URL, form)["access_token"]?.jsonPrimitive?.contentOrNull
            ?: throw Exception("Nem sikerült kiolvasni a fiókazonosítót.")
        val info = request("$TOKEN_URL/${Uri.encode(token)}", null)
        val userId = info["user_id"]?.jsonPrimitive?.contentOrNull?.toULongOrNull()
            ?: throw Exception("Nem sikerült kiolvasni a fiókazonosítót.")
        ByteBuffer.allocate(8).order(ByteOrder.LITTLE_ENDIAN).putLong(userId.toLong()).array()
    }

    private fun request(url: String, form: String?) = (URL(url).openConnection() as HttpURLConnection).run {
        setRequestProperty("Authorization", basicAuth)
        connectTimeout = 20_000; readTimeout = 20_000
        if (form != null) {
            requestMethod = "POST"; doOutput = true
            setRequestProperty("Content-Type", "application/x-www-form-urlencoded")
            outputStream.use { it.write(form.toByteArray()) }
        }
        val code = responseCode
        if (code !in 200..299) throw Exception("A Sony szervere hibát jelzett (HTTP $code).")
        val text = inputStream.bufferedReader().use { it.readText() }
        disconnect()
        Json.parseToJsonElement(text).jsonObject
    }
}
