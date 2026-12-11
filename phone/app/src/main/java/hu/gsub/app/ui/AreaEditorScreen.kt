package hu.gsub.app.ui

import android.content.res.Configuration
import android.graphics.Bitmap
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.ContentCopy
import androidx.compose.material.icons.filled.OpenInFull
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import hu.gsub.app.App
import hu.gsub.app.core.AreaKind
import hu.gsub.app.core.ReadArea
import hu.gsub.app.core.ScreenRegion
import hu.gsub.app.core.SubtitleChannel
import hu.gsub.app.core.sampleText

private val textSwatches = listOf("ffffff", "ffd60a", "64d2ff", "d7a6ff", "7ee08a", "ff9f0a", "ff6b6b", "000000")
private val boxSwatches = listOf("000000", "1c1c1e", "4d4d4d", "ffffff", "0a2a5c", "3a0a0a")

/** Mintaszöveg a feliratzóna előnézetéhez. */
fun sampleChannel(area: ReadArea): SubtitleChannel = SubtitleChannel(area).apply {
    hungarian = sampleText(area.kind)
    if (area.kind == AreaKind.DIALOGUE) { previous = "Jason: Nyugi, mindjárt megyek."; speakerColor = "f2c84b" }
}

/** A zónapárok beállítása: olvasási zóna ↔ feliratzóna, a feliratzóna minden megjelenési beállításával. */
@Composable
fun AreaEditorScreen(live: (suspend () -> Bitmap?)?, preview: ((String) -> String)? = null, onDone: () -> Unit) {
    val store = App.store
    val areas = store.areas
    val image = rememberGameImage(live, 400)
    var selected by remember { mutableStateOf(areas.firstOrNull { it.enabled }?.id ?: areas.firstOrNull()?.id) }
    val landscape = LocalConfiguration.current.orientation == Configuration.ORIENTATION_LANDSCAPE

    GSubBackground {
        if (landscape) Row(Modifier.fillMaxSize()) {
            Box(Modifier.weight(1f).fillMaxHeight().background(Color.Black)) { ZoneCanvas(image, selected, preview) { selected = it } }
            Box(Modifier.width(380.dp).fillMaxHeight()) { Panel(selected, { selected = it }, onDone) }
        } else Column(Modifier.fillMaxSize().statusBarsPadding()) {
            Box(Modifier.fillMaxWidth().aspectRatio(16f / 9f).background(Color.Black)) { ZoneCanvas(image, selected, preview) { selected = it } }
            Box(Modifier.weight(1f)) { Panel(selected, { selected = it }, onDone) }
        }
    }
}

private fun update(a: ReadArea) { val s = App.store; s.updateAreas(s.areas.map { if (it.id == a.id) a else it }) }

@Composable
private fun ZoneCanvas(image: Bitmap?, selected: String?, preview: ((String) -> String)?, select: (String) -> Unit) {
    val areas = App.store.areas
    BoxWithConstraints(Modifier.fillMaxSize()) {
        val density = LocalDensity.current
        val v = with(density) { videoRect(maxWidth.toPx(), maxHeight.toPx()) }
        if (image != null) with(density) {
            Image(image.asImageBitmap(), null, Modifier.offset(v.left.toDp(), v.top.toDp()).size(v.width.toDp(), v.height.toDp()), contentScale = ContentScale.FillBounds)
        } else Text("Még nincs elmentett játékkép. Kapcsolódj egyszer a PS5-höz, és itt is látszani fog.", color = Color(0xB3FFFFFF),
            fontSize = 13.sp, textAlign = TextAlign.Center, modifier = Modifier.align(Alignment.Center).padding(16.dp))
        // A többi bekapcsolt olvasási zóna halványan, koppintással kijelölhető.
        areas.filter { it.enabled && it.id != selected }.forEach { a ->
            ZoneBox(a.region, v, hexColor(a.color), a.name, dashed = false, active = false, onTap = { select(a.id) }) {}
        }
        val sel = areas.firstOrNull { it.id == selected && it.enabled } ?: return@BoxWithConstraints
        // A feliratzóna a minta-fordítással, ahogy játék közben látszik.
        ZoneLayer(sampleChannel(sel), v, false, null) {}
        ZoneBox(sel.region, v, hexColor(sel.color), sel.name + (preview?.invoke(sel.id)?.takeIf { it.isNotEmpty() }?.let { ": $it" } ?: ""),
            dashed = false, active = true, onTap = {}) { update(sel.copy(region = it)) }
        ZoneBox(sel.zone, v, Color.White, "Felirat", dashed = true, active = true, onTap = {}) { update(sel.copy(show = it)) }
    }
}

