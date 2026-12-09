package hu.gsub.app.ui

import android.annotation.SuppressLint
import android.graphics.Bitmap
import android.view.ViewGroup
import android.webkit.CookieManager
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.Toast
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Info
import androidx.compose.material.icons.filled.MenuBook
import androidx.compose.material.icons.filled.SportsEsports
import androidx.compose.material.icons.filled.TextFields
import androidx.compose.material.icons.filled.Translate
import androidx.compose.material.icons.filled.Tv
import androidx.compose.material.icons.filled.Verified
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import hu.gsub.app.App
import hu.gsub.app.Nav
import hu.gsub.app.Screen
import hu.gsub.app.core.Engine
import hu.gsub.app.core.PsnLogin
import hu.gsub.app.core.SavedConsole
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

val VERSION_TEXT = "G-Sub ${hu.gsub.app.BuildConfig.VERSION_NAME} Android · Zónapárok: olvasási zóna ↔ feliratzóna."

@Composable
fun HomeScreen(nav: Nav, connect: (SavedConsole) -> Unit) {
    val store = App.store
    val library = App.library
    val tv = App.tv
    val scope = rememberCoroutineScope()
    var manual by remember { mutableStateOf(false) }
    var notice by remember { mutableStateOf<String?>(null) }
    var gameMenu by remember { mutableStateOf(false) }
    var confirmDelete by remember { mutableStateOf<SavedConsole?>(null) }

    GScreen("G-Sub", onBack = null) {
        section("PlayStation-fiók", footer = if (store.accountId == null) "Erre csak egyszer van szükség: a konzol párosításához kell a fiókod azonosítója." else null) {
            if (store.accountId != null) {
                RowItem { Row(verticalAlignment = Alignment.CenterVertically) {
                    Icon(Icons.Filled.Verified, null, tint = GColors.green); Spacer(Modifier.width(10.dp))
                    Text("Bejelentkezve", color = GColors.green, fontSize = 16.sp)
                } }
                Divider()
                ActionRow("Másik fiók", color = GColors.red) { store.setAccount(null) }
            } else {
                ActionRow("Bejelentkezés a PlayStation-fiókba") { nav.push(Screen.Login) }
                Divider()
                ActionRow("Fiókazonosító beírása kézzel") { manual = true }
            }
        }

        section("Konzolok") {
            if (store.consoles.isEmpty()) TextRow("Még nincs párosított konzol.", GColors.secondary)
            store.consoles.forEach { console ->
                Column(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 10.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Icon(Icons.Filled.SportsEsports, null, tint = Color.White); Spacer(Modifier.width(10.dp))
                        Column(Modifier.weight(1f)) {
                            Text(console.name, color = Color.White, fontWeight = FontWeight.SemiBold, fontSize = 17.sp)
                            Text("${if (console.ps5) "PS5" else "PS4"} · ${console.host}", color = GColors.secondary, fontSize = 13.sp)
                        }
                        IconButton(onClick = { confirmDelete = console }) { Icon(Icons.Filled.Delete, "Törlés", tint = GColors.secondary) }
                    }
                    Row(Modifier.padding(top = 8.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        GlassButton("Kapcsolódás", prominent = true) {
                            if (store.accountId == null) notice = "Előbb jelentkezz be a PlayStation-fiókodba." else connect(console)
                        }
                        GlassButton("Felébresztés") {
                            scope.launch {
                                val ok = withContext(Dispatchers.IO) { Engine.wake(console) }
                                notice = if (ok) "Ébresztés elküldve. Várj kb. 20 másodpercet, aztán kapcsolódj." else "Az ébresztést nem sikerült elküldeni."
                            }
                        }
                    }
                }
                Divider()
            }
            NavRow("Konzol párosítása") { nav.push(Screen.Pair) }
        }

        section("Játék és fordítás") {
            Box {
                NavRow("Játék", library.game(store.selectedGameId)?.name ?: "Nincs kiválasztva") { gameMenu = true }
                DropdownMenu(gameMenu, { gameMenu = false }) {
                    DropdownMenuItem(text = { Text("Nincs kiválasztva") }, onClick = { store.selectGame(null); gameMenu = false })
                    library.games.forEach { g ->
                        DropdownMenuItem(text = { Text(g.name) }, onClick = { store.selectGame(g.id); store.applyPresetIfNeeded(g); gameMenu = false })
                    }
                }
            }
            Divider()
            NavRow("Tudásbázis (feliratfájlok)", icon = Icons.Filled.MenuBook) { nav.push(Screen.Games) }
            Divider()
            NavRow("Fordítás (MI)", if (store.aiEnabled) store.aiProvider.title else "Kikapcsolva", Icons.Filled.Translate) { nav.push(Screen.AI) }
        }

        section("Beállítások") {
            NavRow("Tévé (G-Sub TV)", if (store.tvEnabled) tv.status.text else "Kikapcsolva", Icons.Filled.Tv) { nav.push(Screen.TV) }
            Divider()
            NavRow("Felirat megjelenése", icon = Icons.Filled.TextFields) { nav.push(Screen.Style) }
            Divider()
            ToggleRow("Full HD kép (élesebb felirat)", store.fullHD) { store.updateFullHD(it) }
            Divider()
            ToggleRow("Futás háttérben (kép a képben)", store.backgroundEnabled) { store.updateBackground(it) }
            Divider()
            ToggleRow("A játék hangja a telefonon is", store.phoneAudio) { store.updatePhoneAudio(it) }
        }

        section("Névjegy") {
            NavRow("Licenc és nyílt forrású összetevők", icon = Icons.Filled.Info) { nav.push(Screen.About) }
        }
        item { Text(VERSION_TEXT, color = GColors.secondary, fontSize = 12.sp, modifier = Modifier.padding(14.dp)) }
    }

    if (manual) {
        var text by remember { mutableStateOf("") }
        AlertDialog(onDismissRequest = { manual = false },
            title = { Text("PSN-fiókazonosító") },
            text = { Column {
                Text("A base64 formátumú, 12 karakteres azonosító.", color = GColors.secondary)
                GField(text, { text = it }, "pl. AbCdEfGh12E=")
            } },
            confirmButton = { TextButton({ if (!store.setAccountBase64(text)) notice = "Ez nem érvényes fiókazonosító."; manual = false }) { Text("Mentés") } },
            dismissButton = { TextButton({ manual = false }) { Text("Mégse") } })
    }
    confirmDelete?.let { c ->
        AlertDialog(onDismissRequest = { confirmDelete = null }, title = { Text("Törlöd ezt a konzolt?") }, text = { Text(c.name) },
            confirmButton = { TextButton({ store.updateConsoles(store.consoles.filter { it.id != c.id }); confirmDelete = null }) { Text("Törlés", color = GColors.red) } },
            dismissButton = { TextButton({ confirmDelete = null }) { Text("Mégse") } })
    }
    notice?.let { Notice(it) { notice = null } }
}

