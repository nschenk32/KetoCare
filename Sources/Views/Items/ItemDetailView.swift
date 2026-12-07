import CoreData
import SwiftUI

struct ItemDetailView: View {
    @ObservedObject var item: Item
    @Environment(\.managedObjectContext) private var ctx
    @FetchRequest private var regimens: FetchedResults<Regimen>
    @FetchRequest private var fills: FetchedResults<Fill>
    @State private var editing = false
    @State private var changingDose = false
    @State private var loggingFill = false

    init(item: Item) {
        self.item = item
        _regimens = FetchRequest(sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)], predicate: NSPredicate(format: "item == %@", item))
        _fills = FetchRequest(sortDescriptors: [SortDescriptor(\.date, order: .reverse)], predicate: NSPredicate(format: "item == %@", item))
    }

    var body: some View {
        let status = item.refillStatus()
        List {
            Section("Current dose") {
                if let r = item.currentRegimen {
                    Text(r.doseText).font(.title3.weight(.semibold))
                    if !r.times.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack {
                                ForEach(r.timesDisplay.components(separatedBy: ", "), id: \.self) { t in
                                    Text(t).font(.callout.weight(.medium)).padding(.horizontal, 10).padding(.vertical, 5)
                                        .background(Color.accentColor.opacity(0.15), in: Capsule())
                                }
                            }
                        }
                    }
                    if let s = r.startDate { Text("Since \(s.formatted(date: .abbreviated, time: .omitted))").font(.caption).foregroundStyle(.secondary) }
                } else {
                    Text("No dose set").foregroundStyle(.secondary)
                }
                Button { changingDose = true } label: { Label(item.currentRegimen == nil ? "Set dose" : "Change dose", systemImage: "arrow.triangle.2.circlepath") }
            }

            if item.trackDoses, item.profile?.settings.doseTrackingEnabled == true, let profile = item.profile {
                Section("Today") { DoseChecklist(profile: profile, items: [item]) }
                Section("Dose log") { DoseHistoryList(item: item) }
            }

            if !item.isAsNeeded {
                Section("Refill") {
                    LabeledContent("Last filled", value: item.lastFill?.date?.formatted(date: .abbreviated, time: .omitted) ?? "–")
                    if let q = item.lastFill?.quantity?.doubleValue {
                        LabeledContent("Amount", value: ValueFormat.string(q, decimals: 2, unit: item.lastFill?.unit ?? item.unit))
                    }
                    LabeledContent("Runs out", value: status.runOutDate?.formatted(date: .abbreviated, time: .omitted) ?? "Unknown")
                    LabeledContent("Refill by") {
                        Text(status.callByDate?.formatted(date: .abbreviated, time: .omitted) ?? "Unknown").foregroundStyle(urgency(status).color)
                    }
                    if let r = item.refillsRemaining { LabeledContent("Refills left on Rx", value: "\(r.intValue)") }
                    if !status.isKnown {
                        Text("Set a dose with times and log a refill with the amount received, or enter days of supply on the refill.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    HStack {
                        if let phone = item.pharmacyPhone, let url = URL(string: "tel:" + phone.filter { $0.isNumber || $0 == "+" }) {
                            Link(destination: url) { Label("Call pharmacy", systemImage: "phone") }
                                .buttonStyle(.borderedProminent)
                        }
                        Button { loggingFill = true } label: { Label("Log refill", systemImage: "plus") }
                            .buttonStyle(.bordered)
                    }
                }
            }

            Section("Dose history") {
                ForEach(regimens, id: \.objectID) { r in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(dateRange(r)).font(.caption).foregroundStyle(.secondary)
                        Text(r.doseText).font(.body.weight(.medium))
                        if !r.timesDisplay.isEmpty { Text(r.timesDisplay).font(.caption).foregroundStyle(.secondary) }
                        let why = [r.reason, r.changedBy.map { "by \($0)" }].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
                        if !why.isEmpty { Text(why).font(.caption).foregroundStyle(.secondary) }
                        EditedByLabel(object: r)
                    }
                }
                .onDelete { idx in idx.map { regimens[$0] }.forEach(ctx.delete); PersistenceController.shared.save(ctx) }
            }

            if !fills.isEmpty {
                Section("Refills") {
                    ForEach(fills, id: \.objectID) { f in
                        HStack {
                            Text(f.date?.formatted(date: .abbreviated, time: .omitted) ?? "–")
                            Spacer()
                            Text([f.quantity.map { ValueFormat.string($0.doubleValue, decimals: 2, unit: f.unit) },
                                  f.daysSupply.map { "\(ValueFormat.string($0.doubleValue, decimals: 0)) days" }]
                                    .compactMap { $0 }.joined(separator: " · "))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .onDelete { idx in idx.map { fills[$0] }.forEach(ctx.delete); PersistenceController.shared.save(ctx) }
                }
            }

            AttachmentsSection(owner: item.uuid)

            Section("Details") {
                if let c = item.category { LabeledContent("Category", value: c) }
                if let f = item.form, !f.isEmpty { LabeledContent("Form", value: f) }
                if let p = item.prescriber, !p.isEmpty { LabeledContent("Prescriber", value: p) }
                if let p = item.pharmacyName, !p.isEmpty { LabeledContent("Pharmacy", value: p) }
                if let rx = item.rxNumber, !rx.isEmpty { LabeledContent("Rx #", value: rx) }
                if let e = item.expiresAt { LabeledContent("Expires", value: e.formatted(date: .abbreviated, time: .omitted)) }
                if let n = item.notes, !n.isEmpty { Text(n) }
                EditedByLabel(object: item)
            }
        }
        .navigationTitle(item.displayName)
        .toolbar {
            ToolbarItem(placement: .principal) {
                HStack(spacing: 6) { ColorDot(hex: item.colorHex); Text(item.displayName).font(.headline) }
            }
            ToolbarItem(placement: .primaryAction) { Button("Edit") { editing = true } }
        }
        .sheet(isPresented: $editing) { if let p = item.profile { ItemEditor(profile: p, item: item) } }
        .sheet(isPresented: $changingDose) { RegimenEditor(item: item) }
        .sheet(isPresented: $loggingFill) { FillEditor(item: item) }
    }

    private func dateRange(_ r: Regimen) -> String {
        let s = r.startDate?.formatted(date: .abbreviated, time: .omitted) ?? "?"
        if let e = r.endDate { return "\(s) – \(e.formatted(date: .abbreviated, time: .omitted))" }
        return "\(s) – current"
    }
}
