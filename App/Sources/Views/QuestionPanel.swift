import Directory
import Model
import SwiftUI

/// A question that covers the screen until it's answered: from below on a phone, in the middle of a
/// wide screen.
struct QuestionPanel: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    @Environment(\.isWide) private var isWide
    let question: Question

    var body: some View {
        ZStack(alignment: isWide ? .center : .bottom) {
            Rectangle().fill(.ink).opacity(0.45).ignoresSafeArea().onTapGesture(perform: close).accessibilityHidden(true)
            ViewThatFits(in: .vertical) {
                panel
                ScrollView { panel }
            }
            .frame(maxWidth: isWide ? 460 : .infinity)
            .background {
                UnevenRoundedRectangle(topLeadingRadius: 24, bottomLeadingRadius: isWide ? 24 : 0, bottomTrailingRadius: isWide ? 24 : 0, topTrailingRadius: 24)
                    .fill(.paper).ignoresSafeArea(edges: isWide ? [] : .bottom)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, close)
        .background { Button("Cancel", action: close).keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) }
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 14) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, isWide ? 28 : Metric.margin)
            .padding(.vertical, 28)
    }

    private func close() { navigator.question = nil }

    @ViewBuilder private var content: some View {
        switch question {
        case .send: send
        case .eraseSensitive(let id): if let item = model.queue.first(where: { $0.id == id }) { erase(item) }
        case .deleteCase(let id): if let item = model.cases.first(where: { $0.id == id }) { delete(item) }
        case .disconnect(let id): if let account = model.accounts.first(where: { $0.id == id }) { disconnect(account) }
        case .howToExport: howToExport
        case .howToSetUpAlias(let alias): howToSetUpAlias(alias)
        }
    }

    // MARK: Sending

    private func names(_ right: PrivacyRight) -> [String] { model.review.filter { $0.privacyCase.right == right }.map(\.item.companyName) }

    @ViewBuilder private var send: some View {
        Headline("Send these \(model.review.count) requests?")
        if !names(.erasure).isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                SectionHead("Erase my data")
                Prose(Text(verbatim: names(.erasure).formatted(.list(type: .and))))
                Text(marked: String(localized: "A company can’t undo this. Your accounts there will be gone.")).type(.detail).drawsMarks().fixedSize(horizontal: false, vertical: true)
            }
        }
        if !names(.access).isEmpty {
            if !names(.erasure).isEmpty { Hairline() }
            VStack(alignment: .leading, spacing: 6) {
                SectionHead("Send me a copy of my data")
                Prose(Text(verbatim: names(.access).formatted(.list(type: .and))))
            }
        }
        Button("Send \(model.review.count) requests") {
            close()
            Task { if await model.approveReview() { navigator.path = [.sending] } }
        }
        .buttonStyle(.main)
        Button("Go back", action: close).buttonStyle(.text)
    }

    // MARK: Erasing where it can do harm

    private func mark(_ item: QueueItem, _ mark: QueueItem.Mark) {
        var item = item
        item.mark = mark
        close()
        Task { await model.update(item) }
    }

    @ViewBuilder private func erase(_ item: QueueItem) -> some View {
        Headline("Erase your data at \(item.companyName)?")
        Prose("This can close an account you still use or cost you records you need. The company can’t undo it. Banks, insurers and public bodies also have to keep some data by law.")
        Button("Keep it") { mark(item, .keep) }.buttonStyle(.main)
        Button("See my data first") { mark(item, .access) }.buttonStyle(.second)
        Button("Erase anyway") { mark(item, .erase) }.buttonStyle(.text)
    }

    // MARK: Deleting and disconnecting

    @ViewBuilder private func delete(_ item: PrivacyCase) -> some View {
        Headline("Delete this case?")
        Prose("The app forgets \(item.company.name) and deletes its copies of \(item.mails.count) mails. You lose the proof you’d need for a complaint. Your mailbox stays as it is.")
        Button("Delete the case") {
            close()
            navigator.path = []
            Task { await model.deleteCase(item) }
        }
        .buttonStyle(.main)
        Button("Keep it", action: close).buttonStyle(.second)
    }

    @ViewBuilder private func disconnect(_ account: MailAccount) -> some View {
        Headline("Disconnect this mailbox?")
        Prose("The app deletes the password from this device and stops seeing replies. Your \(model.cases.filter { $0.mailboxID == account.id }.count) cases stay, and their deadlines keep running.")
        Button("Disconnect") {
            close()
            navigator.path = []
            Task { await model.disconnect(account) }
        }
        .buttonStyle(.main)
        Button("Stay connected", action: close).buttonStyle(.second)
    }

    // MARK: Help

    @ViewBuilder private var howToExport: some View {
        Headline("How to export your logins")
        RuledList {
            Row(Text("Apple Passwords, on a Mac"), Text("File, then Export All Passwords to File"))
            Row(Text("Chrome"), Text("Settings, Google Password Manager, Settings, Download file"))
            Row(Text("Firefox"), Text("Menu, Passwords, the three dots, Export passwords"))
            Row(Text("Bitwarden"), Text("Settings or Tools, Export vault, as .csv"))
            Row(Text("1Password, on a computer"), Text("File, Export, as CSV"))
        }
        Note("Delete the file after the import. It holds your passwords in plain text.")
        Button("Got it", action: close).buttonStyle(.main)
    }

    @ViewBuilder private func howToSetUpAlias(_ alias: String) -> some View {
        Headline("Send from an alias in Gmail")
        Prose("Open Gmail in a browser on a computer. Go to Settings, See all settings, Accounts. Under “Send mail as”, choose “Add another email address” and enter \(alias).")
        Prose("Gmail sends a code to that address. Enter it, and requests can go out from the alias.")
        Button("Got it", action: close).buttonStyle(.main)
    }
}
