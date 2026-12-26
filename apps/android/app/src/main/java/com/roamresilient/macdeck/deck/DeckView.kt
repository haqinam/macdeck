package com.roamresilient.macdeck.deck

import android.content.Context
import android.view.accessibility.AccessibilityManager
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.ExperimentalAnimationApi
import androidx.compose.animation.SizeTransform
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.expandHorizontally
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.shrinkHorizontally
import androidx.compose.animation.shrinkVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.State
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalAccessibilityManager
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.dp
import com.roamresilient.macdeck.app.LocalControls
import com.roamresilient.macdeck.app.LocalSession
import com.roamresilient.macdeck.design.Glass
import com.roamresilient.macdeck.design.LightLine
import com.roamresilient.macdeck.design.Pressable
import com.roamresilient.macdeck.design.glass
import com.roamresilient.macdeck.design.reducesMotion
import com.roamresilient.macdeck.design.stageMotion
import com.roamresilient.macdeck.input.TouchPad
import com.roamresilient.macdeck.link.MacSession
import com.roamresilient.macdeck.stage.StageControls
import com.roamresilient.macdeck.stage.StagePlan
import kotlinx.coroutines.delay
import kotlin.math.roundToInt

private val paneShape = RoundedCornerShape(28.dp)
private val floatingShape = RoundedCornerShape(34.dp)

/** The surface below the fold: a glass trackpad, with a keyboard or controls when they're wanted. */
@Composable
fun DeckView(plan: StagePlan, keyboard: StagePlan.Keyboard, legendLight: Float, insets: StagePlan.Insets, modifier: Modifier = Modifier) {
    val reduceMotion = reducesMotion()
    val isBook = plan.style == StagePlan.Style.BOOK
    val top = if (isBook) insets.top + 12 else 6f
    val bottom = if (keyboard == StagePlan.Keyboard.SYSTEM) 4f else maxOf(insets.bottom, 10f)
    /** The height left under the strip. */
    val space = plan.deck.height - top - bottom - CREASE_HEIGHT.value - StagePlan.GAP
    val showsKeys = keyboard == StagePlan.Keyboard.MAC
    val keysHeight = lastKnown(if (showsKeys) StagePlan.keyboardHeight(space).coerceAtLeast(0f) else null) ?: 0f
    val padHeight = if (showsKeys) space - keysHeight - StagePlan.GAP else space

    Column(
        modifier.fillMaxSize().padding(
            start = if (isBook) 4.dp else maxOf(insets.left, 10f).dp,
            top = top.dp,
            end = maxOf(insets.right, 10f).dp,
            bottom = bottom.dp,
        )
    ) {
        Crease(Modifier.fillMaxWidth().height(CREASE_HEIGHT).glass(CircleShape), isCompact = plan.deck.width < 500)
        AnimatedVisibility(
            showsKeys,
            enter = unfold(reduceMotion) + expandVertically(stageMotion(reduceMotion), clip = false),
            exit = foldAway(reduceMotion) + shrinkVertically(stageMotion(reduceMotion), clip = false),
        ) {
            MacKeyboard(legendLight, Modifier.fillMaxWidth().padding(top = StagePlan.GAP.dp).height(keysHeight.dp))
        }
        if (padHeight >= StagePlan.SHORTEST_PAD) {
            Surface(isWide = plan.deck.width >= 640, minOf(plan.deck.width * 0.48f, 400f), Modifier.weight(1f).fillMaxWidth().padding(top = StagePlan.GAP.dp))
        }
    }
}

