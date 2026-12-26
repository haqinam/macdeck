package com.roamresilient.macdeck.design

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.vector.ImageVector

/** Always dark, with white as the only accent. Wraps the whole app. */
@Composable
fun MacDeckTheme(content: @Composable () -> Unit) { content() }

/** CLEAR lets the light through and is for the trackpad. SMOKED keeps white legends readable. SOLID is for sheets. */
enum class Glass { CLEAR, SMOKED, SOLID }

/** A pane of glass, lit from the picture above it. It clips to [shape]. */
@Composable
fun Modifier.glass(shape: Shape, glass: Glass = Glass.SMOKED): Modifier = this

/** The Mac's own colors spilling from its screen onto the controls. [horizon] is the bottom edge of the picture, as a fraction of the height. */
@Composable
fun Ambience(colors: List<Color>, horizon: Float, modifier: Modifier = Modifier, isSideways: Boolean = false) {}

/** The app icon's own light: sky, violet, rose, amber, twice. */
val dawn: List<Color> = emptyList()

/** A line of light that shows how the connection feels. It takes the size it's given. */
@Composable
fun LightLine(modifier: Modifier = Modifier) {}

/** MacDeck's mark. 0 is folded shut, 1 is standing open. */
@Composable
fun FoldMark(openness: Float, modifier: Modifier = Modifier) {}

/** Something to press that shrinks under the finger. No ripple. [haptic] gives a light tick if the person has haptics on. */
@Composable
fun Pressable(
    onClick: () -> Unit,
    label: String,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    haptic: Boolean = false,
    onLongClick: (() -> Unit)? = null,
    content: @Composable BoxScope.() -> Unit,
) { Box(modifier, content = content) }

/** A wide capsule button. The main one is white glass with black text, others are smoked. */
@Composable
fun GlassButton(title: String, onClick: () -> Unit, modifier: Modifier = Modifier, isMain: Boolean = true, icon: ImageVector? = null, enabled: Boolean = true, isBusy: Boolean = false) {}

/** A glass sheet that rises from the bottom, or sits in the middle of a wide window. It handles back and insets. */
@Composable
fun GlassSheet(title: String, onDismiss: () -> Unit, action: (@Composable () -> Unit)? = null, content: @Composable () -> Unit) {}

@Composable
fun GlassSwitch(checked: Boolean, onChange: (Boolean) -> Unit, label: String, modifier: Modifier = Modifier) {}

/** A thin slider with a white thumb. */
@Composable
fun GlassSlider(value: Float, onChange: (Float) -> Unit, range: ClosedFloatingPointRange<Float>, label: String, modifier: Modifier = Modifier) {}

/** Two or more choices in one capsule, with the chosen one lit white. */
@Composable
fun <T> GlassPicker(options: List<Pair<T, String>>, selected: T, onSelect: (T) -> Unit, modifier: Modifier = Modifier) {}

/** One line of text to type in, on glass. */
@Composable
fun GlassField(value: String, onChange: (String) -> Unit, placeholder: String, modifier: Modifier = Modifier, isNumber: Boolean = false, isAddress: Boolean = false, singleLine: Boolean = true, onDone: (() -> Unit)? = null) {}

/** Whether the person has turned animations off in Android's settings. */
@Composable
fun reducesMotion(): Boolean = false
