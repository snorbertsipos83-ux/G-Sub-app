package hu.gsub.app.core

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import java.util.UUID

fun newId(): String = UUID.randomUUID().toString()

/** Egy sáv a képen, a kép méretéhez viszonyítva (0...1), bal felső sarokból mérve. */
@Serializable
data class ScreenRegion(val x: Double, val y: Double, val width: Double, val height: Double) {
    val clamped: ScreenRegion
        get() {
            val w = width.coerceIn(0.05, 1.0)
            val h = height.coerceIn(0.03, 1.0)
            return ScreenRegion(x.coerceIn(0.0, 1 - w), y.coerceIn(0.0, 1 - h), w, h)
        }
    val rect: NRect get() = clamped.let { NRect(it.x, it.y, it.width, it.height) }

    companion object {
        val dialogueDefault = ScreenRegion(0.15, 0.70, 0.70, 0.17)
        val objectiveDefault = ScreenRegion(0.12, 0.87, 0.76, 0.125)
    }
}

/** Normalizált téglalap (0...1), bal felső sarokból. */
@Serializable
data class NRect(val x: Double, val y: Double, val w: Double, val h: Double) {
    val maxX get() = x + w
    val maxY get() = y + h
    val midX get() = x + w / 2
    val midY get() = y + h / 2
    fun union(o: NRect): NRect {
        val nx = minOf(x, o.x); val ny = minOf(y, o.y)
        return NRect(nx, ny, maxOf(maxX, o.maxX) - nx, maxOf(maxY, o.maxY) - ny)
    }
    fun contains(px: Double, py: Double) = px >= x && px <= maxX && py >= y && py <= maxY
}

@Serializable
enum class AreaKind {
    @SerialName("dialogue") DIALOGUE,
    @SerialName("objective") OBJECTIVE,
    @SerialName("info") INFO,
    @SerialName("message") MESSAGE,
    @SerialName("other") OTHER;

    val raw: String get() = name.lowercase()

    val title: String
        get() = when (this) {
            DIALOGUE -> "Felirat (párbeszéd)"
            OBJECTIVE -> "Feladat"
            INFO -> "Tipp / információ"
            MESSAGE -> "Üzenet / értesítés"
            OTHER -> "Egyéb szöveg"
        }
    val defaultColor: String
        get() = when (this) {
            DIALOGUE -> "ffffff"
            OBJECTIVE -> "ffd60a"
            INFO -> "64d2ff"
            MESSAGE -> "d7a6ff"
            OTHER -> "7ee08a"
        }
    val aiHint: String?
        get() = when (this) {
            DIALOGUE -> null
            OBJECTIVE -> "ez egy küldetés-feladat, rövid felszólító mondatként fordítsd"
            INFO -> "ez egy játékbeli tipp vagy információs szöveg, a gombok és menüpontok nevét hagyd angolul"
            MESSAGE -> "ez egy telefonos üzenet vagy értesítés, laza, beszélt nyelven fordítsd"
            OTHER -> "ez egy játékbeli kiírás"
        }
    val isMain: Boolean get() = this == DIALOGUE || this == OBJECTIVE
}

/** Egy olvasási terület: a képnek az a része, ahonnan az app szöveget olvas ki és fordít. */
@Serializable
data class ReadArea(
    val id: String = newId(),
    val name: String,
    val kind: AreaKind,
    val region: ScreenRegion,
    val enabled: Boolean = true,
    val color: String = kind.defaultColor,
    /** Régi beállítás (automatikus követés) – már nincs használatban. */
    val follow: Boolean = false,
    /** Csak a sötét (fekete) feliratháttéren lévő szöveget olvassa. */
    val darkBackgroundOnly: Boolean? = null,
    // Feliratzóna: ahol a fordítás megjelenik, és hogyan néz ki.
    /** A feliratzóna helye és mérete (null = ugyanott, ahol az olvasási zóna). */
    val show: ScreenRegion? = null,
    /** Betűtípus: "default", "rounded", "serif", "mono". */
    val fontDesign: String = "default",
    /** Betűméret (1 = alap). */
    val zoneFontScale: Double = 1.0,
    val bold: Boolean = true,
    /** Kiemelés: "none", "shadow", "outline". */
    val effect: String = "shadow",
    /** A szöveg körüli doboz színe és átlátszósága (0 = nincs doboz). */
    val boxColor: String = "000000",
    val boxOpacity: Double = 0.75,
    /** A feliratzóna hátterének elsötétítése (0…1). */
    val dim: Double = 0.0,
    /** Az előző sor halványan fent marad. */
    val showPrevious: Boolean = false,
    /** A beszélő neve a játékban látott színnel. */
    val speakerColor: Boolean = true,
    /** A magyar szöveg az angol felirat helyére kerül, és követi azt (méretben és helyben is), eltakarva az angolt. */
    val followText: Boolean = true,
) {
    val zone: ScreenRegion get() = (show ?: region).clamped
    /** Alapból a párbeszéd-zóna csak a fekete feliratháttéren lévő szöveget olvassa (autók matricái, táblák kimaradnak). */
    val readsDarkOnly: Boolean get() = darkBackgroundOnly ?: (kind == AreaKind.DIALOGUE)
}

