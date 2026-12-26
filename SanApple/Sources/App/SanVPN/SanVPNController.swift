#if !APPSTORE
import CFNetwork
import Foundation
import SwiftUI

@MainActor
final class SanVPNController: ObservableObject {
    static let shared = SanVPNController()

    private static let accountsFileURL = SanVPNMihomoInstaller.supportDirectory.appendingPathComponent("accounts.json")
    private static let configFileURL = SanVPNMihomoInstaller.supportDirectory.appendingPathComponent("config.yaml")
    private static let pidFileURL = SanVPNMihomoInstaller.supportDirectory.appendingPathComponent("mihomo.pid")

    private static let modeKey = "san.vpn.mode"
    private static let ipv6Key = "san.vpn.ipv6Enabled"
    private static let selectedExitKey = "san.vpn.selectedExitNode"
    private static let onlyAliveKey = "san.vpn.onlyAlive"
    private static let vpnGateCSVURL = "https://www.vpngate.net/api/iphone/"

    @Published private(set) var connectionState: SanVPNConnectionState = .off
    @Published var mode: SanVPNMode {
        didSet { UserDefaults.standard.set(mode.rawValue, forKey: Self.modeKey) }
    }
    @Published var ipv6Enabled: Bool {
        didSet { UserDefaults.standard.set(ipv6Enabled, forKey: Self.ipv6Key) }
    }
    @Published var onlyAlive: Bool {
        didSet { UserDefaults.standard.set(onlyAlive, forKey: Self.onlyAliveKey) }
    }
    @Published private(set) var selectedExitNode: String {
        didSet { UserDefaults.standard.set(selectedExitNode, forKey: Self.selectedExitKey) }
    }
    @Published private(set) var accounts: [SanVPNAccount] = []
    @Published private(set) var nodes: [SanVPNProxyNode] = []
    @Published private(set) var exitInfo: SanVPNExitInfo?
    @Published private(set) var isSyncing = false
    @Published private(set) var isTestingLatency = false
    @Published private(set) var statusMessage: String?
    @Published private(set) var mihomoVersion: String?
    @Published private(set) var lastSyncAt: Date?

    private var process: Process?
    private let ports = SanVPNPorts.default

    private init() {
        let savedMode = UserDefaults.standard.string(forKey: Self.modeKey).flatMap(SanVPNMode.init(rawValue:))
        self.mode = savedMode ?? .directWarp
        self.ipv6Enabled = UserDefaults.standard.bool(forKey: Self.ipv6Key)
        self.onlyAlive = UserDefaults.standard.bool(forKey: Self.onlyAliveKey)
        self.selectedExitNode = UserDefaults.standard.string(forKey: Self.selectedExitKey) ?? SanVPNGroupNames.warpSelect
        self.accounts = Self.loadAccounts()
        self.mihomoVersion = SanVPNMihomoInstaller.installedVersion()
        // Ensure Direct WARP entry is always represented.
        self.nodes = [SanVPNNodeLocalizer.localize(SanVPNGroupNames.warpSelect)]
    }

    // MARK: - Keychain Keys (secrets NEVER written to accounts.json or logs)

    private func apiTokenKey(for id: UUID) -> String { "san.vpn.acct.\(id.uuidString).apiToken" }
    private func adminPasswordKey(for id: UUID) -> String { "san.vpn.acct.\(id.uuidString).adminPassword" }
    private func subUrlKey(for id: UUID) -> String { "san.vpn.acct.\(id.uuidString).subUrl" }

    func hasApiToken(for id: UUID) -> Bool {
        guard let val = KeychainStore.shared.get(apiTokenKey(for: id)) else { return false }
        return !val.isEmpty
    }

    func hasSubUrl(for id: UUID) -> Bool {
        guard let val = KeychainStore.shared.get(subUrlKey(for: id)) else { return false }
        return !val.isEmpty
    }

    func apiToken(for id: UUID) -> String {
        KeychainStore.shared.get(apiTokenKey(for: id)) ?? ""
    }

