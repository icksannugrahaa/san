package id.my.sandroid.san

import id.my.sandroid.san.core.SanDriveClient
import id.my.sandroid.san.core.SanDriveConfig
import id.my.sandroid.san.core.SanDriveException
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import java.io.BufferedInputStream
import java.io.ByteArrayOutputStream
import java.io.File
import java.net.InetAddress
import java.net.ServerSocket
import java.net.Socket
import java.net.URI
import java.nio.charset.StandardCharsets
import java.nio.file.Files
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.concurrent.thread

class SanDriveClientTest {

    private data class Request(
        val method: String,
        val uri: URI,
        val headers: Map<String, String>,
        val body: ByteArray,
    )

    private data class Response(
        val status: Int,
        val contentType: String = "application/json",
        val extraHeaders: Map<String, String> = emptyMap(),
        val body: ByteArray,
    )

    private fun jsonResponse(status: Int, body: String): Response =
        Response(status = status, body = body.toByteArray(StandardCharsets.UTF_8))

    private fun startMiniServer(handler: (Request) -> Response): Pair<ServerSocket, AtomicBoolean> {
        val server = ServerSocket(0, 16, InetAddress.getByName("127.0.0.1"))
        val running = AtomicBoolean(true)
        thread(isDaemon = true, name = "sandrive-mini-http") {
            while (running.get()) {
                val socket = try {
                    server.accept()
                } catch (_: Exception) {
                    break
                }
                try {
                    handleConnection(socket, handler)
                } finally {
                    try { socket.close() } catch (_: Exception) {}
                }
            }
        }
        return server to running
    }

    private fun handleConnection(socket: Socket, handler: (Request) -> Response) {
        val input = BufferedInputStream(socket.getInputStream())
        val lineBuf = StringBuilder()
        fun readLineAscii(): String {
            lineBuf.setLength(0)
            while (true) {
                val b = input.read()
                if (b == -1) break
                if (b == '\n'.code) break
                if (b != '\r'.code) lineBuf.append(b.toChar())
            }
            return lineBuf.toString()
        }

        val requestLine = readLineAscii()
        if (requestLine.isEmpty()) return
        val tokens = requestLine.split(' ')
        if (tokens.size < 2) return
        val method = tokens[0]
        val uri = URI(tokens[1])

        val headers = mutableMapOf<String, String>()
        while (true) {
            val line = readLineAscii()
            if (line.isEmpty()) break
            val colon = line.indexOf(':')
            if (colon > 0) {
                headers[line.substring(0, colon).trim().lowercase()] = line.substring(colon + 1).trim()
            }
        }

        val contentLength = headers["content-length"]?.toIntOrNull() ?: 0
        val body = ByteArray(contentLength)
        var readTotal = 0
        while (readTotal < contentLength) {
            val n = input.read(body, readTotal, contentLength - readTotal)
            if (n <= 0) break
            readTotal += n
        }

        val resp = handler(Request(method, uri, headers, if (readTotal == contentLength) body else body.copyOf(readTotal)))
        val out = socket.getOutputStream()
        val statusText = when (resp.status) {
            200 -> "OK"
            201 -> "Created"
            206 -> "Partial Content"
            400 -> "Bad Request"
            401 -> "Unauthorized"
            403 -> "Forbidden"
            404 -> "Not Found"
            else -> "Status"
        }
        val sb = StringBuilder()
        sb.append("HTTP/1.1 ${resp.status} $statusText\r\n")
        sb.append("Content-Type: ${resp.contentType}\r\n")
        sb.append("Content-Length: ${resp.body.size}\r\n")
        sb.append("Connection: close\r\n")
        for ((k, v) in resp.extraHeaders) {
            sb.append("$k: $v\r\n")
        }
        sb.append("\r\n")
        out.write(sb.toString().toByteArray(StandardCharsets.ISO_8859_1))
        out.write(resp.body)
        out.flush()
    }

    @Test
    fun pathHelpersNormalizeAndJoin() {
        assertEquals("/", SanDriveClient.normalizePath(""))
        assertEquals("/san/shelf/b", SanDriveClient.normalizePath("san//shelf/./a/../b"))
        assertEquals("/san/b", SanDriveClient.normalizePath("\\san\\a\\..\\b"))
        assertEquals("/file.txt", SanDriveClient.joinPath("/", "file.txt"))
        assertEquals("/san/shelf/notes.md", SanDriveClient.joinPath("/san/shelf", "notes.md"))
    }

