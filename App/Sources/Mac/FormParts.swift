#if os(macOS)
import SwiftUI

/// One line of a form in a window: the label at the right of its column, the fields next to it.
struct FormRow<Content: View>: View {
    var label: Text?
    var note: Text?
    @ViewBuilder let content: Content

    init(_ label: LocalizedStringKey? = nil, note: Text? = nil, @ViewBuilder content: () -> Content) {
        self.label = label.map { Text($0) }
        self.note = note
        self.content = content()
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            (label ?? Text(verbatim: "")).type(.value).frame(width: 170, alignment: .trailing).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) { content }
                note?.type(.note).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// A menu that shows its value in a box like a text field's.
struct MenuField<Choices: View>: View {
    var label: LocalizedStringKey
    var value: String
    @ViewBuilder var choices: Choices

    var body: some View {
        Menu { choices } label: {
            HStack(spacing: 8) {
                Text(verbatim: value).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                Chevron(down: true)
            }
            .boxed()
            .contentShape(.rect)
        }
        .menuStyle(.button)
        .buttonStyle(.row)
        .menuIndicator(.hidden)
        .accessibilityLabel(label)
        .accessibilityValue(Text(verbatim: value))
    }
}
#endif
