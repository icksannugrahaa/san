#if !APPSTORE
import Foundation
import Network
import SwiftUI

enum TempMailError: LocalizedError {
    case missingBaseURL
    case invalidBaseURL
    case noDomainsAvailable
    case invalidUsername
    case missingGmailCredentials
    case invalidGmailAddress
    case imapError(String)
    case unsupportedOperation(String)
    case httpStatus(Int, String?)
    case unexpectedResponse

    var errorDescription: String? {
        switch self {
        case .missingBaseURL:
            return "Worker URL not configured yet. Set it in Setup."
        case .invalidBaseURL:
            return "Invalid URL. Use https:// (or http://localhost)."
        case .noDomainsAvailable:
            return "No domains available from provider."
        case .invalidUsername:
            return "Invalid username. Use letters, numbers, dots, underscores, or hyphens."
        case .missingGmailCredentials:
            return "Gmail address & App Password not configured. Set them in Setup."
        case .invalidGmailAddress:
            return "Invalid Gmail address."
        case let .imapError(detail):
            return "Gmail IMAP: \(detail)"
        case let .unsupportedOperation(detail):
            return detail
        case let .httpStatus(code, detail):
            if code == 401 || code == 403 {
                return "Access denied (HTTP \(code)). Check your API Key or session in Setup."
            }
            if let detail, !detail.isEmpty {
                return "HTTP \(code): \(detail)"
            }
            return "Server returned HTTP \(code)."
        case .unexpectedResponse:
            return "Unexpected response from temp-mail server."
        }
    }
}

// MARK: - Mailporary Ephemeral Browser Session Manager

/// Maintains in-memory `edge_sid` cookie sessions per base URL (never persisted to disk or logged).
actor MailporarySessionManager {
    static let shared = MailporarySessionManager()

    private static let browserUserAgent =
        "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/142.0.0.0 Safari/537.36"
    private static let navAccept =
        "text/html,application/xhtml+xml,application/xml;q=0.9,image/avif,image/webp,*/*;q=0.8"

    private var sessions: [String: URLSession] = [:]

    private func bootstrap(base: String, timeout: TimeInterval) async throws -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieAcceptPolicy = .always
        config.httpShouldSetCookies = true
        let session = URLSession(configuration: config)

        guard let navURL = URL(string: "\(base)/id") else {
            throw TempMailError.invalidBaseURL
        }
        var req = URLRequest(url: navURL, timeoutInterval: timeout)
        req.httpMethod = "GET"
        req.setValue(Self.browserUserAgent, forHTTPHeaderField: "User-Agent")
        req.setValue(Self.navAccept, forHTTPHeaderField: "Accept")
        req.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")

        let (_, response) = try await session.data(for: req)
        if let http = response as? HTTPURLResponse, !(200...399).contains(http.statusCode) {
            throw TempMailError.httpStatus(http.statusCode, "Failed to initialize Mailporary session")
        }
        sessions[base] = session
        return session
    }

    func verifySession(baseURL: String, timeout: TimeInterval = 15) async throws {
        guard let base = TempMailParser.normalizeBaseURL(baseURL) else {
            throw TempMailError.invalidBaseURL
        }
        _ = try await bootstrap(base: base, timeout: timeout)
    }

    func request(
        path: String,
        queryItems: [URLQueryItem]? = nil,
        method: String = "GET",
        baseURL: String,
        timeout: TimeInterval = 15
    ) async throws -> Data {
        guard let base = TempMailParser.normalizeBaseURL(baseURL) else {
            throw TempMailError.invalidBaseURL
        }

        let session: URLSession
        if let existing = sessions[base] {
            session = existing
        } else {
            session = try await bootstrap(base: base, timeout: timeout)
        }

        var comps = URLComponents(string: base + path)
        if let queryItems, !queryItems.isEmpty {
            comps?.queryItems = queryItems
            if let encoded = comps?.percentEncodedQuery {
                comps?.percentEncodedQuery = encoded.replacingOccurrences(of: "+", with: "%2B")
            }
        }
        guard let url = comps?.url else {
            throw TempMailError.invalidBaseURL
        }

        func makeAPIRequest() -> URLRequest {
            var req = URLRequest(url: url, timeoutInterval: timeout)
            req.httpMethod = method
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            req.setValue("mailporary", forHTTPHeaderField: "X-Requested-With")
            req.setValue("\(base)/id", forHTTPHeaderField: "Referer")
            req.setValue(base, forHTTPHeaderField: "Origin")
            req.setValue(Self.browserUserAgent, forHTTPHeaderField: "User-Agent")
            if method == "POST" {
                req.httpBody = Data()
            }
            return req
        }

        var (data, response) = try await session.data(for: makeAPIRequest())
        if let http = response as? HTTPURLResponse, http.statusCode == 403 {
            // edge_sid expires after ~1 hour; re-bootstrap once and retry.
            sessions.removeValue(forKey: base)
            let freshSession = try await bootstrap(base: base, timeout: timeout)
            (data, response) = try await freshSession.data(for: makeAPIRequest())
        }

        guard let http = response as? HTTPURLResponse else {
            throw TempMailError.unexpectedResponse
        }
        guard (200...299).contains(http.statusCode) else {
            var detail: String? = nil
            if let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                detail = (dict["error"] as? String) ?? (dict["message"] as? String)
            }
            throw TempMailError.httpStatus(http.statusCode, detail)
        }
        return data
    }
}

// MARK: - Gmail IMAP TLS Client

enum GmailIMAPClient {
    private static func escapeQuoted(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }

