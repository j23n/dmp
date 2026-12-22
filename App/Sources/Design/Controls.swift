import Model
import SwiftUI

/// The square buttons. A screen has one black button at most: the thing to do next.
struct BlockStyle: ButtonStyle {
    enum Kind { case main, second, loud, bare }

    var kind: Kind
    /// Whether it's as wide as its column.
    var fills = true
    @Environment(\.isEnabled) private var isEnabled

    private var background: Color {
        switch kind {
        case .main: .ink
        case .second: .paper
        case .loud: .marker
        case .bare: .clear
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .type(.action)
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(maxWidth: fills ? .infinity : nil, minHeight: 56, alignment: .leading)
            .foregroundStyle(kind == .main || kind == .bare ? Color.paper : Color.ink)
            .background(background, ignoresSafeAreaEdges: [])
            .overlay { if kind == .second || kind == .main { Rectangle().strokeBorder(.ink, lineWidth: Metric.rule) } }
            .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.35)
            .contentShape(.rect)
    }
}

/// An action as underlined text.
struct LinkStyle: ButtonStyle {
    var style = TypeStyle.link
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .type(style)
            .multilineTextAlignment(.leading)
            .padding(.bottom, 4)
            .overlay(alignment: .bottom) { Rectangle().frame(height: Metric.rule) }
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
    /// Yellow, on a black screen.
    static var loud: BlockStyle { BlockStyle(kind: .loud) }
    /// White text, on a black screen.
    static var bare: BlockStyle { BlockStyle(kind: .bare) }
}

extension ButtonStyle where Self == LinkStyle {
    static var underlined: LinkStyle { LinkStyle() }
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
        Image(systemName: symbol).font(.system(size: 18, weight: .bold)).frame(width: 44, height: 44).contentShape(.rect)
    }
}

/// The box of a choice: filled when it's the chosen one, with a check mark where several can be chosen.
struct ChoiceBox: View {
    var isOn: Bool
    var hasCheck = false

    var body: some View {
        ZStack {
            if isOn { Rectangle().fill(.ink) } else { Rectangle().fill(.paper) }
            Rectangle().strokeBorder(.ink, lineWidth: 2)
            if isOn, hasCheck { Image(systemName: "checkmark").font(.system(size: 12, weight: .heavy)).foregroundStyle(.paper) }
        }
        .frame(width: 26, height: 26)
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
                ChoiceBox(isOn: isOn)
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

/// A switch without round corners.
struct SquareToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 12) {
                configuration.label.frame(maxWidth: .infinity, alignment: .leading)
                ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                    if configuration.isOn { Rectangle().fill(.ink) } else { Rectangle().fill(.paper) }
                    Rectangle().strokeBorder(.ink, lineWidth: Metric.rule)
                    Rectangle().fill(configuration.isOn ? Color.paper : Color.ink).frame(width: 22, height: 18).padding(6)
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

/// A text field in a square box, with its label above.
struct FieldBox<Field: View>: View {
    var label: LocalizedStringKey
    @ViewBuilder var field: Field

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).type(.label).accessibilityHidden(true)
            field
                .textFieldStyle(.plain)
                .type(TypeStyle(size: 17, weight: 450))
                .accessibilityLabel(label)
                .padding(.horizontal, 12)
                .frame(minHeight: 48)
                .overlay { Rectangle().strokeBorder(.ink, lineWidth: 2) }
        }
        .padding(.vertical, 12)
    }
}

extension View {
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

    var body: some View {
        HStack(spacing: 0) {
            ForEach(LetterLanguage.allCases.reversed(), id: \.self) { choice in
                Button { if choice != language { choose(choice) } } label: {
                    Text(verbatim: choice.title).type(.link)
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .foregroundStyle(choice == language ? Color.paper : Color.ink)
                        .background(choice == language ? Color.ink : Color.paper)
                }
                .buttonStyle(.row)
                .accessibilityAddTraits(choice == language ? .isSelected : [])
            }
        }
        .overlay { Rectangle().strokeBorder(.ink, lineWidth: Metric.rule) }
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
