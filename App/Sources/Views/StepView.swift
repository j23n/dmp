import Directory
import Engine
import Mail
import Model
import SwiftUI

/// What the case needs now, in one large sentence with the buttons to do it.
struct StepView: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    let item: PrivacyCase
    let step: NextStep
    /// False when the mail stands next to it.
    var showsMailLink = true

    private var actions: CaseActions { CaseActions(model: model, navigator: navigator, item: item) }
    private var name: String { item.company.name }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) { content }
    }

    @ViewBuilder private var content: some View {
        switch step {
        case .send:
            Hairline()
            if model.isSending {
                Busy(text: "Sending now")
            } else {
                Headline("Waiting to go out")
                Prose("It’s sent as soon as there is a connection.")
                Button("Send now") { Task { await model.send() } }.buttonStyle(.main)
            }
        case .resolveSending(let id):
            Hairline()
            if model.isSending { Busy(text: "Sending now") } else if let mail = item[mail: id] { SendingProblem(item: item, mail: mail) }
        case .confirmMatch(let id):
            if let mail = item[mail: id] { uncertain(mail) }
        case .correctAddress(let id):
            Hairline()
            BounceView(item: item, bounce: id)
        case .labelReply(let id):
            quote(id)
            Headline("What do they say?")
            Prose("Read their mail and pick what fits.")
            Button("Pick what fits") { navigator.open(.label(item.id, id)) }.buttonStyle(.main)
            mailLink(id)
        case .confirmOutcome(let id):
            if item.right == .erasure { erased(id) } else { dataArrived(id) }
        case .confirmExtension(let id): moreTime(id)
        case .answer(let id, .asksToConfirm): confirmAddress(id)
        case .answer(let id, let kind): answer(id, kind)
        case .wait(let day): waiting(until: day)
        case .checkMailbox:
            Hairline()
            Headline("Time is up")
            Prose("The app checks for a reply before you send a reminder.")
            if model.isChecking { Busy(text: "Checking the mailbox") } else { Button("Check the mailbox") { Task { await model.check() } }.buttonStyle(.main) }
        case .sendReminder: overdue
        case .sendFinalNotice: finalNotice
        case .prepareComplaint: ComplaintStep(item: item)
        case .closed(let kind): closed(kind)
        }
    }

    // MARK: Parts

    @ViewBuilder private func quote(_ id: CaseMail.ID) -> some View {
        if let mail = item[mail: id], let quote = mail.quote {
            Text(quote: quote, highlight: mail.highlight).type(.quote).drawsMarks().fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private func mailLink(_ id: CaseMail.ID) -> some View {
        if showsMailLink { Button("Read their mail") { navigator.open(.mail(item.id, id)) }.buttonStyle(.second) }
    }

    /// Who sorted the reply, and the way to change it.
    @ViewBuilder private func sorted(_ id: CaseMail.ID) -> some View {
        HStack {
            if let mail = item[mail: id] {
                Note(Text(verbatim: mail.labeledBy == .model ? String(localized: "Sorted on this device") : String(localized: "Sorted by you")))
            }
            Spacer()
            Button("Change") { navigator.open(.label(item.id, id)) }.buttonStyle(LinkStyle(style: .label))
        }
    }

    // MARK: Replies

    @ViewBuilder private func uncertain(_ mail: CaseMail) -> some View {
        Hairline()
        Headline("Is this about your request?")
        Prose("It comes from the company but doesn’t name your reference.")
        RuledList {
            ValueRow(label: "From", value: mail.from)
            ValueRow(label: "Subject", value: mail.subject)
        }
        if let quote = mail.quote { Prose(Text(verbatim: "“\(quote)”")) }
        Button("Yes, add it to this case") { actions.change { try await model.center.confirm(mail.id, in: item.id, belongs: true) } }.buttonStyle(.main)
        Button("No, it’s something else") { actions.change { try await model.center.confirm(mail.id, in: item.id, belongs: false) } }.buttonStyle(.second)
        if showsMailLink { Button("Read the whole mail") { navigator.open(.mail(item.id, mail.id)) }.buttonStyle(.text) }
    }

    @ViewBuilder private func erased(_ id: CaseMail.ID) -> some View {
        quote(id)
        Headline("They say it’s all erased")
        Prose("They may keep invoices. If nothing else is missing, close the case.")
        Button("Close the case") { actions.close(as: .erased, because: id) }.buttonStyle(.main)
        mailLink(id)
        sorted(id)
        Button("They missed something") { actions.write(.answer, answering: id) }.buttonStyle(.underlined)
    }

    @ViewBuilder private func dataArrived(_ id: CaseMail.ID) -> some View {
        Headline("They sent your data")
        AttachmentList(item: item, mailID: id)
        Prose("Save what you want to keep, such as photos, before you erase the account.")
        Button("Now erase my data") { actions.eraseNow(because: id) }.buttonStyle(.main)
        Button("Keep the account and close") { actions.close(as: .dataReceived, because: id) }.buttonStyle(.second)
        if showsMailLink { Button("Read their mail") { navigator.open(.mail(item.id, id)) }.buttonStyle(.text) }
        Button("Something is missing") { actions.write(.answer, answering: id) }.buttonStyle(.text)
        sorted(id)
    }

    @ViewBuilder private func moreTime(_ id: CaseMail.ID) -> some View {
        let start = item.deliveredRequest?.date ?? item.createdAt
        let first = model.rules.lastDay(receivedAt: start), later = model.rules.lastDay(receivedAt: start, extensionMonths: 2)
        quote(id)
        Headline("They can extend once")
        Prose("A company may take up to two extra months for a complex request. It has to give a reason.")
        Button("Move the date to \(later.longDay)") { actions.change { try await model.center.extend(item.id, months: 2, announcedIn: id) } }.buttonStyle(.main)
        Button("Ask for a better reason") { actions.write(.answer, answering: id) }.buttonStyle(.second)
        Button("They said one month") { actions.change { try await model.center.extend(item.id, months: 1, announcedIn: id) } }.buttonStyle(.text)
        if showsMailLink { Button("Read their mail") { navigator.open(.mail(item.id, id)) }.buttonStyle(.text) }
        sorted(id)
        Block("New deadline") {
            VStack(alignment: .leading, spacing: 10) {
                Hairline().padding(.bottom, 6)
                DayBar(days: model.rules.daysLeft(until: later, from: start), gone: -model.rules.daysLeft(until: start, from: .now), firstDeadline: model.rules.daysLeft(until: first, from: start))
                DayLabels(start: Text(verbatim: start.shortDay), middle: Text("\(first.shortDay) was the first date"), end: Text(verbatim: later.shortDay))
            }
        }
    }

    /// Opening the link is up to the person: the app only shows where it leads.
    @ViewBuilder private func confirmAddress(_ id: CaseMail.ID) -> some View {
        quote(id)
        Headline("They want you to confirm your address")
        Prose("Opening their link shows that the request came from you. Check where it leads first.")
        LinkList(item: item, mailID: id)
        Button("I’ve opened the link") { actions.change { try await model.center.markHandled(id, in: item.id) } }.buttonStyle(.main)
        mailLink(id)
        sorted(id)
        Button("Write an answer") { actions.write(.answer, answering: id) }.buttonStyle(.text)
    }

    @ViewBuilder private func answer(_ id: CaseMail.ID, _ kind: ReplyKind) -> some View {
        quote(id)
        switch kind {
        case .asksForIdentity:
            Headline("You don’t have to send it")
            Prose("You wrote from the address they know. They can only ask for more if they have reasonable doubts about who you are.")
        case .pointsToForm:
            Headline("You don’t have to use their form")
            Prose("Your request is valid without their form. Using the form may be faster.")
        case .refuses:
            Headline("They want to keep part of it")
            Prose("That can apply to invoices. They have to name the law and say when they will delete the data.")
        default:
            Headline("They wrote to you")
            Prose("Read their mail and decide whether it needs an answer.")
        }
        Button(actions.answerTitle(kind)) { actions.write(.answer, answering: id) }.buttonStyle(.main)
        if kind == .refuses {
            Button("Accept and close") { actions.close(as: .refusalAccepted, because: id) }.buttonStyle(.second)
            if showsMailLink { Button("Read their mail") { navigator.open(.mail(item.id, id)) }.buttonStyle(.text) }
        } else {
            mailLink(id)
        }
        sorted(id)
        Button("I’ve dealt with this myself") { actions.change { try await model.center.markHandled(id, in: item.id) } }.buttonStyle(.text)
    }

    // MARK: Time

    @ViewBuilder private func waiting(until day: Date) -> some View {
        let left = model.rules.daysLeft(until: day, from: .now)
        if let last = item.mails.last, last.isOutgoing, last.kind != .request {
            Label { Text("\(last.event(in: item)), \(last.date.longDay)").type(.rowTitle) } icon: { Image(systemName: "checkmark").font(.system(size: 14, weight: .medium)) }
        }
        Hairline()
        if left > 0 { Headline("\(left) days left") } else { Headline("Due today") }
        if let clock = model.clock(of: item) {
            DayBar(days: clock.days, gone: clock.gone, firstDeadline: firstDeadline)
            DayLabels(start: Text("Sent \(clock.start.shortDay)"), middle: Text("Today"), end: Text("Due \(clock.end.shortDay)"))
        }
        Note("The app tells you when a reply comes or the time is up.")
    }

    /// Only drawn when the company got more time.
    private var firstDeadline: Int? {
        guard item.extensionMonths > 0, let start = item.deliveredRequest?.date else { return nil }
        return model.rules.daysLeft(until: model.rules.lastDay(receivedAt: start), from: start)
    }

    private var hasReply: Bool { item.mails.contains { $0.kind == .reply && $0.replyKind != .acknowledgement } }

    @ViewBuilder private var checked: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: "checkmark").font(.system(size: 14, weight: .medium)).accessibilityHidden(true)
            Text("Mailbox checked \(item.lastCheckedAt?.sinceNow ?? ""), with spam and trash. Nothing new from \(name).").type(.detail).fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var overdue: some View {
        let today = Date.now
        let notice = model.rules.end(ofLastDay: model.rules.graceEnds(after: today))
        let complaint = model.rules.end(ofLastDay: model.rules.graceEnds(after: notice))
        Hairline()
        if hasReply { Headline("Time is up") } else { Headline("No answer") }
        if let clock = model.clock(of: item) {
            DayBar(days: clock.days, gone: clock.days)
            DayLabels(start: Text(verbatim: clock.start.shortDay), middle: Text(marked: String(localized: "\(-model.rules.daysLeft(until: clock.end, from: today)) days late")), end: Text(verbatim: clock.end.shortDay))
        }
        checked
        Button("Write a reminder") { actions.write(.reminder) }.buttonStyle(.main)
        Button("They answered another way") { navigator.open(.markByHand(item.id)) }.buttonStyle(.text)
        Block("If they don’t answer") {
            RuledList {
                Row(Text(verbatim: today.longDay), Text("Reminder, with two more weeks"))
                Row(Text(verbatim: notice.longDay), Text("Final notice, with two more weeks"))
                Row(Text(verbatim: complaint.longDay), Text("Complaint to your authority, free of charge"))
            }
        }
        .padding(.top, 8)
    }

    @ViewBuilder private var finalNotice: some View {
        Chip(text: Text(verbatim: Date.now.longDay))
        Hairline()
        Headline("Still no answer")
        Prose("The final notice gives them until \(model.rules.graceEnds(after: .now).longDay) and says that you will complain to the authority after that.")
        checked
        Button("Write the final notice") { actions.write(.finalNotice) }.buttonStyle(.main)
        Button("Give them another week") { actions.change { try await model.center.giveMoreTime(item.id) } }.buttonStyle(.text)
    }

    @ViewBuilder private func closed(_ kind: CaseOutcome.Kind) -> some View {
        Hairline()
        switch kind {
        case .complaintFiled:
            Headline("With the authority")
            Prose("The authority writes to you about the result. This can take months.")
        case .dataReceived:
            Headline("You have your data")
            Prose("The company still has your account. You can ask it to erase everything at any time.")
        case .refusalAccepted:
            Headline("They kept part of it")
            Prose("You accepted their reasons.")
        case .withdrawn:
            Headline("Withdrawn")
            Prose("You closed this case. The company wasn’t told.")
        case .erased: EmptyView()
        }
        if let outcome = item.outcome {
            if let note = outcome.note, !note.isEmpty { Prose(Text(verbatim: note)) }
            Note("Closed on \(outcome.date.formatted(date: .long, time: .omitted))")
        }
    }
}

