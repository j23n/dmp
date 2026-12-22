import SwiftUI

/// The thick line that opens and closes a list.
struct Rule: View {
    var body: some View { Rectangle().fill(.ink).frame(height: Metric.rule).accessibilityHidden(true) }
}

/// The thin line between two rows.
struct Hairline: View {
    var body: some View { Rectangle().fill(.ink).frame(height: 1).accessibilityHidden(true) }
}

/// Rows between two thick lines, divided by thin ones.
struct RuledList<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Rule()
            Group(subviews: content) { rows in
                ForEach(rows) { row in
                    if row.id != rows.first?.id { Hairline() }
                    row
                }
            }
            Rule()
        }
    }
}

/// A heading with what belongs to it.
struct Block<Content: View>: View {
    private let title: Text
    private let spacing: CGFloat
    private let content: Content

    init(_ title: LocalizedStringKey, spacing: CGFloat = 8, @ViewBuilder content: () -> Content) {
        self.title = Text(title)
        self.spacing = spacing
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            title.type(.sectionHead).accessibilityAddTraits(.isHeader)
            content
        }
    }
}

/// One row: a title, a line below it, and something on the right.
struct Row<Trailing: View>: View {
    var title: Text
    var detail: Text?
    var opens = false
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                title.type(.rowTitle)
                detail?.type(.detail).foregroundStyle(.quiet)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing
            if opens { Chevron() }
        }
        .padding(.vertical, 10)
        .frame(minHeight: 56)
        .contentShape(.rect)
    }
}

extension Row where Trailing == EmptyView {
    init(_ title: Text, _ detail: Text? = nil, opens: Bool = false) {
        self.init(title: title, detail: detail, opens: opens) { EmptyView() }
    }
}

/// A company in a list, by its name in large type.
struct NameRow: View {
    var name: String
    var detail: Text
    var chip: Text?
    var opens = false

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text(verbatim: name).type(.display(24)).lineLimit(1).minimumScaleFactor(0.5)
                detail.type(.detail).foregroundStyle(.quiet)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let chip { Chip(text: chip) }
            if opens { Chevron() }
        }
        .padding(.vertical, 12)
        .contentShape(.rect)
    }
}

/// What something is on the left, and its value on the right.
struct ValueRow: View {
    var label: LocalizedStringKey
    var value: String

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                name
                Spacer(minLength: 0)
                number.lineLimit(1)
            }
            VStack(alignment: .leading, spacing: 3) {
                name
                number
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 11)
        .accessibilityElement(children: .combine)
    }

    private var name: some View { Text(label).type(.detail).foregroundStyle(.quiet) }
    private var number: some View { Text(verbatim: value).type(TypeStyle(size: 15, weight: 700, relativeTo: .subheadline)).textSelection(.enabled) }
}

struct Chevron: View {
    var down = false

    var body: some View {
        Image(systemName: down ? "chevron.down" : "chevron.right").font(.system(size: 13, weight: .heavy)).accessibilityHidden(true)
    }
}

struct Chip: View {
    var text: Text

    var body: some View {
        text.type(.chip).lineLimit(1).fixedSize().padding(.horizontal, 8).padding(.vertical, 6).overlay { Rectangle().strokeBorder(.ink, lineWidth: 2) }
    }
}

/// Small print below a list.
struct Note: View {
    private let text: Text
    init(_ text: LocalizedStringKey) { self.text = Text(text) }
    init(_ text: Text) { self.text = text }

    var body: some View {
        text.type(.note).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
    }
}

extension Text {
    /// Text on yellow, as if someone had run a marker over it.
    init(marked text: String) {
        var marked = AttributedString(text)
        marked.swiftUI.backgroundColor = Color.marker
        marked.swiftUI.foregroundColor = Color.ink
        self.init(marked)
    }

    /// A sentence with some of its words marked, in quotation marks.
    init(quote: String, highlight: String?) {
        var text = AttributedString(String(localized: "“\(quote)”"))
        if let highlight, let range = text.range(of: highlight) {
            text[range].swiftUI.backgroundColor = Color.marker
            text[range].swiftUI.foregroundColor = Color.ink
        }
        self.init(text)
    }
}