    @Test
    fun restOperationsUploadDownloadAndErrors() {
        val uploadedParts = ConcurrentHashMap<Int, ByteArray>()
        val payload = "Hello, SanDrive Kotlin!".toByteArray(StandardCharsets.UTF_8) // 23 bytes
        val tmpDir = Files.createTempDirectory("sandrive-kt-test").toFile()

        val (server, running) = startMiniServer { req ->
            val path = req.uri.path
            val query = req.uri.rawQuery ?: ""
            val auth = req.headers["authorization"]

            when {
                path == "/health" -> {
                    if (auth != null) jsonResponse(400, """{"error":"unexpected_auth"}""")
                    else jsonResponse(200, """{"ok":true,"service":"sandrive-gateway","node_id":"ibox-ima"}""")
                }
                auth != "Bearer sd_kt_token" -> jsonResponse(401, """{"error":"unauthorized","message":"missing bearer"}""")
                path == "/api/v1/ls" -> jsonResponse(
                    200,
                    """{"path":"/san","items":[{"id":"n1","path":"/san/docs","name":"docs","node_type":"dir","size_bytes":0},{"id":"n2","parent_id":"n1","path":"/san/docs/a.txt","name":"a.txt","node_type":"file","size_bytes":23,"mime_type":"text/plain"}]}""",
                )
                path == "/api/v1/stat" && query.contains("unauth") -> jsonResponse(401, """{"error":"unauthorized","message":"bad token"}""")
                path == "/api/v1/stat" && query.contains("forbid") -> jsonResponse(403, """{"error":"forbidden","message":"denied"}""")
                path == "/api/v1/stat" -> jsonResponse(200, """{"node":{"id":"n2","path":"/san/a.txt","name":"a.txt","node_type":"file","size_bytes":23}}""")
                path == "/api/v1/mkdir" && req.method == "POST" -> jsonResponse(201, """{"node":{"id":"n3","path":"/san/new","name":"new","node_type":"dir","size_bytes":0}}""")
                path == "/api/v1/move" && req.method == "POST" -> jsonResponse(200, """{"node":{"id":"n2","path":"/san/b.txt","name":"b.txt","node_type":"file","size_bytes":23}}""")
                path == "/api/v1/node" && req.method == "DELETE" && query.contains("permanent=1") -> jsonResponse(200, """{"deleted":true}""")
                path == "/api/v1/uploads/init" && req.method == "POST" -> jsonResponse(201, """{"session":{"id":"sess_1","path":"/san/hello.txt","chunk_size":8,"expected_parts":3}}""")
                path.startsWith("/api/v1/uploads/sess_1/part/") && req.method == "PUT" -> {
                    val idx = path.substringAfterLast('/').toInt()
                    uploadedParts[idx] = req.body
                    jsonResponse(200, """{"ok":true,"part_index":$idx}""")
                }
                path == "/api/v1/uploads/sess_1/complete" && req.method == "POST" -> jsonResponse(200, """{"node":{"id":"n9","path":"/san/hello.txt","name":"hello.txt","node_type":"file","size_bytes":23,"mime_type":"text/plain"}}""")
                path == "/api/v1/files/download" -> {
                    if (req.headers["range"] == "bytes=7-14") {
                        Response(
                            status = 206,
                            contentType = "application/octet-stream",
                            extraHeaders = mapOf("Content-Range" to "bytes 7-14/23"),
                            body = payload.copyOfRange(7, 15),
                        )
                    } else {
                        Response(status = 200, contentType = "application/octet-stream", body = payload)
                    }
                }
                else -> jsonResponse(404, """{"error":"not_found"}""")
            }
        }

        try {
            val port = server.localPort
            val client = SanDriveClient(
                SanDriveConfig(
                    baseUrl = "http://127.0.0.1:$port",
                    token = "sd_kt_token",
                    rootPrefix = "/san",
                    chunkSize = 8,
                ),
            )

            // Health
            val health = client.health()
            assertTrue(health.ok)
            assertEquals("sandrive-gateway", health.service)
            assertEquals("ibox-ima", health.nodeId)

            // List / stat / mkdir / move / delete
            val items = client.list("/san")
            assertEquals(2, items.size)
            assertTrue(items[0].isDirectory)
            assertFalse(items[1].isDirectory)
            assertEquals(23L, items[1].sizeBytes)

            assertEquals("n2", client.stat("/san/a.txt").id)
            assertEquals("/san/new", client.mkdir("/san/new").path)
            assertEquals("/san/b.txt", client.move("/san/a.txt", "/san/b.txt").path)
            client.delete("/san/b.txt", permanent = true)

            // Multi-chunk upload
            val src = File(tmpDir, "hello.txt").apply { writeBytes(payload) }
            val progress = mutableListOf<Pair<Long, Long>>()
            val node = client.uploadFile(src, "/san/hello.txt", "text/plain") { done, total ->
                progress.add(done to total)
            }
            assertEquals("n9", node.id)
            val reassembled = ByteArrayOutputStream().apply {
                for (i in 0..2) write(uploadedParts[i] ?: ByteArray(0))
            }.toByteArray()
            assertArrayEquals(payload, reassembled)
            assertEquals(3, progress.size)
            assertEquals(23L to 23L, progress.last())

            // Download full and Range 206
            val fullDst = File(tmpDir, "full.txt")
            client.downloadFile("/san/hello.txt", fullDst)
            assertArrayEquals(payload, fullDst.readBytes())

            val rangeDst = File(tmpDir, "range.txt")
            client.downloadFile("/san/hello.txt", rangeDst, rangeStart = 7, rangeEnd = 14)
            assertEquals("SanDrive", rangeDst.readText(StandardCharsets.UTF_8))

            // Error mapping 401 & 403
            try {
                client.stat("/san/unauth")
                fail("Expected 401 SanDriveException")
            } catch (e: SanDriveException) {
                assertEquals(401, e.statusCode)
            }
            try {
                client.stat("/san/forbid")
                fail("Expected 403 SanDriveException")
            } catch (e: SanDriveException) {
                assertEquals(403, e.statusCode)
            }
        } finally {
            running.set(false)
            server.close()
            tmpDir.deleteRecursively()
        }
    }
}
