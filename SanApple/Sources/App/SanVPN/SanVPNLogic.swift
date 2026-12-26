import Foundation

// MARK: - VPN Gate CSV & OpenVPN Parser

enum SanVPNGateParser {
    static func parseCSV(
        _ csv: String,
        existingEndpoints: Set<String> = [],
        maxCount: Int = 120
    ) -> [SanVPNGateServer] {
        guard maxCount > 0 else { return [] }

        var seenEndpoints = existingEndpoints
        var residential: [SanVPNGateServer] = []
        var datacenter: [SanVPNGateServer] = []

        for rawLine in csv.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || line.hasPrefix("*") || line.hasPrefix("#") {
                continue
            }
            let columns = splitCSVLine(line)
            guard columns.count >= 15 else { continue }

            let hostname = columns[0].trimmingCharacters(in: .whitespaces)
            let csvIP = columns[1].trimmingCharacters(in: .whitespaces)
            let score = Int(columns[2].trimmingCharacters(in: .whitespaces)) ?? 0
            let speed = Int(columns[4].trimmingCharacters(in: .whitespaces)) ?? 0
            let countryLong = columns[5].trimmingCharacters(in: .whitespaces)
            let countryShort = columns[6].trimmingCharacters(in: .whitespaces).uppercased()
            let ovpnBase64 = columns[14].trimmingCharacters(in: .whitespaces)

            // Skip header row if encountered without leading *
            if hostname.lowercased() == "hostname" { continue }
            guard !csvIP.isEmpty, !countryShort.isEmpty, !ovpnBase64.isEmpty else { continue }
            guard let ovpnData = Data(base64Encoded: ovpnBase64, options: .ignoreUnknownCharacters),
                  let ovpnText = String(data: ovpnData, encoding: .utf8) else {
                continue
            }

            guard let parsed = parseOpenVPN(ovpnText, fallbackIP: csvIP) else {
                continue
            }

            let endpoint = "\(parsed.ip):\(parsed.port)"
            guard !seenEndpoints.contains(endpoint) else { continue }
            seenEndpoints.insert(endpoint)

            let isRes = !hostname.lowercased().hasPrefix("public-vpn")
            let server = SanVPNGateServer(
                hostname: hostname,
                ip: parsed.ip,
                port: parsed.port,
                score: score,
                speed: speed,
                countryLong: countryLong,
                countryShort: countryShort,
                isResidential: isRes,
                ca: parsed.ca,
                cert: parsed.cert,
                key: parsed.key,
                cipher: parsed.cipher,
                auth: parsed.auth
            )
            if isRes {
                residential.append(server)
            } else {
                datacenter.append(server)
            }
        }

