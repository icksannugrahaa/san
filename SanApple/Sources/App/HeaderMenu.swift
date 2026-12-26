import SwiftUI
import AppKit

enum HeaderMenuSide: String, Codable, CaseIterable, Sendable {
    case left
    case right

    var shortLabel: String {
        switch self {
        case .left: "L"
        case .right: "R"
        }
    }

    var title: String {
        switch self {
        case .left: "Left Header"
        case .right: "Right Header"
        }
    }
}

enum HeaderMenuItem: String, CaseIterable, Identifiable, Codable, Sendable {
    case overview
    case prompt
    case systemMonitor
    case cleanStorage
    case clips
    case totp
    case tempMail
    case devTools
    case translate
    case passwords
    case vpn
    case phone
    case launch
    case claudePlan
    case upload
    case settings
    case sound
    case enlarge

    var id: String { rawValue }

    var defaultSide: HeaderMenuSide {
        switch self {
        case .overview, .prompt, .systemMonitor, .cleanStorage, .clips, .totp, .tempMail, .devTools, .translate, .launch:
            return .left
        case .passwords, .vpn, .phone, .claudePlan, .upload, .settings, .sound, .enlarge:
            return .right
        }
    }

    var title: String {
        switch self {
        case .overview: "Home"
        case .prompt: "Chat"
        case .systemMonitor: "System Monitor"
        case .cleanStorage: "Clean Storage"
        case .clips: "Copies"
        case .totp: "2FA / TOTP"
        case .tempMail: "Temp Mail"
        case .devTools: "Dev Tools"
        case .translate: "Translate"
        case .passwords: "Passwords"
        case .vpn: "SAN VPN"
        case .phone: "Android Phone"
        case .launch: "Launch Session"
        case .claudePlan: "Claude / Codex"
        case .upload: "Files & Shelf"
        case .settings: "Settings"
        case .sound: "Sound"
        case .enlarge: "Expand Island"
        }
    }

    var subtitle: String {
        switch self {
        case .overview: "Overview & pills"
        case .prompt: "Ask AI / chat"
        case .systemMonitor: "CPU, RAM & processes"
        case .cleanStorage: "Disk & dev sweeper"
        case .clips: "Recent & kept clipboard"
        case .totp: "Live 30s 2FA codes"
        case .tempMail: "Disposable inbox & OTP"
        case .devTools: "JSON, Timestamp & Color"
        case .translate: "Text into any language"
        case .passwords: "Generator & Keychain vault"
        case .vpn: "WARP & VPN Gate"
        case .phone: "Notifications & Screen mirror"
        case .launch: "New Claude Code session"
        case .claudePlan: "Usage plan pill"
        case .upload: "Shelf, paste, drag & upload"
        case .settings: "App preferences"
        case .sound: "Toggle audio effects"
        case .enlarge: "Toggle wide island"
        }
    }

    var icon: String {
        switch self {
        case .overview: "house.fill"
        case .prompt: "bubble.left.fill"
        case .systemMonitor: "chart.bar.xaxis"
        case .cleanStorage: "externaldrive"
        case .clips: "doc.on.clipboard"
        case .totp: "lock.shield"
        case .tempMail: "envelope.badge"
        case .devTools: "wrench.and.screwdriver"
        case .translate: "character.bubble"
        case .passwords: "key.fill"
        case .vpn: "network.badge.shield.half.filled"
        case .phone: "iphone"
        case .launch: "terminal"
        case .claudePlan: "sparkles"
        case .upload: "tray.and.arrow.down"
        case .settings: "gearshape"
        case .sound: "speaker.wave.2"
        case .enlarge: "arrow.up.left.and.arrow.down.right"
        }
    }

