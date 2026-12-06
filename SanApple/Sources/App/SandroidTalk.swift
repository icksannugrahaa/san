#if !APPSTORE
import AppKit

// MARK: - Talking to a Sandroid
//
// What Telegram, WhatsApp and the notch share when you write to a Sandroid: what a sentence asks
// (run, pause, wake up, a question, a new time, a pause until a date), and the answer to a
// question, written by Claude as the Sandroid from its last runs (the same path as Flow's).
// In the notch's chat, "@Night Shift …" goes to that Sandroid instead of the chat's model.

@MainActor
enum SandroidTalk {
    enum Intent { case run, on, off, last, question, other }

    /// A few words make a command, a "?" (or a question word) a question; anything else could be
    /// an order for a run or something to answer.
    static func intent(of text: String) -> Intent {
        let t = SandroidPhrases.folded(text)
        if t.trimmingCharacters(in: .whitespaces).isEmpty { return .run }
        if text.trimmingCharacters(in: .whitespaces).hasSuffix("?") { return .question }
        func has(_ words: [String]) -> Bool { words.contains { t.contains($0) } }
        func only(_ words: [String]) -> Bool { words.contains { t == " \($0) " } }
        // asked without a "?": "tu as fait quoi hier", "what did you do"
        if has([" quoi ", " pourquoi ", " comment ", " combien ", " est-ce ", " qu'est-ce", " t'as fait", " tu as fait",
                " as-tu ", " what ", " why ", " how ", " did you ", " have you ", " when "]) { return .question }
        if only(["pause", "stop", "off", "dors", "sleep", "eteins-toi", "arrete-toi", "mets-toi en pause"]) { return .off }
        if only(["wake up", "reveille-toi", "allume-toi", "on", "resume", "reprends"]) { return .on }
        if only(["run", "go", "lance-toi", "relance-toi", "vas-y", "fonce", "start", "again", "refais"]) { return .run }
        if only(["last", "dernier", "ton dernier passage", "last run"]) { return .last }
        return .other
    }

    /// The answer to a question, as the Sandroid (or as SanDock, the team's lead, for nil), plain text.
    static func answer(_ question: String, as m: BrainSandroid?, team: [BrainSandroid], from place: String) async -> String? {
        guard FlowCleanup.isAvailable else { return nil }
        var context = ""
        if let m {
            let runs = (try? await BrainRunner.shared.run(["sandroid", "runs", m.id, "--json"], as: [BrainSanBotRun].self)) ?? []
            context = runs.filter { $0.status != "skipped" }.prefix(4).map { r in
                "- \(r.t.prefix(16)) \(r.status): \(title(of: r))\n\(excerpt(r, 500))"
            }.joined(separator: "\n")
            // a lead answers for its team: what each of its SanBots did last
            if m.lead == true, let name = m.team, !name.isEmpty {
                let members = team.filter { $0.team == name && $0.lead != true }
                context += "\n\nYou lead the team \"\(name)\". Your SanBots, and what each did last:\n" + members.map { x in
                    "- \(x.name) (\(x.enabled ? "on" : "off"), \(HubSandroidsTeamPage.startText(x)))"
                        + (x.last.map { ": \($0.t.prefix(16)) \($0.status) \(title(of: $0)) \(excerpt($0, 300))" } ?? ": never ran")
                        + ((x.waiting?.count ?? 0) > 0 ? ", \(x.waiting?.count ?? 0) waiting for the user's OK" : "")
                }.joined(separator: "\n")
            }
        } else {
            context = team.map { m in
                "- \(m.name) (\(m.enabled ? "on" : "off"), \(HubSandroidsTeamPage.startText(m)))"
                    + (m.last.map { ", last run \($0.t.prefix(16)) \($0.status): \(title(of: $0))" } ?? "")
                    + ((m.waiting?.count ?? 0) > 0 ? ", \(m.waiting?.count ?? 0) waiting for the user's OK" : "")
            }.joined(separator: "\n")
        }
        let who = m.map { "You are \($0.name), a Sandroid: a small agent of the SAN app that wakes up on its own (\(HubSandroidsTeamPage.startText($0))). Your last runs:\n\(context.isEmpty ? "(none yet)" : context)" }
            ?? "You are SanDock, the lead of the user's SanBots (small agents of the SAN app). The SanBots:\n\(context.isEmpty ? "(none yet)" : context)"
        let system = who + "\n\nThe user writes to you from \(place); their message is inside <dictation>. Answer it in its language, as yourself, in 1 to 4 short plain sentences, without markdown. Say so when what you know doesn't answer it."
        // chats show no markdown: its marks go
        return await FlowCleanup.rework(question, system: system)?
            .replacingOccurrences(of: "`", with: "").replacingOccurrences(of: "**", with: "")
    }

