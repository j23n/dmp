import Foundation
import Model

struct German: LetterTemplates {
    let item: PrivacyCase
    let writer: LetterWriter

    private var details: String { identity(name: "Name", emails: "E-Mail", customerNumber: "Kundennummer") }
    private var closing: String { "Mit freundlichen Grüßen\n\(item.requester.fullName)" }

    var request: Letter {
        switch item.right {
        case .erasure:
            Letter(subject: "Antrag auf Löschung nach Art. 17 DSGVO [\(item.reference)]", body: """
            Guten Tag,

            ich beantrage nach Art. 17 Abs. 1 DSGVO die unverzügliche Löschung aller mich betreffenden personenbezogenen Daten. Das schließt mein Konto bei \(item.company.domain) ein.

            Einwilligungen in die Verarbeitung meiner Daten widerrufe ich. Der Verarbeitung für Direktwerbung widerspreche ich nach Art. 21 Abs. 2 DSGVO.

            Mit diesen Angaben finden Sie meine Daten:
            \(details)

            Bitte
            - bestätigen Sie mir die Löschung;
            - teilen Sie die Löschung den Empfängern mit, denen Sie meine Daten offengelegt haben, und nennen Sie mir diese Empfänger (Art. 19 DSGVO);
            - nennen Sie mir, falls Sie Daten behalten, welche das sind, auf welcher Rechtsgrundlage und wie lange.

            Nach Art. 12 Abs. 3 DSGVO müssen Sie unverzüglich antworten, spätestens innerhalb eines Monats nach Eingang dieses Antrags. Bitte antworten Sie per E-Mail an diese Adresse und lassen Sie das Zeichen \(item.reference) im Betreff stehen.

            \(closing)
            """)
        case .access:
            Letter(subject: "Antrag auf Auskunft nach Art. 15 DSGVO [\(item.reference)]", body: """
            Guten Tag,

            bitte bestätigen Sie mir, ob Sie mich betreffende personenbezogene Daten verarbeiten. Wenn ja, beantrage ich Auskunft darüber nach Art. 15 DSGVO, auch zu meinem Konto bei \(item.company.domain).

            Mit diesen Angaben finden Sie meine Daten:
            \(details)

            Bitte senden Sie mir eine Kopie aller meiner personenbezogenen Daten (Art. 15 Abs. 3 DSGVO) und teilen Sie mir mit:
            - die Verarbeitungszwecke;
            - die Kategorien der verarbeiteten Daten;
            - die Empfänger, denen meine Daten offengelegt wurden oder noch werden;
            - die Speicherdauer oder die Kriterien dafür;
            - die Herkunft der Daten, wenn sie nicht von mir stammen;
            - ob Sie automatisierte Entscheidungen über mich treffen, auch Profiling, und wie sie funktionieren;
            - die Garantien, wenn Sie meine Daten in ein Land außerhalb der EU übermitteln.

            Nach Art. 12 Abs. 3 DSGVO müssen Sie unverzüglich antworten, spätestens innerhalb eines Monats nach Eingang dieses Antrags, und zwar kostenlos. Bitte antworten Sie per E-Mail an diese Adresse und lassen Sie das Zeichen \(item.reference) im Betreff stehen.

            \(closing)
            """)
        }
    }

    private var requestName: String { item.right == .erasure ? "Antrag auf Löschung" : "Antrag auf Auskunft" }

    func reminder(until: String) -> Letter {
        Letter(subject: "Erinnerung: \(requestName) vom \(requestedOn) [\(item.reference)]", body: """
        Guten Tag,

        am \(requestedOn) habe ich Ihnen einen \(requestName) nach Art. \(article) DSGVO geschickt. Die Frist nach Art. 12 Abs. 3 DSGVO ist abgelaufen, und mein Antrag ist nicht erledigt.

        Bitte erledigen Sie meinen Antrag bis zum \(until).

        Mit diesen Angaben finden Sie meine Daten:
        \(details)

        \(closing)
        """)
    }

