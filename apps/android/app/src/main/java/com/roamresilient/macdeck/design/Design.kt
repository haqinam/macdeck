package com.roamresilient.macdeck.design

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FiniteAnimationSpec
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.gestures.Orientation
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.draggable
import androidx.compose.foundation.gestures.rememberDraggableState
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.PressInteraction
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Icon
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.LocalTextStyle
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.currentCompositionLocalContext
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.MotionDurationScale
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.addOutline
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.boundsInRoot
import androidx.compose.ui.layout.findRootCoordinates
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.setProgress
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.roamresilient.macdeck.app.LocalSession
import kotlin.math.roundToInt
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch

/** Always dark, with white as the only accent. Wraps the whole app, and is where sheets rise from. */
@Composable
fun MacDeckTheme(content: @Composable () -> Unit) {
    MaterialTheme(colorScheme = colors, typography = type) {
        CompositionLocalProvider(LocalContentColor provides Color.White, LocalTextStyle provides type.bodyLarge) {
            SheetHost(content)
        }
    }
}

private val colors = darkColorScheme(
    primary = Color.White, onPrimary = Color.Black,
    secondary = Color.White, onSecondary = Color.Black,
    background = Color.Black, onBackground = Color.White,
    surface = Color.Black, onSurface = Color.White,
    surfaceVariant = Color(0xFF1C1B22), onSurfaceVariant = Color(0xB3FFFFFF),
    error = Color(0xFFFF6B52), onError = Color.Black,
)

private fun style(size: Int, line: Int, weight: FontWeight = FontWeight.Normal, spacing: Double = 0.0) =
    TextStyle(fontSize = size.sp, lineHeight = line.sp, fontWeight = weight, letterSpacing = spacing.sp)

/** The iPhone's sizes: large title, title, title 2, title 3, headline, subheadline, body, footnote and caption. */
private val type = Typography(
    displayLarge = style(48, 54, FontWeight.SemiBold, -0.8),
    displayMedium = style(40, 46, FontWeight.SemiBold, -0.6),
    displaySmall = style(34, 41, FontWeight.SemiBold, -0.4),
    headlineLarge = style(34, 41, FontWeight.SemiBold, -0.4),
    headlineMedium = style(28, 34, FontWeight.SemiBold, -0.3),
    headlineSmall = style(22, 28, FontWeight.SemiBold, -0.2),
    titleLarge = style(20, 25, FontWeight.SemiBold, -0.1),
    titleMedium = style(17, 22, FontWeight.SemiBold),
    titleSmall = style(15, 20, FontWeight.Medium),
    bodyLarge = style(17, 23),
    bodyMedium = style(15, 20),
    bodySmall = style(13, 18),
    labelLarge = style(17, 22, FontWeight.SemiBold),
    labelMedium = style(13, 18, FontWeight.Medium),
    labelSmall = style(12, 16, FontWeight.Medium),
)

/** Whether the person has turned animations off in Android's settings. */
@Composable
fun reducesMotion(): Boolean = rememberCoroutineScope().coroutineContext[MotionDurationScale]?.scaleFactor == 0f

/** How everything on the stage moves. It doesn't bounce, so the picture never swings past the fold. */
fun <T> stageMotion(reduceMotion: Boolean): FiniteAnimationSpec<T> =
    if (reduceMotion) tween(200) else spring(Spring.DampingRatioNoBouncy, stiffness = 195f)

/** CLEAR lets the light through and is for the trackpad. SMOKED keeps white legends readable. SOLID is for sheets. */
enum class Glass { CLEAR, SMOKED, SOLID }

/**
 * A pane of glass, lit from the picture above it. It clips to [shape].
 *
 * The Mac's picture is on its own surface and can't be blurred, so the light comes from its colors instead.
 */
