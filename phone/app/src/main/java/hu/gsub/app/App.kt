package hu.gsub.app

import android.app.Application
import hu.gsub.app.core.AppStore
import hu.gsub.app.core.Engine
import hu.gsub.app.core.FrameSnapshot
import hu.gsub.app.core.GameLibrary
import hu.gsub.app.core.TvLink
import java.io.File

/** Az egész appban közös adatok (a főképernyő és a játékképernyő is ezeket használja). */
class App : Application() {
    override fun onCreate() {
        super.onCreate()
        store = AppStore(this)
        library = GameLibrary(this)
        tv = TvLink(this)
        FrameSnapshot.file = File(filesDir, "lastFrame.jpg")
        Engine.init(this)
        if (store.tvEnabled) tv.connect(store.tvHost, store.tvServiceName, store.tvCode)
    }

    companion object {
        lateinit var store: AppStore; private set
        lateinit var library: GameLibrary; private set
        lateinit var tv: TvLink; private set
    }
}
