package id.my.sandroid.san.app

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import id.my.sandroid.san.core.SanVpnAccount
import id.my.sandroid.san.core.SanVpnAccountMode
import id.my.sandroid.san.core.SanVpnAccountSecrets
import id.my.sandroid.san.core.SanVpnGroupNames
import id.my.sandroid.san.core.SanVpnMode
import org.json.JSONArray
import org.json.JSONObject
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Keeps SAN VPN account secrets (apiToken, adminPassword, subUrl) encrypted with an AES-256-GCM
 * key that never leaves the Android Keystore. Non-secret metadata & preferences live separately.
 */
class SanVpnSecureStore(context: Context) {
    private val secretPrefs = context.getSharedPreferences("san_vpn_secrets", Context.MODE_PRIVATE)
    private val metaPrefs = context.getSharedPreferences("san_vpn_meta", Context.MODE_PRIVATE)

    private fun key(): SecretKey {
        val ks = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (ks.getKey(ALIAS, null) as? SecretKey)?.let { return it }
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").apply {
            init(
                KeyGenParameterSpec.Builder(
                    ALIAS,
                    KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
                )
                    .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                    .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                    .setKeySize(256)
                    .build(),
            )
        }.generateKey()
    }

    // MARK: - Encrypted Per-Account Secrets

    fun saveSecrets(accountId: String, secrets: SanVpnAccountSecrets) {
        val plain = JSONObject()
            .put("apiToken", secrets.apiToken)
            .put("adminPassword", secrets.adminPassword)
            .put("subUrl", secrets.subUrl)
            .toString()
        val cipher = Cipher.getInstance("AES/GCM/NoPadding").apply { init(Cipher.ENCRYPT_MODE, key()) }
        val ct = cipher.doFinal(plain.toByteArray(Charsets.UTF_8))
        val blob = Base64.encodeToString(cipher.iv + ct, Base64.NO_WRAP)
        secretPrefs.edit().putString(secretKey(accountId), blob).apply()
    }

    fun loadSecrets(accountId: String): SanVpnAccountSecrets {
        val blob = secretPrefs.getString(secretKey(accountId), null) ?: return SanVpnAccountSecrets()
        return try {
            val raw = Base64.decode(blob, Base64.NO_WRAP)
            val cipher = Cipher.getInstance("AES/GCM/NoPadding").apply {
                init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, raw, 0, IV_BYTES))
            }
            val json = JSONObject(String(cipher.doFinal(raw, IV_BYTES, raw.size - IV_BYTES), Charsets.UTF_8))
            SanVpnAccountSecrets(
                apiToken = json.optString("apiToken"),
                adminPassword = json.optString("adminPassword"),
                subUrl = json.optString("subUrl"),
            )
        } catch (_: Exception) {
            removeSecrets(accountId)
            SanVpnAccountSecrets()
        }
    }

    fun removeSecrets(accountId: String) {
        secretPrefs.edit().remove(secretKey(accountId)).apply()
    }

    // MARK: - Non-Secret Accounts Metadata

    fun saveAccounts(accounts: List<SanVpnAccount>) {
        val arr = JSONArray()
        for (a in accounts) {
            arr.put(
                JSONObject()
                    .put("id", a.id)
                    .put("label", a.label)
                    .put("mode", a.mode.name)
                    .put("accountId", a.accountId)
                    .put("workerName", a.workerName)
                    .put("kvNamespaceId", a.kvNamespaceId)
                    .put("workerUrl", a.workerUrl)
                    .put("enabled", a.enabled)
                    .put("initialized", a.initialized)
                    .put("lastDeployAtMs", a.lastDeployAtMs ?: JSONObject.NULL)
                    .put("lastSyncAtMs", a.lastSyncAtMs ?: JSONObject.NULL)
                    .put("lastError", a.lastError ?: JSONObject.NULL),
            )
        }
        metaPrefs.edit().putString(KEY_ACCOUNTS, arr.toString()).apply()
    }

    fun loadAccounts(): List<SanVpnAccount> {
        val raw = metaPrefs.getString(KEY_ACCOUNTS, null) ?: return emptyList()
        return try {
            val arr = JSONArray(raw)
            buildList {
                for (i in 0 until arr.length()) {
                    val o = arr.optJSONObject(i) ?: continue
                    val id = o.optString("id").takeIf { it.isNotEmpty() } ?: continue
                    add(
                        SanVpnAccount(
                            id = id,
                            label = o.optString("label", "Account"),
                            mode = SanVpnAccountMode.fromName(o.optString("mode")),
                            accountId = o.optString("accountId"),
                            workerName = o.optString("workerName", "san-warp"),
                            kvNamespaceId = o.optString("kvNamespaceId"),
                            workerUrl = o.optString("workerUrl"),
                            enabled = o.optBoolean("enabled", true),
                            initialized = o.optBoolean("initialized", false),
                            lastDeployAtMs = if (o.isNull("lastDeployAtMs")) null else o.optLong("lastDeployAtMs"),
                            lastSyncAtMs = if (o.isNull("lastSyncAtMs")) null else o.optLong("lastSyncAtMs"),
                            lastError = if (o.isNull("lastError")) null else o.optString("lastError"),
                        ),
                    )
                }
            }
        } catch (_: Exception) {
            emptyList()
        }
    }

    // MARK: - Preferences

    var mode: SanVpnMode
        get() = SanVpnMode.fromName(metaPrefs.getString(KEY_MODE, null))
        set(value) = metaPrefs.edit().putString(KEY_MODE, value.name).apply()

    var ipv6Enabled: Boolean
        get() = metaPrefs.getBoolean(KEY_IPV6, false)
        set(value) = metaPrefs.edit().putBoolean(KEY_IPV6, value).apply()

    var onlyAlive: Boolean
        get() = metaPrefs.getBoolean(KEY_ONLY_ALIVE, false)
        set(value) = metaPrefs.edit().putBoolean(KEY_ONLY_ALIVE, value).apply()

    var selectedExitNode: String
        get() = metaPrefs.getString(KEY_SELECTED_EXIT, null) ?: SanVpnGroupNames.WARP_SELECT
        set(value) = metaPrefs.edit().putString(KEY_SELECTED_EXIT, value).apply()

    private fun secretKey(accountId: String) = "acct_$accountId"

    private companion object {
        const val ALIAS = "san_vpn_key"
        const val IV_BYTES = 12
        const val KEY_ACCOUNTS = "accounts_v1"
        const val KEY_MODE = "mode_v1"
        const val KEY_IPV6 = "ipv6_v1"
        const val KEY_ONLY_ALIVE = "only_alive_v1"
        const val KEY_SELECTED_EXIT = "selected_exit_v1"
    }
}
