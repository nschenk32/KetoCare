// Managed object classes mirroring CareLog.xcdatamodel. Keep both in sync when changing the model.
import CoreData

@objc(Profile)
public final class Profile: NSManagedObject {
    @NSManaged public var uuid: UUID?
    @NSManaged public var name: String?
    @NSManaged public var photo: Data?
    @NSManaged public var notes: String?
    @NSManaged public var importantInfo: String?
    @NSManaged public var birthDate: Date?
    @NSManaged public var settingsData: Data?
    @NSManaged public var createdAt: Date?
    @NSManaged public var metrics: NSSet?
    @NSManaged public var entries: NSSet?
    @NSManaged public var items: NSSet?
    @NSManaged public var tasks: NSSet?
    @NSManaged public var modes: NSSet?
    @NSManaged public var sessions: NSSet?
    @NSManaged public var editedBy: String?
    @NSManaged public var editedAt: Date?
}

extension Profile {
    @nonobjc public class func fetchRequest() -> NSFetchRequest<Profile> {
        NSFetchRequest<Profile>(entityName: "Profile")
    }
}

@objc(MetricDefinition)
public final class MetricDefinition: NSManagedObject {
    @NSManaged public var uuid: UUID?
    @NSManaged public var key: String?
    @NSManaged public var name: String?
    @NSManaged public var unit: String?
    @NSManaged public var group: String?
    @NSManaged public var kindRaw: String?
    @NSManaged public var decimals: Int16
    @NSManaged public var targetLow: NSNumber?
    @NSManaged public var targetHigh: NSNumber?
    @NSManaged public var alertLow: NSNumber?
    @NSManaged public var alertHigh: NSNumber?
    @NSManaged public var dailyGoal: NSNumber?
    @NSManaged public var formula: String?
    @NSManaged public var choicesText: String?
    @NSManaged public var iconName: String?
    @NSManaged public var colorHex: String?
    @NSManaged public var chartStyleRaw: String?
    @NSManaged public var aggregationRaw: String?
    @NSManaged public var quickValuesText: String?
    @NSManaged public var reminderIntervalMinutes: Int32
    @NSManaged public var sortOrder: Int32
    @NSManaged public var isArchived: Bool
    @NSManaged public var createdAt: Date?
    @NSManaged public var profile: Profile?
    @NSManaged public var entries: NSSet?
    @NSManaged public var modeRules: NSSet?
    @NSManaged public var tasks: NSSet?
    @NSManaged public var editedBy: String?
    @NSManaged public var editedAt: Date?
    @NSManaged public var healthKitType: String?
}

extension MetricDefinition {
    @nonobjc public class func fetchRequest() -> NSFetchRequest<MetricDefinition> {
        NSFetchRequest<MetricDefinition>(entityName: "MetricDefinition")
    }
}

@objc(LogEntry)
public final class LogEntry: NSManagedObject {
    @NSManaged public var uuid: UUID?
    @NSManaged public var timestamp: Date?
    @NSManaged public var value: NSNumber?
    @NSManaged public var text: String?
    @NSManaged public var note: String?
    @NSManaged public var panelID: UUID?
    @NSManaged public var loggedBy: String?
    @NSManaged public var isDerived: Bool
    @NSManaged public var createdAt: Date?
    @NSManaged public var profile: Profile?
    @NSManaged public var metric: MetricDefinition?
    @NSManaged public var session: ModeSession?
    @NSManaged public var editedBy: String?
    @NSManaged public var editedAt: Date?
    @NSManaged public var sourceID: String?
}

extension LogEntry {
    @nonobjc public class func fetchRequest() -> NSFetchRequest<LogEntry> {
        NSFetchRequest<LogEntry>(entityName: "LogEntry")
    }
}

