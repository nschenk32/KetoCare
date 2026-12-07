import CoreData
import SwiftUI

struct ItemEditor: View {
    @ObservedObject var profile: Profile
    let item: Item?
    var presetCategory: String? = nil

    @Environment(\.managedObjectContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var category = ""
    @State private var colorHex: String?
    @State private var form = ""
    @State private var unit = ""
    @State private var asNeeded = false
    @State private var trackDoses = false
    @State private var leadDays = 4
    @State private var prescriber = ""
    @State private var pharmacy = ""
    @State private var phone = ""
    @State private var rx = ""
    @State private var refills: NSNumber?
    @State private var hasExpiry = false
    @State private var expires = Date()
    @State private var notes = ""
    @State private var archived = false
    @State private var confirmDelete = false

    // Initial dose (new items only)
    @State private var dose: NSNumber?
    @State private var times: [Date] = []

    var body: some View {
        let s = profile.settings
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                    TextField("Category (e.g. Seizure, Supplement, Supply)", text: $category)
                    if !profile.itemCategories.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack { ForEach(profile.itemCategories, id: \.self) { c in Button(c) { category = c }.buttonStyle(.bordered).controlSize(.small) } }
                        }
                    }
                    TextField("Form (e.g. liquid, tablet)", text: $form)
                    TextField("Dose unit (e.g. mL, mg, tabs)", text: $unit)
                    Toggle("As needed only", isOn: $asNeeded)
                    if s.doseTrackingEnabled && !asNeeded {
                        Toggle("Check off each dose", isOn: $trackDoses)
                    }
                }
                Section("Color tag") { HexColorPicker(title: "Shown as a dot next to the name", hex: $colorHex) }
                if item == nil {
                    Section {
                        NumberField(title: "Dose", value: $dose, unit: unit)
                        TimesEditor(times: $times)
                    } header: { Text("Starting dose (optional)") }
                }
                if !asNeeded {
                    Section("Refills") {
                        Stepper("Remind \(leadDays) days before running out", value: $leadDays, in: 0...30)
                        NumberField(title: "Refills left on Rx", value: $refills)
                    }
                }
                Section("Prescriber & pharmacy") {
                    TextField("Prescriber", text: $prescriber)
                    TextField("Pharmacy", text: $pharmacy)
                    TextField("Pharmacy phone", text: $phone).keyboardType(.phonePad)
                    TextField("Rx number", text: $rx)
                }
                Section {
                    Toggle("Has expiration date", isOn: $hasExpiry)
                    if hasExpiry { DatePicker("Expires", selection: $expires, displayedComponents: .date) }
                    TextField("Notes", text: $notes, axis: .vertical)
                    if item != nil { Toggle("Stopped / archived", isOn: $archived) }
                }
                if item != nil {
                    Section { Button("Delete \(s.itemSingular.lowercased()) and its history", role: .destructive) { confirmDelete = true } }
                }
            }
            .navigationTitle(item == nil ? "New \(s.itemSingular.lowercased())" : "Edit \(s.itemSingular.lowercased())")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty) }
            }
            .confirmationDialog("Delete \(name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let i = item { ctx.delete(i); PersistenceController.shared.save(ctx) }
                    dismiss()
                }
            } message: { Text("Tip: mark it as stopped instead to keep its history for reports.") }
            .onAppear(perform: load)
        }
    }

    private func load() {
        leadDays = profile.settings.defaultLeadTimeDays
        guard let i = item else { category = presetCategory ?? ""; return }
        name = i.name ?? ""; category = i.category ?? ""; colorHex = i.colorHex; form = i.form ?? ""; unit = i.unit ?? ""
        asNeeded = i.isAsNeeded; trackDoses = i.trackDoses; leadDays = Int(i.leadTimeDays); prescriber = i.prescriber ?? ""; pharmacy = i.pharmacyName ?? ""
        phone = i.pharmacyPhone ?? ""; rx = i.rxNumber ?? ""; refills = i.refillsRemaining
        hasExpiry = i.expiresAt != nil; expires = i.expiresAt ?? Date(); notes = i.notes ?? ""; archived = i.isArchived
    }

    private func save() {
        let i = item ?? DataService.makeItem(name: name, for: profile, in: ctx)
        func clean(_ s: String) -> String? { let t = s.trimmingCharacters(in: .whitespaces); return t.isEmpty ? nil : t }
        i.name = clean(name); i.category = clean(category); i.colorHex = colorHex; i.form = clean(form); i.unit = clean(unit)
        i.isAsNeeded = asNeeded; i.trackDoses = trackDoses && !asNeeded; i.leadTimeDays = Int16(leadDays); i.prescriber = clean(prescriber); i.pharmacyName = clean(pharmacy)
        i.pharmacyPhone = clean(phone); i.rxNumber = clean(rx); i.refillsRemaining = refills
        i.expiresAt = hasExpiry ? expires : nil; i.notes = clean(notes); i.isArchived = archived
        if item == nil, dose != nil || !times.isEmpty {
            DataService.changeRegimen(of: i, doseAmount: dose?.doubleValue, doseUnit: clean(unit),
                                      timesText: Regimen.timesText(times.map { Calendar.current.dateComponents([.hour, .minute], from: $0) }),
                                      dosesPerDay: nil, instructions: nil, reason: "Started", starting: Date(), in: ctx)
        }
        PersistenceController.shared.save(ctx)
        dismiss()
    }
}

