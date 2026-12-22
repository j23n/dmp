import Engine
import Model
import SwiftUI

/// One case: what to do now, and everything that happened.
struct CaseView: View {
    enum Sheet: Identifiable {
        case compose(Draft)
        case complaint
        case mail(CaseMail)

        var id: String {
            switch self {
            case .compose(let draft): "compose-\(draft.kind.rawValue)"
            case .complaint: "complaint"
            case .mail(let mail): mail.id.uuidString
            }
        }
    }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let id: PrivacyCase.ID
    @State private var sheet: Sheet?
    @State private var isDeleting = false

    var body: some View {
        if let item = model.cases.first(where: { $0.id == id }) {
            content(item)
        } else {
            ContentUnavailableView("This case is gone", systemImage: "folder")
        }
    }

    private func content(_ item: PrivacyCase) -> some View {
        List {
            Section { NextStepView(item: item, step: model.step(of: item)) { sheet = $0 } }
            Section("Mail") {
                ForEach(item.mails) { mail in
                    Button { sheet = .mail(mail) } label: { row(mail) }.buttonStyle(.plain)
                }
            }
            Section("Request") {
                LabeledContent("Right", value: item.right.title)
                LabeledContent("Privacy contact", value: item.company.email)
                LabeledContent("Reference", value: item.reference)
                if let day = item.currentLastDay(rules: model.rules), item.isOpen {
                    LabeledContent("Answer due", value: day.formatted(date: .long, time: .omitted))
                }
                if let checked = item.lastCheckedAt {
                    LabeledContent("Mailbox checked", value: checked.formatted(.relative(presentation: .named)))
                }
            }
        }
        .navigationTitle(item.company.name)
        .refreshable { await model.check() }
        .toolbar {
            ToolbarItem { CheckButton() }
            ToolbarItem {
                Menu("More", systemImage: "ellipsis") {
                    if item.isOpen {
                        Menu("Mark as") {
                            ForEach(CaseOutcome.Kind.all(for: item.right), id: \.self) { kind in
                                Button(kind.title) { Task { await model.perform { try await model.center.close(item.id, as: kind) } } }
                            }
                        }
                    } else {
                        Button("Reopen") { Task { await model.perform { try await model.center.reopen(item.id) } } }
                    }
                    Button("Complaint file") { sheet = .complaint }
                    Divider()
                    Button("Delete case", role: .destructive) { isDeleting = true }
                }
            }
        }
        .confirmationDialog("Delete this case?", isPresented: $isDeleting, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                Task {
                    await model.deleteCase(item)
                    dismiss()
                }
            }
        } message: {
            Text("The app's copies of its mails are deleted too. Your mailbox stays as it is.")
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .compose(let draft): ComposeView(item: item, draft: draft)
            case .complaint: ComplaintView(item: item)
            case .mail(let mail): MailView(item: item, mail: mail)
            }
        }
    }

    private func row(_ mail: CaseMail) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Image(systemName: mail.symbol).foregroundStyle(.secondary).frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(mail.title)
                Text(mail.subject).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Text(mail.delivery == .queued ? String(localized: "Waiting") : mail.date.formatted(date: .abbreviated, time: .omitted))
                .font(.caption).foregroundStyle(.secondary)
        }
        .contentShape(.rect)
    }
}
