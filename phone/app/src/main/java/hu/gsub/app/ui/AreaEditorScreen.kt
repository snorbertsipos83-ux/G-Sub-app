package hu.gsub.app.ui

import android.content.res.Configuration
import android.graphics.Bitmap
import androidx.compose.foundation.BorderStroke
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
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.CenterFocusWeak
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
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import hu.gsub.app.App
import hu.gsub.app.core.AreaKind
import hu.gsub.app.core.ReadArea
import hu.gsub.app.core.ScreenRegion
import kotlinx.coroutines.launch

private val swatches = listOf("ffffff", "ffd60a", "64d2ff", "d7a6ff", "7ee08a", "ff9f0a", "ff6b6b", "000000")

/** Az olvasási területek beállítása a játék képén: hozzáadás, mozgatás, átméretezés, finomhangolás. */
@Composable
fun AreaEditorScreen(live: (suspend () -> Bitmap?)?, preview: ((String) -> String)? = null,
                     detect: (suspend (List<ScreenRegion>) -> ScreenRegion?)? = null, onDone: () -> Unit) {
    val store = App.store
    val areas = store.areas
    val image = rememberGameImage(live, 400)
    var selected by remember { mutableStateOf(areas.firstOrNull { it.enabled }?.id ?: areas.firstOrNull()?.id) }
    val landscape = LocalConfiguration.current.orientation == Configuration.ORIENTATION_LANDSCAPE
    fun update(a: ReadArea) = store.updateAreas(store.areas.map { if (it.id == a.id) a else it })

    GSubBackground {
        if (landscape) Row(Modifier.fillMaxSize()) {
            Box(Modifier.weight(1f).fillMaxHeight().background(Color.Black)) { Canvas(image, selected, preview, { selected = it }, ::update) }
            Box(Modifier.width(360.dp).fillMaxHeight()) { Panel(selected, { selected = it }, detect, onDone) }
        } else Column(Modifier.fillMaxSize().statusBarsPadding()) {
            Box(Modifier.fillMaxWidth().aspectRatio(16f / 9f).background(Color.Black)) { Canvas(image, selected, preview, { selected = it }, ::update) }
            Box(Modifier.weight(1f)) { Panel(selected, { selected = it }, detect, onDone) }
        }
    }
}

@Composable
private fun Canvas(image: Bitmap?, selected: String?, preview: ((String) -> String)?, select: (String) -> Unit, update: (ReadArea) -> Unit) {
    val areas = App.store.areas
    BoxWithConstraints(Modifier.fillMaxSize()) {
        val density = LocalDensity.current
        val v = with(density) { videoRect(maxWidth.toPx(), maxHeight.toPx()) }
        if (image != null) with(density) {
            Image(image.asImageBitmap(), null, Modifier.offset(v.left.toDp(), v.top.toDp()).size(v.width.toDp(), v.height.toDp()), contentScale = ContentScale.FillBounds)
        } else Text("Még nincs elmentett játékkép. Kapcsolódj egyszer a PS5-höz, és itt is látszani fog.", color = Color(0xB3FFFFFF),
            fontSize = 13.sp, textAlign = TextAlign.Center, modifier = Modifier.align(Alignment.Center).padding(16.dp))
        // A nem kijelölt területek alul, a kijelölt felül, hogy könnyű legyen megfogni.
        areas.filter { it.enabled && it.id != selected }.forEach { a -> AreaBox(a, v, false, "", { select(a.id) }, update) { duplicateArea(a.id)?.let(select) } }
        areas.firstOrNull { it.id == selected && it.enabled }?.let { a -> AreaBox(a, v, true, preview?.invoke(a.id) ?: "", {}, update) { duplicateArea(a.id)?.let(select) } }
        areas.firstOrNull { it.id == selected && it.enabled }?.let { a -> if (a.displayMode(App.store.style) == "custom") PlaceBox(a, v, update) }
    }
}

