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
        TemporaryCopies.removeAll()
        model = Self.open()
    }

    private static func open() -> Result<AppModel, any Error> {
        Result {
            #if DEBUG
            let process = ProcessInfo.processInfo
            // The tests run inside the app, which mustn't open the library of whoever runs them.
            let isTesting = process.environment.keys.contains { $0.hasPrefix("XCTest") }
            if isTesting || process.arguments.contains("-demo") { return try DemoLibrary.model() }
            #endif
            let folder = AppModel.libraryFolder
            return try AppModel(folder: folder, cipher: LibraryCipher(forLibraryIn: folder))
        }
    }

    private func startOver() {
        do {
            try AppModel.setLibraryAside()
            model = Self.open()
        } catch {
            model = .failure(error)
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
                    #if os(macOS)
                    .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in TemporaryCopies.removeAll() }
                    #endif
            case .failure(let error):
                StartProblemView(error: error, retry: { model = Self.open() }, startOver: startOver)
            }
        }
        #if os(macOS)
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1100, height: 760)
        #endif
        .onChange(of: scenePhase) { _, phase in
            #if os(iOS)
            if phase == .active { openAgain() }
            #endif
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
    /// The system can start the app before the phone is first unlocked, when the key can't be read yet.
    private func openAgain() {
        if case .failure = model { model = Self.open() }
    }

    private static let refreshID = "\(Bundle.main.bundleIdentifier ?? "").refresh"

    /// Asks for time in the background. The system decides when, and whether.
    private static func scheduleRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: refreshID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 2 * 3600)
        try? BGTaskScheduler.shared.submit(request)
    }

    private func refresh() async {
        Self.scheduleRefresh()
        openAgain()
        guard case .success(let model) = model else { return }
        await model.reload()
        await announce(await model.check(), model)
    }
    #endif
}
