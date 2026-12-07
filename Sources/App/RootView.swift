import CoreData
import SwiftUI

struct RootView: View {
    @EnvironmentObject private var session: AppSession
    @FetchRequest(sortDescriptors: [SortDescriptor(\Profile.createdAt)]) private var profiles: FetchedResults<Profile>

    private var current: Profile? {
        if let id = session.currentProfileID, let p = profiles.first(where: { $0.uuid?.uuidString == id }) { return p }
        return profiles.first
    }

    var body: some View {
        Group {
            if let profile = current {
                MainTabView(profile: profile)
                    .id(profile.objectID)
            } else {
                OnboardingView()
            }
        }
    }
}

/// The customizable tab bar. Each tab is a `TabPage` chosen in Settings › Tabs.
struct MainTabView: View {
    @ObservedObject var profile: Profile
    @EnvironmentObject private var session: AppSession
    @ObservedObject private var reports = ReportCenter.shared
    @State private var selection: UUID?

    var body: some View {
        let tabs = session.tabs(for: profile)
        TabView(selection: $selection) {
            ForEach(tabs) { tab in
                NavigationStack {
                    PageView(page: tab, profile: profile)
                }
                .tabItem { Label(tab.title, systemImage: tab.icon) }
                .tag(Optional(tab.id))
            }
        }
        .adaptiveTabStyle()
        .id(session.tabsVersion)
        .sheet(item: $reports.current) { item in PDFPreviewSheet(url: item.url) }
        .sheet(isPresented: Binding(
            get: { session.carePlanPromptProfileID == profile.uuid?.uuidString && !profile.settings.setupQuestions.isEmpty },
            set: { if !$0 { session.carePlanPromptProfileID = nil } })) {
            CarePlanSetupView(profile: profile, isOnboarding: true)
        }
        .onAppear { if selection == nil { selection = tabs.first?.id } }
    }
}

/// Builds the screen for a tab page. Adding a new kind of page means adding one case here.
struct PageView: View {
    let page: TabPage
    @ObservedObject var profile: Profile

    var body: some View {
        switch page.kind {
        case .home:
            HomeView(profile: profile)
        case .tracking:
            TrackingView(profile: profile, group: nil, title: page.title)
        case .metricGroup:
            TrackingView(profile: profile, group: page.parameter, title: page.title)
        case .metric:
            if let key = page.parameter, let metric = profile.metric(forKey: key) {
                MetricDetailView(metric: metric)
            } else {
                ContentUnavailableView("Not found", systemImage: "questionmark",
                                       description: Text("This tab points to a metric that no longer exists. Edit tabs in Settings."))
            }
        case .items:
            ItemsView(profile: profile, category: nil, title: page.title)
        case .itemCategory:
            ItemsView(profile: profile, category: page.parameter, title: page.title)
        case .tasks:
            TasksView(profile: profile, category: page.parameter, title: page.title)
        case .calendar:
            CalendarPageView(profile: profile, title: page.title)
        case .modes:
            ModesView(profile: profile, title: page.title)
        case .activity:
            ActivityView(profile: profile, title: page.title)
        case .growth:
            GrowthView(profile: profile, group: page.parameter ?? "Growth", title: page.title)
        case .settings:
            SettingsView(profile: profile)
        }
    }
}

struct OnboardingView: View {
    @Environment(\.managedObjectContext) private var ctx
    @EnvironmentObject private var session: AppSession
    @State private var name = ""
    @State private var yourName = DataService.deviceUserName
    @State private var templateID: String? = TemplateLibrary.bundled().first?.id

    private let templates = TemplateLibrary.bundled()

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Track readings, meds, appointments and more for someone you care for, and share it with family in real time.")
                        .foregroundStyle(.secondary)
                }
                Section("Your name on this phone") {
                    TextField("e.g. Dad", text: $yourName)
                    Text("Shown next to things you log, so others know who logged them.").font(.footnote).foregroundStyle(.secondary)
                }
                Section("Joining someone else?") {
                    Text("Ask them to share from Settings › Sharing, then open the link they send you. Their profile will appear here automatically.")
                        .font(.callout)
                }
                Section("Or start a new profile") {
                    TextField("Name or nickname (optional)", text: $name)
                    Picker("Starting setup", selection: $templateID) {
                        Text("Blank").tag(String?.none)
                        ForEach(templates) { t in Text(t.name).tag(Optional(t.id)) }
                    }
                    if let t = templates.first(where: { $0.id == templateID }), let s = t.summary {
                        Text(s).font(.footnote).foregroundStyle(.secondary)
                    }
                    Button("Create profile") { create() }
                }
            }
            .navigationTitle("Welcome")
        }
    }

    private func create() {
        DataService.deviceUserName = yourName.trimmingCharacters(in: .whitespaces)
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        let p = DataService.makeProfile(name: trimmed, in: ctx)
        if trimmed.isEmpty { p.name = nil }
        if let t = templates.first(where: { $0.id == templateID }) { TemplateLibrary.apply(t, to: p, in: ctx) }
        PersistenceController.shared.save(ctx)
        session.currentProfileID = p.uuid?.uuidString
        session.carePlanPromptProfileID = p.uuid?.uuidString
        Task { _ = await ReminderScheduler.requestAuthorization() }
    }
}

extension View {
    /// On iPad and Mac (iOS 18+), tabs can collapse into a sidebar; iPhone keeps the bottom bar.
    @ViewBuilder func adaptiveTabStyle() -> some View {
        if #available(iOS 18.0, *) {
            self.tabViewStyle(.sidebarAdaptable)
        } else {
            self
        }
    }

    /// Keeps reading-width content centered on iPad and Mac.
    func readableWidth(_ max: CGFloat = 820) -> some View {
        frame(maxWidth: max).frame(maxWidth: .infinity)
    }
}
