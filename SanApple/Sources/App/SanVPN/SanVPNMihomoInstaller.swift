#if !APPSTORE
import Foundation

enum SanVPNMihomoError: LocalizedError, Sendable {
    case redirectMissing
    case invalidTag(String)
    case downloadFailed(Int)
    case decompressionFailed(String)
    case verificationFailed(String)
    case versionTooOld(found: String, required: String)

    var errorDescription: String? {
        switch self {
        case .redirectMissing:
            return "Could not resolve the latest Mihomo release tag from GitHub."
        case .invalidTag(let raw):
            return "Unexpected Mihomo release tag: \(raw)"
        case .downloadFailed(let code):
            return "Failed to download Mihomo binary (HTTP \(code))."
        case .decompressionFailed(let msg):
            return "Failed to decompress Mihomo binary: \(msg)"
        case .verificationFailed(let msg):
            return "Mihomo verification failed: \(msg)"
        case .versionTooOld(let found, let required):
            return "Mihomo version \(found) is older than minimum required \(required)."
        }
    }
}

/// Captures redirect Location without following it, avoiding api.github.com rate limits.
private final class NoRedirectDelegate: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

enum SanVPNMihomoInstaller {
    static let minimumVersion = "1.19.33"

    static var supportDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("id.my.sandroid.san/vpn", isDirectory: true)
    }

    static var binaryURL: URL {
        supportDirectory.appendingPathComponent("mihomo")
    }

    static func assetName(forTag tag: String) -> String {
        #if arch(arm64)
        return "mihomo-darwin-arm64-\(tag).gz"
        #else
        return "mihomo-darwin-amd64-compatible-\(tag).gz"
        #endif
    }

    static func isInstalledAndValid() -> Bool {
        let path = binaryURL.path
        guard FileManager.default.isExecutableFile(atPath: path) else { return false }
        guard let output = runVersionCheck(at: binaryURL),
              let version = extractSemver(from: output) else {
            return false
        }
        return compareSemver(version, isAtLeast: minimumVersion)
    }

    static func installedVersion() -> String? {
        guard FileManager.default.isExecutableFile(atPath: binaryURL.path),
              let output = runVersionCheck(at: binaryURL) else {
            return nil
        }
        return extractSemver(from: output)
    }

    /// Resolves latest tag via redirect, downloads `.gz`, decompresses atomically, chmods 0755, and verifies `mihomo -v`.
    static func installLatest() async throws -> String {
        let fm = FileManager.default
        try fm.createDirectory(at: supportDirectory, withIntermediateDirectories: true)

        let tag = try await resolveLatestTag()
        let asset = assetName(forTag: tag)
        guard let downloadURL = URL(string: "https://github.com/MetaCubeX/mihomo/releases/download/\(tag)/\(asset)") else {
            throw SanVPNMihomoError.invalidTag(tag)
        }

        let session = URLSession(configuration: .ephemeral)
        var req = URLRequest(url: downloadURL, timeoutInterval: 120)
        req.setValue("SAN-VPN/1.0", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: req)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(code), !data.isEmpty else {
            throw SanVPNMihomoError.downloadFailed(code)
        }

        let tempGZ = supportDirectory.appendingPathComponent("mihomo.\(UUID().uuidString).gz")
        let tempBin = supportDirectory.appendingPathComponent("mihomo.\(UUID().uuidString).tmp")
        defer {
            try? fm.removeItem(at: tempGZ)
            try? fm.removeItem(at: tempBin)
        }

        try data.write(to: tempGZ, options: .atomic)
        try decompressGzip(from: tempGZ, to: tempBin)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tempBin.path)

        guard let versionOutput = runVersionCheck(at: tempBin),
              let version = extractSemver(from: versionOutput) else {
            throw SanVPNMihomoError.verificationFailed("Could not execute mihomo -v")
        }
        guard compareSemver(version, isAtLeast: minimumVersion) else {
            throw SanVPNMihomoError.versionTooOld(found: version, required: minimumVersion)
        }

        if fm.fileExists(atPath: binaryURL.path) {
            _ = try fm.replaceItemAt(binaryURL, withItemAt: tempBin)
        } else {
            try fm.moveItem(at: tempBin, to: binaryURL)
        }
        try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: binaryURL.path)
        return version
    }

    static func resolveLatestTag() async throws -> String {
        guard let url = URL(string: "https://github.com/MetaCubeX/mihomo/releases/latest") else {
            throw SanVPNMihomoError.redirectMissing
        }
        let delegate = NoRedirectDelegate()
        let session = URLSession(configuration: .ephemeral, delegate: delegate, delegateQueue: nil)
        defer { session.invalidateAndCancel() }

        var req = URLRequest(url: url, timeoutInterval: 20)
        req.httpMethod = "HEAD"
        req.setValue("SAN-VPN/1.0", forHTTPHeaderField: "User-Agent")
        let (_, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse,
              let location = http.value(forHTTPHeaderField: "Location") else {
            throw SanVPNMihomoError.redirectMissing
        }

        let marker = "/releases/tag/"
        guard let range = location.range(of: marker) else {
            throw SanVPNMihomoError.invalidTag(location)
        }
        let rawTail = String(location[range.upperBound...])
        let beforeQuery = rawTail.split(separator: "?", maxSplits: 1).first.map(String.init) ?? ""
        let beforeHash = beforeQuery.split(separator: "#", maxSplits: 1).first.map(String.init) ?? ""
        let tag = beforeHash.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !tag.isEmpty, tag.hasPrefix("v") else {
            throw SanVPNMihomoError.invalidTag(tag)
        }
        return tag
    }

    private static func decompressGzip(from src: URL, to dst: URL) throws {
        FileManager.default.createFile(atPath: dst.path, contents: nil)
        let outHandle = try FileHandle(forWritingTo: dst)
        defer { try? outHandle.close() }

        let errPipe = Pipe()
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/gzip")
        p.arguments = ["-dc", src.path]
        p.standardOutput = outHandle
        p.standardError = errPipe
        try p.run()
        p.waitUntilExit()
        if p.terminationStatus != 0 {
            let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            let errText = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "gzip exit \(p.terminationStatus)"
            throw SanVPNMihomoError.decompressionFailed(errText)
        }
    }

    private static func runVersionCheck(at binary: URL) -> String? {
        let pipe = Pipe()
        let p = Process()
        p.executableURL = binary
        p.arguments = ["-v"]
        p.standardOutput = pipe
        p.standardError = pipe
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

    static func extractSemver(from output: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: #"v?(\d+\.\d+\.\d+)"#),
              let match = regex.firstMatch(in: output, range: NSRange(output.startIndex..., in: output)),
              let range = Range(match.range(at: 1), in: output) else {
            return nil
        }
        return String(output[range])
    }

    static func compareSemver(_ lhs: String, isAtLeast rhs: String) -> Bool {
        let a = lhs.split(separator: ".").compactMap { Int($0) }
        let b = rhs.split(separator: ".").compactMap { Int($0) }
        guard a.count >= 3, b.count >= 3 else { return false }
        for i in 0..<3 {
            if a[i] != b[i] { return a[i] > b[i] }
        }
        return true
    }
}
#endif
