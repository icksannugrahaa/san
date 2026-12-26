#if !APPSTORE
import AppKit
import SwiftUI

/// SAN Flow → Translate: any text, into any of the languages Flow can write, by Claude.
/// The same Claude Code or key as the dictation (FlowCleanup.swift), and the same language list
/// (FlowLanguages.swift): the dictation's "Translate to" and this page speak the same languages.
struct HubTranslatePage: View {
    @ObservedObject private var store = FlowStore.shared
    /// The chat's provider, the same choice as the Chat page: Translate answers through it.
    @ObservedObject private var state = AppState.shared
    /// The language of this page, remembered apart from the dictation's: translating a text here
    /// never changes where the dictation pastes.
    @AppStorage("flowTranslateToolTo") private var target = ""
    /// The Picker's selection: a tag that exists in the list, saved to `target` when it changes.
    @State private var selected = ""
    @State private var input = ""
    @State private var output = ""
    @State private var busy = false
    @State private var failed = false
    @State private var signedOut: String?
    @State private var keyStoodIn = false
    @State private var failure: String?
    @State private var copied = false

    /// The chosen language; the dictation's when this page was never used, else the Mac's own.
    private var language: FlowLanguage? {
        FlowLanguages.language(target)
            ?? FlowLanguages.language(store.translateTo)
            ?? FlowLanguages.all.first {
                $0.code.hasPrefix(Locale.current.language.languageCode?.identifier ?? "en")
            }
            ?? FlowLanguages.language("en-US")
    }

    var body: some View {
        HubPageScaffold(title: String(localized: "hub.page.translate"),
                        subtitle: String(localized: "hub.translate-sub")) {
            if !FlowCleanup.canTranslate(with: state.chatProvider) {
                HubCard {
                    HStack(spacing: 10) {
                        Image(systemName: "key")
                            .foregroundColor(HubTheme.accent)
                        if state.chatProvider == .anthropic {
                            Text("hub.cleanup-key")
                                .font(.system(size: 12.5))
                                .foregroundColor(Color(hex: "#C7CAD0"))
                                .fixedSize(horizontal: false, vertical: true)
                        } else {
                            Text(verbatim: state.chatProvider.displayName)
                                .font(.system(size: 12.5))
                                .foregroundColor(Color(hex: "#C7CAD0"))
                        }
                        Spacer()
                        Button(String(localized: "hub.open-settings")) {
                            NotificationCenter.default.post(name: .openFullSettings, object: "chat")
                        }
                        .buttonStyle(HubButtonStyle())
                    }
                }
            }

            HubCard {
                HubRow(title: String(localized: "hub.translate-to"),
                       detail: language.map {
                           String(format: String(localized: "flow.translate-on %@"), $0.name)
                       } ?? String(localized: "flow.translate-detail")) {
                    Picker("", selection: $selected) {
                        ForEach(FlowLanguages.sorted) { Text(verbatim: $0.name).tag($0.code) }
                    }
                    .labelsHidden()
                    .fixedSize()
                    .onChange(of: selected) { _, code in target = code }
                }
                HubDivider()
                HubRow(title: String(localized: "Provider"),
                       detail: state.activeChatModel) {
                    Picker("", selection: $state.chatProvider) {
                        ForEach(FlowCleanup.translateProviders, id: \.self) {
                            Text(verbatim: $0.displayName).tag($0)
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                HubDivider()
                HubLabel(String(localized: "hub.translate-input"))
                TextEditor(text: $input)
                    .font(.system(size: 13))
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .frame(height: 120)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(HubTheme.field))
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.white.opacity(0.1)))
                    .overlay(alignment: .topLeading) {
                        if input.isEmpty {
                            Text("hub.translate-placeholder")
                                .font(.system(size: 13))
                                .foregroundColor(HubTheme.muted)
                                .padding(.horizontal, 13)
                                .padding(.vertical, 8)
                                .allowsHitTesting(false)
                        }
                    }
                HStack(spacing: 8) {
                    Button(busy ? String(localized: "hub.translate-busy")
                                : String(localized: "hub.translate-action")) {
                        translate()
                    }
                    .buttonStyle(HubButtonStyle(primary: true))
                    .disabled(busy || input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                              || !FlowCleanup.canTranslate(with: state.chatProvider))
                    Button(String(localized: "hub.cancel")) { clear() }
                        .buttonStyle(HubButtonStyle())
                        .disabled(busy || (input.isEmpty && output.isEmpty))
                    Spacer()
                    if busy { ProgressView().controlSize(.small) }
                }
            }

            if failed {
                HubCard {
                    Text("hub.translate-failed")
                        .font(.system(size: 12.5))
                        .foregroundColor(HubTheme.secondary)
                    if let failure {
                        Text(failure)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundColor(HubTheme.muted)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            if !output.isEmpty {
                HubCard {
                    HStack(spacing: 8) {
                        HubLabel(String(localized: "hub.translate-result"))
                        Spacer()
                        HubIconButton(symbol: copied ? "checkmark" : "doc.on.doc",
                                      help: String(localized: "hub.copy")) {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(output, forType: .string)
                            copied = true
                        }
                    }
                    Text(output)
                        .font(.system(size: 13.5))
                        .lineSpacing(2)
                        .foregroundColor(Color(hex: "#D5D7DB"))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                    if let signedOut {
                        Text(String(format: String(localized: "hub.translate-signed-out %@"), signedOut))
                            .font(.system(size: 12))
                            .foregroundColor(HubTheme.secondary)
                    } else if keyStoodIn {
                        Text("hub.translate-key-stood-in")
                            .font(.system(size: 12))
                            .foregroundColor(HubTheme.secondary)
                    }
                }
            }
        }
        .onAppear {
            if FlowLanguages.language(target) == nil { target = language?.code ?? "en-US" }
            selected = language?.code ?? "en-US"
        }
    }

    private func translate() {
        guard let language, !busy else { return }
        let text = input
        busy = true
        failed = false
        copied = false
        signedOut = nil
        keyStoodIn = false
        failure = nil
        Task { @MainActor in
            let outcome = await FlowCleanup.translate(text, to: language, provider: state.chatProvider)
            busy = false
            signedOut = outcome.signedOut?.displayName
            keyStoodIn = outcome.keyStoodIn
            failure = outcome.failure
            if outcome.text == text {
                output = ""
                failed = true
            } else {
                output = outcome.text
            }
        }
    }

    private func clear() {
        input = ""
        output = ""
        failed = false
        signedOut = nil
        keyStoodIn = false
        failure = nil
        copied = false
    }
}
#endif
