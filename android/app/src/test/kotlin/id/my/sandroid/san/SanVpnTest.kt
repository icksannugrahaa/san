package id.my.sandroid.san

import id.my.sandroid.san.core.Nav
import id.my.sandroid.san.core.SanVpnConfigCompiler
import id.my.sandroid.san.core.SanVpnGateParser
import id.my.sandroid.san.core.SanVpnGateServer
import id.my.sandroid.san.core.SanVpnNodeLocalizer
import id.my.sandroid.san.core.SanVpnRedactor
import id.my.sandroid.san.core.SanVpnTraceParser
import id.my.sandroid.san.core.Screen
import id.my.sandroid.san.core.SecureScreens
import id.my.sandroid.san.core.Tab
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Base64
import java.util.Locale

class SanVpnTest {
    private fun makeOvpn(proto: String, ip: String, port: Int, includeKey: Boolean = true): String {
        val keyBlock = if (includeKey) "<key>\nKEYDATA\n</key>\n" else ""
        val raw = """
            client
            proto $proto
            remote $ip $port
            cipher AES-128-CBC
            auth SHA1
            <ca>
            CADATA
            </ca>
            <cert>
            CERTDATA
            </cert>
            $keyBlock
        """.trimIndent()
        return Base64.getEncoder().encodeToString(raw.toByteArray(Charsets.UTF_8))
    }

    private fun csvRow(
        hostname: String,
        ip: String,
        score: Int,
        speed: Int,
        countryLong: String,
        countryShort: String,
        ovpnBase64: String,
    ) = "$hostname,$ip,$score,10,$speed,$countryLong,$countryShort,5,1000,1,100,ok,1,1,$ovpnBase64"

    @Test fun vpnGateParserFiltersDeduplicatesAndPrioritizesResidentialDiverseCountries() {
        val csv = listOf(
            "*vpn_servers",
            "#HostName,IP,Score,Ping,Speed,CountryLong,CountryShort,NumVpnSessions,Uptime,TotalUsers,TotalTraffic,LogType,Operator,Message,OpenVPN_ConfigData_Base64",
            csvRow("res-udp", "1.1.1.1", 900, 900, "Japan", "JP", makeOvpn("udp", "1.1.1.1", 1194)),
            csvRow("res-nokey", "1.1.1.2", 900, 900, "Japan", "JP", makeOvpn("tcp", "1.1.1.2", 443, includeKey = false)),
            csvRow("res-dup", "2.2.2.2", 950, 950, "Japan", "JP", makeOvpn("tcp", "2.2.2.2", 443)),
            csvRow("vpn100", "3.3.3.1", 500, 500, "Japan", "JP", makeOvpn("tcp", "3.3.3.1", 443)),
            csvRow("vpn101", "3.3.3.2", 450, 400, "Japan", "JP", makeOvpn("tcp-client", "3.3.3.2", 995)),
            csvRow("vpn200", "4.4.4.1", 300, 600, "Korea", "KR", makeOvpn("tcp", "4.4.4.1", 1443)),
            csvRow("vpn100b", "3.3.3.1", 100, 100, "Japan", "JP", makeOvpn("tcp", "3.3.3.1", 443)),
            csvRow("public-vpn-99", "5.5.5.1", 9999, 9999, "United States", "US", makeOvpn("tcp", "5.5.5.1", 443)),
        ).joinToString("\n")

        val parsed = SanVpnGateParser.parseCsv(csv, existingEndpoints = setOf("2.2.2.2:443"), maxCount = 10)
        assertEquals(4, parsed.size)
        assertEquals("3.3.3.1", parsed[0].ip)
        assertTrue(parsed[0].isResidential)
        assertEquals("4.4.4.1", parsed[1].ip)
        assertTrue(parsed[1].isResidential)
        assertEquals("3.3.3.2", parsed[2].ip)
        assertTrue(parsed[2].isResidential)
        assertEquals("5.5.5.1", parsed[3].ip)
        assertFalse(parsed[3].isResidential)
        assertEquals("CADATA", parsed[0].ca)
        assertEquals("CERTDATA", parsed[0].cert)
        assertEquals("KEYDATA", parsed[0].key)
    }