// MARK: Problems

/// A mail that didn't go out, or may not have.
private struct SendingProblem: View {
    @Environment(AppModel.self) private var model
    let item: PrivacyCase
    let mail: CaseMail

    var body: some View {
        if mail.delivery == .sending {
            Text(marked: String(localized: "The connection broke while sending")).type(.headline).drawsMarks().fixedSize(horizontal: false, vertical: true)
            Prose("Your mail may have gone out. Look in your Sent folder for “\(mail.subject)”.")
            Button("It’s there") { decide(.itWasSent) }.buttonStyle(.main)
            Button("It’s not there, send it again") { decide(.sendAgain) }.buttonStyle(.second)
            Button("Don’t send it") { decide(.discard) }.buttonStyle(.text)
            Note("The app never sends a request twice by itself.")
        } else if let alias = item.senderAddress {
            Text(marked: String(localized: "This mail wasn’t sent")).type(.headline).drawsMarks().fixedSize(horizontal: false, vertical: true)
            Prose("Your mail provider turned it down. It went out from \(alias), so the reason is most likely that address.")
            reason
            VStack(alignment: .leading, spacing: 14) {
                Hairline()
                Text("Keep the alias").type(.action)
                Prose("Allow \(alias) as a sender in your provider’s settings, then try again. \(item.company.name) won’t see your main address.")
                Button("Try again") { decide(.sendAgain) }.buttonStyle(.main)
            }
            if let main = model.accounts.first(where: { $0.id == item.mailboxID })?.address {
                VStack(alignment: .leading, spacing: 14) {
                    Hairline()
                    Text("Or use your main address").type(.action)
                    Prose("The letter still names \(alias) so they can find you. But \(item.company.name) will see \(main), and may ask if it’s really you.")
                    Button("Send from \(main)") { decide(.sendFromMailboxAddress) }.buttonStyle(.second)
                }
            }
            Button("Discard this mail") { decide(.discard) }.buttonStyle(.text)
        } else {
            Text(marked: String(localized: "This mail wasn’t sent")).type(.headline).drawsMarks().fixedSize(horizontal: false, vertical: true)
            Prose("Your mail provider turned it down.")
            reason
            Button("Try again") { decide(.sendAgain) }.buttonStyle(.main)
            Button("Discard this mail") { decide(.discard) }.buttonStyle(.text)
        }
    }