@Composable
private fun AreaBox(area: ReadArea, v: androidx.compose.ui.geometry.Rect, selected: Boolean, preview: String, select: () -> Unit,
                    update: (ReadArea) -> Unit, duplicate: () -> Unit) {
    var menu by remember { mutableStateOf(false) }
    val density = LocalDensity.current
    val r = area.region.clamped
    val color = hexColor(area.color)
    val current by rememberUpdatedState(area)
    with(density) {
        val x = v.left + r.x.toFloat() * v.width; val y = v.top + r.y.toFloat() * v.height
        val w = r.width.toFloat() * v.width; val h = r.height.toFloat() * v.height
        Box(Modifier.offset(x.toDp(), y.toDp()).size(w.toDp(), h.toDp())) {
            Box(Modifier.fillMaxSize()
                .background(color.copy(alpha = if (selected) 0.18f else 0.08f))
                .border(BorderStroke(if (selected) 2.5.dp else 1.5.dp, color))
                .let { m ->
                    if (selected) m.pointerInput(area.id, v) {
                        detectDragGestures { change, drag ->
                            change.consume()
                            val c = current
                            update(c.copy(follow = false, region = c.region.copy(x = c.region.x + drag.x / v.width, y = c.region.y + drag.y / v.height).clamped))
                        }
                    } else m.pointerInput(area.id) { detectTapGestures(onTap = { select() }, onLongPress = { menu = true }) }
                }
                // Nyomva tartva: duplikálás (máshová is be lehet tenni ugyanilyen területet).
                .let { m -> if (selected) m.pointerInput(area.id, "long") { detectTapGestures(onLongPress = { menu = true }) } else m })
            DropdownMenu(menu, { menu = false }) {
                DropdownMenuItem(text = { Text("Duplikálás") }, leadingIcon = { Icon(Icons.Filled.ContentCopy, null) },
                    onClick = { menu = false; duplicate() })
            }
            Text(area.name, color = Color.Black, fontSize = 10.sp, fontWeight = FontWeight.Bold, maxLines = 1,
                modifier = Modifier.background(color).padding(horizontal = 4.dp))
            if (selected && preview.isNotEmpty()) Text(preview, color = Color.White, fontSize = 10.sp, maxLines = 2, overflow = TextOverflow.Ellipsis,
                modifier = Modifier.offset(y = 16.dp).background(Color(0xB3000000)).padding(horizontal = 4.dp))
            if (selected) Box(Modifier.align(Alignment.BottomEnd).offset(14.dp, 14.dp).size(30.dp).background(color, CircleShape)
                .pointerInput(area.id, v) {
                    detectDragGestures { change, drag ->
                        change.consume()
                        val c = current
                        update(c.copy(follow = false, region = c.region.copy(width = c.region.width + drag.x / v.width, height = c.region.height + drag.y / v.height).clamped))
                    }
                }, contentAlignment = Alignment.Center) {
                Icon(Icons.Filled.OpenInFull, "Méretezés", tint = Color.Black, modifier = Modifier.size(14.dp))
            }
        }
    }
}

