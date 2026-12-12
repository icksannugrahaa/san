#if !APPSTORE
import SwiftUI
import AppKit

/// Notch Translate: any text into any language Flow can write, through the chat's provider.
/// Adapts cleanly between compact (640×320) and expanded (900×500) island sizes.
struct TranslateIslandView: View {
    private static let autoCode = "auto"

    @ObservedObject var state: AppState
    @Environment(\.islandViewActive) private var active

    @AppStorage("flowTranslateToolFrom") private var source = "auto"
    @AppStorage("flowTranslateToolTo") private var target = ""
    @State private var selectedSource = "auto"
    @State private var selectedTarget = ""
    @State private var lastTargetBeforeSwap = "en-US"
    @State private var swapTurns: Double = 0
    @State private var input = ""
    @State private var output = ""
    @State private var busy = false
    @State private var failed = false
    @State private var failure: String?
    @State private var copied = false

    private var enlarged: Bool { state.islandEnlarged }

    private var sourceLanguage: FlowLanguage? {
        selectedSource == Self.autoCode ? nil : FlowLanguages.language(selectedSource)
    }

    private var targetLanguage: FlowLanguage? {
        FlowLanguages.language(target)
            ?? FlowLanguages.language("en-US")
    }

    private var sourceLabel: String {
        sourceLanguage?.name ?? "Auto-detect"
    }

    private var targetLabel: String {
        targetLanguage?.name ?? "English"
    }

    private var canTranslate: Bool {
        FlowCleanup.canTranslate(with: state.chatProvider)
    }

    private var trimmedInput: String {
        input.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: enlarged ? 12 : 8) {
            headerRow

            HStack(spacing: enlarged ? 12 : 8) {
                sourcePane
                resultPane
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, enlarged ? 14 : 10)
        .padding(.vertical, enlarged ? 10 : 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear {
            if source != Self.autoCode && FlowLanguages.language(source) == nil {
                source = Self.autoCode
            }
            selectedSource = source
            if FlowLanguages.language(target) == nil { target = "en-US" }
            selectedTarget = targetLanguage?.code ?? "en-US"
            if selectedTarget != "en-US" {
                lastTargetBeforeSwap = "en-US"
            }
            if active { focusPanel() }
        }
        .onChange(of: active) { _, nowActive in
            if nowActive { focusPanel() }
        }
    }

    // MARK: - Header Toolbar

    private var headerRow: some View {
        HStack(spacing: 8) {
            HStack(spacing: 7) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(SanTokens.accentSoft)
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .stroke(SanTokens.accentBorder, lineWidth: 0.8)
                        )
                    Image(systemName: "character.bubble.fill")
                        .font(.system(size: enlarged ? 12 : 11, weight: .semibold))
                        .foregroundStyle(SanTokens.accentBright)
                }
                .frame(width: enlarged ? 26 : 22, height: enlarged ? 26 : 22)

                Text("hub.page.translate")
                    .font(.system(size: enlarged ? 14 : 12.5, weight: .semibold))
                    .foregroundStyle(SanTokens.textPrimary)
            }

            Spacer(minLength: 4)

