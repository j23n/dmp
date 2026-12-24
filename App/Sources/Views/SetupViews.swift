import Directory
import Engine
import Mail
import Model
import SwiftUI

/// Address, password and servers of a mailbox while the person types them.
@MainActor
@Observable
final class SignInForm {
    /// The provider the person chose, or nil for another one.
    var providerID: String?
    /// The mailbox to sign in to again.
    let known: MailAccount?
    var address: String
    var password = ""
    /// What the servers know the person by. Empty when that's the mail address.
    var userName = ""
    var incoming = ServerDraft(service: .imap)
    var outgoing = ServerDraft(service: .smtp)
    /// Whether the person sets the servers of a mailbox whose servers the app knows.
    private(set) var changesServers = false
    private(set) var isConnecting = false
    private(set) var failure: String?
    private(set) var wasRefused = false

    init(providerID: String?, known: MailAccount?) {
        self.providerID = providerID
        self.known = known
        address = known?.address ?? ""
    }

    /// An address of a known provider needs no servers, even when the person chose another one.
    var provider: MailProvider? { MailProvider.all.first { $0.id == providerID } ?? MailProvider.of(address) }
    var usesAppPassword: Bool { if case .appPassword = provider?.password { true } else { false } }
    /// Where the provider makes app passwords.
    var passwordPage: URL? { if case .appPassword(let url) = provider?.password { url } else { nil } }
    var showsServers: Bool { changesServers || (provider == nil && known == nil) }
    var isComplete: Bool {
        EmailAddress.isValid(address) && !password.isEmpty && provider?.password != .unsupported
            && (!showsServers || (incoming.isComplete && outgoing.isComplete))
    }

    /// Shows the servers, starting with the ones the app would use.
    func changeServers() {
        if let account = known ?? provider?.account(for: address) {
            incoming.fill(from: account.incoming)
            outgoing.fill(from: account.outgoing)
            userName = account.incoming.username == address ? "" : account.incoming.username
        }
        changesServers = true
    }

    /// The mailbox as the person described it.
    var account: MailAccount {
        let typedName = userName.trimmingCharacters(in: .whitespacesAndNewlines), name = typedName.isEmpty ? address : typedName
        let typed = MailAccount(address: address, incoming: incoming.server(username: name), outgoing: outgoing.server(username: name), savesSentMail: false)
        guard var account = known ?? provider?.account(for: address) else { return typed }
        guard showsServers else { return account }
        if (account.incoming.host, account.incoming.username) != (typed.incoming.host, typed.incoming.username) {
            // Another mailbox counts its mails differently.
            account.replyCursors = [:]
            account.watchedCursor = nil
        }
        account.incoming = typed.incoming
        account.outgoing = typed.outgoing
        return account
    }

    /// Signs in, and saves the mailbox when that worked.
    func connect(_ model: AppModel) async -> MailAccount? {
        isConnecting = true
        defer { isConnecting = false }
        let account = account
        do {
            // App passwords are shown in groups, and people copy the spaces too.
            try await model.connect(account, password: usesAppPassword ? password.filter { !$0.isWhitespace } : password)
            return account
        } catch {
            if case MailError.signInRefused = error { wasRefused = true } else { wasRefused = false }
            failure = ErrorText.describe(error)
            return nil
        }
    }
}

/// A mail server while the person types it.
struct ServerDraft {
    let service: MailService
    var host = ""
    var port: String
    var security = MailAccount.Security.tls {
        didSet {
            // Only the usual port follows the encryption. One the person typed stays.
            if port.isEmpty || port == standardPort(oldValue) { port = standardPort(security) }
        }
    }

    init(service: MailService) {
        self.service = service
        port = String(service.standardPort(startTLS: false))
    }

