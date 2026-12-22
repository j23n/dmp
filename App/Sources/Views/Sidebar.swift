import Model
import SwiftUI

/// The layout with room for a sidebar: always on a Mac, and on an iPad that isn't sharing its screen.
struct WideLayout: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator

    var body: some View {
        HStack(spacing: 0) {
            Sidebar(selected: selected)
            Rectangle().fill(.divider).frame(width: 1).ignoresSafeArea().accessibilityHidden(true)
            place.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        #if os(macOS)
        // The bar of each screen is as high as the window's own, which is hidden.
        .ignoresSafeArea(.container, edges: .top)
        .overlay { MacPanels() }
        #endif
        .onChange(of: needsSelection, initial: true) { _, needsSelection in
            // Kept, so the case stays in front when a check changes the order of the list.
            if needsSelection, let first = model.openCases.first ?? model.done.first { navigator.path = [.privacyCase(first.id)] }
        }
    }

    private var lockedOut: MailAccount? { model.accounts.first { $0.id == model.lockedOut } }

    /// The first case opens by itself, unless the mailbox needs the person first.
    private var needsSelection: Bool { navigator.place == .cases && navigator.path.isEmpty && lockedOut == nil && !model.cases.isEmpty }

    private var selected: PrivacyCase.ID? {
        if navigator.place == .cases, case .privacyCase(let id) = navigator.path.first { id } else { nil }
    }

    @ViewBuilder private var place: some View {
        switch navigator.place {
        #if os(macOS)
        case .queue: Front { MacQueue() }
        #else
        case .queue: Front { QueueView() }
        #endif
        case .cases:
            Front {
                if let lockedOut {
                    Page { LockedOutCard(account: lockedOut) }
                } else {
                    Page { QuestionCard(question: Text("Nothing sent yet"), explanation: Text("A case starts when you send a request from the queue."), needsYou: false) { EmptyView() } }
                }
            }
        #if os(macOS)
        // The Mac has them in a window of their own.
        case .settings: Color.clear
        #else
        case .settings: Front { SettingsView() }
        #endif
        }
    }
}

/// The front screen of the place, or its first one.
private struct Front<Root: View>: View {
    @Environment(Navigator.self) private var navigator
    @ViewBuilder let root: Root

    private var screen: Screen? {
        #if os(macOS)
        navigator.path.last { !$0.isPanel }
        #else
        navigator.path.last
        #endif
    }

    var body: some View {
        if let screen { ScreenView(screen: screen).id(screen) } else { root }
    }
}

/// The queue and all cases. Cases that need the person say what they need, the others only how long they still take.
private struct Sidebar: View {
    enum CaseGroup: CaseIterable { case needsYou, waiting, done }

    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    let selected: PrivacyCase.ID?
    @State private var folded: Set<CaseGroup> = [.done]
    @State private var search = ""

