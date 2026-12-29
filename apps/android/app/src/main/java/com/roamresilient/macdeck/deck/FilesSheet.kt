package com.roamresilient.macdeck.deck

import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.Context
import android.content.Intent
import android.text.format.DateUtils
import android.text.format.Formatter
import android.webkit.MimeTypeMap
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.ArrowBack
import androidx.compose.material.icons.rounded.ChevronRight
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.ContentCopy
import androidx.compose.material.icons.rounded.Description
import androidx.compose.material.icons.rounded.DesktopWindows
import androidx.compose.material.icons.rounded.Folder
import androidx.compose.material.icons.rounded.FolderZip
import androidx.compose.material.icons.rounded.Image
import androidx.compose.material.icons.rounded.Keyboard
import androidx.compose.material.icons.rounded.MoreVert
import androidx.compose.material.icons.rounded.Movie
import androidx.compose.material.icons.rounded.PhotoLibrary
import androidx.compose.material.icons.rounded.Schedule
import androidx.compose.material.icons.rounded.Share
import androidx.compose.material.icons.rounded.SortByAlpha
import androidx.compose.material.icons.rounded.Storage
import androidx.compose.material.icons.rounded.Upload
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.core.content.FileProvider
import com.roamresilient.macdeck.app.LocalFiles
import com.roamresilient.macdeck.app.LocalSession
import com.roamresilient.macdeck.design.GlassField
import com.roamresilient.macdeck.design.GlassSheet
import com.roamresilient.macdeck.design.Pressable
import com.roamresilient.macdeck.link.MacRemote.Companion.typedPath
import com.roamresilient.macdeck.link.MacRemote.Entry
import java.time.Instant
import java.time.format.DateTimeParseException

/** The Mac's folders. Files open here, and photos and files can be sent there. */
@Composable
fun FilesSheet(onDismiss: () -> Unit) {
    val files = LocalFiles.current
    val browser = files.browser
    val session = LocalSession.current
    val context = LocalContext.current
    var search by remember(browser.place) { mutableStateOf("") }
    val isBusy = browser.transfer != null

    LaunchedEffect(Unit) { browser.open() }
    LaunchedEffect(browser.ready) {
        val copy = browser.ready ?: return@LaunchedEffect
        browser.ready = null
        if (!context.show(copy)) browser.warning = "No app on this phone opens that kind of file."
    }

    /** Closes the sheet, so it's plain to see where the text went. */
    fun type(paths: List<String>) {
        paths.forEach(session::typePath)
        browser.sent = emptyList()
        onDismiss()
    }

    GlassSheet(browser.place.name, onDismiss, action = { SendMenu(enabled = browser.folder != null && !isBusy, files.pickPhotos, files.pickFiles) }) {
        // Leaving the folder would send things to the wrong place.
        BackHandler(browser.places.size > 1) { if (!isBusy) browser.goBack() }
        Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(10.dp)) {
            Row(Modifier.padding(horizontal = 20.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                if (browser.places.size > 1) RoundButton("Back", Icons.Rounded.ArrowBack, !isBusy) { browser.goBack() }
                GlassField(search, { search = it }, "Search this folder", Modifier.weight(1f), isAddress = true)
                val newestFirst = session.preferences.newestFilesFirst
                RoundButton(
                    if (newestFirst) "Sort by name" else "Sort newest first",
                    if (newestFirst) Icons.Rounded.SortByAlpha else Icons.Rounded.Schedule,
                ) { session.preferences.newestFilesFirst = !newestFirst }
                if (browser.places.size == 1) RoundButton("Drives", Icons.Rounded.Storage, !isBusy) { browser.enter(FileBrowser.DRIVES) }
            }
            Banner(browser, ::type)
            Listing(browser, search.trim(), !isBusy, ::type, onDismiss)
        }
    }
}

/** Hands the copy to another app. False if there is none for it. */
private fun Context.show(copy: FileBrowser.Copy): Boolean {
    val uri = FileProvider.getUriForFile(this, "$packageName.copies", copy.file)
    val type = MimeTypeMap.getSingleton().getMimeTypeFromExtension(copy.file.extension.lowercase()) ?: "application/octet-stream"
    val intent = if (copy.isShared) {
        val send = Intent(Intent.ACTION_SEND).setType(type).putExtra(Intent.EXTRA_STREAM, uri)
        send.clipData = ClipData.newRawUri("", uri)
        Intent.createChooser(send.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION), null)
    } else {
        Intent(Intent.ACTION_VIEW).setDataAndType(uri, type).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    }
    return try {
        startActivity(intent)
        true
    } catch (error: ActivityNotFoundException) {
        false
    }
}

