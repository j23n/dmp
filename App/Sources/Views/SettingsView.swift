import Directory
#if FEEDBACK
import FeedbackKit
#endif
import Mail
import Model
import SwiftUI

#if os(iOS)
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator

    var body: some View {
        Page {
            ScreenTitle("Settings")
            Block("Mailboxes") {
                ListCard {
                    ForEach(model.accounts) { account in
                        Button { navigator.open(.mailbox(account.id)) } label: { Row(Text(verbatim: account.address), account.checked, opens: true) }
                            .buttonStyle(.row)
                    }
                    Button { navigator.open(.provider) } label: { model.accounts.isEmpty ? Text("Connect a mailbox") : Text("Connect another mailbox") }
                        .buttonStyle(.adding)
                        .padding(.vertical, 4)
                }
            }
            Block("You") {
                ListCard {
                    Button { navigator.open(.yourDetails) } label: {
                        Row(Text("Name and default address"), Text("Aliases come from each mail or login"), opens: true)
                    }
                    .buttonStyle(.row)
                    CountryRow(code: model.settings.countryCode) { code in
                        change { ($0.countryCode, $0.authorityID) = (code, nil) }
                    }
                    LetterLanguageRow(language: model.settings.letterLanguage, detail: Text("Can differ per company")) { language in
                        change { $0.letterLanguage = language }
                    }
                }
            }
            Block("Help on this device") {
                ListCard {
                    Toggle(isOn: Binding { model.settings.labelsRepliesOnDevice && OnDeviceLabeler.isAvailable } set: { isOn in change { $0.labelsRepliesOnDevice = isOn } }) {
                        Row(Text("Sort replies"), OnDeviceLabeler.isAvailable
                            ? Text("Uses Apple’s model on this device. It never writes or sends.")
                            : Text("Needs Apple Intelligence, which isn’t available here. You sort them yourself."))
                    }
                    .toggleStyle(RowToggleStyle())
                    .disabled(!OnDeviceLabeler.isAvailable)
                    Toggle(isOn: Binding { model.settings.sendsNotifications } set: { isOn in Task { await model.setNotifications(isOn) } }) {
                        Row(Text("Notifications"), Text("Replies and deadlines"))
                    }
                    .toggleStyle(RowToggleStyle())
                }
            }
            Block("Your data") {
                ListCard {
                    ExportButton { Row(Text("Export everything"), Text("All cases and mails in one folder")) }.buttonStyle(.row)
                    ImportButton { Row(Text("Import an export"), Text("Adds the cases that aren’t here")) }.buttonStyle(.row)
                }
                Note("The app’s files are encrypted. An export is readable and also your backup. It holds no passwords.")
            }
            #if FEEDBACK
            Card { FeedbackSettingsSection(center: Feedback.center).type(.body) }
            #endif
            VStack(alignment: .leading, spacing: 8) {
                Note("This app helps you use your rights. It doesn’t give legal advice.")
                if let source = URL(string: "https://www.datarequests.org/open-source") {
                    Link(destination: source) { Text("Company data from datarequests.org (CC0)").type(.note).underline() }.foregroundStyle(.quiet).padding(.horizontal, 4)
                }
            }
        }
    }

    private func change(_ change: (inout AppSettings) -> Void) {
        var settings = model.settings
        change(&settings)
        Task { [settings] in await model.save(settings) }
    }
}

/// One mailbox: the watched folder, filing, and disconnecting.
struct MailboxView: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    let id: MailAccount.ID
    @State private var folders: [MailFolder] = []
    @State private var failure: String?

    var body: some View {
        if let account = model.accounts.first(where: { $0.id == id }) {
            Page(.to("Settings")) {
                ScreenTitle(verbatim: account.address).lineLimit(1).minimumScaleFactor(0.5)
                Block("Collect companies") {
                    ListCard {
                        MenuRow(title: Text("Watched folder"), value: account.watchedFolder.map(MailFolder.plainName) ?? String(localized: "Off")) {
                            Button("Off") { Task { await model.watch(nil, of: account) } }
                            ForEach(account.folderNames(among: folders), id: \.self) { folder in Button(folder) { Task { await model.watch(folder, of: account) } } }
                        }
                        if account.watchedFolder == nil {
                            Button("Create a folder for it") { navigator.open(.watchedFolder(account.id)) }.buttonStyle(.underlined).padding(.vertical, 4)
                        }
                    }
                    if let failure { Note(Text(verbatim: failure)) }
                    Note("Move a company’s mail there to add it to your queue.")
                }
                Block("Tidy up") {
                    ListCard {
                        Toggle(isOn: Binding { account.filingFolder != nil } set: { isOn in
                            Task { await model.file(into: isOn ? MailAccount.usualFilingFolder : nil, of: account) }
                        }) {
                            Row(Text("Move request mail out of the inbox"), Text("Into a folder called “\(MailAccount.usualFilingFolder)”"))
                        }
                        .toggleStyle(RowToggleStyle())
                    }
                    Note("When this is off, the app only adds what it sends to your Sent folder. It never deletes mail.")
                }
                ListCard {
                    Button { Task { await model.check() } } label: { Row(Text("Check now"), account.checked) }.buttonStyle(.row).disabled(model.isChecking)
                    Button { navigator.open(.signIn(provider: nil, account: account.id)) } label: {
                        Row(Text("Password, servers and ports"), Text("When your provider changed something, or doesn’t take the password any more"), opens: true)
                    }
                    .buttonStyle(.row)
                }
                Button("Disconnect this mailbox") { navigator.question = .disconnect(account.id) }.buttonStyle(.text)
            }
            .task {
                guard !model.isDemo else { return }
                do { folders = try await model.folders(of: account) } catch { failure = ErrorText.describe(error) }
            }
        } else {
            Page(.to("Settings")) { QuestionCard(question: Text("This mailbox is disconnected"), needsYou: false) { EmptyView() } }
        }
    }
}
#endif

extension MailAccount {
    /// Where request mail goes when the person wants it out of the inbox.
    static let usualFilingFolder = "Privacy requests"

    var checked: Text { lastCheckedAt.map { Text("Checked \($0.sinceNow)") } ?? Text("Not checked yet") }

    /// The folders to watch. The one in use stays a choice even when the list couldn't be loaded.
    func folderNames(among folders: [MailFolder]) -> [String] {
        let names = folders.filter { $0.role == nil && !$0.isInbox }.map(\.name)
        return names + (watchedFolder.map { names.contains($0) ? [] : [$0] } ?? [])
    }
}