object AreaPresets {
    val standard: List<ReadArea>
        get() = listOf(
            ReadArea(name = "Felirat", kind = AreaKind.DIALOGUE, region = ScreenRegion.dialogueDefault),
            ReadArea(name = "Feladat", kind = AreaKind.OBJECTIVE, region = ScreenRegion.objectiveDefault),
        )

    fun preset(gameName: String): List<ReadArea>? {
        val n = gameName.lowercase().replace(" ", "")
        if (listOf("gtavi", "gta6", "grandtheftautovi", "grandtheftauto6").any { n.contains(it) }) {
            return listOf(
                ReadArea(name = "Felirat", kind = AreaKind.DIALOGUE, region = ScreenRegion(0.152, 0.706, 0.698, 0.236)),
                ReadArea(name = "Feladat", kind = AreaKind.OBJECTIVE, region = ScreenRegion(0.20, 0.942, 0.60, 0.055)),
                ReadArea(name = "Tipp (bal fent)", kind = AreaKind.INFO, region = ScreenRegion(0.0, 0.22, 0.28, 0.24)),
                ReadArea(name = "Tipp (középen)", kind = AreaKind.INFO, region = ScreenRegion(0.25, 0.35, 0.50, 0.27), enabled = false),
                ReadArea(name = "Értesítés (jobb fent)", kind = AreaKind.MESSAGE, region = ScreenRegion(0.763, 0.22, 0.237, 0.24)),
                ReadArea(name = "Üzenet (jobb lent)", kind = AreaKind.MESSAGE, region = ScreenRegion(0.78, 0.785, 0.22, 0.205)),
                ReadArea(name = "Helyszín (bal lent)", kind = AreaKind.OTHER, region = ScreenRegion(0.0, 0.743, 0.198, 0.124), enabled = false),
            )
        }
        return null
    }
}

@Serializable
enum class Placement { @SerialName("overOriginal") OVER_ORIGINAL, @SerialName("custom") CUSTOM;
    val raw get() = if (this == OVER_ORIGINAL) "overOriginal" else "custom"
    val title get() = if (this == OVER_ORIGINAL) "Az eredeti helyén" else "Saját helyen"
}

@Serializable
enum class BoxColor { @SerialName("black") BLACK, @SerialName("gray") GRAY, @SerialName("white") WHITE;
    val raw get() = name.lowercase()
    val title get() = when (this) { BLACK -> "Fekete"; GRAY -> "Szürke"; WHITE -> "Fehér" }
}

/** A magyar felirat megjelenése (ugyanazok a beállítások, mint iPhone-on). */
@Serializable
data class SubtitleStyle(
    val placement: Placement = Placement.OVER_ORIGINAL,
    val fontScale: Double = 1.0,
    val verticalPosition: Double = 0.80,
    val width: Double = 0.75,
    val backgroundOpacity: Double = 0.8,
    val bold: Boolean = true,
    val horizontalPosition: Double = 0.5,
    val box: BoxColor = BoxColor.BLACK,
    val holdSeconds: Int = 0,
    val showPrevious: Boolean = false,
    val speakerColors: Boolean = false,
    /** A magyar szöveg mérete az eredeti angol felirathoz igazodik; a betűméret ehhez képest nagyít/kicsinyít. */
    val matchOriginal: Boolean = true,
    /** A doboz mérete és helye a szövegtől függetlenül (a kép méretéhez viszonyítva), belső margó, sarkok, sortávolság. */
    val boxWidthAdjust: Double = 0.0,
    val boxHeightAdjust: Double = 0.0,
    val boxOffsetX: Double = 0.0,
    val boxOffsetY: Double = 0.0,
    val paddingScale: Double = 1.0,
    val cornerRadius: Double = 4.0,
    val lineSpacing: Double = 1.0,
)

/** Egy párosított konzol. A kulcsok hexában. */
@Serializable
data class SavedConsole(
    val id: String = newId(),
    val name: String,
    val host: String,
    val ps5: Boolean,
    val registKey: String,
    val morning: String,
    val serverMac: String = "",
)

@Serializable
enum class EntrySource { @SerialName("file") FILE, @SerialName("ai") AI, @SerialName("revised") REVISED, @SerialName("manual") MANUAL }

@Serializable
data class SubEntry(
    val id: String = newId(),
    val en: String,
    val hu: String,
    val originalHu: String? = null,
    val source: EntrySource,
    val checked: Boolean? = null,
    val seen: Boolean? = null,
)

@Serializable
data class CapturedLine(
    val id: String = newId(),
    val en: String,
    val kind: AreaKind,
    val firstSeen: Long = System.currentTimeMillis(),
    val lastSeen: Long = System.currentTimeMillis(),
    val count: Int = 1,
    val hu: String? = null,
)

@Serializable
data class GameInfo(val id: String = newId(), val name: String, val entryCount: Int = 0, val revisedCount: Int = 0)

@Serializable
data class LinePair(val en: String, val hu: String)

fun ByteArray.toHex(): String = joinToString("") { "%02x".format(it) }
fun String.hexToBytes(): ByteArray = ByteArray(length / 2) { substring(it * 2, it * 2 + 2).toInt(16).toByte() }
