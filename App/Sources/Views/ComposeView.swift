import Engine
import Model
import SwiftUI

/// A drafted letter to read, change and approve.
struct ComposeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let item: PrivacyCase
    @State var draft: Draft
    @State private var isSending = false

    var body: some View {
        NavigationStack {
            Form {
                LabeledContent("To", value: draft.recipient)
                TextField("Subject", text: $draft.letter.subject, axis: .vertical)
                TextEditor(text: $draft.letter.body).frame(minHeight: 320)
            }
            .formStyle(.grouped)
            .disabled(isSending)
            .navigationTitle(item.company.name)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if isSending { ProgressView() } else { Button("Send") { send() } }
                }
            }
        }
        #if os(macOS)
        .frame(width: 620, height: 560)
        #endif
    }

    private func send() {
        isSending = true
        Task {
            // Closes either way: when a reply just arrived, the case shows it.
            _ = await model.approve(draft, for: item)
            dismiss()
        }
    }
}
