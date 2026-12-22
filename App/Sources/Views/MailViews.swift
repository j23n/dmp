import Engine
import Letters
import Mail
import Model
import PhotosUI
import QuickLook
import SwiftUI

/// A company's mail below the question it raises, without the mail it answers.
struct TheirMail: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    @Environment(\.openURL) private var openURL
    let item: PrivacyCase
    let mail: CaseMail
    @State private var message: MIMEMessage?
    @State private var isMissing = false
    @State private var showsQuote = false

    var body: some View {
        Card(spacing: 8) {
            head.type(.note).foregroundStyle(.quiet)
            if mail.needsConfirmation { Text(verbatim: mail.subject).type(.name) }
            if let message {
                Text(verbatim: showsQuote ? message.text : Self.compact(message.newText)).type(.body).lineLimit(Self.lines).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                buttons(message)
            } else if isMissing {
                Prose("The app’s copy of this mail is missing.", isQuiet: true)
            } else {
                Busy(text: "Opening the mail")
            }
        }
        .task(id: mail.id) {
            message = await model.center.contents(of: mail.id, in: item.id)
            isMissing = message == nil
        }
    }

    private var head: Text {
        if mail.needsConfirmation { return Text("From \(mail.from), \(mail.date.longDay)") }
        #if os(macOS)
        let day = mail.date.formatted(.dateTime.day().month(.wide).hour().minute())
        #else
        let day = mail.date.longDay
        #endif
        return mail.foundInSpam ? Text("Their mail, \(day), from your spam folder") : Text("Their mail, \(day)")
    }

    /// Blank lines go: the whole mail is one tap away.
    private static func compact(_ text: String) -> String { text.replacing(#/\n\s*\n/#, with: "\n") }

    #if os(macOS)
    private static let lines: Int? = nil

    private func buttons(_ message: MIMEMessage) -> some View {
        HStack(spacing: 16) {
            if message.newText != message.text { Button(showsQuote ? "Hide quoted text" : "Show quoted text") { showsQuote.toggle() } }
            Button("Open the original") { openURL(model.originalURL(of: mail, in: item)) }
        }
        .buttonStyle(.underlined)
        .padding(.vertical, -4)
    }
    #else
    private static let lines: Int? = 12

    private func buttons(_ message: MIMEMessage) -> some View {
        Button("Show the whole mail") { navigator.open(.mail(item.id, mail.id)) }.buttonStyle(.underlined).padding(.vertical, -8)
    }
    #endif
}

/// One saved mail.
struct MailView: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    let caseID: PrivacyCase.ID
    let mailID: CaseMail.ID

    var body: some View {
        if let item = model.cases.first(where: { $0.id == caseID }), let mail = item[mail: mailID] {
            Page(way: WayBack(title: "\(item.company.name)")) {
                ShareLink(item: model.originalURL(of: mail, in: item)) { IconLabel(symbol: "square.and.arrow.up") }
                    .buttonStyle(.row).accessibilityLabel("Share the original").help("Share the original")
            } content: {
                MailText(item: item, mail: mail)
            } footer: {
                nextStep(item)
            }
        } else {
            Page(.back) { QuestionCard(question: Text("This mail is gone"), needsYou: false) { EmptyView() } }
        }
    }

    /// The button of the case's question, when it's about this mail.
    @ViewBuilder private func nextStep(_ item: PrivacyCase) -> some View {
        let actions = CaseActions(model: model, navigator: navigator, item: item)
        switch model.step(of: item) {
        case .answer(mailID, .asksToConfirm): LinkList(item: item, mailID: mailID)
        case .answer(mailID, let kind): Button(actions.answerTitle(kind)) { actions.write(.answer, answering: mailID) }.buttonStyle(.main)
        case .confirmOutcome(mailID) where item.right == .erasure:
            Button("Close the case") {
                navigator.back()
                actions.close(as: .erased, because: mailID)
            }
            .buttonStyle(.main)
        default: EmptyView()
        }
    }
}

