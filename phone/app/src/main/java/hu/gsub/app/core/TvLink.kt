package hu.gsub.app.core

import android.content.Context
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.net.wifi.WifiManager
import android.os.Handler
import android.os.Looper
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import java.io.BufferedReader
import java.io.InputStreamReader
import java.io.OutputStream
import java.net.InetSocketAddress
import java.net.Socket
import java.util.concurrent.Executors

/** Kapcsolat a tévén futó G-Sub TV appal a helyi hálózaton (ugyanaz a protokoll, mint iPhone-on). */
class TvLink(context: Context) {
    sealed class Status {
        object Off : Status(); object Searching : Status(); object Connecting : Status(); object Connected : Status(); object Denied : Status()
        data class Failed(val why: String) : Status()
        val text: String get() = when (this) {
            Off -> "Kikapcsolva"; Searching -> "Tévé keresése…"; Connecting -> "Kapcsolódás…"
            Connected -> "Kapcsolódva"; Denied -> "Hibás párosító kód"; is Failed -> "Nincs kapcsolat: $why"
        }
    }
    data class Found(val name: String, val host: String, val port: Int)

    var status by mutableStateOf<Status>(Status.Off); private set
    var found by mutableStateOf<List<Found>>(emptyList()); private set
    var testRunning by mutableStateOf(false); private set

    private val main = Handler(Looper.getMainLooper())
    private val io = Executors.newSingleThreadExecutor()
    private val nsd = context.getSystemService(Context.NSD_SERVICE) as NsdManager
    private val wifi = context.applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
    private var multicastLock: WifiManager.MulticastLock? = null
    private var discovery: NsdManager.DiscoveryListener? = null

    @Volatile private var socket: Socket? = null
    private var out: OutputStream? = null
    private var generation = 0
    private var targetHost: String? = null
    private var targetService: String? = null
    private var code = ""
    private var lastSent: String? = null

    companion object { const val PORT = 8765 }

    fun startBrowsing() {
        if (discovery != null) return
        multicastLock = wifi.createMulticastLock("gsub").apply { setReferenceCounted(false); runCatching { acquire() } }
        val listener = object : NsdManager.DiscoveryListener {
            override fun onDiscoveryStarted(t: String) {}
            override fun onDiscoveryStopped(t: String) {}
            override fun onStartDiscoveryFailed(t: String, e: Int) { main.post { discovery = null } }
            override fun onStopDiscoveryFailed(t: String, e: Int) {}
            override fun onServiceFound(info: NsdServiceInfo) {
                @Suppress("DEPRECATION")
                nsd.resolveService(info, object : NsdManager.ResolveListener {
                    override fun onResolveFailed(i: NsdServiceInfo, e: Int) {}
                    override fun onServiceResolved(i: NsdServiceInfo) {
                        @Suppress("DEPRECATION") val host = i.host?.hostAddress ?: return
                        main.post {
                            found = (found.filter { it.name != i.serviceName } + Found(i.serviceName, host, i.port)).sortedBy { it.name }
                            if (status == Status.Searching && targetService == i.serviceName) open()
                        }
                    }
                })
            }
            override fun onServiceLost(info: NsdServiceInfo) { main.post { found = found.filter { it.name != info.serviceName } } }
        }
        discovery = listener
        runCatching { nsd.discoverServices("_gsub._tcp", NsdManager.PROTOCOL_DNS_SD, listener) }.onFailure { discovery = null }
    }

    fun stopBrowsing() {
        discovery?.let { runCatching { nsd.stopServiceDiscovery(it) } }
        discovery = null
        runCatching { multicastLock?.release() }
    }

    fun connect(host: String, serviceName: String?, code: String) {
        this.code = code.trim()
        targetHost = host.takeIf { it.isNotBlank() }
        targetService = serviceName?.takeIf { it.isNotBlank() }
        if (targetHost == null && targetService == null) { status = Status.Off; return }
        if (targetHost == null && found.none { it.name == targetService }) { status = Status.Searching; startBrowsing(); return }
        open()
    }

    fun disconnect() {
        generation++
        targetHost = null; targetService = null
        closeSocket()
        lastSent = null
        status = Status.Off
    }

    private fun closeSocket() { val s = socket; socket = null; out = null; io.execute { runCatching { s?.close() } } }

    private fun address(): Pair<String, Int>? {
        targetHost?.let { return it to PORT }
        val f = found.firstOrNull { it.name == targetService } ?: return null
        return f.host to f.port
    }

