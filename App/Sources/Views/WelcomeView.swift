import SwiftUI

struct WelcomeView: View {
    @State private var isConnecting = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("Get your data out of companies you no longer use").font(.largeTitle.bold())
                point("envelope", "The app sends requests from your own mailbox and tracks the replies until a company has settled yours.")
                point("lock", "Your mail, your password and your cases stay on this device. There is no server in between.")
                point("eye", "Your provider can only grant access to the whole mailbox. The app searches it for replies to your requests and reads the folder you choose, nothing else.")
                point("hand.raised", "Nothing is sent without your approval, and the app never deletes mail.")
                Button("Connect your mailbox") { isConnecting = true }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
            }
            .padding(24)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .sheet(isPresented: $isConnecting) { ConnectMailboxView() }
    }

    private func point(_ symbol: String, _ text: LocalizedStringKey) -> some View {
        Label { Text(text) } icon: { Image(systemName: symbol).foregroundStyle(.tint) }
    }
}
