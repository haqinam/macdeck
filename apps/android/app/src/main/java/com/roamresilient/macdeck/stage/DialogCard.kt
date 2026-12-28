package com.roamresilient.macdeck.stage

import android.view.HapticFeedbackConstants
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.SizeTransform
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.roamresilient.macdeck.app.LocalSession
import com.roamresilient.macdeck.design.Pressable
import com.roamresilient.macdeck.design.glass
import com.roamresilient.macdeck.design.reducesMotion
import com.roamresilient.macdeck.link.MacDialog
import com.roamresilient.macdeck.link.MacSession
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** The question on the Mac's screen, with macOS's own buttons in a size made for fingers. */
@Composable
internal fun DialogCard(modifier: Modifier = Modifier) {
    val session = LocalSession.current
    val view = LocalView.current
    val scope = rememberCoroutineScope()
    /** Put aside to deal with on the Mac's screen, or already answered. */
    var hidden by remember { mutableStateOf(emptySet<String>()) }
    var readyID by remember { mutableStateOf<String?>(null) }
    val isUsable = session.phase == MacSession.Phase.Live && session.state?.paused != true
    val dialog = if (isUsable) session.dialogs.firstOrNull { it.id !in hidden } else null

    LaunchedEffect(dialog?.id) {
        val id = dialog?.id ?: return@LaunchedEffect
        if (session.preferences.haptics) view.performHapticFeedback(HapticFeedbackConstants.LONG_PRESS)
        // It appears where someone may be about to tap. That tap must not become a yes.
        delay(800)
        readyID = id
    }

    val still = reducesMotion()
    Box(modifier, contentAlignment = Alignment.Center) {
        AnimatedContent(
            targetState = dialog,
            transitionSpec = {
                val scale = if (still) 1f else 0.94f
                fadeIn(tween(350)) + scaleIn(tween(350), scale) togetherWith fadeOut(tween(200)) + scaleOut(tween(350), scale) using SizeTransform(clip = false)
            },
            contentAlignment = Alignment.Center,
            contentKey = { it?.id },
            label = "dialog",
        ) { shown ->
            if (shown == null) return@AnimatedContent Spacer(Modifier)
            Question(shown) {
                if (!shown.canAnswer) {
                    Choice("Show Me", true, Modifier.fillMaxWidth()) { hidden = hidden + shown.id }
                    return@Question
                }
                val answer = { button: MacDialog.Button ->
                    if (readyID == shown.id) {
                        hidden = hidden + shown.id
                        session.answer(shown, button)
                        // It comes back if macOS didn't take the answer.
                        scope.launch {
                            delay(4000)
                            hidden = hidden - shown.id
                        }
                    }
                }
                val isReady = readyID == shown.id
                if (shown.buttons.size == 2 && shown.buttons.all { it.title.length <= 14 }) {
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        shown.buttons.forEach { Choice(it.title, isReady, Modifier.weight(1f)) { answer(it) } }
                    }
                } else {
                    shown.buttons.forEach { Choice(it.title, isReady, Modifier.fillMaxWidth()) { answer(it) } }
                }
            }
        }
    }
}

@Composable
private fun Question(dialog: MacDialog, choices: @Composable () -> Unit) {
    Column(
        Modifier
            .padding(horizontal = 16.dp, vertical = 8.dp)
            .widthIn(max = 360.dp)
            .glass(RoundedCornerShape(30.dp))
            .verticalScroll(rememberScrollState())
            .padding(20.dp)
            .semantics { liveRegion = LiveRegionMode.Assertive },
        verticalArrangement = Arrangement.spacedBy(10.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text(dialog.title, Modifier.semantics { heading() }, textAlign = TextAlign.Center, style = MaterialTheme.typography.titleMedium)
        val detail = if (dialog.canAnswer) dialog.detail else "Answer this one on your Mac's screen."
        if (detail.isNotEmpty()) {
            Text(detail, color = Color.White.copy(alpha = 0.7f), textAlign = TextAlign.Center, style = MaterialTheme.typography.bodyMedium)
        }
        choices()
    }
}

@Composable
private fun Choice(title: String, isReady: Boolean, modifier: Modifier, onClick: () -> Unit) {
    Pressable(onClick, title, modifier, haptic = true) {
        Box(
            Modifier.fillMaxWidth().heightIn(min = 46.dp)
                .background(Color.White.copy(alpha = if (isReady) 0.16f else 0.08f), CircleShape).padding(horizontal = 10.dp, vertical = 8.dp),
            contentAlignment = Alignment.Center,
        ) {
            Text(
                title, color = Color.White.copy(alpha = if (isReady) 1f else 0.5f), textAlign = TextAlign.Center,
                style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.SemiBold,
            )
        }
    }
}
