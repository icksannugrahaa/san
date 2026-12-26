package id.my.sandroid.san.core

import java.util.Base64
import java.util.Locale

// MARK: - VPN Gate CSV & OpenVPN Parser

object SanVpnGateParser {
    fun parseCsv(
        csv: String,
        existingEndpoints: Set<String> = emptySet(),
        maxCount: Int = 120,
    ): List<SanVpnGateServer> {
        if (maxCount <= 0) return emptyList()

        val seenEndpoints = existingEndpoints.toMutableSet()
        val residential = mutableListOf<SanVpnGateServer>()
        val datacenter = mutableListOf<SanVpnGateServer>()

        for (rawLine in csv.lineSequence()) {
            val line = rawLine.trim()
            if (line.isEmpty() || line.startsWith("*") || line.startsWith("#")) continue

            val columns = splitCsvLine(line)
            if (columns.size < 15) continue

            val hostname = columns[0].trim()
            val csvIp = columns[1].trim()
            val score = columns[2].trim().toIntOrNull() ?: 0
            val speed = columns[4].trim().toIntOrNull() ?: 0
            val countryLong = columns[5].trim()
            val countryShort = columns[6].trim().uppercase(Locale.ROOT)
            val ovpnBase64 = columns[14].trim()

            if (hostname.equals("hostname", ignoreCase = true)) continue
            if (csvIp.isEmpty() || countryShort.isEmpty() || ovpnBase64.isEmpty()) continue

            val ovpnText = try {
                val cleaned = ovpnBase64.filterNot { it.isWhitespace() }
                String(Base64.getDecoder().decode(cleaned), Charsets.UTF_8)
            } catch (_: IllegalArgumentException) {
                continue
            }

            val parsed = parseOpenVpn(ovpnText, fallbackIp = csvIp) ?: continue
            val endpoint = "${parsed.ip}:${parsed.port}"
            if (!seenEndpoints.add(endpoint)) continue

            val isRes = !hostname.lowercase(Locale.ROOT).startsWith("public-vpn")
            val server = SanVpnGateServer(
                hostname = hostname,
                ip = parsed.ip,
                port = parsed.port,
                score = score,
                speed = speed,
                countryLong = countryLong,
                countryShort = countryShort,
                isResidential = isRes,
                ca = parsed.ca,
                cert = parsed.cert,
                key = parsed.key,
                cipher = parsed.cipher,
                auth = parsed.auth,
            )
            if (isRes) residential.add(server) else datacenter.add(server)
        }

        val selected = mutableListOf<SanVpnGateServer>()
        selected.addAll(selectCountryDiverse(residential, maxCount))
        if (selected.size < maxCount) {
            selected.addAll(selectCountryDiverse(datacenter, maxCount - selected.size))
        }
        return selected
    }

    private data class ParsedOpenVpn(
        val ip: String,
        val port: Int,
        val ca: String,
        val cert: String,
        val key: String,
        val cipher: String?,
        val auth: String?,
    )

