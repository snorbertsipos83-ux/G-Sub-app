package hu.gsub.app.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Autorenew
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shadow
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import hu.gsub.app.core.AreaKind
import hu.gsub.app.core.BoxColor
import hu.gsub.app.core.NRect
import hu.gsub.app.core.Placement
import hu.gsub.app.core.SubtitleChannel
import hu.gsub.app.core.SubtitleStyle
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

/** A magyar szövegek a képen: minden terület a saját eredeti szövegének helyén. */
@Composable
fun SubtitleOverlay(channels: List<SubtitleChannel>, style: SubtitleStyle, showEnglish: Boolean, canRetranslate: Boolean,
                    modifier: Modifier = Modifier, edit: ((SubtitleChannel) -> Unit)? = null, retranslate: (SubtitleChannel) -> Unit = {}) {
    BoxWithConstraints(modifier.fillMaxSize()) {
        val density = LocalDensity.current
        val video = with(density) { videoRect(maxWidth.toPx(), maxHeight.toPx()) }
        // Előbb az angol szöveg teljes takarása (soronként), aztán a magyar dobozok.
        if (!showEnglish) androidx.compose.foundation.Canvas(Modifier.fillMaxSize()) {
            val color = when (style.box) { BoxColor.WHITE -> Color.White; BoxColor.GRAY -> Color(0xFF4D4D4D); BoxColor.BLACK -> Color.Black }
            for (ch in channels) {
                if (!ch.area.enabled || ch.hungarian.isEmpty()) continue
                for (r in ch.area.coverRects(ch.rows)) {
                    drawRect(color, androidx.compose.ui.geometry.Offset((video.left + r.x * video.width).toFloat(), (video.top + r.y * video.height).toFloat()),
                        androidx.compose.ui.geometry.Size((r.w * video.width).toFloat(), (r.h * video.height).toFloat()))
                }
            }
        }
        channels.forEach { ch -> ChannelLayer(ch, video, style, showEnglish, canRetranslate, edit, retranslate) }
    }
}