@Composable
private fun SendMenu(enabled: Boolean, onPhotos: () -> Unit, onFiles: () -> Unit) {
    var isOpen by remember { mutableStateOf(false) }
    Box {
        RoundButton("Send to Mac", Icons.Rounded.Upload, enabled) { isOpen = true }
        GlassMenu(
            isOpen, { isOpen = false },
            MenuItem("Send Photos", Icons.Rounded.PhotoLibrary, onClick = onPhotos),
            MenuItem("Send Files", Icons.Rounded.Folder, onClick = onFiles),
        )
    }
}

/** What is on its way, what to do with what just arrived on the Mac, or what went wrong. */
@Composable
private fun Banner(browser: FileBrowser, type: (List<String>) -> Unit) {
    val transfer = browser.transfer
    val sent = browser.sent
    val warning = browser.warning
    if (transfer == null && sent.isEmpty() && warning == null) return
    Row(
        Modifier.padding(horizontal = 20.dp).fillMaxWidth().background(faint, RoundedCornerShape(20.dp)).padding(start = 16.dp, top = 6.dp, end = 6.dp, bottom = 6.dp),
        Arrangement.spacedBy(10.dp), Alignment.CenterVertically,
    ) {
        when {
            transfer != null -> {
                Column(Modifier.weight(1f), Arrangement.spacedBy(8.dp)) {
                    Text(transfer.title, color = Color.White, style = MaterialTheme.typography.bodyMedium, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Box(
                        Modifier.fillMaxWidth().height(4.dp).clip(CircleShape)
                            .drawBehind {
                                drawRect(Color.White.copy(alpha = 0.2f))
                                drawRect(Color.White, size = Size(size.width * transfer.progress, size.height))
                            }
                            .semantics { progressBarRangeInfo = ProgressBarRangeInfo(transfer.progress, 0f..1f) },
                    )
                }
                RoundButton("Cancel", Icons.Rounded.Close, onClick = transfer::cancel)
            }
            warning != null -> {
                Text(warning, Modifier.weight(1f), Color.White, style = MaterialTheme.typography.bodyMedium)
                RoundButton("Dismiss", Icons.Rounded.Close) { browser.warning = null }
            }
            else -> {
                Text(if (sent.size == 1) "Sent to your Mac" else "${sent.size} files sent to your Mac", Modifier.weight(1f), Color.White, style = MaterialTheme.typography.bodyMedium)
                val title = if (sent.size == 1) "Type Path" else "Type Paths"
                Pressable({ type(sent) }, title, haptic = true) {
                    Box(Modifier.heightIn(min = 44.dp).background(Color.White, CircleShape).padding(horizontal = 16.dp), Alignment.Center) {
                        Text(title, color = Color.Black, style = MaterialTheme.typography.labelLarge)
                    }
                }
                RoundButton("Dismiss", Icons.Rounded.Close) { browser.sent = emptyList() }
            }
        }
    }
}

@Composable
private fun Listing(browser: FileBrowser, search: String, enabled: Boolean, type: (List<String>) -> Unit, onDismiss: () -> Unit) {
    val folder = browser.folder
    val newestFirst = LocalSession.current.preferences.newestFilesFirst
    val entries = remember(folder, search, newestFirst) {
        val found = folder?.entries.orEmpty().filter { it.name.contains(search, ignoreCase = true) }
        if (newestFirst) found.sortedByDescending { it.modifiedAt } else found
    }
    Box(Modifier.fillMaxWidth().height(480.dp), Alignment.Center) {
        val problem = browser.problem ?: folder?.problem
        when {
            problem != null -> Column(Modifier.padding(28.dp), Arrangement.spacedBy(16.dp), Alignment.CenterHorizontally) {
                Text(problem, color = quiet, textAlign = TextAlign.Center, style = MaterialTheme.typography.bodyLarge)
                Pressable(browser::reload, "Try Again") {
                    Text("Try Again", Modifier.background(faint, CircleShape).padding(horizontal = 22.dp, vertical = 14.dp), Color.White)
                }
            }
            folder == null -> Spinner(Modifier.size(28.dp))
            entries.isEmpty() -> Text(
                if (search.isNotEmpty()) "No Results for \u201C$search\u201D" else "Nothing here. If you expected files, your Mac may not let MacDeck see this folder.",
                Modifier.padding(28.dp), quiet, textAlign = TextAlign.Center, style = MaterialTheme.typography.bodyLarge,
            )
            else -> LazyColumn(Modifier.matchParentSize(), contentPadding = PaddingValues(start = 20.dp, end = 12.dp, bottom = 20.dp)) {
                items(entries, { it.path }) { FileRow(it, enabled, browser, type, onDismiss) }
            }
        }
    }
}

@Composable
private fun FileRow(entry: Entry, enabled: Boolean, browser: FileBrowser, type: (List<String>) -> Unit, onDismiss: () -> Unit) {
    val context = LocalContext.current
    val clipboard = LocalClipboardManager.current
    var showsMenu by remember { mutableStateOf(false) }
    val detail = remember(entry) { entry.detail(context) }
    Row(verticalAlignment = Alignment.CenterVertically) {
        Pressable(
            { if (entry.isDirectory) browser.enter(FileBrowser.Place(entry.name, entry.path)) else browser.fetch(entry, isShared = false) },
            listOf(entry.name, detail).joinToString(", "), Modifier.weight(1f), enabled, onLongClick = { showsMenu = true },
        ) {
            Row(Modifier.fillMaxWidth().heightIn(min = 60.dp).padding(vertical = 8.dp), Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
                Icon(entry.icon, null, Modifier.size(26.dp), if (entry.isDirectory) Color.White else quiet)
                Column(Modifier.weight(1f)) {
                    Text(entry.name, color = Color.White, style = MaterialTheme.typography.bodyLarge, maxLines = 2, overflow = TextOverflow.Ellipsis)
                    Text(detail, color = quiet, style = MaterialTheme.typography.bodySmall, maxLines = 1)
                }
                if (entry.isDirectory) Icon(Icons.Rounded.ChevronRight, null, Modifier.size(20.dp), quiet)
            }
        }
        Box {
            Pressable({ showsMenu = true }, "More for ${entry.name}", enabled = enabled) {
                Box(Modifier.size(44.dp), Alignment.Center) { Icon(Icons.Rounded.MoreVert, null, Modifier.size(20.dp), quiet) }
            }
            GlassMenu(showsMenu, { showsMenu = false }, *listOfNotNull(
                if (entry.isDirectory) null else MenuItem("Share", Icons.Rounded.Share) { browser.fetch(entry, isShared = true) },
                if (typedPath(entry.path) == null) null else MenuItem("Type Path on Mac", Icons.Rounded.Keyboard) { type(listOf(entry.path)) },
                MenuItem("Copy Path", Icons.Rounded.ContentCopy) { clipboard.setText(AnnotatedString(entry.path)) },
                MenuItem("Show in Finder", Icons.Rounded.DesktopWindows) { browser.showInFinder(entry, onDismiss) },
            ).toTypedArray())
        }
    }
}

private fun Entry.detail(context: Context): String {
    val date = try {
        DateUtils.getRelativeTimeSpanString(Instant.parse(modifiedAt).toEpochMilli()).toString()
    } catch (error: DateTimeParseException) {
        null
    }
    return listOfNotNull(if (isDirectory) null else Formatter.formatShortFileSize(context, size), date).joinToString(", ")
}

private val Entry.icon: ImageVector
    get() = if (isDirectory) Icons.Rounded.Folder else when (name.substringAfterLast('.', "").lowercase()) {
        "png", "jpg", "jpeg", "heic", "gif", "webp", "tiff", "svg" -> Icons.Rounded.Image
        "mov", "mp4", "m4v", "webm", "mkv" -> Icons.Rounded.Movie
        "zip", "gz", "tgz", "tar", "dmg", "7z" -> Icons.Rounded.FolderZip
        else -> Icons.Rounded.Description
    }

@Composable
internal fun RoundButton(label: String, icon: ImageVector, enabled: Boolean = true, onClick: () -> Unit) {
    Pressable(onClick, label, enabled = enabled, haptic = true) {
        Box(Modifier.size(44.dp).background(faint, CircleShape), Alignment.Center) {
            Icon(icon, null, Modifier.size(21.dp), if (enabled) Color.White else Color.White.copy(alpha = 0.35f))
        }
    }
}
