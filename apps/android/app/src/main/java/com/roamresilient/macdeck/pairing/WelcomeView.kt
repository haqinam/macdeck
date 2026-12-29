package com.roamresilient.macdeck.pairing

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.spring
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.QrCodeScanner
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameMillis
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.layout.boundsInRoot
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.roamresilient.macdeck.app.Links
import com.roamresilient.macdeck.app.LocalSession
import com.roamresilient.macdeck.app.SheetBody
import com.roamresilient.macdeck.app.shareLink
import com.roamresilient.macdeck.design.Ambience
import com.roamresilient.macdeck.design.FoldMark
import com.roamresilient.macdeck.design.GlassButton
import com.roamresilient.macdeck.design.GlassField
import com.roamresilient.macdeck.design.GlassSheet
import com.roamresilient.macdeck.design.Pressable
import com.roamresilient.macdeck.design.dawn
import com.roamresilient.macdeck.design.reducesMotion
import com.roamresilient.macdeck.link.MacFinder
import com.roamresilient.macdeck.link.MacSession
import kotlinx.coroutines.launch
import kotlin.math.floor

/** First run: one thing to do, which is point the camera at the Mac. */
@Composable
fun WelcomeView() {
    val session = LocalSession.current
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    var isScanning by rememberSaveable { mutableStateOf(false) }
    var isTyping by rememberSaveable { mutableStateOf(false) }
    var isPairing by remember { mutableStateOf(false) }
    var problem by rememberSaveable { mutableStateOf<String?>(null) }

    fun pair(address: String, pin: String) {
        isPairing = true
        scope.launch {
            try {
                session.pair(address, pin)
            } catch (error: MacFinder.PairingException) {
                problem = error.message
            } finally {
                isPairing = false
            }
        }
    }

    // The scanner covers it, so it isn't read out either.
    Box(if (isScanning) Modifier.clearAndSetSemantics {} else Modifier) {
        WelcomeScene(
            isRejected = session.phase == MacSession.Phase.Rejected,
            problem = problem,
            isPairing = isPairing,
            onScan = {
                problem = null
                isScanning = true
            },
            onType = {
                problem = null
                isTyping = true
            },
            onSample = session::visitSample,
            onGetMacApp = { context.shareLink(Links.MAC_APP) },
        )
    }
    if (isScanning) {
        ScannerView(
            onClose = { isScanning = false },
            onType = {
                isScanning = false
                isTyping = true
            },
            onFailed = {
                isScanning = false
                problem = "The camera didn't open. Try again, or enter the address instead."
            },
        ) { text ->
            isScanning = false
            val (address, pin) = MacFinder.parse(text) ?: (null to null)
            if (address == null || pin == null) problem = MacFinder.NOT_MACDECK else pair(address, pin)
        }
    }
    if (isTyping) {
        ManualPairingSheet(onDismiss = { isTyping = false }) { address, pin ->
            isTyping = false
            pair(address, pin)
        }
    }
}

@Composable
internal fun WelcomeScene(
    isRejected: Boolean, problem: String?, isPairing: Boolean,
    onScan: () -> Unit, onType: () -> Unit, onSample: () -> Unit, onGetMacApp: () -> Unit,
) {
    val still = reducesMotion()
    val openness = remember { Animatable(if (still) 1f else 0f) }
    /** Where the mark's crease is, as a fraction of the height. The light rises from there. */
    var horizon by remember { mutableStateOf(0.4f) }
    LaunchedEffect(Unit) {
        openness.animateTo(openness.value, snap(delayMillis = 250))
        openness.animateTo(1f, spring(dampingRatio = 0.8f, stiffness = 18f))
    }

    BoxWithConstraints(Modifier.fillMaxSize()) {
        val isWide = maxWidth > maxHeight * 1.15f
        val height = constraints.maxHeight
        Dawn(horizon, Modifier.fillMaxSize().graphicsLayer { alpha = openness.value.coerceIn(0f, 1f) })
        // The light dims toward the words when they're beside it.
        if (isWide) Spacer(Modifier.fillMaxSize().background(Brush.horizontalGradient(0.3f to Color.Transparent, 0.75f to Color.Black.copy(alpha = 0.62f))))
        val mark: @Composable (Modifier) -> Unit = { modifier ->
            Box(modifier, contentAlignment = Alignment.Center) {
                FoldMark(
                    openness.value,
                    Modifier
                        .padding(24.dp)
                        .widthIn(max = 320.dp)
                        .aspectRatio(1.36f)
                        .onGloballyPositioned { horizon = it.boundsInRoot().run { top + this.height * 0.6f } / height },
                )
            }
        }
        val words: @Composable (Modifier) -> Unit = { modifier ->
            Words(isRejected, problem, isPairing, onScan, onType, onSample, onGetMacApp, modifier.graphicsLayer { alpha = (openness.value * 2 - 0.6f).coerceIn(0f, 1f) })
        }
        val safe = Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing)
        if (isWide) {
            Row(safe, verticalAlignment = Alignment.CenterVertically) {
                mark(Modifier.weight(1f).fillMaxHeight())
                words(Modifier.weight(1f))
            }
        } else {
            Column(safe) {
                mark(Modifier.weight(1f).fillMaxWidth())
                words(Modifier.fillMaxWidth().padding(bottom = 28.dp))
            }
        }
    }
}