    static func title(of r: BrainSanBotRun) -> String {
        if let item = r.item { return item.number.map { "#\($0) \(item.title)" } ?? item.title }
        if let input = r.input { return input.subject }
        return ""
    }

    static func excerpt(_ r: BrainSanBotRun, _ max: Int) -> String {
        if let error = r.error { return String(error.prefix(max)) }
        guard let file = r.file, let text = try? String(contentsOf: URL(fileURLWithPath: file), encoding: .utf8) else { return "" }
        return TelegramLink.clean(text, max)
    }

    // MARK: The notch

    /// "@Name …" typed in the notch's chat: that Sandroid answers or acts, the chat's model isn't
    /// asked. Nil when the message isn't for a Sandroid (or brain doesn't answer).
    static func notch(_ query: String) async -> String? {
        let typed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard typed.hasPrefix("@"), BrainRunner.shared.isInstalled,
              let list = try? await BrainRunner.shared.run(["sandroid", "list", "--json"], as: BrainSandroidList.self) else { return nil }
        let rest = typed.dropFirst().lowercased()
        guard let m = list.sanbots.filter({ rest.hasPrefix($0.name.lowercased()) }).max(by: { $0.name.count < $1.name.count }) else { return nil }
        let text = String(typed.dropFirst(1 + m.name.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.hasSuffix("?") {
            if let time = SandroidPhrases.newTime(in: text) {
                let hhmm = SandroidPhrases.hhmm(time)
                _ = try? await BrainRunner.shared.run(["sandroid", "schedule", m.id, "--at", hhmm, "--json"])
                return String(format: String(localized: "tg.new-time %@ %@"), m.name, hhmm)
            }
            if let until = SandroidPhrases.snoozeUntil(in: text) {
                _ = try? await BrainRunner.shared.run(["sandroid", "snooze", m.id, "--until", ISO8601DateFormatter().string(from: until), "--json"])
                return String(format: String(localized: "tg.snoozed %@ %@"), m.name, until.formatted(date: .abbreviated, time: .omitted))
            }
        }
        switch intent(of: text) {
        case .run:
            guard !m.running else { return String(format: String(localized: "tg.busy %@"), m.name) }
            Task { _ = try? await BrainRunner.shared.run(["sandroid", "run", m.id, "--json"]) }
            return String(format: String(localized: "tg.started %@"), m.name)
        case .on, .off:
            let on = intent(of: text) == .on
            _ = try? await BrainRunner.shared.run(["sandroid", "enable", m.id, on ? "on" : "off", "--json"])
            return String(format: on ? String(localized: "tg.woke %@") : String(localized: "tg.paused %@"), m.name)
        case .last:
            guard let last = m.last else { return String(format: String(localized: "tg.never %@"), m.name) }
            return [title(of: last), excerpt(last, 600)].filter { !$0.isEmpty }.joined(separator: "\n")
        case .question:
            return await answer(text, as: m, team: list.sanbots, from: "the SAN notch") ?? String(localized: "tg.no-ai")
        case .other:
            // an order: this run does it
            guard !m.running else { return String(format: String(localized: "tg.busy %@"), m.name) }
            Task { _ = try? await BrainRunner.shared.run(["sandroid", "run", m.id, "--json", "--ask", Data(text.utf8).base64EncodedString()]) }
            return String(format: String(localized: "tg.started %@"), m.name)
        }
    }
}
#endif
