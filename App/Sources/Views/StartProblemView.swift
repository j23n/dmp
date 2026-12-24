import Storage
import SwiftUI

/// Stands in for the app when it can't open its files.
struct StartProblemView: View {
    let error: any Error
    let retry: () -> Void
    /// Puts the locked files aside and starts with none.
    let startOver: () -> Void
    @State private var isAsking = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("The app can’t open its files").type(.title)
            Text(verbatim: ErrorText.describe(error)).type(.body)
            Button("Try again", action: retry).buttonStyle(.main)
            if error as? LibraryError == .wrongKey { Button("Start without them") { isAsking = true }.buttonStyle(.second) }
        }
        .frame(maxWidth: 460, alignment: .leading)
        .padding(Metric.margin)
        .foregroundStyle(.ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.page)
        .confirmationDialog("Start without your cases?", isPresented: $isAsking, titleVisibility: .visible) {
            Button("Start without them", action: startOver)
        } message: {
            Text("The app starts empty. The encrypted files stay on this device, but the app no longer opens them.")
        }
    }
}
