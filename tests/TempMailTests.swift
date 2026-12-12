import Foundation

@main
struct TempMailTests {
    static func main() {
        // 1. Base URL normalization & scheme safety
        precondition(TempMailParser.normalizeBaseURL("https://example.workers.dev/") == "https://example.workers.dev")
        precondition(TempMailParser.normalizeBaseURL("example.workers.dev///") == "https://example.workers.dev")
        precondition(TempMailParser.normalizeBaseURL("localhost:8787/") == "http://localhost:8787")
        precondition(TempMailParser.normalizeBaseURL("http://127.0.0.1:8787") == "http://127.0.0.1:8787")
        precondition(TempMailParser.normalizeBaseURL("http://insecure.example.com") == nil)
        precondition(TempMailParser.normalizeBaseURL("file:///etc/passwd") == nil)
        precondition(TempMailParser.normalizeBaseURL("   ") == nil)

        // 2. Local part sanitization & human username generation
        precondition(TempMailParser.sanitizeLocalPart("  Andi..Pratama+test! ") == "andi.pratamatest")
        precondition(TempMailParser.sanitizeLocalPart("...user_01...") == "user_01")
        let generated = TempMailParser.generateHumanUsername()
        precondition(!generated.isEmpty && TempMailParser.sanitizeLocalPart(generated) == generated)

        // 3. Domain list parsing (Cloudflare & RichMail payload variants)
        let cfArray = Data(#"["@alpha.test", "beta.test", "alpha.test", "bad@email.com", "nodot"]"#.utf8)
        precondition(TempMailParser.parseDomains(from: cfArray, provider: .cloudflare) == ["alpha.test", "beta.test"])

        let cfWrapped = Data(#"{"success":true,"result":["one.dev","two.dev"]}"#.utf8)
        precondition(TempMailParser.parseDomains(from: cfWrapped, provider: .cloudflare) == ["one.dev", "two.dev"])

        let cfObjects = Data(#"{"domains":[{"domain":"obj1.io"},{"name":"obj2.io"}]}"#.utf8)
        precondition(TempMailParser.parseDomains(from: cfObjects, provider: .cloudflare) == ["obj1.io", "obj2.io"])

        let rmDomains = Data(#"{"domains":["richmail.web.id","termul.my.id"]}"#.utf8)
        precondition(TempMailParser.parseDomains(from: rmDomains, provider: .richmail) == ["richmail.web.id", "termul.my.id"])

        // 4. Cloudflare messages list + detail parsing + recipient filtering
        let cfListJSON = Data("""
        {
          "success": true,
          "result": [
            {
              "id": "aaa11111",
              "from_address": "noreply@service.io",
              "to_address": "andi_pratama37@alpha.test",
              "subject": "Older email",
              "created_at": "2026-12-07T10:00:00Z"
            },
            {
              "id": "bbb22222",
              "from_address": "auth@service.io",
              "to_address": "andi_pratama37@alpha.test",
              "subject": "Verify your account",
              "created_at": "2026-12-07T10:05:00Z"
            },
            {
              "id": "ccc33333",
              "from_address": "other@service.io",
              "to_address": "someone_else@alpha.test",
              "subject": "Wrong recipient",
              "created_at": "2026-12-07T10:06:00Z"
            }
          ]
        }
        """.utf8)
        let cfMsgs = TempMailParser.parseCloudflareMessages(from: cfListJSON, targetAddress: "andi_pratama37@alpha.test")
        precondition(cfMsgs.count == 2)
        precondition(cfMsgs[0].id == "bbb22222") // newest first
        precondition(cfMsgs[1].id == "aaa11111")
        precondition(!cfMsgs[0].hasBody)

        let cfDetailJSON = Data("""
        {
          "success": true,
          "result": {
            "id": "bbb22222",
            "from": "auth@service.io",
            "subject": "Verify your account",
            "text_content": "Your verification code is: 482910. Valid for 10 minutes.",
            "html_content": "<p>Click <a href=\\"https://app.example.com/auth/verify?token=abc&amp;next=1\\">Verify Email</a></p>"
          }
        }
        """.utf8)
        let cfDetail = TempMailParser.parseCloudflareDetail(from: cfDetailJSON, fallback: cfMsgs[0])!
        precondition(cfDetail.hasBody)
        precondition(cfDetail.extractedOTP == "482910")
        precondition(cfDetail.extractedVerificationLink?.absoluteString == "https://app.example.com/auth/verify?token=abc&next=1")

        // 5. RichMail generation, list, and detail parsing
        let rmGen = Data(#"{"address":"Budi99@richmail.web.id"}"#.utf8)
        precondition(TempMailParser.parseRichMailGeneratedAddress(from: rmGen) == "budi99@richmail.web.id")

        let rmList = Data("""
        {
          "count": 1,
          "emails": [
            {
              "id": "rm-42",
              "from": "team@demo.org",
              "subject": "Kode verifikasi kamu",
              "date": "2026-12-07T11:00:00.000Z"
            }
          ]
        }
        """.utf8)
        let rmMsgs = TempMailParser.parseRichMailMessages(from: rmList)
        precondition(rmMsgs.count == 1 && rmMsgs[0].id == "rm-42")

        let rmDetailJSON = Data("""
        {
          "email": {
            "id": "rm-42",
            "from": "team@demo.org",
            "to": "budi99@richmail.web.id",
            "subject": "Kode verifikasi kamu",
            "body": "",
            "html": "<style>.x{color:#654321;}</style><div>Halo!<br/>Kode adalah 739104.<p>Terima kasih.</p></div>"
          }
        }
        """.utf8)
        let rmDetail = TempMailParser.parseRichMailDetail(from: rmDetailJSON, fallback: rmMsgs[0])!
        precondition(rmDetail.extractedOTP == "739104")
        precondition(!rmDetail.readableBody.contains(".x{color"))
        precondition(rmDetail.readableBody.contains("Halo!"))
        precondition(rmDetail.readableBody.contains("Kode adalah 739104."))

        // 6. OTP ignores CSS hex colors like #123456
        let cssOnly = TempMailParser.extractOTP(
            subject: "Welcome",
            text: "Thanks for signing up",
            html: "<div style=\"color:#123456;background:#987654\">Hello world</div>"
        )
        precondition(cssOnly == nil)

        // 7. Verification link ignores noise (unsubscribe, social, images)
        let noisyHTML = """
        <img src="https://cdn.example.com/verify-logo.png" />
        <a href="https://twitter.com/verify">Twitter</a>
        <a href="https://example.com/unsubscribe?token=xyz">Unsubscribe</a>
        <a href="https://portal.example.com/confirm-email?token=good123">Confirm</a>
        """
        let link = TempMailParser.extractVerificationLink(subject: "Confirm", text: "", html: noisyHTML)
        precondition(link?.absoluteString == "https://portal.example.com/confirm-email?token=good123")

        // 8. Relative time helper
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        precondition(TempMailParser.relativeTimeString(from: now.addingTimeInterval(-30), now: now) == "just now")
        precondition(TempMailParser.relativeTimeString(from: now.addingTimeInterval(-300), now: now) == "5m ago")
        precondition(TempMailParser.relativeTimeString(from: now.addingTimeInterval(-7200), now: now) == "2h ago")

        print("TempMail tests passed: URL normalization, Cloudflare & RichMail parsing, OTP extraction, verification links, HTML strip")
    }
}
