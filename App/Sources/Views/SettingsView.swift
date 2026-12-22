import Directory
#if FEEDBACK
import FeedbackKit
#endif
import Mail
import Model
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var settings = AppSettings()
    @State private var isConnecting = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Your full name", text: $settings.fullName).onSubmit(save)
                    Picker("Country", selection: $settings.countryCode) {
                        ForEach(Authority.countries, id: \.self) { code in
                            Text(Locale.current.localizedString(forRegionCode: code) ?? code).tag(code)
                        }
                    }
                    Picker("Language of letters", selection: $settings.letterLanguage) {
                        ForEach(LetterLanguage.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                } header: {
                    Text("You")
                } footer: {
                    Text("Your country decides which authority a complaint goes to. A letter uses the company's language when the directory knows it.")
                }
                Section("Mailboxes") {
                    ForEach(model.accounts) { account in
                        NavigationLink(account.address) { MailboxView(id: account.id) }
                    }
                    Button("Connect a mailbox") { isConnecting = true }
                }
                Section {
                    Toggle("Sort replies on this device", isOn: $settings.labelsRepliesOnDevice).disabled(!OnDeviceLabeler.isAvailable)
                } footer: {
                    Text(OnDeviceLabeler.isAvailable
                        ? "Apple's on-device model says what kind of reply a company sent. You can always change it."
                        : "Apple Intelligence isn't available on this device, so you choose what kind of reply a company sent.")
                }
                Section {
                    ShareLink("Export everything", item: AppModel.libraryFolder)
                } footer: {
                    Text("A folder with all cases and the original of every mail. It holds no passwords. Your data isn't synced yet, so this is also your backup.")
                }
                Section {
                    if let source = URL(string: "https://www.datarequests.org/open-source") {
                        Link("Company data from datarequests.org (CC0)", destination: source)
                    }
                } footer: {
                    Text("This app helps you exercise your rights. It doesn't give legal advice.")
                }
                #if FEEDBACK
                FeedbackSettingsSection(center: Feedback.center)
                #endif
            }
            .formStyle(.grouped)
            .navigationTitle("Settings")
            .sheet(isPresented: $isConnecting) { ConnectMailboxView() }
        }
        .onAppear { settings = model.settings }
        .onDisappear(perform: save)
        .onChange(of: model.settings) { _, new in settings = new }
        .onChange(of: settings) { old, new in
            // Pickers and toggles save at once, a name when it's finished.
            if old.fullName == new.fullName { save() }
        }
    }

    private func save() {
        var new = settings
        new.emails = model.settings.emails
        guard new != model.settings else { return }
        Task { await model.save(new) }
    }
}

/// One mailbox: the watched folder, filing, and disconnecting.
private struct MailboxView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let id: MailAccount.ID
    @State private var folders: [MailFolder] = []
    @State private var newFolder = String(localized: "Remove me")
    @State private var isWorking = true
    @State private var failure: String?
    @State private var isDisconnecting = false

    private static let filingFolder = "Privacy requests"

    var body: some View {
        if let account = model.accounts.first(where: { $0.id == id }) {
            Form {
                Section {
                    Picker("Watched folder", selection: Binding { account.watchedFolder } set: { folder in Task { await model.watch(folder, of: account) } }) {
                        Text("Off").tag(String?.none)
                        ForEach(choices(account), id: \.self) { Text($0).tag(String?.some($0)) }
                    }
                    if account.watchedFolder == nil, !isWorking {
                        TextField("Name", text: $newFolder)
                        Button("Create this folder and watch it") { create(account) }.disabled(newFolder.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    if isWorking { ProgressView() }
                    if let failure { Text(failure).foregroundStyle(.red) }
                } footer: {
                    Text("Move any mail from a company into this folder in your mail program. At the next check the company is in your queue. In Gmail, the folder is a label.")
                }
                Section {
                    Toggle("File request mail", isOn: Binding { account.filingFolder != nil } set: { isOn in
                        Task { await model.file(into: isOn ? Self.filingFolder : nil, of: account) }
                    })
                } footer: {
                    Text("Moves replies to your requests out of the inbox into “\(Self.filingFolder)”, once the app has its copy. When this is off, the app changes nothing in your mailbox except adding sent requests to the Sent folder.")
                }
                Section {
                    Button("Disconnect", role: .destructive) { isDisconnecting = true }
                } footer: {
                    Text("Deletes the password from this device. Your cases stay, but the app no longer sees replies.")
                }
            }
            .formStyle(.grouped)
            .navigationTitle(account.address)
            .confirmationDialog("Disconnect this mailbox?", isPresented: $isDisconnecting, titleVisibility: .visible) {
                Button("Disconnect", role: .destructive) {
                    Task {
                        await model.disconnect(account)
                        dismiss()
                    }
                }
            }
            .task { await load(account) }
        }
    }

    /// The folder in use stays a choice even when the list couldn't be loaded.
    private func choices(_ account: MailAccount) -> [String] {
        let names = folders.filter { $0.role == nil && !$0.isInbox }.map(\.name)
        return names + (account.watchedFolder.map { names.contains($0) ? [] : [$0] } ?? [])
    }

    private func load(_ account: MailAccount) async {
        isWorking = true
        defer { isWorking = false }
        do { folders = try await model.folders(of: account) } catch { failure = ErrorText.describe(error) }
    }

    private func create(_ account: MailAccount) {
        let name = newFolder.trimmingCharacters(in: .whitespaces)
        Task {
            isWorking = true
            failure = nil
            do {
                if !folders.contains(where: { $0.name == name }) { try await model.createFolder(name, in: account) }
                await model.watch(name, of: account)
            } catch {
                failure = ErrorText.describe(error)
            }
            await load(account)
        }
    }
}