@Composable
fun Notice(text: String, onDismiss: () -> Unit) {
    AlertDialog(onDismissRequest = onDismiss, title = { Text("G-Sub") }, text = { Text(text) },
        confirmButton = { TextButton(onDismiss) { Text("Rendben") } })
}

@Composable
fun GField(value: String, onChange: (String) -> Unit, placeholder: String, modifier: Modifier = Modifier, keyboard: KeyboardType = KeyboardType.Text,
           secret: Boolean = false, singleLine: Boolean = true, minLines: Int = 1) {
    OutlinedTextField(value, onChange, modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 6.dp),
        placeholder = { Text(placeholder, color = GColors.secondary) }, singleLine = singleLine, minLines = minLines,
        keyboardOptions = KeyboardOptions(keyboardType = keyboard),
        visualTransformation = if (secret) PasswordVisualTransformation() else VisualTransformation.None,
        shape = RoundedCornerShape(14.dp),
        colors = OutlinedTextFieldDefaults.colors(focusedBorderColor = GColors.accent, unfocusedBorderColor = GColors.glassBorder,
            focusedTextColor = Color.White, unfocusedTextColor = Color.White, cursorColor = GColors.accent,
            focusedContainerColor = Color(0x14FFFFFF), unfocusedContainerColor = Color(0x0AFFFFFF)))
}

