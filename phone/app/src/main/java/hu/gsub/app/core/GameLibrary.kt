package hu.gsub.app.core

import android.content.ContentValues
import android.content.Context
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.decodeFromString
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import java.io.File

val GSubJson = Json { ignoreUnknownKeys = true; encodeDefaults = true; coerceInputValues = true }

/** A játékok és feliratfájljaik tárolása a telefonon. */
class GameLibrary(private val context: Context) {
    var games by mutableStateOf<List<GameInfo>>(emptyList())
        private set

    private val folder = File(context.filesDir, "Games").apply { mkdirs() }
    private val indexFile = File(folder, "games.json")
    private fun entriesFile(id: String) = File(folder, "$id.json")
    private fun capturedFile(id: String) = File(folder, "$id.captured.json")

    init {
        games = runCatching { GSubJson.decodeFromString<List<GameInfo>>(indexFile.readText()) }.getOrDefault(emptyList())
    }

    fun game(id: String?): GameInfo? = games.firstOrNull { it.id == id }

    fun addGame(name: String): GameInfo {
        val game = GameInfo(name = name.trim())
        games = (games + game).sortedBy { it.name.lowercase() }
        saveIndex()
        return game
    }

    fun deleteGame(game: GameInfo) {
        games = games.filter { it.id != game.id }
        entriesFile(game.id).delete()
        capturedFile(game.id).delete()
        saveIndex()
    }

    fun loadEntries(id: String): List<SubEntry> =
        runCatching { GSubJson.decodeFromString<List<SubEntry>>(entriesFile(id).readText()) }.getOrDefault(emptyList())

    fun writeEntries(entries: List<SubEntry>, id: String) {
        atomicWrite(entriesFile(id), GSubJson.encodeToString(entries))
    }

    fun loadCaptured(id: String): List<CapturedLine> =
        runCatching { GSubJson.decodeFromString<List<CapturedLine>>(capturedFile(id).readText()) }.getOrDefault(emptyList())

    fun writeCaptured(lines: List<CapturedLine>, id: String) {
        atomicWrite(capturedFile(id), GSubJson.encodeToString(lines))
    }

