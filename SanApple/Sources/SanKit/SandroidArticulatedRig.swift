import Foundation
import CoreGraphics
import QuartzCore
import SwiftUI

/// Pure-math 60fps Articulated Skeletal Pose for Sandroid (ports 1:1 across SwiftUI, Jetpack Compose, and TypeScript).
/// Drives 2-segment articulated arms (shoulder + elbow + hand), 2-segment articulated legs
/// (hip + knee + ankle/boot), torso lean, head tilt, trailing spring antennae, chest core pulse, and jetpack flames.
struct SandroidRigPose {
    var rx: CGFloat = 0          // root X shift (in units of R)
    var ry: CGFloat = 0          // root Y shift (in units of R)
    var rot: CGFloat = 0         // root rotation (radians)
    var sx: CGFloat = 1
    var sy: CGFloat = 1
    var torsoRot: CGFloat = 0    // radians
    var headRot: CGFloat = 0     // radians
    var antL: CGFloat = 0        // radians
    var antR: CGFloat = 0        // radians
    var armL: CGFloat = 0.24     // radians (+ swings left arm outward/up)
    var elbowL: CGFloat = -0.38  // radians (- bends left forearm inward)
    var armR: CGFloat = -0.24    // radians (- swings right arm outward/up)
    var elbowR: CGFloat = 0.38   // radians (+ bends right forearm inward)
    var legL: CGFloat = 0.08     // radians
    var kneeL: CGFloat = -0.10   // radians
    var footL: CGFloat = 0       // radians
    var legR: CGFloat = -0.08    // radians
    var kneeR: CGFloat = 0.10    // radians
    var footR: CGFloat = 0       // radians
    var coreScale: CGFloat = 1
    var coreOpacity: Double = 0.92
    var jetActive: Bool = false
    var jetScale: CGFloat = 1
}

private extension CGFloat {
    var rad: CGFloat { self * .pi / 180 }
}

private extension Double {
    var rad: CGFloat { CGFloat(self) * .pi / 180 }
}

private extension Int {
    var rad: CGFloat { CGFloat(self) * .pi / 180 }
}

/// Pre-resolved static palette for `BotEngine`'s articulated & compact droid renderers
/// (zero per-frame hex parsing on the SwiftUI Canvas hot path).
private enum SandroidRigPalette {
    static let shellTopDefault = Color(hex: "#65D6A0")
    static let shellMidDefault = Color(hex: "#49C08A")
    static let shellDeepDefault = Color(hex: "#38AE78")
    static let pumpkinTop = Color(hex: "#FFA94D")
    static let pumpkinMid = Color(hex: "#F76707")
    static let pumpkinDeep = Color(hex: "#D9480F")
    static let strokeBase = Color(hex: "#153E30")
    static let ledApproval = Color(hex: "#FBBF24")
    static let ledQuestion = Color(hex: "#60A5FA")
    static let ledError = Color(hex: "#F87171")
    static let ledDizzy = Color(hex: "#F472B6")
    static let ledMint = Color(hex: "#BCFFD9")
    static let jetOuter = Color(hex: "#FF7A1A")
    static let jetInner = Color(hex: "#FFF3C4")
    static let santaCoat = Color(hex: "#B91C1C")
    static let santaCap = Color(hex: "#DC2626")
    static let santaCapStroke = Color(hex: "#7F1D1D")
    static let santaTrim = Color(hex: "#F8FAFC")
    static let partySuit = Color(hex: "#1E293B")
    static let partyBow = Color(hex: "#F59E0B")
    static let partyCone = Color(hex: "#0F766E")
    static let partyTop = Color(hex: "#FBBF24")
    static let dailyTee = Color(hex: "#0F5237")
    static let dailyStripe = Color(hex: "#F2ECD9")
    static let visorTop = Color(hex: "#0A241E")
    static let visorBottom = Color(hex: "#102E26")
}

@MainActor
extension BotEngine {
    /// True when Sandroid draws the full 2-segment articulated body (LOD 1: Expanded Island, Wardrobe, Desktop).
    func usesArticulatedBody(R: CGFloat) -> Bool {
        !isMini && R >= 15 && morph < 0.35
    }

    /// True when Sandroid draws the crisp bot-sandroid Head & Bust (LOD 2: Compact Wing, Hub Sidebar) or Micro Head (LOD 3).
    func usesDroidRenderer(R: CGFloat) -> Bool {
        morph < 0.35
    }

    /// Head center Y offset (in local canvas points relative to `cy`) when using LOD 1/2 droid renderer.
    func articulatedHeadOffsetY(R: CGFloat) -> CGFloat {
        if usesArticulatedBody(R: R) { return -R * (42.0 / 62.0) }
        if !isMini && R >= 7 { return -R * 0.14 }
        return 0
    }

    /// Head scale factor relative to `R` so existing face/hat accessories fit Sandroid's head cleanly.
    func articulatedHeadRadius(R: CGFloat) -> CGFloat {
        if usesArticulatedBody(R: R) { return R * (40.0 / 62.0) }
        if !isMini && R >= 7 { return R * 0.84 }
        return R * 0.90
    }

    /// Outfits drawn natively in authentic `bot-sandroid` vector style inside the droid renderer.
    func usesNativeDroidHeadwear(outfit: Outfit) -> Bool {
        outfit == .santaHat || outfit == .partyHat
    }

