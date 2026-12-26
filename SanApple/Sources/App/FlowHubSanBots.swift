#if !APPSTORE
import AppKit
import SwiftUI

// MARK: - Visible or not

private struct HubVisibleKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    /// Whether the SAN window is on screen: the San-Bots rest (no frame drawn) while it is hidden,
    /// minimized or covered.
    var hubVisible: Bool {
        get { self[HubVisibleKey.self] }
        set { self[HubVisibleKey.self] = newValue }
    }
}

/// Follows the SAN window's occlusion, for `hubVisible`.
@MainActor
final class HubWindowState: ObservableObject {
    @Published private(set) var visible = true
    private var observers: [NSObjectProtocol] = []

    func watch(_ window: NSWindow) {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        let names: [Notification.Name] = [NSWindow.didChangeOcclusionStateNotification,
                                          NSWindow.didMiniaturizeNotification,
                                          NSWindow.didDeminiaturizeNotification,
                                          NSWindow.willCloseNotification]
        observers = names.map { name in
            NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] note in
                let closing = note.name == NSWindow.willCloseNotification
                MainActor.assumeIsolated {
                    guard let self else { return }
                    let on = !closing && window.occlusionState.contains(.visible) && !window.isMiniaturized
                    if on != self.visible { self.visible = on }
                }
            }
        }
    }
}

// MARK: - A troupe of mini SanBots

/// One Sandroid of a scene: its look, and whether it walks around.
struct HubSandroidSpec: Hashable {
    var color: String
    /// The drawing's width in points (the body is about two thirds of it).
    var size: CGFloat
    var outfit: Outfit = .none
    var state: BotState = .idle
    /// Walks left and right, stops, looks around. Otherwise stays where it is.
    var roams = true
    /// Where it starts, from 0 (left of its area) to 1 (right).
    var start: CGFloat = 0.5
    /// Draws its outfit (mini San-Bots don't, except the San-Bots agents).
    var wearsOutfit = false
    /// A San-Bots agent's face accessory, worn with its hat
    var accessory: Outfit = .none
}

/// The San-Bots of a scene, moved frame by frame.
@MainActor
final class HubSandroidTroupe: ObservableObject {
    @MainActor final class Walker {
        let spec: HubSandroidSpec
        let engine: BotEngine
        var x: CGFloat
        var target: CGFloat
        var speed: CGFloat = 0.06
        var restUntil: Double
        var hop: CGFloat = 0
        var lastHello: Double = 0

        init(spec: HubSandroidSpec) {
            self.spec = spec
            let e = BotEngine()
            let upper = spec.color.uppercased()
            let isSignatureJade = (upper == "#34D399" || upper == "#10B981" || upper == "#F5F6F8")
            e.isMini = spec.size < 26
            e.miniWearsOutfit = spec.wearsOutfit
            e.agentLook = !isSignatureJade
            e.bodyColor = isSignatureJade ? nil : cgColorFromHex(spec.color)
            if spec.outfit != .none { e.setOutfit(spec.outfit, animated: false) }
            e.accessory = spec.accessory
            if spec.state != .idle { e.setState(spec.state, force: true) }
            engine = e
            x = spec.start
            target = spec.start
            restUntil = CACurrentMediaTime() + Double.random(in: 0.5...2.8)
        }
    }

    private(set) var walkers: [Walker] = []
    private var last = CACurrentMediaTime()
    /// The part of the scene where they walk, from 0 to 1.
    var range: ClosedRange<CGFloat> = 0.05...0.95

    init(cast: [HubSandroidSpec]) {
        walkers = cast.map { Walker(spec: $0) }
    }

    /// One frame: the walkers stride with full 2-legged gait, pause, wave, and greet each other.
    func step(fps: Double = SandroidFrameClock.hubFPS) {
        let now = CACurrentMediaTime()
        let dt = CGFloat(min(0.08, max(0, now - last)))
        last = now
        for actor in walkers {
            SandroidFrameClock.advance(actor.engine, fps: fps)
            guard actor.spec.roams else {
                actor.engine.walkStride = max(0, actor.engine.walkStride - dt * 5)
                continue
            }
            if now < actor.restUntil {
                actor.hop = max(0, actor.hop - dt * 4)
                actor.engine.walkStride = max(0, actor.engine.walkStride - dt * 6)
                actor.engine.lookX += (sin(CGFloat(now) * 0.9 + actor.spec.start * 6) * 0.35 - actor.engine.lookX) * min(1, dt * 3)
                continue
            }
            let distance = actor.target - actor.x
            if abs(distance) < 0.004 {
                arrive(actor, now: now)
                continue
            }
            let dir: CGFloat = distance > 0 ? 1 : -1
            let move = min(abs(distance), actor.speed * dt)
            actor.x += dir * move
            actor.hop += dt * 7.8
            actor.engine.walkDir = dir
            actor.engine.walkStride = min(1, actor.engine.walkStride + dt * 5.5)
            actor.engine.lookX += (dir * 0.55 - actor.engine.lookX) * min(1, dt * 5)
        }
    }

