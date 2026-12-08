package hu.gsub.app.core

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.addJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonArray
import java.net.HttpURLConnection
import java.net.URL

enum class AIProvider(val raw: String) {
    CLAUDE("claude"), OPENAI("openai");

    val title get() = if (this == CLAUDE) "Claude" else "ChatGPT"
    val defaultModel get() = if (this == CLAUDE) "claude-haiku-5-5" else "gpt-5-mini"
    val keyName get() = if (this == CLAUDE) "anthropic" else "openai"
    val keyHint get() = if (this == CLAUDE) "Kulcs: console.anthropic.com › API Keys" else "Kulcs: platform.openai.com › API keys"

    companion object { fun from(raw: String?) = values().firstOrNull { it.raw == raw } ?: CLAUDE }
}

data class AISettings(val provider: AIProvider, val model: String, val apiKey: String) {
    val isUsable get() = apiKey.isNotEmpty() && model.isNotEmpty()
}

class AIException(message: String) : Exception(message)

/** Fordítás és feliratjavítás Claude-dal vagy ChatGPT-vel. */
object AITranslator {
    private const val STYLE = "Természetes, élő, beszélt magyar nyelven fordíts, ahogy egy jó magyar szinkron vagy filmfelirat mondaná. " +
        "Ne szó szerint fordíts: az angol kifejezések, szleng, káromkodás és szójátékok magyar megfelelőjét használd, " +
        "a stílus és a hangnem maradjon meg (laza, durva, hivatalos stb.). " +
        "A tulajdonneveket (szereplők, helyek, cégek, járművek) ne fordítsd le. " +
        "Ha a sor elején a beszélő neve áll kettősponttal (pl. \"Lucia:\"), az maradjon változatlanul. " +
        "Tegeződés és magázódás a helyzethez illjen. A felirat legyen rövid és jól olvasható."

    suspend fun translate(text: String, game: String, context: List<LinePair>, settings: AISettings): String {
        val prompt = StringBuilder("Játék: $game\n")
        if (context.isNotEmpty()) {
            prompt.append("Az előző feliratok (angol → magyar), a szövegkörnyezethez:\n")
            context.takeLast(6).forEach { prompt.append("- ${it.en} → ${it.hu}\n") }
        }
        prompt.append("\nFordítsd le ezt a játékfeliratot magyarra. Csak a magyar fordítást írd, semmi mást:\n$text")
        return clean(complete("Videojáték-feliratok profi magyar fordítója vagy. $STYLE", prompt.toString(), settings, 400))
    }

    suspend fun revise(pairs: List<LinePair>, game: String, settings: AISettings): List<String> {
        val input = buildJsonArray { pairs.forEachIndexed { i, p -> addJsonObject { put("i", i); put("en", p.en); put("hu", p.hu) } } }
        val system = "Videojáték-feliratok magyar fordításának lektora vagy. $STYLE " +
            "Javítsd a félrefordításokat, a nyelvtani hibákat és a döcögős, tükörfordításszerű mondatokat. Ami már jó, azt hagyd változatlanul."
        val user = "Játék: $game\nAz alábbi JSON-tömb angol feliratokat (\"en\") és meglévő magyar fordításukat (\"hu\") tartalmazza.\n" +
            "Válaszolj KIZÁRÓLAG egy JSON-tömbbel, ugyanennyi elemmel, ugyanebben a sorrendben,\n" +
            "elemenként {\"i\": sorszám, \"hu\": \"javított magyar szöveg\"} formában. Semmi más szöveg ne legyen a válaszban.\n\n$input"
        val result = pairs.map { it.hu }.toMutableList()
        parseIndexed(complete(system, user, settings, 8000)).forEach { (i, hu) -> if (i in result.indices) result[i] = clean(hu) }
        return result
    }

    suspend fun translateBatch(lines: List<String>, game: String, settings: AISettings): List<String?> {
        val input = buildJsonArray { lines.forEachIndexed { i, l -> addJsonObject { put("i", i); put("en", l) } } }
        val user = "Játék: $game\nFordítsd le magyarra az alábbi JSON-tömb angol szövegeit (\"en\"). A sorok egy játékból, nagyjából\n" +
            "a megjelenésük sorrendjében jönnek, így egymás szövegkörnyezetét adják.\n" +
            "Válaszolj KIZÁRÓLAG egy JSON-tömbbel, ugyanennyi elemmel, elemenként {\"i\": sorszám, \"hu\": \"magyar fordítás\"} formában.\n\n$input"
        val result = MutableList<String?>(lines.size) { null }
        parseIndexed(complete("Videojáték-feliratok profi magyar fordítója vagy. $STYLE", user, settings, 8000))
            .forEach { (i, hu) -> if (i in result.indices) result[i] = clean(hu) }
        return result
    }

