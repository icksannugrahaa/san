import Foundation

nonisolated(unsafe) var failures = 0
func check(_ condition: @autoclosure () -> Bool, _ what: String, line: Int = #line) {
    if !condition() {
        failures += 1
        print("FAIL line \(line): \(what)")
    }
}

final class MockURLProtocol: URLProtocol {
    typealias Handler = @Sendable (URLRequest) throws -> (HTTPURLResponse, Data)
    private static let lock = NSLock()
    nonisolated(unsafe) private static var handler: Handler?

    static func setHandler(_ newHandler: Handler?) {
        lock.withLock { handler = newHandler }
    }

    private static func currentHandler() -> Handler? {
        lock.withLock { handler }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.currentHandler() else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

func readBody(_ request: URLRequest) -> Data {
    if let body = request.httpBody { return body }
    guard let stream = request.httpBodyStream else { return Data() }
    stream.open()
    defer { stream.close() }
    var data = Data()
    var buffer = [UInt8](repeating: 0, count: 4096)
    while stream.hasBytesAvailable {
        let count = stream.read(&buffer, maxLength: buffer.count)
        if count <= 0 { break }
        data.append(buffer, count: count)
    }
    return data
}

func jsonResponse(_ url: URL, status: Int = 200, json: String, headers: [String: String] = [:]) -> (HTTPURLResponse, Data) {
    var allHeaders = ["Content-Type": "application/json"]
    for (k, v) in headers { allHeaders[k] = v }
    let resp = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: allHeaders)!
    return (resp, Data(json.utf8))
}

@main
enum SanDriveTests {
    static func main() async {
        // 1. Path normalization & join
        check(SanDrivePath.normalize("") == "/", "empty path")
        check(SanDrivePath.normalize("san//shelf/./a/../b") == "/san/shelf/b", "normalize segments")
        check(SanDrivePath.normalize("\\san\\a\\..\\b") == "/san/b", "normalize backslashes")
        check(SanDrivePath.join("/", "file.txt") == "/file.txt", "join root")
        check(SanDrivePath.join("/san/shelf", "notes.md") == "/san/shelf/notes.md", "join nested")

        // 2. Chunk ranges
        check(SanDrivePath.chunkRanges(totalSize: 0, chunkSize: 4) == [0..<0], "empty file single chunk")
        check(SanDrivePath.chunkRanges(totalSize: 10, chunkSize: 4) == [0..<4, 4..<8, 8..<10], "multi-chunk split")
        check(SanDrivePath.chunkRanges(totalSize: 4, chunkSize: 4) == [0..<4], "exact chunk size")

        // 3. Mocked URLSession client tests
        let sessionConfig = URLSessionConfiguration.ephemeral
        sessionConfig.protocolClasses = [MockURLProtocol.self]
        let session = URLSession(configuration: sessionConfig)
        let client = SanDriveClient(
            config: SanDriveConfig(
                baseURL: URL(string: "https://sandrive.test")!,
                token: "sd_test_token",
                rootPrefix: "/san",
                chunkSize: 5
            ),
            session: session
        )

        // Health (no auth required)
        MockURLProtocol.setHandler { req in
            check(req.url?.path == "/health", "health path")
            check(req.value(forHTTPHeaderField: "Authorization") == nil, "health unauthenticated")
            return jsonResponse(req.url!, json: #"{"ok":true,"service":"sandrive-gateway","node_id":"ibox-ima"}"#)
        }
        do {
            let h = try await client.health()
            check(h.ok && h.service == "sandrive-gateway" && h.nodeId == "ibox-ima", "health decoded")
        } catch {
            check(false, "health threw: \(error)")
        }

        // List
        MockURLProtocol.setHandler { req in
            check(req.url?.path == "/api/v1/ls", "ls path")
            check(req.value(forHTTPHeaderField: "Authorization") == "Bearer sd_test_token", "ls auth header")
            check(URLComponents(url: req.url!, resolvingAgainstBaseURL: false)?.queryItems?.first?.value == "/san", "ls query")
            return jsonResponse(req.url!, json: #"{"path":"/san","items":[{"id":"n1","parent_id":null,"path":"/san/docs","name":"docs","node_type":"dir","size_bytes":0,"mime_type":null,"updated_at":"2026-12-22T00:00:00Z"},{"id":"n2","parent_id":"n1","path":"/san/docs/a.txt","name":"a.txt","node_type":"file","size_bytes":12,"mime_type":"text/plain","updated_at":"2026-12-22T00:01:00Z"}]}"#)
        }
        do {
            let items = try await client.list(path: "/san/")
            check(items.count == 2, "ls count")
            check(items[0].isDirectory && !items[1].isDirectory, "ls node types")
            check(items[1].sizeBytes == 12 && items[1].mimeType == "text/plain", "ls file metadata")
        } catch {
            check(false, "ls threw: \(error)")
        }

        // Stat, mkdir, move, delete
        MockURLProtocol.setHandler { req in
            switch (req.httpMethod, req.url?.path) {
            case ("GET", "/api/v1/stat"):
                return jsonResponse(req.url!, json: #"{"node":{"id":"n2","path":"/san/a.txt","name":"a.txt","node_type":"file","size_bytes":5}}"#)
            case ("POST", "/api/v1/mkdir"):
                return jsonResponse(req.url!, status: 201, json: #"{"node":{"id":"n3","path":"/san/new","name":"new","node_type":"dir","size_bytes":0}}"#)
            case ("POST", "/api/v1/move"):
                return jsonResponse(req.url!, json: #"{"node":{"id":"n2","path":"/san/b.txt","name":"b.txt","node_type":"file","size_bytes":5}}"#)
            case ("DELETE", "/api/v1/node"):
                let perm = URLComponents(url: req.url!, resolvingAgainstBaseURL: false)?
                    .queryItems?.first(where: { $0.name == "permanent" })?.value
                check(perm == "1", "delete permanent query")
                return jsonResponse(req.url!, json: #"{"deleted":true}"#)
            default:
                return jsonResponse(req.url!, status: 500, json: #"{"error":"unexpected"}"#)
            }
        }
        do {
            let st = try await client.stat(path: "/san/a.txt")
            check(st.id == "n2", "stat id")
            let dir = try await client.mkdir(path: "/san/new")
            check(dir.isDirectory && dir.path == "/san/new", "mkdir dir")
            let mv = try await client.move(src: "/san/a.txt", dst: "/san/b.txt")
            check(mv.path == "/san/b.txt", "move dst")
            try await client.delete(path: "/san/b.txt", permanent: true)
        } catch {
            check(false, "crud threw: \(error)")
        }

        // Multi-chunk upload with progress callbacks
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("sandrive-swift-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let payload = Data("Hello, SanDrive!".utf8) // 16 bytes -> 4 chunks of 5,5,5,1
        let srcFile = tmpDir.appendingPathComponent("hello.txt")
        try! payload.write(to: srcFile)

        final class UploadRecorder: @unchecked Sendable {
            let lock = NSLock()
            var parts: [Int: Data] = [:]
            var progress: [(Int64, Int64)] = []
        }
        let recorder = UploadRecorder()
        MockURLProtocol.setHandler { req in
            let path = req.url?.path ?? ""
            if req.httpMethod == "POST" && path == "/api/v1/uploads/init" {
                return jsonResponse(req.url!, status: 201, json: #"{"session":{"id":"sess_1","path":"/san/hello.txt","chunk_size":5,"expected_parts":4}}"#)
            }
            if req.httpMethod == "PUT" && path.hasPrefix("/api/v1/uploads/sess_1/part/") {
                let idx = Int(path.split(separator: "/").last!)!
                let body = readBody(req)
                recorder.lock.withLock { recorder.parts[idx] = body }
                return jsonResponse(req.url!, json: #"{"ok":true,"part_index":\#(idx)}"#)
            }
            if req.httpMethod == "POST" && path == "/api/v1/uploads/sess_1/complete" {
                return jsonResponse(req.url!, json: #"{"node":{"id":"n9","path":"/san/hello.txt","name":"hello.txt","node_type":"file","size_bytes":16,"mime_type":"text/plain"}}"#)
            }
            return jsonResponse(req.url!, status: 400, json: #"{"error":"bad"}"#)
        }
        do {
            let node = try await client.uploadFile(
                localURL: srcFile,
                remotePath: "/san/hello.txt",
                mimeType: "text/plain",
                onProgress: { done, total in
                    recorder.lock.withLock { recorder.progress.append((done, total)) }
                }
            )
            check(node.id == "n9" && node.sizeBytes == 16, "upload completed node")
            let reassembled = (0..<4).reduce(into: Data()) { acc, i in
                acc.append(recorder.lock.withLock { recorder.parts[i] ?? Data() })
            }
            check(reassembled == payload, "upload reassembled bytes")
            let seen = recorder.lock.withLock { recorder.progress }
            check(seen.count == 4 && seen.last?.0 == 16 && seen.last?.1 == 16, "upload progress callbacks")
        } catch {
            check(false, "upload threw: \(error)")
        }

        // Download full & Range 206
        MockURLProtocol.setHandler { req in
            check(req.url?.path == "/api/v1/files/download", "download path")
            if let range = req.value(forHTTPHeaderField: "Range") {
                check(range == "bytes=7-14", "download range header")
                let resp = HTTPURLResponse(
                    url: req.url!,
                    statusCode: 206,
                    httpVersion: nil,
                    headerFields: ["Content-Range": "bytes 7-14/16"]
                )!
                return (resp, Data("SanDrive".utf8))
            }
            let resp = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (resp, payload)
        }
        do {
            let fullDst = tmpDir.appendingPathComponent("full.txt")
            try await client.downloadFile(remotePath: "/san/hello.txt", to: fullDst)
            check((try? Data(contentsOf: fullDst)) == payload, "download full bytes")

            let rangeDst = tmpDir.appendingPathComponent("range.txt")
            try await client.downloadFile(remotePath: "/san/hello.txt", to: rangeDst, range: 7...14)
            check((try? Data(contentsOf: rangeDst)) == Data("SanDrive".utf8), "download range bytes")
        } catch {
            check(false, "download threw: \(error)")
        }

        // Error mapping: 401, 403, 404
        for (code, expected) in [(401, SanDriveError.unauthorized), (403, .forbidden), (404, .notFound)] {
            MockURLProtocol.setHandler { req in
                jsonResponse(req.url!, status: code, json: #"{"error":"err","message":"nope"}"#)
            }
            do {
                _ = try await client.stat(path: "/san/secret")
                check(false, "expected \(code) error")
            } catch let err as SanDriveError {
                check(err == expected, "mapped \(code) to \(expected)")
            } catch {
                check(false, "unexpected error type: \(error)")
            }
        }

        // Flexible decoding: numeric ids/timestamps, alternative list shapes, flat node, and null items
        MockURLProtocol.setHandler { req in
            switch req.url?.path {
            case "/api/v1/ls":
                let p = URLComponents(url: req.url!, resolvingAgainstBaseURL: false)?
                    .queryItems?.first(where: { $0.name == "path" })?.value ?? ""
                if p == "/entries" {
                    return jsonResponse(req.url!, json: #"{"entries":[{"id":42,"parent_id":7,"path":"/entries/sub","type":"folder","size":0,"mtime":1700000000}]}"#)
                } else if p == "/null" {
                    return jsonResponse(req.url!, json: #"{"items":null}"#)
                } else {
                    return jsonResponse(req.url!, json: #"[{"id":9,"path":"/arr/doc.pdf","name":"doc.pdf","is_dir":false,"size":123,"content_type":"application/pdf","modified_at":1700000001.5}]"#)
                }
            case "/api/v1/stat":
                return jsonResponse(req.url!, json: #"{"id":100,"path":"/flat.txt","node_type":"file","size_bytes":7}"#)
            default:
                return jsonResponse(req.url!, status: 404, json: #"{"error":"not_found"}"#)
            }
        }
        do {
            let entryItems = try await client.list(path: "/entries")
            check(entryItems.count == 1 && entryItems[0].id == "42" && entryItems[0].parentId == "7", "numeric id & parent_id")
            check(entryItems[0].isDirectory && entryItems[0].updatedAt == "1700000000", "folder type & numeric mtime")

            let nullItems = try await client.list(path: "/null")
            check(nullItems.isEmpty, "items:null decodes to empty list")

            let arrayItems = try await client.list(path: "/arr")
            check(arrayItems.count == 1 && arrayItems[0].id == "9" && arrayItems[0].mimeType == "application/pdf", "bare array & alt keys")
            check(arrayItems[0].sizeBytes == 123 && arrayItems[0].updatedAt == "1700000001.5", "size & float modified_at")

            let flat = try await client.stat(path: "/flat.txt")
            check(flat.id == "100" && flat.name == "flat.txt" && flat.sizeBytes == 7, "flat node response")
        } catch {
            check(false, "flexible decoding threw: \(error)")
        }

        // Diagnostic decodingError on non-JSON response
        MockURLProtocol.setHandler { req in
            let resp = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "text/html"])!
            return (resp, Data("<html>unexpected</html>".utf8))
        }
        do {
            _ = try await client.list(path: "/")
            check(false, "expected decodingError for HTML response")
        } catch let SanDriveError.decodingError(detail) {
            check(detail.contains("<html>unexpected</html>"), "decodingError includes body preview")
        } catch {
            check(false, "expected decodingError, got: \(error)")
        }

        if failures > 0 {
            print("SanDriveTests FAILED (\(failures) failure(s))")
            exit(1)
        }
        print("SanDriveTests PASSED")
    }
}
