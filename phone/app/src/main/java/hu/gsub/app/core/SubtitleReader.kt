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
    data class Reading(val text: String, val box: NRect?, val lineHeight: Double? = null, val lineCount: Int = 1) { companion object { val EMPTY = Reading("", null) } }
    private data class Line(val text: String, val rect: NRect)

    private val recognizer by lazy { TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS) }
    private val word2 = Regex("[A-Za-z]{2,}")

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
            val rect = NRect((x + b.left).toDouble() / fw, (y + b.top).toDouble() / fh, b.width().toDouble() / fw, b.height().toDouble() / fh)
            if (rect.h < minHeight) null else Line(line.text, rect)
        }
    }

    /** cluster: feliratnál csak az alsó, egybefüggő sorcsoportot vesszük (a máshol lévő kiírás ne keveredjen bele). */
    fun read(frame: Bitmap, region: ScreenRegion, cluster: Boolean): Reading {
        var list = lines(frame, region, 0.015)
        if (list.isEmpty()) return Reading.EMPTY
        if (cluster && list.size > 1) {
            val sorted = list.sortedByDescending { it.rect.maxY }
            val group = mutableListOf(sorted[0])
            var area = sorted[0].rect
            for (line in sorted.drop(1)) {
                val gap = area.y - line.rect.maxY
                val overlaps = line.rect.maxX > area.x - 0.05 && line.rect.x < area.maxX + 0.05
                if (gap >= line.rect.h * 1.3 || !overlaps) break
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
        return Reading(text, list.drop(1).fold(list[0].rect) { a, l -> a.union(l.rect) }, heights[heights.size / 2], rows.size)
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