    func finalNotice(until: String) -> Letter {
        Letter(subject: "Letzte Aufforderung: \(requestName) vom \(requestedOn) [\(item.reference)]", body: """
        Guten Tag,

        meinen \(requestName) nach Art. \(article) DSGVO vom \(requestedOn) haben Sie trotz Erinnerung nicht erledigt. Die Frist nach Art. 12 Abs. 3 DSGVO ist längst abgelaufen.

        Ich setze Ihnen eine letzte Frist bis zum \(until). Ist mein Antrag bis dahin nicht erledigt, reiche ich Beschwerde bei der Datenschutzaufsichtsbehörde nach Art. 77 DSGVO ein.

        Mit diesen Angaben finden Sie meine Daten:
        \(details)

        \(closing)
        """)
    }

    func answer(_ kind: ReplyKind) -> String {
        let text = switch kind {
        case .asksForIdentity: """
            vielen Dank für Ihre Antwort. Ich schreibe Ihnen von der E-Mail-Adresse, die mein Antrag nennt, und habe Ihnen die nötigen Angaben zu meinen Daten gemacht:
            \(details)

            Nach Art. 12 Abs. 6 DSGVO können Sie weitere Informationen nur anfordern, wenn Sie begründete Zweifel an meiner Identität haben, und nur soweit sie dafür erforderlich sind. Eine Ausweiskopie ist dafür in der Regel nicht angemessen. Falls Sie solche Zweifel haben, nennen Sie mir diese bitte. Gern bestätige ich eine Nachricht an meine hinterlegte Adresse oder beantworte eine Frage zu meinem Konto.

            Bitte bearbeiten Sie meinen Antrag vom \(requestedOn) weiter.
            """
        case .pointsToForm: """
            vielen Dank für Ihre Antwort. Die DSGVO schreibt für meinen Antrag keine Form vor. Ich habe ihn an eine Ihrer Kontaktadressen geschickt. Er ist daher wirksam und liegt Ihnen seit dem \(requestedOn) vor.

            Bitte bearbeiten Sie ihn so, wie er ist. Ein Formular oder eine Seite, die ich selbst bedienen muss, ist dafür nicht nötig. Mit diesen Angaben finden Sie meine Daten:
            \(details)
            """
        case .refuses: """
            vielen Dank für Ihre Antwort. Damit bin ich so nicht einverstanden.

            Nach Art. 12 Abs. 4 DSGVO müssen Sie mir die Gründe nennen, wenn Sie auf meinen Antrag nicht tätig werden. Bitte teilen Sie mir für jede Art von Daten, die Sie behalten wollen, mit, um welche Daten es geht, auf welche genaue Rechtsgrundlage Sie sich stützen und wann Sie die Daten löschen. Ein allgemeiner Verweis auf gesetzliche Pflichten genügt dafür nicht.

            Bitte \(item.right == .erasure ? "löschen Sie jetzt alle Daten, für die es keinen solchen Grund gibt, und bestätigen Sie mir das" : "geben Sie mir jetzt Auskunft über alle Daten, für die es keinen solchen Grund gibt").
            """
        case .announcesExtension: """
            vielen Dank für die Mitteilung, dass Sie für meinen Antrag vom \(requestedOn) mehr Zeit brauchen.

            Eine Verlängerung müssen Sie nach Art. 12 Abs. 3 DSGVO mit der Komplexität und der Anzahl der Anträge begründen. Falls das noch nicht geschehen ist, holen Sie es bitte nach. Ich erwarte Ihre Antwort innerhalb der verlängerten Frist.
            """
        case .confirmed, .acknowledgement, .asksToConfirm, .other: """
            vielen Dank für Ihre Nachricht zu meinem Antrag vom \(requestedOn).


            """
        }
        return "Guten Tag,\n\n\(text)\n\n\(closing)"
    }
}
