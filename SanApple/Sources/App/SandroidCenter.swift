#if !APPSTORE
import AppKit
import CoreServices
import SwiftUI

// When a Sandroid finishes on its own (its scheduled run, started by launchd while SAN may be
// anywhere), Sandroid says so in the notch: who finished, the first line of what it wrote, Read.
// Watching costs nothing at rest: FSEvents wakes SAN only when brain writes in
// ~/SanBrain/.state/sanbots/ or a Sandroid's file changes in ~/SanBrain/sanbots/.
//
// Mail SanBots: SAN already reads Mail (MailController); each new mail a mail Sandroid listens to
// (VIPs, all, or a sender or subject it names) goes to brain, which writes a draft reply. The
// notch shows it: Open the draft puts it in Mail's reply window. Nothing is ever sent.

@MainActor
final class SandroidCenter: ObservableObject {
    static let shared = SandroidCenter()

    struct Finished: Equatable {
        let id: String
        let name: String
        let preview: String
        let file: String
        /// Its skin: the Sandroid in the notch takes its colour and outfit, the card its light.
        let color: String
        let outfit: String
        /// A mail Sandroid's draft: the mail it answers
        var mail: MailMessage? = nil
        /// A repo Sandroid's work, waiting for the click: its run (brain's key for it) and what it proposes
        var runT: String? = nil
        var proposal: BrainSandroidProposal? = nil
        /// Done in SAN Cloud: the card says so
        var cloud = false
        /// An autonomous Sandroid already did it: the card says what, with a link, and asks nothing
        var autoDone = false
        var autoURL: String? = nil
    }

    /// The click on a proposal is being done (push, PR, post): the card shows it.
    @Published private(set) var applying = false
    @Published private(set) var applyError: String?

    /// The SanBots, as brain lists them (reloaded when a Sandroid's file changes).
    @Published private(set) var sanbots: [BrainSandroid] = []
    /// A mail Sandroid is on: MailController reads the inboxes for it.
    var listensToMail: Bool { sanbots.contains { $0.kind == "mail" && $0.enabled } }
    private var mailQueue: [(sandroid: BrainSandroid, message: MailMessage)] = []
    private var answering = false
    private static let mailSinceKey = "sandroidMailSince"
    private static let mailSeenKey = "sandroidMailSeen"

    /// The finished run the notch card shows.
    @Published private(set) var finished: Finished?

    private var stream: FSEventStreamRef?
    private static let lastSeenKey = "sandroidLastSeenRun"
    private static var brain: URL { URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("SanBrain") }
    private static var runsDir: URL { brain.appendingPathComponent(".state/sanbots") }

