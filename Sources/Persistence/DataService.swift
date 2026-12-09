import CoreData
import Foundation

/// All writes go through here so every new object lands in the same store as its profile
/// (required for CloudKit sharing) and gets ids, timestamps and "logged by" filled in.
enum DataService {

    /// Name shown as "logged by" for entries made on this device.
    static var deviceUserName: String {
        get { SharedDefaults.store.string(forKey: SharedDefaults.Key.deviceUserName) ?? "" }
        set { SharedDefaults.store.set(newValue, forKey: SharedDefaults.Key.deviceUserName) }
    }

    // MARK: Creation helpers

    static func make<T: NSManagedObject>(_ type: T.Type, for profile: Profile, in ctx: NSManagedObjectContext,
                                         persistence: PersistenceController? = nil) -> T {
        let obj = T(context: ctx)
        // Use the profile's own store; only fall back to the app-wide stack when it has none yet.
        // (Keeps tests and previews from starting the real app database.)
        if let store = profile.objectID.persistentStore ?? (persistence ?? .shared).privateStore,
           store.persistentStoreCoordinator === ctx.persistentStoreCoordinator {
            ctx.assign(obj, to: store)
        }
        obj.setValue(UUID(), forKey: "uuid")
        if obj.entity.attributesByName["createdAt"] != nil { obj.setValue(Date(), forKey: "createdAt") }
        return obj
    }

    @discardableResult
    static func makeProfile(name: String, in ctx: NSManagedObjectContext, persistence: PersistenceController? = nil) -> Profile {
        let p = Profile(context: ctx)
        if let store = (persistence ?? .shared).privateStore, store.persistentStoreCoordinator === ctx.persistentStoreCoordinator {
            ctx.assign(p, to: store)
        }
        p.uuid = UUID()
        p.name = name
        p.createdAt = Date()
        p.settings = ProfileSettings()
        // A permanent id ties the profile to its store right away, so children created
        // before the first save land in the same store.
        try? ctx.obtainPermanentIDs(for: [p])
        return p
    }

    @discardableResult
    static func makeMetric(name: String, kind: ValueKind, for profile: Profile, in ctx: NSManagedObjectContext,
                         persistence: PersistenceController? = nil) -> MetricDefinition {
        let m = make(MetricDefinition.self, for: profile, in: ctx, persistence: persistence)
        m.profile = profile
        m.name = name
        m.kind = kind
        let existing = Set(profile.allMetrics.compactMap(\.key))
        m.key = KeyMaker.unique(KeyMaker.key(from: name), existing: existing)
        m.sortOrder = Int32(profile.allMetrics.count)
        return m
    }

    @discardableResult
    static func makeItem(name: String, for profile: Profile, in ctx: NSManagedObjectContext,
                         persistence: PersistenceController? = nil) -> Item {
        let i = make(Item.self, for: profile, in: ctx, persistence: persistence)
        i.profile = profile
        i.name = name
        i.leadTimeDays = Int16(profile.settings.defaultLeadTimeDays)
        i.sortOrder = Int32(profile.allItems.count)
        return i
    }

    @discardableResult
    static func makeTask(title: String, due: Date, for profile: Profile, in ctx: NSManagedObjectContext,
                         persistence: PersistenceController? = nil) -> CareTask {
        let t = make(CareTask.self, for: profile, in: ctx, persistence: persistence)
        t.profile = profile
        t.title = title
        t.dueDate = due
        t.recurrenceRaw = Recurrence.none.raw
        t.remindMinutesBefore = -1
        return t
    }

    @discardableResult
    static func makeMode(name: String, for profile: Profile, in ctx: NSManagedObjectContext,
                         persistence: PersistenceController? = nil) -> ModeDefinition {
        let m = make(ModeDefinition.self, for: profile, in: ctx, persistence: persistence)
        m.profile = profile
        m.name = name
        m.sortOrder = Int32(profile.allModes.count)
        m.checkInIntervalMinutes = 0
        return m
    }

    // MARK: Logging

    @discardableResult
    static func log(_ metric: MetricDefinition, value: Double?, text: String? = nil, note: String? = nil,
                    at date: Date = Date(), panelID: UUID? = nil, in ctx: NSManagedObjectContext) -> LogEntry? {
        guard let profile = metric.profile else { return nil }
        let e = make(LogEntry.self, for: profile, in: ctx)
        e.profile = profile
        e.metric = metric
        e.timestamp = date
        e.value = value.map { NSNumber(value: $0) }
        e.text = text
        e.note = (note?.isEmpty ?? true) ? nil : note
        e.panelID = panelID
        e.loggedBy = deviceUserName.isEmpty ? nil : deviceUserName
        if let session = profile.activeSession, (session.startedAt ?? .distantFuture) <= date { e.session = session }
        if let key = metric.key { updateDerived(profile: profile, changedKeys: [key], at: date, panelID: panelID, in: ctx) }
        return e
    }

    /// Logs several metrics at once with a shared timestamp (e.g. a lab panel or an overnight summary).
    static func logPanel(_ values: [(MetricDefinition, Double)], at date: Date, note: String?, in ctx: NSManagedObjectContext) {
        guard let profile = values.first?.0.profile else { return }
        let panel = UUID()
        for (metric, value) in values {
            let e = make(LogEntry.self, for: profile, in: ctx)
            e.profile = profile; e.metric = metric; e.timestamp = date
            e.value = NSNumber(value: value); e.panelID = panel
            e.note = (note?.isEmpty ?? true) ? nil : note
            e.loggedBy = deviceUserName.isEmpty ? nil : deviceUserName
            if let s = profile.activeSession { e.session = s }
        }
        updateDerived(profile: profile, changedKeys: Set(values.compactMap { $0.0.key }), at: date, panelID: panel, in: ctx)
    }

