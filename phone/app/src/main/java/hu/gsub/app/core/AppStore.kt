package hu.gsub.app.core

import android.content.Context
import android.content.SharedPreferences
import android.util.Base64
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.security.crypto.EncryptedSharedPreferences
import androidx.security.crypto.MasterKey
import kotlinx.serialization.decodeFromString
import kotlinx.serialization.encodeToString

/** Az app adatai: PSN-azonosító, konzolok, beállítások (ugyanazok, mint iPhone-on). */
class AppStore(context: Context) {
    private val prefs: SharedPreferences = context.getSharedPreferences("gsub", Context.MODE_PRIVATE)
    /** A titkosított kulcstár lassan (akár több másodperc alatt) jön létre először, ezért csak akkor, amikor kell, és háttérben előre. */
    private val secrets: SharedPreferences by lazy { runCatching {
        val key = MasterKey.Builder(context).setKeyScheme(MasterKey.KeyScheme.AES256_GCM).build()
        EncryptedSharedPreferences.create(context, "gsub-keys", key,
            EncryptedSharedPreferences.PrefKeyEncryptionScheme.AES256_SIV,
            EncryptedSharedPreferences.PrefValueEncryptionScheme.AES256_GCM)
    }.getOrElse { context.getSharedPreferences("gsub-keys-plain", Context.MODE_PRIVATE) } }

    /** Indításkor háttérszálon hívva: a kulcstár előkészítése, hogy később ne akassza meg a felületet. */
    fun warmUp() { runCatching { secrets.all } }

    private var loading = true

    var accountId by mutableStateOf<ByteArray?>(null); private set
    var consoles by mutableStateOf<List<SavedConsole>>(emptyList()); private set
    var fullHD by mutableStateOf(true); private set
    var selectedGameId by mutableStateOf<String?>(null); private set
    var gameAreas by mutableStateOf<Map<String, List<ReadArea>>>(emptyMap()); private set
    var areas by mutableStateOf(AreaPresets.standard); private set
    var aiEnabled by mutableStateOf(true); private set
    var aiProvider by mutableStateOf(AIProvider.CLAUDE); private set
    var claudeModel by mutableStateOf(AIProvider.CLAUDE.defaultModel); private set
    var openAIModel by mutableStateOf(AIProvider.OPENAI.defaultModel); private set
    var showEnglish by mutableStateOf(false); private set
    var style by mutableStateOf(SubtitleStyle()); private set
    var backgroundEnabled by mutableStateOf(true); private set
    var phoneAudio by mutableStateOf(false); private set
    var tvEnabled by mutableStateOf(false); private set
    var tvHost by mutableStateOf(""); private set
    var tvServiceName by mutableStateOf(""); private set
    var tvCode by mutableStateOf(""); private set
    var voiceEnabled by mutableStateOf(false); private set
    var voiceId by mutableStateOf(""); private set
    var voiceList by mutableStateOf<List<VoiceInfo>>(emptyList()); private set
    var voicePerSpeaker by mutableStateOf(true); private set
    /** A többi férfi / női szereplő hangja (akinek nincs saját, névre szóló hangja). */
    var maleVoiceId by mutableStateOf(""); private set
    var femaleVoiceId by mutableStateOf(""); private set
    /** Kézzel megadott nemek szereplőnként ("m"/"f"), és az eddig hallott szereplők. */
    var speakerGenders by mutableStateOf<Map<String, String>>(emptyMap()); private set
    var knownSpeakers by mutableStateOf<List<String>>(emptyList()); private set
    /** Szereplőnként kézzel választott hang (a névre szóló hangot, pl. Jason, Lucia, ez nem írja felül). */
    var speakerVoices by mutableStateOf<Map<String, String>>(emptyMap()); private set
    /** Játékonként elmentett szereplőlisták (a nem aktív játékoké). */
    var gameCasts by mutableStateOf<Map<String, GameCast>>(emptyMap()); private set
    /** A felolvasás a tévén szóljon (ha a tévé csatlakozik). */
    var voiceOnTV by mutableStateOf(false); private set

