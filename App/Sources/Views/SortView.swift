import Model
import SwiftUI

/// What each company of the queue should do. On a phone it's a list with three choices in each row, on a
/// wide screen it's the whole queue as a table.
struct SortView: View {
    @Environment(\.isWide) private var isWide
    let startsWithKept: Bool

    var body: some View {
        if isWide { QueueTable() } else { SortList(startsWithKept: startsWithKept) }
    }
}

/// Sets a mark, or takes it back when it's the one that is set. Erasing where it can do harm is asked again.
@MainActor
private func choose(_ mark: QueueItem.Mark, for item: QueueItem, _ model: AppModel, _ navigator: Navigator) {
    if mark == .erase, item.isSensitive, item.mark != .erase {
        navigator.question = .eraseSensitive(item.id)
        return
    }
    var item = item
    item.mark = item.mark == mark ? .undecided : mark
    Task { await model.update(item) }
}

/// The three choices of a company.
private struct MarkChoices: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    let item: QueueItem
    var width: CGFloat = 58

    static let marks: [QueueItem.Mark] = [.erase, .access, .keep]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Self.marks, id: \.self) { mark in
                Button { choose(mark, for: item, model, navigator) } label: {
                    ChoiceMark(isOn: item.mark == mark).frame(width: width, height: 56)
                }
                .buttonStyle(.row)
                .accessibilityLabel(Text(verbatim: "\(mark.shortTitle), \(item.companyName)"))
                .accessibilityAddTraits(item.mark == mark ? .isSelected : [])
            }
        }
    }
}

private struct SortList: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    let startsWithKept: Bool
    @State private var isSearching = false
    @State private var text = ""
    /// The companies that were kept when the screen opened, so a row doesn't jump away when it's tapped.
    @State private var keptIDs: Set<QueueItem.ID> = []

    private var items: [QueueItem] {
        model.queue.filter { text.isEmpty || $0.companyName.localizedCaseInsensitiveContains(text) || $0.domain.localizedCaseInsensitiveContains(text) }
            .sorted { $0.companyName.localizedStandardCompare($1.companyName) == .orderedAscending }
    }

    var body: some View {
        let open = items.filter { !keptIDs.contains($0.id) }, kept = items.filter { keptIDs.contains($0.id) }
        Page(way: .back) {
            IconButton(title: "Search the list", symbol: "magnifyingglass") {
                isSearching.toggle()
                text = ""
            }
        } content: {
            ScreenTitle("What should they do?")
            Prose("\(model.undecided.count) still to decide. Leave a company blank and nothing happens.", isQuiet: true)
            if isSearching {
                FieldBox(label: "Company or website") { TextField(text: $text) { EmptyView() }.typedExactly() }
            }
            if startsWithKept {
                list("Kept for safety", kept)
                list("The others", open)
            } else {
                list(nil, open)
                list("Kept for safety", kept)
            }
            Note("Erase means the account and all data. See first asks for a copy of your data, and you decide after that.")
        } footer: {
            Button("Done, \(model.queue.count { $0.mark.right != nil }) marked") {
                navigator.path = []
                Task { await model.findContacts(for: model.withoutContact) }
            }
            .buttonStyle(.main)
        }
        .onAppear { keptIDs = Set(model.kept.map(\.id)) }
    }

    @ViewBuilder private func list(_ title: LocalizedStringKey?, _ items: [QueueItem]) -> some View {
        if !items.isEmpty {
            LazyVStack(alignment: .leading, spacing: 0) {
                if let title { SectionHead(title).padding(.bottom, 8) }
                HStack(spacing: 0) {
                    Text("Company").type(.note).foregroundStyle(.quiet).frame(maxWidth: .infinity, alignment: .leading)
                    ForEach(MarkChoices.marks, id: \.self) { mark in
                        Text(verbatim: mark.shortTitle).type(.columnHead).lineLimit(1).minimumScaleFactor(0.6).frame(width: 58)
                    }
                }
                .padding(.bottom, 8)
                .accessibilityHidden(true)
                ForEach(items) { item in
                    Hairline()
                    HStack(spacing: 0) {
                        Button { navigator.open(.company(item.id)) } label: {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(verbatim: item.companyName).type(.rowTitle).lineLimit(1)
                                detail(of: item)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.row)
                        MarkChoices(item: item)
                    }
                    .padding(.vertical, 4)
                }
                Hairline()
            }
        }
    }

    @ViewBuilder private func detail(of item: QueueItem) -> some View {
        if item.isSensitive, item.mark == .erase {
            Text(marked: String(localized: "Erasing can do real harm here")).type(.note).drawsMarks().fixedSize(horizontal: false, vertical: true)
        } else {
            (item.contactEmail == nil ? Text("No privacy contact yet") : Text(verbatim: item.domain)).type(.note).foregroundStyle(.quiet).lineLimit(1)
        }
    }
}

