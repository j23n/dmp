import Model
import SwiftUI

/// Saves one case, or everything, as a readable folder.
struct ExportButton<Label: View>: View {
    @Environment(AppModel.self) private var model
    /// Nil for everything.
    var item: PrivacyCase?
    @ViewBuilder let label: Label
    @State private var folder: ExportedFolder?
    @State private var isSaving = false

    private var name: String { item.map { "\($0.company.domain) \($0.reference)" } ?? "Deletemeplease" }

    var body: some View {
        Button {
            Task {
                folder = await model.export(item)
                isSaving = folder != nil
            }
        } label: {
            label
        }
        .fileExporter(isPresented: $isSaving, document: folder, contentTypes: [.folder], defaultFilename: name) { result in
            switch result {
            case .success: if folder?.isComplete == false { model.report(String(localized: "Some files can’t be read. They are missing from the export.")) }
            case .failure(let error): model.report(error)
            }
            folder = nil
        } onCancellation: {
            folder = nil
        }
    }
}
