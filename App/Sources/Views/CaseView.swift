import Engine
import Model
import SwiftUI

/// One case: the question it has for the person, the company's mail, and what happened so far.
struct CaseView: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    @Environment(\.isWide) private var isWide
    let id: PrivacyCase.ID

    var body: some View {
        if let item = model.cases.first(where: { $0.id == id }) {
            let step = model.step(of: item)
            Page(way: isWide ? nil : .to("Cases"), title: barTitle(item), refresh: { await model.check() }) {
                if isWide {
                    ShareLink(item: model.folder(of: item)) { IconLabel(symbol: "square.and.arrow.up") }
                        .buttonStyle(.row).accessibilityLabel("Share this case").help("Share this case")
                }
                CaseMenu(item: item, step: step)
            } content: {
                StepCard(item: item, step: step)
                below(step, item)
                if item.outcome?.kind == .erased { ErasedData(item: item) }
                HappenedCard(item: item, step: step)
            } footer: {
                EmptyView()
            }
        } else {
            Page(isWide ? nil : .to("Cases")) { QuestionCard(question: Text("This case is gone"), needsYou: false) { EmptyView() } }
        }
    }

    /// The Mac names the company in the bar, and the other screens on the card.
    private func barTitle(_ item: PrivacyCase) -> String? {
        #if os(macOS)
        item.company.name
        #else
        nil
        #endif
    }

    /// What the question is about, right below it.
    @ViewBuilder private func below(_ step: NextStep, _ item: PrivacyCase) -> some View {
        switch step {
        case .resolveSending(let id):
            if let mail = item[mail: id], mail.delivery == .failed { refusalNotes(mail, item) }
        case .confirmOutcome(let id) where item.right == .access:
            AttachmentCard(item: item, mailID: id) { if let mail = item[mail: id] { TheirMail(item: item, mail: mail) } }
        case .prepareComplaint: AuthorityCard()
        default:
            if let mail = step.mail(in: item) { TheirMail(item: item, mail: mail) }
        }
    }

    @ViewBuilder private func refusalNotes(_ mail: CaseMail, _ item: PrivacyCase) -> some View {
        if let failure = mail.failure { Note("Its answer: \(failure)") }
        if let alias = item.senderAddress, let main = model.accounts.first(where: { $0.id == item.mailboxID })?.address {
            Note("If you send from \(main), the letter still names \(alias). \(item.company.name) will see your main address and may ask if it’s really you.")
        }
    }
}

/// Everything that is seldom needed.
private struct CaseMenu: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    let item: PrivacyCase
    let step: NextStep

    /// The latest reply, whose kind the person can change.
    private var reply: CaseMail? { item.mails.last { $0.kind == .reply && !$0.needsConfirmation } }

    var body: some View {
        let actions = CaseActions(model: model, navigator: navigator, item: item)
        Menu {
            switch step {
            case .confirmExtension(let id): Button("They need only one more month") { actions.extend(by: 1, because: id) }
            case .confirmOutcome(let id) where item.right == .access: Button("Something is missing") { actions.write(.answer, answering: id) }
            case .prepareComplaint: Button("Give them another week") { actions.giveMoreTime() }
            default: EmptyView()
            }
            if item.isOpen {
                Button("They answered another way") { actions.open(.markByHand(item.id)) }
                if let reply { Button("Change how their mail is sorted") { actions.open(.label(item.id, reply.id)) } }
            } else {
                Button("Reopen this case") { actions.change { try await model.center.reopen(item.id) } }
            }
            Button("Complaint file") { actions.open(.complaint(item.id)) }
            Divider()
            Button("Delete this case", role: .destructive) { navigator.question = .deleteCase(item.id) }
        } label: {
            IconLabel(symbol: "ellipsis")
        }
        .menuStyle(.button)
        .buttonStyle(.row)
        .menuIndicator(.hidden)
        .accessibilityLabel("More actions")
        .help("More actions")
    }
}

/// What the company had about the person, under black bars.
private struct ErasedData: View {
    @Environment(AppModel.self) private var model
    let item: PrivacyCase

    var body: some View {
        Block("What they had") {
            ListCard {
                ErasedRow(label: "Your name", text: item.requester.fullName)
                ErasedRow(label: "Your address", text: model.address(in: item))
                ErasedRow(label: "Your customer account", text: item.requester.customerNumber ?? "12345678")
                if let note = item.outcome?.note, !note.isEmpty { ValueRow(label: "Your note", value: note) }
            }
        }
    }
}

/// "What happened": the steps of the case, and the details a company would ask for.
private struct HappenedCard: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    let item: PrivacyCase
    let step: NextStep

    var body: some View {
        let timeline = CaseTimeline(item: item, step: step, rules: model.rules)
        TimelineCard(
            title: "What happened", detail: timeline.summary,
            steps: timeline.steps(photo: { model.photoURL(of: $0, in: item) }, open: { navigator.open(.mail(item.id, $0)) }),
            isOpen: Binding { navigator.openTimeline == item.id } set: { navigator.openTimeline = $0 ? item.id : nil }
        ) {
            ValueRow(label: "Your address there", value: model.address(in: item), isCompact: true)
            ValueRow(label: "Sent to", value: item.company.email, isCompact: true)
            ValueRow(label: "Reference", value: item.reference, isCompact: true)
        }
    }
}

extension AppModel {
    /// The address the company knows the person by.
    func address(in item: PrivacyCase) -> String {
        item.requester.accountEmails.first ?? item.senderAddress ?? accounts.first { $0.id == item.mailboxID }?.address ?? ""
    }
}