    private var name: String { host.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var number: Int? { Int(port.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { (1...65535).contains($0) ? $0 : nil } }
    var isComplete: Bool { !name.isEmpty && number != nil }

    private func standardPort(_ security: MailAccount.Security) -> String { String(service.standardPort(startTLS: security == .startTLS)) }

    mutating func fill(from server: MailAccount.Server) {
        host = server.host
        security = server.security
        port = String(server.port)
    }

    func server(username: String) -> MailAccount.Server {
        .init(host: name, port: number ?? 0, security: security, username: username)
    }
}

#if os(iOS)
/// Where the person's mail is.
struct ProviderView: View {
    @Environment(Navigator.self) private var navigator

    private var supported: [MailProvider] { MailProvider.all.filter { $0.password != .unsupported } }

    var body: some View {
        Page(.back) {
            ScreenTitle("Where is your mail?")
            Prose("Pick the mailbox your old accounts write to. You can add more later.", isQuiet: true)
            ListCard {
                ForEach(supported) { provider in
                    choice(provider.name, detail(of: provider)) { navigator.open(.signIn(provider: provider.id, account: nil)) }
                }
                choice(String(localized: "Another provider"), Text("You need its IMAP and SMTP servers")) {
                    navigator.open(.signIn(provider: nil, account: nil))
                }
            }
            ListCard { Row(name: "Outlook.com", Text("Not supported yet. It needs Microsoft’s own sign-in.")) }
        }
    }

    private func choice(_ name: String, _ detail: Text, action: @escaping () -> Void) -> some View {
        Button(action: action) { Row(name: name, detail, opens: true) }.buttonStyle(.row)
    }

    private func detail(of provider: MailProvider) -> Text {
        if case .appPassword = provider.password { return Text("With an app password") }
        return provider.needsIMAPSwitch ? Text("Switch on IMAP first") : Text("With your normal password")
    }
}

/// Address and password of one mailbox, with what the app does with them.
struct SignInView: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    @State private var form: SignInForm

    init(providerID: String?, account: MailAccount?) { _form = State(initialValue: SignInForm(providerID: providerID, known: account)) }

    var body: some View {
        Page(.back) {
            if let provider = form.provider { ScreenTitle("Connect \(provider.name)") } else { ScreenTitle("Connect your mailbox") }
            if form.provider == nil, form.known == nil, form.failure == nil {
                Prose("You find the servers in your provider’s help pages, often under “Set up a mail program”.", isQuiet: true)
            }
            if form.failure != nil { problem } else { steps }
            fields
            if form.failure == nil { promise }
        } footer: {
            if form.isConnecting {
                Busy(text: "Signing in")
            } else {
                Button(form.failure == nil ? "Connect" : "Try again") { connect() }.buttonStyle(.main).disabled(!form.isComplete)
            }
        }
        .disabled(form.isConnecting)
    }

    // MARK: What to do first

    @ViewBuilder private var steps: some View {
        if let provider = form.provider {
            Card(spacing: 12) {
                if let page = form.passwordPage {
                    Prose("\(provider.name) asks for a password made just for this app. Your normal one won’t work.")
                    step(1, Text("Open your account at \(provider.name) and create an app password."))
                    Link(destination: page) { Text("Open \(provider.name)’s page") }.buttonStyle(.second)
                    step(2, Text("Copy the password and paste it below."))
                } else {
                    SignInHint(form: form)
                }
            }
        }
    }

    private func step(_ number: Int, _ text: Text) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(verbatim: "\(number)").type(.chip).foregroundStyle(.paper).frame(width: 26, height: 26).background(.ink, in: .circle)
            text.type(.detail).fixedSize(horizontal: false, vertical: true).padding(.top, 3)
        }
    }

    private var problem: some View {
        QuestionCard(question: form.wasRefused ? Text("\(form.provider?.name ?? form.address) refused the sign-in") : Text("That didn’t work")) {
            SignInProblem(form: form)
            if form.wasRefused, let page = form.passwordPage { Link(destination: page) { Text("Make a new app password") }.buttonStyle(.second) }
        }
    }

    // MARK: The form

    @ViewBuilder private var fields: some View {
        ListCard {
            FieldBox(label: "Mail address") {
                TextField(text: $form.address, prompt: Text(verbatim: "alex@example.org")) { EmptyView() }
                    .textContentType(.emailAddress).typedExactly(isAddress: true).disabled(form.known != nil)
            }
            FieldBox(label: form.usesAppPassword ? "App password" : "Password") {
                SecureField(text: $form.password) { EmptyView() }.onSubmit { if form.isComplete { connect() } }
            }
            if form.showsServers {
                FieldBox(label: "User name, if it isn’t the address") {
                    TextField(text: $form.userName, prompt: Text(verbatim: form.address)) { EmptyView() }.textContentType(.username).typedExactly()
                }
            }
            if !form.showsServers { Button("Change servers and ports") { form.changeServers() }.buttonStyle(.underlined).padding(.vertical, 4) }
        }
        if form.showsServers {
            Block("Receiving mail") {
                ListCard { ServerFields(host: "IMAP server", port: "IMAP port", encryption: "IMAP encryption", example: "imap.example.org", draft: $form.incoming) }
            }
            Block("Sending mail") {
                ListCard { ServerFields(host: "SMTP server", port: "SMTP port", encryption: "SMTP encryption", example: "smtp.example.org", draft: $form.outgoing) }
                Note("Any port works. The app never signs in without encryption.")
            }
        }
    }

    private var promise: some View {
        Block("What the app does with access") {
            Card(spacing: 10) {
                AccessRules()
            }
            Note("A mail provider can only grant access to the whole mailbox. These limits are the app’s own rules. The password stays in this device’s keychain.")
        }
    }

    private func connect() {
        Task {
            guard let account = await form.connect(model) else { return }
            if navigator.isSettingUp {
                navigator.open(.yourDetails)
            } else if form.known != nil {
                navigator.path = []
                await model.check()
            } else {
                navigator.path = [.mailbox(account.id)]
            }
        }
    }
}

