package com.roamresilient.macdeck.link

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import org.json.JSONArray
import org.json.JSONObject
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** A paired Mac and every address it might answer at. */
data class SavedMac(val name: String, val token: String, val addresses: List<String>, val lastWorking: String? = null) {
    /** Best first: whichever worked last, then the order they were learned in. */
    val candidates get() = (listOfNotNull(lastWorking) + addresses).distinct()
}

/** Keeps the pairing encrypted with a key that never leaves the device, since its token gives full control of the Mac. */
class MacStore(context: Context) {
    private val store = context.getSharedPreferences("pairing", Context.MODE_PRIVATE)

    fun load(): SavedMac? = runCatching {
        val sealed = Base64.decode(store.getString("mac", null) ?: return null, Base64.NO_WRAP)
        val cipher = Cipher.getInstance(CIPHER)
        cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, sealed, 0, IV))
        val json = JSONObject(String(cipher.doFinal(sealed, IV, sealed.size - IV)))
        val addresses = json.getJSONArray("addresses")
        SavedMac(
            name = json.getString("name"),
            token = json.getString("token"),
            addresses = (0 until addresses.length()).map(addresses::getString),
            lastWorking = json.optString("lastWorking").ifEmpty { null },
        )
    }.getOrNull()

    fun save(mac: SavedMac?) {
        if (mac == null) {
            store.edit().clear().apply()
            return
        }
        val json = JSONObject()
            .put("name", mac.name)
            .put("token", mac.token)
            .put("addresses", JSONArray(mac.addresses))
            .put("lastWorking", mac.lastWorking.orEmpty())
        val cipher = Cipher.getInstance(CIPHER)
        cipher.init(Cipher.ENCRYPT_MODE, key())
        val sealed = cipher.iv + cipher.doFinal(json.toString().toByteArray())
        store.edit().putString("mac", Base64.encodeToString(sealed, Base64.NO_WRAP)).apply()
    }

    private fun key(): SecretKey {
        val keys = KeyStore.getInstance(PROVIDER).apply { load(null) }
        (keys.getKey(ALIAS, null) as? SecretKey)?.let { return it }
        val purposes = KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, PROVIDER).run {
            init(
                KeyGenParameterSpec.Builder(ALIAS, purposes)
                    .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                    .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                    .build()
            )
            generateKey()
        }
    }

    private companion object {
        const val PROVIDER = "AndroidKeyStore"
        const val ALIAS = "macdeck.pairing"
        const val CIPHER = "AES/GCM/NoPadding"
        const val IV = 12
    }
}
