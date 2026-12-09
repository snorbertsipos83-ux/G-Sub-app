package hu.gsub.app.core

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.system.Os
import android.util.Log
import com.metallic.chiaki.lib.ChiakiLog
import com.metallic.chiaki.lib.Codec
import com.metallic.chiaki.lib.ConnectInfo
import com.metallic.chiaki.lib.ConnectVideoProfile
import com.metallic.chiaki.lib.DiscoveryService
import com.metallic.chiaki.lib.Regist
import com.metallic.chiaki.lib.RegistEventCanceled
import com.metallic.chiaki.lib.RegistEventFailed
import com.metallic.chiaki.lib.RegistEventSuccess
import com.metallic.chiaki.lib.RegistInfo
import com.metallic.chiaki.lib.Session
import com.metallic.chiaki.lib.Target
import com.metallic.chiaki.lib.VideoFPSPreset
import com.metallic.chiaki.lib.VideoResolutionPreset
import com.metallic.chiaki.lib.initNativeSsl

/** A Remote Play motor (Chiaki) használata: párosítás, ébresztés, kapcsolat. */
object Engine {
    private val main = Handler(Looper.getMainLooper())
    @Volatile private var ready = false
    private var cacheDir: String? = null

    /** A motor előkészítése (háttérszálon indul; a kapcsolat előtt biztosan lefut). */
    @Synchronized
    fun init(context: Context) {
        if (ready) return
        cacheDir = context.cacheDir.absolutePath
        runCatching { initNativeSsl(context.cacheDir.absolutePath) }.onFailure { Log.w("G-Sub", "SSL init", it) }
        ready = true
    }

    private val log = ChiakiLog(ChiakiLog.Level.INFO.value or ChiakiLog.Level.WARNING.value or ChiakiLog.Level.ERROR.value) { _, text ->
        Log.i("G-Sub-engine", text)
    }

    /** Párosítás a konzolon kiírt 8 jegyű kóddal. */
    class Pairing(host: String, ps5: Boolean, accountId: ByteArray, pin: Int, done: (SavedConsole?, String?) -> Unit) {
        private var regist: Regist? = null
        private var finished = false

        init {
            val info = RegistInfo(if (ps5) Target.PS5_1 else Target.PS4_10, host, false, null, accountId, pin)
            try {
                regist = Regist(info, log) { event ->
                    main.post {
                        if (finished) return@post
                        finished = true
                        when (event) {
                            is RegistEventSuccess -> {
                                val h = event.host
                                done(SavedConsole(name = h.serverNickname.ifBlank { if (ps5) "PS5" else "PS4" }, host = host,
                                    ps5 = h.target.isPS5, registKey = h.rpRegistKey.toHex(), morning = h.rpKey.toHex(),
                                    serverMac = h.serverMac.toHex()), null)
                            }
                            is RegistEventFailed -> done(null, "A párosítás nem sikerült. Ellenőrizd az IP-címet és a kódot (a kód néhány perc után lejár).")
                            RegistEventCanceled -> done(null, "A párosítás megszakadt.")
                        }
                        dispose()
                    }
                }
            } catch (e: Exception) {
                finished = true
                main.post { done(null, "A párosítás nem indult el: ${e.message}") }
            }
        }

        fun cancel() { if (!finished) { finished = true; runCatching { regist?.stop() } }; dispose() }
        private fun dispose() { val r = regist; regist = null; if (r != null) Thread { runCatching { r.dispose() } }.start() }
    }

    /** Felébresztés pihenő módból. */
    fun wake(console: SavedConsole): Boolean = runCatching {
        val keyText = String(console.registKey.hexToBytes()).trimEnd('\u0000')
        val credential = keyText.toULongOrNull(16) ?: 0UL
        DiscoveryService.wakeup(null, console.host, credential, console.ps5)
        true
    }.getOrDefault(false)

    fun connectInfo(console: SavedConsole, fullHD: Boolean): ConnectInfo {
        val profile = ConnectVideoProfile.preset(
            if (fullHD) VideoResolutionPreset.RES_1080P else VideoResolutionPreset.RES_720P,
            VideoFPSPreset.FPS_30, Codec.CODEC_H264)
        return ConnectInfo(console.ps5, console.host, console.registKey.hexToBytes(), console.morning.hexToBytes(), profile)
    }

    /** A kapcsolat létrehozása. A játék hangja csak akkor szól a telefonon, ha be van kapcsolva. */
    fun createSession(info: ConnectInfo, phoneAudio: Boolean): Session {
        if (phoneAudio) Os.unsetenv("GSUB_MUTE") else Os.setenv("GSUB_MUTE", "1", true)
        return Session(info, null, false)
    }
}
