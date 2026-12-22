import Model
import SwiftUI

/// All cases: the ones that need the person, the ones that wait for a company, and the closed ones. On
/// a wide screen it's the column next to the open case.
struct CasesView: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    @Environment(\.isWide) private var isWide
    var selected: PrivacyCase.ID?

    private var filed: [PrivacyCase] { model.closedCases.filter { $0.outcome?.kind == .complaintFiled } }
    private var closed: [PrivacyCase] { model.closedCases.filter { $0.outcome?.kind != .complaintFiled } }

    /// The companies that no longer have the person's data.
    private var erased: Int { Set(closed.filter { $0.outcome?.kind == .erased }.map(\.company.domain)).count }

    var body: some View {
        Page(width: nil, refresh: { await model.check() }) {
            if let checked = model.accounts.compactMap(\.lastCheckedAt).min(), !model.isChecking {
                Note("Checked \(checked.sinceNow)").lineLimit(1)
            }
            CheckButton()
        } content: {
            title
            if let account = model.accounts.first(where: { $0.id == model.lockedOut }) { lockedOut(account) }
            else if let problem = model.checkProblem { Note(Text(verbatim: problem)) }
            if model.cases.isEmpty { empty }
            if !model.needingYou.isEmpty { list(nil, model.needingYou) }
            if !model.waiting.isEmpty { list("Waiting for the company", model.waiting) }
            if !filed.isEmpty { list("With the authority", filed) }
            if !closed.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    list("Closed", closed)
                    if erased > 0 { Note("The black bar is your address with them. It covers what they no longer have.") }
                }
            }
        } footer: {
            EmptyView()
        }
    }

    @ViewBuilder private var title: some View {
        let needing = model.needingYou.count, waiting = model.waiting.count
        if needing > 0 {
            VStack(alignment: .leading, spacing: 2) {
                Text(marked: String(localized: "\(needing) need you"))
                if waiting > 0 { Text("\(waiting) still have time") }
            }
            .type(isWide ? .headline : .screenTitle)
            .drawsMarks()
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
        } else {
            Text("Cases").type(isWide ? .screenTitle : .placeTitle).accessibilityAddTraits(.isHeader)
            if erased > 0 {
                VStack(alignment: .leading, spacing: 14) {
                    Hairline()
                    HStack(spacing: 16) {
                        Text(verbatim: "\(erased)").type(.display(64))
                        Text("of \(Set(model.cases.map(\.company.domain)).count) companies no longer have your account").type(.bigHead)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func lockedOut(_ account: MailAccount) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Hairline()
            Text(marked: String(localized: "The app can’t read your mailbox")).type(.headline).drawsMarks().fixedSize(horizontal: false, vertical: true)
            Prose("The mail server turned down the saved password for \(account.address). New replies don’t show up, but the deadlines keep running.")
            Button("Sign in again") { navigator.open(.signIn(provider: nil, account: account.id)) }.buttonStyle(.main)
            if let checked = account.lastCheckedAt { Note("Last checked on \(checked.formatted(.dateTime.weekday(.wide).day().month(.wide)))") }
            Note("No reminder goes out until the mailbox has been checked again.")
        }
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 14) {
            Hairline()
            Headline("Nothing sent yet")
            Prose("A case starts when you send a request from the queue.", isQuiet: true)
        }
    }

    @ViewBuilder private func list(_ title: LocalizedStringKey?, _ items: [PrivacyCase]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title { SectionHead(title) }
            if isWide {
                VStack(spacing: 1) { ForEach(items, content: row) }.padding(.horizontal, -Metric.inset)
            } else {
                RuledList { ForEach(items, content: row) }
            }
        }
    }

    private func row(_ item: PrivacyCase) -> some View {
        let isOpen = isWide && item.id == selected
        return Button {
            if isWide { navigator.path = [.privacyCase(item.id)] } else { navigator.open(.privacyCase(item.id)) }
        } label: {
            HStack(alignment: isWide ? .firstTextBaseline : .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    CompanyName(name: item.company.name, needsYou: item.outcome == nil && model.step(of: item).needsPerson, size: isWide ? 20 : 25)
                    detail(of: item).foregroundStyle(.quiet)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let time = time(of: item) { Text(verbatim: time).foregroundStyle(.quiet).lineLimit(1).fixedSize() }
                if !isWide { Chevron() }
            }
            .type(isWide ? .note : .detail)
            .padding(.vertical, isWide ? 7 : 10)
            .modifier(OpenRow(isOpen: isOpen, isWide: isWide))
        }
        .buttonStyle(.row)
        .accessibilityAddTraits(isOpen ? .isSelected : [])
    }

    /// The days left, or the day the data was erased.
    private func time(of item: PrivacyCase) -> String? {
        if let outcome = item.outcome { return outcome.kind == .erased ? String(localized: "Erased \(outcome.date.shortDay)") : nil }
        let step = model.step(of: item)
        if case .wait = step { return StepText.short(step, item, rules: model.rules) }
        return nil
    }

    /// The person's address with the company, covered once it's erased, or what the case needs.
    @ViewBuilder private func detail(of item: PrivacyCase) -> some View {
        if let outcome = item.outcome {
            let day = outcome.date.longDay
            switch outcome.kind {
            case .erased:
                Erased(text: model.address(in: item), label: "Your address, erased")
                if let note = outcome.note, !note.isEmpty { Text(verbatim: note).lineLimit(2) }
            case .complaintFiled: Text("Complaint filed on \(day)")
            default: Text(verbatim: "\(outcome.kind.title), \(day)")
            }
        } else {
            let step = model.step(of: item)
            if case .wait = step { Text(verbatim: model.address(in: item)).lineLimit(1) } else { Text(verbatim: StepText.short(step, item, rules: model.rules)) }
        }
    }
}

extension AppModel {
    /// The address the company knows the person by.
    func address(in item: PrivacyCase) -> String {
        item.requester.accountEmails.first ?? item.senderAddress ?? accounts.first { $0.id == item.mailboxID }?.address ?? ""
    }
}