@Composable
private fun ChannelLayer(ch: SubtitleChannel, video: Rect, style: SubtitleStyle, showEnglish: Boolean, canRetranslate: Boolean,
                         edit: ((SubtitleChannel) -> Unit)?, retranslate: (SubtitleChannel) -> Unit) {
    val visible = ch.area.enabled && (ch.hungarian.isNotEmpty() || ch.error != null || (showEnglish && ch.english.isNotEmpty())
        || (style.showPrevious && ch.previous.isNotEmpty() && ch.english.isNotEmpty()))
    if (!visible || video.width <= 0f) return
    val density = LocalDensity.current
    val scale = if (ch.kind.isMain) 1.0 else 0.8
    var fontPx = maxOf(1.0, video.height * 0.038 * style.fontScale * scale * ch.area.fontScale).toFloat()
    val vw = video.width; val vh = video.height
    val measurer = rememberTextMeasurer()

    val left: Float; val width: Float; val bottom: Float; var cover: Rect? = null
    val box0 = ch.box; val lh = ch.lineHeight
    val fitted = style.matchOriginal && ch.area.displayMode(style) == "original" &&
        box0 != null && lh != null && lh > 0 && ch.hungarian.isNotEmpty()
    if (fitted && box0 != null && lh != null) {
        // Az eredeti angol felirathoz igazítva: ugyanakkora betű, ugyanabban a sávban, legfeljebb eggyel több sorban;
        // ha így sem fér el, kicsit kisebb betű (legfeljebb 60%-ig).
        val area = ch.area.region.rect
        val c = Rect((video.left + (box0.x - 0.006) * vw).toFloat(), (video.top + (box0.y - 0.005) * vh).toFloat(),
            (video.left + (box0.maxX + 0.006) * vw).toFloat(), (video.top + (box0.maxY + 0.005) * vh).toFloat())
        val base = maxOf(1f, (lh * vh * 0.92 * style.fontScale * ch.area.fontScale).toFloat())
        val pad = maxOf(3f, base * 0.4f)
        val textW = maxOf(10f, minOf(maxOf(c.width, minOf(c.width * 1.25f, (area.w * vw).toFloat())), vw) - pad * 2)
        var size = base
        val minimum = base * 0.6f
        while (size > minimum) {
            val lines = measurer.measure(AnnotatedString(ch.hungarian),
                TextStyle(fontSize = with(density) { size.toSp() }, fontWeight = if (style.bold) FontWeight.SemiBold else FontWeight.Normal),
                constraints = Constraints(maxWidth = textW.toInt())).lineCount
            if (lines <= ch.lineCount + 1) break
            size *= 0.95f
        }
        fontPx = maxOf(size, minimum)
        width = textW + pad * 2
        left = (c.center.x - width / 2).coerceIn(video.left, maxOf(video.left, video.right - width))
        bottom = minOf(c.bottom, video.bottom)
        if (!showEnglish) cover = c
    } else if (ch.area.displayMode(style) == "area") {
        // Pontosan az olvasási dobozban: a doboz kitölti a területet, a szöveg benne középen.
        val r = ch.area.region.rect
        val c = Rect((video.left + r.x * vw).toFloat(), (video.top + r.y * vh).toFloat(), (video.left + r.maxX * vw).toFloat(), (video.top + r.maxY * vh).toFloat())
        width = c.width
        left = c.left
        bottom = c.bottom
        cover = c
    } else if (ch.area.customPlace(style) != null) {
        val p = ch.area.customPlace(style)!!
        width = (vw * p.width).toFloat()
        bottom = (video.top + vh * p.y + vh * 0.04).toFloat()
        val center = (video.left + vw * p.x).toFloat()
        left = (center - width / 2).coerceIn(video.left, maxOf(video.left, video.right - width))
    } else {
        val area = ch.area.region.rect
        val box = ch.box ?: NRect(area.x + area.w * 0.2, area.maxY - 0.05, area.w * 0.6, 0.04)
        val c = Rect((video.left + (box.x - 0.006) * vw).toFloat(), (video.top + (box.y - 0.005) * vh).toFloat(),
            (video.left + (box.maxX + 0.006) * vw).toFloat(), (video.top + (box.maxY + 0.005) * vh).toFloat())
        width = minOf(maxOf(c.width * 1.6f, (area.w * vw).toFloat(), c.width), vw)
        left = (c.center.x - width / 2).coerceIn(video.left, maxOf(video.left, video.right - width))
        bottom = minOf(c.bottom, video.bottom)
        if (!showEnglish) cover = c
    }
    // A doboz mérete és helye a szövegtől függetlenül is állítható.
    val dw = (style.boxWidthAdjust * vw).toFloat(); val dh = (style.boxHeightAdjust * vh).toFloat()
    val c2 = cover
    with(density) {
        Box(Modifier.offset((left - dw / 2 + (style.boxOffsetX * vw).toFloat()).toDp(), (style.boxOffsetY * vh).toFloat().toDp())
            .width(maxOf(10f, width + dw).toDp()).height(maxOf(bottom + dh / 2, 1f).toDp()), contentAlignment = Alignment.BottomCenter) {
            Bubble(ch, hexColor(ch.area.color), fontPx, style, showEnglish, canRetranslate,
                c2?.let { maxOf(0f, it.width + dw).toDp() to maxOf(0f, it.height + dh).toDp() },
                if (c2 == null) (dw / 2).toDp() to (dh / 2).toDp() else 0.dp to 0.dp,
                if (edit != null && ch.handled.isNotEmpty()) ({ edit(ch) }) else null) { retranslate(ch) }
        }
    }
}

private val palette = listOf(Color(0xFF64D2FF), Color(0xFFFF9F0A), Color(0xFF30D158), Color(0xFFFF375F), Color(0xFF63E6E2), Color(0xFFBF5AF2), Color(0xFFFFD60A), Color(0xFF40C8E0))

private fun styled(line: String, on: Boolean, original: String? = null): AnnotatedString {
    val (speaker, rest) = TextMatch.splitSpeaker(line)
    if (speaker.isEmpty()) return AnnotatedString(line)
    // A játékban látott szín (pl. Lucia neve kékkel), ha van; különben a kapcsolható saját színek.
    if (original != null) return buildAnnotatedString { withStyle(SpanStyle(color = hexColor(original))) { append(speaker) }; append(rest) }
    if (!on) return AnnotatedString(line)
    var hash = 0
    for (c in speaker) hash = (hash * 31 + c.code) and 0xffff
    return buildAnnotatedString { withStyle(SpanStyle(color = palette[hash % palette.size])) { append(speaker) }; append(rest) }
}

