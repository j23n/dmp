import Foundation

/// What a case needs now. The app shows it, and everything that sends mail still needs the person's
/// approval.
public enum NextStep: Hashable, Sendable {
    /// The request is approved and waits to go out.
    case send
    /// Sending failed, or didn't report back.
    case resolveSending(CaseMail.ID)
    /// A mail from the company may or may not belong here.
    case confirmMatch(CaseMail.ID)
    /// The request bounced: it needs another address.
    case correctAddress(CaseMail.ID)
    /// A reply that nobody has labeled yet.
    case labelReply(CaseMail.ID)
    /// The company says it's done: the person checks and closes the case.
    case confirmOutcome(CaseMail.ID)
    /// The company says it needs more time.
    case confirmExtension(CaseMail.ID)
    /// A reply that wants an answer.
    case answer(CaseMail.ID, ReplyKind)
    /// Nothing to do before this day has passed.
    case wait(until: Date)
    /// A deadline has passed, and the mailbox hasn't been searched since.
    case checkMailbox
    case sendReminder
    case sendFinalNotice
    case prepareComplaint
    case closed(CaseOutcome.Kind)

    /// Whether the case waits for the person.
    public var needsPerson: Bool {
        switch self {
        case .send, .wait, .checkMailbox, .closed: false
        default: true
        }
    }
}

extension PrivacyCase {
    /// The day the company's current period ends: the deadline, or the grace period after a reminder,
    /// a final notice or an answer, or the time the person gave it, whichever is later.
    public func currentLastDay(rules: DeadlineRules) -> Date? {
        guard let request = deliveredRequest else { return nil }
        var last = rules.lastDay(receivedAt: request.date, extensionMonths: extensionMonths)
        for kind in [CaseMail.Kind.reminder, .finalNotice, .answer] {
            if let mail = lastSent(kind) { last = max(last, rules.graceEnds(after: mail.date)) }
        }
        if let graceUntil { last = max(last, graceUntil) }
        return last
    }

    public func nextStep(now: Date, rules: DeadlineRules) -> NextStep {
        if let outcome { return .closed(outcome.kind) }

        if let stuck = mails.first(where: { $0.isOutgoing && ($0.delivery == .failed || $0.delivery == .sending) }) {
            return .resolveSending(stuck.id)
        }
        if mails.contains(where: { $0.isOutgoing && $0.delivery == .queued }) { return .send }
        if let unsure = mails.first(where: { $0.needsConfirmation }) { return .confirmMatch(unsure.id) }

        // A reply can still arrive after a bounce, so replies come first. The latest one says where things
        // stand.
        for reply in mails.reversed() where reply.kind == .reply && reply.handledAt == nil {
            switch reply.replyKind {
            case nil: return .labelReply(reply.id)
            case .acknowledgement: continue
            case .confirmed: return .confirmOutcome(reply.id)
            case .announcesExtension: return .confirmExtension(reply.id)
            case let kind?: return .answer(reply.id, kind)
            }
        }
        if let bounce = mails.last(where: { $0.kind == .bounce }), bounce.handledAt == nil {
            return .correctAddress(bounce.id)
        }

        guard let lastDay = currentLastDay(rules: rules) else { return .send }
        let end = rules.end(ofLastDay: lastDay)
        if now < end { return .wait(until: lastDay) }
        // A company that has answered never gets a reminder.
        guard let lastCheckedAt, lastCheckedAt >= end else { return .checkMailbox }
        if lastSent(.finalNotice) != nil { return .prepareComplaint }
        if lastSent(.reminder) != nil { return .sendFinalNotice }
        return .sendReminder
    }
}
