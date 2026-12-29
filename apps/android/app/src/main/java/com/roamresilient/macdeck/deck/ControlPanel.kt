package com.roamresilient.macdeck.deck

import androidx.compose.animation.Crossfade
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.AutoAwesomeMosaic
import androidx.compose.material.icons.rounded.BatteryChargingFull
import androidx.compose.material.icons.rounded.BatteryFull
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Coffee
import androidx.compose.material.icons.rounded.ContentCopy
import androidx.compose.material.icons.rounded.ContentPasteGo
import androidx.compose.material.icons.rounded.DesktopWindows
import androidx.compose.material.icons.rounded.Folder
import androidx.compose.material.icons.rounded.LightMode
import androidx.compose.material.icons.rounded.Lock
import androidx.compose.material.icons.rounded.Monitor
import androidx.compose.material.icons.rounded.ScreenshotMonitor
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material.icons.rounded.Settings
import androidx.compose.material.icons.rounded.SkipNext
import androidx.compose.material.icons.rounded.SkipPrevious
import androidx.compose.material.icons.rounded.SpeakerPhone
import androidx.compose.material.icons.rounded.Terminal
import androidx.compose.material.icons.rounded.VisibilityOff
import androidx.compose.material.icons.rounded.VolumeOff
import androidx.compose.material.icons.rounded.VolumeUp
import androidx.compose.material.icons.rounded.ZoomOut
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.setProgress
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.roamresilient.macdeck.app.LocalControls
import com.roamresilient.macdeck.app.LocalSession
import com.roamresilient.macdeck.design.GlassField
import com.roamresilient.macdeck.design.GlassSheet
import com.roamresilient.macdeck.design.Pressable
import com.roamresilient.macdeck.design.stageMotion
import com.roamresilient.macdeck.link.MacSession
import com.roamresilient.macdeck.link.MacState
import com.roamresilient.macdeck.stage.StageControls
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlin.math.abs
import kotlin.math.roundToInt

private val tileShape = RoundedCornerShape(17.dp)
private val edge = 18.dp
/** Whether tiles say what they are under their icon. */
private val LocalShowsNames = compositionLocalOf { false }
private const val DISPLAYS = " displays"
/** The same red a slow connection has. */
private val warning = Color(1f, 0.42f, 0.32f)

/** The Mac's Dock, windows, sound and light, in one place. */
@Composable
fun ControlPanel(modifier: Modifier = Modifier) {
    val session = LocalSession.current
    val state = session.state
    val scroll = rememberScrollState()
    var showsAllApps by remember { mutableStateOf(false) }
    /** The app whose menu is open, or [DISPLAYS]. */
    var menu by remember { mutableStateOf<String?>(null) }

    BoxWithConstraints(modifier) {
        // Names are a help where there's room for them. A short panel does without, so that everything still fits.
        val names = !usesLargeText() && maxHeight >= 500.dp
        Column {
            Column(
                Modifier.weight(1f, fill = false).fadesAtEdges(scroll).verticalScroll(scroll).padding(top = 14.dp, bottom = 6.dp),
                Arrangement.spacedBy(14.dp),
            ) {
                Dock(menu, { menu = it }) { showsAllApps = true }
                QuickReplies(edge)
                Row(Modifier.padding(horizontal = edge), Arrangement.spacedBy(10.dp)) {
                    LevelBar(
                        if (state?.muted == true) Icons.Rounded.VolumeOff else Icons.Rounded.VolumeUp, "Volume",
                        state?.volume ?: 50, session::setVolume, Modifier.weight(1f),
                    )
                    LevelBar(Icons.Rounded.LightMode, "Brightness", state?.brightness ?: 50, session::setBrightness, Modifier.weight(1f))
                }
                // Four across, so playback and window tiles each stay on a row of their own.
                CompositionLocalProvider(LocalShowsNames provides names) {
                    TileGrid(if (usesLargeText()) 1 else 4, 10.dp, Modifier.padding(horizontal = edge)) {
                        Media()
                        Windows()
                        Actions(menu == DISPLAYS) { menu = if (it) DISPLAYS else null }
                    }
                }
            }
            // Settings stays in reach however far the rest is scrolled.
            Status()
        }
        // The first tap closes a menu, and does nothing else.
        if (menu != null) Box(Modifier.matchParentSize().pointerInput(Unit) { detectTapGestures { menu = null } })
    }
    if (showsAllApps) AllApps { showsAllApps = false }
}