    func subUrl(for id: UUID) -> String {
        KeychainStore.shared.get(subUrlKey(for: id)) ?? ""
    }

    private func collectAllSecrets() -> [String] {
        var list: [String] = []
        for account in accounts {
            if let t = KeychainStore.shared.get(apiTokenKey(for: account.id)), !t.isEmpty { list.append(t) }
            if let p = KeychainStore.shared.get(adminPasswordKey(for: account.id)), !p.isEmpty { list.append(p) }
            if let s = KeychainStore.shared.get(subUrlKey(for: account.id)), !s.isEmpty { list.append(s) }
        }
        return list
    }

    // MARK: - Crash Recovery & Shutdown

    func recoverFromCrashIfNeeded() {
        // 1. Terminate any orphaned mihomo process from a previous crash.
        if let pidString = try? String(contentsOf: Self.pidFileURL, encoding: .utf8),
           let pid = Int32(pidString.trimmingCharacters(in: .whitespacesAndNewlines)),
           pid > 0 {
            if isLikelyMihomoProcess(pid: pid) {
                kill(pid, SIGTERM)
                usleep(200_000)
                if kill(pid, 0) == 0 {
                    kill(pid, SIGKILL)
                }
                appendAppLog("nb.log", "[SAN VPN] Cleaned up orphaned mihomo process (pid \(pid))")
            }
            try? FileManager.default.removeItem(at: Self.pidFileURL)
        }
        // 2. Always restore macOS System Proxy if a snapshot survived a crash.
        if SanVPNSystemProxyManager.hasPendingSnapshot {
            SanVPNSystemProxyManager.restoreIfNeeded()
            appendAppLog("nb.log", "[SAN VPN] Restored macOS System Proxy from crash recovery snapshot")
        }
    }

    func shutdownNow() {
        stopMihomoProcessSync()
        SanVPNSystemProxyManager.restoreIfNeeded()
        connectionState = .off
    }

    private func isLikelyMihomoProcess(pid: Int32) -> Bool {
        let pipe = Pipe()
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/ps")
        p.arguments = ["-p", String(pid), "-o", "comm="]
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do {
            try p.run()
            p.waitUntilExit()
            let out = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            return out.lowercased().contains("mihomo")
        } catch {
            return false
        }
    }

    // MARK: - Lifecycle Actions

    func toggleVPN() {
        if connectionState.isActive {
            stop()
        } else if !connectionState.isBusy {
            Task { await start() }
        }
    }

    func start() async {
        guard !connectionState.isBusy, !connectionState.isActive else { return }
        statusMessage = nil

        let enabledWithSub = accounts.filter { $0.enabled && hasSubUrl(for: $0.id) }
        guard !enabledWithSub.isEmpty else {
            let msg = "Add and initialize a Cloudflare Worker or manual /sub account first."
            connectionState = .error(msg)
            statusMessage = msg
            return
        }

        // 1. Ensure Mihomo binary is installed & valid.
        if !SanVPNMihomoInstaller.isInstalledAndValid() {
            connectionState = .installingEngine
            statusMessage = "Downloading Mihomo engine…"
            do {
                let version = try await SanVPNMihomoInstaller.installLatest()
                mihomoVersion = version
            } catch {
                let msg = SanVPNRedactor.redact(error.localizedDescription, secrets: collectAllSecrets())
                connectionState = .error(msg)
                statusMessage = msg
                return
            }
        }

        connectionState = .starting
        statusMessage = "Syncing nodes…"

        // 2. Sync subscriptions + VPN Gate harvest & compile config.yaml.
        let compiledOK = await syncConfig(reloadRunning: false)
        guard compiledOK else {
            let msg = statusMessage ?? "Failed to build Mihomo config."
            connectionState = .error(msg)
            return
        }

        // 3. Start Mihomo child process.
        do {
            try startMihomoProcess()
        } catch {
            let msg = SanVPNRedactor.redact(error.localizedDescription, secrets: collectAllSecrets())
            connectionState = .error(msg)
            statusMessage = msg
            return
        }

        // 4. Wait for controller API readiness.
        statusMessage = "Starting engine…"
        let ready = await waitForControllerReady(timeoutSeconds: 8)
        guard ready else {
            stopMihomoProcessSync()
            let msg = "Mihomo controller did not become ready on 127.0.0.1:\(ports.controllerPort)."
            connectionState = .error(msg)
            statusMessage = msg
            return
        }

        // 5. Apply macOS System Proxy safely (snapshots original settings first).
        do {
            try SanVPNSystemProxyManager.enable(host: "127.0.0.1", port: mode.activeProxyPort)
        } catch {
            stopMihomoProcessSync()
            let msg = "Failed to enable macOS System Proxy: \(error.localizedDescription)"
            connectionState = .error(msg)
            statusMessage = msg
            return
        }

        connectionState = .connected
        statusMessage = nil

        // 6. Apply selected mode/exit node and fetch live exit IP.
        await applyModeSelectionOnController()
        await refreshNodesFromController()
        await probeExitInfo()
    }