@Composable
private fun Panel(selectedId: String?, select: (String?) -> Unit, detect: (suspend (List<ScreenRegion>) -> ScreenRegion?)?, onDone: () -> Unit) {
    val store = App.store
    val library = App.library
    val scope = rememberCoroutineScope()
    var detecting by remember { mutableStateOf(false) }
    var note by remember { mutableStateOf<String?>(null) }
    var confirmDelete by remember { mutableStateOf(false) }
    var kindMenu by remember { mutableStateOf(false) }
    var addMenu by remember { mutableStateOf(false) }
    val areas = store.areas
    val sel = areas.firstOrNull { it.id == selectedId }
    fun update(a: ReadArea) = store.updateAreas(store.areas.map { if (it.id == a.id) a else it })

    GScreen("Olvasási területek", onBack = null, action = { TextButton(onDone) { Text("Kész", color = GColors.accent, fontWeight = FontWeight.Bold, fontSize = 17.sp) } }) {
        if (sel != null) section("Kijelölt terület") {
            GField(sel.name, { update(sel.copy(name = it)) }, "Név")
            Box {
                NavRow("Fajta", sel.kind.title) { kindMenu = true }
                DropdownMenu(kindMenu, { kindMenu = false }) {
                    AreaKind.values().forEach { k ->
                        DropdownMenuItem(text = { Text(k.title) }, onClick = {
                            kindMenu = false
                            update(sel.copy(kind = k, color = if (sel.color == sel.kind.defaultColor) k.defaultColor else sel.color,
                                follow = if (k != AreaKind.DIALOGUE) false else sel.follow))
                        })
                    }
                }
            }
            ToggleRow("Bekapcsolva", sel.enabled) { update(sel.copy(enabled = it)) }
            ToggleRow("Csak fekete hátterű szöveg (feliratháttér)", sel.darkBackgroundOnly) { update(sel.copy(darkBackgroundOnly = it)) }
            ToggleRow("Teljes olvasási terület takarása", sel.coverWholeArea) { update(sel.copy(coverWholeArea = it)) }
            FineRow("Betűméret ennél a területnél", sel.fontScale, 0.1..4.0, 0.01, "%") { update(sel.copy(fontScale = it)) }
            val style = store.style
            Text("A fordítás helye", color = Color.White, fontSize = 15.sp, modifier = Modifier.padding(start = 16.dp, top = 8.dp))
            SegmentedRow(listOf("original", "area", "custom"), sel.displayMode(style),
                { when (it) { "original" -> "Az angol helyén"; "area" -> "A dobozban"; else -> "Saját helyen" } }) { m ->
                update(sel.copy(display = m, place = if (m == "custom") sel.place ?: sel.customPlaceDefault(style) else sel.place))
            }
            if (sel.displayMode(style) == "custom") {
                val p = sel.place ?: sel.customPlaceDefault(style)
                FineRow("Vízszintes helyzet (közép)", p.x, 0.0..1.0, 0.0025, "±") { update(sel.copy(place = p.copy(x = it))) }
                FineRow("Magasság a képen (alja)", p.y, 0.05..1.0, 0.0025, "±") { update(sel.copy(place = p.copy(y = it))) }
                FineRow("Szélesség", p.width, 0.05..1.0, 0.0025, "±") { update(sel.copy(place = p.copy(width = it))) }
                TextRow("A képen a szaggatott „Fordítás helye” dobozt húzással is mozgathatod.", GColors.secondary, 13)
            }
            Text("Szöveg színe", color = Color.White, fontSize = 15.sp, modifier = Modifier.padding(start = 16.dp, top = 6.dp))
            Row(Modifier.padding(horizontal = 12.dp, vertical = 8.dp)) {
                swatches.forEach { hex ->
                    Box(Modifier.padding(4.dp).size(30.dp).background(hexColor(hex), CircleShape)
                        .border(if (sel.color == hex) 3.dp else 1.dp, if (sel.color == hex) GColors.accent else Color(0x55FFFFFF), CircleShape)
                        .clickable { update(sel.copy(color = hex)) })
                }
            }
            if (sel.kind == AreaKind.DIALOGUE) ToggleRow("Felirat helyének követése", sel.follow) { update(sel.copy(follow = it)) }
            fine("Bal szél", sel.region.x, 0f) { update(sel.copy(follow = false, region = sel.region.copy(x = it).clamped)) }
            fine("Felső szél", sel.region.y, 0f) { update(sel.copy(follow = false, region = sel.region.copy(y = it).clamped)) }
            fine("Szélesség", sel.region.width, 0.05f) { update(sel.copy(follow = false, region = sel.region.copy(width = it).clamped)) }
            fine("Magasság", sel.region.height, 0.03f) { update(sel.copy(follow = false, region = sel.region.copy(height = it).clamped)) }
            if (detect != null) ActionRow(if (detecting) "Keresés…" else "Felirat automatikus megkeresése", Icons.Filled.CenterFocusWeak, enabled = !detecting) {
                detecting = true
                note = "Keresem a szöveget, tartsd a képen a feliratot…"
                val id = sel.id
                val others = store.areas.filter { it.enabled && it.id != id }.map { it.region }
                scope.launch {
                    val found = detect(others)
                    detecting = false
                    val current = store.areas.firstOrNull { it.id == id }
                    if (found != null && current != null) { update(current.copy(region = found)); note = "Megvan, a terület a talált felirathoz igazodott." }
                    else note = "Nem találtam szöveget. Próbáld újra, amikor felirat látszik a képen."
                }
            }
            note?.let { TextRow(it, GColors.secondary, 13) }
            ActionRow("Terület duplikálása", Icons.Filled.ContentCopy) { select(duplicateArea(sel.id)) }
            ActionRow("Terület törlése", color = GColors.red) { confirmDelete = true }
        }
        section("Területek", "Koppints egy területre a képen vagy a listában. Húzással mozgatod, a sarkánál méretezed; a csúszkákkal pontosan beállíthatod. Minél szorosabb a terület, annál gyorsabb és pontosabb a felismerés.") {
            areas.forEach { a ->
                RowItem({ select(a.id) }) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Box(Modifier.size(12.dp).background(hexColor(a.color), CircleShape)); Spacer(Modifier.width(12.dp))
                        Text(a.name, color = Color.White, fontSize = 16.sp, fontWeight = if (a.id == selectedId) FontWeight.Bold else FontWeight.Normal, modifier = Modifier.weight(1f))
                        Switch(a.enabled, { update(a.copy(enabled = it)) }, colors = SwitchDefaults.colors(checkedTrackColor = GColors.green, checkedThumbColor = Color.White,
                            uncheckedTrackColor = Color(0x33FFFFFF), uncheckedThumbColor = Color.White, uncheckedBorderColor = Color.Transparent))
                    }
                }
            }
            Box {
                ActionRow("Új terület", Icons.Filled.Add) { addMenu = true }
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
        section {
            ActionRow("Visszaállítás alapra", color = GColors.red) { store.resetAreas(library.game(store.selectedGameId)?.name); select(store.areas.firstOrNull()?.id) }
        }
    }
    if (confirmDelete && sel != null) AlertDialog({ confirmDelete = false }, title = { Text("Törlöd ezt a területet?") },
        confirmButton = { TextButton({ confirmDelete = false; store.updateAreas(store.areas.filter { it.id != sel.id }); select(store.areas.firstOrNull()?.id) }) { Text("Törlés", color = GColors.red) } },
        dismissButton = { TextButton({ confirmDelete = false }) { Text("Mégse") } })
}

