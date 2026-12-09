package hu.gsub.app.core

import android.graphics.Bitmap
import com.google.android.gms.tasks.Tasks
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import java.io.File
import java.io.FileOutputStream
import kotlin.math.abs
import kotlin.math.roundToInt

/** Az angol szöveg kiolvasása a játék képéből (Google ML Kit, a telefonon helyben). */
object SubtitleReader {
    data class Reading(val text: String, val box: NRect?, val lineHeight: Double? = null, val lineCount: Int = 1, val speakerColor: String? = null, val rows: List<NRect> = emptyList()) { companion object { val EMPTY = Reading("", null) } }
    private data class Line(val text: String, val rect: NRect, val speaker: NRect? = null)

    private val recognizer by lazy { TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS) }
    private val word2 = Regex("[A-Za-z]{2,}")
    private val speakerRegex = Regex("^[A-Z][A-Za-z0-9 .'\\-]{0,28}:")

    /** Egy-két szavas felirat beszélő és mondatvégi írásjel nélkül (pl. "Knife", "Pickup", "Pump Shotgun"). */
    fun looksLikeLabel(text: String): Boolean {
        val t = text.trim()
        if (TextMatch.splitSpeaker(t).first.isNotEmpty()) return false
        if (t.isNotEmpty() && t.last() in ".!?…\"'”-") return false
        return t.split(' ').filter { it.isNotEmpty() }.size <= 2
    }

    /** Rendszám, szám, rövid csupa nagybetűs kód: nem felirat. */
    fun looksLikeJunk(text: String): Boolean {
        val t = text.trim()
        if (t.isEmpty() || t.none { it.isLetter() }) return true
        return t.any { it.isDigit() } && t.none { it.isLowerCase() } && t.length <= 10 && t.split(' ').size <= 2
    }

    /** A szöveg mögötti háttér sötét-e (a játék fekete feliratháttere): a képpontok mediánja alapján. */
    fun isOnDarkBackground(frame: Bitmap, r: NRect): Boolean {
        val px0 = maxOf(0.0, r.x - r.h * 0.3); val py0 = maxOf(0.0, r.y - r.h * 0.25)
        val px1 = minOf(1.0, r.maxX + r.h * 0.3); val py1 = minOf(1.0, r.maxY + r.h * 0.25)
        val x = (px0 * frame.width).roundToInt().coerceIn(0, frame.width - 1)
        val y = (py0 * frame.height).roundToInt().coerceIn(0, frame.height - 1)
        val w = ((px1 - px0) * frame.width).roundToInt().coerceIn(1, frame.width - x)
        val h = ((py1 - py0) * frame.height).roundToInt().coerceIn(1, frame.height - y)
        if (w < 4 || h < 4) return false
        val small = Bitmap.createScaledBitmap(Bitmap.createBitmap(frame, x, y, w, h), 48, 12, true)
        val px = IntArray(48 * 12); small.getPixels(px, 0, 48, 0, 0, 48, 12)
        val lum = px.map { (((it shr 16) and 255) * 3 + ((it shr 8) and 255) * 6 + (it and 255)) / 10 }.sorted()
        return lum[lum.size / 2] < 85
    }

    /** A szöveg színe egy kis területen: a legvilágosabb képpontok átlaga. Fehér/szürke szövegnél null. */
    fun dominantColor(frame: Bitmap, r: NRect): String? {
        val x = (r.x * frame.width).roundToInt().coerceIn(0, frame.width - 1)
        val y = (r.y * frame.height).roundToInt().coerceIn(0, frame.height - 1)
        val w = (r.w * frame.width).roundToInt().coerceIn(1, frame.width - x)
        val h = (r.h * frame.height).roundToInt().coerceIn(1, frame.height - y)
        if (w < 4 || h < 4) return null
        val small = Bitmap.createScaledBitmap(Bitmap.createBitmap(frame, x, y, w, h), 48, 12, true)
        val px = IntArray(48 * 12); small.getPixels(px, 0, 48, 0, 0, 48, 12)
        // A telített (színes) és elég világos képpontok; ha alig van ilyen, a név fehér/szürke.
        var bright = 0
        val colored = ArrayList<Triple<Int, Int, Int>>()
        for (p in px) {
            val r = (p shr 16) and 255; val g = (p shr 8) and 255; val b = p and 255
            val mx = maxOf(r, g, b); val mn = minOf(r, g, b)
            if (mx <= 90) continue
            bright++
            if ((mx - mn).toDouble() / mx > 0.35) colored.add(Triple(r, g, b))
        }
        if (colored.size < 6 || colored.size * 5 < bright) return null
        val top = colored.sortedByDescending { maxOf(it.first, it.second, it.third) - minOf(it.first, it.second, it.third) }
            .take(maxOf(6, colored.size / 2))
        val rr = top.sumOf { it.first } / top.size; val gg = top.sumOf { it.second } / top.size; val bb = top.sumOf { it.third } / top.size
        val k = minOf(255.0 / maxOf(rr, gg, bb, 1), 1.25)
        return "%02x%02x%02x".format(minOf(255, (rr * k).toInt()), minOf(255, (gg * k).toInt()), minOf(255, (bb * k).toInt()))
    }

    /** A megadott terület sorai, a teljes képhez viszonyítva. Háttérszálon hívandó. */
    private fun lines(frame: Bitmap, region: ScreenRegion, minHeight: Double): List<Line> {
        val r = region.clamped
        val fw = frame.width; val fh = frame.height
        val x = (r.x * fw).roundToInt().coerceIn(0, fw - 1)
        val y = (r.y * fh).roundToInt().coerceIn(0, fh - 1)
        val w = (r.width * fw).roundToInt().coerceIn(1, fw - x)
        val h = (r.height * fh).roundToInt().coerceIn(1, fh - y)
        if (w < 8 || h < 8) return emptyList()
        val crop = Bitmap.createBitmap(frame, x, y, w, h)
        val result = try { Tasks.await(recognizer.process(InputImage.fromBitmap(crop, 0))) } catch (e: Exception) { return emptyList() }
        finally { if (crop !== frame) crop.recycle() }
        return result.textBlocks.flatMap { it.lines }.mapNotNull { line ->
            val b = line.boundingBox ?: return@mapNotNull null
            fun norm(r: android.graphics.Rect) = NRect((x + r.left).toDouble() / fw, (y + r.top).toDouble() / fh, r.width().toDouble() / fw, r.height().toDouble() / fh)
            val rect = norm(b)
            // A beszélő neve ("Lucia:"): az első szavak a kettőspontig, hogy a színét ki lehessen olvasni.
            var speaker: NRect? = null
            if (speakerRegex.containsMatchIn(line.text)) {
                val els = line.elements
                val end = els.take(4).indexOfFirst { it.text.endsWith(":") }
                if (end >= 0) speaker = els.take(end + 1).mapNotNull { it.boundingBox?.let(::norm) }.reduceOrNull { a, c -> a.union(c) }
                if (speaker == null) {
                    // A sor elejéből becsüljük (betűszám arányában).
                    val share = (line.text.indexOf(':') + 1).toDouble() / maxOf(line.text.length, 1)
                    speaker = NRect(rect.x, rect.y, rect.w * share, rect.h)
                }
            }
            if (rect.h < minHeight) null else Line(line.text, rect, speaker)
        }
    }

    /** cluster: feliratnál csak az alsó, egybefüggő sorcsoportot vesszük (a máshol lévő kiírás ne keveredjen bele). */
    fun read(frame: Bitmap, region: ScreenRegion, cluster: Boolean, darkOnly: Boolean = false, dialogue: Boolean = false): Reading {
        var list = lines(frame, region, 0.015).filter { !looksLikeJunk(it.text) }
        // Csak a sötét (fekete) feliratháttéren lévő szöveg: a játék képén lévő kiírások (táblák, rendszámok) kimaradnak.
        if (darkOnly) list = list.filter { isOnDarkBackground(frame, it.rect) }
        // Párbeszédnél a rövid, mondatvég nélküli kiírások (fegyvernév, "Pickup", tárgyak) nem feliratok.
        if (dialogue) list = list.filter { !looksLikeLabel(it.text) }
        if (list.isEmpty()) return Reading.EMPTY
        if (cluster && list.size > 1) {
            val sorted = list.sortedByDescending { it.rect.maxY }
            val group = mutableListOf(sorted[0])
            var area = sorted[0].rect
            for (line in sorted.drop(1)) {
                val gap = area.y - line.rect.maxY
                val overlaps = line.rect.maxX > area.x - 0.05 && line.rect.x < area.maxX + 0.05
                if (!overlaps) continue
                if (gap >= line.rect.h * 1.3) break
                group.add(line)
                area = area.union(line.rect)
            }
            list = group
        }
        list = list.sortedBy { it.rect.y }
        val text = list.joinToString(" ") { it.text }.trim()
        if (!word2.containsMatchIn(text)) return Reading.EMPTY
        // Egy sorba eső darabok egy sornak számítanak; a sormagasság ehhez igazítja a magyar betűméretet.
        val rows = mutableListOf<NRect>()
        for (l in list) {
            val i = rows.indexOfFirst { kotlin.math.abs(it.midY - l.rect.midY) < maxOf(it.h, l.rect.h) * 0.5 }
            if (i >= 0) rows[i] = rows[i].union(l.rect) else rows.add(l.rect)
        }
        val heights = rows.map { it.h }.sorted()
        val color = list.firstOrNull { it.speaker != null }?.speaker?.let { dominantColor(frame, it) }
        return Reading(text, list.drop(1).fold(list[0].rect) { a, l -> a.union(l.rect) }, heights[heights.size / 2], rows.size, color, rows)
    }

    /** A felismert szövegsorok helye egy keresési területen belül. */
    fun textBoxes(frame: Bitmap, region: ScreenRegion): List<NRect> =
        lines(frame, region, 0.012).filter { word2.containsMatchIn(it.text) }.map { it.rect }
}

