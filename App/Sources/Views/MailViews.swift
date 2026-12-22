import Engine
import Letters
import Mail
import Model
import PhotosUI
import QuickLook
import SwiftUI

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
                    .buttonStyle(.row).accessibilityLabel("Share the original")
            } content: {
                MailText(item: item, mail: mail)
            } footer: {
                if case .answer(let id, let kind) = model.step(of: item), id == mailID {
                    let actions = CaseActions(model: model, navigator: navigator, item: item)
                    if kind == .asksToConfirm {
                        LinkList(item: item, mailID: id)
                    } else {
                        Button(actions.answerTitle(kind)) { actions.write(.answer, answering: id) }.buttonStyle(.main)
                    }
                }
            }
        } else {
            Page(.back) { Headline("This mail is gone") }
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
        VStack(alignment: .leading, spacing: 20) {
            RuledList {
                ValueRow(label: "From", value: mail.from)
                ValueRow(label: "To", value: mail.to)
                ValueRow(label: "Date", value: mail.date.formatted(date: .long, time: .shortened))
            }
            if mail.foundInSpam { Text(marked: String(localized: "This was in your spam folder")).type(.rowTitle).drawsMarks() }
            Text(verbatim: mail.subject).type(.subject).textSelection(.enabled)
            if let message {
                Text(verbatim: message.text).type(.body).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                if !message.attachments.isEmpty { AttachmentList(item: item, mailID: mail.id) }
            } else if isMissing {
                Prose("The app’s copy of this mail is missing.")
            } else {
                Busy(text: "Opening the mail")
            }
            if mail.kind == .reply, !mail.needsConfirmation {
                RuledList {
                    Button { navigator.open(.label(item.id, mail.id)) } label: {
                        Row(mail.replyKind.map { Text("Filed as: \($0.title)") } ?? Text("Not sorted yet"), sorter, opens: true)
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
        RuledList {
            if let links, !links.isEmpty {
                ForEach(links, id: \.self) { link in
                    SwiftUI.Link(destination: link.url) {
                        Row(Text(verbatim: link.url.host() ?? link.url.absoluteString), isTheirs(link) ? Text("The company’s website") : Text("Not the company’s own website"), opens: true)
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

    private func isTheirs(_ link: MIMEMessage.Link) -> Bool {
        guard let host = link.url.host()?.lowercased() else { return false }
        return item.company.mailDomains.contains { host == $0 || host.hasSuffix(".\($0)") }
    }
}

/// The files that came with a mail.
struct AttachmentList: View {
    @Environment(AppModel.self) private var model
    let item: PrivacyCase
    let mailID: CaseMail.ID
    @State private var attachments: [MIMEMessage.Attachment]?
    @State private var preview: URL?

    var body: some View {
        RuledList {
            if let attachments, !attachments.isEmpty {
                ForEach(Array(attachments.enumerated()), id: \.offset) { _, attachment in
                    Row(title: Text(verbatim: attachment.filename), detail: Text("\(attachment.data.count.formatted(.byteCount(style: .file))), saved in this case")) {
                        Button("Open") { show(attachment) }.buttonStyle(LinkStyle(style: .label))
                    }
                }
            } else if attachments != nil {
                Row(Text("No file came with the mail"), Text("The mail may contain a link."))
            } else {
                Busy(text: "Opening the mail")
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
            RuledList {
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

/// A drafted letter to read, change and approve.
struct DraftView: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    let caseID: PrivacyCase.ID
    let kind: CaseMail.Kind
    let answering: CaseMail.ID?
    @State private var draft: Draft?
    @State private var isEditing = false
    @State private var isSending = false

    private var item: PrivacyCase? { model.cases.first { $0.id == caseID } }

    var body: some View {
        Page(way: .cancel) {
            if isSending {
                ProgressView().controlSize(.small).tint(.ink).frame(width: 44)
            } else {
                Button("Send") { send() }.buttonStyle(BlockStyle(kind: .main, fills: false)).disabled(draft == nil).padding(.trailing, 10)
            }
        } content: {
            if let draft, let item {
                RuledList {
                    ValueRow(label: "To", value: draft.recipient)
                    ValueRow(label: "From", value: item.senderAddress ?? model.accounts.first { $0.id == item.mailboxID }?.address ?? "")
                }
                LetterText(letter: draft.letter, isEditing: isEditing) { self.draft?.letter = $0 }
                Button(isEditing ? "Done" : "Change the text") { isEditing.toggle() }.buttonStyle(.underlined)
                Note("A fixed template with your details, not written by AI. It goes out in the same conversation.")
            } else {
                Busy(text: "Writing the letter")
            }
        } footer: {
            EmptyView()
        }
        .disabled(isSending)
        .task {
            guard draft == nil else { return }
            do {
                let new = try await model.center.draft(kind, for: caseID, answering: answering)
                draft = new
                // These have no text of their own yet.
                let reply = answering.flatMap { item?[mail: $0]?.replyKind }
                isEditing = kind == .answer && (reply == .confirmed || reply == .other)
            } catch {
                model.report(error)
                navigator.back()
            }
        }
    }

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
                RuledList {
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
                RuledList {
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
            Page(.cancel) { Headline("This case is gone") }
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
