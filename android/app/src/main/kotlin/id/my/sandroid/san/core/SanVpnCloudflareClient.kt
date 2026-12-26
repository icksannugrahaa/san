package id.my.sandroid.san.core

import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.security.SecureRandom
import java.util.UUID

data class SanVpnDeployResult(
    val kvNamespaceId: String,
    val workerUrl: String,
    val adminPassword: String,
    val subUrl: String,
)

class SanVpnCloudflareException(message: String) : Exception(message)

/**
 * Pure JDK client for 1-click deployment and auto-initialization of CMToolbox/Warp.yaml
 * Cloudflare Workers. Zero extra Gradle dependencies.
 */
object SanVpnCloudflareClient {
    const val WORKER_SOURCE_URL = "https://raw.githubusercontent.com/CMToolbox/Warp.yaml/main/_worker.js"

    /**
     * Fixed User-Agent required across /api/login, /api/reg, and /api/subtoken because the Worker
     * derives its session key from md5(password + host + ua).
     */
    const val FIXED_USER_AGENT = "SAN-VPN/1.0"
    const val COMPATIBILITY_DATE = "2024-11-06"

    private const val PASSWORD_CHARS = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_"
    private val rng = SecureRandom()

    fun generateStrongPassword(length: Int = 28): String =
        buildString(length) {
            repeat(length) { append(PASSWORD_CHARS[rng.nextInt(PASSWORD_CHARS.length)]) }
        }

    fun deployAndInitialize(
        accountId: String,
        workerName: String,
        apiToken: String,
        existingAdminPassword: String?,
        existingKvNamespaceId: String,
    ): SanVpnDeployResult {
        val trimmedAccountId = accountId.trim()
        val trimmedWorkerName = workerName.trim()
        val trimmedToken = apiToken.trim()
        val baseSecrets = listOfNotNull(trimmedToken, existingAdminPassword?.takeIf { it.isNotEmpty() })

        if (trimmedAccountId.isEmpty() || trimmedWorkerName.isEmpty() || trimmedToken.isEmpty()) {
            throw SanVpnCloudflareException("Account ID, Worker Name, and API Token are required.")
        }

        val workerJs = fetchWorkerScript()
        val kvTitle = "$trimmedWorkerName-kv"
        val kvId = ensureKvNamespace(trimmedAccountId, trimmedToken, kvTitle, existingKvNamespaceId, baseSecrets)
        val adminPassword = if (!existingAdminPassword.isNullOrEmpty()) existingAdminPassword else generateStrongPassword()
        val allSecrets = baseSecrets + adminPassword

        uploadWorkerScript(
            accountId = trimmedAccountId,
            workerName = trimmedWorkerName,
            apiToken = trimmedToken,
            kvNamespaceId = kvId,
            adminPassword = adminPassword,
            workerJs = workerJs,
            secrets = allSecrets,
        )

        val workerUrl = enableAndResolveWorkerUrl(trimmedAccountId, trimmedWorkerName, trimmedToken, allSecrets)
        val subUrl = initializeWorkerWithRetry(workerUrl, adminPassword, allSecrets)

        return SanVpnDeployResult(
            kvNamespaceId = kvId,
            workerUrl = workerUrl,
            adminPassword = adminPassword,
            subUrl = subUrl,
        )
    }

    private fun fetchWorkerScript(): String {
        val (code, body, _) = httpRequest(
            url = WORKER_SOURCE_URL,
            method = "GET",
            connectTimeoutMs = 15_000,
            readTimeoutMs = 30_000,
        )
        if (code !in 200..299 || !body.contains("handleSub")) {
            throw SanVpnCloudflareException("Could not download valid CMToolbox/Warp.yaml _worker.js (HTTP $code).")
        }
        return body
    }

    private fun ensureKvNamespace(
        accountId: String,
        apiToken: String,
        title: String,
        preferredId: String,
        secrets: List<String>,
    ): String {
        val listUrl = "https://api.cloudflare.com/client/v4/accounts/$accountId/storage/kv/namespaces?per_page=100"
        val listJson = cfJsonRequest(listUrl, "GET", apiToken, null, secrets)
        val results = listJson.optJSONArray("result")
        if (results != null) {
            for (i in 0 until results.length()) {
                val obj = results.optJSONObject(i) ?: continue
                val id = obj.optString("id")
                if (preferredId.isNotEmpty() && id == preferredId) return preferredId
            }
            for (i in 0 until results.length()) {
                val obj = results.optJSONObject(i) ?: continue
                if (obj.optString("title") == title) {
                    val id = obj.optString("id")
                    if (id.isNotEmpty()) return id
                }
            }
        }

        val createUrl = "https://api.cloudflare.com/client/v4/accounts/$accountId/storage/kv/namespaces"
        val body = JSONObject().put("title", title).toString()
        val createJson = cfJsonRequest(createUrl, "POST", apiToken, body, secrets)
        val id = createJson.optJSONObject("result")?.optString("id").orEmpty()
        if (id.isEmpty()) {
            throw SanVpnCloudflareException("Cloudflare did not return a KV namespace ID.")
        }
        return id
    }