/** Wide enough, the trackpad stays beside the panel. Otherwise they take turns. */
@Composable
private fun Surface(isWide: Boolean, panelWidth: Float, modifier: Modifier) {
    val controls = LocalControls.current
    val reduceMotion = reducesMotion()
    val enter = unfold(reduceMotion)
    val exit = foldAway(reduceMotion)
    if (isWide) {
        Row(modifier) {
            Pad(Modifier.weight(1f).fillMaxHeight())
            AnimatedVisibility(
                controls.showsPanel,
                enter = enter + expandHorizontally(stageMotion(reduceMotion), Alignment.Start, clip = false),
                exit = exit + shrinkHorizontally(stageMotion(reduceMotion), Alignment.Start, clip = false),
            ) {
                PanelContent(Modifier.padding(start = StagePlan.GAP.dp).width(panelWidth.dp).fillMaxHeight().glass(paneShape))
            }
        }
    } else {
        Box(modifier) {
            AnimatedVisibility(!controls.showsPanel, enter = fadeIn(stageMotion(reduceMotion)), exit = fadeOut(stageMotion(reduceMotion))) {
                Pad(Modifier.fillMaxSize())
            }
            AnimatedVisibility(controls.showsPanel, enter = enter, exit = exit) {
                PanelContent(Modifier.fillMaxSize().glass(paneShape))
            }
        }
    }
}

/** Clear glass lets the Mac's light through, so the pad looks lit by the screen above it. */
@Composable
private fun Pad(modifier: Modifier) {
    TouchPad(LocalSession.current, LocalControls.current.screen, modifier.glass(paneShape, Glass.CLEAR))
}

/** Things open out of the strip, by the buttons that ask for them. */
private fun unfold(reduceMotion: Boolean, scale: Float = 0.92f, origin: TransformOrigin = TransformOrigin(1f, 0f)) =
    fadeIn(stageMotion(reduceMotion)) + scaleIn(stageMotion(reduceMotion), if (reduceMotion) 1f else scale, origin)

private fun foldAway(reduceMotion: Boolean, scale: Float = 0.92f, origin: TransformOrigin = TransformOrigin(1f, 0f)) =
    fadeOut(stageMotion(reduceMotion)) + scaleOut(stageMotion(reduceMotion), if (reduceMotion) 1f else scale, origin)

/** The Mac's controls, or the task it's working on. */
@OptIn(ExperimentalAnimationApi::class)
@Composable
private fun PanelContent(modifier: Modifier) {
    val controls = LocalControls.current
    val reduceMotion = reducesMotion()
    // While the panel closes, it keeps showing what it had.
    val showsAssistant = lastKnown(if (controls.showsPanel) controls.showsAssistant else null) ?: false
    AnimatedContent(
        showsAssistant, modifier,
        transitionSpec = {
            fadeIn(stageMotion(reduceMotion)) togetherWith fadeOut(stageMotion(reduceMotion)) using SizeTransform(clip = false) { _, _ -> stageMotion(reduceMotion) }
        },
        contentAlignment = Alignment.BottomCenter,
    ) { if (it) AssistantPanel(Modifier.fillMaxSize()) else ControlPanel(Modifier.fillMaxWidth()) }
}

/** Controls over a full-screen picture. They shrink to a sliver of glass when left alone. */
@Composable
fun FloatingControls(modifier: Modifier = Modifier) {
    val session = LocalSession.current
    val controls = LocalControls.current
    val reduceMotion = reducesMotion()
    var isOpen by remember { mutableStateOf(true) }
    var uses by remember { mutableStateOf(0) }
    // They also wait while there's no picture to get out of the way of.
    val staysOpen = controls.showsPanel || session.activeModifiers.isNotEmpty() || session.phase != MacSession.Phase.Live || exploresByTouch()
    // Android lets people ask for more time to act.
    val patience = LocalAccessibilityManager.current?.calculateRecommendedTimeoutMillis(4000, containsControls = true) ?: 4000

    LaunchedEffect(uses, staysOpen, isOpen) {
        if (staysOpen) isOpen = true
        if (!isOpen || staysOpen) return@LaunchedEffect
        delay(patience)
        isOpen = false
    }

    Box(modifier.fillMaxSize()) {
        AnimatedVisibility(
            controls.showsPanel,
            Modifier.align(Alignment.BottomEnd).padding(bottom = 62.dp),
            enter = unfold(reduceMotion, 0.9f, TransformOrigin(1f, 1f)),
            exit = foldAway(reduceMotion, 0.9f, TransformOrigin(1f, 1f)),
        ) {
            // Over the picture itself, with no blur to help, words need more smoke behind them.
            PanelContent(Modifier.widthIn(max = 400.dp).heightIn(max = 520.dp).glass(floatingShape).background(Color.Black.copy(alpha = 0.5f)))
        }
        Strip(
            isOpen,
            onWake = { isOpen = true },
            Modifier.align(Alignment.BottomCenter).widthIn(max = 440.dp).fillMaxWidth().pointerInput(Unit) {
                awaitPointerEventScope {
                    while (true) {
                        awaitPointerEvent(PointerEventPass.Initial)
                        uses++
                    }
                }
            },
        )
    }
}

