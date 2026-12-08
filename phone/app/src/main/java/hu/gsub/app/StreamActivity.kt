package hu.gsub.app

import android.app.PictureInPictureParams
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.SurfaceTexture
import android.os.Build
import android.os.Bundle
import android.util.Rational
import android.view.Surface
import android.view.TextureView
import android.view.WindowManager
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.CropFree
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.PictureInPictureAlt
import androidx.compose.material.icons.filled.TextFields
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import hu.gsub.app.core.HistoryItem
import hu.gsub.app.core.Phase
import hu.gsub.app.core.SavedConsole
import hu.gsub.app.core.StreamController
import hu.gsub.app.ui.AreaEditorScreen
import hu.gsub.app.ui.CorrectionScreen
import hu.gsub.app.ui.GField
import hu.gsub.app.ui.GSubTheme
import hu.gsub.app.ui.GlassButton
import hu.gsub.app.ui.GlassCapsule
import hu.gsub.app.ui.GlassCircleButton
import hu.gsub.app.ui.StyleScreen
import hu.gsub.app.ui.SubtitleOverlay
import hu.gsub.app.ui.glass
import hu.gsub.app.ui.videoRect

/** A játék képe, rajta a magyar felirat. Kép a képben módban (kilépve) is fut tovább. */
class StreamActivity : ComponentActivity() {
    private lateinit var controller: StreamController
    private var console: SavedConsole? = null
    private var textureView: TextureView? = null
    private var frame: Bitmap? = null
    private var pip by mutableStateOf(false)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        val store = App.store
        console = store.consoles.firstOrNull { it.id == intent.getStringExtra("console") }
        controller = StreamController(App.library, App.tv)
        controller.grabFrame = { grab() }
        controller.onAreaMoved = { moved -> store.updateAreas(store.areas.map { if (it.id == moved.id) moved else it }) }
        updatePipParams()
        connect()

        setContent {
            GSubTheme {
                var panel by remember { mutableStateOf<String?>(null) }
                var correctionStart by remember { mutableStateOf<HistoryItem?>(null) }
                LaunchedEffect(store.areas) { controller.setAreas(store.areas) }
                LaunchedEffect(store.style) { controller.holdSeconds = store.style.holdSeconds; controller.tvStyle = store.style; controller.sendToTV() }
                LaunchedEffect(panel) { controller.followPaused = panel == "areas" }
                BackHandler(enabled = panel != null) { panel = null }

                Box(Modifier.fillMaxSize().background(Color.Black)) {
                    BoxWithConstraints(Modifier.fillMaxSize()) {
                        val density = LocalDensity.current
                        val v = with(density) { videoRect(maxWidth.toPx(), maxHeight.toPx()) }
                        with(density) {
                            AndroidView(factory = { ctx -> TextureView(ctx).also { setupTexture(it) } },
                                modifier = Modifier.offset(v.left.toDp(), v.top.toDp()).size(v.width.toDp(), v.height.toDp()))
                        }
                    }
                    SubtitleOverlay(controller.channels, store.style, store.showEnglish, controller.canUseAI && !pip,
                        edit = if (pip) null else ({ ch: hu.gsub.app.core.SubtitleChannel ->
                            correctionStart = controller.history.lastOrNull { it.en == ch.handled }
                                ?: HistoryItem(en = ch.handled, hu = ch.hungarian, kind = ch.kind, source = ch.source)
                            panel = "corrections"
                        })) { controller.retranslate(it) }

                    if (!pip && panel == null) Row(Modifier.fillMaxWidth().safeDrawingPadding().padding(12.dp),
                        horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
                        GlassCapsule(statusText())
                        Spacer(Modifier.weight(1f))
                        GlassCircleButton(Icons.Filled.CropFree, "Olvasási területek") { panel = "areas" }
                        if (store.backgroundEnabled) GlassCircleButton(Icons.Filled.PictureInPictureAlt, "Kép a képben") { enterPip() }
                        GlassCircleButton(Icons.Filled.Edit, "Fordítás javítása") { correctionStart = null; panel = "corrections" }
                        GlassCircleButton(Icons.Filled.TextFields, "Felirat megjelenése") { panel = "style" }
                        GlassCircleButton(Icons.Filled.Close, "Kapcsolat bontása") { controller.stop(); finish() }
                    }

                    if (!pip && controller.phase == Phase.ENDED && panel == null) {
                        Column(Modifier.align(Alignment.Center).padding(24.dp).glass(RoundedCornerShape(20.dp), true).background(Color(0x99000000)).padding(24.dp),
                            horizontalAlignment = Alignment.CenterHorizontally) {
                            Text(controller.message ?: "A kapcsolat megszakadt.", color = Color.White, textAlign = TextAlign.Center)
                            Row(Modifier.padding(top = 16.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                                GlassButton("Újra", prominent = true) { connect() }
                                GlassButton("Bezárás") { finish() }
                            }
                        }
                    }

                    when (panel) {
                        "areas" -> AreaEditorScreen(live = { grab() }, preview = { id -> controller.channels.firstOrNull { it.id == id }?.english ?: "" },
                            detect = { controller.detectRegion(it) }) { panel = null }
                        "style", "corrections" -> {
                            val landscape = resources.configuration.orientation == Configuration.ORIENTATION_LANDSCAPE
                            Box(Modifier.align(Alignment.CenterEnd).fillMaxHeight().let { if (landscape) it.width(420.dp) else it.fillMaxWidth() }) {
                                if (panel == "style") StyleScreen({ panel = null }, live = { grab() }) { panel = "areas" }
                                else CorrectionScreen(controller, correctionStart, close = { panel = null })
                            }
                        }
                    }

                    if (controller.phase == Phase.NEEDS_PIN && !pip) {
                        var pin by remember { mutableStateOf("") }
                        AlertDialog(onDismissRequest = {}, title = { Text("A konzol PIN-kódot kér") },
                            text = { Column {
                                Text(if (controller.pinIncorrect) "Hibás PIN-kód, próbáld újra." else "Add meg a Remote Play bejelentkezési PIN-kódot.")
                                GField(pin, { pin = it.filter { c -> c.isDigit() } }, "PIN-kód", keyboard = KeyboardType.NumberPassword)
                            } },
                            confirmButton = { TextButton({ controller.sendPin(pin); pin = "" }) { Text("Küldés") } },
                            dismissButton = { TextButton({ controller.stop(); finish() }) { Text("Mégse") } })
                    }
                }
            }
        }
    }

