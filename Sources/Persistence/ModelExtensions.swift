import CoreData
import Foundation

// Convenience accessors over the raw managed properties. Views use these, not the raw fields.

private func sorted<T>(_ set: NSSet?, by areInIncreasingOrder: (T, T) -> Bool) -> [T] {
    ((set as? Set<AnyHashable>)?.compactMap { $0 as? T } ?? []).sorted(by: areInIncreasingOrder)
}

extension Profile {
    var displayName: String { (name?.isEmpty == false ? name : nil) ?? "Profile" }

    var settings: ProfileSettings {
        get { ProfileSettings.decode(settingsData) }
        set { settingsData = newValue.encoded() }
    }

    var allMetrics: [MetricDefinition] {
        sorted(metrics) { ($0.group ?? "", $0.sortOrder, $0.name ?? "") < ($1.group ?? "", $1.sortOrder, $1.name ?? "") }
    }
    var activeMetrics: [MetricDefinition] { allMetrics.filter { !$0.isArchived } }

    var allItems: [Item] { sorted(items) { ($0.sortOrder, $0.name ?? "") < ($1.sortOrder, $1.name ?? "") } }
    var activeItems: [Item] { allItems.filter { !$0.isArchived } }

    var allTasks: [CareTask] { sorted(tasks) { ($0.dueDate ?? .distantFuture) < ($1.dueDate ?? .distantFuture) } }
    var allModes: [ModeDefinition] { sorted(modes) { ($0.sortOrder, $0.name ?? "") < ($1.sortOrder, $1.name ?? "") } }
    var allSessions: [ModeSession] { sorted(sessions) { ($0.startedAt ?? .distantPast) > ($1.startedAt ?? .distantPast) } }
    var activeSession: ModeSession? { allSessions.first { $0.endedAt == nil } }

    var metricGroups: [String] {
        var seen = Set<String>(); var out: [String] = []
        for m in activeMetrics { let g = m.groupName; if seen.insert(g).inserted { out.append(g) } }
        return out
    }

    var itemCategories: [String] {
        var seen = Set<String>(); var out: [String] = []
        for i in activeItems { let c = i.categoryName; if seen.insert(c).inserted { out.append(c) } }
        return out
    }

    func metric(forKey key: String) -> MetricDefinition? {
        allMetrics.first { $0.key == key }
    }
}

extension MetricDefinition {
    var displayName: String { name ?? key ?? "Metric" }
    var groupName: String { (group?.isEmpty == false ? group : nil) ?? "General" }

    var kind: ValueKind {
        get { ValueKind(rawValue: kindRaw ?? "") ?? .number }
        set { kindRaw = newValue.rawValue }
    }
    var aggregation: Aggregation {
        get { Aggregation(rawValue: aggregationRaw ?? "") ?? kind.defaultAggregation }
        set { aggregationRaw = newValue.rawValue }
    }
    var chartStyle: ChartStyle {
        get { ChartStyle(rawValue: chartStyleRaw ?? "") ?? kind.defaultChartStyle }
        set { chartStyleRaw = newValue.rawValue }
    }
    var isFormula: Bool { !(formula ?? "").trimmingCharacters(in: .whitespaces).isEmpty }
    var choices: [String] {
        (choicesText ?? "").split(whereSeparator: \.isNewline).map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
    var quickValues: [Double] { ValueFormat.parseList(quickValuesText) }

    var sortedEntries: [LogEntry] { sorted(entries) { ($0.timestamp ?? .distantPast) < ($1.timestamp ?? .distantPast) } }
    var latestEntry: LogEntry? { sortedEntries.last }

    func entries(from: Date, to: Date) -> [LogEntry] {
        sortedEntries.filter { guard let t = $0.timestamp else { return false }; return t >= from && t <= to }
    }

    func format(_ value: Double?, withUnit: Bool = true) -> String {
        if kind == .boolean, let value { return value >= 0.5 ? "Yes" : "No" }
        return ValueFormat.string(value, decimals: Int(decimals), unit: withUnit ? unit : nil)
    }

    func format(_ entry: LogEntry) -> String {
        switch kind {
        case .choice, .text: return entry.text ?? "–"
        default: return format(entry.value?.doubleValue)
        }
    }

    /// Value summarized over a day using the metric's aggregation.
    func aggregate(on day: Date, calendar: Calendar = .current) -> Double? {
        let start = calendar.startOfDay(for: day)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? day
        let values = entries(from: start, to: end).compactMap { $0.value?.doubleValue }
        if kind == .count && aggregation == .count { return Double(values.count) }
        return aggregation.apply(values)
    }

    func isOutOfAlertRange(_ value: Double?) -> Bool {
        guard let v = value else { return false }
        if let lo = alertLow?.doubleValue, v < lo { return true }
        if let hi = alertHigh?.doubleValue, v > hi { return true }
        return false
    }

    var targetRange: ClosedRange<Double>? {
        guard let lo = targetLow?.doubleValue, let hi = targetHigh?.doubleValue, lo <= hi else { return nil }
        return lo...hi
    }
}

extension Item {
    var displayName: String { name ?? "Unnamed" }
    var categoryName: String { (category?.isEmpty == false ? category : nil) ?? "Other" }

