import SwiftUI

/// The first screen: a text about someone, with the person taken out of it.
struct WelcomeView: View {
    @Environment(Navigator.self) private var navigator

    var body: some View {
        Page {
            story.type(TypeStyle(size: 22, weight: 450, leading: 9, relativeTo: .title3)).accessibilityHidden(true)
                .padding(.top, 20)
        } footer: {
            Text("Take it all back.").type(.display(64)).lineLimit(2).minimumScaleFactor(0.6).accessibilityAddTraits(.isHeader)
            Text("The app asks each company to erase you, from your own mailbox, and stays on it until they do.")
                .type(TypeStyle(size: 18, weight: 500, leading: 5))
            Note("Your mail and password stay on this device. Nothing is sent until you approve it, and no mail is ever deleted.")
            Button("Connect your mailbox") { navigator.startSetup() }.buttonStyle(.main).padding(.top, 10)
        }
    }

    /// The letters behind a black bar only give it its width.
    private var story: Text {
        func covered(_ letters: Int) -> AttributedString {
            var text = AttributedString(String(repeating: "m", count: letters))
            text.swiftUI.foregroundColor = Color.ink
            text.swiftUI.backgroundColor = Color.ink
            return text
        }
        var ending = AttributedString(String(localized: "companies you forgot"))
        ending.swiftUI.backgroundColor = Color.marker
        return Text("\(Text(covered(9))), born \(Text(covered(7))), lives at \(Text(covered(13))). Bought running shoes in size \(Text(covered(2))), slept in \(Text(covered(4))) twice, stopped the gym in \(Text(covered(4))). Still on file with \(Text(ending)).")
    }
}
