package com.roamresilient.macdeck.app

import androidx.compose.runtime.staticCompositionLocalOf
import com.roamresilient.macdeck.deck.FileBrowser
import com.roamresilient.macdeck.link.MacSession
import com.roamresilient.macdeck.stage.StageControls
import com.roamresilient.macdeck.store.Store

val LocalSession = staticCompositionLocalOf<MacSession> { error("No session") }
val LocalControls = staticCompositionLocalOf<StageControls> { error("No controls") }
val LocalFiles = staticCompositionLocalOf<Files> { error("No files") }
val LocalStore = staticCompositionLocalOf<Store> { error("No store") }

/** The Mac's files, and Android's own screens for picking what to send. */
class Files(val browser: FileBrowser, val pickPhotos: () -> Unit, val pickFiles: () -> Unit)