/// The name, the port and the encryption of a mail server.
private struct ServerFields: View {
    let host: LocalizedStringKey
    let port: LocalizedStringKey
    let encryption: LocalizedStringKey
    let example: String
    @Binding var draft: ServerDraft

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                FieldBox(label: host) { TextField(text: $draft.host, prompt: Text(verbatim: example)) { EmptyView() }.typedExactly() }
                FieldBox(label: port) {
                    TextField(text: $draft.port) { EmptyView() }
                        #if os(iOS)
                        .keyboardType(.numberPad)
                        #endif
                }
                .frame(width: 104)
            }
            MenuRow(title: Text(encryption), value: draft.security.title) {
                ForEach([MailAccount.Security.tls, .startTLS], id: \.self) { security in
                    Button(security.title) { draft.security = security }
                }
            }
        }
    }

}

#endif

extension MailAccount.Security {
    var title: String { self == .tls ? "SSL/TLS" : "STARTTLS" }
}

/// What a provider asks for before the sign-in works.
struct SignInHint: View {
    let form: SignInForm

    var body: some View {
        if let provider = form.provider {
            if form.usesAppPassword {
                Prose("\(provider.name) asks for a password made just for this app. Your normal one won’t work. You create it in the security settings of your account.")
            } else if provider.needsIMAPSwitch {
                Prose("Switch on IMAP in the mail settings on \(provider.name)’s website first. With two-step sign-in you also need an app password.")
            } else {
                Prose("Use the password you read your mail with.")
            }
        }
    }
}

/// What the app does in the mailbox, and what it leaves alone.
struct AccessRules: View {
    var body: some View {
        SymbolLine(symbol: "checkmark", text: Text("Sends the mails you approve"))
        SymbolLine(symbol: "checkmark", text: Text("Looks for replies to them, in spam and trash too"))
        SymbolLine(symbol: "checkmark", text: Text("Reads the one folder you choose"))
        SymbolLine(symbol: "xmark", text: Text("Reads nothing else, and never deletes mail"))
    }
}

/// Why the sign-in didn't work.
struct SignInProblem: View {
    let form: SignInForm

    var body: some View {
        if form.wasRefused {
            Prose("The address or the password is wrong. The usual reasons:")
            if form.usesAppPassword {
                Prose("You pasted your normal password.")
                Prose("Two-step sign-in is off. App passwords need it.")
            } else {
                Prose("IMAP is switched off in your account’s mail settings.")
                Prose("Two-step sign-in is on. It needs an app password.")
            }
        } else {
            Prose(Text(verbatim: form.failure ?? ""))
            if form.showsServers { Prose("Check the names of the servers, their ports and the encryption. Usual ports are 993 for IMAP, and 465 or 587 for SMTP.", isQuiet: true) }
        }
    }
}

/// The person's name and what fills in when a request names nothing else.
struct YourDetailsView: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    @State private var name = ""
    @State private var address = ""
    @State private var country = "de"
    @State private var language = LetterLanguage.english

    var body: some View {
        Page(navigator.isSettingUp ? nil : .back) {
            if navigator.isSettingUp, let account = model.accounts.first {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark").font(.system(size: 14, weight: .medium)).accessibilityHidden(true)
                    Text("\(account.address) is connected").type(.label)
                }
            }
            ScreenTitle("How do companies know you?")
            Prose("Your name goes into every request. The address can be different each time.", isQuiet: true)
            ListCard {
                FieldBox(label: "Full name") { TextField(text: $name) { EmptyView() }.textContentType(.name) }
            }
            VStack(alignment: .leading, spacing: 8) {
                ListCard {
                    FieldBox(label: "Default address") {
                        TextField(text: $address, prompt: Text(verbatim: model.accounts.first?.address ?? "")) { EmptyView() }
                            .textContentType(.emailAddress).typedExactly(isAddress: true)
                    }
                }
                Note("Used when a mail or login doesn’t name another one. You don’t need to list your aliases.")
            }
            VStack(alignment: .leading, spacing: 8) {
                ListCard {
                    CountryRow(code: country) { country = $0 }
                    LetterLanguageRow(language: language, detail: Text("You can change it for each company")) { language = $0 }
                }
                Note("The country decides which data protection authority can help you if a company doesn’t answer.")
            }
        } footer: {
            Button(navigator.isSettingUp ? "Continue" : "Save") { save() }.buttonStyle(.main)
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || !(address.isEmpty || EmailAddress.isValid(address)))
        }
        .onAppear {
            let settings = model.settings
            name = settings.fullName
            address = settings.defaultAddress ?? model.accounts.first?.address ?? ""
            country = settings.countryCode
            language = settings.letterLanguage
            if navigator.isSettingUp, settings.fullName.isEmpty { guessFromDevice() }
        }
    }

    private func guessFromDevice() {
        if let region = Locale.current.region?.identifier.lowercased(), Authority.countries.contains(region) { country = region }
        language = Locale.current.language.languageCode?.identifier == "de" ? .german : .english
    }

    private func save() {
        var settings = model.settings
        settings.fullName = name.trimmingCharacters(in: .whitespaces)
        settings.defaultAddress = address.isEmpty || address == model.accounts.first?.address ? nil : address
        if settings.countryCode != country { settings.authorityID = nil }
        settings.countryCode = country
        settings.letterLanguage = language
        Task {
            await model.save(settings)
            if navigator.isSettingUp { navigator.open(.watchedFolder(nil)) } else { navigator.back() }
        }
    }
}

