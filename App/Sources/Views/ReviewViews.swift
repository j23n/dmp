import Engine
import Letters
import Model
import SwiftUI

/// The last look before requests go out. On a wide screen it's the list next to the open letter.
struct ReviewView: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    @Environment(\.isWide) private var isWide
    var selected: QueueItem.ID?

    private func requests(_ right: PrivacyRight) -> [PreparedRequest] { model.review.filter { $0.privacyCase.right == right } }

    var body: some View {
        VStack(spacing: 0) {
            PageBar(way: WayBack(title: "Cancel", hasArrow: false) { navigator.path = [] }) { EmptyView() }
            // A list, because only its rows can be swiped.
            List {
                Group {
                    if let problem = model.reviewProblem { failure(problem) } else { content }
                }
                .listRowInsets(EdgeInsets(top: 0, leading: margin, bottom: 0, trailing: margin))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.paper)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .environment(\.defaultMinListRowHeight, 1)
        }
        .foregroundStyle(.ink)
        .background { Rectangle().fill(.paper).ignoresSafeArea() }
        .onChange(of: model.review.isEmpty) { _, isEmpty in
            // The last request was left out.
            if isEmpty, !model.isSending { navigator.path = [] }
        }
    }

    private var margin: CGFloat { isWide ? 16 : Metric.margin }

    @ViewBuilder private func failure(_ problem: String) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Headline("That didn’t work")
            Prose(Text(verbatim: problem))
            if model.settings.fullName.isEmpty { Button("Enter your name") { navigator.replace(with: .yourDetails) }.buttonStyle(.main) }
        }
    }

    @ViewBuilder private var content: some View {
        Text("\(model.review.count) requests to check").type(.display(isWide ? 26 : 36)).padding(.bottom, 24).padding(.top, 8).accessibilityAddTraits(.isHeader)
        if !isWide {
            Text("In every letter").type(.sectionHead).padding(.bottom, 8).accessibilityAddTraits(.isHeader)
            RuledList {
                Row(Text(verbatim: model.settings.fullName), Text("Your name. Address and language are set per company."))
            }
            .padding(.bottom, 24)
        }
        if !requests(.erasure).isEmpty {
            head(Text("Erase my data: \(requests(.erasure).count)"))
            rows(requests(.erasure))
        }
        if !isWide {
            Note("Tap one to read or change it. Each one goes out from the address that company knows, in its own language. Swipe a row to leave it for another day.")
                .padding(.bottom, 24)
        }
        if !requests(.access).isEmpty {
            head(Text("Send me my data: \(requests(.access).count)"))
            rows(requests(.access))
        }
        if !isWide {
            Button("Send \(model.review.count) requests") { navigator.question = .send }.buttonStyle(.main).padding(.vertical, 8)
        }
    }

    private func head(_ title: Text) -> some View { title.type(.sectionHead).padding(.bottom, 8).accessibilityAddTraits(.isHeader) }

    @ViewBuilder private func rows(_ requests: [PreparedRequest]) -> some View {
        Rule()
        ForEach(requests) { request in
            VStack(spacing: 0) {
                if request.id != requests.first?.id { Hairline() }
                Button { if isWide { navigator.replace(with: .letter(request.id)) } else { navigator.open(.letter(request.id)) } } label: { row(request) }
                    .buttonStyle(.row)
            }
            .swipeActions {
                Button("Another day") { model.leaveOut(request.id) }.tint(.ink)
            }
            .contextMenu { Button("Leave it for another day") { model.leaveOut(request.id) } }
            .listRowBackground(isWide && request.id == selected ? Color.ink : Color.paper)
        }
        Rule().padding(.bottom, 12)
    }

    @ViewBuilder private func row(_ request: PreparedRequest) -> some View {
        let isOpen = isWide && request.id == selected
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: request.item.companyName).type(.display(isWide ? 21 : 24)).lineLimit(1).minimumScaleFactor(0.5)
                Text("from \(model.senderAddress(of: request))").type(.detail).foregroundStyle(isOpen ? Color.paper : Color.quiet).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !isWide {
                Chip(text: Text(verbatim: request.privacyCase.language.title))
                Chevron()
            }
        }
        .padding(.vertical, 11)
        .foregroundStyle(isOpen ? Color.paper : Color.ink)
    }
}

