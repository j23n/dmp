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

/// A screen: the bar at the top, its cards, and its buttons at the bottom.
struct Page<Actions: View, Content: View, Footer: View>: View {
    var way: WayBack?
    /// A name for the bar. The Mac always shows it, a phone only where the screen has no title of its own.
    var title: String?
    var refresh: (@MainActor () async -> Void)?
    @ViewBuilder var actions: Actions
    @ViewBuilder var content: Content
    @ViewBuilder var footer: Footer

    var body: some View {
        VStack(spacing: 0) {
            if hasBar { PageBar(way: way, title: title.map { Text(verbatim: $0) }) { actions } }
            GeometryReader { space in
                scroll(height: space.size.height)
            }
        }
        .foregroundStyle(.ink)
        .background { Rectangle().fill(.page).ignoresSafeArea() }
    }

    private var hasBar: Bool { way != nil || title != nil || Actions.self != EmptyView.self }

    @ViewBuilder private func scroll(height: CGFloat) -> some View {
        let scroll = ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: Metric.gap) { content }
                if Footer.self != EmptyView.self {
                    Spacer(minLength: 20)
                    #if os(macOS)
                    HStack(spacing: 8) { footer }
                    #else
                    VStack(spacing: 8) { footer }
                    #endif
                }
            }
            .frame(maxWidth: Metric.column, alignment: .topLeading)
            .padding(.top, topMargin)
            .padding(.horizontal, Metric.margin)
            .padding(.bottom, 28)
            .frame(maxWidth: .infinity, minHeight: fillsHeight ? height : nil, alignment: .top)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
        if let refresh { scroll.refreshable { await refresh() } } else { scroll }
    }

    /// A phone's buttons are at the bottom of its screen. On the Mac they follow the last card.
    private var fillsHeight: Bool { Metric.target > 40 }

    private var topMargin: CGFloat {
        #if os(macOS)
        26
        #else
        hasBar ? 6 : 20
        #endif
    }
}

extension Page where Actions == EmptyView {
    init(_ way: WayBack? = nil, title: String? = nil, @ViewBuilder content: () -> Content, @ViewBuilder footer: () -> Footer = { EmptyView() }) {
        self.init(way: way, title: title, refresh: nil, actions: { EmptyView() }, content: content, footer: footer)
    }
}

/// The bar at the top of a screen: the way back on the left, a name, and actions on the right.
struct PageBar<Actions: View>: View {
    @Environment(Navigator.self) private var navigator
    var way: WayBack?
    var title: Text?
    /// Next to the title, on the Mac only.
    var detail: Text?
    @ViewBuilder var actions: Actions

    var body: some View {
        #if os(macOS)
        HStack(spacing: 12) {
            if let way { wayButton(way) }
            title?.type(.barTitle).lineLimit(1).accessibilityAddTraits(.isHeader)
            detail?.type(TypeStyle(13, mac: 13)).foregroundStyle(.quiet).lineLimit(1)
            Spacer(minLength: 0)
            actions
        }
        .frame(height: 52)
        .padding(.leading, 24)
        .padding(.trailing, 14)
        .background(.paper)
        .overlay(alignment: .bottom) { Hairline() }
        #else
        ZStack {
            title?.type(.barTitle).lineLimit(1).padding(.horizontal, 100).accessibilityAddTraits(.isHeader)
            HStack(spacing: 4) {
                if let way { wayButton(way) }
                Spacer(minLength: 0)
                actions
            }
        }
        .frame(minHeight: 48)
        .padding(.leading, 20)
        .padding(.trailing, 10)
        .frame(maxWidth: Metric.column + 2 * Metric.margin)
        #endif
    }

    private func wayButton(_ way: WayBack) -> some View {
        Button { if let action = way.action { action() } else { navigator.back() } } label: {
            HStack(spacing: 6) {
                if way.hasArrow { Image(systemName: "chevron.left").font(.system(size: Metric.target > 40 ? 16 : 12, weight: .medium)) }
                Text(way.title).type(.quietAction)
            }
            .frame(minHeight: Metric.target)
        }
        .buttonStyle(.row)
        .keyboardShortcut(way.hasArrow ? KeyboardShortcut("[") : .cancelAction)
    }
}

/// The title of a screen.
struct ScreenTitle: View {
    private let text: Text
    init(_ text: LocalizedStringKey) { self.text = Text(text) }
    init(verbatim text: String) { self.text = Text(verbatim: text) }

    var body: some View {
        text.type(.title).fixedSize(horizontal: false, vertical: true).padding(.top, 2).accessibilityAddTraits(.isHeader)
    }
}
