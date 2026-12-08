package hu.gsub.app.core

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import java.io.ByteArrayInputStream
import java.nio.charset.Charset
import java.util.zip.ZipInputStream

class ImportException(message: String) : Exception(message)

/**
 * Kész feliratfájlok beolvasása angol–magyar sorpárokká (ugyanúgy, mint iPhone-on).
 * Egy fájl: CSV/TSV, JSON, PO. Két fájl (egy angol és egy magyar): azonosító vagy sorrend szerint párosít.
 * ZIP-fájlból a benne lévő egy vagy két szövegfájlt veszi.
 */
object SubtitleImporter {
    data class InFile(val name: String, val bytes: ByteArray) {
        val ext get() = name.substringAfterLast('.', "").lowercase()
    }

    fun load(input: List<InFile>): List<LinePair> {
        val files = input.flatMap { if (it.ext == "zip") unzip(it) else listOf(it) }
        if (files.size !in 1..2) throw ImportException("Egyszerre egy fájlt (angol és magyar együtt) vagy két fájlt (egy angol, egy magyar) válassz.")
        val texts = files.map { Triple(it.name, it.ext, decode(it.bytes)) }
        val pairs: List<LinePair> = if (texts.size == 1) single(texts[0].third, texts[0].second) else {
            var a = keyed(texts[0].third, texts[0].second)
            var b = keyed(texts[1].third, texts[1].second)
            if (hungarianScore(a.map { it.second }) > hungarianScore(b.map { it.second })) { val t = a; a = b; b = t }
            pair(a, b)
        }
        val cleaned = ArrayList<LinePair>(pairs.size)
        fun add(en: String, hu: String) {
            val e = tidy(en); val h = tidy(hu)
            if (h.isEmpty() || e == h || e.none { it.isLetter() }) return
            cleaned.add(LinePair(e, h))
        }
        for (p in pairs) {
            add(p.en, p.hu)
            if (p.en.contains("~sl")) {
                val e = segments(p.en); val h = segments(p.hu)
                if (e.size > 1 && e.size == h.size) e.zip(h).forEach { add(it.first, it.second) }
            }
        }
        if (cleaned.isEmpty()) throw ImportException("Nem találtam angol–magyar sorpárokat. Küldd el a fájlt, és hozzáigazítom az appot.")
        return cleaned
    }

    private fun unzip(file: InFile): List<InFile> {
        val out = ArrayList<InFile>()
        ZipInputStream(ByteArrayInputStream(file.bytes)).use { zip ->
            while (true) {
                val e = zip.nextEntry ?: break
                val name = e.name.substringAfterLast('/')
                if (!e.isDirectory && !name.startsWith(".") && !e.name.contains("__MACOSX")) {
                    val ext = name.substringAfterLast('.', "").lowercase()
                    if (ext in setOf("txt", "csv", "tsv", "json", "po", "srt", "ini", "lang", "xml", "")) out.add(InFile(name, zip.readBytes()))
                }
            }
        }
        if (out.isEmpty()) throw ImportException("A(z) ${file.name} fájlban nem találtam szövegfájlt.")
        // Ha több fájl van, az ORIGINAL/TRANSLATED páros vagy a két legnagyobb számít.
        if (out.size > 2) {
            val orig = out.firstOrNull { it.name.contains("orig", true) || it.name.contains("english", true) || it.name.contains("_en", true) }
            val tran = out.firstOrNull { it !== orig && (it.name.contains("transl", true) || it.name.contains("hun", true) || it.name.contains("_hu", true) || it.name.contains("magyar", true)) }
            if (orig != null && tran != null) return listOf(orig, tran)
            return out.sortedByDescending { it.bytes.size }.take(2)
        }
        return out
    }

    private fun segments(text: String): List<String> =
        text.replace(Regex("~sl:[0-9.:]*~"), "\u0001").split('\u0001').filter { it.trim().length > 1 }