    var targetView: IslandView? {
        switch self {
        case .overview: return .overview
        case .prompt: return .prompt
        case .upload: return .upload
        case .settings: return .settings
        #if !APPSTORE
        case .systemMonitor: return .systemMonitor
        case .cleanStorage: return .cleanStorage
        case .clips: return .clips
        case .totp: return .totp
        case .tempMail: return .tempMail
        case .devTools: return .devTools
        case .translate: return .translate
        case .passwords: return .passwords
        case .vpn: return .vpn
        case .phone: return .phone
        case .launch: return .launch
        #else
        case .systemMonitor, .cleanStorage, .clips, .totp, .tempMail, .devTools, .translate, .passwords, .vpn, .phone, .launch: return nil
        #endif
        case .claudePlan, .sound, .enlarge: return nil
        }
    }

    @MainActor
    func isAvailable(in state: AppState) -> Bool {
        switch self {
        case .overview, .prompt, .upload, .settings, .sound, .enlarge:
            return true
        case .systemMonitor:
            #if !APPSTORE
            return state.activeIntegrations.contains(PillCatalog.systemMonitorPillId)
            #else
            return false
            #endif
        case .cleanStorage, .clips, .totp, .tempMail, .devTools, .translate, .passwords, .vpn, .phone, .launch:
            #if !APPSTORE
            return true
            #else
            return false
            #endif
        case .claudePlan:
            #if !APPSTORE
            return (state.showPlanInNotch && state.planRelayInstalled) || state.showCodexPlanInNotch
            #else
            return false
            #endif
        }
    }

    @MainActor
    func isActive(in state: AppState) -> Bool {
        switch self {
        case .overview:
            return state.view == .overview || state.view == .empty
        case .sound:
            return state.soundEnabled
        case .enlarge:
            return state.islandEnlarged
        case .claudePlan:
            #if !APPSTORE
            return state.showPlanInNotch || state.showCodexPlanInNotch
            #else
            return false
            #endif
        default:
            return targetView.map { state.view == $0 } ?? false
        }
    }

    @MainActor
    func performAction(in state: AppState) {
        switch self {
        case .overview:
            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { state.view = .overview }
        case .prompt:
            #if !APPSTORE
            if state.promptContext == nil {
                state.promptContext = WindowContextCapture.captureActive(from: state.lastExternalApp)
            }
            #endif
            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { state.view = .prompt }
        case .systemMonitor:
            #if !APPSTORE
            state.setFocus(PillCatalog.systemMonitorPillId)
            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { state.view = .systemMonitor }
            #endif
        case .cleanStorage:
            #if !APPSTORE
            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { state.view = .cleanStorage }
            #endif
        case .clips:
            #if !APPSTORE
            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { state.view = .clips }
            #endif
        case .totp:
            #if !APPSTORE
            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { state.view = .totp }
            #endif
        case .tempMail:
            #if !APPSTORE
            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { state.view = .tempMail }
            #endif
        case .devTools:
            #if !APPSTORE
            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { state.view = .devTools }
            #endif
        case .translate:
            #if !APPSTORE
            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { state.view = .translate }
            #endif
        case .passwords:
            #if !APPSTORE
            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { state.view = .passwords }
            #endif
        case .vpn:
            #if !APPSTORE
            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { state.view = .vpn }
            #endif
        case .phone:
            #if !APPSTORE
            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { state.view = .phone }
            #endif
        case .launch:
            #if !APPSTORE
            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { state.view = .launch }
            #endif
        case .claudePlan:
            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { state.view = .overview }
        case .upload:
            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { state.view = .upload }
        case .settings:
            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { state.view = .settings }
        case .sound:
            state.soundEnabled.toggle()
        case .enlarge:
            state.toggleIslandSize()
        }
    }
}

@MainActor
final class HeaderMenuStore: ObservableObject {
    static let defaultPinned: Set<HeaderMenuItem> = [.overview, .prompt, .settings, .enlarge]
    private static let pinnedKey = "san.header.pinnedItems.v1"
    private static let sidesKey = "san.header.sideOverrides.v1"