    /// Recomputes formula metrics that depend on `changedKeys`. Inputs come from the same panel
    /// when there is one, otherwise from each input's latest value within 24 hours of `date`.
    static func updateDerived(profile: Profile, changedKeys: Set<String>, at date: Date, panelID: UUID?, in ctx: NSManagedObjectContext) {
        for formulaMetric in profile.activeMetrics where formulaMetric.isFormula {
            let formula = formulaMetric.formula ?? ""
            let vars = FormulaEvaluator.variables(in: formula)
            guard !vars.isDisjoint(with: changedKeys) else { continue }
            var values: [String: Double] = [:]
            for key in vars {
                guard let input = profile.metric(forKey: key) else { continue }
                let candidates: [LogEntry]
                if let panelID {
                    candidates = input.sortedEntries.filter { $0.panelID == panelID }
                } else {
                    candidates = input.entries(from: date.addingTimeInterval(-86_400), to: date.addingTimeInterval(60))
                }
                if let v = candidates.last?.value?.doubleValue { values[key] = v }
            }
            guard let result = FormulaEvaluator.evaluate(formula, values: values) else { continue }
            // Replace a derived entry from the same panel rather than duplicating it.
            if let panelID, let existing = formulaMetric.sortedEntries.first(where: { $0.panelID == panelID && $0.isDerived }) {
                existing.value = NSNumber(value: result)
                continue
            }
            let e = make(LogEntry.self, for: profile, in: ctx)
            e.profile = profile; e.metric = formulaMetric; e.timestamp = date
            e.value = NSNumber(value: result); e.panelID = panelID; e.isDerived = true
        }
    }

    // MARK: Items

    /// Starts a new dose period, ending the current one. Keeps full dose history.
    @discardableResult
    static func changeRegimen(of item: Item, doseAmount: Double?, doseUnit: String?, timesText: String?,
                              dosesPerDay: Double?, instructions: String?, reason: String?, starting: Date,
                              in ctx: NSManagedObjectContext) -> Regimen? {
        guard let profile = item.profile else { return nil }
        if let current = item.currentRegimen, current.endDate == nil { current.endDate = starting }
        let r = make(Regimen.self, for: profile, in: ctx)
        r.item = item
        r.startDate = starting
        r.doseAmount = doseAmount.map { NSNumber(value: $0) }
        r.doseUnit = doseUnit
        r.timesText = timesText
        r.dosesPerDay = dosesPerDay.map { NSNumber(value: $0) }
        r.instructions = instructions
        r.reason = reason
        r.changedBy = deviceUserName.isEmpty ? nil : deviceUserName
        return r
    }

    @discardableResult
    static func logFill(of item: Item, date: Date, quantity: Double?, unit: String?, daysSupply: Double?, note: String?,
                        in ctx: NSManagedObjectContext) -> Fill? {
        guard let profile = item.profile else { return nil }
        let f = make(Fill.self, for: profile, in: ctx)
        f.item = item
        f.date = date
        f.quantity = quantity.map { NSNumber(value: $0) }
        f.unit = unit
        f.daysSupply = daysSupply.map { NSNumber(value: $0) }
        f.note = note
        f.loggedBy = deviceUserName.isEmpty ? nil : deviceUserName
        if let r = item.refillsRemaining?.intValue, r > 0 { item.refillsRemaining = NSNumber(value: r - 1) }
        return f
    }

    // MARK: Modes

    @discardableResult
    static func start(_ mode: ModeDefinition, in ctx: NSManagedObjectContext) -> ModeSession? {
        guard let profile = mode.profile else { return nil }
        if let active = profile.activeSession { active.endedAt = Date() }
        let s = make(ModeSession.self, for: profile, in: ctx)
        s.profile = profile
        s.mode = mode
        s.startedAt = Date()
        return s
    }

    static func end(_ session: ModeSession) {
        session.endedAt = Date()
    }

    // MARK: Doses (optional per item)

    /// Records a scheduled dose as given (or skipped). Replaces an existing record for the same time.
    @discardableResult
    static func recordDose(of item: Item, scheduledAt: Date, given: Bool, at time: Date = Date(),
                           in ctx: NSManagedObjectContext) -> DoseLog? {
        guard let profile = item.profile else { return nil }
        let log = item.doseLog(scheduledAt: scheduledAt) ?? make(DoseLog.self, for: profile, in: ctx)
        log.item = item
        log.scheduledAt = scheduledAt
        log.skipped = !given
        log.givenAt = given ? time : nil
        log.amount = item.regimen(on: scheduledAt)?.doseAmount
        log.unit = item.regimen(on: scheduledAt)?.doseUnit
        log.givenBy = deviceUserName.isEmpty ? nil : deviceUserName
        return log
    }

    static func undoDose(_ log: DoseLog, in ctx: NSManagedObjectContext) { ctx.delete(log) }

    // MARK: Tasks

    static func markDone(_ task: CareTask, occurrence: Date?) {
        if task.recurrence.isRepeating, let occurrence {
            task.lastDoneOccurrence = max(task.lastDoneOccurrence ?? .distantPast, occurrence)
        } else {
            task.completedAt = Date()
        }
    }
}