        var selected: [SanVPNGateServer] = []
        selected.reserveCapacity(min(maxCount, residential.count + datacenter.count))
        selected.append(contentsOf: selectCountryDiverse(residential, limit: maxCount))
        if selected.count < maxCount {
            let remaining = maxCount - selected.count
            selected.append(contentsOf: selectCountryDiverse(datacenter, limit: remaining))
        }
        return selected
    }

    private struct ParsedOVPN {
        var ip: String
        var port: Int
        var ca: String
        var cert: String
        var key: String
        var cipher: String?
        var auth: String?
    }

    private static func parseOpenVPN(_ text: String, fallbackIP: String) -> ParsedOVPN? {
        var isTCP = false
        var remoteHost: String?
        var remotePort: Int?
        var cipher: String?
        var auth: String?

        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        var inTag = false
        for rawLine in normalized.components(separatedBy: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("<") && !line.hasPrefix("</") {
                inTag = true
                continue
            }
            if line.hasPrefix("</") {
                inTag = false
                continue
            }
            if inTag || line.isEmpty || line.hasPrefix("#") || line.hasPrefix(";") {
                continue
            }

            let tokens = line.split(whereSeparator: { $0.isWhitespace }).map(String.init)
            guard let directive = tokens.first?.lowercased() else { continue }
            switch directive {
            case "proto":
                if tokens.count >= 2 {
                    let proto = tokens[1].lowercased()
                    if proto == "tcp" || proto == "tcp-client" || proto == "tcp4" || proto == "tcp4-client" {
                        isTCP = true
                    } else {
                        return nil
                    }
                }
            case "remote":
                if tokens.count >= 3, let port = Int(tokens[2]), (1...65535).contains(port) {
                    remoteHost = tokens[1]
                    remotePort = port
                }
            case "cipher":
                if tokens.count >= 2 { cipher = tokens[1] }
            case "data-ciphers":
                if cipher == nil, tokens.count >= 2 {
                    cipher = tokens[1].split(separator: ":").first.map(String.init)
                }
            case "auth":
                if tokens.count >= 2 { auth = tokens[1] }
            default:
                break
            }
        }

        guard isTCP, let port = remotePort else { return nil }
        guard let ca = extractBlock(tag: "ca", from: normalized),
              let cert = extractBlock(tag: "cert", from: normalized),
              let key = extractBlock(tag: "key", from: normalized) else {
            return nil
        }

        let host = (remoteHost?.isEmpty == false ? remoteHost! : fallbackIP)
        return ParsedOVPN(
            ip: host,
            port: port,
            ca: ca,
            cert: cert,
            key: key,
            cipher: cipher,
            auth: auth
        )
    }

    private static func extractBlock(tag: String, from text: String) -> String? {
        let openTag = "<\(tag)>"
        let closeTag = "</\(tag)>"
        guard let startRange = text.range(of: openTag),
              let endRange = text.range(of: closeTag, range: startRange.upperBound..<text.endIndex) else {
            return nil
        }
        let body = text[startRange.upperBound..<endRange.lowerBound]
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return body.isEmpty ? nil : body
    }

    /// Sorts by (score desc, speed desc) and round-robins across countries so early slots stay diverse.
    private static func selectCountryDiverse(_ items: [SanVPNGateServer], limit: Int) -> [SanVPNGateServer] {
        guard limit > 0, !items.isEmpty else { return [] }
        let sorted = items.sorted {
            if $0.score != $1.score { return $0.score > $1.score }
            if $0.speed != $1.speed { return $0.speed > $1.speed }
            return $0.endpointKey < $1.endpointKey
        }

        var buckets: [String: [SanVPNGateServer]] = [:]
        var countryOrder: [String] = []
        for item in sorted {
            if buckets[item.countryShort] == nil {
                countryOrder.append(item.countryShort)
                buckets[item.countryShort] = []
            }
            buckets[item.countryShort]?.append(item)
        }

        var result: [SanVPNGateServer] = []
        result.reserveCapacity(min(limit, sorted.count))
        var round = 0
        while result.count < limit {
            var addedAny = false
            for country in countryOrder {
                guard let list = buckets[country], round < list.count else { continue }
                result.append(list[round])
                addedAny = true
                if result.count >= limit { break }
            }
            if !addedAny { break }
            round += 1
        }
        return result
    }

    private static func splitCSVLine(_ line: String) -> [String] {
        var result: [String] = []
        var current = ""
        var inQuotes = false
        for ch in line {
            if ch == "\"" {
                inQuotes.toggle()
            } else if ch == "," && !inQuotes {
                result.append(current)
                current = ""
            } else {
                current.append(ch)
            }
        }
        result.append(current)
        return result
    }
}

// MARK: - Mihomo Config Compiler

enum SanVPNConfigCompiler {
    struct CompiledConfig: Equatable, Sendable {
        var yaml: String
        var warpProxyNames: [String]
        var vpnGateProxyNames: [String]
        var workerEndpoints: Set<String>
    }

    struct ProxyField: Equatable, Sendable {
        var key: String
        var value: String
    }

    struct RawProxyEntry: Equatable, Sendable {
        var name: String
        var type: String
        var server: String
        var port: Int?
        var isFlowStyle: Bool
        var rawBlock: String
        var fields: [ProxyField]

        var isVPNGate: Bool {
            type.lowercased() == "openvpn"
                || name.contains("住宅")
                || name.contains("机房")
                || name.lowercased().contains("vpngate")
        }

        var endpointKey: String? {
            guard !server.isEmpty, let port else { return nil }
            return "\(server):\(port)"
        }
    }

