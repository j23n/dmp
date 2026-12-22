import Directory
#if FEEDBACK
import FeedbackKit
#endif
import Mail
import Model
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator

    var body: some View {
        Page {
            Text("Settings").type(.display(56)).accessibilityAddTraits(.isHeader)
            Block("Mailboxes") {
                RuledList {
                    ForEach(model.accounts) { account in
                        Button { navigator.open(.mailbox(account.id)) } label: { Row(Text(verbatim: account.address), Self.checked(account), opens: true) }
                            .buttonStyle(.row)
                    }
                    Button { navigator.open(.provider) } label: {
                        Label { model.accounts.isEmpty ? Text("Connect a mailbox") : Text("Connect another mailbox") } icon: { Image(systemName: "plus") }
                    }
                    .buttonStyle(.underlined)
                    .padding(.vertical, 4)
                }
            }
            Block("You") {
                RuledList {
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
                RuledList {
                    Toggle(isOn: Binding { model.settings.labelsRepliesOnDevice && OnDeviceLabeler.isAvailable } set: { isOn in change { $0.labelsRepliesOnDevice = isOn } }) {
                        Row(Text("Sort replies"), OnDeviceLabeler.isAvailable
                            ? Text("Uses Apple’s model on this device. It never writes or sends.")
                            : Text("Needs Apple Intelligence, which isn’t available here. You sort them yourself."))
                    }
                    .toggleStyle(SquareToggleStyle())
                    .disabled(!OnDeviceLabeler.isAvailable)
                    Toggle(isOn: Binding { model.settings.sendsNotifications } set: { isOn in Task { await model.setNotifications(isOn) } }) {
                        Row(Text("Notifications"), Text("Replies and deadlines"))
                    }
                    .toggleStyle(SquareToggleStyle())
                }
            }
            Block("Your data") {
                RuledList {
                    ShareLink(item: AppModel.libraryFolder) { Row(Text("Export everything"), Text("All cases and mails in one folder")) }.buttonStyle(.row)
                }
                Note("Cases are only on this device, so an export is also your backup. It holds no passwords.")
            }
            #if FEEDBACK
            FeedbackSettingsSection(center: Feedback.center).type(.body)
            #endif
            VStack(alignment: .leading, spacing: 8) {
                Note("This app helps you use your rights. It doesn’t give legal advice.")
                if let source = URL(string: "https://www.datarequests.org/open-source") {
                    Link(destination: source) { Text("Company data from datarequests.org (CC0)").type(.note).underline() }.foregroundStyle(.quiet)
                }
            }
        }
    }

    static func checked(_ account: MailAccount) -> Text {
        account.lastCheckedAt.map { Text("Checked \($0.sinceNow)") } ?? Text("Not checked yet")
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

    private static let filingFolder = "Privacy requests"

    var body: some View {
        if let account = model.accounts.first(where: { $0.id == id }) {
            Page(.to("Settings")) {
                Text(verbatim: account.address).type(.display(30)).lineLimit(1).minimumScaleFactor(0.5).accessibilityAddTraits(.isHeader)
                Block("Collect companies") {
                    RuledList {
                        MenuRow(title: Text("Watched folder"), value: account.watchedFolder.map(MailFolder.plainName) ?? String(localized: "Off")) {
                            Button("Off") { Task { await model.watch(nil, of: account) } }
                            ForEach(choices(account), id: \.self) { folder in Button(folder) { Task { await model.watch(folder, of: account) } } }
                        }
                        if account.watchedFolder == nil {
                            Button("Create a folder for it") { navigator.open(.watchedFolder(account.id)) }.buttonStyle(.underlined).padding(.vertical, 4)
                        }
                    }
                    if let failure { Text(marked: failure).type(.note).fixedSize(horizontal: false, vertical: true) }
                    Note("Move any company’s mail there, and it shows up in your queue.")
                }
                Block("Tidy up") {
                    RuledList {
                        Toggle(isOn: Binding { account.filingFolder != nil } set: { isOn in
                            Task { await model.file(into: isOn ? Self.filingFolder : nil, of: account) }
                        }) {
                            Row(Text("Move request mail out of the inbox"), Text("Into a folder called “\(Self.filingFolder)”"))
                        }
                        .toggleStyle(SquareToggleStyle())
                    }
                    Note("Off: the app only adds what it sends to your Sent folder and touches nothing else. On: replies move once the app has its copy. Either way it never deletes mail.")
                }
                RuledList {
                    Button { Task { await model.check() } } label: { Row(Text("Check now"), SettingsView.checked(account)) }.buttonStyle(.row).disabled(model.isChecking)
                    Button { navigator.open(.signIn(provider: nil, account: account.id)) } label: {
                        Row(Text("Password, servers and ports"), Text("When your provider changed something, or doesn’t take the password any more"), opens: true)
                    }
                    .buttonStyle(.row)
                }
                Button("Disconnect this mailbox") { navigator.question = .disconnect(account.id) }.buttonStyle(.underlined)
            }
            .task {
                guard !model.isDemo else { return }
                do { folders = try await model.folders(of: account) } catch { failure = ErrorText.describe(error) }
            }
        } else {
            Page(.to("Settings")) { Headline("This mailbox is disconnected.") }
        }
    }

    /// The folder in use stays a choice even when the list couldn't be loaded.
    private func choices(_ account: MailAccount) -> [String] {
        let names = folders.filter { $0.role == nil && !$0.isInbox }.map(\.name)
        return names + (account.watchedFolder.map { names.contains($0) ? [] : [$0] } ?? [])
    }
}
