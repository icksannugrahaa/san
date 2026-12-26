package id.my.sandroid.san.app

import android.content.Context
import android.net.Uri
import android.os.Handler
import android.os.Looper
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.core.content.FileProvider
import id.my.sandroid.san.core.SanVpnAccount
import id.my.sandroid.san.core.SanVpnAccountMode
import id.my.sandroid.san.core.SanVpnAccountSecrets
import id.my.sandroid.san.core.SanVpnCloudflareClient
import id.my.sandroid.san.core.SanVpnConfigCompiler
import id.my.sandroid.san.core.SanVpnExitInfo
import id.my.sandroid.san.core.SanVpnGateParser
import id.my.sandroid.san.core.SanVpnGateServer
import id.my.sandroid.san.core.SanVpnGroupNames
import id.my.sandroid.san.core.SanVpnMode
import id.my.sandroid.san.core.SanVpnNodeLocalizer
import id.my.sandroid.san.core.SanVpnPorts
import id.my.sandroid.san.core.SanVpnProxyNode
import id.my.sandroid.san.core.SanVpnRedactor
import id.my.sandroid.san.core.SanVpnState
import id.my.sandroid.san.core.SanVpnTraceParser
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.InetSocketAddress
import java.net.Proxy
import java.net.URL
import java.net.URLEncoder
import java.util.Locale
import java.util.UUID
import java.util.concurrent.Executors

/**
 * App-scoped state & orchestration for SAN VPN on Android.
 * Secrets stay strictly inside Android Keystore via [SanVpnSecureStore].
 */
class SanVpnController private constructor(private val appContext: Context) {
    private val store = SanVpnSecureStore(appContext)
    private val main = Handler(Looper.getMainLooper())
    private val io = Executors.newSingleThreadExecutor()
    private val ports = SanVpnPorts.DEFAULT

    var connectionState by mutableStateOf(SanVpnState.OFF)
        private set
    var mode by mutableStateOf(store.mode)
        private set
    var ipv6Enabled by mutableStateOf(store.ipv6Enabled)
        private set
    var onlyAlive by mutableStateOf(store.onlyAlive)
        private set
    var selectedExitNode by mutableStateOf(store.selectedExitNode)
        private set
    var accounts by mutableStateOf(store.loadAccounts())
        private set
    var nodes by mutableStateOf(listOf(SanVpnNodeLocalizer.localize(SanVpnGroupNames.WARP_SELECT)))
        private set
    var exitInfo by mutableStateOf<SanVpnExitInfo?>(null)
        private set
    var isSyncing by mutableStateOf(false)
        private set
    var isTestingLatency by mutableStateOf(false)
        private set
    var deployingAccountId by mutableStateOf<String?>(null)
        private set
    var statusMessage by mutableStateOf<String?>(null)
        private set
    var hasConfigFile by mutableStateOf(configFile().exists())
        private set

    val hasEmbeddedEngine: Boolean
        get() = SanVpnService.hasEmbeddedEngine(appContext)

    val displayedNodes: List<SanVpnProxyNode>
        get() = if (onlyAlive) nodes.filter { (it.delayMs ?: -1) >= 0 } else nodes

    private fun configFile(): File = File(File(appContext.filesDir, "vpn"), "config.yaml")
    private fun shareConfigFile(): File = File(File(appContext.cacheDir, "san_vpn"), "config.yaml")

    private fun collectAllSecrets(): List<String> {
        val list = mutableListOf<String>()
        for (a in accounts) {
            val s = store.loadSecrets(a.id)
            if (s.apiToken.isNotEmpty()) list.add(s.apiToken)
            if (s.adminPassword.isNotEmpty()) list.add(s.adminPassword)
            if (s.subUrl.isNotEmpty()) list.add(s.subUrl)
        }
        return list
    }

    private fun isIndonesian(): Boolean {
        val lang = Locale.getDefault().language.lowercase(Locale.ROOT)
        return lang == "id" || lang == "in"
    }

    // MARK: - Service Callbacks

