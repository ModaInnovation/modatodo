import Foundation
import ModaAppCore

struct Recurrence: Codable, Equatable, Hashable, Sendable {
    enum Kind: String, Codable, CaseIterable, Hashable, Sendable {
        case daily, weekdays, weekly, monthly

        var label: String {
            switch self {
            case .daily: tr("每天", "Daily")
            case .weekdays: tr("工作日", "Weekdays")
            case .weekly: tr("每周", "Weekly")
            case .monthly: tr("每月", "Monthly")
            }
        }
    }

    static let maxInterval = 99
    static let daily = Self(kind: .daily)
    static let weekdays = Self(kind: .weekdays)
    static let weekly = Self(kind: .weekly)
    static func monthly(anchorDay: Int? = nil) -> Self { Self(kind: .monthly, anchorDay: anchorDay) }

    var kind: Kind
    var interval: Int
    var anchorDay: Int?

    init(kind: Kind, interval: Int = 1, anchorDay: Int? = nil) {
        self.kind = kind
        self.interval = kind == .weekdays ? 1 : min(max(interval, 1), Self.maxInterval)
        if kind == .monthly, let anchorDay {
            self.anchorDay = min(max(anchorDay, 1), 31)
        } else {
            self.anchorDay = nil
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try container.decode(Kind.self, forKey: .kind)
        let interval = try container.decodeIfPresent(Int.self, forKey: .interval) ?? 1
        let anchorDay = try container.decodeIfPresent(Int.self, forKey: .anchorDay)
        self.init(kind: kind, interval: interval, anchorDay: anchorDay)
    }

    var normalized: Self { Self(kind: kind, interval: interval, anchorDay: anchorDay) }

    var shortLabel: String {
        switch kind {
        case .daily:
            interval == 1 ? tr("每天", "Daily") : tr("每 \(interval) 天", "Every \(interval) days")
        case .weekdays:
            tr("工作日", "Weekdays")
        case .weekly:
            interval == 1 ? tr("每周", "Weekly") : tr("每 \(interval) 周", "Every \(interval) weeks")
        case .monthly:
            interval == 1 ? tr("每月", "Monthly") : tr("每 \(interval) 个月", "Every \(interval) months")
        }
    }

    var intervalLabel: String {
        switch kind {
        case .daily:
            interval == 1 ? tr("每 1 天", "Every 1 day") : tr("每 \(interval) 天", "Every \(interval) days")
        case .weekdays:
            tr("工作日", "Weekdays")
        case .weekly:
            interval == 1 ? tr("每 1 周", "Every 1 week") : tr("每 \(interval) 周", "Every \(interval) weeks")
        case .monthly:
            interval == 1 ? tr("每 1 个月", "Every 1 month") : tr("每 \(interval) 个月", "Every \(interval) months")
        }
    }

    var accessibilityLabel: String {
        tr("重复：\(shortLabel)", "Repeats \(shortLabel)")
    }

    var monthEndHint: String? {
        guard kind == .monthly, let day = anchorDay, day >= 29 else { return nil }
        return tr("每月 \(day) 日，不足天数时自动落在月底。", "Repeats on day \(day), clamping to month-end in shorter months.")
    }

    func nextDate(after scheduledDate: Date?, today: Date, timed: Bool, calendar: Calendar = .current) -> Date {
        let todayStart = calendar.startOfDay(for: today)
        let baseDay = calendar.startOfDay(for: scheduledDate ?? todayStart)
        let nextDay: Date
        switch kind {
        case .daily:
            let step = max(1, interval)
            nextDay = Self.advanceDays(from: baseDay, todayStart: todayStart, stride: step, calendar: calendar)
        case .weekdays:
            let anchor = max(baseDay, todayStart)
            var candidate = calendar.startOfDay(for: calendar.date(byAdding: .day, value: 1, to: anchor)!)
            while Self.isWeekend(candidate, calendar: calendar) {
                candidate = calendar.startOfDay(for: calendar.date(byAdding: .day, value: 1, to: candidate)!)
            }
            nextDay = candidate
        case .weekly:
            let stride = 7 * max(1, interval)
            nextDay = Self.advanceDays(from: baseDay, todayStart: todayStart, stride: stride, calendar: calendar)
        case .monthly:
            let step = max(1, interval)
            let targetDay = min(max(anchorDay ?? calendar.component(.day, from: baseDay), 1), 31)
            let baseFirst = calendar.date(from: calendar.dateComponents([.year, .month], from: baseDay))!
            let baseYM = calendar.dateComponents([.year, .month], from: baseDay)
            let todayYM = calendar.dateComponents([.year, .month], from: todayStart)
            let monthDiff = (todayYM.year! - baseYM.year!) * 12 + (todayYM.month! - baseYM.month!)
            if monthDiff <= 0 {
                var k = 1
                var candidate = Self.monthDay(adding: k * step, to: baseFirst, anchorDay: targetDay, calendar: calendar)
                while baseDay <= todayStart && candidate <= todayStart {
                    k += 1
                    candidate = Self.monthDay(adding: k * step, to: baseFirst, anchorDay: targetDay, calendar: calendar)
                }
                nextDay = candidate
            } else {
                var k = max(1, monthDiff / step)
                var candidate = Self.monthDay(adding: k * step, to: baseFirst, anchorDay: targetDay, calendar: calendar)
                while candidate <= todayStart {
                    k += 1
                    candidate = Self.monthDay(adding: k * step, to: baseFirst, anchorDay: targetDay, calendar: calendar)
                }
                nextDay = candidate
            }
        }
        guard timed, let scheduledDate else { return calendar.startOfDay(for: nextDay) }
        var comps = calendar.dateComponents([.year, .month, .day], from: nextDay)
        let clock = calendar.dateComponents([.hour, .minute], from: scheduledDate)
        comps.hour = clock.hour
        comps.minute = clock.minute
        comps.second = 0
        return calendar.date(from: comps) ?? nextDay
    }

    static func nextWeekdayOnOrAfter(_ day: Date, calendar: Calendar = .current) -> Date {
        var candidate = calendar.startOfDay(for: day)
        while isWeekend(candidate, calendar: calendar) {
            candidate = calendar.startOfDay(for: calendar.date(byAdding: .day, value: 1, to: candidate)!)
        }
        return candidate
    }

    static func nextMonthlyDate(dayOfMonth: Int, onOrAfter today: Date, calendar: Calendar = .current) -> Date {
        let clamped = min(max(dayOfMonth, 1), 31)
        let todayStart = calendar.startOfDay(for: today)
        let baseFirst = calendar.date(from: calendar.dateComponents([.year, .month], from: todayStart))!
        let current = monthDay(adding: 0, to: baseFirst, anchorDay: clamped, calendar: calendar)
        if current >= todayStart { return current }
        return monthDay(adding: 1, to: baseFirst, anchorDay: clamped, calendar: calendar)
    }

    private static func isWeekend(_ date: Date, calendar: Calendar) -> Bool {
        let weekday = calendar.component(.weekday, from: date)
        return weekday == 1 || weekday == 7
    }

    private static func advanceDays(from baseDay: Date, todayStart: Date, stride: Int, calendar: Calendar) -> Date {
        let delta: Int
        if baseDay <= todayStart {
            let diff = max(0, calendar.dateComponents([.day], from: baseDay, to: todayStart).day ?? 0)
            delta = ((diff / stride) + 1) * stride
        } else {
            delta = stride
        }
        return calendar.startOfDay(for: calendar.date(byAdding: .day, value: delta, to: baseDay)!)
    }

    private static func monthDay(adding months: Int, to baseFirst: Date, anchorDay: Int, calendar: Calendar) -> Date {
        let targetFirst = calendar.date(byAdding: .month, value: months, to: baseFirst)!
        let maxDay = calendar.range(of: .day, in: .month, for: targetFirst)?.count ?? 28
        var comps = calendar.dateComponents([.year, .month], from: targetFirst)
        comps.day = min(anchorDay, maxDay)
        return calendar.startOfDay(for: calendar.date(from: comps) ?? targetFirst)
    }
}
