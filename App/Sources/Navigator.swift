import Foundation
import Model
import Observation

/// The app's three places.
enum Place: Hashable, CaseIterable { case queue, cases, settings }

/// Everything that can open on top of a place.
enum Screen: Hashable {
    // Connecting a mailbox.
    case provider
    /// The provider's ID in `MailProvider`, or nil for any other one. With an account, it signs in again.
    case signIn(provider: String?, account: MailAccount.ID?)
    case yourDetails
    /// Without an account, for the mailbox that was connected last.
    case watchedFolder(MailAccount.ID?)

    // Finding companies and writing to them.
    case addCompanies
    case imported(ImportSummary)
    case sort(kept: Bool)
    case search
    /// The privacy contact while it's missing, then the request.
    case company(QueueItem.ID)
    case contact(QueueItem.ID)
    case request(QueueItem.ID)
    case review
    case letter(QueueItem.ID)
    case sending
    case sent(Int)

    // One case.
    case privacyCase(PrivacyCase.ID)
    /// A phone's list of the cases that need nothing now, or of the ones that are done.
    case caseList(isDone: Bool)
    case mail(PrivacyCase.ID, CaseMail.ID)
    case label(PrivacyCase.ID, CaseMail.ID)
    /// With `isBlank`, the person writes the whole answer.
    case draft(PrivacyCase.ID, CaseMail.Kind, answering: CaseMail.ID?, isBlank: Bool = false)
    case markByHand(PrivacyCase.ID)
    case complaint(PrivacyCase.ID)

    case mailbox(MailAccount.ID)

    /// The screen's name without what it shows, for feedback reports.
    var name: String { String(String(describing: self).prefix { $0 != "(" }) }
}

/// What a password export held.
struct ImportSummary: Hashable {
    var withContact: Int
    var withoutContact: Int
    var kept: Int
    var total: Int { withContact + withoutContact + kept }
}

/// A question over the screen that has to be answered first.
enum Question: Hashable {
    case send
    case eraseSensitive(QueueItem.ID)
    /// What else the person can do about a reply.
    case somethingElse(PrivacyCase.ID, CaseMail.ID)
    case deleteCase(PrivacyCase.ID)
    case disconnect(MailAccount.ID)
    /// The Mac's form for a new mailbox, or for one that is known already.
    case connect(MailAccount.ID?)
    case howToExport
    case howToSetUpAlias(String)
}

/// Where the person is in the app.
@MainActor
@Observable
final class Navigator {
    var place = Place.queue
    /// The first steps, before the three places show.
    var isSettingUp = false
    var question: Question?
    /// The case whose timeline is folded out.
    var openTimeline: PrivacyCase.ID?
    private var setupPath: [Screen] = []
    private var paths: [Place: [Screen]] = [:]

    /// The screens open on top of each other, the last one in front.
    var path: [Screen] {
        get { isSettingUp ? setupPath : paths[place] ?? [] }
        set { if isSettingUp { setupPath = newValue } else { paths[place] = newValue } }
    }

    func path(of place: Place) -> [Screen] { paths[place] ?? [] }
    func set(_ path: [Screen], of place: Place) { paths[place] = path }

    func open(_ screen: Screen) { path.append(screen) }
    func back() { if !path.isEmpty { path.removeLast() } }

    /// Opens a screen in place of the one in front.
    func replace(with screen: Screen) {
        path = path.dropLast() + [screen]
    }

    /// Goes to a place, with these screens open there.
    func go(to place: Place, _ screens: [Screen] = []) {
        isSettingUp = false
        setupPath = []
        self.place = place
        paths[place] = screens
    }

    func startSetup() {
        setupPath = [.provider]
        isSettingUp = true
    }
}
