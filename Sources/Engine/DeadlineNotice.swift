import Foundation
import Model

/// A notification to schedule on the device, for the morning after a deadline.
public struct DeadlineNotice: Hashable, Sendable {
    public var caseID: PrivacyCase.ID
    public var companyName: String
    public var date: Date

    /// The notices for all open cases that wait for a company, soonest first.
    public static func all(for cases: [PrivacyCase], now: Date, rules: DeadlineRules) -> [DeadlineNotice] {
        cases.compactMap { item in
            guard case .wait(let lastDay) = item.nextStep(now: now, rules: rules),
                  let morning = rules.calendar.date(bySettingHour: 9, minute: 0, second: 0, of: rules.end(ofLastDay: lastDay)) else { return nil }
            return DeadlineNotice(caseID: item.id, companyName: item.company.name, date: morning)
        }.sorted { ($0.date, $0.companyName) < ($1.date, $1.companyName) }
    }
}
