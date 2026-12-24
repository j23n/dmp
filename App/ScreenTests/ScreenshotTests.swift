import Model
import Storage
import SwiftUI
import Testing
@testable import Deletemeplease

/// Each screen with the demo's made-up companies, kept as a picture (`ScreenCapture`) for a person or an
/// agent to look at and compare with the design. One at a time: they share the screen.
@MainActor
@Suite(.serialized)
struct ScreenshotTests {
    /// Opens the app at a screen.
    private struct Shot: Sendable, CustomTestStringConvertible {
        let name: String
        let moment: DemoLibrary.Moment
        /// Of the Mac's window.
        let size: CGSize
        /// Goes to the screen, once the demo is loaded.
        let open: @MainActor @Sendable (Navigator, AppModel) async throws -> Void
        var testDescription: String { name }

        init(_ name: String, _ moment: DemoLibrary.Moment = .firstAnswers, size: CGSize = CGSize(width: 1100, height: 760), open: @escaping @MainActor @Sendable (Navigator, AppModel) async throws -> Void) {
            self.name = name
            self.moment = moment
            self.size = size
            self.open = open
        }

        /// The screen of a case, with more screens on top.
        static func ofCase(_ name: String, _ company: String, _ moment: DemoLibrary.Moment = .firstAnswers, then more: (@MainActor @Sendable (PrivacyCase) throws -> Screen)? = nil) -> Shot {
            Shot(name, moment) { navigator, model in
                let item = try model.demoCase(company)
                navigator.go(to: .cases, [.privacyCase(item.id)] + (try more.map { [try $0(item)] } ?? []))
            }
        }
    }

    /// One list with its type written out: the compiler gives up on a sum of six in the test's arguments.
    private nonisolated static let shots: [Shot] = {
        let groups: [[Shot]] = [setup, queue, touchQueue, cases, deadlines, settings]
        return groups.flatMap { $0 }
    }()

    @Test(arguments: shots)
    private func screen(_ shot: Shot) async throws {
        let model = try DemoLibrary.model(shot.moment), navigator = Navigator()
        await model.reload()
        try await shot.open(navigator, model)
        try await ScreenCapture.keep(RootView().environment(model).environment(navigator), named: shot.name, size: shot.size, settle: .seconds(1)) {
            model.isLoaded
        }
        #expect(model.problem == nil)
    }

    /// What stands in for the app when the key for its files is missing.
    @Test func missingKey() async throws {
        let view = StartProblemView(error: LibraryError.wrongKey, retry: {}, startOver: {})
        try await ScreenCapture.keep(view, named: "missing-key", size: CGSize(width: 1100, height: 760), settle: .seconds(1)) { true }
    }

    private nonisolated static let setup: [Shot] = [
        Shot("welcome", .start) { _, _ in },
        Shot("provider", .start) { navigator, _ in navigator.startSetup() },
        Shot("sign-in", .start) { navigator, _ in
            navigator.startSetup()
            navigator.open(.signIn(provider: "gmail", account: nil))
        },
        Shot("sign-in-own-server", .start) { navigator, _ in
            navigator.startSetup()
            navigator.open(.signIn(provider: nil, account: nil))
        },
        Shot("your-details") { navigator, _ in
            navigator.startSetup()
            navigator.path = [.yourDetails]
        },
        Shot("watched-folder") { navigator, _ in
            navigator.startSetup()
            navigator.path = [.watchedFolder(nil)]
        },
    ]

    private nonisolated static let queue: [Shot] = [
        Shot("queue", .firstRequests) { _, _ in },
        Shot("queue-unclear-mail", .deadlines) { _, _ in },
        Shot("add-companies", .firstRequests) { navigator, _ in navigator.go(to: .queue, [.addCompanies]) },
        Shot("imported", .firstRequests) { navigator, _ in navigator.go(to: .queue, [.imported(ImportSummary(withContact: 41, withoutContact: 12, kept: 11))]) },
        Shot("keep-warning", .firstRequests) { navigator, model in
            let id = try model.demoItem("Musterbank").id
            #if os(iOS)
            navigator.go(to: .queue, [.company(id)])
            #endif
            navigator.question = .eraseSensitive(id)
        },
        Shot("review", .firstRequests) { navigator, model in
            await model.startReview(Set(model.ready.map(\.id)))
            navigator.go(to: .queue, [.review])
        },
        Shot("letter", .firstRequests) { navigator, model in
            await model.startReview(Set(model.ready.map(\.id)))
            navigator.go(to: .queue, [.review, .letter(try model.demoItem("Tripvella").id)])
        },
        Shot("confirm", .firstRequests) { navigator, model in
            await model.startReview(Set(model.ready.map(\.id)))
            navigator.go(to: .queue, [.review])
            navigator.question = .send
        },
        Shot("sending", .firstRequests) { navigator, model in
            await model.startReview(Set(model.ready.map(\.id)))
            #expect(await model.approveReview())
            navigator.go(to: .queue, [.sending])
        },
        Shot("sent") { navigator, _ in navigator.go(to: .queue, [.sent(7)]) },
    ]

