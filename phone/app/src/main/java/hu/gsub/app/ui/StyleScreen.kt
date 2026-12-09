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
import hu.gsub.app.core.FrameSnapshot
import hu.gsub.app.core.SubtitleStyle
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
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

/** Felirat beállításai: a zónapárok (olvasási zóna ↔ feliratzóna) és az időzítés. */
@Composable
fun StyleScreen(back: () -> Unit, live: (suspend () -> Bitmap?)?, openAreas: () -> Unit) {
    val store = App.store
    val tv = App.tv
    val s = store.style
    fun set(v: SubtitleStyle) { store.updateStyle(v); tv.refreshTest(v, store.areas) }

    GScreen("Felirat", back) {
        section(footer = "Minden olvasási zónához tartozik egy feliratzóna. Amit a program az 1. olvasási zónában lát, annak a magyar fordítása az 1. feliratzónában jelenik meg. A feliratzóna helye, mérete, betűje, színei és háttere ott állítható.") {
            NavRow("Zónák beállítása", "${store.areas.count { it.enabled }} zónapár", Icons.Filled.CropFree, onClick = openAreas)
        }
        section("Időzítés") {
            StepperRow("Felirat kint maradása", if (s.holdSeconds == 0) "alap" else "%+d mp".format(s.holdSeconds),
                { set(s.copy(holdSeconds = (s.holdSeconds - 1).coerceIn(-1, 5))) }, { set(s.copy(holdSeconds = (s.holdSeconds + 1).coerceIn(-1, 5))) })
        }
        if (tv.status == hu.gsub.app.core.TvLink.Status.Connected) section(footer = "Amíg a próbafelirat kint van, minden zónabeállítás azonnal látszik a tévén.") {
            ActionRow(if (tv.testRunning) "Próbafelirat leállítása" else "Kipróbálás a tévén (1 perc)") {
                if (tv.testRunning) tv.stopTest() else tv.sendTest(store.style, store.areas)
            }
        }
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
