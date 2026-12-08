package hu.gsub.app

import android.content.Intent
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.remember
import hu.gsub.app.ui.AISettingsScreen
import hu.gsub.app.ui.AboutScreen
import hu.gsub.app.ui.AreaEditorScreen
import hu.gsub.app.ui.GSubTheme
import hu.gsub.app.ui.GameDetailScreen
import hu.gsub.app.ui.GamesScreen
import hu.gsub.app.ui.HomeScreen
import hu.gsub.app.ui.LoginScreen
import hu.gsub.app.ui.PairScreen
import hu.gsub.app.ui.StyleScreen
import hu.gsub.app.ui.TVSettingsScreen
import hu.gsub.app.ui.TranslationEditorScreen

/** A képernyők (egyszerű, saját navigáció). */
sealed class Screen {
    object Home : Screen(); object Pair : Screen(); object Login : Screen(); object Games : Screen()
    data class Game(val id: String) : Screen()
    data class Editor(val english: String, val current: String, val save: (String) -> Unit) : Screen()
    object AI : Screen(); object TV : Screen(); object Style : Screen(); object Areas : Screen(); object About : Screen()
}

class Nav(private val stack: MutableList<Screen>) {
    val current get() = stack.last()
    val canPop get() = stack.size > 1
    fun push(s: Screen) { stack.add(s) }
    fun pop() { if (stack.size > 1) stack.removeAt(stack.size - 1) }
}

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        val start = intent?.getStringExtra("screen")
        setContent {
            GSubTheme {
                val stack = remember { mutableStateListOf<Screen>(Screen.Home).also { s -> startScreen(start)?.let { s.add(it) } } }
                val nav = remember { Nav(stack) }
                BackHandler(enabled = stack.size > 1) { nav.pop() }
                val back = { nav.pop() }
                when (val screen = stack.last()) {
                    Screen.Home -> HomeScreen(nav) { console ->
                        startActivity(Intent(this, StreamActivity::class.java).putExtra("console", console.id))
                    }
                    Screen.Pair -> PairScreen(back)
                    Screen.Login -> LoginScreen(back)
                    Screen.Games -> GamesScreen(nav)
                    is Screen.Game -> GameDetailScreen(screen.id, nav)
                    is Screen.Editor -> TranslationEditorScreen(screen.english, screen.current, back) { screen.save(it) }
                    Screen.AI -> AISettingsScreen(back)
                    Screen.TV -> TVSettingsScreen(back)
                    Screen.Style -> StyleScreen(back, live = null) { nav.push(Screen.Areas) }
                    Screen.Areas -> AreaEditorScreen(live = null, onDone = back)
                    Screen.About -> AboutScreen(back)
                }
            }
        }
    }

    private fun startScreen(name: String?): Screen? = when (name) {
        "style" -> Screen.Style; "tv" -> Screen.TV; "games" -> Screen.Games; "areas" -> Screen.Areas
        "ai" -> Screen.AI; "about" -> Screen.About
        "game" -> App.library.games.firstOrNull()?.let { Screen.Game(it.id) }
        else -> null
    }
}
