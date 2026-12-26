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

        // 9. Provider raw values & capability flags (bot-sandroid parity)
        precondition(TempMailProvider.allCases.map(\.rawValue) == [
            "cloudflare", "richmail", "mailporary", "mailporary_outlook", "google"
        ])
        precondition(TempMailProvider.cloudflare.supportsCustomAddress)
        precondition(TempMailProvider.richmail.supportsCustomAddress)
        precondition(TempMailProvider.mailporary.supportsCustomAddress)
        precondition(TempMailProvider.mailporaryOutlook.supportsCustomAddress)
        precondition(TempMailProvider.google.supportsCustomAddress)

        precondition(TempMailProvider.cloudflare.supportsRemoteDelete)
        precondition(TempMailProvider.richmail.supportsRemoteDelete)
        precondition(!TempMailProvider.mailporary.supportsRemoteDelete)
        precondition(!TempMailProvider.mailporaryOutlook.supportsRemoteDelete)
        precondition(!TempMailProvider.google.supportsRemoteDelete)

        precondition(TempMailProvider.cloudflare.usesDomainsList)
        precondition(TempMailProvider.richmail.usesDomainsList)
        precondition(TempMailProvider.mailporary.usesDomainsList)
        precondition(TempMailProvider.mailporaryOutlook.usesDomainsList)
        precondition(!TempMailProvider.google.usesDomainsList)

        precondition(TempMailDefaults.mailporaryOutlookDomains == ["outlook.com", "hotmail.com"])
        precondition(TempMailParser.sanitizeLocalPart("tamarcalloway8895+w3e8y", allowPlus: true) == "tamarcalloway8895+w3e8y")
        precondition(TempMailParser.sanitizeLocalPart("tamarcalloway8895+w3e8y") == "tamarcalloway8895w3e8y")

        // 10. Mailporary username generation, Outlook pool address validation & message parsing
        let mpUser = TempMailParser.generateMailporaryUsername()
        precondition(mpUser.count == 10 && mpUser.allSatisfy { $0.isASCII && ($0.isLowercase || $0.isNumber) })

        precondition(TempMailParser.parseMailporaryOutlookAddress(from: Data(#"{"email":"USER@outlook.com"}"#.utf8)) == "user@outlook.com")
        precondition(TempMailParser.parseMailporaryOutlookAddress(from: Data(#"{"email":"Demo.User@Hotmail.com"}"#.utf8)) == "demo.user@hotmail.com")
        precondition(TempMailParser.parseMailporaryOutlookAddress(from: Data(#"{"email":"outlook.com"}"#.utf8)) == nil)
        precondition(TempMailParser.parseMailporaryOutlookAddress(from: Data(#"{"email":"bad@gmail.com"}"#.utf8)) == nil)

        // Invalid payload shape (dict instead of array) returns nil so callers don't treat errors as empty inbox
        precondition(TempMailParser.parseMailporaryMessages(from: Data(#"{"messages":[]}"#.utf8)) == nil)

        let mpListJSON = Data("""
        [
          {"id": "old", "from": "a@test.io", "subject": "Old", "date": "2026-12-25T10:00:00Z"},
          {"id": "new", "from": "b@test.io", "subject": "New", "date": "2026-12-26T10:00:00Z"}
        ]
        """.utf8)
        let mpMsgs = TempMailParser.parseMailporaryMessages(from: mpListJSON)!
        precondition(mpMsgs.count == 2)
        precondition(mpMsgs[0].id == "new")
        precondition(mpMsgs[1].id == "old")

        let mpDetailNested = Data("""
        {
          "id": "new",
          "subject": "Verification",
          "body": {
            "text": "Your verification code is 123456",
            "html": "<a href=\\"https://example.test/verify?token=abc\\">Verify</a>"
          }
        }
        """.utf8)
        let mpParsedNested = TempMailParser.parseMailporaryDetail(from: mpDetailNested, fallback: mpMsgs[0])!
        precondition(mpParsedNested.extractedOTP == "123456")
        precondition(mpParsedNested.extractedVerificationLink?.absoluteString == "https://example.test/verify?token=abc")

        let mpDetailString = Data(#"{"id":"old","body":"Simple string body 654321"}"#.utf8)
        let mpParsedString = TempMailParser.parseMailporaryDetail(from: mpDetailString, fallback: mpMsgs[1])!
        precondition(mpParsedString.extractedOTP == "654321")
        precondition(mpParsedString.textContent == "Simple string body 654321")

        // 11. Gmail alias helpers
        let split = TempMailParser.splitGmailAddress("I.c.k.s+tag@Gmail.COM")!
        precondition(split.local == "icks" && split.domain == "gmail.com")
        precondition(TempMailParser.splitGmailAddress("not-an-email") == nil)

        precondition(TempMailParser.dotVariant(local: "abcd", mask: 0b000) == "abcd")
        precondition(TempMailParser.dotVariant(local: "abcd", mask: 0b101) == "a.bc.d")

        let customAlias = TempMailParser.buildGmailAlias(baseEmail: "a.b.c+old@gmail.com", mode: .auto, customSuffix: " My_Tag! ")
        precondition(customAlias == "abc+my_tag@gmail.com")

        let plusAlias = TempMailParser.buildGmailAlias(baseEmail: "a.b.c@gmail.com", mode: .plus)!
        precondition(plusAlias.contains("+") && plusAlias.hasSuffix("@gmail.com"))

        let dotAlias = TempMailParser.buildGmailAlias(baseEmail: "abc@gmail.com", mode: .dot, used: ["abc@gmail.com", "a.bc@gmail.com"])!
        precondition(!dotAlias.contains("+") && dotAlias != "abc@gmail.com" && dotAlias != "a.bc@gmail.com")

        let bothAlias = TempMailParser.buildGmailAlias(baseEmail: "abcd@gmail.com", mode: .both)!
        precondition(bothAlias.contains("+") && bothAlias.hasSuffix("@gmail.com"))

        let autoAlias = TempMailParser.buildGmailAlias(baseEmail: "abcd@gmail.com", mode: .auto)!
        precondition(autoAlias.hasSuffix("@gmail.com"))

        // 12. IMAP SEARCH UID parsing
        let searchResp = "* SEARCH 12 45 99\r\nA0003 OK SEARCH completed (Success)\r\n"
        precondition(TempMailParser.parseIMAPSearchUIDs(from: searchResp) == ["12", "45", "99"])
        precondition(TempMailParser.parseIMAPSearchUIDs(from: "* SEARCH\r\nA0003 OK\r\n").isEmpty)

        // 13. RFC 2822 / MIME parsing (multipart, quoted-printable, base64, RFC 2047)
        let htmlBase64 = Data("<p>Click <a href=\"https://verify.example.com/confirm?token=xyz999\">here</a></p>".utf8).base64EncodedString()
        let rawMultipart = [
            "From: \"Demo Team\" <noreply@example.com>",
            "To: User Alias <a.b+tag@gmail.com>",
            "Delivered-To: a.b+tag@gmail.com",
            "Subject: =?UTF-8?B?S29kZSBWZXJpZmlrYXNp?=",
            "Date: Fri, 26 Dec 2026 07:00:00 +0000",
            "Content-Type: multipart/alternative; boundary=\"b1\"",
            "",
            "--b1",
            "Content-Type: text/plain; charset=utf-8",
            "Content-Transfer-Encoding: quoted-printable",
            "",
            "Kode OTP kamu adalah=20=\r\n847291.",
            "--b1",
            "Content-Type: text/html; charset=utf-8",
            "Content-Transfer-Encoding: base64",
            "",
            htmlBase64,
            "--b1--",
        ].joined(separator: "\r\n")

        let parsedEmail = TempMailParser.parseRawEmail(rawMultipart, id: "42")
        precondition(parsedEmail.recipients.contains("a.b+tag@gmail.com"))
        precondition(parsedEmail.message.subject == "Kode Verifikasi")
        precondition(parsedEmail.message.extractedOTP == "847291")
        precondition(parsedEmail.message.extractedVerificationLink?.absoluteString == "https://verify.example.com/confirm?token=xyz999")
        precondition(parsedEmail.message.textContent.contains("847291"))

        print("TempMail tests passed: URL normalization, Cloudflare, RichMail, Mailporary, Outlook Pool, Gmail Alias, IMAP & MIME parsing")
    }
}