    func start() {
        guard stream == nil else { return }
        let dir = Self.runsDir
        // brain creates it on the first run; created empty here so it can be watched from now on
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        check(announce: false)   // runs already there are not news
        reloadSandroids()
        let callback: FSEventStreamCallback = { _, _, _, _, _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated {
                SandroidCenter.shared.check(announce: true)
                SandroidCenter.shared.reloadSandroids()
            } }
        }
        let files = Self.brain.appendingPathComponent("sanbots")
        try? FileManager.default.createDirectory(at: files, withIntermediateDirectories: true)
        guard let s = FSEventStreamCreate(nil, callback, nil, [dir.path, files.path] as CFArray,
                                          FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 2.0,
                                          FSEventStreamCreateFlags(kFSEventStreamCreateFlagNoDefer)) else { return }
        FSEventStreamSetDispatchQueue(s, DispatchQueue.main)
        FSEventStreamStart(s)
        stream = s
    }

    /// The last run of each Sandroid: a scheduled one that went well and wasn't seen yet → the card.
    func check(announce: Bool) {
        var seen = UserDefaults.standard.dictionary(forKey: Self.lastSeenKey) as? [String: String] ?? [:]
        let dirs = (try? FileManager.default.contentsOfDirectory(at: Self.runsDir, includingPropertiesForKeys: nil)) ?? []
        var fresh: (id: String, t: String, file: String, proposal: BrainSandroidProposal?, cloud: Bool, auto: BrainSandroidAuto?)?
        for dir in dirs {
            let id = dir.lastPathComponent
            guard let text = try? String(contentsOf: dir.appendingPathComponent("runs.jsonl"), encoding: .utf8),
                  let line = text.split(separator: "\n").last,
                  let run = try? JSONDecoder().decode(BrainSanBotRun.self, from: Data(line.utf8)) else { continue }
            if let last = seen[id], last >= run.t { continue }
            seen[id] = run.t
            // its team's lead speaks for it
            if let m = sanbots.first(where: { $0.id == id }), SandroidVoice.spokenFor(m, among: sanbots) { continue }
            // what a Sandroid did on its own: its schedule, something on GitHub, a site that fell or came back
            if run.status == "ok", ["schedule", "github", "watch"].contains(run.trigger), let file = run.file, run.t > (fresh?.t ?? "") {
                fresh = (id, run.t, file, run.proposal, run.cloud != nil, run.auto)
            }
        }
        UserDefaults.standard.set(seen, forKey: Self.lastSeenKey)
        guard announce, let fresh else { return }
        // set not to report in the notch (its editor → Where it reports)
        if sanbots.first(where: { $0.id == fresh.id })?.quiet?.contains("notch") == true { return }
        let fm = Self.frontmatter(of: fresh.id)
        finished = Finished(id: fresh.id, name: fm["name"] ?? fresh.id, preview: Self.preview(of: fresh.file), file: fresh.file,
                            color: fm["color"].flatMap { $0.range(of: #"^#[0-9a-fA-F]{6}$"#, options: .regularExpression) != nil ? $0 : nil } ?? "#22D3EE",
                            outfit: fm["outfit"] ?? "none", runT: fresh.t, proposal: fresh.proposal, cloud: fresh.cloud,
                            autoDone: fresh.auto?.state == "applied", autoURL: fresh.auto?.url)
        // it tried on its own and GitHub said no: the card says why, and the click is there
        applyError = fresh.auto?.state == "failed" ? (fresh.auto?.error ?? "") : nil
        tryShow(attempts: 20)
    }

    /// Not over an approval, a question or a card being used: it waits its turn.
    private func tryShow(attempts: Int) {
        let s = AppState.shared
        let busy = s.pendingApproval != nil || s.pendingQuestion != nil || s.view == .greeting
            || (s.mode == .expanded && s.view != .sandroid)
        if busy {
            if attempts > 0 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in self?.tryShow(attempts: attempts - 1) }
            }
            return
        }
        NotificationCenter.default.post(name: .hookExpand, object: IslandView.sandroid)
        NotificationCenter.default.post(name: .triggerEmote, object: BotEmote.proud)
        SoundEngine.shared.play("pop")
    }

    /// Which SanBots exist and which are on (a mail Sandroid turned on starts the reading of Mail).
    func reloadSandroids() {
        Task {
            guard let list = try? await BrainRunner.shared.run(["sandroid", "list", "--json"], as: BrainSandroidList.self) else { return }
            let before = listensToMail
            sanbots = list.sanbots
            // a mail Sandroid turned off forgets when it started: turned on again, it starts from then
            var since = UserDefaults.standard.dictionary(forKey: Self.mailSinceKey) as? [String: Double] ?? [:]
            for m in list.sanbots where m.kind == "mail" && !m.enabled { since[m.id] = nil }
            UserDefaults.standard.set(since, forKey: Self.mailSinceKey)
            if listensToMail != before { MailController.shared.triageSettingsChanged() }
        }
    }

    // MARK: Mail SanBots

    /// The latest messages of the inboxes (MailController, every minute while Mail is open):
    /// each new one a mail Sandroid listens to is answered, once, in turn.
    func mailArrived(_ messages: [MailMessage]) {
        let listening = sanbots.filter { $0.kind == "mail" && $0.enabled }
        guard !listening.isEmpty else { return }
        let d = UserDefaults.standard
        var since = d.dictionary(forKey: Self.mailSinceKey) as? [String: Double] ?? [:]
        var seen = d.stringArray(forKey: Self.mailSeenKey) ?? []
        let seenSet = Set(seen)
        let vip = MailTriageStore.shared.settings.vip
        var bodyChecks: [(sandroid: BrainSandroid, message: MailMessage, word: String)] = []
        for m in listening {
            // only mails that arrive after the Sandroid was turned on (never the whole inbox)
            if since[m.id] == nil { since[m.id] = Date().timeIntervalSince1970 }
            let start = Date(timeIntervalSince1970: since[m.id] ?? 0)
            let fresh = messages.filter { $0.date >= start && !seenSet.contains("\(m.id)|\($0.id)") }
                .sorted { $0.date < $1.date }
                .prefix(5)
            for message in fresh {
                seen.append("\(m.id)|\(message.id)")
                let filter = m.mail ?? "vip"
                if Self.listens(filter, to: message, vip: vip) {
                    mailQueue.append((m, message))
                } else if let word = Self.word(of: filter) {
                    // the word may be in the mail itself, not in its sender or subject
                    bodyChecks.append((m, message, word))
                }
            }
        }
        d.set(since, forKey: Self.mailSinceKey)
        d.set(Array(seen.suffix(1000)), forKey: Self.mailSeenKey)
        answerNext()
        guard !bodyChecks.isEmpty else { return }
        Task {
            for c in bodyChecks where await Self.bodyContains(c.message, c.word) {
                mailQueue.append((c.sandroid, c.message))
            }
            answerNext()
        }
    }

    enum AnswerNow { case answering(MailMessage), mailClosed, noMail }

    /// Run now on a mail Sandroid: it answers the latest mail of the inboxes it listens to (again, if
    /// it already did). Mail has to be open: its inboxes are what SAN last read there.
    func answerLatest(_ m: BrainSandroid) async -> AnswerNow {
        let messages = MailController.shared.messages.sorted { $0.date > $1.date }
        guard MailController.shared.isMailRunning, !messages.isEmpty else { return .mailClosed }
        let filter = m.mail ?? "vip"
        let vip = MailTriageStore.shared.settings.vip
        var hit = messages.first { Self.listens(filter, to: $0, vip: vip) }
        if hit == nil, let word = Self.word(of: filter) {
            for message in messages.prefix(10) where await Self.bodyContains(message, word) { hit = message; break }
        }
        guard let message = hit else { return .noMail }
        mailQueue.append((m, message))
        answerNext()
        return .answering(message)
    }

    /// The word of a « containing » filter (nil for vip and all).
    static func word(of filter: String) -> String? {
        let f = filter.trimmingCharacters(in: .whitespaces).lowercased()
        return ["vip", "all", "tous", ""].contains(f) ? nil : f
    }

    private static func bodyContains(_ message: MailMessage, _ word: String) async -> Bool {
        await MailController.shared.readText(message, limit: 4000).lowercased().contains(word)
    }

    static func listens(_ filter: String, to m: MailMessage, vip: [String]) -> Bool {
        switch filter.trimmingCharacters(in: .whitespaces).lowercased() {
        case "all", "tous", "": return true
        case "vip": return MailTriage.isVIP(MailFacts(sender: m.sender, subject: m.subject, account: m.account), vip) != nil
        case let words:
            return m.sender.lowercased().contains(words) || m.subject.lowercased().contains(words)
        }
    }

    /// One mail at a time: read its text in Mail, hand it to brain, show the draft.
    private func answerNext() {
        guard !answering, !mailQueue.isEmpty else { return }
        answering = true
        let job = mailQueue.removeFirst()
        Task {
            defer { answering = false; answerNext() }
            let text = await MailController.shared.readText(job.message, limit: 6000)
            let iso = ISO8601DateFormatter().string(from: job.message.date)
            let mail: [String: Any] = ["from": job.message.sender, "subject": job.message.subject, "date": iso, "text": text,
                                       "account": job.message.account, "mailbox": job.message.mailbox, "messageId": job.message.messageId]
            guard let data = try? JSONSerialization.data(withJSONObject: mail),
                  let run = try? await BrainRunner.shared.run(["sandroid", "run", job.sandroid.id, "--json", "--mail", data.base64EncodedString()],
                                                            as: BrainSanBotRun.self),
                  run.status == "ok", let file = run.file else { return }
            if job.sandroid.quiet?.contains("notch") == true { return }
            finished = Finished(id: job.sandroid.id, name: job.sandroid.name, preview: Self.preview(of: file), file: file,
                                color: job.sandroid.color, outfit: job.sandroid.outfit, mail: job.message)
            tryShow(attempts: 20)
        }
    }

    /// The draft in Mail's reply window (and on the clipboard).
    func openDraft() {
        guard let f = finished, let message = f.mail,
              let draft = try? String(contentsOfFile: f.file, encoding: .utf8) else { return }
        MailController.shared.replyWithDraft(message, draft: draft.trimmingCharacters(in: .whitespacesAndNewlines))
        close()
    }

    /// Opens this very result in SanBots › Results (with its button, when it waits for a click).
    func read() {
        let file = finished?.file
        close()
        SandroidResultsFocus.show(file)
    }

    /// The click on a repo Sandroid's work: brain pushes its branch and opens the draft PR, or posts
    /// the review or the reply, with the user's own git and gh. Only here, only on this click.
    func applyProposal() {
        guard let f = finished, let t = f.runT, f.proposal != nil, !f.autoDone, !applying else { return }
        applying = true
        applyError = nil
        Task {
            struct Reply: Decodable { let state: String; let url: String?; let error: String? }
            let r = try? await BrainRunner.shared.run(["sandroid", "apply", f.id, t, "--json"], as: Reply.self)
            applying = false
            guard let r, r.state == "applied" else {
                applyError = r?.error ?? String(localized: "hub.sanbots.error")
                return
            }
            if let url = r.url.flatMap(URL.init(string:)) { NSWorkspace.shared.open(url) }
            NotificationCenter.default.post(name: .triggerEmote, object: BotEmote.proud)
            close()
        }
    }

    func later() { close() }

    /// The island folds first; the card and Sandroid's borrowed skin go once it is out of sight.
    private func close() {
        NotificationCenter.default.post(name: .islandCollapse, object: nil)
        let shown = finished
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            if self?.finished == shown { self?.finished = nil }
        }
    }

    // MARK: Reading brain's files

    /// The Sandroid's settings, from its file's frontmatter (`name: …`, `color: …`, `outfit: …`).
    private static func frontmatter(of id: String) -> [String: String] {
        let file = brain.appendingPathComponent("sanbots/\(id).md")
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return [:] }
        var out: [String: String] = [:]
        for (i, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            if line.hasPrefix("---") { if i > 0 { break } else { continue } }
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces)
            out[key] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        }
        return out
    }

    /// What the card says of the result: its first lines worth reading (no titles, no rules),
    /// without Markdown marks, joined until there is a sentence's worth (a lone "SanDock" says nothing).
    static func preview(of file: String) -> String {
        guard let text = try? String(contentsOfFile: file, encoding: .utf8) else { return "" }
        var parts: [String] = []
        for raw in text.split(separator: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") || line.allSatisfy({ "-*_=".contains($0) }) { continue }
            let clean = line
                .replacingOccurrences(of: #"^([-*+>]|\d+[.)])\s*"#, with: "", options: .regularExpression)
                .replacingOccurrences(of: #"[*`]"#, with: "", options: .regularExpression)
                .replacingOccurrences(of: #"\[([^\]]+)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
            guard clean.contains(where: \.isLetter) else { continue }
            parts.append(clean)
            if parts.joined(separator: " ").count >= 70 || parts.count == 3 { break }
        }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Notch card

struct SandroidResultCardView: View {
    @ObservedObject private var center = SandroidCenter.shared

    var body: some View {
        ZStack {
            CardBackground(wash: .custom(Color(hex: center.finished?.color ?? "#6366F1").opacity(0.5)))
            VStack(alignment: .leading, spacing: 6) {
                if let f = center.finished {
                    HStack(spacing: 6) {
                        if f.cloud {
                            Image(systemName: "cloud.fill")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(CloudBadge.tint)
                                .help(String(localized: "hub.cloud.badge-help"))
                        }
                        Text(Self.title(f))
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(Color(hex: "#F1F2F4"))
                            .lineLimit(1)
                    }
                    Text(verbatim: center.applyError.map { String(format: String(localized: "sandroid.proposal.failed %@"), $0) } ?? f.preview)
                        .font(.system(size: 11))
                        .foregroundColor(center.applyError == nil ? Color(hex: "#8E939C") : Color(hex: "#FF6B6B"))
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        if f.autoDone {
                            if let u = f.autoURL.flatMap(URL.init(string:)) {
                                PrimaryButton(verbatim: String(localized: "hub.sanbots.auto-open")) { NSWorkspace.shared.open(u); center.later() }
                                SecondaryButton(verbatim: String(localized: "sandroid.card.read")) { center.read() }
                            } else {
                                PrimaryButton(verbatim: String(localized: "sandroid.card.read")) { center.read() }
                            }
                        } else if let p = f.proposal {
                            PrimaryButton(verbatim: center.applying ? String(localized: "hub.sanbots.running")
                                                                    : HubSandroidsTeamPage.applyLabel(p.type)) { center.applyProposal() }
                            SecondaryButton(verbatim: String(localized: "sandroid.card.read")) { center.read() }
                        } else if f.mail != nil {
                            PrimaryButton(verbatim: String(localized: "sandroid.card.open-draft")) { center.openDraft() }
                            SecondaryButton(verbatim: String(localized: "sandroid.card.read")) { center.read() }
                        } else {
                            PrimaryButton(verbatim: String(localized: "sandroid.card.read")) { center.read() }
                        }
                        SecondaryButton(verbatim: String(localized: "sandroid.card.later")) { center.later() }
                    }
                    .padding(.top, 2)
                }
            }
            .padding(.leading, 116)
            .padding(.trailing, 16)
            .padding(.top, 12)      // the title sat a little high with two lines under it
            .padding(.bottom, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private static func title(_ f: SandroidCenter.Finished) -> String {
        if let m = f.mail { return String(format: String(localized: "sandroid.card.draft-title %@ %@"), f.name, m.senderName) }
        if f.autoDone {
            switch f.proposal?.type {
            case "pr":     return String(format: String(localized: "sandroid.card.auto-pr %@"), f.name)
            case "review": return String(format: String(localized: "sandroid.card.auto-review %@ %lld"), f.name, f.proposal?.pr ?? 0)
            default:       return String(format: String(localized: "sandroid.card.auto-reply %@ %lld"), f.name, f.proposal?.issue ?? 0)
            }
        }
        switch f.proposal?.type {
        case "pr":     return String(format: String(localized: "sandroid.card.proposal-pr %@"), f.name)
        case "review": return String(format: String(localized: "sandroid.card.proposal-review %@ %lld"), f.name, f.proposal?.pr ?? 0)
        case "issue-comment":
            return String(format: String(localized: "sandroid.card.proposal-reply %@ %lld"), f.name, f.proposal?.issue ?? 0)
        case "close":
            return String(format: String(localized: "sandroid.card.proposal-close %@ %lld"), f.name, f.proposal?.prs?.count ?? 0)
        default:       return String(format: String(localized: "sandroid.card.title %@"), f.name)
        }
    }
}
#endif
