import SwiftUI

/// Dark on light. Yellow only means that something needs the person.
extension ShapeStyle where Self == Color {
    static var ink: Color { Color(hex: 0x1C1C1E) }
    /// The card with the question that needs the person.
    static var attention: Color { Color(hex: 0xFCF3B0) }
    /// Cards, and text on ink.
    static var paper: Color { Color(hex: 0xFFFFFF) }
    /// Behind the cards.
    static var page: Color { Color(hex: 0xF3F3F0) }
    /// Behind the list at the side of a wide screen.
    static var sidebar: Color { Color(hex: 0xEBEBE6) }
    /// Text that is read second.
    static var quiet: Color { Color(hex: 0x5F5F66) }
    /// Second buttons, chips, and the row that is open.
    static var shade: Color { Color(hex: 0xEDEDE8) }
    /// The lines between rows.
    static var divider: Color { Color(hex: 0xE3E3E0) }
    /// Around fields and choices that aren't chosen.
    static var outline: Color { Color(hex: 0x85858C) }
    /// Around the Mac's buttons and fields.
    static var edge: Color { Color(hex: 0xC9C9C3) }
    /// Below a link.
    static var underline: Color { Color(hex: 0xA9A9A6) }
}

private extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

/// The text styles, in the system font. Each has a size for touch screens and a smaller one for the Mac, and
/// grows with the person's text size.
struct TypeStyle {
    var size: CGFloat
    var weight: Font.Weight
    /// Space between letters, as a share of the size.
    var tracking: CGFloat
    /// Space between lines, in points at the normal size.
    var leading: CGFloat
    var relativeTo: Font.TextStyle

    init(_ size: CGFloat, mac: CGFloat, _ weight: Font.Weight = .regular, tracking: CGFloat = 0, leading: CGFloat = 0, relativeTo: Font.TextStyle = .body) {
        #if os(macOS)
        self.size = mac
        #else
        self.size = size
        #endif
        self.weight = weight
        self.tracking = tracking
        self.leading = leading
        self.relativeTo = relativeTo
    }

    /// "Take it all back."
    static let welcome = TypeStyle(40, mac: 34, .bold, tracking: -0.015, relativeTo: .largeTitle)
    static let story = TypeStyle(20, mac: 17, leading: 9, relativeTo: .title3)
    /// The title of a screen.
    static let title = TypeStyle(30, mac: 24, .bold, tracking: -0.015, relativeTo: .largeTitle)
    /// The question on a card.
    static let question = TypeStyle(24, mac: 19, .bold, tracking: -0.012, relativeTo: .title2)
    /// The title of a panel.
    static let panelTitle = TypeStyle(22, mac: 18, .bold, tracking: -0.012, relativeTo: .title2)
    /// The title of a card that asks nothing, and the subject of a letter.
    static let cardTitle = TypeStyle(18, mac: 15, .semibold, tracking: -0.01, leading: 2, relativeTo: .headline)
    /// The name in the bar above a screen.
    static let barTitle = TypeStyle(17, mac: 16, .semibold, relativeTo: .headline)
    static let name = TypeStyle(17, mac: 14, .semibold, relativeTo: .headline)
    /// Above the question on a card.
    static let cardName = TypeStyle(15, mac: 13, .semibold, relativeTo: .headline)
    static let rowTitle = TypeStyle(16, mac: 13, .medium)
    static let action = TypeStyle(17, mac: 13, .semibold, relativeTo: .headline)
    static let quietAction = TypeStyle(17, mac: 13, .medium, relativeTo: .headline)
    static let link = TypeStyle(15, mac: 13, .medium, relativeTo: .subheadline)
    static let body = TypeStyle(16, mac: 14, leading: 4)
    static let field = TypeStyle(17, mac: 13)
    static let value = TypeStyle(16, mac: 13)
    static let detail = TypeStyle(15, mac: 12, leading: 2, relativeTo: .subheadline)
    static let label = TypeStyle(15, mac: 13, .semibold, relativeTo: .subheadline)
    static let sectionHead = TypeStyle(15, mac: 12, .semibold, relativeTo: .headline)
    static let note = TypeStyle(14, mac: 12, leading: 3, relativeTo: .footnote)
    static let columnHead = TypeStyle(14, mac: 12, .semibold, relativeTo: .footnote)
    static let chip = TypeStyle(14, mac: 12, .semibold, relativeTo: .footnote)
    static let number = TypeStyle(30, mac: 24, .bold, tracking: -0.015, relativeTo: .title)
}

private struct TypeModifier: ViewModifier {
    let style: TypeStyle
    @ScaledMetric private var scale: CGFloat

    init(style: TypeStyle) {
        self.style = style
        _scale = ScaledMetric(wrappedValue: 1, relativeTo: style.relativeTo)
    }

    func body(content: Content) -> some View {
        content
            .font(.system(size: style.size * scale, weight: style.weight))
            .tracking(style.tracking * style.size * scale)
            .lineSpacing(style.leading * scale)
    }
}

extension View {
    func type(_ style: TypeStyle) -> some View { modifier(TypeModifier(style: style)) }
}

/// Sizes in points: larger where fingers tap, smaller for a pointer.
enum Metric {
    #if os(macOS)
    /// From the edge of the screen to its cards.
    static let margin: CGFloat = 24
    /// Between cards.
    static let gap: CGFloat = 12
    static let cardCorner: CGFloat = 14
    static let buttonCorner: CGFloat = 7
    static let fieldCorner: CGFloat = 6
    static let button: CGFloat = 30
    static let field: CGFloat = 28
    /// The smallest thing to press.
    static let target: CGFloat = 30
    static let row: CGFloat = 44
    static let choice: CGFloat = 18
    /// The widest a column of cards gets.
    static let column: CGFloat = 620
    #else
    static let margin: CGFloat = 16
    static let gap: CGFloat = 14
    static let cardCorner: CGFloat = 18
    static let buttonCorner: CGFloat = 14
    static let fieldCorner: CGFloat = 10
    static let button: CGFloat = 50
    static let field: CGFloat = 48
    static let target: CGFloat = 44
    static let row: CGFloat = 56
    static let choice: CGFloat = 24
    static let column: CGFloat = 640
    #endif
    /// From the edge of a card to its text.
    static let inset: CGFloat = 20
}
