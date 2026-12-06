import SwiftUI

#if !APPSTORE

// MARK: - Settings → SanDock
//
// One box, styled like the Android one. Off by default: turning the switch on opens Bluetooth and
// looks for SanDock, turning it off closes everything.

struct SanDockLinkSettingsBox: View {
    @ObservedObject private var link = SanDockLinkService.shared
    @AppStorage(SanDockLinkService.enabledKey) private var enabled = false

    var body: some View {
        GroupBox("SanDock") {
            VStack(alignment: .leading, spacing: 6) {
                Toggle(String(localized: "sandock.link.toggle"), isOn: $enabled)
                    .onChange(of: enabled) { _, on in link.setEnabled(on) }
                note(String(localized: "sandock.link.description"))
                if enabled {
                    note(statusText)
                    if link.hasKnown {
                        Button(String(localized: "sandock.link.forget")) { link.forget() }
                    }
                }
            }
            .padding(6)
        }
    }

    private var statusText: String {
        switch link.status {
        case .off: return String(localized: "sandock.link.status.searching")
        case .searching, .connecting: return String(localized: "sandock.link.status.searching")
        case .pairing: return String(localized: "sandock.link.status.pairing")
        case .bluetoothOff: return String(localized: "sandock.link.status.bluetooth")
        case .unauthorized: return String(localized: "sandock.link.status.unauthorized")
        case .linked(let name): return String(format: String(localized: "sandock.link.status.linked %@"), name)
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundColor(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

#endif