    @Published var pinnedItems: Set<HeaderMenuItem> {
        didSet { save() }
    }
    @Published var sideOverrides: [HeaderMenuItem: HeaderMenuSide] {
        didSet { save() }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let raw = defaults.stringArray(forKey: Self.pinnedKey) {
            self.pinnedItems = Set(raw.compactMap(HeaderMenuItem.init(rawValue:)))
        } else {
            self.pinnedItems = Self.defaultPinned
        }
        if let dict = defaults.dictionary(forKey: Self.sidesKey) as? [String: String] {
            var parsed: [HeaderMenuItem: HeaderMenuSide] = [:]
            for (k, v) in dict {
                if let item = HeaderMenuItem(rawValue: k), let side = HeaderMenuSide(rawValue: v) {
                    parsed[item] = side
                }
            }
            self.sideOverrides = parsed
        } else {
            self.sideOverrides = [:]
        }
    }

    private let defaults: UserDefaults

    func side(for item: HeaderMenuItem) -> HeaderMenuSide {
        sideOverrides[item] ?? item.defaultSide
    }

    func isPinned(_ item: HeaderMenuItem) -> Bool {
        pinnedItems.contains(item)
    }

    func togglePin(_ item: HeaderMenuItem) {
        if pinnedItems.contains(item) {
            pinnedItems.remove(item)
        } else {
            pinnedItems.insert(item)
        }
    }

    func toggleSide(for item: HeaderMenuItem) {
        let next: HeaderMenuSide = side(for: item) == .left ? .right : .left
        if next == item.defaultSide {
            sideOverrides.removeValue(forKey: item)
        } else {
            sideOverrides[item] = next
        }
    }

    func availableItems(on targetSide: HeaderMenuSide, state: AppState) -> [HeaderMenuItem] {
        HeaderMenuItem.allCases.filter { $0.isAvailable(in: state) && side(for: $0) == targetSide }
    }

    func pinnedItems(on targetSide: HeaderMenuSide, state: AppState) -> [HeaderMenuItem] {
        availableItems(on: targetSide, state: state).filter { pinnedItems.contains($0) }
    }

    func resetDefaults() {
        pinnedItems = Self.defaultPinned
        sideOverrides = [:]
    }

    func pinAll(state: AppState) {
        pinnedItems = Set(HeaderMenuItem.allCases.filter { $0.isAvailable(in: state) })
    }

    struct NotchSafeSplit {
        let leftEar: [HeaderMenuItem]
        let rightEar: [HeaderMenuItem]
        let overflow: [HeaderMenuItem]
    }

    private func estimatedWidth(for item: HeaderMenuItem) -> CGFloat {
        switch item {
        case .claudePlan: return 86
        case .settings, .sound, .enlarge: return 28
        default: return 34
        }
    }

