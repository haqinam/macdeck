package com.roamresilient.macdeck.link

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import android.util.Log
import kotlinx.coroutines.asCoroutineDispatcher
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.security.GeneralSecurityException
import java.security.KeyStore
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** A paired Mac and every address it might answer at. */
data class SavedMac(val name: String, val token: String, val addresses: List<String>, val lastWorking: String? = null) {
    /** Best first: whichever worked last, then the order they were learned in. */
    val candidates get() = (listOfNotNull(lastWorking) + addresses).distinct()

    fun json(): String = JSONObject()
        .put("name", name)
        .put("token", token)
        .put("addresses", JSONArray(addresses))
        .put("lastWorking", lastWorking.orEmpty())
        .toString()

    companion object {
        fun read(text: String): SavedMac {
            val json = JSONObject(text)
            val addresses = json.getJSONArray("addresses")
            return SavedMac(
                name = json.getString("name"),
                token = json.getString("token"),
                addresses = List(addresses.length(), addresses::getString),
                lastWorking = json.text("lastWorking").ifEmpty { null },
            )
        }
    }
}

/**
 * Keeps the pairing encrypted with a key that never leaves the device, since its token gives full control of the Mac.
 * The key store can be slow, so all of the work happens on a thread of its own, in order.
 */
class MacStore(context: Context) {
    private val store = context.getSharedPreferences("pairing", Context.MODE_PRIVATE)
    private val worker = ThreadPoolExecutor(1, 1, 5, TimeUnit.SECONDS, LinkedBlockingQueue()).apply { allowCoreThreadTimeOut(true) }

    /** Whether a pairing was saved, even if it can't be read right now. */
    val isPaired get() = store.contains(ENTRY)

    /** Null if there is none or it can't be read. A failed read deletes nothing, because the next one may work. */
    suspend fun load(): SavedMac? = withContext(worker.asCoroutineDispatcher()) {
        try {
            store.getString(ENTRY, null)?.let(::open)
        } catch (error: Exception) {
            Log.w(TAG, "The pairing can't be read right now", error)
            null
        }
    }

    fun save(mac: SavedMac) = worker.execute {
        try {
            store.edit().putString(ENTRY, seal(mac)).commit()
        } catch (error: Exception) {
            Log.w(TAG, "The pairing couldn't be saved", error)
        }
    }

    fun forget() = worker.execute { store.edit().clear().commit() }

    private fun open(entry: String): SavedMac? {
        val sealed = Base64.decode(entry, Base64.NO_WRAP)
        val key = keys().getKey(ALIAS, null) ?: return null
        val cipher = Cipher.getInstance(CIPHER)
        cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(128, sealed, 0, IV))
        return SavedMac.read(String(cipher.doFinal(sealed, IV, sealed.size - IV)))
    }

    private fun seal(mac: SavedMac): String {
        val cipher = Cipher.getInstance(CIPHER)
        try {
            cipher.init(Cipher.ENCRYPT_MODE, keys().getKey(ALIAS, null) ?: makeKey())
        } catch (error: GeneralSecurityException) {
            // A key can break for good. There is something new to save, so nothing is lost by replacing it.
            cipher.init(Cipher.ENCRYPT_MODE, makeKey())
        }
        return Base64.encodeToString(cipher.iv + cipher.doFinal(mac.json().toByteArray()), Base64.NO_WRAP)
    }

    private fun keys() = KeyStore.getInstance(PROVIDER).apply { load(null) }

    private fun makeKey(): SecretKey = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, PROVIDER).run {
        init(
            KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .build()
        )
        generateKey()
    }

    private companion object {
        const val TAG = "MacDeckPairing"
        const val ENTRY = "mac"
        const val PROVIDER = "AndroidKeyStore"
        const val ALIAS = "macdeck.pairing"
        const val CIPHER = "AES/GCM/NoPadding"
        const val IV = 12
    }
}