/// A mail as text. The app shows no HTML and loads nothing a mail points to, so opening it tells the
/// company nothing.
struct MailText: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    let item: PrivacyCase
    let mail: CaseMail
    @State private var message: MIMEMessage?
    @State private var isMissing = false

    var body: some View {
        Group {
            ListCard {
                ValueRow(label: "From", value: mail.from)
                ValueRow(label: "To", value: mail.to)
                ValueRow(label: "Date", value: mail.date.formatted(date: .long, time: .shortened))
                if mail.foundInSpam { ValueRow(label: "Folder", value: String(localized: "Spam")) }
            }
            Card(spacing: 12) {
                Text(verbatim: mail.subject).type(.cardTitle).textSelection(.enabled)
                if let message {
                    Text(verbatim: message.text).type(.body).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                } else if isMissing {
                    Prose("The app’s copy of this mail is missing.", isQuiet: true)
                } else {
                    Busy(text: "Opening the mail")
                }
            }
            if let message, !message.attachments.isEmpty { AttachmentCard(item: item, mailID: mail.id) { EmptyView() } }
            if mail.kind == .reply, !mail.needsConfirmation {
                ListCard {
                    Button { navigator.open(.label(item.id, mail.id)) } label: {
                        Row(mail.replyKind.map { Text("Sorted as: \($0.title)") } ?? Text("Not sorted yet"), sorter, opens: true)
                    }
                    .buttonStyle(.row)
                }
            }
            Note("This is the app’s own copy. It stays even if you delete the mail in your mailbox. Pictures and links are switched off, so the company can’t see that you opened it.")
        }
        .task(id: mail.id) {
            message = await model.center.contents(of: mail.id, in: item.id)
            isMissing = message == nil
        }
    }

    private var sorter: Text {
        switch mail.labeledBy {
        case .model: Text("Sorted on this device. Tap to change.")
        case .rule: Text("The mail says so itself. Tap to change.")
        case .person: Text("Sorted by you. Tap to change.")
        case nil: Text("Tap to choose.")
        }
    }
}

/// The websites a mail's links lead to, for the person to open one.
struct LinkList: View {
    @Environment(AppModel.self) private var model
    let item: PrivacyCase
    let mailID: CaseMail.ID
    @State private var links: [MIMEMessage.Link]?

    var body: some View {
        ListCard {
            if let links, !links.isEmpty {
                ForEach(links, id: \.self) { link in
                    SwiftUI.Link(destination: link.url) {
                        Row(Text("Open \(link.url.host() ?? link.url.absoluteString)"), item.owns(link) ? Text("The company’s website") : Text("Not the company’s own website"), opens: true)
                    }
                    .buttonStyle(.row)
                }
            } else if links != nil {
                Row(Text("The app found no link in the mail"))
            } else {
                Busy(text: "Opening the mail")
            }
        }
        .task(id: mailID) {
            let all = await model.center.contents(of: mailID, in: item.id)?.links ?? []
            let fitting = all.filter(\.asksToConfirm)
            links = Array((fitting.isEmpty ? all : fitting).prefix(4))
        }
    }
}

/// The files that came with a mail, or something else when there are none.
struct AttachmentCard<Fallback: View>: View {
    @Environment(AppModel.self) private var model
    let item: PrivacyCase
    let mailID: CaseMail.ID
    @ViewBuilder let fallback: Fallback
    @State private var attachments: [MIMEMessage.Attachment]?
    @State private var preview: URL?

    var body: some View {
        Group {
            if let attachments, attachments.isEmpty {
                fallback
            } else {
                ListCard {
                    if let attachments {
                        ForEach(Array(attachments.enumerated()), id: \.offset) { _, attachment in
                            Row(title: Text(verbatim: attachment.filename), detail: Text("\(attachment.data.count.formatted(.byteCount(style: .file))), saved in this case")) {
                                Button("Open") { show(attachment) }.buttonStyle(.underlined)
                            }
                        }
                    } else {
                        Busy(text: "Opening the mail")
                    }
                }
            }
        }
        .quickLookPreview($preview)
        .task(id: mailID) { attachments = await model.center.contents(of: mailID, in: item.id)?.attachments ?? [] }
        // The copy an attachment is shown from goes when its preview closes.
        .onChange(of: preview) { old, _ in remove(old) }
        .onDisappear { remove(preview) }
    }

