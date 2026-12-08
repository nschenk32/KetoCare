import Foundation

/// A simple repeat rule, stored as "unit:interval" (e.g. "day:1", "week:2", "month:3", "none").
struct Recurrence: Equatable, Codable {
    enum Unit: String, CaseIterable, Codable, Identifiable {
        case none, day, week, month
        var id: String { rawValue }
        var calendarComponent: Calendar.Component? {
            switch self {
            case .none: return nil
            case .day: return .day
            case .week: return .weekOfYear
            case .month: return .month
            }
        }
    }

    var unit: Unit
    var interval: Int

    static let none = Recurrence(unit: .none, interval: 1)

    init(unit: Unit, interval: Int) {
        self.unit = unit
        self.interval = max(1, interval)
    }

    init(raw: String?) {
        let parts = (raw ?? "").split(separator: ":")
        let unit = parts.first.flatMap { Unit(rawValue: String($0)) } ?? Unit.none
        let interval = parts.count > 1 ? Int(parts[1]) ?? 1 : 1
        self.init(unit: unit, interval: interval)
    }

    var raw: String { unit == .none ? "none" : "\(unit.rawValue):\(interval)" }
    var isRepeating: Bool { unit != .none }

    var displayName: String {
        switch unit {
        case .none: return "Does not repeat"
        case .day: return interval == 1 ? "Every day" : "Every \(interval) days"
        case .week: return interval == 1 ? "Every week" : "Every \(interval) weeks"
        case .month: return interval == 1 ? "Every month" : "Every \(interval) months"
        }
    }

    /// Occurrences of a series starting at `start`, within [from, to].
    func occurrences(start: Date, from: Date, to: Date, calendar: Calendar = .current, limit: Int = 500) -> [Date] {
        guard let component = unit.calendarComponent else {
            return (start >= from && start <= to) ? [start] : []
        }
        var result: [Date] = []
        var n = 0
        // Jump close to `from` for daily/weekly series to avoid long loops.
        if start < from, unit != .month {
            let days = calendar.dateComponents([.day], from: start, to: from).day ?? 0
            let stepDays = unit == .day ? interval : interval * 7
            n = max(0, days / stepDays - 1)
        }
        while result.count < limit {
            guard let date = calendar.date(byAdding: component, value: n * interval, to: start) else { break }
            if date > to { break }
            if date >= from { result.append(date) }
            n += 1
        }
        return result
    }
}
