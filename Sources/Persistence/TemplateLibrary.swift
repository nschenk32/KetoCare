import CoreData
import Foundation

/// Loads starter templates (bundled JSON or imported files) and applies them to a profile.
/// Applying is additive: metrics whose key already exists are left alone.
enum TemplateLibrary {
    static func bundled() -> [TemplatePack] {
        let urls = Bundle.main.urls(forResourcesWithExtension: "json", subdirectory: "Templates")
            ?? Bundle.main.urls(forResourcesWithExtension: "json", subdirectory: nil) ?? []
        return urls.compactMap { url in
            guard let data = try? Data(contentsOf: url) else { return nil }
            return try? TemplatePack.decode(data)
        }.sorted { $0.name < $1.name }
    }

    static func apply(_ pack: TemplatePack, to profile: Profile, in ctx: NSManagedObjectContext,
                      persistence: PersistenceController = .shared) {
        var settings = profile.settings
        if let s = pack.settings {
            settings.itemSingular = s.itemSingular
            settings.itemPlural = s.itemPlural
            settings.modesTitle = s.modesTitle
            settings.taskCategories = Array(Set(settings.taskCategories + s.taskCategories)).sorted()
            if settings.homeMetricKeys.isEmpty { settings.homeMetricKeys = s.homeMetricKeys }
            if settings.defaultTabs == nil { settings.defaultTabs = s.defaultTabs }
        }
        // Keep each question once (by id) so re-applying doesn't duplicate.
        for q in pack.questions ?? [] where !settings.setupQuestions.contains(where: { $0.id == q.id }) {
            settings.setupQuestions.append(q)
        }
        profile.settings = settings

        var byKey: [String: MetricDefinition] = [:]
        for m in profile.allMetrics { if let k = m.key { byKey[k] = m } }

        for (index, t) in pack.metrics.enumerated() where byKey[t.key] == nil {
            let m = DataService.make(MetricDefinition.self, for: profile, in: ctx, persistence: persistence)
            m.profile = profile
            m.key = t.key
            m.name = t.name
            m.unit = t.unit
            m.group = t.group
            m.kindRaw = (ValueKind(rawValue: t.kind) ?? .number).rawValue
            m.decimals = Int16(t.decimals ?? 1)
            m.targetLow = t.targetLow.map { NSNumber(value: $0) }
            m.targetHigh = t.targetHigh.map { NSNumber(value: $0) }
            m.alertLow = t.alertLow.map { NSNumber(value: $0) }
            m.alertHigh = t.alertHigh.map { NSNumber(value: $0) }
            m.dailyGoal = t.dailyGoal.map { NSNumber(value: $0) }
            m.formula = t.formula
            m.choicesText = t.choices?.joined(separator: "\n")
            m.iconName = t.icon
            m.colorHex = t.color
            m.chartStyleRaw = t.chart
            m.aggregationRaw = t.aggregation
            m.quickValuesText = t.quickValues?.map { ValueFormat.plain($0) }.joined(separator: ", ")
            m.reminderIntervalMinutes = Int32(t.reminderIntervalMinutes ?? 0)
            m.sortOrder = Int32(index)
            byKey[t.key] = m
        }

        let existingModes = Set(profile.allModes.compactMap(\.name))
        for t in pack.modes ?? [] where !existingModes.contains(t.name) {
            let mode = DataService.make(ModeDefinition.self, for: profile, in: ctx, persistence: persistence)
            mode.profile = profile
            mode.name = t.name
            mode.colorHex = t.color
            mode.iconName = t.icon
            mode.checkInIntervalMinutes = Int32(t.checkInIntervalMinutes ?? 0)
            mode.checkInMessage = t.checkInMessage
            mode.notes = t.notes
            for (i, r) in (t.rules ?? []).enumerated() {
                guard let metric = byKey[r.metricKey] else { continue }
                let rule = DataService.make(ModeMetricRule.self, for: profile, in: ctx, persistence: persistence)
                rule.mode = mode
                rule.metric = metric
                rule.intervalMinutes = Int32(r.intervalMinutes ?? 0)
                rule.showInQuickLog = r.quickLog ?? true
                rule.sortOrder = Int32(i)
            }
        }

        let existingTasks = Set(profile.allTasks.compactMap(\.title))
        for t in pack.tasks ?? [] where !existingTasks.contains(t.title) {
            let cal = Calendar.current
            let due = cal.date(bySettingHour: t.hour ?? 9, minute: t.minute ?? 0, second: 0, of: Date()) ?? Date()
            let task = DataService.makeTask(title: t.title, due: due, for: profile, in: ctx, persistence: persistence)
            task.category = t.category
            task.recurrenceRaw = Recurrence(raw: t.recurrence).raw
            task.metric = t.metricKey.flatMap { byKey[$0] }
            task.remindMinutesBefore = Int32(t.remindMinutesBefore ?? -1)
        }
    }

    /// Writes the profile's current setup (no logged data) as a template others can import.
    static func export(from profile: Profile) -> TemplatePack {
        let metrics = profile.allMetrics.map { m in
            TemplatePack.MetricTemplate(
                key: m.key ?? KeyMaker.key(from: m.displayName), name: m.displayName, unit: m.unit, group: m.group,
                // Care-plan numbers (targets, alerts, goals) are personal and stay out of shared setups.
                kind: m.kind.rawValue, decimals: Int(m.decimals), targetLow: nil,
                targetHigh: nil, alertLow: nil, alertHigh: nil,
                dailyGoal: nil, formula: m.formula, choices: m.choices.isEmpty ? nil : m.choices,
                icon: m.iconName, color: m.colorHex, chart: m.chartStyleRaw, aggregation: m.aggregationRaw,
                quickValues: m.quickValues.isEmpty ? nil : m.quickValues,
                reminderIntervalMinutes: m.reminderIntervalMinutes == 0 ? nil : Int(m.reminderIntervalMinutes))
        }
        let modes = profile.allModes.map { mode in
            TemplatePack.ModeTemplate(
                name: mode.displayName, color: mode.colorHex, icon: mode.iconName,
                checkInIntervalMinutes: Int(mode.checkInIntervalMinutes), checkInMessage: mode.checkInMessage, notes: mode.notes,
                rules: mode.allRules.compactMap { r in
                    guard let key = r.metric?.key else { return nil }
                    return TemplatePack.RuleTemplate(metricKey: key, intervalMinutes: Int(r.intervalMinutes), quickLog: r.showInQuickLog)
                })
        }
        // Share the setup, not the answers: strip personal values from the exported settings.
        let settings = profile.settings
        return TemplatePack(id: UUID().uuidString, name: "Shared setup", summary: nil,
                            settings: settings, metrics: metrics, modes: modes.map { var m = $0; m.notes = nil; return m },
                            tasks: nil, itemCategories: profile.itemCategories, questions: settings.setupQuestions)
    }
}
