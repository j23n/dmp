import Directory
import Engine
import Foundation
import Letters
import Mail
import Model
import Observation
import Storage

/// What the screens show and do. The work happens in `RequestCenter`; this keeps its state for SwiftUI.
@MainActor
@Observable
final class AppModel {
    /// An error in words for the person.
    struct Problem: Identifiable {
        let id = UUID()
        var message: String
    }

    private(set) var settings = AppSettings()
    private(set) var accounts: [MailAccount] = []
    private(set) var queue: [QueueItem] = []
    private(set) var cases: [PrivacyCase] = []
    /// False until the files are read, so the first screen doesn't flash.
    private(set) var isLoaded = false
    private(set) var isChecking = false
    private(set) var isSending = false
    /// What the last check couldn't do, shown quietly: being offline isn't worth an alert.
    private(set) var checkProblem: String?
    private(set) var unclearFiledMails: [String] = []
    var problem: Problem?

    let center: RequestCenter
    let isDemo: Bool
    private var store: LibraryStore { center.store }
    var rules: DeadlineRules { center.rules }

    init(folder: URL, isDemo: Bool = false) throws {
        self.isDemo = isDemo
        let store = try LibraryStore(folder: folder)
        center = RequestCenter(store: store, labeler: OnDeviceLabeler()) { account in
            #if DEBUG
            if isDemo { return DemoConnector() }
            #endif
            guard let password = Keychain.password(for: account.id) else { throw RequestError.missingPassword(account.address) }
            return IMAPConnector(account: account, password: password, opener: NetworkStreamOpener())
        }
    }

    static var libraryFolder: URL {
        URL.applicationSupportDirectory.appending(path: "Library", directoryHint: .isDirectory)
    }

    // MARK: Loading

    func reload() async {
        do {
            settings = try await store.settings()
            accounts = try await store.accounts()
            queue = try await store.queue()
            let result = try await store.cases()
            cases = result.cases
            if !result.unreadable.isEmpty { report(String(localized: "\(result.unreadable.count) cases could not be read.")) }
        } catch {
            report(error)
        }
        isLoaded = true
    }

    /// Runs a change, shows what went wrong, and reads the new state.
    @discardableResult
    func perform(_ work: () async throws -> Void) async -> Bool {
        var succeeded = true
        do { try await work() } catch { report(error); succeeded = false }
        await reload()
        return succeeded
    }

    func report(_ error: any Error) { report(ErrorText.describe(error)) }
    func report(_ message: String) { problem = Problem(message: message) }

    // MARK: Mailbox

    /// Checks the sign-in before anything is saved.
    func connect(_ account: MailAccount, password: String) async throws {
        try await IMAPConnector(account: account, password: password, opener: NetworkStreamOpener()).verify()
        try Keychain.save(password, for: account.id)
        var accounts = try await store.accounts()
        accounts.removeAll { $0.id == account.id }
        accounts.append(account)
        try await store.save(accounts)
        var settings = try await store.settings()
        if !settings.emails.contains(account.address) { settings.emails.append(account.address) }
        try await store.save(settings)
        await reload()
    }

    /// Forgets a mailbox and its password. Its cases stay.
    func disconnect(_ account: MailAccount) async {
        Keychain.remove(account.id)
        await perform { try await store.save(try await store.accounts().filter { $0.id != account.id }) }
    }

    func folders(of account: MailAccount) async throws -> [MailFolder] {
        guard let password = Keychain.password(for: account.id) else { throw RequestError.missingPassword(account.address) }
        return try await IMAPConnector(account: account, password: password, opener: NetworkStreamOpener()).folders().filter(\.isSelectable)
    }

    func createFolder(_ name: String, in account: MailAccount) async throws {
        guard let password = Keychain.password(for: account.id) else { throw RequestError.missingPassword(account.address) }
        try await IMAPConnector(account: account, password: password, opener: NetworkStreamOpener()).createFolder(name)
    }