    private static func cleanPassword(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func testConnection(email: String, appPassword: String) async throws {
        let acct = email.trimmingCharacters(in: .whitespacesAndNewlines)
        let pass = cleanPassword(appPassword)
        guard TempMailParser.splitGmailAddress(acct) != nil else {
            throw TempMailError.invalidGmailAddress
        }
        guard !pass.isEmpty else {
            throw TempMailError.missingGmailCredentials
        }

        let session = IMAPSession(host: TempMailDefaults.gmailIMAPHost, port: TempMailDefaults.gmailIMAPPort)
        defer { session.close() }
        try await session.connect()
        try await session.command(#"LOGIN "\#(escapeQuoted(acct))" "\#(escapeQuoted(pass))""#)
        try await session.command("EXAMINE INBOX")
        _ = try? await session.command("LOGOUT")
    }

    static func fetchMessages(
        targetAddress: String,
        email: String,
        appPassword: String
    ) async throws -> [TempMailMessage] {
        let acct = email.trimmingCharacters(in: .whitespacesAndNewlines)
        let pass = cleanPassword(appPassword)
        let target = targetAddress.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard TempMailParser.splitGmailAddress(acct) != nil else {
            throw TempMailError.invalidGmailAddress
        }
        guard !pass.isEmpty else {
            throw TempMailError.missingGmailCredentials
        }

        let session = IMAPSession(host: TempMailDefaults.gmailIMAPHost, port: TempMailDefaults.gmailIMAPPort)
        defer { session.close() }
        try await session.connect()
        try await session.command(#"LOGIN "\#(escapeQuoted(acct))" "\#(escapeQuoted(pass))""#)
        try await session.command("EXAMINE INBOX")

        let searchResp = try await session.command(#"UID SEARCH TO "\#(escapeQuoted(target))""#)
        let searchText = String(data: searchResp.rawData, encoding: .utf8) ?? ""
        let allUIDs = TempMailParser.parseIMAPSearchUIDs(from: searchText)
        let newestUIDs = Array(allUIDs.suffix(20))
        guard !newestUIDs.isEmpty else {
            _ = try? await session.command("LOGOUT")
            return []
        }

        let uidSet = newestUIDs.joined(separator: ",")
        let fetchResp = try await session.command(
            "UID FETCH \(uidSet) (UID BODY.PEEK[HEADER.FIELDS (FROM TO CC DELIVERED-TO X-ORIGINAL-TO SUBJECT DATE)])"
        )
        _ = try? await session.command("LOGOUT")

        let blocks = extractFetchLiterals(from: fetchResp.rawData)
        var results: [TempMailMessage] = []
        for (uid, payload) in blocks {
            let raw = String(data: payload, encoding: .utf8)
                ?? String(data: payload, encoding: .isoLatin1)
                ?? ""
            let parsed = TempMailParser.parseRawEmail(raw, id: uid)
            if !parsed.recipients.isEmpty && !parsed.recipients.contains(target) {
                continue
            }
            results.append(parsed.message)
        }
        return results.sorted { a, b in
            switch (a.receivedAt, b.receivedAt) {
            case let (da?, db?):
                if da != db { return da > db }
                return (Int64(a.id) ?? 0) > (Int64(b.id) ?? 0)
            case (_?, nil):
                return true
            case (nil, _?):
                return false
            case (nil, nil):
                return (Int64(a.id) ?? 0) > (Int64(b.id) ?? 0)
            }
        }
    }

    static func fetchMessageDetail(
        message: TempMailMessage,
        email: String,
        appPassword: String
    ) async throws -> TempMailMessage {
        let acct = email.trimmingCharacters(in: .whitespacesAndNewlines)
        let pass = cleanPassword(appPassword)
        let uid = message.id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !uid.isEmpty, uid.allSatisfy(\.isNumber) else {
            throw TempMailError.imapError("Invalid message UID.")
        }
        guard TempMailParser.splitGmailAddress(acct) != nil else {
            throw TempMailError.invalidGmailAddress
        }
        guard !pass.isEmpty else {
            throw TempMailError.missingGmailCredentials
        }

        let session = IMAPSession(host: TempMailDefaults.gmailIMAPHost, port: TempMailDefaults.gmailIMAPPort)
        defer { session.close() }
        try await session.connect()
        try await session.command(#"LOGIN "\#(escapeQuoted(acct))" "\#(escapeQuoted(pass))""#)
        try await session.command("EXAMINE INBOX")
        let fetchResp = try await session.command("UID FETCH \(uid) (UID BODY.PEEK[])")
        _ = try? await session.command("LOGOUT")

        let blocks = extractFetchLiterals(from: fetchResp.rawData)
        guard let payload = blocks.first(where: { $0.uid == uid })?.data ?? blocks.first?.data else {
            throw TempMailError.imapError("Message body not found.")
        }
        let raw = String(data: payload, encoding: .utf8)
            ?? String(data: payload, encoding: .isoLatin1)
            ?? ""
        return TempMailParser.parseRawEmail(raw, id: uid, fallback: message).message
    }

    /// Parses IMAP untagged FETCH responses containing literal payloads (`{N}\r\n<N bytes>`).
    private static func extractFetchLiterals(from data: Data) -> [(uid: String, data: Data)] {
        let bytes = [UInt8](data)
        var results: [(uid: String, data: Data)] = []
        var i = 0
        var currentUID: String? = nil

        func readLine(from start: Int) -> (line: String, nextIndex: Int)? {
            var idx = start
            while idx < bytes.count {
                if bytes[idx] == 0x0A {
                    let end = (idx > start && bytes[idx - 1] == 0x0D) ? idx - 1 : idx
                    let slice = Data(bytes[start..<end])
                    let str = String(data: slice, encoding: .utf8) ?? String(data: slice, encoding: .isoLatin1) ?? ""
                    return (str, idx + 1)
                }
                idx += 1
            }
            return nil
        }

        while i < bytes.count {
            guard let (line, nextIdx) = readLine(from: i) else { break }
            i = nextIdx

            if line.hasPrefix("* "), line.uppercased().contains("FETCH") {
                if let uidRange = line.range(of: #"\bUID\s+(\d+)"#, options: [.regularExpression, .caseInsensitive]) {
                    let sub = String(line[uidRange])
                    let digits = sub.filter(\.isNumber)
                    if !digits.isEmpty { currentUID = digits }
                } else if let seqRange = line.range(of: #"^\*\s+(\d+)\s+FETCH"#, options: [.regularExpression, .caseInsensitive]) {
                    let sub = String(line[seqRange])
                    let digits = sub.filter(\.isNumber)
                    if !digits.isEmpty { currentUID = digits }
                }
            }

            if let literalRange = line.range(of: #"\{(\d+)\}$"#, options: .regularExpression) {
                let lenStr = line[literalRange].filter(\.isNumber)
                if let length = Int(lenStr), i + length <= bytes.count {
                    let payload = Data(bytes[i..<(i + length)])
                    i += length
                    if let uid = currentUID {
                        results.append((uid, payload))
                    } else {
                        results.append((String(results.count + 1), payload))
                    }
                    // Consume trailing line of this FETCH response so we don't misread closing paren
                    if let (tail, afterTail) = readLine(from: i) {
                        i = afterTail
                        if tail.contains(")") {
                            currentUID = nil
                        }
                    }
                }
            }
        }
        return results
    }

    private struct CommandResponse: Sendable {
        let rawData: Data
        let statusLine: String
    }

    private final class IMAPSession: @unchecked Sendable {
        private let connection: NWConnection
        private let queue = DispatchQueue(label: "id.my.sandroid.san.tempmail.imap")
        private let lock = NSLock()
        private var buffer = Data()
        private var tagCounter = 0
        private var closed = false

        init(host: String, port: UInt16) {
            let nwPort = NWEndpoint.Port(rawValue: port) ?? 993
            self.connection = NWConnection(host: .init(host), port: nwPort, using: .tls)
        }

        func connect(timeoutSeconds: Double = 15) async throws {
            try await withTimeout(seconds: timeoutSeconds) {
                try await self.waitUntilReady()
            }
            // Wait for server greeting (* OK ...)
            _ = try await withTimeout(seconds: timeoutSeconds) {
                try await self.readUntilGreeting()
            }
        }

        @discardableResult
        func command(_ cmd: String, timeoutSeconds: Double = 15) async throws -> CommandResponse {
            tagCounter += 1
            let tag = String(format: "A%04d", tagCounter)
            let wire = "\(tag) \(cmd)\r\n"
            let resp = try await withTimeout(seconds: timeoutSeconds) {
                try await self.send(Data(wire.utf8))
                return try await self.readUntilTagged(tag: tag)
            }
            let upper = resp.statusLine.uppercased()
            guard upper.hasPrefix("\(tag) OK") else {
                let detail = resp.statusLine.dropFirst(tag.count).trimmingCharacters(in: .whitespaces)
                throw TempMailError.imapError(detail.isEmpty ? "Command failed" : detail)
            }
            return resp
        }

        func close() {
            lock.lock()
            let already = closed
            closed = true
            lock.unlock()
            if !already {
                connection.cancel()
            }
        }

        private func withTimeout<T: Sendable>(
            seconds: Double,
            operation: @escaping @Sendable () async throws -> T
        ) async throws -> T {
            try await withThrowingTaskGroup(of: T.self) { group in
                group.addTask {
                    try await operation()
                }
                group.addTask {
                    try await Task.sleep(for: .seconds(seconds))
                    throw TempMailError.imapError("Connection timed out.")
                }
                defer { group.cancelAll() }
                guard let value = try await group.next() else {
                    throw TempMailError.imapError("Connection failed.")
                }
                return value
            }
        }

        private func waitUntilReady() async throws {
            final class ResumeGuard: @unchecked Sendable {
                private let lock = NSLock()
                private var resumed = false
                func claim() -> Bool {
                    lock.lock()
                    defer { lock.unlock() }
                    if resumed { return false }
                    resumed = true
                    return true
                }
            }
            let guardObj = ResumeGuard()
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                connection.stateUpdateHandler = { state in
                    switch state {
                    case .ready:
                        if guardObj.claim() { cont.resume() }
                    case let .failed(err):
                        if guardObj.claim() { cont.resume(throwing: TempMailError.imapError(err.localizedDescription)) }
                    case .cancelled:
                        if guardObj.claim() { cont.resume(throwing: TempMailError.imapError("Connection cancelled.")) }
                    default:
                        break
                    }
                }
                connection.start(queue: queue)
            }
        }

        private func send(_ data: Data) async throws {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                connection.send(content: data, completion: .contentProcessed { err in
                    if let err {
                        cont.resume(throwing: TempMailError.imapError(err.localizedDescription))
                    } else {
                        cont.resume()
                    }
                })
            }
        }

        private func appendBuffer(_ chunk: Data) {
            lock.withLock {
                buffer.append(chunk)
            }
        }

        private func popGreetingLine() -> Data? {
            lock.withLock {
                guard let nl = buffer.firstIndex(of: 0x0A) else { return nil }
                let lineEnd = buffer.index(after: nl)
                let line = Data(buffer[buffer.startIndex..<lineEnd])
                buffer.removeSubrange(buffer.startIndex..<lineEnd)
                return line
            }
        }

        private func receiveMore() async throws {
            let chunk: Data = try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Data, Error>) in
                connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { content, _, isComplete, error in
                    if let error {
                        cont.resume(throwing: TempMailError.imapError(error.localizedDescription))
                    } else if let content, !content.isEmpty {
                        cont.resume(returning: content)
                    } else if isComplete {
                        cont.resume(throwing: TempMailError.imapError("Server closed connection."))
                    } else {
                        cont.resume(returning: Data())
                    }
                }
            }
            appendBuffer(chunk)
        }

        private func readUntilGreeting() async throws -> Data {
            while true {
                if let line = popGreetingLine() {
                    let text = String(data: line, encoding: .utf8) ?? ""
                    if text.uppercased().hasPrefix("* OK") || text.uppercased().hasPrefix("* PREAUTH") {
                        return line
                    }
                    if text.uppercased().hasPrefix("* BYE") {
                        throw TempMailError.imapError("Server rejected connection.")
                    }
                    continue
                }
                try await receiveMore()
            }
        }

        private func readUntilTagged(tag: String) async throws -> CommandResponse {
            var collected = Data()
            while true {
                if let resp = try consumeTagged(tag: tag, into: &collected) {
                    return resp
                }
                try await receiveMore()
            }
        }

        private func consumeTagged(tag: String, into collected: inout Data) throws -> CommandResponse? {
            let tagPrefix = "\(tag) "
            while true {
                lock.lock()
                guard let nl = buffer.firstIndex(of: 0x0A) else {
                    lock.unlock()
                    return nil
                }
                let lineEnd = buffer.index(after: nl)
                let lineSlice = Data(buffer[buffer.startIndex..<lineEnd])
                let lineStr = (String(data: lineSlice, encoding: .utf8) ?? String(data: lineSlice, encoding: .isoLatin1) ?? "")
                    .trimmingCharacters(in: .newlines)
                let stripped = lineStr.hasSuffix("\r") ? String(lineStr.dropLast()) : lineStr

                // If line ends with a literal byte count `{N}`, ensure all N bytes have arrived before consuming
                if let litRange = stripped.range(of: #"\{(\d+)\}$"#, options: .regularExpression) {
                    let lenStr = stripped[litRange].filter(\.isNumber)
                    if let literalLen = Int(lenStr) {
                        let remainingCount = buffer.distance(from: lineEnd, to: buffer.endIndex)
                        if remainingCount < literalLen {
                            lock.unlock()
                            return nil
                        }
                        let litEnd = buffer.index(lineEnd, offsetBy: literalLen)
                        let block = Data(buffer[buffer.startIndex..<litEnd])
                        buffer.removeSubrange(buffer.startIndex..<litEnd)
                        lock.unlock()
                        collected.append(block)
                        continue
                    }
                }

                buffer.removeSubrange(buffer.startIndex..<lineEnd)
                lock.unlock()
                collected.append(lineSlice)

                if stripped.hasPrefix(tagPrefix) {
                    return CommandResponse(rawData: collected, statusLine: stripped)
                }
            }
        }
    }
}

/// Stateless HTTP client for Cloudflare Worker (`vwh/temp-mail`) and RichMail, plus Mailporary and Gmail IMAP adapters.
enum TempMailClient {
    private static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 15_0) SAN-TempMail/1.0"

