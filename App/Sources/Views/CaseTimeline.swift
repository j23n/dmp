import Foundation
import Model
import SwiftUI

/// What happened in a case, what it needs now, and what comes after that.
@MainActor
struct CaseTimeline {
    let item: PrivacyCase
    let step: NextStep
    let rules: DeadlineRules
    var now = Date.now

    /// Where the deadline stands, in one line.
    var summary: String {
        if let outcome = item.outcome {
            let day = outcome.date.longDay
            return outcome.kind == .complaintFiled ? String(localized: "Complaint filed on \(day)") : String(localized: "Closed on \(day)")
        }
        guard let last = item.currentLastDay(rules: rules) else {
            return switch step {
            case .resolveSending(let id) where item[mail: id]?.delivery == .sending: String(localized: "Not sure if it was sent")
            case .correctAddress: String(localized: "The month hasn’t started")
            default: String(localized: "Not sent yet")
            }
        }
        if let answer = step.mail(in: item), !answer.needsConfirmation, item.right == .access || rules.daysLeft(until: last, from: now) < 0 {
            return String(localized: "Answered on \(answer.date.longDay)")
        }
        return switch rules.daysLeft(until: last, from: now) {
        case ..<0: String(localized: "\(daysLate) days late")
        case 0: String(localized: "Answer due today")
        case let days: String(localized: "Answer due \(last.longDay), \(days) days left")
        }
    }

    /// Counted from the day the law gives the company, not from the end of a reminder's time.
    private var daysLate: Int {
        guard let start = item.deliveredRequest?.date else { return 0 }
        return max(-rules.daysLeft(until: rules.lastDay(receivedAt: start, extensionMonths: item.extensionMonths), from: now), 0)
    }

    /// All steps, from the request to the end. `open` shows a mail.
    func steps(photo: (CaseNote) -> SharedPhoto, open: @escaping (CaseMail.ID) -> Void) -> [TimelineStep] {
        var steps: [TimelineStep] = []
        func add(_ state: TimelineStep.State, _ title: String, _ detail: String?, _ link: LocalizedStringKey? = nil, photo: SharedPhoto? = nil, _ open: (() -> Void)? = nil) {
            steps.append(TimelineStep(id: steps.count, state: state, title: title, detail: detail, link: link, photo: photo, open: open))
        }
        for event in past {
            switch event {
            case .mail(let mail):
                add(.done, mail.event(in: item), mail.date.longDay, mail.isOutgoing ? nil : "Read the mail") { open(mail.id) }
            case .note(let note) where note.hasPhoto:
                add(.done, note.text.isEmpty ? String(localized: "Your note") : note.text, note.date.longDay, photo: photo(note))
            case .note(let note):
                add(.done, note.text, note.date.longDay)
            case .outcome(let outcome):
                add(.done, outcome.kind == .complaintFiled ? String(localized: "You filed a complaint") : String(localized: "You closed the case"), outcome.date.longDay)
            }
        }
        if let current { add(.current, current.title, current.detail) }
        for step in later { add(.later, step.title, step.detail) }
        return steps
    }

    // MARK: Done

    private enum Event {
        case mail(CaseMail)
        case note(CaseNote)
        case outcome(CaseOutcome)

        var date: Date {
            switch self {
            case .mail(let mail): mail.date
            case .note(let note): note.date
            case .outcome(let outcome): outcome.date
            }
        }
    }

    private var past: [Event] {
        // A mail that isn't out for sure, or may not belong here, is what the case waits for.
        let mails = item.mails.filter { !$0.needsConfirmation && [.sent, .received].contains($0.delivery) }
        let events = mails.map(Event.mail) + item.notes.map(Event.note) + (item.outcome.map { [.outcome($0)] } ?? [])
        // A mail's date has no fraction of a second. Of two in the same second, the later in the list came later.
        return events.enumerated().sorted {
            (floor($0.element.date.timeIntervalSince1970), $0.offset) < (floor($1.element.date.timeIntervalSince1970), $1.offset)
        }
        .map(\.element)
    }

    // MARK: Now

