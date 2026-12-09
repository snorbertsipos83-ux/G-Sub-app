package hu.gsub.app.ui

import android.content.Intent
import android.speech.RecognizerIntent
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Mic
import androidx.compose.material.icons.filled.Tv
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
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
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import hu.gsub.app.App
import hu.gsub.app.core.AIProvider
import hu.gsub.app.core.AITranslator
import hu.gsub.app.core.TvLink
import kotlinx.coroutines.launch

/** Egy fordítás kézi javítása: átírással vagy diktálással. */
@Composable
fun TranslationEditorScreen(english: String, current: String, back: () -> Unit, save: (String) -> Unit) {
    var text by remember { mutableStateOf(current) }
    val dictate = rememberLauncherForActivityResult(ActivityResultContracts.StartActivityForResult()) { r ->
        r.data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)?.firstOrNull()?.let { text = it }
    }
    GScreen("Fordítás javítása", back, action = {
        TextButton({ save(text); back() }, enabled = text.isNotBlank()) { Text("Mentés", fontWeight = FontWeight.Bold, color = if (text.isNotBlank()) GColors.accent else GColors.secondary) }
    }) {
        section("Eredeti angol") { TextRow(english) }
        section("Magyar fordítás", "Írd át, vagy diktáld be: koppints a mikrofon gombra (vagy a billentyűzet mikrofonjára). Mentés után ez a fordítás kerül a tudásbázisba, és legközelebb már ez jelenik meg.") {
            GField(text, { text = it }, "Magyar fordítás", singleLine = false, minLines = 2)
            ActionRow("Diktálás (magyarul)", Icons.Filled.Mic) {
                runCatching {
                    dictate.launch(Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
                        .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                        .putExtra(RecognizerIntent.EXTRA_LANGUAGE, "hu-HU")
                        .putExtra(RecognizerIntent.EXTRA_PROMPT, "Mondd a magyar fordítást"))
                }
            }
        }
        if (current.isNotEmpty() && current != text) section("Eddigi fordítás") {
            TextRow(current, GColors.secondary)
            ActionRow("Visszaírás az eddigire") { text = current }
        }
    }
}

