import SwiftUI

/// The time a company has, one cell for each day. Days that are gone are black.
struct DayBar: View {
    var days: Int
    var gone: Int
    /// The first deadline, when the company got more time.
    var firstDeadline: Int?
    var height: CGFloat = 28

    var body: some View {
        Canvas { context, size in
            let cell = size.width / CGFloat(max(days, 1))
            context.fill(Path(CGRect(x: 0, y: 0, width: cell * CGFloat(min(max(gone, 0), days)), height: size.height)), with: .color(.ink))
            func line(at day: Int, width: CGFloat) {
                context.fill(Path(CGRect(x: cell * CGFloat(day) - width / 2, y: 0, width: width, height: size.height)), with: .color(.ink))
            }
            // Cells narrower than this would run together.
            if cell > 6 { for day in stride(from: max(gone, 0) + 1, to: days, by: 1) { line(at: day, width: 1.5) } }
            if let firstDeadline { line(at: firstDeadline, width: Metric.rule) }
        }
        .overlay { Rectangle().strokeBorder(.ink, lineWidth: 2) }
        .frame(height: height)
        .accessibilityElement()
        .accessibilityLabel(Text("Day \(gone) of \(days)"))
    }
}

/// Three labels below a day bar.
struct DayLabels: View {
    var start: Text
    var middle: Text?
    var end: Text

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            start.frame(maxWidth: .infinity, alignment: .leading)
            if let middle { middle.fixedSize() }
            end.frame(maxWidth: .infinity, alignment: .trailing)
        }
        .type(TypeStyle(size: 15, weight: 700, relativeTo: .footnote))
    }
}
