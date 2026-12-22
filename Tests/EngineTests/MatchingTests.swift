import Directory
@testable import Engine
import Foundation
import Mail
import Model
import Testing

func message(_ text: String) -> MIMEMessage { MIMEMessage(Data(text.replacingOccurrences(of: "\n", with: "\r\n").utf8)) }

struct ReplyMatcherTests {
    static let sent = Date(timeIntervalSince1970: 1_797_930_520) // 22 December 2026

    static func watch(_ reference: String, domain: String = "example.org", id: String, after days: Double = 0) -> CaseWatch {
        CaseWatch(PrivacyCase(
            reference: reference, company: .init(name: "Example", domain: domain, email: "privacy@\(domain)"), right: .erasure, language: .english,
            requester: .init(fullName: "Ada", accountEmails: []), mailboxID: UUID(), createdAt: sent,
            mails: [.init(kind: .request, delivery: .sent, messageID: id, from: "ada@me.net", to: "privacy@\(domain)", subject: "", date: sent.addingTimeInterval(days * 86400))]
        ))!
    }

    let watches = [watch("PR-AAAAAAA", id: "one@me.net"), watch("PR-BBBBBBB", domain: "other.org", id: "two@me.net")]

    @Test func followsTheThread() {
        let match = ReplyMatcher.match(message("From: x@helpdesk.net\nMessage-ID: <r@x>\nIn-Reply-To: <two@me.net>\n\nHi"), among: watches)
        #expect(match == .init(caseID: watches[1].caseID, kind: .reply, isCertain: true))
    }

    @Test func findsTheReferenceInANewThread() {
        let subject = ReplyMatcher.match(message("From: x@helpdesk.net\nMessage-ID: <r@x>\nSubject: Ticket 5 - pr-aaaaaaa\n\nHi"), among: watches)
        #expect(subject == .init(caseID: watches[0].caseID, kind: .reply, isCertain: true))
        let body = ReplyMatcher.match(message("From: x@mail.other.org\nMessage-ID: <r@x>\nSubject: Ticket 5\n\nAbout PR-BBBBBBB"), among: watches)
        #expect(body == .init(caseID: watches[1].caseID, kind: .reply, isCertain: true))
    }

    @Test func asksWhenOnlyTheSenderFits() {
        let date = "Date: Wed, 23 Dec 2026 10:00:00 +0000\n"
        let match = ReplyMatcher.match(message("From: Support <help@example.org>\nMessage-ID: <r@x>\n\(date)Subject: Your account\n\nHi"), among: watches)
        #expect(match == .init(caseID: watches[0].caseID, kind: .reply, isCertain: false))
        // Older than the request, a newsletter, a lookalike domain.
        #expect(ReplyMatcher.match(message("From: help@example.org\nMessage-ID: <r@x>\nDate: Mon, 21 Dec 2026 10:00:00 +0000\n\nHi"), among: watches) == nil)
        #expect(ReplyMatcher.match(message("From: help@example.org\nMessage-ID: <r@x>\n\(date)List-Unsubscribe: <x>\n\nHi"), among: watches) == nil)
        #expect(ReplyMatcher.match(message("From: help@notexample.org\nMessage-ID: <r@x>\n\(date)\nHi"), among: watches) == nil)
    }

    @Test func leavesOutWhatIsSavedOrDismissed() {
        var known = watches
        known[0].knownMessageIDs.insert("r@x")
        #expect(ReplyMatcher.match(message("From: x@example.org\nMessage-ID: <r@x>\nIn-Reply-To: <one@me.net>\n\nHi"), among: known) == nil)
    }

    @Test func whatThePersonWritesIsNoReply() {
        let own = message("From: Ada <Ada@me.net>\nMessage-ID: <r@x>\nIn-Reply-To: <one@me.net>\nSubject: PR-AAAAAAA\n\nHi")
        #expect(ReplyMatcher.match(own, among: watches) == nil)
        #expect(!ReplyMatcher.isCandidate(own, for: watches))
        // Unless the request went to the person, who tries the app out.
        var toOneself = watches[0]
        toOneself.ownAddresses = []
        #expect(ReplyMatcher.match(own, among: [toOneself])?.kind == .reply)
    }

    @Test func aRequestToOneselfHasNoOwnAddress() {
        func watch(to recipient: String) -> CaseWatch? {
            CaseWatch(PrivacyCase(
                reference: "PR-AAAAAAA", company: .init(name: "Example", domain: "example.org", email: recipient), right: .erasure, language: .english,
                requester: .init(fullName: "Ada", accountEmails: []), mailboxID: UUID(), createdAt: Self.sent,
                mails: [.init(kind: .request, delivery: .sent, messageID: "one@me.net", from: "alias@me.net", to: recipient, subject: "", date: Self.sent)]
            ), mailbox: "ada@me.net")
        }
        #expect(watch(to: "privacy@example.org")?.ownAddresses == ["alias@me.net", "ada@me.net"])
        #expect(watch(to: "Ada@me.net")?.ownAddresses == ["alias@me.net"])
    }

