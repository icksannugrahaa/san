import Foundation

// MARK: - Connection Modes

enum SanVPNMode: String, Codable, CaseIterable, Sendable, Identifiable {
    case directWarp
    case vpnGateManual
    case vpnGateAutoRotate

    var id: String { rawValue }

    var usesVPNGate: Bool {
        self != .directWarp
    }

    var activeProxyPort: Int {
        switch self {
        case .directWarp, .vpnGateManual:
            return SanVPNPorts.default.manualMixedPort
        case .vpnGateAutoRotate:
            return SanVPNPorts.default.rotateMixedPort
        }
    }
}

enum SanVPNAccountMode: String, Codable, CaseIterable, Sendable, Identifiable {
    case cloudflareWorker
    case manualSub

    var id: String { rawValue }
}

// MARK: - Account Metadata (Non-Secret Only; secrets live in OS Keychain)

struct SanVPNAccount: Identifiable, Codable, Equatable, Sendable {
    var id: UUID
    var label: String
    var mode: SanVPNAccountMode
    var accountId: String
    var workerName: String
    var kvNamespaceId: String
    var workerUrl: String
    var enabled: Bool
    var initialized: Bool
    var lastDeployAt: Date?
    var lastSyncAt: Date?
    var lastError: String?

    init(
        id: UUID = UUID(),
        label: String,
        mode: SanVPNAccountMode = .cloudflareWorker,
        accountId: String = "",
        workerName: String = "san-warp",
        kvNamespaceId: String = "",
        workerUrl: String = "",
        enabled: Bool = true,
        initialized: Bool = false,
        lastDeployAt: Date? = nil,
        lastSyncAt: Date? = nil,
        lastError: String? = nil
    ) {
        self.id = id
        self.label = label
        self.mode = mode
        self.accountId = accountId
        self.workerName = workerName
        self.kvNamespaceId = kvNamespaceId
        self.workerUrl = workerUrl
        self.enabled = enabled
        self.initialized = initialized
        self.lastDeployAt = lastDeployAt
        self.lastSyncAt = lastSyncAt
        self.lastError = lastError
    }
}

// MARK: - Runtime State

enum SanVPNConnectionState: Equatable, Sendable {
    case off
    case installingEngine
    case starting
    case connected
    case stopping
    case error(String)

    var isActive: Bool {
        if case .connected = self { return true }
        return false
    }

    var isBusy: Bool {
        switch self {
        case .installingEngine, .starting, .stopping:
            return true
        case .off, .connected, .error:
            return false
        }
    }
}

struct SanVPNExitInfo: Equatable, Sendable {
    var ip: String
    var countryCode: String
    var colo: String
    var warpStatus: String
}

struct SanVPNProxyNode: Identifiable, Equatable, Sendable {
    var id: String { rawName }
    var rawName: String
    var localizedName: String
    var flag: String
    var countryCode: String?
    var isDirectWarp: Bool
    var isResidential: Bool?
    /// `nil` = untested, `-1` = timeout/error, `>= 0` = latency in ms.
    var delayMs: Int?
}

struct SanVPNPorts: Equatable, Sendable {
    var controllerPort: Int
    var manualMixedPort: Int
    var rotateMixedPort: Int
    var warpHttpPort: Int

    static let `default` = SanVPNPorts(
        controllerPort: 19091,
        manualMixedPort: 17890,
        rotateMixedPort: 17891,
        warpHttpPort: 17892
    )
}

// MARK: - VPN Gate Harvested Server

struct SanVPNGateServer: Equatable, Sendable {
    var hostname: String
    var ip: String
    var port: Int
    var score: Int
    var speed: Int
    var countryLong: String
    var countryShort: String
    var isResidential: Bool
    var ca: String
    var cert: String
    var key: String
    var cipher: String?
    var auth: String?

    var endpointKey: String { "\(ip):\(port)" }
}

// MARK: - macOS System Proxy Snapshot

struct SanVPNProxySnapshot: Codable, Equatable, Sendable {
    var serviceName: String
    var webEnabled: Bool
    var webServer: String
    var webPort: Int
    var secureWebEnabled: Bool
    var secureWebServer: String
    var secureWebPort: Int
    var socksEnabled: Bool
    var socksServer: String
    var socksPort: Int
}

// MARK: - Mihomo Group Constants

enum SanVPNGroupNames {
    static let warpAuto = "⚡ 自动选择"
    static let warpSelect = "🚀 节点选择"
    static let landingSelect = "🏠 落地选择"
    static let vpnGateRotate = "VPNGate-Rotate"
    static let healthCheckURL = "https://www.gstatic.com/generate_204"
    static let traceURL = "https://www.cloudflare.com/cdn-cgi/trace"
}