    private var current: (title: String, detail: String)? {
        let now = String(localized: "Now")
        switch step {
        case .send: return (String(localized: "The app sends your mail"), String(localized: "When there is a connection"))
        case .resolveSending(let id):
            guard let mail = item[mail: id] else { return nil }
            let time = mail.date.formatted(.dateTime.day().month(.wide).hour().minute())
            if mail.delivery == .failed { return (String(localized: "Your provider refused the mail"), time) }
            return (mail.kind == .request ? String(localized: "The app tried to send your request") : String(localized: "The app tried to send your mail"), time)
        case .confirmMatch: return (String(localized: "You check if this mail belongs here"), now)
        case .correctAddress: return (String(localized: "You send it to another address"), now)
        case .labelReply: return (String(localized: "You pick what their mail says"), now)
        case .confirmOutcome: return (item.right == .erasure ? String(localized: "You check it and close the case") : String(localized: "You decide about the account"), now)
        case .confirmExtension: return (String(localized: "You accept or object"), now)
        case .answer(_, .asksToConfirm): return (String(localized: "You open their link"), now)
        case .answer(_, .refuses): return (String(localized: "You ask which law applies"), now)
        case .answer(_, .other): return (String(localized: "You decide if it needs an answer"), now)
        case .answer: return (String(localized: "You answer them"), now)
        case .wait(let day):
            let left = rules.daysLeft(until: day, from: self.now)
            return (Self.answer(by: day), left > 0 ? String(localized: "\(left) days left") : String(localized: "Due today"))
        case .checkMailbox: return (String(localized: "The app checks your mailbox"), now)
        case .sendReminder: return (String(localized: "You send a reminder"), String(localized: "\(daysLate) days late"))
        case .sendFinalNotice: return (String(localized: "You send a final notice"), now)
        case .prepareComplaint: return (String(localized: "You file a complaint"), now)
        case .closed: return nil
        }
    }

    // MARK: Later

    private static func answer(by day: Date) -> String { String(localized: "They answer by \(day.longDay)") }

    private var later: [(title: String, detail: String?)] {
        let end = item.right == .erasure ? String(localized: "They erase your data") : String(localized: "They send your data")
        let complaint = String(localized: "Complaint to your authority, free of charge")
        /// The day a letter's time is over when it goes out on this day.
        func graceIsOver(after day: Date) -> Date { rules.end(ofLastDay: rules.graceEnds(after: day)) }

        switch step {
        case .send, .resolveSending, .correctAddress:
            return [(Self.answer(by: item.currentLastDay(rules: rules) ?? rules.lastDay(receivedAt: now)), nil), (end, nil)]
        case .confirmMatch, .labelReply, .answer:
            guard let last = item.currentLastDay(rules: rules), rules.daysLeft(until: last, from: now) >= 0 else { return [(end, nil)] }
            return [(Self.answer(by: last), nil), (end, nil)]
        case .confirmExtension:
            return [(Self.answer(by: rules.lastDay(receivedAt: item.deliveredRequest?.date ?? item.createdAt, extensionMonths: 2)), nil), (end, nil)]
        case .wait: return [(end, nil)]
        case .checkMailbox, .sendReminder:
            let notice = graceIsOver(after: now)
            return [(String(localized: "Final notice, if they don’t answer"), notice.longDay), (complaint, graceIsOver(after: notice).longDay)]
        case .sendFinalNotice: return [(complaint, graceIsOver(after: now).longDay)]
        case .confirmOutcome, .prepareComplaint, .closed: return []
        }
    }
}

extension NextStep {
    /// The mail from the company that the step is about.
    func mail(in item: PrivacyCase) -> CaseMail? {
        switch self {
        case .confirmMatch(let id), .labelReply(let id), .confirmOutcome(let id), .confirmExtension(let id), .answer(let id, _): item[mail: id]
        default: nil
        }
    }
}

extension Date {
    var shortDay: String { formatted(.dateTime.day().month(.abbreviated)) }
    var longDay: String { formatted(.dateTime.day().month(.wide)) }

    /// How long ago it was, without counting seconds.
    var sinceNow: String {
        timeIntervalSinceNow > -60 ? String(localized: "just now") : formatted(.relative(presentation: .named))
    }
}