    #if os(macOS)
    private static let width: CGFloat = 244, edge: CGFloat = 10
    #else
    private static let width: CGFloat = 320, edge: CGFloat = 14
    #endif

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            top
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    place(.queue, Text("Queue"))
                    #if os(iOS)
                    place(.settings, Text("Settings"))
                    #endif
                    if let locked = model.accounts.first(where: { $0.id == model.lockedOut }) {
                        SidebarRow(title: locked.address, detail: String(localized: "The app can’t read this mailbox"), isOpen: navigator.place == .cases && navigator.path.isEmpty) {
                            navigator.go(to: .cases)
                        }
                        .padding(.top, 8)
                    }
                    if !model.cases.isEmpty { ForEach(CaseGroup.allCases, id: \.self) { section($0) } }
                }
                .padding(.horizontal, Self.edge)
                .padding(.bottom, 12)
            }
            .scrollBounceBehavior(.basedOnSize)
            footer
        }
        .frame(width: Self.width)
        .background { Rectangle().fill(.sidebar).ignoresSafeArea() }
        .onChange(of: selected, initial: true) { _, selected in
            for group in CaseGroup.allCases where cases(in: group).contains(where: { $0.id == selected }) { folded.remove(group) }
        }
    }

    @ViewBuilder private var top: some View {
        #if os(macOS)
        Color.clear.frame(height: 52)
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .medium)).foregroundStyle(.quiet).accessibilityHidden(true)
            TextField(text: $search, prompt: Text("Search")) { EmptyView() }.textFieldStyle(.plain).type(.field).typedExactly().accessibilityLabel("Search companies")
        }
        .padding(.horizontal, 8)
        .frame(height: 28)
        .background(.paper, in: .rect(cornerRadius: 7))
        .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(.divider, lineWidth: 1) }
        .padding(.horizontal, Self.edge)
        .padding(.bottom, 8)
        #else
        ScreenTitle("Cases").padding(.horizontal, 2 * Self.edge).padding(.top, 20).padding(.bottom, 10)
        #endif
    }

    private func place(_ place: Place, _ title: Text) -> some View {
        let count = model.count(in: place), isOpen = navigator.place == place
        return SidebarRow(title: title, value: count > 0 ? "\(count)" : nil, isOpen: isOpen) { navigator.choose(place) }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Group {
                if let problem = model.checkProblem, model.lockedOut == nil {
                    Text(verbatim: problem).lineLimit(3)
                } else if let checked = model.lastCheck {
                    Text("Mail checked \(checked.sinceNow)")
                }
            }
            .type(.note)
            .foregroundStyle(.quiet)
            .frame(maxWidth: .infinity, alignment: .leading)
            CheckButton()
        }
        .padding(.leading, 2 * Self.edge)
        .padding(.trailing, Self.edge)
        .padding(.vertical, 8)
    }

    // MARK: Cases

    private func cases(in group: CaseGroup) -> [PrivacyCase] {
        let cases = switch group {
        case .needsYou: model.needingYou
        case .waiting: model.waiting
        case .done: model.done
        }
        return search.isEmpty ? cases : cases.filter { $0.company.name.localizedCaseInsensitiveContains(search) || $0.company.domain.localizedCaseInsensitiveContains(search) }
    }

    private func title(_ group: CaseGroup) -> Text {
        switch group {
        case .needsYou: Text("Needs you")
        case .waiting: Text("Waiting")
        case .done: Text("Done")
        }
    }

    @ViewBuilder private func section(_ group: CaseGroup) -> some View {
        let items = cases(in: group)
        // A search looks into folded groups too.
        let isOpen = !items.isEmpty && (!folded.contains(group) || !search.isEmpty)
        if group != .needsYou || !items.isEmpty {
            Button { if folded.remove(group) == nil { folded.insert(group) } } label: {
                HStack(spacing: 6) {
                    title(group)
                    Spacer()
                    Text(verbatim: "\(items.count)")
                    Chevron(down: isOpen).imageScale(.small)
                }
                .type(.sectionHead)
                .foregroundStyle(.quiet)
                .padding(.horizontal, SidebarRow.margin)
                .padding(.top, 16)
                .padding(.bottom, 8)
            }
            .buttonStyle(.row)
            .accessibilityAddTraits(.isHeader)
            .accessibilityValue(isOpen ? Text("Open") : Text("Closed"))
            if isOpen { ForEach(items) { row($0, in: group) } }
        }
    }

    private func row(_ item: PrivacyCase, in group: CaseGroup) -> some View {
        let text = StepText.short(model.step(of: item), item, rules: model.rules, isTight: true)
        let value: String? = switch group {
        case .needsYou: nil
        case .waiting: item.outcome == nil ? text : String(localized: "Complaint")
        case .done: item.outcome?.date.shortDay
        }
        return SidebarRow(title: item.company.name, detail: group == .needsYou ? text : nil, value: value, isOpen: item.id == selected) {
            navigator.go(to: .cases, [.privacyCase(item.id)])
        }
    }
}

private struct SidebarRow: View {
    var title: Text
    var detail: String?
    var value: String?
    var isOpen: Bool
    var action: () -> Void

    #if os(macOS)
    static let margin: CGFloat = 10
    private static let height: CGFloat = 30, tallHeight: CGFloat = 44, corner: CGFloat = 7
    #else
    static let margin: CGFloat = 14
    private static let height: CGFloat = 46, tallHeight: CGFloat = 60, corner: CGFloat = 12
    #endif

    init(title: Text, detail: String? = nil, value: String? = nil, isOpen: Bool, action: @escaping () -> Void) {
        (self.title, self.detail, self.value, self.isOpen, self.action) = (title, detail, value, isOpen, action)
    }

    init(title: String, detail: String? = nil, value: String? = nil, isOpen: Bool, action: @escaping () -> Void) {
        self.init(title: Text(verbatim: title), detail: detail, value: value, isOpen: isOpen, action: action)
    }

    var body: some View {
        let second = isOpen ? Color.paper : Color.quiet
        Button(action: action) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    title.type(TypeStyle(16, mac: 13, detail == nil ? .regular : .semibold)).foregroundStyle(isOpen ? Color.paper : Color.ink).lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let value { Text(verbatim: value).type(.note).foregroundStyle(second).lineLimit(1).fixedSize() }
                }
                if let detail { Text(verbatim: detail).type(.note).foregroundStyle(second).lineLimit(1) }
            }
            .padding(.horizontal, Self.margin)
            .frame(minHeight: detail == nil ? Self.height : Self.tallHeight)
            .background(isOpen ? Color.ink : Color.clear, in: .rect(cornerRadius: Self.corner))
        }
        .buttonStyle(.row)
        .accessibilityAddTraits(isOpen ? .isSelected : [])
    }
}
