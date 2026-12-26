package com.roamresilient.macdeck.deck

import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Fill
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.vector.PathParser
import androidx.compose.ui.unit.Dp
import com.roamresilient.macdeck.input.Modifier as Key

/** The marks on a Mac's keys. Android's fonts draw them too thin or not at all, so they're drawn here, in a box of 24. */
enum class KeyGlyph(path: String, private val isFilled: Boolean = false) {
    CONTROL("M6.5 14.5 L12 9 L17.5 14.5"),
    OPTION("M4 7 H8.7 L15.3 17 H20 M14 7 H20"),
    COMMAND(
        "M9.2 9.2 H14.8 V14.8 H9.2 Z" +
            "M9.2 9.2 H6.7 A2.5 2.5 0 1 1 9.2 6.7 V9.2 M14.8 9.2 V6.7 A2.5 2.5 0 1 1 17.3 9.2 H14.8" +
            "M14.8 14.8 H17.3 A2.5 2.5 0 1 1 14.8 17.3 V14.8 M9.2 14.8 V17.3 A2.5 2.5 0 1 1 6.7 14.8 H9.2",
    ),
    SHIFT("M12 4.8 L4.8 12.2 H8.6 V18.6 H15.4 V12.2 H19.2 Z"),
    BACKSPACE("M8.6 6.2 H18.8 A2 2 0 0 1 20.8 8.2 V15.8 A2 2 0 0 1 18.8 17.8 H8.6 L3.2 12 Z M11.6 9.7 L16.2 14.3 M16.2 9.7 L11.6 14.3"),
    DELETE("M15.4 6.2 H5.2 A2 2 0 0 0 3.2 8.2 V15.8 A2 2 0 0 0 5.2 17.8 H15.4 L20.8 12 Z M12.4 9.7 L7.8 14.3 M7.8 9.7 L12.4 14.3"),
    TAB("M3.5 12 H16.5 M11.8 7.2 L16.6 12 L11.8 16.8 M20.2 7.2 V16.8"),
    RETURN("M19.2 7 V10.4 A2.8 2.8 0 0 1 16.4 13.2 H5 M9 9.2 L5 13.2 L9 17.2"),
    UP("M7 14.3 L12 9.3 L17 14.3"),
    DOWN("M7 9.7 L12 14.7 L17 9.7"),
    LEFT("M14.4 7 L9.4 12 L14.4 17"),
    RIGHT("M9.6 7 L14.6 12 L9.6 17"),
    KEYBOARD(KEYS + "M5 5.8 H19 A2.4 2.4 0 0 1 21.4 8.2 V15.8 A2.4 2.4 0 0 1 19 18.2 H5 A2.4 2.4 0 0 1 2.6 15.8 V8.2 A2.4 2.4 0 0 1 5 5.8 Z"),
    KEYBOARD_DOWN("M9 19.2 L12 21.6 L15 19.2 M5 3.4 H19 A2.4 2.4 0 0 1 21.4 5.8 V13.4 A2.4 2.4 0 0 1 19 15.8 H5 A2.4 2.4 0 0 1 2.6 13.4 V5.8 A2.4 2.4 0 0 1 5 3.4 Z M6.6 7.4 h.01 M10.2 7.4 h.01 M13.8 7.4 h.01 M17.4 7.4 h.01 M8.6 11.8 H15.4"),
    GRID(TILES),
    GRID_LIT(TILES, isFilled = true),
    SPARKLES(
        "M10 4.2 C10.7 8.9 12.3 10.6 17 11.3 C12.3 12 10.7 13.7 10 18.4 C9.3 13.7 7.7 12 3 11.3 C7.7 10.6 9.3 8.9 10 4.2 Z" +
            "M18 3 C18.3 5 19 5.7 21 6 C19 6.3 18.3 7 18 9 C17.7 7 17 6.3 15 6 C17 5.7 17.7 5 18 3 Z" +
            "M17.6 15.4 C17.9 17.2 18.6 17.9 20.4 18.2 C18.6 18.5 17.9 19.2 17.6 21 C17.3 19.2 16.6 18.5 14.8 18.2 C16.6 17.9 17.3 17.2 17.6 15.4 Z",
        isFilled = true,
    );

    private val path: Path by lazy { PathParser().parsePathString(path).toPath() }

    /** Centered in the space there is. [glow] is how strongly light spills around it. */
    fun DrawScope.draw(size: Dp, color: Color, glow: Float = 0f, center: Offset = this.center) {
        if (glow > 0f) {
            val radius = size.toPx()
            val light = Brush.radialGradient(listOf(Color.White.copy(alpha = 0.16f * glow), Color.Transparent), center, radius)
            drawCircle(light, radius, center)
        }
        val scale = size.toPx() / 24
        translate(center.x - 12 * scale, center.y - 12 * scale) {
            scale(scale, Offset.Zero) {
                if (isFilled) drawPath(path, color, style = Fill)
                drawPath(path, color, style = stroke(if (isFilled) 0.9f else 1.9f))
            }
        }
    }

    private fun stroke(width: Float) = Stroke(width, cap = StrokeCap.Round, join = StrokeJoin.Round)

    companion object {
        /** Null for fn, which is written out. */
        fun of(key: Key) = when (key) {
            Key.CTRL -> CONTROL
            Key.OPT -> OPTION
            Key.CMD -> COMMAND
            Key.SHIFT -> SHIFT
            Key.FN -> null
        }
    }
}

private const val KEYS = "M6.6 9.8 h.01 M10.2 9.8 h.01 M13.8 9.8 h.01 M17.4 9.8 h.01 M8.6 14.2 H15.4"
private const val TILES =
    "M5.4 4 H8.8 A1.4 1.4 0 0 1 10.2 5.4 V8.8 A1.4 1.4 0 0 1 8.8 10.2 H5.4 A1.4 1.4 0 0 1 4 8.8 V5.4 A1.4 1.4 0 0 1 5.4 4 Z" +
        "M15.2 4 H18.6 A1.4 1.4 0 0 1 20 5.4 V8.8 A1.4 1.4 0 0 1 18.6 10.2 H15.2 A1.4 1.4 0 0 1 13.8 8.8 V5.4 A1.4 1.4 0 0 1 15.2 4 Z" +
        "M5.4 13.8 H8.8 A1.4 1.4 0 0 1 10.2 15.2 V18.6 A1.4 1.4 0 0 1 8.8 20 H5.4 A1.4 1.4 0 0 1 4 18.6 V15.2 A1.4 1.4 0 0 1 5.4 13.8 Z" +
        "M15.2 13.8 H18.6 A1.4 1.4 0 0 1 20 15.2 V18.6 A1.4 1.4 0 0 1 18.6 20 H15.2 A1.4 1.4 0 0 1 13.8 18.6 V15.2 A1.4 1.4 0 0 1 15.2 13.8 Z"