/** A felirat sávjának automatikus megkeresése a képen talált szövegsorokból. */
object RegionDetector {
    val searchArea = ScreenRegion(0.08, 0.45, 0.84, 0.53)

    fun detectDialogue(boxes: List<NRect>): ScreenRegion? {
        val lines = boxes.filter { it.h in 0.012..0.08 && it.w >= 0.04 && abs(it.midX - 0.5) < 0.3 }
        if (lines.isEmpty()) return null
        val rows = mutableListOf<NRect>()
        for (b in lines.sortedBy { it.midY }) {
            val last = rows.lastOrNull()
            if (last != null && abs(last.midY - b.midY) < maxOf(last.h, b.h) * 0.6) rows[rows.size - 1] = last.union(b) else rows.add(b)
        }
        var split = -1; var bestGap = 0.0
        for (i in 1 until rows.size) {
            val gap = rows[i].y - rows[i - 1].maxY
            val lh = (rows[i].h + rows[i - 1].h) / 2
            if (gap > lh * 0.9 && gap > bestGap) { bestGap = gap; split = i }
        }
        return band(if (split > 0) rows.subList(0, split) else rows, 1)
    }

    private fun band(rows: List<NRect>, extraLines: Int): ScreenRegion {
        val u = rows.drop(1).fold(rows[0]) { a, r -> a.union(r) }
        val lh = rows.sumOf { it.h } / rows.size
        val width = (u.w + 0.12).coerceIn(0.6, 0.9)
        val top = u.y - lh * (0.4 + extraLines * 1.3)
        val bottom = u.maxY + lh * 0.4
        return ScreenRegion(u.midX - width / 2, top, width, bottom - top).clamped
    }
}

/** A legutóbbi játékkép eltárolása, hogy a beállításoknál háttérként látszódjon. */
object FrameSnapshot {
    lateinit var file: File
    fun save(frame: Bitmap) {
        runCatching {
            val scale = minOf(1.0, 1280.0 / frame.width)
            val bmp = if (scale < 1) Bitmap.createScaledBitmap(frame, (frame.width * scale).toInt(), (frame.height * scale).toInt(), true) else frame
            val tmp = File(file.parentFile, "lastFrame.tmp")
            FileOutputStream(tmp).use { bmp.compress(Bitmap.CompressFormat.JPEG, 70, it) }
            tmp.renameTo(file)
            if (bmp !== frame) bmp.recycle()
        }
    }
    fun load(): Bitmap? = runCatching { android.graphics.BitmapFactory.decodeFile(file.absolutePath) }.getOrNull()
}
