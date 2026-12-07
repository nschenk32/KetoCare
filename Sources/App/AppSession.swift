import SwiftUI

enum Appearance: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .system: return "Automatic"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

/// Per-device state: which profile is open, appearance, and the tab layout.
@MainActor
final class AppSession: ObservableObject {
    @Published var currentProfileID: String? {
        didSet { SharedDefaults.store.set(currentProfileID, forKey: SharedDefaults.Key.currentProfileID) }
    }
    @Published var appearance: Appearance {
        didSet { UserDefaults.standard.set(appearance.rawValue, forKey: "appearance") }
    }
    /// Bumped when the tab layout is edited so the tab bar rebuilds.
    @Published var tabsVersion = 0
    /// Set after creating a profile so its care-plan questions are offered once.
    @Published var carePlanPromptProfileID: String?

    init() {
        currentProfileID = SharedDefaults.store.string(forKey: SharedDefaults.Key.currentProfileID)
        appearance = Appearance(rawValue: UserDefaults.standard.string(forKey: "appearance") ?? "") ?? .system
    }

    func tabs(for profile: Profile) -> [TabPage] {
        guard let id = profile.uuid else { return TabPage.standard(settings: profile.settings) }
        return TabLayoutStore.load(profileID: id, settings: profile.settings)
    }

    func saveTabs(_ tabs: [TabPage], for profile: Profile) {
        guard let id = profile.uuid else { return }
        TabLayoutStore.save(tabs, profileID: id)
        tabsVersion += 1
    }

    func resetTabs(for profile: Profile) {
        guard let id = profile.uuid else { return }
        TabLayoutStore.reset(profileID: id)
        tabsVersion += 1
    }
}