    @ViewBuilder private var reason: some View {
        if let failure = mail.failure { Note("Its answer: \(failure)") }
    }

    private func decide(_ decision: RequestCenter.SendingDecision) {
        Task {
            guard await model.perform({ try await model.center.resolveSending(mail.id, in: item.id, decision) }) else { return }
            if decision == .sendAgain || decision == .sendFromMailboxAddress { await model.send() }
        }
    }
}

/// The request came back: other addresses to try.
private struct BounceView: View {
    @Environment(AppModel.self) private var model
    let item: PrivacyCase
    let bounce: CaseMail.ID
    @State private var found: [PrivacyContactFinder.Contact]?
    @State private var chosen: String?
    @State private var typed = ""
    @State private var isTyping = false

    private var address: String? { isTyping ? (EmailAddress.isValid(typed) ? typed : nil) : chosen }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(marked: String(localized: "Your mail came back")).type(.headline).drawsMarks().fixedSize(horizontal: false, vertical: true)
            Prose("\(item.company.email) doesn’t take mail. Your request never arrived, so the month hasn’t started.")
            Block("Other addresses on their website") {
                RuledList {
                    if let found {
                        if found.isEmpty { Row(Text("None found"), Text("Look for “privacy” on their website, and type the address here.")) }
                        ForEach(found.prefix(4), id: \.self) { contact in
                            ChoiceRow(title: Text(verbatim: contact.email), detail: Text("Found on \(ContactView.short(contact.page))"), isOn: !isTyping && chosen == contact.email) {
                                chosen = contact.email
                                isTyping = false
                            }
                        }
                    } else {
                        Busy(text: "Looking on their website")
                    }
                    if isTyping {
                        FieldBox(label: "Another address") { TextField(text: $typed) { EmptyView() }.typedExactly(isAddress: true) }
                    } else {
                        Button { isTyping = true } label: { Text("Type another address") }.buttonStyle(.adding)
                    }
                }
            }
            Button("Send the request there") {
                guard let address else { return }
                Task {
                    guard await model.perform({ try await model.center.correctAddress(address, for: item.id, bounce: bounce) }) else { return }
                    await model.send()
                }
            }
            .buttonStyle(.main)
            .disabled(address == nil)
        }
        .task {
            let contacts = await model.contacts(for: item.company.domain)
            found = contacts.filter { $0.email.caseInsensitiveCompare(item.company.email) != .orderedSame }
            chosen = found?.first?.email
        }
    }
}