/// One letter, to read and change before it goes out.
struct LetterView: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    @Environment(\.isWide) private var isWide
    let id: QueueItem.ID
    @State private var isEditing = false

    var body: some View {
        if let request = model.review.first(where: { $0.id == id }) {
            Page(way: isWide ? nil : .to("Review"), title: isWide ? nil : request.item.companyName, spacing: 20) {
                if isWide { EmptyView() } else { editButton }
            } content: {
                if isWide { wideHead(request) } else { head(request) }
                Rule()
                LetterText(letter: request.letter, isEditing: isEditing) { model.changeLetter($0, of: id) }
            } footer: {
                if !isWide { leaveOut }
            }
        } else {
            Page(.to("Review")) { EmptyView() }
        }
    }

    private var editButton: some View {
        Button(isEditing ? "Done" : "Edit") { isEditing.toggle() }.buttonStyle(.underlined)
    }

    private var leaveOut: some View {
        Button("Don’t send this one") {
            if !isWide { navigator.back() }
            model.leaveOut(id)
        }
        .buttonStyle(.underlined)
    }

    @ViewBuilder private func head(_ request: PreparedRequest) -> some View {
        RuledList {
            ValueRow(label: "To", value: request.privacyCase.company.email)
            addressMenu(request)
        }
        language(request)
        Note("Changing the address or the language writes the letter again. Your own edits are lost.")
    }

    @ViewBuilder private func wideHead(_ request: PreparedRequest) -> some View {
        HStack(alignment: .center, spacing: 16) {
            NameTitle(name: request.item.companyName)
            leaveOut
            Button("Send \(model.review.count) requests") { navigator.question = .send }.buttonStyle(BlockStyle(kind: .main, fills: false))
        }
        RuledList {
            ValueRow(label: "To", value: request.privacyCase.company.email)
            addressMenu(request)
        }
        HStack(spacing: 16) {
            language(request).frame(width: 240)
            Note("Changing the address or the language writes the letter again, so your own edits are lost.")
            Spacer()
            editButton
        }
    }

    private func language(_ request: PreparedRequest) -> some View {
        LanguageSwitch(language: request.privacyCase.language) { language in Task { await model.change(language, of: id) } }
    }

    private func addressMenu(_ request: PreparedRequest) -> some View {
        Menu {
            ForEach(model.addressOptions(for: request.item)) { option in
                Button(option.address) { Task { await model.change(address: option.address, of: id) } }
            }
        } label: {
            HStack(spacing: 8) {
                Text("From").type(.detail).foregroundStyle(.quiet)
                Spacer()
                Text(verbatim: model.senderAddress(of: request)).type(TypeStyle(size: 15, weight: 700, relativeTo: .subheadline)).lineLimit(1)
                Chevron(down: true)
            }
            .padding(.vertical, 11)
            .contentShape(.rect)
        }
        .menuStyle(.button)
        .buttonStyle(.row)
        .menuIndicator(.hidden)
    }
}

/// A letter as it's sent, or in a field to change it.
struct LetterText: View {
    var letter: Letter
    var isEditing: Bool
    var change: (Letter) -> Void

    var body: some View {
        if isEditing {
            VStack(alignment: .leading, spacing: 14) {
                TextField(text: Binding { letter.subject } set: { change(Letter(subject: $0, body: letter.body)) }, axis: .vertical) { Text("Subject") }
                    .textFieldStyle(.plain).type(.sectionHead).padding(12).overlay { Rectangle().strokeBorder(.ink, lineWidth: 2) }
                TextEditor(text: Binding { letter.body } set: { change(Letter(subject: letter.subject, body: $0)) })
                    .type(.body).scrollContentBackground(.hidden).padding(8).frame(minHeight: 420).overlay { Rectangle().strokeBorder(.ink, lineWidth: 2) }
                    .accessibilityLabel("Letter")
            }
        } else {
            VStack(alignment: .leading, spacing: 14) {
                Text(verbatim: letter.subject).type(.sectionHead)
                ForEach(Array(letter.body.components(separatedBy: "\n\n").enumerated()), id: \.offset) { _, paragraph in
                    Text(verbatim: paragraph).type(.body).fixedSize(horizontal: false, vertical: true)
                }
            }
            .textSelection(.enabled)
        }
    }
}

