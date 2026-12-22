#if os(macOS)
import Directory
import Engine
import Mail
import Model
import SwiftUI

/// The whole queue in one table, with the selected company next to it.
struct MacQueue: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    @State private var selected: QueueItem.ID?
    @State private var width: CGFloat = 860
    @FocusState private var hasFocus: Bool

    private var items: [QueueItem] {
        model.queue.sorted { left, right in
            // Kept companies come last, and the rest is A to Z.
            if (left.mark == .keep) != (right.mark == .keep) { return right.mark == .keep }
            return left.companyName.localizedStandardCompare(right.companyName) == .orderedAscending
        }
    }

    private var inspectorWidth: CGFloat { width > 800 ? 290 : 236 }
    private var showsAddress: Bool { width - inspectorWidth > 480 }
    private static let choiceWidth: CGFloat = 74

    var body: some View {
        VStack(spacing: 0) {
            bar
            if items.isEmpty {
                ScrollView { VStack(spacing: Metric.gap) { empty }.frame(maxWidth: Metric.column).padding(26).frame(maxWidth: .infinity) }
                    .background(.page)
            } else {
                HStack(spacing: 0) {
                    list
                    Rectangle().fill(.divider).frame(width: 1).accessibilityHidden(true)
                    ScrollView {
                        if let item = items.first(where: { $0.id == selected }) ?? items.first { Inspector(item: item).id(item.id) }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(width: inspectorWidth)
                }
                .background(.paper)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .task { await model.findContacts(for: model.withoutContact) }
    }

    private var bar: some View {
        PageBar(title: Text("Queue"), detail: model.undecided.isEmpty ? nil : Text("\(model.undecided.count) to decide")) {
            Button { navigator.path = [.addCompanies] } label: { Label("Add companies", systemImage: "plus") }.buttonStyle(.second).keyboardShortcut("n")
            if !model.ready.isEmpty { ReviewButton() }
        }
    }

    @ViewBuilder private var empty: some View {
        QueueProblems()
        if model.unclearMails.isEmpty { EmptyQueue() }
    }

    // MARK: The table

    private var list: some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
                    if !model.unclearMails.isEmpty { QueueProblems().padding(Metric.gap).background(.page) }
                    Section {
                        ForEach(items) { row($0) }
                        Note("Move with the arrow keys and press E, S or K. A company you leave blank gets no mail.").padding(.horizontal, 20).padding(.vertical, 14)
                    } header: {
                        line {
                            Text("Company")
                        } address: {
                            Text("Your address there")
                        } choices: {
                            ForEach(MarkChoices.marks, id: \.self) { Text(verbatim: $0.shortTitle).lineLimit(1).frame(width: Self.choiceWidth) }
                        }
                        .type(.columnHead)
                        .foregroundStyle(.quiet)
                        .frame(height: 34)
                        .background(.paper)
                        .overlay(alignment: .bottom) { Hairline() }
                    }
                }
            }
            .focusable()
            .focused($hasFocus)
            .focusEffectDisabled()
            .onKeyPress(.upArrow) { move(-1, scroll) }
            .onKeyPress(.downArrow) { move(1, scroll) }
            .onKeyPress(characters: .letters) { press in mark(press.characters) }
            .onAppear {
                selected = selected ?? items.first?.id
                hasFocus = true
            }
        }
    }

    private func row(_ item: QueueItem) -> some View {
        line {
            Text(verbatim: item.companyName).type(.name)
        } address: {
            Text(verbatim: model.sender(for: item)?.named ?? "").type(TypeStyle(13, mac: 13)).foregroundStyle(.quiet)
        } choices: {
            MarkChoices(item: item, width: Self.choiceWidth)
        }
        .frame(height: 38)
        .background(selected == item.id ? Color.shade : Color.paper)
        .overlay(alignment: .bottom) { Hairline() }
        .contentShape(.rect)
        .onTapGesture {
            selected = item.id
            hasFocus = true
        }
        .contextMenu { Button("Remove from the queue", role: .destructive) { Task { await model.remove([item.id]) } } }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(selected == item.id ? .isSelected : [])
    }

    private func line(@ViewBuilder name: () -> some View, @ViewBuilder address: () -> some View, @ViewBuilder choices: () -> some View) -> some View {
        HStack(spacing: 12) {
            name().lineLimit(1).frame(maxWidth: showsAddress ? 150 : .infinity, alignment: .leading)
            if showsAddress { address().lineLimit(1).frame(maxWidth: .infinity, alignment: .leading) }
            HStack(spacing: 0) { choices() }
        }
        .padding(.leading, 24)
        .padding(.trailing, 4)
    }

    private func move(_ step: Int, _ scroll: ScrollViewProxy) -> KeyPress.Result {
        let ids = items.map(\.id)
        guard !ids.isEmpty else { return .ignored }
        let index = selected.flatMap(ids.firstIndex(of:)).map { $0 + step } ?? 0
        let next = ids[min(max(index, 0), ids.count - 1)]
        selected = next
        scroll.scrollTo(next)
        return .handled
    }

    private func mark(_ key: String) -> KeyPress.Result {
        guard let item = items.first(where: { $0.id == selected }) else { return .ignored }
        switch key.lowercased() {
        case "e": choose(.erase, for: item, model, navigator)
        case "s": choose(.access, for: item, model, navigator)
        case "k": choose(.keep, for: item, model, navigator)
        default: return .ignored
        }
        return .handled
    }
}

