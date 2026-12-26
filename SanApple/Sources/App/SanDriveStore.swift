import Foundation

/// Secret storage abstraction for SanDrive bearer tokens.
protocol SanDriveSecretStore: Sendable {
    func get(_ key: String) -> String?
    func set(_ key: String, _ value: String)
    func delete(_ key: String)
}

/// Stores the SanDrive token strictly inside the app's single-item macOS Keychain vault.
final class SanDriveKeychainStore: SanDriveSecretStore {
    func get(_ key: String) -> String? { Keychain.load(key: key) }
    func set(_ key: String, _ value: String) { Keychain.save(key: key, value: value) }
    func delete(_ key: String) { Keychain.delete(key: key) }
}

/// Manages SanDrive connection settings and uploads from the Mac app.
/// Non-secret settings (`baseURL`, `rootPrefix`) live in `UserDefaults`; the token stays in Keychain.
@MainActor
final class SanDriveStore: ObservableObject {
    static let shared = SanDriveStore()

    static let defaultBaseURL = "https://sandrive.sandroid.my.id"
    static let defaultRootPrefix = "/san"

    private static let baseURLKey = "san.sandrive.baseURL"
    private static let rootPrefixKey = "san.sandrive.rootPrefix"
    private static let webdavUserKey = "san.sandrive.webdavUser"
    private static let mountPathKey = "san.sandrive.mountPath"
    private static let autoMountKey = "san.sandrive.autoMount"
    private static let tokenKey = "sandrive.token"

    static var defaultMountPath: String {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("SanDrive").path
    }

    @Published private(set) var isConfigured: Bool = false
    @Published private(set) var activeUploadText: String? = nil
    @Published private(set) var activeUploadProgress: Double? = nil
    @Published private(set) var lastError: String? = nil
    @Published private(set) var lastUploadedPath: String? = nil

    private let secrets: SanDriveSecretStore
    private let defaults: UserDefaults

    init(
        secrets: SanDriveSecretStore = SanDriveKeychainStore(),
        defaults: UserDefaults = .standard
    ) {
        self.secrets = secrets
        self.defaults = defaults
        refreshConfiguredState()
    }

    var baseURLString: String {
        defaults.string(forKey: Self.baseURLKey) ?? Self.defaultBaseURL
    }

    var rootPrefix: String {
        SanDrivePath.normalize(defaults.string(forKey: Self.rootPrefixKey) ?? Self.defaultRootPrefix)
    }

    var currentToken: String {
        secrets.get(Self.tokenKey) ?? ""
    }

    var webdavUser: String {
        defaults.string(forKey: Self.webdavUserKey) ?? ""
    }

    var mountPath: String {
        let raw = defaults.string(forKey: Self.mountPathKey)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let effective = (raw?.isEmpty == false ? raw! : Self.defaultMountPath)
        return (effective as NSString).expandingTildeInPath
    }

    var autoMount: Bool {
        defaults.bool(forKey: Self.autoMountKey)
    }

    var webdavURLString: String {
        let base = baseURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmed = base.hasSuffix("/") ? String(base.dropLast()) : base
        return trimmed + "/dav"
    }

