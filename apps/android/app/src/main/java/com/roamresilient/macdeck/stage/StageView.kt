package com.roamresilient.macdeck.stage

import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.net.Uri
import android.os.Build
import android.view.HapticFeedbackConstants
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.SizeTransform
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.VectorConverter
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.absolutePadding
import androidx.compose.foundation.layout.displayCutout
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.imeAnimationTarget
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.systemBars
import androidx.compose.foundation.layout.union
import androidx.compose.foundation.systemGestureExclusion
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.State
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.dp
import com.roamresilient.macdeck.app.LocalControls
import com.roamresilient.macdeck.app.LocalSession
import com.roamresilient.macdeck.app.SettingsSheet
import com.roamresilient.macdeck.deck.AskSheet
import com.roamresilient.macdeck.deck.CommandsSheet
import com.roamresilient.macdeck.deck.DeckView
import com.roamresilient.macdeck.deck.FilesSheet
import com.roamresilient.macdeck.deck.FloatingControls
import com.roamresilient.macdeck.deck.RepliesSheet
import com.roamresilient.macdeck.design.Ambience
import com.roamresilient.macdeck.design.LightLine
import com.roamresilient.macdeck.design.ProvideLight
import com.roamresilient.macdeck.design.dawn
import com.roamresilient.macdeck.design.reducesMotion
import com.roamresilient.macdeck.design.stageMotion
import com.roamresilient.macdeck.input.KeyCapture
import com.roamresilient.macdeck.input.TouchPad
import com.roamresilient.macdeck.stage.StageControls.Tool
import com.roamresilient.macdeck.stage.StagePlan.Keyboard
import com.roamresilient.macdeck.stage.StagePlan.Style

/**
 * The Mac's screen and its controls, arranged for however the device is being held.
 *
 * [isShut] is whether the trial is over, or hasn't started. The Mac can be seen but not used.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun StageView(isShut: Boolean = false) {
    val view = LocalView.current
    val session = LocalSession.current
    val controls = LocalControls.current
    val configuration = LocalConfiguration.current
    val fold = activeFold()
    val hinge = rememberHingeLight(isPartlyOpen = fold != null)

    val system = WindowInsets.systemBars.union(WindowInsets.displayCutout).inDp()
    // Where the keyboard is going, so the stage moves there once instead of chasing it.
    val keyboard = WindowInsets.imeAnimationTarget.inDp()
    val density = LocalDensity.current.density
    val cameras = remember(view, system, configuration, density) {
        view.rootWindowInsets?.displayCutout?.boundingRects.orEmpty()
            .map { Rect(it.left / density, it.top / density, it.right / density, it.bottom / density) }
    }
    val isBusy = isShut || controls.showsPanel || controls.showsSettings || controls.composing != null || controls.tool != null

    Stage(
        window = StageWindow(
            insets = system,
            keyboardHeight = keyboard.bottom,
            fold = fold,
            cameras = cameras,
            hasKeyboard = configuration.keyboard == Configuration.KEYBOARD_QWERTY &&
                configuration.hardKeyboardHidden != Configuration.HARDKEYBOARDHIDDEN_YES,
        ),
        lift = { hinge.lift },
        isShut = isShut,
        // The pointer has to reach every edge without going back or home. With something open, back closes it.
        modifier = if (isBusy) Modifier else Modifier.systemGestureExclusion(),
        onSettle = {
            if (session.preferences.haptics) {
                view.performHapticFeedback(if (Build.VERSION.SDK_INT >= 30) HapticFeedbackConstants.CONFIRM else HapticFeedbackConstants.CONTEXT_CLICK)
            }
        },
        openTailscale = { openTailscale(view.context) },
    )
}

private fun openTailscale(context: Context) {
    val app = context.packageManager.getLaunchIntentForPackage(TAILSCALE)
    val store = Intent(Intent.ACTION_VIEW, Uri.parse("https://play.google.com/store/apps/details?id=$TAILSCALE"))
    runCatching { context.startActivity(app ?: store) }
}

private const val TAILSCALE = "com.tailscale.ipn"

/** What the stage has to work around. All sizes are in dp. */
data class StageWindow(
    /** What the system covers, without the keyboard. */
    val insets: StagePlan.Insets = StagePlan.Insets(),
    val keyboardHeight: Float = 0f,
    val fold: Rect? = null,
    val cameras: List<Rect> = emptyList(),
    /** Whether a real keyboard is attached. */
    val hasKeyboard: Boolean = false,
)