    private static func makeRequest(
        url: URL,
        method: String = "GET",
        apiKey: String? = nil,
        timeout: TimeInterval = 20,
        jsonBody: [String: Any]? = nil
    ) throws -> URLRequest {
        var req = URLRequest(url: url, timeoutInterval: timeout)
        req.httpMethod = method
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let apiKey {
            let trimmed = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                req.setValue(trimmed, forHTTPHeaderField: "X-API-Key")
            }
        }
        if let jsonBody {
            req.httpBody = try JSONSerialization.data(withJSONObject: jsonBody)
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return req
    }

    private static func perform(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw TempMailError.unexpectedResponse
        }
        guard (200...299).contains(http.statusCode) else {
            var detail: String? = nil
            if let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                detail = (dict["error"] as? String) ?? (dict["message"] as? String)
            }
            throw TempMailError.httpStatus(http.statusCode, detail)
        }
        return data
    }

    static func fetchDomains(provider: TempMailProvider, baseURL: String, apiKey: String?) async throws -> [String] {
        switch provider {
        case .mailporary:
            return TempMailDefaults.mailporaryDomains
        case .mailporaryOutlook:
            return TempMailDefaults.mailporaryOutlookDomains
        case .google:
            return []
        case .cloudflare, .richmail:
            break
        }
        guard let normalized = TempMailParser.normalizeBaseURL(baseURL) else {
            throw baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? TempMailError.missingBaseURL
                : TempMailError.invalidBaseURL
        }
        let path = provider == .richmail ? "/api/domains" : "/domains"
        guard let url = URL(string: normalized + path) else { throw TempMailError.invalidBaseURL }
        let timeout: TimeInterval = provider == .richmail ? 45 : 15
        let req = try makeRequest(url: url, apiKey: provider == .cloudflare ? apiKey : nil, timeout: timeout)
        let data = try await perform(req)
        return TempMailParser.parseDomains(from: data, provider: provider)
    }

    static func generateMailporaryOutlookAddress(baseURL: String, existing: Set<String>) async throws -> String {
        guard let normalized = TempMailParser.normalizeBaseURL(baseURL) else {
            throw TempMailError.invalidBaseURL
        }
        let used = Set(existing.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })
        for _ in 0..<5 {
            let data = try await MailporarySessionManager.shared.request(
                path: "/api/mail/address",
                method: "POST",
                baseURL: normalized,
                timeout: 15
            )
            guard let addr = TempMailParser.parseMailporaryOutlookAddress(from: data) else {
                throw TempMailError.unexpectedResponse
            }
            if !used.contains(addr) {
                return addr
            }
        }
        throw TempMailError.unexpectedResponse
    }

    static func generateRichMailAddress(baseURL: String, domain: String?, customUsername: String?) async throws -> String {
        guard let normalized = TempMailParser.normalizeBaseURL(baseURL) else {
            throw TempMailError.invalidBaseURL
        }
        if let customUsername, !customUsername.isEmpty {
            guard let domain, !domain.isEmpty else { throw TempMailError.noDomainsAvailable }
            let cleanLocal = TempMailParser.sanitizeLocalPart(customUsername)
            guard !cleanLocal.isEmpty else { throw TempMailError.invalidUsername }
            guard let url = URL(string: normalized + "/api/mailbox") else { throw TempMailError.invalidBaseURL }
            let addr = "\(cleanLocal)@\(domain)"
            let req = try makeRequest(url: url, method: "POST", timeout: 45, jsonBody: ["address": addr])
            let data = try await perform(req)
            if let returned = TempMailParser.parseRichMailGeneratedAddress(from: data) {
                return returned
            }
            return addr
        } else {
            var comps = URLComponents(string: normalized + "/api/generate")
            if let domain, !domain.isEmpty {
                comps?.queryItems = [URLQueryItem(name: "domain", value: domain)]
            }
            guard let url = comps?.url else { throw TempMailError.invalidBaseURL }
            let req = try makeRequest(url: url, timeout: 45)
            let data = try await perform(req)
            guard let addr = TempMailParser.parseRichMailGeneratedAddress(from: data) else {
                throw TempMailError.unexpectedResponse
            }
            return addr
        }
    }

    static func fetchMessages(
        address: String,
        provider: TempMailProvider,
        baseURL: String,
        apiKey: String?,
        gmailEmail: String? = nil,
        gmailAppPassword: String? = nil
    ) async throws -> [TempMailMessage] {
        let cleanAddr = address.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch provider {
        case .cloudflare:
            guard let normalized = TempMailParser.normalizeBaseURL(baseURL) else {
                throw TempMailError.invalidBaseURL
            }
            let encoded = cleanAddr.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? cleanAddr
            guard let url = URL(string: "\(normalized)/emails/\(encoded)") else { throw TempMailError.invalidBaseURL }
            let req = try makeRequest(url: url, apiKey: apiKey, timeout: 15)
            let data = try await perform(req)
            return TempMailParser.parseCloudflareMessages(from: data, targetAddress: cleanAddr)

        case .richmail:
            guard let normalized = TempMailParser.normalizeBaseURL(baseURL) else {
                throw TempMailError.invalidBaseURL
            }
            var comps = URLComponents(string: normalized + "/api/emails")
            comps?.queryItems = [URLQueryItem(name: "address", value: cleanAddr)]
            guard let url = comps?.url else { throw TempMailError.invalidBaseURL }
            let req = try makeRequest(url: url, timeout: 30)
            let data = try await perform(req)
            return TempMailParser.parseRichMailMessages(from: data)

        case .mailporary, .mailporaryOutlook:
            guard let normalized = TempMailParser.normalizeBaseURL(baseURL) else {
                throw TempMailError.invalidBaseURL
            }
            let data = try await MailporarySessionManager.shared.request(
                path: "/api/mail/messages",
                queryItems: [URLQueryItem(name: "email", value: cleanAddr)],
                baseURL: normalized,
                timeout: 15
            )
            guard let parsed = TempMailParser.parseMailporaryMessages(from: data) else {
                throw TempMailError.unexpectedResponse
            }
            return parsed

        case .google:
            guard let gmailEmail, !gmailEmail.isEmpty, let gmailAppPassword, !gmailAppPassword.isEmpty else {
                throw TempMailError.missingGmailCredentials
            }
            return try await GmailIMAPClient.fetchMessages(
                targetAddress: cleanAddr,
                email: gmailEmail,
                appPassword: gmailAppPassword
            )
        }
    }

    static func fetchMessageDetail(
        message: TempMailMessage,
        provider: TempMailProvider,
        baseURL: String,
        apiKey: String?,
        targetAddress: String? = nil,
        gmailEmail: String? = nil,
        gmailAppPassword: String? = nil
    ) async throws -> TempMailMessage {
        let encodedId = message.id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? message.id
        switch provider {
        case .cloudflare:
            guard let normalized = TempMailParser.normalizeBaseURL(baseURL) else {
                throw TempMailError.invalidBaseURL
            }
            guard let url = URL(string: "\(normalized)/inbox/\(encodedId)") else { throw TempMailError.invalidBaseURL }
            let req = try makeRequest(url: url, apiKey: apiKey, timeout: 15)
            let data = try await perform(req)
            return TempMailParser.parseCloudflareDetail(from: data, fallback: message) ?? message

        case .richmail:
            guard let normalized = TempMailParser.normalizeBaseURL(baseURL) else {
                throw TempMailError.invalidBaseURL
            }
            guard let url = URL(string: "\(normalized)/api/email/\(encodedId)") else { throw TempMailError.invalidBaseURL }
            let req = try makeRequest(url: url, timeout: 30)
            let data = try await perform(req)
            return TempMailParser.parseRichMailDetail(from: data, fallback: message) ?? message

        case .mailporary, .mailporaryOutlook:
            guard let normalized = TempMailParser.normalizeBaseURL(baseURL) else {
                throw TempMailError.invalidBaseURL
            }
            let addr = (targetAddress ?? message.to).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let data = try await MailporarySessionManager.shared.request(
                path: "/api/mail/message",
                queryItems: [
                    URLQueryItem(name: "email", value: addr),
                    URLQueryItem(name: "id", value: message.id),
                ],
                baseURL: normalized,
                timeout: 15
            )
            return TempMailParser.parseMailporaryDetail(from: data, fallback: message) ?? message

        case .google:
            guard let gmailEmail, !gmailEmail.isEmpty, let gmailAppPassword, !gmailAppPassword.isEmpty else {
                throw TempMailError.missingGmailCredentials
            }
            return try await GmailIMAPClient.fetchMessageDetail(
                message: message,
                email: gmailEmail,
                appPassword: gmailAppPassword
            )
        }
    }

    static func deleteInbox(
        address: String,
        provider: TempMailProvider,
        baseURL: String,
        apiKey: String?
    ) async throws {
        let cleanAddr = address.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch provider {
        case .cloudflare:
            guard let normalized = TempMailParser.normalizeBaseURL(baseURL) else {
                throw TempMailError.invalidBaseURL
            }
            let encoded = cleanAddr.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? cleanAddr
            guard let url = URL(string: "\(normalized)/emails/\(encoded)") else { throw TempMailError.invalidBaseURL }
            let req = try makeRequest(url: url, method: "DELETE", apiKey: apiKey, timeout: 15)
            _ = try await perform(req)

        case .richmail:
            guard let normalized = TempMailParser.normalizeBaseURL(baseURL) else {
                throw TempMailError.invalidBaseURL
            }
            var comps = URLComponents(string: normalized + "/api/emails")
            comps?.queryItems = [URLQueryItem(name: "address", value: cleanAddr)]
            guard let url = comps?.url else { throw TempMailError.invalidBaseURL }
            let req = try makeRequest(url: url, method: "DELETE", timeout: 25)
            _ = try await perform(req)

        case .mailporary, .mailporaryOutlook, .google:
            throw TempMailError.unsupportedOperation("\(provider.displayName) does not support remote inbox deletion.")
        }
    }

    static func deleteMessage(
        messageId: String,
        provider: TempMailProvider,
        baseURL: String,
        apiKey: String?
    ) async throws {
        let encodedId = messageId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? messageId
        switch provider {
        case .cloudflare:
            guard let normalized = TempMailParser.normalizeBaseURL(baseURL) else {
                throw TempMailError.invalidBaseURL
            }
            guard let url = URL(string: "\(normalized)/inbox/\(encodedId)") else { throw TempMailError.invalidBaseURL }
            let req = try makeRequest(url: url, method: "DELETE", apiKey: apiKey, timeout: 15)
            _ = try await perform(req)

        case .richmail:
            guard let normalized = TempMailParser.normalizeBaseURL(baseURL) else {
                throw TempMailError.invalidBaseURL
            }
            guard let url = URL(string: "\(normalized)/api/email/\(encodedId)") else { throw TempMailError.invalidBaseURL }
            let req = try makeRequest(url: url, method: "DELETE", timeout: 25)
            _ = try await perform(req)

        case .mailporary, .mailporaryOutlook, .google:
            throw TempMailError.unsupportedOperation("\(provider.displayName) does not support remote message deletion.")
        }
    }
}

