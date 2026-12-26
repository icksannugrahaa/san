#if !APPSTORE
import Foundation
import AppKit
import Darwin

private final class StderrBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var storage = ""

    func append(_ chunk: String) {
        lock.withLock {
            storage.append(chunk)
            if storage.count > 4096 {
                storage = String(storage.suffix(4096))
            }
        }
    }

    func lastNonEmptyLine() -> String? {
        lock.withLock {
            storage
                .split(whereSeparator: \.isNewline)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .last { !$0.isEmpty }
        }
    }
}

private enum SanDriveMountError: Error, LocalizedError {
    case obscureFailed(String)

    var errorDescription: String? {
        switch self {
        case .obscureFailed(let message):
            return message
        }
    }
}

/// Manages an `rclone nfsmount` child process so SanDrive is accessible directly in macOS Finder
/// without requiring FUSE-T or macFUSE, and without writing plaintext credentials to disk.
@MainActor
final class SanDriveMountManager: ObservableObject {
    static let shared = SanDriveMountManager()

    enum MountState: Equatable {
        case unmounted
        case mounting
        case mounted
        case unmounting
    }

    @Published private(set) var state: MountState = .unmounted
    @Published private(set) var lastError: String? = nil
    @Published private(set) var rclonePath: String? = nil
    @Published private(set) var activeMountPath: String? = nil

    private var process: Process?
    private var isShuttingDown = false

    init() {
        rclonePath = Self.locateRclone()
        let configuredPath = SanDriveStore.shared.mountPath
        if Self.isMountPoint(configuredPath) {
            state = .mounted
            activeMountPath = configuredPath
        }
    }