/** One piece of glass that pours itself into a sliver and back. */
@Composable
private fun Strip(isOpen: Boolean, onWake: () -> Unit, modifier: Modifier) {
    val reduceMotion = reducesMotion()
    val target = if (isOpen) 1f else 0f
    // The height lags the width a little, which is what makes it look like a liquid.
    val width = animateFloatAsState(target, if (reduceMotion) tween(200) else spring(0.8f, 195f, 0.001f))
    val height = animateFloatAsState(target, if (reduceMotion) tween(200) else spring(0.72f, 150f, 0.001f))
    val showsKeys by remember(isOpen) { derivedStateOf { isOpen || keysLight(width) > 0 } }

    BoxWithConstraints(modifier.height(CREASE_HEIGHT), Alignment.Center) {
        Box(
            Modifier.layout { measurable, constraints ->
                val w = between(96.dp.toPx(), constraints.maxWidth.toFloat(), width.value)
                val h = between(22.dp.toPx(), constraints.maxHeight.toFloat(), height.value)
                val glass = measurable.measure(Constraints.fixed(w.roundToInt(), h.roundToInt()))
                layout(constraints.maxWidth, constraints.maxHeight) {
                    glass.place((constraints.maxWidth - glass.width) / 2, (constraints.maxHeight - glass.height) / 2)
                }
            }.glass(CircleShape),
            Alignment.Center,
        ) {
            LightLine(Modifier.size(64.dp, 2.dp).graphicsLayer { alpha = (1 - width.value * 2.5f).coerceIn(0f, 1f) }.clearAndSetSemantics {})
            if (showsKeys) {
                // The keys keep their places while the glass closes over them.
                Crease(
                    Modifier.requiredSize(this@BoxWithConstraints.maxWidth, CREASE_HEIGHT).graphicsLayer {
                        alpha = keysLight(width)
                        scaleX = between(0.8f, 1f, width.value)
                        scaleY = scaleX
                    }
                )
            }
        }
        // Small to look at, but a full-sized target.
        if (!isOpen) Pressable(onWake, "Show controls", Modifier.size(140.dp, 48.dp)) { Spacer(Modifier.fillMaxSize()) }
    }
}

private fun keysLight(openness: State<Float>) = ((openness.value - 0.45f) / 0.55f).coerceIn(0f, 1f)

private fun between(start: Float, end: Float, fraction: Float) = start + (end - start) * fraction

/** With TalkBack, a strip that hides itself could never be found. */
@Composable
private fun exploresByTouch(): Boolean {
    val context = LocalContext.current
    val manager = remember(context) { context.getSystemService(Context.ACCESSIBILITY_SERVICE) as? AccessibilityManager }
    var explores by remember(manager) { mutableStateOf(manager?.isTouchExplorationEnabled == true) }
    DisposableEffect(manager) {
        val listener = AccessibilityManager.TouchExplorationStateChangeListener { explores = it }
        manager?.addTouchExplorationStateChangeListener(listener)
        onDispose { manager?.removeTouchExplorationStateChangeListener(listener) }
    }
    return explores
}