    private func arrive(_ actor: Walker, now: Double) {
        actor.hop = 0
        actor.engine.walkStride = 0
        actor.restUntil = now + Double.random(in: 1.6...4.6)
        actor.target = CGFloat.random(in: range)
        actor.speed = CGFloat.random(in: 0.045...0.095)
        // Expressive articulated idle action upon arrival.
        switch Int.random(in: 0..<10) {
        case 0, 1: actor.engine.greet()
        case 2:    actor.engine.triggerEmote(.happy, silent: true)
        case 3:    actor.engine.triggerEmote(.wink, silent: true)
        case 4:    actor.engine.squash()
        default:   break
        }
        // Two San-Bots meeting pause and wave hello.
        for other in walkers where other !== actor && abs(other.x - actor.x) < 0.11 && now - actor.lastHello > 10 {
            actor.lastHello = now
            other.lastHello = now
            actor.engine.greet()
            actor.engine.triggerEmote(.love, silent: true)
            other.engine.greet()
            other.engine.triggerEmote(.happy, silent: true)
            break
        }
    }

    /// A click on a Sandroid: it waves, blushes, and hops happily.
    func poke(at point: CGPoint, in size: CGSize) {
        let hit = walkers.min { distance(point, $0, size) < distance(point, $1, size) }
        guard let hit, distance(point, hit, size) < hit.spec.size * 0.65 else { return }
        hit.engine.walkStride = 0
        hit.engine.greet()
        hit.engine.triggerEmote(.love, silent: true)
        hit.engine.squash()
        hit.restUntil = CACurrentMediaTime() + 2.4
    }

    private func distance(_ p: CGPoint, _ actor: Walker, _ size: CGSize) -> CGFloat {
        let center = CGPoint(x: xPosition(actor, width: size.width), y: size.height - actor.spec.size * 0.48)
        return hypot(p.x - center.x, p.y - center.y)
    }

    func xPosition(_ actor: Walker, width: CGFloat) -> CGFloat {
        let half = actor.spec.size / 2
        return half + actor.x * max(0, width - actor.spec.size)
    }

    func draw(_ context: inout GraphicsContext, size: CGSize) {
        // Back to front: smaller companion droids behind the lead Sandroid.
        for actor in walkers.sorted(by: { $0.spec.size < $1.spec.size }) {
            let w = actor.spec.size
            let R = w * 0.3
            let cx = xPosition(actor, width: size.width)
            let engine = actor.engine
            let isArticulated = engine.usesArticulatedBody(R: R)
            let lift = (!isArticulated && actor.spec.roams) ? abs(sin(actor.hop)) * w * 0.06 : 0
            // Non-articulated LOD 2/3 shadow (LOD 1 draws its own dynamic physics shadow natively).
            if !isArticulated && (size.height > w * 1.05 || walkers.count > 1) {
                let shadow = CGRect(x: cx - w * 0.24, y: size.height - w * 0.12, width: w * 0.48, height: w * 0.08)
                context.fill(Path(ellipseIn: shadow), with: .color(.black.opacity(0.28 - Double(lift / w))))
            }
            var c = context
            let verticalAnchor: CGFloat = isArticulated ? w * 0.98 : w * 0.92
            c.translateBy(x: cx - w / 2, y: size.height - verticalAnchor - lift)
            let box = CGSize(width: w, height: w)
            if actor.spec.wearsOutfit && engine.outfit != .none {
                if engine.outfitPresence > 0.05 && abs(engine.roll) > 0.001 {
                    let center = engine.bodyCenter(size: box)
                    c.translateBy(x: center.x, y: center.y)
                    c.rotate(by: .radians(engine.roll))
                    c.translateBy(x: -center.x, y: -center.y)
                }
                engine.drawOutfitBehind(context: c, size: box)
                engine.draw(context: c, size: box)
                engine.drawOutfitFront(context: c, size: box)
            } else {
                engine.draw(context: c, size: box)
            }
            engine.drawHandsAndExtras(context: c, size: box)
        }
    }
}

/// A strip where a few mini San-Bots live: drawn in one canvas, at the display's rate while the
/// window shows, still otherwise. Click one to say hello.
struct HubSandroidScene: View {
    @StateObject private var troupe: HubSandroidTroupe
    @Environment(\.hubVisible) private var visible
    private let fps: Double

