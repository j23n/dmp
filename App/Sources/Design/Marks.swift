import SwiftUI

/// Words with a marker run over them, or covered by a black bar. `drawsMarks()` draws both.
/// Without it the words look like any others.
private struct Mark: TextAttribute {
    enum Kind { case marker, cover }
    var kind: Kind
}

extension Text {
    /// Text on yellow, as if someone had run a marker over it.
    init(marked text: String) { self = Text(verbatim: text).customAttribute(Mark(kind: .marker)) }

    /// A black bar as wide as this many letters.
    init(covered letters: Int) { self = Text(verbatim: String(repeating: "m", count: letters)).customAttribute(Mark(kind: .cover)) }

    /// A sentence with some of its words marked, in quotation marks.
    init(quote: String, highlight: String?) {
        let range = highlight.flatMap { quote.range(of: $0) } ?? quote.endIndex..<quote.endIndex
        let before = Text(verbatim: String(quote[..<range.lowerBound])), after = Text(verbatim: String(quote[range.upperBound...]))
        self.init("“\(before)\(Text(marked: String(quote[range])))\(after)”")
    }
}

private struct MarkRenderer: TextRenderer {
    /// How far the marker reaches past the words.
    private static let overhang: CGFloat = 3

    var displayPadding: EdgeInsets { EdgeInsets(top: 0, leading: Self.overhang, bottom: 0, trailing: Self.overhang) }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for line in layout {
            // Neighboring runs with the same mark share one bar.
            var bars: [(kind: Mark.Kind, frame: CGRect)] = []
            for run in line {
                guard let mark = run[Mark.self] else { continue }
                let frame = run.typographicBounds.rect
                if let last = bars.last, last.kind == mark.kind, abs(last.frame.maxX - frame.minX) < 1 {
                    bars[bars.count - 1].frame = last.frame.union(frame)
                } else {
                    bars.append((mark.kind, frame))
                }
            }
            for bar in bars {
                let frame = bar.kind == .marker ? bar.frame.insetBy(dx: -Self.overhang, dy: 0) : bar.frame.insetBy(dx: 0, dy: 1)
                context.fill(Path(roundedRect: frame, cornerRadius: 3), with: .color(bar.kind == .marker ? .marker : .ink))
            }
            for run in line where run[Mark.self]?.kind != .cover { context.draw(run) }
        }
    }
}

extension View {
    /// Draws the marks in the texts of this view.
    func drawsMarks() -> some View { textRenderer(MarkRenderer()) }
}

/// Something about the person that a company has erased: a black bar as wide as the text it covers.
struct Erased: View {
    var text: String
    /// What the bar covers, for VoiceOver, such as "Your address, erased".
    var label: LocalizedStringKey

    var body: some View {
        Text(verbatim: text)
            .lineLimit(1)
            .foregroundStyle(.clear)
            .background(.ink, in: .rect(cornerRadius: 3))
            .accessibilityElement()
            .accessibilityLabel(label)
    }
}