    fun onServiceStateChanged(state: SanVpnState, message: String?) {
        main.post {
            connectionState = state
            if (message != null) statusMessage = message
            if (state == SanVpnState.OFF || state == SanVpnState.ERROR) {
                exitInfo = null
            }
        }
    }

    fun onServiceConnectedAsync() {
        io.execute {
            applyModeSelectionSync()
            refreshNodesFromControllerSync()
            probeExitInfoSync()
        }
    }

    // MARK: - Lifecycle Actions

    fun startAfterSync() {
        if (connectionState.isBusy || connectionState.isActive) return
        val enabledWithSub = accounts.filter { it.enabled && store.loadSecrets(it.id).subUrl.isNotEmpty() }
        if (enabledWithSub.isEmpty()) {
            val msg = if (isIndonesian()) {
                "Tambahkan & inisialisasi akun Cloudflare Worker atau /sub manual dulu."
            } else {
                "Add and initialize a Cloudflare Worker or manual /sub account first."
            }
            connectionState = SanVpnState.ERROR
            statusMessage = msg
            return
        }

        if (!hasEmbeddedEngine) {
            connectionState = SanVpnState.ERROR
            statusMessage = if (isIndonesian()) {
                "Binary libmihomo.so belum dibundel di APK ini. Gunakan Sync lalu Export YAML ke app Clash/Mihomo, atau jalankan scripts/fetch-mihomo-android.sh sebelum build."
            } else {
                "libmihomo.so is not bundled in this APK. Sync and export config.yaml, or run scripts/fetch-mihomo-android.sh before building."
            }
            return
        }

        connectionState = SanVpnState.STARTING
        statusMessage = if (isIndonesian()) "Menyinkronkan node…" else "Syncing nodes…"
        io.execute {
            val ok = syncConfigSync(reloadRunning = false)
            main.post {
                if (!ok) {
                    connectionState = SanVpnState.ERROR
                } else {
                    SanVpnService.start(appContext, mode.activeProxyPort)
                }
            }
        }
    }

    fun stop() {
        if (connectionState.isBusy) return
        connectionState = SanVpnState.STOPPING
        SanVpnService.stop(appContext)
    }

    // MARK: - Mode & Preferences

    fun updateMode(newMode: SanVpnMode) {
        if (newMode == mode) return
        mode = newMode
        store.mode = newMode
        if (connectionState.isActive) {
            SanVpnService.switchPort(appContext, newMode.activeProxyPort)
            io.execute {
                applyModeSelectionSync()
                probeExitInfoSync()
            }
        }
    }

    fun updateIpv6(enabled: Boolean) {
        ipv6Enabled = enabled
        store.ipv6Enabled = enabled
    }

    fun toggleOnlyAlive() {
        val next = !onlyAlive
        onlyAlive = next
        store.onlyAlive = next
    }

    fun selectExitNode(rawName: String) {
        selectedExitNode = rawName
        store.selectedExitNode = rawName
        if (rawName == SanVpnGroupNames.WARP_SELECT && mode.usesVpnGate) {
            mode = SanVpnMode.DIRECT_WARP
            store.mode = mode
        } else if (rawName != SanVpnGroupNames.WARP_SELECT && mode == SanVpnMode.DIRECT_WARP) {
            mode = SanVpnMode.VPN_GATE_MANUAL
            store.mode = mode
        }
        if (connectionState.isActive) {
            SanVpnService.switchPort(appContext, mode.activeProxyPort)
            io.execute {
                putProxySelectionSync(SanVpnGroupNames.LANDING_SELECT, rawName)
                probeExitInfoSync()
            }
        }
    }