    /// The parts of the queue that the Mac shows on one screen.
    #if os(iOS)
    private nonisolated static let touchQueue: [Shot] = [
        Shot("sort", .firstRequests) { navigator, _ in navigator.go(to: .queue, [.sort(kept: false)]) },
        Shot("search", .firstRequests) { navigator, _ in navigator.go(to: .queue, [.search]) },
        Shot("company-filed-mail", .firstRequests) { navigator, model in navigator.go(to: .queue, [.company(try model.demoItem("Kaufnest").id)]) },
        Shot("company-contact", .firstRequests) { navigator, model in navigator.go(to: .queue, [.company(try model.demoItem("Forumwald").id)]) },
    ]
    #else
    private nonisolated static let touchQueue: [Shot] = []
    #endif

    private nonisolated static let cases: [Shot] = [
        Shot("cases") { navigator, _ in navigator.go(to: .cases) },
        .ofCase("case-waiting", "Gymnari"),
        .ofCase("case-asks-for-id", "Tripvella"),
        .ofCase("case-done", "Kaufnest"),
        .ofCase("case-refusal", "Ticketlark"),
        .ofCase("case-extension", "Streamhollow"),
        .ofCase("case-confirm-address", "Forumwald"),
        Shot("case-timeline") { navigator, model in
            let id = try model.demoCase("Tripvella").id
            navigator.go(to: .cases, [.privacyCase(id)])
            navigator.openTimeline = id
        },
        Shot("case-something-else") { navigator, model in
            let item = try model.demoCase("Tripvella")
            navigator.go(to: .cases, [.privacyCase(item.id)])
            navigator.question = .somethingElse(item.id, try item.demoReply())
        },
        .ofCase("mail", "Tripvella") { .mail($0.id, try $0.demoReply()) },
        .ofCase("label", "Tripvella") { .label($0.id, try $0.demoReply()) },
        .ofCase("draft", "Tripvella") { .draft($0.id, .answer, answering: try $0.demoReply()) },
        .ofCase("mark-by-hand", "Gymnari") { .markByHand($0.id) },
        Shot("delete-case") { navigator, model in
            let id = try model.demoCase("Gymnari").id
            navigator.go(to: .cases, [.privacyCase(id)])
            navigator.question = .deleteCase(id)
        },
    ]

    private nonisolated static let deadlines: [Shot] = [
        Shot("cases-later", .deadlines) { navigator, _ in navigator.go(to: .cases) },
        .ofCase("case-overdue", "Gymnari", .deadlines),
        .ofCase("reminder", "Gymnari", .deadlines) { .draft($0.id, .reminder, answering: nil) },
        .ofCase("case-final-notice", "Streamhollow", .deadlines),
        .ofCase("case-complaint", "Ridehop", .deadlines),
        .ofCase("complaint-file", "Ridehop", .deadlines) { .complaint($0.id) },
        .ofCase("case-alias-refused", "Kaufnest", .deadlines),
        .ofCase("case-send-unsure", "Ticketlark", .deadlines),
        .ofCase("case-uncertain-mail", "Pixelkeep", .deadlines),
        .ofCase("case-data-arrived", "Fotofant", .deadlines),
        .ofCase("case-not-sorted", "Musikmolch", .deadlines),
        .ofCase("case-bounce", "Rezeptico", .deadlines),
        .ofCase("case-closed", "Tripvella", .deadlines),
        .ofCase("case-with-authority", "Reisekauz", .deadlines),
    ]

    #if os(iOS)
    private nonisolated static let settings: [Shot] = [
        Shot("cases-waiting") { navigator, _ in navigator.go(to: .cases, [.caseList(isDone: false)]) },
        Shot("cases-done", .deadlines) { navigator, _ in navigator.go(to: .cases, [.caseList(isDone: true)]) },
        Shot("settings") { navigator, _ in navigator.go(to: .settings) },
        Shot("mailbox") { navigator, model in navigator.go(to: .settings, [.mailbox(try #require(model.accounts.first).id)]) },
        Shot("disconnect") { navigator, model in
            let id = try #require(model.accounts.first).id
            navigator.go(to: .settings, [.mailbox(id)])
            navigator.question = .disconnect(id)
        },
    ]
    #else
    private nonisolated static let settings: [Shot] = [
        Shot("sign-in-again") { navigator, model in
            navigator.go(to: .cases)
            navigator.question = .connect(try #require(model.accounts.first).id)
        },
        Shot("queue-small-window", .firstRequests, size: CGSize(width: 820, height: 560)) { _, _ in },
        Shot("case-small-window", size: CGSize(width: 820, height: 560)) { navigator, _ in navigator.go(to: .cases) },
    ]

    @Test(arguments: SettingsTab.allCases)
    func settingsWindow(_ tab: SettingsTab) async throws {
        let model = try DemoLibrary.model()
        await model.reload()
        try await ScreenCapture.keep(MacSettings(selected: tab).environment(model).environment(Navigator()), named: "settings-\(tab)", size: CGSize(width: 680, height: 440), settle: .seconds(1)) {
            model.isLoaded
        }
    }
    #endif
}

private extension AppModel {
    func demoItem(_ name: String) throws -> QueueItem { try #require(queue.first { $0.companyName == name }) }
    func demoCase(_ name: String) throws -> PrivacyCase { try #require(cases.first { $0.company.name == name }) }
}

private extension PrivacyCase {
    func demoReply() throws -> CaseMail.ID { try #require(mails.first { $0.kind == .reply }).id }
}