// MARK: Complaint

/// The authority that can help, and what is in the file for it.
private struct ComplaintStep: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    let item: PrivacyCase

    private var mails: Int { item.mails.count { !$0.needsConfirmation && $0.delivery != .queued && $0.delivery != .failed } }

    var body: some View {
        Chip(text: Text(verbatim: Date.now.longDay))
        Hairline()
        Headline("You can complain now")
        Prose("Your data protection authority can order \(item.company.name) to act. A complaint is free. The app puts the letter and all mails into one file.")
        AuthorityBlock()
        Block("In the file") {
            RuledList {
                Row(Text("The complaint letter"), Text("With your details and theirs"))
                Row(Text("What happened, day by day"), Text("\(mails) entries"))
                Row(Text("Every mail in full"), Text("\(mails) mails"))
            }
        }
        Button("Look at the file") { navigator.open(.complaint(item.id)) }.buttonStyle(.main)
        Button("Give them another week") {
            CaseActions(model: model, navigator: navigator, item: item).change { try await model.center.giveMoreTime(item.id) }
        }
        .buttonStyle(.text)
    }
}

/// The person's data protection authority, and the choice of it where a country has several.
struct AuthorityBlock: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let isGerman = model.settings.countryCode == "de"
        Block("Your authority") {
            RuledList {
                if isGerman {
                    MenuRow(title: Text("State you live in"), value: GermanState.name(ofAuthority: model.settings.authorityID) ?? String(localized: "Choose")) {
                        ForEach(GermanState.all, id: \.code) { state in
                            Button(state.name) { choose(Authority.germanStates[state.code]) }
                        }
                    }
                } else if model.authorities.count > 1 {
                    MenuRow(title: Text("Authority"), value: model.authority == nil ? String(localized: "Choose") : "") {
                        ForEach(model.authorities) { authority in Button(authority.name) { choose(authority.id) } }
                    }
                }
                if let authority = model.authority {
                    Row(Text(verbatim: authority.name), authority.form == nil ? Text("Takes complaints by mail or letter") : Text("Has a complaint form online"))
                }
            }
            if isGerman { Note("Germany has one authority per state.") }
        }
    }

    private func choose(_ id: Authority.ID?) {
        var settings = model.settings
        settings.authorityID = id
        Task { await model.save(settings) }
    }
}
