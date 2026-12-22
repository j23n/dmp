import Directory
import Model
import SwiftUI

private enum PanelSize {
    #if os(macOS)
    static let width: CGFloat = 440, corner: CGFloat = 12, margin: CGFloat = 24
    #else
    static let width: CGFloat = 460, corner: CGFloat = 26, margin: CGFloat = 20
    #endif
}

/// What covers the screen until it's dealt with: from below on a phone, in the middle of a wide screen.
struct Panel<Content: View>: View {
    @Environment(\.isWide) private var isWide
    /// Wider than usual, for a form.
    var isForm = false
    /// Closes the panel, or nil when it can't be left.
    var close: (() -> Void)?
    @ViewBuilder let content: Content

    var body: some View {
        ZStack(alignment: isWide ? .center : .bottom) {
            Rectangle().fill(.ink).opacity(isWide ? 0.28 : 0.42).ignoresSafeArea().onTapGesture { close?() }.accessibilityHidden(true)
            ViewThatFits(in: .vertical) {
                panel
                ScrollView { panel }
            }
            .frame(maxWidth: isWide ? (isForm ? 620 : PanelSize.width) : .infinity)
            .background {
                UnevenRoundedRectangle(topLeadingRadius: PanelSize.corner, bottomLeadingRadius: isWide ? PanelSize.corner : 0, bottomTrailingRadius: isWide ? PanelSize.corner : 0, topTrailingRadius: PanelSize.corner)
                    .fill(.paper).shadow(color: .ink.opacity(isWide ? 0.28 : 0), radius: 25, y: 18).ignoresSafeArea(edges: isWide ? [] : .bottom)
            }
            .padding(isWide ? 20 : 0)
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { close?() }
        .background { if let close { Button("Cancel", action: close).keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) } }
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, PanelSize.margin)
            .padding(.vertical, 24)
    }
}

/// The buttons at the bottom of a panel, the most likely one first. The Mac has that one at the right.
struct PanelButtons<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        #if os(macOS)
        Group(subviews: content) { buttons in
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                ForEach(buttons.reversed()) { $0 }
            }
        }
        .padding(.top, 6)
        #else
        VStack(spacing: 8) { content }.padding(.top, 6)
        #endif
    }
}

struct PanelTitle: View {
    private let text: Text
    init(_ text: LocalizedStringKey) { self.text = Text(text) }

    var body: some View { text.type(.panelTitle).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader) }
}

