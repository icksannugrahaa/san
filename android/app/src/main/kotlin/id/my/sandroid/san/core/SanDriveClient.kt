package id.my.sandroid.san.core

import org.json.JSONObject
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.nio.charset.StandardCharsets

/**
 * Configuration for connecting to a SanDrive gateway.
 * Always persist `token` in Android Keystore via [id.my.sandroid.san.app.SanDriveSecureStore].
 */
data class SanDriveConfig(
    val baseUrl: String,
    val token: String,
    val rootPrefix: String = "/san",
    val chunkSize: Int = DEFAULT_CHUNK_SIZE,
) {
    companion object {
        const val DEFAULT_BASE_URL = "https://sandrive.sandroid.my.id"
        const val DEFAULT_ROOT_PREFIX = "/san"
        const val DEFAULT_CHUNK_SIZE = 8 * 1024 * 1024
    }
}

data class SanDriveNode(
    val id: String,
    val parentId: String? = null,
    val path: String,
    val name: String,
    val nodeType: String,
    val sizeBytes: Long = 0L,
    val mimeType: String? = null,
    val updatedAt: String? = null,
) {
    val isDirectory: Boolean get() = nodeType == "dir"

    companion object {
        fun fromJson(obj: JSONObject): SanDriveNode {
            val path = obj.getString("path")
            val fallbackName = path.substringAfterLast('/').ifEmpty { "/" }
            return SanDriveNode(
                id = obj.getString("id"),
                parentId = obj.optString("parent_id").takeIf { it.isNotEmpty() && !obj.isNull("parent_id") },
                path = path,
                name = obj.optString("name").takeIf { it.isNotEmpty() && !obj.isNull("name") } ?: fallbackName,
                nodeType = obj.getString("node_type"),
                sizeBytes = obj.optLong("size_bytes", 0L),
                mimeType = obj.optString("mime_type").takeIf { it.isNotEmpty() && !obj.isNull("mime_type") },
                updatedAt = obj.optString("updated_at").takeIf { it.isNotEmpty() && !obj.isNull("updated_at") },
            )
        }
    }
}

data class SanDriveHealth(
    val ok: Boolean,
    val service: String? = null,
    val nodeId: String? = null,
)

data class SanDriveUploadSession(
    val id: String,
    val path: String? = null,
    val chunkSize: Int,
    val expectedParts: Int,
)

class SanDriveException(
    val statusCode: Int,
    override val message: String,
) : RuntimeException(message)

/**
 * Pure JDK client for the SanDrive REST API (zero extra Gradle dependencies).
 * Supports multi-GB chunked streaming uploads and Range downloads.
 */
