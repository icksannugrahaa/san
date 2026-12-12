import SwiftUI
import CoreGraphics

// Hex color helpers shared by the Mac app and the iPhone app.

// MARK: - Fast zero-allocation hex parsing & CGColor cache

@inline(__always)
private func parseHexRGB(_ hex: String) -> (Double, Double, Double)? {
    var val: UInt64 = 0
    var digits = 0
    for b in hex.utf8 {
        if b == 0x23 { continue } // '#'
        let d: UInt64
        if b >= 0x30 && b <= 0x39 {
            d = UInt64(b - 0x30)
        } else if b >= 0x41 && b <= 0x46 {
            d = UInt64(b - 0x41 + 10)
        } else if b >= 0x61 && b <= 0x66 {
            d = UInt64(b - 0x61 + 10)
        } else {
            return nil
        }
        val = (val << 4) | d
        digits += 1
    }
    guard digits > 0 else { return nil }
    let r = Double((val >> 16) & 0xFF) / 255.0
    let g = Double((val >> 8)  & 0xFF) / 255.0
    let b = Double( val        & 0xFF) / 255.0
    return (r, g, b)
}

private final class CGColorHexCache: @unchecked Sendable {
    static let shared = CGColorHexCache()
    private let lock = NSLock()
    private var cache: [String: CGColor] = [:]

    func color(for hex: String) -> CGColor? {
        lock.lock()
        if let hit = cache[hex] {
            lock.unlock()
            return hit
        }
        lock.unlock()
        guard let (r, g, b) = parseHexRGB(hex) else { return nil }
        let c = CGColor(red: CGFloat(r), green: CGFloat(g), blue: CGFloat(b), alpha: 1)
        lock.lock()
        if cache.count < 512 { cache[hex] = c }
        lock.unlock()
        return c
    }
}

// MARK: - Color from hex string

extension Color {
    init(hex: String) {
        if let (r, g, b) = parseHexRGB(hex) {
            self.init(red: r, green: g, blue: b)
        } else {
            self.init(red: 0, green: 0, blue: 0)
        }
    }
}

// MARK: - CGColor from hex string

func cgColorFromHex(_ hex: String) -> CGColor? {
    CGColorHexCache.shared.color(for: hex)
}

extension CGColor {
    static func from(_ hex: String) -> CGColor {
        cgColorFromHex(hex) ?? CGColor(gray: 0.5, alpha: 1)
    }
}

#if !os(macOS)
// CGColor.white / .black / .clear only exist on macOS; BotEngine uses them.
extension CGColor {
    static var white: CGColor { CGColor(gray: 1, alpha: 1) }
    static var black: CGColor { CGColor(gray: 0, alpha: 1) }
    static var clear: CGColor { CGColor(gray: 0, alpha: 0) }
}
#endif
