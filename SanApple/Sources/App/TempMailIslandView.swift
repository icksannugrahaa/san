#if !APPSTORE
import SwiftUI
import AppKit

struct TempMailIslandView: View {
    enum Tab: String, CaseIterable, Identifiable {
        case inbox
        case history
        case setup

        var id: String { rawValue }

        var title: String {
            switch self {
            case .inbox: "Inbox"
            case .history: "History"
            case .setup: "Setup"
            }
        }
    }

    @ObservedObject var state: AppState
    @Environment(\.islandViewActive) private var active
    @ObservedObject private var store = TempMailStore.shared

    @State private var activeTab: Tab = .inbox
    @State private var copiedTag: String? = nil

    // Custom address bar
    @State private var showingCustomForm = false
    @State private var customUsername = ""
    @FocusState private var customUserFocused: Bool

    // Setup tab inputs
    @State private var cfURLDraft = ""
    @State private var richMailURLDraft = ""
    @State private var mailporaryURLDraft = ""
    @State private var apiKeyDraft = ""
    @State private var gmailEmailDraft = ""
    @State private var gmailAppPasswordDraft = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            headerRow
            switch activeTab {
            case .inbox:
                inboxTab
            case .history:
                historyTab
            case .setup:
                setupTab
            }
        }
        .font(.system(size: 11))
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear {
            syncSetupDrafts()
            store.setViewActive(active)
            if active { focusPanel() }
        }
        .onChange(of: active) { _, nowActive in
            store.setViewActive(nowActive)
            if nowActive {
                syncSetupDrafts()
                focusPanel()
            }
        }
        .onDisappear {
            store.setViewActive(false)
        }
    }

    private func focusPanel() {
        NSApp.windows.first(where: { $0 is IslandPanel })?.makeKey()
    }

    private func syncSetupDrafts() {
        cfURLDraft = store.cloudflareBaseURL
        richMailURLDraft = store.richMailBaseURL
        mailporaryURLDraft = store.mailporaryBaseURL
        gmailEmailDraft = store.gmailEmail
    }

    private func providerAccent(_ provider: TempMailProvider) -> Color {
        switch provider {
        case .cloudflare: SanTokens.accentBright
        case .richmail: SanTokens.info
        case .mailporary: SanTokens.amber
        case .mailporaryOutlook: SanTokens.info
        case .google: SanTokens.danger
        }
    }

    private func copyText(_ text: String, tag: String) {
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(text, forType: .string)
        copiedTag = tag
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) {
            if copiedTag == tag { copiedTag = nil }
        }
    }

    // MARK: - Header

    private var headerRow: some View {
        HStack(spacing: 8) {
            HStack(spacing: 5) {
                Image(systemName: "envelope.badge")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(SanTokens.accentBright)
                Text("Temp Mail")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(SanTokens.textPrimary)
            }

            HStack(spacing: 2) {
                ForEach(Tab.allCases) { tab in
                    Button {
                        activeTab = tab
                        if tab == .setup { syncSetupDrafts() }
                        focusPanel()
                    } label: {
                        HStack(spacing: 4) {
                            Text(tab.title)
                                .font(.system(size: 10.5, weight: activeTab == tab ? .semibold : .medium))
                            if tab == .inbox && !store.messages.isEmpty {
                                Text("\(store.messages.count)")
                                    .font(.system(size: 9, weight: .bold, design: .rounded))
                                    .foregroundStyle(SanTokens.onAccent)
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 0.5)
                                    .background(SanTokens.accentBright)
                                    .clipShape(Capsule())
                            } else if tab == .history && !store.mailboxes.isEmpty {
                                Text("\(store.mailboxes.count)")
                                    .font(.system(size: 9, weight: .semibold, design: .rounded))
                                    .foregroundStyle(SanTokens.textSecondary)
                            }
                        }
                        .foregroundStyle(activeTab == tab ? SanTokens.textPrimary : SanTokens.textSecondary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3.5)
                        .background(activeTab == tab ? Color.white.opacity(0.14) : Color.clear)
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(2)
            .background(SanTokens.surfaceElevated)
            .clipShape(RoundedRectangle(cornerRadius: 7))

            Spacer(minLength: 4)

            if activeTab == .inbox {
                // Auto-refresh toggle
                Button {
                    store.autoRefreshEnabled.toggle()
                    if store.autoRefreshEnabled {
                        store.startPollingIfNeeded()
                    } else {
                        store.stopPolling()
                    }
                } label: {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(store.autoRefreshEnabled ? SanTokens.accentBright : SanTokens.textMuted)
                            .frame(width: 5.5, height: 5.5)
                        Text("Auto")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(store.autoRefreshEnabled ? SanTokens.textPrimary : SanTokens.textMuted)
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3.5)
                    .background(SanTokens.surfaceElevated)
                    .overlay(Capsule().stroke(SanTokens.border.opacity(0.75), lineWidth: 1))
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("Auto-check inbox every 8 seconds while open")

                // Manual refresh
                Button {
                    Task { await store.refreshInbox(silent: false) }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(store.isLoadingInbox ? SanTokens.accentBright : SanTokens.textSecondary)
                        .frame(width: 24, height: 22)
                        .background(SanTokens.surfaceElevated)
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(SanTokens.border.opacity(0.75), lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .disabled(store.activeMailbox == nil || store.isLoadingInbox)
                .help("Refresh inbox now")
            }
        }
    }

    // MARK: - Inbox Tab

    private var inboxTab: some View {
        VStack(alignment: .leading, spacing: 7) {
            addressStrip

            if showingCustomForm {
                customAddressRow
            }

            if let err = store.statusError {
                statusBanner(text: err, isError: true)
            } else if let note = store.statusNote {
                statusBanner(text: note, isError: false)
            }

            if let selected = store.selectedMessage {
                messageReader(selected)
            } else if store.activeMailbox == nil {
                emptyNoAddressState
            } else if store.messages.isEmpty {
                emptyInboxState
            } else {
                messageList
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var addressStrip: some View {
        HStack(spacing: 6) {
            if let mailbox = store.activeMailbox {
                let badgeColor = providerAccent(mailbox.provider)
                // Provider badge
                Text(mailbox.provider.shortBadge)
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundStyle(badgeColor)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2.5)
                    .background(badgeColor.opacity(0.16))
                    .clipShape(RoundedRectangle(cornerRadius: 4))

                // Clickable address -> copy
                Button {
                    copyText(mailbox.address, tag: "active-addr")
                } label: {
                    HStack(spacing: 5) {
                        Text(mailbox.address)
                            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(SanTokens.textPrimary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        if copiedTag == "active-addr" {
                            Text("Copied")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(SanTokens.onAccent)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(SanTokens.accentBright)
                                .clipShape(Capsule())
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                .help("Click to copy email address")

                // Copy icon
                smallActionButton(
                    icon: copiedTag == "active-addr" ? "checkmark" : "doc.on.doc",
                    tint: copiedTag == "active-addr" ? SanTokens.accentBright : SanTokens.textSecondary,
                    help: "Copy address"
                ) {
                    copyText(mailbox.address, tag: "active-addr")
                }
            } else {
                Text(store.isCurrentProviderConfigured
                     ? "No active temp address (\(store.provider.displayName))"
                     : "Configure \(store.provider.displayName) in Setup")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(SanTokens.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            // Generate random button
            Button {
                Task { await store.generateRandomAddress() }
            } label: {
                HStack(spacing: 4) {
                    if store.isGenerating {
                        ProgressView()
                            .controlSize(.mini)
                            .scaleEffect(0.75)
                    } else {
                        Image(systemName: "sparkles")
                            .font(.system(size: 9.5, weight: .semibold))
                    }
                    Text("New")
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .foregroundStyle(SanTokens.onAccent)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(SanTokens.accentBright)
                .clipShape(RoundedRectangle(cornerRadius: 6))
            }
            .buttonStyle(.plain)
            .disabled(store.isGenerating || !store.isCurrentProviderConfigured)
            .help("Generate a new random email address")

            // Custom username toggle (hidden for providers that assign addresses upstream)
            if store.provider.supportsCustomAddress {
                smallActionButton(
                    icon: showingCustomForm ? "xmark" : "at",
                    tint: showingCustomForm ? SanTokens.accentBright : SanTokens.textSecondary,
                    help: store.provider == .google ? "Custom +tag alias" : "Custom username & domain"
                ) {
                    showingCustomForm.toggle()
                    if showingCustomForm {
                        if store.provider.usesDomainsList && store.domains.isEmpty && store.isCurrentProviderConfigured {
                            Task { await store.refreshDomains(silent: true) }
                        }
                        focusPanel()
                        customUserFocused = true
                    }
                }
            }

            if let active = store.activeMailbox, active.provider.supportsRemoteDelete, !store.messages.isEmpty {
                smallActionButton(
                    icon: "trash",
                    tint: SanTokens.danger.opacity(0.9),
                    help: "Clear inbox messages"
                ) {
                    Task { await store.clearCurrentInbox() }
                }
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(SanTokens.surface)
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(SanTokens.border.opacity(0.85), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private var customAddressRow: some View {
        HStack(spacing: 6) {
            if store.provider == .google {
                let parts = TempMailParser.splitGmailAddress(store.gmailEmail)
                Text("\(parts?.local ?? "user")+")
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(SanTokens.textSecondary)
                    .lineLimit(1)

                TextField("custom_tag", text: $customUsername)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(SanTokens.textPrimary)
                    .focused($customUserFocused)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(SanTokens.bg)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(SanTokens.border, lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .onSubmit { submitCustomAddress() }

                Text("@\(parts?.domain ?? "gmail.com")")
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(SanTokens.textMuted)
                    .lineLimit(1)
            } else {
                TextField("custom_name", text: $customUsername)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(SanTokens.textPrimary)
                    .focused($customUserFocused)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(SanTokens.bg)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(SanTokens.border, lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .onSubmit { submitCustomAddress() }

                Text("@")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(SanTokens.textMuted)

                if store.domains.isEmpty {
                    Button {
                        Task { await store.refreshDomains(silent: false) }
                    } label: {
                        Text(store.isLoadingDomains ? "Loading…" : "Load domains")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(SanTokens.info)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4)
                            .background(SanTokens.surfaceElevated)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                } else {
                    Menu {
                        ForEach(store.domains, id: \.self) { dom in
                            Button {
                                store.selectedDomain = dom
                            } label: {
                                HStack {
                                    Text(dom)
                                    if dom == store.selectedDomain {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(store.selectedDomain.isEmpty ? (store.domains.first ?? "") : store.selectedDomain)
                                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(SanTokens.textPrimary)
                                .lineLimit(1)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 8.5, weight: .semibold))
                                .foregroundStyle(SanTokens.textSecondary)
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(SanTokens.surfaceElevated)
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(SanTokens.border, lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }
            }

            Button {
                submitCustomAddress()
            } label: {
                Text("Create")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(SanTokens.onAccent)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(SanTokens.accent)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            }
            .buttonStyle(.plain)
            .disabled(store.isGenerating || customUsername.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(SanTokens.surfaceElevated.opacity(0.65))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(SanTokens.border.opacity(0.7), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private func submitCustomAddress() {
        let user = customUsername
        let dom = store.selectedDomain.isEmpty ? (store.domains.first ?? "") : store.selectedDomain
        Task {
            await store.createCustomAddress(username: user, domain: dom)
            if store.statusError == nil {
                customUsername = ""
                showingCustomForm = false
            }
        }
    }

    private func statusBanner(text: String, isError: Bool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "info.circle.fill")
                .font(.system(size: 10))
                .foregroundStyle(isError ? SanTokens.danger : SanTokens.info)
            Text(text)
                .font(.system(size: 10))
                .foregroundStyle(isError ? SanTokens.danger : SanTokens.textSecondary)
                .lineLimit(2)
            Spacer(minLength: 4)
            Button {
                store.statusError = nil
                store.statusNote = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(SanTokens.textMuted)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4.5)
        .background((isError ? SanTokens.danger : SanTokens.info).opacity(0.12))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke((isError ? SanTokens.danger : SanTokens.info).opacity(0.35), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }

    private var emptyNoAddressState: some View {
        VStack(spacing: 8) {
            Spacer(minLength: 8)
            Image(systemName: "envelope.open.badge.clock")
                .font(.system(size: 24, weight: .light))
                .foregroundStyle(SanTokens.accentBright.opacity(0.8))
            Text(store.isCurrentProviderConfigured
                 ? "Create a disposable inbox in one click"
                 : "Set up a Temp Mail provider to get started")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(SanTokens.textPrimary)
            Text("OTP codes & verification links are extracted automatically.")
                .font(.system(size: 10))
                .foregroundStyle(SanTokens.textSecondary)

            HStack(spacing: 8) {
                if store.isCurrentProviderConfigured {
                    Button {
                        Task { await store.generateRandomAddress() }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 10, weight: .semibold))
                            Text("Generate Random Email")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .foregroundStyle(SanTokens.onAccent)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(SanTokens.accentBright)
                        .clipShape(RoundedRectangle(cornerRadius: 7))
                    }
                    .buttonStyle(.plain)
                    .disabled(store.isGenerating)
                }

                Button {
                    syncSetupDrafts()
                    activeTab = .setup
                } label: {
                    Text(store.isCurrentProviderConfigured ? "Provider Setup" : "Open Setup →")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(SanTokens.textPrimary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(SanTokens.surfaceElevated)
                        .overlay(RoundedRectangle(cornerRadius: 7).stroke(SanTokens.border, lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: 7))
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 2)
            Spacer(minLength: 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyInboxState: some View {
        VStack(spacing: 6) {
            Spacer(minLength: 8)
            if store.isLoadingInbox {
                ProgressView()
                    .controlSize(.small)
                Text("Checking inbox…")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(SanTokens.textSecondary)
            } else {
                Image(systemName: "tray")
                    .font(.system(size: 20, weight: .light))
                    .foregroundStyle(SanTokens.textMuted)
                Text("Inbox is empty")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(SanTokens.textPrimary)
                Text(store.autoRefreshEnabled
                     ? "Listening automatically every 8s · OTP & verify links appear here"
                     : "Click Refresh when you expect an incoming email")
                    .font(.system(size: 10))
                    .foregroundStyle(SanTokens.textSecondary)
            }
            Spacer(minLength: 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var messageList: some View {
        ScrollView(.vertical, showsIndicators: false) {
            LazyVStack(spacing: 5) {
                ForEach(store.messages) { msg in
                    messageRow(msg)
                }
            }
            .padding(.bottom, 4)
        }
    }

    private func messageRow(_ msg: TempMailMessage) -> some View {
        let otp = msg.extractedOTP
        let verifyURL = msg.extractedVerificationLink

        return HStack(alignment: .center, spacing: 8) {
            Button {
                store.openMessage(msg)
            } label: {
                VStack(alignment: .leading, spacing: 2.5) {
                    HStack(spacing: 6) {
                        Text(msg.subject)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(SanTokens.textPrimary)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text(TempMailParser.relativeTimeString(from: msg.receivedAt, fallback: msg.dateString))
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(SanTokens.textMuted)
                    }
                    HStack(spacing: 6) {
                        Text(msg.from)
                            .font(.system(size: 10))
                            .foregroundStyle(SanTokens.textSecondary)
                            .lineLimit(1)
                        if !msg.plainPreview.isEmpty {
                            Text("·")
                                .foregroundStyle(SanTokens.textMuted)
                            Text(msg.plainPreview)
                                .font(.system(size: 10))
                                .foregroundStyle(SanTokens.textMuted)
                                .lineLimit(1)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            // Instant one-click OTP badge
            if let otp {
                let tag = "otp-\(msg.id)"
                Button {
                    copyText(otp, tag: tag)
                } label: {
                    HStack(spacing: 3.5) {
                        Image(systemName: copiedTag == tag ? "checkmark" : "key.fill")
                            .font(.system(size: 8.5, weight: .bold))
                        Text(copiedTag == tag ? "Copied" : otp)
                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    }
                    .foregroundStyle(SanTokens.onAccent)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3.5)
                    .background(SanTokens.accentBright)
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("Copy 6-digit OTP code")
            }

            // Instant one-click verification link pill
            if let verifyURL {
                Button {
                    NSWorkspace.shared.open(verifyURL)
                } label: {
                    HStack(spacing: 3) {
                        Text("Verify")
                            .font(.system(size: 10, weight: .semibold))
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 8.5, weight: .bold))
                    }
                    .foregroundStyle(SanTokens.info)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3.5)
                    .background(SanTokens.info.opacity(0.15))
                    .overlay(Capsule().stroke(SanTokens.info.opacity(0.4), lineWidth: 1))
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("Open verification link: \(verifyURL.absoluteString)")
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(SanTokens.surface)
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(SanTokens.border.opacity(0.75), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private func messageReader(_ msg: TempMailMessage) -> some View {
        let otp = msg.extractedOTP
        let verifyURL = msg.extractedVerificationLink

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Button {
                    store.selectedMessageId = nil
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 9.5, weight: .bold))
                        Text("Inbox")
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                    .foregroundStyle(SanTokens.textSecondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(SanTokens.surfaceElevated)
                    .clipShape(RoundedRectangle(cornerRadius: 5))
                }
                .buttonStyle(.plain)

                Text(msg.subject)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(SanTokens.textPrimary)
                    .lineLimit(1)

                Spacer(minLength: 4)

                if let otp {
                    let tag = "reader-otp-\(msg.id)"
                    Button {
                        copyText(otp, tag: tag)
                    } label: {
                        HStack(spacing: 3.5) {
                            Image(systemName: copiedTag == tag ? "checkmark" : "doc.on.doc")
                                .font(.system(size: 8.5, weight: .bold))
                            Text(copiedTag == tag ? "Copied" : "OTP \(otp)")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                        }
                        .foregroundStyle(SanTokens.onAccent)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(SanTokens.accentBright)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }

                if let verifyURL {
                    Button {
                        NSWorkspace.shared.open(verifyURL)
                    } label: {
                        HStack(spacing: 3) {
                            Text("Open Link")
                                .font(.system(size: 10, weight: .semibold))
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 8.5, weight: .bold))
                        }
                        .foregroundStyle(SanTokens.info)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(SanTokens.info.opacity(0.16))
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }

                if store.activeMailbox?.provider.supportsRemoteDelete == true {
                    smallActionButton(icon: "trash", tint: SanTokens.danger, help: "Delete message") {
                        Task { await store.deleteMessage(msg) }
                    }
                }
            }

            HStack(spacing: 6) {
                Text("From: \(msg.from)")
                    .font(.system(size: 10))
                    .foregroundStyle(SanTokens.textSecondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(TempMailParser.relativeTimeString(from: msg.receivedAt, fallback: msg.dateString))
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(SanTokens.textMuted)
            }

            Divider().overlay(SanTokens.border.opacity(0.6))

            if store.isLoadingDetail && !msg.hasBody {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("Loading message body…")
                        .font(.system(size: 10.5))
                        .foregroundStyle(SanTokens.textSecondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical, showsIndicators: true) {
                    Text(msg.readableBody.isEmpty ? "(Empty body)" : msg.readableBody)
                        .font(.system(size: 11))
                        .foregroundStyle(SanTokens.textPrimary.opacity(0.92))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.trailing, 4)
                }
            }
        }
        .padding(9)
        .background(SanTokens.surface)
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(SanTokens.border.opacity(0.85), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    // MARK: - History Tab

    private var historyTab: some View {
        Group {
            if store.mailboxes.isEmpty {
                VStack(spacing: 6) {
                    Spacer()
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 20, weight: .light))
                        .foregroundStyle(SanTokens.textMuted)
                    Text("No saved mailboxes yet")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(SanTokens.textPrimary)
                    Text("Generated temp addresses appear here so you can re-open them anytime.")
                        .font(.system(size: 10))
                        .foregroundStyle(SanTokens.textSecondary)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(spacing: 5) {
                        ForEach(store.mailboxes) { box in
                            let isCurrent = store.activeMailbox?.id == box.id
                            HStack(spacing: 8) {
                                Button {
                                    store.selectMailbox(box)
                                    activeTab = .inbox
                                } label: {
                                    HStack(spacing: 7) {
                                        Circle()
                                            .fill(isCurrent ? SanTokens.accentBright : SanTokens.borderStrong)
                                            .frame(width: 6, height: 6)
                                        let badgeColor = providerAccent(box.provider)
                                        Text(box.provider.shortBadge)
                                            .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                                            .foregroundStyle(badgeColor)
                                            .padding(.horizontal, 4.5)
                                            .padding(.vertical, 2)
                                            .background(badgeColor.opacity(0.15))
                                            .clipShape(RoundedRectangle(cornerRadius: 4))
                                        Text(box.address)
                                            .font(.system(size: 11, weight: isCurrent ? .semibold : .medium, design: .monospaced))
                                            .foregroundStyle(SanTokens.textPrimary)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                        Spacer(minLength: 4)
                                        Text(TempMailParser.relativeTimeString(from: box.createdAt))
                                            .font(.system(size: 9.5, design: .monospaced))
                                            .foregroundStyle(SanTokens.textMuted)
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                let tag = "hist-\(box.id)"
                                smallActionButton(
                                    icon: copiedTag == tag ? "checkmark" : "doc.on.doc",
                                    tint: copiedTag == tag ? SanTokens.accentBright : SanTokens.textSecondary,
                                    help: "Copy address"
                                ) {
                                    copyText(box.address, tag: tag)
                                }

                                smallActionButton(
                                    icon: "trash",
                                    tint: SanTokens.textMuted,
                                    help: "Remove from history"
                                ) {
                                    store.removeMailbox(box)
                                }
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .background(isCurrent ? SanTokens.surfaceElevated : SanTokens.surface)
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(isCurrent ? SanTokens.accentBorder : SanTokens.border.opacity(0.75), lineWidth: 1)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                    }
                    .padding(.bottom, 4)
                }
            }
        }
    }

    // MARK: - Setup Tab

    private var setupTab: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 9) {
                // Provider Picker
                HStack(spacing: 8) {
                    Text("Provider")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(SanTokens.textSecondary)
                        .frame(width: 72, alignment: .leading)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 4) {
                            ForEach(TempMailProvider.allCases) { prov in
                                Button {
                                    store.provider = prov
                                    if !prov.supportsCustomAddress {
                                        showingCustomForm = false
                                    }
                                    store.statusError = nil
                                    store.statusNote = nil
                                    Task { await store.refreshDomains(silent: true) }
                                } label: {
                                    Text(prov.displayName)
                                        .font(.system(size: 10.5, weight: store.provider == prov ? .semibold : .medium))
                                        .foregroundStyle(store.provider == prov ? SanTokens.onAccent : SanTokens.textSecondary)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 4)
                                        .background(store.provider == prov ? SanTokens.accentBright : SanTokens.surfaceElevated)
                                        .clipShape(RoundedRectangle(cornerRadius: 6))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                switch store.provider {
                case .cloudflare:
                    // Cloudflare Worker URL
                    HStack(spacing: 8) {
                        Text("Worker URL")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(SanTokens.textSecondary)
                            .frame(width: 72, alignment: .leading)

                        TextField("https://your-worker.workers.dev", text: $cfURLDraft)
                            .textFieldStyle(.plain)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(SanTokens.textPrimary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(SanTokens.bg)
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(SanTokens.border, lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            .onSubmit { applySetupAndTest() }
                    }

                    // Optional X-API-Key (Keychain)
                    HStack(spacing: 8) {
                        Text("API Key")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(SanTokens.textSecondary)
                            .frame(width: 72, alignment: .leading)

                        SecureField(store.hasCloudflareAPIKey ? "Saved in Keychain (enter to replace)" : "Optional X-API-Key (Keychain)", text: $apiKeyDraft)
                            .textFieldStyle(.plain)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(SanTokens.textPrimary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(SanTokens.bg)
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(SanTokens.border, lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            .onSubmit { applySetupAndTest() }

                        if store.hasCloudflareAPIKey {
                            Button("Clear") {
                                store.saveCloudflareAPIKey("")
                                apiKeyDraft = ""
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(SanTokens.danger)
                        }
                    }

                    Text("Compatible with vwh/temp-mail Cloudflare Worker (/domains, /emails/{addr}, /inbox/{id}). API Key stays in macOS Keychain.")
                        .font(.system(size: 9.5))
                        .foregroundStyle(SanTokens.textMuted)

                case .richmail:
                    // RichMail URL
                    HStack(spacing: 8) {
                        Text("Base URL")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(SanTokens.textSecondary)
                            .frame(width: 72, alignment: .leading)

                        TextField(TempMailDefaults.defaultRichMailBaseURL, text: $richMailURLDraft)
                            .textFieldStyle(.plain)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(SanTokens.textPrimary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(SanTokens.bg)
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(SanTokens.border, lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            .onSubmit { applySetupAndTest() }
                    }

                    Text("Public RichMail service (no API key needed). First request may take ~30s on Render free tier cold start.")
                        .font(.system(size: 9.5))
                        .foregroundStyle(SanTokens.textMuted)

                case .mailporary:
                    HStack(spacing: 8) {
                        Text("Base URL")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(SanTokens.textSecondary)
                            .frame(width: 72, alignment: .leading)

                        TextField(TempMailDefaults.defaultMailporaryBaseURL, text: $mailporaryURLDraft)
                            .textFieldStyle(.plain)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(SanTokens.textPrimary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(SanTokens.bg)
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(SanTokens.border, lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            .onSubmit { applySetupAndTest() }
                    }

                    Text("Uses built-in Mailporary domains (may expire upstream) and automatically bootstraps an in-memory edge_sid browser session.")
                        .font(.system(size: 9.5))
                        .foregroundStyle(SanTokens.textMuted)

                case .mailporaryOutlook:
                    HStack(spacing: 8) {
                        Text("Base URL")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(SanTokens.textSecondary)
                            .frame(width: 72, alignment: .leading)

                        TextField(TempMailDefaults.defaultMailporaryBaseURL, text: $mailporaryURLDraft)
                            .textFieldStyle(.plain)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(SanTokens.textPrimary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(SanTokens.bg)
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(SanTokens.border, lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            .onSubmit { applySetupAndTest() }
                    }

                    Text("Requests @outlook.com / @hotmail.com addresses from Mailporary's upstream pool using an in-memory edge_sid session.")
                        .font(.system(size: 9.5))
                        .foregroundStyle(SanTokens.textMuted)

                case .google:
                    HStack(spacing: 8) {
                        Text("Gmail")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(SanTokens.textSecondary)
                            .frame(width: 72, alignment: .leading)

                        TextField("you@gmail.com", text: $gmailEmailDraft)
                            .textFieldStyle(.plain)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(SanTokens.textPrimary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(SanTokens.bg)
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(SanTokens.border, lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            .onSubmit { applySetupAndTest() }
                    }

                    HStack(spacing: 8) {
                        Text("App Pass")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(SanTokens.textSecondary)
                            .frame(width: 72, alignment: .leading)

                        SecureField(store.hasGmailAppPassword ? "Saved in Keychain (enter to replace)" : "16-char Google App Password", text: $gmailAppPasswordDraft)
                            .textFieldStyle(.plain)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(SanTokens.textPrimary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(SanTokens.bg)
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(SanTokens.border, lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            .onSubmit { applySetupAndTest() }

                        if store.hasGmailAppPassword {
                            Button("Clear") {
                                store.saveGmailAppPassword("")
                                gmailAppPasswordDraft = ""
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(SanTokens.danger)
                        }
                    }

                    HStack(spacing: 8) {
                        Text("Alias Mode")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(SanTokens.textSecondary)
                            .frame(width: 72, alignment: .leading)

                        HStack(spacing: 4) {
                            ForEach(GmailAliasMode.allCases) { mode in
                                Button {
                                    store.gmailAliasMode = mode
                                } label: {
                                    Text(mode.displayName)
                                        .font(.system(size: 10, weight: store.gmailAliasMode == mode ? .semibold : .medium))
                                        .foregroundStyle(store.gmailAliasMode == mode ? SanTokens.accentBright : SanTokens.textSecondary)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3.5)
                                        .background(store.gmailAliasMode == mode ? SanTokens.accentSoft : SanTokens.surfaceElevated)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 5)
                                                .stroke(store.gmailAliasMode == mode ? SanTokens.accentBorder : SanTokens.border.opacity(0.6), lineWidth: 1)
                                        )
                                        .clipShape(RoundedRectangle(cornerRadius: 5))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        Spacer()
                    }

                    Text("Generates Gmail dot/plus aliases and reads matching messages read-only via imap.gmail.com:993. App Password stays in macOS Keychain.")
                        .font(.system(size: 9.5))
                        .foregroundStyle(SanTokens.textMuted)
                }

                HStack(spacing: 8) {
                    Button {
                        applySetupAndTest()
                    } label: {
                        HStack(spacing: 5) {
                            if store.isLoadingDomains {
                                ProgressView().controlSize(.mini).scaleEffect(0.75)
                            } else {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 10))
                            }
                            Text(setupActionButtonTitle)
                                .font(.system(size: 10.5, weight: .semibold))
                        }
                        .foregroundStyle(SanTokens.onAccent)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .background(SanTokens.accentBright)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                    .disabled(store.isLoadingDomains)

                    if let note = store.statusNote {
                        Text(note)
                            .font(.system(size: 10))
                            .foregroundStyle(SanTokens.accentBright)
                    } else if let err = store.statusError {
                        Text(err)
                            .font(.system(size: 10))
                            .foregroundStyle(SanTokens.danger)
                            .lineLimit(1)
                    }
                    Spacer()
                }

                if store.provider.usesDomainsList && !store.domains.isEmpty {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Active Domains (\(store.domains.count)) — click to pin default")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(SanTokens.textSecondary)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 5) {
                                ForEach(store.domains, id: \.self) { dom in
                                    let pinned = store.selectedDomain == dom
                                    Button {
                                        store.selectedDomain = dom
                                    } label: {
                                        Text("@\(dom)")
                                            .font(.system(size: 10, weight: pinned ? .semibold : .regular, design: .monospaced))
                                            .foregroundStyle(pinned ? SanTokens.accentBright : SanTokens.textSecondary)
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 3)
                                            .background(pinned ? SanTokens.accentSoft : SanTokens.surfaceElevated)
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 5)
                                                    .stroke(pinned ? SanTokens.accentBorder : SanTokens.border.opacity(0.6), lineWidth: 1)
                                            )
                                            .clipShape(RoundedRectangle(cornerRadius: 5))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
            }
            .padding(10)
            .background(SanTokens.surface)
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(SanTokens.border.opacity(0.85), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
    }

    private var setupActionButtonTitle: String {
        switch store.provider {
        case .google: "Save & Test IMAP"
        case .mailporaryOutlook: "Save & Verify"
        case .cloudflare, .richmail, .mailporary: "Save & Load Domains"
        }
    }

    private func applySetupAndTest() {
        switch store.provider {
        case .cloudflare:
            store.cloudflareBaseURL = cfURLDraft.trimmingCharacters(in: .whitespacesAndNewlines)
            if !apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                store.saveCloudflareAPIKey(apiKeyDraft)
                apiKeyDraft = ""
            }
        case .richmail:
            let trimmed = richMailURLDraft.trimmingCharacters(in: .whitespacesAndNewlines)
            store.richMailBaseURL = trimmed.isEmpty ? TempMailDefaults.defaultRichMailBaseURL : trimmed
            richMailURLDraft = store.richMailBaseURL
        case .mailporary, .mailporaryOutlook:
            let trimmed = mailporaryURLDraft.trimmingCharacters(in: .whitespacesAndNewlines)
            store.mailporaryBaseURL = trimmed.isEmpty ? TempMailDefaults.defaultMailporaryBaseURL : trimmed
            mailporaryURLDraft = store.mailporaryBaseURL
        case .google:
            store.gmailEmail = gmailEmailDraft.trimmingCharacters(in: .whitespacesAndNewlines)
            gmailEmailDraft = store.gmailEmail
            if !gmailAppPasswordDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                store.saveGmailAppPassword(gmailAppPasswordDraft)
                gmailAppPasswordDraft = ""
            }
        }
        Task { await store.refreshDomains(silent: false) }
    }

    // MARK: - Helpers

    private func smallActionButton(icon: String, tint: Color, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 24, height: 22)
                .background(SanTokens.surfaceElevated)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(SanTokens.border.opacity(0.7), lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .help(help)
    }
}
#endif