    var canMountInFinder: Bool {
        isConfigured && !webdavUser.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func setWebDAVUser(_ value: String) {
        defaults.set(value.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Self.webdavUserKey)
        objectWillChange.send()
    }

    func setMountPath(_ value: String) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            defaults.removeObject(forKey: Self.mountPathKey)
        } else {
            defaults.set(trimmed, forKey: Self.mountPathKey)
        }
        objectWillChange.send()
    }

    func setAutoMount(_ enabled: Bool) {
        defaults.set(enabled, forKey: Self.autoMountKey)
        objectWillChange.send()
    }

    func clearError() {
        lastError = nil
    }

    func connectAndVerify(
        baseURL: String,
        token: String,
        rootPrefix: String = SanDriveStore.defaultRootPrefix
    ) async -> SanDriveHealth? {
        let trimmedURL = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parsed = URL(string: trimmedURL),
              parsed.scheme == "https" || parsed.scheme == "http",
              !trimmedToken.isEmpty else {
            lastError = "Enter a valid SanDrive URL and bearer token."
            return nil
        }
        let client = SanDriveClient(
            config: SanDriveConfig(
                baseURL: parsed,
                token: trimmedToken,
                rootPrefix: rootPrefix
            )
        )
        do {
            let health = try await client.health()
            do {
                _ = try await client.list(path: SanDrivePath.normalize(rootPrefix))
            } catch SanDriveError.notFound {
                // 404 confirms authentication succeeded; the prefix directory just does not exist yet.
            }
            configure(baseURL: trimmedURL, token: trimmedToken, rootPrefix: rootPrefix)
            lastError = nil
            return health
        } catch {
            lastError = error.localizedDescription
            return nil
        }
    }

    func configure(baseURL: String, token: String, rootPrefix: String = SanDriveStore.defaultRootPrefix) {
        let trimmedURL = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parsed = URL(string: trimmedURL),
              parsed.scheme == "https" || parsed.scheme == "http",
              !trimmedToken.isEmpty else {
            lastError = "Enter a valid SanDrive URL and bearer token."
            return
        }
        defaults.set(trimmedURL, forKey: Self.baseURLKey)
        defaults.set(SanDrivePath.normalize(rootPrefix), forKey: Self.rootPrefixKey)
        secrets.set(Self.tokenKey, trimmedToken)
        lastError = nil
        refreshConfiguredState()
    }

    func disconnect() {
        #if !APPSTORE
        SanDriveMountManager.shared.shutdownNow()
        #endif
        secrets.delete(Self.tokenKey)
        activeUploadText = nil
        activeUploadProgress = nil
        lastError = nil
        refreshConfiguredState()
    }

    func makeClient() -> SanDriveClient? {
        guard let url = URL(string: baseURLString),
              url.scheme == "https" || url.scheme == "http",
              let token = secrets.get(Self.tokenKey)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !token.isEmpty else {
            return nil
        }
        let config = SanDriveConfig(
            baseURL: url,
            token: token,
            rootPrefix: rootPrefix
        )
        return SanDriveClient(config: config)
    }

    func checkHealth() async -> SanDriveHealth? {
        guard let client = makeClient() else {
            lastError = "SanDrive is not configured."
            return nil
        }
        do {
            let health = try await client.health()
            lastError = nil
            return health
        } catch {
            lastError = error.localizedDescription
            return nil
        }
    }

    func uploadShelfItem(_ item: FileShelfItem, subfolder: String = "shelf") {
        guard let client = makeClient() else {
            lastError = "SanDrive is not configured."
            return
        }
        let remoteDir = SanDrivePath.join(rootPrefix, subfolder)
        let remotePath = SanDrivePath.join(remoteDir, item.name)
        let fileURL = item.url
        let displayName = item.name

        activeUploadText = "Uploading \(displayName)"
        activeUploadProgress = 0
        lastError = nil

        Task {
            do {
                let node = try await client.uploadFile(
                    localURL: fileURL,
                    remotePath: remotePath,
                    onProgress: { [weak self] uploaded, total in
                        let fraction = total > 0 ? Double(uploaded) / Double(total) : 1.0
                        Task { @MainActor [weak self] in
                            self?.activeUploadProgress = min(max(fraction, 0), 1)
                        }
                    }
                )
                self.lastUploadedPath = node.path
                self.activeUploadText = "Uploaded \(displayName)"
                self.activeUploadProgress = 1
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                if self.activeUploadText == "Uploaded \(displayName)" {
                    self.activeUploadText = nil
                    self.activeUploadProgress = nil
                }
            } catch {
                self.lastError = error.localizedDescription
                self.activeUploadText = nil
                self.activeUploadProgress = nil
            }
        }
    }

    private func refreshConfiguredState() {
        let token = secrets.get(Self.tokenKey)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let validURL = URL(string: baseURLString).map { $0.scheme == "https" || $0.scheme == "http" } ?? false
        isConfigured = validURL && !token.isEmpty
    }
}
