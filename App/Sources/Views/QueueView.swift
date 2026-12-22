import Directory
import Model
import SwiftUI

/// Companies the person found but hasn't written to yet.
struct QueueView: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator

    private var filed: [QueueItem] { model.ready.filter { $0.source == .filedMail } }
    private var others: [QueueItem] { model.ready.filter { $0.source != .filedMail } }

    var body: some View {
        Page(refresh: { await model.check() }) {
            QueueActions()
        } content: {
            Text("Queue").type(.display(56)).accessibilityAddTraits(.isHeader)
            QueueProblems()
            if model.queue.isEmpty {
                if model.unclearMails.isEmpty { EmptyQueue() }
            } else {
                if !filed.isEmpty {
                    Block("From your “\(model.watchedFolder)” folder") {
                        rows(filed)
                        Note("The app took the company and your address there from the mail.")
                    }
                }
                if !others.isEmpty { Block("Ready to send") { rows(others) } }
                if !model.withoutContact.isEmpty { Block("Privacy contact missing") { rows(model.withoutContact) } }
                RuledList {
                    if !model.undecided.isEmpty { more(Text("\(model.undecided.count) companies to decide"), kept: false) }
                    if !model.kept.isEmpty { more(Text("\(model.kept.count) companies kept"), kept: true) }
                    if model.undecided.isEmpty, model.kept.isEmpty { more(Text("All companies as a list"), kept: false) }
                }
            }
        } footer: {
            if !model.ready.isEmpty { ReviewButton() }
        }
        .task { await model.findContacts(for: model.withoutContact) }
    }

    private func rows(_ items: [QueueItem]) -> some View {
        RuledList {
            ForEach(items) { item in
                Button { navigator.open(.company(item.id)) } label: {
                    NameRow(name: item.companyName, detail: detail(of: item), chip: Text(verbatim: item.mark.shortTitle), opens: true)
                }
                .buttonStyle(.row)
                .contextMenu { Button("Remove from the queue", role: .destructive) { Task { await model.remove([item.id]) } } }
            }
        }
    }

    private func detail(of item: QueueItem) -> Text {
        if item.isReadyToSend { return Text("as \(model.sender(for: item)?.named ?? "")") }
        return switch model.contactSearches[item.id] {
        case nil: Text(verbatim: item.domain)
        case .running: Text("Looking on their website")
        case .found(let contacts): contacts.isEmpty ? Text("None found on their website") : Text("Found one. Check it first.")
        }
    }

    private func more(_ title: Text, kept: Bool) -> some View {
        Button { navigator.open(.sort(kept: kept)) } label: { Row(title, opens: true) }.buttonStyle(.row)
    }
}

/// Checking the mailbox and adding companies.
struct QueueActions: View {
    @Environment(Navigator.self) private var navigator

    var body: some View {
        CheckButton()
        IconButton(title: "Add companies", symbol: "plus") { navigator.open(.addCompanies) }
    }
}

/// Checks the mailbox now, and shows that a check or sending is under way.
struct CheckButton: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.isChecking || model.isSending {
            ProgressView().controlSize(.small).tint(.ink).frame(width: 44, height: 44)
        } else {
            IconButton(title: "Check the mailbox", symbol: "arrow.clockwise") { Task { await model.check() } }.keyboardShortcut("r")
        }
    }
}

struct ReviewButton: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    var fills = true

    var body: some View {
        Button("Review \(model.ready.count) requests") {
            let ids = Set(model.ready.map(\.id))
            Task {
                await model.startReview(ids)
                navigator.open(.review)
            }
        }
        .buttonStyle(BlockStyle(kind: .main, fills: fills))
        .disabled(model.ready.isEmpty)
    }
}

struct EmptyQueue: View {
    @Environment(Navigator.self) private var navigator

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Rule()
            Headline("Nobody here yet.")
            Prose("Add companies, or move one of their mails into your watched folder.", isQuiet: true)
            Button("Add companies") { navigator.open(.addCompanies) }.buttonStyle(.main)
        }
    }
}

/// Filed mails that need the person, above the queue itself.
struct QueueProblems: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let mail = model.unclearMails.first { UnclearMailView(mail: mail).id(mail.id) }
    }
}

/// A filed mail whose company the app can't tell.
private struct UnclearMailView: View {
    @Environment(AppModel.self) private var model
    let mail: UnclearMail
    @State private var text = ""
    @State private var results: [DirectoryCompany] = []

    private var domain: String? { DomainName.registrable(ofAddress: text) }
    private var builder: QueueBuilder { QueueBuilder(country: model.settings.countryCode) }

    var body: some View {
        Block("The app can’t tell who this is from") {
            VStack(alignment: .leading, spacing: 14) {
                Rule()
                Text(verbatim: "“\(mail.subject)”").type(.sectionHead)
                Prose("The sender’s address doesn’t name the company, for example because a mailing service sent it.", isQuiet: true)
                FieldBox(label: "Which company is it?") {
                    TextField(text: $text, prompt: Text("Company or website")) { EmptyView() }.typedExactly()
                }
                if !results.isEmpty {
                    RuledList {
                        ForEach(results.prefix(3)) { company in
                            Button { add(builder.item(for: company, source: .filedMail, now: .now)) } label: {
                                Row(Text(verbatim: company.displayName), Text(verbatim: company.domains.first ?? ""), opens: true)
                            }
                            .buttonStyle(.row)
                        }
                    }
                }
                Button("Add to the queue") {
                    if let domain { add(builder.item(forDomain: domain, source: .filedMail, now: .now)) }
                }
                .buttonStyle(.main)
                .disabled(domain == nil)
                Button("Ignore this mail") { Task { await model.resolve(mail, as: nil) } }.buttonStyle(.underlined)
                Note("The mail stays in your “\(model.watchedFolder)” folder. The app changes nothing there.")
            }
        }
        .companySearch(text, country: model.settings.countryCode, results: $results)
    }

    private func add(_ item: QueueItem) { Task { await model.resolve(mail, as: item) } }
}

extension View {
    /// Searches the directory while the person types.
    func companySearch(_ text: String, country: String, results: Binding<[DirectoryCompany]>) -> some View {
        task(id: text) {
            // Typing goes on while the last search would still run.
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            results.wrappedValue = await Task.detached { CompanyDirectory.bundled.search(text, country: country) }.value
        }
    }
}
