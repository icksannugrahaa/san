#if !APPSTORE
import Foundation
import SwiftUI

enum TempMailError: LocalizedError {
    case missingBaseURL
    case invalidBaseURL
    case noDomainsAvailable
    case invalidUsername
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
        case let .httpStatus(code, detail):
            if code == 401 || code == 403 {
                return "Access denied (HTTP \(code)). Check your API Key in Setup."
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

/// Stateless HTTP client for Cloudflare Worker (`vwh/temp-mail`) and RichMail.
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
        apiKey: String?
    ) async throws -> [TempMailMessage] {
        guard let normalized = TempMailParser.normalizeBaseURL(baseURL) else {
            throw TempMailError.invalidBaseURL
        }
        let cleanAddr = address.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch provider {
        case .cloudflare:
            let encoded = cleanAddr.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? cleanAddr
            guard let url = URL(string: "\(normalized)/emails/\(encoded)") else { throw TempMailError.invalidBaseURL }
            let req = try makeRequest(url: url, apiKey: apiKey, timeout: 15)
            let data = try await perform(req)
            return TempMailParser.parseCloudflareMessages(from: data, targetAddress: cleanAddr)

        case .richmail:
            var comps = URLComponents(string: normalized + "/api/emails")
            comps?.queryItems = [URLQueryItem(name: "address", value: cleanAddr)]
            guard let url = comps?.url else { throw TempMailError.invalidBaseURL }
            let req = try makeRequest(url: url, timeout: 30)
            let data = try await perform(req)
            return TempMailParser.parseRichMailMessages(from: data)
        }
    }

    static func fetchMessageDetail(
        message: TempMailMessage,
        provider: TempMailProvider,
        baseURL: String,
        apiKey: String?
    ) async throws -> TempMailMessage {
        guard let normalized = TempMailParser.normalizeBaseURL(baseURL) else {
            throw TempMailError.invalidBaseURL
        }
        let encodedId = message.id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? message.id
        switch provider {
        case .cloudflare:
            guard let url = URL(string: "\(normalized)/inbox/\(encodedId)") else { throw TempMailError.invalidBaseURL }
            let req = try makeRequest(url: url, apiKey: apiKey, timeout: 15)
            let data = try await perform(req)
            return TempMailParser.parseCloudflareDetail(from: data, fallback: message) ?? message

        case .richmail:
            guard let url = URL(string: "\(normalized)/api/email/\(encodedId)") else { throw TempMailError.invalidBaseURL }
            let req = try makeRequest(url: url, timeout: 30)
            let data = try await perform(req)
            return TempMailParser.parseRichMailDetail(from: data, fallback: message) ?? message
        }
    }

    static func deleteInbox(
        address: String,
        provider: TempMailProvider,
        baseURL: String,
        apiKey: String?
    ) async throws {
        guard let normalized = TempMailParser.normalizeBaseURL(baseURL) else {
            throw TempMailError.invalidBaseURL
        }
        let cleanAddr = address.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch provider {
        case .cloudflare:
            let encoded = cleanAddr.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? cleanAddr
            guard let url = URL(string: "\(normalized)/emails/\(encoded)") else { throw TempMailError.invalidBaseURL }
            let req = try makeRequest(url: url, method: "DELETE", apiKey: apiKey, timeout: 15)
            _ = try await perform(req)

        case .richmail:
            var comps = URLComponents(string: normalized + "/api/emails")
            comps?.queryItems = [URLQueryItem(name: "address", value: cleanAddr)]
            guard let url = comps?.url else { throw TempMailError.invalidBaseURL }
            let req = try makeRequest(url: url, method: "DELETE", timeout: 25)
            _ = try await perform(req)
        }
    }

    static func deleteMessage(
        messageId: String,
        provider: TempMailProvider,
        baseURL: String,
        apiKey: String?
    ) async throws {
        guard let normalized = TempMailParser.normalizeBaseURL(baseURL) else {
            throw TempMailError.invalidBaseURL
        }
        let encodedId = messageId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? messageId
        switch provider {
        case .cloudflare:
            guard let url = URL(string: "\(normalized)/inbox/\(encodedId)") else { throw TempMailError.invalidBaseURL }
            let req = try makeRequest(url: url, method: "DELETE", apiKey: apiKey, timeout: 15)
            _ = try await perform(req)

        case .richmail:
            guard let url = URL(string: "\(normalized)/api/email/\(encodedId)") else { throw TempMailError.invalidBaseURL }
            let req = try makeRequest(url: url, method: "DELETE", timeout: 25)
            _ = try await perform(req)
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
    private static let mailboxesKey = "san.tempmail.mailboxes.v1"
    private static let activeAddressKey = "san.tempmail.activeAddress.v1"
    private static let apiKeyKeychainKey = "tempmail-cf-api-key"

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

    @Published private(set) var hasCloudflareAPIKey: Bool = false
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
        self.hasCloudflareAPIKey = !(KeychainStore.shared.get(Self.apiKeyKeychainKey) ?? "").isEmpty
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
        }
    }

    var isCurrentProviderConfigured: Bool {
        TempMailParser.normalizeBaseURL(currentProviderBaseURL) != nil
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

    private func currentAPIKey() -> String? {
        KeychainStore.shared.get(Self.apiKeyKeychainKey)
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
        let base = currentProviderBaseURL
        guard let normalizedBase = TempMailParser.normalizeBaseURL(base) else {
            statusError = TempMailError.missingBaseURL.localizedDescription
            return
        }

        isGenerating = true
        statusError = nil
        statusNote = prov == .richmail ? "Creating RichMail inbox…" : nil
        defer { isGenerating = false }

        do {
            if domains.isEmpty {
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
        let cleanUser = TempMailParser.sanitizeLocalPart(username)
        guard !cleanUser.isEmpty else {
            statusError = TempMailError.invalidUsername.localizedDescription
            return
        }
        let prov = provider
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
            case .cloudflare:
                newAddress = "\(cleanUser)@\(targetDomain)"
            case .richmail:
                newAddress = try await TempMailClient.generateRichMailAddress(
                    baseURL: normalizedBase,
                    domain: targetDomain,
                    customUsername: cleanUser
                )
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
                apiKey: mailbox.provider == .cloudflare ? currentAPIKey() : nil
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
                    apiKey: mailbox.provider == .cloudflare ? currentAPIKey() : nil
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
                    apiKey: mailbox.provider == .cloudflare ? currentAPIKey() : nil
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
