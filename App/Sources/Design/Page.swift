import SwiftUI

/// The way back from a screen, in words.
struct WayBack {
    var title: LocalizedStringKey
    var hasArrow = true
    /// What happens instead of closing the screen.
    var action: (() -> Void)?

    static var back: WayBack { WayBack(title: "Back") }
    static var cancel: WayBack { WayBack(title: "Cancel", hasArrow: false) }
    static func to(_ title: LocalizedStringKey) -> WayBack { WayBack(title: title) }
}

/// A screen: the bar at the top, what it shows, and its buttons at the bottom.
struct Page<Actions: View, Content: View, Footer: View>: View {
    @Environment(\.isWide) private var isWide
    var way: WayBack?
    /// A name in the middle of the bar, for screens without a large title.
    var title: String?
    var isDark = false
    /// The widest the content gets, or nil for all the room there is.
    var width: CGFloat? = Metric.readable
    var spacing: CGFloat = 24
    var refresh: (@MainActor () async -> Void)?
    @ViewBuilder var actions: Actions
    @ViewBuilder var content: Content
    @ViewBuilder var footer: Footer

    private var margin: CGFloat { isWide ? 28 : Metric.margin }

    var body: some View {
        VStack(spacing: 0) {
            if hasBar { PageBar(way: way, title: title) { actions } }
            GeometryReader { space in
                scroll(height: space.size.height)
            }
        }
        .foregroundStyle(isDark ? Color.paper : Color.ink)
        .background { Rectangle().fill(isDark ? Color.ink : Color.paper).ignoresSafeArea() }
    }

    private var hasBar: Bool { way != nil || Actions.self != EmptyView.self }

    @ViewBuilder private func scroll(height: CGFloat) -> some View {
        let scroll = ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: spacing) { content }
                if Footer.self != EmptyView.self {
                    Spacer(minLength: spacing)
                    VStack(alignment: .leading, spacing: 14) { footer }
                }
            }
            .frame(maxWidth: width ?? .infinity, alignment: .topLeading)
            .padding(.top, hasBar ? 8 : 20)
            .padding(.horizontal, margin)
            .padding(.bottom, 28)
            .frame(maxWidth: .infinity, minHeight: height, alignment: .topLeading)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
        if let refresh { scroll.refreshable { await refresh() } } else { scroll }
    }
}

extension Page where Actions == EmptyView {
    init(
        _ way: WayBack? = nil, title: String? = nil, isDark: Bool = false, width: CGFloat? = Metric.readable, spacing: CGFloat = 24,
        @ViewBuilder content: () -> Content, @ViewBuilder footer: () -> Footer = { EmptyView() }
    ) {
        self.init(way: way, title: title, isDark: isDark, width: width, spacing: spacing, refresh: nil, actions: { EmptyView() }, content: content, footer: footer)
    }
}

/// The bar at the top of a screen: the way back on the left, actions on the right.
struct PageBar<Actions: View>: View {
    @Environment(Navigator.self) private var navigator
    @Environment(\.isWide) private var isWide
    var way: WayBack?
    var title: String?
    @ViewBuilder var actions: Actions

    private var margin: CGFloat { isWide ? 28 : Metric.margin }

    var body: some View {
        HStack(spacing: 4) {
            if let way {
                Button { if let action = way.action { action() } else { navigator.back() } } label: {
                    HStack(spacing: 6) {
                        if way.hasArrow { Image(systemName: "chevron.left").font(.system(size: 15, weight: .heavy)) }
                        Text(way.title).type(.link).padding(.bottom, 4)
                            .overlay(alignment: .bottom) { Rectangle().frame(height: Metric.rule) }
                    }
                    .frame(minHeight: 44)
                }
                .buttonStyle(.row)
                .keyboardShortcut(way.hasArrow ? KeyboardShortcut("[") : .cancelAction)
            }
            Spacer(minLength: 0)
            if let title { Text(verbatim: title).type(.link).lineLimit(1) }
            Spacer(minLength: 0)
            actions
        }
        .frame(minHeight: 48)
        .padding(.leading, margin)
        .padding(.trailing, margin - (title == nil ? 10 : 0))
    }
}

/// The title of a screen.
struct ScreenTitle: View {
    private let text: Text
    init(_ text: LocalizedStringKey) { self.text = Text(text) }

    var body: some View {
        text.type(.screenTitle).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
    }
}

/// A large sentence that says where things stand.
struct Headline: View {
    private let text: Text
    private let size: CGFloat

    init(_ text: LocalizedStringKey, size: CGFloat = 34) { self.init(Text(text), size: size) }
    init(_ text: Text, size: CGFloat = 34) {
        self.text = text
        self.size = size
    }

    var body: some View {
        text.type(.display(size)).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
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