// MARK: - Store

@MainActor
final class TempMailStore: ObservableObject {
    static let shared = TempMailStore()

    private static let providerKey = "san.tempmail.provider.v1"
    private static let cfBaseURLKey = "san.tempmail.cfBaseURL.v1"
    private static let richMailBaseURLKey = "san.tempmail.richMailBaseURL.v1"
    private static let mailporaryBaseURLKey = "san.tempmail.mailporaryBaseURL.v1"
    private static let gmailEmailKey = "san.tempmail.gmailEmail.v1"
    private static let gmailAliasModeKey = "san.tempmail.gmailAliasMode.v1"
    private static let mailboxesKey = "san.tempmail.mailboxes.v1"
    private static let activeAddressKey = "san.tempmail.activeAddress.v1"
    private static let apiKeyKeychainKey = "tempmail-cf-api-key"
    private static let gmailAppPasswordKeychainKey = "tempmail-gmail-app-password"

    @Published var provider: TempMailProvider {
        didSet {
            UserDefaults.standard.set(provider.rawValue, forKey: Self.providerKey)
        }
    }

    @Published var cloudflareBaseURL: String {
        didSet {
            UserDefaults.standard.set(cloudflareBaseURL, forKey: Self.cfBaseURLKey)
        }
    }

    @Published var richMailBaseURL: String {
        didSet {
            UserDefaults.standard.set(richMailBaseURL, forKey: Self.richMailBaseURLKey)
        }
    }

