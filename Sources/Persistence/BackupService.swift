import CoreData
import Foundation

/// Full backups as JSON (restorable) and entries as CSV (for spreadsheets). Files go wherever the
/// person saves them from the share sheet: Files, iCloud Drive, Google Drive, email.
enum BackupService {
    static let formatVersion = 1

    struct Backup: Codable {
        var formatVersion: Int
        var exportedAt: Date
        var profile: ProfileDTO
        var metrics: [MetricDTO]
        var entries: [EntryDTO]
        var items: [ItemDTO]
        var tasks: [TaskDTO]
        var modes: [ModeDTO]
        var sessions: [SessionDTO]
    }
    struct ProfileDTO: Codable { var uuid: UUID?; var name: String?; var photo: Data?; var notes: String?; var importantInfo: String?; var birthDate: Date?; var settings: ProfileSettings }
    struct MetricDTO: Codable {
        var uuid: UUID?; var key, name, unit, group, kind: String?; var decimals: Int
        var targetLow, targetHigh, alertLow, alertHigh, dailyGoal: Double?
        var formula, choices, icon, color, chart, aggregation, quickValues: String?
        var reminderIntervalMinutes, sortOrder: Int; var isArchived: Bool
    }
    struct EntryDTO: Codable { var uuid: UUID?; var metric: UUID?; var session: UUID?; var timestamp: Date?; var value: Double?; var text, note, loggedBy: String?; var panelID: UUID?; var isDerived: Bool }
    struct RegimenDTO: Codable { var uuid: UUID?; var startDate, endDate: Date?; var doseAmount: Double?; var doseUnit, timesText: String?; var dosesPerDay: Double?; var instructions, reason, changedBy: String? }
    struct FillDTO: Codable { var uuid: UUID?; var date: Date?; var quantity: Double?; var unit: String?; var daysSupply: Double?; var note, loggedBy: String? }
    struct ItemDTO: Codable {
        var uuid: UUID?; var name, category, colorHex, form, unit, notes, prescriber, pharmacyName, pharmacyPhone, rxNumber: String?
        var refillsRemaining: Int?; var leadTimeDays: Int; var isAsNeeded, isArchived: Bool; var sortOrder: Int; var expiresAt: Date?
        var regimens: [RegimenDTO]; var fills: [FillDTO]
    }
    struct TaskDTO: Codable { var uuid: UUID?; var title, category: String?; var dueDate: Date?; var recurrence: String?; var isAllDay: Bool; var notes, location: String?; var completedAt, lastDoneOccurrence: Date?; var remindMinutesBefore: Int; var metric: UUID? }
    struct RuleDTO: Codable { var metric: UUID?; var intervalMinutes: Int; var showInQuickLog: Bool; var sortOrder: Int }
    struct ModeDTO: Codable { var uuid: UUID?; var name, colorHex, iconName, checkInMessage, notes: String?; var checkInIntervalMinutes, sortOrder: Int; var rules: [RuleDTO] }
    struct SessionDTO: Codable { var uuid: UUID?; var mode: UUID?; var startedAt, endedAt: Date?; var notes: String? }

    private static func d(_ n: NSNumber?) -> Double? { n?.doubleValue }
    private static func n(_ d: Double?) -> NSNumber? { d.map { NSNumber(value: $0) } }

