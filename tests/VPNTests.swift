import Foundation

@main
struct VPNTests {
    static func main() {
        testVPNGateParser()
        testConfigCompiler()
        testRedactor()
        testNodeLocalizer()
        testTraceParser()
        testSystemProxyLogic()
        print("VPN tests passed: CSV/.ovpn parser, config compiler, redactor, localization, trace parser, system proxy snapshot/restore")
    }

    private static func makeOVPN(proto: String, ip: String, port: Int, includeKey: Bool = true) -> String {
        let keyBlock = includeKey ? "<key>\nKEYDATA\n</key>\n" : ""
        let raw = """
        client
        proto \(proto)
        remote \(ip) \(port)
        cipher AES-128-CBC
        auth SHA1
        <ca>
        CADATA
        </ca>
        <cert>
        CERTDATA
        </cert>
        \(keyBlock)
        """
        return Data(raw.utf8).base64EncodedString()
    }

    private static func csvRow(
        hostname: String,
        ip: String,
        score: Int,
        speed: Int,
        countryLong: String,
        countryShort: String,
        ovpnBase64: String
    ) -> String {
        "\(hostname),\(ip),\(score),10,\(speed),\(countryLong),\(countryShort),5,1000,1,100,ok,1,1,\(ovpnBase64)"
    }

    private static func testVPNGateParser() {
        let csv = [
            "*vpn_servers",
            "#HostName,IP,Score,Ping,Speed,CountryLong,CountryShort,NumVpnSessions,Uptime,TotalUsers,TotalTraffic,LogType,Operator,Message,OpenVPN_ConfigData_Base64",
            // UDP should be skipped
            csvRow(hostname: "res-udp", ip: "1.1.1.1", score: 900, speed: 900, countryLong: "Japan", countryShort: "JP", ovpnBase64: makeOVPN(proto: "udp", ip: "1.1.1.1", port: 1194)),
            // Missing <key> should be skipped
            csvRow(hostname: "res-nokey", ip: "1.1.1.2", score: 900, speed: 900, countryLong: "Japan", countryShort: "JP", ovpnBase64: makeOVPN(proto: "tcp", ip: "1.1.1.2", port: 443, includeKey: false)),
            // Existing endpoint should be deduplicated
            csvRow(hostname: "res-dup", ip: "2.2.2.2", score: 950, speed: 950, countryLong: "Japan", countryShort: "JP", ovpnBase64: makeOVPN(proto: "tcp", ip: "2.2.2.2", port: 443)),
            // Valid residential nodes (JP x2, KR x1)
            csvRow(hostname: "vpn100", ip: "3.3.3.1", score: 500, speed: 500, countryLong: "Japan", countryShort: "JP", ovpnBase64: makeOVPN(proto: "tcp", ip: "3.3.3.1", port: 443)),
            csvRow(hostname: "vpn101", ip: "3.3.3.2", score: 450, speed: 400, countryLong: "Japan", countryShort: "JP", ovpnBase64: makeOVPN(proto: "tcp-client", ip: "3.3.3.2", port: 995)),
            csvRow(hostname: "vpn200", ip: "4.4.4.1", score: 300, speed: 600, countryLong: "Korea", countryShort: "KR", ovpnBase64: makeOVPN(proto: "tcp", ip: "4.4.4.1", port: 1443)),
            // Duplicate within CSV
            csvRow(hostname: "vpn100b", ip: "3.3.3.1", score: 100, speed: 100, countryLong: "Japan", countryShort: "JP", ovpnBase64: makeOVPN(proto: "tcp", ip: "3.3.3.1", port: 443)),
            // Datacenter node (public-vpn prefix) should come after residential despite high score
            csvRow(hostname: "public-vpn-99", ip: "5.5.5.1", score: 9999, speed: 9999, countryLong: "United States", countryShort: "US", ovpnBase64: makeOVPN(proto: "tcp", ip: "5.5.5.1", port: 443)),
        ].joined(separator: "\n")

        let parsed = SanVPNGateParser.parseCSV(csv, existingEndpoints: ["2.2.2.2:443"], maxCount: 10)
        precondition(parsed.count == 4, "Expected 4 valid nodes, got \(parsed.count)")
        // Country diversity inside residential: JP #1, KR #1, JP #2, then datacenter US #1
        precondition(parsed[0].ip == "3.3.3.1" && parsed[0].isResidential)
        precondition(parsed[1].ip == "4.4.4.1" && parsed[1].isResidential)
        precondition(parsed[2].ip == "3.3.3.2" && parsed[2].isResidential)
        precondition(parsed[3].ip == "5.5.5.1" && !parsed[3].isResidential)
        precondition(parsed[0].ca == "CADATA" && parsed[0].cert == "CERTDATA" && parsed[0].key == "KEYDATA")
    }

