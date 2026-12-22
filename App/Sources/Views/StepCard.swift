import Directory
import Engine
import Mail
import Model
import SwiftUI

/// What the person can do in a case, for the buttons on its screens.
@MainActor
struct CaseActions {
    let model: AppModel
    let navigator: Navigator
    let item: PrivacyCase

    func change(_ work: @escaping () async throws -> Void) { Task { await model.perform(work) } }

    /// Opens a screen on top of this case, also from the list of cases.
    func open(_ screen: Screen) {
        if navigator.place == .cases, navigator.path.first == .privacyCase(item.id) { navigator.open(screen) } else { navigator.go(to: .cases, [.privacyCase(item.id), screen]) }
    }

    func write(_ kind: CaseMail.Kind, answering reply: CaseMail.ID? = nil, isBlank: Bool = false) {
        open(.draft(item.id, kind, answering: reply, isBlank: isBlank))
    }

    func close(as kind: CaseOutcome.Kind, because reply: CaseMail.ID? = nil) {
        change { try await model.center.close(item.id, as: kind, because: reply) }
    }

    func settle(_ reply: CaseMail.ID) { change { try await model.center.markHandled(reply, in: item.id) } }

    func extend(by months: Int, because reply: CaseMail.ID) {
        change { try await model.center.extend(item.id, months: months, announcedIn: reply) }
    }

    func giveMoreTime() { change { try await model.center.giveMoreTime(item.id) } }

    func eraseNow(because reply: CaseMail.ID) {
        Task {
            var next: QueueItem.ID?
            guard await model.perform({ next = try await model.center.eraseAfterAccess(item.id, because: reply) }), let next else { return }
            await model.startReview([next])
            navigator.go(to: .queue, [.review])
        }
    }

    func resolveSending(_ mail: CaseMail.ID, _ decision: RequestCenter.SendingDecision) {
        Task {
            guard await model.perform({ try await model.center.resolveSending(mail, in: item.id, decision) }) else { return }
            if decision == .sendAgain || decision == .sendFromMailboxAddress { await model.send() }
        }
    }

    /// The button that answers a reply of this kind.
    func answerTitle(_ kind: ReplyKind) -> LocalizedStringKey {
        switch kind {
        case .asksForIdentity: "Answer without the ID"
        case .pointsToForm: "Answer without the form"
        case .refuses: "Ask which law applies"
        default: "Write an answer"
        }
    }

    /// The next case that needs the person.
    var next: PrivacyCase? { model.needingYou.first { $0.id != item.id } }
}

