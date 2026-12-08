package hu.gsub.app.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material3.ColorScheme
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/** Az app közös megjelenése: sötétlila háttér és üveghatású felületek (ugyanaz a stílus, mint iPhone-on). */
object GColors {
    val accent = Color(0xFFB88CFF)
    val green = Color(0xFF34C759)
    val orange = Color(0xFFFF9F0A)
    val red = Color(0xFFFF453A)
    val secondary = Color(0x99EBEBF5)
    val glass = Color(0x1AFFFFFF)
    val glassStrong = Color(0x2EFFFFFF)
    val glassBorder = Color(0x33FFFFFF)
}

private val scheme: ColorScheme = darkColorScheme(
    primary = GColors.accent, onPrimary = Color(0xFF1A0B3D), secondary = GColors.accent,
    background = Color(0xFF0D0A24), surface = Color(0xFF1C1440), onSurface = Color.White, onBackground = Color.White,
    surfaceVariant = Color(0xFF2A2056), onSurfaceVariant = GColors.secondary, error = GColors.red,
)

@Composable
fun GSubTheme(content: @Composable () -> Unit) = MaterialTheme(colorScheme = scheme, content = content)

@Composable
fun GSubBackground(modifier: Modifier = Modifier, content: @Composable BoxScope.() -> Unit) {
    Box(
        modifier
            .fillMaxSize()
            .background(Brush.linearGradient(listOf(Color(0xFF29145C), Color(0xFF0D0A24)), Offset.Zero, Offset(1200f, 2400f)))
            .background(Brush.radialGradient(listOf(Color(0x737A40E3), Color.Transparent), Offset(900f, 80f), 1100f))
            .background(Brush.radialGradient(listOf(Color(0x2EFF5CA8), Color.Transparent), Offset(100f, 2000f), 1000f)),
        content = content,
    )
}

fun Modifier.glass(shape: androidx.compose.ui.graphics.Shape = RoundedCornerShape(22.dp), strong: Boolean = false) =
    this.clip(shape)
        .background(Brush.verticalGradient(listOf(if (strong) GColors.glassStrong else Color(0x24FFFFFF), if (strong) Color(0x1FFFFFFF) else Color(0x0FFFFFFF))))
        .border(0.8.dp, Brush.verticalGradient(listOf(Color(0x59FFFFFF), Color(0x14FFFFFF))), shape)

/** Egy képernyő: cím, vissza gomb, görgethető tartalom az üveges háttéren. */
@Composable
fun GScreen(title: String, onBack: (() -> Unit)?, action: (@Composable () -> Unit)? = null, content: LazyListScope.() -> Unit) {
    GSubBackground {
        Column(Modifier.fillMaxSize().statusBarsPadding()) {
            Row(Modifier.fillMaxWidth().padding(horizontal = 8.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                if (onBack != null) {
                    IconButton(onClick = onBack, modifier = Modifier.glass(CircleShape)) {
                        Icon(Icons.AutoMirrored.Filled.ArrowBack, "Vissza", tint = Color.White)
                    }
                    Spacer(Modifier.width(10.dp))
                } else Spacer(Modifier.width(8.dp))
                Text(title, color = Color.White, fontSize = if (onBack == null) 32.sp else 22.sp, fontWeight = FontWeight.Bold,
                    modifier = Modifier.weight(1f), maxLines = 1, overflow = TextOverflow.Ellipsis)
                action?.invoke()
            }
            LazyColumn(Modifier.fillMaxSize().imePadding(), contentPadding = PaddingValues(start = 16.dp, end = 16.dp, top = 4.dp, bottom = 40.dp),
                verticalArrangement = Arrangement.spacedBy(6.dp), content = content)
        }
    }
}

/** Egy szakasz: fejléc, üveges kártya a sorokkal, alatta magyarázó szöveg. */
fun LazyListScope.section(header: String? = null, footer: String? = null, content: @Composable ColumnScope.() -> Unit) {
    item {
        Column {
            if (header != null) Text(header.uppercase(), color = GColors.secondary, fontSize = 12.sp, fontWeight = FontWeight.SemiBold,
                modifier = Modifier.padding(start = 14.dp, top = 14.dp, bottom = 6.dp))
            else Spacer(Modifier.height(10.dp))
            Column(Modifier.fillMaxWidth().glass().padding(vertical = 4.dp), content = content)
            if (footer != null) Text(footer, color = GColors.secondary, fontSize = 12.5.sp, lineHeight = 17.sp,
                modifier = Modifier.padding(start = 14.dp, end = 14.dp, top = 6.dp))
        }
    }
}

@Composable
fun RowItem(onClick: (() -> Unit)? = null, content: @Composable () -> Unit) {
    Box(Modifier.fillMaxWidth().let { if (onClick != null) it.clickable(onClick = onClick) else it }.padding(horizontal = 16.dp, vertical = 11.dp)) { content() }
}

@Composable
fun NavRow(title: String, value: String? = null, icon: ImageVector? = null, color: Color = Color.White, onClick: () -> Unit) {
    RowItem(onClick) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            if (icon != null) { Icon(icon, null, tint = GColors.accent, modifier = Modifier.size(22.dp)); Spacer(Modifier.width(12.dp)) }
            Text(title, color = color, fontSize = 16.sp, modifier = Modifier.weight(1f))
            if (value != null) Text(value, color = GColors.secondary, fontSize = 15.sp, maxLines = 1, overflow = TextOverflow.Ellipsis,
                modifier = Modifier.padding(start = 8.dp).weight(0.8f, fill = false))
            Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = GColors.secondary)
        }
    }
}

