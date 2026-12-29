package com.roamresilient.macdeck

import android.content.pm.ActivityInfo
import android.content.res.Configuration
import android.graphics.Color
import android.os.Build
import android.os.Bundle
import android.view.WindowManager.LayoutParams
import androidx.activity.ComponentActivity
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.SystemBarStyle
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.viewModels
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.SideEffect
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import com.roamresilient.macdeck.app.AppModel
import com.roamresilient.macdeck.app.Files
import com.roamresilient.macdeck.app.LocalControls
import com.roamresilient.macdeck.app.LocalFiles
import com.roamresilient.macdeck.app.LocalSession
import com.roamresilient.macdeck.app.LocalStore
import com.roamresilient.macdeck.app.RootView
import com.roamresilient.macdeck.app.isPaired
import com.roamresilient.macdeck.design.MacDeckTheme

class MainActivity : ComponentActivity() {
    private val model: AppModel by viewModels()
    private val pin = registerForActivityResult(ActivityResultContracts.StartActivityForResult()) {
        model.lock.finish(it.resultCode == RESULT_OK)
    }
    // Here rather than on the stage, because the app may lock itself while one of these is open.
    private val photos = registerForActivityResult(ActivityResultContracts.PickMultipleVisualMedia(20)) { model.files.send(it) }
    private val documents = registerForActivityResult(ActivityResultContracts.OpenMultipleDocuments()) { model.files.send(it) }
    private val files by lazy {
        Files(
            model.files,
            pickPhotos = { photos.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) },
            pickFiles = { documents.launch(arrayOf("*/*")) },
        )
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val bars = SystemBarStyle.dark(Color.TRANSPARENT)
        enableEdgeToEdge(bars, bars)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            window.attributes = window.attributes.apply { layoutInDisplayCutoutMode = LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS }
        }
        hideBars()
        suitDisplay()

        setContent {
            // Before Android 12, back would end the app and its connection.
            BackHandler(enabled = Build.VERSION.SDK_INT < Build.VERSION_CODES.S) { moveTaskToBack(true) }
            val staysAwake = !model.lock.isLocked && model.session.isPaired && model.store.isOpen
            val isPrivate = model.preferences.requiresUnlock
            SideEffect {
                setFlag(LayoutParams.FLAG_KEEP_SCREEN_ON, staysAwake)
                // Keeps the Mac out of the app switcher.
                setFlag(LayoutParams.FLAG_SECURE, isPrivate)
            }
            CompositionLocalProvider(
                LocalSession provides model.session,
                LocalControls provides model.controls,
                LocalStore provides model.store,
                LocalFiles provides files,
            ) {
                MacDeckTheme { RootView(isLocked = model.lock.isLocked, onUnlock = { model.lock.unlock(this, pin::launch) }) }
            }
        }
    }

    override fun onStart() {
        super.onStart()
        model.show()
    }

    override fun onResume() {
        super.onResume()
        model.lock.arrive(this, model.preferences.requiresUnlock, pin::launch)
    }

    override fun onStop() {
        super.onStop()
        if (!isChangingConfigurations) model.hide()
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        // The two screens of a foldable can differ.
        suitDisplay()
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        // Dialogs and Android's own screens can bring the bars back.
        if (hasFocus) hideBars()
    }

    private fun hideBars() = WindowCompat.getInsetsController(window, window.decorView).run {
        systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
        hide(WindowInsetsCompat.Type.systemBars())
    }

    /** The display's fastest mode at the resolution it already has, and all of its colors. */
    private fun suitDisplay() {
        @Suppress("DEPRECATION")
        val screen = (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) display else windowManager.defaultDisplay) ?: return
        val now = screen.mode
        val fastest = screen.supportedModes
            .filter { it.physicalWidth == now.physicalWidth && it.physicalHeight == now.physicalHeight }
            .maxByOrNull { it.refreshRate } ?: now
        if (window.attributes.preferredDisplayModeId != fastest.modeId) {
            window.attributes = window.attributes.apply { preferredDisplayModeId = fastest.modeId }
        }
        window.colorMode =
            if (resources.configuration.isScreenWideColorGamut) ActivityInfo.COLOR_MODE_WIDE_COLOR_GAMUT else ActivityInfo.COLOR_MODE_DEFAULT
    }

    private fun setFlag(flag: Int, isOn: Boolean) = if (isOn) window.addFlags(flag) else window.clearFlags(flag)
}
