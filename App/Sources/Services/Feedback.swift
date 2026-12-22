#if FEEDBACK
import FeedbackKit

/// In-app feedback, in Debug builds only (the `FEEDBACK` condition, project.yml): a shake, a
/// screenshot, Help › Send Feedback… or Settings › Feedback. The report goes to the owner's private
/// inbox, j23n/feedback (README.md, "Feedback").
///
/// Almost every screen shows mail, names or companies, so the screenshot hides all text and images:
/// with FeedbackKit's `.allContent` redaction only the layout and the tab bar's labels stay.
@MainActor
enum Feedback {
    static let center = FeedbackCenter(configuration: FeedbackConfiguration(
        inbox: GitHubRepository(owner: "j23n", name: "feedback"),
        app: "dmp",
        redaction: .allContent
    ))
}
#endif