@Composable
internal fun Stage(
    window: StageWindow,
    modifier: Modifier = Modifier,
    lift: () -> Float = { 1f },
    isShut: Boolean = false,
    onSettle: () -> Unit = {},
    openTailscale: () -> Unit = {},
) {
    val session = LocalSession.current
    val controls = LocalControls.current
    // Until the Mac sends its colors, the light is the app icon's.
    val glow = session.glow.takeUnless { colors -> colors.all { it == Color.Black } } ?: dawn

    val ask = session.assistant?.task?.ask?.id
    LaunchedEffect(ask) {
        // It can't go on without an answer, so it doesn't wait to be found.
        if (ask != null && !isShut) controls.showsAssistant = true
    }
    LaunchedEffect(isShut) {
        if (!isShut) return@LaunchedEffect
        controls.closeAll()
        session.playsSound = false
    }
    val hasTask = session.assistant?.task != null
    LaunchedEffect(hasTask) { if (!hasTask) controls.showsAssistant = false }
    var focusesSeen by remember { mutableStateOf(session.textFocusCount) }
    LaunchedEffect(session.textFocusCount) {
        if (session.textFocusCount == focusesSeen) return@LaunchedEffect
        focusesSeen = session.textFocusCount
        // With a real keyboard attached, one on screen would only be in the way.
        if (!isShut && session.preferences.raisesKeyboard && !window.hasKeyboard) controls.typing = true
    }
    BackHandler(!isShut && (controls.typing || controls.showsPanel)) {
        controls.typing = false
        controls.showsDeck = false
        controls.showsAssistant = false
    }

    ProvideLight(glow) {
        BoxWithConstraints(modifier.fillMaxSize().background(Color.Black)) {
            val size = Size(maxWidth.value, maxHeight.value)
            val fold = window.fold?.takeIf { it.divides(size) }
            val fitsMacKeyboard = StagePlan.fitsMacKeyboard(size.width, size.height, fold)
            val keyboard = if (!controls.typing) Keyboard.NONE else if (fitsMacKeyboard) Keyboard.MAC else Keyboard.SYSTEM
            val insets = window.insets.clearing(window.cameras, size.width)
                .let { if (keyboard == Keyboard.SYSTEM) it.copy(bottom = maxOf(it.bottom, window.keyboardHeight)) else it }
            val picture = session.pictureSize
            val plan = StagePlan.filling(
                size.width, size.height, insets, window.cameras, fold,
                pictureAspect = picture.width.toFloat() / maxOf(picture.height, 1), keyboard = keyboard,
            )

            Layers(plan, size, insets, plan.deckInsets(insets, window.cameras), keyboard, glow, lift, isShut, openTailscale)

            var settled by remember { mutableStateOf(plan.style) }
            val settle by rememberUpdatedState(onSettle)
            LaunchedEffect(plan.style) {
                // The click of a lid settling into place.
                if (plan.style != settled && (plan.style == Style.LAPTOP || plan.style == Style.BOOK)) settle()
                settled = plan.style
            }
        }

        if (controls.showsSettings) SettingsSheet(onDismiss = { controls.showsSettings = false })
        controls.composing?.let { AskSheet(it, onDismiss = { controls.composing = null }) }
        when (controls.tool) {
            Tool.FILES -> FilesSheet(onDismiss = { controls.tool = null })
            Tool.COMMANDS -> CommandsSheet(onDismiss = { controls.tool = null })
            Tool.REPLIES -> RepliesSheet(onDismiss = { controls.tool = null })
            null -> Unit
        }
    }
}