    suspend fun test(settings: AISettings) = translate("Hey, you made it! Let's go.", "Teszt", emptyList(), settings)

    private fun parseIndexed(answer: String): List<Pair<Int, String>> {
        val start = answer.indexOf('['); val end = answer.lastIndexOf(']')
        if (start < 0 || end <= start) throw AIException("A fordító válasza nem a várt formában jött.")
        val array = runCatching { Json.parseToJsonElement(answer.substring(start, end + 1)).jsonArray }
            .getOrElse { throw AIException("A fordító válasza nem a várt formában jött.") }
        return array.mapNotNull { el ->
            val o = el as? JsonObject ?: return@mapNotNull null
            val hu = o["hu"]?.jsonPrimitive?.contentOrNull?.takeIf { it.isNotEmpty() } ?: return@mapNotNull null
            val i = o["i"]?.jsonPrimitive?.intOrNull ?: return@mapNotNull null
            i to hu
        }
    }

    private fun clean(text: String): String {
        var v = text.trim()
        if (v.length >= 2 && ((v.first() == '"' && v.last() == '"') || (v.first() == '„' && v.last() == '”'))) v = v.substring(1, v.length - 1)
        return v.trim()
    }

    private suspend fun complete(system: String, user: String, settings: AISettings, maxTokens: Int): String = withContext(Dispatchers.IO) {
        if (settings.apiKey.isEmpty()) throw AIException("Nincs megadva API-kulcs a beállításokban.")
        val claude = settings.provider == AIProvider.CLAUDE
        val url = URL(if (claude) "https://api.anthropic.com/v1/messages" else "https://api.openai.com/v1/chat/completions")
        val body = if (claude) buildJsonObject {
            put("model", settings.model); put("max_tokens", maxTokens); put("system", system)
            putJsonArray("messages") { addJsonObject { put("role", "user"); put("content", user) } }
        } else buildJsonObject {
            put("model", settings.model); put("max_completion_tokens", maxTokens * 4)
            putJsonArray("messages") {
                addJsonObject { put("role", "system"); put("content", system) }
                addJsonObject { put("role", "user"); put("content", user) }
            }
        }
        val conn = (url.openConnection() as HttpURLConnection).apply {
            requestMethod = "POST"
            connectTimeout = 30_000; readTimeout = 120_000
            doOutput = true
            setRequestProperty("Content-Type", "application/json")
            if (claude) { setRequestProperty("x-api-key", settings.apiKey); setRequestProperty("anthropic-version", "2023-06-01") }
            else setRequestProperty("Authorization", "Bearer ${settings.apiKey}")
        }
        try {
            conn.outputStream.use { it.write(body.toString().toByteArray()) }
            val code = conn.responseCode
            val text = (if (code in 200..299) conn.inputStream else conn.errorStream)?.bufferedReader()?.use { it.readText() } ?: ""
            val json = runCatching { Json.parseToJsonElement(text).jsonObject }.getOrNull()
            if (code !in 200..299) {
                val msg = runCatching { json?.get("error")?.jsonObject?.get("message")?.jsonPrimitive?.contentOrNull }.getOrNull().orEmpty().take(160)
                throw AIException(when (code) {
                    401 -> "Érvénytelen API-kulcs."
                    402, 429 -> "Elfogyott a keret, vagy túl sok a kérés (HTTP $code). $msg"
                    else -> "A fordító hibát jelzett (HTTP $code). $msg"
                })
            }
            val out = if (claude) {
                (json?.get("content") as? JsonArray)?.mapNotNull { c ->
                    val o = c as? JsonObject
                    if (o?.get("type")?.jsonPrimitive?.contentOrNull == "text") o["text"]?.jsonPrimitive?.contentOrNull else null
                }?.joinToString("")
            } else {
                ((json?.get("choices") as? JsonArray)?.firstOrNull() as? JsonObject)
                    ?.get("message")?.jsonObject?.get("content")?.jsonPrimitive?.contentOrNull
            }
            if (out.isNullOrBlank()) throw AIException("A fordító üres választ adott.")
            out
        } catch (e: AIException) { throw e }
        catch (e: Exception) { throw AIException("Nincs kapcsolat a fordítóval: ${e.message ?: e.javaClass.simpleName}") }
        finally { conn.disconnect() }
    }

}
