import CoreText
import SwiftUI

/// The design has three colors. Yellow only means "needs you", or marks the words that matter.
extension ShapeStyle where Self == Color {
    static var ink: Color { Color(.sRGB, red: 11 / 255, green: 11 / 255, blue: 11 / 255) }
    static var paper: Color { Color(.sRGB, white: 1) }
    static var marker: Color { Color(.sRGB, red: 242 / 255, green: 245 / 255, blue: 61 / 255) }
    /// Text that is read second.
    static var quiet: Color { Color(.sRGB, red: 74 / 255, green: 74 / 255, blue: 74 / 255) }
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
        guard let descriptor else { return .system(size: size, weight: weight > 600 ? .heavy : .medium) }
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
        TypeStyle(size: size, weight: 900, width: 112, tracking: -0.03, relativeTo: size > 30 ? .largeTitle : .title2)
    }

    static let screenTitle = display(36)
    static let headline = display(34)
    static let sectionHead = TypeStyle(size: 18, weight: 800, tracking: -0.015, relativeTo: .headline)
    static let bigHead = TypeStyle(size: 22, weight: 800, tracking: -0.015, relativeTo: .title3)
    static let action = TypeStyle(size: 18, weight: 800, relativeTo: .headline)
    static let link = TypeStyle(size: 17, weight: 800, relativeTo: .headline)
    static let rowTitle = TypeStyle(size: 17, weight: 700, relativeTo: .headline)
    static let detail = TypeStyle(size: 15, weight: 500, leading: 2, relativeTo: .subheadline)
    static let label = TypeStyle(size: 15, weight: 800, relativeTo: .subheadline)
    static let body = TypeStyle(size: 16, weight: 450, leading: 4)
    static let quote = TypeStyle(size: 22, weight: 500, tracking: -0.01, leading: 6, relativeTo: .title2)
    static let note = TypeStyle(size: 14, weight: 450, leading: 3, relativeTo: .footnote)
    static let chip = TypeStyle(size: 14, weight: 700, relativeTo: .footnote)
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
    static let rule: CGFloat = 3
    /// Text columns on a wide screen don't get longer lines than this.
    static let readable: CGFloat = 640
}
