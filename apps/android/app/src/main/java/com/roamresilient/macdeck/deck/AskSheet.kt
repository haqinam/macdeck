package com.roamresilient.macdeck.deck

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.ArrowUpward
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.roamresilient.macdeck.app.LocalControls
import com.roamresilient.macdeck.app.LocalSession
import com.roamresilient.macdeck.design.GlassButton
import com.roamresilient.macdeck.design.GlassField
import com.roamresilient.macdeck.design.GlassSheet
import com.roamresilient.macdeck.design.Pressable
import com.roamresilient.macdeck.link.AssistantStatus.Place
import com.roamresilient.macdeck.link.MacSession
import com.roamresilient.macdeck.stage.AskPurpose

internal const val ASSISTANT_GUIDE = "https://github.com/haqinam/macdeck/blob/main/docs/ASK_YOUR_MAC.md"

/** Where a task, a note or an answer is written. The keyboard's microphone works here too. */
@Composable
fun AskSheet(purpose: AskPurpose, onDismiss: () -> Unit) {
    val session = LocalSession.current
    val controls = LocalControls.current
    var text by rememberSaveable { mutableStateOf("") }
    var placeId by rememberSaveable { mutableStateOf<String?>(null) }
    val places = session.assistant?.places.orEmpty()
    val place = places.firstOrNull { it.id == placeId } ?: places.firstOrNull()
    val isReady = purpose != AskPurpose.Request || place != null
    val trimmed = text.trim()

    fun send() {
        when (purpose) {
            AskPurpose.Request -> {
                session.startTask(trimmed, place)
                controls.showsAssistant = true
            }
            AskPurpose.Guidance -> session.guideTask(trimmed)
            is AskPurpose.Answer -> session.answer(purpose.ask, trimmed)
        }
        onDismiss()
    }

    val title = when (purpose) {
        AskPurpose.Request -> "Ask Your Mac"
        AskPurpose.Guidance -> "Add a Note"
        is AskPurpose.Answer -> "Answer"
    }
    val canSend = trimmed.isNotEmpty() && session.phase == MacSession.Phase.Live
    GlassSheet(title, onDismiss, action = if (isReady) ({ SendButton(canSend, ::send) }) else null) {
        if (!isReady) {
            SetUp()
        } else {
            Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(start = 20.dp, top = 4.dp, end = 20.dp, bottom = 20.dp), Arrangement.spacedBy(16.dp)) {
                if (purpose is AskPurpose.Answer) Text(purpose.ask.question, color = Color.White, style = MaterialTheme.typography.bodyLarge)
                Writing(purpose, text) { text = it }
                if (purpose == AskPurpose.Request && place != null) {
                    Text(
                        if (place.isThisMac) "It asks before it acts. Touch the trackpad to take over at any time."
                        else "It works on ${place.name}, a separate desktop, and asks before it acts.",
                        Modifier.padding(horizontal = 4.dp), quiet, style = MaterialTheme.typography.bodySmall,
                    )
                    if (places.size > 1) Places(places, place) { placeId = it.id }
                }
            }
        }
    }
}

@Composable
private fun Writing(purpose: AskPurpose, text: String, onChange: (String) -> Unit) {
    val focus = remember { FocusRequester() }
    LaunchedEffect(Unit) {
        // The sheet has to be on screen before it can bring up the keyboard.
        withFrameNanos {}
        runCatching { focus.requestFocus() }
    }
    val prompt = when (purpose) {
        AskPurpose.Request -> "Put the screenshots on my desktop into a folder"
        AskPurpose.Guidance -> "What should it know or do differently?"
        is AskPurpose.Answer -> "Your answer"
    }
    GlassField(text, onChange, prompt, Modifier.fillMaxWidth().heightIn(min = 104.dp, max = 220.dp).focusRequester(focus), singleLine = false)
}

@Composable
private fun SendButton(enabled: Boolean, onClick: () -> Unit) {
    Pressable(onClick, "Send", Modifier.alpha(if (enabled) 1f else 0.35f), enabled, haptic = true) {
        Box(Modifier.size(44.dp).padding(3.dp).background(Color.White, CircleShape), Alignment.Center) {
            Icon(Icons.Rounded.ArrowUpward, null, Modifier.size(22.dp), Color.Black)
        }
    }
}

@Composable
private fun Places(places: List<Place>, chosen: Place, onChoose: (Place) -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text("Works on", Modifier.padding(horizontal = 4.dp), quiet, style = MaterialTheme.typography.bodySmall)
        Column(Modifier.background(faint, RoundedCornerShape(20.dp)).padding(vertical = 4.dp)) {
            for (place in places) {
                val isChosen = place.id == chosen.id
                Pressable({ onChoose(place) }, place.name, Modifier.fillMaxWidth().semantics { selected = isChosen }) {
                    Row(Modifier.fillMaxWidth().heightIn(min = 48.dp).padding(horizontal = 16.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                        Text(place.name, Modifier.weight(1f), Color.White, maxLines = 2, style = MaterialTheme.typography.bodyLarge)
                        if (isChosen) Icon(Icons.Rounded.Check, null, Modifier.size(20.dp), Color.White)
                    }
                }
            }
        }
    }
}

@Composable
private fun SetUp() {
    val browser = LocalUriHandler.current
    Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal = 28.dp, vertical = 24.dp), Arrangement.spacedBy(12.dp), Alignment.CenterHorizontally) {
        Icon(Icons.Rounded.AutoAwesome, null, Modifier.size(44.dp), Color.White)
        Text("Let Your Mac Do It", color = Color.White, style = MaterialTheme.typography.headlineSmall, textAlign = TextAlign.Center)
        Text(
            "Describe a task and watch it happen. This uses NVIDIA\u2019s open-source NOCA, which you set up once on your Mac with an AI model of your choice.",
            Modifier.padding(bottom = 8.dp), quiet, textAlign = TextAlign.Center, style = MaterialTheme.typography.bodyMedium,
        )
        // There may be no browser to open it in.
        GlassButton("How to Set It Up", { runCatching { browser.openUri(ASSISTANT_GUIDE) } })
    }
}
