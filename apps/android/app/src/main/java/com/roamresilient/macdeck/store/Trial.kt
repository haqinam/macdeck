package com.roamresilient.macdeck.store

import android.content.SharedPreferences

/**
 * The free week. Google Play has no free purchases, so MacDeck keeps the record itself.
 * [record] is backed up and follows a reinstall. [device] never leaves this device.
 */
class Trial(private val record: SharedPreferences, private val device: SharedPreferences) {
    /** Milliseconds, or null before it starts. */
    val used: Long? get() = if (record.contains("start")) record.getLong("used", 0) else null

    /** [clock] is the time of day, which can be changed. [uptime] can't be, but starts again with the device. */
    fun start(clock: Long, uptime: Long) {
        if (used != null) return
        record.edit().putLong("start", clock).putLong("used", 0).apply()
        device.edit().putLong("uptime", uptime).apply()
    }

    /** Only ever goes forward, so winding the clock back doesn't make the week longer. */
    fun check(clock: Long, uptime: Long) {
        val used = used ?: return
        val last = device.getLong("uptime", uptime)
        val passed = if (uptime >= last) uptime - last else uptime
        record.edit().putLong("used", maxOf(clock - record.getLong("start", clock), used + passed)).apply()
        device.edit().putLong("uptime", uptime).apply()
    }
}
