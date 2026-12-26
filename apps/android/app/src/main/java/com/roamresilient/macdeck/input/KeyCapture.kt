package com.roamresilient.macdeck.input

import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import com.roamresilient.macdeck.link.MacSession

/** Takes typing from Android's keyboard and from an attached one. [onHidden] is called when the person puts the keyboard away. */
@Composable
fun KeyCapture(session: MacSession, showsKeyboard: Boolean, onHidden: () -> Unit, modifier: Modifier = Modifier) { TODO() }
