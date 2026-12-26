package com.roamresilient.macdeck.link

import android.content.Context
import kotlinx.coroutines.CoroutineScope

/** The live connection to the Mac: finds it, stays connected, and turns intent into messages. */
abstract class LiveSession(context: Context, scope: CoroutineScope, override val preferences: Preferences) : MacSession
