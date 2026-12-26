#if !APPSTORE
import Foundation
import Security

enum SanVPNCloudflareError: LocalizedError, Sendable {
    case invalidInput(String)
    case workerScriptDownloadFailed(String)
    case apiError(String)
    case initFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidInput(let msg): return msg
        case .workerScriptDownloadFailed(let msg): return msg
        case .apiError(let msg): return msg
        case .initFailed(let msg): return msg
        }
    }
}

struct SanVPNDeployResult: Sendable {
    var kvNamespaceId: String
    var workerUrl: String
    var adminPassword: String
    var subUrl: String
}

enum SanVPNCloudflareClient {
    static let workerSourceURL = "https://raw.githubusercontent.com/CMToolbox/Warp.yaml/main/_worker.js"
    /// Fixed User-Agent required across /api/login, /api/reg, and /api/subtoken because the Worker
    /// derives its session key from md5(password + host + ua).
    static let fixedUserAgent = "SAN-VPN/1.0"
    static let compatibilityDate = "2024-11-06"

    static func generateStrongPassword(length: Int = 28) -> String {
        let charset = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_")
        var bytes = [UInt8](repeating: 0, count: length)
        let status = SecRandomCopyBytes(kSecRandomDefault, length, &bytes)
        if status == errSecSuccess {
            return String(bytes.map { charset[Int($0) % charset.count] })
        }
        return UUID().uuidString.replacingOccurrences(of: "-", with: "")
            + UUID().uuidString.replacingOccurrences(of: "-", with: "")
    }

    static func deployAndInitialize(
        accountId: String,
        workerName: String,
        apiToken: String,
        existingAdminPassword: String?,
        existingKVNamespaceId: String
    ) async throws -> SanVPNDeployResult {
        let trimmedAccountId = accountId.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedWorkerName = workerName.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedToken = apiToken.trimmingCharacters(in: .whitespacesAndNewlines)
        let secrets = [trimmedToken, existingAdminPassword ?? ""].filter { !$0.isEmpty }

        guard !trimmedAccountId.isEmpty, !trimmedWorkerName.isEmpty, !trimmedToken.isEmpty else {
            throw SanVPNCloudflareError.invalidInput("Account ID, Worker Name, and API Token are required.")
        }

        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }

        // 1. Download _worker.js and verify it contains handleSub.
        let workerJS = try await fetchWorkerScript(session: session)

        // 2. Reuse or create KV namespace `{workerName}-kv`.
        let kvTitle = "\(trimmedWorkerName)-kv"
        let kvId = try await ensureKVNamespace(
            session: session,
            accountId: trimmedAccountId,
            apiToken: trimmedToken,
            title: kvTitle,
            preferredId: existingKVNamespaceId,
            secrets: secrets
        )

        // 3. Ensure strong adminPassword.
        let adminPassword = (existingAdminPassword?.isEmpty == false)
            ? existingAdminPassword!
            : generateStrongPassword()
        let allSecrets = secrets + [adminPassword]

        // 4. Upload ES Module Worker script with KV binding + ADMIN secret_text.
        try await uploadWorkerScript(
            session: session,
            accountId: trimmedAccountId,
            workerName: trimmedWorkerName,
            apiToken: trimmedToken,
            kvNamespaceId: kvId,
            adminPassword: adminPassword,
            workerJS: workerJS,
            secrets: allSecrets
        )

        // 5. Enable workers.dev route & resolve subdomain URL.
        let workerUrl = try await enableAndResolveWorkerURL(
            session: session,
            accountId: trimmedAccountId,
            workerName: trimmedWorkerName,
            apiToken: trimmedToken,
            secrets: allSecrets
        )

        // 6. Auto-initialize Worker (3 retries, 2s backoff, fixed User-Agent).
        let subUrl = try await initializeWorkerWithRetry(
            session: session,
            workerUrl: workerUrl,
            adminPassword: adminPassword,
            secrets: allSecrets
        )

