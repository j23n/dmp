import Model
import SwiftUI

/// Companies the person found but hasn't written to yet.
struct QueueView: View {
    @Environment(AppModel.self) private var model
    @State private var isAdding = false
    @State private var isReviewing = false
    @State private var edited: QueueItem?

    private var ready: [QueueItem] { model.queue.filter(\.isReadyToSend) }
    private var missingContact: [QueueItem] { model.queue.filter { $0.mark.right != nil && !$0.isReadyToSend } }
    private var undecided: [QueueItem] { model.queue.filter { $0.mark == .undecided } }
    private var kept: [QueueItem] { model.queue.filter { $0.mark == .keep } }

    var body: some View {
        NavigationStack {
            List {
                if !model.unclearFiledMails.isEmpty { unclearMails }
                section("Ready to send", ready)
                section("Privacy contact missing", missingContact)
                section("Your choice", undecided)
                section("Kept", kept)
            }
            .overlay {
                if model.queue.isEmpty, model.unclearFiledMails.isEmpty {
                    ContentUnavailableView {
                        Label("No companies yet", systemImage: "tray")
                    } description: {
                        Text("Add companies here, or move their mail into your watched folder.")
                    } actions: {
                        Button("Add companies") { isAdding = true }.buttonStyle(.borderedProminent)
                    }
                }
            }
            .navigationTitle("Queue")
            .refreshable { await model.check() }
            .toolbar {
                ToolbarItem { CheckButton() }
                ToolbarItem { Button("Add companies", systemImage: "plus") { isAdding = true } }
                ToolbarItem(placement: .primaryAction) {
                    Button("Review \(ready.count)") { isReviewing = true }
                        .disabled(ready.isEmpty)
                        .buttonStyle(.borderedProminent)
                }
            }
            .sheet(isPresented: $isAdding) { AddCompaniesView() }
            .sheet(isPresented: $isReviewing) { ReviewView(ids: Set(ready.map(\.id))) }
            .sheet(item: $edited) { QueueItemView(item: $0) }
        }
    }

    private var unclearMails: some View {
        Section {
            ForEach(Array(model.unclearFiledMails.enumerated()), id: \.offset) { _, subject in
                Text(subject.isEmpty ? String(localized: "No subject") : subject)
            }
            Button("Dismiss") { model.clearUnclearFiledMails() }
        } header: {
            Text("Filed mail without a company")
        } footer: {
            Text("These mails come from a private address. Add the company by hand.")
        }
    }

    @ViewBuilder private func section(_ title: LocalizedStringKey, _ items: [QueueItem]) -> some View {
        if !items.isEmpty {
            Section(title) {
                ForEach(items) { item in
                    QueueRow(item: item) { edited = item }
                }
                .onDelete { offsets in
                    let ids = Set(offsets.map { items[$0].id })
                    Task { await model.remove(ids) }
                }
            }
        }
    }
}

private struct QueueRow: View {
    @Environment(AppModel.self) private var model
    let item: QueueItem
    let edit: () -> Void

    var body: some View {
        HStack {
            Button(action: edit) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(item.companyName)
                        if item.isSensitive {
                            Image(systemName: "exclamationmark.shield").foregroundStyle(.orange)
                                .accessibilityLabel("Erasure can do harm here")
                        }
                    }
                    Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            Picker("What you want", selection: Binding { item.mark } set: { mark in
                var changed = item
                changed.mark = mark
                Task { await model.update(changed) }
            }) {
                ForEach(QueueItem.Mark.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .labelsHidden()
            .fixedSize()
        }
        .contextMenu { Button("Remove from the queue", systemImage: "trash", role: .destructive) { Task { await model.remove([item.id]) } } }
    }

    private var detail: String {
        if let subject = item.filedSubject, !subject.isEmpty { return String(localized: "Filed: \(subject)") }
        return item.contactEmail ?? item.domain
    }
}

/// Checks the mailbox now, and shows that a check or sending is under way.
struct CheckButton: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.isChecking || model.isSending {
            ProgressView().controlSize(.small)
        } else {
            Button("Check the mailbox", systemImage: "arrow.clockwise") { Task { await model.check() } }
                .keyboardShortcut("r")
        }
    }
}
