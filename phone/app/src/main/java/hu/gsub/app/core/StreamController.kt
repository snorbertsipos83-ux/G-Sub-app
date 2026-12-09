package hu.gsub.app.core

import android.graphics.Bitmap
import android.view.Surface
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.metallic.chiaki.lib.ConnectedEvent
import com.metallic.chiaki.lib.LoginPinRequestEvent
import com.metallic.chiaki.lib.QuitEvent
import com.metallic.chiaki.lib.Session
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** Egy olvasási terület szövegének állapota. */
class SubtitleChannel(area: ReadArea) {
    var area by mutableStateOf(area)
    val id get() = area.id
    val kind get() = area.kind
    var english by mutableStateOf("")
    var hungarian by mutableStateOf("")
    var source by mutableStateOf<EntrySource?>(null)
    var translating by mutableStateOf(false)
    var error by mutableStateOf<String?>(null)
    var box by mutableStateOf<NRect?>(null)
    var previous by mutableStateOf("")
    var lineHeight by mutableStateOf<Double?>(null)
    var lineCount by mutableStateOf(1)
    var speakerColor by mutableStateOf<String?>(null)
    var rows by mutableStateOf<List<NRect>>(emptyList())
    var translationRequest: String? = null
    var clearJob: Job? = null
    var lastSeen = ""
    var handled by mutableStateOf("")
    var currentEntry: SubEntry? = null

    fun reset() {
        english = ""; hungarian = ""; source = null; translating = false; error = null; box = null; previous = ""; lineHeight = null; lineCount = 1; speakerColor = null; rows = emptyList(); translationRequest = null
        clearJob?.cancel(); clearJob = null; lastSeen = ""; handled = ""; currentEntry = null
    }
}

data class HistoryItem(val id: String = newId(), val en: String, val hu: String, val kind: AreaKind, val source: EntrySource?)

enum class Phase { IDLE, CONNECTING, STREAMING, NEEDS_PIN, ENDED }

