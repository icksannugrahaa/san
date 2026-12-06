import Foundation

// MARK: - WakePhrase tests (pure functions, no concurrency)

@main
enum WakePhraseTests {

    static var failures = 0

    static func main() {
        // MARK: split — should match

        // Basic wake phrases (no command)
        checkMatch("ok san",              WakePhrase.split("ok san"),              cmd: "")
        checkMatch("OK SAN",              WakePhrase.split("OK SAN"),              cmd: "")
        checkMatch("okay san",            WakePhrase.split("okay san"),            cmd: "")
        checkMatch("ok kuku",                WakePhrase.split("ok kuku"),                cmd: "")
        checkMatch("ok cou cou",             WakePhrase.split("ok cou cou"),             cmd: "")
        checkMatch("hey san",             WakePhrase.split("hey san"),             cmd: "")
        checkMatch("Hey SAN",             WakePhrase.split("Hey SAN"),             cmd: "")

        // Command extracted from original text (casing/punctuation preserved)
        checkMatch("Okay, SAN, ajoute GitHub",
                   WakePhrase.split("Okay, SAN, ajoute GitHub"),             cmd: "ajoute GitHub")
        checkMatch("ok cuckoo add github",
                   WakePhrase.split("ok cuckoo add github"),                    cmd: "add github")
        checkMatch("ok san ouvre figma",
                   WakePhrase.split("ok san ouvre figma"),                   cmd: "ouvre figma")

        // Apostrophes, hyphens and accents preserved in command
        checkMatch("OK SAN, mets l'album de Daft Punk",
                   WakePhrase.split("OK SAN, mets l'album de Daft Punk"),   cmd: "mets l'album de Daft Punk")
        checkMatch("ok san qu'est-ce que fait Claude ?",
                   WakePhrase.split("ok san qu'est-ce que fait Claude ?"),  cmd: "qu'est-ce que fait Claude ?")

        // Wake anywhere in transcript (word-boundary search)
        checkMatch("euh ok san mets de la musique",
                   WakePhrase.split("euh ok san mets de la musique"),        cmd: "mets de la musique")
        checkMatch("la chanson dit ok san",
                   WakePhrase.split("la chanson dit ok san"),                cmd: "") // accepted false positive

        // LAST occurrence wins
        checkMatch("ok san search ok san play music",
                   WakePhrase.split("ok san search ok san play music"),   cmd: "play music")

        // Partial word-by-word delivery
        checkNoMatch("ok alone",             WakePhrase.split("ok"))
        checkMatch("ok san partial",      WakePhrase.split("ok san"),              cmd: "")
        checkMatch("ok san with more",    WakePhrase.split("ok san mets"),         cmd: "mets")

        // MARK: split — should NOT match
        checkNoMatch("standalone san",    WakePhrase.split("san"))
        checkNoMatch("standalone SAN",    WakePhrase.split("SAN"))
        checkNoMatch("partial san ça va", WakePhrase.split("san ça va"))
        checkNoMatch("san comment",       WakePhrase.split("san comment tu vas"))
        checkNoMatch("ok google",            WakePhrase.split("ok google"))
        checkNoMatch("hey siri",             WakePhrase.split("hey siri"))
        checkNoMatch("okkkk san",         WakePhrase.split("okkkk san"))
        checkNoMatch("empty",                WakePhrase.split(""))

        // Summary
        if failures == 0 { print("\n\(total)/\(total) tests passed.") }
        else { print("\n\(failures) test(s) FAILED."); exit(1) }
    }

    static var total = 0

    static func checkMatch(_ label: String, _ r: WakePhrase.SplitResult, cmd: String) {
        total += 1
        if !r.matched {
            print("✗  \(label) — expected match, got no match"); failures += 1; return
        }
        if r.command != cmd {
            print("✗  \(label) — matched ✓ but command \"\(r.command)\" ≠ \"\(cmd)\""); failures += 1; return
        }
        print("✓  \(label)")
    }

    static func checkNoMatch(_ label: String, _ r: WakePhrase.SplitResult) {
        total += 1
        if r.matched { print("✗  \(label) — expected no match, got matched (cmd: \"\(r.command)\")"); failures += 1 }
        else         { print("✓  \(label)") }
    }
}