    /** A gyűjtött sorok CSV-fájlba (angol;magyar;fajta;hányszor). Az app saját mappájába és a Letöltések/G-Sub mappába. */
    fun exportCaptured(id: String, name: String, toDownloads: Boolean = false): File? {
        val lines = loadCaptured(id)
        if (lines.isEmpty()) return null
        fun q(s: String) = "\"" + s.replace("\"", "\"\"") + "\""
        val csv = StringBuilder("en;hu;fajta;hanyszor\n")
        for (l in lines.sortedBy { it.firstSeen }) {
            csv.append(listOf(q(l.en), q(l.hu ?: ""), l.kind.raw, l.count.toString()).joinToString(";")).append('\n')
        }
        val safe = name.split(Regex("[^\\p{L}\\p{N}]+")).filter { it.isNotEmpty() }.joinToString("-").ifEmpty { "jatek" }
        val fileName = "$safe-gyujtott-sorok.csv"
        val dir = File(context.filesDir, "exports").apply { mkdirs() }
        val file = File(dir, fileName)
        val bytes = ("﻿" + csv).toByteArray()
        runCatching { file.writeBytes(bytes) }.onFailure { return null }
        if (toDownloads && Build.VERSION.SDK_INT >= 29) runCatching {
            val resolver = context.contentResolver
            val where = "${MediaStore.MediaColumns.DISPLAY_NAME}=? AND ${MediaStore.MediaColumns.RELATIVE_PATH}=?"
            val path = Environment.DIRECTORY_DOWNLOADS + "/G-Sub/"
            resolver.delete(MediaStore.Downloads.EXTERNAL_CONTENT_URI, where, arrayOf(fileName, path))
            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, fileName)
                put(MediaStore.MediaColumns.MIME_TYPE, "text/csv")
                put(MediaStore.MediaColumns.RELATIVE_PATH, path)
            }
            resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)?.let { uri ->
                resolver.openOutputStream(uri)?.use { it.write(bytes) }
            }
        }
        return file
    }

    suspend fun entries(id: String): List<SubEntry> = withContext(Dispatchers.IO) { loadEntries(id) }

    suspend fun save(entries: List<SubEntry>, id: String) {
        withContext(Dispatchers.IO) { writeEntries(entries, id) }
        updateCounts(id, entries)
    }

    private fun updateCounts(id: String, entries: List<SubEntry>) {
        val revised = entries.count { it.source == EntrySource.REVISED }
        games = games.map { if (it.id == id) it.copy(entryCount = entries.size, revisedCount = revised) else it }
        saveIndex()
    }

    /** Beolvasott sorpárok hozzáadása; a már meglévő angol sorok fordítását felülírja. */
    suspend fun importPairs(pairs: List<LinePair>, id: String): Pair<Int, Int> {
        val (list, added, updated) = withContext(Dispatchers.Default) {
            val list = loadEntries(id).toMutableList()
            val byKey = HashMap<String, Int>(list.size + pairs.size)
            list.forEachIndexed { i, e -> byKey[TextMatch.normalize(e.en)] = i }
            var added = 0; var updated = 0
            val touched = HashSet<String>()
            for (p in pairs) {
                val key = TextMatch.normalize(p.en)
                if (key.isEmpty() || p.hu.isEmpty() || !touched.add(key)) continue
                val i = byKey[key]
                if (i != null) {
                    if (list[i].hu != p.hu) {
                        list[i] = list[i].copy(hu = p.hu, originalHu = null, source = EntrySource.FILE, checked = null)
                        updated++
                    }
                } else {
                    list.add(SubEntry(en = p.en, hu = p.hu, source = EntrySource.FILE))
                    byKey[key] = list.size - 1
                    added++
                }
            }
            writeEntries(list, id)
            Triple(list, added, updated)
        }
        updateCounts(id, list)
        return added to updated
    }

    suspend fun removeEntries(id: String, shouldRemove: (SubEntry) -> Boolean): Int {
        val (kept, removed) = withContext(Dispatchers.IO) {
            val list = loadEntries(id)
            val kept = list.filterNot(shouldRemove)
            writeEntries(kept, id)
            kept to (list.size - kept.size)
        }
        updateCounts(id, kept)
        return removed
    }

    suspend fun updateEntry(id: String, entryId: String, hu: String) {
        val text = hu.trim()
        if (text.isEmpty()) return
        val list = entries(id).toMutableList()
        val i = list.indexOfFirst { it.id == entryId }
        if (i < 0 || list[i].hu == text) return
        list[i] = list[i].copy(originalHu = list[i].originalHu ?: list[i].hu, hu = text, source = EntrySource.MANUAL, checked = true)
        save(list, id)
    }

    suspend fun clearCaptured(id: String) = withContext(Dispatchers.IO) { writeCaptured(emptyList(), id) }

    suspend fun importAIPairs(pairs: List<LinePair>, id: String): Int {
        val (list, added) = withContext(Dispatchers.Default) {
            val list = loadEntries(id).toMutableList()
            val keys = list.map { TextMatch.normalize(it.en) }.toHashSet()
            var added = 0
            for (p in pairs) {
                val key = TextMatch.normalize(p.en)
                if (key.isEmpty() || !keys.add(key)) continue
                list.add(SubEntry(en = p.en, hu = p.hu, source = EntrySource.AI, seen = true))
                added++
            }
            writeEntries(list, id)
            list to added
        }
        updateCounts(id, list)
        return added
    }

    suspend fun restoreOriginals(id: String): Int {
        var count = 0
        val list = entries(id).map { e ->
            val o = e.originalHu
            if (o != null) { count++; e.copy(hu = o, originalHu = null, source = EntrySource.FILE, checked = null) } else e
        }
        save(list, id)
        return count
    }

    private fun saveIndex() = atomicWrite(indexFile, GSubJson.encodeToString(games))

    private fun atomicWrite(file: File, text: String) {
        val tmp = File(file.parentFile, file.name + ".tmp")
        tmp.writeText(text)
        if (!tmp.renameTo(file)) { file.delete(); tmp.renameTo(file) }
    }
}
