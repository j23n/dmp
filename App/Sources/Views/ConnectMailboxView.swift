import Engine
import Mail
import Model
import SwiftUI

struct ConnectMailboxView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var address = ""
    @State private var password = ""
    @State private var incomingHost = ""
    @State private var outgoingHost = ""
    @State private var outgoingPort = 465
    @State private var isConnecting = false
    @State private var failure: String?

    private var provider: MailProvider? { MailProvider.of(address) }
    private var needsServers: Bool { provider == nil && EmailAddress.isValid(address) }
    private var canConnect: Bool {
        !name.isEmpty && EmailAddress.isValid(address) && !password.isEmpty && provider?.password != .unsupported
            && (!needsServers || (!incomingHost.isEmpty && !outgoingHost.isEmpty))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Your full name", text: $name).textContentType(.name)
                } footer: {
                    Text("Companies need it to find your data. It goes into every request.")
                }
                Section {
                    TextField("Mail address", text: $address)
                        .textContentType(.emailAddress)
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        #endif
                    SecureField(usesAppPassword ? "App password" : "Password", text: $password)
                } footer: {
                    hint
                }
                if needsServers {
                    Section("Servers") {
                        TextField("IMAP server", text: $incomingHost, prompt: Text(verbatim: "imap.example.org"))
                        TextField("SMTP server", text: $outgoingHost, prompt: Text(verbatim: "smtp.example.org"))
                        Picker("SMTP encryption", selection: $outgoingPort) {
                            Text("TLS, port 465").tag(465)
                            Text("STARTTLS, port 587").tag(587)
                        }
                    }
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    #endif
                }
                if let failure {
                    Section { Label(failure, systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
                }
            }
            .formStyle(.grouped)
            .disabled(isConnecting)
            .navigationTitle("Connect a mailbox")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if isConnecting { ProgressView() } else { Button("Connect") { connect() }.disabled(!canConnect) }
                }
            }
        }
        .onAppear { name = model.settings.fullName }
        #if os(macOS)
        .frame(width: 480, height: 460)
        #endif
    }

    private var usesAppPassword: Bool {
        if case .appPassword = provider?.password { true } else { false }
    }

    @ViewBuilder private var hint: some View {
        if let provider {
            switch provider.password {
            case .appPassword(let url):
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(provider.name) wants a password made for this app, not your normal one. You create it in your account's security settings.")
                    if let url { Link("Create an app password", destination: url) }
                }
            case .unsupported:
                Text("\(provider.name) only allows its own sign-in page, which the app doesn't support yet.")
            case .account:
                if provider.needsIMAPSwitch {
                    Text("Switch on IMAP in \(provider.name)'s mail settings first. With two-factor sign-in you also need an app password.")
                } else {
                    Text("The password stays in this device's keychain.")
                }
            }
        } else {
            Text("The password stays in this device's keychain.")
        }
    }

    private func connect() {
        failure = nil
        isConnecting = true
        let account = provider?.account(for: address) ?? MailAccount(
            address: address,
            incoming: .init(host: incomingHost, port: 993, security: .tls, username: address),
            outgoing: .init(host: outgoingHost, port: outgoingPort, security: outgoingPort == 587 ? .startTLS : .tls, username: address),
            savesSentMail: false
        )
        Task {
            defer { isConnecting = false }
            do {
                var settings = model.settings
                settings.fullName = name
                await model.save(settings)
                // App passwords are shown in groups, and people copy the spaces too.
                try await model.connect(account, password: usesAppPassword ? password.filter { !$0.isWhitespace } : password)
                dismiss()
            } catch {
                failure = ErrorText.describe(error)
            }
        }
    }
}
