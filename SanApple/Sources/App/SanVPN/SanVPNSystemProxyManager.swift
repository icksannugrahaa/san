#if !APPSTORE
import Foundation

enum SanVPNSystemProxyManager {
    private static let networksetupPath = "/usr/sbin/networksetup"

    static var snapshotURL: URL {
        SanVPNMihomoInstaller.supportDirectory.appendingPathComponent("proxy-snapshot.json")
    }

    static var hasPendingSnapshot: Bool {
        FileManager.default.fileExists(atPath: snapshotURL.path)
    }

    /// Snapshots all active network services (if no snapshot exists yet) and sets Web, Secure Web,
    /// and SOCKS proxies to loopback `host:port`.
    static func enable(host: String = "127.0.0.1", port: Int) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: SanVPNMihomoInstaller.supportDirectory, withIntermediateDirectories: true)

        let snapshots: [SanVPNProxySnapshot]
        if let existing = loadSnapshot() {
            snapshots = existing
        } else {
            snapshots = captureSnapshots()
            try saveSnapshot(snapshots)
        }

        for snap in snapshots {
            for args in SanVPNSystemProxyLogic.enableArguments(service: snap.serviceName, host: host, port: port) {
                _ = runNetworksetup(args)
            }
        }
    }

    /// Switches the active proxy port on the snapshotted services while preserving the original snapshot.
    static func switchPort(host: String = "127.0.0.1", to port: Int) {
        guard let snapshots = loadSnapshot() else { return }
        for snap in snapshots {
            for args in SanVPNSystemProxyLogic.enableArguments(service: snap.serviceName, host: host, port: port) {
                _ = runNetworksetup(args)
            }
        }
    }

    /// Restores every network service to its pre-VPN proxy configuration and removes the snapshot file.
    static func restoreIfNeeded() {
        guard let snapshots = loadSnapshot() else { return }
        for snap in snapshots {
            for args in SanVPNSystemProxyLogic.restoreArguments(from: snap) {
                _ = runNetworksetup(args)
            }
        }
        try? FileManager.default.removeItem(at: snapshotURL)
    }

    private static func captureSnapshots() -> [SanVPNProxySnapshot] {
        guard let listOutput = runNetworksetup(["-listallnetworkservices"]) else { return [] }
        let services = SanVPNSystemProxyLogic.parseNetworkServices(listOutput)
        var snapshots: [SanVPNProxySnapshot] = []
        for service in services {
            let web = SanVPNSystemProxyLogic.parseProxyState(runNetworksetup(["-getwebproxy", service]) ?? "")
            let secureWeb = SanVPNSystemProxyLogic.parseProxyState(runNetworksetup(["-getsecurewebproxy", service]) ?? "")
            let socks = SanVPNSystemProxyLogic.parseProxyState(runNetworksetup(["-getsocksfirewallproxy", service]) ?? "")
            snapshots.append(
                SanVPNProxySnapshot(
                    serviceName: service,
                    webEnabled: web.enabled,
                    webServer: web.server,
                    webPort: web.port,
                    secureWebEnabled: secureWeb.enabled,
                    secureWebServer: secureWeb.server,
                    secureWebPort: secureWeb.port,
                    socksEnabled: socks.enabled,
                    socksServer: socks.server,
                    socksPort: socks.port
                )
            )
        }
        return snapshots
    }

    private static func saveSnapshot(_ snapshots: [SanVPNProxySnapshot]) throws {
        let data = try JSONEncoder().encode(snapshots)
        try data.write(to: snapshotURL, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: snapshotURL.path)
    }

    private static func loadSnapshot() -> [SanVPNProxySnapshot]? {
        guard let data = try? Data(contentsOf: snapshotURL),
              let decoded = try? JSONDecoder().decode([SanVPNProxySnapshot].self, from: data) else {
            return nil
        }
        return decoded
    }

    @discardableResult
    private static func runNetworksetup(_ arguments: [String]) -> String? {
        let pipe = Pipe()
        let p = Process()
        p.executableURL = URL(fileURLWithPath: networksetupPath)
        p.arguments = arguments
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do {
            try p.run()
            p.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            guard p.terminationStatus == 0 else { return nil }
            return String(data: data, encoding: .utf8)
        } catch {
            return nil
        }
    }
}
#endif