    init(cast: [HubSandroidSpec], range: ClosedRange<CGFloat> = 0.05...0.95, fps: Double? = nil) {
        let roamsAny = cast.contains(where: \.roams)
        self.fps = fps ?? (roamsAny ? 15 : 10)
        _troupe = StateObject(wrappedValue: {
            let t = HubSandroidTroupe(cast: cast)
            t.range = range
            return t
        }())
    }

    var body: some View {
        GeometryReader { geo in
            TimelineView(.animation(minimumInterval: SandroidFrameClock.interval(fps: fps),
                                    paused: !visible)) { timeline in
                let frame = timeline.date
                Canvas { context, size in
                    _ = frame
                    troupe.step(fps: fps)
                    troupe.draw(&context, size: size)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { location in troupe.poke(at: location, in: geo.size) }
        }
    }
}

/// One Sandroid that stays where it is (the logo, the empty pages).
struct HubLiveSandroid: View {
    var color = "#34D399"
    /// Width of the body; the drawing around it is larger.
    var size: CGFloat = 28
    var state: BotState = .idle
    var outfit: Outfit = .none
    /// Draws the outfit (the San-Bots agents); elsewhere a mini Sandroid stays bare.
    var wearsOutfit = false
    /// A San-Bots agent's face accessory, worn with its hat
    var accessory: Outfit = .none

    var body: some View {
        let w = size / 0.68
        let dressed = wearsOutfit && outfit != .none
        // room above the head for a hat; the Sandroid stays where it was
        let h = dressed ? w * 1.5 : w
        HubSandroidScene(cast: [HubSandroidSpec(color: color, size: w, outfit: outfit, state: state, roams: false,
                                          wearsOutfit: wearsOutfit, accessory: accessory)])
            // the scene keeps its cast, so a new colour, outfit or state makes a new scene
            .id("\(color)|\(outfit.rawValue)|\(accessory.rawValue)|\(state.rawValue)")
            .frame(width: w, height: h)
            .offset(y: -(h - w) / 2)
            .frame(width: size, height: size * 0.75)
    }
}

extension HubLiveSandroid {
    /// A San-Bots agent, dressed as brain keeps its outfit ("captainHat+sunglasses").
    init(color: String, size: CGFloat, state: BotState = .idle, look: String) {
        let parts = Outfit.sandroidParts(look)
        self.init(color: color, size: size, state: state, outfit: parts.head, wearsOutfit: true, accessory: parts.face)
    }
}

// MARK: - The top of each page

/// A page's colour and its SanBots.
struct HubHeroTheme {
    var color: Color
    var cast: [HubSandroidSpec]

    static func of(_ page: HubPage) -> HubHeroTheme {
        func m(_ color: String, _ size: CGFloat, _ start: CGFloat, outfit: Outfit = .none,
               state: BotState = .idle, roams: Bool = true) -> HubSandroidSpec {
            HubSandroidSpec(color: color, size: size, outfit: outfit, state: state, roams: roams, start: start)
        }
        switch page {
        case .dictation:
            return .init(color: Color(hex: "#10B981"), cast: [m("#34D399", 74, 0.22), m("#22D3EE", 58, 0.64), m("#3B9EFF", 52, 0.92)])
        case .translate:
            return .init(color: Color(hex: "#818CF8"), cast: [m("#34D399", 70, 0.2), m("#818CF8", 56, 0.66, outfit: .roundGlasses), m("#22D3EE", 50, 0.94)])
        case .notes:
            return .init(color: Color(hex: "#38BDF8"), cast: [m("#34D399", 70, 0.16), m("#38BDF8", 58, 0.56, outfit: .roundGlasses), m("#818CF8", 52, 0.9)])
        case .insights:
            return .init(color: Color(hex: "#10B981"), cast: [m("#34D399", 72, 0.28), m("#F59E0B", 56, 0.72, outfit: .crown), m("#22D3EE", 50, 0.96)])
        case .dictionary:
            return .init(color: Color(hex: "#14B8A6"), cast: [m("#34D399", 70, 0.22), m("#14B8A6", 56, 0.78, outfit: .roundGlasses)])
        case .snippets:
            return .init(color: Color(hex: "#F59E0B"), cast: [m("#34D399", 70, 0.18, state: .working), m("#F59E0B", 54, 0.62), m("#22D3EE", 50, 0.94)])
        case .captures:
            return .init(color: Color(hex: "#22D3EE"), cast: [m("#34D399", 70, 0.22), m("#22D3EE", 56, 0.68, state: .working), m("#38BDF8", 50, 0.96)])
        case .clips:
            return .init(color: Color(hex: "#10B981"), cast: [m("#34D399", 70, 0.22), m("#F59E0B", 54, 0.7), m("#14B8A6", 50, 0.96)])
        case .styles:
            return .init(color: Color(hex: "#14B8A6"), cast: [m("#34D399", 70, 0.25), m("#22D3EE", 56, 0.7), m("#818CF8", 50, 0.96, outfit: .partyHat)])
        case .settings:
            return .init(color: Color(hex: "#10B981"), cast: [m("#34D399", 70, 0.3), m("#64748B", 54, 0.9, state: .sleeping, roams: false)])
        case .app:
            return .init(color: Color(hex: "#10B981"), cast: [m("#34D399", 70, 0.3), m("#22D3EE", 54, 0.84)])
        case .privacy:
            return .init(color: Color(hex: "#10B981"), cast: [m("#34D399", 70, 0.25), m("#14B8A6", 54, 0.8, state: .sleeping, roams: false)])
        case .devices:
            return .init(color: Color(hex: "#38BDF8"), cast: [m("#34D399", 68, 0.2), m("#38BDF8", 56, 0.64), m("#14B8A6", 50, 0.95)])
        case .notetakerSettings:
            return .init(color: Color(hex: "#38BDF8"), cast: [m("#34D399", 68, 0.22), m("#38BDF8", 56, 0.8)])
        case .agentClaude, .agentCodex, .agentGemini, .agentAntigravity, .agentCopilot,
             .agentMuse, .agentOpenCode, .agentAmp, .agentHermes:
            let c = page.agentColor ?? "#10B981"
            return .init(color: Color(hex: c), cast: [m(c, 70, 0.22, state: .working, roams: false), m("#34D399", 56, 0.8)])
        case .general:
            return .init(color: Color(hex: "#10B981"), cast: [m("#34D399", 72, 0.36), m("#22D3EE", 54, 0.84)])
        case .pills:
            return .init(color: Color(hex: "#10B981"), cast: [m("#34D399", 62, 0.14), m("#38BDF8", 52, 0.45), m("#F59E0B", 50, 0.74), m("#818CF8", 48, 0.96)])
        case .agents:
            return .init(color: Color(hex: "#38BDF8"), cast: [m("#34D399", 68, 0.15, state: .working, roams: false),
                                                               m("#38BDF8", 56, 0.54, state: .thinking, roams: false),
                                                               m("#14B8A6", 52, 0.9)])
        case .chat:
            return .init(color: Color(hex: "#10B981"), cast: [m("#34D399", 72, 0.3, state: .thinking, roams: false), m("#22D3EE", 56, 0.84)])
        case .integrations:
            return .init(color: Color(hex: "#14B8A6"), cast: [m("#34D399", 68, 0.18), m("#22D3EE", 56, 0.56), m("#F59E0B", 50, 0.94)])
        case .voice:
            return .init(color: Color(hex: "#10B981"), cast: [m("#34D399", 72, 0.3), m("#22D3EE", 56, 0.84)])
        case .shortcuts:
            return .init(color: Color(hex: "#38BDF8"), cast: [m("#34D399", 68, 0.22), m("#818CF8", 56, 0.8)])
        case .mailOverview:
            return .init(color: Color(hex: "#38BDF8"), cast: [m("#34D399", 70, 0.2, state: .working), m("#38BDF8", 56, 0.68), m("#F59E0B", 50, 0.96)])
        case .mailRules:
            return .init(color: Color(hex: "#10B981"), cast: [m("#34D399", 68, 0.3), m("#14B8A6", 54, 0.84)])
        case .mailBanned:
            return .init(color: Color(hex: "#F87171"), cast: [m("#F87171", 66, 0.26), m("#34D399", 54, 0.8, state: .sleeping, roams: false)])
        case .mailVIP:
            return .init(color: Color(hex: "#F59E0B"), cast: [m("#34D399", 70, 0.28), m("#F59E0B", 56, 0.82)])
        case .memorySearch:
            return .init(color: Color(hex: "#22D3EE"), cast: [m("#34D399", 70, 0.2, state: .thinking, roams: false), m("#22D3EE", 56, 0.62), m("#818CF8", 50, 0.94)])
        case .memoryGraph:
            return .init(color: Color(hex: "#22D3EE"), cast: [m("#34D399", 68, 0.18), m("#22D3EE", 56, 0.56), m("#14B8A6", 50, 0.92)])
        case .memoryRecurrences:
            return .init(color: Color(hex: "#14B8A6"), cast: [m("#34D399", 68, 0.26, state: .thinking, roams: false), m("#F59E0B", 54, 0.72), m("#22D3EE", 50, 0.96)])
        case .sandroidsResults:
            return .init(color: Color(hex: "#10B981"), cast: [m("#34D399", 68, 0.25, state: .thinking, roams: false), m("#22D3EE", 54, 0.7), m("#818CF8", 50, 0.96)])
        case .sandroidsCloud:
            return .init(color: Color(hex: "#38BDF8"), cast: [m("#34D399", 70, 0.24, state: .working), m("#38BDF8", 56, 0.66, state: .sleeping, roams: false), m("#22D3EE", 50, 0.96)])
        case .sandroidsTelegram:
            return .init(color: Color(hex: "#2AABEE"), cast: [m("#34D399", 70, 0.22, state: .working), m("#2AABEE", 56, 0.64), m("#F59E0B", 50, 0.94)])
        case .sandroidsTeam:
            return .init(color: Color(hex: "#10B981"), cast: [m("#34D399", 70, 0.2, state: .working), m("#22D3EE", 56, 0.56), m("#F59E0B", 52, 0.86)])
        case .memoryUsage:
            return .init(color: Color(hex: "#22D3EE"), cast: [m("#34D399", 68, 0.2, state: .working), m("#22D3EE", 54, 0.62), m("#F59E0B", 50, 0.94)])
        case .crew:
            return .init(color: Color(hex: "#10B981"), cast: [m("#34D399", 72, 0.16, state: .working), m("#38BDF8", 56, 0.44), m("#14B8A6", 54, 0.70), m("#F59E0B", 50, 0.94)])
        case .plans:
            return .init(color: Color(hex: "#10B981"), cast: [m("#34D399", 72, 0.22, state: .working), m("#14B8A6", 56, 0.62), m("#38BDF8", 50, 0.92)])
        case .memorySettings:
            return .init(color: Color(hex: "#22D3EE"), cast: [m("#34D399", 70, 0.25), m("#64748B", 54, 0.82, state: .sleeping, roams: false)])
        }
    }
}

/// The top of a page: a coloured band with the title, a line, an action, and the page's SanBots
/// walking on its floor.
struct HubHero<Trailing: View>: View {
    let page: HubPage
    let title: String
    var subtitle: String?
    var compact = false
    @ViewBuilder var trailing: () -> Trailing
    @StateObject private var light = HubHeroLight()

    var body: some View {
        let theme = HubHeroTheme.of(page)
        ZStack(alignment: .bottomTrailing) {
            HubHeroBackdrop(color: theme.color, light: light)
                .allowsHitTesting(false)
            HubSandroidScene(cast: theme.cast, range: 0.04...0.96)
                .id(page)
                .frame(width: compact ? 290 : 350, height: compact ? 104 : 138)
                .padding(.trailing, 18)
                .padding(.bottom, 8)
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(title)
                        .font(.system(size: compact ? 24 : 30, weight: .bold))
                        .tracking(-0.6)
                        // a narrow window must never break the title letter by letter
                        .lineLimit(1)
                        .fixedSize()
                    if let subtitle {
                        Text(subtitle)
                            .font(.system(size: 14))
                            .foregroundColor(Color(hex: "#B7BBC2"))
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: 420, alignment: .leading)
                    }
                    Spacer(minLength: 0)
                    trailing()
                }
                .padding(compact ? 20 : 26)
                Spacer(minLength: compact ? 290 : 350)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(height: compact ? 116 : 170)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [theme.color.opacity(0.36), Color(hex: "#273140").opacity(0.95), theme.color.opacity(0.18)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
        )
        // The light follows the pointer over the band.
        .onContinuousHover { phase in
            switch phase {
            case .active(let point): light.target = point
            case .ended:             light.target = nil
            }
        }
    }
}

extension HubHero where Trailing == EmptyView {
    init(page: HubPage, title: String, subtitle: String? = nil, compact: Bool = false) {
        self.page = page
        self.title = title
        self.subtitle = subtitle
        self.compact = compact
        self.trailing = { EmptyView() }
    }
}

/// Drives SAN's interactive Obsidian Blueprint Grid, live telemetry signal ribbons,
/// and gliding data-packet pulses without SwiftUI view invalidations.
@MainActor
final class HubHeroLight: ObservableObject {
    struct DataPulse {
        var x: CGFloat
        var row: Int
        var speed: CGFloat
        var length: CGFloat
        var bright: Bool
    }

