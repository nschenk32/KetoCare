import AppIntents

/// Siri phrases. "Log wet diapers in CareLog", "Add feeds to CareLog". Siri asks for the value when needed.
struct CareLogShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: LogMetricIntent(),
            phrases: [
                "Log \(\.$metric) in \(.applicationName)",
                "Add \(\.$metric) to \(.applicationName)",
                "Log a reading in \(.applicationName)",
            ],
            shortTitle: "Log a reading",
            systemImageName: "plus.circle"
        )
    }
}
