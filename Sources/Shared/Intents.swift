import AppIntents
import CoreData
import WidgetKit

/// A metric as Siri, Shortcuts and widgets see it.
struct MetricEntity: AppEntity, Identifiable {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Reading"
    static var defaultQuery: MetricQuery { MetricQuery() }

    var id: String          // the metric's uuid
    var name: String
    var unit: String?

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: unit.map { "\($0)" })
    }

    init(id: String, name: String, unit: String?) {
        self.id = id; self.name = name; self.unit = unit
    }

    init(_ m: MetricDefinition) {
        self.init(id: m.uuid?.uuidString ?? "", name: m.displayName, unit: m.unit)
    }
}

struct MetricQuery: EntityStringQuery {
    @MainActor
    private func all() -> [MetricEntity] {
        IntentSupport.currentProfile()?.activeMetrics.filter { !$0.isFormula }.map(MetricEntity.init) ?? []
    }

    func entities(for identifiers: [String]) async throws -> [MetricEntity] {
        await MainActor.run { all().filter { identifiers.contains($0.id) } }
    }

    func suggestedEntities() async throws -> [MetricEntity] {
        await MainActor.run { all() }
    }

    func entities(matching string: String) async throws -> [MetricEntity] {
        await MainActor.run { all().filter { $0.name.localizedCaseInsensitiveContains(string) } }
    }
}

enum IntentSupport {
    @MainActor
    static func currentProfile() -> Profile? {
        let ctx = PersistenceController.shared.viewContext
        let profiles = (try? ctx.fetch(Profile.fetchRequest())) ?? []
        let id = SharedDefaults.store.string(forKey: SharedDefaults.Key.currentProfileID)
        return profiles.first { $0.uuid?.uuidString == id } ?? profiles.sorted { ($0.createdAt ?? .distantPast) < ($1.createdAt ?? .distantPast) }.first
    }

    enum Failure: Error, CustomLocalizedStringResourceConvertible {
        case notFound
        var localizedStringResource: LocalizedStringResource { "That reading couldn't be found. Open CareLog and try again." }
    }
}

/// "Log 240 for Feeds" — used by Siri, Shortcuts, and the widget's quick-log buttons.
struct LogMetricIntent: AppIntent {
    static let title: LocalizedStringResource = "Log a reading"
    static let description = IntentDescription("Logs a value in CareLog. Counts (like a wet diaper) log one if no value is given.")

    @Parameter(title: "Reading")
    var metric: MetricEntity

    @Parameter(title: "Value")
    var value: Double?

    init() {}

    init(metric: MetricEntity, value: Double? = nil) {
        self.metric = metric
        self.value = value
    }

    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$value) for \(\.$metric)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let ctx = PersistenceController.shared.viewContext
        guard let m: MetricDefinition = IntentSupport.fetch(metric.id, in: ctx) else { throw IntentSupport.Failure.notFound }
        var v = value
        if v == nil {
            switch m.kind {
            case .count, .boolean: v = 1
            default: throw $value.needsValueError("What's the \(m.displayName)?")
            }
        }
        DataService.log(m, value: v, in: ctx)
        PersistenceController.shared.save(ctx)
        WidgetCenter.shared.reloadAllTimelines()
        return .result(dialog: "Logged \(m.format(v)) for \(m.displayName).")
    }
}

extension IntentSupport {
    static func fetch<T: NSManagedObject>(_ uuid: String, in ctx: NSManagedObjectContext) -> T? {
        guard let u = UUID(uuidString: uuid) else { return nil }
        let req = NSFetchRequest<T>(entityName: String(describing: T.self))
        req.predicate = NSPredicate(format: "uuid == %@", u as CVarArg)
        req.fetchLimit = 1
        return try? ctx.fetch(req).first
    }
}