    /// The pointer over the band, nil when it is elsewhere.
    var target: CGPoint?
    private(set) var position: CGPoint?
    /// 0 → 1 while the pointer is over the band.
    private(set) var strength: CGFloat = 0
    private(set) var pulses: [DataPulse] = []
    private var size: CGSize = .zero
    private var last = CACurrentMediaTime()
    let start = CACurrentMediaTime()

    func step(size: CGSize) {
        let now = CACurrentMediaTime()
        let dt = CGFloat(min(0.08, max(0, now - last)))
        last = now
        if size != self.size { reset(size) }

        if let target {
            let from = position ?? target
            let k = min(1, dt * 10)
            position = CGPoint(x: from.x + (target.x - from.x) * k, y: from.y + (target.y - from.y) * k)
            strength = min(1, strength + dt * 4.0)
        } else {
            strength = max(0, strength - dt * 2.0)
        }

        let stepY: CGFloat = 24
        let rows = max(2, Int(size.height / stepY))
        for i in pulses.indices {
            var p = pulses[i]
            var boost: CGFloat = 1.0
            if let pos = position, strength > 0.01 {
                let py = CGFloat(p.row) * stepY
                let d = hypot(p.x - pos.x, py - pos.y)
                if d < 140 { boost = 1.0 + (1 - d / 140) * 1.4 * strength }
            }
            p.x += p.speed * boost * dt
            if p.x - p.length > size.width + 24 {
                p.x = -CGFloat.random(in: 20...140)
                p.row = Int.random(in: 1..<rows)
                p.speed = CGFloat.random(in: 28...74)
                p.length = CGFloat.random(in: 18...46)
                p.bright = Int.random(in: 0..<3) == 0
            }
            pulses[i] = p
        }
    }