@Composable
private fun Dock(menu: String?, onMenu: (String?) -> Unit, onOpenAny: () -> Unit) {
    val session = LocalSession.current
    Row(Modifier.padding(end = edge)) {
        // The padding is inside the scroll, so icons slide all the way to the edge of the glass.
        val scroll = rememberScrollState()
        val fade = Modifier.graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen }.drawWithContent {
            drawContent()
            // They melt away before the plus instead of being cut off at it.
            if (scroll.canScrollForward) {
                val end = 26.dp.toPx()
                drawRect(Brush.horizontalGradient(listOf(Color.Black, Color.Transparent), size.width - end, size.width), blendMode = BlendMode.DstIn)
            }
        }
        Row(Modifier.weight(1f, fill = false).then(fade).horizontalScroll(scroll).padding(start = edge, end = 12.dp), Arrangement.spacedBy(12.dp)) {
            for (app in session.state?.runningApps.orEmpty()) key(app.id) { DockIcon(app, menu == app.id) { onMenu(if (it) app.id else null) } }
        }
        Pressable(onOpenAny, "Open an app") {
            Box(Modifier.padding(2.dp).size(46.dp).background(faint, RoundedCornerShape(12.dp)), Alignment.Center) {
                Icon(Icons.Rounded.Add, null, Modifier.size(24.dp), Color.White)
            }
        }
    }
}

@Composable
private fun DockIcon(app: MacState.App, showsMenu: Boolean, onMenu: (Boolean) -> Unit) {
    val session = LocalSession.current
    val glow by animateFloatAsState(if (app.isActive) 1f else 0f)
    Box {
        Pressable(
            { session.activate(app) }, app.name,
            Modifier.semantics {
                selected = app.isActive
                customActions = listOf(
                    CustomAccessibilityAction("Hide") { session.hide(app); true },
                    CustomAccessibilityAction("Quit") { session.quit(app); true },
                )
            },
            onLongClick = { onMenu(true) },
        ) {
            Column(horizontalAlignment = Alignment.CenterHorizontally) {
                AppIcon(app.id, app.name, Modifier.size(50.dp).alpha(if (app.isHidden) 0.45f else 1f)) { session.icon(app) }
                Canvas(Modifier.padding(top = 5.dp).size(4.dp)) { drawCircle(Color.White, alpha = glow) }
            }
        }
        GlassMenu(
            showsMenu, { onMenu(false) },
            MenuItem("Hide", Icons.Rounded.VisibilityOff) { session.hide(app) },
            MenuItem("Quit", Icons.Rounded.Close, warning) { session.quit(app) },
        )
    }
}

@Composable
private fun Media() {
    val session = LocalSession.current
    Tile("Previous", Icons.Rounded.SkipPrevious) { session.media("prev") }
    Tile("Play or Pause", PanelIcons.playPause, name = "Play") { session.media("play_pause") }
    Tile("Next", Icons.Rounded.SkipNext) { session.media("next") }
    Tile("Play Mac Sound Here", Icons.Rounded.SpeakerPhone, session.playsSound, "Mac Sound") { session.playsSound = !session.playsSound }
}

@Composable
private fun Windows() {
    val session = LocalSession.current
    Tile("Left Half", PanelIcons.leftHalf) { session.tile("left") }
    Tile("Right Half", PanelIcons.rightHalf) { session.tile("right") }
    Tile("Fill Screen", PanelIcons.fill) { session.tile("maximize") }
    Tile("Center Window", PanelIcons.center, name = "Center") { session.tile("center") }
}

@Composable
private fun Actions(showsDisplays: Boolean, onDisplays: (Boolean) -> Unit) {
    val session = LocalSession.current
    val controls = LocalControls.current
    val screen = controls.screen
    val clipboard = LocalClipboardManager.current
    val keepsAwake = session.state?.caffeinate == true
    val displays = session.state?.displays.orEmpty()

    Tile("Files", Icons.Rounded.Folder) { controls.tool = StageControls.Tool.FILES }
    Tile("Commands", Icons.Rounded.Terminal) { controls.tool = StageControls.Tool.COMMANDS }
    Tile("Spotlight", Icons.Rounded.Search) { session.shortcut("spotlight") }
    Tile("Mission Control", Icons.Rounded.AutoAwesomeMosaic, name = "Windows") { session.gesture("mission_control") }
    Tile("Screenshot", Icons.Rounded.ScreenshotMonitor) { session.shortcut("screenshot_ui") }
    Tile("Copy from Mac", Icons.Rounded.ContentCopy, name = "Copy") { session.copyFromMac() }
    // Android tells the person each time the clipboard is read, so it's only read when they ask.
    Tile("Paste to Mac", Icons.Rounded.ContentPasteGo, name = "Paste") {
        clipboard.getText()?.text?.takeIf { it.isNotEmpty() }?.let(session::pasteToMac)
    }
    Tile("Keep Mac Awake", Icons.Rounded.Coffee, keepsAwake, "Keep Awake") { session.setKeepAwake(!keepsAwake) }
    Tile("Lock Mac", Icons.Rounded.Lock) { session.lockMac() }
    if (displays.size > 1) {
        Box {
            Tile("Displays", Icons.Rounded.DesktopWindows) { onDisplays(true) }
            GlassMenu(showsDisplays, { onDisplays(false) }, *displays.map { display ->
                val isShown = display.index == session.state?.activeDisplayIndex
                MenuItem(display.name, if (isShown) Icons.Rounded.Check else Icons.Rounded.Monitor) { session.showDisplay(display.index) }
            }.toTypedArray())
        }
    }
    if (screen.isZoomed) Tile("Zoom Out", Icons.Rounded.ZoomOut) { screen.resetZoom() }
}