    private fun parseOpenVpn(text: String, fallbackIp: String): ParsedOpenVpn? {
        var isTcp = false
        var remoteHost: String? = null
        var remotePort: Int? = null
        var cipher: String? = null
        var auth: String? = null

        val normalized = text.replace("\r\n", "\n").replace("\r", "\n")
        var inTag = false

        for (rawLine in normalized.lineSequence()) {
            val line = rawLine.trim()
            if (line.startsWith("<") && !line.startsWith("</")) {
                inTag = true
                continue
            }
            if (line.startsWith("</")) {
                inTag = false
                continue
            }
            if (inTag || line.isEmpty() || line.startsWith("#") || line.startsWith(";")) continue

            val tokens = line.split(Regex("\\s+")).filter { it.isNotEmpty() }
            when (tokens.firstOrNull()?.lowercase(Locale.ROOT)) {
                "proto" -> {
                    if (tokens.size >= 2) {
                        val proto = tokens[1].lowercase(Locale.ROOT)
                        if (proto == "tcp" || proto == "tcp-client" || proto == "tcp4" || proto == "tcp4-client") {
                            isTcp = true
                        } else {
                            return null
                        }
                    }
                }
                "remote" -> {
                    if (tokens.size >= 3) {
                        val p = tokens[2].toIntOrNull()
                        if (p != null && p in 1..65535) {
                            remoteHost = tokens[1]
                            remotePort = p
                        }
                    }
                }
                "cipher" -> if (tokens.size >= 2) cipher = tokens[1]
                "data-ciphers" -> if (cipher == null && tokens.size >= 2) {
                    cipher = tokens[1].substringBefore(':')
                }
                "auth" -> if (tokens.size >= 2) auth = tokens[1]
            }
        }

        if (!isTcp || remotePort == null) return null
        val ca = extractBlock("ca", normalized) ?: return null
        val cert = extractBlock("cert", normalized) ?: return null
        val key = extractBlock("key", normalized) ?: return null
        val host = if (!remoteHost.isNullOrEmpty()) remoteHost else fallbackIp
        return ParsedOpenVpn(host, remotePort, ca, cert, key, cipher, auth)
    }

    private fun extractBlock(tag: String, text: String): String? {
        val openTag = "<$tag>"
        val closeTag = "</$tag>"
        val start = text.indexOf(openTag)
        if (start < 0) return null
        val bodyStart = start + openTag.length
        val end = text.indexOf(closeTag, bodyStart)
        if (end < 0) return null
        val body = text.substring(bodyStart, end).trim()
        return body.ifEmpty { null }
    }

    /** Sorts by (score desc, speed desc) and round-robins across countries so early slots stay diverse. */
    private fun selectCountryDiverse(items: List<SanVpnGateServer>, limit: Int): List<SanVpnGateServer> {
        if (limit <= 0 || items.isEmpty()) return emptyList()
        val sorted = items.sortedWith(
            compareByDescending<SanVpnGateServer> { it.score }
                .thenByDescending { it.speed }
                .thenBy { it.endpointKey },
        )

        val buckets = LinkedHashMap<String, MutableList<SanVpnGateServer>>()
        for (item in sorted) {
            buckets.getOrPut(item.countryShort) { mutableListOf() }.add(item)
        }

        val result = mutableListOf<SanVpnGateServer>()
        var round = 0
        while (result.size < limit) {
            var addedAny = false
            for (list in buckets.values) {
                if (round < list.size) {
                    result.add(list[round])
                    addedAny = true
                    if (result.size >= limit) break
                }
            }
            if (!addedAny) break
            round++
        }
        return result
    }

    private fun splitCsvLine(line: String): List<String> {
        val result = mutableListOf<String>()
        val current = StringBuilder()
        var inQuotes = false
        for (ch in line) {
            when {
                ch == '"' -> inQuotes = !inQuotes
                ch == ',' && !inQuotes -> {
                    result.add(current.toString())
                    current.setLength(0)
                }
                else -> current.append(ch)
            }
        }
        result.add(current.toString())
        return result
    }
}

// MARK: - Mihomo Config Compiler

object SanVpnConfigCompiler {
    data class CompiledConfig(
        val yaml: String,
        val warpProxyNames: List<String>,
        val vpnGateProxyNames: List<String>,
        val workerEndpoints: Set<String>,
    )

    data class ProxyField(val key: String, val value: String)

    data class RawProxyEntry(
        val name: String,
        val type: String,
        val server: String,
        val port: Int?,
        val isFlowStyle: Boolean,
        val rawBlock: String,
        val fields: List<ProxyField>,
    ) {
        val isVpnGate: Boolean
            get() = type.equals("openvpn", ignoreCase = true) ||
                name.contains("住宅") ||
                name.contains("机房") ||
                name.lowercase(Locale.ROOT).contains("vpngate")

        val endpointKey: String?
            get() = if (server.isNotEmpty() && port != null) "$server:$port" else null
    }

