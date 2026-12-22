import SwiftUI

/// The first screen: a text about someone, with the person taken out of it.
struct WelcomeView: View {
    @Environment(Navigator.self) private var navigator

    var body: some View {
        Page {
            Card(needsYou: true) { story.type(.story).textRenderer(CoverRenderer()).accessibilityHidden(true) }.padding(.top, 20)
        } footer: {
            VStack(alignment: .leading, spacing: 10) {
                Text("Take it all back.").type(.welcome).accessibilityAddTraits(.isHeader)
                Prose("The app sends erasure requests from your own mailbox and tracks the replies.")
                Text("Your mail and password stay on this device. Nothing is sent without your approval.").type(.detail).foregroundStyle(.quiet)
                    .fixedSize(horizontal: false, vertical: true)
                Actions { Button("Connect your mailbox") { navigator.startSetup() }.buttonStyle(.main) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var story: Text {
        Text("\(Text(covered: 9)), born \(Text(covered: 7)), lives at \(Text(covered: 13)). Bought running shoes in size \(Text(covered: 2)), slept in \(Text(covered: 4)) twice, stopped the gym in \(Text(covered: 4)). Still on file with companies you forgot.")
    }
}

private struct Cover: TextAttribute {}

private extension Text {
    /// A black bar as wide as this many letters.
    init(covered letters: Int) { self = Text(verbatim: String(repeating: "m", count: letters)).customAttribute(Cover()) }
}

/// Draws a black bar in place of the covered letters.
private struct CoverRenderer: TextRenderer {
    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for line in layout {
            for run in line {
                if run[Cover.self] != nil {
                    context.fill(Path(roundedRect: run.typographicBounds.rect.insetBy(dx: 0, dy: 1), cornerRadius: 3), with: .color(.ink))
                } else {
                    context.draw(run)
                }
            }
        }
    }
}
