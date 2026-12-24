#if os(macOS)
import Directory
#if FEEDBACK
import FeedbackKit
#endif
import Mail
import Model
import SwiftUI

enum SettingsTab: CaseIterable { case you, mailboxes, replies, data }

/// The settings window.
struct MacSettings: View {
    @Environment(AppModel.self) private var model
    @State var selected = SettingsTab.you

    var body: some View {
        TabView(selection: $selected) {
            Tab("You", systemImage: "person", value: SettingsTab.you) { tab { YouTab() } }
            Tab("Mailboxes", systemImage: "envelope", value: SettingsTab.mailboxes) { tab { MailboxesTab() } }
            Tab("Replies", systemImage: "bell", value: SettingsTab.replies) { tab { RepliesTab() } }
            Tab("Your data", systemImage: "folder", value: SettingsTab.data) { tab { DataTab() } }
        }
        .frame(width: 680, height: 440)
        .foregroundStyle(.ink)
        .tint(.ink)
        .preferredColorScheme(.light)
    }

    private func tab(@ViewBuilder _ content: () -> some View) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) { if model.isLoaded { content() } }.padding(.horizontal, 28).padding(.vertical, 24).frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(.paper)
    }
}

private extension AppModel {
    func change(_ change: (inout AppSettings) -> Void) {
        var settings = settings
        change(&settings)
        Task { [settings] in await save(settings) }
    }
}

private struct YouTab: View {
    @Environment(AppModel.self) private var model
    @State private var name = ""
    @State private var address = ""

    private static func name(_ code: String) -> String { Locale.current.localizedString(forRegionCode: code) ?? code }

    var body: some View {
        FormRow("Full name") {
            TextField(text: $name) { Text("Full name") }.labelsHidden().boxed().frame(width: 280)
        }
        .onAppear {
            name = model.settings.fullName
            address = model.settings.defaultAddress ?? model.accounts.first?.address ?? ""
        }
        .onChange(of: name) { save() }
        .onChange(of: address) { save() }
        FormRow("Default address", note: Text("Used when a mail or login doesn’t name another one.")) {
            TextField(text: $address, prompt: Text(verbatim: model.accounts.first?.address ?? "")) { Text("Default address") }
                .labelsHidden().typedExactly(isAddress: true).boxed().frame(width: 280)
        }
        FormRow("Country", note: Text("Decides which data protection authority can help you.")) {
            MenuField(label: "Country", value: Self.name(model.settings.countryCode)) {
                ForEach(Authority.countries.sorted { Self.name($0) < Self.name($1) }, id: \.self) { code in
                    Button(Self.name(code)) { model.change { ($0.countryCode, $0.authorityID) = (code, nil) } }
                }
            }
            .frame(width: 180)
        }
        FormRow("Language of letters", note: Text("You can change it for each company.")) {
            MenuField(label: "Language of letters", value: model.settings.letterLanguage.title) {
                ForEach(LetterLanguage.allCases, id: \.self) { language in Button(language.title) { model.change { $0.letterLanguage = language } } }
            }
            .frame(width: 180)
        }
    }

    /// Saves while the person types, except what can't be used: a request without a name, or half an address.
    private func save() {
        let name = name.trimmingCharacters(in: .whitespaces)
        let isDefault = address.isEmpty || address == model.accounts.first?.address
        guard !name.isEmpty, isDefault || EmailAddress.isValid(address) else { return }
        let chosen = isDefault ? nil : address
        guard name != model.settings.fullName || chosen != model.settings.defaultAddress else { return }
        model.change { ($0.fullName, $0.defaultAddress) = (name, chosen) }
    }
}

private struct MailboxesTab: View {
    /// What the form signs in to: a new mailbox, or one that is known.
    private struct SignIn: Identifiable { var id: MailAccount.ID? }

    @Environment(AppModel.self) private var model
    @State private var selected: MailAccount.ID?
    @State private var folders: [MailFolder] = []
    @State private var failure: String?
    @State private var signIn: SignIn?
    @State private var isDisconnecting = false

    private var account: MailAccount? { model.accounts.first { $0.id == selected } ?? model.accounts.first }

