import Engine
import Mail
import Model
import SwiftUI

/// What the case needs now, with the buttons to do it.
struct NextStepView: View {
    @Environment(AppModel.self) private var model
    let item: PrivacyCase
    let step: NextStep
    let open: (CaseView.Sheet) -> Void
    @State private var correctedAddress = ""
    @State private var isPreparing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(StepText.short(step, rules: model.rules)).font(.headline)
            content
        }
        .padding(.vertical, 4)
        .disabled(isPreparing)
    }

    @ViewBuilder private var content: some View {
        switch step {
        case .send:
            Text("It goes out as soon as there is a connection.").foregroundStyle(.secondary)
            button("Send now") { await model.send() }
        case .resolveSending(let id):
            if model.isSending { ProgressView() } else { sendingProblem(id) }
        case .confirmMatch(let id):
            if let mail = item[mail: id] {
                Text("“\(mail.subject)” came from \(mail.from), but doesn't name your request.").foregroundStyle(.secondary)
                Button("Read the mail") { open(.mail(mail)) }.buttonStyle(.borderless)
                HStack {
                    button("It belongs here") { await change { try await model.center.confirm(id, in: item.id, belongs: true) } }
                    button("Something else", isMain: false) { await change { try await model.center.confirm(id, in: item.id, belongs: false) } }
                }
            }
        case .correctAddress(let id):
            Text("Mail to \(item.company.email) came back. Look for the right address in the company's privacy notice.").foregroundStyle(.secondary)
            TextField("Privacy contact", text: $correctedAddress, prompt: Text(verbatim: "privacy@example.org")).autocorrectionDisabled()
            button("Send it there") {
                await change { try await model.center.correctAddress(correctedAddress, for: item.id, bounce: id) }
                await model.send()
            }
            .disabled(!EmailAddress.isValid(correctedAddress))
        case .labelReply(let id):
            if let mail = item[mail: id] {
                Text("What does the company say?").foregroundStyle(.secondary)
                Button("Read the reply") { open(.mail(mail)) }.buttonStyle(.borderless)
                labelMenu(id)
            }
        case .confirmOutcome(let id):
            reply(id)
            button(item.right == .erasure ? "My data is erased" : "I have my data") {
                await change { try await model.center.close(item.id, as: item.right == .erasure ? .erased : .dataReceived, because: id) }
            }
            labelMenu(id)
        case .confirmExtension(let id):
            reply(id)
            Text("A company can add up to two months when a request is complex. It has to give you the reason.").foregroundStyle(.secondary)
            HStack {
                button("1 more month") { await change { try await model.center.extend(item.id, months: 1, announcedIn: id) } }
                button("2 more months") { await change { try await model.center.extend(item.id, months: 2, announcedIn: id) } }
            }
            button("Ask for the reason", isMain: false) { await compose(.answer, answering: id) }
            labelMenu(id)
        case .answer(let id, let kind):
            reply(id)
            advice(kind)
            button("Write an answer") { await compose(.answer, answering: id) }
            button("No answer needed", isMain: false) { await change { try await model.center.markHandled(id, in: item.id) } }
            if kind == .refuses {
                button("Accept the refusal", isMain: false) { await change { try await model.center.close(item.id, as: .refusalAccepted, because: id) } }
            }
            labelMenu(id)
        case .wait(let day):
            Text("The company has until \(day.formatted(date: .long, time: .omitted)). The app watches for its reply and tells you when time is up.").foregroundStyle(.secondary)
        case .checkMailbox:
            Text("Before you send a reminder, the app makes sure there is no reply.").foregroundStyle(.secondary)
            button("Check the mailbox") { await model.check() }
        case .sendReminder:
            Text("The company is out of time, and your request is not settled.").foregroundStyle(.secondary)
            button("Write a reminder") { await compose(.reminder) }
        case .sendFinalNotice:
            Text("The company didn't react to your reminder either.").foregroundStyle(.secondary)
            button("Write a final notice") { await compose(.finalNotice) }
        case .prepareComplaint:
            Text("You can complain to your data protection authority for free. The app puts the letter and all mails into one file.").foregroundStyle(.secondary)
            Button("Prepare the complaint") { open(.complaint) }.buttonStyle(.borderedProminent)
        case .closed:
            if let outcome = item.outcome {
                Text("Closed on \(outcome.date.formatted(date: .long, time: .omitted)).").foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Parts

    @ViewBuilder private func sendingProblem(_ id: CaseMail.ID) -> some View {
        if let mail = item[mail: id] {
            if mail.delivery == .failed {
                Text("The mail server refused it: \(mail.failure ?? "")").foregroundStyle(.secondary)
            } else {
                Text("The connection broke while the mail was on its way, so it may have gone out. Look into your Sent folder.").foregroundStyle(.secondary)
                button("It was sent") { await change { try await model.center.resolveSending(id, in: item.id, .itWasSent) } }
            }
            button("Send it again", isMain: mail.delivery == .failed) {
                await change { try await model.center.resolveSending(id, in: item.id, .sendAgain) }
                await model.send()
            }
            button("Discard it", isMain: false) { await change { try await model.center.resolveSending(id, in: item.id, .discard) } }
        }
    }

    @ViewBuilder private func reply(_ id: CaseMail.ID) -> some View {
        if let mail = item[mail: id] {
            Button("Read the reply") { open(.mail(mail)) }.buttonStyle(.borderless)
            if mail.labeledBy == .model {
                Label("Sorted by the on-device model. Check that it's right.", systemImage: "sparkles").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func labelMenu(_ id: CaseMail.ID) -> some View {
        Menu(item[mail: id]?.replyKind == nil ? "Choose" : "It says something else") {
            ForEach(ReplyKind.allCases, id: \.self) { kind in
                Button(kind.title) { Task { await change { try await model.center.label(id, in: item.id, as: kind) } } }
            }
        }
        .fixedSize()
    }

    private func advice(_ kind: ReplyKind) -> some View {
        Text(kind == .asksForIdentity ? "You rarely have to send a copy of your ID. The draft offers simpler ways to prove who you are."
            : kind == .pointsToForm ? "You don't have to use a form. The draft says so. If the form is quick, using it may be faster."
            : kind == .refuses ? "The company has to give reasons. The draft asks for them."
            : "Read the reply and decide whether it needs an answer.")
            .foregroundStyle(.secondary)
    }

    @ViewBuilder private func button(_ title: LocalizedStringKey, isMain: Bool = true, _ action: @escaping () async -> Void) -> some View {
        let button = Button(title) {
            isPreparing = true
            Task {
                await action()
                isPreparing = false
            }
        }
        if isMain { button.buttonStyle(.borderedProminent) } else { button.buttonStyle(.bordered) }
    }

    private func change(_ work: () async throws -> Void) async { await model.perform(work) }

    private func compose(_ kind: CaseMail.Kind, answering id: CaseMail.ID? = nil) async {
        do { open(.compose(try await model.center.draft(kind, for: item.id, answering: id))) } catch { model.report(error) }
    }
}
