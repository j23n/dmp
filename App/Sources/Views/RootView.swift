import SwiftUI

extension EnvironmentValues {
    /// Whether there is room for columns: on a Mac, and on an iPad that isn't sharing its screen.
    @Entry var isWide = false
}

/// The app: the first steps while there is no mailbox, then its three places.
struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    private var isWide: Bool {
        #if os(macOS)
        true
        #else
        sizeClass == .regular
        #endif
    }

    private var needsMailbox: Bool { model.accounts.isEmpty && model.cases.isEmpty }

    var body: some View {
        ZStack {
            Rectangle().fill(.paper).ignoresSafeArea()
            if model.isLoaded {
                content
                if let question = navigator.question { QuestionPanel(question: question) }
            }
        }
        .foregroundStyle(.ink)
        .tint(.ink)
        .environment(\.isWide, isWide)
        // The design is dark on white, so far without a dark version.
        .preferredColorScheme(.light)
        .alert("That didn’t work", isPresented: Binding { model.problem != nil } set: { if !$0 { model.problem = nil } }) {
            Button("OK") {}
        } message: {
            Text(verbatim: model.problem?.message ?? "")
        }
        #if FEEDBACK
        .onChange(of: navigator.path, initial: true) { updateFeedback() }
        .onChange(of: navigator.place) { updateFeedback() }
        #endif
        #if os(macOS)
        .frame(minWidth: 980, minHeight: 600)
        #endif
    }

    @ViewBuilder private var content: some View {
        if navigator.isSettingUp || needsMailbox {
            Stack(path: Binding { navigator.path } set: { navigator.path = $0 }) { WelcomeView() }
        } else if isWide {
            WideLayout()
        } else {
            let place = navigator.place
            Stack(path: Binding { navigator.path(of: place) } set: { navigator.set($0, of: place) }) {
                PlaceView(place: place).safeAreaInset(edge: .bottom, spacing: 0) { BottomBar() }
            }
            .id(place)
        }
    }

    #if FEEDBACK
    private func updateFeedback() {
        let name = navigator.path.last?.name ?? String(describing: navigator.place)
        Feedback.center.currentScreen = { name }
    }
    #endif
}

/// One screen on top of the other, with the design's own bar instead of the system's.
private struct Stack<Root: View>: View {
    @Environment(\.isWide) private var isWide
    @Binding var path: [Screen]
    @ViewBuilder let root: Root

    var body: some View {
        NavigationStack(path: $path) {
            bare(root).navigationDestination(for: Screen.self) { bare(ScreenView(screen: $0)) }
        }
    }

    private func bare(_ view: some View) -> some View {
        view
            .foregroundStyle(.ink)
            .background { Rectangle().fill(.paper).ignoresSafeArea() }
            #if os(iOS)
            .toolbar(.hidden, for: .navigationBar)
            .background { SwipeBack() }
            #endif
            // What opens on a stack doesn't get the values set outside it on every system.
            .environment(\.isWide, isWide)
    }
}

/// The root screen of a place.
struct PlaceView: View {
    let place: Place

    var body: some View {
        switch place {
        case .queue: QueueView()
        case .cases: CasesView()
        case .settings: SettingsView()
        }
    }
}

struct ScreenView: View {
    let screen: Screen

    var body: some View {
        switch screen {
        case .provider: ProviderView()
        case .signIn(let provider, let account): SignInView(providerID: provider, accountID: account)
        case .yourDetails: YourDetailsView()
        case .watchedFolder(let id): WatchedFolderView(accountID: id)
        case .addCompanies: AddCompaniesView()
        case .imported(let summary): ImportedView(summary: summary)
        case .sort(let kept): SortView(startsWithKept: kept)
        case .search: SearchView()
        case .company(let id): CompanyView(id: id)
        case .contact(let id): ContactView(id: id)
        case .request(let id): RequestView(id: id)
        case .review: ReviewView()
        case .letter(let id): LetterView(id: id)
        case .sending: SendingView()
        case .sent(let count): SentView(count: count)
        case .privacyCase(let id): CaseView(id: id)
        case .mail(let id, let mail): MailView(caseID: id, mailID: mail)
        case .label(let id, let mail): LabelView(caseID: id, mailID: mail)
        case .draft(let id, let kind, let reply): DraftView(caseID: id, kind: kind, answering: reply)
        case .markByHand(let id): MarkByHandView(caseID: id)
        case .complaint(let id): ComplaintFileView(caseID: id)
        case .mailbox(let id): MailboxView(id: id)
        }
    }
}

