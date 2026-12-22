import Foundation
@testable import Mail
import Testing

func message(_ text: String) -> MIMEMessage { MIMEMessage(Data(text.replacingOccurrences(of: "\n", with: "\r\n").utf8)) }

struct HeaderTests {
    @Test(arguments: [
        ("=?utf-8?Q?L=C3=B6schung?=", "Löschung"),
        ("=?ISO-8859-1?Q?L=F6schung_best=E4tigt?=", "Löschung bestätigt"),
        ("Re: =?utf-8?B?TMO2c2NodW5n?= ok", "Re: Löschung ok"),
        // Two words, split inside the bytes of the ö.
        ("=?utf-8?Q?L=C3?= =?utf-8?Q?=B6schung?=", "Löschung"),
        ("plain =? text", "plain =? text"),
        ("=?windows-1252?Q?=80_5?=", "€ 5"),
    ])
    func decodesEncodedWords(raw: String, expected: String) {
        #expect(HeaderText.decode(raw) == expected)
    }

    @Test func encodesAndReadsBack() {
        let subject = "Antrag auf Löschung für ein sehr langes Unternehmen mit Umlauten: Größe, Süße, Äpfel [PR-BCDFGHJ] 🎉"
        let encoded = HeaderText.encode(subject)
        #expect(encoded.components(separatedBy: "\r\n ").allSatisfy { $0.utf8.count <= 75 })
        #expect(HeaderText.decode(encoded.replacingOccurrences(of: "\r\n", with: "")) == subject)
    }

    @Test func neverLetsTextAddAHeader() throws {
        let mail = OutgoingMail(
            from: .init(name: "Ada\r\nBcc: x@evil.example", address: "ada@example.org"), to: "privacy@example.org",
            subject: "Hi\r\nBcc: y@evil.example", body: "Text", messageID: "1@example.org", inReplyTo: "a>\r\nBcc: <z@evil.example", date: .now
        )
        #expect(MIMEMessage(try mail.data()).header("Bcc") == nil)
    }

    @Test func readsAddressLists() {
        let list = EmailAddress.list(from: #""Lovelace, Ada" <ada@example.org>, bob@example.org (Bob), =?utf-8?Q?J=C3=B6rg?= <j@example.org>"#)
        #expect(list == [.init(name: "Lovelace, Ada", address: "ada@example.org"), .init(address: "bob@example.org"), .init(name: "Jörg", address: "j@example.org")])
        #expect(EmailAddress.list(from: "undisclosed-recipients:;").isEmpty)
    }

    @Test(arguments: ["ada@example.org", "a.b+c@sub.example.co.uk"]) func acceptsAddresses(address: String) {
        #expect(EmailAddress.isValid(address))
    }

    @Test(arguments: ["ada", "ada@example", "ada@@example.org", "a b@example.org", "ada@example.org>\r\nRCPT TO:<x@y.zz", "@example.org", "ada@-a.org"])
    func refusesAddresses(address: String) {
        #expect(!EmailAddress.isValid(address))
    }

    @Test func readsDates() throws {
        let expected = Date(timeIntervalSince1970: 1_797_930_520)
        #expect(MailDate.parse("Tue, 22 Dec 2026 10:08:40 +0100") == expected)
        #expect(MailDate.parse(MailDate.format(expected)) == expected)
        #expect(MailDate.parse("22 Dec 2026 10:08:40 -0500 (EST)")?.timeIntervalSince(MailDate.parse("22 Dec 2026 15:08:40 GMT")!) == 0)
        #expect(MailDate.parse("nonsense") == nil)
    }
}

struct MIMETests {
    @Test func composesAMailThatReadsBack() throws {
        let body = "Guten Tag,\n\nich beantrage die Löschung.\n.\nEine sehr lange Zeile: \(String(repeating: "äöü ", count: 60))Ende = gut\n"
        let mail = OutgoingMail(
            from: .init(name: "Jörg \"J\" Test", address: "me@example.org"), to: "privacy@example.org", subject: "Löschung", body: body,
            messageID: "1@example.org", inReplyTo: "0@x", references: ["0@x"], date: Date(timeIntervalSince1970: 1_800_000_000)
        )
        let data = try mail.data()
        #expect(String(decoding: data, as: UTF8.self).components(separatedBy: "\r\n").allSatisfy { $0.utf8.count <= 78 })
        let read = MIMEMessage(data)
        #expect(read.text == body.trimmingCharacters(in: .whitespacesAndNewlines))
        #expect(read.from == .init(name: "Jörg \"J\" Test", address: "me@example.org"))
        #expect(read.subject == "Löschung")
        #expect(read.messageID == "1@example.org")
        #expect(read.answeredMessageIDs == ["0@x"])
        #expect(read.date == Date(timeIntervalSince1970: 1_800_000_000))
    }

