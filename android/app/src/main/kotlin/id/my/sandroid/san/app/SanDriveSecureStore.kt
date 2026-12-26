package id.my.sandroid.san.app

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import id.my.sandroid.san.core.SanDriveClient
import id.my.sandroid.san.core.SanDriveConfig
import org.json.JSONObject
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Keeps the SanDrive config (including the secret bearer token) encrypted with an AES-256-GCM key
 * that never leaves the Android Keystore.
 */
class SanDriveSecureStore(context: Context) {
    private val prefs = context.getSharedPreferences("san_drive", Context.MODE_PRIVATE)

    private fun key(): SecretKey {
        val ks = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (ks.getKey(ALIAS, null) as? SecretKey)?.let { return it }
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").apply {
            init(
                KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                    .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                    .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                    .setKeySize(256)
                    .build(),
            )
        }.generateKey()
    }

    fun save(config: SanDriveConfig) {
        val plain = JSONObject()
            .put("baseUrl", config.baseUrl.trim())
            .put("token", config.token.trim())
            .put("rootPrefix", SanDriveClient.normalizePath(config.rootPrefix))
            .toString()
        val cipher = Cipher.getInstance("AES/GCM/NoPadding").apply { init(Cipher.ENCRYPT_MODE, key()) }
        val ct = cipher.doFinal(plain.toByteArray(Charsets.UTF_8))
        prefs.edit().putString(PREF, Base64.encodeToString(cipher.iv + ct, Base64.NO_WRAP)).apply()
    }

    fun load(): SanDriveConfig? {
        val blob = prefs.getString(PREF, null) ?: return null
        return try {
            val raw = Base64.decode(blob, Base64.NO_WRAP)
            val cipher = Cipher.getInstance("AES/GCM/NoPadding").apply {
                init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, raw, 0, IV_BYTES))
            }
            val json = JSONObject(String(cipher.doFinal(raw, IV_BYTES, raw.size - IV_BYTES), Charsets.UTF_8))
            val baseUrl = json.optString("baseUrl").trim()
            val token = json.optString("token").trim()
            if (baseUrl.isEmpty() || token.isEmpty()) return null
            val rootPrefix = json.optString("rootPrefix", SanDriveConfig.DEFAULT_ROOT_PREFIX)
            SanDriveConfig(baseUrl = baseUrl, token = token, rootPrefix = rootPrefix)
        } catch (_: Exception) {
            clear()
            null
        }
    }

    fun clear() = prefs.edit().remove(PREF).apply()

    private companion object {
        const val ALIAS = "san_drive_key"
        const val PREF = "config"
        const val IV_BYTES = 12
    }
}