    func stop() {
        guard !connectionState.isBusy else { return }
        connectionState = .stopping
        stopMihomoProcessSync()
        SanVPNSystemProxyManager.restoreIfNeeded()
        exitInfo = nil
        connectionState = .off
        statusMessage = nil
    }

    // MARK: - Mode & Node Selection

    func setMode(_ newMode: SanVPNMode) {
        guard newMode != mode else { return }
        mode = newMode
        guard connectionState.isActive else { return }
        Task {
            SanVPNSystemProxyManager.switchPort(host: "127.0.0.1", to: newMode.activeProxyPort)
            await applyModeSelectionOnController()
            await probeExitInfo()
        }
    }

    func selectExitNode(_ rawName: String) {
        selectedExitNode = rawName
        if rawName == SanVPNGroupNames.warpSelect {
            if mode == .vpnGateManual || mode == .vpnGateAutoRotate {
                mode = .directWarp
            }
        } else if mode == .directWarp {
            mode = .vpnGateManual
        }
        guard connectionState.isActive else { return }
        Task {
            SanVPNSystemProxyManager.switchPort(host: "127.0.0.1", to: mode.activeProxyPort)
            await putProxySelection(group: SanVPNGroupNames.landingSelect, target: rawName)
            await probeExitInfo()
        }
    }

    private func applyModeSelectionOnController() async {
        switch mode {
        case .directWarp:
            selectedExitNode = SanVPNGroupNames.warpSelect
            await putProxySelection(group: SanVPNGroupNames.landingSelect, target: SanVPNGroupNames.warpSelect)
        case .vpnGateManual:
            if selectedExitNode == SanVPNGroupNames.warpSelect,
               let firstRelay = nodes.first(where: { !$0.isDirectWarp }) {
                selectedExitNode = firstRelay.rawName
            }
            await putProxySelection(group: SanVPNGroupNames.landingSelect, target: selectedExitNode)
        case .vpnGateAutoRotate:
            // Traffic goes through listener :17891 -> VPNGate-Rotate load-balance group.
            break
        }
    }

    // MARK: - Sync & Reload

    func syncAndReload() async {
        guard !isSyncing else { return }
        statusMessage = nil
        _ = await syncConfig(reloadRunning: connectionState.isActive)
        if connectionState.isActive {
            await applyModeSelectionOnController()
            await refreshNodesFromController()
            await probeExitInfo()
        }
    }

    private func syncConfig(reloadRunning: Bool) async -> Bool {
        isSyncing = true
        defer { isSyncing = false }

        let enabledAccounts = accounts.filter { $0.enabled && hasSubUrl(for: $0.id) }
        guard !enabledAccounts.isEmpty else {
            statusMessage = "No active accounts with a subscription URL."
            return false
        }

        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }

        var subYAMLs: [(accountLabel: String, yaml: String)] = []
        var rawYAMLs: [String] = []
        var anyError: String?

