#if !APPSTORE
import AppKit
import SwiftUI

struct SanVPNIslandView: View {
    @ObservedObject var state: AppState
    @ObservedObject private var vpn = SanVPNController.shared

    @State private var showAccounts = false
    @State private var editingAccountId: UUID? = nil
    @State private var formMode: SanVPNAccountMode = .cloudflareWorker
    @State private var formLabel = ""
    @State private var formAccountId = ""
    @State private var formWorkerName = "san-warp"
    @State private var formApiToken = ""
    @State private var formSubUrl = ""
    @State private var formEnabled = true
    @State private var deployingAccountId: UUID? = nil
    @State private var copiedSubAccountId: UUID? = nil
    @State private var isHoveringPower = false

    private var enlarged: Bool { state.islandEnlarged }
    private var isID: Bool { Locale.current.language.languageCode?.identifier.lowercased() == "id" }

    var body: some View {
        VStack(alignment: .leading, spacing: enlarged ? 10 : 7) {
            headerRow

            if showAccounts {
                accountsPanel
            } else {
                mainPanel
            }
        }
        .padding(.horizontal, enlarged ? 14 : 10)
        .padding(.vertical, enlarged ? 10 : 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: - Header

    private var headerRow: some View {
        HStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(vpn.connectionState.isActive ? SanTokens.accentSoft : SanTokens.surfaceElevated)
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .stroke(vpn.connectionState.isActive ? SanTokens.accentBorder : SanTokens.border, lineWidth: 0.9)
                    )
                Image(systemName: vpn.connectionState.isActive ? "checkmark.shield.fill" : "network.badge.shield.half.filled")
                    .font(.system(size: enlarged ? 12 : 11, weight: .semibold))
                    .foregroundStyle(vpn.connectionState.isActive ? SanTokens.accentBright : SanTokens.textSecondary)
            }
            .frame(width: enlarged ? 26 : 22, height: enlarged ? 26 : 22)

            Text("SAN VPN")
                .font(.system(size: enlarged ? 14 : 12.5, weight: .semibold))
                .foregroundStyle(SanTokens.textPrimary)

            statusBadge

            Spacer(minLength: 4)

            Button {
                withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                    showAccounts.toggle()
                    if !showAccounts { resetForm() }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: showAccounts ? "chevron.left" : "person.2.badge.gearshape")
                        .font(.system(size: 10, weight: .semibold))
                    Text(showAccounts ? (isID ? "Kembali" : "Back") : (isID ? "Akun" : "Accounts"))
                        .font(.system(size: 10.5, weight: .medium))
                }
                .foregroundStyle(showAccounts ? SanTokens.accentBright : SanTokens.textSecondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(showAccounts ? SanTokens.accentSoft : SanTokens.surfaceElevated)
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(showAccounts ? SanTokens.accentBorder : SanTokens.border, lineWidth: 0.8)
                )
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .buttonStyle(.plain)

