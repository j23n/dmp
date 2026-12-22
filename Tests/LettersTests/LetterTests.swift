import Foundation
@testable import Letters
import Model
import Testing

struct LetterTests {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }()
    static let sent = calendar.date(from: DateComponents(year: 2026, month: 9, day: 15, hour: 12))!
    let rules = DeadlineRules(calendar: Self.calendar)
    let writer = LetterWriter(calendar: Self.calendar)

    static func item(_ right: PrivacyRight, _ language: LetterLanguage) -> PrivacyCase {
        PrivacyCase(
            reference: "PR-BCD2345", company: .init(name: "Example AG", domain: "example.org", email: "privacy@example.org"), right: right,
            language: language, requester: .init(fullName: "Ada Lovelace", accountEmails: ["ada@example.net"], customerNumber: "K-17"),
            mailboxID: UUID(), createdAt: sent,
            mails: [.init(kind: .request, delivery: .sent, messageID: "1@example.net", from: "ada@example.net", to: "privacy@example.org", subject: "x", date: sent)]
        )
    }

    @Test(arguments: PrivacyRight.allCases, LetterLanguage.allCases)
    func everyLetterIdentifiesThePersonAndTheCase(right: PrivacyRight, language: LetterLanguage) {
        let item = Self.item(right, language)
        let letters = [writer.request(for: item), writer.reminder(for: item, rules: rules, now: Self.sent), writer.finalNotice(for: item, rules: rules, now: Self.sent)]
        for letter in letters {
            #expect(letter.subject.contains("PR-BCD2345"))
            #expect(letter.body.contains("Ada Lovelace") && letter.body.contains("ada@example.net") && letter.body.contains("K-17"))
            #expect(letter.body.contains(right == .erasure ? "17" : "15"))
            #expect(!letter.body.contains("Optional("))
        }
        #expect(letters[1].body.contains(language == .german ? "bis zum 29. September 2026" : "by 29 September 2026"))
    }

    @Test(arguments: ReplyKind.allCases, LetterLanguage.allCases)
    func everyAnswerIsAWholeLetter(kind: ReplyKind, language: LetterLanguage) {
        let item = Self.item(.erasure, language)
        let reply = CaseMail(kind: .reply, delivery: .received, messageID: "r", from: "x", to: "y", subject: "AW: RE: Ihr Anliegen", date: Self.sent)
        let letter = writer.answer(to: reply, kind: kind, in: item)
        #expect(letter.subject == "Re: Ihr Anliegen [PR-BCD2345]")
        #expect(letter.body.hasSuffix("Ada Lovelace"))
    }

    @Test func theComplaintTellsTheWholeCourse() {
        var item = Self.item(.erasure, .english)
        item.mails.append(.init(kind: .reminder, delivery: .sent, messageID: "2", from: "a", to: "b", subject: "Reminder", date: Self.sent.addingTimeInterval(32 * 86400)))
        item.mails.append(.init(kind: .reply, delivery: .received, messageID: "3", from: "news", to: "b", subject: "Offer", date: Self.sent, needsConfirmation: true))
        let complaint = writer.complaint(for: item, authority: "The Authority", texts: [item.mails[0].id: "The request"])
        #expect(complaint.timeline.map(\.text) == ["Request to Example AG", "Reminder to Example AG"])
        #expect(complaint.timeline.map(\.date) == ["15 September 2026", "17 October 2026"])
        #expect(complaint.exhibits.first?.text.contains("The request") == true)
        #expect(complaint.body.contains("did not answer its substance"))
        #expect(complaint.body.contains("The Authority"))
    }
}
