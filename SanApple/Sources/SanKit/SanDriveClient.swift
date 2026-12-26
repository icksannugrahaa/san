import Foundation

/// Configuration for connecting to a SanDrive gateway.
/// Store `token` strictly in the OS Keychain / Keystore — never on plain disk.
public struct SanDriveConfig: Codable, Equatable, Sendable {
    public var baseURL: URL
    public var token: String
    public var rootPrefix: String
    public var chunkSize: Int

    public static let defaultChunkSize = 8 * 1024 * 1024

    public init(
        baseURL: URL,
        token: String,
        rootPrefix: String = "/san",
        chunkSize: Int = SanDriveConfig.defaultChunkSize
    ) {
        self.baseURL = baseURL
        self.token = token
        self.rootPrefix = SanDrivePath.normalize(rootPrefix)
        self.chunkSize = max(1, chunkSize)
    }
}

/// Metadata node returned by `/api/v1/ls`, `/api/v1/stat`, `/api/v1/mkdir`, `/api/v1/move`, and upload completion.
public struct SanDriveNode: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let parentId: String?
    public let path: String
    public let name: String
    public let nodeType: String
    public let sizeBytes: Int64
    public let mimeType: String?
    public let updatedAt: String?

    public var isDirectory: Bool {
        ["dir", "directory", "folder"].contains(nodeType.lowercased())
    }

    enum CodingKeys: String, CodingKey {
        case id
        case parentId = "parent_id"
        case path
        case name
        case nodeType = "node_type"
        case sizeBytes = "size_bytes"
        case mimeType = "mime_type"
        case updatedAt = "updated_at"
    }

    private enum FlexKeys: String, CodingKey {
        case id
        case parentId = "parent_id"
        case path
        case name
        case nodeType = "node_type"
        case type
        case kind
        case isDir = "is_dir"
        case sizeBytes = "size_bytes"
        case size
        case mimeType = "mime_type"
        case mime
        case contentType = "content_type"
        case updatedAt = "updated_at"
        case modifiedAt = "modified_at"
        case mtime
    }

    public init(
        id: String,
        parentId: String? = nil,
        path: String,
        name: String,
        nodeType: String,
        sizeBytes: Int64 = 0,
        mimeType: String? = nil,
        updatedAt: String? = nil
    ) {
        self.id = id
        self.parentId = parentId
        self.path = path
        self.name = name
        self.nodeType = nodeType
        self.sizeBytes = sizeBytes
        self.mimeType = mimeType
        self.updatedAt = updatedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: FlexKeys.self)
        let decodedPath = try c.decodeIfPresent(String.self, forKey: .path)
        let decodedName = try c.decodeIfPresent(String.self, forKey: .name)
        let resolvedPath = decodedPath ?? decodedName ?? ""
        let resolvedName = decodedName ?? (resolvedPath as NSString).lastPathComponent
        let resolvedId = decodeFlexString(from: c, forKey: .id)
            ?? (resolvedPath.isEmpty ? resolvedName : resolvedPath)
        guard !resolvedId.isEmpty || !resolvedPath.isEmpty || !resolvedName.isEmpty else {
            throw DecodingError.keyNotFound(
                CodingKeys.id,
                DecodingError.Context(codingPath: c.codingPath, debugDescription: "Missing node id/path/name")
            )
        }
        id = resolvedId
        parentId = decodeFlexString(from: c, forKey: .parentId)
        path = resolvedPath
        name = resolvedName
        if let rawType = try c.decodeIfPresent(String.self, forKey: .nodeType)
            ?? c.decodeIfPresent(String.self, forKey: .type)
            ?? c.decodeIfPresent(String.self, forKey: .kind) {
            nodeType = rawType
        } else if let isDir = try c.decodeIfPresent(Bool.self, forKey: .isDir) {
            nodeType = isDir ? "dir" : "file"
        } else {
            nodeType = "file"
        }
        sizeBytes = decodeFlexInt64(from: c, forKey: .sizeBytes)
            ?? decodeFlexInt64(from: c, forKey: .size)
            ?? 0
        mimeType = try c.decodeIfPresent(String.self, forKey: .mimeType)
            ?? c.decodeIfPresent(String.self, forKey: .mime)
            ?? c.decodeIfPresent(String.self, forKey: .contentType)
        updatedAt = decodeFlexString(from: c, forKey: .updatedAt)
            ?? decodeFlexString(from: c, forKey: .modifiedAt)
            ?? decodeFlexString(from: c, forKey: .mtime)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encodeIfPresent(parentId, forKey: .parentId)
        try c.encode(path, forKey: .path)
        try c.encode(name, forKey: .name)
        try c.encode(nodeType, forKey: .nodeType)
        try c.encode(sizeBytes, forKey: .sizeBytes)
        try c.encodeIfPresent(mimeType, forKey: .mimeType)
        try c.encodeIfPresent(updatedAt, forKey: .updatedAt)
    }
}

