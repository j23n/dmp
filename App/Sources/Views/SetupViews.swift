import Directory
import Engine
import Mail
import Model
import SwiftUI

/// Where the person's mail is.
struct ProviderView: View {
    @Environment(Navigator.self) private var navigator

    private var supported: [MailProvider] { MailProvider.all.filter { $0.password != .unsupported } }

    var body: some View {
        Page(.back) {
            ScreenTitle("Where is your mail?")
            Prose("Pick the mailbox your old accounts write to. You can add more later.", isQuiet: true)
            RuledList {
                ForEach(supported) { provider in
                    choice(provider.name, detail(of: provider)) { navigator.open(.signIn(provider: provider.id, account: nil)) }
                }
                choice(String(localized: "Another provider"), Text("You need its IMAP and SMTP servers")) {
                    navigator.open(.signIn(provider: nil, account: nil))
                }
            }
            RuledList {
                NameRow(name: "Outlook.com", detail: Text("Not supported yet. It needs Microsoft’s own sign-in."))
            }
        }
    }

    private func choice(_ name: String, _ detail: Text, action: @escaping () -> Void) -> some View {
        Button(action: action) { NameRow(name: name, detail: detail, opens: true) }.buttonStyle(.row)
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
    let providerID: String?
    /// The mailbox to sign in to again.
    let accountID: MailAccount.ID?
    @State private var address = ""
    @State private var password = ""
    @State private var incomingHost = ""
    @State private var outgoingHost = ""
    @State private var outgoingPort = 465
    @State private var isConnecting = false
    @State private var failure: String?
    @State private var wasRefused = false

    /// An address of a known provider needs no servers, even when the person chose "Another provider".
    private var provider: MailProvider? { MailProvider.all.first { $0.id == providerID } ?? MailProvider.of(address) }
    private var known: MailAccount? { model.accounts.first { $0.id == accountID } }
    private var usesAppPassword: Bool { if case .appPassword = provider?.password { true } else { false } }
    private var passwordPage: URL? { if case .appPassword(let url) = provider?.password { url } else { nil } }
    private var needsServers: Bool { provider == nil && known == nil }
    private var isComplete: Bool {
        EmailAddress.isValid(address) && !password.isEmpty && provider?.password != .unsupported
            && (!needsServers || (!incomingHost.isEmpty && !outgoingHost.isEmpty))
    }

    var body: some View {
        Page(.back) {
            if let provider { ScreenTitle("Connect \(provider.name)") } else { ScreenTitle("Connect your mailbox") }
            if let failure { problem(failure) } else { steps }
            fields
            if failure == nil { promise }
        } footer: {
            if isConnecting {
                Busy(text: "Signing in")
            } else {
                Button(failure == nil ? "Connect" : "Try again") { connect() }.buttonStyle(.main).disabled(!isComplete)
            }
        }
        .disabled(isConnecting)
        .onAppear { if let known { address = known.address } }
    }

    // MARK: What to do first

    @ViewBuilder private var steps: some View {
        if let provider {
            VStack(alignment: .leading, spacing: 14) {
                Rule()
                if usesAppPassword {
                    Prose("\(provider.name) asks for a password made just for this app. Your normal one won’t work.")
                    if let passwordPage {
                        step(1, Text("Open your account at \(provider.name) and create an app password."))
                        Link(destination: passwordPage) { Text("Open \(provider.name)’s page") }.buttonStyle(.second)
                        step(2, Text("Copy the password and paste it below."))
                    } else {
                        Prose("You create it in the security settings of your account.")
                    }
                } else if provider.needsIMAPSwitch {
                    Prose("Switch on IMAP in the mail settings on \(provider.name)’s website first. With two-step sign-in you also need an app password.")
                } else {
                    Prose("Use the password you read your mail with.")
                }
            }
        }
    }

    private func step(_ number: Int, _ text: Text) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(verbatim: "\(number)").type(.chip).foregroundStyle(.paper).frame(width: 26, height: 26).background(.ink)
            text.type(.body).padding(.top, 2)
        }
    }

    private func problem(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Rule()
            Text(marked: wasRefused ? String(localized: "\(provider?.name ?? address) said no") : String(localized: "That didn’t work")).type(.display(30))
            if wasRefused {
                Prose("The address or the password is wrong. The usual reasons:")
                if usesAppPassword {
                    Prose("You pasted your normal password. It never works here.")
                    Prose("Two-step sign-in is off. Most providers only offer app passwords when it’s on.")
                } else {
                    Prose("IMAP is switched off in your account’s mail settings.")
                    Prose("Two-step sign-in is on. Then you need an app password.")
                }
                if let passwordPage { Link(destination: passwordPage) { Text("Make a new app password") }.buttonStyle(.second) }
            } else {
                Prose(Text(verbatim: text))
            }
        }
    }

    // MARK: The form

    private var fields: some View {
        RuledList {
            FieldBox(label: "Mail address") {
                TextField(text: $address, prompt: Text(verbatim: "alex@example.org")) { EmptyView() }
                    .textContentType(.emailAddress).typedExactly(isAddress: true).disabled(known != nil)
            }
            FieldBox(label: usesAppPassword ? "App password" : "Password") {
                SecureField(text: $password) { EmptyView() }.onSubmit { if isComplete { connect() } }
            }
            if needsServers {
                FieldBox(label: "IMAP server") {
                    TextField(text: $incomingHost, prompt: Text(verbatim: "imap.example.org")) { EmptyView() }.typedExactly()
                }
                FieldBox(label: "SMTP server") {
                    TextField(text: $outgoingHost, prompt: Text(verbatim: "smtp.example.org")) { EmptyView() }.typedExactly()
                }
                MenuRow(title: Text("SMTP encryption"), value: outgoingPort == 465 ? String(localized: "TLS, port 465") : String(localized: "STARTTLS, port 587")) {
                    Button("TLS, port 465") { outgoingPort = 465 }
                    Button("STARTTLS, port 587") { outgoingPort = 587 }
                }
            }
        }
    }

    private var promise: some View {
        Block("What the app does with access") {
            VStack(alignment: .leading, spacing: 12) {
                Rule()
                point("checkmark", "Sends the mails you approve")
                point("checkmark", "Looks for replies to them, in spam and trash too")
                point("checkmark", "Reads the one folder you choose")
                point("xmark", "Reads nothing else, and never deletes mail")
                Note("A mail provider can only grant access to the whole mailbox. These limits are the app’s own rules. The password stays in this device’s keychain.")
            }
        }
    }

    private func point(_ symbol: String, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: symbol).font(.system(size: 14, weight: .heavy)).frame(width: 20).accessibilityHidden(true)
            Text(text).type(.detail)
        }
    }

    private func connect() {
        isConnecting = true
        let account = known ?? provider?.account(for: address) ?? MailAccount(
            address: address,
            incoming: .init(host: incomingHost, port: 993, security: .tls, username: address),
            outgoing: .init(host: outgoingHost, port: outgoingPort, security: outgoingPort == 587 ? .startTLS : .tls, username: address),
            savesSentMail: false
        )
        Task {
            defer { isConnecting = false }
            do {
                // App passwords are shown in groups, and people copy the spaces too.
                try await model.connect(account, password: usesAppPassword ? password.filter { !$0.isWhitespace } : password)
                if known != nil, !navigator.isSettingUp {
                    navigator.path = []
                    await model.check()
                } else if navigator.isSettingUp {
                    navigator.open(.yourDetails)
                } else {
                    navigator.path = [.mailbox(account.id)]
                }
            } catch {
                if case MailError.signInRefused = error { wasRefused = true } else { wasRefused = false }
                failure = ErrorText.describe(error)
            }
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
        Page(navigator.isSettingUp ? nil : .to("Settings")) {
            VStack(alignment: .leading, spacing: 12) {
                if navigator.isSettingUp, let account = model.accounts.first {
                    Label { Text("\(account.address) is connected").type(.rowTitle) } icon: { Image(systemName: "checkmark").font(.system(size: 14, weight: .heavy)) }
                }
                ScreenTitle("How do companies know you?")
            }
            Prose("Your name goes into every request. The address can be different each time.", isQuiet: true)
            RuledList {
                FieldBox(label: "Full name") { TextField(text: $name) { EmptyView() }.textContentType(.name) }
            }
            VStack(alignment: .leading, spacing: 8) {
                RuledList {
                    FieldBox(label: "Default address") {
                        TextField(text: $address, prompt: Text(verbatim: model.accounts.first?.address ?? "")) { EmptyView() }
                            .textContentType(.emailAddress).typedExactly(isAddress: true)
                    }
                }
                Note("Used when a mail or login doesn’t name another one. Do you use aliases? You don’t have to list them. Each request takes the address from the mail you filed or the login you imported.")
            }
            VStack(alignment: .leading, spacing: 8) {
                RuledList {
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
            if navigator.isSettingUp { navigator.open(.watchedFolder) } else { navigator.back() }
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
    @State private var name = String(localized: "Remove me")
    @State private var isWorking = false
    @State private var failure: String?

    private var folder: String { name.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        Page(.back) {
            ScreenTitle("Collect companies while you read mail")
            Prose("The app can add a folder called “\(folder)” to your mailbox. Move any company’s mail into it, in any mail program, and that company shows up in your queue.", isQuiet: true)
            VStack(alignment: .leading, spacing: 16) {
                Rule()
                VStack(alignment: .leading, spacing: 0) {
                    example("tray", Text("Inbox"))
                    example("folder", Text("Sent"))
                    example("folder", Text(verbatim: folder), isChosen: true)
                    example("folder", Text("Archive"))
                }
                .accessibilityHidden(true)
                RuledList {
                    FieldBox(label: "Folder name") { TextField(text: $name) { EmptyView() } }
                }
                Note("In Gmail this is a label. Moving mail there sends nothing: you decide in the app first.")
                if let failure { Text(marked: failure).type(.body) }
            }
        } footer: {
            if isWorking {
                Busy(text: "Creating the folder")
            } else {
                Button("Create the folder") { create() }.buttonStyle(.main).disabled(folder.isEmpty)
                Button("Not now") { goOn() }.buttonStyle(.underlined)
            }
        }
    }

    private func example(_ symbol: String, _ title: Text, isChosen: Bool = false) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 15, weight: .bold)).frame(width: 22)
            title.type(TypeStyle(size: 17, weight: isChosen ? 800 : 500))
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
        .foregroundStyle(isChosen ? Color.paper : Color.ink)
        .background(isChosen ? Color.ink : Color.clear)
    }

    private func create() {
        guard let account = model.accounts.last else { return goOn() }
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

    private func goOn() {
        if navigator.isSettingUp { navigator.open(.addCompanies) } else { navigator.back() }
    }
}
