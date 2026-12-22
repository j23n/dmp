import Foundation
import Model

/// A letter ready for the person to read, change and approve.
public struct Letter: Codable, Hashable, Sendable {
    public var subject: String
    public var body: String

    public init(subject: String, body: String) {
        self.subject = subject
        self.body = body
    }
}

/// Writes the letters from fixed templates, in the case's language. Nothing here is written by a model,
/// so the person always knows what a letter says before a company gets it.
public struct LetterWriter: Sendable {
    public var calendar: Calendar

    public init(calendar: Calendar = .current) {
        self.calendar = calendar
    }

    public func request(for item: PrivacyCase) -> Letter {
        switch item.language {
        case .english: English(item: item, writer: self).request
        case .german: German(item: item, writer: self).request
        }
    }

    public func reminder(for item: PrivacyCase, rules: DeadlineRules, now: Date) -> Letter {
        let until = day(rules.graceEnds(after: now), item.language)
        return switch item.language {
        case .english: English(item: item, writer: self).reminder(until: until)
        case .german: German(item: item, writer: self).reminder(until: until)
        }
    }

    public func finalNotice(for item: PrivacyCase, rules: DeadlineRules, now: Date) -> Letter {
        let until = day(rules.graceEnds(after: now), item.language)
        return switch item.language {
        case .english: English(item: item, writer: self).finalNotice(until: until)
        case .german: German(item: item, writer: self).finalNotice(until: until)
        }
    }

    /// A draft answer to a reply of this kind.
    public func answer(to reply: CaseMail, kind: ReplyKind, in item: PrivacyCase) -> Letter {
        let body = switch item.language {
        case .english: English(item: item, writer: self).answer(kind)
        case .german: German(item: item, writer: self).answer(kind)
        }
        return Letter(subject: Self.answerSubject(reply.subject, reference: item.reference), body: body)
    }

    /// `Re:` in front once, and the case reference, which the company may have dropped.
    static func answerSubject(_ subject: String, reference: String) -> String {
        var text = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        while let range = text.range(of: #"^(re|aw|antw|sv)\s*:\s*"#, options: [.regularExpression, .caseInsensitive]) {
            text.removeSubrange(range)
        }
        if !text.localizedCaseInsensitiveContains(reference) { text += " [\(reference)]" }
        return "Re: \(text)"
    }

    func day(_ date: Date, _ language: LetterLanguage) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        let index = (parts.month ?? 1) - 1
        switch language {
        case .english:
            let months = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
            return "\(parts.day ?? 1) \(months[index]) \(parts.year ?? 0)"
        case .german:
            let months = ["Januar", "Februar", "März", "April", "Mai", "Juni", "Juli", "August", "September", "Oktober", "November", "Dezember"]
            return "\(parts.day ?? 1). \(months[index]) \(parts.year ?? 0)"
        }
    }
}

/// What both languages need from a case.
protocol LetterTemplates {
    var item: PrivacyCase { get }
    var writer: LetterWriter { get }
}

extension LetterTemplates {
    var requestedOn: String {
        writer.day(item.deliveredRequest?.date ?? item.createdAt, item.language)
    }

    var article: Int { item.right == .erasure ? 17 : 15 }

    func identity(name: String, emails: String, customerNumber: String) -> String {
        var lines = ["\(name): \(item.requester.fullName)"]
        if !item.requester.accountEmails.isEmpty { lines.append("\(emails): \(item.requester.accountEmails.joined(separator: ", "))") }
        if let number = item.requester.customerNumber, !number.isEmpty { lines.append("\(customerNumber): \(number)") }
        return lines.joined(separator: "\n")
    }
}
