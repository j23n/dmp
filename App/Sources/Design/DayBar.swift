import SwiftUI

/// The time a company has. It fills as the days pass, in grey: a black bar means that something is erased.
struct DayBar: View {
    var days: Int
    var gone: Int
    /// The first deadline, when the company got more time.
    var firstDeadline: Int?

    var body: some View {
        GeometryReader { space in
            let day = space.size.width / CGFloat(max(days, 1))
            ZStack(alignment: .leading) {
                Rectangle().fill(.track)
                RoundedRectangle(cornerRadius: 3).fill(.outline).frame(width: day * CGFloat(min(max(gone, 0), days)))
                if let firstDeadline { Rectangle().fill(.ink).frame(width: 2).offset(x: day * CGFloat(firstDeadline) - 1) }
            }
        }
        .frame(height: 12)
        .clipShape(.rect(cornerRadius: 3))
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
        .type(.note)
        .foregroundStyle(.quiet)
        .drawsMarks()
    }
}
