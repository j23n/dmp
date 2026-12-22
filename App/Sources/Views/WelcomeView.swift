import SwiftUI

/// The first screen: a text about someone, with the person taken out of it.
struct WelcomeView: View {
    @Environment(Navigator.self) private var navigator

    var body: some View {
        Page {
            story.type(TypeStyle(size: 20, weight: 400, leading: 9, relativeTo: .title3)).drawsMarks().accessibilityHidden(true)
                .padding(.top, 20)
        } footer: {
            Text("Take it all back.").type(.display(54)).lineLimit(2).minimumScaleFactor(0.6).padding(.bottom, 4).accessibilityAddTraits(.isHeader)
            Text("The app asks each company to erase you, from your own mailbox, and stays on it until they do.")
                .type(TypeStyle(size: 17, weight: 400, leading: 4))
            Note("Your mail and password stay on this device. Nothing is sent until you approve it, and no mail is ever deleted.")
            Button("Connect your mailbox") { navigator.startSetup() }.buttonStyle(.main).padding(.top, 10)
        }
    }

    private var story: Text {
        let ending = Text(marked: String(localized: "companies you forgot"))
        return Text("\(Text(covered: 9)), born \(Text(covered: 7)), lives at \(Text(covered: 13)). Bought running shoes in size \(Text(covered: 2)), slept in \(Text(covered: 4)) twice, stopped the gym in \(Text(covered: 4)). Still on file with \(ending).")
    }
}
