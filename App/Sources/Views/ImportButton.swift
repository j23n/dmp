import Storage
import SwiftUI

/// Adds the cases of a folder that `ExportButton` saved.
struct ImportButton<Label: View>: View {
    @Environment(AppModel.self) private var model
    @ViewBuilder let label: Label
    @State private var isChoosing = false
    @State private var isShowingResult = false
    @State private var result: Result<LibraryImport, any Error> = .success(LibraryImport())

    var body: some View {
        Button { isChoosing = true } label: { label }
            .fileImporter(isPresented: $isChoosing, allowedContentTypes: [.folder]) { folder in
                Task {
                    do { result = .success(try await model.importLibrary(from: folder.get())) } catch { result = .failure(error) }
                    isShowingResult = true
                }
            }
            .alert(title, isPresented: $isShowingResult) { Button("OK") {} } message: { message }
    }

    private var title: Text {
        guard case .success(let summary) = result else { return Text("That didn’t work") }
        return Text("\(summary.added) cases added")
    }

    private var message: Text {
        switch result {
        case .failure(let error): Text(verbatim: ErrorText.describe(error))
        case .success(let summary) where summary.needsMailbox: Text("Connect their mailbox in the settings, so the app finds the replies.")
        case .success(let summary) where summary.known > 0: Text("Cases that were here already stay as they are.")
        case .success: Text(verbatim: "")
        }
    }
}