    /// Computes exact notch-safe header placement so 0 icons ever collide with the
    /// physical MacBook camera dead-zone. Excess pinned items automatically route
    /// to `overflow` (rendered in the Below-Camera Overflow Rail).
    func splitForHeader(islandWidth: CGFloat, notchWidth: CGFloat, avoidsNotch: Bool, heldOpen: Bool, view: IslandView, state: AppState) -> NotchSafeSplit {
        let leftAll = pinnedItems(on: .left, state: state).filter { $0 != .enlarge || view.supportsEnlargedSize }
        let rightAll = pinnedItems(on: .right, state: state).filter { $0 != .enlarge || view.supportsEnlargedSize }

        if avoidsNotch {
            // Leave a generous 24pt safety buffer around the physical camera notch.
            let wingWidth = max(0, (islandWidth - notchWidth - 24) / 2)
            // Left wing reserves 14pt leading padding + 30pt Main Menu button + 6pt gap.
            let leftBudget = max(0, wingWidth - 50)
            // Right wing reserves 16pt trailing padding + optional 22pt Close button.
            let rightBudget = max(0, wingWidth - (heldOpen ? 18 : 42))

            var leftEar: [HeaderMenuItem] = []
            var leftOverflow: [HeaderMenuItem] = []
            var usedLeft: CGFloat = 0
            for item in leftAll {
                let w = estimatedWidth(for: item)
                if usedLeft + w <= leftBudget {
                    leftEar.append(item)
                    usedLeft += w
                } else {
                    leftOverflow.append(item)
                }
            }

            var rightEar: [HeaderMenuItem] = []
            var rightOverflow: [HeaderMenuItem] = []
            var usedRight: CGFloat = 0
            for item in rightAll {
                let w = estimatedWidth(for: item)
                if usedRight + w <= rightBudget {
                    rightEar.append(item)
                    usedRight += w
                } else {
                    rightOverflow.append(item)
                }
            }

            return NotchSafeSplit(leftEar: leftEar, rightEar: rightEar, overflow: leftOverflow + rightOverflow)
        } else {
            // Non-notch display (Floating Pill / Corner Dock / external monitor): still protect against row squishing.
            let totalBudget = max(0, islandWidth - (heldOpen ? 76 : 102))
            var used: CGFloat = 0
            var leftEar: [HeaderMenuItem] = []
            var rightEar: [HeaderMenuItem] = []
            var overflow: [HeaderMenuItem] = []

            for item in leftAll {
                let w = estimatedWidth(for: item)
                if used + w <= totalBudget {
                    leftEar.append(item)
                    used += w
                } else {
                    overflow.append(item)
                }
            }
            for item in rightAll {
                let w = estimatedWidth(for: item)
                if used + w <= totalBudget {
                    rightEar.append(item)
                    used += w
                } else {
                    overflow.append(item)
                }
            }
            return NotchSafeSplit(leftEar: leftEar, rightEar: rightEar, overflow: overflow)
        }
    }

    func hasHeaderOverflow(islandWidth: CGFloat, notchWidth: CGFloat, avoidsNotch: Bool, heldOpen: Bool, view: IslandView, state: AppState) -> Bool {
        !splitForHeader(islandWidth: islandWidth, notchWidth: notchWidth, avoidsNotch: avoidsNotch, heldOpen: heldOpen, view: view, state: state).overflow.isEmpty
    }

    private func save() {
        defaults.set(pinnedItems.map(\.rawValue).sorted(), forKey: Self.pinnedKey)
        let rawSides = Dictionary(uniqueKeysWithValues: sideOverrides.map { ($0.key.rawValue, $0.value.rawValue) })
        defaults.set(rawSides, forKey: Self.sidesKey)
    }
}

// MARK: - Main Menu View

struct MainMenuIslandView: View {
    @ObservedObject var state: AppState
    @ObservedObject private var menu: HeaderMenuStore

    init(state: AppState) {
        self.state = state
        self.menu = state.headerMenu
    }

    var body: some View {
        let leftItems = menu.availableItems(on: .left, state: state)
        let rightItems = menu.availableItems(on: .right, state: state)
        let pinnedCount = HeaderMenuItem.allCases.filter { $0.isAvailable(in: state) && menu.isPinned($0) }.count
        let avoidsNotch = state.hasNotch && state.islandPlacement == .notch
        let currentW = islandSize(mode: .expanded, view: state.view, nw: state.notchWidth, nh: state.notchHeight).0
        let split = menu.splitForHeader(islandWidth: currentW, notchWidth: state.notchWidth, avoidsNotch: avoidsNotch, heldOpen: false, view: state.view, state: state)

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("Main Menu")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(SanTokens.textPrimary)
                Text("\(pinnedCount) pinned")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(SanTokens.accentBright)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(SanTokens.accentSoft)
                    .clipShape(Capsule())
                if avoidsNotch {
                    Text(split.overflow.isEmpty
                         ? "Camera Safe · L \(split.leftEar.count) · R \(split.rightEar.count)"
                         : "Camera Safe · L \(split.leftEar.count) · R \(split.rightEar.count) · Rail \(split.overflow.count)")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(SanTokens.textSecondary)
                        .lineLimit(1)
                }
                Spacer()
                Button("Defaults") {
                    withAnimation(.easeInOut(duration: 0.2)) { menu.resetDefaults() }
                }
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(SanTokens.textSecondary)
                .help("Restore default minimal header pins")
                Button("Pin All") {
                    withAnimation(.easeInOut(duration: 0.2)) { menu.pinAll(state: state) }
                }
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(SanTokens.accentBright)
                .help("Pin all available features to the header")
            }

