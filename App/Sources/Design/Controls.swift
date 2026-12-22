import Model
import SwiftUI

/// The large buttons. A screen has one dark button at most: the thing to do next.
struct BlockStyle: ButtonStyle {
    enum Kind { case main, second, text }

    var kind: Kind
    /// Whether it's as wide as its column. One next to other things is smaller.
    var fills = true
    @Environment(\.isEnabled) private var isEnabled

    private var background: Color {
        switch kind {
        case .main: .ink
        case .second: .shade
        case .text: .clear
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .type(.action)
            .multilineTextAlignment(kind == .text ? .center : .leading)
            .lineLimit(fills ? nil : 1)
            .padding(.horizontal, fills ? 20 : 16)
            .padding(.vertical, 8)
            .frame(maxWidth: fills ? .infinity : nil, minHeight: !fills ? 44 : kind == .text ? 46 : 54, alignment: kind == .text ? .center : .leading)
            .foregroundStyle(kind == .main ? Color.paper : Color.ink)
            .background(background, in: .rect(cornerRadius: Metric.corner))
            .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.35)
            .contentShape(.rect)
    }
}

/// An action as text: underlined among other text, plain in the bar at the top.
struct LinkStyle: ButtonStyle {
    var style = TypeStyle.rowTitle
    var isUnderlined = true
    /// A symbol before the text.
    var symbol: String?
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) {
            if let symbol { Image(systemName: symbol).font(.system(size: 15, weight: .medium)).accessibilityHidden(true) }
            configuration.label
                .type(style)
                .multilineTextAlignment(.leading)
                .padding(.vertical, 2)
                .overlay(alignment: .bottom) { if isUnderlined { Rectangle().frame(height: 1) } }
        }
        .opacity(isEnabled ? (configuration.isPressed ? 0.6 : 1) : 0.35)
        .frame(minHeight: 44)
        .contentShape(.rect)
    }
}

/// A whole row to tap.
struct RowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.6 : 1).contentShape(.rect)
    }
}

extension ButtonStyle where Self == BlockStyle {
    static var main: BlockStyle { BlockStyle(kind: .main) }
    static var second: BlockStyle { BlockStyle(kind: .second) }
    /// Only text, in the middle.
    static var text: BlockStyle { BlockStyle(kind: .text) }
}

extension ButtonStyle where Self == LinkStyle {
    static var underlined: LinkStyle { LinkStyle() }
    /// Adds something to the list it stands in.
    static var adding: LinkStyle { LinkStyle(symbol: "plus") }
    /// In the bar at the top of a screen.
    static var bar: LinkStyle { LinkStyle(style: .action, isUnderlined: false) }
}

extension ButtonStyle where Self == RowStyle {
    static var row: RowStyle { RowStyle() }
}

/// A button that is only a picture.
struct IconButton: View {
    var title: LocalizedStringKey
    var symbol: String
    var action: () -> Void

    var body: some View {
        Button(action: action) { IconLabel(symbol: symbol) }.buttonStyle(.row).accessibilityLabel(title).help(title)
    }
}

struct IconLabel: View {
    var symbol: String

    var body: some View {
        Image(systemName: symbol).font(.system(size: 18, weight: .medium)).frame(width: 44, height: 44).contentShape(.rect)
    }
}

/// The circle of a choice: a ring when it's the chosen one, a check mark where several can be chosen.
struct ChoiceMark: View {
    var isOn: Bool
    var hasCheck = false

    var body: some View {
        ZStack {
            if isOn, hasCheck {
                Circle().fill(.ink)
                Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(.paper)
            } else {
                Circle().strokeBorder(isOn ? Color.ink : Color.outline, lineWidth: isOn ? 7 : 1.5)
            }
        }
        .frame(width: 26, height: 26)
        .contentShape(.circle)
        .accessibilityHidden(true)
    }
}

/// One of several answers, of which one is chosen.
struct ChoiceRow: View {
    var title: Text
    var detail: Text?
    var isOn: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                ChoiceMark(isOn: isOn)
                VStack(alignment: .leading, spacing: 3) {
                    title.type(.rowTitle)
                    detail?.type(.detail).foregroundStyle(.quiet)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 10)
            .frame(minHeight: 56)
        }
        .buttonStyle(.row)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// A switch at the end of a row, the same on the Mac.
struct RowToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 12) {
                configuration.label.frame(maxWidth: .infinity, alignment: .leading)
                ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                    Capsule().fill(configuration.isOn ? Color.ink : Color.outline)
                    Circle().fill(.paper).padding(3)
                }
                .frame(width: 52, height: 30)
            }
        }
        .buttonStyle(.row)
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}

/// A row whose value comes from a menu.
struct MenuRow<Choices: View>: View {
    var title: Text
    var detail: Text?
    var value: String
    @ViewBuilder var choices: Choices

    var body: some View {
        Menu { choices } label: {
            Row(title: title, detail: detail) {
                Text(verbatim: value).type(.body).foregroundStyle(.quiet).multilineTextAlignment(.trailing)
                Chevron(down: true)
            }
        }
        .menuStyle(.button)
        .buttonStyle(.row)
        .menuIndicator(.hidden)
    }
}

/// A text field in its box, with its label above.
struct FieldBox<Field: View>: View {
    var label: LocalizedStringKey
    @ViewBuilder var field: Field

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).type(.label).accessibilityHidden(true)
            field
                .textFieldStyle(.plain)
                .type(.field)
                .accessibilityLabel(label)
                .padding(.horizontal, 12)
                .frame(minHeight: 48)
                .fieldBorder()
        }
        .padding(.vertical, 12)
    }
}

extension View {
    /// The box around something to type in.
    func fieldBorder() -> some View { overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.outline, lineWidth: 1) } }

    /// For addresses and server names: no capitals, and nothing corrected.
    @ViewBuilder func typedExactly(isAddress: Bool = false) -> some View {
        #if os(iOS)
        textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(isAddress ? .emailAddress : .default)
        #else
        autocorrectionDisabled()
        #endif
    }
}

/// A few choices next to each other, of which one is chosen.
struct Segments<Choice: Hashable, Title: View>: View {
    var choices: [Choice]
    var chosen: Choice
    var fills = true
    var choose: (Choice) -> Void
    @ViewBuilder var title: (Choice) -> Title

    var body: some View {
        HStack(spacing: 0) {
            ForEach(choices, id: \.self) { choice in
                Button { choose(choice) } label: {
                    title(choice)
                        .type(TypeStyle(size: 16, weight: choice == chosen ? 650 : 500))
                        .padding(.horizontal, fills ? 8 : 22)
                        .frame(maxWidth: fills ? .infinity : nil, minHeight: 44)
                        .background(choice == chosen ? Color.paper : Color.clear, in: .rect(cornerRadius: Metric.corner - 3))
                }
                .buttonStyle(.row)
                .accessibilityAddTraits(choice == chosen ? .isSelected : [])
            }
        }
        .padding(3)
        .background(.shade, in: .rect(cornerRadius: Metric.corner))
    }
}

/// The language of a letter.
struct LanguageSwitch: View {
    var language: LetterLanguage
    var choose: (LetterLanguage) -> Void

    var body: some View {
        Segments(choices: LetterLanguage.allCases.reversed(), chosen: language) { if $0 != language { choose($0) } } title: { Text(verbatim: $0.title) }
    }
}

/// Work under way.
struct Busy: View {
    var text: LocalizedStringKey

    var body: some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.small).tint(.ink)
            Text(text).type(.detail)
        }
        .frame(minHeight: 44)
    }
}
