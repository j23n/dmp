import Model
import SwiftUI

struct CasesView: View {
    @Environment(AppModel.self) private var model
    @State private var path: [PrivacyCase.ID] = []

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if let problem = model.checkProblem {
                    Label(problem, systemImage: "wifi.exclamationmark").font(.callout).foregroundStyle(.secondary)
                }
                section("Needs you", model.openCases.filter { model.step(of: $0).needsPerson })
                section("Under way", model.openCases.filter { !model.step(of: $0).needsPerson })
                section("Closed", model.closedCases)
            }
            .overlay {
                if model.cases.isEmpty {
                    ContentUnavailableView("No cases yet", systemImage: "folder", description: Text("A case starts when you send a request from the queue."))
                }
            }
            .navigationTitle("Cases")
            .navigationDestination(for: PrivacyCase.ID.self) { CaseView(id: $0) }
            .refreshable { await model.check() }
            .toolbar { ToolbarItem { CheckButton() } }
        }
    }

    @ViewBuilder private func section(_ title: LocalizedStringKey, _ items: [PrivacyCase]) -> some View {
        if !items.isEmpty {
            Section(title) {
                ForEach(items) { item in
                    NavigationLink(value: item.id) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.company.name)
                            Text(StepText.short(model.step(of: item), rules: model.rules)).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }
}