/// What a case needs now: one question, a short explanation, and the buttons that answer it.
struct StepCard: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    let item: PrivacyCase
    let step: NextStep
    /// "1 of 5" in the list of cases. There the card says less, and opens the case.
    var position: Text?
    /// The link that a company wants the person to open, once the mail is read.
    @State private var link: MIMEMessage.Link?
    @State private var hasLookedForLink = false

    private var actions: CaseActions { CaseActions(model: model, navigator: navigator, item: item) }
    private var rules: DeadlineRules { model.rules }
    private var isInList: Bool { position != nil }

    var body: some View {
        switch step {
        case .send: sending
        case .resolveSending(let id): if let mail = item[mail: id] { unsent(mail) }
        case .confirmMatch(let id):
            card("Is this mail about your request?", Text("It comes from the company but doesn’t name your reference.")) {
                Button("Yes, add it to this case") { actions.change { try await model.center.confirm(id, in: item.id, belongs: true) } }.buttonStyle(.main)
            } quiet: {
                Button("No, it’s something else") { actions.change { try await model.center.confirm(id, in: item.id, belongs: false) } }.buttonStyle(.text)
            }
        case .correctAddress(let id): bounced(id)
        case .labelReply(let id):
            card("What does their mail say?", Text("The app couldn’t sort it. Read it and pick what fits.")) {
                Button("Pick what fits") { actions.open(.label(item.id, id)) }.buttonStyle(.main)
            } quiet: {
                Button("It needs no answer") { actions.settle(id) }.buttonStyle(.text)
            }
        case .confirmOutcome(let id): if item.right == .erasure { erased(id) } else { dataArrived(id) }
        case .confirmExtension(let id): moreTime(id)
        case .answer(let id, .asksToConfirm): confirmAddress(id)
        case .answer(let id, .refuses):
            card(
                item.right == .erasure ? "They want to keep part of your data" : "They refuse part of your request",
                Text("They have to name the law, and say when they will delete the data. Tax law can apply to invoices.")
            ) {
                Button(actions.answerTitle(.refuses)) { actions.write(.answer, answering: id) }.buttonStyle(.main)
            } quiet: {
                Button("Accept and close") { actions.close(as: .refusalAccepted, because: id) }.buttonStyle(.text)
            }
        case .answer(let id, .asksForIdentity):
            card(
                item[mail: id]?.asksForDocument == true ? "They ask for a copy of your ID" : "They ask for ID or details",
                Text("You don’t have to send it. You wrote from the address they know. They can only ask for more if they have reasonable doubts about who you are."),
                brief: Text("You don’t have to send it. You wrote from the address they know.")
            ) {
                Button(actions.answerTitle(.asksForIdentity)) { actions.write(.answer, answering: id) }.buttonStyle(.main)
            } quiet: {
                somethingElse(id)
            }
        case .answer(let id, .pointsToForm):
            card("They want you to use a form", Text("Your request is valid without it. Using the form may be faster.")) {
                Button(actions.answerTitle(.pointsToForm)) { actions.write(.answer, answering: id) }.buttonStyle(.main)
            } quiet: {
                somethingElse(id)
            }
        case .answer(let id, let kind):
            card("They wrote to you", Text("Read their mail and decide if it needs an answer.")) {
                Button(actions.answerTitle(kind)) { actions.write(.answer, answering: id) }.buttonStyle(.main)
            } quiet: {
                Button("It needs no answer") { actions.settle(id) }.buttonStyle(.text)
            }
        case .wait(let day): waiting(until: day)
        case .checkMailbox:
            card("Their time is up", Text("The app checks for a reply before you send a reminder."), needsYou: false) {
                if model.isChecking { Busy(text: "Checking the mailbox") } else { Button("Check the mailbox") { Task { await model.check() } }.buttonStyle(.main) }
            }
        case .sendReminder:
            card("They didn’t answer in time", Text("Their time ended on \(item.currentLastDay(rules: rules)?.longDay ?? ""). The app checked your mailbox \(item.lastCheckedAt?.sinceNow ?? ""), with spam and trash.")) {
                Button("Write a reminder") { actions.write(.reminder) }.buttonStyle(.main)
            } quiet: {
                Button("They answered another way") { actions.open(.markByHand(item.id)) }.buttonStyle(.text)
            }
        case .sendFinalNotice:
            card("Still no answer", Text("The final notice gives them until \(rules.graceEnds(after: .now).longDay). It says that you will complain to the authority after that.")) {
                Button("Write the final notice") { actions.write(.finalNotice) }.buttonStyle(.main)
            } quiet: {
                Button("Give them another week") { actions.giveMoreTime() }.buttonStyle(.text)
            }
        case .prepareComplaint:
            card("You can complain now", Text("Your data protection authority can order \(item.company.name) to act. A complaint is free. The app puts the letter and all mails into one file.")) {
                Button("Look at the file") { actions.open(.complaint(item.id)) }.buttonStyle(.main)
            }
        case .closed(let kind): closed(kind)
        }
    }

    // MARK: The card

    /// The company's name isn't repeated on the Mac, where the bar above shows it.
    private var name: String? {
        #if os(macOS)
        nil
        #else
        item.company.name
        #endif
    }

    private func card<Main: View, Quiet: View>(
        _ question: LocalizedStringKey, _ explanation: Text?, brief: Text? = nil, needsYou: Bool = true,
        @ViewBuilder main: () -> Main, @ViewBuilder quiet: () -> Quiet = { EmptyView() }
    ) -> some View {
        QuestionCard(
            name: name, position: position, question: Text(question), explanation: isInList ? brief ?? explanation : explanation, needsYou: needsYou,
            open: isInList ? { navigator.open(.privacyCase(item.id)) } : nil
        ) {
            Actions {
                main()
                if isInList, let mail = step.mail(in: item) {
                    Button("Read their mail") { actions.open(.mail(item.id, mail.id)) }.buttonStyle(.text)
                } else {
                    quiet()
                }
            }
        }
    }

    private func somethingElse(_ id: CaseMail.ID) -> some View {
        Button("Something else") { navigator.question = .somethingElse(item.id, id) }.buttonStyle(.text)
    }

    // MARK: Replies

    private func erased(_ id: CaseMail.ID) -> some View {
        card("They say your data is erased", Text("They may keep invoices, as tax law requires. If nothing else is missing, close the case.")) {
            Button("Close the case") { actions.close(as: .erased, because: id) }.buttonStyle(.main)
        } quiet: {
            Button("Something is missing") { actions.write(.answer, answering: id) }.buttonStyle(.text)
        }
    }

    private func dataArrived(_ id: CaseMail.ID) -> some View {
        card("They sent your data", Text("Save what you want to keep, such as photos, before you erase the account.")) {
            Button("Now erase my data") { actions.eraseNow(because: id) }.buttonStyle(.main)
        } quiet: {
            Button("Keep the account and close") { actions.close(as: .dataReceived, because: id) }.buttonStyle(.text)
        }
    }

    private func moreTime(_ id: CaseMail.ID) -> some View {
        let later = rules.lastDay(receivedAt: item.deliveredRequest?.date ?? item.createdAt, extensionMonths: 2)
        return card("They want more time", Text("A company can extend once, by up to two months, if a request is complex. It has to give a reason. The new date is \(later.longDay).")) {
            Button("Accept the new date") { actions.extend(by: 2, because: id) }.buttonStyle(.main)
        } quiet: {
            Button("Ask for a better reason") { actions.write(.answer, answering: id) }.buttonStyle(.text)
        }
    }

    /// Opening the link is up to the person: the app only shows where it leads.
    private func confirmAddress(_ id: CaseMail.ID) -> some View {
        card("They ask you to confirm your address", hasLookedForLink ? linkExplanation : nil) {
            if let link {
                Link(destination: link.url) { Text("Open the link in the browser") }.buttonStyle(.main)
            } else {
                Button("Read their mail") { actions.open(.mail(item.id, id)) }.buttonStyle(.main)
            }
        } quiet: {
            Button("I’ve confirmed it") { actions.settle(id) }.buttonStyle(.text)
        }
        .task(id: id) {
            let links = await model.center.contents(of: id, in: item.id)?.links ?? []
            // Among several, only one that names the confirmation. The person picks any other in the mail.
            link = links.first(where: \.asksToConfirm) ?? (links.count == 1 ? links.first : nil)
            hasLookedForLink = true
        }
    }

    private var linkExplanation: Text {
        guard let link, let host = link.url.host() else { return Text("The app can’t tell which link they mean. You find it in their mail.") }
        if item.owns(link) { return Text("The link leads to \(host). Opening it shows them that the request came from you.") }
        return Text("The link leads to \(host), which isn’t the company’s own website. Opening it shows them that the request came from you.")
    }

    // MARK: Sending

    @ViewBuilder private var sending: some View {
        if model.isSending {
            QuestionCard(name: name, question: Text("Sending now"), needsYou: false) { EmptyView() }
        } else {
            card("Waiting to go out", Text("The app sends it as soon as there is a connection."), needsYou: false) {
                Button("Send now") { Task { await model.send() } }.buttonStyle(.main)
            }
        }
    }

    /// A mail that didn't go out, or may not have.
    @ViewBuilder private func unsent(_ mail: CaseMail) -> some View {
        if model.isSending {
            QuestionCard(name: name, question: Text("Sending now"), needsYou: false) { EmptyView() }
        } else if mail.delivery == .sending {
            card("The connection broke while sending", Text("Your mail may have gone out. Look in your Sent folder for “\(mail.subject)”. The app never sends a mail twice by itself.")) {
                Button("It’s there") { actions.resolveSending(mail.id, .itWasSent) }.buttonStyle(.main)
            } quiet: {
                Button("It’s not there, send it again") { actions.resolveSending(mail.id, .sendAgain) }.buttonStyle(.text)
                Button("Don’t send it") { actions.resolveSending(mail.id, .discard) }.buttonStyle(.text)
            }
        } else {
            let refusal = item.senderAddress.map { Text("Your mail provider refused to send from \($0). Allow it as a sender in your provider’s settings, then try again.") }
            card("This mail wasn’t sent", refusal ?? Text("Your mail provider turned it down.")) {
                Button("Try again") { actions.resolveSending(mail.id, .sendAgain) }.buttonStyle(.main)
            } quiet: {
                if item.senderAddress != nil, let main = model.accounts.first(where: { $0.id == item.mailboxID })?.address {
                    Button("Send from \(main)") { actions.resolveSending(mail.id, .sendFromMailboxAddress) }.buttonStyle(.text)
                }
                Button("Discard this mail") { actions.resolveSending(mail.id, .discard) }.buttonStyle(.text)
            }
        }
    }

    @ViewBuilder private func bounced(_ id: CaseMail.ID) -> some View {
        if isInList {
            card("Your mail came back", Text("\(item.company.email) doesn’t take mail. The month hasn’t started.")) {
                Button("Pick another address") { navigator.open(.privacyCase(item.id)) }.buttonStyle(.main)
            }
        } else {
            BounceCard(name: name, item: item, bounce: id)
        }
    }

    // MARK: Time

    @ViewBuilder private func waiting(until day: Date) -> some View {
        let left = rules.daysLeft(until: day, from: .now)
        if let last = item.mails.last, last.isOutgoing, last.kind != .request, Calendar.current.isDateInToday(last.date) {
            QuestionCard(name: name, question: sent(last), explanation: Text("They have until \(day.longDay)."), needsYou: false) { NextCase(item: item) }
        } else {
            QuestionCard(
                name: name, question: left > 0 ? Text("\(left) days left to answer") : Text("Their answer is due today"),
                explanation: Text("They have until \(day.longDay). The app tells you when they answer or the time is up."), needsYou: false
            ) {
                #if os(macOS)
                Actions { otherWay.buttonStyle(.second) }
                #else
                otherWay.buttonStyle(.underlined)
                #endif
            }
        }
    }

    private var otherWay: some View { Button("They answered by letter or phone") { actions.open(.markByHand(item.id)) } }

    private func sent(_ mail: CaseMail) -> Text {
        switch mail.kind {
        case .reminder: Text("Your reminder is sent")
        case .finalNotice: Text("Your final notice is sent")
        default: Text("Your answer is sent")
        }
    }

    private func closed(_ kind: CaseOutcome.Kind) -> some View {
        let (question, explanation): (Text, Text?) = switch kind {
        case .erased: (Text("They erased your data"), days.map { days in Text("It took them \(days) days.") })
        case .complaintFiled: (Text("Your complaint is with the authority"), Text("The authority writes to you about the result. This can take months."))
        case .dataReceived: (Text("You have your data"), Text("The company still has your account. You can ask it to erase everything at any time."))
        case .refusalAccepted: (Text("They kept part of your data"), Text("You accepted their reasons."))
        case .withdrawn: (Text("You closed this case"), Text("The company wasn’t told."))
        }
        return QuestionCard(name: name, question: question, explanation: explanation, needsYou: false) { NextCase(item: item) }
    }

    private var days: Int? {
        guard let start = item.deliveredRequest?.date, let end = item.outcome?.date else { return nil }
        let days = rules.daysLeft(until: end, from: start)
        return days > 0 ? days : nil
    }
}

