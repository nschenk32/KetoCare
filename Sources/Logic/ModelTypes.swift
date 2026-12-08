import Foundation

/// How a metric's value is entered and stored. Stored as a raw string so new kinds can be added later.
enum ValueKind: String, CaseIterable, Codable, Identifiable {
    case number      // a decimal reading, e.g. 3.4
    case count       // each log adds a count (default 1), e.g. a wet diaper
    case amount      // a quantity that adds up over the day, e.g. 240 (mL)
    case boolean     // yes / no
    case choice      // one of a list of options
    case duration    // minutes
    case text        // free text only

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .number: return "Number (reading)"
        case .count: return "Count (tap to add)"
        case .amount: return "Amount (adds up daily)"
        case .boolean: return "Yes / No"
        case .choice: return "Choice from list"
        case .duration: return "Duration (minutes)"
        case .text: return "Text note"
        }
    }

    /// Kinds whose values are numeric and can be charted.
    var isNumeric: Bool { self != .text && self != .choice }

    /// Sensible default aggregation for "today" style summaries.
    var defaultAggregation: Aggregation {
        switch self {
        case .count: return .count
        case .amount, .duration: return .sum
        default: return .latest
        }
    }

    var defaultChartStyle: ChartStyle {
        switch self {
        case .count, .amount, .duration: return .dailyBars
        case .number, .boolean: return .line
        case .choice, .text: return .none
        }
    }
}

/// How a metric's entries are summarized for a day or a card.
enum Aggregation: String, CaseIterable, Codable, Identifiable {
    case latest, sum, average, count, minimum, maximum
    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .latest: return "Latest value"
        case .sum: return "Total"
        case .average: return "Average"
        case .count: return "Number of entries"
        case .minimum: return "Lowest"
        case .maximum: return "Highest"
        }
    }

    func apply(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return self == .count || self == .sum ? 0 : nil }
        switch self {
        case .latest: return values.last
        case .sum: return values.reduce(0, +)
        case .average: return values.reduce(0, +) / Double(values.count)
        case .count: return Double(values.count)
        case .minimum: return values.min()
        case .maximum: return values.max()
        }
    }
}

enum ChartStyle: String, CaseIterable, Codable, Identifiable {
    case line, points, dailyBars, none
    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .line: return "Line"
        case .points: return "Points"
        case .dailyBars: return "Daily bars"
        case .none: return "No chart"
        }
    }
}

enum ValueFormat {
    static func string(_ value: Double?, decimals: Int, unit: String? = nil) -> String {
        guard let value else { return "–" }
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.minimumFractionDigits = 0
        f.maximumFractionDigits = max(0, decimals)
        let s = f.string(from: NSNumber(value: value)) ?? String(value)
        if let unit, !unit.isEmpty { return "\(s) \(unit)" }
        return s
    }

    /// Plain number for editing (no grouping separators), e.g. 1200.5
    static func plain(_ value: Double?) -> String {
        guard let value else { return "" }
        if value == value.rounded() && abs(value) < 1e15 { return String(Int64(value)) }
        return String(value)
    }

    /// Parses user-typed numbers, accepting either "." or "," as decimal separator.
    static func parse(_ text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        if let v = Double(trimmed) { return v }
        return Double(trimmed.replacingOccurrences(of: ",", with: "."))
    }

    /// "120, 240" -> [120, 240]
    static func parseList(_ text: String?) -> [Double] {
        (text ?? "").split(whereSeparator: { $0 == "," || $0 == ";" || $0 == " " })
            .compactMap { parse(String($0)) }
    }
}

enum KeyMaker {
    /// "Free carnitine (µmol/L)" -> "free_carnitine_mol_l"
    static func key(from name: String) -> String {
        let lowered = name.lowercased()
        var out = ""
        var lastUnderscore = false
        for ch in lowered.unicodeScalars {
            if CharacterSet.alphanumerics.contains(ch) && ch.isASCII {
                out.unicodeScalars.append(ch); lastUnderscore = false
            } else if !lastUnderscore && !out.isEmpty {
                out.append("_"); lastUnderscore = true
            }
        }
        while out.hasSuffix("_") { out.removeLast() }
        if let first = out.first, first.isNumber { out = "m_" + out }
        return out.isEmpty ? "metric" : out
    }

    static func unique(_ base: String, existing: Set<String>) -> String {
        guard existing.contains(base) else { return base }
        var i = 2
        while existing.contains("\(base)_\(i)") { i += 1 }
        return "\(base)_\(i)"
    }
}

/// Settings both the app and its widgets read (stored in the App Group when available).
enum SharedDefaults {
    static let store: UserDefaults = {
        if let group = Bundle.main.object(forInfoDictionaryKey: "AppGroupIdentifier") as? String,
           group.hasPrefix("group."), !group.contains("$("), let d = UserDefaults(suiteName: group) {
            return d
        }
        return .standard
    }()

    enum Key {
        static let currentProfileID = "currentProfileID"
        static let deviceUserName = "deviceUserName"
        static let appLockEnabled = "appLock.enabled"
    }
}

enum RuntimeEnvironment {
    /// True when the app is only launched to host unit tests: no iCloud, notifications or calendar.
    static let isRunningTests: Bool = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        || NSClassFromString("XCTestCase") != nil
}