/** Mozgatható, sarkánál méretezhető zóna a képen. */
@Composable
private fun ZoneBox(region: ScreenRegion, v: Rect, color: Color, title: String, dashed: Boolean, active: Boolean,
                    onTap: () -> Unit, change: (ScreenRegion) -> Unit) {
    val density = LocalDensity.current
    val r = region.clamped
    val current by rememberUpdatedState(r)
    with(density) {
        val x = v.left + r.x.toFloat() * v.width; val y = v.top + r.y.toFloat() * v.height
        val w = r.width.toFloat() * v.width; val h = r.height.toFloat() * v.height
        Box(Modifier.offset(x.toDp(), y.toDp()).size(w.toDp(), h.toDp())) {
            Box(Modifier.fillMaxSize()
                .let { if (dashed) it else it.background(color.copy(alpha = if (active) 0.12f else 0.06f)) }
                .let { m ->
                    if (dashed) m.drawBehind {
                        drawRect(color, style = Stroke(width = 2.dp.toPx(), pathEffect = PathEffect.dashPathEffect(floatArrayOf(12f, 8f))))
                    } else m.border(if (active) 2.5.dp else 1.dp, color.copy(alpha = if (active) 1f else 0.6f))
                }
                .pointerInput(active, v) {
                    if (active) detectDragGestures { c, d ->
                        c.consume()
                        val b = current
                        change(b.copy(x = b.x + d.x / v.width, y = b.y + d.y / v.height).clamped)
                    } else detectTapGestures(onTap = { onTap() })
                })
            Text(title, color = if (dashed) Color.Black else Color.Black, fontSize = 10.sp, fontWeight = FontWeight.Bold, maxLines = 1,
                modifier = Modifier.align(if (dashed) Alignment.BottomStart else Alignment.TopStart).background(color).padding(horizontal = 4.dp))
            if (active) Box(Modifier.align(Alignment.BottomEnd).offset(12.dp, 12.dp).size(28.dp).background(color, CircleShape)
                .pointerInput(v) {
                    detectDragGestures { c, d ->
                        c.consume()
                        val b = current
                        change(b.copy(width = b.width + d.x / v.width, height = b.height + d.y / v.height).clamped)
                    }
                }, contentAlignment = Alignment.Center) {
                Icon(Icons.Filled.OpenInFull, "Méretezés", tint = Color.Black, modifier = Modifier.size(13.dp))
            }
        }
    }
}

