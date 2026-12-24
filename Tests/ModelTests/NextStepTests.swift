import Foundation
import Model
import Testing

let berlin: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
    return calendar
}()

func date(_ text: String, hour: Int = 12) -> Date {
    let parts = text.split(separator: "-").map { Int($0)! }
    return berlin.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: hour))!
}

struct DeadlineTests {
    let rules = DeadlineRules(calendar: berlin)

    @Test(arguments: [
        ("2026-09-15", 0, "2026-10-15"),
        // The month has no 31st: its last day, and that's a Saturday.
        ("2026-01-31", 0, "2026-03-02"),
        ("2026-08-31", 0, "2026-09-30"),
        // 15 August 2026 is a Saturday.
        ("2026-07-15", 0, "2026-08-17"),
        ("2026-09-15", 2, "2026-12-15"),
        // 25 December 2026 is a Friday, and 1 January 2025 a Wednesday.
        ("2026-11-25", 0, "2026-12-28"),
        ("2024-12-01", 0, "2025-01-02"),
        // A company can't take more than two extra months.
        ("2026-09-15", 9, "2026-12-15"),
    ])
    func lastDay(received: String, extensionMonths: Int, expected: String) {
        let day = rules.lastDay(receivedAt: date(received, hour: 23), extensionMonths: extensionMonths)
        #expect(day == berlin.startOfDay(for: date(expected)))
    }

    @Test func daysLeftCountsDaysNotHours() {
        #expect(rules.daysLeft(until: date("2026-10-15", hour: 0), from: date("2026-10-14", hour: 23)) == 1)
        #expect(rules.daysLeft(until: date("2026-10-15", hour: 0), from: date("2026-10-15", hour: 23)) == 0)
        #expect(rules.daysLeft(until: date("2026-10-15", hour: 0), from: date("2026-10-17", hour: 1)) == -2)
    }
}

struct NextStepTests {
    let rules = DeadlineRules(calendar: berlin)

    func mail(_ kind: CaseMail.Kind, _ day: String, id: String = UUID().uuidString, delivery: CaseMail.Delivery? = nil, reply: ReplyKind? = nil, about: String? = nil) -> CaseMail {
        CaseMail(
            kind: kind, delivery: delivery ?? (kind == .reply || kind == .bounce ? .received : .sent), messageID: id, inReplyTo: about,
            from: "a@example.org", to: "b@example.org", subject: "", date: date(day), replyKind: reply
        )
    }

    func make(_ mails: [CaseMail], checked: String? = nil) -> PrivacyCase {
        PrivacyCase(
            reference: "PR-TEST234", company: .init(name: "Example", domain: "example.org", email: "privacy@example.org"), right: .erasure,
            language: .english, requester: .init(fullName: "Ada", accountEmails: []), mailboxID: UUID(), createdAt: date("2026-09-15"),
            mails: mails, lastCheckedAt: checked.map { date($0) }
        )
    }

    @Test func silenceLeadsToReminderFinalNoticeAndComplaint() {
        var item = make([mail(.request, "2026-09-15")], checked: "2026-10-15")
        #expect(item.nextStep(now: date("2026-10-15", hour: 23), rules: rules) == .wait(until: date("2026-10-15", hour: 0)))
        // The deadline passed, and the last check was before that.
        #expect(item.nextStep(now: date("2026-10-16"), rules: rules) == .checkMailbox)
        item.lastCheckedAt = date("2026-10-16")
        #expect(item.nextStep(now: date("2026-10-16"), rules: rules) == .sendReminder)

        item.mails.append(mail(.reminder, "2026-10-16"))
        #expect(item.nextStep(now: date("2026-10-30"), rules: rules) == .wait(until: date("2026-10-30", hour: 0)))
        item.lastCheckedAt = date("2026-10-31")
        #expect(item.nextStep(now: date("2026-10-31"), rules: rules) == .sendFinalNotice)

        item.mails.append(mail(.finalNotice, "2026-10-31"))
        item.lastCheckedAt = date("2026-12-01")
        #expect(item.nextStep(now: date("2026-12-01"), rules: rules) == .prepareComplaint)
    }