@Composable
fun Modifier.glass(shape: Shape, glass: Glass = Glass.SMOKED): Modifier {
    val light = LocalAmbience.current
    val place = remember { Place() }
    return this
        .onGloballyPositioned { pane ->
            val window = pane.findRootCoordinates().size.width.coerceAtLeast(1)
            val bounds = pane.boundsInRoot()
            place.left = (bounds.left / window * 24).roundToInt() / 24f
            place.right = (bounds.right / window * 24).roundToInt() / 24f
        }
        .then(if (glass == Glass.CLEAR) Modifier else Modifier.shade(shape))
        .clip(shape)
        .drawWithCache {
            val edge = Path().apply { addOutline(shape.createOutline(size, layoutDirection, this@drawWithCache)) }
            val left = light.along(place.left)
            val middle = light.along((place.left + place.right) / 2)
            val right = light.along(place.right)
            fun white(alpha: Float) = Color.White.copy(alpha = alpha)
            fun across(alpha: Float, depth: Float = 0f) = Brush.horizontalGradient(
                listOf(left, middle, right).map { lerp(it, Color.Black, depth).copy(alpha = alpha) },
            )

            val body = when (glass) {
                Glass.CLEAR -> across(0.10f)
                Glass.SMOKED -> across(0.67f, depth = 0.86f)
                Glass.SOLID -> across(1f, depth = 0.8f)
            }
            val sheen = when (glass) {
                Glass.CLEAR -> 0.13f
                Glass.SMOKED -> 0.09f
                Glass.SOLID -> 0.1f
            }
            val topLight = Brush.verticalGradient(
                listOf(white(sheen), white(sheen * 0.45f), white(sheen * 0.18f), white(sheen * 0.1f)), 0f, minOf(size.height, 120.dp.toPx()),
            )
            // The light runs around the edge: brightest at the top left, and again where it leaves at the bottom right.
            val bend = minOf(size.width, size.height)
            val rim = Brush.linearGradient(
                0f to white(0.78f), 0.22f to white(0.42f), 0.5f to white(0.13f), 0.8f to white(0.18f), 1f to white(0.46f),
                start = Offset(size.width / 2 - bend * 0.35f, 0f), end = Offset(size.width / 2 + bend * 0.35f, size.height),
            )
            val tint = Brush.horizontalGradient(
                0f to left.copy(alpha = 0.6f), 0.3f to middle.copy(alpha = 0.12f), 0.7f to middle.copy(alpha = 0.12f), 1f to right.copy(alpha = 0.6f),
            )
            val band = across(0.02f)
            // Strokes are centered on the edge and clipped to the inside, so each shows half its width.
            val bands = List(9) { Stroke((3 + it * 2.2f).dp.toPx()) }
            val line = Stroke(2.2.dp.toPx())

            onDrawWithContent {
                drawRect(body)
                drawRect(topLight)
                bands.forEach { drawPath(edge, band, style = it) }
                drawContent()
                drawPath(edge, tint, style = line)
                drawPath(edge, rim, style = line)
            }
        }
}

/** The app icon's own light: sky, violet, rose, amber, twice. */
val dawn: List<Color> = listOf(Color(0.36f, 0.49f, 1f), Color(0.65f, 0.42f, 1f), Color(1f, 0.44f, 0.61f), Color(1f, 0.7f, 0.37f)).let { it + it }

/** The Mac's own colors spilling from its screen onto the controls. [horizon] is the bottom edge of the picture, as a fraction of the height. */
@Composable
fun Ambience(colors: List<Color>, horizon: Float, modifier: Modifier = Modifier, isSideways: Boolean = false) {
    val light = rememberLight(colors)
    val motion = stageMotion<Float>(reducesMotion())
    val edge by animateFloatAsState(if (isSideways) 0.5f else horizon.coerceIn(0.05f, 0.9f), motion)
    val side by animateFloatAsState(if (isSideways) 1f else 0f, motion)
    val grain = remember { grain() }

    Spacer(modifier.drawWithCache {
        val flat = if (side < 1) spill(light, edge, isSideways = false) else null
        val turned = if (side > 0) spill(light, edge, isSideways = true) else null
        val strength = side
        onDrawBehind {
            flat?.invoke(this, 1f)
            turned?.invoke(this, strength)
            drawRect(grain)
        }
    })
}

