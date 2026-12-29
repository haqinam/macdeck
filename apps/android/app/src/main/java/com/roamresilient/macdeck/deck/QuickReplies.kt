package com.roamresilient.macdeck.deck

import androidx.compose.foundation.background
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.ArrowUpward
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Edit
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.roamresilient.macdeck.app.LocalControls
import com.roamresilient.macdeck.app.LocalSession
import com.roamresilient.macdeck.app.SheetBody
import com.roamresilient.macdeck.design.GlassField
import com.roamresilient.macdeck.design.GlassSheet
import com.roamresilient.macdeck.design.Pressable
import com.roamresilient.macdeck.link.MacSession
import com.roamresilient.macdeck.stage.StageControls

/** One tap types a reply on the Mac and sends it. Made for agents that wait for a word before they go on. */
@Composable
internal fun QuickReplies(edge: Dp) {
    val session = LocalSession.current
    val controls = LocalControls.current
    val isReady = session.phase == MacSession.Phase.Live && session.state?.paused != true
    Column(Modifier.alpha(if (isReady) 1f else 0.4f), Arrangement.spacedBy(6.dp)) {
        Row(Modifier.horizontalScroll(rememberScrollState()).padding(horizontal = edge), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
            for (reply in session.lists.content.replies) key(reply) {
                Pressable({ session.reply(reply) }, reply, enabled = isReady, haptic = true) {
                    Box(Modifier.heightIn(min = 44.dp).background(faint, CircleShape).padding(horizontal = 16.dp), Alignment.Center) {
                        Text(reply, Modifier.widthIn(max = 220.dp), Color.White, style = MaterialTheme.typography.titleSmall, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                }
            }
            RoundButton("Edit quick replies", Icons.Rounded.Edit) { controls.tool = StageControls.Tool.REPLIES }
        }
        Text(
            "Types into ${session.state?.activeApp?.name ?: "the front app"} and presses Return",
            Modifier.padding(horizontal = edge), quiet, style = MaterialTheme.typography.bodySmall, maxLines = 1, overflow = TextOverflow.Ellipsis,
        )
    }
}

/** Where the replies are changed. */
@Composable
fun RepliesSheet(onDismiss: () -> Unit) {
    val session = LocalSession.current
    var draft by rememberSaveable { mutableStateOf("") }
    // Return would send the first line on its own.
    fun reply() = draft.lines().joinToString(" ").trim()
    LaunchedEffect(Unit) { session.refreshLists() }

    // Reads the draft when it's called: the keyboard's key can hold on to an earlier copy of this function.
    fun add() {
        val reply = reply()
        if (reply.isEmpty()) return
        session.changeLists { lists -> lists.copy(replies = (listOf(reply) + lists.replies).distinct()) }
        draft = ""
    }

    GlassSheet("Quick Replies", onDismiss) {
        SheetBody(14.dp) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                GlassField(draft, { draft = it }, "New reply", Modifier.weight(1f), capitalizes = false, onDone = ::add)
                RoundButton("Add", Icons.Rounded.Add, reply().isNotEmpty(), ::add)
            }
            Text(
                "Tapping a reply types it into the app in front on your Mac and presses Return.",
                Modifier.fillMaxWidth().padding(horizontal = 4.dp), quiet, style = MaterialTheme.typography.bodySmall,
            )
            session.lists.content.replies.forEachIndexed { index, saved ->
                key(saved) {
                    Row(Modifier.fillMaxWidth().heightIn(min = 52.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                        Text(saved, Modifier.weight(1f).padding(start = 4.dp), Color.White, style = MaterialTheme.typography.bodyLarge)
                        if (index > 0) RoundButton("Move $saved up", Icons.Rounded.ArrowUpward) {
                            session.changeLists { lists ->
                                val at = lists.replies.indexOf(saved)
                                if (at < 1) lists else lists.copy(replies = lists.replies.toMutableList().apply { add(at - 1, removeAt(at)) })
                            }
                        }
                        RoundButton("Remove $saved", Icons.Rounded.Close) { session.changeLists { it.copy(replies = it.replies - saved) } }
                    }
                }
            }
        }
    }
}
