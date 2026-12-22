import Directory
import Mail
import Model
import SwiftUI
import UniformTypeIdentifiers

/// The ways to find companies.
struct AddCompaniesView: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    @State private var isImporting = false
    @State private var failure: String?

    private var watchedFolder: String? { model.accounts.lazy.compactMap(\.watchedFolder).first.map(MailFolder.plainName) }

    var body: some View {
        Page(.back) {
            ScreenTitle("Who has your data?")
            Prose("Start with the first one. It finds the most accounts.", isQuiet: true)
            VStack(alignment: .leading, spacing: 14) {
                Rule()
                HStack(spacing: 12) {
                    Image(systemName: "square.and.arrow.down").font(.system(size: 19, weight: .bold)).accessibilityHidden(true)
                    Text("Import your saved logins").type(.bigHead).accessibilityAddTraits(.isHeader)
                }
                Text("Export a CSV file from your password manager or browser. The app keeps the websites and your user names, and skips passwords and notes.")
                    .type(.detail).foregroundStyle(.quiet)
                if let failure { Text(marked: failure).type(.body).fixedSize(horizontal: false, vertical: true) }
                Button("Choose the file") { isImporting = true }.buttonStyle(.main)
                Button("How do I export it?") { navigator.question = .howToExport }.buttonStyle(.underlined)
            }
            RuledList {
                Button { navigator.open(.search) } label: {
                    Row(Text("Search or pick common services"), Text("Good for the ones you remember"), opens: true)
                }
                .buttonStyle(.row)
                if let watchedFolder {
                    Row(Text("Move a mail into “\(watchedFolder)”"), Text("From any mail program, whenever one annoys you"))
                } else {
                    Button { navigator.open(.watchedFolder(nil)) } label: {
                        Row(Text("Collect companies from your mail"), Text("Set up a folder for them in your mailbox"), opens: true)
                    }
                    .buttonStyle(.row)
                }
            }
        } footer: {
            Button("Go to the queue") { navigator.go(to: .queue) }.buttonStyle(.underlined)
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.commaSeparatedText, .plainText]) { read($0) }
    }

    private func read(_ result: Result<URL, any Error>) {
        do {
            let url = try result.get()
            let isScoped = url.startAccessingSecurityScopedResource()
            defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
            let accounts = try PasswordExport.accounts(from: Data(contentsOf: url))
            let items = QueueBuilder(country: model.settings.countryCode).items(for: accounts, now: .now)
            failure = nil
            Task {
                await model.add(items)
                let kept = items.count { $0.mark == .keep }, known = items.count { $0.mark != .keep && $0.contactEmail != nil }
                navigator.open(.imported(ImportSummary(withContact: known, withoutContact: items.count - kept - known, kept: kept)))
            }
        } catch {
            failure = ErrorText.describe(error)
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
            VStack(alignment: .leading, spacing: 18) {
                Rule()
                line(summary.withContact, "have a privacy contact in the app’s directory")
                line(summary.withoutContact, "need a contact. The app looks for it on their website when you want to write to them.")
                line(summary.kept, "are marked Keep, such as your bank, insurer and mail provider")
                Rule()
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "trash").font(.system(size: 17, weight: .bold)).accessibilityHidden(true)
                    Text("Delete the export file now. It holds your passwords in plain text.").type(.detail)
                }
            }
            Prose("Next, choose what each company should do. Nothing is sent yet.", isQuiet: true)
        } footer: {
            Button("Sort the list") { navigator.open(.sort(kept: false)) }.buttonStyle(.main)
            Button("Later") { navigator.go(to: .queue) }.buttonStyle(.underlined)
        }
    }

    private func line(_ count: Int, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .center, spacing: 14) {
            Text(verbatim: "\(count)").type(TypeStyle(size: 40, weight: 800, width: 112, relativeTo: .largeTitle)).frame(minWidth: 62, alignment: .leading)
            Text(text).type(.body).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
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
                Image(systemName: "magnifyingglass").font(.system(size: 16, weight: .bold)).accessibilityHidden(true)
                TextField(text: $text, prompt: Text("Company or website")) { EmptyView() }
                    .textFieldStyle(.plain).type(TypeStyle(size: 17, weight: 450)).typedExactly().accessibilityLabel("Company or website")
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 56)
            .overlay { Rectangle().strokeBorder(.ink, lineWidth: Metric.rule) }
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
            Rule()
            ForEach(companies) { company in
                if company.id != companies.first?.id { Hairline() }
                Button { if chosen.remove(company.id) == nil { chosen.insert(company.id) } } label: {
                    HStack(spacing: 12) {
                        NameRow(name: company.displayName, detail: company.email == nil ? Text("Only takes requests through its own form") : Text(verbatim: company.domains.first ?? company.name))
                        ChoiceBox(isOn: chosen.contains(company.id), hasCheck: true)
                    }
                }
                .buttonStyle(.row)
                .accessibilityAddTraits(chosen.contains(company.id) ? .isSelected : [])
            }
            Rule()
        }
    }

    /// The person picked these one by one, so they aren't a list to sort out first.
    private func add(_ items: [QueueItem]) {
        let items = items.map { item in
            var item = item
            if !item.isSensitive { item.mark = .erase }
            return item
        }
        Task {
            await model.add(items)
            navigator.go(to: .queue)
            await model.findContacts(for: model.withoutContact)
        }
    }
}
