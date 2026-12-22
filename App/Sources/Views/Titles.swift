import Directory
import Foundation
import Model

extension QueueItem.Mark {
    var title: String {
        switch self {
        case .undecided: String(localized: "Decide")
        case .erase: String(localized: "Erase my data")
        case .access: String(localized: "See my data first")
        case .keep: String(localized: "Keep")
        }
    }

    /// For a chip or the head of a column.
    var shortTitle: String {
        switch self {
        case .undecided: String(localized: "Decide")
        case .erase: String(localized: "Erase")
        case .access: String(localized: "See first")
        case .keep: String(localized: "Keep")
        }
    }
}

extension LetterLanguage {
    var title: String {
        switch self {
        case .english: String(localized: "English")
        case .german: String(localized: "German")
        }
    }
}

extension ReplyKind {
    var title: String {
        switch self {
        case .confirmed: String(localized: "It’s done")
        case .acknowledgement: String(localized: "Automatic acknowledgement")
        case .asksForIdentity: String(localized: "Asks for ID or details")
        case .asksToConfirm: String(localized: "Asks you to confirm your address")
        case .pointsToForm: String(localized: "Points to a form")
        case .announcesExtension: String(localized: "Needs more time")
        case .refuses: String(localized: "Refuses, or erases only part")
        case .other: String(localized: "Something else")
        }
    }
}

extension ReplyKind {
    /// What a reply of this kind does, below its title.
    var explanation: String {
        switch self {
        case .confirmed: String(localized: "They erased or sent your data")
        case .acknowledgement: String(localized: "Only says your mail arrived")
        case .asksForIdentity: String(localized: "They want to know more about you")
        case .asksToConfirm: String(localized: "They sent a link to open")
        case .pointsToForm: String(localized: "They want you to ask somewhere else")
        case .announcesExtension: String(localized: "They announce a later date")
        case .refuses: String(localized: "They keep some or all of it")
        case .other: String(localized: "You decide what to do")
        }
    }
}

extension CaseMail {
    /// The mail as something that happened in its case.
    func event(in item: PrivacyCase) -> String {
        switch kind {
        case .request: item.right == .erasure ? String(localized: "You asked them to erase your data") : String(localized: "You asked for a copy of your data")
        case .reminder: String(localized: "You sent a reminder")
        case .finalNotice: String(localized: "You sent a final notice")
        case .answer: answered(in: item) == .asksForIdentity ? String(localized: "You answered without the ID") : String(localized: "You answered")
        case .bounce: String(localized: "Your mail came back")
        case .reply:
            switch replyKind {
            case .confirmed: item.right == .erasure ? String(localized: "They say your data is erased") : String(localized: "They sent your data")
            case .acknowledgement: String(localized: "They sent an automatic reply")
            case .asksForIdentity: asksForDocument ? String(localized: "They asked for a copy of your ID") : String(localized: "They asked for ID or details")
            case .asksToConfirm: String(localized: "They asked you to confirm your address")
            case .pointsToForm: String(localized: "They pointed to a form")
            case .announcesExtension: String(localized: "They asked for more time")
            case .refuses: item.right == .erasure ? String(localized: "They want to keep part of your data") : String(localized: "They refused part of your request")
            case .other, nil: String(localized: "They wrote to you")
            }
        }
    }

    private func answered(in item: PrivacyCase) -> ReplyKind? { item.mails.first { $0.messageID == inReplyTo }?.replyKind }

    /// Whether they want to see an ID, and not only more details.
    var asksForDocument: Bool {
        "\(quote ?? "") \(subject)".range(
            of: "(copy|photo|scan|picture) of (your|the|an) (id|identity|passport|driver)|\\bid[ -](card|copy|document)|identity (card|document)|passport|reisepass|ausweis(es|kopie|dokument)?\\b",
            options: [.regularExpression, .caseInsensitive]
        ) != nil
    }
}

