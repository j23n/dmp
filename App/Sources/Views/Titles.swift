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
        case .finalNotice: String(localized: "You sent the final notice")
        case .answer: answered(in: item) == .asksForIdentity ? String(localized: "You answered without the ID") : String(localized: "You answered")
        case .bounce: String(localized: "Your mail came back")
        case .reply:
            switch replyKind {
            case .confirmed: item.right == .erasure ? String(localized: "They say it’s all erased") : String(localized: "They sent your data")
            case .acknowledgement: String(localized: "Automatic acknowledgement")
            case .asksForIdentity: String(localized: "They asked for ID")
            case .asksToConfirm: String(localized: "They asked you to confirm your address")
            case .pointsToForm: String(localized: "They pointed to a form")
            case .announcesExtension: String(localized: "They asked for more time")
            case .refuses: String(localized: "They want to keep data")
            case .other, nil: String(localized: "They wrote to you")
            }
        }
    }

    private func answered(in item: PrivacyCase) -> ReplyKind? { item.mails.first { $0.messageID == inReplyTo }?.replyKind }

    var eventDetail: String {
        let day = date.longDay
        return switch (delivery, replyKind) {
        case (.queued, _): String(localized: "Waiting to be sent")
        case (.sending, _), (.failed, _): String(localized: "\(day). Not sent for sure.")
        case (_, .acknowledgement): String(localized: "\(day). The deadline stays the same.")
        default: day
        }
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
    static func short(_ step: NextStep, _ item: PrivacyCase, rules: DeadlineRules) -> String {
        switch step {
        case .send: String(localized: "Waiting to go out")
        case .resolveSending: String(localized: "Your mail didn’t go out")
        case .confirmMatch: String(localized: "Is this mail about your request?")
        case .correctAddress: String(localized: "The address didn’t work")
        case .labelReply: String(localized: "They wrote to you")
        case .confirmOutcome: item.right == .erasure ? String(localized: "Says your data is erased") : String(localized: "Sent your data")
        case .confirmExtension: String(localized: "Needs more time")
        case .answer(_, let kind):
            switch kind {
            case .asksForIdentity: String(localized: "Asks for ID or details")
            case .asksToConfirm: String(localized: "Asks you to confirm your address")
            case .pointsToForm: String(localized: "Points to a form")
            case .refuses: String(localized: "Wants to keep part of your data")
            default: String(localized: "They wrote to you")
            }
        case .wait(let day):
            switch rules.daysLeft(until: day, from: .now) {
            case ...0: String(localized: "Due today")
            case let days: String(localized: "\(days) days left")
            }
        case .checkMailbox: String(localized: "Time is up. Checking your mailbox.")
        case .sendReminder: String(localized: "Time is up. Send a reminder.")
        case .sendFinalNotice: String(localized: "Still no answer. Send the final notice.")
        case .prepareComplaint: String(localized: "You can complain now")
        case .closed(let kind): kind.title
        }
    }
}