/// Response from `GET /health`.
public struct SanDriveHealth: Codable, Equatable, Sendable {
    public let ok: Bool
    public let service: String?
    public let nodeId: String?

    enum CodingKeys: String, CodingKey {
        case ok
        case service
        case nodeId = "node_id"
    }

    public init(ok: Bool, service: String? = nil, nodeId: String? = nil) {
        self.ok = ok
        self.service = service
        self.nodeId = nodeId
    }
}

/// Upload session descriptor from `POST /api/v1/uploads/init`.
public struct SanDriveUploadSession: Codable, Equatable, Sendable {
    public let id: String
    public let path: String?
    public let chunkSize: Int
    public let expectedParts: Int

    enum CodingKeys: String, CodingKey {
        case id
        case path
        case chunkSize = "chunk_size"
        case expectedParts = "expected_parts"
    }

    private enum FlexKeys: String, CodingKey {
        case id
        case uploadId = "upload_id"
        case sessionId = "session_id"
        case path
        case chunkSize = "chunk_size"
        case expectedParts = "expected_parts"
    }

    public init(id: String, path: String? = nil, chunkSize: Int, expectedParts: Int) {
        self.id = id
        self.path = path
        self.chunkSize = chunkSize
        self.expectedParts = expectedParts
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: FlexKeys.self)
        guard let resolvedId = decodeFlexString(from: c, forKey: .id)
            ?? decodeFlexString(from: c, forKey: .uploadId)
            ?? decodeFlexString(from: c, forKey: .sessionId),
            !resolvedId.isEmpty else {
            throw DecodingError.keyNotFound(
                CodingKeys.id,
                DecodingError.Context(codingPath: c.codingPath, debugDescription: "Missing upload session id")
            )
        }
        id = resolvedId
        path = try c.decodeIfPresent(String.self, forKey: .path)
        chunkSize = decodeFlexInt64(from: c, forKey: .chunkSize).map { Int($0) } ?? 0
        expectedParts = decodeFlexInt64(from: c, forKey: .expectedParts).map { Int($0) } ?? 0
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encodeIfPresent(path, forKey: .path)
        try c.encode(chunkSize, forKey: .chunkSize)
        try c.encode(expectedParts, forKey: .expectedParts)
    }
}

/// Typed errors thrown by `SanDriveClient`.
public enum SanDriveError: Error, Equatable, Sendable, LocalizedError {
    case invalidURL
    case unauthorized
    case forbidden
    case notFound
    case httpError(Int, String)
    case invalidResponse
    case decodingError(String)
    case fileNotFound
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid SanDrive URL."
        case .unauthorized:
            return "SanDrive authentication failed (401)."
        case .forbidden:
            return "SanDrive access denied (403)."
        case .notFound:
            return "SanDrive path not found (404)."
        case .httpError(let code, let message):
            return message.isEmpty ? "SanDrive HTTP error \(code)." : "SanDrive error \(code): \(message)"
        case .invalidResponse:
            return "Invalid response from SanDrive gateway."
        case .decodingError(let detail):
            return "Invalid SanDrive response: \(detail)"
        case .fileNotFound:
            return "Local file not found."
        case .cancelled:
            return "SanDrive operation cancelled."
        }
    }
}