@Composable
private fun fine(title: String, value: Double, min: Float, set: (Double) -> Unit) =
    SliderRow(title, value.toFloat(), min..1f, "%.1f%%".format(value * 100)) { set(it.toDouble()) }

/** Másolat a területről (ugyanaz a fajta, méret és szín), közvetlenül alatta vagy fölötte, hogy máshová húzható legyen. Az új azonosítóját adja vissza. */
fun duplicateArea(id: String): String? {
    val store = App.store
    val src = store.areas.firstOrNull { it.id == id } ?: return null
    val r = src.region
    val below = r.y + r.height * 2 + 0.01 <= 1
    var region = r.copy(y = if (below) r.y + r.height + 0.01 else maxOf(0.0, r.y - r.height - 0.01))
    if (!below && region.y == 0.0) region = region.copy(x = minOf(1 - r.width, r.x + 0.05))
    val copy = src.copy(id = hu.gsub.app.core.newId(), name = src.name + " (másolat)", enabled = true, follow = false, region = region.clamped)
    store.updateAreas(store.areas + copy)
    return copy.id
}

/** A fordítás saját helye a képen: szaggatott doboz, húzással mozgatható. */
@Composable
private fun PlaceBox(area: ReadArea, v: androidx.compose.ui.geometry.Rect, update: (ReadArea) -> Unit) {
    val density = LocalDensity.current
    val current by rememberUpdatedState(area)
    val style = App.store.style
    val p = area.place ?: area.customPlaceDefault(style)
    val color = hexColor(area.color)
    with(density) {
        val h = v.height * 0.08f
        val w = (p.width * v.width).toFloat()
        val x = (v.left + p.x * v.width).toFloat() - w / 2
        val y = (v.top + p.y * v.height).toFloat() - h
        Box(Modifier.offset(x.toDp(), y.toDp()).size(w.toDp(), h.toDp())
            .background(Color(0x59000000))
            .border(2.dp, color)
            .pointerInput(area.id, v) {
                detectDragGestures { change, drag ->
                    change.consume()
                    val c = current
                    val base = c.place ?: c.customPlaceDefault(App.store.style)
                    update(c.copy(display = "custom", place = base.copy(x = (base.x + drag.x / v.width).coerceIn(0.0, 1.0),
                        y = (base.y + drag.y / v.height).coerceIn(0.05, 1.0))))
                }
            }, contentAlignment = Alignment.Center) {
            Text("Fordítás helye", color = color, fontSize = 10.sp, fontWeight = FontWeight.Bold)
        }
    }
}