    @Test func givesMailWithoutAnIDTheSameOneEveryTime() {
        let raw = "From: a@b.cd\nSubject: x\nDate: Wed, 23 Dec 2026 10:00:00 +0000\n\nHi"
        #expect(ReplyMatcher.identifier(of: message(raw)) == ReplyMatcher.identifier(of: message(raw)))
        #expect(ReplyMatcher.identifier(of: message(raw)) != ReplyMatcher.identifier(of: message(raw.replacingOccurrences(of: "Subject: x", with: "Subject: y"))))
    }
}

struct FiledMailTests {
    let reader = FiledMailReader(builder: .init(country: "de"), ownAddresses: ["ada@me.net", "ada@icloud.com"])
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func read(_ raw: String) -> FiledMailReader.Result { reader.read(Data(raw.replacingOccurrences(of: "\n", with: "\r\n").utf8), now: now) }

    @Test func readsTheOriginalSender() throws {
        guard case .company(let item) = read("From: Spotify <no-reply@news.spotify.com>\nTo: Ada <Ada@icloud.com>\nSubject: Your week\n\n") else { Issue.record("no company"); return }
        #expect(item.directoryID == "spotify" && item.mark == .erase && item.source == .filedMail)
        #expect(item.accountEmails == ["Ada@icloud.com"])
        #expect(item.filedSubject == "Your week")
    }

    @Test func findsTheAliasTheCompanyWroteTo() {
        // The server delivered it to the real mailbox, but the company only knows the alias.
        let headers = "From: Spotify <no-reply@spotify.com>\nDelivered-To: ada@me.net\nSubject: x\n"
        guard case .company(let item) = read(headers + "To: spotify@ada.example.org\n\n") else { Issue.record("no company"); return }
        #expect(item.accountEmails == ["spotify@ada.example.org"] && item.deliveredTo == "spotify@ada.example.org")
    }

    @Test(arguments: [
        // Hidden recipients: what the server noted down.
        ("To: undisclosed-recipients:;\nX-Original-To: shop@ada.example.org\n", "shop@ada.example.org"),
        // Only the company's own address is named.
        ("To: news@spotify.com\nDelivered-To: ada@me.net\n", "ada@me.net"),
        // Several people: the one the server delivered to, or nobody.
        ("To: bob@example.net, x@ada.example.org\nX-Original-To: x@ada.example.org\n", "x@ada.example.org"),
        ("To: bob@example.net, eve@example.net\n", nil),
        ("To: bob@example.net\nCc: ada@me.net\n", "ada@me.net"),
        ("", nil),
    ])
    func takesOnlyAnAddressItCanBeSureOf(headers: String, expected: String?) {
        guard case .company(let item) = read("From: Spotify <no-reply@spotify.com>\nSubject: x\n\(headers)\n") else { Issue.record("no company"); return }
        #expect(item.deliveredTo == expected && item.accountEmails == (expected.map { [$0] } ?? []))
    }

    @Test(arguments: [
        ("From: Spotify <no-reply@spotify.com>\nDate: x\nSubject: x\nTo: <music@ada.example.org>\n", "music@ada.example.org"),
        ("> Von: \"Spotify\" <no-reply@spotify.com>\n> Betreff: x\n> An: music@ada.example.org\n", "music@ada.example.org"),
        ("From: Spotify <no-reply@spotify.com>\n\nTo do: write to help@example.net\n", nil),
    ])
    func findsTheAliasInAForwardedMail(body: String, expected: String?) {
        guard case .company(let item) = read("From: Ada <ada@me.net>\nTo: ada@icloud.com\nSubject: Fwd: x\n\n\(body)") else { Issue.record("no company"); return }
        #expect(item.accountEmails == (expected.map { [$0] } ?? []))
        // It may have arrived in another mailbox, so the request can't go out from it.
        #expect(item.deliveredTo == nil)
    }

    @Test func keepsAnUnknownCompanysName() {
        guard case .company(let item) = read("From: \"Small Shop\" <hi@mail.small-shop.org>\nSubject: x\n\n") else { Issue.record("no company"); return }
        #expect(item.companyName == "Small Shop" && item.domain == "small-shop.org" && item.contactEmail == nil)
    }

    @Test func asksAboutABank() {
        guard case .company(let item) = read("From: x@deutsche-bank.de\nSubject: x\n\n") else { Issue.record("no company"); return }
        #expect(item.isSensitive && item.mark == .undecided)
    }

    @Test(arguments: [
        "---------- Forwarded message ---------\nFrom: Spotify <no-reply@spotify.com>\nDate: x\n",
        "Anfang der weitergeleiteten Nachricht:\n\n> Von: \"Spotify\" <no-reply@spotify.com>\n> Betreff: x\n",
        "*Von:* Spotify [mailto:no-reply@spotify.com]\n*An:* ada@me.net\n",
    ])
    func findsTheSenderOfAForwardedMail(body: String) {
        guard case .company(let item) = read("From: Ada <ada@me.net>\nTo: ada+erase@me.net\nSubject: Fwd: x\nContent-Type: text/plain; charset=utf-8\n\n\(body)") else { Issue.record("no company"); return }
        #expect(item.directoryID == "spotify")
    }

    @Test func doesNotTakeAPersonForACompany() {
        #expect(read("From: Bob <bob@gmail.com>\nSubject: Lunch\n\n") == .unclear(subject: "Lunch", deliveredTo: nil))
    }
}
