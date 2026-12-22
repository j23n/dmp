import Mail
import Model
import QuickLook
import SwiftUI

/// One mail as text. The app shows no HTML and loads nothing a mail points to, so opening it tells the
/// company nothing.
struct MailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let item: PrivacyCase
    let mail: CaseMail
    @State private var message: MIMEMessage?
    @State private var isMissing = false
    @State private var preview: URL?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(mail.subject).font(.title3.bold())
                    Text("From \(mail.from) to \(mail.to)\n\(mail.date.formatted(date: .long, time: .shortened))").font(.callout).foregroundStyle(.secondary)
                    if mail.foundInSpam { Label("This was in your spam folder.", systemImage: "xmark.bin").foregroundStyle(.orange) }
                    Divider()
                    if let message {
                        Text(verbatim: message.text).textSelection(.enabled)
                        ForEach(Array(message.attachments.enumerated()), id: \.offset) { _, attachment in
                            Button(attachment.filename, systemImage: "paperclip") { show(attachment) }
                        }
                    } else if isMissing {
                        Text("The app's copy of this mail is missing.").foregroundStyle(.secondary)
                    } else {
                        ProgressView()
                    }
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationTitle(mail.title)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                ToolbarItem { ShareLink("Share the original", item: model.originalURL(of: mail, in: item)) }
            }
            .quickLookPreview($preview)
        }
        .task {
            message = await model.center.contents(of: mail.id, in: item.id)
            isMissing = message == nil
        }
        // The copy an attachment is shown from goes when its preview closes.
        .onChange(of: preview) { old, _ in remove(old) }
        .onDisappear { remove(preview) }
        #if os(macOS)
        .frame(width: 620, height: 560)
        #endif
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