    fun compile(
        accountSubYamls: List<Pair<String, String>>,
        harvestedVpnGate: List<SanVpnGateServer> = emptyList(),
        ipv6Enabled: Boolean = false,
        ports: SanVpnPorts = SanVpnPorts.DEFAULT,
    ): CompiledConfig {
        val multiAccount = accountSubYamls.size > 1
        val warpNames = mutableListOf<String>()
        val vpnGateNames = mutableListOf<String>()
        val warpEntries = mutableListOf<String>()
        val vpnGateEntries = mutableListOf<String>()
        val usedNames = mutableSetOf<String>()
        val workerEndpoints = mutableSetOf<String>()
        val countryCounters = mutableMapOf<String, Int>()

        accountSubYamls.forEachIndexed { index, (_, yaml) ->
            val prefix = if (multiAccount) "acc${index + 1}-" else ""
            val parsed = parseProxiesSection(yaml)
            for (entry in parsed) {
                if (!ipv6Enabled && !entry.isVpnGate && isIpv6Literal(entry.server)) continue

                if (entry.isVpnGate) {
                    val ep = entry.endpointKey
                    if (ep != null && !workerEndpoints.add(ep)) continue
                    val finalName = uniqueName(entry.name, usedNames)
                    vpnGateNames.add(finalName)
                    vpnGateEntries.add(renderProxyEntry(entry.copy(name = finalName), SanVpnGroupNames.WARP_SELECT))
                } else {
                    val prefixed = if (prefix.isEmpty()) entry.name else "$prefix${entry.name}"
                    val finalName = uniqueName(prefixed, usedNames)
                    warpNames.add(finalName)
                    warpEntries.add(renderProxyEntry(entry.copy(name = finalName), null))
                }
            }
        }

        for (server in harvestedVpnGate) {
            if (!workerEndpoints.add(server.endpointKey)) continue
            val kind = if (server.isResidential) "住宅" else "机房"
            val counterKey = "${server.countryShort}-$kind"
            val nextNum = (countryCounters[counterKey] ?: 0) + 1
            countryCounters[counterKey] = nextNum

            val flag = SanVpnNodeLocalizer.flagEmoji(server.countryShort)
            val baseName = "$flag ${server.countryShort}-$kind-$nextNum"
            val finalName = uniqueName(baseName, usedNames)
            vpnGateNames.add(finalName)
            vpnGateEntries.add(renderHarvestedVpnGate(server, finalName))
        }

        val lines = mutableListOf<String>()
        // Loopback-only, no top-level port / socks-port / mixed-port.
        lines.add("allow-lan: false")
        lines.add("bind-address: 127.0.0.1")
        lines.add("mode: rule")
        lines.add("log-level: warning")
        lines.add("ipv6: ${if (ipv6Enabled) "true" else "false"}")
        lines.add("external-controller: 127.0.0.1:${ports.controllerPort}")
        lines.add("tun:")
        lines.add("  enable: false")
        lines.add("")
        lines.add("listeners:")
        lines.add("  - name: san-manual")
        lines.add("    type: mixed")
        lines.add("    port: ${ports.manualMixedPort}")
        lines.add("    listen: 127.0.0.1")
        lines.add("    proxy: ${yamlQuote(SanVpnGroupNames.LANDING_SELECT)}")
        lines.add("  - name: san-rotate")
        lines.add("    type: mixed")
        lines.add("    port: ${ports.rotateMixedPort}")
        lines.add("    listen: 127.0.0.1")
        lines.add("    proxy: ${yamlQuote(SanVpnGroupNames.VPN_GATE_ROTATE)}")
        lines.add("  - name: san-warp")
        lines.add("    type: http")
        lines.add("    port: ${ports.warpHttpPort}")
        lines.add("    listen: 127.0.0.1")
        lines.add("    proxy: ${yamlQuote(SanVpnGroupNames.WARP_AUTO)}")
        lines.add("")
        lines.add("proxies:")
        val allBlocks = warpEntries + vpnGateEntries
        if (allBlocks.isEmpty()) {
            lines.add("  []")
        } else {
            lines.addAll(allBlocks)
        }
        lines.add("")
        lines.add("proxy-groups:")

        val autoMembers = warpNames.ifEmpty { listOf("DIRECT") }
        lines.add("  - name: ${yamlQuote(SanVpnGroupNames.WARP_AUTO)}")
        lines.add("    type: url-test")
        lines.add("    url: ${SanVpnGroupNames.HEALTH_CHECK_URL}")
        lines.add("    interval: 300")
        lines.add("    tolerance: 50")
        lines.add("    proxies:")
        autoMembers.forEach { lines.add("      - ${yamlQuote(it)}") }

        val warpSelectMembers = listOf(SanVpnGroupNames.WARP_AUTO) + warpNames
        lines.add("  - name: ${yamlQuote(SanVpnGroupNames.WARP_SELECT)}")
        lines.add("    type: select")
        lines.add("    proxies:")
        warpSelectMembers.forEach { lines.add("      - ${yamlQuote(it)}") }

        val rotateMembers = vpnGateNames.ifEmpty { listOf(SanVpnGroupNames.WARP_SELECT) }
        lines.add("  - name: ${yamlQuote(SanVpnGroupNames.VPN_GATE_ROTATE)}")
        lines.add("    type: load-balance")
        lines.add("    strategy: round-robin")
        lines.add("    lazy: false")
        lines.add("    interval: 300")
        lines.add("    url: ${SanVpnGroupNames.HEALTH_CHECK_URL}")
        lines.add("    proxies:")
        rotateMembers.forEach { lines.add("      - ${yamlQuote(it)}") }

        val landingMembers = listOf(SanVpnGroupNames.WARP_SELECT) + vpnGateNames
        lines.add("  - name: ${yamlQuote(SanVpnGroupNames.LANDING_SELECT)}")
        lines.add("    type: select")
        lines.add("    proxies:")
        landingMembers.forEach { lines.add("      - ${yamlQuote(it)}") }

        lines.add("")
        lines.add("rules:")
        lines.add("  - MATCH,${SanVpnGroupNames.LANDING_SELECT}")
        lines.add("")

        return CompiledConfig(
            yaml = lines.joinToString("\n"),
            warpProxyNames = warpNames,
            vpnGateProxyNames = vpnGateNames,
            workerEndpoints = workerEndpoints,
        )
    }