    @Test func prefersPlainTextAndFindsAttachments() {
        let mail = message("""
        From: Support <support@example.org>
        Content-Type: multipart/mixed; boundary="outer"

        preamble
        --outer
        Content-Type: multipart/alternative; boundary=inner

        --inner
        Content-Type: text/plain; charset=iso-8859-1
        Content-Transfer-Encoding: quoted-printable

        Gel=F6scht
        --inner
        Content-Type: text/html

        <p>Anders</p>
        --inner--
        --outer
        Content-Type: application/pdf
        Content-Disposition: attachment; filename*=utf-8''..%2FBest%C3%A4tigung.pdf
        Content-Transfer-Encoding: base64

        SGFsbG8=
        --outer--
        """)
        #expect(mail.text == "Gelöscht")
        #expect(mail.attachments == [.init(filename: "Bestätigung.pdf", type: "application/pdf", data: Data("Hallo".utf8))])
    }

    @Test func readsHTML() {
        let mail = message("""
        Content-Type: text/html; charset=utf-8

        <html><head><style>p { color: red }</style></head><body><p>Dear Ada,</p>
        <p>your data &amp; account were <b>erased</b>.<br>Best&nbsp;regards</p><script>x()</script></body></html>
        """)
        #expect(mail.text == "Dear Ada,\nyour data & account were erased.\nBest regards")
    }

    @Test func findsTheLinksInHTML() {
        let mail = message("""
        Content-Type: text/html; charset=utf-8

        <p><A class="button" HREF="https://shop.example/r?a=1&amp;b=2">Confirm <b>my</b>
        address</A> <a href='https://shop.example/privacy'>https://shop.example/privacy</a>
        <a href="mailto:x@shop.example">Mail</a> <a href="javascript:x()">Run</a> <a href="/start">Start</a></p>
        """)
        #expect(mail.links.map(\.url.absoluteString) == ["https://shop.example/r?a=1&b=2", "https://shop.example/privacy"])
        #expect(mail.links.map(\.label) == ["Confirm my address", nil])
        #expect(mail.links.map(\.asksToConfirm) == [true, false])
    }

    @Test func findsTheLinksInPlainText() {
        let mail = message("Subject: x\n\nBitte hier: https://shop.example/bestaetigen?id=5. Danke (http://shop.example/hilfe).\n\nAm 22.12.2026 um 10:08 schrieb Ada:\n> https://old.example")
        #expect(mail.links.map(\.url.absoluteString) == ["https://shop.example/bestaetigen?id=5", "http://shop.example/hilfe"])
        #expect(mail.links.map(\.asksToConfirm) == [true, false])
    }

    @Test func leavesOutTheQuotedMail() {
        let english = message("Subject: x\n\nWe erased it.\n\nOn Tue, 22 Dec 2026 at 10:08, Ada <ada@example.org>\nwrote:\n> Please erase\n> my data")
        #expect(english.newText == "We erased it.")
        let german = message("Subject: x\n\nErledigt.\n\nAm 22.12.2026 um 10:08 schrieb Ada:\n> Bitte")
        #expect(german.newText == "Erledigt.")
    }

    @Test func recognizesAutomaticMailAndNewsletters() {
        #expect(message("Auto-Submitted: auto-replied\n\nx").isAutomaticReply)
        #expect(!message("Auto-Submitted: no\n\nx").isAutomaticReply)
        #expect(message("List-Unsubscribe: <mailto:x@y.z>\n\nx").isBulk)
        #expect(!message("Subject: x\n\nx").isBulk)
    }

    static let bounce = """
    From: Mail Delivery System <MAILER-DAEMON@mx.example.org>
    Subject: Undelivered Mail Returned to Sender
    Content-Type: multipart/report; report-type=delivery-status; boundary=b

    --b

    Could not deliver to privacy@example.org
    --b
    Content-Type: message/delivery-status

    Reporting-MTA: dns; mx.example.org

    Final-Recipient: rfc822; privacy@example.org
    Action: failed
    --b
    Content-Type: message/rfc822

    Message-ID: <request@example.org>
    Subject: Request

    Text
    --b--
    """

    @Test func findsWhatBounced() {
        let failure = message(Self.bounce)
        #expect(failure.isDeliveryFailure)
        #expect(failure.undeliveredMessageIDs == ["request@example.org"])
        #expect(!message(Self.bounce.replacingOccurrences(of: "failed", with: "delayed")).isDeliveryFailure)
    }

    @Test(arguments: [
        "", "\r\n", "Content-Type: multipart/mixed; boundary=\"\"\n\n--", "Content-Type: multipart/mixed; boundary=a\n\n--a", ":::\n\n", "Subject",
        "Content-Type: multipart/mixed; boundary=a\n\n--a\nContent-Type: multipart/mixed; boundary=a\n\n--a\n--a--",
        "From: <<<>>>\nTo: \"\nContent-Transfer-Encoding: base64\n\n%%%", "Content-Disposition: attachment; filename*0*=x\n\n=",
    ])
    func survivesBrokenMail(raw: String) {
        let mail = message(raw)
        _ = (mail.text, mail.newText, mail.attachments, mail.from, mail.undeliveredMessageIDs, mail.isDeliveryFailure)
    }
}
