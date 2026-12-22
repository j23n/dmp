import Directory
import Engine
import Mail
import Model
import SwiftUI

#if os(iOS)
/// One company of the queue: its privacy contact while that is missing, then the request.
struct CompanyView: View {
    @Environment(AppModel.self) private var model
    let id: QueueItem.ID

    var body: some View {
        if let item = model.queue.first(where: { $0.id == id }), item.contactEmail == nil, item.mark.right != nil { ContactView(id: id) } else { RequestView(id: id) }
    }
}

/// What is seldom needed for a company of the queue.
private struct CompanyMenu: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    let id: QueueItem.ID

    var body: some View {
        Menu {
            Button("Remove from the queue", role: .destructive) {
                navigator.path = []
                Task { await model.remove([id]) }
            }
        } label: {
            IconLabel(symbol: "ellipsis")
        }
        .menuStyle(.button)
        .buttonStyle(.row)
        .menuIndicator(.hidden)
        .accessibilityLabel("More actions")
    }
}

/// Where the request goes: the address the app found, or one the person types.
struct ContactView: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    let id: QueueItem.ID
    /// The one of the found contacts that the person looks at, or nil for the first.
    @State private var picked: PrivacyContactFinder.Contact?
    @State private var typed = ""
    @State private var isTyping = false

    private var found: [PrivacyContactFinder.Contact] {
        if case .found(let contacts) = model.contactSearches[id] { contacts } else { [] }
    }

    /// Also before the search has started.
    private func isSearching(_ item: QueueItem) -> Bool {
        let search = model.contactSearches[id]
        return search == .running || (search == nil && !item.domain.isEmpty)
    }

    var body: some View {
        if let item = model.queue.first(where: { $0.id == id }) {
            Page(way: .to("Queue")) {
                CompanyMenu(id: id)
            } content: {
                VStack(alignment: .leading, spacing: 6) {
                    ScreenTitle(verbatim: item.companyName)
                    item.source.title.type(.body).foregroundStyle(.quiet)
                }
                Card { contact(of: item) }
                if let form = item.webForm { ListCard { Link(destination: form) { Row(Text("Open the company’s own form"), opens: true) }.buttonStyle(.row) } }
                if item.contactEmail == nil {
                    Block("Your request") {
                        ListCard {
                            Button { navigator.open(.request(id)) } label: { Row(Text(verbatim: item.mark.title), summary(of: item), opens: true) }.buttonStyle(.row)
                        }
                    }
                }
            } footer: {
                EmptyView()
            }
            .task { if item.contactEmail == nil { await model.findContacts(for: [item]) } }
        } else {
            GoneFromQueue()
        }
    }

    @ViewBuilder private func contact(of item: QueueItem) -> some View {
        if isTyping {
            field(for: item)
        } else if let email = item.contactEmail {
            heading("Privacy contact")
            address(email, item.contactPage)
            typeAnother
        } else if let contact = picked ?? found.first {
            heading("The app found this privacy contact")
            address(contact.email, contact.page)
            Button("Use this contact") { use(contact.email, contact.page) }.buttonStyle(.main)
            typeAnother
            others(than: contact)
        } else if isSearching(item) {
            Busy(text: "Looking on their website")
            typeAnother
        } else {
            if !item.domain.isEmpty { Prose("The app found no address on \(item.domain). Look for “privacy” on their website.", isQuiet: true) }
            field(for: item)
        }
    }

    private func heading(_ text: LocalizedStringKey) -> some View { Text(text).type(.label).foregroundStyle(.quiet) }

    @ViewBuilder private func address(_ email: String, _ page: URL?) -> some View {
        Text(verbatim: email).type(.panelTitle).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        if let page { Link(destination: page) { Text("See it on \(page.host() ?? "")") }.buttonStyle(.underlined) }
    }

    private var typeAnother: some View { Button("Type another address") { isTyping = true }.buttonStyle(.second) }

    @ViewBuilder private func others(than contact: PrivacyContactFinder.Contact) -> some View {
        let others = found.prefix(3).filter { $0 != contact }
        if !others.isEmpty {
            heading("Also on their website").padding(.top, 10)
            ForEach(others, id: \.self) { other in
                Hairline()
                Button { picked = other } label: { Row(Text(verbatim: other.email), Text("Found on \(other.page.shortAddress)")) }.buttonStyle(.row)
            }
        }
    }

    @ViewBuilder private func field(for item: QueueItem) -> some View {
        FieldBox(label: "Address for privacy requests") {
            TextField(text: $typed, prompt: Text(verbatim: "privacy@\(item.domain.isEmpty ? "example.org" : item.domain)")) { EmptyView() }
                .typedExactly(isAddress: true).onSubmit { useTyped() }
        }
        Button("Use this address") { useTyped() }.buttonStyle(.main).disabled(!EmailAddress.isValid(typed))
    }

    private func useTyped() {
        if EmailAddress.isValid(typed) { use(typed, nil) }
    }

    private func use(_ email: String, _ page: URL?) {
        guard var item = model.queue.first(where: { $0.id == id }) else { return }
        // An address the person typed no longer comes from the directory.
        if email != item.contactEmail { (item.contactEmail, item.contactPage, item.directoryID) = (email, page, page == nil ? nil : item.directoryID) }
        navigator.back()
        Task { [item] in await model.update(item) }
    }

    private func summary(of item: QueueItem) -> Text {
        Text("As \(model.sender(for: item)?.named ?? ""), in \((item.language ?? model.settings.letterLanguage).title)")
    }

}

