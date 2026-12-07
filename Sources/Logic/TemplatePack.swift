import Foundation

/// A starter set of metrics, modes and tasks, loaded from JSON. Templates are just data: new ones can
/// be bundled in Resources/Templates or imported from a file, without code changes.
struct TemplatePack: Codable, Identifiable {
    var id: String
    var name: String
    var summary: String?
    var settings: ProfileSettings?
    var metrics: [MetricTemplate]
    var modes: [ModeTemplate]?
    var tasks: [TaskTemplate]?
    var itemCategories: [String]?
    /// Guided care-plan questions shown after applying the template (and any time from Settings).
    var questions: [SetupQuestion]?

    struct MetricTemplate: Codable {
        var key: String
        var name: String
        var unit: String?
        var group: String?
        var kind: String
        var decimals: Int?
        var targetLow: Double?
        var targetHigh: Double?
        var alertLow: Double?
        var alertHigh: Double?
        var dailyGoal: Double?
        var formula: String?
        var choices: [String]?
        var icon: String?
        var color: String?
        var chart: String?
        var aggregation: String?
        var quickValues: [Double]?
        var reminderIntervalMinutes: Int?
    }

    struct ModeTemplate: Codable {
        var name: String
        var color: String?
        var icon: String?
        var checkInIntervalMinutes: Int?
        var checkInMessage: String?
        var notes: String?
        var rules: [RuleTemplate]?
    }

    struct RuleTemplate: Codable {
        var metricKey: String
        var intervalMinutes: Int?
        var quickLog: Bool?
    }

    struct TaskTemplate: Codable {
        var title: String
        var category: String?
        var recurrence: String?
        var metricKey: String?
        var hour: Int?
        var minute: Int?
        var remindMinutesBefore: Int?
    }

    static func decode(_ data: Data) throws -> TemplatePack {
        try JSONDecoder().decode(TemplatePack.self, from: data)
    }
}

/// One guided-setup question. The app never suggests medical values: every answer starts blank and
/// comes from the family's care team. What a question sets is described by `kind` + its target.
struct SetupQuestion: Codable, Equatable, Identifiable {
    enum Kind: String, Codable {
        case targetRange        // metric target low/high (chart band)
        case alertRange         // metric alert below/above (shown red)
        case alertLow           // metric alert below only
        case alertHigh          // metric alert above only
        case dailyGoal          // metric daily goal
        case unit               // metric unit, chosen from `options`
        case reminderInterval   // metric's everyday reminder interval
        case modeRuleInterval   // a mode's reminder interval for one metric
        case modeCheckIn        // a mode's general check-in interval
        case modeNotes          // a mode's plan text (e.g. when to call the team)
        case importantInfo      // profile's important info text
    }

    var id: String
    var section: String?
    var prompt: String
    var help: String?
    var kind: Kind
    var metricKey: String?
    var modeName: String?
    var options: [String]?
}