    fun extractEndpoints(subYamls: List<String>): Set<String> {
        val endpoints = mutableSetOf<String>()
        for (yaml in subYamls) {
            for (entry in parseProxiesSection(yaml)) {
                if (entry.isVpnGate) {
                    entry.endpointKey?.let { endpoints.add(it) }
                }
            }
        }
        return endpoints
    }

    fun isIpv6Literal(server: String): Boolean {
        val trimmed = server.trim('[', ']', ' ', '\t', '"', '\'')
        return trimmed.contains(':')
    }

    private fun uniqueName(base: String, used: MutableSet<String>): String {
        if (used.add(base)) return base
        var n = 2
        while (!used.add("$base-$n")) n++
        return "$base-$n"
    }

    private fun renderHarvestedVpnGate(server: SanVpnGateServer, name: String): String {
        val out = mutableListOf<String>()
        out.add("  - name: ${yamlQuote(name)}")
        out.add("    type: openvpn")
        out.add("    server: ${yamlQuote(server.ip)}")
        out.add("    port: ${server.port}")
        out.add("    protocol: tcp")
        if (!server.cipher.isNullOrEmpty()) out.add("    cipher: ${yamlQuote(server.cipher)}")
        if (!server.auth.isNullOrEmpty()) out.add("    auth: ${yamlQuote(server.auth)}")
        out.add("    dialer-proxy: ${yamlQuote(SanVpnGroupNames.WARP_SELECT)}")
        out.add("    ca: |")
        server.ca.lineSequence().forEach { out.add("      $it") }
        out.add("    cert: |")
        server.cert.lineSequence().forEach { out.add("      $it") }
        out.add("    key: |")
        server.key.lineSequence().forEach { out.add("      $it") }
        return out.joinToString("\n")
    }

