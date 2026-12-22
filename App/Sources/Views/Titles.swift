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
}

extension LetterLanguage {
    var title: String {
        switch self {
        case .english: String(localized: "English")
        case .german: String(localized: "German")
        }
    }
}

extension PrivacyRight {
    var title: String {
        switch self {
        case .erasure: String(localized: "Erasure (Article 17)")
        case .access: String(localized: "Access (Article 15)")
        }
    }
}

extension ReplyKind {
    var title: String {
        switch self {
        case .confirmed: String(localized: "It's done")
        case .acknowledgement: String(localized: "Automatic acknowledgement")
        case .asksForIdentity: String(localized: "Asks for ID or details")
        case .pointsToForm: String(localized: "Points to a form")
        case .announcesExtension: String(localized: "Needs more time")
        case .refuses: String(localized: "Refuses, or erases only part")
        case .other: String(localized: "Something else")
        }
    }
}

extension CaseMail {
    var title: String {
        switch kind {
        case .request: String(localized: "Your request")
        case .reminder: String(localized: "Your reminder")
        case .finalNotice: String(localized: "Your final notice")
        case .answer: String(localized: "Your answer")
        case .bounce: String(localized: "Delivery failed")
        case .reply: replyKind?.title ?? String(localized: "Reply")
        }
    }

    var symbol: String {
        switch kind {
        case .request, .reminder, .finalNotice, .answer: "paperplane"
        case .bounce: "exclamationmark.arrow.triangle.2.circlepath"
        case .reply: "envelope"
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

    /// The outcomes that fit a right.
    static func all(for right: PrivacyRight) -> [CaseOutcome.Kind] {
        [right == .erasure ? .erased : .dataReceived, .refusalAccepted, .complaintFiled, .withdrawn]
    }
}

/// The next step in a few words.
enum StepText {
    static func short(_ step: NextStep, rules: DeadlineRules) -> String {
        switch step {
        case .send: String(localized: "Waiting to be sent")
        case .resolveSending: String(localized: "Sending needs a look")
        case .confirmMatch: String(localized: "Does this mail belong here?")
        case .correctAddress: String(localized: "The address didn't work")
        case .labelReply: String(localized: "New reply")
        case .confirmOutcome: String(localized: "The company says it's done")
        case .confirmExtension: String(localized: "The company needs more time")
        case .answer(_, let kind): kind.title
        case .wait(let day):
            switch rules.daysLeft(until: day, from: .now) {
            case ...0: String(localized: "Last day to answer")
            case let days: String(localized: "\(days) days left to answer")
            }
        case .checkMailbox: String(localized: "Deadline passed, checking the mailbox")
        case .sendReminder: String(localized: "Overdue: send a reminder")
        case .sendFinalNotice: String(localized: "Overdue: send a final notice")
        case .prepareComplaint: String(localized: "Overdue: complain to the authority")
        case .closed(let kind): kind.title
        }
    }
}
