package com.roamresilient.macdeck.app

import androidx.compose.runtime.staticCompositionLocalOf
import com.roamresilient.macdeck.link.MacSession
import com.roamresilient.macdeck.stage.StageControls
import com.roamresilient.macdeck.store.Store

val LocalSession = staticCompositionLocalOf<MacSession> { error("No session") }
val LocalControls = staticCompositionLocalOf<StageControls> { error("No controls") }
val LocalStore = staticCompositionLocalOf<Store> { error("No store") }
