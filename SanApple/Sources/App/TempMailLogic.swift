import Foundation

// MARK: - Provider & Defaults

enum TempMailProvider: String, CaseIterable, Identifiable, Codable, Sendable {
    case cloudflare
    case richmail
    case mailporary
    case mailporaryOutlook = "mailporary_outlook"
    case google

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .cloudflare: "Cloudflare"
        case .richmail: "RichMail"
        case .mailporary: "Mailporary"
        case .mailporaryOutlook: "Outlook Pool"
        case .google: "Gmail Alias"
        }
    }

    var shortBadge: String {
        switch self {
        case .cloudflare: "CF"
        case .richmail: "RM"
        case .mailporary: "MP"
        case .mailporaryOutlook: "MS"
        case .google: "GM"
        }
    }

    var supportsCustomAddress: Bool {
        true
    }

    var supportsRemoteDelete: Bool {
        switch self {
        case .cloudflare, .richmail: true
        case .mailporary, .mailporaryOutlook, .google: false
        }
    }

    var usesDomainsList: Bool {
        switch self {
        case .cloudflare, .richmail, .mailporary, .mailporaryOutlook: true
        case .google: false
        }
    }
}

enum GmailAliasMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case auto
    case both
    case dot
    case plus

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .auto: "Auto"
        case .both: "Dot + Plus"
        case .dot: "Dot"
        case .plus: "Plus"
        }
    }
}

enum TempMailDefaults {
    static let defaultProvider: TempMailProvider = .richmail
    static let defaultCloudflareBaseURL: String = ""
    static let defaultRichMailBaseURL: String = "https://richmail.onrender.com"
    static let defaultMailporaryBaseURL: String = "https://mailporary.com"

    /// Fallback domains used only when RichMail `/api/domains` is unreachable (e.g. cold start).
    static let richMailFallbackDomains: [String] = [
        "richmail.web.id",
        "plelrolah.web.id",
        "mailrichstore.web.id",
        "richai.web.id",
        "tmerichstore.my.id",
        "chrichstore.my.id",
        "termul.my.id",
        "terwok.my.id",
        "ternis.my.id",
        "terjar.my.id",
    ]

    /// Observed Mailporary domains; upstream availability may change.
    static let mailporaryDomains: [String] = [
        "jgkcr.com",
        "vbgvd.com",
        "wzjpj.com",
        "nex.edu.kg",
    ]

    /// Domains supported by Mailporary's Outlook/Hotmail pool.
    static let mailporaryOutlookDomains: [String] = [
        "outlook.com",
        "hotmail.com",
    ]

    static let gmailIMAPHost = "imap.gmail.com"
    static let gmailIMAPPort: UInt16 = 993
    static let gmailIMAPVirtualBaseURL = "imap://imap.gmail.com"

    static let maxSavedMailboxes = 25
    static let maxDomains = 64
}

// MARK: - Models

struct TempMailAddress: Codable, Equatable, Identifiable, Sendable {
    var id: String { address.lowercased() }
    var address: String
    var provider: TempMailProvider
    var baseURL: String
    var createdAt: Date

    init(address: String, provider: TempMailProvider, baseURL: String, createdAt: Date = Date()) {
        self.address = address.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        self.provider = provider
        self.baseURL = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        self.createdAt = createdAt
    }
}