    private fun renderProxyEntry(entry: RawProxyEntry, forceDialerProxy: String?): String {
        if (entry.isFlowStyle) {
            val pairs = mutableListOf<String>()
            var sawName = false
            var sawDialer = false
            for (field in entry.fields) {
                when {
                    field.key == "name" -> {
                        pairs.add("name: ${yamlQuote(entry.name)}")
                        sawName = true
                    }
                    field.key == "dialer-proxy" && forceDialerProxy != null -> {
                        pairs.add("dialer-proxy: ${yamlQuote(forceDialerProxy)}")
                        sawDialer = true
                    }
                    else -> pairs.add("${field.key}: ${field.value}")
                }
            }
            if (!sawName) pairs.add(0, "name: ${yamlQuote(entry.name)}")
            if (forceDialerProxy != null && !sawDialer) {
                pairs.add("dialer-proxy: ${yamlQuote(forceDialerProxy)}")
            }
            return "  - {${pairs.joinToString(", ")}}"
        }

        val rawLines = entry.rawBlock.split('\n')
        val out = mutableListOf<String>()
        var sawDialer = false
        rawLines.forEachIndexed { idx, line ->
            val trimmed = line.trim()
            when {
                idx == 0 && trimmed.startsWith("- name:") -> out.add("  - name: ${yamlQuote(entry.name)}")
                trimmed.startsWith("name:") && !trimmed.startsWith("- ") -> out.add("    name: ${yamlQuote(entry.name)}")
                trimmed.startsWith("dialer-proxy:") && forceDialerProxy != null -> {
                    out.add("    dialer-proxy: ${yamlQuote(forceDialerProxy)}")
                    sawDialer = true
                }
                else -> out.add(normalizeBlockLine(line, idx == 0))
            }
        }
        if (forceDialerProxy != null && !sawDialer) {
            out.add("    dialer-proxy: ${yamlQuote(forceDialerProxy)}")
        }
        return out.joinToString("\n")
    }

    private fun normalizeBlockLine(line: String, isFirst: Boolean): String {
        if (isFirst) {
            val trimmed = line.trim()
            return if (trimmed.startsWith("-")) "  $trimmed" else "  - $trimmed"
        }
        if (line.startsWith("    ")) return line
        if (line.startsWith("  ")) return "  $line"
        val trimmed = line.trim()
        return if (trimmed.isEmpty()) "" else "    $trimmed"
    }

    fun parseProxiesSection(yaml: String): List<RawProxyEntry> {
        val lines = yaml.replace("\r\n", "\n").replace("\r", "\n").split('\n')
        var inProxies = false
        val itemBuffers = mutableListOf<MutableList<String>>()
        var currentItem: MutableList<String>? = null

        for (line in lines) {
            val trimmed = line.trim()
            if (!inProxies) {
                if (trimmed == "proxies:" || trimmed.startsWith("proxies: ")) inProxies = true
                continue
            }

            if (!line.startsWith(" ") && !line.startsWith("\t") && !line.startsWith("-") &&
                trimmed.isNotEmpty() && !trimmed.startsWith("#")
            ) {
                currentItem?.let { itemBuffers.add(it); currentItem = null }
                break
            }

            if (isNewProxyListItem(line)) {
                currentItem?.let { itemBuffers.add(it) }
                currentItem = mutableListOf(line)
            } else {
                currentItem?.add(line)
            }
        }
        currentItem?.let { itemBuffers.add(it) }

        return itemBuffers.mapNotNull { parseProxyItemLines(it) }
    }

