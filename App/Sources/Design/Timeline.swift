import SwiftUI

/// Something that happened in a case, happens now, or comes later.
struct TimelineStep: Identifiable {
    enum State { case done, current, later }

    var id: Int
    var state: State
    var title: String
    var detail: String?
    /// What opens, such as "Read the mail". Without it the whole step opens.
    var link: LocalizedStringKey?
    var photo: SharedPhoto?
    var open: (() -> Void)?
}

/// A card that folds out in place to show the steps of a case from top to bottom.
struct TimelineCard<Details: View>: View {
    var title: LocalizedStringKey
    var detail: String
    var steps: [TimelineStep]
    @Binding var isOpen: Bool
    /// Below the steps.
    @ViewBuilder let details: Details

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { withAnimation(.snappy) { isOpen.toggle() } } label: {
                Row(title: Text(title), detail: Text(verbatim: detail)) { Chevron(down: true).rotationEffect(.degrees(isOpen ? 180 : 0)) }
            }
            .buttonStyle(.row)
            .accessibilityValue(isOpen ? Text("Open") : Text("Closed"))
            if isOpen {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(steps) { StepRow(step: $0, isLast: $0.id == steps.last?.id) }
                }
                .padding(.top, 8)
                Hairline().padding(.vertical, 16)
                VStack(alignment: .leading, spacing: 8) { details }.padding(.bottom, 18)
            }
        }
        .padding(.horizontal, Metric.inset)
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.paper, in: .rect(cornerRadius: Metric.cardCorner))
    }
}

private struct StepRow: View {
    let step: TimelineStep
    let isLast: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 0) {
                mark.frame(width: 20, height: 20).accessibilityHidden(true)
                if !isLast { Rectangle().fill(step.state == .done ? Color.ink : Color.divider).frame(width: 2).frame(maxHeight: .infinity) }
            }
            VStack(alignment: .leading, spacing: 2) {
                if step.link == nil, let open = step.open { Button(action: open) { text }.buttonStyle(.row) } else { text }
                if let photo = step.photo {
                    ShareLink(item: photo, preview: SharePreview("The photo")) { Text("The photo") }.buttonStyle(.underlined).padding(.vertical, -6)
                }
                if let link = step.link, let open = step.open {
                    Button(action: open) {
                        HStack(spacing: 5) {
                            Text(link).type(.link)
                            Chevron()
                        }
                        .frame(minHeight: Metric.target)
                    }
                    .buttonStyle(.row)
                    .padding(.vertical, -6)
                }
            }
            .padding(.bottom, isLast ? 0 : 18)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .contain)
    }

    private var text: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: step.title).type(TypeStyle(16, mac: 13, step.state == .current ? .semibold : .regular)).foregroundStyle(step.state == .later ? Color.quiet : Color.ink)
                .fixedSize(horizontal: false, vertical: true)
            if let detail = step.detail { Text(verbatim: detail).type(.note).foregroundStyle(.quiet) }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var mark: some View {
        switch step.state {
        case .done:
            Circle().fill(.ink).overlay { Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.paper) }
        case .current:
            Circle().fill(.attention).overlay { Circle().strokeBorder(.ink, lineWidth: 6) }
        case .later:
            Circle().strokeBorder(.outline, lineWidth: 1.5)
        }
    }
}