    static func compile(
        accountSubYAMLs: [(accountLabel: String, yaml: String)],
        harvestedVPNGate: [SanVPNGateServer] = [],
        ipv6Enabled: Bool = false,
        ports: SanVPNPorts = .default
    ) -> CompiledConfig {
        let multiAccount = accountSubYAMLs.count > 1

        var warpNames: [String] = []
        var vpnGateNames: [String] = []
        var warpEntries: [String] = []
        var vpnGateEntries: [String] = []
        var usedNames = Set<String>()
        var workerEndpoints = Set<String>()
        var countryCounters: [String: Int] = [:]

        for (index, item) in accountSubYAMLs.enumerated() {
            let prefix = multiAccount ? "acc\(index + 1)-" : ""
            let parsed = parseProxiesSection(from: item.yaml)

            for var entry in parsed {
                // Skip literal IPv6 WARP servers when IPv6 is disabled.
                if !ipv6Enabled && !entry.isVPNGate && isIPv6Literal(entry.server) {
                    continue
                }

                if entry.isVPNGate {
                    if let ep = entry.endpointKey {
                        if workerEndpoints.contains(ep) { continue }
                        workerEndpoints.insert(ep)
                    }
                    entry.name = uniqueName(entry.name, used: &usedNames)
                    vpnGateNames.append(entry.name)
                    vpnGateEntries.append(renderProxyEntry(entry, forceDialerProxy: SanVPNGroupNames.warpSelect))
                } else {
                    let prefixed = prefix.isEmpty ? entry.name : "\(prefix)\(entry.name)"
                    entry.name = uniqueName(prefixed, used: &usedNames)
                    warpNames.append(entry.name)
                    warpEntries.append(renderProxyEntry(entry, forceDialerProxy: nil))
                }
            }
        }

        // Merge harvested VPN Gate nodes (deduplicated against worker endpoints).
        for server in harvestedVPNGate {
            let ep = server.endpointKey
            if workerEndpoints.contains(ep) { continue }
            workerEndpoints.insert(ep)

            let kind = server.isResidential ? "住宅" : "机房"
            let counterKey = "\(server.countryShort)-\(kind)"
            let nextNum = (countryCounters[counterKey] ?? 0) + 1
            countryCounters[counterKey] = nextNum

            let flag = SanVPNNodeLocalizer.flagEmoji(for: server.countryShort)
            let baseName = "\(flag) \(server.countryShort)-\(kind)-\(nextNum)"
            let finalName = uniqueName(baseName, used: &usedNames)
            vpnGateNames.append(finalName)
            vpnGateEntries.append(renderHarvestedVPNGate(server, name: finalName))
        }

        var lines: [String] = []
        lines.append("mixed-port: 0")
        lines.removeLast() // Never emit top-level port / socks-port / mixed-port.

        lines.append("allow-lan: false")
        lines.append("bind-address: 127.0.0.1")
        lines.append("mode: rule")
        lines.append("log-level: warning")
        lines.append("ipv6: \(ipv6Enabled ? "true" : "false")")
        lines.append("external-controller: 127.0.0.1:\(ports.controllerPort)")
        lines.append("tun:")
        lines.append("  enable: false")
        lines.append("")
        lines.append("listeners:")
        lines.append("  - name: san-manual")
        lines.append("    type: mixed")
        lines.append("    port: \(ports.manualMixedPort)")
        lines.append("    listen: 127.0.0.1")
        lines.append("    proxy: \(yamlQuote(SanVPNGroupNames.landingSelect))")
        lines.append("  - name: san-rotate")
        lines.append("    type: mixed")
        lines.append("    port: \(ports.rotateMixedPort)")
        lines.append("    listen: 127.0.0.1")
        lines.append("    proxy: \(yamlQuote(SanVPNGroupNames.vpnGateRotate))")
        lines.append("  - name: san-warp")
        lines.append("    type: http")
        lines.append("    port: \(ports.warpHttpPort)")
        lines.append("    listen: 127.0.0.1")
        lines.append("    proxy: \(yamlQuote(SanVPNGroupNames.warpAuto))")
        lines.append("")
        lines.append("proxies:")
        let allProxyBlocks = warpEntries + vpnGateEntries
        if allProxyBlocks.isEmpty {
            lines.append("  []")
        } else {
            for block in allProxyBlocks {
                lines.append(block)
            }
        }
        lines.append("")
        lines.append("proxy-groups:")

        let autoMembers = warpNames.isEmpty ? ["DIRECT"] : warpNames
        lines.append("  - name: \(yamlQuote(SanVPNGroupNames.warpAuto))")
        lines.append("    type: url-test")
        lines.append("    url: \(SanVPNGroupNames.healthCheckURL)")
        lines.append("    interval: 300")
        lines.append("    tolerance: 50")
        lines.append("    proxies:")
        for member in autoMembers {
            lines.append("      - \(yamlQuote(member))")
        }

        let warpSelectMembers = [SanVPNGroupNames.warpAuto] + warpNames
        lines.append("  - name: \(yamlQuote(SanVPNGroupNames.warpSelect))")
        lines.append("    type: select")
        lines.append("    proxies:")
        for member in warpSelectMembers {
            lines.append("      - \(yamlQuote(member))")
        }

        let rotateMembers = vpnGateNames.isEmpty ? [SanVPNGroupNames.warpSelect] : vpnGateNames
        lines.append("  - name: \(yamlQuote(SanVPNGroupNames.vpnGateRotate))")
        lines.append("    type: load-balance")
        lines.append("    strategy: round-robin")
        lines.append("    lazy: false")
        lines.append("    interval: 300")
        lines.append("    url: \(SanVPNGroupNames.healthCheckURL)")
        lines.append("    proxies:")
        for member in rotateMembers {
            lines.append("      - \(yamlQuote(member))")
        }

        let landingMembers = [SanVPNGroupNames.warpSelect] + vpnGateNames
        lines.append("  - name: \(yamlQuote(SanVPNGroupNames.landingSelect))")
        lines.append("    type: select")
        lines.append("    proxies:")
        for member in landingMembers {
            lines.append("      - \(yamlQuote(member))")
        }

        lines.append("")
        lines.append("rules:")
        lines.append("  - MATCH,\(SanVPNGroupNames.landingSelect)")
        lines.append("")

        return CompiledConfig(
            yaml: lines.joined(separator: "\n"),
            warpProxyNames: warpNames,
            vpnGateProxyNames: vpnGateNames,
            workerEndpoints: workerEndpoints
        )
    }