    init {
        prefs.getString("psnAccountId", null)?.let { b ->
            runCatching { Base64.decode(b, Base64.DEFAULT) }.getOrNull()?.takeIf { it.size == 8 }?.let { accountId = it }
        }
        decode<List<SavedConsole>>("consoles")?.let { consoles = it }
        fullHD = prefs.getBoolean("fullHD", true)
        selectedGameId = prefs.getString("selectedGame", null)
        aiEnabled = prefs.getBoolean("aiEnabled", true)
        aiProvider = AIProvider.from(prefs.getString("aiProvider", null))
        prefs.getString("claudeModel", null)?.takeIf { it.isNotEmpty() }?.let { claudeModel = it }
        prefs.getString("openAIModel", null)?.takeIf { it.isNotEmpty() }?.let { openAIModel = it }
        showEnglish = prefs.getBoolean("showEnglish", false)
        backgroundEnabled = prefs.getBoolean("backgroundEnabled", true)
        phoneAudio = prefs.getBoolean("phoneAudio", false)
        tvEnabled = prefs.getBoolean("tvEnabled", false)
        tvHost = prefs.getString("tvHost", "") ?: ""
        tvServiceName = prefs.getString("tvServiceName", "") ?: ""
        tvCode = prefs.getString("tvCode", "") ?: ""
        voiceEnabled = prefs.getBoolean("voiceEnabled", false)
        voiceId = prefs.getString("voiceId", "") ?: ""
        voicePerSpeaker = prefs.getBoolean("voicePerSpeaker", true)
        decode<List<VoiceInfo>>("voiceList")?.let { voiceList = it }
        maleVoiceId = prefs.getString("maleVoiceId", "") ?: ""
        femaleVoiceId = prefs.getString("femaleVoiceId", "") ?: ""
        decode<Map<String, String>>("speakerGenders")?.let { speakerGenders = it }
        decode<List<String>>("knownSpeakers")?.let { knownSpeakers = it }
        decode<Map<String, String>>("speakerVoices")?.let { speakerVoices = it }
        decode<Map<String, GameCast>>("gameCasts")?.let { gameCasts = it }
        voiceOnTV = prefs.getBoolean("voiceOnTV", false)
        decode<List<ReadArea>>("readAreas")?.takeIf { it.isNotEmpty() }?.let { areas = it }
        decode<Map<String, List<ReadArea>>>("gameAreas")?.let { gameAreas = it }
        decode<SubtitleStyle>("subtitleStyle")?.let { style = it }
        // Egyszeri javítás: a követés alapból ki van kapcsolva (menük szövegére is ráugorhatott).
        val migrate = !prefs.getBoolean("followOffV1", false)
        if (migrate) {
            areas = areas.map { it.copy(follow = false) }
            gameAreas = gameAreas.mapValues { e -> e.value.map { it.copy(follow = false) } }
        }
        loading = false
        if (migrate) { save(); prefs.edit().putBoolean("followOffV1", true).apply() }
    }

    private inline fun <reified T> decode(key: String): T? =
        prefs.getString(key, null)?.let { runCatching { GSubJson.decodeFromString<T>(it) }.getOrNull() }

    fun setAccount(value: ByteArray?) { accountId = value; save() }
    fun setAccountBase64(text: String): Boolean {
        val data = runCatching { Base64.decode(text.trim(), Base64.DEFAULT) }.getOrNull() ?: return false
        if (data.size != 8) return false
        setAccount(data); return true
    }
    val accountIdBase64: String get() = accountId?.let { Base64.encodeToString(it, Base64.NO_WRAP) } ?: ""

    fun updateConsoles(list: List<SavedConsole>) { consoles = list; save() }
    fun updateFullHD(v: Boolean) { fullHD = v; save() }

    fun selectGame(id: String?) {
        if (id == selectedGameId) return
        val old = selectedGameId
        val map = gameAreas.toMutableMap()
        if (old != null) map[old] = areas
        selectedGameId = id
        if (id != null) map[id]?.let { areas = it }
        gameAreas = map
        // A szereplőlista (és a hangjaik) is játékonként külön van.
        val casts = gameCasts.toMutableMap()
        if (old != null) casts[old] = GameCast(knownSpeakers, speakerGenders, speakerVoices)
        val cast = id?.let { casts[it] } ?: GameCast()
        knownSpeakers = cast.speakers; speakerGenders = cast.genders; speakerVoices = cast.voices
        gameCasts = casts
        save()
    }

    fun updateAreas(list: List<ReadArea>) {
        areas = list
        selectedGameId?.let { gameAreas = gameAreas + (it to list) }
        save()
    }

    fun applyPresetIfNeeded(game: GameInfo) {
        if (gameAreas.containsKey(game.id)) return
        val preset = AreaPresets.preset(game.name) ?: return
        gameAreas = gameAreas + (game.id to preset)
        if (selectedGameId == game.id) areas = preset
        save()
    }