    private fun applyModeSelectionSync() {
        when (mode) {
            SanVpnMode.DIRECT_WARP -> {
                main.post {
                    selectedExitNode = SanVpnGroupNames.WARP_SELECT
                    store.selectedExitNode = SanVpnGroupNames.WARP_SELECT
                }
                putProxySelectionSync(SanVpnGroupNames.LANDING_SELECT, SanVpnGroupNames.WARP_SELECT)
            }
            SanVpnMode.VPN_GATE_MANUAL -> {
                val target = if (selectedExitNode == SanVpnGroupNames.WARP_SELECT) {
                    nodes.firstOrNull { !it.isDirectWarp }?.rawName ?: selectedExitNode
                } else {
                    selectedExitNode
                }
                main.post {
                    selectedExitNode = target
                    store.selectedExitNode = target
                }
                putProxySelectionSync(SanVpnGroupNames.LANDING_SELECT, target)
            }
            SanVpnMode.VPN_GATE_AUTO_ROTATE -> Unit
        }
    }

    // MARK: - Sync & Reload

    fun syncAndReload() {
        if (isSyncing) return
        statusMessage = null
        io.execute {
            val ok = syncConfigSync(reloadRunning = connectionState.isActive)
            if (ok && connectionState.isActive) {
                applyModeSelectionSync()
                refreshNodesFromControllerSync()
                probeExitInfoSync()
            }
        }
    }

    private fun syncConfigSync(reloadRunning: Boolean): Boolean {
        main.post { isSyncing = true }
        try {
            val enabledAccounts = accounts.filter { it.enabled && store.loadSecrets(it.id).subUrl.isNotEmpty() }
            if (enabledAccounts.isEmpty()) {
                main.post {
                    statusMessage = if (isIndonesian()) {
                        "Tidak ada akun aktif dengan URL /sub."
                    } else {
                        "No active accounts with a subscription URL."
                    }
                }
                return false
            }

            val subYamls = mutableListOf<Pair<String, String>>()
            val rawYamls = mutableListOf<String>()
            var anyError: String? = null

            for (account in enabledAccounts) {
                val subUrl = store.loadSecrets(account.id).subUrl
                try {
                    val (code, body) = simpleGet(subUrl, timeoutMs = 25_000)
                    if (code !in 200..299 || !body.contains("proxies:")) {
                        throw IllegalStateException("HTTP $code")
                    }
                    subYamls.add(account.label to body)
                    rawYamls.add(body)
                    updateAccount(account.id) {
                        it.copy(lastSyncAtMs = System.currentTimeMillis(), lastError = null)
                    }
                } catch (e: Exception) {
                    val redacted = SanVpnRedactor.redact(e.message ?: "Sync failed", collectAllSecrets())
                    anyError = redacted
                    updateAccount(account.id) { it.copy(lastError = redacted) }
                }
            }

            if (subYamls.isEmpty()) {
                main.post { statusMessage = anyError ?: "Failed to fetch subscription YAML." }
                return false
            }

            // Non-fatal VPN Gate CSV harvest directly from vpngate.net
            val existingEndpoints = SanVpnConfigCompiler.extractEndpoints(rawYamls)
            var harvested = emptyList<SanVpnGateServer>()
            try {
                val (code, csv) = simpleGet(VPN_GATE_CSV_URL, timeoutMs = 20_000)
                if (code in 200..299 && csv.isNotEmpty()) {
                    harvested = SanVpnGateParser.parseCsv(csv, existingEndpoints, maxCount = 120)
                }
            } catch (_: Exception) {
            }

            val compiled = SanVpnConfigCompiler.compile(
                accountSubYamls = subYamls,
                harvestedVpnGate = harvested,
                ipv6Enabled = ipv6Enabled,
                ports = ports,
            )

            val dst = configFile()
            dst.parentFile?.mkdirs()
            val tmp = File(dst.parentFile, "config.${UUID.randomUUID()}.tmp")
            tmp.writeText(compiled.yaml, Charsets.UTF_8)
            tmp.renameTo(dst)

            val shareDst = shareConfigFile()
            shareDst.parentFile?.mkdirs()
            shareDst.writeText(compiled.yaml, Charsets.UTF_8)

            val existingDelays = nodes.associate { it.rawName to it.delayMs }
            val rebuilt = mutableListOf(
                SanVpnNodeLocalizer.localize(SanVpnGroupNames.WARP_SELECT)
                    .copy(delayMs = existingDelays[SanVpnGroupNames.WARP_SELECT]),
            )
            for (rawName in compiled.vpnGateProxyNames) {
                rebuilt.add(
                    SanVpnNodeLocalizer.localize(rawName)
                        .copy(delayMs = existingDelays[rawName]),
                )
            }

            main.post {
                nodes = rebuilt
                hasConfigFile = true
                if (rebuilt.none { it.rawName == selectedExitNode }) {
                    selectedExitNode = SanVpnGroupNames.WARP_SELECT
                    store.selectedExitNode = SanVpnGroupNames.WARP_SELECT
                }
            }

            if (reloadRunning) {
                reloadControllerConfigSync(dst.absolutePath)
            }
            return true
        } catch (e: Exception) {
            val msg = SanVpnRedactor.redact(e.message ?: "Failed to write config.yaml.", collectAllSecrets())
            main.post { statusMessage = msg }
            return false
        } finally {
            main.post { isSyncing = false }
        }
    }

