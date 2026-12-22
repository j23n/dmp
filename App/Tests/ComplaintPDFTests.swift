import Foundation
import Letters
import Model
import PDFKit
import Testing
@testable import Deletemeplease

struct ComplaintPDFTests {
    @Test func holdsTheLetterAndEveryMailInFull() throws {
        let mail = CaseMail(
            kind: .request, delivery: .sent, messageID: "1@example.net", from: "ada@example.net", to: "privacy@example.org",
            subject: "Request", date: .now
        )
        let item = PrivacyCase(
            reference: "PR-BCD2345", company: .init(name: "Example AG", domain: "example.org", email: "privacy@example.org"), right: .erasure,
            language: .english, requester: .init(fullName: "Ada Lovelace", accountEmails: ["ada@example.net"]), mailboxID: UUID(),
            createdAt: .now, mails: [mail]
        )
        // Longer than a page, with a last line to look for.
        let text = Array(repeating: "Please erase my data.", count: 200).joined(separator: "\n") + "\nThe very last line."
        let complaint = LetterWriter().complaint(for: item, authority: "The Authority", texts: [mail.id: text])

        let data = try #require(ComplaintPDF.data(for: complaint))
        let document = try #require(PDFDocument(data: data))

        #expect(document.pageCount > 3)
        #expect(document.page(at: 0)?.string?.contains("The Authority") == true)
        #expect(document.page(at: document.pageCount - 1)?.string?.contains("The very last line.") == true)
    }
}
