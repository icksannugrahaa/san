import Foundation

// The SanBots on the iPhone (SanDock's chat): the Mac publishes its SanBots, what they did lately and
// what waits for a tap (`MacSandroids`, one record, encrypted); the iPhone sends a `SandroidCommand`
// (run, turn on or off, open the PR / post the review, drop it). The Mac checks each command
// against its own SanBots and only runs these five actions, through brain, like its own buttons.

/// A Sandroid as the iPhone sees it.
struct PhoneSandroid: Codable, Equatable, Identifiable, Sendable {
    /// Something it made that waits for a tap: open the PR, post the review or the reply.
    struct Proposal: Codable, Equatable, Hashable, Sendable {
        /// The run it came from (brain's id for it)
        var t: String
        /// "pr", "review" or "issue-comment"
        var type: String
        var title: String
    }

    /// One of its last runs: what it worked on, and the start of what it wrote.
    struct Run: Codable, Equatable, Hashable, Sendable {
        var t: Date
        /// "ok", "error", "skipped"
        var status: String
        /// "schedule", "manual", "github", "mail", "watch"
        var trigger: String
        var title: String
        var text: String
    }

    var id: String
    var name: String
    var color: String
    var outfit: String
    var enabled: Bool
    var cloud: Bool
    var running: Bool
    /// What wakes it up, said the way the Mac says it ("Every day at 08:30", "On each new PR")
    var wake: String
    var next: Date?
    var waiting: [Proposal]
    /// Newest first, a few at most
    var runs: [Run]
    /// Where it doesn't report ("phone": no notification on the iPhone); absent before 0.13
    var quiet: [String]? = nil
    /// Asleep until then (it still runs on a tap)
    var pausedUntil: Date? = nil
    /// Its team (a project), and whether it leads it; absent before 0.15
    var team: String? = nil
    var lead: Bool? = nil
    /// Its team's lead is on and speaks for it: no notification and no pill of its own (the lead
    /// tells what it did and answers for it)
    var spokenFor: Bool? = nil
    /// Its reports go to Telegram or WhatsApp: the iPhone doesn't ring for them too
    var inChats: Bool? = nil
}

/// The team lead's plan for a mission sent from the iPhone, then how it went.
struct PhoneTeamPlan: Codable, Equatable, Sendable {
    struct Step: Codable, Equatable, Hashable, Sendable {
        var id: String
        var why: String
        /// "ok" or "error" once the team ran
        var status: String? = nil
    }

    var goal: String
    var note: String
    var steps: [Step]
    /// "planning", "planned", "running", "done", "failed"
    var state: String
    var error: String? = nil
    var at: Date
}

/// What this Mac's SanBots are, for the iPhone.
struct MacSandroids: Codable, Equatable, Sendable {
    var sanbots: [PhoneSandroid]
    /// The last mission sent from the iPhone (SanDock's /team), absent otherwise
    var team: PhoneTeamPlan? = nil
    var updatedAt: Date

    static let recordType = "MacSandroids"
    static let recordName = "mac-sanbots"

    func sameContent(as other: MacSandroids) -> Bool { sanbots == other.sanbots && team == other.team }
}

/// What the iPhone may ask a Sandroid to do.
enum SandroidCommandAction: String, Codable, Sendable {
    case run, on, off, apply, discard
    /// A new time ("HH:MM" in `value`), a pause until a date (ISO in `value`, empty = awake again)
    case schedule, snooze
    /// The team lead: plan a mission (`value`), then run its plan (`value` = the ids, comma-separated)
    case plan, team
}

enum SandroidCommand {
    static let recordType = "SandroidCommand"
}
