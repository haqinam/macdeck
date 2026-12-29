package com.roamresilient.macdeck.app

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.ChevronRight
import androidx.compose.material.icons.rounded.DirectionsRun
import androidx.compose.material.icons.rounded.DirectionsWalk
import androidx.compose.material.icons.rounded.Info
import androidx.compose.material.icons.rounded.Warning
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.roamresilient.macdeck.BuildConfig
import com.roamresilient.macdeck.alerts.AlertService
import com.roamresilient.macdeck.design.ConnectionQuality
import com.roamresilient.macdeck.design.GlassButton
import com.roamresilient.macdeck.design.GlassPicker
import com.roamresilient.macdeck.design.GlassSheet
import com.roamresilient.macdeck.design.GlassSlider
import com.roamresilient.macdeck.design.GlassSwitch
import com.roamresilient.macdeck.design.Pressable
import com.roamresilient.macdeck.link.Reachability
import com.roamresilient.macdeck.store.UnlockSheet

private enum class Page { GESTURES, STAYING_CONNECTED, UNLOCK, UNPAIR }

@Composable
fun SettingsSheet(onDismiss: () -> Unit) {
    val session = LocalSession.current
    var page by rememberSaveable { mutableStateOf<Page?>(null) }
    val close = { page = null }

    GlassSheet("Settings", onDismiss) { SettingsList { page = it } }
    when (page) {
        Page.GESTURES -> GlassSheet("Gestures", close) { GesturesList() }
        Page.STAYING_CONNECTED -> GlassSheet("Staying Connected", close) { StayingConnected() }
        Page.UNLOCK -> UnlockSheet(close)
        Page.UNPAIR -> GlassSheet("Unpair this Mac?", close) {
            SheetBody(20.dp) {
                Text("To control it again, you'll scan the code on your Mac.", color = quiet, textAlign = TextAlign.Center)
                GlassButton("Unpair", {
                    onDismiss()
                    session.forgetMac()
                }, Modifier.fillMaxWidth())
            }
        }
        null -> Unit
    }
}

@Composable
private fun SettingsList(open: (Page) -> Unit) = SheetBody(24.dp) {
    val session = LocalSession.current
    val context = LocalContext.current
    val preferences = session.preferences
    val store = LocalStore.current
    val quality = ConnectionQuality(session)

    Section {
        when {
            store.isTestBuild -> Fact("MacDeck", "Test build, everything included")
            store.isUnlocked -> Fact("MacDeck", "Unlocked")
            else -> Link("Unlock MacDeck", store.daysLeft?.let { if (it == 1) "Last day of trial" else "$it days left" }) { open(Page.UNLOCK) }
        }
    }
    Section("Pointer") {
        Tall("Touching the Mac's screen") {
            GlassPicker(
                listOf(false to "Trackpad", true to "Touch"), preferences.touchesDirectly, { preferences.touchesDirectly = it }, Modifier.fillMaxWidth(),
            )
        }
        Tall("Pointer speed") {
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Rounded.DirectionsWalk, null, Modifier.size(20.dp), tint = quiet)
                GlassSlider(preferences.pointerSpeed, { preferences.pointerSpeed = it }, 0.5f..2f, "Pointer speed", Modifier.weight(1f))
                Icon(Icons.Rounded.DirectionsRun, null, Modifier.size(20.dp), tint = quiet)
            }
        }
        Switch("Natural scrolling", preferences.naturalScrolling) { preferences.naturalScrolling = it }
        Switch("Haptics", preferences.haptics) { preferences.haptics = it }
        Link("Gestures") { open(Page.GESTURES) }
    }
    Section("Keyboard") {
        Switch("Raise when I click into text", preferences.raisesKeyboard) { preferences.raisesKeyboard = it }
    }
    Section(
        "Connection",
        quality.advice ?: "Extra smooth motion shows up to 120 frames a second and uses more battery. It applies the next time you connect.",
    ) {
        Switch("Extra smooth motion", preferences.smoothMotion) { preferences.smoothMotion = it }
        Link("Staying Connected") { open(Page.STAYING_CONNECTED) }
        Fact("Speed", quality.summary)
        Fact("Picture", "${session.pictureSize.width} × ${session.pictureSize.height}")
    }
    if (!session.isSample) {
        Section(
            "Notifications",
            when {
                !preferences.wantsAlerts -> "Your Mac won't tell you when an app is stuck waiting for permission."
                !AlertService.mayNotify(context) -> "Notifications are off for MacDeck. Turn them on in Android's settings."
                else -> "When an app on your Mac is stuck waiting for permission, answer from your lock screen. MacDeck keeps a small notification while it waits."
            },
        ) {
            Switch("Questions from your Mac", preferences.wantsAlerts) { preferences.wantsAlerts = it }
        }
    }
    Section(footer = "Asks for your fingerprint, face or screen lock each time you open MacDeck.") {
        Switch("Ask to unlock", preferences.requiresUnlock) { preferences.requiresUnlock = it }
    }
    Section {
        Link("Help") { context.openLink(Links.HELP) }
        Link("Privacy Policy") { context.openLink(Links.PRIVACY) }
    }
    if (session.isSample) {
        Section(footer = "The sample Mac lives inside this app. Nothing you do on it leaves this device.") {
            Pressable(session::forgetMac, "Pair Your Own Mac", Modifier.fillMaxWidth().heightIn(min = ROW)) { Text("Pair Your Own Mac") }
        }
    } else {
        Section {
            val title = "Unpair ${session.mac?.name ?: "Mac"}"
            Pressable({ open(Page.UNPAIR) }, title, Modifier.fillMaxWidth().heightIn(min = ROW)) { Text(title, color = Color(0xFFFF7A66)) }
        }
    }
    Text(
        "MacDeck ${BuildConfig.VERSION_NAME}", Modifier.fillMaxWidth(),
        color = quiet, style = MaterialTheme.typography.bodySmall, textAlign = TextAlign.Center,
    )
}