    private func remove(_ copy: URL?) {
        if let copy { try? FileManager.default.removeItem(at: copy.deletingLastPathComponent()) }
    }

    private func show(_ attachment: MIMEMessage.Attachment) {
        do {
            let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appending(path: attachment.filename)
            try attachment.data.write(to: url)
            preview = url
        } catch {
            model.report(error)
        }
    }
}

/// What a reply says, for the person to choose.
struct LabelView: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    let caseID: PrivacyCase.ID
    let mailID: CaseMail.ID

    private var mail: CaseMail? { model.cases.first { $0.id == caseID }?[mail: mailID] }

    var body: some View {
        Page(.cancel) {
            ScreenTitle("What do they say?")
            if let mail, mail.labeledBy != .person, let kind = mail.replyKind {
                Prose("The app sorted this as “\(kind.title)”. Pick what fits.", isQuiet: true)
            } else {
                Prose("Pick what fits.", isQuiet: true)
            }
            ListCard {
                ForEach([ReplyKind.confirmed, .asksForIdentity, .asksToConfirm, .pointsToForm, .announcesExtension, .refuses, .acknowledgement, .other], id: \.self) { kind in
                    ChoiceRow(title: Text(verbatim: kind.title), detail: Text(verbatim: kind.explanation), isOn: mail?.replyKind == kind) {
                        Task {
                            await model.perform { try await model.center.label(mailID, in: caseID, as: kind) }
                            // Back to the case, which shows the new next step.
                            navigator.path = navigator.path.first.map { [$0] } ?? []
                        }
                    }
                }
            }
        }
    }
}

/// A drafted letter to read, change and approve. The Mac shows the mail it answers below.
struct DraftView: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    let caseID: PrivacyCase.ID
    let kind: CaseMail.Kind
    let answering: CaseMail.ID?
    let isBlank: Bool
    @State private var draft: Draft?
    @State private var isEditing = false
    @State private var isSending = false

    private var item: PrivacyCase? { model.cases.first { $0.id == caseID } }
    private var sender: String { item.map { item in item.senderAddress ?? model.accounts.first { $0.id == item.mailboxID }?.address ?? "" } ?? "" }

    var body: some View {
        page
            .disabled(isSending)
            .task {
                guard draft == nil else { return }
                do {
                    let new = try await model.center.draft(kind, for: caseID, answering: answering, isBlank: isBlank)
                    draft = new
                    // These have no text of their own yet.
                    let reply = answering.flatMap { item?[mail: $0]?.replyKind }
                    isEditing = kind == .answer && (isBlank || reply == .confirmed || reply == .other)
                } catch {
                    model.report(error)
                    navigator.back()
                }
            }
    }

    #if os(macOS)
    private var page: some View {
        Page(title: item?.company.name) {
            if let draft {
                Card(spacing: 0) {
                    VStack(alignment: .leading, spacing: 4) {
                        head("To", draft.recipient)
                        head("From", sender)
                    }
                    line
                    LetterText(letter: draft.letter, isEditing: $isEditing) { self.draft?.letter = $0 }
                    line
                    HStack(spacing: 8) {
                        if isSending { ProgressView().controlSize(.small).frame(width: 64) } else { Button("Send") { send() }.buttonStyle(.main) }
                        Button("Discard") { navigator.back() }.buttonStyle(.second)
                        Spacer(minLength: 12)
                        Note("A fixed template, not written by AI. Click the text to change it.")
                    }
                }
            } else {
                Card { Busy(text: "Writing the letter") }
            }
            if let item, let answering, let mail = item[mail: answering] { TheirMail(item: item, mail: mail) }
        }
    }

    /// Across the whole card.
    private var line: some View { Hairline().padding(.horizontal, -Metric.inset).padding(.vertical, 14) }

    private func head(_ label: LocalizedStringKey, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(label).foregroundStyle(.quiet).frame(width: 42, alignment: .leading)
            Text(verbatim: value).textSelection(.enabled)
        }
        .type(.value)
    }
    #else
    private var page: some View {
        Page(way: .cancel) {
            if isSending {
                ProgressView().controlSize(.small).tint(.ink).frame(width: 44)
            } else {
                Button("Send") { send() }.buttonStyle(BlockStyle(kind: .main, fills: false)).disabled(draft == nil).padding(.trailing, 6)
            }
        } content: {
            if let draft {
                ListCard {
                    ValueRow(label: "To", value: draft.recipient)
                    ValueRow(label: "From", value: sender)
                }
                Card { LetterText(letter: draft.letter, isEditing: $isEditing) { self.draft?.letter = $0 } }
                Note("A fixed template with your details, not written by AI. Tap the text to change it. It goes out in the same conversation.")
            } else {
                Card { Busy(text: "Writing the letter") }
            }
        } footer: {
            EmptyView()
        }
    }
    #endif

    private func send() {
        guard let draft, let item else { return }
        isSending = true
        Task {
            // Closes either way: when a reply just arrived, the case shows it.
            _ = await model.approve(draft, for: item)
            navigator.path = navigator.path.first.map { [$0] } ?? []
        }
    }
}