    static func makeBackup(of p: Profile) -> Backup {
        Backup(
            formatVersion: formatVersion, exportedAt: Date(),
            profile: ProfileDTO(uuid: p.uuid, name: p.name, photo: p.photo, notes: p.notes, importantInfo: p.importantInfo, birthDate: p.birthDate, settings: p.settings),
            metrics: p.allMetrics.map { m in MetricDTO(uuid: m.uuid, key: m.key, name: m.name, unit: m.unit, group: m.group, kind: m.kindRaw, decimals: Int(m.decimals),
                targetLow: d(m.targetLow), targetHigh: d(m.targetHigh), alertLow: d(m.alertLow), alertHigh: d(m.alertHigh), dailyGoal: d(m.dailyGoal),
                formula: m.formula, choices: m.choicesText, icon: m.iconName, color: m.colorHex, chart: m.chartStyleRaw, aggregation: m.aggregationRaw,
                quickValues: m.quickValuesText, reminderIntervalMinutes: Int(m.reminderIntervalMinutes), sortOrder: Int(m.sortOrder), isArchived: m.isArchived) },
            entries: p.allMetrics.flatMap { m in m.sortedEntries.map { e in EntryDTO(uuid: e.uuid, metric: m.uuid, session: e.session?.uuid, timestamp: e.timestamp,
                value: d(e.value), text: e.text, note: e.note, loggedBy: e.loggedBy, panelID: e.panelID, isDerived: e.isDerived) } },
            items: p.allItems.map { i in ItemDTO(uuid: i.uuid, name: i.name, category: i.category, colorHex: i.colorHex, form: i.form, unit: i.unit, notes: i.notes,
                prescriber: i.prescriber, pharmacyName: i.pharmacyName, pharmacyPhone: i.pharmacyPhone, rxNumber: i.rxNumber, refillsRemaining: i.refillsRemaining?.intValue,
                leadTimeDays: Int(i.leadTimeDays), isAsNeeded: i.isAsNeeded, isArchived: i.isArchived, sortOrder: Int(i.sortOrder), expiresAt: i.expiresAt,
                regimens: i.allRegimens.map { r in RegimenDTO(uuid: r.uuid, startDate: r.startDate, endDate: r.endDate, doseAmount: d(r.doseAmount), doseUnit: r.doseUnit,
                    timesText: r.timesText, dosesPerDay: d(r.dosesPerDay), instructions: r.instructions, reason: r.reason, changedBy: r.changedBy) },
                fills: i.allFills.map { f in FillDTO(uuid: f.uuid, date: f.date, quantity: d(f.quantity), unit: f.unit, daysSupply: d(f.daysSupply), note: f.note, loggedBy: f.loggedBy) }) },
            tasks: p.allTasks.map { t in TaskDTO(uuid: t.uuid, title: t.title, category: t.category, dueDate: t.dueDate, recurrence: t.recurrenceRaw, isAllDay: t.isAllDay,
                notes: t.notes, location: t.location, completedAt: t.completedAt, lastDoneOccurrence: t.lastDoneOccurrence,
                remindMinutesBefore: Int(t.remindMinutesBefore), metric: t.metric?.uuid) },
            modes: p.allModes.map { m in ModeDTO(uuid: m.uuid, name: m.name, colorHex: m.colorHex, iconName: m.iconName, checkInMessage: m.checkInMessage, notes: m.notes,
                checkInIntervalMinutes: Int(m.checkInIntervalMinutes), sortOrder: Int(m.sortOrder),
                rules: m.allRules.map { r in RuleDTO(metric: r.metric?.uuid, intervalMinutes: Int(r.intervalMinutes), showInQuickLog: r.showInQuickLog, sortOrder: Int(r.sortOrder)) }) },
            sessions: p.allSessions.map { s in SessionDTO(uuid: s.uuid, mode: s.mode?.uuid, startedAt: s.startedAt, endedAt: s.endedAt, notes: s.notes) }
        )
    }

    static func exportJSON(_ profile: Profile) throws -> URL {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try enc.encode(makeBackup(of: profile))
        let stamp = Date().formatted(.iso8601.year().month().day())
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("CareLog backup \(profile.displayName) \(stamp).json")
        try data.write(to: url, options: .atomic)
        return url
    }