    private static func testConfigCompiler() {
        let sub1 = """
        proxies:
          - {name: "WARP-v4", type: wireguard, server: 162.159.192.1, port: 2408}
          - {name: "WARP-v6", type: wireguard, server: "2606:4700:d0::a29f:c001", port: 2408}
          - name: "🇯🇵 JP-住宅-1"
            type: openvpn
            server: 9.9.9.1
            port: 443
            protocol: tcp
        """
        let sub2 = """
        proxies:
          - {name: "WARP-v4", type: wireguard, server: 162.159.193.2, port: 2408}
        """

        let harvested = [
            // Duplicate of worker endpoint -> skipped
            SanVPNGateServer(hostname: "vpn1", ip: "9.9.9.1", port: 443, score: 100, speed: 100, countryLong: "Japan", countryShort: "JP", isResidential: true, ca: "CA", cert: "CERT", key: "KEY", cipher: nil, auth: nil),
            // New harvested server -> included
            SanVPNGateServer(hostname: "vpn2", ip: "9.9.9.2", port: 443, score: 100, speed: 100, countryLong: "Korea", countryShort: "KR", isResidential: true, ca: "CA", cert: "CERT", key: "KEY", cipher: "AES-128-CBC", auth: "SHA1"),
        ]

        let compiled = SanVPNConfigCompiler.compile(
            accountSubYAMLs: [("A1", sub1), ("A2", sub2)],
            harvestedVPNGate: harvested,
            ipv6Enabled: false
        )

        // Multi-account prefixes applied, IPv6 literal skipped
        precondition(compiled.warpProxyNames == ["acc1-WARP-v4", "acc2-WARP-v4"], "Unexpected warp names: \(compiled.warpProxyNames)")
        precondition(compiled.vpnGateProxyNames.count == 2, "Expected 2 unique VPN Gate nodes, got \(compiled.vpnGateProxyNames.count)")
        precondition(compiled.workerEndpoints.contains("9.9.9.1:443") && compiled.workerEndpoints.contains("9.9.9.2:443"))

        let yaml = compiled.yaml
        precondition(yaml.contains("allow-lan: false"))
        precondition(yaml.contains("bind-address: 127.0.0.1"))
        precondition(yaml.contains("external-controller: 127.0.0.1:19091"))
        precondition(yaml.contains("tun:\n  enable: false"))
        precondition(yaml.contains("port: 17890"))
        precondition(yaml.contains("port: 17891"))
        precondition(yaml.contains("port: 17892"))
        precondition(!yaml.contains("\nport:"))
        precondition(!yaml.contains("\nsocks-port:"))
        precondition(!yaml.contains("\nmixed-port:"))
        precondition(yaml.contains("VPNGate-Rotate"))
        precondition(yaml.contains("type: load-balance"))
        precondition(yaml.contains("strategy: round-robin"))
        precondition(yaml.contains("lazy: false"))
        precondition(yaml.contains("dialer-proxy: \"🚀 节点选择\""))
        precondition(!yaml.contains("2606:4700:d0::a29f:c001"))

        // With IPv6 enabled, IPv6 WARP node is kept
        let compiledV6 = SanVPNConfigCompiler.compile(accountSubYAMLs: [("A1", sub1)], ipv6Enabled: true)
        precondition(compiledV6.warpProxyNames.contains("WARP-v6"))
    }

    private static func testRedactor() {
        let input = "Authorization: Bearer superSecretToken12345 url=https://example.workers.dev/sub/abc987?token=xyz999"
        let redacted = SanVPNRedactor.redact(input, secrets: ["myAdminPass99"])
        precondition(!redacted.contains("superSecretToken12345"))
        precondition(!redacted.contains("abc987"))
        precondition(!redacted.contains("xyz999"))
        precondition(redacted.contains("[REDACTED]"))

        let keyLog = "err -----BEGIN PRIVATE KEY-----\nMIIEvA\n-----END PRIVATE KEY----- end"
        precondition(!SanVPNRedactor.redact(keyLog).contains("MIIEvA"))
        precondition(SanVPNRedactor.redact("pass=myAdminPass99", secrets: ["myAdminPass99"]) == "pass=[REDACTED]")
    }