@Composable
private fun Tile(title: String, icon: ImageVector, isOn: Boolean = false, name: String = title, onClick: () -> Unit) {
    val ink by animateColorAsState(if (isOn) Color.Black else Color.White)
    val fill by animateColorAsState(if (isOn) Color.White else faint)
    val showsTitle = usesLargeText()
    Pressable(onClick, title, Modifier.fillMaxWidth().semantics { if (isOn) selected = true }, haptic = true) {
        Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
            Row(
                Modifier.fillMaxWidth().heightIn(min = 52.dp).clip(tileShape).drawBehind { drawRect(fill) }.padding(horizontal = if (showsTitle) 16.dp else 0.dp, vertical = 8.dp),
                if (showsTitle) Arrangement.spacedBy(14.dp) else Arrangement.Center,
                Alignment.CenterVertically,
            ) {
                Icon(icon, null, Modifier.size(if (showsTitle) 30.dp else 24.dp), ink)
                if (showsTitle) Text(title, Modifier.weight(1f), ink, style = MaterialTheme.typography.bodyLarge)
            }
            if (LocalShowsNames.current) {
                Text(name, Modifier.padding(top = 5.dp), quiet, fontSize = 11.sp, lineHeight = 13.sp, maxLines = 1, softWrap = false, textAlign = TextAlign.Center)
            }
        }
    }
}