    @Published var mailporaryBaseURL: String {
        didSet {
            UserDefaults.standard.set(mailporaryBaseURL, forKey: Self.mailporaryBaseURLKey)
        }
    }

    @Published var gmailEmail: String {
        didSet {
            UserDefaults.standard.set(gmailEmail, forKey: Self.gmailEmailKey)
        }
    }

    @Published var gmailAliasMode: GmailAliasMode {
        didSet {
            UserDefaults.standard.set(gmailAliasMode.rawValue, forKey: Self.gmailAliasModeKey)
        }
    }

    @Published private(set) var hasCloudflareAPIKey: Bool = false
    @Published private(set) var hasGmailAppPassword: Bool = false
    @Published private(set) var domains: [String] = []
    @Published var selectedDomain: String = ""

    @Published private(set) var mailboxes: [TempMailAddress] = []
    @Published private(set) var activeMailbox: TempMailAddress? = nil

    @Published private(set) var messages: [TempMailMessage] = []
    @Published var selectedMessageId: String? = nil

    @Published private(set) var isLoadingDomains: Bool = false
    @Published private(set) var isGenerating: Bool = false
    @Published private(set) var isLoadingInbox: Bool = false
    @Published private(set) var isLoadingDetail: Bool = false
    @Published var autoRefreshEnabled: Bool = true
    @Published private(set) var lastRefreshAt: Date? = nil
    @Published var statusError: String? = nil
    @Published var statusNote: String? = nil

    /// Cached full bodies keyed by message ID so we don't re-fetch `/inbox/{id}` on every poll.
    private var detailCache: [String: TempMailMessage] = [:]
    private var pollTask: Task<Void, Never>? = nil
    private var loaded = false

    private init() {
        let d = UserDefaults.standard
        if let rawProv = d.string(forKey: Self.providerKey),
           let parsed = TempMailProvider(rawValue: rawProv) {
            self.provider = parsed
        } else {
            self.provider = TempMailDefaults.defaultProvider
        }
        self.cloudflareBaseURL = d.string(forKey: Self.cfBaseURLKey) ?? TempMailDefaults.defaultCloudflareBaseURL
        self.richMailBaseURL = d.string(forKey: Self.richMailBaseURLKey) ?? TempMailDefaults.defaultRichMailBaseURL
        self.mailporaryBaseURL = d.string(forKey: Self.mailporaryBaseURLKey) ?? TempMailDefaults.defaultMailporaryBaseURL
        self.gmailEmail = d.string(forKey: Self.gmailEmailKey) ?? ""
        if let rawMode = d.string(forKey: Self.gmailAliasModeKey),
           let parsedMode = GmailAliasMode(rawValue: rawMode) {
            self.gmailAliasMode = parsedMode
        } else {
            self.gmailAliasMode = .auto
        }
        self.hasCloudflareAPIKey = !(KeychainStore.shared.get(Self.apiKeyKeychainKey) ?? "").isEmpty
        self.hasGmailAppPassword = !(KeychainStore.shared.get(Self.gmailAppPasswordKeychainKey) ?? "").isEmpty
    }