    static func extractEndpoints(fromSubYAMLs yamls: [String]) -> Set<String> {
        var endpoints = Set<String>()
        for yaml in yamls {
            for entry in parseProxiesSection(from: yaml) where entry.isVPNGate {
                if let ep = entry.endpointKey {
                    endpoints.insert(ep)
                }
            }
        }
        return endpoints
    }

    static func isIPv6Literal(_ server: String) -> Bool {
        let trimmed = server.trimmingCharacters(in: CharacterSet(charactersIn: "[] \t\"'"))
        return trimmed.contains(":")
    }

    private static func uniqueName(_ base: String, used: inout Set<String>) -> String {
        if !used.contains(base) {
            used.insert(base)
            return base
        }
        var n = 2
        while used.contains("\(base)-\(n)") { n += 1 }
        let candidate = "\(base)-\(n)"
        used.insert(candidate)
        return candidate
    }

    private static func renderHarvestedVPNGate(_ server: SanVPNGateServer, name: String) -> String {
        var out: [String] = []
        out.append("  - name: \(yamlQuote(name))")
        out.append("    type: openvpn")
        out.append("    server: \(yamlQuote(server.ip))")
        out.append("    port: \(server.port)")
        out.append("    protocol: tcp")
        if let cipher = server.cipher, !cipher.isEmpty {
            out.append("    cipher: \(yamlQuote(cipher))")
        }
        if let auth = server.auth, !auth.isEmpty {
            out.append("    auth: \(yamlQuote(auth))")
        }
        out.append("    dialer-proxy: \(yamlQuote(SanVPNGroupNames.warpSelect))")
        out.append("    ca: |")
        for line in server.ca.components(separatedBy: .newlines) {
            out.append("      \(line)")
        }
        out.append("    cert: |")
        for line in server.cert.components(separatedBy: .newlines) {
            out.append("      \(line)")
        }
        out.append("    key: |")
        for line in server.key.components(separatedBy: .newlines) {
            out.append("      \(line)")
        }
        return out.joined(separator: "\n")
    }