@Composable
private fun Panel(selectedId: String?, select: (String?) -> Unit, onDone: () -> Unit) {
    val store = App.store
    val library = App.library
    var confirmDelete by remember { mutableStateOf(false) }
    var kindMenu by remember { mutableStateOf(false) }
    var addMenu by remember { mutableStateOf(false) }
    val areas = store.areas
    val sel = areas.firstOrNull { it.id == selectedId }

    GScreen("Zónák", onBack = null, action = { TextButton(onDone) { Text("Kész", color = GColors.accent, fontWeight = FontWeight.Bold, fontSize = 17.sp) } }) {
        section("Zónapárok", "Minden olvasási zónához tartozik egy feliratzóna: amit a program az olvasási zónában lát, annak a magyar fordítása a hozzá tartozó feliratzónában jelenik meg. Koppints egy párra a beállításához.") {
            areas.forEachIndexed { i, a ->
                RowItem({ select(a.id) }) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Box(Modifier.size(12.dp).background(hexColor(a.color), CircleShape)); Spacer(Modifier.width(12.dp))
                        Text("${i + 1}. ${a.name}", color = Color.White, fontSize = 16.sp, fontWeight = if (a.id == selectedId) FontWeight.Bold else FontWeight.Normal, modifier = Modifier.weight(1f))
                        Switch(a.enabled, { update(a.copy(enabled = it)) }, colors = SwitchDefaults.colors(checkedTrackColor = GColors.green, checkedThumbColor = Color.White,
                            uncheckedTrackColor = Color(0x33FFFFFF), uncheckedThumbColor = Color.White, uncheckedBorderColor = Color.Transparent))
                    }
                }
            }
            Box {
                ActionRow("Új zónapár", Icons.Filled.Add) { addMenu = true }
                DropdownMenu(addMenu, { addMenu = false }) {
                    AreaKind.values().forEach { k ->
                        DropdownMenuItem(text = { Text(k.title) }, onClick = {
                            addMenu = false
                            val count = store.areas.count { it.kind == k }
                            val a = ReadArea(name = if (count == 0) k.title else "${k.title} ${count + 1}", kind = k, region = ScreenRegion(0.35, 0.4, 0.3, 0.15))
                            store.updateAreas(store.areas + a)
                            select(a.id)
                        })
                    }
                }
            }
        }
        if (sel != null) {
            section("Olvasási zóna", "Ezt a részt olvassa a program. A képen a színes keretet húzással mozgatod, a sarkánál méretezed.") {
                GField(sel.name, { update(sel.copy(name = it)) }, "Név")
                Box {
                    NavRow("Fajta", sel.kind.title) { kindMenu = true }
                    DropdownMenu(kindMenu, { kindMenu = false }) {
                        AreaKind.values().forEach { k ->
                            DropdownMenuItem(text = { Text(k.title) }, onClick = {
                                kindMenu = false
                                update(sel.copy(kind = k, color = if (sel.color == sel.kind.defaultColor) k.defaultColor else sel.color))
                            })
                        }
                    }
                }
                ToggleRow("Bekapcsolva", sel.enabled) { update(sel.copy(enabled = it)) }
                ToggleRow("Csak fekete hátterű szöveg", sel.readsDarkOnly) { update(sel.copy(darkBackgroundOnly = it)) }
                regionRows(sel.region) { update(sel.copy(region = it)) }
            }
            section("Feliratzóna", "Itt jelenik meg a fordítás. A képen a szaggatott fehér „Felirat” keretet húzással mozgatod, a sarkánál méretezed. „Az angol szöveg helyén”: a magyar mindig pontosan oda kerül, ahol az angol felirat van, akkora betűvel, és teljesen eltakarja; ha az angol mozog vagy több soros lesz, követi (ilyenkor a feliratzóna csak tartalék, a betűméret az angolhoz képest értendő). A doboz színét érdemes a játék feliratdobozához igazítani.") {
                Text("Betűtípus", color = Color.White, fontSize = 15.sp, modifier = Modifier.padding(start = 16.dp, top = 8.dp))
                SegmentedRow(zoneFontChoices.map { it.first }, sel.fontDesign, { id -> zoneFontChoices.first { it.first == id }.second }) { update(sel.copy(fontDesign = it)) }
                FineRow("Betűméret", sel.zoneFontScale, 0.2..5.0, 0.01, "%") { update(sel.copy(zoneFontScale = it)) }
                ToggleRow("Félkövér", sel.bold) { update(sel.copy(bold = it)) }
                Text("Betűszín", color = Color.White, fontSize = 15.sp, modifier = Modifier.padding(start = 16.dp, top = 6.dp))
                Swatches(textSwatches, sel.color) { update(sel.copy(color = it)) }
                Text("Kiemelés", color = Color.White, fontSize = 15.sp, modifier = Modifier.padding(start = 16.dp, top = 6.dp))
                SegmentedRow(zoneEffectChoices.map { it.first }, sel.effect, { id -> zoneEffectChoices.first { it.first == id }.second }) { update(sel.copy(effect = it)) }
                Text("Doboz színe", color = Color.White, fontSize = 15.sp, modifier = Modifier.padding(start = 16.dp, top = 6.dp))
                Swatches(boxSwatches, sel.boxColor) { update(sel.copy(boxColor = it)) }
                FineRow("Doboz láthatósága", sel.boxOpacity, 0.0..1.0, 0.01, "%") { update(sel.copy(boxOpacity = it)) }
                FineRow("Háttér elsötétítése", sel.dim, 0.0..1.0, 0.01, "%") { update(sel.copy(dim = it)) }
                ToggleRow("Előző sor halványan", sel.showPrevious) { update(sel.copy(showPrevious = it)) }
                ToggleRow("Beszélő neve a játék színével", sel.speakerColor) { update(sel.copy(speakerColor = it)) }
                ToggleRow("Az angol szöveg helyén (követi, eltakarja)", sel.followText) { update(sel.copy(followText = it)) }
                regionRows(sel.zone) { update(sel.copy(show = it)) }
                ActionRow("Feliratzóna pontosan az olvasási zónára") { update(sel.copy(show = null)) }
            }
            section {
                ActionRow("Zónapár duplikálása", Icons.Filled.ContentCopy) { select(duplicateArea(sel.id)) }
                ActionRow("Zónapár törlése", color = GColors.red) { confirmDelete = true }
            }
        }
        section {
            ActionRow("Visszaállítás alapra", color = GColors.red) { store.resetAreas(library.game(store.selectedGameId)?.name); select(store.areas.firstOrNull()?.id) }
        }
    }
    if (confirmDelete && sel != null) AlertDialog({ confirmDelete = false }, title = { Text("Törlöd ezt a zónapárt?") },
        confirmButton = { TextButton({ confirmDelete = false; store.updateAreas(store.areas.filter { it.id != sel.id }); select(store.areas.firstOrNull()?.id) }) { Text("Törlés", color = GColors.red) } },
        dismissButton = { TextButton({ confirmDelete = false }) { Text("Mégse") } })
}