@objc(Item)
public final class Item: NSManagedObject {
    @NSManaged public var uuid: UUID?
    @NSManaged public var name: String?
    @NSManaged public var category: String?
    @NSManaged public var colorHex: String?
    @NSManaged public var form: String?
    @NSManaged public var unit: String?
    @NSManaged public var notes: String?
    @NSManaged public var prescriber: String?
    @NSManaged public var pharmacyName: String?
    @NSManaged public var pharmacyPhone: String?
    @NSManaged public var rxNumber: String?
    @NSManaged public var refillsRemaining: NSNumber?
    @NSManaged public var leadTimeDays: Int16
    @NSManaged public var isAsNeeded: Bool
    @NSManaged public var isArchived: Bool
    @NSManaged public var sortOrder: Int32
    @NSManaged public var expiresAt: Date?
    @NSManaged public var createdAt: Date?
    @NSManaged public var profile: Profile?
    @NSManaged public var regimens: NSSet?
    @NSManaged public var fills: NSSet?
    @NSManaged public var editedBy: String?
    @NSManaged public var editedAt: Date?
    @NSManaged public var trackDoses: Bool
    @NSManaged public var doseLogs: NSSet?
}

extension Item {
    @nonobjc public class func fetchRequest() -> NSFetchRequest<Item> {
        NSFetchRequest<Item>(entityName: "Item")
    }
}

@objc(Regimen)
public final class Regimen: NSManagedObject {
    @NSManaged public var uuid: UUID?
    @NSManaged public var startDate: Date?
    @NSManaged public var endDate: Date?
    @NSManaged public var doseAmount: NSNumber?
    @NSManaged public var doseUnit: String?
    @NSManaged public var timesText: String?
    @NSManaged public var dosesPerDay: NSNumber?
    @NSManaged public var instructions: String?
    @NSManaged public var reason: String?
    @NSManaged public var changedBy: String?
    @NSManaged public var createdAt: Date?
    @NSManaged public var item: Item?
    @NSManaged public var editedBy: String?
    @NSManaged public var editedAt: Date?
}

extension Regimen {
    @nonobjc public class func fetchRequest() -> NSFetchRequest<Regimen> {
        NSFetchRequest<Regimen>(entityName: "Regimen")
    }
}

@objc(Fill)
public final class Fill: NSManagedObject {
    @NSManaged public var uuid: UUID?
    @NSManaged public var date: Date?
    @NSManaged public var quantity: NSNumber?
    @NSManaged public var unit: String?
    @NSManaged public var daysSupply: NSNumber?
    @NSManaged public var note: String?
    @NSManaged public var loggedBy: String?
    @NSManaged public var createdAt: Date?
    @NSManaged public var item: Item?
    @NSManaged public var editedBy: String?
    @NSManaged public var editedAt: Date?
}

extension Fill {
    @nonobjc public class func fetchRequest() -> NSFetchRequest<Fill> {
        NSFetchRequest<Fill>(entityName: "Fill")
    }
}

@objc(CareTask)
public final class CareTask: NSManagedObject {
    @NSManaged public var uuid: UUID?
    @NSManaged public var title: String?
    @NSManaged public var category: String?
    @NSManaged public var dueDate: Date?
    @NSManaged public var recurrenceRaw: String?
    @NSManaged public var isAllDay: Bool
    @NSManaged public var notes: String?
    @NSManaged public var location: String?
    @NSManaged public var completedAt: Date?
    @NSManaged public var lastDoneOccurrence: Date?
    @NSManaged public var remindMinutesBefore: Int32
    @NSManaged public var createdAt: Date?
    @NSManaged public var profile: Profile?
    @NSManaged public var metric: MetricDefinition?
    @NSManaged public var editedBy: String?
    @NSManaged public var editedAt: Date?
}

extension CareTask {
    @nonobjc public class func fetchRequest() -> NSFetchRequest<CareTask> {
        NSFetchRequest<CareTask>(entityName: "CareTask")
    }
}