@Composable
private fun Layers(
    plan: StagePlan, size: Size, insets: StagePlan.Insets, deckInsets: StagePlan.Insets, keyboard: Keyboard,
    glow: List<Color>, lift: () -> Float, isShut: Boolean, openTailscale: () -> Unit,
) {
    val session = LocalSession.current
    val controls = LocalControls.current
    val reduceMotion = reducesMotion()
    val settledScreen by animatedRect(plan.screen, size)
    val unfolding = LocalUnfolding.current
    val screen = { settledScreen.rising(unfolding.openness, size) }
    val shade by animateFloatAsState(1 - lift(), tween(300), label = "hinge")

    val horizon = when (plan.style) {
        Style.IMMERSIVE -> 0.5f
        Style.BOOK -> 0f
        Style.LAPTOP, Style.STACKED -> plan.screen.bottom / maxOf(size.height, 1f)
    }
    Ambience(glow, horizon, Modifier.fillMaxSize().graphicsLayer { alpha = 1 - shade }, isSideways = plan.style == Style.BOOK)

    Box(Modifier.placed(screen)) {
        MacScreen(session, controls.screen, Modifier.fillMaxSize(), fillsWidth = keyboard == Keyboard.SYSTEM)
        TouchPad(session, controls.screen, Modifier.fillMaxSize(), coversPicture = true)
        Box(Modifier.fillMaxSize().drawBehind { if (shade > 0) drawRect(Color.Black, alpha = 0.92f * shade) })
    }

    // Under the controls, so Settings can be reached while the Mac can't.
    ConnectionCard(openTailscale, Modifier.placed(screen))
    if (!isShut) DialogCard(Modifier.placed(screen))

    val lightAlpha by animateFloatAsState(if (plan.style == Style.IMMERSIVE) 0f else 1f, stageMotion(reduceMotion), label = "light")
    // A line that turns between lying and standing would swell into a blob on the way, so a new one lights up instead.
    key(plan.light.height > plan.light.width) {
        val light by animatedRect(plan.light, size)
        val arrival = remember { Animatable(0f) }
        LaunchedEffect(Unit) { arrival.animateTo(1f, stageMotion(reduceMotion)) }
        LightLine(Modifier.placed { light }.graphicsLayer { alpha = lightAlpha * arrival.value })
    }

    // The one that is leaving keeps the plan it had.
    AnimatedContent(
        targetState = Surface(plan, size, keyboard, insets, deckInsets),
        modifier = Modifier.fillMaxSize(),
        transitionSpec = { fadeIn(stageMotion(reduceMotion)) togetherWith fadeOut(stageMotion(reduceMotion)) using SizeTransform(clip = false) },
        label = "surface",
        // Going to or from the book posture, a new deck lights up in its place. Sliding there, it would cross the picture.
        contentKey = { if (it.plan.style == Style.LAPTOP) Style.STACKED else it.plan.style },
    ) { surface ->
        Box(Modifier.fillMaxSize()) {
            if (surface.plan.style == Style.IMMERSIVE) {
                FloatingControls(
                    Modifier.fillMaxSize()
                        .absolutePadding(surface.insets.left.dp, surface.insets.top.dp, surface.insets.right.dp, surface.insets.bottom.dp)
                        .padding(12.dp),
                )
            } else {
                // The deck takes its new size at once and slides, so its keys aren't laid out again on every frame.
                // It goes by the window it was planned for: opened fast, the cover's deck comes back before it has left,
                // and would slide in from its place on the cover.
                val deck by animatedRect(surface.plan.deck, surface.window)
                val end = surface.plan.deck
                DeckView(
                    surface.plan, surface.keyboard, lift(), surface.deckInsets,
                    Modifier.placed { Rect(deck.left, deck.top, deck.left + end.width, deck.top + end.height) },
                )
            }
        }
    }

    if (!isShut) {
        KeyCapture(session, showsKeyboard = keyboard == Keyboard.SYSTEM, onHidden = { controls.typing = false }, Modifier.size(1.dp))
    }

    NoticeView(Modifier.placed { Rect(settledScreen.left, insets.top + 14, settledScreen.right, size.height) })
}

private data class Surface(val plan: StagePlan, val window: Size, val keyboard: Keyboard, val insets: StagePlan.Insets, val deckInsets: StagePlan.Insets)

/** A freeform window can be dragged until the fold leaves only a sliver on one side, which isn't worth dividing at. */
private fun Rect.divides(size: Size): Boolean =
    if (width > height) minOf(top, size.height - bottom) >= 120 else minOf(left, size.width - right) >= 120

/** Moves to each new place, but starts out right when the window itself changes, as Android animates that. */
@Composable
private fun animatedRect(target: Rect, window: Size): State<Rect> {
    val rect = remember(window) { Animatable(target, Rect.VectorConverter) }
    val motion = stageMotion<Rect>(reducesMotion())
    LaunchedEffect(rect, target) { rect.animateTo(target, motion) }
    return rect.asState()
}

/** Puts something at a place in the stage, in dp. Its edges land on whole pixels, so neighbors meet without a seam. */
private fun Modifier.placed(rect: () -> Rect) = layout { measurable, _ ->
    val place = rect()
    val left = place.left.dp.roundToPx()
    val top = place.top.dp.roundToPx()
    val placeable = measurable.measure(
        Constraints.fixed(maxOf(place.right.dp.roundToPx() - left, 0), maxOf(place.bottom.dp.roundToPx() - top, 0)),
    )
    layout(placeable.width, placeable.height) { placeable.place(left, top) }
}

@Composable
private fun WindowInsets.inDp(): StagePlan.Insets {
    val density = LocalDensity.current
    val direction = LocalLayoutDirection.current
    return StagePlan.Insets(
        getLeft(density, direction) / density.density, getTop(density) / density.density,
        getRight(density, direction) / density.density, getBottom(density) / density.density,
    )
}