    /// Solves the live 60fps skeletal pose from `BotEngine`'s state, wave, dance, listen, and bounce signals.
    func solveArticulatedPose(now: Double) -> SandroidRigPose {
        let t = CGFloat(now - t0)
        var p = SandroidRigPose()
        p.coreScale = 0.94 + 0.12 * (0.5 + 0.5 * sin(t * 2.9))
        p.coreOpacity = Double(0.80 + 0.20 * (0.5 + 0.5 * sin(t * 2.9)))

        let isWaving = now >= waveStart && waveStart > 0 && now < waveUntil
        let isJumping = oy < -0.08

        if isWaving {
            let wt = CGFloat(now - waveStart)
            let hop = max(0, sin(wt * 5.6))
            let crouch = max(0, -sin(wt * 5.6))
            p.ry = -hop * 0.18 + crouch * 0.06
            p.sx = 1 + crouch * 0.05 - hop * 0.04
            p.sy = 1 - crouch * 0.05 + hop * 0.05
            p.torsoRot = (-5 + sin(wt * 5.6) * 3.5).rad
            p.headRot = (-8 + sin(wt * 5.6 - 0.4) * 5).rad
            // Right arm raised high waving vigorously at the elbow!
            p.armR = (-132 + sin(wt * 12.0) * 12).rad
            p.elbowR = (10 + sin(wt * 12.0 - 0.55) * 38).rad
            // Left arm counter-swings with bent elbow
            p.armL = (30 + sin(wt * 5.6) * 18).rad
            p.elbowL = (-36 - hop * 18).rad
            // Springy knee-bend legs + happy kick
            p.legL = (8 + crouch * 12 + hop * 12).rad
            p.kneeL = (-10 - crouch * 24 - hop * 18).rad
            p.footL = (crouch * 12).rad
            p.legR = (-8 - crouch * 12 - hop * 14).rad
            p.kneeR = (10 + crouch * 24 + hop * 22).rad
            p.footR = (-crouch * 12).rad
            p.antL = (-10 + sin(wt * 12.0 - 0.8) * 11).rad
            p.antR = (10 + sin(wt * 12.0 - 0.8) * 11).rad
            return p
        }

        if dancingLevel > 0.05 {
            let l = dancingLevel
            let beat = CGFloat(now) * 112 / 60 * .pi
            let s = sin(beat)
            let bounce = abs(s)
            p.rx = s * 0.14 * l
            p.ry = (-bounce * 0.16 + 0.03) * l
            p.rot = (s * 7.5 * l).rad
            p.torsoRot = (-s * 6.0 * l).rad
            p.headRot = ((s * 9.0 + sin(beat * 2) * 3.0) * l).rad
            p.armL = (42 + s * 62).rad * l + 16.rad * (1 - l)
            p.elbowL = (-46 - cos(beat) * 36).rad * l - 22.rad * (1 - l)
            p.armR = (-42 + s * 62).rad * l - 16.rad * (1 - l)
            p.elbowR = (46 - cos(beat) * 36).rad * l + 22.rad * (1 - l)
            let dipL = max(0, s), dipR = max(0, -s)
            p.legL = ((10 + dipL * 18 - dipR * 12) * l).rad
            p.kneeL = ((-12 - dipL * 34) * l).rad
            p.footL = (dipL * 20 * l).rad
            p.legR = ((-10 - dipR * 18 + dipL * 12) * l).rad
            p.kneeR = ((12 + dipR * 34) * l).rad
            p.footR = (-dipR * 20 * l).rad
            p.antL = ((-s * 18 - 8) * l).rad
            p.antR = ((-s * 18 + 8) * l).rad
            p.jetActive = l > 0.35
            p.jetScale = 0.85 + abs(sin(t * 26)) * 0.40
            return p
        }

        if listenHandRaise > 0.05 {
            let h = listenHandRaise
            let sway = sin(t * 2.6)
            p.torsoRot = (-5 * h + sway * 2).rad
            p.headRot = (-9 * h + sway * 3).rad
            p.armR = (-118 * h - 16 * (1 - h)).rad
            p.elbowR = (76 * h + 20 * (1 - h)).rad
            p.armL = (22 + sway * 8).rad
            p.elbowL = (-36 - sway * 6).rad
            p.legL = (6 + max(0, sway) * 6).rad
            p.kneeL = (-8 - max(0, sway) * 12).rad
            p.legR = (-6 - max(0, -sway) * 6).rad
            p.kneeR = (8 + max(0, -sway) * 12).rad
            p.antL = (-8 - sway * 8).rad
            p.antR = (8 + sway * 8).rad
            return p
        }

        if isJumping {
            let hover = sin(t * 6.0)
            p.armL = (48 + hover * 10).rad
            p.elbowL = (-32 + sin(t * 8) * 10).rad
            p.armR = (-48 - hover * 10).rad
            p.elbowR = (32 - sin(t * 8) * 10).rad
            p.legL = (16 + sin(t * 6) * 8).rad
            p.kneeL = (-32 + sin(t * 6 - 0.6) * 10).rad
            p.footL = 16.rad
            p.legR = (-16 + cos(t * 6) * 8).rad
            p.kneeR = (32 + cos(t * 6 - 0.6) * 10).rad
            p.footR = (-16).rad
            p.antL = (-18 - hover * 8).rad
            p.antR = (18 + hover * 8).rad
            p.jetActive = true
            p.jetScale = 0.85 + abs(sin(t * 28)) * 0.45
            return p
        }

        if walkStride > 0.05 {
            let w = min(1, walkStride)
            let cycle = t * 7.8
            let s = sin(cycle)
            let c = cos(cycle)
            let dir: CGFloat = walkDir >= 0 ? 1 : -1
            let bob = abs(s)
            p.ry = -bob * 0.09 * w
            p.rot = (dir * 4.5 * w).rad
            p.torsoRot = ((dir * 5.0 + s * 3.5) * w).rad
            p.headRot = ((-dir * 3.0 + c * 3.0) * w).rad
            // Opposite arm-to-leg natural pendulum swing
            p.armL = ((14 - s * 32) * w + 16 * (1 - w)).rad
            p.elbowL = ((-28 - max(0, -s) * 26) * w - 24 * (1 - w)).rad
            p.armR = ((-14 - s * 32) * w - 16 * (1 - w)).rad
            p.elbowR = ((28 + max(0, s) * 26) * w + 24 * (1 - w)).rad
            // Alternating hip swing + trailing knee flex + foot roll
            p.legL = (s * 28 * w).rad
            p.kneeL = ((-max(0, -c) * 40 - 6) * w).rad
            p.footL = ((max(0, -c) * 18 - s * 8) * w).rad
            p.legR = (-s * 28 * w).rad
            p.kneeR = ((max(0, c) * 40 + 6) * w).rad
            p.footR = ((-max(0, c) * 18 + s * 8) * w).rad
            p.antL = ((-10 - dir * 8 - s * 9) * w).rad
            p.antR = ((10 - dir * 8 - s * 9) * w).rad
            return p
        }

        switch state {
        case .working:
            let alt = sin(t * 11.0)
            p.ry = -abs(sin(t * 5.5)) * 0.07
            p.torsoRot = (sin(t * 4.5) * 2.5).rad
            p.headRot = (4 + sin(t * 5.5) * 3.0).rad
            // Rapid alternating typing arms with bent elbows
            p.armL = (-14 + alt * 15).rad
            p.elbowL = (-64 - alt * 26).rad
            p.armR = (14 + alt * 15).rad
            p.elbowR = (64 - alt * 26).rad
            // Right boot tapping rhythmically while working
            let tap = max(0, sin(t * 7.0))
            p.legL = 5.rad; p.kneeL = (-8).rad
            p.legR = (-6 - tap * 10).rad
            p.kneeR = (10 + tap * 18).rad
            p.footR = (-tap * 18).rad
            p.antL = (-6 + alt * 6).rad
            p.antR = (6 - alt * 6).rad

        case .thinking, .searching, .question:
            let sway = sin(t * 2.2)
            p.rx = (-0.05 + sway * 0.04)
            p.ry = sway * 0.03
            p.torsoRot = (-4 + sway * 2.5).rad
            p.headRot = (-10 + sin(t * 1.9) * 6.0).rad
            // Right hand raised to chin pondering, left hand resting on hip
            p.armR = (-52 + sin(t * 3.2) * 5).rad
            p.elbowR = (108 + sin(t * 4.5) * 8).rad
            p.armL = (28 + sway * 5).rad
            p.elbowL = (-58 - sway * 6).rad
            p.legL = 4.rad; p.kneeL = (-6).rad
            p.legR = (-12 + sway * 4).rad; p.kneeR = (18 - sway * 5).rad; p.footR = (-6).rad
            p.antL = (-8 + sin(t * 2.5) * 9).rad
            p.antR = (12 + cos(t * 2.5) * 9).rad

        case .approval:
            let b = max(0, sin(t * 6.4))
            let c = max(0, -sin(t * 6.4))
            p.ry = -b * 0.18 + c * 0.06
            p.sx = 1 + c * 0.07 - b * 0.05
            p.sy = 1 - c * 0.07 + b * 0.06
            p.armL = (76 + b * 48).rad; p.elbowL = (-24 + sin(t * 12) * 24).rad
            p.armR = (-76 - b * 48).rad; p.elbowR = (24 - sin(t * 12) * 24).rad
            p.legL = (8 + c * 14 + b * 12).rad; p.kneeL = (-10 - c * 24 - b * 18).rad
            p.legR = (-8 - c * 14 - b * 12).rad; p.kneeR = (10 + c * 24 + b * 18).rad
            p.headRot = (sin(t * 6.4) * 5).rad
            p.antL = (-14 - b * 12).rad; p.antR = (14 + b * 12).rad

        case .finished:
            let s = sin(t * 5.6)
            let hop = max(0, s), dip = max(0, -s)
            p.ry = -hop * 0.17 + dip * 0.05
            p.rot = (sin(t * 2.8) * 5).rad
            p.headRot = (sin(t * 2.8 - 0.3) * 6).rad
            p.armL = (95 + sin(t * 8.4) * 24).rad; p.elbowL = (-26 - cos(t * 8.4) * 22).rad
            p.armR = (-95 - sin(t * 8.4) * 24).rad; p.elbowR = (26 + cos(t * 8.4) * 22).rad
            let kickL = max(0, sin(t * 5.6)), kickR = max(0, -sin(t * 5.6))
            p.legL = (8 + kickL * 20).rad; p.kneeL = (-10 - kickL * 28).rad
            p.legR = (-8 - kickR * 20).rad; p.kneeR = (10 + kickR * 28).rad
            p.antL = (-12 - hop * 12).rad; p.antR = (12 + hop * 12).rad

        case .dizzy:
            let w = t * 4.8
            let s = sin(w)
            p.rx = s * 0.13
            p.rot = (s * 12).rad
            p.headRot = (cos(w) * 14).rad
            p.armL = (55 + s * 42).rad; p.elbowL = (-30 + cos(w) * 35).rad
            p.armR = (-55 + s * 42).rad; p.elbowR = (30 + cos(w) * 35).rad
            p.legL = (12 - s * 18).rad; p.kneeL = (-16 - abs(s) * 20).rad
            p.legR = (-12 - s * 18).rad; p.kneeR = (16 + abs(s) * 20).rad
            p.antL = (-s * 24).rad; p.antR = (-s * 24).rad

        case .error:
            let sh = sin(t * 16.0)
            let st = sin(t * 6.5)
            p.rx = sh * 0.06
            p.rot = (sh * 3).rad
            p.headRot = (-sh * 4).rad
            p.armL = (34 + sh * 14).rad; p.elbowL = (-68 - abs(sh) * 18).rad
            p.armR = (-34 + sh * 14).rad; p.elbowR = (68 + abs(sh) * 18).rad
            p.legL = (6 + max(0, st) * 14).rad; p.kneeL = (-8 - max(0, st) * 26).rad
            p.legR = (-6 - max(0, -st) * 14).rad; p.kneeR = (8 + max(0, -st) * 26).rad
            p.antL = (-16 + sh * 10).rad; p.antR = (16 + sh * 10).rad

        case .sleeping, .ratelimit:
            let br = sin(t * 1.8)
            p.ry = 0.06 + br * 0.04
            p.sx = 1 + br * 0.03
            p.sy = 1 - br * 0.03
            p.torsoRot = (3 + br * 2).rad
            p.headRot = (10 + br * 4.5).rad
            p.armL = (8 + br * 4).rad; p.elbowL = (-16 - br * 5).rad
            p.armR = (-8 - br * 4).rad; p.elbowR = (16 + br * 5).rad
            p.legL = 8.rad; p.kneeL = (-16).rad; p.footL = 8.rad
            p.legR = (-8).rad; p.kneeR = 16.rad; p.footR = (-8).rad
            p.antL = (-14 - br * 5).rad; p.antR = (14 + br * 5).rad

        case .idle:
            // Lively, relaxed articulated idle: weight shift, alternating knee flex,
            // smooth opposing arm/elbow swing, gentle head curiosity, trailing spring antennae!
            let sw = sin(t * 1.9)
            let br = sin(t * 3.8)
            let shiftL = max(0, sw), shiftR = max(0, -sw)
            p.rx = sw * 0.055
            p.ry = -br * 0.045 + abs(sw) * 0.02
            p.torsoRot = (sw * 2.8).rad
            p.headRot = (-sw * 4.2 + sin(t * 1.1) * 3.5).rad
            p.armL = (16 + sw * 15 + br * 4).rad
            p.elbowL = (-24 - shiftL * 18 - br * 6).rad
            p.armR = (-16 + sw * 15 - br * 4).rad
            p.elbowR = (24 + shiftR * 18 + br * 6).rad
            p.legL = (5 + shiftL * 9 - shiftR * 4).rad
            p.kneeL = (-6 - shiftL * 16).rad
            p.footL = (shiftL * 8).rad
            p.legR = (-5 - shiftR * 9 + shiftL * 4).rad
            p.kneeR = (6 + shiftR * 16).rad
            p.footR = (-shiftR * 8).rad
            p.antL = (-6 - sin(t * 1.9 - 0.55) * 11).rad
            p.antR = (6 + sin(t * 1.9 - 0.35) * 11).rad
        }

        return p
    }