    private fun isNewProxyListItem(line: String): Boolean {
        val noLeading = line.dropWhile { it == ' ' || it == '\t' }
        val indent = line.length - noLeading.length
        return indent <= 2 && (noLeading.startsWith("- ") || noLeading == "-")
    }

    private fun parseProxyItemLines(rawLines: List<String>): RawProxyEntry? {
        val lines = rawLines.toMutableList()
        while (lines.isNotEmpty() && lines.last().trim().isEmpty()) {
            lines.removeAt(lines.lastIndex)
        }
        val first = lines.firstOrNull() ?: return null
        val afterDash = first.dropWhile { it == ' ' || it == '\t' }.drop(1).trim()

        if (afterDash.startsWith("{") && afterDash.endsWith("}")) {
            val inner = afterDash.substring(1, afterDash.length - 1)
            val fields = parseFlowMapping(inner)
            val name = stripYamlQuotes(fields.firstOrNull { it.key == "name" }?.value.orEmpty())
            val type = stripYamlQuotes(fields.firstOrNull { it.key == "type" }?.value.orEmpty())
            val server = stripYamlQuotes(fields.firstOrNull { it.key == "server" }?.value.orEmpty())
            val portStr = stripYamlQuotes(fields.firstOrNull { it.key == "port" }?.value.orEmpty())
            if (name.isEmpty() || server.isEmpty()) return null
            return RawProxyEntry(name, type, server, portStr.toIntOrNull(), true, lines.joinToString("\n"), fields)
        }

        var name = ""
        var type = ""
        var server = ""
        var port: Int? = null
        var inMultilineIndent: Int? = null

        lines.forEachIndexed { idx, line ->
            val indent = line.takeWhile { it == ' ' || it == '\t' }.length
            if (inMultilineIndent != null) {
                if (indent > inMultilineIndent!! || line.trim().isEmpty()) return@forEachIndexed
                inMultilineIndent = null
            }
            var content = line.trim()
            if (idx == 0 && content.startsWith("- ")) content = content.substring(2)
            val colon = content.indexOf(':')
            if (colon < 0) return@forEachIndexed
            val key = content.substring(0, colon).trim()
            val rawVal = content.substring(colon + 1).trim()
            if (rawVal == "|" || rawVal == "|-" || rawVal == ">" || rawVal == ">-") {
                inMultilineIndent = indent
                return@forEachIndexed
            }
            val value = stripYamlQuotes(rawVal)
            when (key) {
                "name" -> name = value
                "type" -> type = value
                "server" -> server = value
                "port" -> port = value.toIntOrNull()
            }
        }
        if (name.isEmpty() || server.isEmpty()) return null
        return RawProxyEntry(name, type, server, port, false, lines.joinToString("\n"), emptyList())
    }

    private fun parseFlowMapping(inner: String): List<ProxyField> {
        val pairs = mutableListOf<String>()
        val current = StringBuilder()
        var inSingle = false
        var inDouble = false
        var braceDepth = 0
        var bracketDepth = 0
        var escaped = false

        for (ch in inner) {
            if (escaped) {
                current.append(ch)
                escaped = false
                continue
            }
            if (ch == '\\' && inDouble) {
                current.append(ch)
                escaped = true
                continue
            }
            when {
                ch == '\'' && !inDouble -> inSingle = !inSingle
                ch == '"' && !inSingle -> inDouble = !inDouble
                !inSingle && !inDouble -> when (ch) {
                    '{' -> braceDepth++
                    '}' -> braceDepth--
                    '[' -> bracketDepth++
                    ']' -> bracketDepth--
                    ',' -> if (braceDepth == 0 && bracketDepth == 0) {
                        pairs.add(current.toString())
                        current.setLength(0)
                        continue
                    }
                }
            }
            current.append(ch)
        }
        if (current.toString().trim().isNotEmpty()) pairs.add(current.toString())

        return pairs.mapNotNull { pair ->
            val colon = pair.indexOf(':')
            if (colon < 0) return@mapNotNull null
            val k = pair.substring(0, colon).trim()
            val v = pair.substring(colon + 1).trim()
            if (k.isEmpty()) null else ProxyField(k, v)
        }
    }