/// The whole queue on a wide screen.
private struct QueueTable: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    @State private var selected: QueueItem.ID?
    @State private var width: CGFloat = 1000
    @FocusState private var hasFocus: Bool

    private var items: [QueueItem] {
        model.queue.sorted { left, right in
            // Kept companies come last, and the rest is A to Z.
            if (left.mark == .keep) != (right.mark == .keep) { return right.mark == .keep }
            return left.companyName.localizedStandardCompare(right.companyName) == .orderedAscending
        }
    }

    private var showsContact: Bool { width > 760 }
    private var showsLanguage: Bool { width > 920 }

    var body: some View {
        Page(width: nil, refresh: { await model.check() }) {
            EmptyView()
        } content: {
            header
            QueueProblems()
            if model.queue.isEmpty {
                if model.unclearMails.isEmpty { EmptyQueue().frame(maxWidth: 420, alignment: .leading) }
            } else {
                table
                Note("Move with the arrow keys and press E, S or K. A company you leave blank gets no mail.")
            }
        } footer: {
            EmptyView()
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .task { await model.findContacts(for: model.withoutContact) }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Queue").type(.placeTitle).accessibilityAddTraits(.isHeader)
                Note("\(model.undecided.count) still to decide, \(model.kept.count) kept for safety")
            }
            Spacer()
            CheckButton()
            Button { navigator.open(.addCompanies) } label: { Text("Add companies") }.buttonStyle(BlockStyle(kind: .second, fills: false))
            ReviewButton(fills: false)
        }
    }

    private var table: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            Hairline()
            line {
                Text("Company")
            } address: {
                Text("Your address there")
            } contact: {
                Text("Privacy contact")
            } language: {
                Text("Letter in")
            } choices: {
                ForEach(MarkChoices.marks, id: \.self) { Text(verbatim: $0.shortTitle).foregroundStyle(.ink).frame(width: 80) }
            }
            .type(.columnHead)
            .foregroundStyle(.quiet)
            .padding(.vertical, 10)
            ForEach(items) { item in
                Hairline()
                row(item)
            }
            Hairline()
        }
        .focusable()
        .focused($hasFocus)
        .focusEffectDisabled()
        .onKeyPress(.upArrow) { move(-1) }
        .onKeyPress(.downArrow) { move(1) }
        .onKeyPress(characters: .letters) { press in mark(press.characters) }
        .onAppear { hasFocus = true }
    }

    private func row(_ item: QueueItem) -> some View {
        line {
            Text(verbatim: item.companyName).type(.action).foregroundStyle(.ink).lineLimit(1).minimumScaleFactor(0.6)
        } address: {
            Text(verbatim: model.sender(for: item)?.named ?? "")
        } contact: {
            Text(verbatim: item.contactEmail ?? String(localized: "None yet"))
        } language: {
            Text(verbatim: (item.language ?? model.settings.letterLanguage).title)
        } choices: {
            MarkChoices(item: item, width: 80)
        }
        .type(.detail)
        .foregroundStyle(.quiet)
        .frame(minHeight: 52)
        .background(selected == item.id ? Color.shade : Color.clear, in: .rect(cornerRadius: 10))
        .contentShape(.rect)
        .onTapGesture {
            selected = item.id
            navigator.open(.company(item.id))
        }
        .contextMenu { Button("Remove from the queue", role: .destructive) { Task { await model.remove([item.id]) } } }
        .accessibilityAction { navigator.open(.company(item.id)) }
    }

    private func line(
        @ViewBuilder name: () -> some View, @ViewBuilder address: () -> some View, @ViewBuilder contact: () -> some View,
        @ViewBuilder language: () -> some View, @ViewBuilder choices: () -> some View
    ) -> some View {
        HStack(spacing: 14) {
            name().frame(width: 170, alignment: .leading)
            address().lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            if showsContact { contact().lineLimit(1).frame(maxWidth: .infinity, alignment: .leading) }
            if showsLanguage { language().frame(width: 80, alignment: .leading) }
            HStack(spacing: 0) { choices() }
        }
        .padding(.leading, 14)
    }

    private func move(_ step: Int) -> KeyPress.Result {
        let ids = items.map(\.id)
        guard !ids.isEmpty else { return .ignored }
        let index = selected.flatMap(ids.firstIndex(of:)).map { $0 + step } ?? 0
        selected = ids[min(max(index, 0), ids.count - 1)]
        return .handled
    }

    private func mark(_ key: String) -> KeyPress.Result {
        guard let item = items.first(where: { $0.id == selected }) else { return .ignored }
        switch key.lowercased() {
        case "e": choose(.erase, for: item, model, navigator)
        case "s": choose(.access, for: item, model, navigator)
        case "k": choose(.keep, for: item, model, navigator)
        default: return .ignored
        }
        return .handled
    }
}