@objc(ModeDefinition)
public final class ModeDefinition: NSManagedObject {
    @NSManaged public var uuid: UUID?
    @NSManaged public var name: String?
    @NSManaged public var colorHex: String?
    @NSManaged public var iconName: String?
    @NSManaged public var checkInIntervalMinutes: Int32
    @NSManaged public var checkInMessage: String?
    @NSManaged public var notes: String?
    @NSManaged public var sortOrder: Int32
    @NSManaged public var createdAt: Date?
    @NSManaged public var profile: Profile?
    @NSManaged public var rules: NSSet?
    @NSManaged public var sessions: NSSet?
    @NSManaged public var editedBy: String?
    @NSManaged public var editedAt: Date?
}

extension ModeDefinition {
    @nonobjc public class func fetchRequest() -> NSFetchRequest<ModeDefinition> {
        NSFetchRequest<ModeDefinition>(entityName: "ModeDefinition")
    }
}

@objc(ModeMetricRule)
public final class ModeMetricRule: NSManagedObject {
    @NSManaged public var uuid: UUID?
    @NSManaged public var intervalMinutes: Int32
    @NSManaged public var showInQuickLog: Bool
    @NSManaged public var sortOrder: Int32
    @NSManaged public var mode: ModeDefinition?
    @NSManaged public var metric: MetricDefinition?
    @NSManaged public var editedBy: String?
    @NSManaged public var editedAt: Date?
}

extension ModeMetricRule {
    @nonobjc public class func fetchRequest() -> NSFetchRequest<ModeMetricRule> {
        NSFetchRequest<ModeMetricRule>(entityName: "ModeMetricRule")
    }
}

@objc(ModeSession)
public final class ModeSession: NSManagedObject {
    @NSManaged public var uuid: UUID?
    @NSManaged public var startedAt: Date?
    @NSManaged public var endedAt: Date?
    @NSManaged public var notes: String?
    @NSManaged public var profile: Profile?
    @NSManaged public var mode: ModeDefinition?
    @NSManaged public var entries: NSSet?
    @NSManaged public var editedBy: String?
    @NSManaged public var editedAt: Date?
}

extension ModeSession {
    @nonobjc public class func fetchRequest() -> NSFetchRequest<ModeSession> {
        NSFetchRequest<ModeSession>(entityName: "ModeSession")
    }
}

@objc(DoseLog)
public final class DoseLog: NSManagedObject {
    @NSManaged public var uuid: UUID?
    @NSManaged public var scheduledAt: Date?
    @NSManaged public var givenAt: Date?
    @NSManaged public var amount: NSNumber?
    @NSManaged public var unit: String?
    @NSManaged public var givenBy: String?
    @NSManaged public var note: String?
    @NSManaged public var skipped: Bool
    @NSManaged public var createdAt: Date?
    @NSManaged public var editedBy: String?
    @NSManaged public var editedAt: Date?
    @NSManaged public var item: Item?
}

extension DoseLog {
    @nonobjc public class func fetchRequest() -> NSFetchRequest<DoseLog> {
        NSFetchRequest<DoseLog>(entityName: "DoseLog")
    }
}

// SwiftUI needs these for .sheet(item:) and ForEach over managed objects.
extension Profile: Identifiable { public var id: NSManagedObjectID { objectID } }
extension MetricDefinition: Identifiable { public var id: NSManagedObjectID { objectID } }
extension LogEntry: Identifiable { public var id: NSManagedObjectID { objectID } }
extension Item: Identifiable { public var id: NSManagedObjectID { objectID } }
extension Regimen: Identifiable { public var id: NSManagedObjectID { objectID } }
extension Fill: Identifiable { public var id: NSManagedObjectID { objectID } }
extension CareTask: Identifiable { public var id: NSManagedObjectID { objectID } }
extension ModeDefinition: Identifiable { public var id: NSManagedObjectID { objectID } }
extension ModeMetricRule: Identifiable { public var id: NSManagedObjectID { objectID } }
extension ModeSession: Identifiable { public var id: NSManagedObjectID { objectID } }
extension DoseLog: Identifiable { public var id: NSManagedObjectID { objectID } }