fun isIPv4(text: String): Boolean {
    val parts = text.trim().split(".")
    return parts.size == 4 && parts.all { p -> p.isNotEmpty() && p.length <= 3 && p.all { it.isDigit() } && p.toInt() <= 255 }
}

/** Magyar billentyűzeten a tizedesjel vessző: pontra cseréljük. */
fun fixIp(value: String) = value.replace(',', '.').filter { it.isDigit() || it == '.' }

@Composable
fun PairScreen(back: () -> Unit) {
    val store = App.store
    var ps5 by remember { mutableStateOf(true) }
    var host by remember { mutableStateOf("") }
    var pin by remember { mutableStateOf("") }
    var pairing by remember { mutableStateOf<Engine.Pairing?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    DisposableEffect(Unit) { onDispose { pairing?.cancel() } }
    val canPair = isIPv4(host) && pin.length == 8 && pin.all { it.isDigit() } && store.accountId != null && pairing == null

    GScreen("Konzol párosítása", back) {
        section {
            TextRow(if (ps5) "A PS5-ön: Beállítások › Rendszer › Távoli lejátszás › Eszköz összekapcsolása. A képernyőn megjelenik egy 8 jegyű kód."
                    else "A PS4-en: Beállítások › Távoli lejátszás kapcsolati beállításai › Eszköz hozzáadása.")
            TextRow("A konzol IP-címét itt találod: Beállítások › Hálózat › Kapcsolat állapota.", GColors.secondary)
        }
        section("Konzol") {
            SegmentedRow(listOf(true, false), ps5, { if (it) "PS5" else "PS4" }) { ps5 = it }
            GField(host, { host = fixIp(it) }, "IP-cím, pl. 192.168.1.50", keyboard = KeyboardType.Decimal)
            GField(pin, { pin = it.filter { c -> c.isDigit() }.take(8) }, "8 jegyű kód", keyboard = KeyboardType.NumberPassword)
        }
        section(footer = if (store.accountId == null) "Előbb jelentkezz be a PlayStation-fiókodba a főoldalon." else null) {
            RowItem(if (canPair) ({
                val address = host.trim()
                pairing = Engine.Pairing(address, ps5, store.accountId!!, pin.toInt()) { console, message ->
                    pairing = null
                    if (console != null) {
                        store.updateConsoles(store.consoles.filter { it.host != address } + console)
                        back()
                    } else error = message ?: "Ismeretlen hiba."
                }
            }) else null) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(if (pairing == null) "Párosítás" else "Párosítás folyamatban…", color = if (canPair || pairing != null) GColors.accent else GColors.secondary,
                        fontSize = 16.sp, modifier = Modifier.weight(1f))
                    if (pairing != null) CircularProgressIndicator(Modifier.size(20.dp), color = GColors.accent, strokeWidth = 2.dp)
                }
            }
        }
    }
    error?.let { AlertDialog({ error = null }, title = { Text("Nem sikerült") }, text = { Text(it) }, confirmButton = { TextButton({ error = null }) { Text("Rendben") } }) }
}

