import Directory
import Model
import SwiftUI
import UniformTypeIdentifiers

/// The ways to find companies: a password export, the directory, common services, or by hand.
struct AddCompaniesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var results: [DirectoryCompany] = []
    @State private var chosen: Set<DirectoryCompany.ID> = []
    @State private var isImporting = false
    @State private var importResult: String?

    private var country: String { model.settings.countryCode }
    private var builder: QueueBuilder { QueueBuilder(country: country) }

    var body: some View {
        NavigationStack {
            List {
                if text.isEmpty {
                    Section {
                        Button("Import a password export", systemImage: "square.and.arrow.down") { isImporting = true }
                        if let importResult { Text(importResult).foregroundStyle(.secondary) }
                    } footer: {
                        Text("Export your logins as a CSV file from your password manager or browser. The app keeps the websites and your mail addresses, and skips passwords and notes. Delete the file afterwards.")
                    }
                    Section("Common services") {
                        ForEach(CompanyDirectory.bundled.starterList(country: country), content: row)
                    }
                } else {
                    Section { ForEach(results, content: row) }
                    if let domain = DomainName.registrable(ofAddress: text) {
                        Section {
                            Button("Add \(domain) by hand") { add([builder.item(forDomain: domain, source: .manual, now: .now)]) }
                        }
                    }
                }
            }
            .searchable(text: $text, prompt: "Company or website")
            .task(id: text) {
                // Typing goes on while the last search would still run.
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled else { return }
                let (query, country) = (text, country)
                results = await Task.detached { CompanyDirectory.bundled.search(query, country: country) }.value
            }
            .navigationTitle("Add companies")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add \(chosen.count)") {
                        add(chosen.compactMap(CompanyDirectory.bundled.company(id:)).map { company in
                            var item = builder.item(for: company, source: company.starter == nil ? .directory : .starterList, now: .now)
                            // Picked one by one, so it's not a list to sort out first.
                            if !item.isSensitive { item.mark = .erase }
                            return item
                        })
                    }
                    .disabled(chosen.isEmpty)
                }
            }
            .fileImporter(isPresented: $isImporting, allowedContentTypes: [.commaSeparatedText, .plainText]) { result in
                read(result)
            }
        }
        #if os(macOS)
        .frame(width: 520, height: 600)
        #endif
    }

    private func row(_ company: DirectoryCompany) -> some View {
        Button {
            if chosen.remove(company.id) == nil { chosen.insert(company.id) }
        } label: {
            HStack {
                VStack(alignment: .leading) {
                    Text(company.displayName)
                    Text(company.email == nil ? String(localized: "Only takes requests through a form") : company.domains.first ?? company.name)
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if chosen.contains(company.id) { Image(systemName: "checkmark").foregroundStyle(.tint) }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen.contains(company.id) ? .isSelected : [])
    }

    private func add(_ items: [QueueItem]) {
        Task {
            await model.add(items)
            dismiss()
        }
    }

    private func read(_ result: Result<URL, any Error>) {
        do {
            let url = try result.get()
            let isScoped = url.startAccessingSecurityScopedResource()
            defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
            let accounts = try PasswordExport.accounts(from: Data(contentsOf: url))
            let items = builder.items(for: accounts, now: .now)
            let before = model.queue.count
            Task {
                await model.add(items)
                importResult = String(localized: "Found \(items.count) websites and added \(model.queue.count - before).")
            }
        } catch {
            importResult = ErrorText.describe(error)
        }
    }
}