/// Pure path and chunk planning helpers for SanDrive virtual paths.
public enum SanDrivePath {
    public static func normalize(_ raw: String) -> String {
        let replaced = raw.replacingOccurrences(of: "\\", with: "/")
        var parts: [String] = []
        for component in replaced.split(separator: "/", omittingEmptySubsequences: true) {
            let s = String(component)
            if s == "." { continue }
            if s == ".." {
                if !parts.isEmpty { parts.removeLast() }
                continue
            }
            parts.append(s)
        }
        return parts.isEmpty ? "/" : "/" + parts.joined(separator: "/")
    }

    public static func join(_ base: String, _ name: String) -> String {
        let cleanBase = normalize(base)
        let cleanName = name.replacingOccurrences(of: "\\", with: "/")
        if cleanBase == "/" {
            return normalize("/" + cleanName)
        }
        return normalize(cleanBase + "/" + cleanName)
    }

    /// Returns byte ranges covering `0..<totalSize`. For a 0-byte file, returns `[0..<0]`
    /// so part 0 is still uploaded to complete the session.
    public static func chunkRanges(totalSize: Int64, chunkSize: Int) -> [Range<Int64>] {
        let safeTotal = max(0, totalSize)
        let safeChunk = Int64(max(1, chunkSize))
        if safeTotal == 0 {
            return [0..<0]
        }
        var ranges: [Range<Int64>] = []
        var offset: Int64 = 0
        while offset < safeTotal {
            let end = min(offset + safeChunk, safeTotal)
            ranges.append(offset..<end)
            offset = end
        }
        return ranges
    }
}

// MARK: - Internal API Envelopes

private func decodeFlexString<K: CodingKey>(from container: KeyedDecodingContainer<K>, forKey key: K) -> String? {
    if let s = try? container.decodeIfPresent(String.self, forKey: key) {
        return s
    }
    if let i = try? container.decodeIfPresent(Int64.self, forKey: key) {
        return String(i)
    }
    if let d = try? container.decodeIfPresent(Double.self, forKey: key) {
        return String(d)
    }
    return nil
}

private func decodeFlexInt64<K: CodingKey>(from container: KeyedDecodingContainer<K>, forKey key: K) -> Int64? {
    if let i = try? container.decodeIfPresent(Int64.self, forKey: key) {
        return i
    }
    if let d = try? container.decodeIfPresent(Double.self, forKey: key) {
        return Int64(d)
    }
    if let s = try? container.decodeIfPresent(String.self, forKey: key), let i = Int64(s) {
        return i
    }
    return nil
}

private struct ListResponse: Decodable {
    let items: [SanDriveNode]

    private enum Keys: String, CodingKey {
        case items
        case entries
        case nodes
        case children
        case files
    }

    init(from decoder: Decoder) throws {
        if let single = try? decoder.singleValueContainer(),
           let array = try? single.decode([SanDriveNode].self) {
            items = array
            return
        }
        let c = try decoder.container(keyedBy: Keys.self)
        for key in [Keys.items, .entries, .nodes, .children, .files] {
            if c.contains(key) {
                if (try? c.decodeNil(forKey: key)) == true {
                    items = []
                } else {
                    items = try c.decode([SanDriveNode].self, forKey: key)
                }
                return
            }
        }
        throw DecodingError.keyNotFound(
            Keys.items,
            DecodingError.Context(codingPath: c.codingPath, debugDescription: "Expected list array (items/entries/nodes/children/files)")
        )
    }
}

private struct NodeResponse: Decodable {
    let node: SanDriveNode

    private enum Keys: String, CodingKey {
        case node
        case item
    }

    init(from decoder: Decoder) throws {
        if let c = try? decoder.container(keyedBy: Keys.self) {
            if c.contains(.node), let wrapped = try? c.decode(SanDriveNode.self, forKey: .node) {
                node = wrapped
                return
            }
            if c.contains(.item), let wrapped = try? c.decode(SanDriveNode.self, forKey: .item) {
                node = wrapped
                return
            }
        }
        node = try SanDriveNode(from: decoder)
    }
}