/// The three places at the bottom of a phone's screen.
private struct BottomBar: View {
    var body: some View {
        VStack(spacing: 0) {
            Hairline()
            HStack(spacing: 0) {
                ForEach(Place.allCases, id: \.self) { PlaceButton(place: $0).frame(maxWidth: .infinity) }
            }
            .padding(.horizontal, Metric.margin)
            .padding(.top, 6)
        }
        .background { Rectangle().fill(.paper).ignoresSafeArea() }
    }
}

/// Opens a place: its symbol above its name on a phone, next to it in the Mac's sidebar.
struct PlaceButton: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    let place: Place
    var isInSidebar = false

    private var isOpen: Bool { navigator.place == place }

    var body: some View {
        let count = model.count(in: place)
        Button { navigator.choose(place) } label: {
            if isInSidebar {
                HStack(spacing: 10) {
                    symbol.frame(width: 22)
                    place.title.type(TypeStyle(size: 16, weight: isOpen ? 650 : 500, relativeTo: .headline)).frame(maxWidth: .infinity, alignment: .leading)
                    if count > 0 { CountBadge(count: count) }
                }
                .padding(.horizontal, Metric.inset)
                .frame(minHeight: 44)
                .background(isOpen ? Color.shade : Color.clear, in: .rect(cornerRadius: 9))
            } else {
                VStack(spacing: 3) {
                    symbol.frame(height: 24).overlay(alignment: .topTrailing) {
                        if count > 0 { CountBadge(count: count).fixedSize().alignmentGuide(.trailing) { $0[.leading] + 8 }.offset(y: -3) }
                    }
                    place.title.type(TypeStyle(size: 12, weight: isOpen ? 650 : 500, relativeTo: .caption)).foregroundStyle(isOpen ? Color.ink : Color.quiet)
                }
                .frame(minWidth: 72, minHeight: 48)
            }
        }
        .buttonStyle(.row)
        .accessibilityAddTraits(isOpen ? .isSelected : [])
    }

    private var symbol: some View {
        Image(systemName: place.symbol).font(.system(size: 18, weight: .medium)).foregroundStyle(isOpen ? Color.ink : Color.quiet).accessibilityHidden(true)
    }
}

/// How many things in a place need the person.
struct CountBadge: View {
    var count: Int

    var body: some View {
        Text(verbatim: "\(count)").type(TypeStyle(size: 13, weight: 700, relativeTo: .caption)).padding(.horizontal, 7).padding(.vertical, 1).background(.marker, in: .capsule)
    }
}

extension AppModel {
    /// What waits for the person in a place.
    func count(in place: Place) -> Int {
        switch place {
        case .queue: ready.count + unclearMails.count
        case .cases: needingYou.count
        case .settings: 0
        }
    }
}

extension Navigator {
    /// Opens a place, or goes back to its first screen when it's open already.
    func choose(_ place: Place) {
        if self.place == place { path = [] } else { self.place = place }
    }
}

extension Place {
    var symbol: String {
        switch self {
        case .queue: "tray"
        case .cases: "folder"
        case .settings: "gearshape"
        }
    }

    var title: Text {
        switch self {
        case .queue: Text("Queue")
        case .cases: Text("Cases")
        case .settings: Text("Settings")
        }
    }
}

/// The places in the menu bar, with their keys.
struct PlaceCommands: Commands {
    let navigator: Navigator

    var body: some Commands {
        CommandGroup(before: .toolbar) {
            Button("Queue") { navigator.go(to: .queue) }.keyboardShortcut("1")
            Button("Cases") { navigator.go(to: .cases) }.keyboardShortcut("2")
            Button("Settings") { navigator.go(to: .settings) }.keyboardShortcut("3")
        }
    }
}

#if os(iOS)
/// Keeps the swipe from the edge, which the system switches off together with its bar.
private struct SwipeBack: UIViewControllerRepresentable {
    final class Controller: UIViewController, UIGestureRecognizerDelegate {
        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            navigationController?.interactivePopGestureRecognizer?.delegate = self
        }

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            navigationController?.interactivePopGestureRecognizer?.delegate = self
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            (navigationController?.viewControllers.count ?? 0) > 1
        }
    }

    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) {}
}
#endif