    private static func renderProxyEntry(_ entry: RawProxyEntry, forceDialerProxy: String?) -> String {
        if entry.isFlowStyle {
            var pairs: [String] = []
            var sawName = false
            var sawDialer = false
            for field in entry.fields {
                if field.key == "name" {
                    pairs.append("name: \(yamlQuote(entry.name))")
                    sawName = true
                } else if field.key == "dialer-proxy", let forced = forceDialerProxy {
                    pairs.append("dialer-proxy: \(yamlQuote(forced))")
                    sawDialer = true
                } else {
                    pairs.append("\(field.key): \(field.value)")
                }
            }
            if !sawName {
                pairs.insert("name: \(yamlQuote(entry.name))", at: 0)
            }
            if let forced = forceDialerProxy, !sawDialer {
                pairs.append("dialer-proxy: \(yamlQuote(forced))")
            }
            return "  - {\(pairs.joined(separator: ", "))}"
        }

        // Block-style entry: preserve lines and rewrite name / dialer-proxy
        let rawLines = entry.rawBlock.components(separatedBy: "\n")
        var out: [String] = []
        var sawDialer = false
        for (idx, line) in rawLines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if idx == 0, trimmed.hasPrefix("- name:") {
                out.append("  - name: \(yamlQuote(entry.name))")
            } else if trimmed.hasPrefix("name:") && !trimmed.hasPrefix("- ") {
                out.append("    name: \(yamlQuote(entry.name))")
            } else if trimmed.hasPrefix("dialer-proxy:"), let forced = forceDialerProxy {
                out.append("    dialer-proxy: \(yamlQuote(forced))")
                sawDialer = true
            } else {
                // Normalize indentation relative to 2-space list item
                out.append(normalizeBlockLine(line, isFirst: idx == 0))
            }
        }
        if let forced = forceDialerProxy, !sawDialer {
            out.append("    dialer-proxy: \(yamlQuote(forced))")
        }
        return out.joined(separator: "\n")
    }

    private static func normalizeBlockLine(_ line: String, isFirst: Bool) -> String {
        if isFirst {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("-") { return "  \(trimmed)" }
            return "  - \(trimmed)"
        }
        if line.hasPrefix("    ") { return line }
        if line.hasPrefix("  ") { return "  \(line)" }
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? "" : "    \(trimmed)"
    }

    static func parseProxiesSection(from yaml: String) -> [RawProxyEntry] {
        let lines = yaml.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")

        var inProxies = false
        var itemBuffers: [[String]] = []
        var currentItem: [String] = []

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if !inProxies {
                if trimmed == "proxies:" || trimmed.hasPrefix("proxies: ") {
                    inProxies = true
                }
                continue
            }

            // End of proxies section on another top-level key
            if !line.hasPrefix(" ") && !line.hasPrefix("\t") && !line.hasPrefix("-") && !trimmed.isEmpty && !trimmed.hasPrefix("#") {
                if !currentItem.isEmpty { itemBuffers.append(currentItem); currentItem = [] }
                break
            }

            if isNewProxyListItem(line) {
                if !currentItem.isEmpty { itemBuffers.append(currentItem) }
                currentItem = [line]
            } else if !currentItem.isEmpty {
                currentItem.append(line)
            }
        }
        if !currentItem.isEmpty { itemBuffers.append(currentItem) }

        return itemBuffers.compactMap { parseProxyItemLines($0) }
    }

    private static func isNewProxyListItem(_ line: String) -> Bool {
        let noLeading = line.drop(while: { $0 == " " || $0 == "\t" })
        let indent = line.count - noLeading.count
        return indent <= 2 && (noLeading.hasPrefix("- ") || noLeading == "-")
    }

    private static func parseProxyItemLines(_ rawLines: [String]) -> RawProxyEntry? {
        // Trim trailing blank lines
        var lines = rawLines
        while let last = lines.last, last.trimmingCharacters(in: .whitespaces).isEmpty {
            lines.removeLast()
        }
        guard let first = lines.first else { return nil }
        let afterDash = first.drop(while: { $0 == " " || $0 == "\t" }).dropFirst().trimmingCharacters(in: .whitespaces)

        if afterDash.hasPrefix("{") && afterDash.hasSuffix("}") {
            let inner = String(afterDash.dropFirst().dropLast())
            let fields = parseFlowMapping(inner)
            let name = stripYAMLQuotes(fields.first(where: { $0.key == "name" })?.value ?? "")
            let type = stripYAMLQuotes(fields.first(where: { $0.key == "type" })?.value ?? "")
            let server = stripYAMLQuotes(fields.first(where: { $0.key == "server" })?.value ?? "")
            let portStr = stripYAMLQuotes(fields.first(where: { $0.key == "port" })?.value ?? "")
            guard !name.isEmpty, !server.isEmpty else { return nil }
            return RawProxyEntry(
                name: name,
                type: type,
                server: server,
                port: Int(portStr),
                isFlowStyle: true,
                rawBlock: lines.joined(separator: "\n"),
                fields: fields
            )
        }

        // Block style
        var name = ""
        var type = ""
        var server = ""
        var port: Int?
        var inMultilineIndent: Int?

        for (idx, line) in lines.enumerated() {
            let indent = line.prefix(while: { $0 == " " || $0 == "\t" }).count
            if let ml = inMultilineIndent {
                if indent > ml || line.trimmingCharacters(in: .whitespaces).isEmpty {
                    continue
                }
                inMultilineIndent = nil
            }
            var content = line.trimmingCharacters(in: .whitespaces)
            if idx == 0 && content.hasPrefix("- ") {
                content = String(content.dropFirst(2))
            }
            guard let colon = content.firstIndex(of: ":") else { continue }
            let key = content[..<colon].trimmingCharacters(in: .whitespaces)
            let rawVal = content[content.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if rawVal == "|" || rawVal == "|-" || rawVal == ">" || rawVal == ">-" {
                inMultilineIndent = indent
                continue
            }
            let val = stripYAMLQuotes(rawVal)
            switch key {
            case "name": name = val
            case "type": type = val
            case "server": server = val
            case "port": port = Int(val)
            default: break
            }
        }
        guard !name.isEmpty, !server.isEmpty else { return nil }
        return RawProxyEntry(
            name: name,
            type: type,
            server: server,
            port: port,
            isFlowStyle: false,
            rawBlock: lines.joined(separator: "\n"),
            fields: []
        )
    }

    private static func parseFlowMapping(_ inner: String) -> [ProxyField] {
        var pairs: [String] = []
        var current = ""
        var inSingle = false
        var inDouble = false
        var braceDepth = 0
        var bracketDepth = 0
        var escaped = false

        for ch in inner {
            if escaped {
                current.append(ch)
                escaped = false
                continue
            }
            if ch == "\\" && inDouble {
                current.append(ch)
                escaped = true
                continue
            }
            if ch == "'" && !inDouble {
                inSingle.toggle()
            } else if ch == "\"" && !inSingle {
                inDouble.toggle()
            } else if !inSingle && !inDouble {
                if ch == "{" { braceDepth += 1 }
                else if ch == "}" { braceDepth -= 1 }
                else if ch == "[" { bracketDepth += 1 }
                else if ch == "]" { bracketDepth -= 1 }
                else if ch == "," && braceDepth == 0 && bracketDepth == 0 {
                    pairs.append(current)
                    current = ""
                    continue
                }
            }
            current.append(ch)
        }
        if !current.trimmingCharacters(in: .whitespaces).isEmpty {
            pairs.append(current)
        }

        return pairs.compactMap { pair in
            guard let colon = pair.firstIndex(of: ":") else { return nil }
            let k = pair[..<colon].trimmingCharacters(in: .whitespaces)
            let v = pair[pair.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            guard !k.isEmpty else { return nil }
            return ProxyField(key: k, value: v)
        }
    }

    static func stripYAMLQuotes(_ raw: String) -> String {
        let s = raw.trimmingCharacters(in: .whitespaces)
        if (s.hasPrefix("\"") && s.hasSuffix("\"")) || (s.hasPrefix("'") && s.hasSuffix("'")) {
            if s.count >= 2 {
                return String(s.dropFirst().dropLast())
            }
        }
        return s
    }

    static func yamlQuote(_ value: String) -> String {
        let escaped = value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
        return "\"\(escaped)\""
    }
}

// MARK: - Secret Redaction

enum SanVPNRedactor {
    static func redact(_ text: String, secrets: [String] = []) -> String {
        var result = text

        for secret in secrets where secret.count >= 6 {
            result = result.replacingOccurrences(of: secret, with: "[REDACTED]")
        }

        // Bearer tokens
        result = replaceRegex(
            pattern: "(?i)(Bearer\\s+)[A-Za-z0-9._\\-]{8,}",
            in: result,
            template: "$1[REDACTED]"
        )

        // Subscription URLs with token path or query
        result = replaceRegex(
            pattern: "(?i)(/sub/)[A-Za-z0-9._\\-%]+",
            in: result,
            template: "$1[REDACTED]"
        )
        result = replaceRegex(
            pattern: "(?i)([?&](?:token|key|secret|password)=)[^&\\s]+",
            in: result,
            template: "$1[REDACTED]"
        )

        // PEM private key blocks
        result = replaceRegex(
            pattern: "(?s)-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----.*?-----END [A-Z0-9 ]*PRIVATE KEY-----",
            in: result,
            template: "[REDACTED PRIVATE KEY]"
        )

        return result
    }

    private static func replaceRegex(pattern: String, in text: String, template: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        let range = NSRange(text.startIndex..., in: text)
        return regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: template)
    }
}

