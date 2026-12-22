import SwiftUI

/// A company's name in a list of cases. How much of it is covered shows how far the case is.
struct CompanyName: View {
    enum State: Equatable {
        case plain
        /// On yellow: the case waits for the person.
        case needsYou
        /// A black bar covers the name from the right, more of it each day.
        case waiting(elapsed: Double)
        /// Only the first letter is left.
        case closed
    }

    var name: String
    var state: State
    var size: CGFloat = 32

    /// How much a bar covers at most, so a name can still be read while its case is open.
    private static let longestBar = 0.8

    var body: some View {
        Text(verbatim: name)
            .type(.display(size))
            .lineLimit(1)
            .minimumScaleFactor(0.4)
            .padding(.horizontal, 5)
            .padding(.vertical, 3)
            .background { if state == .needsYou { Rectangle().fill(.marker) } }
            .overlay { bar }
            .padding(.leading, -5)
            .accessibilityElement()
            .accessibilityLabel(Text(verbatim: name))
    }

    @ViewBuilder private var bar: some View {
        switch state {
        case .plain, .needsYou: EmptyView()
        case .waiting(let elapsed):
            GeometryReader { space in
                Rectangle().fill(.ink)
                    .frame(width: space.size.width * min(max(elapsed, 0), 1) * Self.longestBar)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        case .closed:
            HStack(spacing: 0) {
                Text(verbatim: String(name.prefix(1))).type(.display(size)).padding(.leading, 5).hidden()
                Rectangle().fill(.ink)
            }
        }
    }
}

/// The name as the title of its own screen.
struct NameTitle: View {
    var name: String

    var body: some View {
        Text(verbatim: name).type(.display(56)).lineLimit(1).minimumScaleFactor(0.35)
            .frame(maxWidth: .infinity, alignment: .leading).accessibilityAddTraits(.isHeader)
    }
}
