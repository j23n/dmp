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

    /// One request of a batch, which keeps its name when stopping puts it back into the queue.
    struct Outgoing: Identifiable, Hashable {
        let id: PrivacyCase.ID
        let name: String
    }

    enum ContactSearch: Equatable {
        case running
        case found([PrivacyContactFinder.Contact])
    }

    private(set) var settings = AppSettings()
    private(set) var accounts: [MailAccount] = []
    private(set) var queue: [QueueItem] = []
    private(set) var cases: [PrivacyCase] = []
    /// False until the files are read, so the first screen doesn't flash.
    private(set) var isLoaded = false
    private(set) var isChecking = false
    var isSending: Bool { sendings > 0 }
    private var sendings = 0
    /// What the last check couldn't do, shown quietly: being offline isn't worth an alert.
    private(set) var checkProblem: String?
    /// The mailbox whose password no longer works, so the app sees no replies.
    private(set) var lockedOut: MailAccount.ID?
    private(set) var unclearMails: [UnclearMail] = []
    /// The requests the person is looking through before they go out.
    private(set) var review: [PreparedRequest] = []
    private(set) var reviewProblem: String?
    /// The requests that were approved together, in the order they go out.
    private(set) var batch: [Outgoing] = []
    /// What the app found on the websites of companies without a privacy contact.
    private(set) var contactSearches: [QueueItem.ID: ContactSearch] = [:]
    var problem: Problem?

    let center: RequestCenter
    let isDemo: Bool
    private var store: LibraryStore { center.store }
    var rules: DeadlineRules { center.rules }

    init(folder: URL, cipher: LibraryCipher, isDemo: Bool = false) throws {
        self.isDemo = isDemo
        let store = try LibraryStore(folder: folder, cipher: cipher)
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

    /// Makes room for an empty library when nothing opens the files of this one.
    static func setLibraryAside() throws {
        let place = URL.applicationSupportDirectory.appending(path: "Library locked \(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.moveItem(at: libraryFolder, to: place)
    }

    // MARK: Loading

    func reload() async {
        do {
            settings = try await store.settings()
            accounts = try await store.accounts()
            queue = try await store.queue()
            unclearMails = try await store.unclearMails()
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

    /// Checks the sign-in before anything is saved. A mailbox that is known already gets the new password
    /// and keeps the rest.
    func connect(_ account: MailAccount, password: String) async throws -> MailAccount {
        try await IMAPConnector(account: account, password: password, opener: NetworkStreamOpener()).verify()
        let account = try await center.continuing(account)
        try Keychain.save(password, for: account.id)
        try await center.connect(account)
        lockedOut = nil
        checkProblem = nil
        await reload()
        return account
    }

    /// Forgets a mailbox and its password. Its cases stay.
    func disconnect(_ account: MailAccount) async {
        Keychain.remove(account.id)
        await perform { try await center.disconnect(account) }
    }

    func folders(of account: MailAccount) async throws -> [MailFolder] {
        guard let password = Keychain.password(for: account.id) else { throw RequestError.missingPassword(account.address) }
        return try await IMAPConnector(account: account, password: password, opener: NetworkStreamOpener()).folders().filter(\.isSelectable)
    }

    /// Watches the folder with this name, which is created when it isn't there.
    func watchNewFolder(_ name: String, in account: MailAccount) async throws {
        guard let password = Keychain.password(for: account.id) else { throw RequestError.missingPassword(account.address) }
        await watch(try await IMAPConnector(account: account, password: password, opener: NetworkStreamOpener()).folder(named: name), of: account)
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
        guard await perform({ try await store.save(settings) }) else { return }
        for request in review where request.privacyCase.requester.fullName != settings.fullName {
            changeReview(request.id) { $0 = center.rewritten($0, signedBy: settings.fullName) }
        }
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
            checkProblem = report.problems.first.map { "\($0.key): \(ErrorText.describe($0.value))" }
            lockedOut = accounts.first { account in
                if case .signInRefused = report.problems[account.address] { true } else { false }
            }?.id
        } catch {
            checkProblem = ErrorText.describe(error)
        }
        await reload()
        await scheduleNotices()
        return cases.filter { updated.contains($0.id) }
    }

    /// Checks unless that happened within the last minutes, for when the app comes to the front.
    func checkIfDue() async {
        if let last = lastCheck, last.timeIntervalSinceNow > -300 { return }
        await check()
        if cases.contains(where: { $0.mails.contains { $0.delivery == .queued } }) { await send() }
    }

    /// When all mailboxes were checked last.
    var lastCheck: Date? { accounts.compactMap(\.lastCheckedAt).min() }

    /// The authorities of the person's country.
    var authorities: [Authority] { Authority.of(country: settings.countryCode) }
    /// The one a complaint goes to, or nil until the person picked it.
    var authority: Authority? { authorities.count == 1 ? authorities.first : authorities.first { $0.id == settings.authorityID } }

    /// The name of the folder that puts companies into the queue.
    var watchedFolder: String { accounts.lazy.compactMap(\.watchedFolder).first.map(MailFolder.plainName) ?? String(localized: "Remove me") }

    /// Adds the company behind a filed mail, or ignores the mail.
    func resolve(_ mail: UnclearMail, as item: QueueItem?) async { await perform { try await center.resolve(mail, as: item) } }

    // MARK: Notifications

    /// Asks the system for permission, and remembers what the person wants.
    func setNotifications(_ isOn: Bool) async {
        var settings = settings
        settings.sendsNotifications = isOn ? await Notifier.askForPermission() : false
        await save(settings)
        await scheduleNotices()
    }

    private func scheduleNotices() async {
        await Notifier.schedule(settings.sendsNotifications ? DeadlineNotice.all(for: cases, now: .now, rules: rules) : [])
    }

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

    /// The addresses a request to this company can use.
    func addressOptions(for item: QueueItem) -> [RequestSender.Option] {
        RequestSender.options(for: item, accounts: accounts, settings: settings)
    }

    func sender(for item: QueueItem) -> RequestSender? { RequestSender(for: item, accounts: accounts, settings: settings) }

    /// Looks for the privacy contacts of these companies on their websites. The person checks each one.
    func findContacts(for items: [QueueItem]) async {
        for item in items where !item.domain.isEmpty && contactSearches[item.id] == nil {
            contactSearches[item.id] = .running
            contactSearches[item.id] = .found(await contacts(for: item.domain))
        }
    }

    /// The privacy contacts on a company's website, best first.
    func contacts(for domain: String) async -> [PrivacyContactFinder.Contact] {
        #if DEBUG
        if isDemo { return DemoLibrary.contacts(for: domain) }
        #endif
        return (try? await PageLoader.finder.contacts(for: domain)) ?? []
    }

    /// Companies that get a request once their privacy contact is known.
    var withoutContact: [QueueItem] { queue.filter { $0.mark.right != nil && !$0.isReadyToSend } }
    var ready: [QueueItem] { queue.filter(\.isReadyToSend) }
    var undecided: [QueueItem] { queue.filter { $0.mark == .undecided } }
    var kept: [QueueItem] { queue.filter { $0.mark == .keep } }

    // MARK: Review

    func startReview(_ ids: Set<QueueItem.ID>) async {
        reviewProblem = nil
        review = []
        do {
            review = try await center.prepare(ids).sorted { $0.privacyCase.right == .erasure && $1.privacyCase.right != .erasure }
        } catch {
            reviewProblem = ErrorText.describe(error)
        }
    }

    /// The address a prepared request goes out from.
    func senderAddress(of request: PreparedRequest) -> String {
        request.privacyCase.senderAddress ?? accounts.first { $0.id == request.privacyCase.mailboxID }?.address ?? ""
    }

    func changeLetter(_ letter: Letter, of id: PreparedRequest.ID) { changeReview(id) { $0.letter = letter } }

    /// Writes the letter again. The queue remembers the language too.
    func change(_ language: LetterLanguage, of id: PreparedRequest.ID) async {
        changeReview(id) { $0 = center.rewritten($0, in: language) }
        if let item = review.first(where: { $0.id == id })?.item { await update(item) }
    }

    /// Writes the letter again, for another address of the person.
    func change(address: String, of id: PreparedRequest.ID) async {
        changeReview(id) { $0 = center.rewritten($0, naming: address, accounts: accounts, settings: settings) }
        if let item = review.first(where: { $0.id == id })?.item { await update(item) }
    }

    /// Leaves a request in the queue for another day.
    func leaveOut(_ id: PreparedRequest.ID) { review.removeAll { $0.id == id } }

    private func changeReview(_ id: PreparedRequest.ID, _ change: (inout PreparedRequest) -> Void) {
        guard let index = review.firstIndex(where: { $0.id == id }) else { return }
        change(&review[index])
    }

    /// Takes the person's approval for everything in the review, and starts sending.
    func approveReview() async -> Bool {
        let requests = review
        guard !requests.isEmpty, await perform({ try await center.approve(requests) }) else { return false }
        batch = requests.map { Outgoing(id: $0.privacyCase.id, name: $0.item.companyName) }
        review = []
        // Counted here already, so the next screen doesn't take the batch for finished.
        sendings += 1
        Task { await deliver() }
        return true
    }

    func stopSending() async { await center.stopSending() }

    func approve(_ draft: Draft, for item: PrivacyCase) async -> Bool {
        guard await perform({ try await center.approve(draft, for: item.id) }) else { return false }
        Task { await send() }
        return true
    }

    func send() async {
        sendings += 1
        await deliver()
    }

    private func deliver() async {
        do {
            let problems = try await center.sendQueued { [weak self] in await self?.reload() }
            if let (address, error) = problems.first { report("\(address): \(ErrorText.describe(error))") }
        } catch {
            report(error)
        }
        await reload()
        sendings -= 1
        await scheduleNotices()
    }

    func deleteCase(_ item: PrivacyCase) async { await perform { try await store.deleteCase(item.id) } }

    func original(of mail: CaseMail, in item: PrivacyCase) -> SharedMail { SharedMail(store: store, caseID: item.id, mailID: mail.id) }

    func photo(of note: CaseNote, in item: PrivacyCase) -> SharedPhoto { SharedPhoto(store: store, caseID: item.id, noteID: note.id) }

    /// A readable copy of a mail for another app. Nil when the app's own copy is missing.
    func copyOfOriginal(of mail: CaseMail, in item: PrivacyCase) async -> URL? {
        guard let data = await store.original(of: mail.id, in: item.id) else { return nil }
        do { return try TemporaryCopies.add(data, named: "\(mail.id.uuidString).eml") } catch { report(error); return nil }
    }

    /// Adds the cases of an exported folder.
    func importLibrary(from folder: URL) async throws -> LibraryImport {
        let isScoped = folder.startAccessingSecurityScopedResource()
        defer { if isScoped { folder.stopAccessingSecurityScopedResource() } }
        let result = try await store.add(try await Self.files(in: folder))
        await reload()
        await scheduleNotices()
        return result
    }

    @concurrent private static func files(in folder: URL) async throws -> [String: Data] { try LibraryStore.exportedFiles(in: folder) }

    /// One case, or everything. Nil when that failed, which the person is told.
    func export(_ item: PrivacyCase?) async -> ExportedFolder? {
        do {
            let export = try await store.export(item?.id)
            return ExportedFolder(files: export.files, isComplete: export.unreadable.isEmpty)
        } catch {
            report(error)
            return nil
        }
    }

    func step(of item: PrivacyCase) -> NextStep { item.nextStep(now: .now, rules: rules) }

    /// The time the company has now and how much of it is gone, in days.
    func clock(of item: PrivacyCase) -> (start: Date, end: Date, days: Int, gone: Int)? {
        guard let start = item.deliveredRequest?.date, let end = item.currentLastDay(rules: rules) else { return nil }
        let days = max(rules.daysLeft(until: end, from: start), 1)
        return (start, end, days, min(max(days - rules.daysLeft(until: end, from: .now), 0), days))
    }

    var needingYou: [PrivacyCase] { openCases.filter { step(of: $0).needsPerson } }
    /// The cases where someone else has to act: the company, or the authority after a complaint.
    var waiting: [PrivacyCase] { openCases.filter { !step(of: $0).needsPerson } + closedCases.filter { $0.outcome?.kind == .complaintFiled } }
    var done: [PrivacyCase] { closedCases.filter { $0.outcome?.kind != .complaintFiled } }

    /// Cases that wait for the person first, then the ones whose deadline comes soonest,
    /// and the older one where that's the same day.
    var openCases: [PrivacyCase] {
        cases.filter(\.isOpen).sorted { left, right in
            let leftNeeds = step(of: left).needsPerson, rightNeeds = step(of: right).needsPerson
            if leftNeeds != rightNeeds { return leftNeeds }
            let leftDay = left.currentLastDay(rules: rules) ?? .distantPast, rightDay = right.currentLastDay(rules: rules) ?? .distantPast
            return (leftDay, left.createdAt, left.reference) < (rightDay, right.createdAt, right.reference)
        }
    }

    private var closedCases: [PrivacyCase] { cases.filter { !$0.isOpen }.sorted { ($0.outcome?.date ?? .distantPast) > ($1.outcome?.date ?? .distantPast) } }

    /// The companies with a case, and the ones among them that no longer have the person's data.
    var companyCount: Int { Set(cases.map(\.company.domain)).count }
    var erasedCount: Int { Set(done.filter { $0.outcome?.kind == .erased }.map(\.company.domain)).count }
}