    func watch(_ folder: String?, of account: MailAccount) async {
        await perform {
            try await store.updateAccount(account.id) { account in
                if account.watchedFolder != folder { account.watchedCursor = nil }
                account.watchedFolder = folder
            }
        }
    }

    func file(into folder: String?, of account: MailAccount) async {
        await perform { try await store.updateAccount(account.id) { $0.filingFolder = folder } }
    }

    func save(_ settings: AppSettings) async {
        await perform { try await store.save(settings) }
    }

    /// Looks for replies and filed mail. Returns the cases with new mail.
    @discardableResult
    func check() async -> [PrivacyCase] {
        guard !accounts.isEmpty, !isChecking else { return [] }
        isChecking = true
        defer { isChecking = false }
        var updated: Set<PrivacyCase.ID> = []
        do {
            let report = try await center.check()
            updated = report.updatedCases
            unclearFiledMails += report.unclearFiledMails
            checkProblem = report.problems.first.map { "\($0.key): \(ErrorText.describe($0.value))" }
        } catch {
            checkProblem = ErrorText.describe(error)
        }
        await reload()
        await Notifier.schedule(DeadlineNotice.all(for: cases, now: .now, rules: rules))
        return cases.filter { updated.contains($0.id) }
    }

    /// Checks unless that happened within the last minutes, for when the app comes to the front.
    func checkIfDue() async {
        let last = accounts.compactMap(\.lastCheckedAt).min()
        if let last, last.timeIntervalSinceNow > -300 { return }
        await check()
        if cases.contains(where: { $0.mails.contains { $0.delivery == .queued } }) { await send() }
    }

    func clearUnclearFiledMails() { unclearFiledMails = [] }

    // MARK: Queue and requests

    func add(_ items: [QueueItem]) async { await perform { try await center.enqueue(items) } }

    func update(_ item: QueueItem) async {
        await perform {
            try await store.updateQueue { queue in
                if let index = queue.firstIndex(where: { $0.id == item.id }) { queue[index] = item }
            }
        }
    }

    func remove(_ ids: Set<QueueItem.ID>) async {
        await perform { try await store.updateQueue { $0.removeAll { ids.contains($0.id) } } }
    }

    func approve(_ requests: [PreparedRequest]) async -> Bool {
        guard await perform({ try await center.approve(requests) }) else { return false }
        Task {
            await Notifier.askForPermission()
            await send()
        }
        return true
    }

    func approve(_ draft: Draft, for item: PrivacyCase) async -> Bool {
        guard await perform({ try await center.approve(draft, for: item.id) }) else { return false }
        Task { await send() }
        return true
    }

    func send() async {
        guard !isSending else { return }
        isSending = true
        defer { isSending = false }
        do {
            let problems = try await center.sendQueued()
            if let (address, error) = problems.first { report("\(address): \(ErrorText.describe(error))") }
        } catch {
            report(error)
        }
        await reload()
        await Notifier.schedule(DeadlineNotice.all(for: cases, now: .now, rules: rules))
    }

    func deleteCase(_ item: PrivacyCase) async { await perform { try await store.deleteCase(item.id) } }

    func originalURL(of mail: CaseMail, in item: PrivacyCase) -> URL { store.originalURL(of: mail.id, in: item.id) }

    func step(of item: PrivacyCase) -> NextStep { item.nextStep(now: .now, rules: rules) }

    /// Cases that wait for the person first, then the ones whose deadline comes soonest.
    var openCases: [PrivacyCase] {
        cases.filter(\.isOpen).sorted { left, right in
            let leftNeeds = step(of: left).needsPerson, rightNeeds = step(of: right).needsPerson
            if leftNeeds != rightNeeds { return leftNeeds }
            return (left.currentLastDay(rules: rules) ?? .distantPast) < (right.currentLastDay(rules: rules) ?? .distantPast)
        }
    }

    var closedCases: [PrivacyCase] { cases.filter { !$0.isOpen } }
}