struct CountryRow: View {
    var code: String
    var choose: (String) -> Void

    private static func name(_ code: String) -> String { Locale.current.localizedString(forRegionCode: code) ?? code }

    var body: some View {
        MenuRow(title: Text("Country"), value: Self.name(code)) {
            ForEach(Authority.countries.sorted { Self.name($0) < Self.name($1) }, id: \.self) { code in
                Button(Self.name(code)) { choose(code) }
            }
        }
    }
}

struct LetterLanguageRow: View {
    var language: LetterLanguage
    var detail: Text
    var choose: (LetterLanguage) -> Void

    var body: some View {
        MenuRow(title: Text("Usual language of letters"), detail: detail, value: language.title) {
            ForEach(LetterLanguage.allCases, id: \.self) { language in Button(language.title) { choose(language) } }
        }
    }
}

/// Offers to create the folder that puts companies into the queue.
struct WatchedFolderView: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    let accountID: MailAccount.ID?
    /// The folders the person has already.
    @State private var existing: [String] = []
    @State private var name = String(localized: "Remove me")
    @State private var isWorking = false
    @State private var failure: String?

    private var account: MailAccount? { model.accounts.first { $0.id == accountID } ?? model.accounts.last }
    private var folder: String { name.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        Page(.back) {
            ScreenTitle("Collect companies while you read mail")
            Prose("The app can add a folder called “\(folder)” to your mailbox. Move a company’s mail into it to add the company to your queue.", isQuiet: true)
            Card(spacing: 0) {
                example("tray", Text("Inbox"))
                example("folder", Text("Sent"))
                example("folder", Text(verbatim: folder), isChosen: true)
                example("folder", Text("Archive"))
            }
            .accessibilityHidden(true)
            ListCard { FieldBox(label: "Folder name") { TextField(text: $name) { EmptyView() } } }
            Note("In Gmail this is a label. Moving mail there doesn’t send anything.")
            if let failure { Card { Text(verbatim: failure).type(.label).fixedSize(horizontal: false, vertical: true) } }
            if !existing.isEmpty {
                ListCard {
                    MenuRow(title: Text("Or use a folder you have"), value: String(localized: "Choose")) {
                        ForEach(existing, id: \.self) { folder in Button(folder) { use(folder) } }
                    }
                }
            }
        } footer: {
            if isWorking {
                Busy(text: "Creating the folder")
            } else {
                Button("Create the folder") { create() }.buttonStyle(.main).disabled(folder.isEmpty)
                Button("Not now") { goOn() }.buttonStyle(.text)
            }
        }
        .task {
            guard let account, !model.isDemo else { return }
            existing = ((try? await model.folders(of: account)) ?? []).filter { $0.role == nil && !$0.isInbox }.map(\.name)
        }
    }

    private func example(_ symbol: String, _ title: Text, isChosen: Bool = false) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 15, weight: .medium)).frame(width: 22)
            title.type(isChosen ? .name : .value)
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
        .foregroundStyle(isChosen ? Color.paper : Color.ink)
        .background(isChosen ? Color.ink : Color.clear, in: .rect(cornerRadius: 10))
    }

    private func create() {
        guard let account else { return goOn() }
        isWorking = true
        failure = nil
        Task {
            defer { isWorking = false }
            do {
                try await model.watchNewFolder(folder, in: account)
                goOn()
            } catch {
                failure = ErrorText.describe(error)
            }
        }
    }

    private func use(_ folder: String) {
        guard let account else { return }
        Task {
            await model.watch(folder, of: account)
            goOn()
        }
    }

    private func goOn() {
        guard navigator.isSettingUp else { return navigator.back() }
        #if os(macOS)
        navigator.go(to: .queue, [.addCompanies])
        #else
        navigator.open(.addCompanies)
        #endif
    }
}
