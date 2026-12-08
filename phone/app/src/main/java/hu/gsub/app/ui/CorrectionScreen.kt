package hu.gsub.app.ui

import androidx.compose.foundation.layout.Column
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.sp
import hu.gsub.app.core.EntrySource
import hu.gsub.app.core.HistoryItem
import hu.gsub.app.core.StreamController

/** Játék közben: a legutóbbi sorok listája, bármelyik javítható (akkor is, ha már eltűnt a képről). */
@Composable
fun CorrectionScreen(controller: StreamController, initial: HistoryItem?, close: () -> Unit) {
    var editing by remember { mutableStateOf(initial) }
    val item = editing
    if (item != null) {
        TranslationEditorScreen(item.en, item.hu, back = { if (initial != null && editing == initial) close() else editing = null }) {
            controller.correct(item.en, it)
        }
        return
    }
    GScreen("Legutóbbi sorok", close) {
        section {
            if (controller.history.isEmpty()) TextRow("Még nem jelent meg fordított sor.", GColors.secondary)
            controller.history.reversed().forEachIndexed { i, h ->
                if (i > 0) Divider()
                RowItem({ editing = h }) {
                    Column {
                        Text(h.en, color = GColors.secondary, fontSize = 12.sp)
                        Text(h.hu, color = Color.White, fontSize = 15.sp)
                        if (h.source == EntrySource.MANUAL) Text("✎ Kézzel javítva", color = GColors.green, fontSize = 11.sp)
                    }
                }
            }
        }
    }
}
