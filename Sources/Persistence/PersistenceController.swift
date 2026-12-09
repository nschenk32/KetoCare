import CoreData
import CloudKit
import UIKit

/// Owns the Core Data stack. Two stores mirror to CloudKit:
///  - private: profiles you created (and everything under them)
///  - shared:  profiles someone shared with you
/// Fetch requests read from both, so the UI doesn't care which store an object lives in.
final class PersistenceController {
    static let shared = PersistenceController()

    let container: NSPersistentCloudKitContainer
    private(set) var privateStore: NSPersistentStore?
    private(set) var sharedStore: NSPersistentStore?
    let cloudKitContainerID: String?
    private(set) var loadError: Error?

    var viewContext: NSManagedObjectContext { container.viewContext }

    var ckContainer: CKContainer? {
        cloudKitContainerID.map { CKContainer(identifier: $0) }
    }

    /// True inside the widget extension: it reads and writes the same files but never talks to CloudKit;
    /// the app picks up its changes (via persistent history) and syncs them.
    static var isExtension: Bool { Bundle.main.bundleURL.pathExtension == "appex" }

    /// Shared folder (App Group) so the app and its widgets use the same database.
    static var storeDirectory: URL {
        if let group = Bundle.main.object(forInfoDictionaryKey: "AppGroupIdentifier") as? String,
           group.hasPrefix("group."), !group.contains("$("),
           let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) {
            return url.appendingPathComponent("Database", isDirectory: true)
        }
        return NSPersistentContainer.defaultDirectoryURL()
    }

    /// Loaded once and shared, so several stacks in one process (tests, previews) don't each load
    /// their own copy of the model, which confuses Core Data about which entity a class belongs to.
    /// Loaded explicitly so the widget extension (a different bundle) finds it too.
    static let model: NSManagedObjectModel? = {
        guard let url = Bundle(for: Profile.self).url(forResource: "CareLog", withExtension: "momd") else { return nil }
        return NSManagedObjectModel(contentsOf: url)
    }()

    init(inMemory: Bool = false) {
        if let model = Self.model {
            container = NSPersistentCloudKitContainer(name: "CareLog", managedObjectModel: model)
        } else {
            container = NSPersistentCloudKitContainer(name: "CareLog")
        }
        let id = Bundle.main.object(forInfoDictionaryKey: "CloudKitContainerIdentifier") as? String
        // Disable CloudKit for previews/tests/widgets, or when the build setting wasn't substituted.
        let cloudEnabled = !inMemory && !Self.isExtension && !RuntimeEnvironment.isRunningTests && (id.map { $0.hasPrefix("iCloud.") && !$0.contains("$(") } ?? false)
        cloudKitContainerID = cloudEnabled ? id : nil

        let base = inMemory ? URL(fileURLWithPath: "/dev/null") : Self.storeDirectory
        if !inMemory {
            try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true,
                                                     attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        }
        let privateDesc = NSPersistentStoreDescription(url: inMemory ? base : base.appendingPathComponent("private.sqlite"))
        let sharedDesc = NSPersistentStoreDescription(url: inMemory ? URL(fileURLWithPath: "/dev/null") : base.appendingPathComponent("shared.sqlite"))
        privateDesc.configuration = nil
        sharedDesc.configuration = nil

        for desc in [privateDesc, sharedDesc] {
            desc.setOption(true as NSNumber, forKey: NSPersistentHistoryTrackingKey)
            desc.setOption(true as NSNumber, forKey: NSPersistentStoreRemoteChangeNotificationPostOptionKey)
            desc.shouldMigrateStoreAutomatically = true
            desc.shouldInferMappingModelAutomatically = true
        }

        if let id = cloudKitContainerID {
            let privateOptions = NSPersistentCloudKitContainerOptions(containerIdentifier: id)
            privateOptions.databaseScope = .private
            privateDesc.cloudKitContainerOptions = privateOptions

            let sharedOptions = NSPersistentCloudKitContainerOptions(containerIdentifier: id)
            sharedOptions.databaseScope = .shared
            sharedDesc.cloudKitContainerOptions = sharedOptions
        }

        // In memory, a single store is enough.
        container.persistentStoreDescriptions = inMemory ? [privateDesc] : [privateDesc, sharedDesc]

        AppLog.info("persistence init: cloudKit=\(cloudEnabled) inMemory=\(inMemory) extension=\(Self.isExtension)")
        let privateURL = privateDesc.url
        let sharedURL = sharedDesc.url
        container.loadPersistentStores { [weak self] desc, error in
            guard let self else { return }
            if let error {
                self.loadError = error
                AppLog.error("store failed to load", error)
                return
            }
            AppLog.info("store loaded: \(desc.url?.lastPathComponent ?? "?")")
            guard let store = self.container.persistentStoreCoordinator.persistentStore(for: desc.url!) else { return }
            if desc.url == privateURL, self.privateStore == nil {
                self.privateStore = store
            } else if desc.url == sharedURL {
                self.sharedStore = store
            }
        }

        if cloudEnabled {
            NotificationCenter.default.addObserver(forName: NSPersistentCloudKitContainer.eventChangedNotification,
                                                   object: container, queue: .main) { note in
                guard let event = note.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                        as? NSPersistentCloudKitContainer.Event, let error = event.error else { return }
                AppLog.error("CloudKit \(event.type.rawValue) failed", error)
            }
        }

        container.viewContext.automaticallyMergesChangesFromParent = true
        container.viewContext.mergePolicy = NSMergeByPropertyObjectTrumpMergePolicy
        container.viewContext.transactionAuthor = Self.isExtension ? HistoryMerger.widgetAuthor : "app"
        // Query generations need a real (WAL) store; an in-memory store raises an exception instead of failing.
        if !inMemory { try? container.viewContext.setQueryGenerationFrom(.current) }
        AppLog.info("persistence ready")
    }

    // MARK: - Saving

    func save(_ context: NSManagedObjectContext? = nil) {
        let ctx = context ?? viewContext
        guard ctx.hasChanges else { return }
        Self.stampEdits(in: ctx)
        do {
            try ctx.save()
            NotificationCenter.default.post(name: .careLogDataChanged, object: nil)
        } catch {
            AppLog.error("save failed", error)
            ctx.rollback()
        }
    }

    /// Records who last changed each object and when. Only objects whose own fields changed are
    /// stamped (not ones touched just because something was added to their relationships).
    static func stampEdits(in ctx: NSManagedObjectContext) {
        let name = DataService.deviceUserName.isEmpty ? nil : DataService.deviceUserName
        let now = Date()
        for obj in ctx.insertedObjects.union(ctx.updatedObjects) {
            let attrs = obj.entity.attributesByName
            guard attrs["editedAt"] != nil else { continue }
            let changed = Set(obj.changedValues().keys).intersection(attrs.keys).subtracting(["editedAt", "editedBy"])
            guard !changed.isEmpty else { continue }
            obj.setValue(now, forKey: "editedAt")
            obj.setValue(name, forKey: "editedBy")
        }
    }

    // MARK: - Stores

    /// The store a related object must be created in so that it is shared together with its profile.
    func store(for profile: Profile) -> NSPersistentStore? {
        profile.objectID.persistentStore ?? privateStore
    }

    func isShared(_ object: NSManagedObject) -> Bool {
        if let shared = sharedStore, object.objectID.persistentStore == shared { return true }
        return existingShare(for: object) != nil
    }

    /// True when this profile belongs to someone else and was shared with you.
    func isParticipant(_ object: NSManagedObject) -> Bool {
        guard let shared = sharedStore else { return false }
        return object.objectID.persistentStore == shared
    }

    func canEdit(_ object: NSManagedObject) -> Bool {
        guard cloudKitContainerID != nil else { return true }
        return container.canUpdateRecord(forManagedObjectWith: object.objectID)
    }

    // MARK: - Sharing

    func existingShare(for object: NSManagedObject) -> CKShare? {
        guard cloudKitContainerID != nil else { return nil }
        let shares = try? container.fetchShares(matching: [object.objectID])
        return shares?[object.objectID]
    }

    /// Creates (or returns) the share for a profile. Everything related to the profile is shared with it.
    func share(_ profile: Profile) async throws -> CKShare {
        if let existing = existingShare(for: profile) { return existing }
        let (_, share, _) = try await container.share([profile], to: nil)
        // Share metadata is not end-to-end encrypted, so keep it generic: no name or photo.
        share[CKShare.SystemFieldKey.title] = "Care profile" as CKRecordValue
        return share
    }

    func persistUpdatedShare(_ share: CKShare) {
        guard let store = privateStore else { return }
        container.persistUpdatedShare(share, in: store) { _, error in
            if let error { AppLog.error("persist share failed", error) }
        }
    }

    func acceptShare(_ metadata: CKShare.Metadata) {
        guard let store = sharedStore else { return }
        container.acceptShareInvitations(from: [metadata], into: store) { _, error in
            if let error { AppLog.error("accept share failed", error) }
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .careLogDataChanged, object: nil)
            }
        }
    }

    /// Removes a shared profile from this device after you leave the share.
    func purgeSharedZone(of share: CKShare) {
        guard let store = sharedStore else { return }
        container.purgeObjectsAndRecordsInZone(with: share.recordID.zoneID, in: store) { _, error in
            if let error { AppLog.error("purge failed", error) }
        }
    }

    /// Creates the CloudKit schema from the Core Data model. Only works against the Development
    /// environment; run once, then deploy the schema to Production in the CloudKit Console.
    func initializeCloudKitSchema() throws {
        try container.initializeCloudKitSchema(options: [])
    }

    // MARK: - Previews / tests

    static let preview: PersistenceController = {
        let p = PersistenceController(inMemory: true)
        let ctx = p.viewContext
        let profile = DataService.makeProfile(name: "Preview", in: ctx, persistence: p)
        if let pack = TemplateLibrary.bundled().first {
            TemplateLibrary.apply(pack, to: profile, in: ctx, persistence: p)
        }
        try? ctx.save()
        return p
    }()
}

extension Notification.Name {
    static let careLogDataChanged = Notification.Name("careLogDataChanged")
}