@Composable
private fun regionRows(r: ScreenRegion, set: (ScreenRegion) -> Unit) {
    FineRow("Bal szél", r.x, 0.0..1.0, 0.0025, "±") { set(r.copy(x = it).clamped) }
    FineRow("Felső szél", r.y, 0.0..1.0, 0.0025, "±") { set(r.copy(y = it).clamped) }
    FineRow("Szélesség", r.width, 0.05..1.0, 0.0025, "±") { set(r.copy(width = it).clamped) }
    FineRow("Magasság", r.height, 0.03..1.0, 0.0025, "±") { set(r.copy(height = it).clamped) }
}

@Composable
private fun Swatches(colors: List<String>, selected: String, pick: (String) -> Unit) {
    LazyRow(Modifier.padding(horizontal = 12.dp, vertical = 8.dp)) {
        items(colors) { hex ->
            Box(Modifier.padding(4.dp).size(30.dp).background(hexColor(hex), CircleShape)
                .border(if (selected == hex) 3.dp else 1.dp, if (selected == hex) GColors.accent else Color(0x55FFFFFF), CircleShape)
                .clickable { pick(hex) })
        }
    }
}

/** Másolat a zónapárról, közvetlenül alatta vagy fölötte, hogy máshová húzható legyen. Az új azonosítóját adja vissza. */
fun duplicateArea(id: String): String? {
    val store = App.store
    val src = store.areas.firstOrNull { it.id == id } ?: return null
    val r = src.region
    val below = r.y + r.height * 2 + 0.01 <= 1
    var region = r.copy(y = if (below) r.y + r.height + 0.01 else maxOf(0.0, r.y - r.height - 0.01))
    if (!below && region.y == 0.0) region = region.copy(x = minOf(1 - r.width, r.x + 0.05))
    val dy = region.y - r.y; val dx = region.x - r.x
    val copy = src.copy(id = hu.gsub.app.core.newId(), name = src.name + " (másolat)", enabled = true, region = region.clamped,
        show = src.show?.let { it.copy(x = it.x + dx, y = it.y + dy).clamped })
    store.updateAreas(store.areas + copy)
    return copy.id
}