/// Starts a new dose period (the old one is kept in history).
struct RegimenEditor: View {
    @ObservedObject var item: Item
    @Environment(\.managedObjectContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @State private var dose: NSNumber?
    @State private var unit = ""
    @State private var times: [Date] = []
    @State private var perDay: NSNumber?
    @State private var instructions = ""
    @State private var reason = ""
    @State private var start = Date()

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NumberField(title: "Dose", value: $dose, unit: unit)
                    TextField("Unit", text: $unit)
                    TimesEditor(times: $times)
                    if times.isEmpty { NumberField(title: "Times per day", value: $perDay) }
                    TextField("Instructions (e.g. with food)", text: $instructions)
                }
                Section {
                    DatePicker("Starting", selection: $start)
                    TextField("Reason for change", text: $reason, axis: .vertical)
                } footer: { Text("The previous dose stays in the history with its dates.") }
            }
            .navigationTitle(item.currentRegimen == nil ? "Set dose" : "Change dose")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        DataService.changeRegimen(of: item, doseAmount: dose?.doubleValue, doseUnit: unit.isEmpty ? nil : unit,
                                                  timesText: Regimen.timesText(times.map { Calendar.current.dateComponents([.hour, .minute], from: $0) }),
                                                  dosesPerDay: times.isEmpty ? perDay?.doubleValue : nil,
                                                  instructions: instructions.isEmpty ? nil : instructions,
                                                  reason: reason.isEmpty ? nil : reason, starting: start, in: ctx)
                        PersistenceController.shared.save(ctx)
                        dismiss()
                    }
                }
            }
            .onAppear {
                let r = item.currentRegimen
                dose = r?.doseAmount; unit = r?.doseUnit ?? item.unit ?? ""; instructions = r?.instructions ?? ""
                perDay = r?.dosesPerDay
                times = (r?.times ?? []).compactMap { Calendar.current.date(bySettingHour: $0.hour ?? 0, minute: $0.minute ?? 0, second: 0, of: Date()) }
            }
        }
    }
}

struct TimesEditor: View {
    @Binding var times: [Date]
    var body: some View {
        ForEach(times.indices, id: \.self) { i in
            HStack {
                DatePicker("Time \(i + 1)", selection: $times[i], displayedComponents: .hourAndMinute)
                Button(role: .destructive) { times.remove(at: i) } label: { Image(systemName: "minus.circle.fill") }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Remove time")
            }
        }
        Button {
            let last = times.last ?? Calendar.current.date(bySettingHour: 8, minute: 0, second: 0, of: Date()) ?? Date()
            times.append(times.isEmpty ? last : last.addingTimeInterval(12 * 3600))
        } label: { Label("Add time", systemImage: "plus") }
    }
}

struct FillEditor: View {
    @ObservedObject var item: Item
    @Environment(\.managedObjectContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date()
    @State private var quantity: NSNumber?
    @State private var unit = ""
    @State private var daysSupply: NSNumber?
    @State private var note = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Picked up", selection: $date, displayedComponents: .date)
                    NumberField(title: "Amount received", value: $quantity, unit: unit)
                    TextField("Unit", text: $unit)
                } footer: { Text("Use the same unit as the dose so the app can work out when it runs out.") }
                Section {
                    NumberField(title: "Days of supply", value: $daysSupply)
                } footer: { Text("Optional. Overrides the calculation, e.g. if the pharmacy label says 30 days.") }
                Section { TextField("Note", text: $note) }
            }
            .navigationTitle("Log refill")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        DataService.logFill(of: item, date: date, quantity: quantity?.doubleValue, unit: unit.isEmpty ? nil : unit,
                                            daysSupply: daysSupply?.doubleValue, note: note.isEmpty ? nil : note, in: ctx)
                        PersistenceController.shared.save(ctx)
                        dismiss()
                    }
                    .disabled(quantity == nil && daysSupply == nil)
                }
            }
            .onAppear {
                unit = item.currentRegimen?.doseUnit ?? item.unit ?? ""
                quantity = item.lastFill?.quantity
            }
        }
    }
}
