import Directory
import Mail
import Model
import SwiftUI

/// One company of the queue: what the person wants, and what the company needs to find them.
struct QueueItemView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var item: QueueItem
    @State private var contact = ""
    @State private var emails = ""
    @State private var customerNumber = ""
    @State private var isSearching = false
    @State private var found: [PrivacyContactFinder.Contact]?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Company", text: $item.companyName)
                    LabeledContent("Website", value: item.domain)
                    Picker("What you want", selection: $item.mark) {
                        ForEach(QueueItem.Mark.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    Picker("Language of the letter", selection: $item.language) {
                        Text("As in the settings").tag(LetterLanguage?.none)
                        ForEach(LetterLanguage.allCases, id: \.self) { Text($0.title).tag(LetterLanguage?.some($0)) }
                    }
                } footer: {
                    if item.isSensitive {
                        Text("Erasure can do harm here, for example to a running contract, a bank account or your mail. It can't be undone.")
                    }
                }
                Section {
                    TextField("Privacy contact", text: $contact, prompt: Text(verbatim: "privacy@example.org")).autocorrectionDisabled()
                    if isSearching {
                        ProgressView()
                    } else {
                        Button("Find it on the company's website") { search() }.disabled(item.domain.isEmpty)
                    }
                    if let found {
                        if found.isEmpty { Text("No address found on \(item.domain).").foregroundStyle(.secondary) }
                        ForEach(found.prefix(4), id: \.self) { candidate in
                            HStack {
                                Button(candidate.email) { contact = candidate.email }
                                Spacer()
                                Link("Page", destination: candidate.page).font(.caption)
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                    if let form = item.webForm { Link("The company's own form", destination: form) }
                } header: {
                    Text("Privacy contact")
                } footer: {
                    Text("Check the address: a company doesn't have to act on a request sent to a wrong one.")
                }
                Section {
                    TextField("Addresses you used there", text: $emails, axis: .vertical).autocorrectionDisabled()
                    TextField("Customer number, if you have one", text: $customerNumber)
                } header: {
                    Text("How the company finds you")
                } footer: {
                    Text("Separate several addresses with commas. Without one, the request names the address it's sent from.")
                }
            }
            .formStyle(.grouped)
            .navigationTitle(item.companyName)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }.disabled(!contact.isEmpty && !EmailAddress.isValid(contact))
                }
            }
        }
        .onAppear {
            contact = item.contactEmail ?? ""
            emails = item.accountEmails.joined(separator: ", ")
            customerNumber = item.customerNumber ?? ""
        }
        #if os(macOS)
        .frame(width: 520, height: 600)
        #endif
    }

    private func search() {
        isSearching = true
        Task {
            defer { isSearching = false }
            found = (try? await PageLoader.finder.contacts(for: item.domain)) ?? []
        }
    }

    private func save() {
        item.contactEmail = contact.isEmpty ? nil : contact
        item.accountEmails = emails.split(whereSeparator: { $0 == "," || $0 == ";" || $0.isWhitespace }).map(String.init).filter(EmailAddress.isValid)
        item.customerNumber = customerNumber.isEmpty ? nil : customerNumber
        Task {
            await model.update(item)
            dismiss()
        }
    }
}
