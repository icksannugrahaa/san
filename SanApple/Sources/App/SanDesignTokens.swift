import SwiftUI

/// SAN Unified Obsidian Slate + Emerald Design System Tokens (macOS).
/// Mirrors Android's `Tokens.DARK` and the approved SAN UI Redesign prototype.
enum SanTokens {
    // Core Obsidian Slate surfaces
    static let bg              = Color(hex: "#0B0E12")
    static let sidebar         = Color(hex: "#0E1319")
    static let surface         = Color(hex: "#12171E")
    static let surfaceElevated = Color(hex: "#1A212B")
    static let surfaceHover    = Color(hex: "#222B38")

    // Borders
    static let border          = Color(hex: "#273140")
    static let borderStrong    = Color(hex: "#364356")

    // High-contrast typography (7.1:1+ primary/secondary)
    static let textPrimary     = Color(hex: "#F1F5F9")
    static let textSecondary   = Color(hex: "#94A3B8")
    static let textMuted       = Color(hex: "#64748B")

    // Signature SAN Emerald Accent
    static let accent          = Color(hex: "#10B981")
    static let accentBright    = Color(hex: "#34D399")
    static let accentSoft      = Color(hex: "#10B981").opacity(0.16)
    static let accentBorder    = Color(hex: "#34D399").opacity(0.42)
    static let onAccent        = Color(hex: "#04130D")

    // Semantic accents
    static let info            = Color(hex: "#60A5FA")
    static let amber           = Color(hex: "#F59E0B")
    static let danger          = Color(hex: "#F87171")
}

/// Renders a standard SF Symbol using SAN's unified icon sizing and weight.
struct SanIconGlyph: View {
    let icon: String
    var size: CGFloat = 13
    var weight: Font.Weight = .semibold

    var body: some View {
        Image(systemName: icon)
            .font(.system(size: size, weight: weight))
    }
}