/// The requests on their way out, one after the other.
struct SendingView: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    @State private var isStopping = false

    private func mail(of outgoing: AppModel.Outgoing) -> CaseMail? {
        model.cases.first { $0.id == outgoing.id }?.mails.first { $0.kind == .request }
    }

    private var sent: Int { model.batch.count { mail(of: $0)?.delivery == .sent } }

    var body: some View {
        Page {
            ScreenTitle("Sending \(min(sent + 1, model.batch.count)) of \(model.batch.count)")
            Prose("Each company gets its own mail, a few seconds apart, so your provider doesn’t take it for spam.", isQuiet: true)
            RuledList {
                ForEach(model.batch) { outgoing in
                    let state = state(of: mail(of: outgoing))
                    HStack(spacing: 12) {
                        NameRow(name: outgoing.name, detail: state.text)
                        Image(systemName: state.symbol).font(.system(size: 17, weight: .heavy)).accessibilityHidden(true)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        } footer: {
            Button("Hide, keep sending") { navigator.go(to: .cases) }.buttonStyle(.second)
            if isStopping {
                Busy(text: "Stopping. The rest goes back to the queue.")
            } else {
                Button("Stop after this one") {
                    isStopping = true
                    Task { await model.stopSending() }
                }
                .buttonStyle(.underlined)
            }
        }
        .onChange(of: model.isSending, initial: true) { _, isSending in
            guard !isSending else { return }
            if sent > 0 { navigator.path = [.sent(sent)] } else { navigator.go(to: isStopping ? .queue : .cases) }
        }
    }

    private func state(of mail: CaseMail?) -> (text: Text, symbol: String) {
        switch mail?.delivery {
        case .sent, .received: (Text("Sent, \(mail?.date.formatted(date: .omitted, time: .shortened) ?? "")"), "checkmark")
        case .sending: (Text("Sending now"), "paperplane")
        case .failed: (Text("Not sent"), "exclamationmark")
        case .queued: (Text("Waiting"), "clock")
        case nil: (Text("Back in the queue"), "arrow.uturn.backward")
        }
    }
}

/// What happens now that the requests are out.
struct SentView: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    let count: Int

    private var lastDay: Date { model.rules.lastDay(receivedAt: .now) }
    private var days: Int { model.rules.daysLeft(until: lastDay, from: .now) }

    var body: some View {
        Page {
            Text("\(count) requests are out").type(.display(54)).minimumScaleFactor(0.6).padding(.top, 20).accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 14) {
                Rule()
                Text("They have until \(lastDay.formatted(.dateTime.weekday(.wide).day().month(.wide)))").type(.bigHead)
                DayBar(days: days, gone: 0)
                DayLabels(start: Text("Today"), end: Text(verbatim: lastDay.formatted(.dateTime.day().month(.wide))))
            }
            VStack(alignment: .leading, spacing: 14) {
                next("Replies come to your mailbox as usual. The app keeps its own copy of each one.")
                next("Some companies ask questions first. The app drafts your answer, and you approve it.")
                next("If one stays silent, you get a reminder to send on day \(days + 1).")
            }
        } footer: {
            if model.settings.sendsNotifications {
                Button("See your cases") { navigator.go(to: .cases) }.buttonStyle(.main)
            } else {
                Button("Tell me when something needs me") {
                    Task {
                        await model.setNotifications(true)
                        navigator.go(to: .cases)
                    }
                }
                .buttonStyle(.main)
                Button("Without notifications") { navigator.go(to: .cases) }.buttonStyle(.underlined)
            }
        }
    }

    private func next(_ text: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Rule()
            Text(text).type(TypeStyle(size: 17, weight: 500, leading: 4)).fixedSize(horizontal: false, vertical: true)
        }
    }
}