    static func exportCSV(_ profile: Profile) throws -> URL {
        func esc(_ s: String?) -> String {
            let v = s ?? ""
            return v.contains(where: { $0 == "," || $0 == "\"" || $0.isNewline }) ? "\"" + v.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : v
        }
        var lines = ["timestamp,group,metric,value,unit,text,note,logged_by"]
        let iso = ISO8601DateFormatter()
        for m in profile.allMetrics {
            for e in m.sortedEntries {
                lines.append([e.timestamp.map { iso.string(from: $0) }, m.groupName, m.displayName,
                              e.value.map { "\($0.doubleValue)" }, m.unit, e.text, e.note, e.loggedBy].map(esc).joined(separator: ","))
            }
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("CareLog entries \(profile.displayName).csv")
        try lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    /// Everything in one spreadsheet: a tab per kind of record. Easy to read, keep, or move elsewhere.
    static func exportSpreadsheet(_ p: Profile) throws -> URL {
        typealias C = XLSXWriter.Cell
        let iso = ISO8601DateFormatter()
        func t(_ s: String?) -> C { s.map { C.text($0) } ?? .empty }
        func dt(_ d: Date?) -> C { d.map { C.text(iso.string(from: $0)) } ?? .empty }
        func num(_ n: NSNumber?) -> C { n.map { C.number($0.doubleValue) } ?? .empty }
        func h(_ names: String...) -> [C] { names.map { C.text($0) } }

        var sheets: [XLSXWriter.Sheet] = []
        var entries: [[C]] = [h("Time", "Group", "Metric", "Value", "Unit", "Text", "Note", "Logged by", "Calculated", "Mode")]
        for m in p.allMetrics {
            for e in m.sortedEntries {
                entries.append([dt(e.timestamp), .text(m.groupName), .text(m.displayName), num(e.value), t(m.unit), t(e.text), t(e.note),
                                t(e.loggedBy), .text(e.isDerived ? "yes" : ""), t(e.session?.mode?.name)])
            }
        }
        sheets.append(.init(name: "Entries", rows: entries))

        sheets.append(.init(name: "Metrics", rows: [h("Key", "Name", "Group", "Type", "Unit", "Target low", "Target high", "Alert low",
                                                       "Alert high", "Daily goal", "Formula", "Archived")] +
            p.allMetrics.map { m -> [C] in [t(m.key), .text(m.displayName), .text(m.groupName), .text(m.kind.rawValue), t(m.unit), num(m.targetLow),
                                     num(m.targetHigh), num(m.alertLow), num(m.alertHigh), num(m.dailyGoal), t(m.formula), .text(m.isArchived ? "yes" : "")] }))

        sheets.append(.init(name: p.settings.itemPlural, rows: [h("Name", "Category", "Color", "Form", "Current dose", "Times", "As needed",
                                                                   "Prescriber", "Pharmacy", "Pharmacy phone", "Rx #", "Refills left", "Stopped", "Notes")] +
            p.allItems.map { i -> [C] in [.text(i.displayName), t(i.category), t(i.colorHex), t(i.form), t(i.currentRegimen?.doseText),
                                   t(i.currentRegimen?.timesDisplay), .text(i.isAsNeeded ? "yes" : ""), t(i.prescriber), t(i.pharmacyName),
                                   t(i.pharmacyPhone), t(i.rxNumber), num(i.refillsRemaining), .text(i.isArchived ? "yes" : ""), t(i.notes)] }))

        sheets.append(.init(name: "Dose history", rows: [h("Name", "Start", "End", "Dose", "Unit", "Times", "Per day", "Instructions", "Reason", "Changed by")] +
            p.allItems.flatMap { i in i.allRegimens.map { r -> [C] in [.text(i.displayName), dt(r.startDate), dt(r.endDate), num(r.doseAmount), t(r.doseUnit),
                                                                  t(r.timesText), num(r.dosesPerDay), t(r.instructions), t(r.reason), t(r.changedBy)] } }))

        sheets.append(.init(name: "Refills", rows: [h("Name", "Date", "Amount", "Unit", "Days supply", "Note", "Logged by")] +
            p.allItems.flatMap { i in i.allFills.map { f -> [C] in [.text(i.displayName), dt(f.date), num(f.quantity), t(f.unit), num(f.daysSupply), t(f.note), t(f.loggedBy)] } }))

        sheets.append(.init(name: "Tasks", rows: [h("Title", "Category", "Due", "Repeat", "All day", "Reminder (min before)", "Location", "Notes", "Completed")] +
            p.allTasks.map { k -> [C] in [.text(k.displayTitle), t(k.category), dt(k.dueDate), .text(k.recurrence.displayName), .text(k.isAllDay ? "yes" : ""),
                                   k.remindMinutesBefore >= 0 ? .number(Double(k.remindMinutesBefore)) : .empty, t(k.location), t(k.notes), dt(k.completedAt)] }))

        sheets.append(.init(name: "Mode sessions", rows: [h("Mode", "Started", "Ended", "Notes")] +
            p.allSessions.map { s -> [C] in [t(s.mode?.name), dt(s.startedAt), dt(s.endedAt), t(s.notes)] }))

        sheets.append(.init(name: "Profile", rows: [h("Field", "Value"),
                                                    [.text("Name"), .text(p.displayName)],
                                                    [.text("Date of birth"), dt(p.birthDate)],
                                                    [.text("Important info"), t(p.importantInfo)],
                                                    [.text("Notes"), t(p.notes)],
                                                    [.text("Exported"), dt(Date())]]))

        let data = XLSXWriter.data(sheets: sheets)
        let stamp = Date().formatted(.iso8601.year().month().day())
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("CareLog \(p.displayName) \(stamp).xlsx")
        try data.write(to: url, options: .atomic)
        return url
    }

    /// Restores a backup as a NEW profile (never overwrites existing data).
    @discardableResult
    static func importBackup(from url: URL, into ctx: NSManagedObjectContext, persistence: PersistenceController = .shared) throws -> Profile {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        let b = try dec.decode(Backup.self, from: Data(contentsOf: url))

        let p = DataService.makeProfile(name: (b.profile.name ?? "Restored") + " (restored)", in: ctx, persistence: persistence)
        p.photo = b.profile.photo; p.notes = b.profile.notes; p.importantInfo = b.profile.importantInfo
        p.birthDate = b.profile.birthDate; p.settings = b.profile.settings

        func make<T: NSManagedObject>(_ t: T.Type) -> T { DataService.make(t, for: p, in: ctx, persistence: persistence) }

        var metrics: [UUID: MetricDefinition] = [:]
        for m in b.metrics {
            let o = make(MetricDefinition.self)
            o.profile = p; o.key = m.key; o.name = m.name; o.unit = m.unit; o.group = m.group; o.kindRaw = m.kind; o.decimals = Int16(m.decimals)
            o.targetLow = n(m.targetLow); o.targetHigh = n(m.targetHigh); o.alertLow = n(m.alertLow); o.alertHigh = n(m.alertHigh); o.dailyGoal = n(m.dailyGoal)
            o.formula = m.formula; o.choicesText = m.choices; o.iconName = m.icon; o.colorHex = m.color; o.chartStyleRaw = m.chart
            o.aggregationRaw = m.aggregation; o.quickValuesText = m.quickValues; o.reminderIntervalMinutes = Int32(m.reminderIntervalMinutes)
            o.sortOrder = Int32(m.sortOrder); o.isArchived = m.isArchived
            if let id = m.uuid { metrics[id] = o }
        }
        var modes: [UUID: ModeDefinition] = [:]
        for m in b.modes {
            let o = make(ModeDefinition.self)
            o.profile = p; o.name = m.name; o.colorHex = m.colorHex; o.iconName = m.iconName; o.checkInMessage = m.checkInMessage; o.notes = m.notes
            o.checkInIntervalMinutes = Int32(m.checkInIntervalMinutes); o.sortOrder = Int32(m.sortOrder)
            for r in m.rules {
                let rule = make(ModeMetricRule.self)
                rule.mode = o; rule.metric = r.metric.flatMap { metrics[$0] }
                rule.intervalMinutes = Int32(r.intervalMinutes); rule.showInQuickLog = r.showInQuickLog; rule.sortOrder = Int32(r.sortOrder)
            }
            if let id = m.uuid { modes[id] = o }
        }
        var sessions: [UUID: ModeSession] = [:]
        for s in b.sessions {
            let o = make(ModeSession.self)
            o.profile = p; o.mode = s.mode.flatMap { modes[$0] }; o.startedAt = s.startedAt; o.endedAt = s.endedAt ?? s.startedAt; o.notes = s.notes
            if let id = s.uuid { sessions[id] = o }
        }
        for e in b.entries {
            let o = make(LogEntry.self)
            o.profile = p; o.metric = e.metric.flatMap { metrics[$0] }; o.session = e.session.flatMap { sessions[$0] }
            o.timestamp = e.timestamp; o.value = n(e.value); o.text = e.text; o.note = e.note; o.loggedBy = e.loggedBy
            o.panelID = e.panelID; o.isDerived = e.isDerived
        }
        for i in b.items {
            let o = make(Item.self)
            o.profile = p; o.name = i.name; o.category = i.category; o.colorHex = i.colorHex; o.form = i.form; o.unit = i.unit; o.notes = i.notes
            o.prescriber = i.prescriber; o.pharmacyName = i.pharmacyName; o.pharmacyPhone = i.pharmacyPhone; o.rxNumber = i.rxNumber
            o.refillsRemaining = i.refillsRemaining.map { NSNumber(value: $0) }; o.leadTimeDays = Int16(i.leadTimeDays)
            o.isAsNeeded = i.isAsNeeded; o.isArchived = i.isArchived; o.sortOrder = Int32(i.sortOrder); o.expiresAt = i.expiresAt
            for r in i.regimens {
                let x = make(Regimen.self)
                x.item = o; x.startDate = r.startDate; x.endDate = r.endDate; x.doseAmount = n(r.doseAmount); x.doseUnit = r.doseUnit
                x.timesText = r.timesText; x.dosesPerDay = n(r.dosesPerDay); x.instructions = r.instructions; x.reason = r.reason; x.changedBy = r.changedBy
            }
            for f in i.fills {
                let x = make(Fill.self)
                x.item = o; x.date = f.date; x.quantity = n(f.quantity); x.unit = f.unit; x.daysSupply = n(f.daysSupply); x.note = f.note; x.loggedBy = f.loggedBy
            }
        }
        for t in b.tasks {
            let o = make(CareTask.self)
            o.profile = p; o.title = t.title; o.category = t.category; o.dueDate = t.dueDate; o.recurrenceRaw = t.recurrence; o.isAllDay = t.isAllDay
            o.notes = t.notes; o.location = t.location; o.completedAt = t.completedAt; o.lastDoneOccurrence = t.lastDoneOccurrence
            o.remindMinutesBefore = Int32(t.remindMinutesBefore); o.metric = t.metric.flatMap { metrics[$0] }
        }
        return p
    }
}