/// After a case is dealt with: the way to the next one that needs the person. The Mac has its list next to it.
private struct NextCase: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    @Environment(\.isWide) private var isWide
    let item: PrivacyCase

    var body: some View {
        if !isWide, let next = CaseActions(model: model, navigator: navigator, item: item).next {
            Actions {
                Button("Next: \(next.company.name)") { navigator.path = [.privacyCase(next.id)] }.buttonStyle(.main)
                Button("All cases") { navigator.path = [] }.buttonStyle(.text)
            }
        }
    }
}

extension PrivacyCase {
    /// Whether a link leads to the company's own website.
    func owns(_ link: MIMEMessage.Link) -> Bool {
        guard let host = link.url.host()?.lowercased() else { return false }
        return company.mailDomains.contains { host == $0 || host.hasSuffix(".\($0)") }
    }
}

/// The request came back: other addresses to try.
private struct BounceCard: View {
    @Environment(AppModel.self) private var model
    let name: String?
    let item: PrivacyCase
    let bounce: CaseMail.ID
    @State private var found: [PrivacyContactFinder.Contact]?
    @State private var chosen: String?
    @State private var typed = ""
    @State private var isTyping = false

    private var address: String? { isTyping ? (EmailAddress.isValid(typed) ? typed : nil) : chosen }

