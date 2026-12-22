import Engine
import Model
import SwiftUI

/// A phone's cases: the first one that needs the person as a question, then the others. A wide screen has them
/// in its sidebar.
struct CasesView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Page(refresh: { await model.check() }) {
            EmptyView()
        } content: {
            HStack {
                ScreenTitle("Cases")
                Spacer()
                CheckButton()
            }
            .padding(.leading, 4)
            if let account = model.accounts.first(where: { $0.id == model.lockedOut }) {
                LockedOutCard(account: account)
                everythingElse(model.openCases + model.done, note: account.lastCheckedAt.map { Text("Last checked on \($0.formatted(.dateTime.weekday(.wide).day().month(.wide))). No reminder goes out until the mailbox has been checked again.") })
            } else if model.cases.isEmpty {
                QuestionCard(question: Text("Nothing sent yet"), explanation: Text("A case starts when you send a request from the queue."), needsYou: false) { EmptyView() }
            } else if let first = model.needingYou.first {
                questions(first)
            } else {
                QuestionCard(question: Text("Nothing needs you"), explanation: summary, needsYou: false) { EmptyView() }
                if !model.waiting.isEmpty { Block("Waiting") { CaseRows(items: model.waiting) } }
                if !model.done.isEmpty { Block("Done") { CaseRows(items: model.done) } }
            }
            if model.lockedOut == nil, let problem = model.checkProblem { Note(Text(verbatim: problem)) }
        } footer: {
            EmptyView()
        }
    }

    private var summary: Text { Text("\(model.erasedCount) of \(model.companyCount) companies have erased your data.") }

    @ViewBuilder private func questions(_ first: PrivacyCase) -> some View {
        let others = model.needingYou.dropFirst()
        StepCard(item: first, step: model.step(of: first), position: Text("\(1) of \(model.needingYou.count)")).id(first.id)
        if !others.isEmpty { Block("Next") { CaseRows(items: Array(others)) } }
        Block("Everything else") {
            ListCard {
                CountRow(title: Text("Waiting for an answer"), count: model.waiting.count, screen: .caseList(isDone: false))
                CountRow(title: Text("Done"), count: model.done.count, screen: .caseList(isDone: true))
            }
        }
    }

    @ViewBuilder private func everythingElse(_ items: [PrivacyCase], note: Text?) -> some View {
        if !items.isEmpty { Block("Everything else") { CaseRows(items: items) } }
        if let note { Note(note) }
    }
}

/// Opens a list of cases that need nothing now.
private struct CountRow: View {
    @Environment(Navigator.self) private var navigator
    let title: Text
    let count: Int
    let screen: Screen

    var body: some View {
        Button { navigator.open(screen) } label: {
            Row(title: title, opens: true) { Text(verbatim: "\(count)").type(.detail).foregroundStyle(.quiet) }
        }
        .buttonStyle(.row)
    }
}

/// The cases that wait for a company, or the ones that are done.
struct CaseListView: View {
    @Environment(AppModel.self) private var model
    let isDone: Bool

    var body: some View {
        let items = isDone ? model.done : model.waiting
        Page(.to("Cases")) {
            if isDone { ScreenTitle("Done") } else { ScreenTitle("Waiting for an answer") }
            if items.isEmpty { Prose("No cases yet.", isQuiet: true) } else { CaseRows(items: items) }
            if !isDone, let checked = model.lastCheck { Note("Mail checked \(checked.sinceNow). The app tells you when a reply comes or the time is up.") }
        }
    }
}

/// Cases as rows on a card.
struct CaseRows: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    let items: [PrivacyCase]

    var body: some View {
        ListCard {
            ForEach(items) { item in
                Button { navigator.open(.privacyCase(item.id)) } label: {
                    Row(name: item.company.name, Text(verbatim: StepText.line(item, step: model.step(of: item), rules: model.rules)), opens: true)
                }
                .buttonStyle(.row)
            }
        }
    }
}

/// The mailbox turned down the password, so the app sees no replies.
struct LockedOutCard: View {
    @Environment(Navigator.self) private var navigator
    let account: MailAccount

    var body: some View {
        QuestionCard(
            question: Text("The app can’t read your mailbox"),
            explanation: Text("The mail server turned down the saved password for \(account.address). New replies don’t show up, but the deadlines keep running.")
        ) {
            Actions {
                Button("Sign in again") {
                    #if os(macOS)
                    navigator.question = .connect(account.id)
                    #else
                    navigator.open(.signIn(provider: nil, account: account.id))
                    #endif
                }
                .buttonStyle(.main)
            }
        }
    }
}
