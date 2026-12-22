import Model
import SwiftUI

/// Sets a mark, or takes it back when it's the one that is set. Erasing where it can do harm is asked again.
@MainActor
func choose(_ mark: QueueItem.Mark, for item: QueueItem, _ model: AppModel, _ navigator: Navigator) {
    if mark == .erase, item.isSensitive, item.mark != .erase {
        navigator.question = .eraseSensitive(item.id)
        return
    }
    var item = item
    item.mark = item.mark == mark ? .undecided : mark
    Task { await model.update(item) }
}

/// The three choices of a company.
struct MarkChoices: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    let item: QueueItem
    var width: CGFloat = 52

    static let marks: [QueueItem.Mark] = [.erase, .access, .keep]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Self.marks, id: \.self) { mark in
                Button { choose(mark, for: item, model, navigator) } label: {
                    ChoiceMark(isOn: item.mark == mark).frame(width: width, height: Metric.target > 40 ? 56 : 36)
                }
                .buttonStyle(.row)
                .accessibilityLabel(Text(verbatim: "\(mark.shortTitle), \(item.companyName)"))
                .accessibilityAddTraits(item.mark == mark ? .isSelected : [])
            }
        }
    }
}

#if os(iOS)
/// What each company of the queue should do: a list with three choices in each row.
struct SortView: View {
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
            Prose("\(model.undecided.count) still to decide. Companies you leave blank get no mail.", isQuiet: true)
            if isSearching {
                TextField(text: $text, prompt: Text("Company or website")) { EmptyView() }.typedExactly().accessibilityLabel("Company or website").boxed()
            }
            if startsWithKept {
                list("Kept for safety", kept)
                list("The others", open)
            } else {
                list(nil, open)
                list("Kept for safety", kept)
            }
            Note("Erase means the account and all data. See first asks for a copy of your data before you decide.")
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
            VStack(alignment: .leading, spacing: 8) {
                if let title { SectionHead(title) }
                LazyVStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .bottom, spacing: 0) {
                        Text("Company").type(.note).foregroundStyle(.quiet).frame(maxWidth: .infinity, alignment: .leading)
                        ForEach(MarkChoices.marks, id: \.self) { mark in
                            Text(verbatim: mark.shortTitle).type(.columnHead).multilineTextAlignment(.center).minimumScaleFactor(0.6).frame(width: 52)
                        }
                    }
                    .padding(.vertical, 12)
                    .accessibilityHidden(true)
                    ForEach(items) { item in
                        Hairline()
                        HStack(spacing: 0) {
                            Button { navigator.open(.company(item.id)) } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(verbatim: item.companyName).type(.name).lineLimit(1)
                                    detail(of: item)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .buttonStyle(.row)
                            MarkChoices(item: item)
                        }
                        .padding(.vertical, 4)
                    }
                }
                .padding(.leading, Metric.inset)
                .padding(.trailing, 8)
                .background(.paper, in: .rect(cornerRadius: Metric.cardCorner))
            }
        }
    }

    @ViewBuilder private func detail(of item: QueueItem) -> some View {
        if item.isSensitive, item.mark == .erase {
            Text("This may close an account you need").type(.note).fixedSize(horizontal: false, vertical: true)
        } else {
            (item.contactEmail == nil ? Text("No privacy contact yet") : Text(verbatim: item.domain)).type(.note).foregroundStyle(.quiet).lineLimit(1)
        }
    }
}
#endif
