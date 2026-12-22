import Engine
import Model
import SwiftUI

/// What the person can do in a case, for the buttons on its screens.
@MainActor
struct CaseActions {
    let model: AppModel
    let navigator: Navigator
    let item: PrivacyCase

    func change(_ work: @escaping () async throws -> Void) { Task { await model.perform(work) } }

    func write(_ kind: CaseMail.Kind, answering reply: CaseMail.ID? = nil) { navigator.open(.draft(item.id, kind, answering: reply)) }

    func close(as kind: CaseOutcome.Kind, because reply: CaseMail.ID? = nil) {
        change { try await model.center.close(item.id, as: kind, because: reply) }
    }

    func eraseNow(because reply: CaseMail.ID) {
        Task {
            var next: QueueItem.ID?
            guard await model.perform({ next = try await model.center.eraseAfterAccess(item.id, because: reply) }), let next else { return }
            await model.startReview([next])
            navigator.go(to: .queue, [.review])
        }
    }

    /// The button that answers a reply of this kind.
    func answerTitle(_ kind: ReplyKind) -> LocalizedStringKey {
        switch kind {
        case .asksForIdentity: "Answer without the ID"
        case .pointsToForm: "Answer without the form"
        case .refuses: "Ask which law, and until when"
        default: "Write an answer"
        }
    }

    /// The next case that waits for the person.
    var next: PrivacyCase? { model.needingYou.first { $0.id != item.id } }

    func goToNext() {
        if let next { navigator.path = [.privacyCase(next.id)] }
    }
}

/// One case: what to do now, how much time there is, and everything that happened.
struct CaseView: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    @Environment(\.isWide) private var isWide
    let id: PrivacyCase.ID
    @State private var width: CGFloat = 0

    /// Room for the mail next to the case.
    private var hasRoom: Bool { isWide && width > 700 }

    var body: some View {
        if let item = model.cases.first(where: { $0.id == id }) {
            Group {
                if item.outcome?.kind == .erased { ClosedView(item: item) } else { open(item) }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        } else {
            Page(isWide ? nil : .to("Cases")) { Headline("This case is gone") }
        }
    }

    private func open(_ item: PrivacyCase) -> some View {
        let step = model.step(of: item)
        return Page(way: isWide ? nil : .to("Cases"), width: hasRoom ? nil : Metric.readable, refresh: { await model.check() }) {
            if isWide { CheckButton() }
            CaseMenu(item: item)
        } content: {
            NameTitle(name: item.company.name)
            if hasRoom, let mail = step.mail(in: item) {
                HStack(alignment: .top, spacing: 28) {
                    main(item, step, showsMailLink: false).frame(maxWidth: .infinity, alignment: .topLeading)
                    VStack(alignment: .leading, spacing: 20) {
                        Hairline()
                        MailText(item: item, mail: mail)
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                }
            } else {
                main(item, step, showsMailLink: true)
            }
        } footer: {
            // After an answer, the next case is one tap away.
            if case .wait = step, let last = item.mails.last, last.isOutgoing, last.kind != .request, Calendar.current.isDateInToday(last.date) {
                NextCaseButton(item: item)
            }
        }
    }

    /// Below a mail to act on. A mail that asks for more time shows both dates itself.
    private func showsAnswerDue(_ item: PrivacyCase, _ step: NextStep) -> Bool {
        if case .confirmExtension = step { return false }
        return step.mail(in: item) != nil && item.deliveredRequest != nil
    }

    private func main(_ item: PrivacyCase, _ step: NextStep, showsMailLink: Bool) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            StepView(item: item, step: step, showsMailLink: showsMailLink)
            if showsAnswerDue(item, step) { AnswerDue(item: item) }
            if hasRoom, case .wait = step {
                HStack(alignment: .top, spacing: 20) {
                    HistoryList(item: item).frame(maxWidth: .infinity)
                    DetailList(item: item).frame(maxWidth: .infinity)
                }
                otherWay(item)
            } else {
                HistoryList(item: item)
                if case .wait = step { otherWay(item) }
                if !step.needsPerson { DetailList(item: item) }
            }
        }
    }

    private func otherWay(_ item: PrivacyCase) -> some View {
        Block("Got an answer some other way?") {
            RuledList {
                Button { navigator.open(.markByHand(item.id)) } label: { Row(Text("A letter, a call, or their website"), opens: true) }.buttonStyle(.row)
            }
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

/// Everything that is seldom needed.
private struct CaseMenu: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    let item: PrivacyCase

    var body: some View {
        Menu {
            if item.isOpen {
                Button("Mark by hand") { navigator.open(.markByHand(item.id)) }
            } else {
                Button("Reopen") { Task { await model.perform { try await model.center.reopen(item.id) } } }
            }
            Button("Complaint file") { navigator.open(.complaint(item.id)) }
            Divider()
            Button("Delete case", role: .destructive) { navigator.question = .deleteCase(item.id) }
        } label: {
            IconLabel(symbol: "ellipsis")
        }
        .menuStyle(.button)
        .buttonStyle(.row)
        .menuIndicator(.hidden)
        .accessibilityLabel("More actions")
    }
}

struct NextCaseButton: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    let item: PrivacyCase

    var body: some View {
        let actions = CaseActions(model: model, navigator: navigator, item: item)
        if let next = actions.next { Button("Next: \(next.company.name)") { actions.goToNext() }.buttonStyle(.main) }
    }
}

