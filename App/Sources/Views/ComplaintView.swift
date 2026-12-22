import CoreTransferable
import Directory
import Letters
import Model
import SwiftUI
import UniformTypeIdentifiers

struct ComplaintView: View {
    private struct Document: Transferable {
        let name: String
        let data: Data

        static var transferRepresentation: some TransferRepresentation {
            DataRepresentation(exportedContentType: .pdf) { $0.data }.suggestedFileName { $0.name }
        }
    }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let item: PrivacyCase
    @State private var authorityID: Authority.ID?
    @State private var document: Document?

    private var authorities: [Authority] { Authority.of(country: model.settings.countryCode) }
    private var authority: Authority? { authorities.first { $0.id == authorityID } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Authority", selection: $authorityID) {
                        ForEach(authorities) { Text($0.name).tag(Authority.ID?.some($0.id)) }
                    }
                    if let address = authority?.form ?? authority?.web, let url = URL(string: address) { Link("Open its website", destination: url) }
                } footer: {
                    if authorities.count > 1 { Text("Germany has one authority per state. Choose the one where you live.") }
                }
                Section {
                    if let document {
                        ShareLink("Share the complaint file", item: document, preview: SharePreview(document.name))
                    } else {
                        ProgressView()
                    }
                } footer: {
                    Text("A PDF with a letter, the course of events and every mail of this case. Read it before you file it with the authority. The app doesn't send it.")
                }
                if item.isOpen {
                    Button("I filed the complaint") {
                        Task {
                            await model.perform { try await model.center.close(item.id, as: .complaintFiled) }
                            dismiss()
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Complaint")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
        .onAppear { if authorities.count == 1 { authorityID = authorities.first?.id } }
        .task(id: authorityID) {
            document = nil
            do {
                let complaint = try await model.center.complaint(for: item.id, authority: authority?.name)
                document = ComplaintPDF.data(for: complaint).map { Document(name: "\(item.company.name) \(item.reference).pdf", data: $0) }
            } catch {
                model.report(error)
            }
        }
        #if os(macOS)
        .frame(width: 520, height: 440)
        #endif
    }
}
