#if os(macOS)
import Directory
import Engine
import Model
import SwiftUI
import UniformTypeIdentifiers

extension Screen {
    /// Whether the Mac shows it as a panel over the queue.
    var isPanel: Bool {
        switch self {
        case .addCompanies, .imported, .sending: true
        default: false
        }
    }
}

/// What opens over the queue.
struct MacPanels: View {
    @Environment(Navigator.self) private var navigator

    var body: some View {
        if navigator.place == .queue {
            switch navigator.path.last {
            case .addCompanies: AddPanel()
            case .imported(let summary): ImportedPanel(summary: summary)
            case .sending: SendingPanel()
            default: EmptyView()
            }
        }
    }
}

/// The ways to find companies.
private struct AddPanel: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    @State private var isImporting = false
    @State private var isTargeted = false
    @State private var failure: String?
    @State private var text = ""
    @State private var results: [DirectoryCompany] = []
    @State private var added: [String] = []

    private var builder: QueueBuilder { QueueBuilder(country: model.settings.countryCode) }

    var body: some View {
        Panel(close: close) {
            PanelTitle("Add companies")
            head("From your saved logins")
            dropZone
            if let failure { Text(verbatim: failure).type(.label).fixedSize(horizontal: false, vertical: true) }
            small(Text("The app keeps the websites and your user names. It skips passwords and notes."))
            Button("How do I export it?") { navigator.question = .howToExport }.buttonStyle(.underlined)
            head("By name or website")
            TextField(text: $text, prompt: Text(verbatim: "ticketlark.example")) { Text("Company or website") }.labelsHidden().typedExactly().boxed().onSubmit { addFirst() }
            suggestions
            if !added.isEmpty { small(Text("Added \(added.formatted(.list(type: .and)))")) }
            head("From your mail")
            if let folder = model.ownWatchedFolder {
                Text("Move a company’s mail into the folder “\(folder)” in any mail program.").type(.value).fixedSize(horizontal: false, vertical: true)
            } else {
                Button("Set up a folder for them in your mailbox") { navigator.replace(with: .watchedFolder(nil)) }.buttonStyle(.underlined)
            }
            PanelButtons { Button("Done", action: close).buttonStyle(.main) }
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.commaSeparatedText, .plainText]) { read($0) }
        .companySearch(text, country: model.settings.countryCode, results: $results)
    }

    private func close() { navigator.path = [] }

    private func head(_ text: LocalizedStringKey) -> some View { Text(text).type(.sectionHead).foregroundStyle(.quiet).padding(.top, 4).accessibilityAddTraits(.isHeader) }
    private func small(_ text: Text) -> some View { text.type(.note).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true) }

    private var dropZone: some View {
        VStack(spacing: 10) {
            Text("Drop the CSV file from your password manager or browser here").type(.value).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            Button("Choose a file…") { isImporting = true }.buttonStyle(.second)
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .background(isTargeted ? Color.shade : Color.clear, in: .rect(cornerRadius: 9))
        .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(.outline, style: StrokeStyle(lineWidth: 1, dash: [4, 3])) }
        .contentShape(.rect)
        .dropDestination(for: URL.self) { files, _ in
            guard let file = files.first else { return false }
            read(.success(file))
            return true
        } isTargeted: {
            isTargeted = $0
        }
    }

    @ViewBuilder private var suggestions: some View {
        if !text.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(results.prefix(4)) { company in
                    suggestion(company.displayName, company.domains.first ?? "") { builder.item(for: company, source: company.starter == nil ? .directory : .starterList, now: .now) }
                }
                if results.isEmpty, let domain = DomainName.registrable(ofAddress: text) {
                    suggestion(domain, "") { builder.item(forDomain: domain, source: .manual, now: .now) }
                }
            }
        }
    }

    private func suggestion(_ name: String, _ domain: String, item: @escaping () -> QueueItem) -> some View {
        Button { add(item()) } label: {
            HStack(spacing: 10) {
                Image(systemName: "plus").font(.system(size: 11, weight: .semibold)).accessibilityHidden(true)
                Text(verbatim: name).type(TypeStyle(16, mac: 13, .semibold)).lineLimit(1)
                Text(verbatim: domain).type(.note).foregroundStyle(.quiet).lineLimit(1)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 30)
        }
        .buttonStyle(.row)
    }

    private func addFirst() {
        if let company = results.first {
            add(builder.item(for: company, source: company.starter == nil ? .directory : .starterList, now: .now))
        } else if let domain = DomainName.registrable(ofAddress: text) {
            add(builder.item(forDomain: domain, source: .manual, now: .now))
        }
    }

    private func add(_ item: QueueItem) {
        text = ""
        results = []
        added.append(item.companyName)
        Task {
            await model.addPicked([item])
            await model.findContacts(for: model.withoutContact)
        }
    }

    private func read(_ result: Result<URL, any Error>) {
        failure = nil
        Task {
            do { navigator.replace(with: .imported(try await model.importLogins(from: result.get()))) } catch { failure = ErrorText.describe(error) }
        }
    }
}

/// What the import found.
private struct ImportedPanel: View {
    @Environment(Navigator.self) private var navigator
    let summary: ImportSummary

    var body: some View {
        Panel(close: close) {
            PanelTitle("\(summary.total) companies found")
            ImportCounts(summary: summary).padding(-Metric.inset)
            SymbolLine(symbol: "trash", text: Text("Delete the export file now. It holds your passwords in plain text."))
            PanelButtons { Button("Sort the list", action: close).buttonStyle(.main) }
        }
    }

    private func close() { navigator.path = [] }
}

/// The requests on their way out, one after the other.
private struct SendingPanel: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    @State private var isStopping = false

    private static let row: CGFloat = 27

    var body: some View {
        Panel(close: nil) {
            PanelTitle("Sending \(min(model.sentOfBatch + 1, model.batch.count)) of \(model.batch.count)")
            progress
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(model.batch) { outgoing in
                        let state = model.state(of: outgoing)
                        HStack {
                            Text(verbatim: outgoing.name).type(TypeStyle(16, mac: 13, .semibold)).lineLimit(1)
                            Spacer()
                            state.text.type(.note).foregroundStyle(state.symbol == "paperplane" ? Color.ink : Color.quiet)
                        }
                        .frame(height: Self.row)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            .frame(height: min(CGFloat(model.batch.count) * Self.row, 10 * Self.row))
            .scrollBounceBehavior(.basedOnSize)
            Text("The mails go out a few seconds apart, so your provider doesn’t take them for spam.").type(.note).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
            PanelButtons {
                Button("Hide, keep sending") { navigator.go(to: .cases) }.buttonStyle(.main)
                StopSendingButton(isStopping: $isStopping)
            }
        }
        .leavesWhenSent(isStopping: isStopping)
    }

    private var progress: some View {
        GeometryReader { space in
            ZStack(alignment: .leading) {
                Capsule().fill(.divider)
                Capsule().fill(.ink).frame(width: space.size.width * Double(model.sentOfBatch) / Double(max(model.batch.count, 1)))
            }
        }
        .frame(height: 5)
        .accessibilityHidden(true)
    }
}
#endif
