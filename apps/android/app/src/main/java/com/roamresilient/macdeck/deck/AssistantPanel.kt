package com.roamresilient.macdeck.deck

import androidx.compose.animation.Crossfade
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.HighlightOff
import androidx.compose.material.icons.rounded.RadioButtonChecked
import androidx.compose.material.icons.rounded.RadioButtonUnchecked
import androidx.compose.material.icons.rounded.Warning
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.roamresilient.macdeck.app.LocalControls
import com.roamresilient.macdeck.app.LocalSession
import com.roamresilient.macdeck.design.Pressable
import com.roamresilient.macdeck.design.reducesMotion
import com.roamresilient.macdeck.link.AssistantStatus.Ask
import com.roamresilient.macdeck.link.AssistantStatus.Step
import com.roamresilient.macdeck.link.AssistantStatus.Task
import com.roamresilient.macdeck.stage.AskPurpose
import kotlinx.coroutines.delay

/** The task the Mac is working on: its plan, what it needs from the person, and a way to stop it. */
@Composable
fun AssistantPanel(modifier: Modifier = Modifier) {
    val session = LocalSession.current
    val current = session.assistant?.task
    // What was there stays drawn while the panel closes, but it can't be pressed.
    val task = lastKnown(current) ?: return
    val ask = task.ask
    val scroll = rememberScrollState()

    /** The request whose Allow button is ready to press. */
    var readyAsk by remember { mutableStateOf<String?>(null) }
    // Allow appears where other buttons were. A tap already on its way to one of those must not become a yes.
    LaunchedEffect(ask?.id) {
        val id = ask?.id ?: return@LaunchedEffect
        scroll.animateScrollTo(0)
        delay(800)
        readyAsk = id
    }
    val isReady = current != null && ask != null && readyAsk == ask.id
    Haptics(task)

    Column(modifier) {
        Column(Modifier.weight(1f).fillMaxWidth().fadesAtEdges(scroll).verticalScroll(scroll).padding(18.dp)) {
            Header(task)
            Unfolding(task.problem.ifEmpty { null }) { Problem(it, Modifier.padding(top = 18.dp)) }
            Unfolding(ask) { AskCard(it, isReady && it.id == ask?.id, Modifier.padding(top = 18.dp)) }
            Unfolding(if (task.isOver && (task.answer.isNotEmpty() || task.unmet.isNotEmpty())) task else null) { Outcome(it, Modifier.padding(top = 18.dp)) }
            Unfolding(task.steps.ifEmpty { null }) { Plan(it, task.isWorking, Modifier.padding(top = 18.dp)) }
        }
        Footer(task, isReady, isCurrent = current != null)
    }
}

@Composable
private fun Haptics(task: Task) {
    val session = LocalSession.current
    val haptics = LocalHapticFeedback.current
    val seen = remember { arrayOf(task.ask?.id, task.state) }
    LaunchedEffect(task.ask?.id, task.state) {
        val isAsking = task.ask != null && seen[0] != task.ask.id
        val isDone = task.state == Task.State.DONE && seen[1] != Task.State.DONE
        seen[0] = task.ask?.id
        seen[1] = task.state
        if (session.preferences.haptics && (isAsking || isDone)) haptics.performHapticFeedback(HapticFeedbackType.LongPress)
    }
}

@Composable
private fun Header(task: Task) {
    Column(
        Modifier.semantics(mergeDescendants = true) { if (!task.isWorking) liveRegion = LiveRegionMode.Polite },
        Arrangement.spacedBy(6.dp),
    ) {
        Text(task.request, color = Color.White, style = MaterialTheme.typography.titleLarge, maxLines = if (task.ask == null) 4 else 2, overflow = TextOverflow.Ellipsis)
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            if (task.isWorking || task.state == Task.State.PAUSING) Spinner()
            Crossfade(summary(task)) { Text(it, color = quiet, style = MaterialTheme.typography.bodyMedium) }
        }
    }
}