private struct GoneFromQueue: View {
    var body: some View {
        Page(.to("Queue")) { QuestionCard(question: Text("This company isn’t in the queue any more"), needsYou: false) { EmptyView() } }
    }
}

/// What the person wants from a company, and how the company finds them. Every choice is saved at once.
struct RequestView: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    let id: QueueItem.ID
    @State private var typedAddress = ""
    @State private var isTypingAddress = false
    @State private var customerNumber = ""
    @State private var isTypingNumber = false

    private var item: QueueItem? { model.queue.first { $0.id == id } }

    var body: some View {
        if let item {
            Page(way: .to("Queue")) {
                CompanyMenu(id: id)
            } content: {
                ScreenTitle(verbatim: item.companyName)
                ListCard {
                    origin(of: item)
                    MenuRow(title: Text("What you want"), value: item.mark.title) {
                        ForEach([QueueItem.Mark.erase, .access, .keep, .undecided], id: \.self) { mark in
                            Button(mark.title) { set(mark, for: item) }
                        }
                    }
                    if item.mark.right != nil {
                        Button { navigator.open(.contact(id)) } label: { Row(Text("Privacy contact"), item.contactEmail.map { Text(verbatim: $0) } ?? Text("None yet"), opens: true) }
                            .buttonStyle(.row)
                        number
                    }
                }
                if item.isSensitive { Note("Erasing can end a contract or close a bank account or mailbox. It can’t be undone.") }
                if item.mark.right != nil {
                    addresses(of: item)
                    language(of: item)
                }
            } footer: {
                Button("Done") { navigator.back() }.buttonStyle(.main)
            }
            .onAppear { customerNumber = item.customerNumber ?? "" }
            .onDisappear { saveCustomerNumber() }
        } else {
            GoneFromQueue()
        }
    }

    private func origin(of item: QueueItem) -> some View {
        if let subject = item.filedSubject, !subject.isEmpty {
            return Row(Text(verbatim: "“\(subject)”"), Text("The mail you moved to “\(model.watchedFolder)”"))
        }
        return Row(Text(verbatim: item.domain), item.source.title)
    }

    /// The customer number or user name, which only some companies need.
    @ViewBuilder private var number: some View {
        if isTypingNumber {
            FieldBox(label: "Customer or user name") {
                TextField(text: $customerNumber) { EmptyView() }.typedExactly().onSubmit {
                    saveCustomerNumber()
                    isTypingNumber = false
                }
            }
        } else {
            Button { isTypingNumber = true } label: {
                Row(title: Text("Customer or user name"), detail: Text("Optional"), opens: true) {
                    (customerNumber.isEmpty ? Text("Add") : Text(verbatim: customerNumber)).type(.value).foregroundStyle(.quiet).lineLimit(1)
                }
            }
            .buttonStyle(.row)
        }
    }

    // MARK: How they find the person

    private func addresses(of item: QueueItem) -> some View {
        let sender = model.sender(for: item)
        return Block("Your address there") {
            ListCard {
                ForEach(model.addressOptions(for: item)) { option in
                    ChoiceRow(title: Text(verbatim: option.address), detail: option.origin.title, isOn: option.address == sender?.named) {
                        change { $0.chosenAddress = option.address }
                    }
                }
                if isTypingAddress {
                    FieldBox(label: "Another address") {
                        TextField(text: $typedAddress) { EmptyView() }.typedExactly(isAddress: true).onSubmit { useTypedAddress() }
                    }
                    Button("Use this address") { useTypedAddress() }.buttonStyle(.underlined).disabled(!EmailAddress.isValid(typedAddress))
                } else {
                    Button { isTypingAddress = true } label: { Text("Use another address") }.buttonStyle(.adding)
                }
            }
            if let sender {
                if sender.address == sender.named {
                    Note("The request names \(sender.named) and goes out from it.")
                } else {
                    Note("The request names \(sender.named). It goes out from \(sender.address), because your mailbox can’t send as an address of another provider.")
                }
                if let alias = sender.alias, MailProvider.of(sender.account.address)?.id == "gmail" { gmailWarning(alias, sender.account.address) }
                else if sender.alias != nil { Note("Make sure mail to this address reaches \(sender.account.address). The app looks for the answer there.") }
            }
        }
    }

    private func gmailWarning(_ alias: String, _ mailbox: String) -> some View {
        Card(spacing: 6) {
            Text("Check this alias in Gmail once").type(.name)
            Text("If it isn’t set up under “Send mail as”, Gmail may replace it with \(mailbox) without telling the app.").type(.detail).foregroundStyle(.quiet)
                .fixedSize(horizontal: false, vertical: true)
            Button("How to set it up") { navigator.question = .howToSetUpAlias(alias) }.buttonStyle(.underlined)
        }
        .padding(.top, 6)
    }

    private func useTypedAddress() {
        guard EmailAddress.isValid(typedAddress) else { return }
        change { $0.chosenAddress = typedAddress }
        isTypingAddress = false
    }

    private func language(of item: QueueItem) -> some View {
        Block("Language of the letter") {
            let language = item.language ?? model.settings.letterLanguage
            LanguageSwitch(language: language) { choice in change { $0.language = choice } }
            if let id = item.directoryID, CompanyDirectory.bundled.company(id: id)?.language == language.rawValue {
                Note("\(item.companyName) writes in \(language.title).")
            }
        }
    }

    private func saveCustomerNumber() {
        guard let item, customerNumber != item.customerNumber ?? "" else { return }
        change { $0.customerNumber = customerNumber.isEmpty ? nil : customerNumber }
    }

    // MARK: Changes

    private func set(_ mark: QueueItem.Mark, for item: QueueItem) {
        if mark == .erase, item.isSensitive, item.mark != .erase { navigator.question = .eraseSensitive(item.id) } else { change { $0.mark = mark } }
    }

    private func change(_ change: (inout QueueItem) -> Void) {
        guard var item else { return }
        change(&item)
        Task { [item] in await model.update(item) }
    }
}
#endif

extension QueueItem.Source {
    var title: Text {
        switch self {
        case .passwordExport: Text("From your saved logins")
        case .filedMail: Text("From a mail you filed")
        case .directory, .starterList: Text("From the app’s directory")
        case .manual: Text("Added by hand")
        }
    }
}

extension RequestSender.Option.Origin {
    var title: Text {
        switch self {
        case .filedMail: Text("The company’s mail was sent here")
        case .savedLogin: Text("From the saved login")
        case .standard: Text("Your default")
        case .typed: Text("Typed by you")
        }
    }
}

extension URL {
    /// A web address without what every one has.
    var shortAddress: String { (host() ?? "").replacing(#/^www\./#, with: "") + (path() == "/" ? "" : path()) }
}