    private fun uploadWorkerScript(
        accountId: String,
        workerName: String,
        apiToken: String,
        kvNamespaceId: String,
        adminPassword: String,
        workerJs: String,
        secrets: List<String>,
    ) {
        val bindings = JSONArray()
            .put(JSONObject().put("type", "kv_namespace").put("name", "KV").put("namespace_id", kvNamespaceId))
            .put(JSONObject().put("type", "secret_text").put("name", "ADMIN").put("text", adminPassword))
        val metadata = JSONObject()
            .put("main_module", "_worker.js")
            .put("compatibility_date", COMPATIBILITY_DATE)
            .put("bindings", bindings)
            .toString()

        val boundary = "----SANVPNBoundary${UUID.randomUUID().toString().replace("-", "")}"
        val out = ByteArrayOutputStream()
        fun writeStr(s: String) = out.write(s.toByteArray(Charsets.UTF_8))

        writeStr("--$boundary\r\n")
        writeStr("Content-Disposition: form-data; name=\"metadata\"; filename=\"metadata.json\"\r\n")
        writeStr("Content-Type: application/json\r\n\r\n")
        writeStr(metadata)
        writeStr("\r\n")

        writeStr("--$boundary\r\n")
        writeStr("Content-Disposition: form-data; name=\"_worker.js\"; filename=\"_worker.js\"\r\n")
        writeStr("Content-Type: application/javascript+module\r\n\r\n")
        writeStr(workerJs)
        writeStr("\r\n--$boundary--\r\n")

        val url = "https://api.cloudflare.com/client/v4/accounts/$accountId/workers/scripts/$workerName"
        val (code, body, _) = httpRequest(
            url = url,
            method = "PUT",
            headers = mapOf(
                "Authorization" to "Bearer $apiToken",
                "Content-Type" to "multipart/form-data; boundary=$boundary",
            ),
            bodyBytes = out.toByteArray(),
            connectTimeoutMs = 20_000,
            readTimeoutMs = 60_000,
        )
        if (code !in 200..299) {
            val msg = parseCfError(body, "HTTP $code")
            throw SanVpnCloudflareException(SanVpnRedactor.redact("Worker upload failed: $msg", secrets))
        }
    }

    private fun enableAndResolveWorkerUrl(
        accountId: String,
        workerName: String,
        apiToken: String,
        secrets: List<String>,
    ): String {
        val enableUrl = "https://api.cloudflare.com/client/v4/accounts/$accountId/workers/scripts/$workerName/subdomain"
        cfJsonRequest(enableUrl, "POST", apiToken, JSONObject().put("enabled", true).toString(), secrets)

        val subUrl = "https://api.cloudflare.com/client/v4/accounts/$accountId/workers/subdomain"
        val json = cfJsonRequest(subUrl, "GET", apiToken, null, secrets)
        val subdomain = json.optJSONObject("result")?.optString("subdomain").orEmpty()
        if (subdomain.isEmpty()) {
            throw SanVpnCloudflareException("Could not resolve account workers.dev subdomain. Ensure it is registered in Cloudflare.")
        }
        return "https://$workerName.$subdomain.workers.dev"
    }

    fun initializeWorkerWithRetry(
        workerUrl: String,
        adminPassword: String,
        secrets: List<String>,
    ): String {
        var lastError: Exception = SanVpnCloudflareException("Worker initialization failed.")
        for (attempt in 1..3) {
            try {
                return initializeWorkerOnce(workerUrl, adminPassword, secrets)
            } catch (e: Exception) {
                lastError = e
                if (attempt < 3) Thread.sleep(2_000L)
            }
        }
        throw lastError
    }