/** A line of light that shows how the connection feels: white when instant, warmer as it slows. It takes the size it's given. */
@Composable
fun LightLine(modifier: Modifier = Modifier) {
    val quality = ConnectionQuality(LocalSession.current)
    val color by animateColorAsState(quality.color, tween(800))
    val strength by animateFloatAsState(if (quality.isLive) 1f else 0.35f, tween(800))
    Spacer(
        modifier
            .semantics {
                contentDescription = "Connection"
                stateDescription = quality.summary
            }
            .drawBehind {
                val thickness = size.minDimension
                val inset = thickness / 2
                val start = Offset(inset, inset)
                val end = Offset(size.width - inset, size.height - inset)
                glow(start, end, color, 26.dp.toPx(), 0.62f * strength)
                drawLine(color.copy(alpha = strength), start, end, thickness, StrokeCap.Round)
            },
    )
}

/** MacDeck's mark: two panes of glass meeting at a lit crease. 0 is folded shut, 1 is standing open like a laptop. */
@Composable
fun FoldMark(openness: Float, modifier: Modifier = Modifier) {
    Spacer(modifier.drawBehind {
        val width = size.width * 0.8f
        val left = (size.width - width) / 2
        val crease = size.height * 0.6f
        val lift = size.height * 0.56f * openness
        val flare = width * 0.13f
        // The lid stands up from the crease. Its top edge narrows as it leans away.
        val lean = (1 - openness) * width * 0.09f

        val lid = pane(left, left + width, crease, left + lean, left + width - lean, crease - lift)
        val base = pane(left, left + width, crease, left - flare, left + width + flare, size.height * 0.94f)
        val line = Stroke(1.5.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round)
        fun white(alpha: Float) = Color.White.copy(alpha = alpha.coerceIn(0f, 1f))

        drawPath(lid, Brush.verticalGradient(listOf(white(0.04f), white(0.34f * openness + 0.05f)), crease - lift, crease + 0.01f))
        drawPath(lid, white(0.55f), style = line)
        drawPath(base, Brush.verticalGradient(listOf(white(0.42f * openness), white(0.02f)), crease, size.height))
        drawPath(base, white(0.28f), style = line)

        val start = Offset(left, crease)
        val end = Offset(left + width, crease)
        glow(start, end, Color.White, 20.dp.toPx(), 0.8f * openness.coerceIn(0f, 1f))
        drawLine(Color.White, start, end, 2.5.dp.toPx(), StrokeCap.Round)
    })
}

private fun pane(left: Float, right: Float, crease: Float, farLeft: Float, farRight: Float, far: Float) = Path().apply {
    moveTo(left, crease)
    lineTo(farLeft, far)
    lineTo(farRight, far)
    lineTo(right, crease)
    close()
}

/** A light tick, if the person has haptics on. */
@Composable
private fun tick(): () -> Unit {
    val haptics = LocalHapticFeedback.current
    val preferences = LocalSession.current.preferences
    return { if (preferences.haptics) haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove) }
}

