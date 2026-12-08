package hu.gsub.app.ui

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.AutoFixHigh
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Download
import androidx.compose.material.icons.filled.PlaylistAdd
import androidx.compose.material.icons.filled.Share
import androidx.compose.material.icons.filled.Undo
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.FileProvider
import hu.gsub.app.App
import hu.gsub.app.Nav
import hu.gsub.app.Screen
import hu.gsub.app.core.AITranslator
import hu.gsub.app.core.EntrySource
import hu.gsub.app.core.LinePair
import hu.gsub.app.core.SubEntry
import hu.gsub.app.core.SubtitleImporter
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File

@Composable
fun GamesScreen(nav: Nav) {
    val store = App.store
    val library = App.library
    var ask by remember { mutableStateOf(false) }
    var delete by remember { mutableStateOf<hu.gsub.app.core.GameInfo?>(null) }
    GScreen("Tudásbázis", { nav.pop() }) {
        section(footer = "Játékonként tárolja a kész feliratfájlokat és az MI által lefordított sorokat. Ami benne van, azt az app azonnal, internet és költség nélkül írja ki.") {
            library.games.forEach { game ->
                RowItem({ nav.push(Screen.Game(game.id)) }) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f)) {
                            Text(game.name, color = Color.White, fontSize = 17.sp, fontWeight = FontWeight.SemiBold)
                            Text("${game.entryCount} felirat" + if (game.revisedCount > 0) " · ${game.revisedCount} javítva" else "", color = GColors.secondary, fontSize = 13.sp)
                        }
                        if (store.selectedGameId == game.id) Icon(Icons.Filled.CheckCircle, null, tint = GColors.green)
                        IconButton({ delete = game }) { Icon(Icons.Filled.Delete, "Törlés", tint = GColors.secondary) }
                    }
                }
                Divider()
            }
            ActionRow("Új játék", Icons.Filled.Add) { ask = true }
        }
    }
    if (ask) {
        var name by remember { mutableStateOf("") }
        AlertDialog({ ask = false }, title = { Text("Új játék") }, text = { GField(name, { name = it }, "A játék neve, pl. GTA VI") },
            confirmButton = { TextButton({
                val n = name.trim()
                if (n.isNotEmpty()) {
                    val g = library.addGame(n)
                    if (store.selectedGameId == null) store.selectGame(g.id)
                    store.applyPresetIfNeeded(g)
                }
                ask = false
            }) { Text("Hozzáadás") } },
            dismissButton = { TextButton({ ask = false }) { Text("Mégse") } })
    }
    delete?.let { g ->
        AlertDialog({ delete = null }, title = { Text("Törlöd a(z) ${g.name} játékot?") }, text = { Text("A feliratai és a gyűjtött sorai is törlődnek. Ez nem vonható vissza.") },
            confirmButton = { TextButton({ if (store.selectedGameId == g.id) store.selectGame(null); library.deleteGame(g); delete = null }) { Text("Törlés", color = GColors.red) } },
            dismissButton = { TextButton({ delete = null }) { Text("Mégse") } })
    }
}

private enum class DeleteKind(val title: String) {
    FILE("Betöltött feliratfájl sorainak törlése"), AI("MI által fordított sorok törlése"),
    ALL("Minden felirat törlése ennél a játéknál"), CAPTURED("Gyűjtött sorok törlése")
}

private fun displayName(context: Context, uri: Uri): String =
    context.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
        if (c.moveToFirst()) c.getString(0) else null
    } ?: uri.lastPathSegment ?: "fajl"