    nonisolated static func locateRclone() -> String? {
        let candidates = ["/opt/homebrew/bin/rclone", "/usr/local/bin/rclone"]
        let fm = FileManager.default
        for path in candidates where fm.isExecutableFile(atPath: path) {
            return path
        }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/which")
        proc.arguments = ["rclone"]
        let out = Pipe()
        proc.standardOutput = out
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
            proc.waitUntilExit()
            guard proc.terminationStatus == 0 else { return nil }
            let data = out.fileHandleForReading.readDataToEndOfFile()
            let found = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return (!found.isEmpty && fm.isExecutableFile(atPath: found)) ? found : nil
        } catch {
            return nil
        }
    }

    nonisolated static func isMountPoint(_ path: String) -> Bool {
        var st = statfs()
        guard statfs(path, &st) == 0 else { return false }
        let mntOn = withUnsafePointer(to: &st.f_mntonname) { ptr in
            ptr.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) {
                String(cString: $0)
            }
        }
        let mounted = URL(fileURLWithPath: mntOn).standardizedFileURL.path
        let target = URL(fileURLWithPath: path).standardizedFileURL.path
        return mounted == target
    }

    nonisolated private static func obscureToken(rclonePath: String, token: String) throws -> String {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: rclonePath)
        proc.arguments = ["obscure", "-"]
        let inPipe = Pipe()
        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardInput = inPipe
        proc.standardOutput = outPipe
        proc.standardError = errPipe
        try proc.run()
        if let data = token.data(using: .utf8) {
            try inPipe.fileHandleForWriting.write(contentsOf: data)
        }
        try inPipe.fileHandleForWriting.close()
        proc.waitUntilExit()
        let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
        let obscured = String(data: outData, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard proc.terminationStatus == 0, !obscured.isEmpty else {
            let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            let errText = String(data: errData, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            throw SanDriveMountError.obscureFailed(
                errText.isEmpty ? "Failed to obscure token with rclone." : errText
            )
        }
        return obscured
    }

    nonisolated private static func runHelper(_ executable: String, _ arguments: [String]) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = arguments
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        try? proc.run()
        proc.waitUntilExit()
    }

    func mount() {
        let store = SanDriveStore.shared
        let targetPath = store.mountPath

        if Self.isMountPoint(targetPath) {
            state = .mounted
            activeMountPath = targetPath
            lastError = nil
            return
        }
        guard state == .unmounted else { return }

        let resolvedRclone = rclonePath ?? Self.locateRclone()
        rclonePath = resolvedRclone
        guard let rclone = resolvedRclone else {
            lastError = "rclone not found. Install with: brew install rclone"
            return
        }

        let user = store.webdavUser.trimmingCharacters(in: .whitespacesAndNewlines)
        let token = store.currentToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard store.isConfigured, !user.isEmpty, !token.isEmpty else {
            lastError = "Connect SanDrive and enter your WebDAV User first."
            return
        }

        let fm = FileManager.default
        do {
            try fm.createDirectory(atPath: targetPath, withIntermediateDirectories: true)
            let contents = try fm.contentsOfDirectory(atPath: targetPath)
            if !contents.isEmpty {
                lastError = "Mount folder must be empty: \(targetPath)"
                return
            }
        } catch {
            lastError = "Cannot prepare mount folder: \(error.localizedDescription)"
            return
        }

        let webdavURL = store.webdavURLString
        let remoteSubpath = store.rootPrefix.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let remoteSpec = "sandrive:\(remoteSubpath)"

        state = .mounting
        lastError = nil
        isShuttingDown = false

        Task {
            let obscured: String
            do {
                obscured = try await Task.detached(priority: .userInitiated) {
                    try Self.obscureToken(rclonePath: rclone, token: token)
                }.value
            } catch {
                self.state = .unmounted
                self.lastError = error.localizedDescription
                return
            }

            guard !self.isShuttingDown else {
                self.state = .unmounted
                return
            }

            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: rclone)
            proc.arguments = [
                "nfsmount",
                remoteSpec,
                targetPath,
                "--vfs-cache-mode", "writes",
                "--vfs-cache-max-size", "256M",
                "--vfs-cache-max-age", "5m",
                "--dir-cache-time", "30s",
                "--volname", "SanDrive",
            ]
            var env = ProcessInfo.processInfo.environment
            env["RCLONE_CONFIG"] = "/dev/null"
            env["RCLONE_CONFIG_SANDRIVE_TYPE"] = "webdav"
            env["RCLONE_CONFIG_SANDRIVE_URL"] = webdavURL
            env["RCLONE_CONFIG_SANDRIVE_VENDOR"] = "other"
            env["RCLONE_CONFIG_SANDRIVE_USER"] = user
            env["RCLONE_CONFIG_SANDRIVE_PASS"] = obscured
            proc.environment = env

            let stderrPipe = Pipe()
            let stderrBuffer = StderrBuffer()
            proc.standardOutput = FileHandle.nullDevice
            proc.standardError = stderrPipe
            stderrPipe.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                guard !data.isEmpty, let text = String(data: data, encoding: .utf8) else { return }
                stderrBuffer.append(text)
            }

            proc.terminationHandler = { [weak self] terminated in
                stderrPipe.fileHandleForReading.readabilityHandler = nil
                let exitCode = terminated.terminationStatus
                let lastLine = stderrBuffer.lastNonEmptyLine()
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    let wasShuttingDown = self.isShuttingDown
                    let wasMountingOrMounted = self.state == .mounted || self.state == .mounting
                    if self.process === terminated {
                        self.process = nil
                    }
                    self.activeMountPath = nil
                    self.state = .unmounted
                    if !wasShuttingDown && wasMountingOrMounted && exitCode != 0 {
                        self.lastError = lastLine ?? "rclone nfsmount exited with code \(exitCode)."
                    }
                }
            }

            do {
                try proc.run()
                self.process = proc
            } catch {
                stderrPipe.fileHandleForReading.readabilityHandler = nil
                self.state = .unmounted
                self.lastError = "Failed to start rclone: \(error.localizedDescription)"
                return
            }

            // Poll until the NFS mount point appears (up to 8 seconds).
            for _ in 0..<32 {
                if self.isShuttingDown { return }
                if !proc.isRunning {
                    self.process = nil
                    self.state = .unmounted
                    self.activeMountPath = nil
                    self.lastError = stderrBuffer.lastNonEmptyLine() ?? "rclone nfsmount exited before mounting."
                    return
                }
                if Self.isMountPoint(targetPath) {
                    self.state = .mounted
                    self.activeMountPath = targetPath
                    self.lastError = nil
                    return
                }
                try? await Task.sleep(nanoseconds: 250_000_000)
            }

            if self.state == .mounting {
                self.isShuttingDown = true
                if proc.isRunning {
                    proc.terminate()
                }
                self.process = nil
                self.state = .unmounted
                self.activeMountPath = nil
                self.lastError = stderrBuffer.lastNonEmptyLine() ?? "Timed out waiting for SanDrive mount."
            }
        }
    }

    func unmount() {
        let targetPath = activeMountPath ?? SanDriveStore.shared.mountPath
        let proc = process
        state = .unmounting
        isShuttingDown = true
        lastError = nil

        Task {
            await Task.detached(priority: .userInitiated) {
                if let proc, proc.isRunning {
                    proc.terminate()
                    let deadline = Date().addingTimeInterval(2.0)
                    while proc.isRunning && Date() < deadline {
                        try? await Task.sleep(nanoseconds: 50_000_000)
                    }
                }
                if Self.isMountPoint(targetPath) {
                    Self.runHelper("/sbin/umount", ["-f", targetPath])
                }
                if Self.isMountPoint(targetPath) {
                    Self.runHelper("/usr/sbin/diskutil", ["unmount", "force", targetPath])
                }
            }.value
            self.process = nil
            self.activeMountPath = nil
            self.state = .unmounted
            self.isShuttingDown = false
        }
    }

    func shutdownNow() {
        let targetPath = activeMountPath ?? SanDriveStore.shared.mountPath
        isShuttingDown = true
        if let proc = process, proc.isRunning {
            proc.terminate()
            let deadline = Date().addingTimeInterval(1.0)
            while proc.isRunning && Date() < deadline {
                Thread.sleep(forTimeInterval: 0.05)
            }
        }
        if Self.isMountPoint(targetPath) {
            Self.runHelper("/sbin/umount", ["-f", targetPath])
        }
        if Self.isMountPoint(targetPath) {
            Self.runHelper("/usr/sbin/diskutil", ["unmount", "force", targetPath])
        }
        process = nil
        activeMountPath = nil
        state = .unmounted
    }

    func openInFinder() {
        let path = activeMountPath ?? SanDriveStore.shared.mountPath
        NSWorkspace.shared.open(URL(fileURLWithPath: path))
    }

    func autoMountIfNeeded() {
        let store = SanDriveStore.shared
        guard store.autoMount, store.canMountInFinder, state == .unmounted else { return }
        mount()
    }
}
#endif
