package hu.gsub.app.core

import java.text.Normalizer
import kotlin.math.abs

/** Szöveg-normalizálás és hasonlóság a felismert felirat és a tudásbázis összevetéséhez. */
object TextMatch {
    private val speakerRegex = Regex("^([A-Z][A-Za-z0-9 .'\\-]{0,28}):\\s+")

    /** "Lucia: Hey there" -> ("Lucia: ", "Hey there") */
    fun splitSpeaker(text: String): Pair<String, String> {
        val m = speakerRegex.find(text) ?: return "" to text
        return m.value to text.substring(m.range.last + 1)
    }

    const val BUTTON_MARK = "◆"
    private val buttonWords = setOf("l1", "l2", "l3", "r1", "r2", "r3")

    fun buttons(text: String): List<String> =
        text.split(Regex("[^\\p{L}\\p{N}]+")).filter { it.lowercase() in buttonWords }.map { it.uppercase() }

    fun fillButtons(hu: String, english: String): String {
        if (!hu.contains(BUTTON_MARK)) return hu
        val found = buttons(english).iterator()
        val out = StringBuilder()
        for (ch in hu) {
            if (ch.toString() == BUTTON_MARK) { if (found.hasNext()) out.append(found.next()) } else out.append(ch)
        }
        return out.toString().replace(Regex("\\s{2,}"), " ").replace(Regex(" ([.,!?])"), "$1").trim()
    }

    private val diacritics = Regex("\\p{Mn}+")

    fun normalize(text: String): String {
        val folded = Normalizer.normalize(splitSpeaker(text).second.lowercase(), Normalizer.Form.NFD)
            .replace(diacritics, "")
            .replace("’", "'").replace("'", "")
        val out = StringBuilder(folded.length)
        var lastSpace = true
        for (c in folded) {
            if (c.isLetterOrDigit()) { out.append(c); lastSpace = false }
            else if (!lastSpace) { out.append(' '); lastSpace = true }
        }
        return out.split(' ').filter { it.isNotEmpty() && it !in buttonWords }.joinToString(" ")
    }

    fun words(normalized: String): List<String> = normalized.split(' ').filter { it.length >= 3 }

    /** 0...1 közötti hasonlóság (1 = azonos), szerkesztési távolság alapján. */
    fun similarity(a: String, b: String): Double {
        val x = a.toByteArray(); val y = b.toByteArray()
        if (x.isEmpty() || y.isEmpty()) return if (x.size == y.size) 1.0 else 0.0
        val longest = maxOf(x.size, y.size)
        if (abs(x.size - y.size).toDouble() / longest > 0.35) return 0.0
        var prev = IntArray(y.size + 1) { it }
        var cur = IntArray(y.size + 1)
        for (i in 1..x.size) {
            cur[0] = i
            for (j in 1..y.size) {
                cur[j] = minOf(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + if (x[i - 1] == y[j - 1]) 0 else 1)
            }
            val t = prev; prev = cur; cur = t
        }
        return 1 - prev[y.size].toDouble() / longest
    }
}

/** Gyors kereső egy játék feliratai között (pontos és közelítő egyezés). */
class SubtitleIndex(initial: List<SubEntry>) {
    val entries = ArrayList<SubEntry>(initial.size)
    private val exact = HashMap<String, Int>()
    private val normalized = ArrayList<String>()
    private val postings = HashMap<String, MutableList<Int>>()

    init { initial.forEach { append(it) } }

    @Synchronized fun append(entry: SubEntry) {
        entries.add(entry)
        val index = entries.size - 1
        val key = TextMatch.normalize(entry.en)
        normalized.add(key)
        exact.putIfAbsent(key, index)
        for (w in TextMatch.words(key).toSet()) postings.getOrPut(w) { ArrayList() }.add(index)
    }

    @Synchronized fun update(entry: SubEntry) {
        val i = entries.indexOfFirst { it.id == entry.id }
        if (i >= 0) entries[i] = entry
    }

    @Synchronized fun snapshot(): List<SubEntry> = ArrayList(entries)
    val size: Int @Synchronized get() = entries.size

    @Synchronized fun lookup(text: String, threshold: Double = 0.84): SubEntry? {
        val key = TextMatch.normalize(text)
        if (key.isEmpty()) return null
        exact[key]?.let { return entries[it] }
        val hits = HashMap<Int, Int>()
        for (w in TextMatch.words(key).toSet()) {
            val list = postings[w] ?: continue
            if (list.size >= 4000) continue
            for (i in list) hits[i] = (hits[i] ?: 0) + 1
        }
        var best = -1; var bestScore = 0.0
        for ((i, _) in hits.entries.sortedByDescending { it.value }.take(40)) {
            val s = TextMatch.similarity(key, normalized[i])
            if (s >= threshold && s > bestScore) { best = i; bestScore = s }
        }
        return if (best >= 0) entries[best] else null
    }
}