    func ensureLoaded() {
        guard !loaded else { return }
        loaded = true
        let d = UserDefaults.standard
        if let data = d.data(forKey: Self.mailboxesKey),
           let decoded = try? JSONDecoder().decode([TempMailAddress].self, from: data) {
            mailboxes = decoded
        }
        if let activeId = d.string(forKey: Self.activeAddressKey)?.lowercased(),
           let found = mailboxes.first(where: { $0.id == activeId }) {
            activeMailbox = found
        } else {
            activeMailbox = mailboxes.first
        }
    }

    var currentProviderBaseURL: String {
        switch provider {
        case .cloudflare: cloudflareBaseURL
        case .richmail: richMailBaseURL
        case .mailporary, .mailporaryOutlook: mailporaryBaseURL
        case .google: TempMailDefaults.gmailIMAPVirtualBaseURL
        }
    }

    var isCurrentProviderConfigured: Bool {
        switch provider {
        case .google:
            return TempMailParser.splitGmailAddress(gmailEmail) != nil && hasGmailAppPassword
        case .cloudflare, .richmail, .mailporary, .mailporaryOutlook:
            return TempMailParser.normalizeBaseURL(currentProviderBaseURL) != nil
        }
    }

    var selectedMessage: TempMailMessage? {
        guard let id = selectedMessageId else { return nil }
        return messages.first(where: { $0.id == id })
    }

