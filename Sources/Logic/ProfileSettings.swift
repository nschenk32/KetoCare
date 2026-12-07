import Foundation

/// Settings shared by everyone who can see a profile (synced through CloudKit inside Profile.settingsData).
/// Every field decodes with a default, so older or newer app versions can read each other's settings.
struct ProfileSettings: Codable, Equatable {
    /// Words the app uses for "items" (e.g. "Med"/"Meds", "Supply"/"Supplies").
    var itemSingular: String = "Item"
    var itemPlural: String = "Items"
    /// Words for "modes" (e.g. "Sick mode").
    var modesTitle: String = "Modes"
    /// Metric keys shown as summary cards on Home, in order.
    var homeMetricKeys: [String] = []
    /// Days before running out that a refill reminder appears.
    var defaultLeadTimeDays: Int = 4
    /// Hour of day (0–23) for refill reminder notifications.
    var refillReminderHour: Int = 9
    /// Check-in reminders are not sent between these hours (nil = no quiet hours).
    var quietHoursStart: Int? = 22
    var quietHoursEnd: Int? = 7
    /// How many days ahead "Upcoming" looks.
    var upcomingDays: Int = 7
    /// Suggested categories for tasks (e.g. "Appointment", "Check", "Call").
    var taskCategories: [String] = ["Appointment", "Check", "Call", "Other"]
    /// Default tab layout for people who haven't customized theirs yet.
    var defaultTabs: [TabPage]? = nil
    /// Care-plan questions from the template(s) applied to this profile.
    var setupQuestions: [SetupQuestion] = []
    /// Dose check-off is optional; when off, nothing about doses is shown.
    var doseTrackingEnabled: Bool = false

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = ProfileSettings.defaultValue
        itemSingular = try c.decodeIfPresent(String.self, forKey: .itemSingular) ?? d.itemSingular
        itemPlural = try c.decodeIfPresent(String.self, forKey: .itemPlural) ?? d.itemPlural
        modesTitle = try c.decodeIfPresent(String.self, forKey: .modesTitle) ?? d.modesTitle
        homeMetricKeys = try c.decodeIfPresent([String].self, forKey: .homeMetricKeys) ?? d.homeMetricKeys
        defaultLeadTimeDays = try c.decodeIfPresent(Int.self, forKey: .defaultLeadTimeDays) ?? d.defaultLeadTimeDays
        refillReminderHour = try c.decodeIfPresent(Int.self, forKey: .refillReminderHour) ?? d.refillReminderHour
        quietHoursStart = try c.decodeIfPresent(Int.self, forKey: .quietHoursStart)
        quietHoursEnd = try c.decodeIfPresent(Int.self, forKey: .quietHoursEnd)
        upcomingDays = try c.decodeIfPresent(Int.self, forKey: .upcomingDays) ?? d.upcomingDays
        taskCategories = try c.decodeIfPresent([String].self, forKey: .taskCategories) ?? d.taskCategories
        defaultTabs = try? c.decodeIfPresent([TabPage].self, forKey: .defaultTabs)
        setupQuestions = (try? c.decodeIfPresent([SetupQuestion].self, forKey: .setupQuestions)) ?? []
        doseTrackingEnabled = try c.decodeIfPresent(Bool.self, forKey: .doseTrackingEnabled) ?? d.doseTrackingEnabled
    }

    static let defaultValue = ProfileSettings()

    static func decode(_ data: Data?) -> ProfileSettings {
        guard let data, let s = try? JSONDecoder().decode(ProfileSettings.self, from: data) else { return ProfileSettings() }
        return s
    }

    func encoded() -> Data? { try? JSONEncoder().encode(self) }

    /// True when `date`'s hour falls inside quiet hours.
    func isQuiet(_ date: Date, calendar: Calendar = .current) -> Bool {
        guard let start = quietHoursStart, let end = quietHoursEnd, start != end else { return false }
        let h = calendar.component(.hour, from: date)
        return start < end ? (h >= start && h < end) : (h >= start || h < end)
    }
}