private fun summary(task: Task) = when (task.state) {
    Task.State.STARTING, Task.State.WORKING -> task.doing.ifEmpty { "Working" }
    Task.State.ASKING -> if (task.ask?.isPermission == true) "Needs your permission" else "Has a question"
    Task.State.PAUSING -> "Finishing one action, then it\u2019s yours"
    Task.State.PAUSED -> "Paused. You\u2019re in control."
    Task.State.DONE -> "Done"
    Task.State.FAILED -> "Couldn\u2019t finish"
    Task.State.STOPPED -> "Stopped. What it already did stays done."
}

@Composable
private fun Problem(text: String, modifier: Modifier) {
    Row(modifier, Arrangement.spacedBy(10.dp)) {
        FirstLineIcon(Icons.Rounded.Warning, null, Color.White)
        Text(text, color = Color.White, style = MaterialTheme.typography.bodyMedium)
    }
}

@Composable
private fun Outcome(task: Task, modifier: Modifier) {
    Column(modifier, Arrangement.spacedBy(18.dp)) {
        if (task.answer.isNotEmpty()) SelectionContainer { Text(task.answer, color = Color.White, style = MaterialTheme.typography.bodyLarge) }
        if (task.unmet.isNotEmpty()) {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text("Not done or not confirmed", color = Color.White, style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold)
                for (item in task.unmet) Text(item, color = quiet, style = MaterialTheme.typography.bodyMedium)
            }
        }
    }
}

@Composable
private fun Plan(steps: List<Step>, isWorking: Boolean, modifier: Modifier) {
    val pulses = isWorking && !reducesMotion()
    Column(modifier, Arrangement.spacedBy(12.dp)) {
        for (step in steps) key(step.id) {
            Row(Modifier.semantics(mergeDescendants = true) {}, Arrangement.spacedBy(12.dp)) {
                val ink = if (step.state == Step.State.WAITING) quiet else Color.White
                Crossfade(step.state) { state ->
                    FirstLineIcon(symbol(state), name(state), ink, if (state == Step.State.WORKING && pulses) Modifier.pulsing() else Modifier)
                }
                Text(step.title, color = ink, style = MaterialTheme.typography.bodyMedium, maxLines = 3, overflow = TextOverflow.Ellipsis)
            }
        }
    }
}

@Composable
private fun Modifier.pulsing(): Modifier {
    val light = rememberInfiniteTransition().animateFloat(1f, 0.4f, infiniteRepeatable(tween(800), RepeatMode.Reverse))
    return graphicsLayer { alpha = light.value }
}

/** Centered on the first line of the text beside it, at any text size. */
@Composable
private fun FirstLineIcon(icon: ImageVector, label: String?, color: Color, modifier: Modifier = Modifier) {
    Box(modifier.height(with(LocalDensity.current) { 20.sp.toDp() }), Alignment.Center) { Icon(icon, label, Modifier.size(20.dp), color) }
}

private fun symbol(state: Step.State) = when (state) {
    Step.State.WAITING -> Icons.Rounded.RadioButtonUnchecked
    Step.State.WORKING -> Icons.Rounded.RadioButtonChecked
    Step.State.DONE -> Icons.Rounded.CheckCircle
    Step.State.FAILED -> Icons.Rounded.HighlightOff
}

private fun name(state: Step.State) = when (state) {
    Step.State.WAITING -> "Not started"
    Step.State.WORKING -> "Working on"
    Step.State.DONE -> "Done"
    Step.State.FAILED -> "Failed"
}

/**
 * Something NOCA can't go on without. It shows all of what a yes would allow. The buttons that answer it are
 * in the footer, where a short panel can't push them out of sight.
 */