    private var explanation: Text {
        switch found?.count {
        case nil: Text("\(item.company.email) doesn’t take mail. The month hasn’t started.")
        case 0: Text("\(item.company.email) doesn’t take mail. The month hasn’t started. The app found no other address. Look for “privacy” on their website.")
        default: Text("\(item.company.email) doesn’t take mail. The month hasn’t started. The app found this on their website.")
        }
    }

    var body: some View {
        QuestionCard(name: name, question: Text("Your mail came back"), explanation: explanation) {
            if let found {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(found.prefix(4), id: \.self) { contact in
                        ChoiceRow(title: Text(verbatim: contact.email), detail: Text("Found on \(contact.page.shortAddress)"), isOn: !isTyping && chosen == contact.email) {
                            chosen = contact.email
                            isTyping = false
                        }
                    }
                }
            } else {
                Busy(text: "Looking on their website")
            }
            if isTyping || found?.isEmpty == true {
                FieldBox(label: "Another address") { TextField(text: $typed) { EmptyView() }.typedExactly(isAddress: true) }.onAppear { isTyping = true }
            }
            Actions {
                Button("Send the request there") { send() }.buttonStyle(.main).disabled(address == nil)
                if !isTyping, found?.isEmpty == false { Button("Type another address") { isTyping = true }.buttonStyle(.text) }
            }
        }
        .task {
            let contacts = await model.contacts(for: item.company.domain)
            found = contacts.filter { $0.email.caseInsensitiveCompare(item.company.email) != .orderedSame }
            chosen = found?.first?.email
        }
    }

    private func send() {
        guard let address else { return }
        Task {
            guard await model.perform({ try await model.center.correctAddress(address, for: item.id, bounce: bounce) }) else { return }
            await model.send()
        }
    }
}
