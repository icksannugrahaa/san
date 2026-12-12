import SwiftUI
import UIKit
#if canImport(FoundationModels)
import FoundationModels
#endif

// MARK: - Translate
//
// Translate any text into the language you pick, on the iPhone. Apple's model
// runs here (iOS 26+, Apple Intelligence on): nothing leaves the phone, like
// SanDock's chat. The languages are the Mac Flow ones, shared through SanKit.

@MainActor
@Observable
final class SanDockTranslate {
    /// Into which language. The device's own language when the list has it.
    var target: FlowLanguage = SanDockTranslate.deviceLanguage {
        didSet { clear() }
    }
    private(set) var result = ""
    private(set) var error: String?
    private(set) var working = false

    /// Why translation can't run here, or nil when it can.
    var unavailableReason: String? { SanDockChat.shared.unavailableReason }

    static let deviceLanguage: FlowLanguage = {
        let code = Locale.current.language.languageCode?.identifier ?? "en"
        return FlowLanguages.all.first { $0.code == code || $0.code.hasPrefix(code + "-") }
            ?? FlowLanguages.all.first { $0.code == "en-US" }
            ?? FlowLanguages.all[0]
    }()

    func clear() {
        result = ""
        error = nil
    }

    func translate(_ text: String) async {
        let source = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !source.isEmpty, !working else { return }
        working = true
        defer { working = false }
        clear()
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            if let reason = unavailableReason { error = reason; return }
            await run(source)
            return
        }
        #endif
        error = unavailableReason ?? "Translation needs iOS 26 or later."
    }

    #if canImport(FoundationModels)
    @available(iOS 26.0, *)
    private func run(_ source: String) async {
        let language = target.englishName
        let hint = target.hint.isEmpty ? "" : " \(target.hint)"
        // A fresh session per translation: the text never piles up in the model's small context.
        let session = LanguageModelSession(instructions: """
        You are a translator. Translate the user's text into \(language).\(hint)
        Keep the meaning, tone and formatting: line breaks, lists, code, names and numbers stay as they are.
        Reply with the translation only: no preamble, no quotes, no explanation. If the text is already in \
        \(language), polish it lightly and reply with it. If a word has no equivalent, keep it and add a short \
        gloss in parentheses.
        """)
        do {
            // Low temperature: a translation should not wander.
            for try await snapshot in session.streamResponse(to: source, options: GenerationOptions(temperature: 0.2)) {
                result = snapshot.content
            }
            if result.isEmpty { error = "The model had nothing to say. Try again." }
        } catch let error as LanguageModelSession.GenerationError {
            switch error {
            case .exceededContextWindowSize:
                self.error = "This text is too long for the iPhone's model. Try a shorter part."
            case .guardrailViolation:
                self.error = "Apple's model won't translate that one."
            case .unsupportedLanguageOrLocale:
                self.error = "Apple's model doesn't speak that language yet. Try another one."
            default:
                self.error = "Translation failed. Try again."
            }
        } catch {
            self.error = "Translation failed. Try again."
        }
    }
    #endif
}

struct TranslateView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var model = SanDockTranslate()
    @State private var text = ""
    @State private var copied = false
    @FocusState private var focused: Bool

    private var canTranslate: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !model.working && model.unavailableReason == nil
    }

    var body: some View {
        NavigationStack {
            ZStack {
                ChatBackdrop(active: model.working).ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        targetPicker
                        inputCard
                        actionRow
                        if let reason = model.unavailableReason {
                            Text(reason)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .padding(14)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .glassCard()
                        } else if let error = model.error {
                            Text(error)
                                .font(.subheadline)
                                .foregroundStyle(.red)
                                .padding(.horizontal, 4)
                        }
                        resultCard
                    }
                    .padding(16)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationTitle("Translate")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private var targetPicker: some View {
        HStack {
            Text("Translate to").font(.subheadline.weight(.semibold))
            Spacer(minLength: 12)
            Picker("Translate to", selection: $model.target) {
                ForEach(FlowLanguages.sorted) { language in
                    Text(language.name).tag(language)
                }
            }
            .pickerStyle(.menu)
            .tint(.sandock)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .glassCard(cornerRadius: 18)
    }

    private var inputCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Text to translate")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
            TextEditor(text: $text)
                .focused($focused)
                .scrollContentBackground(.hidden)
                .frame(minHeight: 130)
                .overlay(alignment: .topLeading) {
                    if text.isEmpty {
                        Text("Type or paste text…")
                            .foregroundStyle(.tertiary)
                            .padding(.top, 8)
                            .padding(.leading, 5)
                            .allowsHitTesting(false)
                    }
                }
        }
        .padding(14)
        .glassCard()
    }

    private var actionRow: some View {
        HStack(spacing: 10) {
            Button {
                focused = false
                Task { await model.translate(text) }
            } label: {
                Label(model.working ? "Translating…" : "Translate", systemImage: "character.bubble")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(.sandock)
            .disabled(!canTranslate)
            if !model.result.isEmpty || model.error != nil {
                Button("Clear") {
                    model.clear()
                    text = ""
                    copied = false
                }
                .buttonStyle(.bordered)
                .tint(.secondary)
            }
        }
    }

    @ViewBuilder private var resultCard: some View {
        if model.working, model.result.isEmpty {
            HStack(spacing: 10) {
                ProgressView()
                Text("Translating…").foregroundStyle(.secondary)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassCard()
        } else if !model.result.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Translation")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        UIPasteboard.general.string = model.result
                        copied = true
                        Haptics.impact()
                    } label: {
                        Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                            .font(.footnote.weight(.semibold))
                    }
                    .tint(.sandock)
                }
                Text(model.result)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(14)
            .glassCard()
        }
    }
}