@Composable
private fun StayingConnected() = SheetBody(24.dp) {
    val session = LocalSession.current
    var tries by remember { mutableIntStateOf(0) }
    var answer by remember { mutableStateOf<Reachability.Answer?>(null) }
    LaunchedEffect(tries) {
        answer = null
        answer = session.reachability()
    }
    when (val answer = answer) {
        null -> Text("Checking your Mac", color = quiet)
        Reachability.Answer.OlderMac -> Text("Update MacDeck on your Mac to see this.", color = quiet, textAlign = TextAlign.Center)
        Reachability.Answer.Unreachable -> {
            Text("Your Mac didn't answer.", color = quiet)
            GlassButton("Try Again", { tries += 1 }, Modifier.fillMaxWidth())
        }
        is Reachability.Answer.Report -> Section(
            footer = "If your Mac does restart, MacDeck reconnects by itself once someone has logged in on it. You won't need to pair again.",
        ) {
            answer.reachability.items.forEach { Finding(it) }
        }
    }
}

@Composable
private fun Finding(item: Reachability.Item) {
    val (icon, tint, spoken) = when (item.level) {
        Reachability.Level.GOOD -> Triple(Icons.Rounded.CheckCircle, Color(0xFF5BD98A), "Good")
        Reachability.Level.NOTE -> Triple(Icons.Rounded.Info, quiet, "Good to know")
        Reachability.Level.WARNING -> Triple(Icons.Rounded.Warning, Color(0xFFFFB454), "Needs attention")
    }
    Row(
        Modifier.fillMaxWidth().padding(vertical = 12.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(14.dp),
    ) {
        Icon(icon, spoken, Modifier.size(22.dp), tint = tint)
        Column(Modifier.weight(1f), Arrangement.spacedBy(3.dp)) {
            Text(item.title)
            Text(item.detail, color = quiet, style = MaterialTheme.typography.bodyMedium)
        }
    }
}

/** Everything the trackpad understands, in one short list. */
@Composable
private fun GesturesList() = SheetBody(24.dp) {
    Section("One finger") {
        Fact("Click", "Tap")
        Fact("Drag", "Hold, then move")
    }
    Section("Two fingers") {
        Fact("Right-click", "Tap")
        Fact("Scroll", "Slide")
        Fact("Zoom the picture", "Pinch")
    }
    Section("Three fingers") {
        Fact("Mission Control", "Swipe up")
        Fact("App windows", "Swipe down")
        Fact("Switch spaces", "Swipe left or right")
    }
    Section("Keys") {
        Fact("Keep ⌘ or another key on", "Tap twice")
        Fact("Move the pointer", "Slide on the space bar")
    }
}

private val ROW = 52.dp
private val quiet = Color.White.copy(alpha = 0.62f)

@Composable
private fun Section(title: String? = null, footer: String? = null, rows: @Composable () -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        if (title != null) {
            Text(title, Modifier.padding(horizontal = 18.dp).semantics { heading() }, color = quiet, style = MaterialTheme.typography.titleSmall)
        }
        // Not glass, because the sheet already is.
        Column(
            Modifier.fillMaxWidth().clip(RoundedCornerShape(22.dp)).background(Color.White.copy(alpha = 0.07f)).padding(horizontal = 18.dp, vertical = 4.dp)
        ) { rows() }
        if (footer != null) Text(footer, Modifier.padding(horizontal = 18.dp), color = quiet, style = MaterialTheme.typography.bodySmall)
    }
}

@Composable
private fun Fact(title: String, value: String) {
    Row(
        Modifier.fillMaxWidth().heightIn(min = ROW).padding(vertical = 8.dp).semantics(mergeDescendants = true) {},
        Arrangement.spacedBy(16.dp), Alignment.CenterVertically,
    ) {
        Text(title)
        Text(value, Modifier.weight(1f), color = quiet, textAlign = TextAlign.End)
    }
}

@Composable
private fun Link(title: String, value: String? = null, onClick: () -> Unit) {
    Pressable(onClick, listOfNotNull(title, value).joinToString(", "), Modifier.fillMaxWidth()) {
        Row(Modifier.fillMaxWidth().heightIn(min = ROW), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
            Text(title, Modifier.weight(1f))
            if (value != null) Text(value, color = quiet)
            Icon(Icons.Rounded.ChevronRight, null, Modifier.size(20.dp), tint = quiet)
        }
    }
}

@Composable
private fun Switch(title: String, isOn: Boolean, onChange: (Boolean) -> Unit) {
    Row(Modifier.fillMaxWidth().heightIn(min = ROW), Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
        Text(title, Modifier.weight(1f))
        GlassSwitch(isOn, onChange, title)
    }
}

@Composable
private fun Tall(title: String, control: @Composable () -> Unit) {
    Column(Modifier.fillMaxWidth().padding(vertical = 14.dp), Arrangement.spacedBy(12.dp)) {
        Text(title)
        control()
    }
}