/// The end of a case: what the company had about the person, under black bars.
private struct ClosedView: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    @Environment(\.isWide) private var isWide
    let item: PrivacyCase

    private var confirmation: CaseMail? { item.mails.last { $0.kind == .reply && $0.replyKind == .confirmed } }

    private var days: Int? {
        guard let start = item.deliveredRequest?.date, let end = item.outcome?.date else { return nil }
        return model.rules.daysLeft(until: end, from: start)
    }

    var body: some View {
        Page(way: isWide ? nil : .to("Cases"), refresh: nil) {
            CaseMenu(item: item)
        } content: {
            VStack(alignment: .leading, spacing: 14) {
                Text("\(item.company.name) erased your data").type(.display(46)).minimumScaleFactor(0.6).fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                if let days, days > 0 { Text("It took them \(days) days.").type(.body) }
            }
            Block("What they had") {
                RuledList {
                    had("Your name", item.requester.fullName, erased: "Your name, erased")
                    had("Your address there", model.address(in: item), erased: "Your address, erased")
                    had("Your customer account", item.requester.customerNumber ?? String(localized: "Account and all its data"), erased: "Your customer account, erased")
                    if let note = item.outcome?.note, !note.isEmpty { Row(Text("Your note"), Text(verbatim: note)) }
                }
            }
            if let confirmation { Button("Their confirmation is saved") { navigator.open(.mail(item.id, confirmation.id)) }.buttonStyle(.underlined) }
        } footer: {
            NextCaseButton(item: item)
            if !isWide { Button("All cases") { navigator.path = [] }.buttonStyle(.text) }
        }
    }

    private func had(_ title: LocalizedStringKey, _ text: String, erased: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).type(.detail).foregroundStyle(.quiet)
            Erased(text: text, label: erased).type(.subject)
        }
        .padding(.vertical, 10)
    }
}

// MARK: Time

/// How long the company still has, below something else.
private struct AnswerDue: View {
    @Environment(AppModel.self) private var model
    let item: PrivacyCase

    var body: some View {
        if let clock = model.clock(of: item) {
            Block("Answer due \(clock.end.formatted(.dateTime.day().month(.wide)))") {
                VStack(alignment: .leading, spacing: 10) {
                    Hairline().padding(.bottom, 6)
                    DayBar(days: clock.days, gone: clock.gone)
                    DayLabels(start: Text(verbatim: clock.start.shortDay), middle: Text("Day \(clock.gone)"), end: Text(verbatim: clock.end.shortDay))
                    Note("The month keeps running while you two talk.")
                }
            }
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

// MARK: Below the step

/// Everything that happened, the latest first.
struct HistoryList: View {
    private struct Event: Identifiable {
        var id: UUID
        var date: Date
        var title: String
        var detail: String
        var mail: CaseMail.ID?
        var photo: URL?
    }

    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    let item: PrivacyCase

    private var events: [Event] {
        let mails = item.mails.map { mail in
            Event(id: mail.id, date: mail.date, title: mail.event(in: item), detail: mail.eventDetail, mail: mail.id)
        }
        let notes = item.notes.map { note in
            Event(id: note.id, date: note.date, title: note.text.isEmpty ? String(localized: "Your note") : note.text, detail: note.date.longDay, photo: note.hasPhoto ? model.photoURL(of: note, in: item) : nil)
        }
        // A mail's date has no fraction of a second. Of two in the same second, the later in the list came later.
        let sorted = (mails + notes).enumerated().sorted {
            (floor($0.element.date.timeIntervalSince1970), $0.offset) > (floor($1.element.date.timeIntervalSince1970), $1.offset)
        }
        return sorted.map(\.element)
    }

    var body: some View {
        Block("What happened") {
            RuledList {
                ForEach(events) { event in
                    if let mail = event.mail {
                        Button { navigator.open(.mail(item.id, mail)) } label: { Row(Text(verbatim: event.title), Text(verbatim: event.detail), opens: true) }.buttonStyle(.row)
                    } else if let photo = event.photo {
                        ShareLink(item: photo) { Row(Text(verbatim: event.title), Text("\(event.detail), with a photo"), opens: true) }.buttonStyle(.row)
                    } else {
                        Row(Text(verbatim: event.title), Text(verbatim: event.detail))
                    }
                }
            }
        }
    }
}

private struct DetailList: View {
    @Environment(AppModel.self) private var model
    let item: PrivacyCase

    var body: some View {
        Block("Details") {
            RuledList {
                ValueRow(label: "Sent to", value: item.company.email)
                ValueRow(label: "Your address there", value: item.requester.accountEmails.formatted(.list(type: .and)))
                ValueRow(label: "Language", value: item.language.title)
                ValueRow(label: "Reference", value: item.reference)
                if let checked = item.lastCheckedAt { ValueRow(label: "Mailbox checked", value: checked.sinceNow) }
            }
        }
    }
}