/** Something to press that shrinks under the finger. No ripple. [haptic] gives a light tick if the person has haptics on. */
@Composable
fun Pressable(
    onClick: () -> Unit,
    label: String,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    haptic: Boolean = false,
    onLongClick: (() -> Unit)? = null,
    content: @Composable BoxScope.() -> Unit,
) {
    Box(modifier.pressable(onClick, label, enabled, haptic, onLongClick), contentAlignment = Alignment.Center, content = content)
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
internal fun Modifier.pressable(
    onClick: () -> Unit,
    label: String,
    enabled: Boolean = true,
    haptic: Boolean = false,
    onLongClick: (() -> Unit)? = null,
): Modifier {
    val presses = remember { MutableInteractionSource() }
    val scale = remember { Animatable(1f) }
    val tick = if (haptic) tick() else null
    LaunchedEffect(presses) {
        var motion: Job? = null
        presses.interactions.collect { press ->
            if (press !is PressInteraction) return@collect
            motion?.cancel()
            motion = launch {
                val spring = spring<Float>(dampingRatio = 0.6f, stiffness = 630f)
                if (press is PressInteraction.Press) {
                    scale.animateTo(0.9f, spring)
                } else {
                    // A quick tap still has to be seen.
                    if (press is PressInteraction.Release && scale.value > 0.94f) scale.animateTo(0.93f, tween(60))
                    scale.animateTo(1f, spring)
                }
            }
        }
    }
    return this
        .semantics(mergeDescendants = true) { contentDescription = label }
        .combinedClickable(presses, indication = null, enabled = enabled, role = Role.Button, onLongClick = onLongClick) {
            tick?.invoke()
            onClick()
        }
        .graphicsLayer {
            scaleX = scale.value
            scaleY = scale.value
        }
}

/** A capsule button, as wide as its title unless [modifier] says otherwise. The main one is white glass with black text, others are smoked. */
@Composable
fun GlassButton(title: String, onClick: () -> Unit, modifier: Modifier = Modifier, isMain: Boolean = true, icon: ImageVector? = null, enabled: Boolean = true, isBusy: Boolean = false) {
    val color = if (isMain) Color.Black else Color.White
    val strength by animateFloatAsState(if (enabled) 1f else 0.4f)
    Box(
        modifier
            .defaultMinSize(minWidth = 128.dp, minHeight = 54.dp)
            .graphicsLayer { alpha = strength }
            .pressable(onClick, title, enabled = enabled && !isBusy, haptic = true)
            .then(if (isMain) Modifier.whiteGlass(CircleShape) else Modifier.glass(CircleShape, if (LocalIsOnSheet.current) Glass.CLEAR else Glass.SMOKED))
            .padding(horizontal = 26.dp, vertical = 14.dp),
        contentAlignment = Alignment.Center,
    ) {
        Row(
            Modifier.alpha(if (isBusy) 0f else 1f),
            horizontalArrangement = Arrangement.spacedBy(9.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            if (icon != null) Icon(icon, null, Modifier.size(21.dp), tint = color)
            Text(title, color = color, style = MaterialTheme.typography.labelLarge, textAlign = TextAlign.Center)
        }
        if (isBusy) Spinner(color, Modifier.size(22.dp))
    }
}

/** White glass still picks up a little of the light at its ends. */
@Composable
internal fun Modifier.whiteGlass(shape: Shape): Modifier {
    val light = LocalAmbience.current
    return shade(shape, 0.7f).clip(shape).drawWithCache {
        val edge = Path().apply { addOutline(shape.createOutline(size, layoutDirection, this@drawWithCache)) }
        val body = Brush.horizontalGradient(listOf(0f, 0.3f, 0.7f, 1f).map { lerp(Color.White, light.along(it), if (it == 0f || it == 1f) 0.13f else 0.03f).copy(alpha = 0.95f) })
        val topLight = Brush.verticalGradient(listOf(Color.White, Color.White.copy(alpha = 0.25f), Color.White.copy(alpha = 0f)))
        val line = Stroke(2.5.dp.toPx())
        onDrawBehind {
            drawRect(body)
            drawRect(topLight)
            drawPath(edge, Color.White, style = line)
        }
    }
}

@Composable
private fun Spinner(color: Color, modifier: Modifier = Modifier) {
    val turn by rememberInfiniteTransition().animateFloat(0f, 1f, infiniteRepeatable(tween(900, easing = LinearEasing)))
    Spacer(modifier.drawBehind {
        val radius = size.minDimension / 2
        val width = radius * 0.2f
        repeat(8) { spoke ->
            // The newest spoke is the darkest, and the rest fade behind it.
            val age = ((turn * 8).toInt() - spoke + 8) % 8
            rotate(spoke * 45f) {
                drawLine(color.copy(alpha = 0.85f - age * 0.09f), Offset(center.x, center.y - radius * 0.5f), Offset(center.x, center.y - radius + width / 2), width, StrokeCap.Round)
            }
        }
    })
}

@Composable
fun GlassSwitch(checked: Boolean, onChange: (Boolean) -> Unit, label: String, modifier: Modifier = Modifier) {
    val tick = tick()
    val on by animateFloatAsState(if (checked) 1f else 0f, spring(dampingRatio = 0.75f, stiffness = 700f))
    val presses = remember { MutableInteractionSource() }
    val stretch by animateFloatAsState(if (presses.collectIsPressedAsState().value) 1f else 0f, spring(dampingRatio = 0.7f, stiffness = 700f))
    Spacer(
        modifier
            .semantics { contentDescription = label }
            .toggleable(checked, presses, indication = null, role = Role.Switch) {
                tick()
                onChange(it)
            }
            .size(58.dp, 48.dp)
            .drawBehind {
                val track = Size(58.dp.toPx(), 32.dp.toPx())
                val top = (size.height - track.height) / 2
                val round = CornerRadius(track.height / 2)
                val lit = on.coerceIn(0f, 1f)
                drawRoundRect(Color.White.copy(alpha = 0.14f + 0.8f * lit), Offset(0f, top), track, round)
                drawEdge(Offset(0f, top), track, 1 - 0.6f * lit)

                val gap = 3.dp.toPx()
                val tall = track.height - gap * 2
                val wide = tall * 1.32f + 4.dp.toPx() * stretch
                val x = gap + (track.width - gap * 2 - wide) * on
                drawRoundRect(lerp(Color.White, Color(0xFF121116), lit), Offset(x, top + gap), Size(wide, tall), CornerRadius(tall / 2))
            },
    )
}

/** The rim of a small pane, brightest at the top. */
private fun DrawScope.drawEdge(topLeft: Offset, size: Size, strength: Float = 1f) {
    val line = 1.dp.toPx()
    val inset = line / 2
    drawRoundRect(
        Brush.verticalGradient(listOf(Color.White.copy(alpha = 0.42f * strength), Color.White.copy(alpha = 0.1f * strength), Color.White.copy(alpha = 0.2f * strength)), topLeft.y, topLeft.y + size.height),
        topLeft + Offset(inset, inset), Size(size.width - line, size.height - line), CornerRadius((size.height - line) / 2), style = Stroke(line),
    )
}

/** A thin slider with a white thumb. */
@Composable
fun GlassSlider(value: Float, onChange: (Float) -> Unit, range: ClosedFloatingPointRange<Float>, label: String, modifier: Modifier = Modifier) {
    val length = range.endInclusive - range.start
    val isMirrored = LocalLayoutDirection.current == LayoutDirection.Rtl
    val current by rememberUpdatedState(value)
    val change by rememberUpdatedState(onChange)
    // Follows the finger itself, so values that are rounded by their owner don't hold it back.
    var dragged by remember { mutableStateOf<Float?>(null) }
    var width by remember { mutableStateOf(1f) }
    val grip by animateFloatAsState(if (dragged != null) 1f else 0f, spring(dampingRatio = 0.6f, stiffness = 600f))
    val thumb = 30.dp
    val density = LocalDensity.current

    fun move(to: Float) {
        val next = to.coerceIn(range.start, range.endInclusive)
        if (dragged != null) dragged = next
        if (next != current) change(next)
    }

    Spacer(
        modifier
            .defaultMinSize(minWidth = 120.dp)
            .fillMaxWidth()
            .height(48.dp)
            .onSizeChanged { width = (it.width - with(density) { thumb.toPx() }).coerceAtLeast(1f) }
            .semantics {
                contentDescription = label
                progressBarRangeInfo = ProgressBarRangeInfo(value, range)
                setProgress { move(it); true }
            }
            .pointerInput(range, isMirrored) {
                detectTapGestures { spot ->
                    val inset = thumb.toPx() / 2
                    val part = ((spot.x - inset) / (size.width - inset * 2)).coerceIn(0f, 1f)
                    move(range.start + (if (isMirrored) 1 - part else part) * length)
                }
            }
            .draggable(
                rememberDraggableState { delta -> move((dragged ?: current) + (if (isMirrored) -delta else delta) / width * length) },
                Orientation.Horizontal,
                onDragStarted = { dragged = current },
                onDragStopped = { dragged = null },
            )
            .drawBehind {
                val inset = thumb.toPx() / 2
                val part = (((dragged ?: value) - range.start) / length).coerceIn(0f, 1f)
                val x = inset + width * if (isMirrored) 1 - part else part
                val middle = size.height / 2
                val thick = 5.dp.toPx()
                drawLine(Color.White.copy(alpha = 0.2f), Offset(thick / 2, middle), Offset(size.width - thick / 2, middle), thick, StrokeCap.Round)
                drawLine(Color.White, Offset(if (isMirrored) size.width - thick / 2 else thick / 2, middle), Offset(x, middle), thick, StrokeCap.Round)

                val wide = thumb.toPx() + 6.dp.toPx() * grip
                val tall = 22.dp.toPx() + 4.dp.toPx() * grip
                repeat(4) {
                    val grow = (it + 1) * 1.5.dp.toPx()
                    drawRoundRect(Color.Black.copy(alpha = 0.09f), Offset(x - wide / 2 - grow, middle - tall / 2 - grow + 1.dp.toPx()), Size(wide + grow * 2, tall + grow * 2), CornerRadius(tall / 2 + grow))
                }
                drawRoundRect(Color.White, Offset(x - wide / 2, middle - tall / 2), Size(wide, tall), CornerRadius(tall / 2))
            },
    )
}

/** Two or more choices in one capsule, with the chosen one lit white. */
@Composable
fun <T> GlassPicker(options: List<Pair<T, String>>, selected: T, onSelect: (T) -> Unit, modifier: Modifier = Modifier) {
    val tick = tick()
    val index = options.indexOfFirst { it.first == selected }
    val at by animateFloatAsState(index.coerceAtLeast(0).toFloat(), spring(dampingRatio = 0.85f, stiffness = 500f))
    val isMirrored = LocalLayoutDirection.current == LayoutDirection.Rtl
    Row(
        modifier
            .fillMaxWidth()
            .selectableGroup()
            .drawBehind {
                drawRoundRect(Color.White.copy(alpha = 0.1f), cornerRadius = CornerRadius(size.height / 2))
                drawEdge(Offset.Zero, size, 0.7f)
                if (index < 0) return@drawBehind
                val gap = 3.dp.toPx()
                val wide = (size.width - gap * 2) / options.size
                val x = gap + wide * if (isMirrored) options.size - 1 - at else at
                val tall = size.height - gap * 2
                drawRoundRect(Color.White.copy(alpha = 0.95f), Offset(x, gap), Size(wide, tall), CornerRadius(tall / 2))
            }
            .padding(3.dp),
    ) {
        options.forEach { (option, title) ->
            val isChosen = option == selected
            val color by animateColorAsState(if (isChosen) Color.Black else Color.White, tween(180))
            Box(
                Modifier
                    .weight(1f)
                    .heightIn(min = 42.dp)
                    .selectable(isChosen, remember { MutableInteractionSource() }, indication = null, role = Role.RadioButton) {
                        if (!isChosen) {
                            tick()
                            onSelect(option)
                        }
                    }
                    .padding(horizontal = 8.dp, vertical = 6.dp),
                contentAlignment = Alignment.Center,
            ) {
                Text(title, color = color, style = MaterialTheme.typography.titleSmall, textAlign = TextAlign.Center, maxLines = 2, overflow = TextOverflow.Ellipsis)
            }
        }
    }
}

/** One line of text to type in, on glass. */
@Composable
fun GlassField(value: String, onChange: (String) -> Unit, placeholder: String, modifier: Modifier = Modifier, isNumber: Boolean = false, isAddress: Boolean = false, singleLine: Boolean = true, capitalizes: Boolean = true, onDone: (() -> Unit)? = null) {
    var isFocused by remember { mutableStateOf(false) }
    val focus by animateFloatAsState(if (isFocused) 1f else 0f, tween(180))
    val style = MaterialTheme.typography.bodyLarge.copy(color = Color.White)
    val keyboard = when {
        isNumber -> KeyboardType.Number
        isAddress -> KeyboardType.Uri
        else -> KeyboardType.Text
    }
    val isPlain = isNumber || isAddress
    BasicTextField(
        value, onChange,
        modifier
            .fillMaxWidth()
            .semantics { contentDescription = placeholder }
            .onFocusChanged { isFocused = it.isFocused },
        textStyle = style,
        singleLine = singleLine,
        cursorBrush = SolidColor(Color.White),
        keyboardOptions = KeyboardOptions(
            if (isPlain || !capitalizes) KeyboardCapitalization.None else KeyboardCapitalization.Sentences, !isPlain, keyboard,
            if (onDone != null) ImeAction.Done else ImeAction.Default,
        ),
        keyboardActions = KeyboardActions(onDone = onDone?.let { done -> { done() } }),
    ) { text ->
        Box(
            Modifier
                .clip(RoundedCornerShape(20.dp))
                .drawBehind {
                    drawRect(Color.White.copy(alpha = 0.09f + 0.04f * focus))
                    val line = 1.dp.toPx()
                    drawRoundRect(
                        Brush.verticalGradient(listOf(Color.White.copy(alpha = 0.1f + 0.45f * focus), Color.White.copy(alpha = 0.22f + 0.33f * focus))),
                        Offset(line / 2, line / 2), Size(size.width - line, size.height - line), CornerRadius(20.dp.toPx() - line / 2), style = Stroke(line),
                    )
                }
                .heightIn(min = 54.dp)
                .padding(horizontal = 18.dp, vertical = 14.dp),
            contentAlignment = if (singleLine) Alignment.CenterStart else Alignment.TopStart,
        ) {
            if (value.isEmpty()) Text(placeholder, color = Color.White.copy(alpha = 0.55f), style = style, maxLines = if (singleLine) 1 else Int.MAX_VALUE, overflow = TextOverflow.Ellipsis)
            text()
        }
    }
}

/**
 * A glass sheet that rises from the bottom, or sits in the middle of a wide window. It handles back and insets.
 *
 * It can be called from anywhere, and always covers the whole window. [content] brings its own scrolling.
 * It stays on screen for a moment after it's gone from the caller, so [content] shouldn't insist on state that is cleared by then.
 */
@Composable
fun GlassSheet(title: String, onDismiss: () -> Unit, action: (@Composable () -> Unit)? = null, content: @Composable () -> Unit) {
    val sheets = LocalSheets.current
    val locals = currentCompositionLocalContext
    val sheet = remember { Sheet(locals, title, onDismiss) }
    SideEffect {
        sheet.locals = locals
        sheet.title = title
        sheet.onDismiss = onDismiss
        sheet.action = action
        sheet.content = content
    }
    DisposableEffect(sheet) {
        sheets.open += sheet
        onDispose { sheet.isLeaving = true }
    }
}