@Composable
fun AISettingsScreen(back: () -> Unit) {
    val store = App.store
    val scope = rememberCoroutineScope()
    var claudeKey by remember { mutableStateOf(store.key(AIProvider.CLAUDE.keyName)) }
    var openAIKey by remember { mutableStateOf(store.key(AIProvider.OPENAI.keyName)) }
    var elevenKey by remember { mutableStateOf(store.key("elevenlabs")) }
    var voiceLoading by remember { mutableStateOf(false) }
    var voiceTesting by remember { mutableStateOf(false) }
    var voiceMessage by remember { mutableStateOf<String?>(null) }
    var voiceMenu by remember { mutableStateOf(false) }
    var maleMenu by remember { mutableStateOf(false) }
    var newNames by remember { mutableStateOf("") }
    var newGender by remember { mutableStateOf("") }
    var newStyle by remember { mutableStateOf("") }
    var speakerSearch by remember { mutableStateOf("") }
    var femaleMenu by remember { mutableStateOf(false) }
    val context = androidx.compose.ui.platform.LocalContext.current
    var testing by remember { mutableStateOf(false) }
    var result by remember { mutableStateOf<String?>(null) }
    GScreen("Fordítás", back) {
        section {
            ToggleRow("MI-fordítás, ha a felirat nincs a tudásbázisban", store.aiEnabled) { store.updateAI(enabled = it) }
            SegmentedRow(AIProvider.values().toList(), store.aiProvider, { it.title }) { store.updateAI(provider = it) }
        }
        section("Claude", AIProvider.CLAUDE.keyHint + ". A kulcs nem azonos a Claude-előfizetéssel, külön kell rá egyenleget feltölteni.") {
            GField(claudeKey, { claudeKey = it; store.setKey(AIProvider.CLAUDE.keyName, it) }, "Claude API-kulcs (sk-ant-…)", secret = true)
            GField(store.claudeModel, { store.updateAI(claude = it.trim()) }, "Modell")
        }
        section("ChatGPT", AIProvider.OPENAI.keyHint + ". A kulcs nem azonos a ChatGPT-előfizetéssel, külön kell rá egyenleget feltölteni.") {
            GField(openAIKey, { openAIKey = it; store.setKey(AIProvider.OPENAI.keyName, it) }, "OpenAI API-kulcs (sk-…)", secret = true)
            GField(store.openAIModel, { store.updateAI(openAI = it.trim()) }, "Modell")
        }
        section("Magyar hang (ElevenLabs)", "Játék közben a párbeszéd magyar fordítását felolvassa a telefon (vagy a hozzá kapcsolt fülhallgató/hangszóró). A kulcsot az elevenlabs.io oldalon, a profilodnál, az API Keys résznél találod. A felolvasás az ElevenLabs-kreditjeidből megy; a már egyszer felolvasott mondatokat a telefon elmenti, azok ismétlésnél ingyenesek.") {
            GField(elevenKey, { elevenKey = it; store.setKey("elevenlabs", it) }, "ElevenLabs API-kulcs", secret = true)
            ToggleRow("Magyar felolvasás játék közben", store.voiceEnabled) { store.updateVoice(enabled = it) }
            ActionRow(if (voiceLoading) "Betöltés…" else if (store.voiceList.isEmpty()) "Hangok betöltése" else "Hangok frissítése (${store.voiceList.size})",
                enabled = elevenKey.isNotEmpty() && !voiceLoading) {
                voiceLoading = true; voiceMessage = null
                scope.launch {
                    voiceMessage = try {
                        val list = hu.gsub.app.core.Narrator.voices(elevenKey.trim())
                        val named = store.knownSpeakers.mapNotNull { hu.gsub.app.core.VoiceCast.namedVoice(it, list)?.id }.toSet()
                        fun pick(current: String, gender: String, reserved: String) =
                            if (list.any { it.id == current }) current
                            else list.firstOrNull { it.gender == gender && it.id !in named && hu.gsub.app.core.VoiceCast.namedVoice(reserved, listOf(it)) == null }?.id ?: ""
                        // Az ismeretlen szereplők (Stranger) hangja semleges legyen, ne egy konkrét szereplőé (pl. Jason).
                        val charNames = store.knownSpeakers + listOf("jason", "lucia")
                        val current = list.firstOrNull { it.id == store.voiceId }
                        val strangerId = if (current == null || charNames.any { n -> hu.gsub.app.core.VoiceCast.namedVoice(n, listOf(current)) != null })
                            hu.gsub.app.core.VoiceCast.neutral(list, charNames)?.id ?: list.firstOrNull()?.id ?: "" else current.id
                        store.updateVoice(list = list, id = strangerId,
                            male = pick(store.maleVoiceId, "male", "jason"), female = pick(store.femaleVoiceId, "female", "lucia"))
                        if (list.isEmpty()) "Nem találtam hangot a fiókodban." else "${list.size} hang betöltve."
                    } catch (e: Exception) { e.message }
                    voiceLoading = false
                }
            }
            if (store.voiceList.isNotEmpty()) {
                Box {
                    NavRow("Ismeretlen szereplő (Stranger)", store.voiceList.firstOrNull { it.id == store.voiceId }?.name ?: "Válassz") { voiceMenu = true }
                    DropdownMenu(voiceMenu, { voiceMenu = false }) {
                        store.voiceList.forEach { v -> DropdownMenuItem(text = { Text(v.name) }, onClick = { store.updateVoice(id = v.id); voiceMenu = false }) }
                    }
                }
                ToggleRow("Szereplőnként más-más hang", store.voicePerSpeaker) { store.updateVoice(perSpeaker = it) }
                if (store.voicePerSpeaker) {
                    Box {
                        NavRow("Többi férfi szereplő", store.voiceList.firstOrNull { it.id == store.maleVoiceId }?.name ?: "Az alap hang") { maleMenu = true }
                        DropdownMenu(maleMenu, { maleMenu = false }) {
                            DropdownMenuItem(text = { Text("Az alap hang") }, onClick = { store.updateVoice(male = ""); maleMenu = false })
                            store.voiceList.forEach { v -> DropdownMenuItem(text = { Text(v.name) }, onClick = { store.updateVoice(male = v.id); maleMenu = false }) }
                        }
                    }
                    Box {
                        NavRow("Többi női szereplő", store.voiceList.firstOrNull { it.id == store.femaleVoiceId }?.name ?: "Az alap hang") { femaleMenu = true }
                        DropdownMenu(femaleMenu, { femaleMenu = false }) {
                            DropdownMenuItem(text = { Text("Az alap hang") }, onClick = { store.updateVoice(female = ""); femaleMenu = false })
                            store.voiceList.forEach { v -> DropdownMenuItem(text = { Text(v.name) }, onClick = { store.updateVoice(female = v.id); femaleMenu = false }) }
                        }
                    }
                }
                ToggleRow("Felolvasás a tévén", store.voiceOnTV) { store.updateVoice(onTV = it) }
                ActionRow(if (voiceTesting) "Felolvasás…" else "Hang kipróbálása", enabled = store.voiceId.isNotEmpty() && !voiceTesting) {
                    voiceTesting = true; voiceMessage = null
                    scope.launch {
                        try { hu.gsub.app.core.Narrator.test(context, elevenKey.trim(), store.voiceId) } catch (e: Exception) { voiceMessage = e.message }
                        voiceTesting = false
                    }
                }
            }
            voiceMessage?.let { TextRow(it, GColors.secondary, 13) }
        }
        if (store.voicePerSpeaker && store.voiceList.isNotEmpty()) section("Szereplők hozzáadása – ${App.library.game(store.selectedGameId)?.name ?: "nincs kiválasztott játék"}",
            "Minden játéknak saját szereplőlistája van; ez a most kiválasztott játék listája. Írhatsz egy nevet, vagy egyszerre többet is: vesszővel vagy soronként elválasztva (egy egész listát is bemásolhatsz). Ha megadod a nemét és a hangja stílusát (pl. mély, rekedt, idős, fiatal, nyugodt, kemény, lágy, brit), a program magától választ hozzá illő hangot a fiókodban lévők közül; lent bármikor átállíthatod.") {
            GField(newNames, { newNames = it }, "Nevek, pl. Jason, Lucia, Cal", singleLine = false, minLines = 2)
            SegmentedRow(listOf("", "m", "f"), newGender, { when (it) { "m" -> "Férfi"; "f" -> "Nő"; else -> "Magától" } }) { newGender = it }
            GField(newStyle, { newStyle = it }, "Hangja, pl. mély, rekedt, idős")
            ActionRow("Hozzáadás", enabled = newNames.isNotBlank()) {
                val cast = hu.gsub.app.core.VoiceCast
                newNames.split(',', ';', '\n').map { cast.key(it) }.filter { it.isNotEmpty() }.forEach { name ->
                    store.addSpeaker(name)
                    if (newGender.isNotEmpty()) store.setSpeakerGender(name, newGender)
                    val style = newStyle.trim()
                    // Saját, névre szóló hangja van (pl. Jason): azt nem írjuk felül.
                    if (cast.namedVoice(name, store.voiceList) == null && (newGender.isNotEmpty() || style.isNotEmpty())) {
                        val used = store.speakerVoices.values.toSet() + setOf(store.voiceId, store.maleVoiceId, store.femaleVoiceId)
                        cast.pick(newGender.ifEmpty { cast.guess(name) }, style, store.voiceList, used,
                            store.knownSpeakers.filter { it != name } + listOf("jason", "lucia"))?.let { store.setSpeakerVoice(name, it.id) }
                    }
                }
                newNames = ""; newStyle = ""
            }
        }
        if (store.voicePerSpeaker && store.knownSpeakers.isNotEmpty()) section("Szereplők",
            "Akinek a nevével egyező hang van a fiókodban (pl. Jason, Lucia), az mindig azon a hangon beszél, ezt nem lehet átállítani. A többieknek egyesével választhatsz saját hangot; ha „A neme szerint” marad, a többi férfi vagy női hangot kapja (a „Magától” a név alapján dönti el a nemét). Egy szereplőnek mindig csak egy hangja van.") {
            GField(speakerSearch, { speakerSearch = it }, "Szereplő keresése")
            val q = speakerSearch.trim().lowercase()
            val shown = if (q.isEmpty()) store.knownSpeakers else store.knownSpeakers.filter { it.contains(q) }
            if (shown.isEmpty()) TextRow("Nincs ilyen nevű szereplő.", GColors.secondary, 13)
            shown.forEach { name ->
                val named = hu.gsub.app.core.VoiceCast.namedVoice(name, store.voiceList)
                val g = hu.gsub.app.core.VoiceCast.gender(name, store.speakerGenders)
                val own = store.speakerVoices[name]?.takeIf { o -> store.voiceList.any { it.id == o } }
                val id = named?.id ?: own ?: when (g) { "m" -> store.maleVoiceId.ifEmpty { store.voiceId }; "f" -> store.femaleVoiceId.ifEmpty { store.voiceId }; else -> store.voiceId }
                TextRow("${name.replaceFirstChar { it.uppercase() }} – ${store.voiceList.firstOrNull { it.id == id }?.name ?: "alap hang"}", Color.White, 15)
                if (named == null) Box {
                    var open by remember(name) { mutableStateOf(false) }
                    NavRow("Hangja", own?.let { o -> store.voiceList.first { it.id == o }.name } ?: "A neme szerint") { open = true }
                    DropdownMenu(open, { open = false }) {
                        DropdownMenuItem(text = { Text("A neme szerint") }, onClick = { store.setSpeakerVoice(name, null); open = false })
                        store.voiceList.forEach { v -> DropdownMenuItem(text = { Text(v.name) }, onClick = { store.setSpeakerVoice(name, v.id); open = false }) }
                    }
                }
                if (named == null && own == null) SegmentedRow(listOf("", "m", "f"), store.speakerGenders[name] ?: "",
                    { when (it) { "m" -> "Férfi"; "f" -> "Nő"; else -> "Magától" } }) { store.setSpeakerGender(name, it.ifEmpty { null }) }
                ActionRow("${name.replaceFirstChar { it.uppercase() }} törlése a listából", color = GColors.red) { store.removeSpeaker(name) }
            }
        }
        section(footer = "A kulcsok csak ezen a telefonon, titkosítva tárolódnak. A fordítónak csak a felirat szövege és a játék neve megy el.") {
            RowItem(if (testing) null else ({
                testing = true; result = null
                val s = store.aiSettings
                scope.launch {
                    result = try { "Működik: „${AITranslator.test(s)}”" } catch (e: Exception) { "Hiba: ${e.message}" }
                    testing = false
                }
            })) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("Kipróbálás (${store.aiProvider.title})", color = GColors.accent, fontSize = 16.sp, modifier = Modifier.weight(1f))
                    if (testing) CircularProgressIndicator(Modifier.size(20.dp), color = GColors.accent, strokeWidth = 2.dp)
                }
            }
            result?.let { TextRow(it) }
        }
    }
}