    // MARK: - Latency Testing & Exit Probe

    fun testLatencies() {
        if (isTestingLatency) return
        if (!connectionState.isActive) {
            statusMessage = if (isIndonesian()) {
                "Nyalakan VPN (ON) dulu untuk menguji latency via Mihomo."
            } else {
                "Turn VPN ON first to test latency via Mihomo."
            }
            return
        }

        isTestingLatency = true
        io.execute {
            try {
                val encodedGroup = URLEncoder.encode(SanVpnGroupNames.LANDING_SELECT, "UTF-8").replace("+", "%20")
                val url = "http://127.0.0.1:${ports.controllerPort}/group/$encodedGroup/delay?timeout=10000&url=${SanVpnGroupNames.HEALTH_CHECK_URL}"
                val (code, body) = simpleGet(url, timeoutMs = 20_000)
                if (code !in 200..299) {
                    main.post { statusMessage = "Latency check failed (HTTP $code)." }
                    return@execute
                }
                val json = JSONObject(body)
                val updated = nodes.map { node ->
                    val rawVal = if (json.has(node.rawName)) json.optInt(node.rawName, -1) else -1
                    node.copy(delayMs = if (rawVal > 0) rawVal else -1)
                }.sortedWith(
                    compareBy<SanVpnProxyNode> { delayRank(it.delayMs) }
                        .thenBy { it.delayMs ?: Int.MAX_VALUE }
                        .thenByDescending { it.isDirectWarp }
                        .thenBy { it.localizedName.lowercase(Locale.ROOT) },
                )
                main.post {
                    nodes = updated
                    statusMessage = null
                }
            } catch (e: Exception) {
                main.post { statusMessage = "Latency test failed: ${e.message}" }
            } finally {
                main.post { isTestingLatency = false }
            }
        }
    }

    private fun delayRank(delay: Int?): Int = when {
        delay == null -> 1
        delay >= 0 -> 0
        else -> 2
    }

    fun probeExitInfo() {
        if (!connectionState.isActive) return
        io.execute { probeExitInfoSync() }
    }

    private fun probeExitInfoSync() {
        try {
            val proxy = Proxy(Proxy.Type.HTTP, InetSocketAddress("127.0.0.1", mode.activeProxyPort))
            val conn = (URL(SanVpnGroupNames.TRACE_URL).openConnection(proxy) as HttpURLConnection).apply {
                connectTimeout = 8_000
                readTimeout = 10_000
                requestMethod = "GET"
                setRequestProperty("User-Agent", SanVpnCloudflareClient.FIXED_USER_AGENT)
            }
            val text = try {
                if (conn.responseCode !in 200..299) return
                conn.inputStream.bufferedReader(Charsets.UTF_8).use { it.readText() }
            } finally {
                conn.disconnect()
            }
            val parsed = SanVpnTraceParser.parse(text) ?: return
            main.post { exitInfo = parsed }
        } catch (_: Exception) {
        }
    }

    // MARK: - Mihomo Controller Helpers