/// What happened outside the mailbox: a letter, a call, or a change on the company's website.
struct MarkByHandView: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    let caseID: PrivacyCase.ID
    @State private var note = ""
    @State private var isPicking = false
    @State private var picked: PhotosPickerItem?
    @State private var photo: Data?

    var body: some View {
        if let item = model.cases.first(where: { $0.id == caseID }) {
            Page(.cancel) {
                ScreenTitle("What happened with \(item.company.name)?")
                Prose("For answers the app can’t see, such as a letter or a call.", isQuiet: true)
                ListCard {
                    if item.right == .erasure {
                        choice(Text("They erased my data"), Text("Closes the case")) { finish(item, .erased) }
                    } else {
                        choice(Text("They sent me my data"), Text("Closes the case")) { finish(item, .dataReceived) }
                    }
                    choice(Text("They refused, and I accept it"), Text("Closes the case")) { finish(item, .refusalAccepted) }
                    choice(Text("They asked me for something"), Text("Keeps the case open")) { finish(item, nil) }
                    choice(Text("I filed a complaint"), Text("Closes the case")) { finish(item, .complaintFiled) }
                    choice(Text("I don’t want this any more"), Text("Closes the case. The company isn’t told.")) { finish(item, .withdrawn) }
                }
                ListCard {
                    FieldBox(label: "Note for yourself") { TextField(text: $note, prompt: Text("Letter of 4 January")) { EmptyView() } }
                    Button { isPicking = true } label: {
                        Row(photo == nil ? Text("Add a photo of the letter") : Text("Photo added"), Text("It’s saved with the case"), opens: true)
                    }
                    .buttonStyle(.row)
                }
            }
            .photosPicker(isPresented: $isPicking, selection: $picked, matching: .images)
            .task(id: picked) { if let picked { photo = try? await picked.loadTransferable(type: Data.self) } }
        } else {
            Page(.cancel) { QuestionCard(question: Text("This case is gone"), needsYou: false) { EmptyView() } }
        }
    }

    private func choice(_ title: Text, _ detail: Text, action: @escaping () -> Void) -> some View {
        Button(action: action) { Row(title, detail, opens: true) }.buttonStyle(.row)
    }

    private func finish(_ item: PrivacyCase, _ outcome: CaseOutcome.Kind?) {
        let note = note.trimmingCharacters(in: .whitespacesAndNewlines), photo = photo
        let text = note.isEmpty && outcome == nil ? String(localized: "They asked me for something") : note
        Task {
            await model.perform {
                if !text.isEmpty || photo != nil { try await model.center.addNote(text, photo: photo, to: item.id) }
                if let outcome { try await model.center.close(item.id, as: outcome, note: note.isEmpty ? nil : note) }
            }
            navigator.back()
        }
    }
}