/// Everything about the selected company. Every choice is saved at once.
private struct Inspector: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    let item: QueueItem
    @State private var typedAddress = ""
    @State private var isTypingAddress = false
    @State private var typedContact = ""
    @State private var isTypingContact = false
    @State private var customerNumber = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: item.companyName).type(.panelTitle).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                item.source.title.type(.detail).foregroundStyle(.quiet)
            }
            part("What you want") {
                MenuField(label: "What you want", value: item.mark.title) {
                    ForEach([QueueItem.Mark.erase, .access, .keep, .undecided], id: \.self) { mark in Button(mark.title) { set(mark) } }
                }
                if item.isSensitive { small("Erasing can end a contract or close a bank account or mailbox. It can’t be undone.") }
            }
            if item.mark.right != nil {
                part("Your address there") { address }
                part("Language of the letter") {
                    MenuField(label: "Language of the letter", value: (item.language ?? model.settings.letterLanguage).title) {
                        ForEach(LetterLanguage.allCases, id: \.self) { language in Button(language.title) { change { $0.language = language } } }
                    }
                }
                part("Privacy contact") { contact }
                part("Customer or user name") {
                    TextField(text: $customerNumber, prompt: Text("Optional")) { Text("Customer or user name") }.labelsHidden().typedExactly().boxed().onSubmit { saveCustomerNumber() }
                }
                if item.contactEmail != nil {
                    Button("Read the letter") {
                        saveCustomerNumber()
                        let ids = Set(model.ready.map(\.id))
                        Task {
                            await model.startReview(ids)
                            navigator.path = [.letter(item.id)]
                        }
                    }
                    .buttonStyle(.second)
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear { customerNumber = item.customerNumber ?? "" }
        .onDisappear { saveCustomerNumber() }
        .task { if item.mark.right != nil, item.contactEmail == nil { await model.findContacts(for: [item]) } }
    }

    private func part(_ title: LocalizedStringKey, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).type(.sectionHead).foregroundStyle(.quiet).accessibilityAddTraits(.isHeader)
            content()
        }
    }

    private func small(_ text: LocalizedStringKey) -> some View { small(Text(text)) }
    private func small(_ text: Text) -> some View { text.type(.note).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true) }

    // MARK: How they find the person

    @ViewBuilder private var address: some View {
        let sender = model.sender(for: item)
        MenuField(label: "Your address there", value: sender?.named ?? "") {
            ForEach(model.addressOptions(for: item)) { option in Button(option.address) { change { $0.chosenAddress = option.address } } }
            Divider()
            Button("Use another address") { isTypingAddress = true }
        }
        if isTypingAddress {
            TextField(text: $typedAddress) { Text("Another address") }.labelsHidden().typedExactly(isAddress: true).boxed().onSubmit { useTypedAddress() }
            Button("Use this address") { useTypedAddress() }.buttonStyle(.second).disabled(!EmailAddress.isValid(typedAddress))
        }
        if let sender {
            if sender.address == sender.named {
                small("The request names this address and goes out from it.")
            } else {
                small("The request names \(sender.named). It goes out from \(sender.address), because your mailbox can’t send as an address of another provider.")
            }
            if let alias = sender.alias, MailProvider.of(sender.account.address)?.id == "gmail" {
                small("If this alias isn’t set up under “Send mail as”, Gmail may replace it with \(sender.account.address) without telling the app.")
                Button("How to set it up") { navigator.question = .howToSetUpAlias(alias) }.buttonStyle(.underlined)
            } else if sender.alias != nil {
                small("Make sure mail to this address reaches \(sender.account.address). The app looks for the answer there.")
            }
        }
    }

    private func useTypedAddress() {
        guard EmailAddress.isValid(typedAddress) else { return }
        change { $0.chosenAddress = typedAddress }
        isTypingAddress = false
    }

    // MARK: Where the request goes

    private var found: [PrivacyContactFinder.Contact] {
        if case .found(let contacts) = model.contactSearches[item.id] { contacts } else { [] }
    }

    @ViewBuilder private var contact: some View {
        if isTypingContact {
            contactField
        } else if let email = item.contactEmail {
            Text(verbatim: email).type(.value).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 14) {
                if let page = item.contactPage { Link(destination: page) { Text("See it on \(page.host() ?? "")") }.buttonStyle(.underlined) }
                Button("Change") { isTypingContact = true }.buttonStyle(.underlined)
            }
        } else if let contact = found.first {
            small("The app found this address. Check it first.")
            Text(verbatim: contact.email).type(.value).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            Link(destination: contact.page) { Text("See it on \(contact.page.host() ?? "")") }.buttonStyle(.underlined)
            HStack(spacing: 8) {
                Button("Use it") { use(contact.email, contact.page) }.buttonStyle(.main)
                Button("Type another") { isTypingContact = true }.buttonStyle(.second)
            }
        } else if model.contactSearches[item.id] == .running {
            Busy(text: "Looking on their website")
        } else {
            if !item.domain.isEmpty { small("The app found no address on \(item.domain). Look for “privacy” on their website.") }
            contactField
        }
        if let form = item.webForm { Link(destination: form) { Text("Open the company’s own form") }.buttonStyle(.underlined) }
    }

    @ViewBuilder private var contactField: some View {
        TextField(text: $typedContact, prompt: Text(verbatim: "privacy@\(item.domain.isEmpty ? "example.org" : item.domain)")) { Text("Address for privacy requests") }
            .labelsHidden().typedExactly(isAddress: true).boxed().onSubmit { useTypedContact() }
        Button("Use this address") { useTypedContact() }.buttonStyle(.second).disabled(!EmailAddress.isValid(typedContact))
    }

    private func useTypedContact() {
        if EmailAddress.isValid(typedContact) { use(typedContact, nil) }
    }

    private func use(_ email: String, _ page: URL?) {
        isTypingContact = false
        // An address the person typed no longer comes from the directory.
        change { if email != $0.contactEmail { ($0.contactEmail, $0.contactPage, $0.directoryID) = (email, page, page == nil ? nil : $0.directoryID) } }
    }

    // MARK: Changes

    private func saveCustomerNumber() {
        // The company may have left the queue, or changed in the table.
        guard let current = model.queue.first(where: { $0.id == item.id }), customerNumber != current.customerNumber ?? "" else { return }
        change { $0.customerNumber = customerNumber.isEmpty ? nil : customerNumber }
    }

    private func set(_ mark: QueueItem.Mark) {
        if mark == .erase, item.isSensitive, item.mark != .erase { navigator.question = .eraseSensitive(item.id) } else { change { $0.mark = mark } }
    }

    private func change(_ change: (inout QueueItem) -> Void) {
        guard var item = model.queue.first(where: { $0.id == self.item.id }) else { return }
        change(&item)
        Task { [item] in await model.update(item) }
    }
}
#endif