        for account in enabledAccounts {
            guard let urlString = KeychainStore.shared.get(subUrlKey(for: account.id)),
                  let url = URL(string: urlString) else { continue }
            do {
                var req = URLRequest(url: url, timeoutInterval: 25)
                req.setValue(SanVPNCloudflareClient.fixedUserAgent, forHTTPHeaderField: "User-Agent")
                let (data, resp) = try await session.data(for: req)
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                guard (200...299).contains(code),
                      let yaml = String(data: data, encoding: .utf8),
                      yaml.contains("proxies:") else {
                    throw URLError(.badServerResponse)
                }
                subYAMLs.append((accountLabel: account.label, yaml: yaml))
                rawYAMLs.append(yaml)
                updateAccount(id: account.id) {
                    $0.lastSyncAt = Date()
                    $0.lastError = nil
                }
            } catch {
                let redacted = SanVPNRedactor.redact(error.localizedDescription, secrets: collectAllSecrets())
                anyError = redacted
                updateAccount(id: account.id) { $0.lastError = redacted }
            }
        }

        guard !subYAMLs.isEmpty else {
            statusMessage = anyError ?? "Failed to fetch subscription YAML from enabled accounts."
            return false
        }

        // Non-fatal VPN Gate CSV harvest directly from vpngate.net
        let existingEndpoints = SanVPNConfigCompiler.extractEndpoints(fromSubYAMLs: rawYAMLs)
        var harvested: [SanVPNGateServer] = []
        if let csvURL = URL(string: Self.vpnGateCSVURL) {
            var req = URLRequest(url: csvURL, timeoutInterval: 20)
            req.setValue(SanVPNCloudflareClient.fixedUserAgent, forHTTPHeaderField: "User-Agent")
            if let (data, resp) = try? await session.data(for: req),
               let code = (resp as? HTTPURLResponse)?.statusCode, (200...299).contains(code),
               let csv = String(data: data, encoding: .utf8) {
                harvested = SanVPNGateParser.parseCSV(csv, existingEndpoints: existingEndpoints, maxCount: 120)
            }
        }

        let compiled = SanVPNConfigCompiler.compile(
            accountSubYAMLs: subYAMLs,
            harvestedVPNGate: harvested,
            ipv6Enabled: ipv6Enabled,
            ports: ports
        )

