#if os(macOS)
import Engine
import Model
import SwiftUI

/// The last look before requests go out: all of them on the left, the letter of the selected one next to them.
struct MacReview: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator
    @State private var selected: QueueItem.ID?
    @State private var isEditing = false

    init(selected: QueueItem.ID? = nil) { _selected = State(initialValue: selected) }

    private var request: PreparedRequest? { model.review.first { $0.id == selected } ?? model.review.first }

    var body: some View {
        VStack(spacing: 0) {
            PageBar(title: Text("Review"), detail: model.review.isEmpty ? nil : Text("\(model.review.count) requests, nothing sent yet")) {
                Button("Back to the queue") { navigator.path = [] }.buttonStyle(.second).keyboardShortcut(.cancelAction)
            }
            if let problem = model.reviewProblem {
                VStack {
                    QuestionCard(question: Text("That didn’t work"), explanation: Text(verbatim: problem)) {
                        if model.settings.fullName.isEmpty { Actions { Button("Enter your name") { navigator.replace(with: .yourDetails) }.buttonStyle(.main) } }
                    }
                    .frame(maxWidth: Metric.column)
                    Spacer()
                }
                .padding(26)
                .frame(maxWidth: .infinity)
                .background(.page)
            } else {
                HStack(spacing: 0) {
                    list.frame(width: 240)
                    Rectangle().fill(.divider).frame(width: 1).accessibilityHidden(true)
                    if let request { letter(request).id(request.id) } else { Color.paper }
                }
            }
        }
        .onChange(of: model.review.isEmpty) { _, isEmpty in
            // The last request was left out.
            if isEmpty, !model.isSending { navigator.path = [] }
        }
    }

    // MARK: The requests

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    group(Text("Erase my data"), .erasure)
                    group(Text("Send me my data"), .access)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
            }
            .scrollBounceBehavior(.basedOnSize)
            Button { navigator.question = .send } label: { Text("Send \(model.review.count) requests…").frame(maxWidth: .infinity) }
                .buttonStyle(.main)
                .padding(16)
        }
        .background(.page)
    }

    @ViewBuilder private func group(_ title: Text, _ right: PrivacyRight) -> some View {
        let requests = model.review.filter { $0.privacyCase.right == right }
        if !requests.isEmpty {
            title.type(.sectionHead).foregroundStyle(.quiet).padding(.horizontal, 10).padding(.top, 12).padding(.bottom, 5).accessibilityAddTraits(.isHeader)
            ForEach(requests) { item in
                let isOpen = item.id == request?.id
                Button {
                    isEditing = false
                    selected = item.id
                } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: item.item.companyName).type(TypeStyle(16, mac: 13, .semibold)).lineLimit(1)
                        Text(verbatim: model.senderAddress(of: item)).type(.note).foregroundStyle(.quiet).lineLimit(1)
                    }
                    .padding(.horizontal, 10)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .background(isOpen ? Color.divider : Color.clear, in: .rect(cornerRadius: 7))
                }
                .buttonStyle(.row)
                .accessibilityAddTraits(isOpen ? .isSelected : [])
                .contextMenu { Button("Leave it for another day") { model.leaveOut(item.id) } }
            }
        }
    }

    // MARK: The letter

    private func letter(_ request: PreparedRequest) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 14) {
                    Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 5) {
                        GridRow {
                            Text("To").foregroundStyle(.quiet)
                            Text(verbatim: request.privacyCase.company.email).textSelection(.enabled).lineLimit(1)
                        }
                        GridRow {
                            Text("From").foregroundStyle(.quiet)
                            addressMenu(request)
                        }
                    }
                    .type(.value)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    LanguageSwitch(language: request.privacyCase.language) { language in Task { await model.change(language, of: request.id) } }.frame(width: 150)
                    Button("Don’t send this one") { model.leaveOut(request.id) }.buttonStyle(.second).fixedSize()
                }
                Hairline()
                LetterText(letter: request.letter, isEditing: $isEditing) { model.changeLetter($0, of: request.id) }
                Text("Click the text to change it. Changing the address or the language discards your edits.").type(.note).foregroundStyle(.quiet)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 18)
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(.paper)
    }

    private func addressMenu(_ request: PreparedRequest) -> some View {
        Menu {
            ForEach(model.addressOptions(for: request.item)) { option in
                Button(option.address) { Task { await model.change(address: option.address, of: request.id) } }
            }
        } label: {
            HStack(spacing: 6) {
                Text(verbatim: model.senderAddress(of: request)).lineLimit(1)
                Chevron(down: true)
            }
            .contentShape(.rect)
        }
        .menuStyle(.button)
        .buttonStyle(.row)
        .menuIndicator(.hidden)
    }
}
#endif
