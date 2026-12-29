package com.roamresilient.macdeck.design

import androidx.activity.compose.BackHandler
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.gestures.Orientation
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.draggable
import androidx.compose.foundation.gestures.rememberDraggableState
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalContext
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.nestedscroll.NestedScrollConnection
import androidx.compose.ui.input.nestedscroll.NestedScrollSource
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.paneTitle
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Velocity
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** A sheet that is open, or on its way out. */
internal class Sheet(locals: CompositionLocalContext, title: String, onDismiss: () -> Unit) {
    var locals by mutableStateOf(locals)
    var title by mutableStateOf(title)
    var onDismiss by mutableStateOf(onDismiss)
    var action by mutableStateOf<(@Composable () -> Unit)?>(null)
    var content by mutableStateOf<@Composable () -> Unit>({})
    var isLeaving by mutableStateOf(false)
}

internal class Sheets { val open = mutableStateListOf<Sheet>() }

internal val LocalSheets = staticCompositionLocalOf<Sheets> { error("GlassSheet needs MacDeckTheme around it") }

/** On a sheet, smoke would look like a hole, so buttons there are clear. */
internal val LocalIsOnSheet = staticCompositionLocalOf { false }

/** Shows sheets over everything, in the app's own window. A dialog's window would bring the system bars back. */
@Composable
internal fun SheetHost(content: @Composable () -> Unit) {
    val sheets = remember { Sheets() }
    CompositionLocalProvider(LocalSheets provides sheets) {
        Box(Modifier.fillMaxSize()) {
            // What's under a sheet can't be touched, so it isn't read out either.
            Box(if (sheets.open.any { !it.isLeaving }) Modifier.clearAndSetSemantics {} else Modifier, propagateMinConstraints = true) { content() }
            sheets.open.forEach { sheet ->
                key(sheet) {
                    CompositionLocalProvider(sheet.locals) { SheetView(sheet, onGone = { sheets.open.remove(sheet) }) }
                }
            }
        }
    }
}

@Composable
private fun SheetView(sheet: Sheet, onGone: () -> Unit) {
    val scope = rememberCoroutineScope()
    val reduceMotion = reducesMotion()
    /** 0 is out of sight, 1 is open. */
    val rise = remember { Animatable(0f) }
    val pull = remember { Animatable(0f) }
    var height by remember { mutableStateOf(0) }

    LaunchedEffect(sheet.isLeaving) {
        if (sheet.isLeaving) {
            rise.animateTo(0f, tween(if (reduceMotion) 150 else 240))
            onGone()
        } else {
            rise.animateTo(1f, if (reduceMotion) tween(200) else spring(dampingRatio = 0.86f, stiffness = 320f))
        }
    }
    BackHandler(enabled = !sheet.isLeaving) { sheet.onDismiss() }

    fun drag(by: Float): Float {
        val before = pull.value
        val after = (before + by).coerceAtLeast(0f)
        if (after != before) scope.launch { pull.snapTo(after) }
        return after - before
    }
    suspend fun letGo(velocity: Float) {
        if (pull.value == 0f) return
        if (pull.value > height * 0.3f || velocity > 1200f) {
            sheet.onDismiss()
            // The caller takes a frame or two to let go of it.
            delay(60)
        }
        if (!sheet.isLeaving) pull.animateTo(0f, spring(dampingRatio = 0.86f, stiffness = 320f), velocity)
    }
    // A list inside scrolls first. Once it's at its top, pulling moves the sheet.
    val scrolling = remember {
        object : NestedScrollConnection {
            override fun onPreScroll(available: Offset, source: NestedScrollSource) =
                if (available.y < 0 && pull.value > 0) Offset(0f, drag(available.y)) else Offset.Zero

            override fun onPostScroll(consumed: Offset, available: Offset, source: NestedScrollSource) =
                if (available.y > 0 && source == NestedScrollSource.Drag) Offset(0f, drag(available.y)) else Offset.Zero

            override suspend fun onPreFling(available: Velocity): Velocity {
                if (pull.value == 0f) return Velocity.Zero
                letGo(available.y)
                return available
            }
        }
    }

    BoxWithConstraints(Modifier.fillMaxSize()) {
        val isWide = maxWidth >= 600.dp
        Spacer(
            Modifier
                .fillMaxSize()
                .drawBehind {
                    val shown = rise.value.coerceIn(0f, 1f) * (1 - (pull.value / height.coerceAtLeast(1)).coerceIn(0f, 1f) * 0.6f)
                    drawRect(Color.Black.copy(alpha = 0.5f * shown))
                }
                .semantics {
                    contentDescription = "Close"
                    onClick { sheet.onDismiss(); true }
                }
                .pointerInput(sheet) { detectTapGestures { if (!sheet.isLeaving) sheet.onDismiss() } },
        )
        Box(Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing), contentAlignment = if (isWide) Alignment.Center else Alignment.BottomCenter) {
            Column(
                Modifier
                    .padding(8.dp)
                    .widthIn(max = 480.dp)
                    .fillMaxWidth()
                    .onSizeChanged { height = it.height }
                    .graphicsLayer {
                        if (reduceMotion) {
                            alpha = rise.value
                            translationY = pull.value
                        } else {
                            translationY = pull.value + (1 - rise.value) * (size.height + 40.dp.toPx()) * if (isWide) 0.35f else 1f
                            if (isWide) alpha = rise.value.coerceIn(0f, 1f)
                        }
                    }
                    .glass(RoundedCornerShape(36.dp), Glass.SOLID)
                    .pointerInput(Unit) { detectTapGestures {} }
                    .nestedScroll(scrolling)
                    .draggable(rememberDraggableState { drag(it) }, Orientation.Vertical, onDragStopped = { letGo(it) })
                    .semantics { paneTitle = sheet.title },
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                Spacer(Modifier.padding(top = 7.dp).size(36.dp, 5.dp).clip(CircleShape).drawBehind { drawRect(Color.White.copy(alpha = 0.3f)) })
                Header(sheet)
                Box(Modifier.weight(1f, fill = false).fillMaxWidth()) { CompositionLocalProvider(LocalIsOnSheet provides true, content = sheet.content) }
            }
        }
    }
}

@Composable
private fun Header(sheet: Sheet) {
    Box(Modifier.fillMaxWidth().heightIn(min = 60.dp).padding(horizontal = 12.dp, vertical = 6.dp)) {
        Pressable({ sheet.onDismiss() }, "Close", Modifier.align(Alignment.CenterStart).size(48.dp), haptic = true) {
            Box(Modifier.size(42.dp).glass(CircleShape, Glass.CLEAR), contentAlignment = Alignment.Center) {
                Icon(Icons.Rounded.Close, null, Modifier.size(21.dp), tint = Color.White)
            }
        }
        Text(
            sheet.title,
            Modifier.align(Alignment.Center).padding(horizontal = 64.dp).semantics { heading() },
            style = MaterialTheme.typography.titleMedium, textAlign = TextAlign.Center, maxLines = 2, overflow = TextOverflow.Ellipsis,
        )
        Box(Modifier.align(Alignment.CenterEnd)) { sheet.action?.invoke() }
    }
}
