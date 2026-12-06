import SwiftUI
import UIKit

/// Settings and About: how the iPhone is linked, the links Apple and people
/// look for, and the setup guide again.
struct AboutView: View {
    let link: PhoneLink
    @State private var showGuide = false
    @AppStorage(PhoneSettings.notifyDoneKey) private var notifyDone = true
    @AppStorage(PhoneSettings.sandroidSoundsKey) private var sandroidSounds = true
    @AppStorage(PhoneSettings.quietHoursKey) private var quietHours = false
    @AppStorage(PhoneSettings.quietFromKey) private var quietFrom = 22 * 60
    @AppStorage(PhoneSettings.quietToKey) private var quietTo = 8 * 60
    @AppStorage(SpotlightIndex.enabledKey) private var spotlight = true
    @AppStorage(SanDockBridge.enabledKey) private var sandock = false
    @State private var currentIcon = AppIconChoice.current

    private var sanDockLinked: Bool {
        if case .linked = SanDockBridge.shared.status { return true }
        return false
    }

    private var sandockStatus: String {
        switch SanDockBridge.shared.status {
        case .setup: return "No SanDock yet"
        case .off, .searching: return "Looking for it nearby…"
        case .connecting: return "Linking…"
        case .pairing: return "Type the code shown on SanDock"
        case .bluetoothOff: return "Bluetooth is off"
        case .unauthorized: return "Allow Bluetooth in Settings → SanDock"
        case .linked(let name): return "Linked to \(name)"
        }
    }

    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(short) (\(build))"
    }

    var body: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    SandroidLive(state: .idle)
                        .padding(6)
                        .frame(width: 64, height: 64)
                        .background(Color(white: 0.16), in: RoundedRectangle(cornerRadius: 16))
                    VStack(alignment: .leading, spacing: 6) {
                        Image("SanWordmark")
                            .resizable().scaledToFit()
                            .frame(height: 22)
                            .accessibilityLabel("SanDock")
                        Text("Version \(version)").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }

            Section {
                Toggle("Link with SanDock", isOn: $sandock)
                    .onChange(of: sandock) { _, on in SanDockBridge.shared.setEnabled(on) }
                if sandock {
                    LabeledContent("SanDock") {
                        Text(sandockStatus).foregroundStyle(sanDockLinked ? Color.secondary : Color.sandock)
                    }
                    if SanDockBridge.shared.status == .setup {
                        Button("Find SanDock") { SanDockBridge.shared.findSanDock() }
                    }
                    if let problem = SanDockBridge.shared.problem {
                        Text(problem).font(.footnote).foregroundStyle(.red).textSelection(.enabled)
                    }
                    if SanDockBridge.shared.knownName != nil {
                        Button("Forget this SanDock") { SanDockBridge.shared.forget() }
                    }
                }
            } header: {
                Label {
                    Text("SanDock")
                } icon: {
                    SanSign().foregroundStyle(Color.sandock).frame(width: 15, height: 15)
                }
            } footer: {
                Text("SanDock is the little screen with one button on the back of your iPhone. It shows what your agents are doing on your Mac, and its button allows a request or picks an answer without unlocking your iPhone. It stays linked with your iPhone locked, and on iOS 26 even after you close the app.")
            }

            Section("Connection") {
                LabeledContent("iCloud") {
                    Label(iCloudText, systemImage: link.status == .ready ? "checkmark.icloud" : "exclamationmark.icloud")
                        .foregroundStyle(link.status == .ready ? .green : .orange)
                }
                LabeledContent("Notifications") {
                    Text(link.notificationsAllowed == false ? "Off" : "On")
                        .foregroundStyle(link.notificationsAllowed == false ? .orange : .secondary)
                }
                LabeledContent("Live Activities") {
                    Text(LiveActivityLink.shared.activitiesEnabled ? "On" : "Off")
                        .foregroundStyle(LiveActivityLink.shared.activitiesEnabled ? Color.secondary : Color.orange)
                }
                if link.notificationsAllowed == false || !LiveActivityLink.shared.activitiesEnabled {
                    Button("Open iPhone Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }
                }
                Button("How to connect your Mac") { showGuide = true }
            }

            Section {
                Button(link.isDemo ? "Leave the demo" : "Try the demo") {
                    withAnimation {
                        if link.isDemo { Demo.stop(link) } else { Demo.start(link) }
                    }
                    Haptics.impact()
                }
            } footer: {
                Text(link.isDemo
                     ? "You're looking at sample agents and services. Leave the demo to see your Mac's again."
                     : "Sample agents, services and a command waiting for your OK, to see SanDock without a Mac. Nothing is sent or saved.")
            }


            Section {
                Toggle("When an agent finishes or fails", isOn: $notifyDone)
                Toggle("Sandroid's sounds", isOn: $sandroidSounds)
                    .onChange(of: sandroidSounds) { link.soundsChanged() }
                Toggle("Quiet hours", isOn: $quietHours)
                if quietHours {
                    DatePicker("From", selection: time($quietFrom), displayedComponents: .hourAndMinute)
                    DatePicker("To", selection: time($quietTo), displayedComponents: .hourAndMinute)
                }
            } header: {
                Text("Notifications")
            } footer: {
                Text(quietHours
                     ? "In the quiet hours, only what waits on you (a command to allow, a question) makes a sound. The rest arrives silently."
                     : "Approvals and questions always notify you. Sandroid's sounds are the ones he makes in your Mac's notch.")
            }

            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) {
                        ForEach(AppIconChoice.allCases) { choice in
                            Button {
                                AppIconChoice.apply(choice)
                                currentIcon = choice
                            } label: {
                                VStack(spacing: 6) {
                                    Image(choice.previewName)
                                        .resizable()
                                        .frame(width: 58, height: 58)
                                        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                                        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous)
                                            .strokeBorder(currentIcon == choice ? Color.accentColor : .clear, lineWidth: 2.5)
                                            .padding(-4))
                                    Text(choice.title).font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 8)
                    .padding(.horizontal, 4)
                }
                Toggle("Find my turns in Spotlight", isOn: $spotlight)
                    .onChange(of: spotlight) { _, on in if !on { SpotlightIndex.removeAll() } }
            } header: {
                Text("Look")
            } footer: {
                Text("The Home Screen icon follows your choice; dark and tinted icons follow the Home Screen style. Spotlight's index stays on this iPhone.")
            }

            Section("SAN") {
                Link("Website", destination: URL(string: "https://san.sandroid.my.id/")!)
                Link("Support", destination: URL(string: "https://san.sandroid.my.id/support.html")!)
                Link("Privacy Policy", destination: URL(string: "https://san.sandroid.my.id/privacy.html")!)
                Link("Terms", destination: URL(string: "https://san.sandroid.my.id/terms.html")!)
            }

            Section {
                Text("No account, no analytics, no ads. Your sessions travel through your own private iCloud, encrypted with your keys.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Settings")
        .sheet(isPresented: $showGuide) { OnboardingView() }
    }

    /// Minutes after midnight, as a time for the pickers.
    private func time(_ minutes: Binding<Int>) -> Binding<Date> {
        Binding {
            Calendar.current.startOfDay(for: .now).addingTimeInterval(TimeInterval(minutes.wrappedValue * 60))
        } set: { date in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            minutes.wrappedValue = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        }
    }

    private var iCloudText: String {
        switch link.status {
        case .ready: "Linked"
        case .starting: "Connecting…"
        case .zoneMissing: "Waiting for your Mac"
        case .noAccount: "Not signed in"
        case .failed: "Can't reach iCloud"
        }
    }
}