private struct UploadInitRequest: Encodable {
    let path: String
    let totalSize: Int64
    let chunkSize: Int
    let mimeType: String?

    enum CodingKeys: String, CodingKey {
        case path
        case totalSize = "total_size"
        case chunkSize = "chunk_size"
        case mimeType = "mime_type"
    }
}

private struct UploadInitResponse: Decodable {
    let session: SanDriveUploadSession

    private enum Keys: String, CodingKey {
        case session
        case upload
    }

    init(from decoder: Decoder) throws {
        if let c = try? decoder.container(keyedBy: Keys.self) {
            if c.contains(.session), let wrapped = try? c.decode(SanDriveUploadSession.self, forKey: .session) {
                session = wrapped
                return
            }
            if c.contains(.upload), let wrapped = try? c.decode(SanDriveUploadSession.self, forKey: .upload) {
                session = wrapped
                return
            }
        }
        session = try SanDriveUploadSession(from: decoder)
    }
}

private struct APIErrorEnvelope: Decodable {
    let error: String?
    let message: String?
}

/// Async Swift 6 client for the SanDrive REST API.
/// Safe to share across tasks (`Sendable`); contains no UI dependencies and works on macOS, iOS, and extensions.
public final class SanDriveClient: Sendable {
    public let config: SanDriveConfig
    private let session: URLSession

    public init(config: SanDriveConfig, session: URLSession = .shared) {
        self.config = config
        self.session = session
    }

    // MARK: - Endpoints

    public func health() async throws -> SanDriveHealth {
        let req = try makeRequest(path: "/health", method: "GET", authenticated: false)
        let data = try await perform(req)
        return try decode(SanDriveHealth.self, from: data)
    }

    public func list(path: String = "/") async throws -> [SanDriveNode] {
        let normalized = SanDrivePath.normalize(path)
        let req = try makeRequest(
            path: "/api/v1/ls",
            query: [URLQueryItem(name: "path", value: normalized)],
            method: "GET"
        )
        let data = try await perform(req)
        return try decode(ListResponse.self, from: data).items
    }

    public func stat(path: String) async throws -> SanDriveNode {
        let normalized = SanDrivePath.normalize(path)
        let req = try makeRequest(
            path: "/api/v1/stat",
            query: [URLQueryItem(name: "path", value: normalized)],
            method: "GET"
        )
        let data = try await perform(req)
        return try decode(NodeResponse.self, from: data).node
    }

    public func mkdir(path: String) async throws -> SanDriveNode {
        let normalized = SanDrivePath.normalize(path)
        let body = try JSONEncoder().encode(["path": normalized])
        let req = try makeRequest(
            path: "/api/v1/mkdir",
            method: "POST",
            contentType: "application/json",
            body: body
        )
        let data = try await perform(req)
        return try decode(NodeResponse.self, from: data).node
    }

    public func move(src: String, dst: String) async throws -> SanDriveNode {
        let body = try JSONEncoder().encode([
            "src": SanDrivePath.normalize(src),
            "dst": SanDrivePath.normalize(dst),
        ])
        let req = try makeRequest(
            path: "/api/v1/move",
            method: "POST",
            contentType: "application/json",
            body: body
        )
        let data = try await perform(req)
        return try decode(NodeResponse.self, from: data).node
    }

    public func delete(path: String, permanent: Bool = false) async throws {
        let normalized = SanDrivePath.normalize(path)
        let req = try makeRequest(
            path: "/api/v1/node",
            query: [
                URLQueryItem(name: "path", value: normalized),
                URLQueryItem(name: "permanent", value: permanent ? "1" : "0"),
            ],
            method: "DELETE"
        )
        _ = try await perform(req)
    }

