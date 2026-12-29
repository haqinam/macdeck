package com.roamresilient.macdeck.link

import android.view.Surface
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.unit.IntSize
import com.roamresilient.macdeck.input.Modifier as Key

/**
 * The connection to the Mac, as the screens see it. Every property is Compose state unless it says otherwise,
 * and everything is called on the main thread.
 */
interface MacSession {
    sealed interface Phase {
        data object Unpaired : Phase
        data object Connecting : Phase
        data object Live : Phase
        /** [since] is in `SystemClock.elapsedRealtime()` milliseconds. */
        data class Lost(val since: Long) : Phase
        data object Rejected : Phase
    }

    data class Route(val isDirect: Boolean, val relay: String)

    /** The Mac's pointer. Its size and hot spot are in the Mac's points. */
    data class PointerImage(val image: ImageBitmap, val width: Float, val height: Float, val hotX: Float, val hotY: Float)

    enum class Button(val wire: String) { LEFT("left"), RIGHT("right"), MIDDLE("middle") }

    val preferences: Preferences
    val lists: SavedLists
    /** The Mac's files and commands. Null until it has been reached once. */
    val remote: MacRemote?

    val mac: SavedMac?
    /** Whether this is the pretend Mac inside the app. It's never saved, so opening the app again starts over. */
    val isSample: Boolean
    val phase: Phase
    val state: MacState?
    /** Round trip in milliseconds. */
    val latency: Double?
    val route: Route?
    /** The screen's average colors: four across the top half, then four across the bottom. All black until the Mac sends them. */
    val glow: List<Color>
    val pictureSize: IntSize
    val pointerImage: PointerImage?
    val notice: String?
    /** Null until the Mac has said, and on Macs with an older MacDeck. */
    val assistant: AssistantStatus?
    /** What macOS is asking on the Mac's screen right now. */
    val dialogs: List<MacDialog>
    /** Whether the Mac can't be reached because it restarted, shut down or logged out. */
    val hasLeft: Boolean
    /** Goes up each time a click lands in a text field on the Mac. */
    val textFocusCount: Int
    var playsSound: Boolean

    /** Where the pointer is, from 0 to 1 on both axes. Not state: [onPointer] is called on every change instead. */
    val pointer: Vec
    var onPointer: ((Vec) -> Unit)?

    /** Where the picture is drawn. Null, before a surface is destroyed, waits until the decoder has let go of it. */
    fun setVideoSurface(surface: Surface?)

    /** Throws [MacFinder.PairingException], whose message is for the person. */
    suspend fun pair(address: String, pin: String)
    fun visitSample()
    fun forgetMac()
    fun becomeActive()
    fun resignActive()
    fun retryNow()
    fun show(text: String, seconds: Double = 2.5)

    /** In the Mac's points. */
    fun movePointer(dx: Double, dy: Double)
    fun placePointer(at: Vec)
    fun click(button: Button = Button.LEFT, count: Int = 1)
    fun press(button: Button = Button.LEFT, count: Int = 1)
    fun release(button: Button = Button.LEFT, count: Int = 1)
    fun scroll(dx: Double, dy: Double)
    fun gesture(name: String)
    fun shortcut(name: String)

    /** Modifiers held on screen. One tap applies to the next key, two taps stay on. */
    val latched: Set<Key>
    val locked: Set<Key>
    val activeModifiers: Set<Key> get() = latched + locked
    fun toggle(modifier: Key)
    fun tapKey(code: String, extra: Set<Key> = emptySet())
    fun hardwareKey(code: String, isDown: Boolean, modifiers: Set<Key>)
    fun type(text: String)
    /** Types into whatever the Mac has in front, then presses Return. */
    fun reply(text: String)
    fun typePath(path: String)

    fun refreshLists()
    fun changeLists(edit: (SavedLists.Content) -> SavedLists.Content)

    fun startTask(text: String, place: AssistantStatus.Place?)
    fun guideTask(text: String)
    fun pauseTask()
    fun resumeTask()
    fun stopTask()
    fun clearTask()
    fun answer(ask: AssistantStatus.Ask, text: String)
    fun decide(ask: AssistantStatus.Ask, allows: Boolean, forWholeTask: Boolean = false)
    fun answer(dialog: MacDialog, button: MacDialog.Button)

    fun activate(app: MacState.App)
    fun hide(app: MacState.App)
    fun quit(app: MacState.App)
    fun launch(app: MacState.InstalledApp)
    fun tile(layout: String)
    fun media(action: String)
    fun setVolume(value: Int)
    fun setBrightness(value: Int)
    fun lockMac()
    fun setKeepAwake(on: Boolean)
    fun setDarkMode(on: Boolean)
    fun showDisplay(index: Int)
    fun copyFromMac()
    fun pasteToMac(text: String)
    suspend fun reachability(): Reachability.Answer
    suspend fun icon(app: MacState.App): ImageBitmap?
    suspend fun icon(app: MacState.InstalledApp): ImageBitmap?
}