extension CaseOutcome.Kind {
    var title: String {
        switch self {
        case .erased: String(localized: "Data erased")
        case .dataReceived: String(localized: "Data received")
        case .refusalAccepted: String(localized: "Refusal accepted")
        case .complaintFiled: String(localized: "Complaint filed")
        case .withdrawn: String(localized: "Withdrawn")
        }
    }
}

/// Germany's states, whose authorities take complaints.
enum GermanState {
    static var all: [(code: String, name: String)] {
        [
            ("BW", String(localized: "Baden-Württemberg")), ("BY", String(localized: "Bavaria")), ("BE", String(localized: "Berlin")),
            ("BB", String(localized: "Brandenburg")), ("HB", String(localized: "Bremen")), ("HH", String(localized: "Hamburg")),
            ("HE", String(localized: "Hesse")), ("MV", String(localized: "Mecklenburg-Western Pomerania")), ("NI", String(localized: "Lower Saxony")),
            ("NW", String(localized: "North Rhine-Westphalia")), ("RP", String(localized: "Rhineland-Palatinate")), ("SL", String(localized: "Saarland")),
            ("SN", String(localized: "Saxony")), ("ST", String(localized: "Saxony-Anhalt")), ("SH", String(localized: "Schleswig-Holstein")),
            ("TH", String(localized: "Thuringia")),
        ]
    }

    static func name(ofAuthority id: Authority.ID?) -> String? {
        guard let id else { return nil }
        return all.first { Authority.germanStates[$0.code] == id }?.name
    }
}

/// The next step in a few words, for a list.
enum StepText {
    /// What a case needs, or how it ended, below the company's name.
    static func line(_ item: PrivacyCase, step: NextStep, rules: DeadlineRules) -> String {
        guard let outcome = item.outcome else { return short(step, item, rules: rules) }
        let day = outcome.date.longDay
        switch outcome.kind {
        case .erased:
            if let note = outcome.note, !note.isEmpty { return String(localized: "Erased on \(day), \(note)") }
            return String(localized: "Erased on \(day)")
        case .complaintFiled: return String(localized: "Complaint filed on \(day)")
        default: return "\(outcome.kind.title), \(day)"
        }
    }

    /// With `isTight`, only the days, next to a name.
    static func short(_ step: NextStep, _ item: PrivacyCase, rules: DeadlineRules, isTight: Bool = false) -> String {
        switch step {
        case .send: String(localized: "Waiting to go out")
        case .resolveSending(let id): item[mail: id]?.delivery == .failed ? String(localized: "This mail wasn’t sent") : String(localized: "Not sure if it was sent")
        case .confirmMatch: String(localized: "Is this mail about your request?")
        case .correctAddress: String(localized: "The address didn’t work")
        case .labelReply: String(localized: "They wrote to you")
        case .confirmOutcome: item.right == .erasure ? String(localized: "Says your data is erased") : String(localized: "Sent your data")
        case .confirmExtension: String(localized: "Needs more time")
        case .answer(let id, let kind):
            switch kind {
            case .asksForIdentity: item[mail: id]?.asksForDocument == true ? String(localized: "Asks for a copy of your ID") : String(localized: "Asks for ID or details")
            case .asksToConfirm: String(localized: "Asks you to confirm your address")
            case .pointsToForm: String(localized: "Points to a form")
            case .refuses: item.right == .erasure ? String(localized: "Wants to keep part of your data") : String(localized: "Refuses part of your request")
            default: String(localized: "They wrote to you")
            }
        case .wait(let day):
            switch rules.daysLeft(until: day, from: .now) {
            case ...0: String(localized: "Due today")
            case let days: isTight ? String(localized: "\(days) days") : String(localized: "\(days) days left")
            }
        case .checkMailbox: String(localized: "Time is up")
        case .sendReminder: String(localized: "Didn’t answer in time")
        case .sendFinalNotice: String(localized: "Still no answer")
        case .prepareComplaint: String(localized: "You can complain now")
        case .closed(let kind): kind.title
        }
    }
}