    var body: some View {
        Group {
            if let account {
                mailbox(account)
                FormRow {
                    Button("Password and servers…") { signIn = SignIn(id: account.id) }.buttonStyle(.second)
                    Button("Disconnect…") { isDisconnecting = true }.buttonStyle(.second)
                }
            }
            FormRow { Button("Add a mailbox…") { signIn = SignIn(id: nil) }.buttonStyle(.second) }
        }
        .task(id: account?.id) { await loadFolders() }
        .sheet(item: $signIn) { target in
            VStack(alignment: .leading, spacing: 18) {
                PanelTitle(target.id == nil ? "Connect a mailbox" : "Sign in again")
                ConnectForm(account: model.accounts.first { $0.id == target.id }) { signIn = nil } done: { account in
                    signIn = nil
                    selected = account.id
                    Task { await model.check() }
                }
            }
            .padding(24)
            .frame(width: 620)
            .foregroundStyle(.ink)
            .background(.paper)
        }
        .confirmationDialog("Disconnect this mailbox?", isPresented: $isDisconnecting, presenting: account) { account in
            Button("Disconnect", role: .destructive) { Task { await model.disconnect(account) } }
            Button("Stay connected", role: .cancel) {}
        } message: { account in
            Text("The app deletes the password from this device and stops seeing replies. Your \(model.cases.count { $0.mailboxID == account.id }) cases stay, and their deadlines keep running.")
        }
    }

    @ViewBuilder private func mailbox(_ account: MailAccount) -> some View {
        FormRow("Mailbox", note: Text("\(account.checked). The app checks every 15 minutes while it’s open.")) {
            MenuField(label: "Mailbox", value: account.address) {
                ForEach(model.accounts) { account in Button(account.address) { selected = account.id } }
            }
            .frame(width: 280)
        }
        FormRow("Watched folder", note: Text(verbatim: failure ?? String(localized: "Move a company’s mail there to add it to your queue."))) {
            MenuField(label: "Watched folder", value: account.watchedFolder.map(MailFolder.plainName) ?? String(localized: "Off")) {
                Button("Off") { Task { await model.watch(nil, of: account) } }
                ForEach(account.folderNames(among: folders), id: \.self) { folder in Button(folder) { Task { await model.watch(folder, of: account) } } }
                if account.watchedFolder == nil {
                    Divider()
                    Button("Create the folder “\(model.watchedFolder)”") { create(in: account) }
                }
            }
            .frame(width: 280)
        }
        FormRow("Request mail", note: Text("When this is off, the app only adds what it sends to your Sent folder. It never deletes mail.")) {
            Toggle(isOn: Binding { account.filingFolder != nil } set: { isOn in Task { await model.file(into: isOn ? MailAccount.usualFilingFolder : nil, of: account) } }) {
                Text("Move it to “\(MailAccount.usualFilingFolder)”").type(.value)
            }
            .toggleStyle(.checkbox)
        }
    }

    private func loadFolders() async {
        (folders, failure) = ([], nil)
        guard let account, !model.isDemo else { return }
        do { folders = try await model.folders(of: account) } catch { failure = ErrorText.describe(error) }
    }

    private func create(in account: MailAccount) {
        Task {
            do { try await model.watchNewFolder(model.watchedFolder, in: account) } catch { failure = ErrorText.describe(error) }
        }
    }
}

private struct RepliesTab: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        FormRow(
            "Sort replies",
            note: OnDeviceLabeler.isAvailable ? Text("The model only sorts. It never writes or sends.") : Text("Needs Apple Intelligence, which isn’t available here. You sort them yourself.")
        ) {
            Toggle(isOn: Binding { model.settings.labelsRepliesOnDevice && OnDeviceLabeler.isAvailable } set: { isOn in model.change { $0.labelsRepliesOnDevice = isOn } }) {
                Text("On this Mac, with Apple’s model").type(.value)
            }
            .toggleStyle(.checkbox)
            .disabled(!OnDeviceLabeler.isAvailable)
        }
        FormRow("Notifications") {
            Toggle(isOn: Binding { model.settings.sendsNotifications } set: { isOn in Task { await model.setNotifications(isOn) } }) {
                Text("Replies and deadlines").type(.value)
            }
            .toggleStyle(.checkbox)
        }
    }
}

private struct DataTab: View {
    var body: some View {
        FormRow("Your cases", note: Text("The app’s files are encrypted. An export is readable and also your backup. It holds no passwords.")) {
            HStack(spacing: 8) {
                ExportButton { Text("Export everything…") }.buttonStyle(.second)
                ImportButton { Text("Import an export…") }.buttonStyle(.second)
            }
        }
        FormRow("Legal advice", note: Text("This app helps you use your rights. It doesn’t give legal advice.")) { EmptyView() }
        if let source = URL(string: "https://www.datarequests.org/open-source") {
            FormRow("Company data") { Link(destination: source) { Text("datarequests.org (CC0)") }.buttonStyle(.underlined) }
        }
        #if FEEDBACK
        FeedbackSettingsSection(center: Feedback.center).type(.value).padding(.leading, 182)
        #endif
    }
}
#endif
