import Directory
import Mail
import Model
import SwiftUI
import UniformTypeIdentifiers

extension AppModel {
    /// Puts the logins of a password export into the queue. The file itself isn't kept.
    func importLogins(from url: URL) async throws -> ImportSummary {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        let accounts = try PasswordExport.accounts(from: Data(contentsOf: url))
        let items = QueueBuilder(country: settings.countryCode).items(for: accounts, now: .now)
        await add(items)
        let kept = items.count { $0.mark == .keep }, known = items.count { $0.mark != .keep && $0.contactEmail != nil }
        return ImportSummary(withContact: known, withoutContact: items.count - kept - known, kept: kept)
    }

    /// Adds companies the person picked one by one, so they aren't a list to sort out first.
    func addPicked(_ items: [QueueItem]) async {
        await add(items.map { item in
            var item = item
            if !item.isSensitive { item.mark = .erase }
            return item
        })
    }

    /// The name of the watched folder, or nil while there is none.
    var ownWatchedFolder: String? { accounts.lazy.compactMap(\.watchedFolder).first.map(MailFolder.plainName) }
}

#if os(iOS)
/// The ways to find companies.
struct AddCompaniesView: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    @State private var isImporting = false
    @State private var failure: String?

    var body: some View {
        Page(.back) {
            ScreenTitle("Who has your data?")
            Prose("Start with the first one. It finds the most accounts.", isQuiet: true)
            Card(spacing: 12) {
                HStack(spacing: 12) {
                    Image(systemName: "square.and.arrow.down").font(.system(size: 19, weight: .medium)).accessibilityHidden(true)
                    Text("Import your saved logins").type(.cardTitle).accessibilityAddTraits(.isHeader)
                }
                Text("Export a CSV file from your password manager or browser. The app keeps the websites and your user names, and skips passwords and notes.")
                    .type(.detail).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
                if let failure { Text(verbatim: failure).type(.label).fixedSize(horizontal: false, vertical: true) }
                Button("Choose the file") { isImporting = true }.buttonStyle(.main)
                Button("How do I export it?") { navigator.question = .howToExport }.buttonStyle(.underlined)
            }
            ListCard {
                Button { navigator.open(.search) } label: {
                    Row(Text("Search or pick common services"), Text("For accounts you remember"), opens: true)
                }
                .buttonStyle(.row)
                if let folder = model.ownWatchedFolder {
                    Row(Text("Move a mail into “\(folder)”"), Text("From any mail program"))
                } else {
                    Button { navigator.open(.watchedFolder(nil)) } label: {
                        Row(Text("Collect companies from your mail"), Text("Set up a folder for them in your mailbox"), opens: true)
                    }
                    .buttonStyle(.row)
                }
            }
        } footer: {
            Button("Go to the queue") { navigator.go(to: .queue) }.buttonStyle(.text)
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.commaSeparatedText, .plainText]) { read($0) }
    }

    private func read(_ result: Result<URL, any Error>) {
        failure = nil
        Task {
            do { navigator.open(.imported(try await model.importLogins(from: result.get()))) } catch { failure = ErrorText.describe(error) }
        }
    }
}

/// What the import found.
struct ImportedView: View {
    @Environment(Navigator.self) private var navigator
    let summary: ImportSummary

    var body: some View {
        Page(.back) {
            ScreenTitle("\(summary.total) companies found")
            Card { ImportCounts(summary: summary) }
            Card { SymbolLine(symbol: "trash", text: Text("Delete the export file now. It holds your passwords in plain text.")) }
            Prose("Next, choose what each company should do. Nothing is sent yet.", isQuiet: true)
        } footer: {
            Button("Sort the list") { navigator.open(.sort(kept: false)) }.buttonStyle(.main)
            Button("Later") { navigator.go(to: .queue) }.buttonStyle(.text)
        }
    }
}

/// The directory: common services, or whatever the person types.
struct SearchView: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    @State private var text = ""
    @State private var results: [DirectoryCompany] = []
    @State private var chosen: Set<DirectoryCompany.ID> = []

    private var country: String { model.settings.countryCode }
    private var builder: QueueBuilder { QueueBuilder(country: country) }

    var body: some View {
        Page(.back) {
            ScreenTitle("Add companies")
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass").font(.system(size: 16, weight: .medium)).accessibilityHidden(true)
                TextField(text: $text, prompt: Text("Company or website")) { EmptyView() }
                    .textFieldStyle(.plain).type(.field).typedExactly().accessibilityLabel("Company or website")
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 50)
            .background(.paper, in: .rect(cornerRadius: Metric.buttonCorner))
            if text.isEmpty {
                Block("Common in \(Locale.current.localizedString(forRegionCode: country) ?? country)") {
                    list(CompanyDirectory.bundled.starterList(country: country))
                }
            } else {
                if !results.isEmpty { list(results) }
                if let domain = DomainName.registrable(ofAddress: text) {
                    Button("Add \(domain) by hand") { add([builder.item(forDomain: domain, source: .manual, now: .now)]) }.buttonStyle(.second)
                }
            }
            Note("Not listed? Type its website, and the app looks for the privacy contact.")
        } footer: {
            Button("Add \(chosen.count) companies") {
                add(chosen.compactMap(CompanyDirectory.bundled.company(id:)).map { company in
                    builder.item(for: company, source: company.starter == nil ? .directory : .starterList, now: .now)
                })
            }
            .buttonStyle(.main)
            .disabled(chosen.isEmpty)
        }
        .companySearch(text, country: country, results: $results)
    }

    private func list(_ companies: [DirectoryCompany]) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(companies) { company in
                if company.id != companies.first?.id { Hairline() }
                Button { if chosen.remove(company.id) == nil { chosen.insert(company.id) } } label: {
                    HStack(spacing: 12) {
                        Row(name: company.displayName, company.email == nil ? Text("Only takes requests through its own form") : Text(verbatim: company.domains.first ?? company.name))
                        ChoiceMark(isOn: chosen.contains(company.id), hasCheck: true)
                    }
                }
                .buttonStyle(.row)
                .accessibilityAddTraits(chosen.contains(company.id) ? .isSelected : [])
            }
        }
        .padding(.horizontal, Metric.inset)
        .padding(.vertical, 2)
        .background(.paper, in: .rect(cornerRadius: Metric.cardCorner))
    }

    private func add(_ items: [QueueItem]) {
        Task {
            await model.addPicked(items)
            navigator.go(to: .queue)
            await model.findContacts(for: model.withoutContact)
        }
    }
}
#endif

/// How many companies an export held, and what they need.
struct ImportCounts: View {
    let summary: ImportSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            line(summary.withContact, "have a privacy contact in the app’s directory")
            line(summary.withoutContact, "need a contact. The app looks for it on their website when you want to write to them.")
            line(summary.kept, "are marked Keep, such as your bank, insurer and mail provider")
        }
    }

    private func line(_ count: Int, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .center, spacing: 14) {
            Text(verbatim: "\(count)").type(.number).frame(minWidth: 46, alignment: .leading)
            Text(text).type(.body).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}