struct TempMailMessage: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var from: String
    var to: String
    var subject: String
    var dateString: String
    var receivedAt: Date?
    var textContent: String
    var htmlContent: String

    var hasBody: Bool {
        !textContent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !htmlContent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var readableBody: String {
        let trimmedText = textContent.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedText.isEmpty {
            return trimmedText
        }
        let stripped = TempMailParser.stripHTML(htmlContent)
        return stripped.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var plainPreview: String {
        let source = readableBody
        guard !source.isEmpty else { return "" }
        let collapsed = source
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        if collapsed.count <= 140 { return collapsed }
        return String(collapsed.prefix(140)) + "…"
    }

    var extractedOTP: String? {
        TempMailParser.extractOTP(subject: subject, text: textContent, html: htmlContent)
    }

    var extractedVerificationLink: URL? {
        TempMailParser.extractVerificationLink(subject: subject, text: textContent, html: htmlContent)
    }
}

// MARK: - Pure Logic & Parsers

enum TempMailParser {
    private static let humanFirstNames: [String] = [
        "andi", "budi", "citra", "dewi", "eka", "fajar", "gita", "hendra", "indah", "joko",
        "kiki", "lina", "made", "nina", "oky", "putri", "rudi", "sari", "tono", "ulia",
        "vina", "wahyu", "yoga", "zaki", "alex", "brian", "chris", "david", "emma", "felix",
        "grace", "henry", "ivan", "julia", "kevin", "laura", "mike", "nancy", "oscar", "paul",
        "quinn", "rachel", "sam", "tina", "umar", "victor", "wendy", "xander", "yara", "zack",
    ]

    private static let humanLastNames: [String] = [
        "pratama", "wijaya", "santoso", "halim", "gunawan", "saputra", "kurniawan", "hartono",
        "susanto", "wibowo", "nugraha", "hidayat", "firmansyah", "setiawan", "rahmat", "maulana",
        "smith", "johnson", "brown", "taylor", "miller", "davis", "garcia", "wilson",
        "anderson", "thomas", "moore", "martin", "lee", "walker", "hall", "young",
        "tan", "lim", "nguyen", "kim", "park", "chen", "wang", "liu",
    ]

    private static let linkNoise: [String] = [
        "unsubscribe", "twitter.com", "x.com/", "facebook.com", "linkedin.com",
        "instagram.com", "youtube.com", "t.me/", "mailto:", "javascript:",
        ".png", ".jpg", ".jpeg", ".gif", ".svg", ".webp", ".css", ".js",
        "w3.org", "schemas.microsoft.com", "fonts.googleapis.com",
    ]

    private static let linkHints: [String] = [
        "verify", "verifikasi", "confirm", "konfirmasi", "token",
        "activate", "aktivasi", "validate", "magic", "auth", "callback",
    ]

    /// Normalizes a provider base URL. Requires `https://` (or `http://localhost` / `http://127.0.0.1`).
    static func normalizeBaseURL(_ raw: String) -> String? {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if !trimmed.contains("://") {
            let low = trimmed.lowercased()
            if low.hasPrefix("localhost") || low.hasPrefix("127.0.0.1") {
                trimmed = "http://" + trimmed
            } else {
                trimmed = "https://" + trimmed
            }
        }
        guard var comps = URLComponents(string: trimmed),
              let scheme = comps.scheme?.lowercased(),
              let host = comps.host?.lowercased(), !host.isEmpty else {
            return nil
        }
        if scheme == "http" {
            guard host == "localhost" || host == "127.0.0.1" else { return nil }
        } else if scheme != "https" {
            return nil
        }
        comps.query = nil
        comps.fragment = nil
        guard let normalized = comps.url?.absoluteString else { return nil }
        return normalized.replacingOccurrences(of: "/+$", with: "", options: .regularExpression)
    }

    /// Sanitizes an email local-part (before `@`).
    static func sanitizeLocalPart(_ raw: String, allowPlus: Bool = false) -> String {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let allowed = CharacterSet(charactersIn: allowPlus ? "abcdefghijklmnopqrstuvwxyz0123456789._-+" : "abcdefghijklmnopqrstuvwxyz0123456789._-")
        var filtered = String(lower.unicodeScalars.filter { allowed.contains($0) })
        while filtered.contains("..") {
            filtered = filtered.replacingOccurrences(of: "..", with: ".")
        }
        filtered = filtered.trimmingCharacters(in: CharacterSet(charactersIn: allowPlus ? ".-_+" : ".-_"))
        if filtered.count > 64 {
            filtered = String(filtered.prefix(64))
        }
        return filtered
    }

    /// Generates a human-like email local-part (`andi_pratama37`, `emma.wilson12`, etc.).
    static func generateHumanUsername() -> String {
        let first = humanFirstNames.randomElement() ?? "alex"
        let last = humanLastNames.randomElement() ?? "pratama"
        let suffix = Int.random(in: 1...99)
        let sep = ["_", "_", "_", ".", ""].randomElement() ?? "_"
        return "\(first)\(sep)\(last)\(suffix)"
    }

    // MARK: - Domains Parsing

    static func parseDomains(from data: Data, provider: TempMailProvider) -> [String] {
        guard let obj = try? JSONSerialization.jsonObject(with: data) else { return [] }
        let rawList: [Any]
        if let arr = obj as? [Any] {
            rawList = arr
        } else if let dict = obj as? [String: Any] {
            let keys = provider == .richmail
                ? ["domains", "result", "results", "data"]
                : ["results", "result", "domains", "data", "hydra:member"]
            var found: [Any] = []
            for key in keys {
                if let list = dict[key] as? [Any] {
                    found = list
                    break
                }
            }
            rawList = found
        } else {
            return []
        }

        var result: [String] = []
        var seen: Set<String> = []
        for item in rawList {
            let candidate: String?
            if let s = item as? String {
                candidate = s
            } else if let d = item as? [String: Any] {
                candidate = (d["domain"] as? String) ?? (d["name"] as? String)
            } else {
                candidate = nil
            }
            guard var dom = candidate?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else {
                continue
            }
            while dom.hasPrefix("@") { dom.removeFirst() }
            guard !dom.isEmpty, !dom.contains("@"), dom.contains("."), !dom.contains(" ") else {
                continue
            }
            if seen.insert(dom).inserted {
                result.append(dom)
                if result.count >= TempMailDefaults.maxDomains { break }
            }
        }
        return result
    }

    // MARK: - Cloudflare Worker (`vwh/temp-mail`) Parsing

    static func parseCloudflareMessages(from data: Data, targetAddress: String? = nil) -> [TempMailMessage] {
        guard var obj = try? JSONSerialization.jsonObject(with: data) else { return [] }
        if let dict = obj as? [String: Any],
           let ok = dict["success"] as? Bool, ok,
           let res = dict["result"] {
            obj = res
        }

        let rawItems: [[String: Any]]
        if let arr = obj as? [[String: Any]] {
            rawItems = arr
        } else if let arr = obj as? [Any] {
            rawItems = arr.compactMap { $0 as? [String: Any] }
        } else if let dict = obj as? [String: Any] {
            if let list = (dict["messages"] ?? dict["data"] ?? dict["emails"]) as? [Any] {
                rawItems = list.compactMap { $0 as? [String: Any] }
            } else if let single = (dict["messages"] ?? dict["data"]) as? [String: Any] {
                rawItems = [single]
            } else {
                rawItems = []
            }
        } else {
            rawItems = []
        }

        let targetLower = targetAddress?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var out: [TempMailMessage] = []
        for item in rawItems {
            guard let msg = buildCloudflareMessage(from: item, fallback: nil) else { continue }
            if let targetLower, !targetLower.isEmpty {
                let toLower = msg.to.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if !toLower.isEmpty && toLower != targetLower && !toLower.contains(targetLower) {
                    continue
                }
            }
            out.append(msg)
        }
        return sortMessagesNewestFirst(out)
    }

    static func parseCloudflareDetail(from data: Data, fallback: TempMailMessage? = nil) -> TempMailMessage? {
        guard var obj = try? JSONSerialization.jsonObject(with: data) else { return nil }
        if let dict = obj as? [String: Any],
           let ok = dict["success"] as? Bool, ok,
           let res = dict["result"] {
            obj = res
        }
        guard let dict = obj as? [String: Any] else { return nil }
        return buildCloudflareMessage(from: dict, fallback: fallback)
    }

    private static func buildCloudflareMessage(from dict: [String: Any], fallback: TempMailMessage?) -> TempMailMessage? {
        let id = stringValue(dict["id"])
            ?? stringValue(dict["msgid"])
            ?? stringValue(dict["emailId"])
            ?? fallback?.id
        guard let id, !id.isEmpty else { return nil }

        let from = firstNonEmpty(
            stringValue(dict["from_address"]),
            stringValue(dict["from"]),
            stringValue(dict["sender"]),
            fallback?.from
        ) ?? "Unknown sender"

        let to = firstNonEmpty(
            stringValue(dict["to_address"]),
            stringValue(dict["to_email"]),
            stringValue(dict["to"]),
            fallback?.to
        ) ?? ""

        let subject = firstNonEmpty(
            stringValue(dict["subject"]),
            fallback?.subject
        ) ?? "(No subject)"

        let rawDate = dict["created_at"] ?? dict["received_at"] ?? dict["date"] ?? dict["timestamp"]
        let dateStr = stringValue(rawDate) ?? fallback?.dateString ?? ""
        let parsedDate = parseDate(rawDate) ?? fallback?.receivedAt

        let text = firstNonEmpty(
            stringValue(dict["text_content"]),
            stringValue(dict["text"]),
            stringValue(dict["body"]),
            fallback?.textContent
        ) ?? ""

        let html = firstNonEmpty(
            stringValue(dict["html_content"]),
            stringValue(dict["html"]),
            fallback?.htmlContent
        ) ?? ""

        return TempMailMessage(
            id: id,
            from: from,
            to: to,
            subject: subject,
            dateString: dateStr,
            receivedAt: parsedDate,
            textContent: text,
            htmlContent: html
        )
    }

    // MARK: - RichMail Parsing

    static func parseRichMailGeneratedAddress(from data: Data) -> String? {
        guard let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let addr = dict["address"] as? String else { return nil }
        let trimmed = addr.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return trimmed.contains("@") ? trimmed : nil
    }

    static func parseRichMailMessages(from data: Data) -> [TempMailMessage] {
        guard let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = dict["emails"] as? [Any] else { return [] }
        let messages = list.compactMap { item -> TempMailMessage? in
            guard let em = item as? [String: Any] else { return nil }
            return buildRichMailMessage(from: em, fallback: nil)
        }
        return sortMessagesNewestFirst(messages)
    }

    static func parseRichMailDetail(from data: Data, fallback: TempMailMessage? = nil) -> TempMailMessage? {
        guard let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let payload = (dict["email"] as? [String: Any]) ?? dict
        return buildRichMailMessage(from: payload, fallback: fallback)
    }

    private static func buildRichMailMessage(from dict: [String: Any], fallback: TempMailMessage?) -> TempMailMessage? {
        let id = stringValue(dict["id"]) ?? fallback?.id
        guard let id, !id.isEmpty else { return nil }

        let from = firstNonEmpty(stringValue(dict["from"]), fallback?.from) ?? "Unknown sender"
        let to = firstNonEmpty(stringValue(dict["to"]), fallback?.to) ?? ""
        let subject = firstNonEmpty(stringValue(dict["subject"]), fallback?.subject) ?? "(No subject)"
        let rawDate = dict["date"] ?? dict["createdAt"] ?? dict["created_at"]
        let dateStr = stringValue(rawDate) ?? fallback?.dateString ?? ""
        let parsedDate = parseDate(rawDate) ?? fallback?.receivedAt
        let text = firstNonEmpty(stringValue(dict["body"]), stringValue(dict["text"]), fallback?.textContent) ?? ""
        let html = firstNonEmpty(stringValue(dict["html"]), fallback?.htmlContent) ?? ""

        return TempMailMessage(
            id: id,
            from: from,
            to: to,
            subject: subject,
            dateString: dateStr,
            receivedAt: parsedDate,
            textContent: text,
            htmlContent: html
        )
    }

    // MARK: - Mailporary Parsing

    /// Generates a 10-character lowercase alphanumeric local-part matching `core/mailporary.py`.
    static func generateMailporaryUsername() -> String {
        let alphabet = Array("abcdefghijklmnopqrstuvwxyz0123456789")
        return String((0..<10).compactMap { _ in alphabet.randomElement() })
    }

    static func parseMailporaryOutlookAddress(from data: Data) -> String? {
        guard let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let raw = dict["email"] as? String else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let pattern = #"^[^@\s]+@(outlook|hotmail)\.com$"#
        guard trimmed.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil else {
            return nil
        }
        return trimmed
    }

    /// Returns `nil` when the payload is not a JSON array of objects so callers do not treat errors as an empty inbox.
    static func parseMailporaryMessages(from data: Data) -> [TempMailMessage]? {
        guard let obj = try? JSONSerialization.jsonObject(with: data),
              let arr = obj as? [Any] else { return nil }
        var out: [TempMailMessage] = []
        for item in arr {
            guard let dict = item as? [String: Any] else { return nil }
            if let msg = buildMailporaryMessage(from: dict, fallback: nil) {
                out.append(msg)
            }
        }
        return sortMessagesNewestFirst(out)
    }

    static func parseMailporaryDetail(from data: Data, fallback: TempMailMessage? = nil) -> TempMailMessage? {
        guard let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return buildMailporaryMessage(from: dict, fallback: fallback)
    }

    private static func buildMailporaryMessage(from dict: [String: Any], fallback: TempMailMessage?) -> TempMailMessage? {
        let id = stringValue(dict["id"]) ?? fallback?.id
        guard let id, !id.isEmpty else { return nil }

        let from = firstNonEmpty(
            stringValue(dict["from"]),
            stringValue(dict["from_address"]),
            stringValue(dict["sender"]),
            fallback?.from
        ) ?? "Unknown sender"

        let to = firstNonEmpty(
            stringValue(dict["to"]),
            stringValue(dict["to_address"]),
            fallback?.to
        ) ?? ""

        let subject = firstNonEmpty(stringValue(dict["subject"]), fallback?.subject) ?? "(No subject)"
        let rawDate = dict["date"] ?? dict["created_at"] ?? dict["createdAt"] ?? dict["received_at"] ?? dict["timestamp"]
        let dateStr = stringValue(rawDate) ?? fallback?.dateString ?? ""
        let parsedDate = parseDate(rawDate) ?? fallback?.receivedAt

        let bodyObj = dict["body"]
        let bodyDict = bodyObj as? [String: Any]
        let bodyStr = bodyObj as? String

        let text = firstNonEmpty(
            stringValue(dict["text"]),
            stringValue(bodyDict?["text"]),
            bodyStr,
            fallback?.textContent
        ) ?? ""

        let html = firstNonEmpty(
            stringValue(dict["html"]),
            stringValue(bodyDict?["html"]),
            fallback?.htmlContent
        ) ?? ""

        return TempMailMessage(
            id: id,
            from: from,
            to: to,
            subject: subject,
            dateString: dateStr,
            receivedAt: parsedDate,
            textContent: text,
            htmlContent: html
        )
    }

    // MARK: - Gmail Alias Helpers

    static func splitGmailAddress(_ email: String) -> (local: String, domain: String)? {
        let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let atIdx = trimmed.lastIndex(of: "@") else { return nil }
        let rawLocal = String(trimmed[..<atIdx])
        let domain = String(trimmed[trimmed.index(after: atIdx)...]).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let baseLocal = rawLocal.split(separator: "+", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? ""
        let local = baseLocal.replacingOccurrences(of: ".", with: "").lowercased()
        guard !local.isEmpty, !domain.isEmpty, domain.contains("."), !domain.contains(" ") else {
            return nil
        }
        return (local, domain)
    }

    static func dotVariant(local: String, mask: UInt64) -> String {
        guard !local.isEmpty else { return "" }
        let chars = Array(local)
        var out = String()
        out.reserveCapacity(chars.count * 2)
        let last = chars.count - 1
        for i in 0..<chars.count {
            out.append(chars[i])
            if i < last && i < 64 && ((mask >> UInt64(i)) & 1) == 1 {
                out.append(".")
            }
        }
        return out
    }

    static func randomGmailSuffix(length: Int = 5) -> String {
        let alphabet = Array("abcdefghijklmnopqrstuvwxyz0123456789")
        return String((0..<max(1, length)).compactMap { _ in alphabet.randomElement() })
    }

    static func buildGmailAlias(
        baseEmail: String,
        mode: GmailAliasMode = .auto,
        used: Set<String> = [],
        customSuffix: String? = nil
    ) -> String? {
        guard let (local, domain) = splitGmailAddress(baseEmail) else { return nil }

        if let customSuffix {
            let clean = sanitizeLocalPart(customSuffix)
            guard !clean.isEmpty else { return nil }
            return "\(local)+\(clean)@\(domain)"
        }

        let usedLower = Set(used.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })
        let nPositions = min(max(local.count - 1, 0), 20)
        let totalMasks = UInt64(1) << UInt64(nPositions)
        let modes: [GmailAliasMode] = mode == .auto ? [.both, .dot] : [mode]
        let maxAttempts = Int(min(max(totalMasks * 4, 64), 20_000))
        var attempts = 0

        for current in modes {
            let start = UInt64.random(in: 0..<totalMasks)
            for offset in 0..<totalMasks {
                let mask = (start + offset) % totalMasks
                let dotted = dotVariant(local: local, mask: mask)
                let usePlus = (current == .plus || current == .both)
                let candidate = usePlus
                    ? "\(dotted)+\(randomGmailSuffix())@\(domain)"
                    : "\(dotted)@\(domain)"
                attempts += 1
                if !usedLower.contains(candidate.lowercased()) {
                    return candidate
                }
                if attempts >= maxAttempts {
                    break
                }
            }
            if attempts >= maxAttempts && current == modes.last {
                break
            }
        }
        return nil
    }

    // MARK: - IMAP & RFC 2822 / MIME Helpers

    static func parseIMAPSearchUIDs(from response: String) -> [String] {
        var uids: [String] = []
        for rawLine in response.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard line.uppercased().hasPrefix("* SEARCH") else { continue }
            let rest = line.dropFirst("* SEARCH".count)
            for token in rest.split(whereSeparator: { $0.isWhitespace }) {
                let s = String(token)
                if !s.isEmpty && s.allSatisfy(\.isNumber) {
                    uids.append(s)
                }
            }
        }
        return uids
    }

    static func extractEmailAddresses(from headerValue: String) -> Set<String> {
        let decoded = decodeRFC2047(headerValue)
        guard !decoded.isEmpty else { return [] }
        var out: Set<String> = []
        let pattern = #"[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}"#
        if let regex = try? NSRegularExpression(pattern: pattern) {
            let ns = decoded as NSString
            for match in regex.matches(in: decoded, range: NSRange(location: 0, length: ns.length)) {
                out.insert(ns.substring(with: match.range).lowercased())
            }
        }
        return out
    }

    static func decodeRFC2047(_ value: String) -> String {
        guard value.contains("=?") else { return value }
        let pattern = #"=\?([^?\s]+)\?([BbQq])\?([^?\s]*)\?="#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return value }
        var result = value
        let ns = result as NSString
        let matches = regex.matches(in: result, range: NSRange(location: 0, length: ns.length))
        for match in matches.reversed() {
            let charset = ns.substring(with: match.range(at: 1)).lowercased()
            let encoding = ns.substring(with: match.range(at: 2)).uppercased()
            let payload = ns.substring(with: match.range(at: 3))
            let decodedData: Data?
            if encoding == "B" {
                decodedData = Data(base64Encoded: payload, options: .ignoreUnknownCharacters)
            } else {
                decodedData = decodeQuotedPrintableData(payload.replacingOccurrences(of: "_", with: " "))
            }
            if let decodedData, let swiftRange = Range(match.range, in: result) {
                let text: String?
                if charset == "iso-8859-1" || charset == "latin1" || charset == "latin-1" {
                    text = String(data: decodedData, encoding: .isoLatin1)
                } else {
                    text = String(data: decodedData, encoding: .utf8)
                        ?? String(data: decodedData, encoding: .isoLatin1)
                }
                if let text {
                    result.replaceSubrange(swiftRange, with: text)
                }
            }
        }
        return result
    }

    static func decodeQuotedPrintable(_ input: String) -> String {
        let data = decodeQuotedPrintableData(input)
        return String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1)
            ?? input
    }

    private static func decodeQuotedPrintableData(_ input: String) -> Data {
        var s = input.replacingOccurrences(of: "=\r\n", with: "")
        s = s.replacingOccurrences(of: "=\n", with: "")
        let bytes = Array(s.utf8)
        var out: [UInt8] = []
        out.reserveCapacity(bytes.count)
        var i = 0
        while i < bytes.count {
            if bytes[i] == 0x3D && i + 2 < bytes.count,
               let hi = hexValue(bytes[i + 1]),
               let lo = hexValue(bytes[i + 2]) {
                out.append((hi << 4) | lo)
                i += 3
            } else {
                out.append(bytes[i])
                i += 1
            }
        }
        return Data(out)
    }

    private static func hexValue(_ b: UInt8) -> UInt8? {
        switch b {
        case 0x30...0x39: return b - 0x30
        case 0x41...0x46: return b - 0x41 + 10
        case 0x61...0x66: return b - 0x61 + 10
        default: return nil
        }
    }

    static func parseRawEmail(
        _ raw: String,
        id: String,
        fallback: TempMailMessage? = nil
    ) -> (message: TempMailMessage, recipients: Set<String>) {
        let (headers, body) = splitRFC2822(raw)

        var recipients: Set<String> = []
        for key in ["to", "cc", "delivered-to", "x-original-to"] {
            if let values = headers[key] {
                for val in values {
                    recipients.formUnion(extractEmailAddresses(from: val))
                }
            }
        }

        let from = firstNonEmpty(
            headers["from"]?.first.map(decodeRFC2047),
            fallback?.from
        ) ?? "Unknown sender"

        let to = firstNonEmpty(
            headers["to"]?.first.map(decodeRFC2047),
            fallback?.to
        ) ?? ""

        let subject = firstNonEmpty(
            headers["subject"]?.first.map(decodeRFC2047),
            fallback?.subject
        ) ?? "(No subject)"

        let rawDate = headers["date"]?.first
        let dateStr = firstNonEmpty(rawDate, fallback?.dateString) ?? ""
        let parsedDate = parseDate(rawDate) ?? fallback?.receivedAt

        let contentType = headers["content-type"]?.first ?? "text/plain"
        let transferEncoding = headers["content-transfer-encoding"]?.first ?? ""

        var textParts: [String] = []
        var htmlParts: [String] = []
        if !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            extractMIMEParts(
                body: body,
                contentType: contentType,
                transferEncoding: transferEncoding,
                textParts: &textParts,
                htmlParts: &htmlParts
            )
        }

        let text = firstNonEmpty(textParts.joined(separator: "\n\n"), fallback?.textContent) ?? ""
        let html = firstNonEmpty(htmlParts.joined(separator: "\n\n"), fallback?.htmlContent) ?? ""

        let msg = TempMailMessage(
            id: id,
            from: from,
            to: to,
            subject: subject,
            dateString: dateStr,
            receivedAt: parsedDate,
            textContent: text,
            htmlContent: html
        )
        return (msg, recipients)
    }

    private static func splitRFC2822(_ raw: String) -> (headers: [String: [String]], body: String) {
        let headerPart: String
        let bodyPart: String
        if let range = raw.range(of: "\r\n\r\n") {
            headerPart = String(raw[..<range.lowerBound])
            bodyPart = String(raw[range.upperBound...])
        } else if let range = raw.range(of: "\n\n") {
            headerPart = String(raw[..<range.lowerBound])
            bodyPart = String(raw[range.upperBound...])
        } else {
            headerPart = raw
            bodyPart = ""
        }

        let lines = headerPart.components(separatedBy: .newlines)
        var unfolded: [String] = []
        for line in lines {
            let trimmedCR = line.hasSuffix("\r") ? String(line.dropLast()) : line
            if (trimmedCR.hasPrefix(" ") || trimmedCR.hasPrefix("\t")), !unfolded.isEmpty {
                unfolded[unfolded.count - 1] += " " + trimmedCR.trimmingCharacters(in: .whitespaces)
            } else if !trimmedCR.isEmpty {
                unfolded.append(trimmedCR)
            }
        }

        var headers: [String: [String]] = [:]
        for line in unfolded {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = String(line[..<colon]).trimmingCharacters(in: .whitespaces).lowercased()
            let val = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            headers[key, default: []].append(val)
        }
        return (headers, bodyPart)
    }

    private static func extractMIMEParts(
        body: String,
        contentType: String,
        transferEncoding: String,
        textParts: inout [String],
        htmlParts: inout [String]
    ) {
        let ctLower = contentType.lowercased()
        if ctLower.contains("multipart/"), let boundary = extractHeaderParam("boundary", from: contentType) {
            let delimiter = "--" + boundary
            let segments = body.components(separatedBy: delimiter)
            for segment in segments.dropFirst() {
                let trimmed = segment.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty || trimmed == "--" || trimmed.hasPrefix("--") {
                    continue
                }
                let cleanedSegment: String
                if segment.hasPrefix("\r\n") {
                    cleanedSegment = String(segment.dropFirst(2))
                } else if segment.hasPrefix("\n") {
                    cleanedSegment = String(segment.dropFirst(1))
                } else {
                    cleanedSegment = segment
                }
                let (partHeaders, partBody) = splitRFC2822(cleanedSegment)
                let partCT = partHeaders["content-type"]?.first ?? "text/plain"
                let partEnc = partHeaders["content-transfer-encoding"]?.first ?? ""
                extractMIMEParts(
                    body: partBody,
                    contentType: partCT,
                    transferEncoding: partEnc,
                    textParts: &textParts,
                    htmlParts: &htmlParts
                )
            }
            return
        }

        let charset = extractHeaderParam("charset", from: contentType)?.lowercased() ?? "utf-8"
        let decoded = decodeMIMEBody(body, transferEncoding: transferEncoding, charset: charset)
        if ctLower.contains("text/html") {
            let t = decoded.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { htmlParts.append(t) }
        } else if ctLower.contains("text/plain") || !ctLower.contains("/") {
            let t = decoded.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { textParts.append(t) }
        }
    }

    private static func extractHeaderParam(_ name: String, from header: String) -> String? {
        let escaped = NSRegularExpression.escapedPattern(for: name)
        let pattern = #"(?:^|;)\s*"# + escaped + #"\s*=\s*(?:"([^"]*)"|([^;\s]+))"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        let ns = header as NSString
        guard let match = regex.firstMatch(in: header, range: NSRange(location: 0, length: ns.length)) else {
            return nil
        }
        if match.range(at: 1).location != NSNotFound {
            return ns.substring(with: match.range(at: 1))
        }
        if match.range(at: 2).location != NSNotFound {
            return ns.substring(with: match.range(at: 2))
        }
        return nil
    }

    private static func decodeMIMEBody(_ body: String, transferEncoding: String, charset: String) -> String {
        let enc = transferEncoding.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let rawData: Data
        if enc == "base64" {
            let cleaned = body.components(separatedBy: .whitespacesAndNewlines).joined()
            rawData = Data(base64Encoded: cleaned, options: .ignoreUnknownCharacters) ?? Data(body.utf8)
        } else if enc == "quoted-printable" {
            rawData = decodeQuotedPrintableData(body)
        } else {
            return body
        }
        if charset == "iso-8859-1" || charset == "latin1" || charset == "latin-1" {
            return String(data: rawData, encoding: .isoLatin1) ?? body
        }
        return String(data: rawData, encoding: .utf8)
            ?? String(data: rawData, encoding: .isoLatin1)
            ?? body
    }

    // MARK: - OTP & Verification Link Extraction (bot-sandroid parity)

    static func extractOTP(subject: String, text: String, html: String) -> String? {
        let cleanHTML = stripHTML(html)
        let combined = "\(subject)\n\(text)\n\(cleanHTML)"
        guard !combined.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }

        // Remove CSS hex colors like #123456 so they are never mistaken for 6-digit OTPs.
        let sanitized = combined.replacingOccurrences(
            of: "#[0-9A-Fa-f]{6}\\b",
            with: " ",
            options: .regularExpression
        )

        let patterns = [
            #"verification\s*code\s*(?:is)?[:\s]*(\d{6})"#,
            #"(?:code|otp|verify|kode)\s*(?:is|adalah)?[:\s]*(\d{6})"#,
            #"\bis[:\s]+(\d{6})\b"#,
            #"\b(\d{6})\s*(?:is\s+your|verification)"#,
            #"\b(\d{6})\b"#,
        ]

        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                let ns = sanitized as NSString
                let range = NSRange(location: 0, length: ns.length)
                if let match = regex.firstMatch(in: sanitized, options: [], range: range),
                   match.numberOfRanges > 1 {
                    let capRange = match.range(at: 1)
                    if capRange.location != NSNotFound {
                        return ns.substring(with: capRange)
                    }
                }
            }
        }
        return nil
    }

    static func extractVerificationLink(subject: String, text: String, html: String) -> URL? {
        let combined = decodeHTMLEntities("\(subject)\n\(text)\n\(html)")
        guard !combined.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }

        var candidates: [String] = []

        // 1. href="..." links first (button links often don't appear in plain text)
        if let hrefRegex = try? NSRegularExpression(
            pattern: #"href\s*=\s*["'](https?://[^"'\s>]+)"#,
            options: [.caseInsensitive]
        ) {
            let ns = combined as NSString
            for match in hrefRegex.matches(in: combined, range: NSRange(location: 0, length: ns.length)) where match.numberOfRanges > 1 {
                candidates.append(ns.substring(with: match.range(at: 1)))
            }
        }

        // 2. Bare URLs
        if let bareRegex = try? NSRegularExpression(
            pattern: #"(https?://[^\s"'<>\)\]]+)"#,
            options: [.caseInsensitive]
        ) {
            let ns = combined as NSString
            for match in bareRegex.matches(in: combined, range: NSRange(location: 0, length: ns.length)) where match.numberOfRanges > 1 {
                candidates.append(ns.substring(with: match.range(at: 1)))
            }
        }

        var cleaned: [URL] = []
        var seen: Set<String> = []
        let trimPunct = CharacterSet(charactersIn: ".,;:!?")

        for raw in candidates {
            let trimmed = decodeHTMLEntities(raw)
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: trimPunct)
            let low = trimmed.lowercased()
            guard low.hasPrefix("http://") || low.hasPrefix("https://") else { continue }
            if linkNoise.contains(where: { low.contains($0) }) { continue }
            guard let url = URL(string: trimmed), seen.insert(trimmed).inserted else { continue }
            cleaned.append(url)
        }

        // Only return a link when it looks like a verification/action link (avoid noise links in random newsletters)
        for url in cleaned {
            let low = url.absoluteString.lowercased()
            if linkHints.contains(where: { low.contains($0) }) {
                return url
            }
        }
        return nil
    }

    // MARK: - HTML Cleaning & Entities

    static func stripHTML(_ html: String) -> String {
        guard !html.isEmpty else { return "" }
        var s = html
        // Drop <style> and <script> blocks entirely
        s = s.replacingOccurrences(
            of: #"<(script|style)\b[^>]*>[\s\S]*?</\1>"#,
            with: " ",
            options: [.regularExpression, .caseInsensitive]
        )
        // Preserve line breaks from block tags
        s = s.replacingOccurrences(
            of: #"<br\s*/?>"#,
            with: "\n",
            options: [.regularExpression, .caseInsensitive]
        )
        s = s.replacingOccurrences(
            of: #"</(p|div|tr|li|h[1-6])>"#,
            with: "\n",
            options: [.regularExpression, .caseInsensitive]
        )
        // Strip remaining tags
        s = s.replacingOccurrences(of: #"<[^>]+>"#, with: " ", options: .regularExpression)
        s = decodeHTMLEntities(s)
        // Normalize horizontal spaces & excessive blank lines
        let lines = s.components(separatedBy: .newlines)
            .map { $0.replacingOccurrences(of: #"[ \t]+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces) }
        var compact: [String] = []
        var blankRun = 0
        for line in lines {
            if line.isEmpty {
                blankRun += 1
                if blankRun <= 1 && !compact.isEmpty { compact.append("") }
            } else {
                blankRun = 0
                compact.append(line)
            }
        }
        return compact.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func decodeHTMLEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var out = text
        let named: [(String, String)] = [
            ("&amp;", "&"),
            ("&lt;", "<"),
            ("&gt;", ">"),
            ("&quot;", "\""),
            ("&#39;", "'"),
            ("&apos;", "'"),
            ("&nbsp;", " "),
        ]
        for (entity, replacement) in named {
            out = out.replacingOccurrences(of: entity, with: replacement)
        }
        // Decode numeric decimal entities &#123;
        if let decRegex = try? NSRegularExpression(pattern: #"&#(\d{2,6});"#) {
            let ns = out as NSString
            let matches = decRegex.matches(in: out, range: NSRange(location: 0, length: ns.length))
            var mutable = out
            for match in matches.reversed() {
                let codeStr = ns.substring(with: match.range(at: 1))
                if let code = UInt32(codeStr), let scalar = UnicodeScalar(code),
                   let swiftRange = Range(match.range, in: mutable) {
                    mutable.replaceSubrange(swiftRange, with: String(scalar))
                }
            }
            out = mutable
        }
        return out
    }

    // MARK: - Date & Sorting Helpers

    static func parseDate(_ raw: Any?) -> Date? {
        guard let raw else { return nil }
        if let num = raw as? Double {
            return num > 10_000_000_000 ? Date(timeIntervalSince1970: num / 1000.0) : Date(timeIntervalSince1970: num)
        }
        if let num = raw as? Int {
            let d = Double(num)
            return d > 10_000_000_000 ? Date(timeIntervalSince1970: d / 1000.0) : Date(timeIntervalSince1970: d)
        }
        guard let str = raw as? String else { return nil }
        let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let numeric = Double(trimmed) {
            return numeric > 10_000_000_000 ? Date(timeIntervalSince1970: numeric / 1000.0) : Date(timeIntervalSince1970: numeric)
        }

        let isoFrac = ISO8601DateFormatter()
        isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = isoFrac.date(from: trimmed) { return d }

        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        if let d = iso.date(from: trimmed) { return d }

        let formats = [
            "yyyy-MM-dd HH:mm:ss",
            "yyyy-MM-dd'T'HH:mm:ss",
            "EEE, dd MMM yyyy HH:mm:ss Z",
            "EEE, d MMM yyyy HH:mm:ss Z",
        ]
        for fmt in formats {
            let df = DateFormatter()
            df.locale = Locale(identifier: "en_US_POSIX")
            df.timeZone = TimeZone(secondsFromGMT: 0)
            df.dateFormat = fmt
            if let d = df.date(from: trimmed) { return d }
        }
        return nil
    }

    static func relativeTimeString(from date: Date?, fallback: String = "", now: Date = Date()) -> String {
        guard let date else {
            return fallback.isEmpty ? "just now" : String(fallback.prefix(16))
        }
        let sec = max(0, Int(now.timeIntervalSince(date)))
        if sec < 60 { return "just now" }
        if sec < 3600 { return "\(sec / 60)m ago" }
        if sec < 86400 { return "\(sec / 3600)h ago" }
        return "\(sec / 86400)d ago"
    }

    private static func sortMessagesNewestFirst(_ list: [TempMailMessage]) -> [TempMailMessage] {
        list.sorted { a, b in
            switch (a.receivedAt, b.receivedAt) {
            case let (da?, db?):
                if da != db { return da > db }
                return a.id > b.id
            case (_?, nil):
                return true
            case (nil, _?):
                return false
            case (nil, nil):
                return a.id > b.id
            }
        }
    }

    private static func stringValue(_ raw: Any?) -> String? {
        if let s = raw as? String { return s }
        if let i = raw as? Int { return String(i) }
        if let d = raw as? Double {
            if d.rounded() == d { return String(Int64(d)) }
            return String(d)
        }
        return nil
    }

    private static func firstNonEmpty(_ values: String?...) -> String? {
        for v in values {
            if let v, !v.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return v
            }
        }
        return nil
    }
}