    @Test func anAcknowledgementDoesNotStopTheClock() {
        let item = make([mail(.request, "2026-09-15"), mail(.reply, "2026-09-15", reply: .acknowledgement)], checked: "2026-10-16")
        #expect(item.nextStep(now: date("2026-10-16"), rules: rules) == .sendReminder)
    }

    @Test func anAnswerGivesTheCompanyMoreTime() {
        var reply = mail(.reply, "2026-10-10", reply: .asksForIdentity)
        var item = make([mail(.request, "2026-09-15"), reply])
        #expect(item.nextStep(now: date("2026-10-10"), rules: rules) == .answer(reply.id, .asksForIdentity))
        reply.handledAt = date("2026-10-12")
        item.mails = [item.mails[0], reply, mail(.answer, "2026-10-12")]
        #expect(item.nextStep(now: date("2026-10-20"), rules: rules) == .wait(until: date("2026-10-26", hour: 0)))
    }

    @Test func theLatestReplyDecides() {
        let form = mail(.reply, "2026-10-01", reply: .pointsToForm), done = mail(.reply, "2026-10-02", reply: .confirmed)
        let thanks = mail(.reply, "2026-10-03", reply: .acknowledgement)
        let item = make([mail(.request, "2026-09-15"), form, done, thanks])
        #expect(item.nextStep(now: date("2026-10-04"), rules: rules) == .confirmOutcome(done.id))
    }

    @Test func dealingWithTheLatestReplySettlesTheEarlierOnes() {
        let form = mail(.reply, "2026-10-01", reply: .pointsToForm), identity = mail(.reply, "2026-10-02", reply: .asksForIdentity)
        let survey = mail(.reply, "2026-10-03", reply: .other)
        var item = make([mail(.request, "2026-09-15"), form, identity, survey])
        // A mail about something else doesn't answer for the others.
        item.settle(survey.id, at: date("2026-10-04"))
        #expect(item.nextStep(now: date("2026-10-04"), rules: rules) == .answer(identity.id, .asksForIdentity))
        item.settle(identity.id, at: date("2026-10-04"))
        #expect(item.nextStep(now: date("2026-10-04"), rules: rules) == .wait(until: date("2026-10-15", hour: 0)))
    }

    @Test func aBouncedRequestDoesNotStartTheDeadline() {
        var bounce = mail(.bounce, "2026-09-15", about: "first")
        var item = make([mail(.request, "2026-09-15", id: "first"), bounce])
        #expect(item.nextStep(now: date("2026-09-16"), rules: rules) == .correctAddress(bounce.id))
        #expect(item.deliveredRequest == nil)
        bounce.handledAt = date("2026-09-20")
        item.mails = [item.mails[0], bounce, mail(.request, "2026-09-20", id: "second")]
        #expect(item.nextStep(now: date("2026-09-21"), rules: rules) == .wait(until: date("2026-10-20", hour: 0)))
    }

    @Test func theExtensionMovesTheDeadline() {
        var item = make([mail(.request, "2026-09-15")])
        item.extensionMonths = 2
        #expect(item.nextStep(now: date("2026-11-20"), rules: rules) == .wait(until: date("2026-12-15", hour: 0)))
    }

    @Test func aMailThatMayHaveGoneOutIsNeverSentAgainByItself() {
        let request = mail(.request, "2026-09-15", delivery: .sending)
        #expect(make([request]).nextStep(now: date("2026-09-15"), rules: rules) == .resolveSending(request.id))
    }

    @Test func referencesHaveNoLookalikesAndNoWords() {
        for _ in 0..<200 {
            let reference = CaseReference.make()
            #expect(reference.count == 10 && reference.hasPrefix("PR-"))
            #expect(!reference.dropFirst(3).contains { "AEIOU01Y".contains($0) })
        }
    }
}
