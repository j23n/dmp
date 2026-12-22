import Model
import SwiftUI
#if os(iOS)
import BackgroundTasks
#endif
#if FEEDBACK
import FeedbackKit
#endif

@main
struct DeletemepleaseApp: App {
    @State private var model: Result<AppModel, any Error>
    @State private var navigator = Navigator()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        model = Result {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-demo") { return try DemoLibrary.model() }
            #endif
            return try AppModel(folder: AppModel.libraryFolder)
        }
    }

    var body: some Scene {
        WindowGroup {
            switch model {
            case .success(let model):
                RootView().environment(model).environment(navigator).task { await start(model) }
                    #if FEEDBACK
                    .feedbackRedaction(Feedback.center)
                    #endif
            case .failure(let error):
                VStack(alignment: .leading, spacing: 16) {
                    Text("The app can’t open its files").type(.title)
                    Text(verbatim: error.localizedDescription).type(.body)
                }
                .padding(Metric.margin)
                .foregroundStyle(.ink)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.page)
            }
        }
        #if os(macOS)
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1100, height: 760)
        #endif
        .onChange(of: scenePhase) { _, phase in
            guard case .success(let model) = model else { return }
            if phase == .active, model.isLoaded { Task { await model.checkIfDue() } }
            #if os(iOS)
            if phase == .background { Self.scheduleRefresh() }
            #endif
        }
        .commands {
            PlaceCommands(navigator: navigator)
            #if FEEDBACK
            FeedbackCommands(center: Feedback.center)
            #endif
        }
        #if os(iOS)
        .backgroundTask(.appRefresh(Self.refreshID)) { await refresh() }
        #endif
        #if os(macOS)
        Settings {
            if case .success(let model) = model { MacSettings().environment(model).environment(navigator) }
        }
        #endif
    }

    private func announce(_ cases: [PrivacyCase], _ model: AppModel) async {
        if model.settings.sendsNotifications { await Notifier.announce(cases) }
    }

    private func start(_ model: AppModel) async {
        await model.reload()
        if !model.needingYou.isEmpty, navigator.path.isEmpty { navigator.place = .cases }
        guard !model.isDemo else { return }
        await model.checkIfDue()
        #if os(macOS)
        // A Mac can stay open and look by itself.
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(15 * 60))
            await announce(await model.check(), model)
        }
        #endif
    }

    #if os(iOS)
    private static let refreshID = "\(Bundle.main.bundleIdentifier ?? "").refresh"

    /// Asks for time in the background. The system decides when, and whether.
    private static func scheduleRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: refreshID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 2 * 3600)
        try? BGTaskScheduler.shared.submit(request)
    }

    private func refresh() async {
        Self.scheduleRefresh()
        guard case .success(let model) = model else { return }
        await model.reload()
        await announce(await model.check(), model)
    }
    #endif
}