// MARK: - Node Localization

enum SanVPNNodeLocalizer {
    static func localize(_ rawName: String, locale: Locale = .current) -> SanVPNProxyNode {
        let isIndonesian = locale.language.languageCode?.identifier.lowercased() == "id"

        if rawName == SanVPNGroupNames.warpSelect {
            return SanVPNProxyNode(
                rawName: rawName,
                localizedName: isIndonesian ? "WARP Langsung (Otomatis)" : "Direct WARP (Auto)",
                flag: "⚡",
                countryCode: nil,
                isDirectWarp: true,
                isResidential: nil,
                delayMs: nil
            )
        }

        if rawName == SanVPNGroupNames.warpAuto {
            return SanVPNProxyNode(
                rawName: rawName,
                localizedName: isIndonesian ? "WARP Otomatis" : "WARP Auto",
                flag: "⚡",
                countryCode: nil,
                isDirectWarp: true,
                isResidential: nil,
                delayMs: nil
            )
        }

        let (extractedFlag, extractedISO) = extractFlagAndISO(from: rawName)
        var remainder = rawName
        if let f = extractedFlag {
            remainder = remainder.replacingOccurrences(of: f, with: "")
        }
        remainder = remainder.trimmingCharacters(in: .whitespaces)

        let isResidential: Bool?
        if remainder.contains("住宅") || remainder.lowercased().contains("residential") {
            isResidential = true
        } else if remainder.contains("机房") || remainder.lowercased().contains("datacenter") {
            isResidential = false
        } else {
            isResidential = nil
        }

        let isoCode = extractedISO ?? extractLeadingISO(from: remainder)
        let countryDisplay = isoCode.flatMap { locale.localizedString(forRegionCode: $0) }
            ?? fallbackCountryName(from: remainder)

        let tierLabel: String? = isResidential.map { isRes in
            if isRes {
                return isIndonesian ? "Residensial" : "Residential"
            } else {
                return "Datacenter"
            }
        }

        let indexLabel = extractTrailingIndex(from: remainder)

        var parts: [String] = []
        if let countryDisplay, !countryDisplay.isEmpty {
            parts.append(countryDisplay)
        }
        if let tierLabel {
            parts.append(tierLabel)
        }
        if let indexLabel {
            parts.append("#\(indexLabel)")
        }

        let localizedName: String
        if parts.isEmpty {
            localizedName = rawName
        } else {
            localizedName = parts.joined(separator: " ")
        }

        let flag = extractedFlag ?? isoCode.map { flagEmoji(for: $0) } ?? "🌐"

        return SanVPNProxyNode(
            rawName: rawName,
            localizedName: localizedName,
            flag: flag,
            countryCode: isoCode,
            isDirectWarp: false,
            isResidential: isResidential,
            delayMs: nil
        )
    }