    /// Renders the full 2-segment articulated `bot-sandroid` droid (LOD 1) with exact prototype proportions:
    /// jade-green rounded head + pine visor + glowing LED face + full torso with pulsing chest core +
    /// 2-segment articulated shoulders/elbows/hands + 2-segment articulated hips/knees/boots.
    func drawArticulatedDroid(context: GraphicsContext, size: CGSize, R: CGFloat, cx: CGFloat, cy: CGFloat) {
        let now = CACurrentMediaTime()
        let pose = solveArticulatedPose(now: now)
        let alpha = Double(max(0, 1 - morph * 2.6))
        guard alpha > 0.01 else { return }

        // Exact prototype coordinate unit (maps 182x238 reference space cleanly inside canvasSize = 3.33*R!)
        let u = R / 62.0
        let isPumpkin = outfit == .pumpkin
        // Keep Sandroid's signature jade-green chassis ALWAYS unless showing a custom SanBot agent skin or pumpkin!
        let customBase: (CGFloat, CGFloat, CGFloat)? = (agentLook ? bodyColor : nil).flatMap { bc in
            guard let c = bc.components, c.count >= 3 else { return nil }
            return (c[0], c[1], c[2])
        }
        let shellTop = isPumpkin ? SandroidRigPalette.pumpkinTop : (customBase.map { colorFromTuple(mix3($0, (1, 1, 1), 0.22)) } ?? SandroidRigPalette.shellTopDefault)
        let shellMid = isPumpkin ? SandroidRigPalette.pumpkinMid : (customBase.map { colorFromTuple($0) } ?? SandroidRigPalette.shellMidDefault)
        let shellDeep = isPumpkin ? SandroidRigPalette.pumpkinDeep : (customBase.map { colorFromTuple(mix3($0, (0, 0, 0), 0.20)) } ?? SandroidRigPalette.shellDeepDefault)
        let graphite = Color(cgColor: SandroidConst.graphite)
        let strokeCol = SandroidRigPalette.strokeBase.opacity(0.95 * alpha)
        let silver = Color(cgColor: SandroidConst.trim)
        let ledCol: Color = {
            switch state {
            case .approval, .ratelimit: return SandroidRigPalette.ledApproval
            case .question: return SandroidRigPalette.ledQuestion
            case .error: return SandroidRigPalette.ledError
            case .dizzy: return SandroidRigPalette.ledDizzy
            default: return SandroidRigPalette.ledMint
            }
        }()
        let lw = max(1.0, 2.6 * u)

        // 1. Dynamic ground shadow (stays planted at floor, shrinks inversely with vertical jump lift)
        let floorY = cy + 92 * u
        let lift = max(0, -pose.ry * R - oy * R)
        let shScale = max(0.50, 1 - lift / (R * 1.8))
        var shPath = Path()
        let shW = 42 * u * shScale
        let shH = 6.5 * u * shScale
        shPath.addEllipse(in: CGRect(x: cx + pose.rx * R - shW, y: floorY - shH, width: shW * 2, height: shH * 2))
        context.fill(shPath, with: .color(Color.black.opacity(0.28 * Double(shScale) * alpha)))

        // 2. Character Root Transform (centered cleanly at torso waist)
        var root = context
        root.translateBy(x: cx + pose.rx * R, y: cy + pose.ry * R)
        if tilt + pose.rot != 0 { root.rotate(by: .radians(tilt + pose.rot)) }
        root.scaleBy(x: sx * pose.sx, y: sy * pose.sy)

        // 3. Jetpack Flames (behind torso/legs when jumping or dancing)
        if pose.jetActive {
            var jetCtx = root
            jetCtx.translateBy(x: 0, y: 52 * u)
            jetCtx.scaleBy(x: 1, y: pose.jetScale)
            for sd in [-1.0, 1.0] {
                let s = CGFloat(sd)
                var outer = Path()
                outer.move(to: CGPoint(x: s * 22 * u, y: 0))
                outer.addLine(to: CGPoint(x: s * 34 * u, y: 42 * u))
                outer.addLine(to: CGPoint(x: s * 11 * u, y: 9 * u))
                outer.closeSubpath()
                jetCtx.fill(outer, with: .color(SandroidRigPalette.jetOuter.opacity(0.92 * alpha)))

                var inner = Path()
                inner.move(to: CGPoint(x: s * 21 * u, y: 2 * u))
                inner.addLine(to: CGPoint(x: s * 27 * u, y: 27 * u))
                inner.addLine(to: CGPoint(x: s * 14 * u, y: 9 * u))
                inner.closeSubpath()
                jetCtx.fill(inner, with: .color(SandroidRigPalette.jetInner.opacity(0.96 * alpha)))
            }
        }

        // 4. Articulated 2-Segment Legs: Hip (+48*u) -> Thigh -> Silver Knee -> Shin -> Ankle/Boot
        func drawLeg(hipX: CGFloat, hipRot: CGFloat, kneeRot: CGFloat, footRot: CGFloat, isLeft: Bool) {
            var leg = root
            leg.translateBy(x: hipX, y: 48 * u)
            leg.rotate(by: .radians(hipRot))

            let thigh = Path(roundedRect: CGRect(x: -8.5 * u, y: -5 * u, width: 17 * u, height: 24 * u), cornerRadius: 8.5 * u)
            leg.fill(thigh, with: .color(shellDeep.opacity(alpha)))
            leg.stroke(thigh, with: .color(strokeCol), lineWidth: lw)

            leg.translateBy(x: 0, y: 17 * u)
            leg.rotate(by: .radians(kneeRot))

            let shin = Path(roundedRect: CGRect(x: -7.5 * u, y: -4 * u, width: 15 * u, height: 21 * u), cornerRadius: 7.5 * u)
            leg.fill(shin, with: .color(shellDeep.opacity(alpha)))
            leg.stroke(shin, with: .color(strokeCol), lineWidth: lw)

            let kneeBall = Path(ellipseIn: CGRect(x: -5 * u, y: -5 * u, width: 10 * u, height: 10 * u))
            leg.fill(kneeBall, with: .color(silver.opacity(alpha)))
            leg.stroke(kneeBall, with: .color(strokeCol), lineWidth: lw * 0.85)

            leg.translateBy(x: 0, y: 15 * u)
            leg.rotate(by: .radians(footRot))
            let bx: CGFloat = isLeft ? -13.5 * u : -12.5 * u
            let boot = Path(roundedRect: CGRect(x: bx, y: -2 * u, width: 26 * u, height: 13.5 * u), cornerRadius: 6.5 * u)
            leg.fill(boot, with: .color(graphite.opacity(alpha)))
            leg.stroke(boot, with: .color(strokeCol), lineWidth: lw)
            let sole = Path(roundedRect: CGRect(x: bx + 1.5 * u, y: 8.8 * u, width: 23 * u, height: 3.2 * u), cornerRadius: 1.6 * u)
            leg.fill(sole, with: .color(silver.opacity(alpha)))
        }
        drawLeg(hipX: -12 * u, hipRot: pose.legL, kneeRot: pose.kneeL, footRot: pose.footL, isLeft: true)
        drawLeg(hipX: 12 * u, hipRot: pose.legR, kneeRot: pose.kneeR, footRot: pose.footR, isLeft: false)

        // 5. Articulated Torso (y = -8*u .. +54*u) + Attached Shoulders & Head
        var torso = root
        torso.translateBy(x: 0, y: 48 * u)
        torso.rotate(by: .radians(pose.torsoRot))
        torso.translateBy(x: 0, y: -48 * u)

        // 5a. Articulated 2-Segment Arms: Shoulder (±36*u, +4*u) -> Upper Arm -> Silver Elbow -> Forearm -> Graphite Hand
        func drawArm(shX: CGFloat, shRot: CGFloat, elRot: CGFloat) {
            var arm = torso
            arm.translateBy(x: shX, y: 4 * u)
            arm.rotate(by: .radians(shRot))

            let upper = Path(roundedRect: CGRect(x: -8 * u, y: -6 * u, width: 16 * u, height: 27 * u), cornerRadius: 8 * u)
            arm.fill(upper, with: .color(shellDeep.opacity(alpha)))
            arm.stroke(upper, with: .color(strokeCol), lineWidth: lw)

            let shPin = Path(ellipseIn: CGRect(x: -3.8 * u, y: -3.8 * u, width: 7.6 * u, height: 7.6 * u))
            arm.fill(shPin, with: .color(silver.opacity(alpha)))

            arm.translateBy(x: 0, y: 19 * u)
            arm.rotate(by: .radians(elRot))

            let forearm = Path(roundedRect: CGRect(x: -7.2 * u, y: -4 * u, width: 14.4 * u, height: 23 * u), cornerRadius: 7.2 * u)
            arm.fill(forearm, with: .color(shellDeep.opacity(alpha)))
            arm.stroke(forearm, with: .color(strokeCol), lineWidth: lw)

            let elBall = Path(ellipseIn: CGRect(x: -4.8 * u, y: -4.8 * u, width: 9.6 * u, height: 9.6 * u))
            arm.fill(elBall, with: .color(silver.opacity(alpha)))
            arm.stroke(elBall, with: .color(strokeCol), lineWidth: lw * 0.85)

            let hand = Path(roundedRect: CGRect(x: -7.2 * u, y: 13 * u, width: 14.4 * u, height: 12.5 * u), cornerRadius: 6.2 * u)
            arm.fill(hand, with: .color(graphite.opacity(alpha)))
            arm.stroke(hand, with: .color(strokeCol), lineWidth: lw)
            let cuff = Path(roundedRect: CGRect(x: -5.2 * u, y: 12.2 * u, width: 10.4 * u, height: 2.4 * u), cornerRadius: 1.2 * u)
            arm.fill(cuff, with: .color(silver.opacity(alpha)))
        }
        drawArm(shX: -36 * u, shRot: pose.armL, elRot: pose.elbowL)
        drawArm(shX: 36 * u, shRot: pose.armR, elRot: pose.elbowR)

        // 5b. Torso Shell + Authentic bot-sandroid Outfit Cloth + Pulsing Chest Core + 3 Silver Bars
        let torsoRect = CGRect(x: -31 * u, y: -8 * u, width: 62 * u, height: 62 * u)
        let torsoPath = Path(roundedRect: torsoRect, cornerRadius: 17 * u)
        torso.fill(torsoPath, with: .linearGradient(
            Gradient(colors: [shellTop.opacity(alpha), shellMid.opacity(alpha), shellDeep.opacity(alpha)]),
            startPoint: CGPoint(x: 0, y: torsoRect.minY),
            endPoint: CGPoint(x: 0, y: torsoRect.maxY)
        ))
        if outfit == .santaHat {
            let coat = Path(roundedRect: CGRect(x: -30.5 * u, y: -6 * u, width: 61 * u, height: 57 * u), cornerRadius: 16 * u)
            torso.fill(coat, with: .color(SandroidRigPalette.santaCoat.opacity(alpha)))
            let trim = Path(roundedRect: CGRect(x: -29 * u, y: 34 * u, width: 58 * u, height: 6 * u), cornerRadius: 2.5 * u)
            torso.fill(trim, with: .color(SandroidRigPalette.santaTrim.opacity(alpha)))
        } else if outfit == .partyHat {
            let suit = Path(roundedRect: CGRect(x: -30.5 * u, y: -6 * u, width: 61 * u, height: 57 * u), cornerRadius: 16 * u)
            torso.fill(suit, with: .color(SandroidRigPalette.partySuit.opacity(alpha)))
            var bow = Path()
            bow.move(to: CGPoint(x: -13 * u, y: -2 * u))
            bow.addLine(to: CGPoint(x: 0, y: 6 * u))
            bow.addLine(to: CGPoint(x: 13 * u, y: -2 * u))
            bow.addLine(to: CGPoint(x: 13 * u, y: 10 * u))
            bow.addLine(to: CGPoint(x: 0, y: 2 * u))
            bow.addLine(to: CGPoint(x: -13 * u, y: 10 * u))
            bow.closeSubpath()
            torso.fill(bow, with: .color(SandroidRigPalette.partyBow.opacity(alpha)))
        } else if outfit == .none && !agentLook {
            // Classic bot-sandroid Daily Tee dark emerald tunic with cream stripes
            let tee = Path(roundedRect: CGRect(x: -30.5 * u, y: -6 * u, width: 61 * u, height: 56 * u), cornerRadius: 16 * u)
            torso.fill(tee, with: .color(SandroidRigPalette.dailyTee.opacity(0.95 * alpha)))
            let s1 = Path(roundedRect: CGRect(x: -29 * u, y: 32 * u, width: 58 * u, height: 5.5 * u), cornerRadius: 1.5 * u)
            let s2 = Path(roundedRect: CGRect(x: -29 * u, y: 40.5 * u, width: 58 * u, height: 2.8 * u), cornerRadius: 1 * u)
            torso.fill(s1, with: .color(SandroidRigPalette.dailyStripe.opacity(0.92 * alpha)))
            torso.fill(s2, with: .color(SandroidRigPalette.dailyStripe.opacity(0.92 * alpha)))
        }
        torso.stroke(torsoPath, with: .color(strokeCol), lineWidth: lw)

        // Brushed silver core bezel + glowing pulsing mint LED core (100% visible below head!)
        let coreY: CGFloat = 18 * u
        let coreRing = Path(ellipseIn: CGRect(x: -11.5 * u, y: coreY - 11.5 * u, width: 23 * u, height: 23 * u))
        torso.fill(coreRing, with: .color(silver.opacity(alpha)))
        torso.stroke(coreRing, with: .color(strokeCol), lineWidth: lw * 0.8)
        let cr = 7.4 * u * pose.coreScale
        let coreLed = Path(ellipseIn: CGRect(x: -cr, y: coreY - cr, width: cr * 2, height: cr * 2))
        torso.fill(coreLed, with: .color(ledCol.opacity(pose.coreOpacity * alpha)))
        // 3 brushed silver torso bars
        for bx in [-13.0, -3.0, 7.0] {
            let bar = Path(roundedRect: CGRect(x: CGFloat(bx) * u, y: 36 * u, width: 6 * u, height: 2.4 * u), cornerRadius: 1.2 * u)
            torso.fill(bar, with: .color(silver.opacity(0.92 * alpha)))
        }

        // Graphite Neck Collar
        let neck = Path(roundedRect: CGRect(x: -10 * u, y: -15 * u, width: 20 * u, height: 11 * u), cornerRadius: 4 * u)
        torso.fill(neck, with: .color(graphite.opacity(alpha)))
        torso.stroke(neck, with: .color(strokeCol), lineWidth: lw * 0.85)

        // 6. Articulated Head pivoted at Neck (y = -12*u), Head Center at (0, -42*u)
        var head = torso
        head.translateBy(x: 0, y: -12 * u)
        head.rotate(by: .radians(pose.headRot))
        head.translateBy(x: 0, y: 12 * u)

        let headCy = articulatedHeadOffsetY(R: R) // -42 * u
        let headRx: CGFloat = 47 * u
        let headRy: CGFloat = 34 * u
        head.translateBy(x: 0, y: headCy)

        // 6a. Dual Trailing Spring Antennae with glowing mint LED orbs
        let antSway = sin(yaw) * headRx * 0.12
        for (sd, antRot) in [(-1.0, pose.antL), (1.0, pose.antR)] {
            let s = CGFloat(sd)
            var ant = head
            ant.translateBy(x: s * 25 * u + antSway * 0.4, y: -33 * u)
            ant.rotate(by: .radians(antRot))
            var stem = Path()
            stem.move(to: .zero)
            stem.addLine(to: CGPoint(x: s * 9 * u, y: -22 * u))
            ant.stroke(stem, with: .color(graphite.opacity(alpha)),
                       style: StrokeStyle(lineWidth: max(1.4, 4.4 * u), lineCap: .round))
            let orbR = max(1.8, 5.2 * u)
            let halo = Path(ellipseIn: CGRect(x: s * 9 * u - orbR * 1.65, y: -24 * u - orbR * 1.65, width: orbR * 3.3, height: orbR * 3.3))
            ant.fill(halo, with: .color(ledCol.opacity(0.28 * pose.coreOpacity * alpha)))
            let orb = Path(ellipseIn: CGRect(x: s * 9 * u - orbR, y: -24 * u - orbR, width: orbR * 2, height: orbR * 2))
            ant.fill(orb, with: .color(ledCol.opacity(alpha)))
            ant.stroke(orb, with: .color(graphite.opacity(0.85 * alpha)), lineWidth: max(0.8, 1.8 * u))
        }

        // 6b. Graphite Side Ear-Pods + Silver Accents
        let podW: CGFloat = 10 * u, podH: CGFloat = 28 * u
        for sd in [-1.0, 1.0] {
            let s = CGFloat(sd)
            let px = s * headRx - (s > 0 ? 2 * u : podW - 2 * u)
            let pod = Path(roundedRect: CGRect(x: px, y: -podH * 0.5 + 1 * u, width: podW, height: podH), cornerRadius: 5 * u)
            head.fill(pod, with: .color(graphite.opacity(alpha)))
            head.stroke(pod, with: .color(strokeCol), lineWidth: lw * 0.85)
            let trimBar = Path(roundedRect: CGRect(x: px + (s > 0 ? 4.5 * u : 1.5 * u), y: -podH * 0.28 + 1 * u, width: 3.6 * u, height: podH * 0.56), cornerRadius: 1.8 * u)
            head.fill(trimBar, with: .color(silver.opacity(alpha)))
        }

        // 6c. Glossy Jade Rounded-Box Head Shell (ALWAYS crisp jade green, never washed white/pink!)
        let headRect = CGRect(x: -headRx, y: -headRy, width: headRx * 2, height: headRy * 2)
        let headPath = Path(roundedRect: headRect, cornerRadius: 25 * u)
        head.fill(headPath, with: .linearGradient(
            Gradient(colors: [shellTop.opacity(alpha), shellMid.opacity(alpha), shellDeep.opacity(alpha)]),
            startPoint: CGPoint(x: 0, y: -headRy),
            endPoint: CGPoint(x: 0, y: headRy)
        ))
        // Subtle specular forehead highlight
        var gloss = Path()
        gloss.move(to: CGPoint(x: -29 * u, y: -28 * u))
        gloss.addQuadCurve(to: CGPoint(x: 29 * u, y: -28 * u), control: CGPoint(x: 0, y: -32 * u))
        head.stroke(gloss, with: .color(Color.white.opacity(0.38 * alpha)),
                    style: StrokeStyle(lineWidth: max(1.1, 2.8 * u), lineCap: .round))
        head.stroke(headPath, with: .color(strokeCol), lineWidth: lw)

        // 6d. Graphite Visor Bezel + Deep Pine Visor (#102E26) + Glass Sheen
        let px = sin(yaw) * headRx * 0.24
        let py = -sin(pitch) * headRy * 0.14
        let bw: CGFloat = 82 * u, bh: CGFloat = 41 * u
        let bx = -bw * 0.5 + px, by = -bh * 0.5 + 2.5 * u + py
        let bezel = Path(roundedRect: CGRect(x: bx, y: by, width: bw, height: bh), cornerRadius: 16 * u)
        head.fill(bezel, with: .color(graphite.opacity(alpha)))
        let vw: CGFloat = 76 * u, vh: CGFloat = 35 * u
        let vx = -vw * 0.5 + px, vy = -vh * 0.5 + 2.5 * u + py
        let visor = Path(roundedRect: CGRect(x: vx, y: vy, width: vw, height: vh), cornerRadius: 14 * u)
        head.fill(visor, with: .linearGradient(
            Gradient(colors: [SandroidRigPalette.visorTop.opacity(alpha), SandroidRigPalette.visorBottom.opacity(alpha)]),
            startPoint: CGPoint(x: vx, y: vy),
            endPoint: CGPoint(x: vx, y: vy + vh)
        ))
        let sheen = Path(roundedRect: CGRect(x: vx + 10 * u, y: vy + 4 * u, width: 26 * u, height: 5 * u), cornerRadius: 2.5 * u)
        head.fill(sheen, with: .color(Color.white.opacity(0.11 * alpha)))

        // 6e. Blush + All Existing LED Eyes + Cute Glowing Droid Smile
        let headR = articulatedHeadRadius(R: R)
        let blushVal = max(blush, moodHot * 0.75) * (1 - morph)
        if blushVal > 0.01 {
            var bCtx = head
            drawBlush(ctx: &bCtx, path: visor, rx: 38 * u, ry: 22 * u, R: headR, blush: blushVal)
        }
        var eyeCtx = head
        drawEyes(ctx: &eyeCtx, path: visor, R: headR, rx: 38 * u, ry: 22 * u)
        var smileCtx = head
        drawDroidSmile(ctx: &smileCtx, path: visor, R: headR, rx: 38 * u, ry: 22 * u, alpha: CGFloat(alpha))

        // 6f. Crisp native Sandroid headwear
        if outfit == .santaHat {
            var cap = Path()
            cap.move(to: CGPoint(x: -41 * u, y: -28 * u))
            cap.addQuadCurve(to: CGPoint(x: 45 * u, y: -35 * u), control: CGPoint(x: -3 * u, y: -72 * u))
            cap.addLine(to: CGPoint(x: 35 * u, y: -25 * u))
            cap.addQuadCurve(to: CGPoint(x: -37 * u, y: -25 * u), control: CGPoint(x: 1 * u, y: -46 * u))
            cap.closeSubpath()
            head.fill(cap, with: .color(SandroidRigPalette.santaCap.opacity(alpha)))
            head.stroke(cap, with: .color(SandroidRigPalette.santaCapStroke.opacity(alpha)), lineWidth: lw * 0.85)
            let brim = Path(roundedRect: CGRect(x: -45 * u, y: -34 * u, width: 88 * u, height: 11.5 * u), cornerRadius: 5.8 * u)
            head.fill(brim, with: .color(SandroidRigPalette.santaTrim.opacity(alpha)))
            let pom = Path(ellipseIn: CGRect(x: 36 * u, y: -44 * u, width: 17 * u, height: 17 * u))
            head.fill(pom, with: .color(SandroidRigPalette.santaTrim.opacity(alpha)))
        } else if outfit == .partyHat {
            var cone = Path()
            cone.move(to: CGPoint(x: 0, y: -68 * u))
            cone.addLine(to: CGPoint(x: -23 * u, y: -30 * u))
            cone.addLine(to: CGPoint(x: 23 * u, y: -30 * u))
            cone.closeSubpath()
            head.fill(cone, with: .color(SandroidRigPalette.partyCone.opacity(alpha)))
            head.stroke(cone, with: .color(SandroidRigPalette.partyBow.opacity(alpha)), lineWidth: lw)
            let top = Path(ellipseIn: CGRect(x: -5.5 * u, y: -73.5 * u, width: 11 * u, height: 11 * u))
            head.fill(top, with: .color(SandroidRigPalette.partyTop.opacity(alpha)))
        }
    }

