package com.roamresilient.macdeck.link

import android.content.SharedPreferences
import androidx.compose.runtime.MutableState
import androidx.compose.runtime.mutableStateOf
import kotlin.properties.ReadWriteProperty
import kotlin.reflect.KProperty

/** Settings that belong to this device. */
class Preferences(private val store: SharedPreferences) {

    var pointerSpeed by Saved(1f, { key, default -> store.getFloat(key, default) }, { key, value -> store.edit().putFloat(key, value).apply() })
    /** Whether touching the picture touches the Mac there, instead of moving its pointer. */
    var touchesDirectly by flag(false)
    var naturalScrolling by flag(true)
    var haptics by flag(true)
    var raisesKeyboard by flag(true)
    var smoothMotion by flag(true)
    /** Whether to be told when an app on the Mac is stuck waiting for permission. */
    var wantsAlerts by flag(true)
    var requiresUnlock by flag(false)
    var newestFilesFirst by flag(false)

    private fun flag(default: Boolean) =
        Saved(default, { key, value -> store.getBoolean(key, value) }, { key, value -> store.edit().putBoolean(key, value).apply() })

    private class Saved<T>(
        private val default: T,
        private val read: (String, T) -> T,
        private val write: (String, T) -> Unit,
    ) : ReadWriteProperty<Preferences, T> {
        private var state: MutableState<T>? = null

        private fun state(key: String) = state ?: mutableStateOf(read(key, default)).also { state = it }

        override fun getValue(thisRef: Preferences, property: KProperty<*>): T = state(property.name).value

        override fun setValue(thisRef: Preferences, property: KProperty<*>, value: T) {
            state(property.name).value = value
            write(property.name, value)
        }
    }
}