    static func flagEmoji(for countryCode: String) -> String {
        let code = countryCode.uppercased()
        guard code.count == 2 else { return "🌐" }
        var scalars = String.UnicodeScalarView()
        let base: UInt32 = 0x1F1E6
        for scalar in code.unicodeScalars {
            guard scalar.value >= 0x41 && scalar.value <= 0x5A else { return "🌐" }
            guard let regional = UnicodeScalar(base + (scalar.value - 0x41)) else { return "🌐" }
            scalars.append(regional)
        }
        return String(scalars)
    }

    private static func extractFlagAndISO(from text: String) -> (flag: String?, iso: String?) {
        let scalars = Array(text.unicodeScalars)
        guard scalars.count >= 2 else { return (nil, nil) }
        for i in 0..<(scalars.count - 1) {
            let a = scalars[i].value
            let b = scalars[i + 1].value
            if (0x1F1E6...0x1F1FF).contains(a), (0x1F1E6...0x1F1FF).contains(b) {
                guard let la = UnicodeScalar(0x41 + (a - 0x1F1E6)),
                      let lb = UnicodeScalar(0x41 + (b - 0x1F1E6)) else { continue }
                var flagView = String.UnicodeScalarView()
                flagView.append(scalars[i])
                flagView.append(scalars[i + 1])
                return (String(flagView), "\(la)\(lb)")
            }
        }
        return (nil, nil)
    }

