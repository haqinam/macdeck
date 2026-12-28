package com.roamresilient.macdeck.link

import org.json.JSONObject

/** The parts of the Mac's state the app shows. */
data class MacState(
    val paused: Boolean,
    val activeDisplayIndex: Int,
    val displays: List<Display>,
    val volume: Int,
    val muted: Boolean,
    val brightness: Int,
    val caffeinate: Boolean,
    val battery: Battery,
    val runningApps: List<App>,
    val installedApps: List<InstalledApp>,
    val permissions: Permissions,
    val hostname: String = "",
    val darkMode: Boolean = false,
) {
    data class Display(val index: Int, val name: String, val width: Double, val height: Double, val scale: Double) {
        /** Size in the points that pointer movement is measured in. */
        val pointWidth get() = width / maxOf(scale, 1.0)
        val pointHeight get() = height / maxOf(scale, 1.0)
    }

    data class App(val name: String, val bundleId: String, val isActive: Boolean, val isHidden: Boolean) {
        val id get() = bundleId.ifEmpty { name }
    }

    data class InstalledApp(val name: String, val path: String)
    data class Battery(val present: Boolean, val percent: Int, val charging: Boolean)
    data class Permissions(val screenRecording: Boolean, val accessibility: Boolean)

    val activeDisplay get() = displays.firstOrNull { it.index == activeDisplayIndex } ?: displays.firstOrNull()

    /** The one that typing goes to. */
    val activeApp get() = runningApps.firstOrNull { it.isActive }

    companion object {
        /** Anything missing gets a harmless value, so a newer or older Mac app still works. */
        fun read(json: JSONObject): MacState {
            val battery = json.optJSONObject("battery") ?: JSONObject()
            val permissions = json.optJSONObject("permissions") ?: JSONObject()
            return MacState(
                paused = json.optBoolean("paused"),
                activeDisplayIndex = json.optInt("activeDisplayIndex"),
                displays = json.optJSONArray("displays").objects {
                    Display(it.optInt("index"), it.text("name"), it.optDouble("width", 0.0), it.optDouble("height", 0.0), it.optDouble("scale", 1.0))
                },
                volume = json.optInt("volume", 50),
                muted = json.optBoolean("muted"),
                brightness = json.optInt("brightness", 50),
                caffeinate = json.optBoolean("caffeinate"),
                battery = Battery(battery.optBoolean("present"), battery.optInt("percent"), battery.optBoolean("charging")),
                runningApps = json.optJSONArray("runningApps").objects {
                    App(it.text("name"), it.text("bundleId"), it.optBoolean("isActive"), it.optBoolean("isHidden"))
                },
                installedApps = json.optJSONArray("installedApps").objects { InstalledApp(it.text("name"), it.text("path")) },
                permissions = Permissions(permissions.optBoolean("screenRecording", true), permissions.optBoolean("accessibility", true)),
                hostname = json.text("hostname"),
                darkMode = json.optBoolean("darkMode"),
            )
        }
    }
}