    private fun open() {
        val (host, port) = address() ?: run { status = Status.Searching; startBrowsing(); return }
        val gen = ++generation
        closeSocket()
        lastSent = null
        status = Status.Connecting
        val hello = buildJsonObject { put("type", "hello"); put("code", code) }.toString()
        Thread {
            try {
                val s = Socket()
                s.tcpNoDelay = true
                s.connect(InetSocketAddress(host, port), 5000)
                val o = s.getOutputStream()
                o.write((hello + "\n").toByteArray()); o.flush()
                main.post { if (gen == generation) { socket = s; out = o } else runCatching { s.close() } }
                val reader = BufferedReader(InputStreamReader(s.getInputStream()))
                while (true) {
                    val line = reader.readLine() ?: break
                    val type = runCatching { kotlinx.serialization.json.Json.parseToJsonElement(line).jsonObject["type"]?.jsonPrimitive?.contentOrNull }.getOrNull()
                    main.post {
                        if (gen != generation) return@post
                        when (type) {
                            "ok" -> { status = Status.Connected; lastSent = null }
                            "denied" -> { status = Status.Denied; generation++; closeSocket() }
                        }
                    }
                }
                main.post { if (gen == generation && status != Status.Denied) { status = Status.Failed("a tévé bontotta a kapcsolatot"); retry(gen) } }
            } catch (e: Exception) {
                main.post { if (gen == generation) { status = Status.Failed(e.message ?: "hálózati hiba"); retry(gen) } }
            }
        }.start()
    }

    private fun retry(gen: Int) {
        main.postDelayed({ if (gen == generation && (targetHost != null || targetService != null) && status != Status.Connected) open() }, 3000)
    }

    private fun sendRaw(text: String) {
        val o = out ?: return
        io.execute { runCatching { o.write((text + "\n").toByteArray()); o.flush() } }
    }

    /** A kiírandó szövegek elküldése (csak ha változott). */
    fun send(items: List<JsonObject>, style: SubtitleStyle) {
        if (status != Status.Connected) return
        val msg = buildJsonObject {
            put("type", "state")
            put("style", buildJsonObject {
                put("fontScale", style.fontScale); put("backgroundOpacity", style.backgroundOpacity); put("bold", style.bold)
                put("box", style.box.raw); put("placement", style.placement.raw); put("verticalPosition", style.verticalPosition)
                put("width", style.width); put("horizontalPosition", style.horizontalPosition); put("matchOriginal", style.matchOriginal)
                put("boxWidthAdjust", style.boxWidthAdjust); put("boxHeightAdjust", style.boxHeightAdjust)
                put("boxOffsetX", style.boxOffsetX); put("boxOffsetY", style.boxOffsetY)
                put("paddingScale", style.paddingScale); put("cornerRadius", style.cornerRadius); put("lineSpacing", style.lineSpacing)
            })
            put("items", JsonArray(items))
        }.toString()
        if (msg == lastSent) return
        lastSent = msg
        sendRaw(msg)
    }

    fun clear() { lastSent = null; sendRaw("{\"type\":\"clear\"}") }

    private val stopTestRunnable = Runnable { stopTest() }

    fun sendTest(style: SubtitleStyle, areas: List<ReadArea>) {
        showTest(style, areas)
        testRunning = true
        main.removeCallbacks(stopTestRunnable)
        main.postDelayed(stopTestRunnable, 60_000)
    }

    fun refreshTest(style: SubtitleStyle, areas: List<ReadArea>) { if (testRunning) showTest(style, areas) }

    fun stopTest() { main.removeCallbacks(stopTestRunnable); testRunning = false; clear() }

    private fun showTest(style: SubtitleStyle, areas: List<ReadArea>) {
        send(areas.filter { it.enabled }.map { item(sampleText(it.kind), it, null) }, style)
    }

    fun item(text: String, area: ReadArea, box: NRect?, lineHeight: Double? = null, lineCount: Int = 1, speakerColor: String? = null, rows: List<NRect> = emptyList()): JsonObject = buildJsonObject {
        val r = area.region.clamped
        put("text", text); put("kind", area.kind.raw); put("color", area.color); put("fs", area.fontScale)
        put("ax", r.x); put("ay", r.y); put("aw", r.width); put("ah", r.height)
        if (box != null) { put("bx", box.x); put("by", box.y); put("bw", box.w); put("bh", box.h)
            if (lineHeight != null) { put("lh", lineHeight); put("ln", lineCount) } }
        if (speakerColor != null) put("sc", speakerColor)
        // Az angol szöveg takarandó részei (soronként, vagy az egész terület).
        val covers = area.coverRects(rows)
        if (covers.isNotEmpty()) put("covers", JsonArray(covers.map { r ->
            JsonArray(listOf(r.x, r.y, r.w, r.h).map { kotlinx.serialization.json.JsonPrimitive(it) }) }))
        if (area.display == "custom") area.place?.let { put("px", it.x); put("py", it.y); put("pw", it.width) }
        if (area.display == "area") put("inArea", true)
        if (area.display == "original") put("atOriginal", true)
    }
}

fun sampleText(kind: AreaKind) = when (kind) {
    AreaKind.DIALOGUE -> "Lucia: Na, gyere már, nincs egész napunk!"
    AreaKind.OBJECTIVE -> "Menj az őrrel az ajtóhoz."
    AreaKind.INFO -> "Nyomd meg a gombot a futáshoz."
    AreaKind.MESSAGE -> "Jason: Hol vagy már?"
    AreaKind.OTHER -> "Vice City"
}

