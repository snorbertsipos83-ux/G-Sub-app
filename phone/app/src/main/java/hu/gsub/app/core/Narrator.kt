package hu.gsub.app.core

import android.content.Context
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.os.Handler
import android.os.Looper
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest

@Serializable
data class VoiceInfo(val id: String, val name: String, val gender: String? = null, val traits: String? = null)

/**
 * Magyar hangos felolvasás (szinkron) az ElevenLabs szolgáltatással.
 * A már egyszer felolvasott mondatokat elmenti, így azok ismétlésnél nem kerülnek újra pénzbe.
 */
class Narrator(private val context: Context, private val apiKey: String, private val voice: String,
               private val voices: List<VoiceInfo>, private val perSpeaker: Boolean,
               private val maleVoice: String = "", private val femaleVoice: String = "",
               private val genders: Map<String, String> = emptyMap(),
               private val speakerVoices: Map<String, String> = emptyMap()) {
    /** Új szereplő név jelzése (a beállításoknál a szereplők listájához). Főszálon hívódik. */
    var onSpeaker: ((String) -> Unit)? = null
    /** Ha megadják és igazat ad vissza, a hang máshol szól (a tévén), nem a telefonon. Főszálon hívódik. */
    var output: ((ByteArray) -> Boolean)? = null
    private var remoteWait: Runnable? = null
    private val main = Handler(Looper.getMainLooper())
    private var player: MediaPlayer? = null
    private var pending: Pair<String, String>? = null
    private var busy = false
    private var lastSpoken = ""
    @Volatile private var stopped = false

    /** A mondat felolvasása. Ha épp beszél, csak a legújabb mondat vár a sorára (hogy ne csússzon el). */
    fun speak(line: String) {
        val (speaker, rest) = TextMatch.splitSpeaker(line)
        val text = rest.trim()
        if (text.length < 2 || text == lastSpoken) return
        lastSpoken = text
        val chosen = voiceFor(speaker)
        if (chosen.isEmpty()) return
        if (busy || player?.isPlaying == true || remoteWait != null) { pending = text to chosen; return }
        play(text, chosen)
    }

    fun stop() {
        stopped = true
        pending = null
        remoteWait?.let { main.removeCallbacks(it) }; remoteWait = null
        runCatching { player?.stop(); player?.release() }
        player = null
    }

    /** Egy szereplőnek mindig ugyanaz az egy hangja van (lásd VoiceCast). */
    private fun voiceFor(speaker: String): String {
        val name = VoiceCast.key(speaker)
        if (!perSpeaker || name.isEmpty()) return voice
        onSpeaker?.let { cb -> main.post { cb(name) } }
        VoiceCast.namedVoice(name, voices)?.let { return it.id }
        speakerVoices[name]?.takeIf { own -> voices.any { it.id == own } }?.let { return it }
        return when (VoiceCast.gender(name, genders)) {
            "m" -> maleVoice.ifEmpty { voice }
            "f" -> femaleVoice.ifEmpty { voice }
            else -> voice
        }
    }

    private fun play(text: String, voice: String) {
        busy = true
        Thread {
            val file = runCatching { audio(context, text, voice, apiKey) }.getOrNull()
            main.post {
                busy = false
                if (stopped) return@post
                if (file == null) { next(); return@post }
                val out = output
                if (out != null && runCatching { out(file.readBytes()) }.getOrDefault(false)) {
                    // A tévén szól: annyit várunk, amilyen hosszú a mondat, utána jöhet a következő.
                    val length = runCatching {
                        val r = android.media.MediaMetadataRetriever(); r.setDataSource(file.absolutePath)
                        val ms = r.extractMetadata(android.media.MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull(); r.release(); ms
                    }.getOrNull() ?: 3000L
                    val wait = Runnable { remoteWait = null; next() }
                    remoteWait = wait
                    main.postDelayed(wait, length + 200)
                    return@post
                }
                runCatching { player?.release() }
                player = MediaPlayer().apply {
                    setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build())
                    setDataSource(file.absolutePath)
                    setOnCompletionListener { next() }
                    setOnErrorListener { _, _, _ -> next(); true }
                    runCatching { prepare(); start() }.onFailure { next() }
                }
            }
        }.start()
    }

    private fun next() {
        val p = pending ?: return
        pending = null
        play(p.first, p.second)
    }

    companion object {
        private fun cache(context: Context) = File(context.cacheDir, "felolvasas").apply { mkdirs() }

        /** A felolvasott mondat MP3-ban (gyorsítótárból, ha már volt). Háttérszálon hívandó. */
        fun audio(context: Context, text: String, voice: String, apiKey: String): File {
            val digest = MessageDigest.getInstance("SHA-256").digest("$voice|$text".toByteArray()).joinToString("") { "%02x".format(it) }
            val file = File(cache(context), "$digest.mp3")
            if (file.exists() && file.length() > 0) return file
            val conn = (URL("https://api.elevenlabs.io/v1/text-to-speech/$voice?output_format=mp3_44100_128").openConnection() as HttpURLConnection).apply {
                requestMethod = "POST"; doOutput = true; connectTimeout = 20_000; readTimeout = 30_000
                setRequestProperty("xi-api-key", apiKey.trim())
                setRequestProperty("Content-Type", "application/json")
                setRequestProperty("Accept", "audio/mpeg")
            }
            try {
                val body = buildJsonObject { put("text", text); put("model_id", "eleven_flash_v2_5"); put("language_code", "hu") }
                conn.outputStream.use { it.write(body.toString().toByteArray()) }
                val code = conn.responseCode
                if (code != 200) throw Exception(errorText(code, conn.errorStream?.bufferedReader()?.use { it.readText() } ?: ""))
                val tmp = File(file.parentFile, file.name + ".tmp")
                conn.inputStream.use { input -> tmp.outputStream().use { input.copyTo(it) } }
                tmp.renameTo(file)
                return file
            } finally { conn.disconnect() }
        }

        suspend fun voices(apiKey: String): List<VoiceInfo> = try { loadVoices(apiKey) }
            catch (e: java.net.SocketTimeoutException) { loadVoices(apiKey) }

        /** A v2-es lista gyorsabb (lapozott); a régi, teljes lista sokszor időtúllépéssel járt. */
        private suspend fun loadVoices(apiKey: String): List<VoiceInfo> = withContext(Dispatchers.IO) {
            val conn = (URL("https://api.elevenlabs.io/v2/voices?page_size=100").openConnection() as HttpURLConnection).apply {
                setRequestProperty("xi-api-key", apiKey.trim()); connectTimeout = 30_000; readTimeout = 45_000
            }
            try {
                val code = conn.responseCode
                if (code != 200) throw Exception(errorText(code, conn.errorStream?.bufferedReader()?.use { it.readText() } ?: ""))
                val json = Json.parseToJsonElement(conn.inputStream.bufferedReader().use { it.readText() }).jsonObject
                (json["voices"] as? JsonArray)?.mapNotNull { v ->
                    val o = v as? JsonObject ?: return@mapNotNull null
                    val id = o["voice_id"]?.jsonPrimitive?.contentOrNull ?: return@mapNotNull null
                    val labels = o["labels"] as? JsonObject
                    val gender = labels?.get("gender")?.jsonPrimitive?.contentOrNull?.lowercase()
                    val traits = ((labels?.values?.mapNotNull { (it as? kotlinx.serialization.json.JsonPrimitive)?.contentOrNull } ?: emptyList()) +
                        (o["description"]?.jsonPrimitive?.contentOrNull ?: "")).joinToString(" ").lowercase()
                    VoiceInfo(id, o["name"]?.jsonPrimitive?.contentOrNull ?: id, gender, traits)
                } ?: emptyList()
            } finally { conn.disconnect() }
        }

        private var testPlayer: MediaPlayer? = null

        suspend fun test(context: Context, apiKey: String, voice: String) {
            val file = withContext(Dispatchers.IO) { audio(context, "Szia! Így fognak szólni a magyar feliratok játék közben.", voice, apiKey) }
            runCatching { testPlayer?.release() }
            testPlayer = MediaPlayer().apply { setDataSource(file.absolutePath); prepare(); start() }
        }

        private fun errorText(code: Int, body: String) = when {
            body.contains("missing_permissions") -> "Az ElevenLabs-kulcsnak nincs ehhez joga. Az elevenlabs.io oldalon az API Keys résznél a kulcsnál engedélyezd a „Text to Speech” és a „Voices” (olvasás) hozzáférést, vagy készíts új kulcsot teljes hozzáféréssel."
            body.contains("quota") || body.contains("credits") -> "Elfogyott az ElevenLabs keret (kredit)."
            body.contains("unusual_activity") -> "Az ElevenLabs szokatlan forgalom miatt letiltotta az ingyenes kulcsot (pl. VPN miatt). Ingyenes fióknál VPN nélkül, vagy fizetős csomaggal működik."
            code == 401 -> "Az ElevenLabs nem fogadta el a kulcsot (HTTP 401). ${body.take(140)}"
            else -> "Az ElevenLabs hibát jelzett (HTTP $code). ${body.take(140)}"
        }
    }
}