        do {
            let fm = FileManager.default
            try fm.createDirectory(at: SanVPNMihomoInstaller.supportDirectory, withIntermediateDirectories: true)
            let tempURL = SanVPNMihomoInstaller.supportDirectory.appendingPathComponent("config.\(UUID().uuidString).tmp")
            try Data(compiled.yaml.utf8).write(to: tempURL, options: .atomic)
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: tempURL.path)
            if fm.fileExists(atPath: Self.configFileURL.path) {
                _ = try fm.replaceItemAt(Self.configFileURL, withItemAt: tempURL)
            } else {
                try fm.moveItem(at: tempURL, to: Self.configFileURL)
            }
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: Self.configFileURL.path)
        } catch {
            statusMessage = "Failed to write config.yaml: \(error.localizedDescription)"
            return false
        }

        // Rebuild node list preserving existing latency measurements.
        let existingDelays = Dictionary(uniqueKeysWithValues: nodes.map { ($0.rawName, $0.delayMs) })
        var rebuilt: [SanVPNProxyNode] = [SanVPNNodeLocalizer.localize(SanVPNGroupNames.warpSelect)]
        for rawName in compiled.vpnGateProxyNames {
            var localized = SanVPNNodeLocalizer.localize(rawName)
            localized.delayMs = existingDelays[rawName] ?? nil
            rebuilt.append(localized)
        }
        rebuilt[0].delayMs = existingDelays[SanVPNGroupNames.warpSelect] ?? nil
        nodes = rebuilt
        lastSyncAt = Date()

        if !nodes.contains(where: { $0.rawName == selectedExitNode }) {
            selectedExitNode = SanVPNGroupNames.warpSelect
        }

        if reloadRunning {
            let reloaded = await reloadControllerConfig()
            if !reloaded {
                stopMihomoProcessSync()
                try? startMihomoProcess()
                _ = await waitForControllerReady(timeoutSeconds: 8)
            }
        }
        return true
    }

    // MARK: - Mihomo Child Process

    private func startMihomoProcess() throws {
        stopMihomoProcessSync()

        let p = Process()
        p.executableURL = SanVPNMihomoInstaller.binaryURL
        p.arguments = ["-d", SanVPNMihomoInstaller.supportDirectory.path, "-f", Self.configFileURL.path]
        p.currentDirectoryURL = SanVPNMihomoInstaller.supportDirectory
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        p.terminationHandler = { proc in
            let status = proc.terminationStatus
            Task { @MainActor in
                appendAppLog("nb.log", "[SAN VPN] mihomo exited (\(status))")
                if self.process === proc {
                    self.process = nil
                    try? FileManager.default.removeItem(at: Self.pidFileURL)
                    if self.connectionState.isActive {
                        SanVPNSystemProxyManager.restoreIfNeeded()
                        self.connectionState = .error("Mihomo exited unexpectedly (\(status)).")
                        self.exitInfo = nil
                    }
                }
            }
        }
        try p.run()
        process = p
        try? String(p.processIdentifier).write(to: Self.pidFileURL, atomically: true, encoding: .utf8)
        appendAppLog("nb.log", "[SAN VPN] mihomo started (pid \(p.processIdentifier))")
    }

    private func stopMihomoProcessSync() {
        defer {
            process = nil
            try? FileManager.default.removeItem(at: Self.pidFileURL)
        }
        guard let p = process else { return }
        guard p.isRunning else { return }
        p.terminate()
        let deadline = Date().addingTimeInterval(1.0)
        while p.isRunning && Date() < deadline {
            usleep(50_000)
        }
        if p.isRunning {
            kill(p.processIdentifier, SIGKILL)
        }
    }

    // MARK: - Mihomo Controller API

    private func waitForControllerReady(timeoutSeconds: Int) async -> Bool {
        let url = URL(string: "http://127.0.0.1:\(ports.controllerPort)/version")!
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let deadline = Date().addingTimeInterval(TimeInterval(timeoutSeconds))
        while Date() < deadline {
            var req = URLRequest(url: url, timeoutInterval: 1.5)
            req.httpMethod = "GET"
            if let (_, resp) = try? await session.data(for: req),
               let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) {
                return true
            }
            try? await Task.sleep(for: .milliseconds(250))
        }
        return false
    }

    private func reloadControllerConfig() async -> Bool {
        guard let url = URL(string: "http://127.0.0.1:\(ports.controllerPort)/configs?force=true") else { return false }
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        var req = URLRequest(url: url, timeoutInterval: 10)
        req.httpMethod = "PUT"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["path": Self.configFileURL.path])
        guard let (_, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse else { return false }
        return (200...299).contains(http.statusCode)
    }

    private func putProxySelection(group: String, target: String) async {
        guard let encoded = group.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "http://127.0.0.1:\(ports.controllerPort)/proxies/\(encoded)") else { return }
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        var req = URLRequest(url: url, timeoutInterval: 5)
        req.httpMethod = "PUT"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["name": target])
        _ = try? await session.data(for: req)
    }

    private func refreshNodesFromController() async {
        guard let encoded = SanVPNGroupNames.landingSelect.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "http://127.0.0.1:\(ports.controllerPort)/proxies/\(encoded)") else { return }
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        guard let (data, resp) = try? await session.data(for: URLRequest(url: url, timeoutInterval: 5)),
              let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let all = json["all"] as? [String] else { return }

        let existingDelays = Dictionary(uniqueKeysWithValues: nodes.map { ($0.rawName, $0.delayMs) })
        nodes = all.map { raw in
            var node = SanVPNNodeLocalizer.localize(raw)
            node.delayMs = existingDelays[raw] ?? nil
            return node
        }
        if let current = json["now"] as? String, !current.isEmpty, mode != .vpnGateAutoRotate {
            selectedExitNode = current
        }
    }

    // MARK: - Latency Testing

    func testLatencies() async {
        guard !isTestingLatency else { return }
        guard connectionState.isActive else {
            let isID = Locale.current.language.languageCode?.identifier.lowercased() == "id"
            statusMessage = isID
                ? "Nyalakan VPN (ON) dulu untuk menguji latency via Mihomo."
                : "Turn VPN ON first to test latency via Mihomo."
            return
        }
        isTestingLatency = true
        defer { isTestingLatency = false }

        guard let encodedGroup = SanVPNGroupNames.landingSelect.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "http://127.0.0.1:\(ports.controllerPort)/group/\(encodedGroup)/delay?timeout=10000&url=\(SanVPNGroupNames.healthCheckURL)") else {
            return
        }

        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        do {
            let (data, resp) = try await session.data(for: URLRequest(url: url, timeoutInterval: 20))
            guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let map = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                statusMessage = "Latency check returned an unexpected response."
                return
            }

            var updated = nodes.map { node -> SanVPNProxyNode in
                var copy = node
                if let val = map[node.rawName] as? Int, val > 0 {
                    copy.delayMs = val
                } else if let val = map[node.rawName] as? Double, val > 0 {
                    copy.delayMs = Int(val)
                } else {
                    copy.delayMs = -1
                }
                return copy
            }

            // Sort fastest alive first, untested next, timeouts last.
            updated.sort { a, b in
                let rankA = latencySortRank(a.delayMs)
                let rankB = latencySortRank(b.delayMs)
                if rankA != rankB { return rankA < rankB }
                let delayA = a.delayMs ?? Int.max
                let delayB = b.delayMs ?? Int.max
                if delayA != delayB { return delayA < delayB }
                if a.isDirectWarp != b.isDirectWarp { return a.isDirectWarp }
                return a.localizedName.localizedCaseInsensitiveCompare(b.localizedName) == .orderedAscending
            }
            nodes = updated
        } catch {
            statusMessage = "Latency test failed: \(error.localizedDescription)"
        }
    }

    private func latencySortRank(_ delay: Int?) -> Int {
        guard let delay else { return 1 }
        return delay >= 0 ? 0 : 2
    }

    var displayedNodes: [SanVPNProxyNode] {
        if onlyAlive {
            return nodes.filter { node in
                guard let delay = node.delayMs else { return false }
                return delay >= 0
            }
        }
        return nodes
    }

    // MARK: - Exit IP Probe (through local proxy)

    func probeExitInfo() async {
        guard connectionState.isActive else { return }
        guard let url = URL(string: SanVPNGroupNames.traceURL) else { return }

        let config = URLSessionConfiguration.ephemeral
        let port = mode.activeProxyPort
        config.connectionProxyDictionary = [
            kCFNetworkProxiesHTTPEnable as String: 1,
            kCFNetworkProxiesHTTPProxy as String: "127.0.0.1",
            kCFNetworkProxiesHTTPPort as String: port,
            kCFNetworkProxiesHTTPSEnable as String: 1,
            kCFNetworkProxiesHTTPSProxy as String: "127.0.0.1",
            kCFNetworkProxiesHTTPSPort as String: port,
        ]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }

        do {
            let (data, resp) = try await session.data(for: URLRequest(url: url, timeoutInterval: 10))
            guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let text = String(data: data, encoding: .utf8),
                  let parsed = SanVPNTraceParser.parse(text) else {
                return
            }
            exitInfo = parsed
        } catch {
            // Leave previous info intact on transient probe error.
        }
    }

    // MARK: - Account CRUD & 1-Click Deploy

    func saveAccount(
        id: UUID?,
        label: String,
        mode: SanVPNAccountMode,
        accountId: String,
        workerName: String,
        apiToken: String,
        manualSubUrl: String,
        enabled: Bool
    ) {
        let targetId = id ?? UUID()
        let trimmedLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalLabel = trimmedLabel.isEmpty ? (mode == .cloudflareWorker ? workerName : "Manual Sub") : trimmedLabel

        if let idx = accounts.firstIndex(where: { $0.id == targetId }) {
            accounts[idx].label = finalLabel
            accounts[idx].mode = mode
            accounts[idx].accountId = accountId.trimmingCharacters(in: .whitespacesAndNewlines)
            accounts[idx].workerName = workerName.trimmingCharacters(in: .whitespacesAndNewlines)
            accounts[idx].enabled = enabled
            if mode == .manualSub && !manualSubUrl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                accounts[idx].initialized = true
            }
        } else {
            let newAccount = SanVPNAccount(
                id: targetId,
                label: finalLabel,
                mode: mode,
                accountId: accountId.trimmingCharacters(in: .whitespacesAndNewlines),
                workerName: workerName.trimmingCharacters(in: .whitespacesAndNewlines),
                enabled: enabled,
                initialized: mode == .manualSub && !manualSubUrl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            )
            accounts.append(newAccount)
        }

        let trimmedToken = apiToken.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedToken.isEmpty {
            KeychainStore.shared.set(apiTokenKey(for: targetId), value: trimmedToken)
        }
        let trimmedSub = manualSubUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedSub.isEmpty {
            KeychainStore.shared.set(subUrlKey(for: targetId), value: trimmedSub)
        }
        persistAccounts()
    }

    func toggleAccountEnabled(id: UUID) {
        guard let idx = accounts.firstIndex(where: { $0.id == id }) else { return }
        accounts[idx].enabled.toggle()
        persistAccounts()
    }

    func deleteAccount(id: UUID) {
        accounts.removeAll { $0.id == id }
        KeychainStore.shared.remove(apiTokenKey(for: id))
        KeychainStore.shared.remove(adminPasswordKey(for: id))
        KeychainStore.shared.remove(subUrlKey(for: id))
        persistAccounts()
    }

    func deployAndInitialize(accountId id: UUID) async {
        guard let account = accounts.first(where: { $0.id == id }),
              account.mode == .cloudflareWorker else { return }

        guard let token = KeychainStore.shared.get(apiTokenKey(for: id)), !token.isEmpty else {
            updateAccount(id: id) { $0.lastError = "Missing Cloudflare API Token in Keychain." }
            return
        }

        statusMessage = "Deploying \(account.workerName)…"
        let existingPassword = KeychainStore.shared.get(adminPasswordKey(for: id))

        do {
            let result = try await SanVPNCloudflareClient.deployAndInitialize(
                accountId: account.accountId,
                workerName: account.workerName,
                apiToken: token,
                existingAdminPassword: existingPassword,
                existingKVNamespaceId: account.kvNamespaceId
            )
            KeychainStore.shared.set(adminPasswordKey(for: id), value: result.adminPassword)
            KeychainStore.shared.set(subUrlKey(for: id), value: result.subUrl)
            updateAccount(id: id) {
                $0.kvNamespaceId = result.kvNamespaceId
                $0.workerUrl = result.workerUrl
                $0.initialized = true
                $0.lastDeployAt = Date()
                $0.lastError = nil
            }
            statusMessage = "Deployed & initialized \(account.workerName)."
        } catch {
            let msg = SanVPNRedactor.redact(error.localizedDescription, secrets: collectAllSecrets())
            updateAccount(id: id) { $0.lastError = msg }
            statusMessage = msg
        }
    }

    private func updateAccount(id: UUID, mutate: (inout SanVPNAccount) -> Void) {
        guard let idx = accounts.firstIndex(where: { $0.id == id }) else { return }
        mutate(&accounts[idx])
        persistAccounts()
    }

    private func persistAccounts() {
        let fm = FileManager.default
        try? fm.createDirectory(at: SanVPNMihomoInstaller.supportDirectory, withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(accounts) else { return }
        try? data.write(to: Self.accountsFileURL, options: .atomic)
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: Self.accountsFileURL.path)
    }

    private static func loadAccounts() -> [SanVPNAccount] {
        guard let data = try? Data(contentsOf: accountsFileURL),
              let decoded = try? JSONDecoder().decode([SanVPNAccount].self, from: data) else {
            return []
        }
        return decoded
    }
}
#endif
