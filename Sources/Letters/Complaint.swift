import Foundation
import Model

/// The contents of a complaint to a data protection authority (Article 77 GDPR). The app draws it as a
/// PDF, and the person files it.
public struct Complaint: Hashable, Sendable {
    public struct Entry: Hashable, Sendable {
        public var date: String
        public var text: String
    }

    /// A mail of the case, printed in full after the letter.
    public struct Exhibit: Hashable, Sendable {
        public var title: String
        public var text: String
    }

    public var title: String
    public var body: String
    public var timelineTitle: String
    public var timeline: [Entry]
    public var exhibits: [Exhibit]
}

extension LetterWriter {
    /// - Parameter texts: What each mail of the case says, from its saved copy.
    public func complaint(for item: PrivacyCase, authority: String?, texts: [CaseMail.ID: String]) -> Complaint {
        let german = item.language == .german
        let mails = item.mails.filter { !$0.needsConfirmation && $0.delivery != .queued && $0.delivery != .failed }.sorted { $0.date < $1.date }
        let requested = day(item.deliveredRequest?.date ?? item.createdAt, item.language)
        let article = item.right == .erasure ? 17 : 15
        let answered = mails.contains { $0.kind == .reply && $0.replyKind != .acknowledgement }
        let requester = item.requester
        let details = [requester.fullName, requester.accountEmails.joined(separator: ", ")].filter { !$0.isEmpty }.joined(separator: ", ")

        let body = german ? """
        An: \(authority ?? "die zuständige Datenschutzaufsichtsbehörde")
        Beschwerdeführende Person: \(details)
        Verantwortlicher: \(item.company.name), \(item.company.domain), \(item.company.email)

        Guten Tag,

        ich reiche Beschwerde nach Art. 77 DSGVO gegen den oben genannten Verantwortlichen ein.

        Am \(requested) habe ich dort einen Antrag nach Art. \(article) DSGVO gestellt. \(answered ? "Der Verantwortliche hat geantwortet, meinen Antrag aber nicht erledigt." : "Der Verantwortliche hat innerhalb der Frist des Art. 12 Abs. 3 DSGVO nicht in der Sache geantwortet.") Der Verlauf und der vollständige Schriftwechsel sind beigefügt.

        Nach meiner Auffassung verstößt das gegen Art. 12 Abs. 3 und Art. \(article) DSGVO. Bitte prüfen Sie den Vorgang und wirken Sie darauf hin, dass der Verantwortliche meinen Antrag erfüllt.

        Mit freundlichen Grüßen
        \(requester.fullName)
        """ : """
        To: \(authority ?? "the competent data protection authority")
        Complainant: \(details)
        Controller: \(item.company.name), \(item.company.domain), \(item.company.email)

        Dear Sir or Madam,

        I lodge a complaint under Article 77 GDPR against the controller named above.

        On \(requested) I sent the controller a request under Article \(article) GDPR. \(answered ? "The controller answered but did not settle my request." : "The controller did not answer its substance within the period of Article 12(3) GDPR.") The course of events and the complete correspondence are attached.

        In my view this infringes Article 12(3) and Article \(article) GDPR. Please examine the matter and have the controller comply with my request.

        Kind regards,
        \(requester.fullName)
        """

        return Complaint(
            title: german ? "Beschwerde nach Art. 77 DSGVO" : "Complaint under Article 77 GDPR",
            body: body,
            timelineTitle: german ? "Verlauf" : "Course of events",
            timeline: mails.map { .init(date: day($0.date, item.language), text: Self.description(of: $0, company: item.company.name, german: german)) },
            exhibits: mails.enumerated().map { index, mail in
                let labels = german ? ("Anlage", "Von", "An", "Datum", "Betreff") : ("Attachment", "From", "To", "Date", "Subject")
                return .init(
                    title: "\(labels.0) \(index + 1): \(Self.description(of: mail, company: item.company.name, german: german))",
                    text: """
                    \(labels.1): \(mail.from)
                    \(labels.2): \(mail.to)
                    \(labels.3): \(day(mail.date, item.language))
                    \(labels.4): \(mail.subject)

                    \(texts[mail.id] ?? "")
                    """
                )
            }
        )
    }

    private static func description(of mail: CaseMail, company: String, german: Bool) -> String {
        switch mail.kind {
        case .request: german ? "Antrag an \(company)" : "Request to \(company)"
        case .reminder: german ? "Erinnerung an \(company)" : "Reminder to \(company)"
        case .finalNotice: german ? "Letzte Aufforderung an \(company)" : "Final notice to \(company)"
        case .answer: german ? "Meine Antwort an \(company)" : "My answer to \(company)"
        case .bounce: german ? "Die Zustellung ist fehlgeschlagen" : "Delivery failed"
        case .reply:
            if mail.replyKind == .acknowledgement {
                german ? "Eingangsbestätigung von \(company)" : "Automatic acknowledgement from \(company)"
            } else {
                german ? "Antwort von \(company)" : "Reply from \(company)"
            }
        }
    }
}
