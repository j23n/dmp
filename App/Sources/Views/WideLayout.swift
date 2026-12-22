import Model
import SwiftUI

/// The three places with room for columns: a sidebar on the Mac, a bar at the top on the iPad.
struct WideLayout: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator

    var body: some View {
        #if os(macOS)
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Place.allCases, id: \.self) { PlaceButton(place: $0, isInSidebar: true) }
                Spacer()
                Note("Checks your mail every 15 minutes while it’s open").padding(.horizontal, Metric.inset)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, Metric.margin)
            .frame(width: 200, alignment: .leading)
            Divide()
            columns
        }
        #else
        VStack(spacing: 0) {
            Segments(choices: Place.allCases, chosen: navigator.place, fills: false, choose: { navigator.choose($0) }) { place in
                HStack(spacing: 8) {
                    place.title
                    if model.count(in: place) > 0 { CountBadge(count: model.count(in: place)) }
                }
            }
            .padding(.vertical, 8)
            Hairline()
            columns
        }
        #endif
    }

    @ViewBuilder private var columns: some View {
        switch navigator.place {
        case .queue: QueueColumns()
        case .cases: CaseColumns()
        case .settings: Front { SettingsView() }
        }
    }
}

/// The line between two columns.
struct Divide: View {
    var body: some View { Rectangle().fill(.hairline).frame(width: 1).ignoresSafeArea().accessibilityHidden(true) }
}

/// The front screen of the place, or its first one.
private struct Front<Root: View>: View {
    @Environment(Navigator.self) private var navigator
    @ViewBuilder let root: Root

    var body: some View {
        if let screen = navigator.path.last { ScreenView(screen: screen).id(screen) } else { root }
    }
}

/// The queue as a table, and the review as a list of letters next to the one that is open.
private struct QueueColumns: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator

    private var isReviewing: Bool {
        switch navigator.path.last {
        case .review, .letter: true
        default: false
        }
    }

    private var letter: QueueItem.ID? {
        if case .letter(let id) = navigator.path.last, model.review.contains(where: { $0.id == id }) { return id }
        return model.review.first?.id
    }

    var body: some View {
        if isReviewing {
            HStack(spacing: 0) {
                ReviewView(selected: letter).frame(width: 290)
                Divide()
                if let letter { LetterView(id: letter).id(letter) } else { Color.clear }
            }
        } else {
            Front { SortView(startsWithKept: false) }
        }
    }
}

/// The list of cases next to the one that is open.
private struct CaseColumns: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator

    private var selected: PrivacyCase.ID? {
        if case .privacyCase(let id) = navigator.path.first, model.cases.contains(where: { $0.id == id }) { return id }
        return model.openCases.first?.id ?? model.closedCases.first?.id
    }

    var body: some View {
        HStack(spacing: 0) {
            CasesView(selected: selected).frame(width: 300)
            Divide()
            if let screen = navigator.path.last, !isCase(screen) {
                ScreenView(screen: screen).id(screen)
            } else if let selected {
                CaseView(id: selected).id(selected)
            } else {
                Color.clear
            }
        }
        .onChange(of: navigator.path.isEmpty, initial: true) {
            // Kept, so the case stays in front when a check changes the order of the list.
            if let selected, navigator.path.isEmpty { navigator.path = [.privacyCase(selected)] }
        }
    }

    private func isCase(_ screen: Screen) -> Bool {
        if case .privacyCase = screen { true } else { false }
    }
}