    private func reset(_ size: CGSize) {
        self.size = size
        let stepY: CGFloat = 24
        let rows = max(2, Int(size.height / stepY))
        let count = Int(min(18, max(5, size.width / 58)))
        pulses = (0..<count).map { _ in
            DataPulse(
                x: .random(in: -40...max(40, size.width)),
                row: Int.random(in: 1..<rows),
                speed: .random(in: 28...74),
                length: .random(in: 18...46),
                bright: Int.random(in: 0..<3) == 0
            )
        }
    }
}

/// SAN Architectural Telemetry Backdrop: Obsidian Slate precision blueprint grid,
/// magnetic cursor lens, dual live harmonic signal ribbons, gliding data-packet pulses,
/// and an illuminated stage horizon line for articulated Sandroid droids.
struct HubHeroBackdrop: View {
    let color: Color
    let light: HubHeroLight
    var cornerRadius: CGFloat = 18
    @Environment(\.hubVisible) private var visible

    private static let baseGradientColors: [Color] = [
        Color(hex: "#101720"), Color(hex: "#0C1219"), Color(hex: "#0A1314")
    ]
    private static let pulseBrightTint = Color(hex: "#A7F3D0")

    var body: some View {
        TimelineView(.animation(minimumInterval: SandroidFrameClock.interval(fps: 12),
                                paused: !visible)) { timeline in
            let frame = timeline.date
            Canvas { context, size in
                _ = frame
                light.step(size: size)
                let rect = CGRect(origin: .zero, size: size)
                let t = CGFloat(CACurrentMediaTime() - light.start)

                // 1. Obsidian Slate directional architectural base
                context.fill(Path(rect), with: .linearGradient(
                    Gradient(colors: Self.baseGradientColors),
                    startPoint: CGPoint(x: 0, y: 0),
                    endPoint: CGPoint(x: size.width, y: size.height)
                ))

                // 2. Subtle directional SAN accent wash (structured, never muddy orange fog)
                context.fill(Path(rect), with: .linearGradient(
                    Gradient(colors: [color.opacity(0.14), color.opacity(0.03), .clear]),
                    startPoint: CGPoint(x: size.width, y: 0),
                    endPoint: CGPoint(x: size.width * 0.25, y: size.height * 0.9)
                ))
                context.fill(Path(rect), with: .linearGradient(
                    Gradient(colors: [color.opacity(0.08), .clear]),
                    startPoint: CGPoint(x: 0, y: size.height),
                    endPoint: CGPoint(x: size.width * 0.45, y: 0)
                ))

                // 3. Precision 24pt Blueprint Grid
                let step: CGFloat = 24
                var grid = Path()
                var gx = step
                while gx < size.width {
                    grid.move(to: CGPoint(x: gx, y: 0))
                    grid.addLine(to: CGPoint(x: gx, y: size.height))
                    gx += step
                }
                var gy = step
                while gy < size.height {
                    grid.move(to: CGPoint(x: 0, y: gy))
                    grid.addLine(to: CGPoint(x: size.width, y: gy))
                    gy += step
                }
                context.stroke(grid, with: .color(Color.white.opacity(0.032)), lineWidth: 0.75)

                // 4. Interactive Magnetic Telemetry Lens + Illuminated Grid Intersections
                let pos = light.position
                let str = light.strength
                if let pos, str > 0.01 {
                    let lensR: CGFloat = 170
                    context.fill(Path(rect), with: .radialGradient(
                        Gradient(colors: [color.opacity(0.18 * str), color.opacity(0.04 * str), .clear]),
                        center: pos, startRadius: 0, endRadius: lensR
                    ))
                    // Subtle concentric sonar rings around hover pointer
                    for ring in [34.0, 68.0] {
                        let pulseR = CGFloat(ring) + sin(t * 2.4) * 3.0
                        let ringPath = Path(ellipseIn: CGRect(x: pos.x - pulseR, y: pos.y - pulseR, width: pulseR * 2, height: pulseR * 2))
                        context.stroke(ringPath, with: .color(color.opacity(0.16 * str)), lineWidth: 0.8)
                    }
                }

                // Crisp architectural crosshairs at 48pt grid nodes (batched into 1 path for static nodes!)
                var staticCrosses = Path()
                var xPos = step
                while xPos < size.width {
                    var yPos = step
                    while yPos < size.height {
                        let major = (Int(xPos / step) % 2 == 0) && (Int(yPos / step) % 2 == 0)
                        var boost: CGFloat = 0
                        if let pos, str > 0.01 {
                            let dx = xPos - pos.x
                            let dy = yPos - pos.y
                            let d2 = dx * dx + dy * dy
                            if d2 < 22500 { boost = (1 - sqrt(d2) / 150) * str }
                        }
                        if boost > 0.12 {
                            let arm: CGFloat = major ? 2.4 : 1.8
                            var cross = Path()
                            cross.move(to: CGPoint(x: xPos - arm, y: yPos))
                            cross.addLine(to: CGPoint(x: xPos + arm, y: yPos))
                            cross.move(to: CGPoint(x: xPos, y: yPos - arm))
                            cross.addLine(to: CGPoint(x: xPos, y: yPos + arm))
                            context.stroke(cross, with: .color(color.opacity(0.18 + 0.55 * boost)), lineWidth: 0.9)
                        } else if major {
                            let arm: CGFloat = 2.4
                            staticCrosses.move(to: CGPoint(x: xPos - arm, y: yPos))
                            staticCrosses.addLine(to: CGPoint(x: xPos + arm, y: yPos))
                            staticCrosses.move(to: CGPoint(x: xPos, y: yPos - arm))
                            staticCrosses.addLine(to: CGPoint(x: xPos, y: yPos + arm))
                        }
                        yPos += step
                    }
                    xPos += step
                }
                context.stroke(staticCrosses, with: .color(Color.white.opacity(0.075)), lineWidth: 0.9)

                // 5. Dual Live Harmonic Signal Ribbons (sleek flowing telemetry curves)
                let horizonY = size.height - 12
                for waveIdx in 0..<2 {
                    let isFront = waveIdx == 1
                    let amp: CGFloat = isFront ? 10 : 15
                    let freq: CGFloat = isFront ? 0.014 : 0.0095
                    let speed: CGFloat = isFront ? 1.35 : -0.85
                    let baseY = size.height * (isFront ? 0.72 : 0.62)
                    var curve = Path()
                    var fillPath = Path()
                    let samples = max(24, Int(size.width / 10))
                    for i in 0...samples {
                        let px = CGFloat(i) / CGFloat(samples) * size.width
                        let fadeRight = min(1, max(0, (px / max(1, size.width) - 0.12) / 0.45))
                        let wave = sin(px * freq + t * speed) * amp + cos(px * freq * 1.9 - t * speed * 0.7) * (amp * 0.35)
                        let py = baseY + wave * (0.35 + 0.65 * fadeRight)
                        if i == 0 {
                            curve.move(to: CGPoint(x: px, y: py))
                            fillPath.move(to: CGPoint(x: px, y: size.height))
                            fillPath.addLine(to: CGPoint(x: px, y: py))
                        } else {
                            curve.addLine(to: CGPoint(x: px, y: py))
                            fillPath.addLine(to: CGPoint(x: px, y: py))
                        }
                    }
                    fillPath.addLine(to: CGPoint(x: size.width, y: size.height))
                    fillPath.closeSubpath()
                    context.fill(fillPath, with: .linearGradient(
                        Gradient(colors: [color.opacity(isFront ? 0.11 : 0.06), .clear]),
                        startPoint: CGPoint(x: 0, y: baseY - amp),
                        endPoint: CGPoint(x: 0, y: size.height)
                    ))
                    context.stroke(curve, with: .linearGradient(
                        Gradient(colors: [.clear, color.opacity(isFront ? 0.34 : 0.18), color.opacity(isFront ? 0.46 : 0.24)]),
                        startPoint: CGPoint(x: 0, y: baseY),
                        endPoint: CGPoint(x: size.width, y: baseY)
                    ), lineWidth: isFront ? 1.25 : 0.9)
                }

                // 6. Gliding Data-Packet Pulses along horizontal grid tracks
                for p in light.pulses {
                    let py = CGFloat(p.row) * step
                    guard py > 4 && py < size.height - 6 else { continue }
                    let trail = CGRect(x: p.x - p.length, y: py - 0.75, width: p.length, height: 1.5)
                    let tint = p.bright ? Self.pulseBrightTint : color
                    context.fill(Path(roundedRect: trail, cornerRadius: 0.75), with: .linearGradient(
                        Gradient(colors: [.clear, tint.opacity(p.bright ? 0.48 : 0.32)]),
                        startPoint: CGPoint(x: trail.minX, y: py),
                        endPoint: CGPoint(x: trail.maxX, y: py)
                    ))
                    let head = CGRect(x: p.x - 1.5, y: py - 1.5, width: 3, height: 3)
                    context.fill(Path(ellipseIn: head), with: .color(tint.opacity(p.bright ? 0.85 : 0.6)))
                }

                // 7. Crisp Illuminated Stage Horizon Baseline + Subtle Top Edge Highlight
                var baseLine = Path()
                baseLine.move(to: CGPoint(x: 16, y: horizonY))
                baseLine.addLine(to: CGPoint(x: size.width - 16, y: horizonY))
                context.stroke(baseLine, with: .linearGradient(
                    Gradient(colors: [.clear, color.opacity(0.28), color.opacity(0.45), .clear]),
                    startPoint: CGPoint(x: 16, y: horizonY),
                    endPoint: CGPoint(x: size.width - 16, y: horizonY)
                ), lineWidth: 1)

                var topRim = Path()
                topRim.move(to: CGPoint(x: 24, y: 0.5))
                topRim.addLine(to: CGPoint(x: size.width - 24, y: 0.5))
                context.stroke(topRim, with: .linearGradient(
                    Gradient(colors: [.clear, color.opacity(0.45), Color.white.opacity(0.22), .clear]),
                    startPoint: CGPoint(x: 24, y: 0.5),
                    endPoint: CGPoint(x: size.width - 24, y: 0.5)
                ), lineWidth: 1)
            }
        }
    }
}

/// Lightweight static Obsidian Slate + Blueprint Grid card surface (zero TimelineView / 0% idle CPU).
struct HubStaticTelemetryBackdrop: View {
    let color: Color

