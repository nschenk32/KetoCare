import CloudKit
import CoreData
import SwiftUI
import UIKit
import UserNotifications
import WidgetKit

@main
struct CareLogApp: App {
    /// Must stay the first property: it runs before any other startup work so crashes are recorded.
    private let crashLogger: Void = CrashLogger.install()
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var session = AppSession()
    @StateObject private var lock = AppLock.shared
    @Environment(\.scenePhase) private var scenePhase
    private let persistence = PersistenceController.shared

    init() {
        AppLog.info("launch (tests: \(RuntimeEnvironment.isRunningTests))")
    }

    var body: some Scene {
        WindowGroup {
            if RuntimeEnvironment.isRunningTests {
                Text("Running tests")   // test host: skip the real app's startup work
            } else {
                appRoot
            }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            guard !RuntimeEnvironment.isRunningTests else { return }
            AppLog.info("scene phase: \(String(describing: phase))")
            switch phase {
            case .active:
                lock.isObscured = false
                lock.autoPromptIfNeeded()
                BackgroundRefresher.shared.refreshNow()
            case .inactive:
                lock.isObscured = true          // hide contents in the app switcher
            case .background:
                lock.lock()
                persistence.save()
            @unknown default:
                break
            }
        }
    }

    private var appRoot: some View {
            RootView()
                .environment(\.managedObjectContext, persistence.viewContext)
                .environmentObject(session)
                .environmentObject(CalendarSync.shared)
                .environmentObject(lock)
                .overlay { LockOverlay(lock: lock).animation(.default, value: lock.isLocked) }
                .preferredColorScheme(session.appearance.colorScheme)
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        if RuntimeEnvironment.isRunningTests { return true }
        UNUserNotificationCenter.current().delegate = NotificationHandler.shared
        Task { @MainActor in ReminderScheduler.registerCategories() }
        application.registerForRemoteNotifications() // CloudKit change pushes
        BackgroundRefresher.shared.start()
        return true
    }

    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        config.delegateClass = SceneDelegate.self
        return config
    }
}

/// Receives "accept share" when someone taps a CloudKit share link.
final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    func windowScene(_ windowScene: UIWindowScene, userDidAcceptCloudKitShareWith cloudKitShareMetadata: CKShare.Metadata) {
        PersistenceController.shared.acceptShare(cloudKitShareMetadata)
    }

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        if let metadata = connectionOptions.cloudKitShareMetadata {
            PersistenceController.shared.acceptShare(metadata)
        }
    }
}

/// Keeps notifications and the calendar in step with data, including changes synced from the other phone.
@MainActor
final class BackgroundRefresher {
    static let shared = BackgroundRefresher()
    private var pending: Task<Void, Never>?
    private var observers: [NSObjectProtocol] = []

    func start() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: .NSPersistentStoreRemoteChange, object: nil, queue: .main) { _ in
            Task { @MainActor in BackgroundRefresher.shared.scheduleRefresh() }
        })
        observers.append(center.addObserver(forName: .careLogDataChanged, object: nil, queue: .main) { _ in
            Task { @MainActor in BackgroundRefresher.shared.scheduleRefresh() }
        })
    }

    /// Debounced so a burst of synced changes causes one refresh.
    func scheduleRefresh() {
        pending?.cancel()
        pending = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled else { return }
            refreshNow()
        }
    }

    func refreshNow() {
        let persistence = PersistenceController.shared
        HistoryMerger.mergeExternalChanges(into: persistence)   // quick-logs made from widgets
        let ctx = persistence.viewContext
        let profiles = (try? ctx.fetch(Profile.fetchRequest())) ?? []
        Task { await HealthImport.run(profiles: profiles) }
        WidgetCenter.shared.reloadAllTimelines()
        CareLogShortcuts.updateAppShortcutParameters()
        // Remove attachment folders whose record was deleted (they're only on this phone).
        var ids = Set<UUID>()
        for p in profiles {
            p.allMetrics.forEach { m in m.sortedEntries.compactMap(\.uuid).forEach { ids.insert($0) } }
            p.allItems.compactMap(\.uuid).forEach { ids.insert($0) }
            p.allTasks.compactMap(\.uuid).forEach { ids.insert($0) }
        }
        if !profiles.isEmpty { AttachmentStore.prune(keeping: ids) }
        ReminderScheduler.reschedule(profiles: profiles)
        if CalendarSync.shared.pushEnabled {
            for p in profiles { CalendarSync.shared.push(tasks: p.allTasks, profileName: p.displayName) }
        }
    }
}