            // Language pair control: [Source ⌄] ⇄ [Target ⌄]
            HStack(spacing: 4) {
                Menu {
                    Button {
                        selectSource(Self.autoCode)
                    } label: {
                        HStack {
                            Text("Auto-detect")
                            if selectedSource == Self.autoCode {
                                Image(systemName: "checkmark")
                            }
                        }
                    }

                    Divider()

                    ForEach(FlowLanguages.sorted) { lang in
                        Button {
                            selectSource(lang.code)
                        } label: {
                            HStack {
                                Text(verbatim: lang.name)
                                if lang.code == selectedSource {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: sourceLanguage == nil ? "wand.and.stars" : "globe")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(sourceLanguage == nil ? SanTokens.textSecondary : SanTokens.accentBright)
                        Text(verbatim: sourceLabel)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(SanTokens.textPrimary)
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8, weight: .semibold))
                            .foregroundStyle(SanTokens.textMuted)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(SanTokens.surfaceElevated)
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .stroke(SanTokens.border, lineWidth: 0.9)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()

                // 1-click Switch button (swaps languages & text between left and right)
                Button {
                    switchSides()
                } label: {
                    Image(systemName: "arrow.left.arrow.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(SanTokens.accentBright)
                        .rotationEffect(.degrees(swapTurns * 180))
                        .frame(width: 26, height: 24)
                        .background(SanTokens.accentSoft)
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .stroke(SanTokens.accentBorder, lineWidth: 0.8)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)
                .help("Switch source and target languages")

                Menu {
                    ForEach(FlowLanguages.sorted) { lang in
                        Button {
                            selectTarget(lang.code)
                        } label: {
                            HStack {
                                Text(verbatim: lang.name)
                                if lang.code == selectedTarget {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "globe")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(SanTokens.accentBright)
                        Text(verbatim: targetLabel)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(SanTokens.textPrimary)
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8, weight: .semibold))
                            .foregroundStyle(SanTokens.textMuted)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(SanTokens.surfaceElevated)
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .stroke(SanTokens.border, lineWidth: 0.9)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
            }

            // Provider selector
            Menu {
                ForEach(FlowCleanup.translateProviders, id: \.self) { provider in
                    Button {
                        state.chatProvider = provider
                    } label: {
                        HStack {
                            Text(verbatim: provider.displayName)
                            if provider == state.chatProvider {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Circle()
                        .fill(canTranslate ? SanTokens.accentBright : SanTokens.amber)
                        .frame(width: 6, height: 6)
                    Text(verbatim: state.chatProvider.displayName)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(SanTokens.textSecondary)
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(SanTokens.textMuted)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(SanTokens.surfaceElevated)
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(SanTokens.border, lineWidth: 0.9)
                )
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
    }

    // MARK: - Left Pane (Source)

    private var sourcePane: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Pane top bar
            HStack(spacing: 6) {
                HStack(spacing: 4) {
                    Image(systemName: sourceLanguage == nil ? "wand.and.stars" : "globe")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(sourceLanguage == nil ? SanTokens.textMuted : SanTokens.textSecondary)
                    Text(verbatim: sourceLabel.uppercased())
                        .font(.system(size: 9.5, weight: .semibold))
                        .tracking(0.5)
                        .foregroundStyle(sourceLanguage == nil ? SanTokens.textMuted : SanTokens.textPrimary)
                        .lineLimit(1)
                }

                if !input.isEmpty {
                    Text("\(input.count)")
                        .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(SanTokens.textMuted)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(SanTokens.surfaceElevated)
                        .clipShape(Capsule())
                }

                Spacer(minLength: 4)

                Button {
                    focusPanel()
                    if let pasted = NSPasteboard.general.string(forType: .string), !pasted.isEmpty {
                        input = pasted
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "doc.on.clipboard")
                            .font(.system(size: 9.5))
                        Text("Paste")
                            .font(.system(size: 10, weight: .medium))
                    }
                    .foregroundStyle(SanTokens.textSecondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(SanTokens.surfaceElevated)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                }
                .buttonStyle(.plain)
                .help("Paste from clipboard")

                if !input.isEmpty || !output.isEmpty {
                    Button {
                        clear()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(SanTokens.textMuted)
                            .frame(width: 20, height: 20)
                            .background(SanTokens.surfaceElevated)
                            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .help("Clear")
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 8)
            .padding(.bottom, 6)

            Divider().overlay(SanTokens.border.opacity(0.6))

            // Text input area
            ZStack(alignment: .topLeading) {
                TextEditor(text: $input)
                    .font(.system(size: enlarged ? 13 : 11.5))
                    .foregroundStyle(SanTokens.textPrimary)
                    .scrollContentBackground(.hidden)
                    .writingToolsBehavior(.disabled)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 6)

                if input.isEmpty {
                    Text("hub.translate-placeholder")
                        .font(.system(size: enlarged ? 13 : 11.5))
                        .foregroundStyle(SanTokens.textMuted)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 8)
                        .allowsHitTesting(false)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider().overlay(SanTokens.border.opacity(0.6))

            // Pane footer bar
            HStack(spacing: 8) {
                Text("⌘↵")
                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(SanTokens.textMuted)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(SanTokens.surfaceElevated)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))

                Spacer(minLength: 4)

                Button {
                    translate()
                } label: {
                    HStack(spacing: 5) {
                        if busy {
                            ProgressView()
                                .controlSize(.mini)
                                .tint(SanTokens.onAccent)
                        } else {
                            Image(systemName: "sparkles")
                                .font(.system(size: 10, weight: .semibold))
                        }
                        Text(busy ? String(localized: "hub.translate-busy")
                                  : String(localized: "hub.translate-action"))
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(SanTokens.onAccent)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5)
                    .background(
                        (busy || trimmedInput.isEmpty || !canTranslate)
                            ? SanTokens.accent.opacity(0.45)
                            : SanTokens.accentBright
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(busy || trimmedInput.isEmpty || !canTranslate)
                .keyboardShortcut(.return, modifiers: .command)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
        }
        .background(SanTokens.surface)
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(SanTokens.border, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: - Right Pane (Result)

    private var resultBorderColor: Color {
        if failed { return SanTokens.danger.opacity(0.5) }
        if !output.isEmpty { return SanTokens.accentBorder }
        return SanTokens.border
    }

    private var resultPane: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Pane top bar
            HStack(spacing: 6) {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.right")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(SanTokens.accentBright)
                    Text(verbatim: targetLabel.uppercased())
                        .font(.system(size: 9.5, weight: .semibold))
                        .tracking(0.5)
                        .foregroundStyle(SanTokens.accentBright)
                        .lineLimit(1)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(SanTokens.accentSoft)
                .clipShape(Capsule())

                Spacer(minLength: 4)

                if !output.isEmpty {
                    Button {
                        copyOutput()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                                .font(.system(size: 9.5, weight: .semibold))
                            Text(copied ? "Copied" : String(localized: "hub.copy"))
                                .font(.system(size: 10, weight: .semibold))
                        }
                        .foregroundStyle(copied ? SanTokens.onAccent : SanTokens.textPrimary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(copied ? SanTokens.accentBright : SanTokens.surfaceElevated)
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 8)
            .padding(.bottom, 6)

            Divider().overlay(SanTokens.border.opacity(0.6))

            // Result body
            Group {
                if !canTranslate {
                    VStack(spacing: 8) {
                        Image(systemName: "key.fill")
                            .font(.system(size: 16))
                            .foregroundStyle(SanTokens.amber)
                        Text(verbatim: "\(state.chatProvider.displayName) isn't configured yet")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(SanTokens.textSecondary)
                            .multilineTextAlignment(.center)
                        Button(String(localized: "hub.open-settings")) {
                            NotificationCenter.default.post(name: .openFullSettings, object: "chat")
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(SanTokens.textPrimary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(SanTokens.surfaceElevated)
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .stroke(SanTokens.borderStrong, lineWidth: 0.8)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if busy {
                    VStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                            .tint(SanTokens.accentBright)
                        Text("Translating to \(targetLabel)…")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(SanTokens.textSecondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if failed {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(SanTokens.danger)
                            Text("hub.translate-failed")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(SanTokens.danger)
                            Spacer()
                            Button("Retry") { translate() }
                                .buttonStyle(.plain)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(SanTokens.textPrimary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(SanTokens.surfaceElevated)
                                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                        }
                        if let failure {
                            ScrollView {
                                Text(failure)
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(SanTokens.textSecondary)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                } else if !output.isEmpty {
                    ScrollView {
                        Text(output)
                            .font(.system(size: enlarged ? 13.5 : 12))
                            .lineSpacing(3)
                            .foregroundStyle(SanTokens.textPrimary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    VStack(spacing: 6) {
                        Image(systemName: "text.bubble")
                            .font(.system(size: enlarged ? 22 : 18, weight: .light))
                            .foregroundStyle(SanTokens.textMuted.opacity(0.6))
                        Text("Translation will appear here")
                            .font(.system(size: 11))
                            .foregroundStyle(SanTokens.textMuted)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .background(SanTokens.surface)
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(resultBorderColor, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: - Actions

    private func selectSource(_ code: String) {
        if code != Self.autoCode && code == selectedTarget {
            // Avoid same source & target by swapping target to previous source (or fallback)
            let fallback = selectedSource != Self.autoCode ? selectedSource : fallbackTarget(avoiding: code)
            selectedTarget = fallback
            target = fallback
        }
        selectedSource = code
        source = code
    }

    private func selectTarget(_ code: String) {
        if code != selectedTarget {
            lastTargetBeforeSwap = selectedTarget
        }
        if selectedSource == code {
            selectedSource = Self.autoCode
            source = Self.autoCode
        }
        selectedTarget = code
        target = code
    }

    private func fallbackTarget(avoiding code: String) -> String {
        if lastTargetBeforeSwap != code && FlowLanguages.language(lastTargetBeforeSwap) != nil {
            return lastTargetBeforeSwap
        }
        if code != "en-US", FlowLanguages.language("en-US") != nil {
            return "en-US"
        }
        let localePrefix = Locale.current.language.languageCode?.identifier ?? "id"
        if let local = FlowLanguages.sorted.first(where: { $0.code.hasPrefix(localePrefix) && $0.code != code }) {
            return local.code
        }
        return FlowLanguages.sorted.first(where: { $0.code != code })?.code ?? "en-US"
    }

    private func switchSides() {
        withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
            swapTurns += 1
        }
        let oldSource = selectedSource
        let oldTarget = selectedTarget

        if oldSource == Self.autoCode {
            let newTarget = fallbackTarget(avoiding: oldTarget)
            lastTargetBeforeSwap = oldTarget
            selectedSource = oldTarget
            source = oldTarget
            selectedTarget = newTarget
            target = newTarget
        } else {
            lastTargetBeforeSwap = oldTarget
            selectedSource = oldTarget
            source = oldTarget
            selectedTarget = oldSource
            target = oldSource
        }

        if !output.isEmpty {
            let previousInput = input
            input = output
            output = previousInput
        }
        failed = false
        failure = nil
        copied = false
    }

    private func focusPanel() {
        NSApp.windows.first(where: { $0 is IslandPanel })?.makeKey()
    }

    private func copyOutput() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(output, forType: .string)
        copied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            copied = false
        }
    }

    private func clear() {
        input = ""
        output = ""
        failed = false
        failure = nil
        copied = false
    }

    private func translate() {
        guard let targetLanguage, !busy, !trimmedInput.isEmpty else { return }
        let text = input
        busy = true
        failed = false
        failure = nil
        copied = false
        Task { @MainActor in
            let outcome = await FlowCleanup.translate(
                text,
                from: sourceLanguage,
                to: targetLanguage,
                provider: state.chatProvider
            )
            busy = false
            failure = outcome.failure
            output = outcome.text == text ? "" : outcome.text
            failed = output.isEmpty
        }
    }
}
#endif