            vpnPowerButton
        }
    }

    private var vpnPowerButton: some View {
        let isBusy = vpn.connectionState.isBusy
        let isConnected = vpn.connectionState.isActive
        let showDisconnectCue = isConnected && isHoveringPower

        return Button {
            vpn.toggleVPN()
        } label: {
            HStack(spacing: enlarged ? 6 : 5) {
                if isBusy {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(SanTokens.amber)
                } else {
                    Image(systemName: powerButtonIcon(showDisconnectCue: showDisconnectCue))
                        .font(.system(size: enlarged ? 11.5 : 10.5, weight: .bold))
                }
                Text(powerButtonLabel(showDisconnectCue: showDisconnectCue))
                    .font(.system(size: enlarged ? 11.5 : 11, weight: .bold))
                    .lineLimit(1)
            }
            .foregroundStyle(powerButtonForeground(isBusy: isBusy, isConnected: isConnected, showDisconnectCue: showDisconnectCue))
            .padding(.horizontal, enlarged ? 14 : 11)
            .padding(.vertical, enlarged ? 6 : 5)
            .background {
                if isBusy {
                    Capsule().fill(SanTokens.amber.opacity(0.16))
                } else if showDisconnectCue {
                    Capsule().fill(SanTokens.danger.opacity(0.18))
                } else if isConnected {
                    Capsule().fill(SanTokens.accentSoft)
                } else {
                    Capsule().fill(
                        LinearGradient(
                            colors: [isHoveringPower ? SanTokens.accentBright : SanTokens.accent, SanTokens.accent],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                }
            }
            .overlay(
                Capsule()
                    .stroke(
                        powerButtonBorder(isBusy: isBusy, isConnected: isConnected, showDisconnectCue: showDisconnectCue),
                        lineWidth: isConnected || !isBusy ? 1.0 : 0.9
                    )
            )
            .shadow(
                color: powerButtonShadow(isBusy: isBusy, isConnected: isConnected, showDisconnectCue: showDisconnectCue),
                radius: isHoveringPower && !isBusy ? 8 : 5,
                y: 1
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(isBusy)
        .onHover { isHoveringPower = $0 }
        .animation(.easeOut(duration: 0.15), value: isHoveringPower)
    }

    @ViewBuilder
    private var statusBadge: some View {
        if let info = vpn.exitInfo, vpn.connectionState.isActive {
            let flag = info.countryCode.isEmpty ? "🌐" : SanVPNNodeLocalizer.flagEmoji(for: info.countryCode)
            let country = info.countryCode.isEmpty
                ? "WARP"
                : (Locale.current.localizedString(forRegionCode: info.countryCode) ?? info.countryCode)
            HStack(spacing: 4) {
                Text(verbatim: flag)
                    .font(.system(size: 11))
                Text(verbatim: "\(country) · \(info.ip)")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(SanTokens.accentBright)
                    .lineLimit(1)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(SanTokens.accentSoft)
            .overlay(Capsule().stroke(SanTokens.accentBorder, lineWidth: 0.7))
            .clipShape(Capsule())
        } else {
            HStack(spacing: 4) {
                Circle()
                    .fill(statusDotColor)
                    .frame(width: 5.5, height: 5.5)
                Text(statusShortText)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(SanTokens.textSecondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(SanTokens.surfaceElevated)
            .overlay(Capsule().stroke(SanTokens.border, lineWidth: 0.7))
            .clipShape(Capsule())
        }
    }

    private var statusDotColor: Color {
        switch vpn.connectionState {
        case .connected: return SanTokens.accentBright
        case .installingEngine, .starting, .stopping: return SanTokens.amber
        case .error: return SanTokens.danger
        case .off: return SanTokens.textMuted
        }
    }

    private var statusShortText: String {
        switch vpn.connectionState {
        case .off: return isID ? "Mati" : "Off"
        case .installingEngine: return isID ? "Mengunduh Mihomo…" : "Downloading Mihomo…"
        case .starting: return isID ? "Menghubungkan…" : "Connecting…"
        case .connected: return isID ? "Terhubung" : "Connected"
        case .stopping: return isID ? "Memutus…" : "Disconnecting…"
        case .error: return isID ? "Error" : "Error"
        }
    }

    private func powerButtonIcon(showDisconnectCue: Bool) -> String {
        if showDisconnectCue { return "power" }
        if vpn.connectionState.isActive { return "checkmark.shield.fill" }
        return "power"
    }

    private func powerButtonLabel(showDisconnectCue: Bool) -> String {
        switch vpn.connectionState {
        case .connected:
            if showDisconnectCue { return isID ? "Matikan" : "Disconnect" }
            return "VPN ON"
        case .off, .error:
            return enlarged ? (isID ? "Aktifkan VPN" : "Turn On VPN") : (isID ? "Aktifkan" : "Turn On")
        case .installingEngine, .starting:
            return isID ? "Menghubungkan…" : "Connecting…"
        case .stopping:
            return isID ? "Memutus…" : "Stopping…"
        }
    }

    private func powerButtonForeground(isBusy: Bool, isConnected: Bool, showDisconnectCue: Bool) -> Color {
        if isBusy { return SanTokens.amber }
        if showDisconnectCue { return SanTokens.danger }
        if isConnected { return SanTokens.accentBright }
        return SanTokens.onAccent
    }

    private func powerButtonBorder(isBusy: Bool, isConnected: Bool, showDisconnectCue: Bool) -> Color {
        if isBusy { return SanTokens.amber.opacity(0.6) }
        if showDisconnectCue { return SanTokens.danger.opacity(0.75) }
        if isConnected { return SanTokens.accentBright.opacity(0.75) }
        return SanTokens.accentBright.opacity(0.9)
    }

    private func powerButtonShadow(isBusy: Bool, isConnected: Bool, showDisconnectCue: Bool) -> Color {
        if isBusy { return .clear }
        if showDisconnectCue { return SanTokens.danger.opacity(0.32) }
        if isConnected { return SanTokens.accent.opacity(isHoveringPower ? 0.35 : 0.22) }
        return SanTokens.accent.opacity(isHoveringPower ? 0.55 : 0.35)
    }

    // MARK: - Main Panel

    private var mainPanel: some View {
        VStack(alignment: .leading, spacing: 7) {
            modeBar

            if vpn.mode.usesVPNGate {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(SanTokens.amber)
                    Text(isID
                         ? "VPN Gate memakai relay sukarelawan publik — hindari banking/login sensitif. Pakai Direct WARP untuk harian."
                         : "VPN Gate uses public volunteer relays — avoid banking/sensitive logins. Use Direct WARP for daily use.")
                        .font(.system(size: 9.5))
                        .foregroundStyle(SanTokens.textSecondary)
                        .lineLimit(2)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(SanTokens.amber.opacity(0.10))
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(SanTokens.amber.opacity(0.35), lineWidth: 0.8)
                )
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            }

            if let msg = vpn.statusMessage, !msg.isEmpty {
                Text(msg)
                    .font(.system(size: 10))
                    .foregroundStyle({ () -> Color in
                        if case .error = vpn.connectionState { return SanTokens.danger }
                        return SanTokens.textSecondary
                    }())
                    .lineLimit(2)
            }

            controlsRow
            nodeListView
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var modeBar: some View {
        HStack(spacing: 6) {
            modeButton(.directWarp, title: "Direct WARP", icon: "bolt.shield.fill")
            modeButton(.vpnGateManual, title: isID ? "VPN Gate" : "VPN Gate", icon: "globe.asia.australia.fill")
            modeButton(.vpnGateAutoRotate, title: isID ? "Auto-Rotate" : "Auto-Rotate", icon: "arrow.triangle.2.circlepath")
        }
    }

    private func modeButton(_ target: SanVPNMode, title: String, icon: String) -> some View {
        let selected = vpn.mode == target
        return Button {
            vpn.setMode(target)
        } label: {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .semibold))
                Text(title)
                    .font(.system(size: 10.5, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(selected ? SanTokens.accentBright : SanTokens.textSecondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 5.5)
            .background(selected ? SanTokens.accentSoft : SanTokens.surfaceElevated)
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(selected ? SanTokens.accentBorder : SanTokens.border, lineWidth: 0.8)
            )
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var controlsRow: some View {
        HStack(spacing: 6) {
            Menu {
                ForEach(vpn.displayedNodes) { node in
                    Button {
                        vpn.selectExitNode(node.rawName)
                    } label: {
                        HStack {
                            Text(verbatim: nodeMenuTitle(node))
                            if node.rawName == vpn.selectedExitNode {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                let current = vpn.nodes.first(where: { $0.rawName == vpn.selectedExitNode })
                Text(verbatim: "\(current?.flag ?? "⚡") \(current?.localizedName ?? (isID ? "WARP Langsung (Otomatis)" : "Direct WARP (Auto)"))")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(SanTokens.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .padding(.leading, 8)
            .padding(.trailing, 22)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(SanTokens.surfaceElevated)
            .overlay(alignment: .trailing) {
                Image(systemName: "chevron.down")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(SanTokens.textMuted)
                    .padding(.trailing, 8)
                    .allowsHitTesting(false)
            }
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(SanTokens.border, lineWidth: 0.8)
                    .allowsHitTesting(false)
            )
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))

            Button {
                Task { await vpn.testLatencies() }
            } label: {
                HStack(spacing: 4) {
                    if vpn.isTestingLatency {
                        ProgressView().controlSize(.mini)
                    } else {
                        Image(systemName: "speedometer")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    Text(isID ? "Uji Latency" : "Test Latency")
                        .font(.system(size: 10.5, weight: .medium))
                        .lineLimit(1)
                }
                .foregroundStyle(vpn.connectionState.isActive ? SanTokens.textPrimary : SanTokens.textMuted)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(SanTokens.surfaceElevated)
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(SanTokens.border, lineWidth: 0.8)
                )
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .buttonStyle(.plain)
            .fixedSize()
            .disabled(vpn.isTestingLatency)
            .help(vpn.connectionState.isActive
                  ? (isID ? "Uji latency semua node" : "Test latency of all nodes")
                  : (isID ? "Nyalakan VPN (ON) dulu untuk menguji latency" : "Turn VPN ON first to test latency"))

            Button {
                vpn.onlyAlive.toggle()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: vpn.onlyAlive ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 10))
                    Text(isID ? "Hanya hidup" : "Alive only")
                        .font(.system(size: 10.5, weight: .medium))
                        .lineLimit(1)
                }
                .foregroundStyle(vpn.onlyAlive ? SanTokens.accentBright : SanTokens.textSecondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(vpn.onlyAlive ? SanTokens.accentSoft : SanTokens.surfaceElevated)
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(vpn.onlyAlive ? SanTokens.accentBorder : SanTokens.border, lineWidth: 0.8)
                )
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .buttonStyle(.plain)
            .fixedSize()

            Button {
                Task { await vpn.syncAndReload() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(SanTokens.textSecondary)
                    .rotationEffect(.degrees(vpn.isSyncing ? 360 : 0))
                    .frame(width: 26, height: 24)
                    .background(SanTokens.surfaceElevated)
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .stroke(SanTokens.border, lineWidth: 0.8)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .buttonStyle(.plain)
            .fixedSize()
            .disabled(vpn.isSyncing)
            .help(isID ? "Sync & Reload config" : "Sync & Reload config")
        }
    }

    private var nodeListView: some View {
        let items = vpn.displayedNodes
        return Group {
            if items.isEmpty {
                VStack(spacing: 4) {
                    Text(vpn.onlyAlive
                         ? (isID ? "Belum ada node hidup. Jalankan Uji Latency." : "No alive nodes yet. Run Test Latency.")
                         : (isID ? "Belum ada node. Tambahkan akun lalu Sync." : "No nodes yet. Add an account and Sync."))
                        .font(.system(size: 10.5))
                        .foregroundStyle(SanTokens.textMuted)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(spacing: 4) {
                        ForEach(items) { node in
                            nodeRow(node)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(6)
        .background(SanTokens.surface)
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(SanTokens.border.opacity(0.85), lineWidth: 0.8)
        )
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    private func nodeRow(_ node: SanVPNProxyNode) -> some View {
        let selected = node.rawName == vpn.selectedExitNode && vpn.mode != .vpnGateAutoRotate
        return Button {
            vpn.selectExitNode(node.rawName)
        } label: {
            HStack(spacing: 7) {
                Text(verbatim: node.flag)
                    .font(.system(size: 12))
                Text(verbatim: node.localizedName)
                    .font(.system(size: 10.5, weight: selected ? .semibold : .medium))
                    .foregroundStyle(selected ? SanTokens.accentBright : SanTokens.textPrimary)
                    .lineLimit(1)
                if let isRes = node.isResidential {
                    Text(isRes ? (isID ? "Residensial" : "Residential") : "Datacenter")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(isRes ? SanTokens.info : SanTokens.textMuted)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(isRes ? SanTokens.info.opacity(0.14) : SanTokens.surfaceElevated)
                        .clipShape(Capsule())
                }
                Spacer(minLength: 4)
                if let delay = node.delayMs {
                    Text(delay >= 0 ? "(\(delay) ms)" : "(timeout)")
                        .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(delayColor(delay))
                }
                if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(SanTokens.accentBright)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(selected ? SanTokens.accentSoft : SanTokens.surfaceElevated.opacity(0.5))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(selected ? SanTokens.accentBorder : Color.clear, lineWidth: 0.7)
            )
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func nodeMenuTitle(_ node: SanVPNProxyNode) -> String {
        if let delay = node.delayMs {
            let suffix = delay >= 0 ? "(\(delay) ms)" : "(timeout)"
            return "\(node.flag) \(node.localizedName) \(suffix)"
        }
        return "\(node.flag) \(node.localizedName)"
    }

    private func delayColor(_ delay: Int) -> Color {
        if delay < 0 { return SanTokens.danger }
        if delay < 250 { return SanTokens.accentBright }
        if delay < 600 { return SanTokens.amber }
        return SanTokens.danger
    }

    // MARK: - Accounts Management Panel

    private var accountsPanel: some View {
        HStack(spacing: 10) {
            // Left: Account list
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(isID ? "Akun Cloudflare & Sub" : "Cloudflare & Sub Accounts")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(SanTokens.textPrimary)
                    Spacer()
                    Toggle(isOn: $vpn.ipv6Enabled) {
                        Text("IPv6")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(SanTokens.textSecondary)
                    }
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                }

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 5) {
                        if vpn.accounts.isEmpty {
                            Text(isID ? "Belum ada akun. Tambah di kanan." : "No accounts yet. Add one on the right.")
                                .font(.system(size: 10))
                                .foregroundStyle(SanTokens.textMuted)
                                .padding(.vertical, 16)
                        } else {
                            ForEach(vpn.accounts) { account in
                                accountCard(account)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(8)
            .background(SanTokens.surface)
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(SanTokens.border, lineWidth: 0.8))
            .clipShape(RoundedRectangle(cornerRadius: 9))

            // Right: Add / Edit form
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(editingAccountId == nil ? (isID ? "Tambah Akun" : "Add Account") : (isID ? "Edit Akun" : "Edit Account"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(SanTokens.textPrimary)

                    Picker("", selection: $formMode) {
                        Text("CF Worker").tag(SanVPNAccountMode.cloudflareWorker)
                        Text("Manual /sub").tag(SanVPNAccountMode.manualSub)
                    }
                    .pickerStyle(.segmented)
                    .controlSize(.mini)

                    TextField(isID ? "Label (mis. Akun 1)" : "Label (e.g. Account 1)", text: $formLabel)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.small)

                    if formMode == .cloudflareWorker {
                        TextField("Cloudflare Account ID", text: $formAccountId)
                            .textFieldStyle(.roundedBorder)
                            .controlSize(.small)
                        TextField("Worker Name", text: $formWorkerName)
                            .textFieldStyle(.roundedBorder)
                            .controlSize(.small)
                        SecureField(editingAccountId != nil ? "API Token (keep if empty)" : "API Token", text: $formApiToken)
                            .textFieldStyle(.roundedBorder)
                            .controlSize(.small)
                    } else {
                        SecureField(editingAccountId != nil ? "Subscription /sub URL (keep if empty)" : "Subscription /sub URL", text: $formSubUrl)
                            .textFieldStyle(.roundedBorder)
                            .controlSize(.small)
                    }

                    HStack(spacing: 6) {
                        Toggle(isID ? "Aktif" : "Enabled", isOn: $formEnabled)
                            .toggleStyle(.checkbox)
                            .controlSize(.mini)
                            .font(.system(size: 10))
                            .foregroundStyle(SanTokens.textSecondary)
                        Spacer()
                        if editingAccountId != nil {
                            Button(isID ? "Batal" : "Cancel") { resetForm() }
                                .buttonStyle(.plain)
                                .font(.system(size: 10))
                                .foregroundStyle(SanTokens.textMuted)
                        }
                        Button(isID ? "Simpan" : "Save") {
                            vpn.saveAccount(
                                id: editingAccountId,
                                label: formLabel,
                                mode: formMode,
                                accountId: formAccountId,
                                workerName: formWorkerName,
                                apiToken: formApiToken,
                                manualSubUrl: formSubUrl,
                                enabled: formEnabled
                            )
                            resetForm()
                        }
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(SanTokens.onAccent)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(SanTokens.accent)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(width: enlarged ? 270 : 230)
            .padding(8)
            .background(SanTokens.surface)
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(SanTokens.border, lineWidth: 0.8))
            .clipShape(RoundedRectangle(cornerRadius: 9))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func accountCard(_ account: SanVPNAccount) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Circle()
                    .fill(account.initialized ? SanTokens.accentBright : SanTokens.amber)
                    .frame(width: 6, height: 6)
                Text(account.label)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(SanTokens.textPrimary)
                    .lineLimit(1)
                Text(account.mode == .cloudflareWorker ? "Worker" : "/sub")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(SanTokens.textSecondary)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(SanTokens.surfaceElevated)
                    .clipShape(Capsule())
                Spacer()
                Button {
                    vpn.toggleAccountEnabled(id: account.id)
                } label: {
                    Image(systemName: account.enabled ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 11))
                        .foregroundStyle(account.enabled ? SanTokens.accentBright : SanTokens.textMuted)
                }
                .buttonStyle(.plain)
            }

            if let err = account.lastError, !err.isEmpty {
                Text(err)
                    .font(.system(size: 9))
                    .foregroundStyle(SanTokens.danger)
                    .lineLimit(2)
            }

            HStack(spacing: 6) {
                if account.mode == .cloudflareWorker {
                    Button {
                        deployingAccountId = account.id
                        Task {
                            await vpn.deployAndInitialize(accountId: account.id)
                            deployingAccountId = nil
                        }
                    } label: {
                        HStack(spacing: 3) {
                            if deployingAccountId == account.id {
                                ProgressView().controlSize(.mini)
                            }
                            Text(isID ? "Deploy & Init" : "Deploy & Init")
                                .font(.system(size: 9.5, weight: .semibold))
                        }
                        .foregroundStyle(SanTokens.accentBright)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                        .background(SanTokens.accentSoft)
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                    }
                    .buttonStyle(.plain)
                    .disabled(deployingAccountId != nil)
                }

                Button(isID ? "Sync" : "Sync") {
                    Task { await vpn.syncAndReload() }
                }
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(SanTokens.textSecondary)
                .buttonStyle(.plain)

                if vpn.hasSubUrl(for: account.id) {
                    let isCopied = copiedSubAccountId == account.id
                    Button {
                        let url = vpn.subUrl(for: account.id)
                        guard !url.isEmpty else { return }
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(url, forType: .string)
                        copiedSubAccountId = account.id
                        let targetId = account.id
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                            if copiedSubAccountId == targetId {
                                copiedSubAccountId = nil
                            }
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: isCopied ? "checkmark" : "doc.on.doc")
                                .font(.system(size: 9, weight: .semibold))
                            Text(isCopied ? (isID ? "Tersalin" : "Copied") : (isID ? "Copy /sub" : "Copy /sub"))
                                .font(.system(size: 9.5, weight: .medium))
                        }
                        .foregroundStyle(isCopied ? SanTokens.accentBright : SanTokens.textSecondary)
                    }
                    .buttonStyle(.plain)
                    .help(isID ? "Salin URL /sub?token=… dari Keychain" : "Copy /sub?token=… URL from Keychain")
                }

                Spacer()

                Button(isID ? "Edit" : "Edit") {
                    editingAccountId = account.id
                    formMode = account.mode
                    formLabel = account.label
                    formAccountId = account.accountId
                    formWorkerName = account.workerName
                    formApiToken = ""
                    formSubUrl = ""
                    formEnabled = account.enabled
                }
                .font(.system(size: 9.5))
                .foregroundStyle(SanTokens.textSecondary)
                .buttonStyle(.plain)

                Button {
                    vpn.deleteAccount(id: account.id)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 9.5))
                        .foregroundStyle(SanTokens.danger)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(7)
        .background(SanTokens.surfaceElevated.opacity(0.6))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(SanTokens.border, lineWidth: 0.7))
        .clipShape(RoundedRectangle(cornerRadius: 7))
    }

    private func resetForm() {
        editingAccountId = nil
        formMode = .cloudflareWorker
        formLabel = ""
        formAccountId = ""
        formWorkerName = "san-warp"
        formApiToken = ""
        formSubUrl = ""
        formEnabled = true
    }
}
#endif