/** First light behind the mark. Its colors wander slowly along the horizon. */
@Composable
private fun Dawn(horizon: Float, modifier: Modifier) {
    var colors by remember { mutableStateOf(dawn) }
    val still = reducesMotion()
    if (!still) {
        LaunchedEffect(Unit) {
            val start = withFrameMillis { it }
            var last = start
            while (true) {
                val now = withFrameMillis { it }
                // The light eases from one set to the next by itself.
                if (now - last < 120) continue
                last = now
                colors = List(8) { dawnAt(it + (now - start) / 9_000f) }
            }
        }
    }
    Ambience(colors, horizon, modifier)
}

private fun dawnAt(place: Float): Color {
    val index = floor(place).toInt()
    return lerp(dawn[index % dawn.size], dawn[(index + 1) % dawn.size], place - index)
}

@Composable
private fun Words(
    isRejected: Boolean, problem: String?, isPairing: Boolean,
    onScan: () -> Unit, onType: () -> Unit, onSample: () -> Unit, onGetMacApp: () -> Unit, modifier: Modifier,
) {
    Column(
        modifier.verticalScroll(rememberScrollState()).padding(horizontal = 32.dp),
        Arrangement.spacedBy(14.dp),
        Alignment.CenterHorizontally,
    ) {
        Text(
            if (isRejected) "Pair again" else "Your Mac,\nin your hands",
            Modifier.semantics { heading() },
            style = MaterialTheme.typography.displaySmall,
            textAlign = TextAlign.Center,
        )
        Text(
            if (isRejected) "This device was removed on your Mac. Scan the code to pair it again."
            else "Get MacDeck on your Mac, click it in the menu bar, and scan the code it shows.",
            Modifier.widthIn(max = 340.dp),
            color = Color.White.copy(alpha = 0.78f),
            textAlign = TextAlign.Center,
        )
        AnimatedVisibility(problem != null) {
            // Remembered, so the words stay while they fade.
            val shown = remember { mutableStateOf(problem) }
            if (problem != null) shown.value = problem
            Text(
                shown.value.orEmpty(),
                Modifier.widthIn(max = 340.dp).semantics { liveRegion = LiveRegionMode.Polite },
                color = Color(0xFFFFB454),
                style = MaterialTheme.typography.bodyMedium,
                textAlign = TextAlign.Center,
            )
        }
        GlassButton(
            "Scan Code", onScan, Modifier.padding(top = 16.dp).widthIn(max = 300.dp).fillMaxWidth(),
            icon = Icons.Rounded.QrCodeScanner, isBusy = isPairing,
        )
        // Someone who was already paired knows these two.
        if (!isRejected) Quiet("Try a Sample Mac", !isPairing, onSample)
        FlowRow(horizontalArrangement = Arrangement.Center) {
            if (!isRejected) Quiet("Get the Mac App", true, onGetMacApp)
            Quiet("Enter Address", !isPairing, onType)
        }
    }
}

@Composable
private fun Quiet(title: String, isEnabled: Boolean, onClick: () -> Unit) {
    Pressable(onClick, title, Modifier.heightIn(min = 48.dp), enabled = isEnabled) {
        Text(title, Modifier.padding(horizontal = 16.dp), color = Color.White.copy(alpha = 0.78f))
    }
}

@Composable
internal fun ManualPairingSheet(onDismiss: () -> Unit, onPair: (String, String) -> Unit) {
    var address by rememberSaveable { mutableStateOf("") }
    var pin by rememberSaveable { mutableStateOf("") }
    val parsed = MacFinder.parse(address)?.first
    val isReady = parsed != null && pin.length >= 4
    val pair = { if (parsed != null && isReady) onPair(parsed, pin) }

    GlassSheet("Enter Address", onDismiss) {
        SheetBody(12.dp) {
            GlassField(address, { address = it }, "Tailscale name or address", Modifier.fillMaxWidth(), isAddress = true)
            GlassField(pin, { pin = it.trim() }, "6-digit code", Modifier.fillMaxWidth(), isNumber = true, onDone = pair)
            Text(
                "Both are in the MacDeck menu on your Mac.",
                Modifier.padding(horizontal = 4.dp),
                color = Color.White.copy(alpha = 0.6f),
                style = MaterialTheme.typography.bodySmall,
            )
            GlassButton("Pair", pair, Modifier.padding(top = 8.dp).fillMaxWidth(), enabled = isReady)
        }
    }
}
