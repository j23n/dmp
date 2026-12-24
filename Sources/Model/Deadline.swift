import Foundation

/// Works out the GDPR's deadlines.
///
/// A company answers within one month of receiving a request and can add up to two (Article 12(3)
/// GDPR). Regulation 1182/71, Article 3, says how EU law counts: the day of the event isn't counted, a
/// period of months ends on the day with the same number, or on the month's last day, and one that
/// would end on a weekend or public holiday ends with the next working day. Which holidays count depends
/// on the company's country, which the app often doesn't know. So only the two that every EU country has
/// are counted, 25 December and 1 January, and around others a company can be less late than shown.
public struct DeadlineRules: Sendable {
    public var calendar: Calendar
    /// Days between the reminder and the final notice, and between that and a complaint. The app's
    /// choice, not a legal rule.
    public var graceDays: Int

    public init(calendar: Calendar = .current, graceDays: Int = 14) {
        self.calendar = calendar
        self.graceDays = graceDays
    }

    /// The start of the last day the company has to answer a request received at `date`.
    public func lastDay(receivedAt date: Date, extensionMonths: Int = 0) -> Date {
        let day = calendar.startOfDay(for: date)
        let months = 1 + min(max(extensionMonths, 0), 2)
        let end = calendar.date(byAdding: .month, value: months, to: day) ?? day
        return nextWorkingDay(onOrAfter: end)
    }

    /// The start of the last day of a period of `graceDays` that began at `date`.
    public func graceEnds(after date: Date) -> Date {
        let day = calendar.startOfDay(for: date)
        return nextWorkingDay(onOrAfter: calendar.date(byAdding: .day, value: graceDays, to: day) ?? day)
    }

    /// The moment a period whose last day is `day` is over.
    public func end(ofLastDay day: Date) -> Date {
        calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: day)) ?? day
    }

    /// Whole days from `now` to `day`: 0 on the day itself, negative after it.
    public func daysLeft(until day: Date, from now: Date) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: day)).day ?? 0
    }

    /// `date`, or the first day after it that is neither on a weekend nor a public holiday everywhere.
    public func nextWorkingDay(onOrAfter date: Date) -> Date {
        var day = date
        while calendar.isDateInWeekend(day) || isHoliday(day) {
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return day
    }

    private func isHoliday(_ date: Date) -> Bool {
        let day = calendar.dateComponents([.month, .day], from: date)
        return (day.month, day.day) == (12, 25) || (day.month, day.day) == (1, 1)
    }
}