    fun resetAreas(gameName: String?) = updateAreas(gameName?.let { AreaPresets.preset(it) } ?: AreaPresets.standard)

    fun updateAI(enabled: Boolean = aiEnabled, provider: AIProvider = aiProvider, claude: String = claudeModel, openAI: String = openAIModel) {
        aiEnabled = enabled; aiProvider = provider; claudeModel = claude; openAIModel = openAI; save()
    }
    fun updateShowEnglish(v: Boolean) { showEnglish = v; save() }
    fun updateStyle(s: SubtitleStyle) { style = s; save() }
    fun updateBackground(v: Boolean) { backgroundEnabled = v; save() }
    fun updatePhoneAudio(v: Boolean) { phoneAudio = v; save() }
    fun updateTV(enabled: Boolean = tvEnabled, host: String = tvHost, service: String = tvServiceName, code: String = tvCode) {
        tvEnabled = enabled; tvHost = host; tvServiceName = service; tvCode = code; save()
    }

    fun updateVoice(enabled: Boolean = voiceEnabled, id: String = voiceId, list: List<VoiceInfo> = voiceList, perSpeaker: Boolean = voicePerSpeaker,
                    male: String = maleVoiceId, female: String = femaleVoiceId, onTV: Boolean = voiceOnTV) {
        voiceEnabled = enabled; voiceId = id; voiceList = list; voicePerSpeaker = perSpeaker
        maleVoiceId = male; femaleVoiceId = female; voiceOnTV = onTV; save()
    }

    fun setSpeakerGender(name: String, gender: String?) {
        speakerGenders = if (gender == null) speakerGenders - name else speakerGenders + (name to gender); save()
    }

    fun setSpeakerVoice(name: String, voice: String?) {
        speakerVoices = if (voice == null) speakerVoices - name else speakerVoices + (name to voice); save()
    }

    fun addSpeaker(name: String) {
        if (name !in knownSpeakers) { knownSpeakers = knownSpeakers + name; save() }
    }

    fun removeSpeaker(name: String) {
        knownSpeakers = knownSpeakers - name; save()
    }

    // API-kulcsok (titkosítva, csak ezen a telefonon)
    fun key(name: String): String = secrets.getString(name, "") ?: ""
    fun setKey(name: String, value: String) { secrets.edit().putString(name, value.trim()).apply() }

    val aiSettings: AISettings
        get() = AISettings(aiProvider, if (aiProvider == AIProvider.CLAUDE) claudeModel else openAIModel, key(aiProvider.keyName))

    private fun save() {
        if (loading) return
        prefs.edit()
            .putString("psnAccountId", accountId?.let { Base64.encodeToString(it, Base64.NO_WRAP) })
            .putString("consoles", GSubJson.encodeToString(consoles))
            .putBoolean("fullHD", fullHD)
            .putString("selectedGame", selectedGameId)
            .putBoolean("aiEnabled", aiEnabled)
            .putString("aiProvider", aiProvider.raw)
            .putString("claudeModel", claudeModel)
            .putString("openAIModel", openAIModel)
            .putBoolean("showEnglish", showEnglish)
            .putString("readAreas", GSubJson.encodeToString(areas))
            .putBoolean("backgroundEnabled", backgroundEnabled)
            .putBoolean("phoneAudio", phoneAudio)
            .putBoolean("tvEnabled", tvEnabled)
            .putString("tvHost", tvHost)
            .putString("tvServiceName", tvServiceName)
            .putString("tvCode", tvCode)
            .putBoolean("voiceEnabled", voiceEnabled)
            .putString("voiceId", voiceId)
            .putBoolean("voicePerSpeaker", voicePerSpeaker)
            .putString("voiceList", GSubJson.encodeToString(voiceList))
            .putString("maleVoiceId", maleVoiceId)
            .putString("femaleVoiceId", femaleVoiceId)
            .putString("speakerGenders", GSubJson.encodeToString(speakerGenders))
            .putString("knownSpeakers", GSubJson.encodeToString(knownSpeakers))
            .putString("speakerVoices", GSubJson.encodeToString(speakerVoices))
            .putString("gameCasts", GSubJson.encodeToString(gameCasts))
            .putBoolean("voiceOnTV", voiceOnTV)
            .putString("subtitleStyle", GSubJson.encodeToString(style))
            .putString("gameAreas", GSubJson.encodeToString(gameAreas))
            .apply()
    }
}
