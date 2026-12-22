import SwiftUI

/// A company's name in a list of cases, on yellow when the case waits for the person.
struct CompanyName: View {
    var name: String
    var needsYou = false
    var size: CGFloat = 25

    /// The yellow around the name.
    private static let margin: CGFloat = 6

    var body: some View {
        Text(verbatim: name)
            .type(.display(size))
            .lineLimit(1)
            .minimumScaleFactor(0.4)
            .padding(.horizontal, Self.margin)
            .padding(.vertical, 2)
            .background { if needsYou { RoundedRectangle(cornerRadius: 5).fill(.marker) } }
            .padding(.leading, -Self.margin)
    }
}

/// The name as the title of its own screen.
struct NameTitle: View {
    var name: String

    var body: some View {
        Text(verbatim: name).type(.placeTitle).lineLimit(1).minimumScaleFactor(0.35)
            .frame(maxWidth: .infinity, alignment: .leading).accessibilityAddTraits(.isHeader)
    }
}