    fun stripYamlQuotes(raw: String): String {
        val s = raw.trim()
        return if (s.length >= 2 && ((s.startsWith('"') && s.endsWith('"')) || (s.startsWith('\'') && s.endsWith('\'')))) {
            s.substring(1, s.length - 1)
        } else {
            s
        }
    }

    fun yamlQuote(value: String): String {
        val escaped = value
            .replace("\\", "\\\\")
            .replace("\"", "\\\"")
            .replace("\n", "\\n")
        return "\"$escaped\""
    }
}

// MARK: - Secret Redaction

object SanVpnRedactor {
    private val bearerRegex = Regex("(?i)(Bearer\\s+)[A-Za-z0-9._\\-]{8,}")
    private val subPathRegex = Regex("(?i)(/sub/)[A-Za-z0-9._\\-%]+")
    private val querySecretRegex = Regex("(?i)([?&](?:token|key|secret|password)=)[^&\\s]+")
    private val privateKeyRegex = Regex(
        "-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----.*?-----END [A-Z0-9 ]*PRIVATE KEY-----",
        setOf(RegexOption.DOT_MATCHES_ALL),
    )

    fun redact(text: String, secrets: List<String> = emptyList()): String {
        var result = text
        for (secret in secrets) {
            if (secret.length >= 6) result = result.replace(secret, "[REDACTED]")
        }
        result = bearerRegex.replace(result) { "${it.groupValues[1]}[REDACTED]" }
        result = subPathRegex.replace(result) { "${it.groupValues[1]}[REDACTED]" }
        result = querySecretRegex.replace(result) { "${it.groupValues[1]}[REDACTED]" }
        result = privateKeyRegex.replace(result, "[REDACTED PRIVATE KEY]")
        return result
    }
}

// MARK: - Node Localization

object SanVpnNodeLocalizer {
    private val trailingIndexRegex = Regex("(\\d+)\\s*$")
    private val fallbackStripRegex = Regex("(?i)residential|datacenter")
    private val trailingDigitsRegex = Regex("[-_#]?\\d+$")