@Composable
fun TVSettingsScreen(back: () -> Unit) {
    val store = App.store
    val tv = App.tv
    DisposableEffect(Unit) { tv.startBrowsing(); onDispose { } }
    fun connect() = tv.connect(store.tvHost, store.tvServiceName, store.tvCode)
    GScreen("Tévé", back) {
        section(footer = "A telefon a helyi Wi-Fin küldi át a magyar feliratot a tévén futó G-Sub TV appnak, a beállított betűmérettel, színekkel és dobozzal együtt. A tévé és a telefon legyen ugyanazon a hálózaton.") {
            ToggleRow("Feliratok a tévén is", store.tvEnabled) { on -> store.updateTV(enabled = on); if (on) connect() else tv.disconnect() }
            Divider()
            InfoRowColored("Állapot", if (store.tvEnabled) tv.status.text else "Kikapcsolva", if (tv.status == TvLink.Status.Connected) GColors.green else GColors.secondary)
        }
        section("Talált tévék") {
            if (tv.found.isEmpty()) RowItem { Row(verticalAlignment = Alignment.CenterVertically) {
                CircularProgressIndicator(Modifier.size(18.dp), color = GColors.accent, strokeWidth = 2.dp); Spacer(Modifier.width(12.dp))
                Text("Keresés… (a G-Sub TV-nek futnia kell a tévén)", color = GColors.secondary)
            } }
            tv.found.forEach { f ->
                RowItem({ store.updateTV(service = f.name, host = ""); if (store.tvEnabled) connect() }) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Icon(Icons.Filled.Tv, null, tint = Color.White); Spacer(Modifier.width(12.dp))
                        Text(f.name, color = Color.White, modifier = Modifier.weight(1f))
                        if (store.tvServiceName == f.name) Icon(Icons.Filled.Check, null, tint = GColors.green)
                    }
                }
            }
        }
        section("Párosítás", "A címet és a kódot a tévén, a G-Sub TV app főképernyőjén látod.") {
            GField(store.tvHost, { v -> val f = fixIp(v); store.updateTV(host = f, service = if (f.isNotEmpty()) "" else store.tvServiceName) },
                "A tévé címe, pl. 192.168.0.60 (ha nem jelenik meg fent)", keyboard = KeyboardType.Decimal)
            GField(store.tvCode, { store.updateTV(code = it.filter { c -> c.isDigit() }.take(4)) }, "Párosító kód a tévéről (4 számjegy)", keyboard = KeyboardType.NumberPassword)
            ActionRow("Kapcsolódás", enabled = store.tvCode.length == 4 && (store.tvHost.isNotEmpty() || store.tvServiceName.isNotEmpty())) {
                store.updateTV(enabled = true); connect()
            }
        }
        section {
            ActionRow(if (tv.testRunning) "Próbafelirat leállítása" else "Próbafelirat a tévén (1 perc)", enabled = tv.status == TvLink.Status.Connected) {
                if (tv.testRunning) tv.stopTest() else tv.sendTest(store.style, store.areas)
            }
        }
    }
}

@Composable
fun InfoRowColored(title: String, value: String, color: Color) {
    RowItem { Row { Text(title, color = Color.White, fontSize = 16.sp, modifier = Modifier.weight(1f)); Text(value, color = color, fontSize = 15.sp) } }
}