    private fun reloadControllerConfigSync(path: String) {
        try {
            val url = URL("http://127.0.0.1:${ports.controllerPort}/configs?force=true")
            val conn = (url.openConnection() as HttpURLConnection).apply {
                requestMethod = "PUT"
                connectTimeout = 3_000
                readTimeout = 10_000
                doOutput = true
                setRequestProperty("Content-Type", "application/json")
                outputStream.use { it.write(JSONObject().put("path", path).toString().toByteArray(Charsets.UTF_8)) }
            }
            try { conn.responseCode } finally { conn.disconnect() }
        } catch (_: Exception) {
        }
    }

    private fun putProxySelectionSync(group: String, target: String) {
        try {
            val encoded = URLEncoder.encode(group, "UTF-8").replace("+", "%20")
            val url = URL("http://127.0.0.1:${ports.controllerPort}/proxies/$encoded")
            val conn = (url.openConnection() as HttpURLConnection).apply {
                requestMethod = "PUT"
                connectTimeout = 3_000
                readTimeout = 5_000
                doOutput = true
                setRequestProperty("Content-Type", "application/json")
                outputStream.use { it.write(JSONObject().put("name", target).toString().toByteArray(Charsets.UTF_8)) }
            }
            try { conn.responseCode } finally { conn.disconnect() }
        } catch (_: Exception) {
        }
    }

    private fun refreshNodesFromControllerSync() {
        try {
            val encoded = URLEncoder.encode(SanVpnGroupNames.LANDING_SELECT, "UTF-8").replace("+", "%20")
            val (code, body) = simpleGet("http://127.0.0.1:${ports.controllerPort}/proxies/$encoded", timeoutMs = 5_000)
            if (code !in 200..299) return
            val json = JSONObject(body)
            val all = json.optJSONArray("all") ?: return
            val existingDelays = nodes.associate { it.rawName to it.delayMs }
            val nextNodes = buildList {
                for (i in 0 until all.length()) {
                    val raw = all.optString(i).takeIf { it.isNotEmpty() } ?: continue
                    add(SanVpnNodeLocalizer.localize(raw).copy(delayMs = existingDelays[raw]))
                }
            }
            val now = json.optString("now")
            main.post {
                nodes = nextNodes
                if (now.isNotEmpty() && mode != SanVpnMode.VPN_GATE_AUTO_ROTATE) {
                    selectedExitNode = now
                    store.selectedExitNode = now
                }
            }
        } catch (_: Exception) {
        }
    }

    // MARK: - Account CRUD & 1-Click Deploy

    fun saveAccount(
        id: String?,
        label: String,
        mode: SanVpnAccountMode,
        accountId: String,
        workerName: String,
        apiToken: String,
        manualSubUrl: String,
        enabled: Boolean,
    ) {
        val targetId = id ?: UUID.randomUUID().toString()
        val finalLabel = label.trim().ifEmpty {
            if (mode == SanVpnAccountMode.CLOUDFLARE_WORKER) workerName.trim().ifEmpty { "Worker" } else "Manual /sub"
        }
        val trimmedAccountId = accountId.trim()
        val trimmedWorker = workerName.trim().ifEmpty { "san-warp" }
        val trimmedToken = apiToken.trim()
        val trimmedSub = manualSubUrl.trim()

        val prevSecrets = store.loadSecrets(targetId)
        store.saveSecrets(
            targetId,
            prevSecrets.copy(
                apiToken = trimmedToken.ifEmpty { prevSecrets.apiToken },
                subUrl = trimmedSub.ifEmpty { prevSecrets.subUrl },
            ),
        )

        val current = accounts.toMutableList()
        val existingIdx = current.indexOfFirst { it.id == targetId }
        if (existingIdx >= 0) {
            val existing = current[existingIdx]
            current[existingIdx] = existing.copy(
                label = finalLabel,
                mode = mode,
                accountId = trimmedAccountId,
                workerName = trimmedWorker,
                enabled = enabled,
                initialized = existing.initialized || (mode == SanVpnAccountMode.MANUAL_SUB && trimmedSub.isNotEmpty()),
            )
        } else {
            current.add(
                SanVpnAccount(
                    id = targetId,
                    label = finalLabel,
                    mode = mode,
                    accountId = trimmedAccountId,
                    workerName = trimmedWorker,
                    enabled = enabled,
                    initialized = mode == SanVpnAccountMode.MANUAL_SUB && trimmedSub.isNotEmpty(),
                ),
            )
        }
        accounts = current
        store.saveAccounts(current)
    }