    private static let baseColors: [Color] = [
        Color(hex: "#101720"), Color(hex: "#0C1219"), Color(hex: "#0A1314")
    ]

    var body: some View {
        Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size)
            context.fill(Path(rect), with: .linearGradient(
                Gradient(colors: Self.baseColors),
                startPoint: .zero,
                endPoint: CGPoint(x: size.width, y: size.height)
            ))
            context.fill(Path(rect), with: .linearGradient(
                Gradient(colors: [color.opacity(0.14), color.opacity(0.03), .clear]),
                startPoint: CGPoint(x: size.width, y: 0),
                endPoint: CGPoint(x: size.width * 0.25, y: size.height * 0.9)
            ))
            let step: CGFloat = 24
            var grid = Path()
            var gx = step
            while gx < size.width {
                grid.move(to: CGPoint(x: gx, y: 0))
                grid.addLine(to: CGPoint(x: gx, y: size.height))
                gx += step
            }
            var gy = step
            while gy < size.height {
                grid.move(to: CGPoint(x: 0, y: gy))
                grid.addLine(to: CGPoint(x: size.width, y: gy))
                gy += step
            }
            context.stroke(grid, with: .color(Color.white.opacity(0.028)), lineWidth: 0.75)

            var topRim = Path()
            topRim.move(to: CGPoint(x: 20, y: 0.5))
            topRim.addLine(to: CGPoint(x: size.width - 20, y: 0.5))
            context.stroke(topRim, with: .linearGradient(
                Gradient(colors: [.clear, color.opacity(0.36), Color.white.opacity(0.16), .clear]),
                startPoint: CGPoint(x: 20, y: 0.5),
                endPoint: CGPoint(x: size.width - 20, y: 0.5)
            ), lineWidth: 1)
        }
    }
}

/// A card in a colour (the Notetaker's, a setup to do): Obsidian Slate blueprint telemetry surface.
struct HubGlowCard<Content: View>: View {
    let color: Color
    var padding: CGFloat = 20
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content() }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(HubStaticTelemetryBackdrop(color: color).allowsHitTesting(false))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(color.opacity(0.18)))
    }
}

/// An empty page: a Sandroid asleep, and a line.
struct HubEmptyState: View {
    let text: String
    var state: BotState = .sleeping
    var color = "#34D399"

    var body: some View {
        VStack(spacing: 10) {
            HubLiveSandroid(color: color, size: 54, state: state)
                .frame(height: 54)
            Text(text)
                .font(.system(size: 13.5))
                .foregroundColor(HubTheme.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 380)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 22)
    }
}
#endif
