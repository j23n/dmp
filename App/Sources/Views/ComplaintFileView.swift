import CoreTransferable
import Directory
import Letters
import Model
import SwiftUI
import UniformTypeIdentifiers

/// The complaint, to read before the person files it with the authority. The app doesn't send it.
struct ComplaintFileView: View {
    private struct Document: Transferable {
        let name: String
        let data: Data

        static var transferRepresentation: some TransferRepresentation {
            DataRepresentation(exportedContentType: .pdf) { $0.data }.suggestedFileName { $0.name }
        }
    }

    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    let caseID: PrivacyCase.ID
    @State private var complaint: Complaint?
    @State private var document: Document?

    private var item: PrivacyCase? { model.cases.first { $0.id == caseID } }

    var body: some View {
        Page(.back, title: item?.company.name) {
            if model.authority == nil { AuthorityBlock() }
            if let complaint {
                VStack(alignment: .leading, spacing: 14) {
                    Text(verbatim: complaint.title).type(.bigHead)
                    ForEach(Array(complaint.body.components(separatedBy: "\n\n").enumerated()), id: \.offset) { _, paragraph in
                        Text(verbatim: paragraph).type(.note).fixedSize(horizontal: false, vertical: true)
                    }
                    Hairline()
                    Text(verbatim: complaint.timelineTitle).type(.label)
                    ForEach(Array(complaint.timeline.enumerated()), id: \.offset) { _, entry in
                        Text(verbatim: "\(entry.date): \(entry.text)").type(.note)
                    }
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.hairline, lineWidth: 1) }
                .textSelection(.enabled)
            } else {
                Busy(text: "Writing the letter")
            }
            Note("The file also holds every mail in full. The app doesn’t send this. You file it yourself with the authority.")
        } footer: {
            if let document {
                ShareLink(item: document, preview: SharePreview(document.name)) { Text("Save or share the PDF") }.buttonStyle(.main)
            }
            if let address = model.authority?.form ?? model.authority?.web, let url = URL(string: address) {
                Link(destination: url) { model.authority?.form == nil ? Text("Open the authority’s website") : Text("Open the authority’s form") }.buttonStyle(.second)
            }
            if let item, item.isOpen {
                Button("I’ve filed it") {
                    Task {
                        await model.perform { try await model.center.close(item.id, as: .complaintFiled) }
                        navigator.back()
                    }
                }
                .buttonStyle(.text)
            }
        }
        .task(id: model.settings.authorityID) {
            do {
                let new = try await model.center.complaint(for: caseID, authority: model.authority?.name)
                complaint = new
                document = ComplaintPDF.data(for: new).map { Document(name: "\(item?.company.name ?? "") \(item?.reference ?? "").pdf", data: $0) }
            } catch {
                model.report(error)
            }
        }
    }
}
