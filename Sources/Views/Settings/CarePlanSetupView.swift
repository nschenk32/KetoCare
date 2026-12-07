import CoreData
import SwiftUI

/// Guided care-plan setup. Asks the questions the profile's template(s) define and writes the answers
/// into metric ranges, reminder intervals and mode plans. Nothing is pre-filled or suggested: these are
/// numbers and rules from the family's care team.
struct CarePlanSetupView: View {
    @ObservedObject var profile: Profile
    var isOnboarding = false
    @Environment(\.managedObjectContext) private var ctx
    @Environment(\.dismiss) private var dismiss

    /// Text answers keyed by "<question id>.<part>".
    @State private var answers: [String: String] = [:]
    @State private var minutes: [String: Int] = [:]

    private var questions: [SetupQuestion] { profile.settings.setupQuestions }
    private var sections: [String] {
        var seen = Set<String>(); var out: [String] = []
        for q in questions { let s = q.section ?? "Care plan"; if seen.insert(s).inserted { out.append(s) } }
        return out
    }
    private let intervals = [0, 30, 60, 120, 180, 240, 360, 480, 720, 1440, 10080]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Enter what your care team has told you. Every answer is optional. Leave anything blank you're not sure about and ask your team. The app never suggests medical values.")
                        .font(.callout)
                }
                if questions.isEmpty {
                    Text("This profile's setup has no questions. You can set ranges and reminders on each metric directly.")
                        .foregroundStyle(.secondary)
                }
                ForEach(sections, id: \.self) { section in
                    Section(section) {
                        ForEach(questions.filter { ($0.section ?? "Care plan") == section }) { q in
                            questionView(q)
                        }
                    }
                }
            }
            .navigationTitle("Care plan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(isOnboarding ? "Later" : "Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { apply(); dismiss() } }
            }
            .onAppear(perform: load)
        }
    }

    // MARK: Question UI

    @ViewBuilder
    private func questionView(_ q: SetupQuestion) -> some View {
        let metric = q.metricKey.flatMap { profile.metric(forKey: $0) }
        let unit = metric?.unit ?? ""
        VStack(alignment: .leading, spacing: 8) {
            Text(q.prompt).font(.body.weight(.medium))
            if let help = q.help { Text(help).font(.caption).foregroundStyle(.secondary) }
            switch q.kind {
            case .targetRange, .alertRange:
                HStack {
                    numberBox(q.kind == .alertRange ? "Below" : "Low", key: "\(q.id).low")
                    Text("to").foregroundStyle(.secondary)
                    numberBox(q.kind == .alertRange ? "Above" : "High", key: "\(q.id).high")
                    if !unit.isEmpty { Text(unit).foregroundStyle(.secondary) }
                }
            case .alertLow, .alertHigh, .dailyGoal:
                HStack {
                    numberBox("Value", key: "\(q.id).value")
                    if !unit.isEmpty { Text(unit).foregroundStyle(.secondary) }
                }
            case .unit:
                Picker("Unit", selection: binding("\(q.id).value")) {
                    Text("Not set").tag("")
                    ForEach(q.options ?? [], id: \.self) { Text($0).tag($0) }
                }
                .pickerStyle(.segmented)
            case .reminderInterval, .modeRuleInterval, .modeCheckIn:
                Picker("Every", selection: Binding(get: { minutes[q.id] ?? 0 }, set: { minutes[q.id] = $0 })) {
                    ForEach(intervals, id: \.self) { Text(label($0)).tag($0) }
                }
            case .modeNotes, .importantInfo:
                TextField("Type here", text: binding("\(q.id).value"), axis: .vertical).lineLimit(2...8)
            }
        }
        .padding(.vertical, 4)
    }

    private func numberBox(_ placeholder: String, key: String) -> some View {
        TextField(placeholder, text: binding(key))
            .keyboardType(.decimalPad)
            .textFieldStyle(.roundedBorder)
            .frame(maxWidth: 110)
    }

    private func binding(_ key: String) -> Binding<String> {
        Binding(get: { answers[key] ?? "" }, set: { answers[key] = $0 })
    }

    private func label(_ m: Int) -> String {
        switch m {
        case 0: return "Not set"
        case 10080: return "Weekly"
        case 1440: return "Daily"
        default: return m < 60 ? "\(m) min" : m % 60 == 0 ? "\(m / 60) hr" : "\(m) min"
        }
    }

    // MARK: Load / apply

    private func mode(_ q: SetupQuestion) -> ModeDefinition? {
        profile.allModes.first { $0.name == q.modeName }
    }

    private func rule(_ q: SetupQuestion) -> ModeMetricRule? {
        mode(q)?.allRules.first { $0.metric?.key == q.metricKey }
    }

    private func text(_ n: NSNumber?) -> String { ValueFormat.plain(n?.doubleValue) }
    private func number(_ key: String) -> NSNumber? { ValueFormat.parse(answers[key] ?? "").map { NSNumber(value: $0) } }

    private func load() {
        for q in questions {
            let m = q.metricKey.flatMap { profile.metric(forKey: $0) }
            switch q.kind {
            case .targetRange:
                answers["\(q.id).low"] = text(m?.targetLow); answers["\(q.id).high"] = text(m?.targetHigh)
            case .alertRange:
                answers["\(q.id).low"] = text(m?.alertLow); answers["\(q.id).high"] = text(m?.alertHigh)
            case .alertLow: answers["\(q.id).value"] = text(m?.alertLow)
            case .alertHigh: answers["\(q.id).value"] = text(m?.alertHigh)
            case .dailyGoal: answers["\(q.id).value"] = text(m?.dailyGoal)
            case .unit: answers["\(q.id).value"] = m?.unit ?? ""
            case .reminderInterval: minutes[q.id] = Int(m?.reminderIntervalMinutes ?? 0)
            case .modeRuleInterval: minutes[q.id] = Int(rule(q)?.intervalMinutes ?? 0)
            case .modeCheckIn: minutes[q.id] = Int(mode(q)?.checkInIntervalMinutes ?? 0)
            case .modeNotes: answers["\(q.id).value"] = mode(q)?.notes ?? ""
            case .importantInfo: answers["\(q.id).value"] = profile.importantInfo ?? ""
            }
        }
    }

    private func apply() {
        for q in questions {
            let m = q.metricKey.flatMap { profile.metric(forKey: $0) }
            let value = answers["\(q.id).value"] ?? ""
            switch q.kind {
            case .targetRange:
                m?.targetLow = number("\(q.id).low"); m?.targetHigh = number("\(q.id).high")
            case .alertRange:
                m?.alertLow = number("\(q.id).low"); m?.alertHigh = number("\(q.id).high")
            case .alertLow: m?.alertLow = number("\(q.id).value")
            case .alertHigh: m?.alertHigh = number("\(q.id).value")
            case .dailyGoal: m?.dailyGoal = number("\(q.id).value")
            case .unit: if !value.isEmpty { m?.unit = value }
            case .reminderInterval: m?.reminderIntervalMinutes = Int32(minutes[q.id] ?? 0)
            case .modeRuleInterval:
                if let r = rule(q) {
                    r.intervalMinutes = Int32(minutes[q.id] ?? 0)
                } else if let mode = mode(q), let metric = m, (minutes[q.id] ?? 0) > 0 {
                    let r = DataService.make(ModeMetricRule.self, for: profile, in: ctx)
                    r.mode = mode; r.metric = metric; r.intervalMinutes = Int32(minutes[q.id] ?? 0)
                    r.showInQuickLog = true; r.sortOrder = Int32(mode.allRules.count)
                }
            case .modeCheckIn: mode(q)?.checkInIntervalMinutes = Int32(minutes[q.id] ?? 0)
            case .modeNotes: mode(q)?.notes = value.isEmpty ? nil : value
            case .importantInfo: profile.importantInfo = value.isEmpty ? nil : value
            }
        }
        PersistenceController.shared.save(ctx)
    }
}