@Composable
private fun Status() {
    val session = LocalSession.current
    val controls = LocalControls.current
    Row(Modifier.fillMaxWidth().padding(start = edge, end = 10.dp, bottom = 8.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
        val light = connectionColor(session)
        Canvas(Modifier.padding(end = 2.dp).size(7.dp)) { drawCircle(light) }
        Column(Modifier.weight(1f), Arrangement.spacedBy(1.dp)) {
            Text(session.mac?.name ?: "Mac", color = Color.White, style = MaterialTheme.typography.titleSmall, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(connectionSummary(session), color = quiet, style = steadyDigits())
        }
        session.state?.battery?.takeIf { it.present }?.let { battery ->
            Row(
                Modifier.semantics(mergeDescendants = true) { contentDescription = if (battery.charging) "Battery, charging" else "Battery" },
                Arrangement.spacedBy(3.dp), Alignment.CenterVertically,
            ) {
                Icon(if (battery.charging) Icons.Rounded.BatteryChargingFull else Icons.Rounded.BatteryFull, null, Modifier.size(17.dp), quiet)
                Text("${battery.percent}%", color = quiet, style = steadyDigits())
            }
        }
        Pressable({ controls.showsSettings = true }, "Settings") {
            Box(Modifier.size(44.dp), Alignment.Center) { Icon(Icons.Rounded.Settings, null, Modifier.size(22.dp), Color.White) }
        }
    }
}

/** Numbers that change don't push their neighbours around. */
@Composable
private fun steadyDigits() = MaterialTheme.typography.bodySmall.copy(fontFeatureSettings = "tnum")

private fun connectionColor(session: MacSession): Color {
    val latency = session.latency
    return when {
        session.phase != MacSession.Phase.Live || latency == null || latency < 60 -> Color.White
        latency < 130 -> Color(1f, 0.78f, 0.36f)
        else -> warning
    }
}

private fun connectionSummary(session: MacSession): String {
    val latency = session.latency
    if (session.phase != MacSession.Phase.Live || latency == null) return "Not connected"
    val time = "${latency.roundToInt()} ms"
    val route = session.route ?: return time
    return if (route.isDirect) "$time, direct" else "$time, relayed"
}

/** A thick bar you drag, like the ones in Control Center. */
@Composable
private fun LevelBar(icon: ImageVector, label: String, value: Int, onChange: (Int) -> Unit, modifier: Modifier = Modifier) {
    val scope = rememberCoroutineScope()
    val change by rememberUpdatedState(onChange)
    val reported by rememberUpdatedState(value / 100f)
    var dragged by remember { mutableStateOf<Float?>(null) }
    // The bar stays under the finger, and glides when it's the Mac that changed it.
    val level = animateFloatAsState(dragged ?: reported, if (dragged != null) snap() else stageMotion(false))

    Box(
        modifier
            .height(52.dp)
            .clip(tileShape)
            .pointerInput(Unit) {
                var release: Job? = null
                var start = 0f
                var moved = 0f
                var lastSent = -1
                fun finish() {
                    change(((dragged ?: reported) * 100).roundToInt())
                    // Hold the new level until the Mac reports it, so the bar doesn't jump back.
                    release = scope.launch {
                        delay(1000)
                        dragged = null
                    }
                }
                detectHorizontalDragGestures(
                    onDragStart = {
                        release?.cancel()
                        start = dragged ?: reported
                        moved = 0f
                        lastSent = -1
                        dragged = start
                    },
                    onDragEnd = ::finish,
                    onDragCancel = ::finish,
                ) { touch, distance ->
                    touch.consume()
                    moved += distance
                    val next = (start + moved / size.width).coerceIn(0f, 1f)
                    dragged = next
                    val percent = (next * 100).roundToInt()
                    if ((abs(percent - lastSent) >= 3 || percent == 0 || percent == 100) && percent != lastSent) {
                        lastSent = percent
                        change(percent)
                    }
                }
            }
            .drawBehind {
                drawRect(faint)
                drawRect(Color.White.copy(alpha = 0.9f), size = Size(size.width * level.value, size.height))
            }
            .semantics {
                contentDescription = label
                stateDescription = "$value percent"
                progressBarRangeInfo = ProgressBarRangeInfo(value.toFloat(), 0f..100f, steps = 9)
                setProgress { change(it.roundToInt().coerceIn(0, 100)); true }
            },
        Alignment.CenterStart,
    ) {
        val ink by animateColorAsState(if ((dragged ?: reported) > 0.2f) Color.Black else Color.White, tween(120))
        Icon(icon, null, Modifier.padding(start = 14.dp).size(22.dp), ink)
    }
}

@Composable
internal fun AppIcon(key: String, name: String, modifier: Modifier = Modifier, load: suspend () -> ImageBitmap?) {
    var image by remember(key) { mutableStateOf<ImageBitmap?>(null) }
    LaunchedEffect(key) { image = load() }
    Crossfade(image, modifier, tween(200)) { shown ->
        if (shown != null) {
            Image(shown, null, Modifier.fillMaxSize())
        } else {
            Box(Modifier.fillMaxSize().padding(3.dp).background(faint, RoundedCornerShape(12.dp)), Alignment.Center) {
                Text(name.take(1), color = Color.White, fontSize = 20.sp, fontWeight = FontWeight.Medium)
            }
        }
    }
}

@Composable
private fun AllApps(onDismiss: () -> Unit) {
    val session = LocalSession.current
    var search by remember { mutableStateOf("") }
    val installed = session.state?.installedApps.orEmpty()
    val apps = remember(installed, search) {
        installed.distinctBy { it.path }.filter { it.name.contains(search.trim(), ignoreCase = true) }
    }

    GlassSheet("Open App", onDismiss) {
        Column(Modifier.fillMaxWidth()) {
            GlassField(search, { search = it }, "Apps on your Mac", Modifier.padding(horizontal = 20.dp))
            Box(Modifier.fillMaxWidth().height(480.dp)) {
                LazyVerticalGrid(
                    GridCells.Adaptive(78.dp),
                    contentPadding = PaddingValues(20.dp),
                    verticalArrangement = Arrangement.spacedBy(18.dp),
                    horizontalArrangement = Arrangement.spacedBy(14.dp),
                ) {
                    items(apps, { it.path }) { app ->
                        Pressable({ session.launch(app); onDismiss() }, app.name) {
                            Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(6.dp), Alignment.CenterHorizontally) {
                                AppIcon(app.path, app.name, Modifier.size(60.dp)) { session.icon(app) }
                                Text(app.name, color = Color.White, style = MaterialTheme.typography.labelSmall, textAlign = TextAlign.Center, maxLines = 1, overflow = TextOverflow.Ellipsis)
                            }
                        }
                    }
                }
                if (apps.isEmpty()) {
                    Text(
                        if (search.isBlank()) "No Results" else "No Results for \u201C${search.trim()}\u201D",
                        Modifier.align(Alignment.Center).padding(24.dp), quiet, textAlign = TextAlign.Center, style = MaterialTheme.typography.bodyLarge,
                    )
                }
            }
        }
    }
}
