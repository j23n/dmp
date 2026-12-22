import Engine
import Letters
import Model
import SwiftUI

#if os(iOS)
/// The last look before requests go out.
struct ReviewView: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator

    private func requests(_ right: PrivacyRight) -> [PreparedRequest] { model.review.filter { $0.privacyCase.right == right } }

    var body: some View {
        VStack(spacing: 0) {
            PageBar(way: WayBack(title: "Cancel", hasArrow: false) { navigator.path = [] }) { EmptyView() }
            // A list, because only its rows can be swiped.
            List {
                Group {
                    if let problem = model.reviewProblem { failure(problem) } else { content }
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .environment(\.defaultMinListRowHeight, 1)
            if model.reviewProblem == nil {
                Button("Send \(model.review.count) requests") { navigator.question = .send }
                    .buttonStyle(.main)
                    .padding(.horizontal, Metric.margin)
                    .padding(.top, 8)
                    .padding(.bottom, 28)
            }
        }
        .frame(maxWidth: Metric.column + 2 * Metric.margin)
        .frame(maxWidth: .infinity)
        .foregroundStyle(.ink)
        .background { Rectangle().fill(.page).ignoresSafeArea() }
        .onChange(of: model.review.isEmpty) { _, isEmpty in
            // The last request was left out.
            if isEmpty, !model.isSending { navigator.path = [] }
        }
    }

    @ViewBuilder private func failure(_ problem: String) -> some View {
        QuestionCard(question: Text("That didn’t work"), explanation: Text(verbatim: problem)) {
            if model.settings.fullName.isEmpty { Actions { Button("Enter your name") { navigator.replace(with: .yourDetails) }.buttonStyle(.main) } }
        }
        .padding(.horizontal, Metric.margin)
    }

    @ViewBuilder private var content: some View {
        ScreenTitle("\(model.review.count) requests to check").padding(.top, 6).padding(.horizontal, Metric.margin)
        head(Text("In every letter"))
        Button { navigator.open(.yourDetails) } label: {
            Row(Text(verbatim: model.settings.fullName), Text("Your name. Address and language are set per company."), opens: true)
        }
        .buttonStyle(.row)
        .modifier(CardRow(isFirst: true, isLast: true))
        if !requests(.erasure).isEmpty {
            head(Text("Erase my data: \(requests(.erasure).count)"))
            rows(requests(.erasure))
            Note("Tap a request to read or change it. Swipe to leave it for later.").padding(.top, 8).padding(.horizontal, Metric.margin)
        }
        if !requests(.access).isEmpty {
            head(Text("Send me my data: \(requests(.access).count)"))
            rows(requests(.access))
        }
    }

    private func head(_ title: Text) -> some View { SectionHead(title).padding(.top, 20).padding(.bottom, 8).padding(.horizontal, Metric.margin) }

    private func rows(_ requests: [PreparedRequest]) -> some View {
        ForEach(requests) { request in
            Button { navigator.open(.letter(request.id)) } label: {
                Row(title: Text(verbatim: request.item.companyName), detail: Text(verbatim: model.senderAddress(of: request)), opens: true, isName: true) {
                    Chip(text: Text(verbatim: request.privacyCase.language.title))
                }
            }
            .buttonStyle(.row)
            .modifier(CardRow(isFirst: request.id == requests.first?.id, isLast: request.id == requests.last?.id))
            .swipeActions { Button("Another day") { model.leaveOut(request.id) }.tint(.ink) }
            .contextMenu { Button("Leave it for another day") { model.leaveOut(request.id) } }
        }
    }
}

/// A row of a list as a part of a white card. The list's own cards have rounder corners than all others.
private struct CardRow: ViewModifier {
    var isFirst: Bool
    var isLast: Bool

    func body(content: Content) -> some View {
        let top = isFirst ? Metric.cardCorner : 0, bottom = isLast ? Metric.cardCorner : 0
        content
            .padding(.horizontal, Metric.inset)
            .overlay(alignment: .top) { if !isFirst { Hairline().padding(.horizontal, Metric.inset) } }
            .background(.paper, in: .rect(topLeadingRadius: top, bottomLeadingRadius: bottom, bottomTrailingRadius: bottom, topTrailingRadius: top))
            .padding(.horizontal, Metric.margin)
    }
}

/// One letter, to read and change before it goes out.
struct LetterView: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    let id: QueueItem.ID
    @State private var isEditing = false

    var body: some View {
        if let request = model.review.first(where: { $0.id == id }) {
            Page(way: .to("Review"), title: request.item.companyName) {
                Button(isEditing ? "Done" : "Edit") { isEditing.toggle() }.buttonStyle(.bar).padding(.trailing, 10)
            } content: {
                ListCard {
                    ValueRow(label: "To", value: request.privacyCase.company.email)
                    addressMenu(request)
                }
                LanguageSwitch(language: request.privacyCase.language) { language in Task { await model.change(language, of: id) } }
                Note("Changing the address or the language discards your edits.")
                Card { LetterText(letter: request.letter, isEditing: $isEditing) { model.changeLetter($0, of: id) } }
            } footer: {
                Button("Don’t send this one") {
                    navigator.back()
                    model.leaveOut(id)
                }
                .buttonStyle(.text)
            }
        } else {
            Page(.to("Review")) { EmptyView() }
        }
    }

    private func addressMenu(_ request: PreparedRequest) -> some View {
        Menu {
            ForEach(model.addressOptions(for: request.item)) { option in
                Button(option.address) { Task { await model.change(address: option.address, of: id) } }
            }
        } label: {
            HStack(spacing: 8) {
                Text("From").foregroundStyle(.quiet)
                Spacer()
                Text(verbatim: model.senderAddress(of: request)).lineLimit(1)
                Chevron(down: true)
            }
            .type(.value)
            .padding(.vertical, 12)
            .contentShape(.rect)
        }
        .menuStyle(.button)
        .buttonStyle(.row)
        .menuIndicator(.hidden)
    }
}

