import Foundation
import Model

struct English: LetterTemplates {
    let item: PrivacyCase
    let writer: LetterWriter

    private var details: String { identity(name: "Name", emails: "Email", customerNumber: "Customer number") }
    private var closing: String { "Kind regards,\n\(item.requester.fullName)" }

    var request: Letter {
        switch item.right {
        case .erasure:
            Letter(subject: "Request for erasure under Article 17 GDPR [\(item.reference)]", body: """
            Dear Sir or Madam,

            I request that you erase all personal data concerning me without undue delay, under Article 17(1) GDPR. This includes my account with \(item.company.domain).

            I withdraw any consent I have given you to process my data, and I object to its processing for direct marketing under Article 21(2) GDPR.

            Please find my data with these details:
            \(details)

            Please also:
            - confirm to me that my data has been erased;
            - tell the recipients you have disclosed my data to about the erasure, and tell me who they are (Article 19 GDPR);
            - if you keep any data, say which, on what legal ground and for how long.

            Under Article 12(3) GDPR you have to answer without undue delay and at the latest within one month of receiving this request. Please answer by email to this address and keep the reference \(item.reference) in the subject.

            \(closing)
            """)
        case .access:
            Letter(subject: "Request for access under Article 15 GDPR [\(item.reference)]", body: """
            Dear Sir or Madam,

            Please confirm whether you process personal data concerning me. If you do, I request access to it under Article 15 GDPR, including data about my account with \(item.company.domain).

            Please find my data with these details:
            \(details)

            Please send me a copy of all my personal data (Article 15(3) GDPR) and tell me:
            - the purposes of the processing;
            - the categories of data concerned;
            - the recipients my data has been or will be disclosed to;
            - how long you store the data, or how you decide that;
            - where you got the data, if not from me;
            - whether you make automated decisions about me, including profiling, and how they work;
            - the safeguards you use if you transfer my data to a country outside the EU.

            Under Article 12(3) GDPR you have to answer without undue delay and at the latest within one month of receiving this request, free of charge. Please answer by email to this address and keep the reference \(item.reference) in the subject.

            \(closing)
            """)
        }
    }

    private var requestName: String { item.right == .erasure ? "request for erasure" : "request for access" }

    func reminder(until: String) -> Letter {
        Letter(subject: "Reminder: \(requestName) of \(requestedOn) [\(item.reference)]", body: """
        Dear Sir or Madam,

        On \(requestedOn) I sent you a \(requestName) under Article \(article) GDPR. The period you have to answer it under Article 12(3) GDPR has passed, and my request is not settled.

        Please settle my request by \(until).

        These are the details to find my data with:
        \(details)

        \(closing)
        """)
    }

    func finalNotice(until: String) -> Letter {
        Letter(subject: "Final notice: \(requestName) of \(requestedOn) [\(item.reference)]", body: """
        Dear Sir or Madam,

        You have still not settled my \(requestName) under Article \(article) GDPR of \(requestedOn), although I reminded you of it. The period under Article 12(3) GDPR has long passed.

        I give you a last period until \(until). If my request is not settled by then, I will lodge a complaint with the data protection authority under Article 77 GDPR.

        These are the details to find my data with:
        \(details)

        \(closing)
        """)
    }

    func answer(_ kind: ReplyKind) -> String {
        let text = switch kind {
        case .asksForIdentity: """
            Thank you for your answer. I am writing from the email address that my request names, and I gave you the details you need to find my data:
            \(details)

            Under Article 12(6) GDPR you can ask for more information only if you have reasonable doubts about my identity, and only for what is necessary to remove them. A copy of an identity document is generally not appropriate for that. If you have such doubts, please tell me what they are. I will gladly confirm a message sent to my registered address or answer a question about my account.

            Please go on processing my request of \(requestedOn).
            """
        case .pointsToForm: """
            Thank you for your answer. The GDPR does not prescribe a form for my request. I sent it to a contact address of yours, so it is valid, and you have had it since \(requestedOn).

            Please process it as it is. A form or a page for me to use is not needed for that. These are the details to find my data with:
            \(details)
            """
        case .refuses: """
            Thank you for your answer. I do not agree with it as it stands.

            Under Article 12(4) GDPR you have to give me the reasons for not acting on my request. Please tell me, for each kind of data you want to keep, which data it is, the exact legal ground, and when you will erase it. A general reference to legal obligations is not enough for that.

            Please \(item.right == .erasure ? "erase all data that no such ground covers now, and confirm that to me" : "give me access to all data that no such ground covers now").
            """
        case .announcesExtension: """
            Thank you for letting me know that you need more time for my request of \(requestedOn).

            Under Article 12(3) GDPR an extension needs reasons: the complexity and the number of the requests. If you have not given them yet, please do so. I expect your answer within the extended period.
            """
        case .confirmed, .acknowledgement, .asksToConfirm, .other: """
            Thank you for your message about my request of \(requestedOn).


            """
        }
        return "Dear Sir or Madam,\n\n\(text)\n\n\(closing)"
    }
}
