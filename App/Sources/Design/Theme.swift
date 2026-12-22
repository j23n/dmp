import CoreText
import SwiftUI

/// Dark on white. Yellow only means "needs you", or marks the words that matter.
extension ShapeStyle where Self == Color {
    static var ink: Color { Color(hex: 0x1B1B19) }
    static var paper: Color { Color(hex: 0xFFFFFF) }
    static var marker: Color { Color(hex: 0xFBF08C) }
    /// Text that is read second.
    static var quiet: Color { Color(hex: 0x5B5B56) }
    /// Behind second buttons, chips and the row that is open.
    static var shade: Color { Color(hex: 0xF1F1ED) }
    /// The lines between rows and columns.
    static var hairline: Color { Color(hex: 0xDADAD5) }
    /// Around fields and choices that aren't chosen.
    static var outline: Color { Color(hex: 0x85857F) }
    /// The days a company has left.
    static var track: Color { Color(hex: 0xE4E4DF) }
}

private extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

/// The app's typeface, a variable font (App/Resources/Fonts, SIL Open Font License).
@MainActor
enum Archivo {
    private static let descriptor: CTFontDescriptor? = {
        guard let url = Bundle.main.url(forResource: "Archivo", withExtension: "ttf") else { return nil }
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        return (CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor])?.first
    }()

    /// The font's axes by their four-letter tags, as numbers.
    private static let weightAxis = 0x7767_6874, widthAxis = 0x7764_7468

    static func font(size: CGFloat, weight: CGFloat, width: CGFloat) -> Font {
        guard let descriptor else { return .system(size: size, weight: weight > 600 ? .semibold : .regular) }
        let axes = [NSNumber(value: weightAxis): NSNumber(value: Double(weight)), NSNumber(value: widthAxis): NSNumber(value: Double(width))]
        let varied = CTFontDescriptorCreateCopyWithAttributes(descriptor, [kCTFontVariationAttribute: axes] as CFDictionary)
        return Font(CTFontCreateWithFontDescriptor(varied, size, nil))
    }
}

/// The text styles. Every size grows with the person's text size.
struct TypeStyle {
    var size: CGFloat
    var weight: CGFloat
    var width: CGFloat = 100
    /// Space between letters, as a share of the size.
    var tracking: CGFloat = 0
    /// Space between lines, in points at the normal size.
    var leading: CGFloat = 0
    var relativeTo: Font.TextStyle = .body

    /// Names and headlines.
    static func display(_ size: CGFloat) -> TypeStyle {
        TypeStyle(size: size, weight: 740, width: 102, tracking: -0.022, relativeTo: size > 30 ? .largeTitle : .title2)
    }

    static let placeTitle = display(44)
    static let screenTitle = display(31)
    static let headline = display(26)
    static let sectionHead = TypeStyle(size: 15, weight: 650, relativeTo: .headline)
    static let bigHead = TypeStyle(size: 20, weight: 680, tracking: -0.01, relativeTo: .title3)
    static let subject = TypeStyle(size: 18, weight: 680, tracking: -0.01, leading: 2, relativeTo: .headline)
    static let action = TypeStyle(size: 17, weight: 650, relativeTo: .headline)
    static let rowTitle = TypeStyle(size: 16, weight: 650, relativeTo: .headline)
    static let detail = TypeStyle(size: 15, weight: 400, leading: 2, relativeTo: .subheadline)
    static let value = TypeStyle(size: 15, weight: 500, relativeTo: .subheadline)
    static let label = TypeStyle(size: 15, weight: 650, relativeTo: .subheadline)
    static let columnHead = TypeStyle(size: 14, weight: 650, relativeTo: .footnote)
    static let body = TypeStyle(size: 16, weight: 400, leading: 4)
    static let field = TypeStyle(size: 17, weight: 400)
    static let quote = TypeStyle(size: 19, weight: 400, leading: 6, relativeTo: .title2)
    static let note = TypeStyle(size: 14, weight: 400, leading: 3, relativeTo: .footnote)
    static let chip = TypeStyle(size: 14, weight: 600, relativeTo: .footnote)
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
            .font(Archivo.font(size: style.size * scale, weight: style.weight, width: style.width))
            .tracking(style.tracking * style.size * scale)
            .lineSpacing(style.leading * scale)
    }
}

extension View {
    func type(_ style: TypeStyle) -> some View { modifier(TypeModifier(style: style)) }
}

enum Metric {
    static let margin: CGFloat = 20
    /// How far the grey of an open row reaches past its text.
    static let inset: CGFloat = 12
    /// The corners of buttons.
    static let corner: CGFloat = 12
    /// Text columns on a wide screen don't get longer lines than this.
    static let readable: CGFloat = 640
}