/// The requests on their way out, one after the other.
struct SendingView: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    @State private var isStopping = false

    var body: some View {
        Page {
            ScreenTitle("Sending \(min(model.sentOfBatch + 1, model.batch.count)) of \(model.batch.count)")
            Prose("Each company gets its own mail, a few seconds apart, so your provider doesn’t take it for spam.", isQuiet: true)
            ListCard {
                ForEach(model.batch) { outgoing in
                    let state = model.state(of: outgoing)
                    Row(title: Text(verbatim: outgoing.name), detail: state.text, isName: true) {
                        Image(systemName: state.symbol).font(.system(size: 17, weight: .medium)).foregroundStyle(state.isWaiting ? Color.quiet : Color.ink).accessibilityHidden(true)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        } footer: {
            Button("Hide, keep sending") { navigator.go(to: .cases) }.buttonStyle(.second)
            StopSendingButton(isStopping: $isStopping)
        }
        .leavesWhenSent(isStopping: isStopping)
    }
}
#endif

/// Stops a batch after the mail that is going out.
struct StopSendingButton: View {
    @Environment(AppModel.self) private var model
    @Binding var isStopping: Bool

    var body: some View {
        if isStopping {
            Busy(text: "Stopping. The rest goes back to the queue.")
        } else {
            Button("Stop after this one") {
                isStopping = true
                Task { await model.stopSending() }
            }
            .buttonStyle(.text)
        }
    }
}

extension AppModel {
    private func mail(of outgoing: Outgoing) -> CaseMail? { cases.first { $0.id == outgoing.id }?.mails.first { $0.kind == .request } }

    var sentOfBatch: Int { batch.count { mail(of: $0)?.delivery == .sent } }

    /// How far one request of a batch is.
    func state(of outgoing: Outgoing) -> (text: Text, symbol: String, isWaiting: Bool) {
        let mail = mail(of: outgoing)
        return switch mail?.delivery {
        case .sent, .received: (Text("Sent, \(mail?.date.formatted(date: .omitted, time: .shortened) ?? "")"), "checkmark", false)
        case .sending: (Text("Sending now"), "paperplane", false)
        case .failed: (Text("Not sent"), "exclamationmark", false)
        case .queued: (Text("Waiting"), "clock", true)
        case nil: (Text("Back in the queue"), "arrow.uturn.backward", false)
        }
    }
}

private struct LeavesWhenSent: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    let isStopping: Bool

    func body(content: Content) -> some View {
        content.onChange(of: model.isSending, initial: true) { _, isSending in
            guard !isSending else { return }
            let sent = model.sentOfBatch
            if sent > 0 { navigator.path = [.sent(sent)] } else { navigator.go(to: isStopping ? .queue : .cases) }
        }
    }
}

extension View {
    /// Goes on when the batch is out, or was stopped.
    func leavesWhenSent(isStopping: Bool) -> some View { modifier(LeavesWhenSent(isStopping: isStopping)) }
}

/// A letter as it's sent, or in a field to change it. Tapping the text opens the field.
struct LetterText: View {
    var letter: Letter
    @Binding var isEditing: Bool
    var change: (Letter) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if isEditing {
                TextField(text: Binding { letter.subject } set: { change(Letter(subject: $0, body: letter.body)) }, axis: .vertical) { Text("Subject") }
                    .textFieldStyle(.plain).type(.cardTitle)
                // The text gives the field its height.
                Text(verbatim: letter.body + "\n").type(.body).opacity(0).accessibilityHidden(true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .overlay {
                        TextEditor(text: Binding { letter.body } set: { change(Letter(subject: letter.subject, body: $0)) })
                            .type(.body).scrollContentBackground(.hidden).scrollDisabled(true).padding(.horizontal, -5).padding(.vertical, Self.editorInset)
                            .accessibilityLabel("Letter")
                    }
            } else {
                Text(verbatim: letter.subject).type(.cardTitle)
                ForEach(Array(letter.body.components(separatedBy: "\n\n").enumerated()), id: \.offset) { _, paragraph in
                    Text(verbatim: paragraph).type(.body).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
        .onTapGesture { isEditing = true }
        .accessibilityAction(named: Text("Change the text")) { isEditing = true }
    }

    /// UIKit's text view starts its text below its top edge.
    private static var editorInset: CGFloat {
        #if os(macOS)
        0
        #else
        -8
        #endif
    }
}

/// What happens now that the requests are sent.
struct SentView: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    let count: Int

    private var lastDay: Date { model.rules.lastDay(receivedAt: .now) }
    private var days: Int { model.rules.daysLeft(until: lastDay, from: .now) }
    private var until: Text { Text("They have until \(lastDay.formatted(.dateTime.weekday(.wide).day().month(.wide)))") }

    #if os(macOS)
    var body: some View {
        Page(title: String(localized: "\(count) requests sent")) {
            QuestionCard(
                question: until,
                explanation: Text("Replies come to your mailbox as usual, and the app keeps its own copy. If a company doesn’t answer, you get a reminder to send on day \(days + 1)."), needsYou: false
            ) {
                Actions { buttons }
            }
        }
    }
    #else
    var body: some View {
        Page {
            ScreenTitle("\(count) requests sent").padding(.top, 20)
            Card(spacing: 14) {
                until.type(.cardTitle)
                DayBar(start: Text("Today"), end: Text(verbatim: lastDay.longDay))
            }
            ListCard {
                next("Replies come to your mailbox as usual. The app keeps its own copy of each one.")
                next("Some companies ask questions first. The app drafts your answer, and you approve it.")
                next("If a company doesn’t answer, you get a reminder to send on day \(days + 1).")
            }
        } footer: {
            buttons
        }
    }

    private func next(_ text: LocalizedStringKey) -> some View { Prose(text).padding(.vertical, 12) }
    #endif

    @ViewBuilder private var buttons: some View {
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
            Button("Without notifications") { navigator.go(to: .cases) }.buttonStyle(.text)
        }
    }
}
