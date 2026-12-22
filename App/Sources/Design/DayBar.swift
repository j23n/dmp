import SwiftUI

/// The time a company has, between its first and its last day.
struct DayBar: View {
    var start: Text
    var end: Text

    var body: some View {
        VStack(spacing: 8) {
            Capsule().fill(.divider).frame(height: 6)
            HStack {
                start
                Spacer()
                end
            }
            .type(.note)
            .foregroundStyle(.quiet)
        }
        .accessibilityElement(children: .combine)
    }
}