    @Test fun configCompilerMergesMultiAccountFiltersIpv6AndSetsLoopbackListeners() {
        val sub1 = """
            proxies:
              - {name: "WARP-v4", type: wireguard, server: 162.159.192.1, port: 2408}
              - {name: "WARP-v6", type: wireguard, server: "2606:4700:d0::a29f:c001", port: 2408}
              - name: "🇯🇵 JP-住宅-1"
                type: openvpn
                server: 9.9.9.1
                port: 443
                protocol: tcp
        """.trimIndent()
        val sub2 = """
            proxies:
              - {name: "WARP-v4", type: wireguard, server: 162.159.193.2, port: 2408}
        """.trimIndent()
        val harvested = listOf(
            SanVpnGateServer("vpn1", "9.9.9.1", 443, 100, 100, "Japan", "JP", true, "CA", "CERT", "KEY"),
            SanVpnGateServer("vpn2", "9.9.9.2", 443, 100, 100, "Korea", "KR", true, "CA", "CERT", "KEY", "AES-128-CBC", "SHA1"),
        )

        val compiled = SanVpnConfigCompiler.compile(
            accountSubYamls = listOf("A1" to sub1, "A2" to sub2),
            harvestedVpnGate = harvested,
            ipv6Enabled = false,
        )
        assertEquals(listOf("acc1-WARP-v4", "acc2-WARP-v4"), compiled.warpProxyNames)
        assertEquals(2, compiled.vpnGateProxyNames.size)
        val yaml = compiled.yaml
        assertTrue(yaml.contains("allow-lan: false"))
        assertTrue(yaml.contains("bind-address: 127.0.0.1"))
        assertTrue(yaml.contains("external-controller: 127.0.0.1:19091"))
        assertTrue(yaml.contains("tun:\n  enable: false"))
        assertTrue(yaml.contains("port: 17890"))
        assertTrue(yaml.contains("port: 17891"))
        assertTrue(yaml.contains("port: 17892"))
        assertFalse(yaml.contains("\nport:"))
        assertFalse(yaml.contains("\nsocks-port:"))
        assertFalse(yaml.contains("\nmixed-port:"))
        assertTrue(yaml.contains("VPNGate-Rotate"))
        assertTrue(yaml.contains("type: load-balance"))
        assertTrue(yaml.contains("strategy: round-robin"))
        assertTrue(yaml.contains("lazy: false"))
        assertTrue(yaml.contains("dialer-proxy: \"🚀 节点选择\""))
        assertFalse(yaml.contains("2606:4700:d0::a29f:c001"))

        val compiledV6 = SanVpnConfigCompiler.compile(listOf("A1" to sub1), ipv6Enabled = true)
        assertTrue(compiledV6.warpProxyNames.contains("WARP-v6"))
    }

    @Test fun redactorMasksTokensUrlsAndPrivateKeys() {
        val input = "Authorization: Bearer superSecretToken12345 url=https://example.workers.dev/sub/abc987?token=xyz999"
        val redacted = SanVpnRedactor.redact(input, secrets = listOf("myAdminPass99"))
        assertFalse(redacted.contains("superSecretToken12345"))
        assertFalse(redacted.contains("abc987"))
        assertFalse(redacted.contains("xyz999"))
        assertTrue(redacted.contains("[REDACTED]"))

        val keyLog = "err -----BEGIN PRIVATE KEY-----\nMIIEvA\n-----END PRIVATE KEY----- end"
        assertFalse(SanVpnRedactor.redact(keyLog).contains("MIIEvA"))
        assertEquals("pass=[REDACTED]", SanVpnRedactor.redact("pass=myAdminPass99", listOf("myAdminPass99")))
    }

    @Test fun nodeLocalizerFormatsDirectWarpResidentialAndDatacenter() {
        val idLocale = Locale("id", "ID")
        val enLocale = Locale("en", "US")

        val directId = SanVpnNodeLocalizer.localize("🚀 节点选择", idLocale)
        assertTrue(directId.isDirectWarp)
        assertEquals("🚀 节点选择", directId.rawName)
        assertEquals("WARP Langsung (Otomatis)", directId.localizedName)

        val directEn = SanVpnNodeLocalizer.localize("🚀 节点选择", enLocale)
        assertEquals("Direct WARP (Auto)", directEn.localizedName)

        val jpId = SanVpnNodeLocalizer.localize("🇯🇵 日本-住宅-1", idLocale)
        assertEquals("🇯🇵", jpId.flag)
        assertEquals("JP", jpId.countryCode)
        assertEquals(true, jpId.isResidential)
        assertEquals("🇯🇵 日本-住宅-1", jpId.rawName)
        assertTrue(jpId.localizedName.contains("Residensial"))
        assertTrue(jpId.localizedName.contains("#1"))

        val krEn = SanVpnNodeLocalizer.localize("🇰🇷 韩国-机房-2", enLocale)
        assertEquals("KR", krEn.countryCode)
        assertEquals(false, krEn.isResidential)
        assertTrue(krEn.localizedName.contains("Datacenter"))
        assertTrue(krEn.localizedName.contains("#2"))
        assertEquals("🇮🇩", SanVpnNodeLocalizer.flagEmoji("ID"))
    }

    @Test fun traceParserExtractsIpAndCountry() {
        val sample = "fl=123f45\nip=104.28.1.2\nloc=JP\ncolo=NRT\nwarp=on\n"
        val info = SanVpnTraceParser.parse(sample)
        assertNotNull(info)
        assertEquals("104.28.1.2", info?.ip)
        assertEquals("JP", info?.countryCode)
        assertEquals("NRT", info?.colo)
        assertEquals("on", info?.warpStatus)
        assertNull(SanVpnTraceParser.parse("invalid"))
    }

    @Test fun navigationAndSecureScreenRulesCoverVpn() {
        assertEquals(Screen.SETTINGS, Nav.back(Screen.VPN))
        assertEquals(Tab.SETTINGS, Nav.tabOf(Screen.VPN))
        assertFalse(Nav.barVisible(Screen.VPN, false))
        assertTrue(SecureScreens.needed(Screen.VPN, pairing = false, approvalSheetShown = false, questionSheetShown = false, pairConfirmShown = false))
    }
}