    private fun single(text: String, ext: String): List<LinePair> {
        if (ext == "po" || text.contains("msgid \"")) return po(text)
        val t = text.trim()
        if (ext == "json" || t.startsWith("{") || t.startsWith("[")) {
            val r = jsonPairs(text)
            if (!r.isNullOrEmpty()) return r
        }
        val rows = table(text)
        val first = rows.firstOrNull() ?: return emptyList()
        if (first.size < 2) return emptyList()
        val header = first.map { it.lowercase().trim() }
        val enNames = listOf("en", "eng", "english", "angol", "source", "original", "en-us", "en_us")
        val huNames = listOf("hu", "hun", "hungarian", "magyar", "target", "translation", "forditas", "fordítás", "hu-hu", "hu_hu")
        val e = header.indexOfFirst { it in enNames }
        val h = header.indexOfFirst { it in huNames }
        if (e >= 0 && h >= 0) return rows.drop(1).mapNotNull { r -> if (r.size > maxOf(e, h)) LinePair(r[e], r[h]) else null }
        val skipId = first.size >= 3 && rows.take(20).all { it.firstOrNull()?.let(::looksLikeId) ?: false }
        val s = if (skipId) 1 else 0
        var result = rows.mapNotNull { r -> if (r.size > s + 1) LinePair(r[s], r[s + 1]) else null }
        if (hungarianScore(result.map { it.en }) > hungarianScore(result.map { it.hu })) result = result.map { LinePair(it.hu, it.en) }
        return result
    }

    private fun po(text: String): List<LinePair> {
        val result = ArrayList<LinePair>()
        var id = ""; var str = ""; var mode = ""
        fun flush() { if (id.isNotEmpty() && str.isNotEmpty()) result.add(LinePair(id, str)); id = ""; str = "" }
        for (raw in text.lines()) {
            val line = raw.trim()
            when {
                line.startsWith("msgid ") -> { flush(); mode = "id"; id = unquote(line.drop(6)) }
                line.startsWith("msgstr ") -> { mode = "str"; str = unquote(line.drop(7)) }
                line.startsWith("\"") -> if (mode == "id") id += unquote(line) else if (mode == "str") str += unquote(line)
            }
        }
        flush()
        return result
    }

    private fun JsonElement.str(): String? = (this as? JsonPrimitive)?.takeIf { it.isString }?.contentOrNull

    private fun jsonPairs(text: String): List<LinePair>? {
        val root = runCatching { Json.parseToJsonElement(text) }.getOrNull() ?: return null
        if (root is JsonObject) {
            val strings = root.mapNotNull { (k, v) -> v.str()?.let { k to it } }
            if (strings.size >= root.size / 2 && strings.isNotEmpty()) return strings.map { LinePair(it.first, it.second) }
        }
        val array: List<JsonObject> = when (root) {
            is JsonArray -> root.filterIsInstance<JsonObject>()
            is JsonObject -> root.values.firstOrNull { it is JsonArray }?.let { (it as JsonArray).filterIsInstance<JsonObject>() } ?: emptyList()
            else -> emptyList()
        }
        val enKeys = listOf("en", "english", "source", "original", "angol", "text")
        val huKeys = listOf("hu", "hungarian", "target", "translation", "magyar")
        return array.mapNotNull { item ->
            val lower = item.entries.associate { it.key.lowercase() to it.value }
            val en = enKeys.firstNotNullOfOrNull { lower[it]?.str() } ?: return@mapNotNull null
            val hu = huKeys.firstNotNullOfOrNull { lower[it]?.str() } ?: return@mapNotNull null
            LinePair(en, hu)
        }
    }

    private fun keyed(text: String, ext: String): List<Pair<String, String>> {
        if (ext == "srt" || text.contains("-->")) return srt(text)
        if (text.contains("<String id=")) return xmlStrings(text)
        if (ext == "json") {
            val root = runCatching { Json.parseToJsonElement(text) }.getOrNull()
            if (root is JsonObject) return root.mapNotNull { (k, v) -> v.str()?.let { k to it } }
        }
        val lines = text.split(Regex("\r\n|\n|\r"))
        val kvRegex = Regex("^\\s*[^=\\s][^=]{0,80}=")
        if (lines.take(50).count { kvRegex.containsMatchIn(it) } >= 5) {
            return lines.mapNotNull { line ->
                val eq = line.indexOf('=')
                if (eq < 0 || line.trim().startsWith("#")) return@mapNotNull null
                val k = line.substring(0, eq).trim(); val v = line.substring(eq + 1).trim()
                if (k.isNotEmpty() && v.isNotEmpty()) k to unquote(v) else null
            }
        }
        val head = table(lines.take(40).joinToString("\n"))
        if (head.size >= 5 && head.take(20).all { it.size >= 2 && looksLikeId(it[0]) }) {
            return table(text).mapNotNull { if (it.size >= 2) it[0] to it[1] else null }
        }
        return lines.mapIndexedNotNull { i, l -> l.trim().takeIf { it.isNotEmpty() }?.let { "#$i" to it } }
    }

