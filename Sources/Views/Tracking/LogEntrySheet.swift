import CoreData
import SwiftUI
import UIKit

/// Logs (or edits) one entry. The input adapts to the metric's kind.
struct LogEntrySheet: View {
    @ObservedObject var metric: MetricDefinition
    var existing: LogEntry? = nil
    var presetValue: Double? = nil

    @Environment(\.managedObjectContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @State private var valueText = ""
    @State private var boolValue = true
    @State private var choice = ""
    @State private var text = ""
    @State private var note = ""
    @State private var date = Date()
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    input
                    if !metric.quickValues.isEmpty && (metric.kind == .number || metric.kind == .amount || metric.kind == .duration) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack {
                                ForEach(metric.quickValues, id: \.self) { v in
                                    Button(metric.format(v)) { valueText = ValueFormat.plain(v) }
                                        .buttonStyle(.bordered)
                                }
                            }
                        }
                    }
                } footer: {
                    if let t = metric.targetRange {
                        Text("Target \(metric.format(t.lowerBound, withUnit: false))–\(metric.format(t.upperBound))")
                    }
                }
                Section {
                    DatePicker("When", selection: $date)
                    TextField("Note (optional)", text: $note, axis: .vertical)
                }
                if let e = existing {
                    AttachmentsSection(owner: e.uuid)
                    Section {
                        if let by = e.loggedBy { Text("Logged by \(by)").font(.caption).foregroundStyle(.secondary) }
                        EditedByLabel(object: e)
                        Button("Delete entry", role: .destructive) {
                            if let e = existing { ctx.delete(e) }
                            PersistenceController.shared.save(ctx)
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle(metric.displayName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() }.disabled(!canSave) }
            }
            .onAppear(perform: load)
        }
        .presentationDetents([.medium, .large])
    }

    @ViewBuilder private var input: some View {
        switch metric.kind {
        case .number, .amount, .duration:
            HStack {
                TextField(metric.kind == .duration ? "Minutes" : "Value", text: $valueText)
                    .keyboardType(.decimalPad)
                    .font(.title2.monospacedDigit())
                    .focused($focused)
                if let unit = metric.unit, !unit.isEmpty { Text(unit).foregroundStyle(.secondary) }
            }
        case .count:
            Stepper(value: Binding(get: { Int(ValueFormat.parse(valueText) ?? 1) }, set: { valueText = "\($0)" }), in: 1...50) {
                Text("Count: \(Int(ValueFormat.parse(valueText) ?? 1))")
            }
        case .boolean:
            Picker("Answer", selection: $boolValue) {
                Text("Yes").tag(true)
                Text("No").tag(false)
            }
            .pickerStyle(.segmented)
        case .choice:
            Picker("Choice", selection: $choice) {
                ForEach(metric.choices, id: \.self) { Text($0).tag($0) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        case .text:
            TextField("Text", text: $text, axis: .vertical).lineLimit(3...8)
        }
    }

    private var canSave: Bool {
        switch metric.kind {
        case .number, .amount, .duration: return ValueFormat.parse(valueText) != nil
        case .choice: return !choice.isEmpty
        case .text: return !text.trimmingCharacters(in: .whitespaces).isEmpty
        default: return true
        }
    }

    private func load() {
        if let e = existing {
            valueText = ValueFormat.plain(e.value?.doubleValue)
            boolValue = (e.value?.doubleValue ?? 1) >= 0.5
            choice = e.text ?? ""
            text = e.text ?? ""
            note = e.note ?? ""
            date = e.timestamp ?? Date()
        } else {
            if let p = presetValue { valueText = ValueFormat.plain(p) }
            if metric.kind == .count && valueText.isEmpty { valueText = "1" }
            choice = metric.choices.first ?? ""
            focused = true
        }
    }

    private func save() {
        let value: Double?
        var textValue: String? = nil
        switch metric.kind {
        case .number, .amount, .duration, .count: value = ValueFormat.parse(valueText)
        case .boolean: value = boolValue ? 1 : 0
        case .choice: value = metric.choices.firstIndex(of: choice).map { Double($0) }; textValue = choice
        case .text: value = nil; textValue = text
        }
        if let e = existing {
            e.value = value.map { NSNumber(value: $0) }
            e.text = textValue
            e.note = note.isEmpty ? nil : note
            e.timestamp = date
            if let p = metric.profile, let key = metric.key {
                DataService.updateDerived(profile: p, changedKeys: [key], at: date, panelID: e.panelID, in: ctx)
            }
        } else {
            DataService.log(metric, value: value, text: textValue, note: note, at: date, in: ctx)
        }
        PersistenceController.shared.save(ctx)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        dismiss()
    }
}

/// Logs several metrics at the same time (a lab panel, an overnight summary, etc.).
struct PanelLogSheet: View {
    let metrics: [MetricDefinition]
    let title: String
    @Environment(\.managedObjectContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @State private var values: [NSManagedObjectID: String] = [:]
    @State private var date = Date()
    @State private var note = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(metrics, id: \.objectID) { m in
                        HStack {
                            Text(m.displayName)
                            Spacer()
                            TextField("–", text: Binding(get: { values[m.objectID] ?? "" }, set: { values[m.objectID] = $0 }))
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .frame(maxWidth: 110)
                            if let u = m.unit, !u.isEmpty { Text(u).foregroundStyle(.secondary).font(.caption) }
                        }
                    }
                } footer: {
                    Text("Leave blank anything you don't have. Calculated values (like ratios) fill in automatically.")
                }
                Section {
                    DatePicker("When", selection: $date)
                    TextField("Note (optional)", text: $note, axis: .vertical)
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let pairs = metrics.compactMap { m in ValueFormat.parse(values[m.objectID] ?? "").map { (m, $0) } }
                        DataService.logPanel(pairs, at: date, note: note, in: ctx)
                        PersistenceController.shared.save(ctx)
                        dismiss()
                    }
                    .disabled(metrics.allSatisfy { ValueFormat.parse(values[$0.objectID] ?? "") == nil })
                }
            }
        }
    }
}
