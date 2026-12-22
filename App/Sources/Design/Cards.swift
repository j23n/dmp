import SwiftUI

/// The line between two rows.
struct Hairline: View {
    var body: some View { Rectangle().fill(.divider).frame(height: 1).accessibilityHidden(true) }
}

/// A white card for anything that isn't a list.
struct Card<Content: View>: View {
    var needsYou = false
    var spacing: CGFloat = 10
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) { content }
            .padding(.horizontal, Metric.inset)
            .padding(.vertical, 18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(needsYou ? Color.attention : Color.paper, in: .rect(cornerRadius: Metric.cardCorner))
    }
}

/// Rows on a white card, with a line between them.
struct ListCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group(subviews: content) { rows in
                ForEach(rows) { row in
                    if row.id != rows.first?.id { Hairline() }
                    row
                }
            }
        }
        .padding(.horizontal, Metric.inset)
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.paper, in: .rect(cornerRadius: Metric.cardCorner))
    }
}

/// The question that a case, or the app, has for the person: yellow when they have to do something, white when
/// it only says where things stand. A screen shows one yellow card at most.
struct QuestionCard<Content: View>: View {
    /// The company, where nothing else on the screen names it.
    var name: String?
    /// Which one it is of several, such as "1 of 5".
    var position: Text?
    var question: Text
    var explanation: Text?
    var needsYou = true
    /// Opens what the card is about.
    var open: (() -> Void)?
    @ViewBuilder let content: Content

    var body: some View {
        Card(needsYou: needsYou, spacing: 9) {
            if let open {
                Button(action: open) { head }.buttonStyle(.row)
            } else {
                head
            }
            content
        }
    }

    private var head: some View {
        VStack(alignment: .leading, spacing: 9) {
            if name != nil || position != nil {
                HStack(spacing: 12) {
                    if let name { Text(verbatim: name).type(.cardName).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading) }
                    position?.type(.note).foregroundStyle(.quiet)
                }
            }
            question.type(.question).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            if let explanation { Prose(explanation) }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The heading above a card.
struct SectionHead: View {
    private let text: Text
    init(_ text: LocalizedStringKey) { self.text = Text(text) }
    init(_ text: Text) { self.text = text }

    var body: some View { text.type(.sectionHead).foregroundStyle(.quiet).padding(.horizontal, 4).accessibilityAddTraits(.isHeader) }
}

/// A heading with the card that belongs to it.
struct Block<Content: View>: View {
    private let title: Text
    private let content: Content

    init(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) { self.init(Text(title), content: content) }
    init(_ title: Text, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHead(title)
            content
        }
        .padding(.top, 6)
    }
}

/// One row: a title, a line below it, and something on the right.
struct Row<Trailing: View>: View {
    var title: Text
    var detail: Text?
    var opens = false
    /// Whether the title is a name, which is heavier.
    var isName = false
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                title.type(isName ? .name : .rowTitle)
                detail?.type(.detail).foregroundStyle(.quiet)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing
            if opens { Chevron() }
        }
        .padding(.vertical, 10)
        .frame(minHeight: Metric.row)
        .contentShape(.rect)
    }
}

extension Row where Trailing == EmptyView {
    init(_ title: Text, _ detail: Text? = nil, opens: Bool = false) {
        self.init(title: title, detail: detail, opens: opens) { EmptyView() }
    }

    /// A company, or anything else with a name.
    init(name: String, _ detail: Text? = nil, opens: Bool = false) {
        self.init(title: Text(verbatim: name), detail: detail, opens: opens, isName: true) { EmptyView() }
    }
}

/// What something is on the left, and its value on the right.
struct ValueRow: View {
    var label: LocalizedStringKey
    var value: String
    /// Closer together, below something else.
    var isCompact = false

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                name
                Spacer(minLength: 0)
                text.lineLimit(1)
            }
            VStack(alignment: .leading, spacing: 3) {
                name
                text
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .type(isCompact ? .note : .value)
        .padding(.vertical, isCompact ? 0 : 12)
        .accessibilityElement(children: .combine)
    }

    private var name: some View { Text(label).foregroundStyle(.quiet) }
    private var text: some View { Text(verbatim: value).textSelection(.enabled) }
}

/// Something about the person that a company has erased: a black bar as wide as the text it covers.
struct ErasedRow: View {
    var label: LocalizedStringKey
    var text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text(label).foregroundStyle(.quiet)
            Spacer(minLength: 0)
            Text(verbatim: text).lineLimit(1).foregroundStyle(.clear).background(.ink, in: .rect(cornerRadius: 3))
        }
        .type(.value)
        .padding(.vertical, 12)
        .accessibilityElement()
        .accessibilityLabel(Text("\(Text(label)), erased"))
    }
}

struct Chevron: View {
    var down = false

    var body: some View {
        Image(systemName: down ? "chevron.down" : "chevron.right").font(.system(size: 12, weight: .medium)).foregroundStyle(.quiet).accessibilityHidden(true)
    }
}

struct Chip: View {
    var text: Text

    var body: some View {
        text.type(.chip).lineLimit(1).fixedSize().padding(.horizontal, 8).padding(.vertical, 5).background(.shade, in: .rect(cornerRadius: 6))
    }
}

/// Small print below a card.
struct Note: View {
    private let text: Text
    init(_ text: LocalizedStringKey) { self.text = Text(text) }
    init(_ text: Text) { self.text = text }

    var body: some View {
        text.type(.note).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 4)
    }
}

/// A paragraph.
struct Prose: View {
    private let text: Text
    private let isQuiet: Bool

    init(_ text: LocalizedStringKey, isQuiet: Bool = false) { self.init(Text(text), isQuiet: isQuiet) }
    init(_ text: Text, isQuiet: Bool = false) {
        self.text = text
        self.isQuiet = isQuiet
    }

    var body: some View {
        text.type(.body).foregroundStyle(isQuiet ? AnyShapeStyle(.quiet) : AnyShapeStyle(.foreground)).fixedSize(horizontal: false, vertical: true)
    }
}

/// A symbol in front of a line of text.
struct SymbolLine: View {
    var symbol: String
    var text: Text

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: symbol).font(.system(size: 14, weight: .medium)).frame(width: 20).accessibilityHidden(true)
            text.type(.detail).fixedSize(horizontal: false, vertical: true)
        }
    }
}