    /// Streams a local file to SanDrive using chunked uploads (constant memory footprint for multi-GB files).
    public func uploadFile(
        localURL: URL,
        remotePath: String,
        mimeType: String? = nil,
        onProgress: (@Sendable (Int64, Int64) -> Void)? = nil
    ) async throws -> SanDriveNode {
        let fm = FileManager.default
        guard fm.fileExists(atPath: localURL.path) else {
            throw SanDriveError.fileNotFound
        }
        let attrs = try fm.attributesOfItem(atPath: localURL.path)
        let totalSize = (attrs[.size] as? NSNumber)?.int64Value ?? 0
        let normalized = SanDrivePath.normalize(remotePath)

        // 1. Initialize upload session.
        let initPayload = UploadInitRequest(
            path: normalized,
            totalSize: totalSize,
            chunkSize: config.chunkSize,
            mimeType: mimeType
        )
        let initBody = try JSONEncoder().encode(initPayload)
        let initReq = try makeRequest(
            path: "/api/v1/uploads/init",
            method: "POST",
            contentType: "application/json",
            body: initBody
        )
        let initData = try await perform(initReq)
        let uploadSession = try decode(UploadInitResponse.self, from: initData).session

        let effectiveChunkSize = uploadSession.chunkSize > 0 ? uploadSession.chunkSize : config.chunkSize
        let ranges = SanDrivePath.chunkRanges(totalSize: totalSize, chunkSize: effectiveChunkSize)

        // 2. Stream each chunk from disk.
        let handle = try FileHandle(forReadingFrom: localURL)
        defer { try? handle.close() }

        var uploadedBytes: Int64 = 0
        for (index, range) in ranges.enumerated() {
            if Task.isCancelled { throw SanDriveError.cancelled }
            let count = Int(range.upperBound - range.lowerBound)
            let chunk: Data
            if count == 0 {
                chunk = Data()
            } else {
                try handle.seek(toOffset: UInt64(range.lowerBound))
                chunk = try handle.read(upToCount: count) ?? Data()
            }
            let partReq = try makeRequest(
                path: "/api/v1/uploads/\(encodedPathSegment(uploadSession.id))/part/\(index)",
                method: "PUT",
                contentType: "application/octet-stream",
                body: chunk
            )
            _ = try await perform(partReq)
            uploadedBytes += Int64(chunk.count)
            onProgress?(uploadedBytes, totalSize)
        }

        if Task.isCancelled { throw SanDriveError.cancelled }

        // 3. Complete session.
        let completeReq = try makeRequest(
            path: "/api/v1/uploads/\(encodedPathSegment(uploadSession.id))/complete",
            method: "POST"
        )
        let completeData = try await perform(completeReq)
        return try decode(NodeResponse.self, from: completeData).node
    }

    /// Streams a remote file (or byte range) from SanDrive to `destinationURL`.
    @discardableResult
    public func downloadFile(
        remotePath: String,
        to destinationURL: URL,
        range: ClosedRange<Int64>? = nil
    ) async throws -> URL {
        let normalized = SanDrivePath.normalize(remotePath)
        var req = try makeRequest(
            path: "/api/v1/files/download",
            query: [URLQueryItem(name: "path", value: normalized)],
            method: "GET"
        )
        if let range {
            req.setValue("bytes=\(range.lowerBound)-\(range.upperBound)", forHTTPHeaderField: "Range")
        }

        let (bytes, response): (URLSession.AsyncBytes, URLResponse)
        do {
            (bytes, response) = try await session.bytes(for: req)
        } catch is CancellationError {
            throw SanDriveError.cancelled
        }

        guard let http = response as? HTTPURLResponse else {
            throw SanDriveError.invalidResponse
        }
        guard (200...299).contains(http.statusCode) else {
            var errorData = Data()
            for try await byte in bytes {
                errorData.append(byte)
                if errorData.count >= 16_384 { break }
            }
            throw mapHTTPError(statusCode: http.statusCode, data: errorData)
        }

        let fm = FileManager.default
        let parent = destinationURL.deletingLastPathComponent()
        try fm.createDirectory(at: parent, withIntermediateDirectories: true)
        let tmpURL = parent.appendingPathComponent(".sandrive-\(UUID().uuidString).tmp")
        fm.createFile(atPath: tmpURL.path, contents: nil)
        defer {
            if fm.fileExists(atPath: tmpURL.path) {
                try? fm.removeItem(at: tmpURL)
            }
        }

        let handle = try FileHandle(forWritingTo: tmpURL)
        var buffer = Data()
        buffer.reserveCapacity(65_536)
        do {
            for try await byte in bytes {
                if Task.isCancelled {
                    try? handle.close()
                    throw SanDriveError.cancelled
                }
                buffer.append(byte)
                if buffer.count >= 65_536 {
                    try handle.write(contentsOf: buffer)
                    buffer.removeAll(keepingCapacity: true)
                }
            }
            if !buffer.isEmpty {
                try handle.write(contentsOf: buffer)
            }
            try handle.close()
        } catch {
            try? handle.close()
            throw error
        }

        if fm.fileExists(atPath: destinationURL.path) {
            try fm.removeItem(at: destinationURL)
        }
        try fm.moveItem(at: tmpURL, to: destinationURL)
        return destinationURL
    }