    private fun statusText(): String = when (controller.phase) {
        Phase.IDLE, Phase.CONNECTING -> "Kapcsolódás…"
        Phase.STREAMING -> App.library.game(App.store.selectedGameId)?.let { "${it.name} · ${controller.knowledgeCount} felirat" } ?: (console?.name ?: "")
        Phase.NEEDS_PIN -> "PIN-kód szükséges"
        Phase.ENDED -> "Leállt"
    }

    private fun connect() {
        val c = console ?: run { finish(); return }
        val store = App.store
        val game = App.library.game(store.selectedGameId)
        if (game != null) store.applyPresetIfNeeded(game)
        controller.setAreas(store.areas)
        controller.holdSeconds = store.style.holdSeconds
        controller.tvStyle = store.style
        val voiceKey = store.key("elevenlabs")
        controller.narrator = if (store.voiceEnabled && voiceKey.isNotEmpty() && store.voiceId.isNotEmpty())
            hu.gsub.app.core.Narrator(this, voiceKey, store.voiceId, store.voiceList.map { it.id }, store.voicePerSpeaker) else null
        controller.start(c, store.fullHD, store.phoneAudio, game, if (store.aiEnabled) store.aiSettings else null)
    }

    private fun setupTexture(view: TextureView) {
        textureView = view
        view.surfaceTextureListener = object : TextureView.SurfaceTextureListener {
            override fun onSurfaceTextureAvailable(st: SurfaceTexture, w: Int, h: Int) { controller.setSurface(Surface(st)) }
            override fun onSurfaceTextureSizeChanged(st: SurfaceTexture, w: Int, h: Int) {}
            override fun onSurfaceTextureDestroyed(st: SurfaceTexture): Boolean { controller.setSurface(null); return true }
            override fun onSurfaceTextureUpdated(st: SurfaceTexture) {}
        }
    }

    /** A legutóbbi képkocka a felismeréshez (1920×1080, ugyanabba a képbe újra és újra). */
    private fun grab(): Bitmap? {
        val view = textureView ?: return null
        if (!view.isAvailable) return null
        val full = App.store.fullHD
        val w = if (full) 1920 else 1280; val h = if (full) 1080 else 720
        val target = frame?.takeIf { it.width == w && !it.isRecycled } ?: Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888).also { frame = it }
        return runCatching { view.getBitmap(target) }.getOrNull()
    }

    private fun updatePipParams() {
        val b = PictureInPictureParams.Builder().setAspectRatio(Rational(16, 9))
        if (Build.VERSION.SDK_INT >= 31) b.setAutoEnterEnabled(App.store.backgroundEnabled).setSeamlessResizeEnabled(true)
        runCatching { setPictureInPictureParams(b.build()) }
    }

    private fun enterPip() { runCatching { enterPictureInPictureMode(PictureInPictureParams.Builder().setAspectRatio(Rational(16, 9)).build()) } }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (Build.VERSION.SDK_INT < 31 && App.store.backgroundEnabled && controller.phase != Phase.ENDED) enterPip()
    }

    override fun onPictureInPictureModeChanged(isInPictureInPictureMode: Boolean, newConfig: Configuration) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        pip = isInPictureInPictureMode
    }

    override fun onStop() {
        super.onStop()
        // Kép a képben nélkül, háttérbe téve leáll (különben fölöslegesen fogyasztana).
        if (!pip && !isChangingConfigurations && !App.store.backgroundEnabled) { controller.stop(); finish() }
    }

    override fun onDestroy() {
        super.onDestroy()
        if (!isChangingConfigurations) controller.close()
    }
}
