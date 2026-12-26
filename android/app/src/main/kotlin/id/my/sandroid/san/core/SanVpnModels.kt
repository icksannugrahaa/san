package id.my.sandroid.san.core

import java.util.UUID

// MARK: - Connection Modes

enum class SanVpnMode(val activeProxyPort: Int) {
    DIRECT_WARP(SanVpnPorts.DEFAULT.manualMixedPort),
    VPN_GATE_MANUAL(SanVpnPorts.DEFAULT.manualMixedPort),
    VPN_GATE_AUTO_ROTATE(SanVpnPorts.DEFAULT.rotateMixedPort);

    val usesVpnGate: Boolean
        get() = this != DIRECT_WARP

    companion object {
        fun fromName(name: String?): SanVpnMode =
            entries.firstOrNull { it.name == name } ?: DIRECT_WARP
    }
}

enum class SanVpnAccountMode {
    CLOUDFLARE_WORKER,
    MANUAL_SUB;

    companion object {
        fun fromName(name: String?): SanVpnAccountMode =
            entries.firstOrNull { it.name == name } ?: CLOUDFLARE_WORKER
    }
}

// MARK: - Account Metadata (Non-Secret Only; secrets live in Android Keystore)

data class SanVpnAccount(
    val id: String = UUID.randomUUID().toString(),
    val label: String,
    val mode: SanVpnAccountMode = SanVpnAccountMode.CLOUDFLARE_WORKER,
    val accountId: String = "",
    val workerName: String = "san-warp",
    val kvNamespaceId: String = "",
    val workerUrl: String = "",
    val enabled: Boolean = true,
    val initialized: Boolean = false,
    val lastDeployAtMs: Long? = null,
    val lastSyncAtMs: Long? = null,
    val lastError: String? = null,
)

/** Secrets strictly encrypted inside Android Keystore via [id.my.sandroid.san.app.SanVpnSecureStore]. */
data class SanVpnAccountSecrets(
    val apiToken: String = "",
    val adminPassword: String = "",
    val subUrl: String = "",
)

// MARK: - Runtime State

enum class SanVpnState {
    OFF,
    STARTING,
    CONNECTED,
    STOPPING,
    ERROR;

    val isActive: Boolean
        get() = this == CONNECTED

    val isBusy: Boolean
        get() = this == STARTING || this == STOPPING
}

data class SanVpnExitInfo(
    val ip: String,
    val countryCode: String,
    val colo: String,
    val warpStatus: String,
)

data class SanVpnProxyNode(
    val rawName: String,
    val localizedName: String,
    val flag: String,
    val countryCode: String?,
    val isDirectWarp: Boolean,
    val isResidential: Boolean?,
    /** `null` = untested, `-1` = timeout/error, `>= 0` = latency in ms. */
    val delayMs: Int? = null,
)

data class SanVpnPorts(
    val controllerPort: Int = 19091,
    val manualMixedPort: Int = 17890,
    val rotateMixedPort: Int = 17891,
    val warpHttpPort: Int = 17892,
) {
    companion object {
        val DEFAULT = SanVpnPorts()
    }
}

// MARK: - VPN Gate Harvested Server

data class SanVpnGateServer(
    val hostname: String,
    val ip: String,
    val port: Int,
    val score: Int,
    val speed: Int,
    val countryLong: String,
    val countryShort: String,
    val isResidential: Boolean,
    val ca: String,
    val cert: String,
    val key: String,
    val cipher: String? = null,
    val auth: String? = null,
) {
    val endpointKey: String
        get() = "$ip:$port"
}

// MARK: - Mihomo Group Constants

object SanVpnGroupNames {
    const val WARP_AUTO = "⚡ 自动选择"
    const val WARP_SELECT = "🚀 节点选择"
    const val LANDING_SELECT = "🏠 落地选择"
    const val VPN_GATE_ROTATE = "VPNGate-Rotate"
    const val HEALTH_CHECK_URL = "https://www.gstatic.com/generate_204"
    const val TRACE_URL = "https://www.cloudflare.com/cdn-cgi/trace"
}
