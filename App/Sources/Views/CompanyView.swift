import Directory
import Engine
import Mail
import Model
import SwiftUI

/// One company of the queue: what the person wants, where the request goes, and how the company finds
/// them. Every choice is saved at once.
struct CompanyView: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    let id: QueueItem.ID
    @State private var typedContact = ""
    @State private var isTypingContact = false
    @State private var typedAddress = ""
    @State private var isTypingAddress = false
    @State private var customerNumber = ""

    private var item: QueueItem? { model.queue.first { $0.id == id } }

    var body: some View {
        if let item {
            Page(.to("Queue")) {
                NameTitle(name: item.companyName)
                RuledList {
                    origin(of: item)
                    MenuRow(title: Text("What you want"), value: item.mark.title) {
                        ForEach([QueueItem.Mark.erase, .access, .keep, .undecided], id: \.self) { mark in
                            Button(mark.title) { set(mark, for: item) }
                        }
                    }
                }
                if item.isSensitive { Note("Erasing can do real harm here, for example to a contract, a bank account or your mail. A company can’t undo it.") }
                contact(of: item)
                if item.mark.right != nil {
                    addresses(of: item)
                    details(of: item)
                }
            } footer: {
                Button("Done") { finish(item) }.buttonStyle(.main).disabled(isTypingContact && !typedContact.isEmpty && !EmailAddress.isValid(typedContact))
                Button("Remove from the queue") {
                    navigator.back()
                    Task { await model.remove([id]) }
                }
                .buttonStyle(.underlined)
            }
            .onAppear { customerNumber = item.customerNumber ?? "" }
            .onDisappear { saveCustomerNumber() }
            .task(id: item.mark) { if item.contactEmail == nil, item.mark.right != nil { await model.findContacts(for: [item]) } }
        } else {
            Page(.to("Queue")) { Headline("This company isn’t in the queue any more.") }
        }
    }

    private func origin(of item: QueueItem) -> some View {
        if let subject = item.filedSubject, !subject.isEmpty {
            return Row(Text(verbatim: "“\(subject)”"), Text("The mail you moved to “\(model.watchedFolder)”"))
        }
        let source = switch item.source {
        case .passwordExport: Text("From your saved logins")
        case .filedMail: Text("From a mail you filed")
        case .directory, .starterList: Text("From the app’s directory")
        case .manual: Text("Added by hand")
        }
        return Row(Text(verbatim: item.domain), source)
    }

    // MARK: Where it goes

    private func contact(of item: QueueItem) -> some View {
        Block("Privacy contact") {
            if let email = item.contactEmail, !isTypingContact {
                RuledList {
                    Row(Text(verbatim: email), item.contactPage.map { Text("Found on \(Self.short($0))") } ?? (item.directoryID == nil ? Text("Typed by you") : Text("From the app’s directory")))
                    HStack(spacing: 24) {
                        if let page = item.contactPage { Link(destination: page) { Text("Open the page") }.buttonStyle(.underlined) }
                        Button("Type another") {
                            typedContact = email
                            isTypingContact = true
                        }
                        .buttonStyle(.underlined)
                    }
                }
            } else {
                RuledList {
                    if !isTypingContact { search(for: item) }
                    FieldBox(label: "Address for privacy requests") {
                        TextField(text: $typedContact, prompt: Text(verbatim: "privacy@\(item.domain.isEmpty ? "example.org" : item.domain)")) { EmptyView() }
                            .typedExactly(isAddress: true).onSubmit { useTypedContact(item) }
                    }
                    if EmailAddress.isValid(typedContact) {
                        Button("Use this address") { useTypedContact(item) }.buttonStyle(.underlined)
                    }
                }
            }
            if let form = item.webForm { Link(destination: form) { Text("Open the company’s own form") }.buttonStyle(.underlined) }
            Note("Check it against the page. A company can ignore a request that goes to a random address.")
        }
    }

    @ViewBuilder private func search(for item: QueueItem) -> some View {
        switch model.contactSearches[item.id] {
        case .running: Busy(text: "Looking on their website")
        case .found(let contacts) where contacts.isEmpty:
            Row(Text("No address found on \(item.domain)"), Text("Look for “privacy” on their website, and type the address here."))
        case .found(let contacts):
            ForEach(contacts.prefix(3), id: \.self) { contact in
                Button { change { ($0.contactEmail, $0.contactPage) = (contact.email, contact.page) } } label: {
                    Row(Text(verbatim: contact.email), Text("Found on \(Self.short(contact.page))"), opens: true)
                }
                .buttonStyle(.row)
            }
        case nil:
            Button("Look on their website") { Task { await model.findContacts(for: [item]) } }.buttonStyle(.underlined).disabled(item.domain.isEmpty)
        }
    }

    private func useTypedContact(_ item: QueueItem) {
        guard EmailAddress.isValid(typedContact) else { return }
        isTypingContact = false
        guard typedContact != item.contactEmail else { return }
        change { ($0.contactEmail, $0.contactPage, $0.directoryID) = (typedContact, nil, nil) }
    }

    static func short(_ page: URL) -> String {
        (page.host() ?? "").replacing(#/^www\./#, with: "") + (page.path() == "/" ? "" : page.path())
    }

    // MARK: How they find the person

    private func addresses(of item: QueueItem) -> some View {
        let sender = model.sender(for: item)
        return Block("Your address there") {
            RuledList {
                ForEach(model.addressOptions(for: item)) { option in
                    ChoiceRow(title: Text(verbatim: option.address), detail: Self.describe(option.origin), isOn: option.address == sender?.named) {
                        change { $0.chosenAddress = option.address }
                    }
                }
                if isTypingAddress {
                    FieldBox(label: "Another address") {
                        TextField(text: $typedAddress) { EmptyView() }.typedExactly(isAddress: true).onSubmit { useTypedAddress() }
                    }
                    Button("Use this address") { useTypedAddress() }.buttonStyle(.underlined).disabled(!EmailAddress.isValid(typedAddress))
                } else {
                    Button { isTypingAddress = true } label: { Label { Text("Use another address") } icon: { Image(systemName: "plus") } }.buttonStyle(.underlined)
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
        VStack(alignment: .leading, spacing: 6) {
            Rule()
            Text(marked: String(localized: "Check this alias in Gmail once")).type(.sectionHead).padding(.top, 8)
            Note("If it isn’t set up under “Send mail as”, Gmail may replace it with \(mailbox) without telling the app.")
            Button("How to set it up") { navigator.question = .howToSetUpAlias(alias) }.buttonStyle(.underlined)
        }
        .padding(.top, 8)
    }

    private func useTypedAddress() {
        guard EmailAddress.isValid(typedAddress) else { return }
        change { $0.chosenAddress = typedAddress }
        isTypingAddress = false
    }

    static func describe(_ origin: RequestSender.Option.Origin) -> Text {
        switch origin {
        case .filedMail: Text("The company’s mail was sent here")
        case .savedLogin: Text("From the saved login")
        case .standard: Text("Your default")
        case .typed: Text("Typed by you")
        }
    }

    private func details(of item: QueueItem) -> some View {
        Group {
            Block("How they find you") {
                RuledList {
                    FieldBox(label: "Customer or user name, if you have one") {
                        TextField(text: $customerNumber) { EmptyView() }.typedExactly().onSubmit { saveCustomerNumber() }
                    }
                }
            }
            Block("Language of the letter") {
                let language = item.language ?? model.settings.letterLanguage
                LanguageSwitch(language: language) { choice in change { $0.language = choice } }
                if let id = item.directoryID, CompanyDirectory.bundled.company(id: id)?.language == language.rawValue {
                    Note("\(language.title), because that’s the language \(item.companyName) uses.")
                } else if item.language == nil {
                    Note("\(language.title), as usual for your letters.")
                }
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

    private func finish(_ item: QueueItem) {
        if isTypingContact || item.contactEmail == nil { useTypedContact(item) }
        navigator.back()
    }
}