/** Egy futó kapcsolat: kép, felirat-felismerés és magyar fordítás (az iPhone-os változat megfelelője). */
class StreamController(private val library: GameLibrary, private val tv: TvLink) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    /** A mentések a kapcsolat bontása után is befejeződnek. */
    private val saveScope = CoroutineScope(SupervisorJob() + Dispatchers.Main)

    var phase by mutableStateOf(Phase.IDLE); private set
    var message by mutableStateOf<String?>(null); private set
    var pinIncorrect by mutableStateOf(false); private set
    var knowledgeCount by mutableIntStateOf(0); private set
    var capturedCount by mutableIntStateOf(0); private set
    var channels by mutableStateOf<List<SubtitleChannel>>(emptyList()); private set
    var history by mutableStateOf<List<HistoryItem>>(emptyList()); private set

    var holdSeconds = 0
    var followPaused = false
    var onAreaMoved: ((ReadArea) -> Unit)? = null
    /** Magyar hangos felolvasás (ha be van kapcsolva). */
    var narrator: Narrator? = null
    var tvStyle = SubtitleStyle()
    /** A legutóbbi képkocka lekérése (a felület adja, a fő szálon). */
    var grabFrame: (suspend () -> Bitmap?)? = null
    /** Minden új kapcsolat új azonosítót kap: a korábbi kapcsolat késve érkező eredményei elvesznek. */
    private var sessionId = newId()

    private var session: Session? = null
    private var surface: Surface? = null
    private var readerJob: Job? = null
    private var game: GameInfo? = null
    private var index: SubtitleIndex? = null
    private var ai: AISettings? = null
    private val context = ArrayList<LinePair>()
    private var unsaved = 0
    private val captured = HashMap<String, CapturedLine>()
    private var capturedLoaded = false
    private var capturedDirty = 0
    private var nextTrack = 0L
    private var nextSnapshot = 0L
    private val pendingDetection = HashMap<String, ScreenRegion>()

    val canUseAI get() = ai?.isUsable == true

    fun setAreas(areas: List<ReadArea>) {
        val existing = channels.associateBy { it.id }
        channels = areas.map { area ->
            existing[area.id]?.also { ch ->
                if (ch.area != area) { if (ch.area.region != area.region) { ch.box = null; ch.rows = emptyList() }; ch.area = area }
                if (!area.enabled) ch.reset()
            } ?: SubtitleChannel(area)
        }
    }

    fun start(console: SavedConsole, fullHD: Boolean, phoneAudio: Boolean, game: GameInfo?, ai: AISettings?) {
        stop()
        val sid = sessionId
        this.game = game; this.ai = ai
        context.clear(); captured.clear(); capturedLoaded = false; capturedDirty = 0; capturedCount = 0
        index = null; knowledgeCount = 0
        channels.forEach { it.reset() }
        if (game != null) scope.launch {
            val lines = withContext(Dispatchers.IO) { library.loadCaptured(game.id) }
            if (sessionId == sid) {
                for (l in lines) {
                    val key = TextMatch.normalize(l.en)
                    val cur = captured[key]
                    captured[key] = cur?.copy(count = cur.count + l.count, firstSeen = l.firstSeen, hu = cur.hu ?: l.hu) ?: l
                }
                capturedLoaded = true
                capturedCount = captured.size
            }
            val built = withContext(Dispatchers.Default) { SubtitleIndex(library.loadEntries(game.id)) }
            if (sessionId == sid) {
                // A betöltés közben MI-vel fordított sorok se vesszenek el.
                index?.snapshot()?.forEach { if (built.lookup(it.en, 0.99) == null) built.append(it) }
                index = built
                knowledgeCount = built.size
            }
        } else capturedLoaded = true

        phase = Phase.CONNECTING
        message = null
        val info = Engine.connectInfo(console, fullHD)
        scope.launch {
            try {
                val s = withContext(Dispatchers.IO) { Engine.createSession(info, phoneAudio) }
                s.eventCallback = { event -> scope.launch { onEvent(event) } }
                val err = withContext(Dispatchers.IO) { s.start() }
                if (!err.isSuccess) {
                    Thread { runCatching { s.dispose() } }.start()
                    phase = Phase.ENDED
                    message = "A kapcsolat nem indult el: $err"
                    return@launch
                }
                session = s
                surface?.let { s.setSurface(it) }
                startReading()
            } catch (e: Exception) {
                phase = Phase.ENDED
                message = "A kapcsolat nem indult el: ${e.message}"
            }
        }
    }

    private fun onEvent(event: com.metallic.chiaki.lib.Event) {
        when (event) {
            is ConnectedEvent -> phase = Phase.STREAMING
            is LoginPinRequestEvent -> { pinIncorrect = event.pinIncorrect; phase = Phase.NEEDS_PIN }
            is QuitEvent -> {
                phase = Phase.ENDED
                message = event.reasonString?.takeIf { it.isNotBlank() } ?: if (event.reason.isError) "A kapcsolat megszakadt: ${event.reason}" else "A kapcsolat véget ért."
                readerJob?.cancel()
                saveKnowledge()
            }
            else -> {}
        }
    }

    fun setSurface(s: Surface?) {
        surface = s
        runCatching { session?.setSurface(s) }
    }

    fun sendPin(pin: String) { session?.setLoginPin(pin); phase = Phase.CONNECTING }

    fun stop() {
        sessionId = newId()
        narrator?.stop()
        readerJob?.cancel(); readerJob = null
        val s = session
        session = null
        if (s != null) Thread { runCatching { s.stop(); s.dispose() } }.start()
        tv.clear()
        saveKnowledge()
    }

    fun close() { stop(); scope.cancel() }

    fun retranslate(channel: SubtitleChannel) { if (channel.handled.isNotEmpty()) translate(channel.handled, channel, true) }

    private fun startReading() {
        readerJob?.cancel()
        readerJob = scope.launch {
            while (isActive) {
                delay(300)
                if (phase != Phase.STREAMING) continue
                val frame = grabFrame?.invoke() ?: continue
                val active = channels.filter { it.area.enabled }
                val regions = active.map { it.area }
                val now = System.currentTimeMillis()
                val track = !followPaused && active.any { it.area.follow } && now >= nextTrack
                if (track) nextTrack = now + 4000
                val snapshot = now >= nextSnapshot
                if (snapshot) nextSnapshot = now + 6000
                val (readings, boxes) = withContext(Dispatchers.Default) {
                    val r = regions.map { SubtitleReader.read(frame, it.region, it.kind.isMain, it.darkBackgroundOnly, it.kind == AreaKind.DIALOGUE) }
                    val b = if (track) SubtitleReader.textBoxes(frame, RegionDetector.searchArea) else null
                    if (snapshot) FrameSnapshot.save(frame)
                    r to b
                }
                if (!isActive) break
                active.zip(readings).forEach { (ch, rd) -> if (ch.area.enabled) process(rd, ch) }
                boxes?.let { follow(it) }
                sendToTV()
            }
        }
    }

    fun sendToTV() {
        if (tv.status != TvLink.Status.Connected) return
        tv.send(channels.filter { it.area.enabled && it.hungarian.isNotEmpty() }.map { tv.item(it.hungarian, it.area, it.box, it.lineHeight, it.lineCount, it.speakerColor, it.rows) }, tvStyle)
    }

    private fun process(reading: SubtitleReader.Reading, ch: SubtitleChannel) {
        val text = reading.text
        val stable = text == ch.lastSeen
        ch.lastSeen = text
        if (reading.rows != ch.rows) ch.rows = reading.rows
        if (text != ch.english) ch.english = text
        reading.box?.let {
            if (it != ch.box) ch.box = it
            reading.lineHeight?.let { lh -> if (lh != ch.lineHeight) ch.lineHeight = lh }
            if (reading.lineCount != ch.lineCount) ch.lineCount = reading.lineCount
            if (TextMatch.splitSpeaker(text).first.isNotEmpty() && reading.speakerColor != ch.speakerColor) ch.speakerColor = reading.speakerColor
        }
        if (text == ch.handled) return

        if (text.isEmpty()) {
            if (!stable) return
            ch.handled = ""; ch.currentEntry = null; ch.error = null
            val delayMs = ((0.6 + holdSeconds) * 1000).toLong().coerceAtLeast(0)
            ch.clearJob?.cancel()
            ch.clearJob = scope.launch {
                delay(delayMs)
                if (ch.handled.isNotEmpty()) return@launch
                if (ch.hungarian.isNotEmpty()) ch.previous = ch.hungarian
                ch.hungarian = ""; ch.source = null; ch.box = null
            }
            return
        }

        ch.clearJob?.cancel()
        val found = index?.lookup(text)
        if (found != null) {
            var entry = found
            ch.handled = text; ch.error = null
            if (entry.seen != true) {
                entry = entry.copy(seen = true); index?.update(entry)
                if (++unsaved >= 15) saveKnowledge()
            }
            show(entry, text, ch)
            capture(text, ch.kind, entry.hu)
            if (ch.kind == AreaKind.DIALOGUE) remember(text, entry.hu)
            return
        }
        if (ch.hungarian.isNotEmpty()) { ch.previous = ch.hungarian; ch.hungarian = ""; ch.source = null }
        if (!stable) return
        ch.handled = text; ch.currentEntry = null; ch.error = null
        capture(text, ch.kind)
        translate(text, ch, false)
    }

    private fun show(entry: SubEntry, text: String, ch: SubtitleChannel) {
        ch.currentEntry = entry
        val speaker = TextMatch.splitSpeaker(text).first
        val hu = TextMatch.fillButtons(entry.hu, text)
        val line = if (speaker.isNotEmpty() && !hu.startsWith(speaker)) speaker + hu else hu
        if (ch.hungarian.isNotEmpty() && ch.hungarian != line) ch.previous = ch.hungarian
        if (ch.kind == AreaKind.DIALOGUE && ch.hungarian != line) narrator?.speak(line)
        ch.hungarian = line
        ch.source = entry.source
        if (history.lastOrNull()?.en != text) history = (history + HistoryItem(en = text, hu = line, kind = ch.kind, source = entry.source)).takeLast(40)
    }

    private fun translate(text: String, ch: SubtitleChannel, force: Boolean) {
        val ai = ai ?: return
        if (!ai.isUsable || text.count { it.isLetter() } < 6) return
        var gameName = game?.name ?: "ismeretlen játék"
        ch.kind.aiHint?.let { gameName += " ($it)" }
        val ctx = context.toList()
        val targetId = if (force) (ch.currentEntry ?: index?.lookup(text))?.id else null
        val request = newId()
        val sid = sessionId
        ch.translationRequest = request
        ch.translating = true; ch.error = null
        scope.launch {
            try {
                val hu = AITranslator.translate(text, gameName, ctx, ai)
                // Elavult válasz (közben új mondat vagy új kapcsolat jött): nem írjuk ki.
                if (sessionId != sid || ch.translationRequest != request || channels.none { it === ch }) return@launch
                ch.translating = false
                store(text, hu, ch, targetId)
            } catch (e: Exception) {
                if (sessionId != sid || ch.translationRequest != request) return@launch
                ch.translating = false
                if (ch.handled == text) ch.error = e.message
            }
        }
    }

    private fun store(text: String, hu: String, ch: SubtitleChannel, targetId: String?) {
        val existing = targetId?.let { id -> index?.snapshot()?.firstOrNull { it.id == id } ?: return }
        val entry: SubEntry
        if (existing != null) {
            entry = existing.copy(originalHu = existing.originalHu ?: existing.hu, hu = TextMatch.splitSpeaker(hu).second, source = EntrySource.REVISED)
            index?.update(entry)
        } else {
            entry = SubEntry(en = TextMatch.splitSpeaker(text).second, hu = TextMatch.splitSpeaker(hu).second, source = EntrySource.AI, seen = true)
            if (index == null) index = SubtitleIndex(emptyList())
            index?.append(entry)
        }
        knowledgeCount = index?.size ?: 0
        if (++unsaved >= 15) saveKnowledge()
        if (ch.kind == AreaKind.DIALOGUE) remember(text, hu)
        capture(text, ch.kind, entry.hu)
        if (ch.handled == text && ch.lastSeen == text) show(entry, text, ch)
    }

    /** Kézi javítás: a tudásbázisba kerül, és ha épp kint van, azonnal lecseréli. */
    fun correct(en: String, newHu: String) {
        val hu = newHu.trim()
        if (hu.isEmpty()) return
        val line = TextMatch.splitSpeaker(en).second
        val huLine = TextMatch.splitSpeaker(hu).second
        if (index == null) index = SubtitleIndex(emptyList())
        val existing = index?.lookup(line, 0.95)
        val entry = if (existing != null) {
            existing.copy(originalHu = existing.originalHu ?: existing.hu, hu = huLine, source = EntrySource.MANUAL, checked = true, seen = true)
                .also { index?.update(it) }
        } else SubEntry(en = line, hu = huLine, source = EntrySource.MANUAL, checked = true, seen = true).also { index?.append(it) }
        knowledgeCount = index?.size ?: 0
        unsaved++
        saveKnowledge()
        val key = TextMatch.normalize(line)
        captured[key]?.let { captured[key] = it.copy(hu = huLine); capturedDirty++ }
        history = history.map { if (TextMatch.normalize(it.en) == key) it.copy(hu = hu, source = EntrySource.MANUAL) else it }
        channels.filter { it.handled.isNotEmpty() && TextMatch.normalize(it.handled) == key }.forEach { show(entry, it.handled, it) }
    }

    private fun follow(boxes: List<NRect>) {
        for (ch in channels.filter { it.area.enabled && it.area.follow }) {
            val others = channels.filter { it.id != ch.id && it.area.enabled }.map { it.area.region.rect }
            // A kép legalja (gombsúgó-sáv) soha nem felirat.
            val candidates = boxes.filter { b -> b.midY < 0.93 && others.none { it.contains(b.midX, b.midY) } }
            var found = RegionDetector.detectDialogue(candidates) ?: continue
            // Csak a beállított hely közelében igazít, nem ugrik el máshová.
            val cur = ch.area.region
            if (kotlin.math.abs((found.y + found.height / 2) - (cur.y + cur.height / 2)) >= 0.15 ||
                kotlin.math.abs((found.x + found.width / 2) - (cur.x + cur.width / 2)) >= 0.2) continue
            for (o in others) {
                if (o.y > found.y && o.y < found.y + found.height && o.maxX > found.x && o.x < found.x + found.width)
                    found = found.copy(height = o.y - found.y)
            }
            val prev = pendingDetection[ch.id]
            pendingDetection[ch.id] = found
            if (prev == null || !close(prev, found) || close(ch.area.region, found)) continue
            val moved = ch.area.copy(region = found)
            ch.area = moved; ch.box = null
            onAreaMoved?.invoke(moved)
        }
    }

    private fun close(a: ScreenRegion, b: ScreenRegion) =
        kotlin.math.abs(a.x - b.x) < 0.03 && kotlin.math.abs(a.y - b.y) < 0.03 && kotlin.math.abs(a.width - b.width) < 0.06 && kotlin.math.abs(a.height - b.height) < 0.03

    /** Egyszeri keresés (a területbeállító „Automatikus” gombjához). */
    suspend fun detectRegion(excluded: List<ScreenRegion>): ScreenRegion? {
        val others = excluded.map { it.rect }
        val boxes = ArrayList<NRect>()
        repeat(4) {
            grabFrame?.invoke()?.let { f -> boxes += withContext(Dispatchers.Default) { SubtitleReader.textBoxes(f, RegionDetector.searchArea) } }
            delay(400)
        }
        return RegionDetector.detectDialogue(boxes.filter { b -> others.none { it.contains(b.midX, b.midY) } })
    }

    private fun remember(en: String, hu: String) {
        if (context.lastOrNull()?.en == en) return
        context.add(LinePair(en, hu))
        while (context.size > 8) context.removeAt(0)
    }

    private fun capture(text: String, kind: AreaKind, hu: String? = null) {
        if (game == null || text.count { it.isLetter() } < 3) return
        val line = TextMatch.splitSpeaker(text).second
        val key = TextMatch.normalize(line)
        if (key.isEmpty()) return
        val ex = captured[key]
        captured[key] = when {
            ex == null -> CapturedLine(en = line, kind = kind, hu = hu?.let { TextMatch.splitSpeaker(it).second }).also { capturedCount = captured.size + 1 }
            hu != null && ex.hu != hu -> ex.copy(hu = hu)
            hu == null -> ex.copy(count = ex.count + 1, lastSeen = System.currentTimeMillis())
            else -> ex
        }
        if (++capturedDirty >= 20) saveCaptured()
    }

    private fun saveCaptured() {
        val g = game ?: return
        if (capturedDirty == 0 || !capturedLoaded) return
        val lines = captured.values.toList()
        capturedDirty = 0
        saveScope.launch(Dispatchers.IO) {
            library.writeCaptured(lines, g.id)
            library.exportCaptured(g.id, g.name, toDownloads = true)
        }
    }

    private fun saveKnowledge() {
        saveCaptured()
        val g = game ?: return
        val idx = index ?: return
        if (unsaved == 0) return
        unsaved = 0
        val entries = idx.snapshot()
        saveScope.launch { library.save(entries, g.id) }
    }
}
