import Foundation

/// One page that can be placed in the bottom tab bar. Each person chooses and orders their own tabs
/// (stored on the device); the data the pages show is shared.
struct TabPage: Codable, Equatable, Identifiable, Hashable {
    enum Kind: String, Codable, CaseIterable, Identifiable {
        case home            // overview
        case tracking        // all metrics, grouped
        case metricGroup     // metrics in one group (parameter = group name), e.g. "Labs", "Feeds"
        case metric          // one metric (parameter = metric key)
        case items           // all items (meds/supplies)
        case itemCategory    // items in one category (parameter = category)
        case tasks           // tasks/appointments (parameter = optional category filter)
        case calendar        // month calendar of tasks and logged entries
        case modes           // modes such as "sick mode"
        case activity        // recent entries from everyone
        case growth          // growth measurements over time (parameter = metric group, default "Growth")
        case settings

        var id: String { rawValue }

        var displayName: String {
            switch self {
            case .home: return "Home"
            case .tracking: return "All tracking"
            case .metricGroup: return "One tracking group"
            case .metric: return "One metric"
            case .items: return "All items"
            case .itemCategory: return "One item category"
            case .tasks: return "Tasks / appointments"
            case .calendar: return "Calendar"
            case .modes: return "Modes"
            case .activity: return "Recent activity"
            case .growth: return "Growth"
            case .settings: return "Settings"
            }
        }

        var needsParameter: Bool { self == .metricGroup || self == .metric || self == .itemCategory }
        var allowsOptionalParameter: Bool { self == .tasks || self == .growth }

        var defaultIcon: String {
            switch self {
            case .home: return "house"
            case .tracking: return "chart.xyaxis.line"
            case .metricGroup: return "square.grid.2x2"
            case .metric: return "chart.line.uptrend.xyaxis"
            case .items: return "pills"
            case .itemCategory: return "shippingbox"
            case .tasks: return "checklist"
            case .calendar: return "calendar"
            case .modes: return "thermometer.medium"
            case .activity: return "clock.arrow.circlepath"
            case .growth: return "chart.line.uptrend.xyaxis.circle"
            case .settings: return "gearshape"
            }
        }
    }

    var id: UUID = UUID()
    var kind: Kind
    var parameter: String? = nil
    var title: String
    var icon: String

    init(kind: Kind, parameter: String? = nil, title: String? = nil, icon: String? = nil) {
        self.kind = kind
        self.parameter = parameter
        self.title = title ?? parameter ?? kind.displayName
        self.icon = icon ?? kind.defaultIcon
    }

    static func standard(settings: ProfileSettings) -> [TabPage] {
        if let custom = settings.defaultTabs, !custom.isEmpty { return ensureSettings(custom) }
        return [
            TabPage(kind: .home, title: "Home"),
            TabPage(kind: .items, title: settings.itemPlural),
            TabPage(kind: .tracking, title: "Tracking"),
            TabPage(kind: .modes, title: settings.modesTitle),
            TabPage(kind: .settings, title: "Settings"),
        ]
    }

    /// Settings must always be reachable.
    static func ensureSettings(_ tabs: [TabPage]) -> [TabPage] {
        if tabs.contains(where: { $0.kind == .settings }) { return tabs }
        return tabs + [TabPage(kind: .settings, title: "Settings")]
    }
}

/// Per-device tab layout, keyed by profile so each shared profile can have its own layout.
enum TabLayoutStore {
    private static func key(_ profileID: UUID) -> String { "tabs.\(profileID.uuidString)" }

    static func load(profileID: UUID, settings: ProfileSettings, defaults: UserDefaults = .standard) -> [TabPage] {
        if let data = defaults.data(forKey: key(profileID)),
           let tabs = try? JSONDecoder().decode([TabPage].self, from: data), !tabs.isEmpty {
            return TabPage.ensureSettings(tabs)
        }
        return TabPage.standard(settings: settings)
    }

    static func save(_ tabs: [TabPage], profileID: UUID, defaults: UserDefaults = .standard) {
        let safe = TabPage.ensureSettings(tabs)
        if let data = try? JSONEncoder().encode(safe) { defaults.set(data, forKey: key(profileID)) }
    }

    static func reset(profileID: UUID, defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: key(profileID))
    }
}