class SanDriveClient(
    val config: SanDriveConfig,
    private val connectTimeoutMs: Int = 15_000,
    private val readTimeoutMs: Int = 60_000,
) {
    private val cleanBaseUrl = config.baseUrl.trimEnd('/')

    fun health(): SanDriveHealth {
        val text = requestText(method = "GET", pathAndQuery = "/health", authenticated = false)
        val obj = JSONObject(text)
        return SanDriveHealth(
            ok = obj.optBoolean("ok", false),
            service = obj.optString("service").takeIf { it.isNotEmpty() && !obj.isNull("service") },
            nodeId = obj.optString("node_id").takeIf { it.isNotEmpty() && !obj.isNull("node_id") },
        )
    }

    fun list(path: String = "/"): List<SanDriveNode> {
        val encoded = encodeQuery(normalizePath(path))
        val text = requestText(method = "GET", pathAndQuery = "/api/v1/ls?path=$encoded")
        val arr = JSONObject(text).getJSONArray("items")
        return buildList(arr.length()) {
            for (i in 0 until arr.length()) {
                add(SanDriveNode.fromJson(arr.getJSONObject(i)))
            }
        }
    }

    fun stat(path: String): SanDriveNode {
        val encoded = encodeQuery(normalizePath(path))
        val text = requestText(method = "GET", pathAndQuery = "/api/v1/stat?path=$encoded")
        return SanDriveNode.fromJson(JSONObject(text).getJSONObject("node"))
    }

    fun mkdir(path: String): SanDriveNode {
        val body = JSONObject().put("path", normalizePath(path)).toString()
        val text = requestText(
            method = "POST",
            pathAndQuery = "/api/v1/mkdir",
            contentType = "application/json",
            bodyBytes = body.toByteArray(StandardCharsets.UTF_8),
        )
        return SanDriveNode.fromJson(JSONObject(text).getJSONObject("node"))
    }

    fun move(src: String, dst: String): SanDriveNode {
        val body = JSONObject()
            .put("src", normalizePath(src))
            .put("dst", normalizePath(dst))
            .toString()
        val text = requestText(
            method = "POST",
            pathAndQuery = "/api/v1/move",
            contentType = "application/json",
            bodyBytes = body.toByteArray(StandardCharsets.UTF_8),
        )
        return SanDriveNode.fromJson(JSONObject(text).getJSONObject("node"))
    }

    fun delete(path: String, permanent: Boolean = false) {
        val encoded = encodeQuery(normalizePath(path))
        val flag = if (permanent) "1" else "0"
        requestText(method = "DELETE", pathAndQuery = "/api/v1/node?path=$encoded&permanent=$flag")
    }

    fun uploadFile(
        file: File,
        remotePath: String,
        mimeType: String? = null,
        onProgress: ((uploadedBytes: Long, totalBytes: Long) -> Unit)? = null,
    ): SanDriveNode {
        require(file.exists() && file.isFile) { "Local file does not exist: ${file.path}" }
        val totalSize = file.length()
        val normalized = normalizePath(remotePath)

        // 1. Init session
        val initJson = JSONObject()
            .put("path", normalized)
            .put("total_size", totalSize)
            .put("chunk_size", config.chunkSize.coerceAtLeast(1))
        if (!mimeType.isNullOrBlank()) {
            initJson.put("mime_type", mimeType)
        }
        val initText = requestText(
            method = "POST",
            pathAndQuery = "/api/v1/uploads/init",
            contentType = "application/json",
            bodyBytes = initJson.toString().toByteArray(StandardCharsets.UTF_8),
        )
        val sessionObj = JSONObject(initText).getJSONObject("session")
        val session = SanDriveUploadSession(
            id = sessionObj.getString("id"),
            path = sessionObj.optString("path").takeIf { it.isNotEmpty() && !sessionObj.isNull("path") },
            chunkSize = sessionObj.optInt("chunk_size", config.chunkSize).coerceAtLeast(1),
            expectedParts = sessionObj.optInt("expected_parts", 1),
        )

        val encodedSessionId = URLEncoder.encode(session.id, StandardCharsets.UTF_8.name()).replace("+", "%20")
        val chunkSize = session.chunkSize

        // 2. Stream chunks
        var uploaded = 0L
        if (totalSize == 0L) {
            uploadPart(encodedSessionId, 0, ByteArray(0), 0)
            onProgress?.invoke(0L, 0L)
        } else {
            FileInputStream(file).use { input ->
                val buffer = ByteArray(chunkSize)
                var partIndex = 0
                while (uploaded < totalSize) {
                    var filled = 0
                    val target = minOf(chunkSize.toLong(), totalSize - uploaded).toInt()
                    while (filled < target) {
                        val read = input.read(buffer, filled, target - filled)
                        if (read <= 0) break
                        filled += read
                    }
                    if (filled <= 0) break
                    uploadPart(encodedSessionId, partIndex, buffer, filled)
                    uploaded += filled.toLong()
                    partIndex += 1
                    onProgress?.invoke(uploaded, totalSize)
                }
            }
        }

        // 3. Complete session
        val completeText = requestText(
            method = "POST",
            pathAndQuery = "/api/v1/uploads/$encodedSessionId/complete",
        )
        return SanDriveNode.fromJson(JSONObject(completeText).getJSONObject("node"))
    }

    fun downloadFile(
        remotePath: String,
        destination: File,
        rangeStart: Long? = null,
        rangeEnd: Long? = null,
    ): File {
        val encoded = encodeQuery(normalizePath(remotePath))
        val conn = openConnection("GET", "/api/v1/files/download?path=$encoded", authenticated = true)
        if (rangeStart != null && rangeEnd != null) {
            conn.setRequestProperty("Range", "bytes=$rangeStart-$rangeEnd")
        } else if (rangeStart != null) {
            conn.setRequestProperty("Range", "bytes=$rangeStart-")
        }
        try {
            val code = conn.responseCode
            if (code !in 200..299) {
                val errBody = readStream(conn.errorStream)
                throw buildHttpError(code, errBody)
            }
            destination.parentFile?.mkdirs()
            val tmp = File(destination.parentFile, ".sandrive-${System.nanoTime()}.tmp")
            try {
                conn.inputStream.use { input ->
                    FileOutputStream(tmp).use { output ->
                        val buf = ByteArray(64 * 1024)
                        while (true) {
                            val n = input.read(buf)
                            if (n <= 0) break
                            output.write(buf, 0, n)
                        }
                    }
                }
                if (destination.exists()) destination.delete()
                if (!tmp.renameTo(destination)) {
                    tmp.copyTo(destination, overwrite = true)
                    tmp.delete()
                }
            } catch (t: Throwable) {
                if (tmp.exists()) tmp.delete()
                throw t
            }
            return destination
        } finally {
            conn.disconnect()
        }
    }

    private fun uploadPart(encodedSessionId: String, partIndex: Int, bytes: ByteArray, length: Int) {
        val conn = openConnection(
            method = "PUT",
            pathAndQuery = "/api/v1/uploads/$encodedSessionId/part/$partIndex",
            authenticated = true,
        )
        conn.doOutput = true
        conn.setFixedLengthStreamingMode(length)
        conn.setRequestProperty("Content-Type", "application/octet-stream")
        try {
            conn.outputStream.use { out ->
                if (length > 0) out.write(bytes, 0, length)
            }
            val code = conn.responseCode
            if (code !in 200..299) {
                throw buildHttpError(code, readStream(conn.errorStream))
            }
            readStream(conn.inputStream)
        } finally {
            conn.disconnect()
        }
    }

    private fun requestText(
        method: String,
        pathAndQuery: String,
        authenticated: Boolean = true,
        contentType: String? = null,
        bodyBytes: ByteArray? = null,
    ): String {
        val conn = openConnection(method, pathAndQuery, authenticated)
        if (contentType != null) {
            conn.setRequestProperty("Content-Type", contentType)
        }
        try {
            if (bodyBytes != null) {
                conn.doOutput = true
                conn.setFixedLengthStreamingMode(bodyBytes.size)
                conn.outputStream.use { it.write(bodyBytes) }
            }
            val code = conn.responseCode
            if (code !in 200..299) {
                throw buildHttpError(code, readStream(conn.errorStream))
            }
            return readStream(conn.inputStream)
        } finally {
            conn.disconnect()
        }
    }

    private fun openConnection(method: String, pathAndQuery: String, authenticated: Boolean): HttpURLConnection {
        val url = URL(cleanBaseUrl + pathAndQuery)
        val conn = (url.openConnection() as HttpURLConnection).apply {
            requestMethod = method
            connectTimeout = connectTimeoutMs
            readTimeout = readTimeoutMs
            useCaches = false
            if (authenticated) {
                setRequestProperty("Authorization", "Bearer ${config.token}")
            }
        }
        return conn
    }

    private fun readStream(stream: java.io.InputStream?): String {
        if (stream == null) return ""
        return stream.use { it.readBytes().toString(StandardCharsets.UTF_8) }
    }

    private fun buildHttpError(code: Int, rawBody: String): SanDriveException {
        val parsed = try {
            val obj = JSONObject(rawBody)
            obj.optString("message").ifEmpty { obj.optString("error") }
        } catch (_: Exception) {
            rawBody.trim()
        }
        val fallback = when (code) {
            401 -> "SanDrive authentication failed (401)."
            403 -> "SanDrive access denied (403)."
            404 -> "SanDrive path not found (404)."
            else -> "SanDrive HTTP error $code."
        }
        return SanDriveException(code, parsed.ifEmpty { fallback }.take(240))
    }

    private fun encodeQuery(value: String): String =
        URLEncoder.encode(value, StandardCharsets.UTF_8.name())

    companion object {
        fun normalizePath(raw: String): String {
            val replaced = raw.replace('\\', '/')
            val parts = mutableListOf<String>()
            for (segment in replaced.split('/')) {
                if (segment.isEmpty() || segment == ".") continue
                if (segment == "..") {
                    if (parts.isNotEmpty()) parts.removeAt(parts.lastIndex)
                    continue
                }
                parts.add(segment)
            }
            return if (parts.isEmpty()) "/" else "/" + parts.joinToString("/")
        }

        fun joinPath(base: String, name: String): String {
            val cleanBase = normalizePath(base)
            val cleanName = name.replace('\\', '/')
            return if (cleanBase == "/") {
                normalizePath("/$cleanName")
            } else {
                normalizePath("$cleanBase/$cleanName")
            }
        }
    }
}
