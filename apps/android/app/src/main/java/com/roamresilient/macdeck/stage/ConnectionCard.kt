package com.roamresilient.macdeck.stage

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.SizeTransform
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.PauseCircleOutline
import androidx.compose.material.icons.rounded.Security
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import com.roamresilient.macdeck.app.LocalSession
import com.roamresilient.macdeck.design.Pressable
import com.roamresilient.macdeck.design.glass
import com.roamresilient.macdeck.design.reducesMotion
import com.roamresilient.macdeck.link.MacSession
import com.roamresilient.macdeck.link.MacState
import kotlinx.coroutines.delay

/** What stands between the person and their Mac. */
private sealed interface Trouble {
    data object None : Trouble
    data class Connecting(val text: String) : Trouble
    data class Unreachable(val name: String, val hasLeft: Boolean) : Trouble
    data class Message(val title: String, val detail: String, val icon: ImageVector) : Trouble
}

private fun trouble(session: MacSession, isTakingLong: Boolean): Trouble {
    val state = session.state
    val name = session.mac?.name ?: "your Mac"
    return when {
        session.phase != MacSession.Phase.Live && isTakingLong -> Trouble.Unreachable(name, session.hasLeft)
        session.phase != MacSession.Phase.Live -> Trouble.Connecting(if (state == null) "Connecting to $name" else "Reconnecting")
        state == null -> Trouble.None
        !state.permissions.screenRecording || !state.permissions.accessibility -> Trouble.Message(
            "Your Mac needs one more step",
            "On your Mac, open System Settings, then Privacy & Security, and turn on ${state.permissions.missing} for MacDeck.",
            Icons.Rounded.Security,
        )
        state.paused -> Trouble.Message(
            "Paused on your Mac", "Click MacDeck in your Mac's menu bar to resume.", Icons.Rounded.PauseCircleOutline,
        )
        else -> Trouble.None
    }
}

private val MacState.Permissions.missing: String
    get() = listOfNotNull("Screen Recording".takeUnless { screenRecording }, "Accessibility".takeUnless { accessibility }).joinToString(" and ")

/** Covers the picture while the Mac can't be reached, and says what to do about it. */
@Composable
internal fun ConnectionCard(openTailscale: () -> Unit, modifier: Modifier = Modifier) {
    val session = LocalSession.current
    val isWaiting = session.phase != MacSession.Phase.Live
    var isTakingLong by remember { mutableStateOf(false) }
    LaunchedEffect(isWaiting) {
        isTakingLong = false
        if (!isWaiting) return@LaunchedEffect
        delay(6000)
        isTakingLong = true
    }

    val density = LocalDensity.current
    // The card has to fit in half a phone.
    CompositionLocalProvider(LocalDensity provides Density(density.density, minOf(density.fontScale, 1.6f))) {
        Box(modifier, contentAlignment = Alignment.Center) {
            AnimatedVisibility(isWaiting, enter = fadeIn(tween(350)), exit = fadeOut(tween(350))) {
                // It takes the touches too, so nobody works a picture that has stopped.
                Box(Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.6f)).pointerInput(Unit) {})
            }
            AnimatedContent(
                targetState = trouble(session, isTakingLong),
                transitionSpec = {
                    fadeIn(tween(350)) + scaleIn(tween(350), 0.94f) togetherWith fadeOut(tween(200)) + scaleOut(tween(350), 0.94f) using SizeTransform(clip = false)
                },
                contentAlignment = Alignment.Center,
                label = "trouble",
                contentKey = { it::class },
            ) { trouble ->
                when (trouble) {
                    Trouble.None -> Spacer(Modifier)
                    is Trouble.Connecting -> Row(
                        Modifier.padding(16.dp).glass(CircleShape).padding(horizontal = 20.dp, vertical = 14.dp)
                            .semantics { liveRegion = LiveRegionMode.Polite },
                        horizontalArrangement = Arrangement.spacedBy(12.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Spinner(Modifier.size(20.dp))
                        Text(trouble.text, style = MaterialTheme.typography.titleSmall)
                    }
                    is Trouble.Unreachable -> Card(
                        if (trouble.hasLeft) "${trouble.name} is restarting or off" else "Can't reach ${trouble.name}",
                        if (trouble.hasLeft) "After a restart, someone has to log in on the Mac. Then MacDeck reconnects by itself."
                        else "It may be asleep, waiting for its password after a restart, or Tailscale may be off here or on the Mac. MacDeck keeps trying.",
                    ) {
                        Actions(openTailscale, tryNow = session::retryNow)
                    }
                    is Trouble.Message -> Card(trouble.title, trouble.detail, trouble.icon)
                }
            }
        }
    }
}