@Composable
fun ActionRow(title: String, icon: ImageVector? = null, color: Color = GColors.accent, enabled: Boolean = true, onClick: () -> Unit) {
    RowItem(if (enabled) onClick else null) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            val c = if (enabled) color else GColors.secondary.copy(alpha = 0.4f)
            if (icon != null) { Icon(icon, null, tint = c, modifier = Modifier.size(22.dp)); Spacer(Modifier.width(12.dp)) }
            Text(title, color = c, fontSize = 16.sp)
        }
    }
}

@Composable
fun InfoRow(title: String, value: String) {
    RowItem {
        Row { Text(title, color = Color.White, fontSize = 16.sp, modifier = Modifier.weight(1f)); Text(value, color = GColors.secondary, fontSize = 16.sp) }
    }
}

@Composable
fun TextRow(text: String, color: Color = Color.White, size: Int = 15) {
    RowItem { Text(text, color = color, fontSize = size.sp, lineHeight = (size + 5).sp) }
}

@Composable
fun ToggleRow(title: String, checked: Boolean, onChange: (Boolean) -> Unit) {
    RowItem({ onChange(!checked) }) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(title, color = Color.White, fontSize = 16.sp, modifier = Modifier.weight(1f))
            Switch(checked, onChange, colors = SwitchDefaults.colors(checkedTrackColor = GColors.green, checkedThumbColor = Color.White,
                uncheckedTrackColor = Color(0x33FFFFFF), uncheckedThumbColor = Color.White, uncheckedBorderColor = Color.Transparent))
        }
    }
}

@Composable
fun SliderRow(title: String, value: Float, range: ClosedFloatingPointRange<Float>, text: String, onChange: (Float) -> Unit) {
    Column(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 6.dp)) {
        Row { Text(title, color = Color.White, fontSize = 15.sp, modifier = Modifier.weight(1f)); Text(text, color = GColors.secondary, fontSize = 15.sp) }
        Slider(value, onChange, valueRange = range, colors = SliderDefaults.colors(thumbColor = Color.White, activeTrackColor = GColors.accent,
            inactiveTrackColor = Color(0x33FFFFFF)))
    }
}

@Composable
fun <T> SegmentedRow(options: List<T>, selected: T, label: (T) -> String, onSelect: (T) -> Unit) {
    SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 8.dp)) {
        options.forEachIndexed { i, o ->
            SegmentedButton(selected = o == selected, onClick = { onSelect(o) }, shape = SegmentedButtonDefaults.itemShape(i, options.size),
                colors = SegmentedButtonDefaults.colors(activeContainerColor = Color(0x55B88CFF), activeContentColor = Color.White,
                    inactiveContainerColor = Color.Transparent, inactiveContentColor = Color.White, activeBorderColor = GColors.glassBorder,
                    inactiveBorderColor = GColors.glassBorder)) { Text(label(o), maxLines = 1, fontSize = 13.sp) }
        }
    }
}

@Composable
fun StepperRow(title: String, value: String, onMinus: () -> Unit, onPlus: () -> Unit) {
    RowItem {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(title, color = Color.White, fontSize = 15.sp, modifier = Modifier.weight(1f))
            Text(value, color = GColors.secondary, fontSize = 15.sp)
            Spacer(Modifier.width(10.dp))
            Row(Modifier.glass(RoundedCornerShape(10.dp))) {
                TextButton(onClick = onMinus, contentPadding = PaddingValues(0.dp), modifier = Modifier.size(44.dp, 34.dp)) { Text("−", color = Color.White, fontSize = 20.sp) }
                TextButton(onClick = onPlus, contentPadding = PaddingValues(0.dp), modifier = Modifier.size(44.dp, 34.dp)) { Text("+", color = Color.White, fontSize = 20.sp) }
            }
        }
    }
}

@Composable
fun Divider() = Box(Modifier.fillMaxWidth().padding(start = 16.dp).height(0.5.dp).background(Color(0x22FFFFFF)))

/** Kiemelt (lila üveg) és sima üveggomb. */
@Composable
fun GlassButton(text: String, prominent: Boolean = false, enabled: Boolean = true, modifier: Modifier = Modifier, onClick: () -> Unit) {
    val shape = RoundedCornerShape(50)
    Box(
        modifier
            .clip(shape)
            .background(if (prominent) Brush.verticalGradient(listOf(Color(0xFFA77BFF), Color(0xFF7B4FE0))) else Brush.verticalGradient(listOf(Color(0x30FFFFFF), Color(0x18FFFFFF))))
            .border(0.8.dp, Color(0x55FFFFFF), shape)
            .clickable(enabled = enabled, onClick = onClick)
            .padding(horizontal = 18.dp, vertical = 9.dp),
        contentAlignment = Alignment.Center,
    ) { Text(text, color = if (enabled) Color.White else Color(0x77FFFFFF), fontWeight = FontWeight.SemiBold, fontSize = 15.sp) }
}

@Composable
fun GlassCircleButton(icon: ImageVector, label: String, onClick: () -> Unit) {
    Box(Modifier.size(46.dp).glass(CircleShape, strong = true).clickable(onClick = onClick), contentAlignment = Alignment.Center) {
        Icon(icon, label, tint = Color.White, modifier = Modifier.size(22.dp))
    }
}

@Composable
fun GlassCapsule(text: String) {
    Box(Modifier.glass(RoundedCornerShape(50), strong = true).padding(horizontal = 14.dp, vertical = 8.dp)) {
        Text(text, color = Color.White, fontSize = 13.sp, fontWeight = FontWeight.Medium)
    }
}

@Composable fun BottomInset() = Spacer(Modifier.navigationBarsPadding())
