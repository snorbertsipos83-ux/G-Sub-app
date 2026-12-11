package hu.gsub.app.ui

import android.graphics.Typeface
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Autorenew
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shadow
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextMeasurer
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import hu.gsub.app.core.ReadArea
import hu.gsub.app.core.SubtitleChannel
import hu.gsub.app.core.TextMatch

/** A 16:9-es játékkép helye egy adott méretű felületen (px). */
fun videoRect(w: Float, h: Float): Rect {
    if (w <= 0 || h <= 0) return Rect.Zero
    val aspect = 16f / 9f
    return if (w / h > aspect) { val vw = h * aspect; Rect((w - vw) / 2, 0f, (w + vw) / 2, h) }
    else { val vh = w / aspect; Rect(0f, (h - vh) / 2, w, (h + vh) / 2) }
}

fun hexColor(value: String): Color {
    val rgb = value.toLongOrNull(16) ?: 0xffffff
    return Color(0xFF000000 or rgb)
}

fun Color.toHex(): String = "%02x%02x%02x".format((red * 255).toInt(), (green * 255).toInt(), (blue * 255).toInt())

/** A zóna betűtípusa. */
fun zoneFamily(design: String): FontFamily = when (design) {
    "rounded" -> FontFamily(Typeface.create("sans-serif-condensed", Typeface.NORMAL))
    "serif" -> FontFamily.Serif
    "mono" -> FontFamily.Monospace
    else -> FontFamily.Default
}

val zoneFontChoices = listOf("default" to "Alap", "rounded" to "Keskeny", "serif" to "Talpas", "mono" to "Írógép")
val zoneEffectChoices = listOf("none" to "Semmi", "shadow" to "Árnyék", "outline" to "Körvonal")

/** A magyar szövegek a képen: minden olvasási zóna fordítása a hozzá tartozó feliratzónában. */
@Composable
fun SubtitleOverlay(channels: List<SubtitleChannel>, canRetranslate: Boolean, modifier: Modifier = Modifier,
                    edit: ((SubtitleChannel) -> Unit)? = null, retranslate: (SubtitleChannel) -> Unit = {}) {
    BoxWithConstraints(modifier.fillMaxSize()) {
        val density = LocalDensity.current
        val video = with(density) { videoRect(maxWidth.toPx(), maxHeight.toPx()) }
        channels.forEach { ch ->
            val visible = ch.area.enabled && (ch.hungarian.isNotEmpty() || ch.translating || ch.error != null)
            if (visible && video.width > 0f) ZoneLayer(ch, video, canRetranslate,
                if (edit != null && ch.handled.isNotEmpty()) ({ edit(ch) }) else null) { retranslate(ch) }
        }
    }
}

/**
 * Takarás: a magyar szöveg az angol felirat helyén, akkora betűvel, mint az angol, és legalább akkora dobozzal,
 * hogy az angolt teljesen eltakarja. Ha a magyar hosszabb, a doboz felfelé és oldalra nő (az alja helyben marad).
 */
class CoverGeometry(box: hu.gsub.app.core.NRect, lineHeight: Double?, lineCount: Int, video: Rect, scale: Double) {
    val cover: Rect
    val maxWidth: Float
    val fontBase: Float
    init {
        val l = video.left + (box.x * video.width).toFloat(); val t = video.top + (box.y * video.height).toFloat()
        val w = (box.w * video.width).toFloat(); val h = (box.h * video.height).toFloat()
        val lh = maxOf(4f, ((lineHeight ?: (box.h / maxOf(1, lineCount))) * video.height).toFloat())
        val pad = lh * 0.35f
        cover = Rect(l - pad * 1.3f, t - pad, l + w + pad * 1.3f, t + h + pad)
        fontBase = maxOf(6f, lh * 0.95f * scale.toFloat())
        maxWidth = minOf(video.width * 0.94f, maxOf(cover.width, video.width * 0.6f))
    }
}

/** Egy feliratzóna a képen: a háttér elsötétítése, benne középen a szöveg. */
@Composable
fun ZoneLayer(ch: SubtitleChannel, video: Rect, canRetranslate: Boolean, onTap: (() -> Unit)?, retranslate: () -> Unit) {
    val density = LocalDensity.current
    val box = ch.box
    if (ch.area.followText && box != null) {
        // Az angol felirat helyén, azt követve.
        val g = CoverGeometry(box, ch.lineHeight, ch.lineCount, video, ch.area.zoneFontScale)
        val height = video.height * 0.5f
        with(density) {
            Box(Modifier.offset((g.cover.center.x - g.maxWidth / 2).toDp(), (g.cover.bottom - height).toDp()).size(g.maxWidth.toDp(), height.toDp()),
                contentAlignment = Alignment.BottomCenter) {
                ZoneText(ch, g.maxWidth, height, video.height, canRetranslate, onTap, retranslate, fontBase = g.fontBase, minBox = g.cover.size)
            }
        }
        return
    }
    val z = ch.area.zone
    val left = video.left + (z.x * video.width).toFloat(); val top = video.top + (z.y * video.height).toFloat()
    val w = (z.width * video.width).toFloat(); val h = (z.height * video.height).toFloat()
    with(density) {
        Box(Modifier.offset(left.toDp(), top.toDp()).size(w.toDp(), h.toDp())
            .background(Color.Black.copy(alpha = ch.area.dim.toFloat().coerceIn(0f, 1f))), contentAlignment = Alignment.Center) {
            ZoneText(ch, w, h, video.height, canRetranslate, onTap, retranslate)
        }
    }
}