@Composable
private fun AskCard(ask: Ask, isReady: Boolean, modifier: Modifier) {
    val session = LocalSession.current
    Column(
        modifier.fillMaxWidth().background(faint, RoundedCornerShape(20.dp)).padding(16.dp),
        Arrangement.spacedBy(14.dp),
    ) {
        if (!ask.isPermission) {
            SelectionContainer { Text(ask.question, color = Color.White, style = MaterialTheme.typography.bodyLarge) }
            return@Column
        }
        for (action in ask.actions) {
            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(action.title, color = Color.White, style = MaterialTheme.typography.titleMedium)
                if (action.detail.isNotEmpty()) {
                    SelectionContainer { Text(action.detail, color = quiet, style = MaterialTheme.typography.bodySmall, fontFamily = FontFamily.Monospace) }
                }
            }
        }
        ask.lastingPermission?.let { kind ->
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                val title = "Allow $kind for this task"
                key(ask.id) {
                    Pressable({ session.decide(ask, allows = true, forWholeTask = true) }, title, Modifier.alpha(if (isReady) 1f else 0.4f), enabled = isReady) {
                        Box(
                            Modifier.fillMaxWidth().heightIn(min = 46.dp).background(faint, RoundedCornerShape(16.dp)).padding(horizontal = 14.dp, vertical = 10.dp),
                            Alignment.CenterStart,
                        ) {
                            Text(title, color = Color.White, fontWeight = FontWeight.SemiBold, style = MaterialTheme.typography.bodyMedium)
                        }
                    }
                }
                Text("It could then send, buy or delete things without asking.", color = quiet, style = MaterialTheme.typography.bodySmall)
            }
        }
    }
}

@Composable
private fun Footer(task: Task, isReady: Boolean, isCurrent: Boolean) {
    val session = LocalSession.current
    val controls = LocalControls.current
    val ask = task.ask
    val forget = {
        controls.showsAssistant = false
        session.clearTask()
    }

    Row(Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 12.dp), Arrangement.spacedBy(10.dp)) {
        @Composable
        fun Choice(title: String, isMain: Boolean = false, enabled: Boolean = true, onClick: () -> Unit) =
            PanelButton(title, Modifier.weight(1f), isMain, enabled && isCurrent, onClick)

        if (task.isOver) {
            Choice("Close", onClick = forget)
            Choice("Ask Again") { controls.composing = AskPurpose.Request }
            return@Row
        }
        Choice("Stop") { session.stopTask() }
        when {
            task.isLost -> Choice("Forget It", onClick = forget)
            // A new request gets new buttons, so a finger already down can't answer it.
            ask != null -> key(ask.id) {
                if (ask.isPermission) {
                    Choice("Don\u2019t Allow") { session.decide(ask, allows = false) }
                    Choice("Allow", isMain = true, enabled = isReady) { session.decide(ask, allows = true) }
                } else {
                    Choice("Answer", isMain = true) { controls.composing = AskPurpose.Answer(ask) }
                }
            }
            task.state == Task.State.PAUSED -> Choice("Continue") { session.resumeTask() }
            task.isWorking -> {
                Choice("Pause") { session.pauseTask() }
                Choice("Add a Note") { controls.composing = AskPurpose.Guidance }
            }
        }
    }
}

@Composable
private fun PanelButton(title: String, modifier: Modifier, isMain: Boolean, enabled: Boolean, onClick: () -> Unit) {
    Pressable(onClick, title, modifier.alpha(if (enabled) 1f else 0.4f), enabled) {
        Box(
            Modifier.fillMaxWidth().height(46.dp).background(if (isMain) Color.White else Color.White.copy(alpha = 0.12f), CircleShape).padding(horizontal = 6.dp),
            Alignment.Center,
        ) {
            // Very large text would make a short yes tower over a long no.
            val density = LocalDensity.current
            CompositionLocalProvider(LocalDensity provides Density(density.density, minOf(density.fontScale, 1.2f))) {
                Text(title, Modifier.shrinksToFit(), if (isMain) Color.Black else Color.White, fontWeight = FontWeight.SemiBold, maxLines = 1, style = MaterialTheme.typography.bodyMedium)
            }
        }
    }
}
