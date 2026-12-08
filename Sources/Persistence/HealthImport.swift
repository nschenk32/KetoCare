import CoreData
import Foundation
import HealthKit

/// Optional, read-only import from Apple Health. A metric can be linked to a Health data type
/// (stored on the metric, so both phones see the link); each phone chooses whether to import, since
/// each phone has its own Health data. Imported entries carry the Health sample id, so nothing is
/// imported twice.
enum HealthImport {
    struct Link: Identifiable, Hashable {
        let typeID: String
        let typeName: String
        let unitLabel: String
        var id: String { "\(typeID)|\(unitLabel)" }
        var displayName: String { "\(typeName) (\(unitLabel))" }
    }

    /// Supported Health types and units. Values are converted to the unit shown.
    static let links: [Link] = [
        Link(typeID: "bloodGlucose", typeName: "Blood glucose", unitLabel: "mg/dL"),
        Link(typeID: "bloodGlucose", typeName: "Blood glucose", unitLabel: "mmol/L"),
        Link(typeID: "oxygenSaturation", typeName: "Oxygen saturation", unitLabel: "%"),
        Link(typeID: "heartRate", typeName: "Heart rate", unitLabel: "bpm"),
        Link(typeID: "respiratoryRate", typeName: "Respiratory rate", unitLabel: "breaths/min"),
        Link(typeID: "bodyMass", typeName: "Weight", unitLabel: "kg"),
        Link(typeID: "bodyMass", typeName: "Weight", unitLabel: "lb"),
        Link(typeID: "height", typeName: "Height", unitLabel: "cm"),
        Link(typeID: "height", typeName: "Height", unitLabel: "in"),
        Link(typeID: "bodyTemperature", typeName: "Body temperature", unitLabel: "°F"),
        Link(typeID: "bodyTemperature", typeName: "Body temperature", unitLabel: "°C"),
        Link(typeID: "dietaryWater", typeName: "Water", unitLabel: "mL"),
    ]

    static func link(for raw: String?) -> Link? { links.first { $0.id == raw } }

    static var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }
    private static let store = HKHealthStore()

    private static func quantityType(_ id: String) -> HKQuantityType? {
        switch id {
        case "bloodGlucose": return HKQuantityType(.bloodGlucose)
        case "oxygenSaturation": return HKQuantityType(.oxygenSaturation)
        case "heartRate": return HKQuantityType(.heartRate)
        case "respiratoryRate": return HKQuantityType(.respiratoryRate)
        case "bodyMass": return HKQuantityType(.bodyMass)
        case "height": return HKQuantityType(.height)
        case "bodyTemperature": return HKQuantityType(.bodyTemperature)
        case "dietaryWater": return HKQuantityType(.dietaryWater)
        default: return nil
        }
    }

    /// Unit to read in, and a factor to apply (Health stores oxygen saturation as 0–1).
    private static func readUnit(_ link: Link) -> (HKUnit, Double) {
        switch (link.typeID, link.unitLabel) {
        case ("bloodGlucose", "mmol/L"):
            return (HKUnit.moleUnit(with: .milli, molarMass: HKUnitMolarMassBloodGlucose).unitDivided(by: .liter()), 1)
        case ("bloodGlucose", _): return (HKUnit.gramUnit(with: .milli).unitDivided(by: .literUnit(with: .deci)), 1)
        case ("oxygenSaturation", _): return (.percent(), 100)
        case ("heartRate", _), ("respiratoryRate", _): return (HKUnit.count().unitDivided(by: .minute()), 1)
        case ("bodyMass", "lb"): return (.pound(), 1)
        case ("bodyMass", _): return (.gramUnit(with: .kilo), 1)
        case ("height", "in"): return (.inch(), 1)
        case ("height", _): return (.meterUnit(with: .centi), 1)
        case ("bodyTemperature", "°C"): return (.degreeCelsius(), 1)
        case ("bodyTemperature", _): return (.degreeFahrenheit(), 1)
        default: return (.literUnit(with: .milli), 1)
        }
    }

    // Per-phone switch: import this metric on this phone?
    private static func key(_ m: MetricDefinition) -> String { "health.import.\(m.uuid?.uuidString ?? "")" }
    static func isEnabled(_ m: MetricDefinition) -> Bool { UserDefaults.standard.bool(forKey: key(m)) }
    static func setEnabled(_ m: MetricDefinition, _ on: Bool) { UserDefaults.standard.set(on, forKey: key(m)) }

    private static func sinceKey(_ m: MetricDefinition) -> String { key(m) + ".since" }

    /// Asks Health for read access to the linked types of the given metrics.
    static func requestAccess(for metrics: [MetricDefinition]) async -> Bool {
        let types = Set(metrics.compactMap { link(for: $0.healthKitType).flatMap { quantityType($0.typeID) } })
        guard isAvailable, !types.isEmpty else { return false }
        do { try await store.requestAuthorization(toShare: [], read: types as Set<HKObjectType>); return true } catch { return false }
    }

    /// Imports new samples for every metric this phone imports. Returns the number of entries added.
    @MainActor @discardableResult
    static func run(profiles: [Profile]) async -> Int {
        guard isAvailable else { return 0 }
        let metrics = profiles.flatMap(\.activeMetrics).filter { isEnabled($0) && link(for: $0.healthKitType) != nil }
        guard !metrics.isEmpty else { return 0 }
        let ctx = PersistenceController.shared.viewContext
        var added = 0
        for m in metrics {
            guard let hkLink = Self.link(for: m.healthKitType), let type = quantityType(hkLink.typeID) else { continue }
            let since = (UserDefaults.standard.object(forKey: sinceKey(m)) as? Date)
                ?? Calendar.current.date(byAdding: .day, value: -30, to: Date())!
            let descriptor = HKSampleQueryDescriptor(
                predicates: [.quantitySample(type: type, predicate: HKQuery.predicateForSamples(withStart: since, end: nil))],
                sortDescriptors: [SortDescriptor(\.startDate)], limit: 500)
            guard let samples = try? await descriptor.result(for: store) else { continue }
            let existing = Set(m.sortedEntries.compactMap(\.sourceID))
            let (hkUnit, factor) = Self.readUnit(hkLink)
            for s in samples where !existing.contains(s.uuid.uuidString) {
                let value = s.quantity.doubleValue(for: hkUnit) * factor
                if let e = DataService.log(m, value: value, at: s.startDate, in: ctx) {
                    e.sourceID = s.uuid.uuidString
                    e.loggedBy = "Apple Health"
                    added += 1
                }
            }
            if let last = samples.last?.startDate { UserDefaults.standard.set(last, forKey: sinceKey(m)) }
        }
        if added > 0 { PersistenceController.shared.save(ctx) }
        return added
    }
}