    private fun initializeWorkerOnce(
        workerUrl: String,
        adminPassword: String,
        secrets: List<String>,
    ): String {
        val base = workerUrl.trimEnd('/')

        // 1. POST /api/login
        val (loginCode, loginBody, loginHeaders) = httpRequest(
            url = "$base/api/login",
            method = "POST",
            headers = mapOf("Content-Type" to "application/json"),
            bodyBytes = JSONObject().put("password", adminPassword).toString().toByteArray(Charsets.UTF_8),
        )
        if (loginCode !in 200..299) {
            throw SanVpnCloudflareException(
                SanVpnRedactor.redact("Login failed (HTTP $loginCode): ${loginBody.take(160)}", secrets),
            )
        }
        val cookieHeader = extractCookieHeader(loginHeaders)
        val authHeaders = if (cookieHeader.isNotEmpty()) mapOf("Cookie" to cookieHeader) else emptyMap()

        // 2. POST /api/reg {"stage":"all"}
        val (regCode, regBody, _) = httpRequest(
            url = "$base/api/reg",
            method = "POST",
            headers = authHeaders + ("Content-Type" to "application/json"),
            bodyBytes = JSONObject().put("stage", "all").toString().toByteArray(Charsets.UTF_8),
            readTimeoutMs = 60_000,
        )
        if (regCode !in 200..299) {
            throw SanVpnCloudflareException(
                SanVpnRedactor.redact("WARP registration failed (HTTP $regCode): ${regBody.take(160)}", secrets),
            )
        }

        // 3. GET /api/subtoken
        val (tokenCode, tokenBody, _) = httpRequest(
            url = "$base/api/subtoken",
            method = "GET",
            headers = authHeaders,
        )
        if (tokenCode !in 200..299) {
            throw SanVpnCloudflareException(
                SanVpnRedactor.redact("Fetching sub token failed (HTTP $tokenCode): ${tokenBody.take(160)}", secrets),
            )
        }

        try {
            val json = JSONObject(tokenBody)
            for (key in listOf("subUrl", "url", "sub")) {
                val candidate = json.optString(key)
                if (candidate.startsWith("http")) return candidate
            }
            val token = json.optString("token")
            if (token.isNotEmpty()) return "$base/sub?token=$token"
            val dataObj = json.optJSONObject("data")
            if (dataObj != null) {
                val candidate = dataObj.optString("url")
                if (candidate.startsWith("http")) return candidate
                val nestedToken = dataObj.optString("token")
                if (nestedToken.isNotEmpty()) return "$base/sub?token=$nestedToken"
            }
        } catch (_: Exception) {
            val raw = tokenBody.trim()
            if (raw.startsWith("http")) return raw
        }
        throw SanVpnCloudflareException("Worker did not return a subscription URL from /api/subtoken.")
    }

    private fun extractCookieHeader(headers: Map<String, List<String>>): String {
        val rawValues = headers.entries
            .filter { it.key != null && it.key.equals("Set-Cookie", ignoreCase = true) }
            .flatMap { it.value }
        val pairs = mutableListOf<String>()
        for (raw in rawValues) {
            val firstSegment = raw.substringBefore(';').trim()
            if (firstSegment.contains('=')) {
                val name = firstSegment.substringBefore('=').lowercase()
                if (name !in setOf("expires", "path", "domain", "max-age", "samesite")) {
                    pairs.add(firstSegment)
                }
            }
        }
        return pairs.joinToString("; ")
    }

    private fun cfJsonRequest(
        url: String,
        method: String,
        apiToken: String,
        body: String?,
        secrets: List<String>,
    ): JSONObject {
        val headers = mutableMapOf("Authorization" to "Bearer $apiToken")
        val bodyBytes = if (body != null) {
            headers["Content-Type"] = "application/json"
            body.toByteArray(Charsets.UTF_8)
        } else {
            null
        }
        val (code, respBody, _) = httpRequest(url, method, headers, bodyBytes)
        val json = try { JSONObject(respBody) } catch (_: Exception) { JSONObject() }
        val success = json.optBoolean("success", code in 200..299)
        if (code !in 200..299 || !success) {
            val msg = parseCfError(respBody, "HTTP $code")
            throw SanVpnCloudflareException(SanVpnRedactor.redact("Cloudflare API error: $msg", secrets))
        }
        return json
    }

    private fun parseCfError(body: String, fallback: String): String {
        return try {
            val errors = JSONObject(body).optJSONArray("errors")
            val first = errors?.optJSONObject(0) ?: return fallback
            val code = first.opt("code")?.toString().orEmpty()
            val message = first.optString("message", fallback)
            if (code.isEmpty()) message else "[$code] $message"
        } catch (_: Exception) {
            fallback
        }
    }

    private fun httpRequest(
        url: String,
        method: String,
        headers: Map<String, String> = emptyMap(),
        bodyBytes: ByteArray? = null,
        connectTimeoutMs: Int = 15_000,
        readTimeoutMs: Int = 25_000,
    ): Triple<Int, String, Map<String, List<String>>> {
        val conn = (URL(url).openConnection() as HttpURLConnection).apply {
            requestMethod = method
            connectTimeout = connectTimeoutMs
            readTimeout = readTimeoutMs
            instanceFollowRedirects = true
            setRequestProperty("User-Agent", FIXED_USER_AGENT)
            for ((k, v) in headers) setRequestProperty(k, v)
            if (bodyBytes != null) {
                doOutput = true
                outputStream.use { it.write(bodyBytes) }
            }
        }
        return try {
            val code = conn.responseCode
            val stream = if (code in 200..299) conn.inputStream else conn.errorStream
            val body = stream?.bufferedReader(Charsets.UTF_8)?.use { it.readText() }.orEmpty()
            Triple(code, body, conn.headerFields.orEmpty())
        } finally {
            conn.disconnect()
        }
    }
}