            HStack(alignment: .top, spacing: 10) {
                sectionColumn(side: .left, items: leftItems)

                Rectangle()
                    .fill(SanTokens.border)
                    .frame(width: 1)
                    .padding(.vertical, 2)

                sectionColumn(side: .right, items: rightItems)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .font(.system(size: 11))
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func sectionColumn(side: HeaderMenuSide, items: [HeaderMenuItem]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(side.title)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color(hex: "#8E939C"))
                Text("(\(items.filter { menu.isPinned($0) }.count)/\(items.count) pinned)")
                    .font(.system(size: 9))
                    .foregroundStyle(Color(hex: "#6B7280"))
                Spacer(minLength: 0)
            }

            if items.isEmpty {
                Text("No items on \(side.title)")
                    .font(.system(size: 10))
                    .foregroundStyle(Color(hex: "#6B7280"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(spacing: 5) {
                        ForEach(items) { item in
                            menuTile(item)
                        }
                    }
                    .padding(.bottom, 2)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func menuTile(_ item: HeaderMenuItem) -> some View {
        let pinned = menu.isPinned(item)
        let currentSide = menu.side(for: item)
        let active = item.isActive(in: state)
        let iconName: String = {
            if item == .sound { return state.soundEnabled ? "speaker.wave.2" : "speaker.slash" }
            if item == .enlarge { return state.islandEnlarged ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right" }
            return item.icon
        }()

        return HStack(spacing: 8) {
            Button {
                item.performAction(in: state)
            } label: {
                HStack(spacing: 8) {
                    SanIconGlyph(icon: iconName, size: 13.5, weight: .medium)
                        .foregroundStyle(active ? SanTokens.accentBright : SanTokens.textPrimary)
                        .frame(width: 22, height: 22)
                        .background(active ? SanTokens.accentSoft : SanTokens.surfaceElevated)
                        .clipShape(RoundedRectangle(cornerRadius: 6))

                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.title)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(SanTokens.textPrimary)
                            .lineLimit(1)
                        Text(statusSubtitle(for: item))
                            .font(.system(size: 9))
                            .foregroundStyle(SanTokens.textSecondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 2)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                withAnimation(.easeInOut(duration: 0.18)) { menu.toggleSide(for: item) }
            } label: {
                Text(currentSide.shortLabel)
                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    .foregroundStyle(SanTokens.textSecondary)
                    .frame(width: 18, height: 18)
                    .background(SanTokens.surfaceElevated)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
            }
            .buttonStyle(.plain)
            .help("Move to \(currentSide == .left ? "Right" : "Left") header")

            Button {
                withAnimation(.easeInOut(duration: 0.18)) { menu.togglePin(item) }
            } label: {
                Image(systemName: pinned ? "pin.fill" : "pin")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(pinned ? SanTokens.accentBright : SanTokens.textMuted)
                    .frame(width: 20, height: 20)
                    .background(pinned ? SanTokens.accentSoft : SanTokens.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 5))
            }
            .buttonStyle(.plain)
            .help(pinned ? "Unpin from header" : "Pin to header")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(pinned ? SanTokens.surfaceElevated : SanTokens.surface)
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(pinned ? SanTokens.accentBorder : SanTokens.border.opacity(0.75), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private func statusSubtitle(for item: HeaderMenuItem) -> String {
        switch item {
        case .sound:
            return state.soundEnabled ? "Audio On" : "Audio Muted"
        case .enlarge:
            return state.islandEnlarged ? "Expanded" : "Compact size"
        default:
            return item.subtitle
        }
    }
}
