#if os(macOS)
import Engine
import Mail
import Model
import SwiftUI

/// A mailbox with everything the app needs to sign in, on one form.
struct ConnectForm: View {
    @Environment(AppModel.self) private var model
    @State private var form: SignInForm
    /// Leaves the form, or nil where it can't be left.
    var close: (() -> Void)?
    var done: (MailAccount) -> Void

    init(account: MailAccount?, close: (() -> Void)?, done: @escaping (MailAccount) -> Void) {
        _form = State(initialValue: SignInForm(providerID: nil, known: account))
        self.close = close
        self.done = done
    }

    private var supported: [MailProvider] { MailProvider.all.filter { $0.password != .unsupported } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if form.known == nil {
                FormRow("Provider") {
                    MenuField(label: "Provider", value: form.provider?.name ?? String(localized: "Another provider")) {
                        ForEach(supported) { provider in Button(provider.name) { form.providerID = provider.id } }
                        Button("Another provider") { form.providerID = nil }
                    }
                    .frame(width: 220)
                }
            }
            FormRow("Mail address") {
                TextField(text: $form.address, prompt: Text(verbatim: "alex@example.org")) { Text("Mail address") }
                    .labelsHidden().typedExactly(isAddress: true).disabled(form.known != nil).boxed().frame(width: 280)
            }
            FormRow(form.usesAppPassword ? "App password" : "Password", note: Text("Stays in the keychain on this Mac.")) {
                SecureField(text: $form.password) { Text("Password") }.labelsHidden().onSubmit { if form.isComplete { connect() } }.boxed().frame(width: 280)
            }
            hint
            if form.showsServers {
                FormRow("User name", note: Text("Only if it isn’t the mail address.")) {
                    TextField(text: $form.userName, prompt: Text(verbatim: form.address)) { Text("User name") }
                        .labelsHidden().typedExactly().boxed().frame(width: 280)
                }
                FormRow("Receiving mail (IMAP)", note: Text("Server, port and encryption. Any port works.")) { ServerRow(example: "imap.example.org", draft: $form.incoming) }
                FormRow("Sending mail (SMTP)") { ServerRow(example: "smtp.example.org", draft: $form.outgoing) }
            } else {
                FormRow { Button("Change servers and ports") { form.changeServers() }.buttonStyle(.underlined) }
            }
            HStack(spacing: 8) {
                Spacer()
                if form.isConnecting { Busy(text: "Signing in").padding(.trailing, 6) }
                if let close { Button("Cancel", action: close).buttonStyle(.second) }
                Button("Connect") { connect() }.buttonStyle(.main).disabled(!form.isComplete)
            }
            .padding(.top, 6)
        }
        .disabled(form.isConnecting)
    }

    @ViewBuilder private var hint: some View {
        if form.failure != nil {
            FormRow {
                VStack(alignment: .leading, spacing: 6) {
                    SignInProblem(form: form)
                    passwordPage
                }
                .type(.value)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.attention, in: .rect(cornerRadius: 10))
            }
        } else if form.provider != nil {
            FormRow {
                VStack(alignment: .leading, spacing: 2) {
                    SignInHint(form: form)
                    passwordPage
                }
            }
        }
    }

    @ViewBuilder private var passwordPage: some View {
        if let page = form.passwordPage, let provider = form.provider {
            Link(destination: page) { Text("Open \(provider.name)’s page") }.buttonStyle(.underlined)
        }
    }

    private func connect() {
        Task { if let account = await form.connect(model) { done(account) } }
    }
}

private struct ServerRow: View {
    let example: String
    @Binding var draft: ServerDraft

    var body: some View {
        TextField(text: $draft.host, prompt: Text(verbatim: example)) { Text("Server") }.labelsHidden().typedExactly().boxed()
        TextField(text: $draft.port) { Text("Port") }.labelsHidden().boxed().frame(width: 64)
        MenuField(label: "Encryption", value: draft.security.title) {
            ForEach([MailAccount.Security.tls, .startTLS], id: \.self) { security in Button(security.title) { draft.security = security } }
        }
        .frame(width: 116)
    }
}

/// The form in the window itself, while the app is being set up.
struct ConnectPage: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator

    var body: some View {
        Page(.back) {
            ScreenTitle("Connect your mailbox")
            Prose("Pick the mailbox your old accounts write to. You can add more later.", isQuiet: true)
            Card {
                ConnectForm(account: nil, close: nil) { _ in
                    if navigator.isSettingUp {
                        navigator.open(.yourDetails)
                    } else {
                        navigator.path = []
                    }
                }
            }
            Block("What the app does with access") {
                Card(spacing: 10) { AccessRules() }
                Note("A mail provider can only grant access to the whole mailbox. These limits are the app’s own rules.")
            }
        }
    }
}
#endif