        return SanVPNDeployResult(
            kvNamespaceId: kvId,
            workerUrl: workerUrl,
            adminPassword: adminPassword,
            subUrl: subUrl
        )
    }

    // MARK: - Step 1: Fetch _worker.js

    private static func fetchWorkerScript(session: URLSession) async throws -> String {
        guard let url = URL(string: workerSourceURL) else {
            throw SanVPNCloudflareError.workerScriptDownloadFailed("Invalid _worker.js URL.")
        }
        var req = URLRequest(url: url, timeoutInterval: 30)
        req.setValue(fixedUserAgent, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: req)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(code),
              let js = String(data: data, encoding: .utf8),
              js.contains("handleSub") else {
            throw SanVPNCloudflareError.workerScriptDownloadFailed(
                "Could not download valid CMToolbox/Warp.yaml _worker.js (HTTP \(code))."
            )
        }
        return js
    }

    // MARK: - Step 2: KV Namespace

    private static func ensureKVNamespace(
        session: URLSession,
        accountId: String,
        apiToken: String,
        title: String,
        preferredId: String,
        secrets: [String]
    ) async throws -> String {
        let listURL = URL(string: "https://api.cloudflare.com/client/v4/accounts/\(accountId)/storage/kv/namespaces?per_page=100")!
        let listJSON = try await cfJSONRequest(
            session: session,
            url: listURL,
            method: "GET",
            apiToken: apiToken,
            body: nil,
            secrets: secrets
        )
        if let results = listJSON["result"] as? [[String: Any]] {
            if !preferredId.isEmpty, results.contains(where: { ($0["id"] as? String) == preferredId }) {
                return preferredId
            }
            if let existing = results.first(where: { ($0["title"] as? String) == title }),
               let id = existing["id"] as? String, !id.isEmpty {
                return id
            }
        }

        let createURL = URL(string: "https://api.cloudflare.com/client/v4/accounts/\(accountId)/storage/kv/namespaces")!
        let body = try JSONSerialization.data(withJSONObject: ["title": title])
        let createJSON = try await cfJSONRequest(
            session: session,
            url: createURL,
            method: "POST",
            apiToken: apiToken,
            body: body,
            secrets: secrets
        )
        guard let result = createJSON["result"] as? [String: Any],
              let id = result["id"] as? String, !id.isEmpty else {
            throw SanVPNCloudflareError.apiError("Cloudflare did not return a KV namespace ID.")
        }
        return id
    }

    // MARK: - Step 4: Upload Worker ES Module

    private static func uploadWorkerScript(
        session: URLSession,
        accountId: String,
        workerName: String,
        apiToken: String,
        kvNamespaceId: String,
        adminPassword: String,
        workerJS: String,
        secrets: [String]
    ) async throws {
        guard let url = URL(string: "https://api.cloudflare.com/client/v4/accounts/\(accountId)/workers/scripts/\(workerName)") else {
            throw SanVPNCloudflareError.invalidInput("Invalid Worker name or Account ID.")
        }

        let metadataObject: [String: Any] = [
            "main_module": "_worker.js",
            "compatibility_date": compatibilityDate,
            "bindings": [
                [
                    "type": "kv_namespace",
                    "name": "KV",
                    "namespace_id": kvNamespaceId,
                ],
                [
                    "type": "secret_text",
                    "name": "ADMIN",
                    "text": adminPassword,
                ],
            ],
        ]
        let metadataData = try JSONSerialization.data(withJSONObject: metadataObject)

        let boundary = "----SANVPNBoundary\(UUID().uuidString.replacingOccurrences(of: "-", with: ""))"
        var body = Data()

        func append(_ string: String) {
            body.append(Data(string.utf8))
        }

        append("--\(boundary)\r\n")
        append("Content-Disposition: form-data; name=\"metadata\"; filename=\"metadata.json\"\r\n")
        append("Content-Type: application/json\r\n\r\n")
        body.append(metadataData)
        append("\r\n")

        append("--\(boundary)\r\n")
        append("Content-Disposition: form-data; name=\"_worker.js\"; filename=\"_worker.js\"\r\n")
        append("Content-Type: application/javascript+module\r\n\r\n")
        body.append(Data(workerJS.utf8))
        append("\r\n")

        append("--\(boundary)--\r\n")

        var req = URLRequest(url: url, timeoutInterval: 60)
        req.httpMethod = "PUT"
        req.setValue("Bearer \(apiToken)", forHTTPHeaderField: "Authorization")
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        req.setValue(fixedUserAgent, forHTTPHeaderField: "User-Agent")
        req.httpBody = body

        let (data, response) = try await session.data(for: req)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(code) else {
            let msg = parseCFError(data: data, fallback: "HTTP \(code)")
            throw SanVPNCloudflareError.apiError(SanVPNRedactor.redact("Worker upload failed: \(msg)", secrets: secrets))
        }
    }

    // MARK: - Step 5: Enable & Resolve Subdomain

    private static func enableAndResolveWorkerURL(
        session: URLSession,
        accountId: String,
        workerName: String,
        apiToken: String,
        secrets: [String]
    ) async throws -> String {
        let enableURL = URL(string: "https://api.cloudflare.com/client/v4/accounts/\(accountId)/workers/scripts/\(workerName)/subdomain")!
        let body = try JSONSerialization.data(withJSONObject: ["enabled": true])
        _ = try await cfJSONRequest(
            session: session,
            url: enableURL,
            method: "POST",
            apiToken: apiToken,
            body: body,
            secrets: secrets
        )

        let subURL = URL(string: "https://api.cloudflare.com/client/v4/accounts/\(accountId)/workers/subdomain")!
        let json = try await cfJSONRequest(
            session: session,
            url: subURL,
            method: "GET",
            apiToken: apiToken,
            body: nil,
            secrets: secrets
        )
        guard let result = json["result"] as? [String: Any],
              let subdomain = result["subdomain"] as? String, !subdomain.isEmpty else {
            throw SanVPNCloudflareError.apiError("Could not resolve account workers.dev subdomain. Ensure it is registered in Cloudflare.")
        }
        return "https://\(workerName).\(subdomain).workers.dev"
    }

    // MARK: - Step 6: Auto-Initialize (3x retry, 2s delay, fixed User-Agent)

    static func initializeWorkerWithRetry(
        session: URLSession,
        workerUrl: String,
        adminPassword: String,
        secrets: [String]
    ) async throws -> String {
        var lastError: Error = SanVPNCloudflareError.initFailed("Worker initialization failed.")
        for attempt in 1...3 {
            do {
                return try await initializeWorkerOnce(
                    session: session,
                    workerUrl: workerUrl,
                    adminPassword: adminPassword,
                    secrets: secrets
                )
            } catch {
                lastError = error
                if attempt < 3 {
                    try? await Task.sleep(for: .seconds(2))
                }
            }
        }
        throw lastError
    }

    private static func initializeWorkerOnce(
        session: URLSession,
        workerUrl: String,
        adminPassword: String,
        secrets: [String]
    ) async throws -> String {
        let base = workerUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))

        // 1. POST /api/login
        guard let loginURL = URL(string: "\(base)/api/login") else {
            throw SanVPNCloudflareError.initFailed("Invalid Worker URL.")
        }
        var loginReq = URLRequest(url: loginURL, timeoutInterval: 20)
        loginReq.httpMethod = "POST"
        loginReq.setValue(fixedUserAgent, forHTTPHeaderField: "User-Agent")
        loginReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
        loginReq.httpBody = try JSONSerialization.data(withJSONObject: ["password": adminPassword])

        let (loginData, loginResp) = try await session.data(for: loginReq)
        guard let loginHTTP = loginResp as? HTTPURLResponse, (200...299).contains(loginHTTP.statusCode) else {
            let status = (loginResp as? HTTPURLResponse)?.statusCode ?? 0
            let body = String(data: loginData, encoding: .utf8) ?? ""
            throw SanVPNCloudflareError.initFailed(
                SanVPNRedactor.redact("Login failed (HTTP \(status)): \(body.prefix(160))", secrets: secrets)
            )
        }
        let cookieHeader = extractCookieHeader(from: loginHTTP)

        // 2. POST /api/reg {"stage": "all"}
        guard let regURL = URL(string: "\(base)/api/reg") else {
            throw SanVPNCloudflareError.initFailed("Invalid /api/reg URL.")
        }
        var regReq = URLRequest(url: regURL, timeoutInterval: 60)
        regReq.httpMethod = "POST"
        regReq.setValue(fixedUserAgent, forHTTPHeaderField: "User-Agent")
        regReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !cookieHeader.isEmpty {
            regReq.setValue(cookieHeader, forHTTPHeaderField: "Cookie")
        }
        regReq.httpBody = try JSONSerialization.data(withJSONObject: ["stage": "all"])

        let (regData, regResp) = try await session.data(for: regReq)
        let regStatus = (regResp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(regStatus) else {
            let body = String(data: regData, encoding: .utf8) ?? ""
            throw SanVPNCloudflareError.initFailed(
                SanVPNRedactor.redact("WARP registration failed (HTTP \(regStatus)): \(body.prefix(160))", secrets: secrets)
            )
        }

        // 3. GET /api/subtoken
        guard let tokenURL = URL(string: "\(base)/api/subtoken") else {
            throw SanVPNCloudflareError.initFailed("Invalid /api/subtoken URL.")
        }
        var tokenReq = URLRequest(url: tokenURL, timeoutInterval: 20)
        tokenReq.httpMethod = "GET"
        tokenReq.setValue(fixedUserAgent, forHTTPHeaderField: "User-Agent")
        if !cookieHeader.isEmpty {
            tokenReq.setValue(cookieHeader, forHTTPHeaderField: "Cookie")
        }

        let (tokenData, tokenResp) = try await session.data(for: tokenReq)
        let tokenStatus = (tokenResp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(tokenStatus) else {
            let body = String(data: tokenData, encoding: .utf8) ?? ""
            throw SanVPNCloudflareError.initFailed(
                SanVPNRedactor.redact("Fetching sub token failed (HTTP \(tokenStatus)): \(body.prefix(160))", secrets: secrets)
            )
        }

        if let json = try? JSONSerialization.jsonObject(with: tokenData) as? [String: Any] {
            for key in ["subUrl", "url", "sub"] {
                if let candidate = json[key] as? String, candidate.hasPrefix("http") {
                    return candidate
                }
            }
            if let token = json["token"] as? String, !token.isEmpty {
                return "\(base)/sub?token=\(token)"
            }
            if let dataObj = json["data"] as? [String: Any] {
                if let candidate = dataObj["url"] as? String, candidate.hasPrefix("http") {
                    return candidate
                }
                if let token = dataObj["token"] as? String, !token.isEmpty {
                    return "\(base)/sub?token=\(token)"
                }
            }
        }
        if let rawText = String(data: tokenData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
           rawText.hasPrefix("http") {
            return rawText
        }
        throw SanVPNCloudflareError.initFailed("Worker did not return a subscription URL from /api/subtoken.")
    }

    // MARK: - Helpers

    private static func extractCookieHeader(from response: HTTPURLResponse) -> String {
        var pairs: [String] = []
        if let setCookie = response.value(forHTTPHeaderField: "Set-Cookie") {
            // Multiple Set-Cookie values may be joined by comma; split carefully around attributes
            for part in setCookie.components(separatedBy: ",") {
                let firstSegment = part.split(separator: ";", maxSplits: 1).first
                    .map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
                if firstSegment.contains("=") {
                    let key = firstSegment.split(separator: "=", maxSplits: 1).first.map { $0.lowercased() } ?? ""
                    if !["expires", "path", "domain", "max-age", "samesite"].contains(key) {
                        pairs.append(firstSegment)
                    }
                }
            }
        }
        return pairs.joined(separator: "; ")
    }

    private static func cfJSONRequest(
        session: URLSession,
        url: URL,
        method: String,
        apiToken: String,
        body: Data?,
        secrets: [String]
    ) async throws -> [String: Any] {
        var req = URLRequest(url: url, timeoutInterval: 30)
        req.httpMethod = method
        req.setValue("Bearer \(apiToken)", forHTTPHeaderField: "Authorization")
        req.setValue(fixedUserAgent, forHTTPHeaderField: "User-Agent")
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = body
        }
        let (data, response) = try await session.data(for: req)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        let json = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        let success = (json["success"] as? Bool) ?? (200...299).contains(code)
        guard (200...299).contains(code), success else {
            let msg = parseCFError(data: data, fallback: "HTTP \(code)")
            throw SanVPNCloudflareError.apiError(SanVPNRedactor.redact("Cloudflare API error: \(msg)", secrets: secrets))
        }
        return json
    }

    private static func parseCFError(data: Data, fallback: String) -> String {
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let errors = json["errors"] as? [[String: Any]],
           let first = errors.first {
            let code = first["code"].map { "\($0)" } ?? ""
            let message = (first["message"] as? String) ?? fallback
            return code.isEmpty ? message : "[\(code)] \(message)"
        }
        return fallback
    }
}
#endif
