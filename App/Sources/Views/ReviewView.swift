import Engine
import Model
import SwiftUI

/// The last look before requests go out: every letter, and a confirmation that names each company.
struct ReviewView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let ids: Set<QueueItem.ID>
    @State private var requests: [PreparedRequest] = []
    @State private var isConfirming = false
    @State private var failure: String?

    var body: some View {
        NavigationStack {
            Form {
                if let failure { Label(failure, systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
                ForEach($requests) { $request in
                    Section {
                        LabeledContent("To", value: request.privacyCase.company.email)
                        LabeledContent("From", value: sender(of: request))
                        DisclosureGroup("Letter") {
                            TextField("Subject", text: $request.letter.subject, axis: .vertical).bold()
                            TextEditor(text: $request.letter.body).frame(minHeight: 260)
                        }
                        Button("Not this time", role: .destructive) { requests.removeAll { $0.id == request.id } }
                    } header: {
                        Text(request.item.companyName)
                    } footer: {
                        if request.item.isSensitive, request.privacyCase.right == .erasure {
                            Label("Erasure can do harm here. Make sure no contract, money or mail depends on this account.", systemImage: "exclamationmark.shield")
                                .foregroundStyle(.orange)
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Review")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Send \(requests.count)") { isConfirming = true }.disabled(requests.isEmpty)
                }
            }
            .confirmationDialog("Send these requests?", isPresented: $isConfirming, titleVisibility: .visible) {
                Button("Send \(requests.count) requests") {
                    Task { if await model.approve(requests) { dismiss() } }
                }
            } message: {
                Text(summary)
            }
        }
        .task {
            do { requests = try await model.center.prepare(ids) } catch { failure = ErrorText.describe(error) }
        }
        #if os(macOS)
        .frame(width: 620, height: 640)
        #endif
    }

    private func sender(of request: PreparedRequest) -> String {
        request.privacyCase.senderAddress ?? model.accounts.first { $0.id == request.privacyCase.mailboxID }?.address ?? ""
    }

    private var summary: String {
        func names(_ right: PrivacyRight) -> String {
            requests.filter { $0.privacyCase.right == right }.map(\.item.companyName).formatted(.list(type: .and))
        }
        var lines: [String] = []
        if requests.contains(where: { $0.privacyCase.right == .erasure }) {
            lines.append(String(localized: "Erase my data: \(names(.erasure)). A company can't undo this."))
        }
        if requests.contains(where: { $0.privacyCase.right == .access }) {
            lines.append(String(localized: "Send me my data: \(names(.access))."))
        }
        return lines.joined(separator: "\n")
    }
}
