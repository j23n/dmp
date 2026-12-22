import Model
import SwiftUI

/// The buttons. A screen has one dark button at most: the thing to do next. On touch screens they are as wide
/// as their card, on the Mac as wide as their text.
struct BlockStyle: ButtonStyle {
    enum Kind { case main, second, text }

    var kind: Kind
    /// Whether it's as wide as its column on a touch screen. One in a bar is smaller.
    var fills = true
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        #if os(macOS)
        let shape = RoundedRectangle(cornerRadius: Metric.buttonCorner)
        configuration.label
            .type(.action)
            .lineLimit(1)
            .padding(.horizontal, 14)
            .frame(minHeight: Metric.button)
            .foregroundStyle(kind == .main ? Color.paper : Color.ink)
            .background(kind == .main ? Color.ink : Color.paper, in: shape)
            .overlay { if kind != .main { shape.strokeBorder(.edge, lineWidth: 1) } }
            .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.35)
            .contentShape(.rect)
        #else
        configuration.label
            .type(kind == .text ? .quietAction : .action)
            .multilineTextAlignment(.center)
            .lineLimit(fills ? nil : 1)
            .padding(.horizontal, 18)
            .padding(.vertical, 8)
            .frame(maxWidth: fills ? .infinity : nil, minHeight: fills && kind != .text ? Metric.button : Metric.target)
            .foregroundStyle(kind == .main ? Color.paper : Color.ink)
            .background(kind == .main ? Color.ink : kind == .second ? Color.shade : Color.clear, in: .rect(cornerRadius: fills ? Metric.buttonCorner : 12))
            .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.35)
            .contentShape(.rect)
        #endif
    }
}

/// The buttons of a card or a screen: below each other on touch screens, next to each other on the Mac.
struct Actions<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        #if os(macOS)
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { content }
            VStack(alignment: .leading, spacing: 8) { content }
        }
        .padding(.top, 6)
        #else
        VStack(spacing: 8) { content }.padding(.top, 8)
        #endif
    }
}

/// An action as text: underlined among other text, plain in the bar at the top.
struct LinkStyle: ButtonStyle {
    var isUnderlined = true
    /// A symbol before the text.
    var symbol: String?
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) {
            if let symbol { Image(systemName: symbol).font(.system(size: 14, weight: .medium)).accessibilityHidden(true) }
            configuration.label
                .type(isUnderlined ? .link : .quietAction)
                .multilineTextAlignment(.leading)
                .padding(.vertical, 2)
                .overlay(alignment: .bottom) { if isUnderlined { Rectangle().fill(.underline).frame(height: 1) } }
        }
        .opacity(isEnabled ? (configuration.isPressed ? 0.6 : 1) : 0.35)
        .frame(minHeight: Metric.target)
        .contentShape(.rect)
    }
}

/// A whole row to press.
struct RowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.6 : 1).contentShape(.rect)
    }
}

extension ButtonStyle where Self == BlockStyle {
    static var main: BlockStyle { BlockStyle(kind: .main) }
    static var second: BlockStyle { BlockStyle(kind: .second) }
    /// Only text on touch screens, in the middle.
    static var text: BlockStyle { BlockStyle(kind: .text) }
}

extension ButtonStyle where Self == LinkStyle {
    static var underlined: LinkStyle { LinkStyle() }
    /// Adds something to the list it stands in.
    static var adding: LinkStyle { LinkStyle(symbol: "plus") }
    /// In the bar at the top of a screen.
    static var bar: LinkStyle { LinkStyle(isUnderlined: false) }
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
        Image(systemName: symbol).font(.system(size: Metric.target > 40 ? 18 : 14, weight: .medium)).frame(width: Metric.target, height: Metric.target).contentShape(.rect)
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
                Image(systemName: "checkmark").font(.system(size: Metric.choice * 0.45, weight: .bold)).foregroundStyle(.paper)
            } else {
                Circle().fill(.paper)
                Circle().strokeBorder(isOn ? Color.ink : Color.outline, lineWidth: isOn ? Metric.choice * 0.3 : 1.5)
            }
        }
        .frame(width: Metric.choice, height: Metric.choice)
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
                Row(title, detail)
            }
        }
        .buttonStyle(.row)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// A switch at the end of a row.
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
                Text(verbatim: value).type(.value).foregroundStyle(.quiet).multilineTextAlignment(.trailing)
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
            field.accessibilityLabel(label).boxed()
        }
        .padding(.vertical, 12)
    }
}

extension View {
    /// A text field in its box.
    func boxed() -> some View {
        textFieldStyle(.plain)
            .type(.field)
            .padding(.horizontal, Metric.target > 40 ? 12 : 9)
            .frame(minHeight: Metric.field)
            .background(.paper, in: .rect(cornerRadius: Metric.fieldCorner))
            .overlay { RoundedRectangle(cornerRadius: Metric.fieldCorner).strokeBorder(.outline, lineWidth: 1) }
    }

    /// For addresses and server names: no capitals, and nothing corrected.
    @ViewBuilder func typedExactly(isAddress: Bool = false) -> some View {
        #if os(iOS)
        textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(isAddress ? .emailAddress : .default)
        #else
        autocorrectionDisabled()
        #endif
    }
}

/// The language of a letter.
struct LanguageSwitch: View {
    var language: LetterLanguage
    var choose: (LetterLanguage) -> Void

    private static let edge: CGFloat = Metric.target > 40 ? 3 : 2

    var body: some View {
        HStack(spacing: 0) {
            ForEach(LetterLanguage.allCases.reversed(), id: \.self) { choice in
                Button { if choice != language { choose(choice) } } label: {
                    Text(verbatim: choice.title)
                        .type(TypeStyle(16, mac: 12, choice == language ? .semibold : .medium))
                        .padding(.horizontal, 12)
                        .frame(maxWidth: .infinity, minHeight: Metric.target - 2 * Self.edge)
                        .background(choice == language ? Color.paper : Color.clear, in: .rect(cornerRadius: Metric.fieldCorner))
                }
                .buttonStyle(.row)
                .accessibilityAddTraits(choice == language ? .isSelected : [])
            }
        }
        .padding(Self.edge)
        .background(.divider, in: .rect(cornerRadius: Metric.fieldCorner + Self.edge))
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
        .frame(minHeight: Metric.target)
    }
}