@Composable
private fun Card(title: String, detail: String, icon: ImageVector? = null, actions: (@Composable () -> Unit)? = null) {
    Column(
        Modifier
            .padding(horizontal = 16.dp, vertical = 8.dp)
            .widthIn(max = 330.dp)
            .glass(RoundedCornerShape(30.dp))
            .verticalScroll(rememberScrollState())
            .padding(20.dp)
            .semantics { liveRegion = LiveRegionMode.Polite },
        verticalArrangement = Arrangement.spacedBy(8.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        if (icon != null) Icon(icon, contentDescription = null, Modifier.size(26.dp), tint = Color.White)
        Text(title, Modifier.semantics { heading() }, textAlign = TextAlign.Center, style = MaterialTheme.typography.titleMedium)
        Text(detail, color = Color.White.copy(alpha = 0.7f), textAlign = TextAlign.Center, style = MaterialTheme.typography.bodyMedium)
        actions?.invoke()
    }
}

@Composable
private fun Actions(openTailscale: () -> Unit, tryNow: () -> Unit) {
    if (LocalDensity.current.fontScale > 1.2f) {
        Column(Modifier.padding(top = 6.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            CardButton("Open Tailscale", openTailscale, Modifier.fillMaxWidth())
            CardButton("Try Now", tryNow, Modifier.fillMaxWidth())
        }
    } else {
        Row(Modifier.padding(top = 6.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            CardButton("Open Tailscale", openTailscale, Modifier.weight(1.45f))
            CardButton("Try Now", tryNow, Modifier.weight(1f))
        }
    }
}

/** A plain button, because the card is already glass. */
@Composable
private fun CardButton(title: String, onClick: () -> Unit, modifier: Modifier) {
    Pressable(onClick, title, modifier, haptic = true) {
        Box(
            Modifier.fillMaxWidth().heightIn(min = 46.dp).background(Color.White.copy(alpha = 0.16f), CircleShape).padding(horizontal = 10.dp, vertical = 8.dp),
            contentAlignment = Alignment.Center,
        ) {
            Text(title, textAlign = TextAlign.Center, style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.SemiBold)
        }
    }
}

@Composable
private fun Spinner(modifier: Modifier) {
    val turn = rememberInfiniteTransition(label = "spinner").animateFloat(0f, 8f, infiniteRepeatable(tween(900, easing = LinearEasing)), label = "turn")
    Spacer(modifier.drawBehind {
        val radius = size.minDimension / 2
        val width = radius * 0.2f
        repeat(8) { spoke ->
            // The newest spoke is the brightest, and the rest fade behind it.
            val age = (turn.value.toInt() - spoke + 8) % 8
            rotate(spoke * 45f) {
                drawLine(
                    Color.White.copy(alpha = 0.9f - age * 0.1f), Offset(center.x, center.y - radius * 0.5f),
                    Offset(center.x, center.y - radius + width / 2), width, StrokeCap.Round,
                )
            }
        }
    })
}

/** A short line from the Mac, such as "Copied from your Mac". */
@Composable
internal fun NoticeView(modifier: Modifier = Modifier) {
    val notice = LocalSession.current.notice
    val reduceMotion = reducesMotion()
    Box(modifier, contentAlignment = Alignment.TopCenter) {
        AnimatedContent(
            targetState = notice,
            transitionSpec = {
                val moves = spring<IntOffset>(stiffness = 250f, dampingRatio = 0.9f)
                val arrives = if (reduceMotion) fadeIn(tween(200)) else fadeIn(tween(250)) + slideInVertically(moves) { -it }
                val leaves = if (reduceMotion) fadeOut(tween(200)) else fadeOut(tween(250)) + slideOutVertically(moves) { -it }
                arrives togetherWith leaves using SizeTransform(clip = false)
            },
            contentAlignment = Alignment.TopCenter,
            label = "notice",
            contentKey = { it != null },
        ) { text ->
            if (text == null) return@AnimatedContent
            Text(
                text,
                Modifier.padding(horizontal = 16.dp).widthIn(max = 420.dp).glass(CircleShape).padding(horizontal = 18.dp, vertical = 11.dp)
                    .semantics { liveRegion = LiveRegionMode.Polite },
                textAlign = TextAlign.Center,
                style = MaterialTheme.typography.titleSmall,
            )
        }
    }
}