/// First launch: what SAN needs on the Mac to show anything here.
struct OnboardingView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(SanDockBridge.enabledKey) private var sandockOn = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                VStack(alignment: .leading, spacing: 12) {
                    SandroidLive(state: .finished)
                        .frame(width: 88, height: 88)
                    Text("Your agents, in your pocket")
                        .font(.largeTitle.weight(.bold))
                    Text("SanDock shows what Claude Code, Cursor, Codex and your services are doing on your Mac, through SAN. Three things to set up, once.")
                        .font(.body)
                        .foregroundStyle(.secondary)
                }
                step(1, "SAN on your Mac",
                     "Install SAN for Mac (Mac App Store or the website) and set up its Claude Code hooks.",
                     icon: "laptopcomputer")
                step(2, "Turn on the iPhone switch",
                     "On the Mac: SAN Settings → General → iPhone → \"Show my agent sessions on my iPhone\".",
                     icon: "switch.2")
                step(3, "Same Apple Account",
                     "Sign in to iCloud with the same Apple Account on both. Your sessions go through your private iCloud, encrypted.",
                     icon: "icloud")
                sandockStep
                VStack(alignment: .leading, spacing: 6) {
                    Text("Then, from here").font(.headline)
                    Text("• Allow or deny a command, right from the Lock Screen or with SanDock's button\n• Answer Claude's questions\n• See what Claude did, file by file\n• Sandroid in your Dynamic Island while your agents work")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(24)
        }
        .background(Color.black)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 4) {
                Button {
                    dismiss()
                } label: {
                    Text("Got it").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                // No Mac at hand: sample agents and services, nothing sent or saved.
                Button("Try the demo first") {
                    Demo.start(PhoneLink.shared)
                    dismiss()
                }
                .font(.subheadline.weight(.semibold))
                .padding(.vertical, 8)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 8)
        }
        .preferredColorScheme(.dark)
    }

    /// Step 4, for those who have the box: link it now (the system sheet), or skip.
    private var sandockStep: some View {
        HStack(alignment: .top, spacing: 14) {
            SanSign()
                .foregroundStyle(Color.sandock)
                .padding(10)
                .frame(width: 44, height: 44)
                .background(Color.black, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
            VStack(alignment: .leading, spacing: 8) {
                Text("4. SanDock, if you have one").font(.headline)
                Text("The little screen with one button on the back of your iPhone: your agents at a glance, and a press to allow, iPhone locked.")
                    .font(.callout).foregroundStyle(.secondary)
                if sandockOn {
                    Label("Linking is on", systemImage: "checkmark.circle.fill")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.green)
                } else {
                    Button("Link SanDock") { SanDockBridge.shared.setEnabled(true) }
                        .buttonStyle(.bordered)
                        .tint(.sandock)
                }
            }
        }
    }

    private func step(_ number: Int, _ title: String, _ text: String, icon: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            // Same tile as SanDock's step: deep black, SanDock orange, a thin edge.
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(Color.sandock)
                .frame(width: 44, height: 44)
                .background(Color.black, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
            VStack(alignment: .leading, spacing: 3) {
                Text("\(number). \(title)").font(.headline)
                Text(text).font(.callout).foregroundStyle(.secondary)
            }
        }
    }
}

/// The Home Screen icon: SanDock's (the default), or one of the other SanDock looks (alternate app icons).
enum AppIconChoice: String, CaseIterable, Identifiable {
    case sandock = "", orange = "AppIcon-Orange", glow = "AppIcon-Glow",
         sandroidNight = "AppIcon-SandroidNight", sandroidOrange = "AppIcon-SandroidAmber"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .sandock: "SanDock"
        case .orange: "Orange"
        case .glow: "Glow"
        case .sandroidNight: "Sandroid"
        case .sandroidOrange: "Sandroid Orange"
        }
    }

    var previewName: String {
        switch self {
        case .sandock: "IconPreview-San"
        default: "IconPreview-" + rawValue.replacingOccurrences(of: "AppIcon-", with: "")
        }
    }

    @MainActor static var current: AppIconChoice {
        AppIconChoice(rawValue: UIApplication.shared.alternateIconName ?? "") ?? .sandock
    }

    @MainActor static func apply(_ choice: AppIconChoice) {
        guard UIApplication.shared.supportsAlternateIcons else { return }
        UIApplication.shared.setAlternateIconName(choice == .sandock ? nil : choice.rawValue)
    }
}