    // MARK: - Helpers

    private func makeRequest(
        path: String,
        query: [URLQueryItem] = [],
        method: String,
        authenticated: Bool = true,
        contentType: String? = nil,
        body: Data? = nil
    ) throws -> URLRequest {
        guard var components = URLComponents(url: config.baseURL, resolvingAgainstBaseURL: false) else {
            throw SanDriveError.invalidURL
        }
        let basePath = components.path.hasSuffix("/")
            ? String(components.path.dropLast())
            : components.path
        let subPath = path.hasPrefix("/") ? path : "/" + path
        components.path = basePath + subPath
        if !query.isEmpty {
            components.queryItems = query
        }
        guard let url = components.url else {
            throw SanDriveError.invalidURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        if authenticated {
            request.setValue("Bearer \(config.token)", forHTTPHeaderField: "Authorization")
        }
        if let contentType {
            request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        }
        if let body {
            request.httpBody = body
        }
        return request
    }

    private func perform(_ request: URLRequest) async throws -> Data {
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: request)
        } catch is CancellationError {
            throw SanDriveError.cancelled
        }
        guard let http = response as? HTTPURLResponse else {
            throw SanDriveError.invalidResponse
        }
        guard (200...299).contains(http.statusCode) else {
            throw mapHTTPError(statusCode: http.statusCode, data: data)
        }
        return data
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            let reason = formatDecodingError(error)
            let preview = (String(data: data, encoding: .utf8) ?? "<binary \(data.count)B>")
                .replacingOccurrences(of: "\r", with: " ")
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let shortPreview = String(preview.prefix(140))
            let detail = shortPreview.isEmpty ? reason : "\(reason) | body: \(shortPreview)"
            throw SanDriveError.decodingError(detail)
        }
    }

    private func formatDecodingError(_ error: Error) -> String {
        guard let decodingError = error as? DecodingError else {
            return error.localizedDescription
        }
        func pathString(_ path: [CodingKey]) -> String {
            path.isEmpty ? "<root>" : path.map(\.stringValue).joined(separator: ".")
        }
        switch decodingError {
        case .keyNotFound(let key, let ctx):
            return "missing '\(key.stringValue)' at \(pathString(ctx.codingPath))"
        case .typeMismatch(let type, let ctx):
            return "expected \(type) at \(pathString(ctx.codingPath))"
        case .valueNotFound(let type, let ctx):
            return "null \(type) at \(pathString(ctx.codingPath))"
        case .dataCorrupted(let ctx):
            return "malformed JSON at \(pathString(ctx.codingPath)): \(ctx.debugDescription)"
        @unknown default:
            return decodingError.localizedDescription
        }
    }

    private func mapHTTPError(statusCode: Int, data: Data) -> SanDriveError {
        let message: String
        if let envelope = try? JSONDecoder().decode(APIErrorEnvelope.self, from: data) {
            message = envelope.message ?? envelope.error ?? ""
        } else {
            message = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        }
        switch statusCode {
        case 401: return .unauthorized
        case 403: return .forbidden
        case 404: return .notFound
        default: return .httpError(statusCode, String(message.prefix(240)))
        }
    }

    private func encodedPathSegment(_ raw: String) -> String {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/")
        return raw.addingPercentEncoding(withAllowedCharacters: allowed) ?? raw
    }
}
