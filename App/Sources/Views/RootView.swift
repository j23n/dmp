import SwiftUI

/// The app's three places. Before a mailbox is connected there is only one thing to do.
struct RootView: View {
    enum Place: Hashable { case queue, cases, settings }

    @Environment(AppModel.self) private var model
    @State private var place = Place.queue

    var body: some View {
        Group {
            if !model.isLoaded {
                ProgressView()
            } else if model.accounts.isEmpty, model.cases.isEmpty {
                WelcomeView()
            } else {
                TabView(selection: $place) {
                    Tab("Queue", systemImage: "tray.full", value: Place.queue) { QueueView() }
                        .badge(model.queue.count { $0.isReadyToSend })
                    Tab("Cases", systemImage: "folder", value: Place.cases) { CasesView() }
                        .badge(model.openCases.count { model.step(of: $0).needsPerson })
                    Tab("Settings", systemImage: "gearshape", value: Place.settings) { SettingsView() }
                }
                .tabViewStyle(.sidebarAdaptable)
            }
        }
        .alert("That didn't work", isPresented: Binding { model.problem != nil } set: { if !$0 { model.problem = nil } }) {
            Button("OK") {}
        } message: {
            Text(model.problem?.message ?? "")
        }
        #if FEEDBACK
        .onChange(of: place, initial: true) { _, place in Feedback.center.currentScreen = { String(describing: place) } }
        #endif
        #if os(macOS)
        .frame(minWidth: 720, minHeight: 480)
        #endif
    }
}
