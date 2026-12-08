package hu.gsub.app.ui

import android.graphics.Bitmap
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CropFree
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.unit.dp
import hu.gsub.app.App
import hu.gsub.app.core.AreaKind
import hu.gsub.app.core.BoxColor
import hu.gsub.app.core.FrameSnapshot
import hu.gsub.app.core.NRect
import hu.gsub.app.core.Placement
import hu.gsub.app.core.SubtitleChannel
import hu.gsub.app.core.SubtitleStyle
import hu.gsub.app.core.sampleText
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlin.math.abs
import kotlin.math.roundToInt

/** Élő vagy elmentett játékkép a beállító nézetek hátteréhez. */
@Composable
fun rememberGameImage(live: (suspend () -> Bitmap?)?, every: Long): Bitmap? {
    var image by remember { mutableStateOf(FrameSnapshot.load()) }
    LaunchedEffect(live) {
        if (live == null) return@LaunchedEffect
        while (isActive) {
            live()?.let { image = Bitmap.createScaledBitmap(it, 960, 540, true) }
            delay(every)
        }
    }
    return image
}

/** A magyar felirat megjelenésének beállítása, élő előnézettel. */
@Composable
fun StyleScreen(back: () -> Unit, live: (suspend () -> Bitmap?)?, openAreas: () -> Unit) {
    val store = App.store
    val tv = App.tv
    val s = store.style
    val image = rememberGameImage(live, 500)
    fun set(v: SubtitleStyle) { store.updateStyle(v); tv.refreshTest(v, store.areas) }

    GScreen("Felirat megjelenése", back) {
        section(footer = if (live != null) "Élő kép a PS5-ről: minden változás azonnal látszik." else "Háttérben a PS5 legutóbbi játékképe. Játék közben a felső betűméret gombbal élő képen is állíthatod.") {
            Box(Modifier.fillMaxWidth().aspectRatio(16f / 9f).clip(RoundedCornerShape(20.dp)).background(Color.Black)) {
                if (image != null) Image(image.asImageBitmap(), null, Modifier.fillMaxSize(), contentScale = ContentScale.Fit)
                else Box(Modifier.fillMaxSize().background(Brush.verticalGradient(listOf(Color(0xFF405980), Color(0xFF8C7359)))))
                SubtitleOverlay(sampleChannels(store.areas, s), s, showEnglish = false, canRetranslate = false)
            }
        }
        section(footer = "Itt adhatsz hozzá új területeket (felirat, feladat, tipp, üzenet, egyéb), és állíthatod a helyüket, szélességüket, magasságukat.") {
            NavRow("Olvasási területek", "${store.areas.count { it.enabled }} bekapcsolva", Icons.Filled.CropFree, onClick = openAreas)
        }
        section("Elhelyezés") {
            SegmentedRow(Placement.values().toList(), s.placement, { it.title }) { set(s.copy(placement = it)) }
            if (s.placement == Placement.CUSTOM) {
                SliderRow("Magasság a képen", s.verticalPosition.toFloat(), 0.1f..0.95f, "${(s.verticalPosition * 100).toInt()}%") { set(s.copy(verticalPosition = it.toDouble())) }
                SliderRow("Szélesség", s.width.toFloat(), 0.3f..1f, "${(s.width * 100).toInt()}%") { set(s.copy(width = it.toDouble())) }
                SliderRow("Vízszintes helyzet", s.horizontalPosition.toFloat(), 0.15f..0.85f,
                    if (abs(s.horizontalPosition - 0.5) < 0.02) "Középen" else "${(s.horizontalPosition * 100).toInt()}%") { set(s.copy(horizontalPosition = it.toDouble())) }
            } else TextRow("A magyar felirat pontosan ott jelenik meg, ahol a játék az angolt kiírta, és el is takarja azt.", GColors.secondary, 13)
        }
        section("Betű és háttér") {
            val pct = (s.fontScale * 100).roundToInt()
            ToggleRow("Méret az eredeti angol felirathoz igazítva", s.matchOriginal) { set(s.copy(matchOriginal = it)) }
            SliderRow(if (s.matchOriginal) "Betűméret (az eredetihez képest)" else "Betűméret", s.fontScale.toFloat(), 0f..4f, "$pct%") { set(s.copy(fontScale = it.toDouble())) }
            StepperRow("Finomhangolás", "$pct%", { set(s.copy(fontScale = (s.fontScale - 0.01).coerceIn(0.0, 4.0))) },
                { set(s.copy(fontScale = (s.fontScale + 0.01).coerceIn(0.0, 4.0))) })
            FineRow("Sortávolság", s.lineSpacing, 1.0..2.0, 0.05, "%") { set(s.copy(lineSpacing = it)) }
            SliderRow("Háttér sötétsége", s.backgroundOpacity.toFloat(), 0f..1f, "${(s.backgroundOpacity * 100).toInt()}%") { set(s.copy(backgroundOpacity = it.toDouble())) }
            SegmentedRow(BoxColor.values().toList(), s.box, { it.title }) { set(s.copy(box = it)) }
            ToggleRow("Félkövér", s.bold) { set(s.copy(bold = it)) }
            ToggleRow("Angol szöveg is látszódjon", store.showEnglish) { store.updateShowEnglish(it) }
        }
        section("A fekete doboz mérete és helye", "A doboz a szövegtől függetlenül állítható: szélesebb/keskenyebb, magasabb/alacsonyabb, és el is tolható. A betűméretet fent, a „Betűméret” résznél állítod. A +/− gombokkal tizedszázalékonként is finomhangolhatsz; a százalék a játékkép szélességéhez/magasságához képest értendő.") {
            FineRow("Szélesség", s.boxWidthAdjust, -0.3..0.4, 0.005, "±") { set(s.copy(boxWidthAdjust = it)) }
            FineRow("Magasság", s.boxHeightAdjust, -0.15..0.2, 0.0025, "±") { set(s.copy(boxHeightAdjust = it)) }
            FineRow("Eltolás jobbra / balra", s.boxOffsetX, -0.15..0.15, 0.0025, "±") { set(s.copy(boxOffsetX = it)) }
            FineRow("Eltolás le / fel", s.boxOffsetY, -0.15..0.15, 0.0025, "±") { set(s.copy(boxOffsetY = it)) }
            FineRow("Belső margó a szöveg körül", s.paddingScale, 0.0..3.0, 0.05, "%") { set(s.copy(paddingScale = it)) }
            FineRow("Sarkok kerekítése", s.cornerRadius, 0.0..24.0, 1.0, "pt") { set(s.copy(cornerRadius = it)) }
            ActionRow("A doboz alapra állítása") {
                set(s.copy(boxWidthAdjust = 0.0, boxHeightAdjust = 0.0, boxOffsetX = 0.0, boxOffsetY = 0.0, paddingScale = 1.0, cornerRadius = 4.0))
            }
        }
        section("Időzítés és párbeszéd") {
            StepperRow("Felirat kint maradása", if (s.holdSeconds == 0) "alap" else "%+d mp".format(s.holdSeconds),
                { set(s.copy(holdSeconds = (s.holdSeconds - 1).coerceIn(-1, 5))) }, { set(s.copy(holdSeconds = (s.holdSeconds + 1).coerceIn(-1, 5))) })
            ToggleRow("Előző sor halványan fent marad", s.showPrevious) { set(s.copy(showPrevious = it)) }
            ToggleRow("Beszélő neve saját színnel", s.speakerColors) { set(s.copy(speakerColors = it)) }
        }
        if (tv.status == hu.gsub.app.core.TvLink.Status.Connected) section(footer = "Amíg a próbafelirat kint van, minden változtatás azonnal látszik a tévén. Játék közben is így van.") {
            ActionRow(if (tv.testRunning) "Próbafelirat leállítása" else "Kipróbálás a tévén (1 perc)") {
                if (tv.testRunning) tv.stopTest() else tv.sendTest(store.style, store.areas)
            }
        }
        section(footer = "Az egyes területek szövegszínét az Olvasási területeknél állíthatod.") {
            ActionRow("Alapbeállítások visszaállítása") { set(SubtitleStyle()) }
        }
    }
}