    private static func testNodeLocalizer() {
        let idLocale = Locale(identifier: "id_ID")
        let enLocale = Locale(identifier: "en_US")

        let directID = SanVPNNodeLocalizer.localize("🚀 节点选择", locale: idLocale)
        precondition(directID.isDirectWarp)
        precondition(directID.rawName == "🚀 节点选择")
        precondition(directID.localizedName == "WARP Langsung (Otomatis)")

        let directEN = SanVPNNodeLocalizer.localize("🚀 节点选择", locale: enLocale)
        precondition(directEN.localizedName == "Direct WARP (Auto)")

        let jpID = SanVPNNodeLocalizer.localize("🇯🇵 日本-住宅-1", locale: idLocale)
        precondition(jpID.flag == "🇯🇵")
        precondition(jpID.countryCode == "JP")
        precondition(jpID.isResidential == true)
        precondition(jpID.rawName == "🇯🇵 日本-住宅-1")
        precondition(jpID.localizedName.contains("Residensial"))
        precondition(jpID.localizedName.contains("#1"))
        precondition(jpID.localizedName.contains("Jepang"))

        let krEN = SanVPNNodeLocalizer.localize("🇰🇷 韩国-机房-2", locale: enLocale)
        precondition(krEN.countryCode == "KR")
        precondition(krEN.isResidential == false)
        precondition(krEN.localizedName.contains("Datacenter"))
        precondition(krEN.localizedName.contains("#2"))
        precondition(krEN.localizedName.contains("South Korea"))

        precondition(SanVPNNodeLocalizer.flagEmoji(for: "ID") == "🇮🇩")
    }

    private static func testTraceParser() {
        let sample = """
        fl=123f45
        ip=104.28.1.2
        loc=JP
        colo=NRT
        warp=on
        """
        let info = SanVPNTraceParser.parse(sample)
        precondition(info?.ip == "104.28.1.2")
        precondition(info?.countryCode == "JP")
        precondition(info?.colo == "NRT")
        precondition(info?.warpStatus == "on")
        precondition(SanVPNTraceParser.parse("invalid") == nil)
    }

    private static func testSystemProxyLogic() {
        let servicesOutput = """
        An asterisk (*) denotes that a network service is disabled.
        Wi-Fi
        *Thunderbolt Bridge
        Ethernet
        """
        let services = SanVPNSystemProxyLogic.parseNetworkServices(servicesOutput)
        precondition(services == ["Wi-Fi", "Ethernet"])

        let stateOutput = """
        Enabled: Yes
        Server: 127.0.0.1
        Port: 8888
        Authenticated Proxy Enabled: 0
        """
        let parsed = SanVPNSystemProxyLogic.parseProxyState(stateOutput)
        precondition(parsed.enabled && parsed.server == "127.0.0.1" && parsed.port == 8888)

        let enableCmds = SanVPNSystemProxyLogic.enableArguments(service: "Wi-Fi", host: "127.0.0.1", port: 17890)
        precondition(enableCmds.count == 6)
        precondition(enableCmds[0] == ["-setwebproxy", "Wi-Fi", "127.0.0.1", "17890"])
        precondition(enableCmds[5] == ["-setsocksfirewallproxystate", "Wi-Fi", "on"])

        let snapshot = SanVPNProxySnapshot(
            serviceName: "Wi-Fi",
            webEnabled: true,
            webServer: "proxy.corp",
            webPort: 8080,
            secureWebEnabled: false,
            secureWebServer: "",
            secureWebPort: 0,
            socksEnabled: false,
            socksServer: "127.0.0.1",
            socksPort: 1080
        )
        let data = try! JSONEncoder().encode(snapshot)
        let decoded = try! JSONDecoder().decode(SanVPNProxySnapshot.self, from: data)
        precondition(decoded == snapshot)

        let restoreCmds = SanVPNSystemProxyLogic.restoreArguments(from: decoded)
        precondition(restoreCmds.contains(["-setwebproxy", "Wi-Fi", "proxy.corp", "8080"]))
        precondition(restoreCmds.contains(["-setwebproxystate", "Wi-Fi", "on"]))
        precondition(restoreCmds.contains(["-setsecurewebproxystate", "Wi-Fi", "off"]))
        precondition(restoreCmds.contains(["-setsocksfirewallproxy", "Wi-Fi", "127.0.0.1", "1080"]))
        precondition(restoreCmds.contains(["-setsocksfirewallproxystate", "Wi-Fi", "off"]))
    }
}