@Composable
fun Bubble(ch: SubtitleChannel, color: Color, fontPx: Float, style: SubtitleStyle, showEnglish: Boolean, canRetranslate: Boolean,
           minSize: Pair<Dp, Dp>?, extraPad: Pair<Dp, Dp>, onTap: (() -> Unit)?, retranslate: () -> Unit) {
    val density = LocalDensity.current
    val fs = with(density) { fontPx.toSp() }
    val textColor = if (style.box == BoxColor.WHITE && style.backgroundOpacity > 0.3) Color.Black else color
    val boxColor = when (style.box) { BoxColor.BLACK -> Color.Black; BoxColor.GRAY -> Color(0xFF4D4D4D); BoxColor.WHITE -> Color.White }
    // Az angolt a külön takarás fedi, így a magyar doboz átlátszósága szabadon állítható.
    val opacity = style.backgroundOpacity
    val shadow = if (style.box == BoxColor.WHITE) null else Shadow(Color.Black, androidx.compose.ui.geometry.Offset(0f, 1.5f), 2f)
    val padH = with(density) { maxOf(0f, maxOf(3f, fontPx * 0.4f) * style.paddingScale.toFloat() + extraPad.first.toPx()).toDp() }
    val padV = with(density) { maxOf(0f, maxOf(1f, fontPx * 0.15f) * style.paddingScale.toFloat() + extraPad.second.toPx()).toDp() }
    Column(
        Modifier
            .defaultMinSize(minSize?.first ?: Dp.Unspecified, minSize?.second ?: Dp.Unspecified)
            .background(boxColor.copy(alpha = opacity.toFloat()), RoundedCornerShape(style.cornerRadius.toFloat().dp))
            .let { if (onTap != null) it.clickable(onClick = onTap) else it }
            .padding(horizontal = padH, vertical = padV),
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center,
    ) {
        if (style.showPrevious && ch.previous.isNotEmpty() && ch.previous != ch.hungarian) {
            Text(styled(ch.previous, style.speakerColors, ch.speakerColor), color = textColor.copy(alpha = 0.5f), fontSize = fs * 0.8f, textAlign = TextAlign.Center, maxLines = 2)
        }
        if (ch.hungarian.isNotEmpty()) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(styled(ch.hungarian, style.speakerColors, ch.speakerColor), color = textColor, fontSize = fs, lineHeight = fs * (1.18f + (style.lineSpacing.toFloat() - 1f)),
                    fontWeight = if (style.bold) FontWeight.SemiBold else FontWeight.Normal, textAlign = TextAlign.Center,
                    style = TextStyle(shadow = shadow), modifier = Modifier.weight(1f, fill = false))
                if (canRetranslate) {
                    val iconSize = with(density) { maxOf(16f, fontPx * 0.8f).toDp() }
                    Icon(Icons.Filled.Autorenew, "Újrafordítás MI-vel", tint = Color.White.copy(alpha = if (ch.translating) 0.3f else 0.75f),
                        modifier = Modifier.padding(start = 6.dp).size(iconSize).clickable(enabled = !ch.translating, onClick = retranslate))
                }
            }
        } else if (ch.translating) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                CircularProgressIndicator(Modifier.size(with(density) { maxOf(10f, fontPx * 0.7f).toDp() }), color = textColor, strokeWidth = 2.dp)
                Text("  Fordítás…", color = textColor.copy(alpha = 0.85f), fontSize = maxOf(6f, fontPx * 0.7f).let { with(density) { it.toSp() } })
            }
        }
        if (ch.english.isNotEmpty() && (showEnglish || (ch.hungarian.isEmpty() && !ch.translating))) {
            Text(ch.english, color = textColor.copy(alpha = if (ch.hungarian.isEmpty()) 1f else 0.7f),
                fontSize = if (ch.hungarian.isEmpty()) fs else fs * 0.6f, textAlign = TextAlign.Center)
        }
        ch.error?.let { Text(it, color = Color(0xFFFF9F0A), fontSize = 11.sp, textAlign = TextAlign.Center) }
    }
}