@Composable
fun GameDetailScreen(gameId: String, nav: Nav) {
    val store = App.store
    val library = App.library
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val game = library.game(gameId)
    var notice by remember { mutableStateOf<String?>(null) }
    var working by remember { mutableStateOf<String?>(null) }
    var search by remember { mutableStateOf("") }
    var all by remember { mutableStateOf<List<SubEntry>>(emptyList()) }
    var results by remember { mutableStateOf<List<SubEntry>>(emptyList()) }
    var seenOnly by remember { mutableStateOf(true) }
    var unchecked by remember { mutableIntStateOf(0) }
    var seenUnchecked by remember { mutableIntStateOf(0) }
    var capTotal by remember { mutableIntStateOf(0) }
    var capMissing by remember { mutableIntStateOf(0) }
    var exportFile by remember { mutableStateOf<File?>(null) }
    var revising by remember { mutableStateOf<Job?>(null) }
    var filling by remember { mutableStateOf<Job?>(null) }
    var progress by remember { mutableStateOf(0 to 0) }
    var confirmRevise by remember { mutableStateOf(false) }
    var confirmRestore by remember { mutableStateOf(false) }
    var pendingDelete by remember { mutableStateOf<DeleteKind?>(null) }

    fun runSearch() {
        val q = search.trim()
        val source = all
        scope.launch {
            results = withContext(Dispatchers.Default) {
                if (q.isEmpty()) source.take(40)
                else source.asSequence().filter { it.en.contains(q, true) || it.hu.contains(q, true) }.take(60).toList()
            }
        }
    }

    suspend fun reload() {
        val list = library.entries(gameId)
        unchecked = list.count { it.checked != true }
        seenUnchecked = list.count { it.checked != true && it.seen == true }
        val name = library.game(gameId)?.name ?: "jatek"
        val info = withContext(Dispatchers.IO) {
            val lines = library.loadCaptured(gameId)
            Triple(lines.size, lines.count { it.hu.isNullOrEmpty() }, library.exportCaptured(gameId, name, toDownloads = true))
        }
        capTotal = info.first; capMissing = info.second; exportFile = info.third
        all = list
        runSearch()
    }

    LaunchedEffect(gameId) { reload() }
    DisposableEffect(Unit) { onDispose { revising?.cancel(); filling?.cancel() } }

    val picker = rememberLauncherForActivityResult(ActivityResultContracts.OpenMultipleDocuments()) { uris ->
        if (uris.isEmpty()) return@rememberLauncherForActivityResult
        working = "Fájl beolvasása…"
        scope.launch {
            try {
                val pairs = withContext(Dispatchers.IO) {
                    SubtitleImporter.load(uris.map { u ->
                        val bytes = context.contentResolver.openInputStream(u)?.use { it.readBytes() }
                            ?: throw hu.gsub.app.core.ImportException("A(z) ${displayName(context, u)} fájlt nem sikerült beolvasni.")
                        SubtitleImporter.InFile(displayName(context, u), bytes)
                    })
                }
                working = "${pairs.size} sorpár mentése a tudásbázisba…"
                val (added, updated) = library.importPairs(pairs, gameId)
                working = null
                notice = "Betöltve: ${pairs.size} sorpár. Új: $added, frissítve: $updated."
                if (store.selectedGameId == null) store.selectGame(gameId)
                reload()
            } catch (e: Exception) {
                working = null
                notice = e.message ?: "A fájlt nem sikerült beolvasni."
            }
        }
    }

    fun startRevision() {
        val settings = store.aiSettings
        if (!settings.isUsable) { notice = "Előbb add meg az API-kulcsot a Fordítás beállításainál."; return }
        val name = game?.name ?: "játék"
        val onlySeen = seenOnly
        revising = scope.launch {
            val entries = library.entries(gameId).toMutableList()
            val todo = entries.indices.filter { entries[it].checked != true && (!onlySeen || entries[it].seen == true) }
            progress = 0 to todo.size
            var failures = 0
            var stopMessage: String? = null
            for (chunk in todo.chunked(40)) {
                if (!isActive) break
                try {
                    val revised = AITranslator.revise(chunk.map { LinePair(entries[it].en, entries[it].hu) }, name, settings)
                    chunk.forEachIndexed { o, i ->
                        val e = entries[i]
                        entries[i] = if (revised[o] != e.hu) e.copy(originalHu = e.originalHu ?: e.hu, hu = revised[o], source = EntrySource.REVISED, checked = true)
                                     else e.copy(checked = true)
                    }
                    library.save(entries, gameId)
                    progress = (progress.first + chunk.size) to progress.second
                    failures = 0
                } catch (e: CancellationException) { break }
                catch (e: Exception) { if (++failures >= 3) { stopMessage = "A javítás megállt: ${e.message}"; break } }
            }
            notice = stopMessage ?: "A javítás kész: ${progress.first} sor átnézve."
            revising = null
            reload()
        }
    }

    fun fillMissing() {
        val settings = store.aiSettings
        if (!settings.isUsable) { notice = "Előbb add meg az API-kulcsot a Fordítás beállításainál."; return }
        val name = game?.name ?: "játék"
        filling = scope.launch {
            val lines = withContext(Dispatchers.IO) { library.loadCaptured(gameId) }.sortedBy { it.firstSeen }.toMutableList()
            val todo = lines.indices.filter { lines[it].hu.isNullOrEmpty() }
            progress = 0 to todo.size
            val newPairs = ArrayList<LinePair>()
            var failures = 0
            var stopMessage: String? = null
            for (chunk in todo.chunked(30)) {
                if (!isActive) break
                try {
                    val hu = AITranslator.translateBatch(chunk.map { lines[it].en }, name, settings)
                    chunk.forEachIndexed { o, i -> hu[o]?.let { t -> lines[i] = lines[i].copy(hu = t); newPairs.add(LinePair(lines[i].en, t)) } }
                    val snapshot = lines.toList()
                    withContext(Dispatchers.IO) { library.writeCaptured(snapshot, gameId) }
                    progress = (progress.first + chunk.size) to progress.second
                    failures = 0
                } catch (e: CancellationException) { break }
                catch (e: Exception) { if (++failures >= 3) { stopMessage = "A fordítás megállt: ${e.message}"; break } }
            }
            if (newPairs.isNotEmpty()) library.importAIPairs(newPairs, gameId)
            notice = stopMessage ?: "${newPairs.size} új fordítás került a tudásbázisba."
            filling = null
            reload()
        }
    }

    val busy = working != null || revising != null || filling != null
    GScreen(game?.name ?: "Játék", { nav.pop() }) {
        if (game == null) return@GScreen
        section {
            if (store.selectedGameId == game.id) RowItem { Row(verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Filled.CheckCircle, null, tint = GColors.green); Spacer(Modifier.width(10.dp))
                Text("Ezt használja játék közben", color = GColors.green, fontSize = 16.sp)
            } }
            else ActionRow("Ezt a játékot használja") { store.selectGame(game.id); store.applyPresetIfNeeded(game) }
            Divider(); InfoRow("Feliratok", "${game.entryCount}")
            Divider(); InfoRow("MI-vel javítva", "${game.revisedCount}")
        }
        section(footer = "Egy fájlt válassz, amiben az angol és a magyar szöveg is benne van (CSV, TSV, JSON, PO, ZIP), vagy egyszerre két fájlt: egy angolt és egy magyart (például ORIGINAL.txt és TRANSLATED.txt, soronként egymásnak megfelelve). Nagy fájlnál a betöltés fél-egy percig is eltarthat.") {
            val w = working
            if (w != null) RowItem { Row(verticalAlignment = Alignment.CenterVertically) {
                CircularProgressIndicator(Modifier.size(20.dp), color = GColors.accent, strokeWidth = 2.dp); Spacer(Modifier.width(12.dp))
                Text(w, color = Color.White)
            } }
            else ActionRow("Feliratfájl betöltése", Icons.Filled.Download, enabled = !busy) { picker.launch(arrayOf("*/*")) }
        }
        section(footer = "Az MI átnézi a meglévő fordításokat: kijavítja a félrefordításokat, és természetesebbé teszi a mondatokat. A már átnézett sorokat kihagyja, így bármikor leállíthatod és folytathatod. Az eredeti fordítás megmarad. Nagy fájlnál érdemes csak a játékban már előkerült sorokat javíttatni, az olcsó és gyors; az összes sor javítása sok pénzbe kerülhet.") {
            if (revising != null) {
                Progress("Javítás", progress)
                ActionRow("Javítás leállítása", color = GColors.red) { revising?.cancel() }
            } else {
                SegmentedRow(listOf(true, false), seenOnly, { if (it) "Játékban előkerült ($seenUnchecked)" else "Összes ($unchecked)" }) { seenOnly = it }
                ActionRow("Feliratok javítása MI-vel", Icons.Filled.AutoFixHigh, enabled = (if (seenOnly) seenUnchecked else unchecked) > 0 && !busy) { confirmRevise = true }
                Divider()
                ActionRow("Eredeti fordítások visszaállítása", Icons.Filled.Undo, GColors.red, enabled = game.revisedCount > 0 && !busy) { confirmRestore = true }
            }
        }
        section("Játék közben gyűjtött sorok", "Játék közben az app minden kiolvasott eredeti angol sort elment ehhez a játékhoz, azokat is, amikhez még nincs fordítás. Ezekből bővül a játék nyelvi tudástára. A CSV-fájl a telefon Letöltések › G-Sub mappájában is megtalálható. Táblázatkezelőben szerkeszthető, és a „Feliratfájl betöltése” gombbal visszatölthető.") {
            InfoRow("Összegyűjtött sorok", "$capTotal"); Divider()
            InfoRow("Ebből fordítás nélkül", "$capMissing"); Divider()
            if (filling != null) {
                Progress("Fordítás", progress)
                ActionRow("Leállítás", color = GColors.red) { filling?.cancel() }
            } else ActionRow("Hiányzó fordítások pótlása MI-vel", Icons.Filled.PlaylistAdd, enabled = capMissing > 0 && !busy) { fillMissing() }
            exportFile?.let { f ->
                Divider()
                ActionRow("Gyűjtött sorok mentése / megosztása (CSV)", Icons.Filled.Share) {
                    val uri = FileProvider.getUriForFile(context, "hu.gsub.app.files", f)
                    context.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/csv").putExtra(Intent.EXTRA_STREAM, uri)
                        .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION), "Gyűjtött sorok"))
                }
            }
        }
        section("Törlés", "A feliratfájl törlése után újra betöltheted ugyanazt vagy egy javított változatot. Egy-egy sort a lenti keresőben a kuka gombbal törölhetsz, rákoppintva pedig kézzel javíthatod.") {
            DeleteKind.values().forEachIndexed { i, k ->
                if (i > 0) Divider()
                ActionRow(k.title, color = GColors.red, enabled = !busy) { pendingDelete = k }
            }
        }
        section("Keresés a feliratok között") {
            GField(search, { search = it; runSearch() }, "Angol vagy magyar szöveg")
        }
        results.forEach { entry ->
            item(key = entry.id) {
                Row(Modifier.fillMaxWidth().glass().clickable {
                    nav.push(Screen.Editor(entry.en, entry.hu) { hu -> scope.launch { library.updateEntry(gameId, entry.id, hu); reload() } })
                }.padding(start = 16.dp, top = 10.dp, bottom = 10.dp), verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f)) {
                        Text(entry.en, color = GColors.secondary, fontSize = 12.sp)
                        Text(entry.hu, color = Color.White, fontSize = 15.sp)
                        if (entry.source == EntrySource.MANUAL) Text("✎ Kézzel javítva", color = GColors.green, fontSize = 11.sp)
                        entry.originalHu?.let { Text("Eredeti: $it", color = GColors.orange, fontSize = 11.sp) }
                    }
                    IconButton({
                        results = results.filter { it.id != entry.id }
                        scope.launch { library.removeEntries(gameId) { it.id == entry.id }; reload() }
                    }) { Icon(Icons.Filled.Delete, "Törlés", tint = GColors.secondary) }
                }
            }
        }
    }

    if (confirmRevise) {
        val n = if (seenOnly) seenUnchecked else unchecked
        AlertDialog({ confirmRevise = false }, title = { Text("Feliratok javítása MI-vel") },
            text = { Text("$n sort küld el részletekben a(z) ${store.aiProvider.title} fordítónak. Ez a kulcsodhoz tartozó keretből fizetődik${if (n > 20000) ", és ennyi sornál ez nagyon sok pénz lehet" else ""}.") },
            confirmButton = { TextButton({ confirmRevise = false; startRevision() }) { Text("Javítás indítása") } },
            dismissButton = { TextButton({ confirmRevise = false }) { Text("Mégse") } })
    }
    if (confirmRestore) {
        AlertDialog({ confirmRestore = false }, title = { Text("Visszaállítod az eredeti fordításokat?") },
            confirmButton = { TextButton({
                confirmRestore = false
                scope.launch { working = "Visszaállítás…"; val c = library.restoreOriginals(gameId); working = null; notice = "$c sor visszaállítva."; reload() }
            }) { Text("Visszaállítás", color = GColors.red) } },
            dismissButton = { TextButton({ confirmRestore = false }) { Text("Mégse") } })
    }
    pendingDelete?.let { kind ->
        AlertDialog({ pendingDelete = null }, title = { Text(kind.title) }, text = { Text("Ez nem vonható vissza.") },
            confirmButton = { TextButton({
                pendingDelete = null
                working = "Törlés…"
                scope.launch {
                    notice = when (kind) {
                        DeleteKind.FILE -> "${library.removeEntries(gameId) { it.source == EntrySource.FILE || it.source == EntrySource.REVISED }} sor törölve."
                        DeleteKind.AI -> "${library.removeEntries(gameId) { it.source == EntrySource.AI }} sor törölve."
                        DeleteKind.ALL -> "${library.removeEntries(gameId) { true }} sor törölve."
                        DeleteKind.CAPTURED -> { library.clearCaptured(gameId); "A gyűjtött sorok törölve." }
                    }
                    working = null
                    reload()
                }
            }) { Text("Törlés", color = GColors.red) } },
            dismissButton = { TextButton({ pendingDelete = null }) { Text("Mégse") } })
    }
    notice?.let { Notice(it) { notice = null } }
}

@Composable
private fun Progress(label: String, p: Pair<Int, Int>) {
    Column(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 10.dp)) {
        LinearProgressIndicator(progress = { if (p.second == 0) 0f else p.first.toFloat() / p.second }, modifier = Modifier.fillMaxWidth(),
            color = GColors.accent, trackColor = Color(0x33FFFFFF))
        Text("$label: ${p.first} / ${p.second} sor", color = GColors.secondary, fontSize = 12.sp, modifier = Modifier.padding(top = 6.dp))
    }
}