fun sampleChannels(areas: List<hu.gsub.app.core.ReadArea>, style: SubtitleStyle): List<SubtitleChannel> =
    areas.filter { it.enabled }.map { area ->
        SubtitleChannel(area).apply {
            hungarian = sampleText(area.kind)
            if (style.showPrevious && area.kind == AreaKind.DIALOGUE) previous = "Jason: Nyugi, mindjárt megyek."
            val r = area.region.rect
            val h = minOf(r.h, 0.06)
            box = NRect(r.x + r.w * 0.2, r.maxY - h - 0.01, r.w * 0.6, h)
            lineHeight = minOf(h, 0.036)
            lineCount = 1
        }
    }


/** Csúszka és +/− gomb együtt, a lehető legfinomabb állításhoz. mode: "%" = százalék, "±" = előjeles tized-százalék, "pt" = pont. */
@androidx.compose.runtime.Composable
fun FineRow(title: String, value: Double, range: ClosedFloatingPointRange<Double>, step: Double, mode: String, onChange: (Double) -> Unit) {
    val text = when (mode) {
        "%" -> "${(value * 100).roundToInt()}%"
        "pt" -> "${value.roundToInt()} pt"
        else -> "%+.2f%%".format(value * 100)
    }
    fun clamp(v: Double) = v.coerceIn(range.start, range.endInclusive)
    StepperRow(title, text, { onChange(clamp(value - step)) }, { onChange(clamp(value + step)) })
    androidx.compose.material3.Slider(value.toFloat(), { onChange(clamp(it.toDouble())) },
        valueRange = range.start.toFloat()..range.endInclusive.toFloat(),
        modifier = Modifier.padding(horizontal = 16.dp),
        colors = androidx.compose.material3.SliderDefaults.colors(thumbColor = Color.White, activeTrackColor = GColors.accent, inactiveTrackColor = Color(0x33FFFFFF)))
}