    /** Rockstar-féle szövegtábla (pl. RDR2 fordítások): <String id="0x0001B945">szöveg</String> */
    private fun xmlStrings(text: String): List<Pair<String, String>> =
        Regex("<String id=\"([^\"]+)\"\\s*>([\\s\\S]*?)</String>").findAll(text).map { m ->
            m.groupValues[1].lowercase() to m.groupValues[2].replace("&lt;", "<").replace("&gt;", ">")
                .replace("&quot;", "\"").replace("&apos;", "'").replace("&amp;", "&")
        }.toList()

    private fun srt(text: String): List<Pair<String, String>> =
        text.replace("\r\n", "\n").split("\n\n").mapNotNull { block ->
            val lines = block.split("\n").filter { it.isNotBlank() }
            if (lines.size < 3 || !lines[1].contains("-->")) return@mapNotNull null
            lines[0].trim() to lines.drop(2).joinToString(" ").replace(Regex("<[^>]+>"), "")
        }

    private fun pair(english: List<Pair<String, String>>, hungarian: List<Pair<String, String>>): List<LinePair> {
        val hu = HashMap<String, String>()
        hungarian.forEach { hu.putIfAbsent(it.first, it.second) }
        val byKey = english.mapNotNull { e -> hu[e.first]?.let { LinePair(e.second, it) } }
        if (byKey.size >= minOf(english.size, hungarian.size) / 2) return byKey
        if (kotlin.math.abs(english.size - hungarian.size) > maxOf(3, english.size / 50)) return byKey
        return english.zip(hungarian).map { LinePair(it.first.second, it.second.second) }
    }

    private fun decode(data: ByteArray): String {
        if (data.size >= 2 && ((data[0] == 0xFF.toByte() && data[1] == 0xFE.toByte()) || (data[0] == 0xFE.toByte() && data[1] == 0xFF.toByte())))
            return String(data, Charsets.UTF_16)
        val decoder = Charsets.UTF_8.newDecoder()
        return try {
            val t = decoder.decode(java.nio.ByteBuffer.wrap(data)).toString()
            if (t.startsWith("﻿")) t.drop(1) else t
        } catch (e: Exception) {
            String(data, Charset.forName("windows-1250"))
        }
    }

    private fun table(text: String): List<List<String>> {
        val sample = text.take(4000)
        val delimiter = when {
            sample.contains('\t') -> '\t'
            sample.count { it == ';' } > sample.count { it == ',' } -> ';'
            else -> ','
        }
        val rows = ArrayList<List<String>>()
        var row = ArrayList<String>()
        val field = StringBuilder()
        var quoted = false
        var i = 0
        while (i < text.length) {
            val c = text[i]
            if (quoted) {
                if (c == '"') {
                    if (i + 1 < text.length && text[i + 1] == '"') { field.append('"'); i++ } else quoted = false
                } else field.append(c)
            } else if (c == '"' && field.isEmpty()) {
                quoted = true
            } else if (c == delimiter) {
                row.add(field.toString()); field.clear()
            } else if (c == '\n' || c == '\r') {
                if (c == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++
                row.add(field.toString()); field.clear()
                if (row.any { it.isNotEmpty() }) rows.add(row)
                row = ArrayList()
            } else field.append(c)
            i++
        }
        row.add(field.toString())
        if (row.any { it.isNotEmpty() }) rows.add(row)
        return rows
    }

    private fun looksLikeId(v: String): Boolean { val t = v.trim(); return t.isNotEmpty() && t.length <= 64 && !t.contains(' ') }

    private val accents = "áéíóöőúüűÁÉÍÓÖŐÚÜŰ".toSet()
    private fun hungarianScore(values: List<String>) = values.take(500).sumOf { s -> s.count { it in accents } }

    private fun unquote(value: String): String {
        var v = value.trim()
        if (v.length >= 2 && v.startsWith("\"") && v.endsWith("\"")) v = v.substring(1, v.length - 1)
        return v.replace("\\n", " ").replace("\\\"", "\"")
    }

    private fun tidy(value: String): String {
        var v = value
        if (v.contains('~')) {
            v = v.replace(Regex("~INPUT_[A-Za-z0-9_]+~"), " ${TextMatch.BUTTON_MARK} ")
                .replace("~n~", " ")
                .replace(Regex("~[^~\\s]{1,40}~"), "")
        }
        if (v.contains('<')) v = v.replace(Regex("<[^>]+>"), "")
        if (v.contains("  ") || v.contains('\t') || v.contains('\n')) v = v.replace(Regex("\\s+"), " ")
        return v.trim()
    }

}
