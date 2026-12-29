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
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.BookmarkAdd
import androidx.compose.material.icons.rounded.ContentCopy
import androidx.compose.material.icons.rounded.Edit
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.roamresilient.macdeck.app.LocalSession
import com.roamresilient.macdeck.app.SheetBody
import com.roamresilient.macdeck.design.GlassButton
import com.roamresilient.macdeck.design.GlassField
import com.roamresilient.macdeck.design.GlassSheet
import com.roamresilient.macdeck.design.Pressable
import com.roamresilient.macdeck.link.CommandText
import com.roamresilient.macdeck.link.MacRemote
import com.roamresilient.macdeck.link.SavedLists
import com.roamresilient.macdeck.link.SavedLists.Command

private sealed interface CommandPage {
    data class Output(val command: Command) : CommandPage
    /** Null for a new one. */
    data class Editor(val original: Command?) : CommandPage
}

/** Terminal commands on the Mac, saved or typed here, with their output. */
@Composable
fun CommandsSheet(onDismiss: () -> Unit) {
    val session = LocalSession.current
    // Not kept when the screen is locked: coming back must not run a command again.
    var page by remember { mutableStateOf<CommandPage?>(null) }
    var draft by rememberSaveable { mutableStateOf("") }
    LaunchedEffect(Unit) { session.refreshLists() }

    // Reads the draft when it's called: the keyboard's key can hold on to an earlier copy of this function.
    fun runDraft() {
        val typed = SavedLists.plain(draft)
        if (typed.isNotEmpty()) page = CommandPage.Output(Command(typed, typed))
    }

    GlassSheet("Commands", onDismiss, action = { RoundButton("New command", Icons.Rounded.Add) { page = CommandPage.Editor(null) } }) {
        SheetBody(14.dp) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                GlassField(draft, { draft = it }, "Type a command", Modifier.weight(1f), isAddress = true, onDone = ::runDraft)
                RoundButton("Run", Icons.Rounded.PlayArrow, SavedLists.plain(draft).isNotEmpty(), ::runDraft)
            }
            Text(
                "Runs in your home folder, without opening Terminal. Your Mac stops it after 20 seconds.",
                Modifier.fillMaxWidth().padding(horizontal = 4.dp), quiet, style = MaterialTheme.typography.bodySmall,
            )
            for (command in session.lists.content.commands) key(command.command) {
                Row(
                    Modifier.fillMaxWidth().background(faint, RoundedCornerShape(20.dp)).padding(start = 16.dp, end = 8.dp),
                    Arrangement.spacedBy(8.dp), Alignment.CenterVertically,
                ) {
                    Pressable({ page = CommandPage.Output(command) }, "Run ${command.name}", Modifier.weight(1f), haptic = true) {
                        Column(Modifier.fillMaxWidth().heightIn(min = 60.dp).padding(vertical = 10.dp), Arrangement.Center) {
                            Text(command.name, color = Color.White, style = MaterialTheme.typography.bodyLarge, maxLines = 1, overflow = TextOverflow.Ellipsis)
                            Text(command.command, color = quiet, style = MaterialTheme.typography.bodySmall, fontFamily = FontFamily.Monospace, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        }
                    }
                    RoundButton("Edit ${command.name}", Icons.Rounded.Edit) { page = CommandPage.Editor(command) }
                }
            }
        }
    }
    when (val shown = page) {
        is CommandPage.Output -> OutputSheet(shown.command) { page = null }
        is CommandPage.Editor -> EditorSheet(shown.original) { page = null }
        null -> Unit
    }
}

/** Runs a command once and shows what it printed. */
@Composable
private fun OutputSheet(command: Command, onDismiss: () -> Unit) {
    val session = LocalSession.current
    val clipboard = LocalClipboardManager.current
    var runs by remember { mutableIntStateOf(0) }
    var isRunning by remember { mutableStateOf(true) }
    var output by remember { mutableStateOf<MacRemote.Output?>(null) }
    var problem by remember { mutableStateOf<String?>(null) }
    val text = remember(output) { output?.let(CommandText::readable).orEmpty() }
    val isSaved = session.lists.content.commands.any { it.command == command.command }

    LaunchedEffect(runs) {
        isRunning = true
        output = null
        problem = null
        try {
            val remote = session.remote ?: throw MacRemote.Failure(MacRemote.UNREACHABLE)
            output = remote.run(command.command)
        } catch (error: MacRemote.Failure) {
            // The answer is lost, but the command may not be.
            problem = if (error.isUnreachable) "Your Mac didn't answer. The command may still have run." else error.message
        }
        isRunning = false
    }

    GlassSheet(command.name, onDismiss, action = { RoundButton("Run again", Icons.Rounded.Refresh, !isRunning) { runs += 1 } }) {
        SheetBody(14.dp) {
            Text(command.command, Modifier.fillMaxWidth(), quiet, style = MaterialTheme.typography.bodySmall, fontFamily = FontFamily.Monospace, maxLines = 4, overflow = TextOverflow.Ellipsis)
            if (isRunning) {
                Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                    Spinner(Modifier.size(20.dp))
                    Text("Running on ${session.mac?.name ?: "your Mac"}", color = Color.White)
                }
            }
            (problem ?: output?.let(CommandText::failure))?.let { Text(it, Modifier.fillMaxWidth(), Color.White, style = MaterialTheme.typography.titleSmall) }
            if (output != null) {
                Box(Modifier.fillMaxWidth().background(Color.Black.copy(alpha = 0.3f), RoundedCornerShape(20.dp)).padding(14.dp)) {
                    SelectionContainer {
                        Text(text.ifEmpty { "It printed nothing." }, color = if (text.isEmpty()) quiet else Color.White, style = MaterialTheme.typography.bodySmall, fontFamily = FontFamily.Monospace)
                    }
                }
                Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(8.dp)) {
                    if (text.isNotEmpty()) RoundButton("Copy output", Icons.Rounded.ContentCopy) { clipboard.setText(AnnotatedString(text)) }
                    if (!isSaved) RoundButton("Save command", Icons.Rounded.BookmarkAdd) { session.changeLists { it.saving(command, null) } }
                }
            }
        }
    }
}

@Composable
private fun EditorSheet(original: Command?, onDismiss: () -> Unit) {
    val session = LocalSession.current
    var name by rememberSaveable { mutableStateOf(original?.name.orEmpty()) }
    var command by rememberSaveable { mutableStateOf(original?.command.orEmpty()) }
    val plain = SavedLists.plain(command)

    GlassSheet(if (original == null) "New Command" else "Edit Command", onDismiss) {
        SheetBody(14.dp) {
            GlassField(name, { name = it }, "Name")
            GlassField(command, { command = it }, "Command", Modifier.heightIn(min = 104.dp, max = 220.dp), isAddress = true, singleLine = false)
            GlassButton("Save", {
                session.changeLists { it.saving(Command(name.trim().ifEmpty { plain }, plain), original) }
                onDismiss()
            }, Modifier.fillMaxWidth(), enabled = plain.isNotEmpty())
            if (original != null) {
                GlassButton("Delete", {
                    session.changeLists { lists -> lists.copy(commands = lists.commands.filter { it.command != original.command }) }
                    onDismiss()
                }, Modifier.fillMaxWidth(), isMain = false)
            }
        }
    }
}