    var allRegimens: [Regimen] { sorted(regimens) { ($0.startDate ?? .distantPast) > ($1.startDate ?? .distantPast) } }
    var currentRegimen: Regimen? {
        let now = Date()
        return allRegimens.first { ($0.startDate ?? .distantPast) <= now && ($0.endDate == nil || $0.endDate! > now) }
            ?? allRegimens.first { $0.endDate == nil }
    }
    var allFills: [Fill] { sorted(fills) { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) } }
    var lastFill: Fill? { allFills.first }

    func refillStatus(now: Date = Date()) -> RefillCalculator.Status {
        let regimen = currentRegimen
        let input = RefillCalculator.Input(
            lastFillDate: lastFill?.date,
            quantity: lastFill?.quantity?.doubleValue,
            dailyUse: RefillCalculator.dailyUse(doseAmount: regimen?.doseAmount?.doubleValue, dosesPerDay: regimen?.effectiveDosesPerDay),
            daysSupplyOverride: lastFill?.daysSupply?.doubleValue,
            leadTimeDays: Int(leadTimeDays),
            isAsNeeded: isAsNeeded
        )
        return RefillCalculator.status(input, now: now)
    }
}

extension Item {
    /// The dose period in effect at a given time.
    func regimen(on date: Date) -> Regimen? {
        allRegimens.first { ($0.startDate ?? .distantPast) <= date && ($0.endDate == nil || $0.endDate! > date) }
    }

    var allDoseLogs: [DoseLog] { sorted(doseLogs) { ($0.scheduledAt ?? .distantPast) > ($1.scheduledAt ?? .distantPast) } }

    func doseLog(scheduledAt: Date) -> DoseLog? {
        allDoseLogs.first { abs(($0.scheduledAt ?? .distantPast).timeIntervalSince(scheduledAt)) < 60 }
    }

    /// Scheduled dose times on a day, from the regimen in effect that day (empty if not tracked).
    func doseTimes(on day: Date, calendar: Calendar = .current) -> [Date] {
        guard trackDoses, !isArchived, !isAsNeeded else { return [] }
        let start = calendar.startOfDay(for: day)
        return (regimen(on: start.addingTimeInterval(12 * 3600))?.times ?? []).compactMap { c in
            calendar.date(bySettingHour: c.hour ?? 0, minute: c.minute ?? 0, second: 0, of: start)
        }.filter { t in regimen(on: t) != nil }
    }
}

extension Regimen {
    /// "08:00,20:00" -> [(8,0),(20,0)]
    var times: [DateComponents] {
        (timesText ?? "").split(separator: ",").compactMap { part in
            let hm = part.trimmingCharacters(in: .whitespaces).split(separator: ":")
            guard hm.count == 2, let h = Int(hm[0]), let m = Int(hm[1]) else { return nil }
            return DateComponents(hour: h, minute: m)
        }
    }

    static func timesText(_ comps: [DateComponents]) -> String {
        comps.compactMap { c in
            guard let h = c.hour, let m = c.minute else { return nil }
            return String(format: "%02d:%02d", h, m)
        }.joined(separator: ",")
    }

    var effectiveDosesPerDay: Double? {
        if let d = dosesPerDay?.doubleValue, d > 0 { return d }
        let n = times.count
        return n > 0 ? Double(n) : nil
    }

    var doseText: String {
        let amount = ValueFormat.string(doseAmount?.doubleValue, decimals: 2, unit: doseUnit)
        var parts: [String] = []
        if doseAmount != nil { parts.append(amount) }
        if let n = effectiveDosesPerDay {
            parts.append(n == 1 ? "once daily" : n == 2 ? "twice daily" : "\(ValueFormat.string(n, decimals: 1))× daily")
        }
        if let i = instructions, !i.isEmpty { parts.append(i) }
        return parts.isEmpty ? "No dose set" : parts.joined(separator: " · ")
    }

    var timesDisplay: String {
        let cal = Calendar.current
        return times.compactMap { c -> String? in
            guard let d = cal.date(bySettingHour: c.hour ?? 0, minute: c.minute ?? 0, second: 0, of: Date()) else { return nil }
            return d.formatted(date: .omitted, time: .shortened)
        }.joined(separator: ", ")
    }
}

extension CareTask {
    var displayTitle: String { title ?? "Untitled" }
    var recurrence: Recurrence {
        get { Recurrence(raw: recurrenceRaw) }
        set { recurrenceRaw = newValue.raw }
    }

    /// Upcoming, not-yet-done occurrences within [from, to].
    func openOccurrences(from: Date, to: Date) -> [Date] {
        guard let due = dueDate else { return [] }
        if !recurrence.isRepeating {
            return completedAt == nil && due <= to ? [due] : []   // overdue one-offs stay visible
        }
        let done = lastDoneOccurrence ?? .distantPast
        return recurrence.occurrences(start: due, from: from, to: to).filter { $0 > done }
    }
}

extension ModeDefinition {
    var displayName: String { name ?? "Mode" }
    var allRules: [ModeMetricRule] { sorted(rules) { $0.sortOrder < $1.sortOrder } }
    var quickLogMetrics: [MetricDefinition] { allRules.filter(\.showInQuickLog).compactMap(\.metric) }
}

extension ModeSession {
    var sortedEntries: [LogEntry] { sorted(entries) { ($0.timestamp ?? .distantPast) < ($1.timestamp ?? .distantPast) } }
    var isActive: Bool { endedAt == nil }
}