/// A question that has to be answered first.
struct QuestionPanel: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    let question: Question

    var body: some View { Panel(isForm: isForm, close: close) { content } }

    private var isForm: Bool { if case .connect = question { true } else { false } }

    private func close() { navigator.question = nil }

    @ViewBuilder private var content: some View {
        switch question {
        case .send: send
        case .eraseSensitive(let id): if let item = model.queue.first(where: { $0.id == id }) { erase(item) }
        case .deleteCase(let id): if let item = model.cases.first(where: { $0.id == id }) { delete(item) }
        case .disconnect(let id): if let account = model.accounts.first(where: { $0.id == id }) { disconnect(account) }
        case .somethingElse(let id, let mail): if let item = model.cases.first(where: { $0.id == id }) { somethingElse(item, mail) }
        case .connect(let id):
            #if os(macOS)
            PanelTitle(id == nil ? "Connect a mailbox" : "Sign in again")
            ConnectForm(account: model.accounts.first { $0.id == id }, close: close) { _ in
                close()
                Task { await model.check() }
            }
            #else
            EmptyView()
            #endif
        case .howToExport: howToExport
        case .howToSetUpAlias(let alias): howToSetUpAlias(alias)
        }
    }

    // MARK: Sending

    private func names(_ right: PrivacyRight) -> [String] { model.review.filter { $0.privacyCase.right == right }.map(\.item.companyName) }

    private func head(_ text: LocalizedStringKey) -> some View { Text(text).type(.sectionHead).foregroundStyle(.quiet) }

    @ViewBuilder private var send: some View {
        PanelTitle("Send these \(model.review.count) requests?")
        if !names(.erasure).isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                head("Erase my data")
                Prose(Text(verbatim: names(.erasure).formatted(.list(type: .and))))
                Text("This can’t be undone. Your accounts there will be deleted.").type(.label).fixedSize(horizontal: false, vertical: true)
            }
        }
        if !names(.access).isEmpty {
            if !names(.erasure).isEmpty { Hairline() }
            VStack(alignment: .leading, spacing: 6) {
                head("Send me a copy of my data")
                Prose(Text(verbatim: names(.access).formatted(.list(type: .and))))
            }
        }
        PanelButtons {
            Button("Send \(model.review.count) requests") {
                close()
                Task { if await model.approveReview() { navigator.path = [.sending] } }
            }
            .buttonStyle(.main)
            Button("Go back", action: close).buttonStyle(.text)
        }
    }

    // MARK: Erasing where it can do harm

    private func mark(_ item: QueueItem, _ mark: QueueItem.Mark) {
        var item = item
        item.mark = mark
        close()
        Task { await model.update(item) }
    }

    @ViewBuilder private func erase(_ item: QueueItem) -> some View {
        PanelTitle("Erase your data at \(item.companyName)?")
        Prose("This can close an account you still use or cost you records you need. It can’t be undone. Banks, insurers and public bodies have to keep some data by law.")
        PanelButtons {
            Button("Keep it") { mark(item, .keep) }.buttonStyle(.main)
            Button("See my data first") { mark(item, .access) }.buttonStyle(.second)
            Button("Erase anyway") { mark(item, .erase) }.buttonStyle(.text)
        }
    }

    // MARK: Other answers to a reply

    @ViewBuilder private func somethingElse(_ item: PrivacyCase, _ mail: CaseMail.ID) -> some View {
        let actions = CaseActions(model: model, navigator: navigator, item: item)
        PanelTitle("Something else")
        VStack(alignment: .leading, spacing: 0) {
            choice(Text("Write my own answer")) { actions.write(.answer, answering: mail, isBlank: true) }
            Hairline()
            choice(Text("I’ve dealt with this myself")) { actions.settle(mail) }
            Hairline()
            choice(Text("They say something else"), Text("Change how the app sorted this mail")) { actions.open(.label(item.id, mail)) }
        }
        PanelButtons { Button("Cancel", action: close).buttonStyle(.second) }
    }

    private func choice(_ title: Text, _ detail: Text? = nil, action: @escaping () -> Void) -> some View {
        Button {
            close()
            action()
        } label: {
            Row(title, detail, opens: true)
        }
        .buttonStyle(.row)
    }

    // MARK: Deleting and disconnecting

    @ViewBuilder private func delete(_ item: PrivacyCase) -> some View {
        PanelTitle("Delete this case?")
        Prose("The app forgets \(item.company.name) and deletes its copies of \(item.mails.count) mails. You lose the proof you’d need for a complaint. Your mailbox stays as it is.")
        PanelButtons {
            Button("Delete the case") {
                close()
                navigator.path = []
                Task { await model.deleteCase(item) }
            }
            .buttonStyle(.main)
            Button("Keep it", action: close).buttonStyle(.second)
        }
    }

    @ViewBuilder private func disconnect(_ account: MailAccount) -> some View {
        PanelTitle("Disconnect this mailbox?")
        Prose("The app deletes the password from this device and stops seeing replies. Your \(model.cases.filter { $0.mailboxID == account.id }.count) cases stay, and their deadlines keep running.")
        PanelButtons {
            Button("Disconnect") {
                close()
                navigator.path = []
                Task { await model.disconnect(account) }
            }
            .buttonStyle(.main)
            Button("Stay connected", action: close).buttonStyle(.second)
        }
    }

    // MARK: Help

    @ViewBuilder private var howToExport: some View {
        PanelTitle("How to export your logins")
        VStack(alignment: .leading, spacing: 0) {
            Row(Text("Apple Passwords, on a Mac"), Text("File, then Export All Passwords to File"))
            Hairline()
            Row(Text("Chrome"), Text("Settings, Google Password Manager, Settings, Download file"))
            Hairline()
            Row(Text("Firefox"), Text("Menu, Passwords, the three dots, Export passwords"))
            Hairline()
            Row(Text("Bitwarden"), Text("Settings or Tools, Export vault, as .csv"))
            Hairline()
            Row(Text("1Password, on a computer"), Text("File, Export, as CSV"))
        }
        Note("Delete the file after the import. It holds your passwords in plain text.")
        PanelButtons { Button("Got it", action: close).buttonStyle(.main) }
    }

    @ViewBuilder private func howToSetUpAlias(_ alias: String) -> some View {
        PanelTitle("Send from an alias in Gmail")
        Prose("Open Gmail in a browser on a computer. Go to Settings, See all settings, Accounts. Under “Send mail as”, choose “Add another email address” and enter \(alias).")
        Prose("Gmail sends a code to that address. Enter it, and requests can go out from the alias.")
        PanelButtons { Button("Got it", action: close).buttonStyle(.main) }
    }
}