    func saveCloudflareAPIKey(_ key: String) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            KeychainStore.shared.remove(Self.apiKeyKeychainKey)
            hasCloudflareAPIKey = false
        } else {
            KeychainStore.shared.set(Self.apiKeyKeychainKey, value: trimmed)
            hasCloudflareAPIKey = true
        }
    }

    func saveGmailAppPassword(_ password: String) {
        let trimmed = password.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            KeychainStore.shared.remove(Self.gmailAppPasswordKeychainKey)
            hasGmailAppPassword = false
        } else {
            KeychainStore.shared.set(Self.gmailAppPasswordKeychainKey, value: trimmed)
            hasGmailAppPassword = true
        }
    }

    private func currentAPIKey() -> String? {
        KeychainStore.shared.get(Self.apiKeyKeychainKey)
    }

    private func currentGmailAppPassword() -> String? {
        KeychainStore.shared.get(Self.gmailAppPasswordKeychainKey)
    }

    // MARK: - Polling Lifecycle (0% CPU when view is hidden)

    func setViewActive(_ active: Bool) {
        ensureLoaded()
        if active {
            if domains.isEmpty && isCurrentProviderConfigured {
                Task { await refreshDomains(silent: true) }
            }
            if activeMailbox != nil {
                Task { await refreshInbox(silent: true) }
            }
            startPollingIfNeeded()
        } else {
            stopPolling()
        }
    }

    func startPollingIfNeeded() {
        stopPolling()
        guard autoRefreshEnabled else { return }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(8))
                guard !Task.isCancelled, let self else { break }
                if self.autoRefreshEnabled, self.activeMailbox != nil, !self.isLoadingInbox {
                    await self.refreshInbox(silent: true)
                }
            }
        }
    }

    func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
    }

    // MARK: - Actions

    func refreshDomains(silent: Bool = false) async {
        guard !isLoadingDomains else { return }
        let prov = provider

        switch prov {
        case .google:
            domains = []
            selectedDomain = ""
            if silent { return }
            guard let pass = currentGmailAppPassword(), !pass.isEmpty,
                  TempMailParser.splitGmailAddress(gmailEmail) != nil else {
                statusError = TempMailError.missingGmailCredentials.localizedDescription
                statusNote = nil
                return
            }
            isLoadingDomains = true
            statusError = nil
            statusNote = "Testing Gmail IMAP…"
            defer { isLoadingDomains = false }
            do {
                try await GmailIMAPClient.testConnection(email: gmailEmail, appPassword: pass)
                statusError = nil
                statusNote = "Gmail IMAP connected"
            } catch {
                statusError = error.localizedDescription
                statusNote = nil
            }
            return

        case .mailporaryOutlook:
            let base = currentProviderBaseURL
            guard TempMailParser.normalizeBaseURL(base) != nil else {
                domains = []
                selectedDomain = ""
                if !silent {
                    statusError = TempMailError.missingBaseURL.localizedDescription
                    statusNote = nil
                }
                return
            }
            domains = TempMailDefaults.mailporaryOutlookDomains
            if !domains.contains(selectedDomain) {
                selectedDomain = domains.first ?? ""
            }
            if !silent {
                isLoadingDomains = true
                statusError = nil
                statusNote = "Verifying Mailporary session…"
                defer { isLoadingDomains = false }
                do {
                    try await MailporarySessionManager.shared.verifySession(baseURL: base)
                    statusError = nil
                    statusNote = "Session ready · \(domains.count) domains"
                } catch {
                    statusError = error.localizedDescription
                    statusNote = nil
                }
            }
            return

        case .mailporary:
            let base = currentProviderBaseURL
            guard TempMailParser.normalizeBaseURL(base) != nil else {
                domains = []
                selectedDomain = ""
                if !silent {
                    statusError = TempMailError.missingBaseURL.localizedDescription
                }
                return
            }
            domains = TempMailDefaults.mailporaryDomains
            if !domains.contains(selectedDomain) {
                selectedDomain = domains.first ?? ""
            }
            if !silent {
                isLoadingDomains = true
                statusError = nil
                statusNote = "Verifying Mailporary session…"
                defer { isLoadingDomains = false }
                do {
                    try await MailporarySessionManager.shared.verifySession(baseURL: base)
                    statusError = nil
                    statusNote = "Session ready · \(domains.count) domains"
                } catch {
                    statusError = error.localizedDescription
                    statusNote = nil
                }
            }
            return

        case .cloudflare, .richmail:
            break
        }

        let base = currentProviderBaseURL
        guard TempMailParser.normalizeBaseURL(base) != nil else {
            domains = []
            selectedDomain = ""
            if !silent {
                statusError = TempMailError.missingBaseURL.localizedDescription
            }
            return
        }

        isLoadingDomains = true
        if !silent {
            statusError = nil
            statusNote = prov == .richmail ? "Waking RichMail & loading domains…" : "Loading domains…"
        }
        defer { isLoadingDomains = false }

        do {
            let live = try await TempMailClient.fetchDomains(
                provider: prov,
                baseURL: base,
                apiKey: prov == .cloudflare ? currentAPIKey() : nil
            )
            guard !live.isEmpty else {
                throw TempMailError.noDomainsAvailable
            }
            domains = live
            if !domains.contains(selectedDomain) {
                selectedDomain = domains.first ?? ""
            }
            if !silent {
                statusError = nil
                statusNote = "Loaded \(live.count) domain\(live.count == 1 ? "" : "s")"
            }
        } catch {
            if prov == .richmail && domains.isEmpty {
                domains = TempMailDefaults.richMailFallbackDomains
                if selectedDomain.isEmpty { selectedDomain = domains.first ?? "" }
            }
            if !silent {
                statusError = error.localizedDescription
                statusNote = nil
            }
        }
    }

    func generateRandomAddress(preferredDomain: String? = nil) async {
        guard !isGenerating else { return }
        ensureLoaded()
        let prov = provider

        if prov == .google {
            guard TempMailParser.splitGmailAddress(gmailEmail) != nil, hasGmailAppPassword else {
                statusError = TempMailError.missingGmailCredentials.localizedDescription
                return
            }
            isGenerating = true
            statusError = nil
            statusNote = nil
            defer { isGenerating = false }

            let existing = Set(mailboxes.map(\.id))
            guard let alias = TempMailParser.buildGmailAlias(
                baseEmail: gmailEmail,
                mode: gmailAliasMode,
                used: existing
            ) else {
                statusError = TempMailError.invalidGmailAddress.localizedDescription
                return
            }
            let entry = TempMailAddress(
                address: alias,
                provider: .google,
                baseURL: TempMailDefaults.gmailIMAPVirtualBaseURL
            )
            activateNewMailbox(entry)
            await refreshInbox(silent: true)
            return
        }

        let base = currentProviderBaseURL
        guard let normalizedBase = TempMailParser.normalizeBaseURL(base) else {
            statusError = TempMailError.missingBaseURL.localizedDescription
            return
        }

        isGenerating = true
        statusError = nil
        switch prov {
        case .richmail:
            statusNote = "Creating RichMail inbox…"
        case .mailporaryOutlook:
            statusNote = "Requesting Outlook/Hotmail address…"
        default:
            statusNote = nil
        }
        defer { isGenerating = false }

        do {
            if prov.usesDomainsList && domains.isEmpty {
                await refreshDomains(silent: true)
            }
            let chosenDomain: String?
            if let pref = preferredDomain, !pref.isEmpty {
                chosenDomain = pref
            } else if !selectedDomain.isEmpty && domains.contains(selectedDomain) {
                chosenDomain = selectedDomain
            } else {
                chosenDomain = domains.randomElement()
            }

            let newAddress: String
            switch prov {
            case .cloudflare:
                guard let dom = chosenDomain ?? domains.randomElement(), !dom.isEmpty else {
                    throw TempMailError.noDomainsAvailable
                }
                let existing = Set(mailboxes.map(\.id))
                var candidate = "\(TempMailParser.generateHumanUsername())@\(dom)"
                for _ in 0..<10 where existing.contains(candidate.lowercased()) {
                    candidate = "\(TempMailParser.generateHumanUsername())@\(dom)"
                }
                newAddress = candidate

            case .richmail:
                newAddress = try await TempMailClient.generateRichMailAddress(
                    baseURL: normalizedBase,
                    domain: chosenDomain,
                    customUsername: nil
                )

            case .mailporary:
                guard let dom = chosenDomain ?? TempMailDefaults.mailporaryDomains.randomElement(), !dom.isEmpty else {
                    throw TempMailError.noDomainsAvailable
                }
                let existing = Set(mailboxes.map(\.id))
                var candidate = "\(TempMailParser.generateMailporaryUsername())@\(dom)"
                for _ in 0..<20 where existing.contains(candidate.lowercased()) {
                    candidate = "\(TempMailParser.generateMailporaryUsername())@\(dom)"
                }
                newAddress = candidate

            case .mailporaryOutlook:
                let existing = Set(mailboxes.map(\.id))
                newAddress = try await TempMailClient.generateMailporaryOutlookAddress(
                    baseURL: normalizedBase,
                    existing: existing
                )

            case .google:
                return
            }

            let entry = TempMailAddress(address: newAddress, provider: prov, baseURL: normalizedBase)
            activateNewMailbox(entry)
            statusNote = nil
            await refreshInbox(silent: true)
        } catch {
            statusError = error.localizedDescription
            statusNote = nil
        }
    }

    func createCustomAddress(username: String, domain: String) async {
        guard !isGenerating else { return }
        ensureLoaded()
        let prov = provider

        if prov == .mailporaryOutlook {
            let trimmedInput = username.trimmingCharacters(in: .whitespacesAndNewlines)
            var rawLocal = trimmedInput
            var targetDomain = domain.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if let atIdx = trimmedInput.firstIndex(of: "@") {
                rawLocal = String(trimmedInput[..<atIdx])
                let pastedDomain = String(trimmedInput[trimmedInput.index(after: atIdx)...])
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .lowercased()
                if !pastedDomain.isEmpty {
                    guard TempMailDefaults.mailporaryOutlookDomains.contains(pastedDomain) else {
                        statusError = TempMailError.unsupportedOperation("Outlook Pool only supports @outlook.com and @hotmail.com addresses.").localizedDescription
                        return
                    }
                    targetDomain = pastedDomain
                }
            }
            let cleanLocal = TempMailParser.sanitizeLocalPart(rawLocal, allowPlus: true)
            guard !cleanLocal.isEmpty else {
                statusError = TempMailError.invalidUsername.localizedDescription
                return
            }
            let base = currentProviderBaseURL
            guard let normalizedBase = TempMailParser.normalizeBaseURL(base) else {
                statusError = TempMailError.missingBaseURL.localizedDescription
                return
            }
            if targetDomain.isEmpty || !TempMailDefaults.mailporaryOutlookDomains.contains(targetDomain) {
                targetDomain = TempMailDefaults.mailporaryOutlookDomains.contains(selectedDomain)
                    ? selectedDomain
                    : (TempMailDefaults.mailporaryOutlookDomains.first ?? "outlook.com")
            }

            isGenerating = true
            statusError = nil
            defer { isGenerating = false }

            let newAddress = "\(cleanLocal)@\(targetDomain)"
            let entry = TempMailAddress(address: newAddress, provider: .mailporaryOutlook, baseURL: normalizedBase)
            activateNewMailbox(entry)
            await refreshInbox(silent: false)
            return
        }

        let cleanUser = TempMailParser.sanitizeLocalPart(username)
        guard !cleanUser.isEmpty else {
            statusError = TempMailError.invalidUsername.localizedDescription
            return
        }

        if prov == .google {
            guard TempMailParser.splitGmailAddress(gmailEmail) != nil, hasGmailAppPassword else {
                statusError = TempMailError.missingGmailCredentials.localizedDescription
                return
            }
            isGenerating = true
            statusError = nil
            defer { isGenerating = false }

            guard let alias = TempMailParser.buildGmailAlias(
                baseEmail: gmailEmail,
                mode: .plus,
                used: [],
                customSuffix: cleanUser
            ) else {
                statusError = TempMailError.invalidGmailAddress.localizedDescription
                return
            }
            let entry = TempMailAddress(
                address: alias,
                provider: .google,
                baseURL: TempMailDefaults.gmailIMAPVirtualBaseURL
            )
            activateNewMailbox(entry)
            await refreshInbox(silent: true)
            return
        }

        let base = currentProviderBaseURL
        guard let normalizedBase = TempMailParser.normalizeBaseURL(base) else {
            statusError = TempMailError.missingBaseURL.localizedDescription
            return
        }
        let targetDomain = domain.isEmpty ? (selectedDomain.isEmpty ? (domains.first ?? "") : selectedDomain) : domain
        guard !targetDomain.isEmpty else {
            statusError = TempMailError.noDomainsAvailable.localizedDescription
            return
        }

        isGenerating = true
        statusError = nil
        defer { isGenerating = false }

        do {
            let newAddress: String
            switch prov {
            case .cloudflare, .mailporary:
                newAddress = "\(cleanUser)@\(targetDomain)"
            case .richmail:
                newAddress = try await TempMailClient.generateRichMailAddress(
                    baseURL: normalizedBase,
                    domain: targetDomain,
                    customUsername: cleanUser
                )
            case .mailporaryOutlook, .google:
                return
            }
            let entry = TempMailAddress(address: newAddress, provider: prov, baseURL: normalizedBase)
            activateNewMailbox(entry)
            await refreshInbox(silent: true)
        } catch {
            statusError = error.localizedDescription
        }
    }

    func selectMailbox(_ mailbox: TempMailAddress) {
        ensureLoaded()
        activeMailbox = mailbox
        selectedMessageId = nil
        messages = []
        statusError = nil
        persistMailboxes()
        Task { await refreshInbox(silent: false) }
    }

    func removeMailbox(_ mailbox: TempMailAddress) {
        ensureLoaded()
        mailboxes.removeAll { $0.id == mailbox.id }
        if activeMailbox?.id == mailbox.id {
            activeMailbox = mailboxes.first
            messages = []
            selectedMessageId = nil
            if activeMailbox != nil {
                Task { await refreshInbox(silent: true) }
            }
        }
        persistMailboxes()
    }

    func refreshInbox(silent: Bool = false) async {
        guard let mailbox = activeMailbox, !isLoadingInbox else { return }
        isLoadingInbox = true
        if !silent { statusError = nil }
        defer { isLoadingInbox = false }

        do {
            var fetched = try await TempMailClient.fetchMessages(
                address: mailbox.address,
                provider: mailbox.provider,
                baseURL: mailbox.baseURL,
                apiKey: mailbox.provider == .cloudflare ? currentAPIKey() : nil,
                gmailEmail: mailbox.provider == .google ? gmailEmail : nil,
                gmailAppPassword: mailbox.provider == .google ? currentGmailAppPassword() : nil
            )

            // Merge cached bodies so already-loaded messages keep their text/HTML and OTP badges
            for idx in fetched.indices {
                if !fetched[idx].hasBody, let cached = detailCache[fetched[idx].id] {
                    fetched[idx] = cached
                } else if fetched[idx].hasBody {
                    detailCache[fetched[idx].id] = fetched[idx]
                }
            }

            messages = fetched
            lastRefreshAt = Date()
            statusError = nil

            // Auto-hydrate the newest 2 messages lacking a body so OTP & Verify Link badges appear immediately
            let toHydrate = fetched.prefix(2).filter { !$0.hasBody }
            for msg in toHydrate {
                if let hydrated = try? await TempMailClient.fetchMessageDetail(
                    message: msg,
                    provider: mailbox.provider,
                    baseURL: mailbox.baseURL,
                    apiKey: mailbox.provider == .cloudflare ? currentAPIKey() : nil,
                    targetAddress: mailbox.address,
                    gmailEmail: mailbox.provider == .google ? gmailEmail : nil,
                    gmailAppPassword: mailbox.provider == .google ? currentGmailAppPassword() : nil
                ) {
                    detailCache[hydrated.id] = hydrated
                    if let idx = messages.firstIndex(where: { $0.id == hydrated.id }) {
                        messages[idx] = hydrated
                    }
                }
            }
        } catch {
            if !silent {
                statusError = error.localizedDescription
            }
        }
    }

    func openMessage(_ message: TempMailMessage) {
        selectedMessageId = message.id
        guard !message.hasBody, let mailbox = activeMailbox else { return }
        Task {
            isLoadingDetail = true
            defer { isLoadingDetail = false }
            do {
                let detailed = try await TempMailClient.fetchMessageDetail(
                    message: message,
                    provider: mailbox.provider,
                    baseURL: mailbox.baseURL,
                    apiKey: mailbox.provider == .cloudflare ? currentAPIKey() : nil,
                    targetAddress: mailbox.address,
                    gmailEmail: mailbox.provider == .google ? gmailEmail : nil,
                    gmailAppPassword: mailbox.provider == .google ? currentGmailAppPassword() : nil
                )
                detailCache[detailed.id] = detailed
                if let idx = messages.firstIndex(where: { $0.id == detailed.id }) {
                    messages[idx] = detailed
                }
            } catch {
                statusError = error.localizedDescription
            }
        }
    }

    func clearCurrentInbox() async {
        guard let mailbox = activeMailbox else { return }
        statusError = nil
        do {
            try await TempMailClient.deleteInbox(
                address: mailbox.address,
                provider: mailbox.provider,
                baseURL: mailbox.baseURL,
                apiKey: mailbox.provider == .cloudflare ? currentAPIKey() : nil
            )
            for m in messages { detailCache.removeValue(forKey: m.id) }
            messages = []
            selectedMessageId = nil
        } catch {
            // Some KV workers don't expose DELETE /emails/{addr}; show error cleanly.
            statusError = error.localizedDescription
        }
    }

    func deleteMessage(_ message: TempMailMessage) async {
        guard let mailbox = activeMailbox else { return }
        statusError = nil
        do {
            try await TempMailClient.deleteMessage(
                messageId: message.id,
                provider: mailbox.provider,
                baseURL: mailbox.baseURL,
                apiKey: mailbox.provider == .cloudflare ? currentAPIKey() : nil
            )
            detailCache.removeValue(forKey: message.id)
            messages.removeAll { $0.id == message.id }
            if selectedMessageId == message.id { selectedMessageId = nil }
        } catch {
            statusError = error.localizedDescription
        }
    }

    // MARK: - Persistence Helpers

    private func activateNewMailbox(_ entry: TempMailAddress) {
        mailboxes.removeAll { $0.id == entry.id }
        mailboxes.insert(entry, at: 0)
        if mailboxes.count > TempMailDefaults.maxSavedMailboxes {
            mailboxes = Array(mailboxes.prefix(TempMailDefaults.maxSavedMailboxes))
        }
        activeMailbox = entry
        messages = []
        selectedMessageId = nil
        persistMailboxes()
    }

    private func persistMailboxes() {
        let d = UserDefaults.standard
        if let data = try? JSONEncoder().encode(mailboxes) {
            d.set(data, forKey: Self.mailboxesKey)
        }
        if let activeId = activeMailbox?.id {
            d.set(activeId, forKey: Self.activeAddressKey)
        } else {
            d.removeObject(forKey: Self.activeAddressKey)
        }
    }
}
#endif