    /// LOD 2 (Compact Wing / Hub Sidebar) & LOD 3 (Mini bots / Tray):
    /// Always renders the jade-green Sandroid head + glowing antennae + pine visor +
    /// (for LOD 2) upper emerald bust with pulsing chest core LED & crisp native headwear.
    func drawCompactOrMicroDroid(context: GraphicsContext, size: CGSize, R: CGFloat, cx: CGFloat, cy: CGFloat) {
        let now = CACurrentMediaTime()
        let pose = solveArticulatedPose(now: now)
        let alpha = Double(max(0, 1 - morph * 2.6))
        guard alpha > 0.01 else { return }

        let isBust = !isMini && R >= 7 // LOD 2: Compact Wing / Hub Sidebar
        let isPumpkin = outfit == .pumpkin && !isMini
        // Only integration mini-bots or custom SanBot agents tint the shell; main Sandroid stays signature jade green!
        let customBase: (CGFloat, CGFloat, CGFloat)? = ((isMini || agentLook) ? bodyColor : nil).flatMap { bc in
            guard let c = bc.components, c.count >= 3 else { return nil }
            return (c[0], c[1], c[2])
        }
        let shellTop = isPumpkin ? SandroidRigPalette.pumpkinTop : (customBase.map { colorFromTuple(mix3($0, (1, 1, 1), 0.22)) } ?? SandroidRigPalette.shellTopDefault)
        let shellMid = isPumpkin ? SandroidRigPalette.pumpkinMid : (customBase.map { colorFromTuple($0) } ?? SandroidRigPalette.shellMidDefault)
        let shellDeep = isPumpkin ? SandroidRigPalette.pumpkinDeep : (customBase.map { colorFromTuple(mix3($0, (0, 0, 0), 0.20)) } ?? SandroidRigPalette.shellDeepDefault)
        let graphite = Color(cgColor: SandroidConst.graphite)
        let strokeCol = SandroidRigPalette.strokeBase.opacity(0.95 * alpha)
        let silver = Color(cgColor: SandroidConst.trim)
        let ledCol: Color = {
            switch state {
            case .approval, .ratelimit: return SandroidRigPalette.ledApproval
            case .question: return SandroidRigPalette.ledQuestion
            case .error: return SandroidRigPalette.ledError
            case .dizzy: return SandroidRigPalette.ledDizzy
            default: return SandroidRigPalette.ledMint
            }
        }()

        let u = R / (isBust ? 46.0 : 44.0)
        let lw = max(0.9, 2.4 * u)

        var root = context
        root.translateBy(x: cx + pose.rx * R * 0.45, y: cy + pose.ry * R * 0.45)
        let rot = tilt + pose.rot * 0.5 + pose.headRot * 0.45
        if rot != 0 { root.rotate(by: .radians(rot)) }
        root.scaleBy(x: sx * pose.sx, y: sy * pose.sy)

        // LOD 2 (Compact Wing / Hub): Crisp upper bust + pulsing chest core LED + mini articulated shoulders
        if isBust {
            // Subtle stub shoulders/arms peeking on sides
            for (sd, shRot) in [(-1.0, pose.armL * 0.55), (1.0, pose.armR * 0.55)] {
                let s = CGFloat(sd)
                var arm = root
                arm.translateBy(x: s * 30 * u, y: 27 * u)
                arm.rotate(by: .radians(shRot))
                let sleeve = Path(roundedRect: CGRect(x: -6 * u, y: -4 * u, width: 12 * u, height: 18 * u), cornerRadius: 6 * u)
                arm.fill(sleeve, with: .color(shellDeep.opacity(alpha)))
                arm.stroke(sleeve, with: .color(strokeCol), lineWidth: lw)
            }
            // Rounded emerald upper torso + glowing chest core LED
            let bustRect = CGRect(x: -26 * u, y: 20 * u, width: 52 * u, height: 28 * u)
            let bustPath = Path(roundedRect: bustRect, cornerRadius: 12 * u)
            root.fill(bustPath, with: .linearGradient(
                Gradient(colors: [shellMid.opacity(alpha), shellDeep.opacity(alpha)]),
                startPoint: CGPoint(x: 0, y: bustRect.minY),
                endPoint: CGPoint(x: 0, y: bustRect.maxY)
            ))
            if outfit == .santaHat {
                let coat = Path(roundedRect: CGRect(x: -25 * u, y: 21 * u, width: 50 * u, height: 25 * u), cornerRadius: 11 * u)
                root.fill(coat, with: .color(SandroidRigPalette.santaCoat.opacity(alpha)))
            } else if outfit == .none && !agentLook {
                let tee = Path(roundedRect: CGRect(x: -25 * u, y: 21 * u, width: 50 * u, height: 25 * u), cornerRadius: 11 * u)
                root.fill(tee, with: .color(SandroidRigPalette.dailyTee.opacity(0.95 * alpha)))
            }
            root.stroke(bustPath, with: .color(strokeCol), lineWidth: lw)

            let coreY = 33 * u
            let ring = Path(ellipseIn: CGRect(x: -7.5 * u, y: coreY - 7.5 * u, width: 15 * u, height: 15 * u))
            root.fill(ring, with: .color(silver.opacity(alpha)))
            let cr = 4.8 * u * pose.coreScale
            let led = Path(ellipseIn: CGRect(x: -cr, y: coreY - cr, width: cr * 2, height: cr * 2))
            root.fill(led, with: .color(ledCol.opacity(pose.coreOpacity * alpha)))

            // Neck
            let neck = Path(roundedRect: CGRect(x: -8 * u, y: 15 * u, width: 16 * u, height: 7 * u), cornerRadius: 3 * u)
            root.fill(neck, with: .color(graphite.opacity(alpha)))
        }

        // Head group
        var head = root
        let headCy = isBust ? -7 * u : 2 * u
        head.translateBy(x: 0, y: headCy)
        let headRx: CGFloat = (isBust ? 44 : 46) * u
        let headRy: CGFloat = (isBust ? 31 : 33) * u

        // Dual glowing spring antennae
        let antSway = sin(yaw) * headRx * 0.12
        for (sd, antRot) in [(-1.0, pose.antL), (1.0, pose.antR)] {
            let s = CGFloat(sd)
            var ant = head
            ant.translateBy(x: s * 23 * u + antSway * 0.4, y: -headRy * 0.92)
            ant.rotate(by: .radians(antRot))
            var stem = Path()
            stem.move(to: .zero)
            stem.addLine(to: CGPoint(x: s * 8 * u, y: -19 * u))
            ant.stroke(stem, with: .color((isMini ? shellMid : graphite).opacity(alpha)),
                       style: StrokeStyle(lineWidth: max(1.2, (isMini ? 5.2 : 4.2) * u), lineCap: .round))
            let orbR = max(1.5, (isMini ? 5.4 : 4.8) * u)
            let orb = Path(ellipseIn: CGRect(x: s * 8 * u - orbR, y: -20.5 * u - orbR, width: orbR * 2, height: orbR * 2))
            ant.fill(orb, with: .color(ledCol.opacity(alpha)))
            if !isMini {
                ant.stroke(orb, with: .color(graphite.opacity(0.8 * alpha)), lineWidth: max(0.7, 1.4 * u))
            }
        }

        // Ear pods (LOD 2)
        if isBust {
            let podW: CGFloat = 8.5 * u, podH: CGFloat = 24 * u
            for sd in [-1.0, 1.0] {
                let s = CGFloat(sd)
                let px = s * headRx - (s > 0 ? 1.5 * u : podW - 1.5 * u)
                let pod = Path(roundedRect: CGRect(x: px, y: -podH * 0.5 + 1 * u, width: podW, height: podH), cornerRadius: 4 * u)
                head.fill(pod, with: .color(graphite.opacity(alpha)))
            }
        }

        // Glossy Jade Rounded-Box Head Shell
        let headRect = CGRect(x: -headRx, y: -headRy, width: headRx * 2, height: headRy * 2)
        let headPath = Path(roundedRect: headRect, cornerRadius: (isBust ? 22 : 24) * u)
        head.fill(headPath, with: .linearGradient(
            Gradient(colors: [shellTop.opacity(alpha), shellMid.opacity(alpha), shellDeep.opacity(alpha)]),
            startPoint: CGPoint(x: 0, y: -headRy),
            endPoint: CGPoint(x: 0, y: headRy)
        ))
        head.stroke(headPath, with: .color(strokeCol), lineWidth: lw)

        // Pine Visor + Luminous LED Eyes & Smile
        let px = sin(yaw) * headRx * 0.22
        let py = -sin(pitch) * headRy * 0.14
        let vw = headRx * 1.62, vh = headRy * 1.16
        let vx = -vw * 0.5 + px, vy = -vh * 0.5 + 2 * u + py
        let visor = Path(roundedRect: CGRect(x: vx, y: vy, width: vw, height: vh), cornerRadius: vh * 0.38)
        head.fill(visor, with: .linearGradient(
            Gradient(colors: [SandroidRigPalette.visorTop.opacity(alpha), SandroidRigPalette.visorBottom.opacity(alpha)]),
            startPoint: CGPoint(x: vx, y: vy),
            endPoint: CGPoint(x: vx, y: vy + vh)
        ))
        let eyeR = articulatedHeadRadius(R: R)
        var eyeCtx = head
        drawEyes(ctx: &eyeCtx, path: visor, R: eyeR, rx: vw * 0.48, ry: vh * 0.54)
        if isBust {
            var smileCtx = head
            drawDroidSmile(ctx: &smileCtx, path: visor, R: eyeR, rx: vw * 0.48, ry: vh * 0.54, alpha: CGFloat(alpha))
        }

        // Crisp native Sandroid headwear (Compact Wing LOD 2)
        if isBust && outfit == .santaHat {
            var cap = Path()
            cap.move(to: CGPoint(x: -36 * u, y: -24 * u))
            cap.addQuadCurve(to: CGPoint(x: 38 * u, y: -30 * u), control: CGPoint(x: -2 * u, y: -62 * u))
            cap.addLine(to: CGPoint(x: 30 * u, y: -21 * u))
            cap.addQuadCurve(to: CGPoint(x: -32 * u, y: -21 * u), control: CGPoint(x: 0, y: -38 * u))
            cap.closeSubpath()
            head.fill(cap, with: .color(SandroidRigPalette.santaCap.opacity(alpha)))
            let brim = Path(roundedRect: CGRect(x: -39 * u, y: -29 * u, width: 76 * u, height: 9.5 * u), cornerRadius: 4.8 * u)
            head.fill(brim, with: .color(SandroidRigPalette.santaTrim.opacity(alpha)))
            let pom = Path(ellipseIn: CGRect(x: 32 * u, y: -37 * u, width: 14 * u, height: 14 * u))
            head.fill(pom, with: .color(SandroidRigPalette.santaTrim.opacity(alpha)))
        } else if isBust && outfit == .partyHat {
            var cone = Path()
            cone.move(to: CGPoint(x: 0, y: -58 * u))
            cone.addLine(to: CGPoint(x: -19 * u, y: -25 * u))
            cone.addLine(to: CGPoint(x: 19 * u, y: -25 * u))
            cone.closeSubpath()
            head.fill(cone, with: .color(SandroidRigPalette.partyCone.opacity(alpha)))
            head.stroke(cone, with: .color(SandroidRigPalette.partyBow.opacity(alpha)), lineWidth: lw)
            let top = Path(ellipseIn: CGRect(x: -4.5 * u, y: -62.5 * u, width: 9 * u, height: 9 * u))
            head.fill(top, with: .color(SandroidRigPalette.partyTop.opacity(alpha)))
        }
    }
}