/** A betűméret: a beállított, de ha a szöveg nem fér el a zónában, kisebb (legfeljebb a felére). */
fun fitZoneFont(measurer: TextMeasurer, text: String, area: ReadArea, basePx: Float, width: Float, height: Float, density: androidx.compose.ui.unit.Density): Float {
    if (text.isEmpty() || width < 10f || height < 4f) return basePx
    var size = basePx
    val minimum = basePx * 0.5f
    while (size > minimum) {
        val result = measurer.measure(AnnotatedString(text),
            TextStyle(fontSize = with(density) { size.toSp() }, fontFamily = zoneFamily(area.fontDesign),
                fontWeight = if (area.bold) FontWeight.Bold else FontWeight.Normal),
            constraints = Constraints(maxWidth = maxOf(1, (width - size * 0.6f).toInt())))
        if (result.size.height + size * 0.4f <= height) break
        size *= 0.94f
    }
    return maxOf(size, minimum)
}

/** A zóna szövege a zóna beállításaival (betűtípus, méret, szín, kiemelés, doboz). */
@Composable
fun ZoneText(ch: SubtitleChannel, zoneW: Float, zoneH: Float, videoH: Float, canRetranslate: Boolean, onTap: (() -> Unit)?, retranslate: () -> Unit,
             fontBase: Float? = null, minBox: androidx.compose.ui.geometry.Size? = null) {
    val density = LocalDensity.current
    val area = ch.area
    val measurer = rememberTextMeasurer()
    val base = fontBase ?: maxOf(4f, videoH * 0.04f * area.zoneFontScale.toFloat())
    // Takarásnál a doboz nem lehet átlátszó, különben átlátszik alatta az angol.
    val opacity = if (minBox != null) maxOf(area.boxOpacity.toFloat(), 0.96f) else area.boxOpacity.toFloat()
    val px = fitZoneFont(measurer, ch.hungarian, area, base, zoneW * 0.96f, zoneH, density)
    val pad = with(density) { (px * 0.3f).toDp() }
    Column(
        Modifier
            .widthIn(min = with(density) { (minBox?.width ?: 0f).toDp() }, max = with(density) { zoneW.toDp() })
            .heightIn(min = with(density) { (minBox?.height ?: 0f).toDp() })
            .background(hexColor(area.boxColor).copy(alpha = opacity.coerceIn(0f, 1f)), RoundedCornerShape(if (minBox != null) 3.dp else pad * 0.6f))
            .let { if (onTap != null) it.clickable(onClick = onTap) else it }
            .padding(horizontal = pad, vertical = pad * 0.4f),
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center,
    ) {
        if (area.showPrevious && ch.previous.isNotEmpty() && ch.previous != ch.hungarian) {
            ZoneLine(ch.previous, area, null, px * 0.8f, alpha = 0.5f, maxLines = 2)
        }
        if (ch.hungarian.isNotEmpty()) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.weight(1f, fill = false)) { ZoneLine(ch.hungarian, area, ch.speakerColor, px) }
                if (canRetranslate) {
                    val iconSize = with(density) { maxOf(16f, px * 0.7f).toDp() }
                    Icon(Icons.Filled.Autorenew, "Újrafordítás MI-vel", tint = Color.White.copy(alpha = if (ch.translating) 0.3f else 0.75f),
                        modifier = Modifier.padding(start = 6.dp).size(iconSize).clickable(enabled = !ch.translating, onClick = retranslate))
                }
            }
        } else if (ch.translating) {
            CircularProgressIndicator(Modifier.size(with(density) { maxOf(10f, px * 0.7f).toDp() }), color = Color.White, strokeWidth = 2.dp)
        }
        ch.error?.let { Text(it, color = Color(0xFFFF9F0A), fontSize = 11.sp, textAlign = TextAlign.Center) }
    }
}

/** Egy sor a zóna stílusával; a beszélő neve a játékban látott színnel. */
@Composable
fun ZoneLine(text: String, area: ReadArea, speakerColor: String?, px: Float, alpha: Float = 1f, maxLines: Int = Int.MAX_VALUE) {
    val density = LocalDensity.current
    val fs = with(density) { px.toSp() }
    val color = hexColor(area.color).copy(alpha = alpha)
    val (speaker, rest) = TextMatch.splitSpeaker(text)
    val content = if (area.speakerColor && speaker.isNotEmpty() && speakerColor != null)
        buildAnnotatedString { withStyle(SpanStyle(color = hexColor(speakerColor).copy(alpha = alpha))) { append(speaker) }; append(rest) }
    else AnnotatedString(text)
    val baseStyle = TextStyle(fontSize = fs, lineHeight = fs * 1.18f, fontFamily = zoneFamily(area.fontDesign),
        fontWeight = if (area.bold) FontWeight.Bold else FontWeight.Normal, textAlign = TextAlign.Center)
    when (area.effect) {
        "outline" -> Box(contentAlignment = Alignment.Center) {
            Text(text, style = baseStyle.copy(color = Color.Black.copy(alpha = alpha), drawStyle = Stroke(width = maxOf(2f, px * 0.12f))), maxLines = maxLines)
            Text(content, style = baseStyle.copy(color = color), maxLines = maxLines)
        }
        "shadow" -> Text(content, style = baseStyle.copy(color = color, shadow = Shadow(Color.Black.copy(alpha = 0.9f * alpha), Offset(0f, maxOf(1f, px * 0.05f)), maxOf(1f, px * 0.12f))), maxLines = maxLines)
        else -> Text(content, style = baseStyle.copy(color = color), maxLines = maxLines)
    }
}