    fun localize(rawName: String, locale: Locale = Locale.getDefault()): SanVpnProxyNode {
        val lang = locale.language.lowercase(Locale.ROOT)
        val isIndonesian = lang == "id" || lang == "in"

        if (rawName == SanVpnGroupNames.WARP_SELECT) {
            return SanVpnProxyNode(
                rawName = rawName,
                localizedName = if (isIndonesian) "WARP Langsung (Otomatis)" else "Direct WARP (Auto)",
                flag = "⚡",
                countryCode = null,
                isDirectWarp = true,
                isResidential = null,
                delayMs = null,
            )
        }
        if (rawName == SanVpnGroupNames.WARP_AUTO) {
            return SanVpnProxyNode(
                rawName = rawName,
                localizedName = if (isIndonesian) "WARP Otomatis" else "WARP Auto",
                flag = "⚡",
                countryCode = null,
                isDirectWarp = true,
                isResidential = null,
                delayMs = null,
            )
        }

        val (extractedFlag, extractedIso) = extractFlagAndIso(rawName)
        val remainder = (if (extractedFlag != null) rawName.replace(extractedFlag, "") else rawName).trim()

        val isResidential: Boolean? = when {
            remainder.contains("住宅") || remainder.lowercase(Locale.ROOT).contains("residential") -> true
            remainder.contains("机房") || remainder.lowercase(Locale.ROOT).contains("datacenter") -> false
            else -> null
        }

        val isoCode = extractedIso ?: extractLeadingIso(remainder)
        val countryDisplay = isoCode?.let {
            val localized = Locale("", it).getDisplayCountry(locale)
            if (localized.isNotBlank() && !localized.equals(it, ignoreCase = true)) localized else it
        } ?: fallbackCountryName(remainder)

        val tierLabel = isResidential?.let { isRes ->
            if (isRes) {
                if (isIndonesian) "Residensial" else "Residential"
            } else {
                "Datacenter"
            }
        }
        val indexLabel = trailingIndexRegex.find(remainder)?.groupValues?.get(1)

        val parts = mutableListOf<String>()
        if (!countryDisplay.isNullOrEmpty()) parts.add(countryDisplay)
        if (tierLabel != null) parts.add(tierLabel)
        if (indexLabel != null) parts.add("#$indexLabel")

        val localizedName = if (parts.isEmpty()) rawName else parts.joinToString(" ")
        val flag = extractedFlag ?: isoCode?.let { flagEmoji(it) } ?: "🌐"

        return SanVpnProxyNode(
            rawName = rawName,
            localizedName = localizedName,
            flag = flag,
            countryCode = isoCode,
            isDirectWarp = false,
            isResidential = isResidential,
            delayMs = null,
        )
    }

    fun flagEmoji(countryCode: String): String {
        val code = countryCode.uppercase(Locale.ROOT)
        if (code.length != 2) return "🌐"
        val base = 0x1F1E6
        val sb = StringBuilder()
        for (ch in code) {
            if (ch !in 'A'..'Z') return "🌐"
            sb.appendCodePoint(base + (ch.code - 'A'.code))
        }
        return sb.toString()
    }

    private fun extractFlagAndIso(text: String): Pair<String?, String?> {
        val codePoints = text.codePoints().toArray()
        for (i in 0 until codePoints.size - 1) {
            val a = codePoints[i]
            val b = codePoints[i + 1]
            if (a in 0x1F1E6..0x1F1FF && b in 0x1F1E6..0x1F1FF) {
                val flag = String(intArrayOf(a, b), 0, 2)
                val iso = "${('A'.code + (a - 0x1F1E6)).toChar()}${('A'.code + (b - 0x1F1E6)).toChar()}"
                return flag to iso
            }
        }
        return null to null
    }

    private fun extractLeadingIso(text: String): String? {
        val first = text.split('-', ' ', '_').firstOrNull() ?: return null
        if (first.length != 2) return null
        return if (first.all { it in 'A'..'Z' || it in 'a'..'z' }) first.uppercase(Locale.ROOT) else null
    }

    private fun fallbackCountryName(text: String): String? {
        val cleaned = text
            .replace("住宅", "")
            .replace("机房", "")
            .let { fallbackStripRegex.replace(it, "") }
            .let { trailingDigitsRegex.replace(it, "") }
            .trim('-', '_', ' ', '\t')
        return cleaned.ifEmpty { null }
    }
}

// MARK: - Cloudflare Trace Parser

object SanVpnTraceParser {
    fun parse(trace: String): SanVpnExitInfo? {
        val map = mutableMapOf<String, String>()
        for (rawLine in trace.lineSequence()) {
            val line = rawLine.trim()
            val eq = line.indexOf('=')
            if (eq <= 0) continue
            map[line.substring(0, eq)] = line.substring(eq + 1)
        }
        val ip = map["ip"]?.takeIf { it.isNotEmpty() } ?: return null
        return SanVpnExitInfo(
            ip = ip,
            countryCode = map["loc"].orEmpty().uppercase(Locale.ROOT),
            colo = map["colo"].orEmpty(),
            warpStatus = map["warp"].orEmpty(),
        )
    }
}
