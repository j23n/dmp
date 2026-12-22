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
    private var nameSize: CGFloat { isWide ? 24 : 32 }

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
            if !closed.isEmpty { list("Closed", closed) }
        } footer: {
            EmptyView()
        }
    }

    @ViewBuilder private var title: some View {
        let needing = model.needingYou.count, waiting = model.waiting.count, erased = Set(closed.filter { $0.outcome?.kind == .erased }.map(\.company.domain)).count
        if needing > 0 {
            VStack(alignment: .leading, spacing: 2) {
                Text(marked: String(localized: "\(needing) need you."))
                if waiting > 0 { Text("\(waiting) still have time.") }
            }
            .type(.display(isWide ? 26 : 30))
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
        } else {
            Text("Cases").type(.display(isWide ? 40 : 56)).accessibilityAddTraits(.isHeader)
            if erased > 0 {
                VStack(alignment: .leading, spacing: 14) {
                    Rule()
                    HStack(spacing: 16) {
                        Text(verbatim: "\(erased)").type(TypeStyle(size: 84, weight: 800, width: 112, tracking: -0.03, relativeTo: .largeTitle))
                        Text("of \(Set(model.cases.map(\.company.domain)).count) companies no longer have your account").type(.bigHead)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func lockedOut(_ account: MailAccount) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Rule()
            Text(marked: String(localized: "The app can’t read your mailbox")).type(.display(isWide ? 22 : 30)).fixedSize(horizontal: false, vertical: true)
            Prose("The mail server turned down the saved password for \(account.address). New replies don’t show up, but the deadlines keep running.")
            Button("Sign in again") { navigator.open(.signIn(provider: nil, account: account.id)) }.buttonStyle(.main)
            if let checked = account.lastCheckedAt { Note("Last checked on \(checked.formatted(.dateTime.weekday(.wide).day().month(.wide)))") }
            Note("No reminder goes out until the mailbox has been checked again.")
        }
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 14) {
            Rule()
            Headline("Nothing sent yet.", size: 28)
            Prose("A case starts when you send a request from the queue.", isQuiet: true)
        }
    }

    @ViewBuilder private func list(_ title: LocalizedStringKey?, _ items: [PrivacyCase]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title { Text(title).type(.sectionHead).accessibilityAddTraits(.isHeader) }
            RuledList { ForEach(items, content: row) }
        }
    }

    private func row(_ item: PrivacyCase) -> some View {
        let isOpen = isWide && item.id == selected
        return Button {
            if isWide { navigator.path = [.privacyCase(item.id)] } else { navigator.open(.privacyCase(item.id)) }
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    CompanyName(name: item.company.name, state: isOpen ? .plain : state(of: item), size: nameSize)
                    Text(verbatim: detail(of: item)).type(.detail).foregroundStyle(isOpen ? Color.paper : model.step(of: item).needsPerson ? Color.ink : Color.quiet)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if !isWide { Chevron() }
            }
            .padding(.vertical, 10)
            .padding(.horizontal, isWide ? 10 : 0)
            .foregroundStyle(isOpen ? Color.paper : Color.ink)
            .background { if isOpen { Rectangle().fill(.ink) } }
        }
        .buttonStyle(.row)
        .accessibilityAddTraits(isOpen ? .isSelected : [])
    }

    private func state(of item: PrivacyCase) -> CompanyName.State {
        if let outcome = item.outcome { return outcome.kind == .complaintFiled ? .plain : .closed }
        if model.step(of: item).needsPerson { return .needsYou }
        guard let clock = model.clock(of: item) else { return .plain }
        return .waiting(elapsed: Double(clock.gone) / Double(clock.days))
    }

    /// The name stands in it again where a bar covers it.
    private func detail(of item: PrivacyCase) -> String {
        if let outcome = item.outcome {
            let day = outcome.date.formatted(.dateTime.day().month(.wide))
            return outcome.kind == .complaintFiled ? String(localized: "Complaint filed on \(day)") : "\(item.company.name): \(outcome.kind.title), \(day)"
        }
        let step = model.step(of: item)
        let text = StepText.short(step, item, rules: model.rules)
        return step.needsPerson ? text : "\(item.company.domain.isEmpty ? item.company.name : item.company.domain), \(text)"
    }
}