@SuppressLint("SetJavaScriptEnabled")
@Composable
fun LoginScreen(back: () -> Unit) {
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    var working by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    GSubBackground {
        Column(Modifier.fillMaxSize().statusBarsPadding()) {
            Row(Modifier.fillMaxWidth().padding(8.dp), verticalAlignment = Alignment.CenterVertically) {
                IconButton(back, Modifier.glass(CircleShape)) { Icon(Icons.Filled.Close, "Mégse", tint = Color.White) }
                Spacer(Modifier.width(10.dp))
                Text("PlayStation-fiók", color = Color.White, fontSize = 20.sp, fontWeight = FontWeight.Bold)
            }
            Box(Modifier.fillMaxSize().padding(8.dp).glass(RoundedCornerShape(18.dp))) {
                AndroidView(factory = { ctx ->
                    CookieManager.getInstance().removeAllCookies(null)
                    WebView(ctx).apply {
                        layoutParams = ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
                        settings.javaScriptEnabled = true
                        settings.domStorageEnabled = true
                        webViewClient = object : WebViewClient() {
                            private fun check(url: String): Boolean {
                                if (!url.startsWith(PsnLogin.REDIRECT)) return false
                                val code = PsnLogin.code(url)
                                if (code != null && !working) {
                                    working = true
                                    scope.launch {
                                        try {
                                            App.store.setAccount(PsnLogin.accountId(code))
                                            Toast.makeText(context, "Bejelentkezve", Toast.LENGTH_SHORT).show()
                                            back()
                                        } catch (e: Exception) { error = e.message; working = false }
                                    }
                                }
                                return true
                            }
                            override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest) = check(request.url.toString())
                            override fun onPageStarted(view: WebView, url: String, favicon: Bitmap?) { if (check(url)) view.stopLoading() }
                        }
                        loadUrl(PsnLogin.loginUrl)
                    }
                }, modifier = Modifier.fillMaxSize())
                if (working) Box(Modifier.fillMaxSize().background(Color(0x99000000)), contentAlignment = Alignment.Center) {
                    Row(Modifier.glass(RoundedCornerShape(16.dp), true).padding(18.dp), verticalAlignment = Alignment.CenterVertically) {
                        CircularProgressIndicator(Modifier.size(22.dp), color = Color.White, strokeWidth = 2.dp); Spacer(Modifier.width(12.dp))
                        Text("Fiókazonosító lekérése…", color = Color.White)
                    }
                }
            }
        }
    }
    error?.let { AlertDialog({ error = null }, title = { Text("Nem sikerült") }, text = { Text(it) }, confirmButton = { TextButton({ error = null }) { Text("Rendben") } }) }
}

@Composable
fun AboutScreen(back: () -> Unit) {
    val context = LocalContext.current
    GScreen("Névjegy", back) {
        section("Licenc") {
            TextRow("A G-Sub szabad szoftver, a GNU Affero General Public License 3.0 (AGPL-3.0) alatt. A teljes forráskód nyilvánosan elérhető:")
            RowItem({ context.startActivity(android.content.Intent(android.content.Intent.ACTION_VIEW, android.net.Uri.parse("https://github.com/snorbertsipos83-ux/G-Sub-app"))) }) {
                Text("github.com/snorbertsipos83-ux/G-Sub-app", color = GColors.accent)
            }
        }
        section("Felhasznált nyílt forrású munkák") {
            credit("Chiaki", "Florian Märkl és közreműködői · AGPL-3.0 (OpenSSL-kivétellel)", "A PlayStation Remote Play kapcsolat alapja.")
            credit("chiaki-ng", "A chiaki-ng közreműködői · AGPL-3.0", "A Chiaki továbbfejlesztett változata.")
            credit("Pylux", "ForWard Technologies LLC · AGPL-3.0", "A chiaki-ng továbbfejlesztett változata; a G-Sub ennek a motorját használja.")
            credit("Beépített könyvtárak", "Mbed TLS, curl, nanopb, Jerasure, GF-Complete, Opus, Oboe, json-c, miniupnpc", "A saját licencük szerint.")
            credit("Google ML Kit", "Google · ML Kit feltételei", "Szövegfelismerés a telefonon, helyben.")
        }
        section("Egyéb") {
            TextRow("A PlayStation, a PS5 és a DualSense a Sony Interactive Entertainment védjegyei. A G-Sub nem kapcsolódik hozzájuk, és nem általuk jóváhagyott termék.")
            Divider()
            TextRow("A betöltött feliratfájlok (pl. rajongói magyarítások) a fordítóik munkái, csak saját használatra.")
        }
    }
}

@Composable
private fun credit(name: String, who: String, what: String) {
    Column(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 8.dp)) {
        Text(name, color = Color.White, fontWeight = FontWeight.SemiBold, fontSize = 16.sp)
        Text(who, color = GColors.secondary, fontSize = 12.sp)
        Text(what, color = Color.White, fontSize = 12.sp)
    }
}