    private static func extractLeadingISO(from text: String) -> String? {
        let parts = text.split(whereSeparator: { $0 == "-" || $0 == " " || $0 == "_" })
        guard let first = parts.first, first.count == 2,
              first.unicodeScalars.allSatisfy({ (0x41...0x5A).contains($0.value) || (0x61...0x7A).contains($0.value) }) else {
            return nil
        }
        return String(first).uppercased()
    }

    private static func fallbackCountryName(from text: String) -> String? {
        let cleaned = text
            .replacingOccurrences(of: "住宅", with: "")
            .replacingOccurrences(of: "机房", with: "")
            .replacingOccurrences(of: #"(?i)residential|datacenter"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"[-_#]?\d+$"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-_ \t"))
        return cleaned.isEmpty ? nil : cleaned
    }

    private static func extractTrailingIndex(from text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: #"(\d+)\s*$"#),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else {
            return nil
        }
        return String(text[range])
    }
}

// MARK: - Cloudflare Trace Parser

enum SanVPNTraceParser {
    static func parse(_ trace: String) -> SanVPNExitInfo? {
        var map: [String: String] = [:]
        for line in trace.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard let eq = trimmed.firstIndex(of: "=") else { continue }
            let key = String(trimmed[..<eq])
            let val = String(trimmed[trimmed.index(after: eq)...])
            map[key] = val
        }
        guard let ip = map["ip"], !ip.isEmpty else { return nil }
        return SanVPNExitInfo(
            ip: ip,
            countryCode: (map["loc"] ?? "").uppercased(),
            colo: map["colo"] ?? "",
            warpStatus: map["warp"] ?? ""
        )
    }
}

// MARK: - macOS System Proxy Parsing & Argument Generation

enum SanVPNSystemProxyLogic {
    static func parseNetworkServices(_ output: String) -> [String] {
        var services: [String] = []
        for rawLine in output.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { continue }
            if line.hasPrefix("An asterisk") { continue }
            if line.hasPrefix("*") { continue }
            services.append(line)
        }
        return services
    }

    static func parseProxyState(_ output: String) -> (enabled: Bool, server: String, port: Int) {
        var enabled = false
        var server = ""
        var port = 0
        for rawLine in output.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let val = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            switch key {
            case "enabled":
                enabled = (val.lowercased() == "yes")
            case "server":
                server = val
            case "port":
                port = Int(val) ?? 0
            default:
                break
            }
        }
        return (enabled, server, port)
    }

    static func enableArguments(service: String, host: String, port: Int) -> [[String]] {
        let portString = String(port)
        return [
            ["-setwebproxy", service, host, portString],
            ["-setwebproxystate", service, "on"],
            ["-setsecurewebproxy", service, host, portString],
            ["-setsecurewebproxystate", service, "on"],
            ["-setsocksfirewallproxy", service, host, portString],
            ["-setsocksfirewallproxystate", service, "on"],
        ]
    }

    static func restoreArguments(from snapshot: SanVPNProxySnapshot) -> [[String]] {
        var cmds: [[String]] = []
        let s = snapshot.serviceName

        if !snapshot.webServer.isEmpty && snapshot.webPort > 0 {
            cmds.append(["-setwebproxy", s, snapshot.webServer, String(snapshot.webPort)])
        }
        cmds.append(["-setwebproxystate", s, snapshot.webEnabled ? "on" : "off"])

        if !snapshot.secureWebServer.isEmpty && snapshot.secureWebPort > 0 {
            cmds.append(["-setsecurewebproxy", s, snapshot.secureWebServer, String(snapshot.secureWebPort)])
        }
        cmds.append(["-setsecurewebproxystate", s, snapshot.secureWebEnabled ? "on" : "off"])

        if !snapshot.socksServer.isEmpty && snapshot.socksPort > 0 {
            cmds.append(["-setsocksfirewallproxy", s, snapshot.socksServer, String(snapshot.socksPort)])
        }
        cmds.append(["-setsocksfirewallproxystate", s, snapshot.socksEnabled ? "on" : "off"])

        return cmds
    }
}