    fun toggleAccountEnabled(id: String) {
        updateAccount(id) { it.copy(enabled = !it.enabled) }
    }

    fun deleteAccount(id: String) {
        val next = accounts.filterNot { it.id == id }
        accounts = next
        store.saveAccounts(next)
        store.removeSecrets(id)
    }

    fun deployAndInitialize(accountId: String) {
        val account = accounts.firstOrNull { it.id == accountId } ?: return
        if (account.mode != SanVpnAccountMode.CLOUDFLARE_WORKER) return
        val secrets = store.loadSecrets(accountId)
        if (secrets.apiToken.isEmpty()) {
            updateAccount(accountId) { it.copy(lastError = "Missing Cloudflare API Token in Keystore.") }
            return
        }

        deployingAccountId = accountId
        statusMessage = "Deploying ${account.workerName}…"
        io.execute {
            try {
                val result = SanVpnCloudflareClient.deployAndInitialize(
                    accountId = account.accountId,
                    workerName = account.workerName,
                    apiToken = secrets.apiToken,
                    existingAdminPassword = secrets.adminPassword.ifEmpty { null },
                    existingKvNamespaceId = account.kvNamespaceId,
                )
                store.saveSecrets(
                    accountId,
                    secrets.copy(
                        adminPassword = result.adminPassword,
                        subUrl = result.subUrl,
                    ),
                )
                updateAccount(accountId) {
                    it.copy(
                        kvNamespaceId = result.kvNamespaceId,
                        workerUrl = result.workerUrl,
                        initialized = true,
                        lastDeployAtMs = System.currentTimeMillis(),
                        lastError = null,
                    )
                }
                main.post { statusMessage = "Deployed & initialized ${account.workerName}." }
            } catch (e: Exception) {
                val msg = SanVpnRedactor.redact(e.message ?: "Deploy failed", collectAllSecrets())
                updateAccount(accountId) { it.copy(lastError = msg) }
                main.post { statusMessage = msg }
            } finally {
                main.post { deployingAccountId = null }
            }
        }
    }

    fun exportConfigUri(): Uri? {
        val share = shareConfigFile()
        if (!share.exists()) {
            val src = configFile()
            if (!src.exists()) return null
            share.parentFile?.mkdirs()
            src.copyTo(share, overwrite = true)
        }
        return FileProvider.getUriForFile(appContext, "${appContext.packageName}.fileprovider", share)
    }

    private fun updateAccount(id: String, transform: (SanVpnAccount) -> SanVpnAccount) {
        main.post {
            val next = accounts.map { if (it.id == id) transform(it) else it }
            accounts = next
            store.saveAccounts(next)
        }
    }

    private fun simpleGet(url: String, timeoutMs: Int): Pair<Int, String> {
        val conn = (URL(url).openConnection() as HttpURLConnection).apply {
            requestMethod = "GET"
            connectTimeout = 15_000
            readTimeout = timeoutMs
            instanceFollowRedirects = true
            setRequestProperty("User-Agent", SanVpnCloudflareClient.FIXED_USER_AGENT)
        }
        return try {
            val code = conn.responseCode
            val stream = if (code in 200..299) conn.inputStream else conn.errorStream
            val body = stream?.bufferedReader(Charsets.UTF_8)?.use { it.readText() }.orEmpty()
            code to body
        } finally {
            conn.disconnect()
        }
    }

    companion object {
        private const val VPN_GATE_CSV_URL = "https://www.vpngate.net/api/iphone/"

        @Volatile private var instance: SanVpnController? = null

        fun get(context: Context): SanVpnController =
            instance ?: synchronized(this) {
                instance ?: SanVpnController(context.applicationContext).also { instance = it }
            }
    }
}
