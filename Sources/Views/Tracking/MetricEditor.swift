import CoreData
import SwiftUI

/// Creates or edits a metric definition. Everything about a metric is data, edited here.
struct MetricEditor: View {
    @ObservedObject var profile: Profile
    let metric: MetricDefinition?
    var presetGroup: String? = nil

    @Environment(\.managedObjectContext) private var ctx
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var key = ""
    @State private var unit = ""
    @State private var group = ""
    @State private var kind: ValueKind = .number
    @State private var decimals = 1
    @State private var targetLow: NSNumber?
    @State private var targetHigh: NSNumber?
    @State private var alertLow: NSNumber?
    @State private var alertHigh: NSNumber?
    @State private var dailyGoal: NSNumber?
    @State private var aggregation: Aggregation = .latest
    @State private var chartStyle: ChartStyle = .line
    @State private var formula = ""
    @State private var choices = ""
    @State private var icon = ""
    @State private var colorHex: String?
    @State private var quickValues = ""
    @State private var reminderMinutes = 0
    @State private var onHome = false
    @State private var archived = false
    @State private var confirmDelete = false
    @State private var healthLink = ""
    @State private var importHere = false

    private var isNew: Bool { metric == nil }
    private var isFormulaMetric: Bool { !formula.trimmingCharacters(in: .whitespaces).isEmpty }
    private var formulaError: String? { formula.isEmpty ? nil : FormulaEvaluator.validate(formula) }
    private var unknownVariables: [String] {
        let keys = Set(profile.allMetrics.compactMap(\.key))
        return FormulaEvaluator.variables(in: formula).filter { !keys.contains($0) }.sorted()
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                    TextField("Unit (e.g. mmol/L, mL, °F)", text: $unit)
                    TextField("Group (e.g. Labs, Feeds, Overnight)", text: $group)
                    if !profile.metricGroups.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack { ForEach(profile.metricGroups, id: \.self) { g in Button(g) { group = g }.buttonStyle(.bordered).controlSize(.small) } }
                        }
                    }
                }
                Section("Type") {
                    Picker("Value type", selection: $kind) {
                        ForEach(ValueKind.allCases) { Text($0.displayName).tag($0) }
                    }
                    if kind == .choice {
                        TextField("Options, one per line", text: $choices, axis: .vertical).lineLimit(3...8)
                    }
                    if kind == .number || kind == .amount || kind == .duration {
                        Stepper("Decimals: \(decimals)", value: $decimals, in: 0...4)
                        TextField("Quick values (e.g. 60, 120, 240)", text: $quickValues)
                    }
                }
                if kind.isNumeric {
                    Section {
                        NumberField(title: "Target low", value: $targetLow, unit: unit)
                        NumberField(title: "Target high", value: $targetHigh, unit: unit)
                        NumberField(title: "Alert below", value: $alertLow, unit: unit)
                        NumberField(title: "Alert above", value: $alertHigh, unit: unit)
                        NumberField(title: "Daily goal", value: $dailyGoal, unit: unit)
                    } header: { Text("Ranges") } footer: {
                        Text("Targets shade the chart. Values outside alert lines show in red. Set these with your care team.")
                    }
                    Section("Summary & chart") {
                        Picker("Summarize by", selection: $aggregation) { ForEach(Aggregation.allCases) { Text($0.displayName).tag($0) } }
                        Picker("Chart", selection: $chartStyle) { ForEach(ChartStyle.allCases) { Text($0.displayName).tag($0) } }
                        Toggle("Show on Home", isOn: $onHome)
                    }
                    Section {
                        TextField("e.g. acylcarnitine / free_carnitine", text: $formula)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                        if let e = formulaError { Text(e).foregroundStyle(.red).font(.caption) }
                        if !unknownVariables.isEmpty {
                            Text("Unknown: \(unknownVariables.joined(separator: ", "))").foregroundStyle(.orange).font(.caption)
                        }
                    } header: { Text("Calculated from other metrics (optional)") } footer: {
                        Text("Use metric keys with + − × ÷. Keys: " + profile.allMetrics.compactMap(\.key).joined(separator: ", "))
                    }
                }
                Section {
                    Picker("Remind every", selection: $reminderMinutes) {
                        Text("Never").tag(0)
                        ForEach([30, 60, 120, 180, 240, 360, 480, 720, 1440], id: \.self) { m in
                            Text(m < 60 ? "\(m) min" : m % 60 == 0 ? "\(m / 60) hr" : "\(m) min").tag(m)
                        }
                    }
                } footer: { Text("Counts from the last entry. Modes (like sick mode) can set their own, more frequent reminders.") }
                if HealthImport.isAvailable && kind.isNumeric && !isFormulaMetric {
                    Section {
                        Picker("Apple Health", selection: $healthLink) {
                            Text("Not linked").tag("")
                            ForEach(HealthImport.links) { Text($0.displayName).tag($0.id) }
                        }
                        if !healthLink.isEmpty { Toggle("Import on this phone", isOn: $importHere) }
                    } header: { Text("Apple Health") } footer: {
                        Text("Imports new readings from this phone's Health app, e.g. from a meter that writes to Health. Turn on importing on only one phone if both phones get the same readings.")
                    }
                }
                Section("Look") {
                    HStack {
                        TextField("SF Symbol name (e.g. drop, heart)", text: $icon)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                        SymbolImage(name: icon, fallback: "circle.dashed").foregroundStyle(HexColor.color(colorHex) ?? .accentColor)
                    }
                    HexColorPicker(title: "Color", hex: $colorHex)
                }
                Section("Advanced") {
                    TextField("Key", text: $key).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Toggle("Archived (hidden)", isOn: $archived)
                    if let m = metric { EditedByLabel(object: m) }
                }
                if !isNew {
                    Section {
                        Button("Delete metric and all its entries", role: .destructive) { confirmDelete = true }
                    }
                }
            }
            .navigationTitle(isNew ? "New metric" : "Edit metric")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || formulaError != nil)
                }
            }
            .confirmationDialog("Delete \(name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let m = metric { ctx.delete(m); PersistenceController.shared.save(ctx) }
                    dismiss()
                }
            } message: { Text("This also deletes every entry logged for it, on all shared phones.") }
            .onAppear(perform: load)
            .onChange(of: kind) { old, new in
                if aggregation == old.defaultAggregation { aggregation = new.defaultAggregation }
                if chartStyle == old.defaultChartStyle { chartStyle = new.defaultChartStyle }
            }
            .onChange(of: name) { _, new in if isNew { key = KeyMaker.unique(KeyMaker.key(from: new), existing: Set(profile.allMetrics.compactMap(\.key))) } }
        }
    }

    private func load() {
        guard let m = metric else {
            group = presetGroup ?? ""
            aggregation = kind.defaultAggregation
            chartStyle = kind.defaultChartStyle
            return
        }
        name = m.name ?? ""; key = m.key ?? ""; unit = m.unit ?? ""; group = m.group ?? ""
        kind = m.kind; decimals = Int(m.decimals)
        targetLow = m.targetLow; targetHigh = m.targetHigh; alertLow = m.alertLow; alertHigh = m.alertHigh; dailyGoal = m.dailyGoal
        aggregation = m.aggregation; chartStyle = m.chartStyle
        formula = m.formula ?? ""; choices = m.choicesText ?? ""; icon = m.iconName ?? ""; colorHex = m.colorHex
        quickValues = m.quickValuesText ?? ""; reminderMinutes = Int(m.reminderIntervalMinutes)
        onHome = profile.settings.homeMetricKeys.contains(m.key ?? "")
        archived = m.isArchived
        healthLink = m.healthKitType ?? ""
        importHere = HealthImport.isEnabled(m)
    }

    private func save() {
        let m = metric ?? DataService.makeMetric(name: name, kind: kind, for: profile, in: ctx)
        let oldKey = m.key
        m.name = name.trimmingCharacters(in: .whitespaces)
        let cleanedKey = KeyMaker.key(from: key.isEmpty ? name : key)
        let others = Set(profile.allMetrics.filter { $0 != m }.compactMap(\.key))
        m.key = KeyMaker.unique(cleanedKey, existing: others)
        m.unit = unit.isEmpty ? nil : unit
        m.group = group.isEmpty ? nil : group
        m.kind = kind
        m.decimals = Int16(decimals)
        m.targetLow = targetLow; m.targetHigh = targetHigh; m.alertLow = alertLow; m.alertHigh = alertHigh; m.dailyGoal = dailyGoal
        m.aggregation = aggregation
        m.chartStyle = chartStyle
        m.formula = formula.isEmpty ? nil : formula
        m.choicesText = choices.isEmpty ? nil : choices
        m.iconName = icon.isEmpty ? nil : icon
        m.colorHex = colorHex
        m.quickValuesText = quickValues.isEmpty ? nil : quickValues
        m.reminderIntervalMinutes = Int32(reminderMinutes)
        m.isArchived = archived
        m.healthKitType = healthLink.isEmpty ? nil : healthLink
        if let link = HealthImport.link(for: m.healthKitType), (m.unit ?? "").isEmpty { m.unit = link.unitLabel }
        let wantsImport = importHere && !healthLink.isEmpty
        HealthImport.setEnabled(m, wantsImport)
        if wantsImport { Task { _ = await HealthImport.requestAccess(for: [m]) } }

        var s = profile.settings
        if let oldKey, oldKey != m.key { s.homeMetricKeys = s.homeMetricKeys.map { $0 == oldKey ? (m.key ?? $0) : $0 } }
        let k = m.key ?? ""
        if onHome && !s.homeMetricKeys.contains(k) { s.homeMetricKeys.append(k) }
        if !onHome { s.homeMetricKeys.removeAll { $0 == k } }
        profile.settings = s

        PersistenceController.shared.save(ctx)
        dismiss()
    }
}
